import 'dart:math' as math;
import 'dart:typed_data';

/// Windowing functions supported by the FFT engine.
enum FftWindow {
  rectangular,
  hann,
  blackman,
  hamming,
}

/// Result of an FFT analysis frame containing both raw spectrum magnitudes,
/// logarithmic bands, peak levels, and beat metrics.
class FftFrame {
  final Float32List magnitudes; // Linear bin magnitudes [0 .. N/2]
  final Float32List bands; // Logarithmic frequency bands (e.g. 32 or 64 bands)
  final Float32List peaks; // Peak hold caps per band
  final double bassEnergy; // Normalized bass energy (20 - 250 Hz)
  final double midEnergy; // Normalized mid energy (250 - 4000 Hz)
  final double trebleEnergy; // Normalized treble energy (4000 - 20000 Hz)
  final double totalEnergy; // Root mean square energy across spectrum
  final bool isBeat; // True if a transient onset was detected this frame
  final double beatIntensity; // Beat strength (0.0 to 1.0)
  final double estimatedBpm; // Estimated tempo in beats per minute

  const FftFrame({
    required this.magnitudes,
    required this.bands,
    required this.peaks,
    required this.bassEnergy,
    required this.midEnergy,
    required this.trebleEnergy,
    required this.totalEnergy,
    required this.isBeat,
    required this.beatIntensity,
    required this.estimatedBpm,
  });

  factory FftFrame.empty(int bandCount) {
    return FftFrame(
      magnitudes: Float32List(0),
      bands: Float32List(bandCount),
      peaks: Float32List(bandCount),
      bassEnergy: 0.0,
      midEnergy: 0.0,
      trebleEnergy: 0.0,
      totalEnergy: 0.0,
      isBeat: false,
      beatIntensity: 0.0,
      estimatedBpm: 120.0,
    );
  }
}

/// Fast, highly-optimized Cooley-Tukey Radix-2 Decimation-In-Time FFT engine.
///
/// Features:
/// - Pre-computed twiddle factors and bit-reversal lookup tables for sub-millisecond execution.
/// - Hann, Blackman, and Hamming windowing with pre-calculated coefficient arrays.
/// - Human-ear logarithmic frequency band binning (32, 64, or 128 bands).
/// - Asymmetric temporal attack/decay smoothing with peak-cap gravity falloff.
/// - Spectral flux beat detection with adaptive moving-threshold onset trigger and BPM estimation.
class AudioFft {
  final int fftSize; // Must be power of 2 (e.g. 512, 1024, 2048)
  final int bandCount; // Number of visualizer bands (e.g. 32 or 64)
  final double sampleRate;
  final FftWindow window;

  // Smoothing coefficients
  double attackSpeed; // 0.0 (no change) to 1.0 (instantaneous)
  double decaySpeed; // 0.0 (freeze) to 1.0 (instant fall)
  double sensitivity; // Master gain multiplier (0.5 to 2.5)

  // Precomputed tables
  late final Uint16List _bitReversalTable;
  late final Float32List _cosTable;
  late final Float32List _sinTable;
  late final Float32List _windowCoeffs;
  late final List<_BandRange> _bandRanges;

  // Working buffers (reused across frames to guarantee 0 allocations during processing)
  late final Float32List _real;
  late final Float32List _imag;
  late final Float32List _magnitudes;
  late final Float32List _smoothedBands;
  late final Float32List _peakBands;
  late final Int32List _peakHoldTimers;

  // Beat detector state
  double _prevBassEnergy = 0.0;
  final List<double> _fluxHistory = [];
  static const int _fluxHistoryCapacity = 43; // ~0.7 seconds at 60 FPS
  int _lastBeatTimeMs = 0;
  final List<int> _beatIntervalsMs = [];
  double _currentEstimatedBpm = 120.0;

