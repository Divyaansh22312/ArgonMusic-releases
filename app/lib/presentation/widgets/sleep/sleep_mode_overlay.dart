import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../../core/theme/argon_colors.dart';
import '../../../core/theme/argon_typography.dart';
import '../../../core/widgets/glass_container.dart';
import '../../../core/widgets/argon_motion_widgets.dart';
import '../../controllers/player_controller.dart';

class SleepModeOverlay extends StatelessWidget {
  final PlayerController controller;
  final VoidCallback onClose;

  const SleepModeOverlay({
    super.key,
    required this.controller,
    required this.onClose,
  });

  static Future<void> show(BuildContext context, PlayerController controller) {
    return showGeneralDialog(
      context: context,
      barrierDismissible: true,
      barrierLabel: "Sleep Mode",
      barrierColor: Colors.black.withValues(alpha: 0.95),
      transitionDuration: const Duration(milliseconds: 350),
      transitionBuilder: (context, anim1, anim2, child) {
        return FadeTransition(
          opacity: CurvedAnimation(parent: anim1, curve: Curves.easeOut),
          child: child,
        );
      },
      pageBuilder: (context, _, _) {
        return Scaffold(
          backgroundColor: Colors.black,
          body: SleepModeOverlay(
            controller: controller,
            onClose: () => Navigator.of(context).pop(),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final sleepTimer = controller.sleepTimer;
        final track = controller.currentTrack;

        return Stack(
          children: [
            // 1. Subtle Deep Space Ambient Glow
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: Alignment.center,
                    radius: 0.9,
                    colors: [
                      sleepTimer.isFading
                          ? ArgonColors.argonViolet.withValues(alpha: 0.08)
                          : ArgonColors.argonCyan.withValues(alpha: 0.05),
                      Colors.black,
                    ],
                  ),
                ),
              ),
            ),

            // 2. Main Content Canvas
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
                child: Column(
                  children: [
                    // Top Bar: Dismiss / Minimize + Header Tag
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        PressableScale(
                          onPressed: onClose,
                          child: Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.06),
                              shape: BoxShape.circle,
                              border: Border.all(color: ArgonColors.borderSubtle),
                            ),
                            child: const Icon(Icons.close_rounded, size: 22, color: Colors.white70),
                          ),
                        ),
                        Row(
                          children: [
                            Icon(
                              Icons.bedtime_rounded,
                              size: 16,
                              color: sleepTimer.isFading ? Colors.amberAccent : ArgonColors.argonCyan,
                            ),
                            const SizedBox(width: 8),
                            const Text(
                              "SLEEP MODE",
                              style: TextStyle(
                                fontSize: 11,
                                letterSpacing: 1.5,
                                fontWeight: FontWeight.bold,
                                color: ArgonColors.textMuted,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(width: 42), // Balance layout
                      ],
                    ),

                    const Spacer(flex: 2),

                    // 3. Central Circular Countdown Ring
                    Center(
                      child: SizedBox(
                        width: 260,
                        height: 260,
                        child: CustomPaint(
                          painter: _SleepCountdownRingPainter(
                            progress: sleepTimer.isActive ? sleepTimer.progressFraction : 0.0,
                            isFading: sleepTimer.isFading,
                          ),
                          child: Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  sleepTimer.formattedRemaining,
                                  style: const TextStyle(
                                    fontFamily: ArgonTypography.fontFamily,
                                    fontSize: 48,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: -1.0,
                                    color: Colors.white,
                                    shadows: [
                                      Shadow(color: ArgonColors.argonCyan, blurRadius: 20),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  sleepTimer.statusDescription,
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: sleepTimer.isFading ? Colors.amberAccent : ArgonColors.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),

                    const SizedBox(height: 28),

                    // 4. Now Playing Info
                    if (track != null) ...[
                      Text(
                        track.title,
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        "${track.artistName} • ${track.albumName}",
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13,
                          color: ArgonColors.textMuted,
                        ),
                      ),
                    ],

                    const Spacer(flex: 3),

                    // 5. Quick Controls: [+5m extend], [Fade Now], [Cancel]
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        PressableScale(
                          onPressed: sleepTimer.extend5Minutes,
                          child: GlassContainer(
                            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                            borderRadius: BorderRadius.circular(24),
                            child: const Row(
                              children: [
                                Icon(Icons.add_rounded, size: 18, color: ArgonColors.argonCyan),
                                SizedBox(width: 6),
                                Text("+5 Min", style: TextStyle(fontWeight: FontWeight.bold, color: Colors.white)),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 14),
                        if (sleepTimer.isActive && !sleepTimer.isFading) ...[
                          PressableScale(
                            onPressed: sleepTimer.triggerFadeNow,
                            child: GlassContainer(
                              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                              borderRadius: BorderRadius.circular(24),
                              child: const Row(
                                children: [
                                  Icon(Icons.volume_down_rounded, size: 18, color: Colors.amberAccent),
                                  SizedBox(width: 6),
                                  Text("Fade Now", style: TextStyle(fontWeight: FontWeight.bold, color: Colors.white)),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(width: 14),
                        ],
                        PressableScale(
                          onPressed: () {
                            sleepTimer.cancel();
                            onClose();
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.08),
                              borderRadius: BorderRadius.circular(24),
                              border: Border.all(color: ArgonColors.borderSubtle),
                            ),
                            child: const Text("Stop Timer", style: TextStyle(fontWeight: FontWeight.w600, color: Colors.white70)),
                          ),
                        ),
                      ],
                    ),

                    const SizedBox(height: 20),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _SleepCountdownRingPainter extends CustomPainter {
  final double progress;
  final bool isFading;

  _SleepCountdownRingPainter({
    required this.progress,
    required this.isFading,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2 - 12;

    // 1. Background Track
    final bgPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.08)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6.0;
    canvas.drawCircle(center, radius, bgPaint);

    // 2. Active Sweep Arc
    if (progress > 0) {
      final sweepAngle = 2 * math.pi * progress;
      final sweepPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 7.0
        ..shader = SweepGradient(
          startAngle: -math.pi / 2,
          endAngle: 3 * math.pi / 2,
          colors: isFading
              ? [Colors.amber, Colors.deepOrangeAccent]
              : [ArgonColors.argonViolet, ArgonColors.argonCyan],
        ).createShader(Rect.fromCircle(center: center, radius: radius));

      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        -math.pi / 2,
        sweepAngle,
        false,
        sweepPaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _SleepCountdownRingPainter oldDelegate) {
    return oldDelegate.progress != progress || oldDelegate.isFading != isFading;
  }
}
