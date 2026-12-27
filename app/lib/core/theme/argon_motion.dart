import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import '../settings/app_settings.dart';

/// Calibrated physical spring profiles inspired by Motion & studio hardware feel.
/// All springs are critically-damped or gently under-damped (no rubbery bounce).
class ArgonSprings {
  ArgonSprings._();

  /// Crisp controls, toggles, pills, and navigation indicators.
  static const SpringDescription snappy = SpringDescription(
    mass: 1.0,
    stiffness: 460.0,
    damping: 34.0,
  );

  /// Tactile button press-and-release physics (play/pause, skip, action chips).
  static const SpringDescription tactile = SpringDescription(
    mass: 0.85,
    stiffness: 540.0,
    damping: 31.0,
  );

  /// Sheets, Fullscreen Now Playing expansion, and artwork scale settlement.
  static const SpringDescription gentle = SpringDescription(
    mass: 1.0,
    stiffness: 240.0,
    damping: 27.0,
  );

  /// Spatial stage transitions, deck switches, and drag-to-dismiss spring-back.
  static const SpringDescription spatial = SpringDescription(
    mass: 1.05,
    stiffness: 290.0,
    damping: 29.0,
  );
}

class ArgonMotion {
  // Motion Duration Tokens
  static const Duration instant = Duration(milliseconds: 90);
  static const Duration fast = Duration(milliseconds: 160);
  static const Duration medium = Duration(milliseconds: 280);
  static const Duration long = Duration(milliseconds: 420);
  static const Duration zero = Duration.zero;

  // Calibrated Studio Easing Curves (GSAP / Motion inspired — swift attack, effortless settle)
  static const Curve snappy = Curves.easeOutCubic;
  static const Curve smooth = Curves.easeInOutCubic;
  static const Curve emphasized = Cubic(0.16, 1.0, 0.3, 1.0); // Out-Expo studio settle
  static const Curve outExpo = Cubic(0.16, 1.0, 0.3, 1.0);
  static const Curve outQuint = Cubic(0.22, 1.0, 0.36, 1.0);
  static const Curve inOutQuart = Cubic(0.76, 0.0, 0.24, 1.0);
  static const Curve exitSwift = Cubic(0.4, 0.0, 1.0, 1.0);
  static const Curve gentle = Curves.easeInOut;
  static const Curve cardHoverSpring = Cubic(0.22, 1.0, 0.36, 1.0);
  static const Curve pressSpring = Cubic(0.2, 0.9, 0.3, 1.0);

  /// Returns a duration scaled by `AppSettings().animationSpeedScale` and zeroed
  /// when `reduceMotion` is active.
  static Duration getDuration(Duration normal, bool reduceMotion) {
    if (reduceMotion) return zero;
    final scale = AppSettings().animationSpeedScale.clamp(0.5, 2.0);
    final scaledMs = (normal.inMilliseconds / scale).round().clamp(16, 1500);
    return Duration(milliseconds: scaledMs);
  }

  /// Convenience helper reading `AppSettings().reduceMotion` automatically.
  static Duration scaled(Duration normal) {
    return getDuration(normal, AppSettings().reduceMotion);
  }
}

/// Choreographed entrance reveal (subtle upward glide + fade) staggered by [index].
/// Honors `reduceMotion` and `animationSpeedScale`; runs once on mount with zero rebuild overhead.
class ArgonStaggeredReveal extends StatefulWidget {
  final Widget child;
  final int index;
  final Duration staggerDelay;
  final Duration duration;
  final double offsetY;

  const ArgonStaggeredReveal({
    super.key,
    required this.child,
    this.index = 0,
    this.staggerDelay = const Duration(milliseconds: 42),
    this.duration = const Duration(milliseconds: 340),
    this.offsetY = 10.0,
  });

  @override
  State<ArgonStaggeredReveal> createState() => _ArgonStaggeredRevealState();
}