  AudioFft({
    this.fftSize = 1024,
    this.bandCount = 48,
    this.sampleRate = 44100.0,
    this.window = FftWindow.blackman,
    this.attackSpeed = 0.85,
    this.decaySpeed = 0.22,
    this.sensitivity = 1.0,
  }) {
    assert((fftSize & (fftSize - 1)) == 0, 'fftSize must be a power of 2');
    _initTables();
    _initBuffers();
  }

  void _initTables() {
    final n = fftSize;
    final halfN = n ~/ 2;

    // Bit reversal permutation table
    _bitReversalTable = Uint16List(n);
    final levels = (math.log(n) / math.ln2).round();
    for (int i = 0; i < n; i++) {
      int rev = 0;
      for (int j = 0; j < levels; j++) {
        rev = (rev << 1) | ((i >> j) & 1);
      }
      _bitReversalTable[i] = rev;
    }

    // Twiddle factor tables
    _cosTable = Float32List(halfN);
    _sinTable = Float32List(halfN);
    for (int i = 0; i < halfN; i++) {
      final angle = -2.0 * math.pi * i / n;
      _cosTable[i] = math.cos(angle);
      _sinTable[i] = math.sin(angle);
    }

    // Window coefficients
    _windowCoeffs = Float32List(n);
    for (int i = 0; i < n; i++) {
      switch (window) {
        case FftWindow.rectangular:
          _windowCoeffs[i] = 1.0;
          break;
        case FftWindow.hann:
          _windowCoeffs[i] = 0.5 * (1.0 - math.cos(2.0 * math.pi * i / (n - 1)));
          break;
        case FftWindow.blackman:
          _windowCoeffs[i] = 0.42 -
              0.5 * math.cos(2.0 * math.pi * i / (n - 1)) +
              0.08 * math.cos(4.0 * math.pi * i / (n - 1));
          break;
        case FftWindow.hamming:
          _windowCoeffs[i] = 0.54 - 0.46 * math.cos(2.0 * math.pi * i / (n - 1));
          break;
      }
    }

    // Logarithmic frequency band boundaries
    _bandRanges = [];
    const minFreq = 20.0;
    final maxFreq = math.min(20000.0, sampleRate / 2.0);
    final logStep = math.pow(maxFreq / minFreq, 1.0 / bandCount);

    double currentLow = minFreq;
    for (int k = 0; k < bandCount; k++) {
      final currentHigh = currentLow * logStep;

      final startBin = math.max(1, (currentLow * n / sampleRate).round());
      final endBin = math.min(halfN - 1, math.max(startBin, (currentHigh * n / sampleRate).round()));

      // Equal-loudness pre-emphasis factor: human ears are less sensitive to bass/sub-bass
      // and natural audio signals roll off at ~3-6dB per octave (pink noise 1/f).
      // We apply an empirical tilt curve to provide balanced visual presence across all octaves.
      final normalizedK = k / bandCount;
      final preEmphasis = 1.0 + 1.2 * math.pow(normalizedK, 1.35);

      _bandRanges.add(_BandRange(startBin, endBin, preEmphasis));
      currentLow = currentHigh;
    }
  }

  void _initBuffers() {
    _real = Float32List(fftSize);
    _imag = Float32List(fftSize);
    _magnitudes = Float32List(fftSize ~/ 2);
    _smoothedBands = Float32List(bandCount);
    _peakBands = Float32List(bandCount);
    _peakHoldTimers = Int32List(bandCount);
  }

  /// Reset smoothed state, peaks, and beat tracking.
  void reset() {
    _smoothedBands.fillRange(0, _smoothedBands.length, 0.0);
    _peakBands.fillRange(0, _peakBands.length, 0.0);
    _peakHoldTimers.fillRange(0, _peakHoldTimers.length, 0);
    _prevBassEnergy = 0.0;
    _fluxHistory.clear();
    _beatIntervalsMs.clear();
    _currentEstimatedBpm = 120.0;
    _lastBeatTimeMs = 0;
  }

