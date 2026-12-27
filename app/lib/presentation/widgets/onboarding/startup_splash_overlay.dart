import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../../core/settings/app_settings.dart';
import '../../../core/theme/argon_theme.dart';

/// PS5 Game-Launch inspired cinematic opening animation displayed when ArgonMusic launches:
/// deep obsidian canvas -> golden radial bloom + concentric light shockwaves + sweeping
/// specular glass glare across the ArgonMusic crest -> smooth zoom-through dissolve into the app.
class StartupLogoOverlay extends StatefulWidget {
  final Widget child;
  final bool enabled;
  final bool forceRunInTests;

  const StartupLogoOverlay({
    super.key,
    required this.child,
    this.enabled = true,
    this.forceRunInTests = false,
  });

  @override
  State<StartupLogoOverlay> createState() => _StartupLogoOverlayState();
}

class _StartupLogoOverlayState extends State<StartupLogoOverlay>
    with SingleTickerProviderStateMixin {
  /// Ensures the cinematic startup crest plays at most ONCE per app process.
  /// Prevents accidental replays if ancestor wrappers rebuild (e.g. theme/lifecycle changes).
  static bool _hasPlayedThisSession = false;

  late final AnimationController _ctrl;
  late final Animation<double> _splashOpacity;
  late final Animation<double> _cardScale;
  late final Animation<double> _cardOpacity;
  late final Animation<double> _ringExpand;
  late final Animation<double> _shimmerProgress;
  late final Animation<double> _titleSlide;
  late final Animation<double> _appRevealScale;
  bool _finished = false;

  @override
  void initState() {
    super.initState();
    final alreadyPlayed = !widget.forceRunInTests && _hasPlayedThisSession;
    final skip = !widget.enabled ||
        alreadyPlayed ||
        (!widget.forceRunInTests && Platform.environment.containsKey('FLUTTER_TEST')) ||
        AppSettings().reduceMotion;
    _finished = skip;
    if (!widget.forceRunInTests) {
      _hasPlayedThisSession = true;
    }

    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1550),
    );

    // PS5 "Play" press feel: rapid punch-in, poised showcase hold with light sweep,
    // then dramatic zoom-forward dissolve right into the application canvas.
    _cardScale = TweenSequence<double>([
      TweenSequenceItem(
        tween: Tween<double>(begin: 0.72, end: 1.03)
            .chain(CurveTween(curve: Curves.easeOutExpo)),
        weight: 34,
      ),
      TweenSequenceItem(
        tween: Tween<double>(begin: 1.03, end: 1.0)
            .chain(CurveTween(curve: Curves.easeInOutCubic)),
        weight: 28,
      ),
      TweenSequenceItem(
        tween: Tween<double>(begin: 1.0, end: 1.38)
            .chain(CurveTween(curve: Curves.easeInExpo)),
        weight: 38,
      ),
    ]).animate(_ctrl);

    _cardOpacity = TweenSequence<double>([
      TweenSequenceItem(
        tween: Tween<double>(begin: 0.0, end: 1.0)
            .chain(CurveTween(curve: Curves.easeOut)),
        weight: 22,
      ),
      TweenSequenceItem(
        tween: ConstantTween<double>(1.0),
        weight: 46,
      ),
      TweenSequenceItem(
        tween: Tween<double>(begin: 1.0, end: 0.0)
            .chain(CurveTween(curve: Curves.easeInQuad)),
        weight: 32,
      ),
    ]).animate(_ctrl);

    _splashOpacity = TweenSequence<double>([
      TweenSequenceItem(tween: ConstantTween<double>(1.0), weight: 66),
      TweenSequenceItem(
        tween: Tween<double>(begin: 1.0, end: 0.0)
            .chain(CurveTween(curve: Curves.easeOutCubic)),
        weight: 34,
      ),
    ]).animate(_ctrl);

    _ringExpand = CurvedAnimation(
      parent: _ctrl,
      curve: const Interval(0.06, 0.78, curve: Curves.easeOutExpo),
    );

    _shimmerProgress = CurvedAnimation(
      parent: _ctrl,
      curve: const Interval(0.18, 0.70, curve: Curves.easeInOutCubic),
    );

    _titleSlide = CurvedAnimation(
      parent: _ctrl,
      curve: const Interval(0.14, 0.50, curve: Curves.easeOutCubic),
    );

    _appRevealScale = Tween<double>(begin: 0.96, end: 1.0).animate(
      CurvedAnimation(
        parent: _ctrl,
        curve: const Interval(0.62, 1.0, curve: Curves.easeOutExpo),
      ),
    );

    if (!skip) {
      unawaited(_ctrl.forward().whenComplete(() {
        if (mounted) {
          setState(() => _finished = true);
        }
      }));
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_finished) return widget.child;
    final theme = ArgonTheme.of(context);
    final accent = theme.accent;
    final warmGold = Color.lerp(accent, const Color(0xFFF6D365), 0.35)!;

    return Stack(
      children: [
        AnimatedBuilder(
          animation: _appRevealScale,
          builder: (context, child) {
            return Transform.scale(
              scale: _appRevealScale.value,
              child: child,
            );
          },
          child: widget.child,
        ),
        Positioned.fill(
          child: IgnorePointer(
            ignoring: _splashOpacity.value < 0.04,
            child: AnimatedBuilder(
              animation: _ctrl,
              builder: (context, _) {
                final splashAlpha = _splashOpacity.value.clamp(0.0, 1.0);
                final cardAlpha = _cardOpacity.value.clamp(0.0, 1.0);
                final ringT = _ringExpand.value;
                final shimmerT = _shimmerProgress.value;
                final titleT = _titleSlide.value;

                return DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      center: Alignment.center,
                      radius: 1.15,
                      colors: [
                        warmGold.withValues(alpha: (0.24 * (1.0 - 0.35 * ringT) * splashAlpha).clamp(0.0, 1.0)),
                        Color.lerp(const Color(0xFF0A0908), theme.background, 0.6)!.withValues(alpha: splashAlpha),
                        const Color(0xFF040406).withValues(alpha: splashAlpha),
                      ],
                      stops: const [0.0, 0.54, 1.0],
                    ),
                  ),
                  child: Stack(
                      alignment: Alignment.center,
                      children: [
                        // PS5-style expanding concentric light rings & golden dust flare
                        Positioned.fill(
                          child: CustomPaint(
                            painter: _Ps5LaunchAuraPainter(
                              progress: ringT,
                              shimmer: shimmerT,
                              accent: warmGold,
                            ),
                          ),
                        ),
                        // Hero Crest & Typography Zoom-Through
                        Opacity(
                          opacity: cardAlpha,
                          child: Transform.scale(
                            scale: _cardScale.value,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Stack(
                                  alignment: Alignment.center,
                                  children: [
                                    // Halo bloom behind crest
                                    Container(
                                      width: 144,
                                      height: 144,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        gradient: RadialGradient(
                                          colors: [
                                            warmGold.withValues(alpha: 0.42),
                                            warmGold.withValues(alpha: 0.0),
                                          ],
                                        ),
                                      ),
                                    ),
                                    // Emblem frame with sweeping diagonal specular glare
                                    Container(
                                      width: 108,
                                      height: 108,
                                      decoration: BoxDecoration(
                                        borderRadius: BorderRadius.circular(28),
                                        border: Border.all(
                                          color: warmGold.withValues(alpha: 0.55),
                                          width: 1.6,
                                        ),
                                        boxShadow: [
                                          BoxShadow(
                                            color: warmGold.withValues(alpha: 0.42),
                                            blurRadius: 44,
                                            spreadRadius: 4,
                                          ),
                                          BoxShadow(
                                            color: Colors.black.withValues(alpha: 0.72),
                                            blurRadius: 28,
                                            offset: const Offset(0, 14),
                                          ),
                                        ],
                                      ),
                                      child: ClipRRect(
                                        borderRadius: BorderRadius.circular(26.5),
                                        child: Stack(
                                          fit: StackFit.expand,
                                          children: [
                                            Image.asset(
                                              'assets/images/argon_logo.png',
                                              fit: BoxFit.cover,
                                              errorBuilder: (_, _, _) => Container(
                                                color: warmGold.withValues(alpha: 0.18),
                                                child: Icon(
                                                  Icons.graphic_eq_rounded,
                                                  color: warmGold,
                                                  size: 52,
                                                ),
                                              ),
                                            ),
                                            // Sweeping diagonal PS5 glare beam
                                            if (shimmerT > 0.0 && shimmerT < 1.0)
                                              Transform.translate(
                                                offset: Offset(
                                                  -140 + shimmerT * 280,
                                                  0,
                                                ),
                                                child: Transform.rotate(
                                                  angle: -0.45,
                                                  child: Container(
                                                    width: 44,
                                                    decoration: BoxDecoration(
                                                      gradient: LinearGradient(
                                                        colors: [
                                                          Colors.white.withValues(alpha: 0.0),
                                                          Colors.white.withValues(alpha: 0.55),
                                                          Colors.white.withValues(alpha: 0.0),
                                                        ],
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 24),
                                Transform.translate(
                                  offset: Offset(0, (1.0 - titleT) * 14),
                                  child: Opacity(
                                    opacity: titleT.clamp(0.0, 1.0),
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          'ArgonMusic',
                                          style: TextStyle(
                                            color: Colors.white,
                                            fontSize: 32,
                                            fontWeight: FontWeight.w800,
                                            letterSpacing: 1.4 - (0.8 * titleT),
                                            shadows: [
                                              Shadow(
                                                color: warmGold.withValues(alpha: 0.45),
                                                blurRadius: 24,
                                              ),
                                            ],
                                          ),
                                        ),
                                        const SizedBox(height: 6),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 14,
                                            vertical: 4,
                                          ),
                                          decoration: BoxDecoration(
                                            color: warmGold.withValues(alpha: 0.12),
                                            borderRadius: BorderRadius.circular(999),
                                            border: Border.all(
                                              color: warmGold.withValues(alpha: 0.30),
                                            ),
                                          ),
                                          child: Text(
                                            'PURE SOUND · STUDIO ENGINE',
                                            style: TextStyle(
                                              color: warmGold.withValues(alpha: 0.92),
                                              fontSize: 10.5,
                                              fontWeight: FontWeight.w700,
                                              letterSpacing: 2.0,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}

class _Ps5LaunchAuraPainter extends CustomPainter {
  final double progress;
  final double shimmer;
  final Color accent;

  const _Ps5LaunchAuraPainter({
    required this.progress,
    required this.shimmer,
    required this.accent,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final maxR = math.sqrt(size.width * size.width + size.height * size.height) * 0.56;

    // 3 staggered PS5-style golden shockwave rings
    for (int i = 0; i < 3; i++) {
      final delay = i * 0.14;
      final t = ((progress - delay) / (1.0 - delay)).clamp(0.0, 1.0);
      if (t <= 0.0 || t >= 1.0) continue;
      final radius = 54 + t * maxR;
      final alpha = ((1.0 - t) * (1.0 - t) * (0.34 - i * 0.07)).clamp(0.0, 1.0);
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = (2.8 - i * 0.6) * (1.0 - t * 0.5)
        ..color = accent.withValues(alpha: alpha);
      canvas.drawCircle(center, radius, paint);
    }

    // Subtle sweeping light horizon line (PS5 splash signature)
    if (shimmer > 0.0 && shimmer < 1.0) {
      final alpha = math.sin(shimmer * math.pi) * 0.28;
      final lineY = center.dy;
      final halfW = size.width * (0.22 + shimmer * 0.36);
      final rect = Rect.fromLTWH(center.dx - halfW, lineY - 1.2, halfW * 2, 2.4);
      final paint = Paint()
        ..shader = LinearGradient(
          colors: [
            accent.withValues(alpha: 0.0),
            accent.withValues(alpha: alpha),
            Colors.white.withValues(alpha: alpha * 1.15),
            accent.withValues(alpha: alpha),
            accent.withValues(alpha: 0.0),
          ],
        ).createShader(rect);
      canvas.drawRect(rect, paint);
    }

    // Floating golden bokeh dust motes expanding outward
    final motePaint = Paint()..style = PaintingStyle.fill;
    for (int i = 0; i < 16; i++) {
      final angle = (i / 16.0) * math.pi * 2 + 0.35;
      final dist = 70 + progress * (130 + (i % 5) * 48);
      final dx = center.dx + math.cos(angle) * dist;
      final dy = center.dy + math.sin(angle) * dist * 0.72;
      final moteAlpha = (math.sin(progress * math.pi) * (0.18 + (i % 3) * 0.10)).clamp(0.0, 0.55);
      motePaint.color = accent.withValues(alpha: moteAlpha);
      canvas.drawCircle(Offset(dx, dy), 1.6 + (i % 3) * 0.9, motePaint);
    }
  }

  @override
  bool shouldRepaint(covariant _Ps5LaunchAuraPainter old) =>
      old.progress != progress || old.shimmer != shimmer || old.accent != accent;
}
