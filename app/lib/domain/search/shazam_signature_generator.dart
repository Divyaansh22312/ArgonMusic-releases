import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

class _ShazamPeak {
  final int fftPass;
  final int peakMagnitude;
  final int correctedPeakFreqBin;

  const _ShazamPeak(this.fftPass, this.peakMagnitude, this.correctedPeakFreqBin);
}

/// Pure-Dart acoustic spectral-peak signature encoder for global song recognition.
/// Converts 16 kHz mono signed 16-bit PCM into a compact base64 frequency-constellation
/// signature (`data:audio/vnd.shazam.sig;base64,...`) compatible with Shazam's public
/// discovery recognition endpoint.
class ShazamSignatureGenerator {
  static const int targetSampleRate = 16000;
  static const int _fftSize = 2048;
  static const int _hopSize = 128; // 125 Hz frame rate at 16 kHz
  static const int _halfFft = 1025;

  static const int _band250_520 = 0x60030040;
  static const int _band520_1450 = 0x60030041;
  static const int _band1450_3500 = 0x60030042;
  static const int _band3500_5500 = 0x60030043;

  static final Float64List _hannWindow = _buildHannWindow();
  static final Uint32List _crc32Table = _buildCrc32Table();

  static Float64List _buildHannWindow() {
    final w = Float64List(_fftSize);
    for (int i = 0; i < _fftSize; i++) {
      // Shazam uses a symmetric 2048-point Hann window over N+2 endpoints
      w[i] = 0.5 * (1.0 - math.cos((2.0 * math.pi * (i + 1)) / (_fftSize + 1)));
    }
    return w;
  }

  static Uint32List _buildCrc32Table() {
    final table = Uint32List(256);
    for (int i = 0; i < 256; i++) {
      int c = i;
      for (int k = 0; k < 8; k++) {
        c = (c & 1) != 0 ? (0xEDB88320 ^ (c >>> 1)) : (c >>> 1);
      }
      table[i] = c;
    }
    return table;
  }

  static int _crc32(Uint8List bytes, int start) {
    int crc = 0xFFFFFFFF;
    for (int i = start; i < bytes.length; i++) {
      crc = _crc32Table[(crc ^ bytes[i]) & 0xFF] ^ (crc >>> 8);
    }
    return (crc ^ 0xFFFFFFFF) & 0xFFFFFFFF;
  }

