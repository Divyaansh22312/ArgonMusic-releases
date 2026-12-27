import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/material.dart';

/// Pure-Dart ISO/IEC 18004 QR Code matrix generator (Versions 1-14, ECC Level L, Byte mode)
/// producing standard camera-scannable QR codes with GF(256) Reed-Solomon error correction,
/// correct ISO 18004 format/version info placement, and zero third-party package dependencies.
class QrMatrixGenerator {
  static List<List<bool>> generate(String data) {
    final bytes = utf8.encode(data);
    final version = _pickVersion(bytes.length);
    final size = 17 + 4 * version;
    final ecInfo = _ecSpecs[version]!;
    final totalDataCodewords = ecInfo.dataCodewords;
    final ecCodewordsPerBlock = ecInfo.ecPerBlock;

    // 1. Encode byte mode bitstream: mode(0100), len(8 or 16 bits), payload, terminator, pad bytes
    final bits = <int>[];
    void pushBits(int val, int count) {
      for (int i = count - 1; i >= 0; i--) {
        bits.add((val >> i) & 1);
      }
    }

    final maxPayloadBytes = totalDataCodewords - (version >= 10 ? 3 : 2);
    final encodedBytes =
        bytes.length <= maxPayloadBytes ? bytes : bytes.sublist(0, maxPayloadBytes);

    pushBits(0x4, 4); // Byte mode
    pushBits(encodedBytes.length, version >= 10 ? 16 : 8);
    for (final b in encodedBytes) {
      pushBits(b, 8);
    }
    final maxBits = totalDataCodewords * 8;
    final termLen = math.min(4, maxBits - bits.length);
    for (int i = 0; i < termLen; i++) {
      bits.add(0);
    }
    while (bits.length % 8 != 0) {
      bits.add(0);
    }
    const padBytes = [0xEC, 0x11];
    int padIdx = 0;
    while (bits.length < maxBits) {
      pushBits(padBytes[padIdx % 2], 8);
      padIdx++;
    }

    final dataCw = List<int>.generate(totalDataCodewords, (i) {
      int v = 0;
      for (int b = 0; b < 8; b++) {
        v = (v << 1) | bits[i * 8 + b];
      }
      return v;
    });

    // 2. Multi-block Reed-Solomon ECC & codeword interleaving
    final blocks = _splitAndEcc(dataCw, ecInfo.blockSizes, ecCodewordsPerBlock);
    final finalStream = <int>[];
    final maxDataLen = blocks.map((b) => b.data.length).reduce(math.max);
    for (int i = 0; i < maxDataLen; i++) {
      for (final b in blocks) {
        if (i < b.data.length) finalStream.add(b.data[i]);
      }
    }
    for (int i = 0; i < ecCodewordsPerBlock; i++) {
      for (final b in blocks) {
        finalStream.add(b.ecc[i]);
      }
    }

    final streamBits = <int>[];
    for (final cw in finalStream) {
      for (int b = 7; b >= 0; b--) {
        streamBits.add((cw >> b) & 1);
      }
    }
    while (streamBits.length < size * size) {
      streamBits.add(0);
    }

    // 3. Build function patterns & reserve format/version modules
    final modules = List.generate(size, (_) => List<bool>.filled(size, false));
    final isFunc = List.generate(size, (_) => List<bool>.filled(size, false));

    void placeFinder(int r0, int c0) {
      for (int r = -1; r <= 7; r++) {
        for (int c = -1; c <= 7; c++) {
          final rr = r0 + r;
          final cc = c0 + c;
          if (rr < 0 || rr >= size || cc < 0 || cc >= size) continue;
          final on = (r >= 0 && r <= 6 && (c == 0 || c == 6)) ||
              (c >= 0 && c <= 6 && (r == 0 || r == 6)) ||
              (r >= 2 && r <= 4 && c >= 2 && c <= 4);
          modules[rr][cc] = on;
          isFunc[rr][cc] = true;
        }
      }
    }

    placeFinder(0, 0);
    placeFinder(0, size - 7);
    placeFinder(size - 7, 0);

    // Alignment patterns (skip corners overlapping finder patterns)
    final aligns = _alignmentCoords[version] ?? const [];
    for (final ar in aligns) {
      for (final ac in aligns) {
        if (isFunc[ar][ac]) continue;
        for (int r = -2; r <= 2; r++) {
          for (int c = -2; c <= 2; c++) {
            final on = r.abs() == 2 || c.abs() == 2 || (r == 0 && c == 0);
            modules[ar + r][ac + c] = on;
            isFunc[ar + r][ac + c] = true;
          }
        }
      }
    }

    // Timing patterns & dark module
    for (int i = 8; i < size - 8; i++) {
      final on = i % 2 == 0;
      if (!isFunc[6][i]) {
        modules[6][i] = on;
        isFunc[6][i] = true;
      }
      if (!isFunc[i][6]) {
        modules[i][6] = on;
        isFunc[i][6] = true;
      }
    }
    modules[size - 8][8] = true;
    isFunc[size - 8][8] = true;

    // Reserve format strips
    for (int i = 0; i < 9; i++) {
      if (i != 6) {
        isFunc[8][i] = true;
        isFunc[i][8] = true;
      }
    }
    for (int i = 0; i < 8; i++) {
      isFunc[8][size - 1 - i] = true;
      isFunc[size - 1 - i][8] = true;
    }
    if (version >= 7) {
      for (int i = 0; i < 6; i++) {
        for (int j = 0; j < 3; j++) {
          isFunc[i][size - 11 + j] = true;
          isFunc[size - 11 + j][i] = true;
        }
      }
    }

    // 4. Place data modules in standard zigzag with Mask Pattern 0 ((r + c) % 2 == 0)
    int bitPos = 0;
    bool upward = true;
    for (int right = size - 1; right >= 1; right -= 2) {
      if (right == 6) right = 5;
      for (int vert = 0; vert < size; vert++) {
        final r = upward ? (size - 1 - vert) : vert;
        for (int dx = 0; dx < 2; dx++) {
          final c = right - dx;
          if (!isFunc[r][c]) {
            bool bit = bitPos < streamBits.length ? streamBits[bitPos++] == 1 : false;
            if ((r + c) % 2 == 0) bit = !bit;
            modules[r][c] = bit;
          }
        }
      }
      upward = !upward;
    }

    // 5. Write ISO/IEC 18004 Format Information for ECC Level L (01) + Mask 0 (000) -> 0x77C4
    // Bit 0 is LSB, Bit 14 is MSB.
    const int formatBits = 0x77C4;
    // First copy around top-left finder:
    // bits 0..5 -> (row=0..5, col=8), bit 6 -> (7,8), bit 7 -> (8,8), bit 8 -> (8,7), bits 9..14 -> (8, 5..0)
    for (int i = 0; i <= 5; i++) {
      modules[i][8] = ((formatBits >> i) & 1) == 1;
    }
    modules[7][8] = ((formatBits >> 6) & 1) == 1;
    modules[8][8] = ((formatBits >> 7) & 1) == 1;
    modules[8][7] = ((formatBits >> 8) & 1) == 1;
    for (int i = 9; i < 15; i++) {
      modules[8][14 - i] = ((formatBits >> i) & 1) == 1;
    }
    // Second copy around top-right & bottom-left finders:
    // bits 0..7 -> (row=8, col=size-1..size-8), bits 8..14 -> (row=size-7..size-1, col=8)
    for (int i = 0; i < 8; i++) {
      modules[8][size - 1 - i] = ((formatBits >> i) & 1) == 1;
    }
    for (int i = 8; i < 15; i++) {
      modules[size - 15 + i][8] = ((formatBits >> i) & 1) == 1;
    }

    // 6. Write ISO/IEC 18004 Version Information if version >= 7
    if (version >= 7) {
      int rem = version;
      for (int i = 0; i < 12; i++) {
        rem = (rem << 1) ^ (((rem >> 11) & 1) * 0x1F25);
      }
      final vBits = (version << 12) | rem;
      for (int i = 0; i < 18; i++) {
        final bit = ((vBits >> i) & 1) == 1;
        final a = size - 11 + (i % 3);
        final b = i ~/ 3;
        modules[b][a] = bit;
        modules[a][b] = bit;
      }
    }

    return modules;
  }