class _ArgonStaggeredRevealState extends State<ArgonStaggeredReveal>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _opacity;
  late final Animation<Offset> _slide;

  @override
  void initState() {
    super.initState();
    final reduce = AppSettings().reduceMotion;
    final effectiveDuration = ArgonMotion.getDuration(widget.duration, reduce);
    _controller = AnimationController(
      vsync: this,
      duration: effectiveDuration == Duration.zero
          ? const Duration(milliseconds: 1)
          : effectiveDuration,
      value: reduce ? 1.0 : 0.0,
    );
    final curved = CurvedAnimation(
      parent: _controller,
      curve: ArgonMotion.outExpo,
    );
    _opacity = curved;
    _slide = Tween<Offset>(
      begin: Offset(0, widget.offsetY),
      end: Offset.zero,
    ).animate(curved);

    if (!reduce) {
      final delayMs = (widget.index.clamp(0, 8) *
              ArgonMotion.getDuration(widget.staggerDelay, false).inMilliseconds)
          .clamp(0, 320);
      if (delayMs <= 0) {
        _controller.forward();
      } else {
        Future<void>.delayed(Duration(milliseconds: delayMs), () {
          if (mounted) _controller.forward();
        });
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (AppSettings().reduceMotion) return widget.child;
    return AnimatedBuilder(
      animation: _controller,
      child: widget.child,
      builder: (context, child) {
        return Opacity(
          opacity: _opacity.value.clamp(0.0, 1.0),
          child: Transform.translate(
            offset: _slide.value,
            child: child,
          ),
        );
      },
    );
  }
}

/// Interactive vertical drag-to-dismiss physics container with spring-back settle
/// and optional upward swipe callback (e.g. swipe up for Fullscreen Lyrics).
class ArgonSpringDismissWrapper extends StatefulWidget {
  final Widget child;
  final VoidCallback onDismiss;
  final VoidCallback? onSwipeUp;
  final VoidCallback? onSwipeLeft;
  final VoidCallback? onSwipeRight;
  final double dismissThreshold;
  final bool enabled;

  const ArgonSpringDismissWrapper({
    super.key,
    required this.child,
    required this.onDismiss,
    this.onSwipeUp,
    this.onSwipeLeft,
    this.onSwipeRight,
    this.dismissThreshold = 110.0,
    this.enabled = true,
  });

  @override
  State<ArgonSpringDismissWrapper> createState() =>
      _ArgonSpringDismissWrapperState();
}

class _ArgonSpringDismissWrapperState extends State<ArgonSpringDismissWrapper>
    with SingleTickerProviderStateMixin {
  late final AnimationController _springController;
  double _dragOffsetY = 0.0;
  bool _dismissed = false;

  @override
  void initState() {
    super.initState();
    _springController = AnimationController.unbounded(vsync: this)
      ..addListener(() {
        if (!mounted) return;
        setState(() {
          _dragOffsetY = _springController.value;
        });
      });
  }

  @override
  void dispose() {
    _springController.dispose();
    super.dispose();
  }

  void _springBack(double velocity) {
    if (AppSettings().reduceMotion) {
      setState(() => _dragOffsetY = 0.0);
      return;
    }
    final sim = SpringSimulation(
      ArgonSprings.spatial,
      _dragOffsetY,
      0.0,
      velocity,
    );
    _springController.animateWith(sim);
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;

    final progress = (_dragOffsetY / 360.0).clamp(0.0, 1.0);
    final scale = 1.0 - (progress * 0.055);
    final radius = progress * 24.0;

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onVerticalDragStart: (_) {
        _springController.stop();
        _dismissed = false;
      },
      onVerticalDragUpdate: (details) {
        if (_dismissed) return;
        final delta = details.primaryDelta ?? 0.0;
        if (delta == 0.0) return;
        setState(() {
          // Only pull downward interactively; upward drag stays taut for swipe-up lyrics
          final next = _dragOffsetY + delta;
          _dragOffsetY = next > 0 ? next : next * 0.14;
        });
      },
      onVerticalDragEnd: (details) {
        if (_dismissed) return;
        final v = details.primaryVelocity ?? 0.0;
        if (v > 180 || _dragOffsetY > widget.dismissThreshold) {
          _dismissed = true;
          widget.onDismiss();
          return;
        }
        if (v < -240 && widget.onSwipeUp != null) {
          _springBack(0.0);
          widget.onSwipeUp!();
          return;
        }
        _springBack(v / 1000.0);
      },
      onVerticalDragCancel: () => _springBack(0.0),
      onHorizontalDragEnd: (widget.onSwipeLeft != null || widget.onSwipeRight != null)
          ? (details) {
              final v = details.primaryVelocity ?? 0.0;
              if (v < -220) {
                widget.onSwipeLeft?.call();
              } else if (v > 220) {
                widget.onSwipeRight?.call();
              }
            }
          : null,
      child: _dragOffsetY.abs() < 0.25
          ? widget.child
          : Transform.translate(
              offset: Offset(0, _dragOffsetY.clamp(-28.0, 420.0)),
              child: Transform.scale(
                scale: scale,
                alignment: Alignment.topCenter,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(radius),
                  child: widget.child,
                ),
              ),
            ),
    );
  }
}