  /// Generates a base64 `data:audio/vnd.shazam.sig;base64,...` URI from 16kHz mono PCM,
  /// or returns `null` if insufficient spectral peaks were found.
  static ({String uri, int sampleMs, int peakCount})? generateFromPcm16k(
    List<int> pcm16k, {
    int sampleRate = targetSampleRate,
  }) {
    final normalizedPcm = sampleRate == targetSampleRate
        ? pcm16k
        : _resampleLinear(pcm16k, sampleRate, targetSampleRate);

    // Cap at 12 seconds max; need at least ~1.2 seconds for a valid signature
    final maxSamples = math.min(normalizedPcm.length, targetSampleRate * 12);
    if (maxSamples < _fftSize + _hopSize * 60) {
      return null;
    }

    final totalPasses = (maxSamples - _fftSize) ~/ _hopSize;
    if (totalPasses < 55) return null;

    // Store ring-like list of FFT magnitude-squared arrays and spread arrays
    final fftOutputs = List<Float64List>.generate(
      totalPasses,
      (_) => Float64List(_halfFft),
    );
    final spreadOutputs = List<Float64List>.generate(
      totalPasses,
      (_) => Float64List(_halfFft),
    );

    final re = Float64List(_fftSize);
    final im = Float64List(_fftSize);

    for (int pass = 0; pass < totalPasses; pass++) {
      final offset = pass * _hopSize;
      for (int i = 0; i < _fftSize; i++) {
        re[i] = normalizedPcm[offset + i] * _hannWindow[i];
        im[i] = 0.0;
      }
      _fftRadix2(re, im);

      final out = fftOutputs[pass];
      const double scale = 1.0 / (1 << 17);
      for (int b = 0; b < _halfFft; b++) {
        final mag2 = (re[b] * re[b] + im[b] * im[b]) * scale;
        out[b] = mag2 < 1e-10 ? 1e-10 : mag2;
      }

      // 1. Local frequency spreading (max over [b, b+1, b+2])
      final spread = spreadOutputs[pass];
      for (int b = 0; b < _halfFft - 2; b++) {
        double m = out[b];
        if (out[b + 1] > m) m = out[b + 1];
        if (out[b + 2] > m) m = out[b + 2];
        spread[b] = m;
      }
      spread[_halfFft - 2] = math.max(out[_halfFft - 2], out[_halfFft - 1]);
      spread[_halfFft - 1] = out[_halfFft - 1];

      // 2. Propagate local maxima backwards into prior spread frames (-2, -4, -7)
      for (final back in const [2, 4, 7]) {
        final targetPass = pass - back;
        if (targetPass < 0) continue;
        final prevSpread = spreadOutputs[targetPass];
        for (int b = 0; b < _halfFft; b++) {
          if (spread[b] > prevSpread[b]) {
            prevSpread[b] = spread[b];
          }
        }
      }
    }

    // 3. Peak detection: compare fft[pass] against spread[pass - 3]
    final Map<int, List<_ShazamPeak>> bandPeaks = {
      _band250_520: <_ShazamPeak>[],
      _band520_1450: <_ShazamPeak>[],
      _band1450_3500: <_ShazamPeak>[],
      _band3500_5500: <_ShazamPeak>[],
    };

    int totalPeakCount = 0;
    const double minPeakPower = 1.0 / 64.0;

    for (int pass = 46; pass < totalPasses - 4; pass++) {
      final fft = fftOutputs[pass];
      final prevSpread = spreadOutputs[pass - 3];

      for (int bin = 10; bin < 1015; bin++) {
        final mag = fft[bin];
        if (mag <= minPeakPower) continue;
        if (mag <= prevSpread[bin - 1] ||
            mag <= prevSpread[bin] ||
            mag <= prevSpread[bin + 1]) {
          continue;
        }

        // Parabolic peak interpolation in log-magnitude space
        final magBefore = math.log(math.max(minPeakPower, fft[bin - 1])) * 1477.3 + 6144.0;
        final magCenter = math.log(math.max(minPeakPower, mag)) * 1477.3 + 6144.0;
        final magAfter = math.log(math.max(minPeakPower, fft[bin + 1])) * 1477.3 + 6144.0;

        final variation1 = magCenter * 2.0 - magBefore - magAfter;
        if (variation1 <= 0.0) continue;
        final variation2 = (magAfter - magBefore) * 32.0 / variation1;
        final correctedBin = (bin * 64 + variation2).round();
        if (correctedBin <= 0 || correctedBin > 65535) continue;

        final freqHz = correctedBin * (targetSampleRate / 2.0 / 1024.0 / 64.0);
        final int? band;
        if (freqHz >= 250.0 && freqHz < 520.0) {
          band = _band250_520;
        } else if (freqHz >= 520.0 && freqHz < 1450.0) {
          band = _band520_1450;
        } else if (freqHz >= 1450.0 && freqHz < 3500.0) {
          band = _band1450_3500;
        } else if (freqHz >= 3500.0 && freqHz <= 5500.0) {
          band = _band3500_5500;
        } else {
          band = null;
        }

        if (band != null) {
          final peakMagInt = magCenter.round().clamp(0, 65535);
          bandPeaks[band]!.add(_ShazamPeak(pass, peakMagInt, correctedBin));
          totalPeakCount++;
        }
      }
    }

    if (totalPeakCount < 12) return null;

    // 4. Serialize TLV band streams
    final contentsBuilder = BytesBuilder(copy: false);
    for (final bandId in const [_band250_520, _band520_1450, _band1450_3500, _band3500_5500]) {
      final peaks = bandPeaks[bandId]!;
      if (peaks.isEmpty) continue;

      final bandBuf = BytesBuilder(copy: false);
      int prevPass = 0;
      for (final p in peaks) {
        int delta = p.fftPass - prevPass;
        if (delta >= 255) {
          bandBuf.addByte(0xFF);
          bandBuf.add(_u32le(p.fftPass));
          prevPass = p.fftPass;
          delta = 0;
        }
        bandBuf.addByte(delta & 0xFF);
        bandBuf.add(_u16le(p.peakMagnitude));
        bandBuf.add(_u16le(p.correctedPeakFreqBin));
        prevPass = p.fftPass;
      }

      final rawBandBytes = bandBuf.takeBytes();
      contentsBuilder.add(_u32le(bandId));
      contentsBuilder.add(_u32le(rawBandBytes.length));
      contentsBuilder.add(rawBandBytes);
      final pad = (4 - (rawBandBytes.length % 4)) % 4;
      for (int i = 0; i < pad; i++) {
        contentsBuilder.addByte(0);
      }
    }

    final innerBytes = contentsBuilder.takeBytes();
    final bodyBuilder = BytesBuilder(copy: false);
    bodyBuilder.add(_u32le(0x40000000));
    bodyBuilder.add(_u32le(innerBytes.length + 8));
    bodyBuilder.add(innerBytes);
    final bodyBytes = bodyBuilder.takeBytes();

    final totalLen = 48 + bodyBytes.length;
    final out = Uint8List(totalLen);
    final bd = ByteData.sublistView(out);

    bd.setUint32(0, 0xCAFE2580, Endian.little); // magic1
    bd.setUint32(4, 0, Endian.little); // CRC32 placeholder
    bd.setUint32(8, totalLen - 48, Endian.little); // sizeMinusHeader
    bd.setUint32(12, 0x94119C00, Endian.little); // magic2
    bd.setUint32(16, 0, Endian.little);
    bd.setUint32(20, 0, Endian.little);
    bd.setUint32(24, 0, Endian.little);
    bd.setUint32(28, 3 << 27, Endian.little); // 16kHz = code 3
    bd.setUint32(32, 0, Endian.little);
    bd.setUint32(36, 0, Endian.little);
    bd.setUint32(40, maxSamples + (targetSampleRate * 0.24).round(), Endian.little);
    bd.setUint32(44, 15 << 19, Endian.little);

    out.setRange(48, totalLen, bodyBytes);
    final crc = _crc32(out, 8);
    bd.setUint32(4, crc, Endian.little);

    final sampleMs = ((maxSamples * 1000) / targetSampleRate).round();
    final b64 = base64Encode(out);
    return (
      uri: 'data:audio/vnd.shazam.sig;base64,$b64',
      sampleMs: sampleMs,
      peakCount: totalPeakCount,
    );
  }

