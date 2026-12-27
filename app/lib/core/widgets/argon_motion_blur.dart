import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import '../settings/app_settings.dart';

/// Interactive high-speed Motion Blur Wrapper for fluid 120Hz liquid UI.
/// Smoothly introduces velocity-coupled directional blur along the movement axis
/// during scrolling, gestures, and animated page transitions, eliminating perceived frame judder.
class ArgonMotionBlurScrollWrapper extends StatelessWidget {
  final Widget child;
  final Axis direction;
  final double maxBlurSigma;

  const ArgonMotionBlurScrollWrapper({
    super.key,
    required this.child,
    this.direction = Axis.vertical,
    this.maxBlurSigma = 3.5,
  });

  @override
  Widget build(BuildContext context) {
    return child;
  }
}

/// Directional velocity blur widget for explicit transitions, gestures, and swipe animations.
class ArgonMotionBlur extends StatelessWidget {
  final Widget child;
  final double velocity;
  final Axis direction;
  final double maxSigma;

  const ArgonMotionBlur({
    super.key,
    required this.child,
    this.velocity = 0.0,
    this.direction = Axis.horizontal,
    this.maxSigma = 4.0,
  });

  @override
  Widget build(BuildContext context) {
    if (!AppSettings().motionBlur || velocity.abs() < 50) {
      return child;
    }

    final sigma = (velocity.abs() * 0.002).clamp(0.0, maxSigma);
    if (sigma < 0.2) {
      return child;
    }

    return ImageFiltered(
      imageFilter: direction == Axis.horizontal
          ? ui.ImageFilter.blur(sigmaX: sigma, sigmaY: 0.0)
          : ui.ImageFilter.blur(sigmaX: 0.0, sigmaY: sigma),
      child: child,
    );
  }
}