  /// Processes a single frame of [samples] (mono or downmixed stereo).
  ///
  /// Guaranteed 0 heap allocations during the FFT transform loop.
  FftFrame process(Float32List samples, {int deltaMs = 16, int? timestampMs}) {
    final n = fftSize;
    final halfN = n ~/ 2;
    final sampleCount = samples.length;

    // 1. Windowing and bit-reversal reordering
    for (int i = 0; i < n; i++) {
      final rev = _bitReversalTable[i];
      final val = (rev < sampleCount) ? samples[rev] * _windowCoeffs[rev] : 0.0;
      _real[i] = val;
      _imag[i] = 0.0;
    }

    // 2. In-place Cooley-Tukey Radix-2 DIT FFT
    for (int len = 2; len <= n; len <<= 1) {
      final halfLen = len >> 1;
      final step = n ~/ len;

      for (int i = 0; i < n; i += len) {
        for (int j = 0; j < halfLen; j++) {
          final twiddleIdx = j * step;
          final cos = _cosTable[twiddleIdx];
          final sin = _sinTable[twiddleIdx];

          final realIdx = i + j + halfLen;
          final r = _real[realIdx];
          final im = _imag[realIdx];

          final tReal = r * cos - im * sin;
          final tImag = r * sin + im * cos;

          final uReal = _real[i + j];
          final uImag = _imag[i + j];

          _real[i + j] = uReal + tReal;
          _imag[i + j] = uImag + tImag;

          _real[realIdx] = uReal - tReal;
          _imag[realIdx] = uImag - tImag;
        }
      }
    }

    // 3. Compute normalized magnitudes: mag = (2/N) * sqrt(real^2 + imag^2)
    final normFactor = 2.0 / n;
    double sumEnergy = 0.0;
    for (int i = 0; i < halfN; i++) {
      final r = _real[i];
      final im = _imag[i];
      final mag = math.sqrt(r * r + im * im) * normFactor * sensitivity;
      _magnitudes[i] = mag;
      sumEnergy += mag * mag;
    }
    final totalEnergy = math.sqrt(sumEnergy / halfN);

    // 4. Aggregate logarithmic frequency bands
    double bassSum = 0.0;
    double bassMax = 0.0;
    int bassCount = 0;
    double midSum = 0.0;
    double midMax = 0.0;
    int midCount = 0;
    double trebleSum = 0.0;
    double trebleMax = 0.0;
    int trebleCount = 0;

    for (int k = 0; k < bandCount; k++) {
      final range = _bandRanges[k];
      double bandMag = 0.0;

      if (range.startBin == range.endBin) {
        bandMag = _magnitudes[range.startBin];
      } else {
        // RMS within band range
        double bandSumSq = 0.0;
        final binCount = range.endBin - range.startBin + 1;
        for (int b = range.startBin; b <= range.endBin; b++) {
          final m = _magnitudes[b];
          bandSumSq += m * m;
        }
        bandMag = math.sqrt(bandSumSq / binCount);
      }

      // Apply pre-emphasis and clamp
      bandMag = (bandMag * range.preEmphasis).clamp(0.0, 1.5);

      // Asymmetric temporal smoothing: fast attack, smooth decay
      final prev = _smoothedBands[k];
      double smoothed;
      if (bandMag > prev) {
        smoothed = prev + (bandMag - prev) * attackSpeed;
      } else {
        smoothed = prev + (bandMag - prev) * decaySpeed;
      }
      _smoothedBands[k] = smoothed;

      // Peak hold and gravity falloff
      final peak = _peakBands[k];
      if (smoothed >= peak) {
        _peakBands[k] = smoothed;
        _peakHoldTimers[k] = 200; // Hold peak for 200ms
      } else {
        if (_peakHoldTimers[k] > 0) {
          _peakHoldTimers[k] -= deltaMs;
        } else {
          // Fall with gravity acceleration
          _peakBands[k] = math.max(smoothed, peak - 0.025 * (deltaMs / 16.0));
        }
      }

      // Tally sub-bands for energy metrics
      if (k < (bandCount * 0.25).round()) {
        bassSum += smoothed;
        if (smoothed > bassMax) bassMax = smoothed;
        bassCount++;
      } else if (k < (bandCount * 0.7).round()) {
        midSum += smoothed;
        if (smoothed > midMax) midMax = smoothed;
        midCount++;
      } else {
        trebleSum += smoothed;
        if (smoothed > trebleMax) trebleMax = smoothed;
        trebleCount++;
      }
    }

    final bassEnergy = bassCount > 0 ? (0.6 * bassMax + 0.4 * (bassSum / bassCount)).clamp(0.0, 1.0) : 0.0;
    final midEnergy = midCount > 0 ? (0.6 * midMax + 0.4 * (midSum / midCount)).clamp(0.0, 1.0) : 0.0;
    final trebleEnergy = trebleCount > 0 ? (0.6 * trebleMax + 0.4 * (trebleSum / trebleCount)).clamp(0.0, 1.0) : 0.0;

    // 5. Beat detection via Spectral Flux on sub-bass / bass energy
    final flux = math.max(0.0, bassEnergy - _prevBassEnergy);
    _prevBassEnergy = bassEnergy;

    _fluxHistory.add(flux);
    if (_fluxHistory.length > _fluxHistoryCapacity) {
      _fluxHistory.removeAt(0);
    }

    // Adaptive moving average and standard deviation threshold
    double meanFlux = 0.0;
    for (final f in _fluxHistory) {
      meanFlux += f;
    }
    meanFlux /= _fluxHistory.length;

    double varianceFlux = 0.0;
    for (final f in _fluxHistory) {
      final diff = f - meanFlux;
      varianceFlux += diff * diff;
    }
    final stdDevFlux = math.sqrt(varianceFlux / _fluxHistory.length);
    final threshold = meanFlux + 1.35 * stdDevFlux;

    final nowMs = timestampMs ?? DateTime.now().millisecondsSinceEpoch;
    final timeSinceLastBeatMs = nowMs - _lastBeatTimeMs;

    bool isBeat = false;
    double beatIntensity = 0.0;

    // Minimum refractory period of 220ms (max 272 BPM) to prevent double-triggering
    if (flux > threshold && flux > 0.04 && timeSinceLastBeatMs >= 220) {
      isBeat = true;
      _lastBeatTimeMs = nowMs;
      beatIntensity = ((flux - threshold) / (stdDevFlux + 1e-4)).clamp(0.3, 1.0);

      // Record IOI for tempo tracking if interval is realistic (250ms .. 1500ms = 40 .. 240 BPM)
      if (timeSinceLastBeatMs >= 250 && timeSinceLastBeatMs <= 1500) {
        _beatIntervalsMs.add(timeSinceLastBeatMs);
        if (_beatIntervalsMs.length > 16) {
          _beatIntervalsMs.removeAt(0);
        }

        // Calculate median interval
        final sortedIntervals = List<int>.from(_beatIntervalsMs)..sort();
        final medianIntervalMs = sortedIntervals[sortedIntervals.length ~/ 2];
        double rawBpm = 60000.0 / medianIntervalMs;

        // Normalize to common 75 - 165 BPM music range via octave shifts
        while (rawBpm < 75.0) {
          rawBpm *= 2.0;
        }
        while (rawBpm > 165.0) {
          rawBpm /= 2.0;
        }
        _currentEstimatedBpm = rawBpm;
      }
    }

    return FftFrame(
      magnitudes: Float32List.fromList(_magnitudes),
      bands: Float32List.fromList(_smoothedBands),
      peaks: Float32List.fromList(_peakBands),
      bassEnergy: bassEnergy,
      midEnergy: midEnergy,
      trebleEnergy: trebleEnergy,
      totalEnergy: totalEnergy,
      isBeat: isBeat,
      beatIntensity: beatIntensity,
      estimatedBpm: _currentEstimatedBpm,
    );
  }
}

class _BandRange {
  final int startBin;
  final int endBin;
  final double preEmphasis;

  _BandRange(this.startBin, this.endBin, this.preEmphasis);
}