  static int _pickVersion(int byteLen) {
    for (int v = 1; v <= 14; v++) {
      final overhead = v >= 10 ? 3 : 2;
      if (byteLen + overhead <= _ecSpecs[v]!.dataCodewords) return v;
    }
    return 14;
  }

  static List<_RsBlock> _splitAndEcc(List<int> data, List<int> sizes, int ecLen) {
    final result = <_RsBlock>[];
    int offset = 0;
    final gen = _rsGenerator(ecLen);
    for (final s in sizes) {
      final slice = data.sublist(offset, offset + s);
      offset += s;
      final rem = List<int>.filled(ecLen, 0, growable: true);
      for (final b in slice) {
        final factor = b ^ rem[0];
        rem.removeAt(0);
        rem.add(0);
        for (int i = 0; i < ecLen; i++) {
          rem[i] ^= _gfMul(gen[i], factor);
        }
      }
      result.add(_RsBlock(slice, rem));
    }
    return result;
  }

  static List<int> _rsGenerator(int degree) {
    var poly = List<int>.filled(degree, 0);
    poly[degree - 1] = 1;
    int root = 1;
    for (int i = 0; i < degree; i++) {
      for (int j = 0; j < degree; j++) {
        poly[j] = _gfMul(poly[j], root);
        if (j + 1 < degree) poly[j] ^= poly[j + 1];
      }
      root = _gfMul(root, 0x02);
    }
    return poly;
  }

