import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../core/settings/app_settings.dart';
import '../../../core/theme/argon_theme.dart';

/// Visual 2x2 Progress Bar style selector matching the Glow / Wave / Plain / Squiggle
/// preview grid with live vector previews.
class ProgressBarStylePicker extends StatelessWidget {
  const ProgressBarStylePicker({super.key});

  static const _items = [
    (id: 'glow', label: 'Glow'),
    (id: 'wave', label: 'Wave'),
    (id: 'plain', label: 'Plain'),
    (id: 'squiggle', label: 'Squiggle'),
  ];

  @override
  Widget build(BuildContext context) {
    final theme = ArgonTheme.of(context);
    final settings = AppSettings();

    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) {
        final selected = settings.progressBarStyle;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: theme.surfaceCard,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: theme.borderSubtle),
                  ),
                  child: Icon(Icons.linear_scale_rounded, color: theme.textPrimary, size: 18),
                ),
                const SizedBox(width: 10),
                Text(
                  'Progress Bar',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: theme.textPrimary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: _items.length,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                crossAxisSpacing: 12,
                mainAxisSpacing: 12,
                childAspectRatio: 1.75,
              ),
              itemBuilder: (context, index) {
                final item = _items[index];
                final isSelected = selected == item.id;
                return GestureDetector(
                  key: Key('progress_bar_style_${item.id}'),
                  onTap: () {
                    if (settings.hapticsEnabled) {
                      HapticFeedback.selectionClick();
                    }
                    settings.setProgressBarStyle(item.id);
                  },
                  child: Column(
                    children: [
                      Expanded(
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 180),
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                theme.surfaceElevated.withValues(alpha: 0.9),
                                theme.surfaceCard.withValues(alpha: 0.95),
                              ],
                            ),
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(
                              color: isSelected
                                  ? theme.textPrimary
                                  : theme.borderSubtle,
                              width: isSelected ? 2.2 : 1.0,
                            ),
                          ),
                          child: Center(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 14),
                              child: CustomPaint(
                                size: const Size(double.infinity, 26),
                                painter: _ProgressPreviewPainter(
                                  styleId: item.id,
                                  accent: theme.accent,
                                  inactive: theme.textMuted.withValues(alpha: 0.32),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        item.label,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: isSelected ? FontWeight.w800 : FontWeight.w500,
                          color: isSelected ? theme.textPrimary : theme.textSecondary,
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ],
        );
      },
    );
  }
}

class _ProgressPreviewPainter extends CustomPainter {
  final String styleId;
  final Color accent;
  final Color inactive;

  const _ProgressPreviewPainter({
    required this.styleId,
    required this.accent,
    required this.inactive,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final cy = size.height / 2;
    final splitX = size.width * 0.62;

    final inactivePaint = Paint()
      ..color = inactive
      ..strokeWidth = styleId == 'plain' ? 5.5 : 3.2
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    canvas.drawLine(Offset(splitX, cy), Offset(size.width, cy), inactivePaint);

    if (styleId == 'glow') {
      final glowPaint = Paint()
        ..color = accent.withValues(alpha: 0.45)
        ..strokeWidth = 9
        ..strokeCap = StrokeCap.round
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6);
      canvas.drawLine(Offset(0, cy), Offset(splitX, cy), glowPaint);

      final barPaint = Paint()
        ..shader = LinearGradient(
          colors: [accent, Colors.white],
        ).createShader(Rect.fromLTRB(0, cy - 3, splitX, cy + 3))
        ..strokeWidth = 4.2
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(Offset(0, cy), Offset(splitX, cy), barPaint);
    } else if (styleId == 'wave') {
      final wavePath = Path()..moveTo(size.width * 0.10, cy);
      wavePath.quadraticBezierTo(size.width * 0.28, cy - 11, size.width * 0.48, cy);
      wavePath.close();
      canvas.drawPath(
        wavePath,
        Paint()..color = accent.withValues(alpha: 0.45),
      );
      final wavePath2 = Path()..moveTo(size.width * 0.24, cy);
      wavePath2.quadraticBezierTo(size.width * 0.39, cy - 8, size.width * 0.52, cy);
      wavePath2.close();
      canvas.drawPath(
        wavePath2,
        Paint()..color = Color.lerp(accent, Colors.white, 0.45)!.withValues(alpha: 0.72),
      );
      canvas.drawLine(
        Offset(0, cy),
        Offset(splitX, cy),
        Paint()
          ..color = accent
          ..strokeWidth = 3.4
          ..strokeCap = StrokeCap.round,
      );
      canvas.drawCircle(
        Offset(splitX, cy),
        8,
        Paint()
          ..color = Colors.white.withValues(alpha: 0.28)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
      );
      canvas.drawCircle(Offset(splitX, cy), 5.2, Paint()..color = Colors.white);
      canvas.drawCircle(Offset(splitX, cy), 3.0, Paint()..color = accent);
    } else if (styleId == 'squiggle') {
      final path = Path();
      const steps = 40;
      for (int i = 0; i <= steps; i++) {
        final t = i / steps;
        final x = t * (splitX - 6);
        final y = cy + math.sin(t * math.pi * 5.0) * 4.5;
        if (i == 0) {
          path.moveTo(x, y);
        } else {
          path.lineTo(x, y);
        }
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = Color.lerp(accent, Colors.white, 0.35)!
          ..strokeWidth = 3.2
          ..strokeCap = StrokeCap.round
          ..style = PaintingStyle.stroke,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset(splitX, cy), width: 3.4, height: 15),
          const Radius.circular(2),
        ),
        Paint()..color = accent,
      );
    } else {
      // Plain
      canvas.drawLine(
        Offset(0, cy),
        Offset(splitX, cy),
        Paint()
          ..color = accent
          ..strokeWidth = 5.5
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _ProgressPreviewPainter oldDelegate) =>
      oldDelegate.styleId != styleId || oldDelegate.accent != accent;
}
