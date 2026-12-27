import 'package:flutter/material.dart';
import '../theme/argon_colors.dart';
import '../utils/qr_matrix.dart' as iso_qr;

/// ISO/IEC 18004 camera-scannable QR Code Widget (Versions 1-14, up to 458 bytes,
/// proper 4-module quiet zone & crisp square modules).
class ArgonQrCode extends StatelessWidget {
  final String data;
  final double size;
  final Color foregroundColor;
  final Color backgroundColor;
  final Widget? centerWidget;

  const ArgonQrCode({
    super.key,
    required this.data,
    this.size = 200,
    this.foregroundColor = Colors.black,
    this.backgroundColor = Colors.white,
    this.centerWidget,
  });

  @override
  Widget build(BuildContext context) {
    final matrix = iso_qr.QrMatrixGenerator.generate(data);
    final quietZone = (size * 4 / (matrix.length + 8)).clamp(8.0, size * 0.14);

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(14),
      ),
      padding: EdgeInsets.all(quietZone),
      child: Stack(
        alignment: Alignment.center,
        children: [
          CustomPaint(
            size: Size.infinite,
            painter: _ArgonQrPainter(matrix: matrix, color: foregroundColor),
          ),
          if (centerWidget != null)
            Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: ArgonColors.surfaceElevated,
                shape: BoxShape.circle,
                border: Border.all(color: ArgonColors.borderSubtle, width: 2),
              ),
              child: centerWidget,
            ),
        ],
      ),
    );
  }
}

class _ArgonQrPainter extends CustomPainter {
  final List<List<bool>> matrix;
  final Color color;

  _ArgonQrPainter({required this.matrix, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    if (matrix.isEmpty) return;
    final moduleCount = matrix.length;
    final moduleSize = size.width / moduleCount;

    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.fill
      ..isAntiAlias = false;

    for (int r = 0; r < moduleCount; r++) {
      for (int c = 0; c < moduleCount; c++) {
        if (matrix[r][c]) {
          canvas.drawRect(
            Rect.fromLTWH(
              c * moduleSize,
              r * moduleSize,
              moduleSize + 0.25,
              moduleSize + 0.25,
            ),
            paint,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _ArgonQrPainter oldDelegate) {
    return oldDelegate.color != color || oldDelegate.matrix != matrix;
  }
}

/// Compatibility alias forwarding to the ISO/IEC 18004 QR matrix generator.
class QrMatrixGenerator {
  static List<List<bool>> generate(String text) =>
      iso_qr.QrMatrixGenerator.generate(text);
}