  static int _gfMul(int x, int y) {
    int z = 0;
    for (int i = 7; i >= 0; i--) {
      z = (z << 1) ^ (((z >> 7) & 1) * 0x11D);
      z ^= ((y >> i) & 1) * x;
    }
    return z;
  }

  // ISO/IEC 18004 Table 9 — ECC Level L
  static const Map<int, _QrEcSpec> _ecSpecs = {
    1: _QrEcSpec(19, 7, [19]),
    2: _QrEcSpec(34, 10, [34]),
    3: _QrEcSpec(55, 15, [55]),
    4: _QrEcSpec(80, 20, [80]),
    5: _QrEcSpec(108, 26, [108]),
    6: _QrEcSpec(136, 18, [68, 68]),
    7: _QrEcSpec(156, 20, [78, 78]),
    8: _QrEcSpec(194, 24, [97, 97]),
    9: _QrEcSpec(232, 30, [116, 116]),
    10: _QrEcSpec(274, 18, [68, 68, 69, 69]),
    11: _QrEcSpec(324, 20, [81, 81, 81, 81]),
    12: _QrEcSpec(370, 24, [92, 92, 93, 93]),
    13: _QrEcSpec(428, 26, [107, 107, 107, 107]),
    14: _QrEcSpec(461, 30, [115, 115, 115, 116]),
  };

  static const Map<int, List<int>> _alignmentCoords = {
    1: [],
    2: [6, 18],
    3: [6, 22],
    4: [6, 26],
    5: [6, 30],
    6: [6, 34],
    7: [6, 22, 38],
    8: [6, 24, 42],
    9: [6, 26, 46],
    10: [6, 28, 50],
    11: [6, 30, 54],
    12: [6, 32, 58],
    13: [6, 34, 62],
    14: [6, 26, 46, 66],
  };
}

class _QrEcSpec {
  final int dataCodewords;
  final int ecPerBlock;
  final List<int> blockSizes;
  const _QrEcSpec(this.dataCodewords, this.ecPerBlock, this.blockSizes);
}

class _RsBlock {
  final List<int> data;
  final List<int> ecc;
  const _RsBlock(this.data, this.ecc);
}

/// Crisp custom-painted ISO/IEC 18004 scannable QR code widget with 4-module quiet zone.
class ArgonQrCodeWidget extends StatelessWidget {
  final String data;
  final double size;
  final Color foreground;
  final Color background;
  final BorderRadius borderRadius;

  const ArgonQrCodeWidget({
    super.key,
    required this.data,
    this.size = 140,
    this.foreground = Colors.black,
    this.background = Colors.white,
    this.borderRadius = const BorderRadius.all(Radius.circular(12)),
  });

  @override
  Widget build(BuildContext context) {
    final matrix = QrMatrixGenerator.generate(data);
    final quietZone = (size * 4 / (matrix.length + 8)).clamp(8.0, size * 0.14);
    return ClipRRect(
      borderRadius: borderRadius,
      child: Container(
        width: size,
        height: size,
        color: background,
        padding: EdgeInsets.all(quietZone),
        child: CustomPaint(
          painter: _QrPainter(matrix: matrix, color: foreground),
        ),
      ),
    );
  }
}

class _QrPainter extends CustomPainter {
  final List<List<bool>> matrix;
  final Color color;

  _QrPainter({required this.matrix, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final n = matrix.length;
    if (n == 0) return;
    final cell = size.width / n;
    final paint = Paint()
      ..color = color
      ..isAntiAlias = false;
    for (int r = 0; r < n; r++) {
      for (int c = 0; c < n; c++) {
        if (matrix[r][c]) {
          canvas.drawRect(
            Rect.fromLTWH(c * cell, r * cell, cell + 0.25, cell + 0.25),
            paint,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _QrPainter old) => old.matrix != matrix || old.color != color;
}