  static Uint8List _u32le(int v) {
    final b = Uint8List(4);
    ByteData.sublistView(b).setUint32(0, v & 0xFFFFFFFF, Endian.little);
    return b;
  }

  static Uint8List _u16le(int v) {
    final b = Uint8List(2);
    ByteData.sublistView(b).setUint16(0, v & 0xFFFF, Endian.little);
    return b;
  }

  static List<int> _resampleLinear(List<int> input, int srcRate, int dstRate) {
    if (input.isEmpty || srcRate <= 0 || dstRate <= 0 || srcRate == dstRate) {
      return input;
    }
    final outLen = ((input.length * dstRate) / srcRate).round();
    final out = List<int>.filled(outLen, 0);
    final ratio = srcRate / dstRate;
    for (int i = 0; i < outLen; i++) {
      final pos = i * ratio;
      final idx = pos.floor();
      final frac = pos - idx;
      final s0 = input[idx.clamp(0, input.length - 1)];
      final s1 = input[(idx + 1).clamp(0, input.length - 1)];
      out[i] = (s0 + (s1 - s0) * frac).round();
    }
    return out;
  }

  /// In-place iterative Cooley-Tukey radix-2 FFT (length must be power of 2).
  static void _fftRadix2(Float64List re, Float64List im) {
    final n = re.length;
    int j = 0;
    for (int i = 1; i < n; i++) {
      int bit = n >> 1;
      for (; (j & bit) != 0; bit >>= 1) {
        j ^= bit;
      }
      j ^= bit;
      if (i < j) {
        final tr = re[i];
        re[i] = re[j];
        re[j] = tr;
        final ti = im[i];
        im[i] = im[j];
        im[j] = ti;
      }
    }

    for (int len = 2; len <= n; len <<= 1) {
      final halfLen = len >> 1;
      final ang = -2.0 * math.pi / len;
      final wLenRe = math.cos(ang);
      final wLenIm = math.sin(ang);
      for (int i = 0; i < n; i += len) {
        double wRe = 1.0;
        double wIm = 0.0;
        for (int k = 0; k < halfLen; k++) {
          final uRe = re[i + k];
          final uIm = im[i + k];
          final vRe = re[i + k + halfLen] * wRe - im[i + k + halfLen] * wIm;
          final vIm = re[i + k + halfLen] * wIm + im[i + k + halfLen] * wRe;
          re[i + k] = uRe + vRe;
          im[i + k] = uIm + vIm;
          re[i + k + halfLen] = uRe - vRe;
          im[i + k + halfLen] = uIm - vIm;
          final nextWRe = wRe * wLenRe - wIm * wLenIm;
          wIm = wRe * wLenIm + wIm * wLenRe;
          wRe = nextWRe;
        }
      }
    }
  }
}
