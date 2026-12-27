import 'package:flutter/material.dart';
import '../../../domain/visualizer/audio_fft.dart';
import '../../../domain/visualizer/visualizer_preset.dart';

/// Ambient dynamic radial background reacting to music beats and low-frequency bass.
class BeatReactiveBackground extends StatelessWidget {
  final FftFrame frame;
  final VisualizerPreset preset;
  final Widget? child;

  const BeatReactiveBackground({
    super.key,
    required this.frame,
    required this.preset,
    this.child,
  });

  @override
  Widget build(BuildContext context) {
    if (!preset.backgroundPulse) {
      return Container(
        color: Colors.transparent,
        child: child,
      );
    }

    final pulse = (frame.bassEnergy * 0.4 + frame.beatIntensity * 0.6 * preset.beatPulseIntensity).clamp(0.0, 1.0);
    final glowColor = preset.glowColor;
    final radius = 0.5 + pulse * 0.35;
    final opacity = (0.05 + pulse * 0.22).clamp(0.0, 0.4);

    return Container(
      decoration: BoxDecoration(
        gradient: RadialGradient(
          center: Alignment.center,
          radius: radius,
          colors: [
            glowColor.withOpacity(opacity),
            glowColor.withOpacity(opacity * 0.3),
            Colors.transparent,
          ],
          stops: const [0.0, 0.65, 1.0],
        ),
      ),
      child: child,
    );
  }
}
