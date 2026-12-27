/// Dithering algorithms for precision bit-depth reduction
enum DitherType {
  none(
    'None (Truncation)',
    'Direct sample truncation. Produces harmonic distortion and correlated quantization error on low-level signals.',
  ),
  tpdf(
    'TPDF (Triangular Dither)',
    'Standard linear triangular dither. Completely removes harmonic distortion, converting quantization error into benign white noise floor.',
  ),
  noiseShaped(
    'Noise-Shaped Psychoacoustic Dither',
    'Advanced psychoacoustically shaped dither. Shifts quantization noise into ultrasonic frequencies (>15 kHz) where human ear sensitivity is minimal.',
  );

  final String label;
  final String description;
  const DitherType(this.label, this.description);
}

/// Sinc interpolation quality profiles for rubato resampler
enum ResamplerQuality {
  fast('Fast (32 taps)', 'Minimal CPU load, ~110 dB stopband attenuation'),
  studioHigh('Studio Sinc (64 taps f64)', 'Reference studio quality, >140 dB SNR and stopband attenuation'),
  ultraMastering('Ultra Mastering (128 taps f64)', 'Extreme precision polyphase sinc with >160 dB dynamic range');

  final String label;
  final String description;
  const ResamplerQuality(this.label, this.description);
}

/// Audio buffer latency and period size
enum BufferLatencyMode {
  ultraLow('Ultra-Low (256 frames / ~5.3 ms)', 256),
  balanced('Balanced (512 frames / ~10.7 ms)', 512),
  safe('Safe (1024 frames / ~21.3 ms)', 1024),
  conservative('Conservative (2048 frames / ~42.6 ms)', 2048);

  final String label;
  final int frames;
  const BufferLatencyMode(this.label, this.frames);
}

/// Extended Audio Quality Lab test metrics and pass/fail thresholds
class QualityLabResult {
  final double thdPlusNDb;
  final bool thdPlusNPass;
  final double snrDb;
  final bool snrPass;
  final double frequencyResponseDeviationDb;
  final bool frequencyResponsePass;
  final double channelBalanceCorrelation;
  final bool channelBalancePass;
  final int underrunsDetected;
  final bool underrunsPass;
  final double jitterPicoseconds;
  final bool jitterPass;
  final bool overallVerdict;
  final DateTime timestamp;
  final String testSignal;

  const QualityLabResult({
    required this.thdPlusNDb,
    required this.thdPlusNPass,
    required this.snrDb,
    required this.snrPass,
    required this.frequencyResponseDeviationDb,
    required this.frequencyResponsePass,
    required this.channelBalanceCorrelation,
    required this.channelBalancePass,
    required this.underrunsDetected,
    required this.underrunsPass,
    required this.jitterPicoseconds,
    required this.jitterPass,
    required this.overallVerdict,
    required this.timestamp,
    required this.testSignal,
  });

  /// Runs test analysis with rigorous audiophile thresholds:
  /// - THD+N < -110 dBFS
  /// - SNR > 115 dB
  /// - Frequency response deviation < 0.15 dB
  /// - Channel balance > 0.999
  /// - Underruns == 0
  /// - Jitter < 10 ps
  factory QualityLabResult.evaluate({
    required double thdPlusNDb,
    required double snrDb,
    required double freqDevDb,
    required double correlation,
    required int underruns,
    required double jitterPs,
    String testSignal = '1 kHz 0 dBFS Sine + 20Hz-20kHz Log Multi-Tone Sweep',
  }) {
    final thdPass = thdPlusNDb <= -110.0;
    final snrPass = snrDb >= 115.0;
    final freqPass = freqDevDb <= 0.15;
    final balancePass = correlation >= 0.999;
    final underPass = underruns == 0;
    final jitterPass = jitterPs <= 10.0;
    final verdict = thdPass && snrPass && freqPass && balancePass && underPass && jitterPass;

    return QualityLabResult(
      thdPlusNDb: thdPlusNDb,
      thdPlusNPass: thdPass,
      snrDb: snrDb,
      snrPass: snrPass,
      frequencyResponseDeviationDb: freqDevDb,
      frequencyResponsePass: freqPass,
      channelBalanceCorrelation: correlation,
      channelBalancePass: balancePass,
      underrunsDetected: underruns,
      underrunsPass: underPass,
      jitterPicoseconds: jitterPs,
      jitterPass: jitterPass,
      overallVerdict: verdict,
      timestamp: DateTime.now(),
      testSignal: testSignal,
    );
  }

  Map<String, dynamic> toJson() => {
        'thdPlusNDb': thdPlusNDb,
        'thdPlusNPass': thdPlusNPass,
        'snrDb': snrDb,
        'snrPass': snrPass,
        'frequencyResponseDeviationDb': frequencyResponseDeviationDb,
        'frequencyResponsePass': frequencyResponsePass,
        'channelBalanceCorrelation': channelBalanceCorrelation,
        'channelBalancePass': channelBalancePass,
        'underrunsDetected': underrunsDetected,
        'underrunsPass': underrunsPass,
        'jitterPicoseconds': jitterPicoseconds,
        'jitterPass': jitterPass,
        'overallVerdict': overallVerdict,
        'timestamp': timestamp.toIso8601String(),
        'testSignal': testSignal,
      };

  factory QualityLabResult.fromJson(Map<String, dynamic> json) {
    return QualityLabResult(
      thdPlusNDb: (json['thdPlusNDb'] as num).toDouble(),
      thdPlusNPass: json['thdPlusNPass'] as bool,
      snrDb: (json['snrDb'] as num).toDouble(),
      snrPass: json['snrPass'] as bool,
      frequencyResponseDeviationDb: (json['frequencyResponseDeviationDb'] as num).toDouble(),
      frequencyResponsePass: json['frequencyResponsePass'] as bool,
      channelBalanceCorrelation: (json['channelBalanceCorrelation'] as num).toDouble(),
      channelBalancePass: json['channelBalancePass'] as bool,
      underrunsDetected: json['underrunsDetected'] as int,
      underrunsPass: json['underrunsPass'] as bool,
      jitterPicoseconds: (json['jitterPicoseconds'] as num).toDouble(),
      jitterPass: json['jitterPass'] as bool,
      overallVerdict: json['overallVerdict'] as bool,
      timestamp: DateTime.tryParse(json['timestamp'] as String? ?? '') ?? DateTime.now(),
      testSignal: json['testSignal'] as String? ?? '',
    );
  }
}
