import 'package:flutter/material.dart';
import '../../../core/settings/app_settings.dart';
import '../../../core/widgets/argon_artwork.dart';

/// Argon Flow — zero-BackdropFilter, zero-saveLayer scroll-driven parallax ambient header.
/// Uses a micro-decoded 32px bilinear artwork wash + gradient fade so scrolling inside
/// Library and DetailScreen stays locked at 120/165Hz with 0 GPU framebuffer readbacks.
class ArgonFlowBackdrop extends StatelessWidget {
  final ValueNotifier<double> scrollOffset;
  final Color accentColor;
  final Color baseColor;
  final String? coverUrl;
  final double maxBlurSigma;
  final double parallaxFactor;
  final bool enabled;
  final Widget child;

  const ArgonFlowBackdrop({
    super.key,
    required this.scrollOffset,
    required this.accentColor,
    required this.baseColor,
    this.coverUrl,
    this.maxBlurSigma = 22.0,
    this.parallaxFactor = 0.40,
    this.enabled = true,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final s = AppSettings();
    if (!enabled || s.reduceMotion || s.gamingMode) {
      return child;
    }

    // Build the ambient wash ONCE outside ValueListenableBuilder so scrolling only updates
    // a cheap GPU Transform.translate matrix (no image rebuilds, no BackdropFilter, no Opacity saveLayer).
    final Widget ambientLayer = (coverUrl != null && coverUrl!.isNotEmpty)
        ? ArgonArtworkImage(
            url: coverUrl,
            fit: BoxFit.cover,
            targetResolution: 32,
            filterQuality: FilterQuality.medium,
            showGlassBorder: false,
            showDepthShadow: false,
          )
        : DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: const Alignment(0.0, -0.35),
                radius: 1.05,
                colors: [
                  accentColor.withValues(alpha: 0.40),
                  accentColor.withValues(alpha: 0.14),
                  Colors.transparent,
                ],
              ),
            ),
          );

    return Stack(
      key: const Key('argon_flow_backdrop'),
      fit: StackFit.expand,
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: RepaintBoundary(
              child: ClipRect(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Positioned(
                      top: -40,
                      left: -24,
                      right: -24,
                      height: 400,
                      child: ValueListenableBuilder<double>(
                        valueListenable: scrollOffset,
                        child: ambientLayer,
                        builder: (context, rawOffset, cachedAmbient) {
                          final clamped = rawOffset.clamp(-80.0, 360.0);
                          final parallaxDy = -clamped * parallaxFactor;
                          return Transform.translate(
                            offset: Offset(0, parallaxDy),
                            child: cachedAmbient,
                          );
                        },
                      ),
                    ),
                    // Static atmospheric scrim (blends cover wash cleanly into baseColor)
                    DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            baseColor.withValues(alpha: 0.48),
                            baseColor.withValues(alpha: 0.80),
                            baseColor,
                          ],
                          stops: const [0.0, 0.44, 0.82],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        child,
      ],
    );
  }
}
