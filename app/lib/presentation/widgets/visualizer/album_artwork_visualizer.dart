import 'package:flutter/material.dart';
import '../../../domain/visualizer/audio_fft.dart';
import '../../../domain/visualizer/visualizer_preset.dart';

/// Artwork container that pulses, displaces, and dynamically glows with music dynamics.
class AlbumArtworkVisualizer extends StatelessWidget {
  final Widget child;
  final FftFrame frame;
  final VisualizerPreset preset;
  final double size;
  final BorderRadius? borderRadius;

  const AlbumArtworkVisualizer({
    super.key,
    required this.child,
    required this.frame,
    required this.preset,
    this.size = 280.0,
    this.borderRadius,
  });

  @override
  Widget build(BuildContext context) {
    final br = borderRadius ?? BorderRadius.circular(16);
    final pulseScale = 1.0 + (frame.beatIntensity * 0.045 * preset.beatPulseIntensity) + (frame.bassEnergy * 0.02);
    final bassGlow = (frame.bassEnergy * 0.8 + frame.totalEnergy * 0.2).clamp(0.0, 1.0);
    final glowSpread = 8.0 + bassGlow * 24.0;
    final glowOpacity = (0.2 + bassGlow * 0.45).clamp(0.0, 0.7);

    // Chromatic aberration displacement offset driven by treble/mid transients
    final dispX = (frame.trebleEnergy - frame.midEnergy) * 4.0;
    final dispY = (frame.isBeat ? -3.0 : 0.0) * preset.beatPulseIntensity;

    return Center(
      child: Transform.scale(
        scale: pulseScale,
        child: Stack(
          alignment: Alignment.center,
          children: [
            // Reactive bass glow aura
            Container(
              width: size,
              height: size,
              decoration: BoxDecoration(
                borderRadius: br,
                boxShadow: [
                  BoxShadow(
                    color: preset.glowColor.withOpacity(glowOpacity),
                    blurRadius: glowSpread * 1.5,
                    spreadRadius: glowSpread * 0.5,
                  ),
                  if (frame.isBeat)
                    BoxShadow(
                      color: preset.peakCapColor.withOpacity(0.4),
                      blurRadius: glowSpread * 2.0,
                      spreadRadius: glowSpread * 0.8,
                    ),
                ],
              ),
            ),

            // Chromatic displacement ghosting on high transients
            if (dispX.abs() > 1.2 || dispY.abs() > 1.2)
              Transform.translate(
                offset: Offset(dispX, dispY),
                child: Opacity(
                  opacity: 0.25,
                  child: Container(
                    width: size,
                    height: size,
                    decoration: BoxDecoration(
                      borderRadius: br,
                      color: preset.gradientColors.isNotEmpty
                          ? preset.gradientColors.first.withOpacity(0.3)
                          : Colors.cyan.withOpacity(0.3),
                    ),
                  ),
                ),
              ),

            // Main Artwork
            ClipRRect(
              borderRadius: br,
              child: SizedBox(
                width: size,
                height: size,
                child: child,
              ),
            ),

            // Harmonic tint overlay on transient beat
            if (frame.beatIntensity > 0.3)
              IgnorePointer(
                child: Opacity(
                  opacity: (frame.beatIntensity * 0.15).clamp(0.0, 0.2),
                  child: Container(
                    width: size,
                    height: size,
                    decoration: BoxDecoration(
                      borderRadius: br,
                      color: preset.peakCapColor,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
