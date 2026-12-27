import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:ui' show lerpDouble;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import '../theme/argon_colors.dart';
import '../theme/argon_motion.dart';
import '../theme/argon_theme.dart';
import '../theme/dynamic_theme_service.dart';
import '../settings/app_settings.dart';

/// Interactive button wrapper that smoothly scales down on press
/// and springs back with Apple-style fluid motion.
class PressableScale extends StatefulWidget {
  final Widget child;
  final VoidCallback? onPressed;
  final double scaleDown;
  final Duration duration;
  final HitTestBehavior behavior;

  const PressableScale({
    super.key,
    required this.child,
    this.onPressed,
    this.scaleDown = 0.94,
    this.duration = const Duration(milliseconds: 140),
    this.behavior = HitTestBehavior.opaque,
  });

  @override
  State<PressableScale> createState() => _PressableScaleState();
}

class _PressableScaleState extends State<PressableScale> with SingleTickerProviderStateMixin {
  AnimationController? _controller;
  Offset _tiltNormalized = Offset.zero;

  AnimationController _ensureController() {
    return _controller ??= AnimationController.unbounded(vsync: this, value: 1.0);
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  void _onTapDown(TapDownDetails details) {
    final s = AppSettings();
    if (widget.onPressed != null && s.hapticsEnabled && !Platform.environment.containsKey('FLUTTER_TEST')) {
      HapticFeedback.lightImpact();
    }
    if (widget.onPressed != null && !s.reduceMotion && !s.gamingMode) {
      if (s.tactile3dEnabled) {
        final box = context.findRenderObject() as RenderBox?;
        if (box != null && box.size.width > 0 && box.size.height > 0) {
          final nx = ((details.localPosition.dx / box.size.width) * 2.0 - 1.0).clamp(-1.0, 1.0);
          final ny = ((details.localPosition.dy / box.size.height) * 2.0 - 1.0).clamp(-1.0, 1.0);
          _tiltNormalized = Offset(nx, ny);
        }
      }
      final wasNull = _controller == null;
      final ctrl = _ensureController();
      if (wasNull && mounted) {
        setState(() {});
      }
      final d = ArgonMotion.getDuration(const Duration(milliseconds: 85), false);
      ctrl.animateTo(
        widget.scaleDown,
        duration: d,
        curve: ArgonMotion.snappy,
      );
    }
  }

  void _springBack() {
    _tiltNormalized = Offset.zero;
    final ctrl = _controller;
    if (ctrl == null) return;
    if (AppSettings().reduceMotion || AppSettings().gamingMode) {
      ctrl.value = 1.0;
      return;
    }
    final sim = SpringSimulation(
      ArgonSprings.tactile,
      ctrl.value,
      1.0,
      0.0,
    );
    ctrl.animateWith(sim);
  }

  void _onTapUp(TapUpDetails _) {
    if (widget.onPressed != null) {
      _springBack();
      widget.onPressed!();
    }
  }

  void _onTapCancel() {
    _springBack();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppSettings();
    if (s.reduceMotion || s.gamingMode) {
      return GestureDetector(
        behavior: widget.behavior,
        onTap: () {
          if (widget.onPressed != null && s.hapticsEnabled && !Platform.environment.containsKey('FLUTTER_TEST')) {
            HapticFeedback.lightImpact();
          }
          widget.onPressed?.call();
        },
        child: widget.child,
      );
    }

    final ctrl = _controller;
    if (ctrl == null) {
      // Zero AnimationController, zero Ticker, zero AnimatedBuilder overhead until pressed!
      return GestureDetector(
        behavior: widget.behavior,
        onTapDown: _onTapDown,
        onTapUp: _onTapUp,
        onTapCancel: _onTapCancel,
        child: widget.child,
      );
    }

    return GestureDetector(
      behavior: widget.behavior,
      onTapDown: _onTapDown,
      onTapUp: _onTapUp,
      onTapCancel: _onTapCancel,
      child: AnimatedBuilder(
        animation: ctrl,
        builder: (context, child) {
          final scale = ctrl.value.clamp(0.84, 1.06);
          if (s.tactile3dEnabled && scale < 0.995) {
            final depth = ((1.0 - scale) / (1.0 - widget.scaleDown).clamp(0.02, 0.3)).clamp(0.0, 1.0);
            final rx = -_tiltNormalized.dy * 0.085 * depth;
            final ry = _tiltNormalized.dx * 0.085 * depth;
            final mat = Matrix4.identity()
              ..setEntry(3, 2, 0.0016)
              ..rotateX(rx)
              ..rotateY(ry)
              ..scaleByDouble(scale, scale, 1.0, 1.0);
            return Transform(
              alignment: Alignment.center,
              transform: mat,
              child: child,
            );
          }
          return Transform.scale(
            scale: scale,
            child: child,
          );
        },
        child: widget.child,
      ),
    );
  }
}

/// Animated equalizer bars displaying dynamic audio activity
/// on playing track rows and cards.
class EqualizerBars extends StatefulWidget {
  final bool isPlaying;
  final Color? color;
  final double height;
  final double barWidth;

  const EqualizerBars({
    super.key,
    this.isPlaying = true,
    this.color,
    this.height = 14,
    this.barWidth = 2.5,
  });

  @override
  State<EqualizerBars> createState() => _EqualizerBarsState();
}

class _EqualizerBarsState extends State<EqualizerBars> {
  final ValueNotifier<int> _tick = ValueNotifier<int>(0);
  Timer? _timer;

  bool get _canAnimate {
    final s = AppSettings();
    return widget.isPlaying &&
        !s.reduceMotion &&
        !s.gamingMode &&
        !s.highPerformanceMode &&
        !Platform.environment.containsKey('FLUTTER_TEST');
  }

  @override
  void initState() {
    super.initState();
    _syncTimer();
  }

  @override
  void didUpdateWidget(EqualizerBars oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncTimer();
  }

  void _syncTimer() {
    if (_canAnimate && _timer == null) {
      // ~12 FPS isolated canvas repaint instead of 165Hz widget tree rebuilds
      _timer = Timer.periodic(const Duration(milliseconds: 85), (_) {
        _tick.value = (_tick.value + 1) & 0x3FFFFFFF;
      });
    } else if (!_canAnimate && _timer != null) {
      _timer?.cancel();
      _timer = null;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _timer = null;
    _tick.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = ArgonTheme.of(context);
    final isFestive = theme.themeId == 'argon_festive';
    final isRoyalAurum = theme.themeId == 'royal_aurum';
    final effectiveColor = widget.color ?? theme.accent;
    final barColors = widget.color != null
        ? [effectiveColor, effectiveColor, effectiveColor, effectiveColor]
        : isFestive
            ? const [
                Color(0xFFE5394F),
                Color(0xFFFFFFFF),
                Color(0xFFE5394F),
                Color(0xFFFFFFFF),
              ]
            : isRoyalAurum
                ? const [
                    Color(0xFFF6E3AC),
                    Color(0xFFE6C16E),
                    Color(0xFFF6E3AC),
                    Color(0xFFD99A4E),
                  ]
                : [effectiveColor, effectiveColor, effectiveColor, effectiveColor];

    final totalW = widget.barWidth * 4 + 6.0;
    return RepaintBoundary(
      child: SizedBox(
        width: totalW,
        height: widget.height,
        child: CustomPaint(
          painter: _EqualizerBarsPainter(
            tick: _tick,
            animate: _canAnimate,
            isPlaying: widget.isPlaying,
            barWidth: widget.barWidth,
            barColors: barColors,
          ),
        ),
      ),
    );
  }
}

class _EqualizerBarsPainter extends CustomPainter {
  final ValueNotifier<int> tick;
  final bool animate;
  final bool isPlaying;
  final double barWidth;
  final List<Color> barColors;

  _EqualizerBarsPainter({
    required this.tick,
    required this.animate,
    required this.isPlaying,
    required this.barWidth,
    required this.barColors,
  }) : super(repaint: tick);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint();
    if (!animate) {
      const staticFactors = [0.4, 0.8, 0.6, 1.0];
      for (int i = 0; i < 4; i++) {
        final f = isPlaying ? staticFactors[i] : 0.25;
        final h = size.height * f;
        paint.color = barColors[i];
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(i * (barWidth + 2.0), size.height - h, barWidth, h),
            const Radius.circular(1.2),
          ),
          paint,
        );
      }
      return;
    }

    final t = tick.value * 0.48;
    const phases = [0.0, 1.3, 2.5, 0.7];
    const freqs = [1.0, 2.0, 1.0, 2.0];
    for (int i = 0; i < 4; i++) {
      final base = (sin(t * freqs[i] + phases[i]) + 1.0) * 0.5;
      final harmonic = (sin(t * (freqs[i] * 1.9) + phases[i] * 1.7) + 1.0) * 0.5;
      final shaped = pow(base * 0.68 + harmonic * 0.32, 1.35).toDouble();
      final f = (0.18 + shaped * 0.82).clamp(0.18, 1.0);
      final h = size.height * f;
      paint.color = barColors[i];
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(i * (barWidth + 2.0), size.height - h, barWidth, h),
          const Radius.circular(1.2),
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _EqualizerBarsPainter old) =>
      old.animate != animate ||
      old.isPlaying != isPlaying ||
      old.barWidth != barWidth ||
      old.barColors[0] != barColors[0];
}

/// Like heart button with a subtle, refined scale and layered fill animation.
class HeartBurstButton extends StatefulWidget {
  final bool isLiked;
  final VoidCallback onToggle;
  final double size;

  const HeartBurstButton({
    super.key,
    required this.isLiked,
    required this.onToggle,
    this.size = 20,
  });

  @override
  State<HeartBurstButton> createState() => _HeartBurstButtonState();
}

class _HeartBurstButtonState extends State<HeartBurstButton> with SingleTickerProviderStateMixin {
  late AnimationController _fillController;
  late Animation<double> _scaleAnimation;
  late Animation<double> _fillScaleAnimation;
  late Animation<double> _ringAnimation;

  @override
  void initState() {
    super.initState();
    _fillController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 280),
      value: widget.isLiked ? 1.0 : 0.0,
    );
    _scaleAnimation = TweenSequence<double>([
      TweenSequenceItem(tween: Tween(begin: 1.0, end: 1.18), weight: 45),
      TweenSequenceItem(tween: Tween(begin: 1.18, end: 0.96), weight: 28),
      TweenSequenceItem(tween: Tween(begin: 0.96, end: 1.0), weight: 27),
    ]).animate(CurvedAnimation(parent: _fillController, curve: Curves.easeOutCubic));
    _fillScaleAnimation = CurvedAnimation(
      parent: _fillController,
      curve: const Interval(0.0, 0.72, curve: Curves.easeOutBack),
    );
    _ringAnimation = CurvedAnimation(
      parent: _fillController,
      curve: const Interval(0.0, 0.85, curve: Curves.easeOutCubic),
    );
  }

  @override
  void didUpdateWidget(HeartBurstButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isLiked != widget.isLiked) {
      if (AppSettings().reduceMotion) {
        _fillController.value = widget.isLiked ? 1.0 : 0.0;
      } else if (widget.isLiked) {
        _fillController.forward(from: 0.0);
      } else {
        _fillController.reverse();
      }
    }
  }

  @override
  void dispose() {
    _fillController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = ArgonTheme.of(context);
    final heartColor = theme.isLight ? const Color(0xFFE11D48) : const Color(0xFFF43F5E);
    return PressableScale(
      onPressed: () {
        widget.onToggle();
        if (!AppSettings().reduceMotion) {
          if (!widget.isLiked) {
            _fillController.forward(from: 0.0);
          } else {
            _fillController.reverse();
          }
        }
      },
      scaleDown: 0.90,
      child: AnimatedBuilder(
        animation: _fillController,
        builder: (context, _) {
          final v = _fillController.value;
          final showSubtleRing = _fillController.isAnimating &&
              _fillController.status == AnimationStatus.forward &&
              !AppSettings().reduceMotion;
          final ringOpacity = (1.0 - _ringAnimation.value).clamp(0.0, 1.0) * 0.28;
          final ringSize = widget.size * (0.9 + _ringAnimation.value * 0.85);
          return Padding(
            padding: const EdgeInsets.all(6),
            child: Stack(
              alignment: Alignment.center,
              clipBehavior: Clip.none,
              children: [
                if (showSubtleRing)
                  IgnorePointer(
                    child: Container(
                      width: ringSize,
                      height: ringSize,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: heartColor.withValues(alpha: ringOpacity),
                          width: 1.2,
                        ),
                      ),
                    ),
                  ),
                Transform.scale(
                  scale: _fillController.isAnimating &&
                          _fillController.status == AnimationStatus.forward &&
                          !AppSettings().reduceMotion
                      ? _scaleAnimation.value
                      : 1.0,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Opacity(
                        opacity: (1.0 - v * 0.85).clamp(0.0, 1.0),
                        child: Icon(
                          Icons.favorite_border_rounded,
                          size: widget.size,
                          color: Color.lerp(theme.textSecondary, heartColor, v),
                        ),
                      ),
                      if (v > 0.01)
                        Opacity(
                          opacity: v.clamp(0.0, 1.0),
                          child: Transform.scale(
                            scale: AppSettings().reduceMotion
                                ? 1.0
                                : (0.55 + 0.45 * _fillScaleAnimation.value).clamp(0.55, 1.08),
                            child: Icon(
                              Icons.favorite_rounded,
                              size: widget.size,
                              color: heartColor,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// Smooth morphing play/pause button with curved AnimatedIcon transition
class MorphingPlayPauseButton extends StatefulWidget {
  final bool isPlaying;
  final VoidCallback onTap;
  final double size;
  final double iconSize;

  const MorphingPlayPauseButton({
    super.key,
    required this.isPlaying,
    required this.onTap,
    this.size = 40,
    this.iconSize = 22,
  });

  @override
  State<MorphingPlayPauseButton> createState() => _MorphingPlayPauseButtonState();
}

class _MorphingPlayPauseButtonState extends State<MorphingPlayPauseButton> with SingleTickerProviderStateMixin {
  late AnimationController _morphController;
  late Animation<double> _curvedProgress;

  @override
  void initState() {
    super.initState();
    _morphController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 240),
      value: widget.isPlaying ? 1.0 : 0.0,
    );
    _curvedProgress = CurvedAnimation(
      parent: _morphController,
      curve: Curves.easeInOutCubic,
    );
  }

  @override
  void didUpdateWidget(MorphingPlayPauseButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isPlaying != oldWidget.isPlaying) {
      if (AppSettings().reduceMotion) {
        _morphController.value = widget.isPlaying ? 1.0 : 0.0;
      } else {
        if (widget.isPlaying) {
          _morphController.forward();
        } else {
          _morphController.reverse();
        }
      }
    } else {
      // Keep controller in sync with widget target if animation finished or drifted
      final target = widget.isPlaying ? 1.0 : 0.0;
      if (!_morphController.isAnimating && (_morphController.value - target).abs() > 0.05) {
        _morphController.value = target;
      }
    }
  }

  @override
  void dispose() {
    _morphController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = ArgonTheme.of(context);
    final isRoyalAurum = theme.themeId == 'royal_aurum';
    final isAurora = theme.themeId == 'aurora_dark';
    final artTint = isAurora ? DynamicThemeService().currentDynamicColor : null;
    final auroraPrimary = artTint != null
        ? Color.lerp(ArgonColors.auroraTeal, artTint, 0.32)!
        : ArgonColors.auroraTeal;

    return PressableScale(
      onPressed: widget.onTap,
      scaleDown: 0.92,
      child: RepaintBoundary(
        child: AnimatedContainer(
          duration: ArgonMotion.scaled(const Duration(milliseconds: 220)),
          curve: ArgonMotion.outExpo,
          width: widget.size,
          height: widget.size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: theme.playButtonBackground,
            border: isRoyalAurum
                ? Border.all(
                    color: theme.accent.withValues(alpha: 0.68),
                    width: 1.2,
                  )
                : isAurora
                    ? Border.all(
                        color: ArgonColors.auroraGreen.withValues(alpha: 0.45),
                        width: 1.0,
                      )
                    : Border.all(
                        color: Colors.white.withValues(alpha: theme.isLight ? 0.25 : 0.14),
                        width: 0.8,
                      ),
            boxShadow: [
              BoxShadow(
                color: isRoyalAurum
                    ? const Color(0xFF9E1C3F).withValues(alpha: widget.isPlaying ? 0.32 : 0.20)
                    : isAurora
                        ? auroraPrimary.withValues(alpha: widget.isPlaying ? 0.28 : 0.18)
                        : Colors.black.withValues(alpha: theme.isLight ? 0.14 : 0.34),
                blurRadius: widget.isPlaying ? 16 : 10,
                offset: const Offset(0, 5),
              ),
            ],
          ),
          child: Center(
            child: AnimatedIcon(
              icon: AnimatedIcons.play_pause,
              progress: _curvedProgress,
              size: widget.iconSize,
              color: theme.playButtonForeground,
            ),
          ),
        ),
      ),
    );
  }
}

/// Seek bar with live hover tooltip previewing the time under the cursor
class HoverSeekSlider extends StatefulWidget {
  final double progress;
  final int durationMs;
  final ValueChanged<double> onSeek;
  final String Function(int ms) formatTime;
  final bool isBuffering;
  final bool isLiveOrUnknown;

  const HoverSeekSlider({
    super.key,
    required this.progress,
    required this.durationMs,
    required this.onSeek,
    required this.formatTime,
    this.isBuffering = false,
    this.isLiveOrUnknown = false,
  });

  @override
  State<HoverSeekSlider> createState() => _HoverSeekSliderState();
}

class _HoverSeekSliderState extends State<HoverSeekSlider> {
  bool _isHovered = false;
  double _hoverX = 0;
  double _hoverFraction = 0;
  double? _dragFraction;

  @override
  Widget build(BuildContext context) {
    final isLive = widget.isLiveOrUnknown && widget.durationMs <= 0;
    final theme = ArgonTheme.of(context);

    return LayoutBuilder(
      builder: (context, constraints) {
        final totalWidth = constraints.maxWidth;
        final currentProgress = (_dragFraction ?? widget.progress).clamp(0.0, 1.0);

        return RepaintBoundary(
          child: MouseRegion(
            onEnter: (_) => setState(() => _isHovered = true),
            onExit: (_) => setState(() => _isHovered = false),
            onHover: (event) {
              const trackInset = 12.0;
              final trackSpan = (totalWidth - trackInset * 2).clamp(1.0, totalWidth);
              setState(() {
                _hoverX = event.localPosition.dx.clamp(trackInset, totalWidth - trackInset);
                _hoverFraction = ((_hoverX - trackInset) / trackSpan).clamp(0.0, 1.0);
              });
            },
            child: Stack(
              clipBehavior: Clip.none,
              alignment: Alignment.center,
              children: [
                // Live/Indeterminate Bar when duration is unknown
                if (isLive)
                  Container(
                    height: 4,
                    width: double.infinity,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(2),
                      gradient: LinearGradient(
                        colors: [
                          theme.accent.withValues(alpha: 0.2),
                          theme.accent,
                          theme.accent.withValues(alpha: 0.2),
                        ],
                      ),
                    ),
                  )
                else ...[
                  // Buffering subtle pulse underlay
                  if (widget.isBuffering)
                    Container(
                      height: 4,
                      width: double.infinity,
                      decoration: BoxDecoration(
                        color: theme.isLight ? Colors.black12 : Colors.white.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(2),
                      ),
                      child: ClipRRect(
                        borderRadius: const BorderRadius.all(Radius.circular(2)),
                        child: LinearProgressIndicator(
                          backgroundColor: Colors.transparent,
                          valueColor: AlwaysStoppedAnimation<Color>(theme.accent.withValues(alpha: 0.4)),
                        ),
                      ),
                    ),

                  // Main Interactive Progress Bar supporting Glow / Wave / Plain / Squiggle styles
                  SizedBox(
                    height: 24,
                    child: Builder(
                      builder: (context) {
                        final barStyle = AppSettings().progressBarStyle;
                        final SliderTrackShape trackShape;
                        final SliderComponentShape thumbShape;
                        if (barStyle == 'wave' && !widget.isBuffering) {
                          trackShape = _WaveProgressTrackShape(
                            activeColor: theme.sliderActiveTrack,
                            secondaryColor: theme.secondaryAccent,
                            inactiveColor: theme.sliderInactiveTrack,
                          );
                          thumbShape = _WaveHaloThumbShape(
                            ringColor: theme.sliderActiveTrack,
                            radius: _isHovered || _dragFraction != null ? 7.5 : 5.8,
                          );
                        } else if (barStyle == 'squiggle' && !widget.isBuffering) {
                          trackShape = _SquiggleProgressTrackShape(
                            activeColor: theme.sliderActiveTrack,
                            inactiveColor: theme.sliderInactiveTrack,
                          );
                          thumbShape = _VerticalPillThumbShape(
                            color: theme.sliderActiveTrack,
                            height: _isHovered || _dragFraction != null ? 16.0 : 13.0,
                          );
                        } else if (barStyle == 'plain') {
                          trackShape = const RoundedRectSliderTrackShape();
                          thumbShape = RoundSliderThumbShape(
                            enabledThumbRadius: _isHovered || _dragFraction != null ? 6.0 : 0.0,
                            elevation: _isHovered ? 2 : 0,
                          );
                        } else {
                          trackShape = theme.themeId == 'royal_aurum' && !widget.isBuffering
                              ? const _ChampagneGoldSliderTrackShape()
                              : theme.themeId == 'aurora_dark' && !widget.isBuffering
                                  ? _AuroraGlowSliderTrackShape(
                                      artTint: DynamicThemeService().currentDynamicColor,
                                    )
                                  : _PremiumGlowingTrackShape(
                                      glowColor: theme.sliderActiveTrack,
                                      secondaryColor: theme.secondaryAccent,
                                      isLight: theme.isLight,
                                    );
                          thumbShape = theme.themeId == 'argon_festive'
                              ? _SnowflakeSliderThumbShape(
                                  radius: _isHovered || _dragFraction != null ? 8.5 : 7.0,
                                )
                              : theme.themeId == 'royal_aurum'
                                  ? _GlowingChampagneThumbShape(
                                      enabledThumbRadius:
                                          _isHovered || _dragFraction != null ? 7.5 : 5.5,
                                    )
                                  : theme.themeId == 'aurora_dark'
                                      ? _AuroraGlowThumbShape(
                                          enabledThumbRadius:
                                              _isHovered || _dragFraction != null ? 7.5 : 5.5,
                                        )
                                      : _PremiumGlowingThumbShape(
                                          glowColor: theme.sliderActiveTrack,
                                          coreColor: theme.isLight ? theme.sliderActiveTrack : Colors.white,
                                          enabledThumbRadius:
                                              _isHovered || _dragFraction != null ? 6.8 : 4.6,
                                          isActive: _isHovered || _dragFraction != null,
                                        );
                        }
                        return SliderTheme(
                          data: SliderTheme.of(context).copyWith(
                            trackHeight: barStyle == 'plain'
                                ? (_isHovered || _dragFraction != null ? 6.0 : 4.8)
                                : (_isHovered || _dragFraction != null ? 4.4 : 3.0),
                            trackShape: trackShape,
                            thumbShape: thumbShape,
                            overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
                            activeTrackColor: widget.isBuffering
                                ? (theme.isLight ? Colors.black38 : Colors.white70)
                                : theme.sliderActiveTrack,
                            inactiveTrackColor: theme.sliderInactiveTrack,
                            thumbColor: theme.sliderThumb,
                          ),
                          child: Slider(
                            value: currentProgress,
                            onChangeStart: (val) {
                              if (AppSettings().hapticsEnabled && !Platform.environment.containsKey('FLUTTER_TEST')) {
                                HapticFeedback.selectionClick();
                              }
                              setState(() => _dragFraction = val);
                            },
                            onChanged: (val) {
                              setState(() => _dragFraction = val);
                            },
                            onChangeEnd: (val) {
                              setState(() => _dragFraction = null);
                              widget.onSeek(val);
                            },
                          ),
                        );
                      },
                    ),
                  ),
                ],

                // Floating hover time tooltip
                if (_isHovered && totalWidth > 60 && !isLive)
                  Positioned(
                    left: (_hoverX - 24).clamp(0.0, totalWidth - 48),
                    top: -24,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: theme.surfaceElevated,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: theme.borderLight, width: 1),
                        boxShadow: [
                          BoxShadow(
                            color: theme.isLight ? const Color(0x18281E0A) : Colors.black45,
                            blurRadius: 6,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                      child: Text(
                        widget.formatTime((_hoverFraction * widget.durationMs).round().clamp(0, widget.durationMs)),
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                          color: theme.textPrimary,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Premium thin timeline track with a soft luminous glow along the active progress segment.
class _PremiumGlowingTrackShape extends RoundedRectSliderTrackShape {
  final Color glowColor;
  final Color secondaryColor;
  final bool isLight;

  const _PremiumGlowingTrackShape({
    required this.glowColor,
    required this.secondaryColor,
    required this.isLight,
  });

  @override
  void paint(
    PaintingContext context,
    Offset offset, {
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required Animation<double> enableAnimation,
    required TextDirection textDirection,
    required Offset thumbCenter,
    Offset? secondaryOffset,
    bool isDiscrete = false,
    bool isEnabled = false,
    double additionalActiveTrackHeight = 0,
  }) {
    final trackRect = getPreferredRect(
      parentBox: parentBox,
      offset: offset,
      sliderTheme: sliderTheme,
      isEnabled: isEnabled,
      isDiscrete: isDiscrete,
    );
    final canvas = context.canvas;
    final radius = Radius.circular(trackRect.height / 2);

    // 1. Thin hairline inactive track
    final inactivePaint = Paint()
      ..color = sliderTheme.inactiveTrackColor ??
          (isLight ? Colors.black12 : Colors.white12);
    canvas.drawRRect(RRect.fromRectAndRadius(trackRect, radius), inactivePaint);

    // 2. Active filled segment
    final activeRight = thumbCenter.dx.clamp(trackRect.left, trackRect.right);
    if (activeRight > trackRect.left + 0.5) {
      final activeRect = Rect.fromLTRB(
        trackRect.left,
        trackRect.top,
        activeRight,
        trackRect.bottom,
      );

      // Subtle precision sheen along the active timeline (zero MaskFilter.blur GPU stalls)
      final sheenPaint = Paint()
        ..color = glowColor.withValues(alpha: isLight ? 0.14 : 0.20);
      canvas.drawRRect(
        RRect.fromRectAndRadius(activeRect.inflate(0.9), Radius.circular(trackRect.height)),
        sheenPaint,
      );

      // Crisp tonal gradient active timeline
      final brightTip = Color.lerp(glowColor, Colors.white, isLight ? 0.08 : 0.22)!;
      final activePaint = Paint()
        ..shader = LinearGradient(
          colors: [
            Color.lerp(glowColor, secondaryColor, 0.15) ?? glowColor,
            glowColor,
            brightTip,
          ],
          stops: const [0.0, 0.78, 1.0],
        ).createShader(activeRect);
      canvas.drawRRect(RRect.fromRectAndRadius(activeRect, radius), activePaint);
    }
  }
}

/// Luminous glowing progress indicator orb for the Premium Progress Bar.
class _PremiumGlowingThumbShape extends SliderComponentShape {
  final Color glowColor;
  final Color coreColor;
  final double enabledThumbRadius;
  final bool isActive;

  const _PremiumGlowingThumbShape({
    required this.glowColor,
    required this.coreColor,
    this.enabledThumbRadius = 4.6,
    this.isActive = false,
  });

  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) =>
      Size.fromRadius(enabledThumbRadius + 5);

  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    required bool isDiscrete,
    required TextPainter labelPainter,
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required TextDirection textDirection,
    required double value,
    required double textScaleFactor,
    required Size sizeWithOverflow,
  }) {
    final canvas = context.canvas;
    final r = enabledThumbRadius;

    // Subtle contact shadow + crisp machined thumb (zero MaskFilter.blur GPU stalls)
    canvas.drawCircle(
      center + const Offset(0, 1.2),
      r * (isActive ? 1.42 : 1.18),
      Paint()..color = Colors.black.withValues(alpha: isActive ? 0.22 : 0.14),
    );

    if (isActive) {
      canvas.drawCircle(
        center,
        r * 1.48,
        Paint()..color = glowColor.withValues(alpha: 0.18),
      );
    }

    canvas.drawCircle(
      center,
      r * 1.06,
      Paint()..color = glowColor.withValues(alpha: 0.92),
    );

    canvas.drawCircle(
      center,
      r * 0.72,
      Paint()..color = coreColor,
    );
  }
}

/// Custom snowflake indicator thumb for the Argon Festive theme seekbar.
class _SnowflakeSliderThumbShape extends SliderComponentShape {
  final double radius;

  const _SnowflakeSliderThumbShape({this.radius = 7.0});

  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) =>
      Size.fromRadius(radius + 2);

  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    required bool isDiscrete,
    required TextPainter labelPainter,
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required TextDirection textDirection,
    required double value,
    required double textScaleFactor,
    required Size sizeWithOverflow,
  }) {
    final canvas = context.canvas;
    // Soft crimson & white glow behind snowflake indicator
    canvas.drawCircle(
      center,
      radius * 1.15,
      Paint()..color = const Color(0xFFE5394F).withValues(alpha: 0.35),
    );
    final spokePaint = Paint()
      ..color = Colors.white
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    for (int i = 0; i < 6; i++) {
      final angle = (i * pi) / 3;
      final cosA = cos(angle);
      final sinA = sin(angle);
      final tip = Offset(center.dx + cosA * radius, center.dy + sinA * radius);
      canvas.drawLine(center, tip, spokePaint);

      // Tiny crystal chevron on each spoke when large enough
      final branchOrigin =
          Offset(center.dx + cosA * (radius * 0.56), center.dy + sinA * (radius * 0.56));
      final bLen = radius * 0.32;
      canvas.drawLine(
        branchOrigin,
        Offset(
          branchOrigin.dx + cos(angle + 0.6) * bLen,
          branchOrigin.dy + sin(angle + 0.6) * bLen,
        ),
        spokePaint..strokeWidth = 1.1,
      );
      canvas.drawLine(
        branchOrigin,
        Offset(
          branchOrigin.dx + cos(angle - 0.6) * bLen,
          branchOrigin.dy + sin(angle - 0.6) * bLen,
        ),
        spokePaint..strokeWidth = 1.1,
      );
    }
    canvas.drawCircle(center, 1.7, Paint()..color = const Color(0xFFFF7180));
  }
}

/// Champagne-gold gradient track for Royal Aurum seekbar.
class _ChampagneGoldSliderTrackShape extends RoundedRectSliderTrackShape {
  const _ChampagneGoldSliderTrackShape();

  @override
  void paint(
    PaintingContext context,
    Offset offset, {
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required Animation<double> enableAnimation,
    required TextDirection textDirection,
    required Offset thumbCenter,
    Offset? secondaryOffset,
    bool isDiscrete = false,
    bool isEnabled = false,
    double additionalActiveTrackHeight = 2,
  }) {
    final trackRect = getPreferredRect(
      parentBox: parentBox,
      offset: offset,
      sliderTheme: sliderTheme,
      isEnabled: isEnabled,
      isDiscrete: isDiscrete,
    );
    final radius = Radius.circular(trackRect.height / 2);
    final inactivePaint = Paint()
      ..color = sliderTheme.inactiveTrackColor ?? const Color(0x38E6C16E);
    context.canvas.drawRRect(
      RRect.fromRectAndRadius(trackRect, radius),
      inactivePaint,
    );

    final activeRect = Rect.fromLTRB(
      trackRect.left,
      trackRect.top,
      thumbCenter.dx.clamp(trackRect.left, trackRect.right),
      trackRect.bottom,
    );
    if (activeRect.width > 0) {
      final activePaint = Paint()
        ..shader = const LinearGradient(
          colors: [
            Color(0xFF9E1C3F),
            Color(0xFFE6C16E),
            Color(0xFFF6E3AC),
          ],
        ).createShader(trackRect);
      context.canvas.drawRRect(
        RRect.fromRectAndRadius(activeRect, radius),
        activePaint,
      );
    }
  }
}

/// Glowing champagne indicator thumb for Royal Aurum seekbar.
class _GlowingChampagneThumbShape extends SliderComponentShape {
  final double enabledThumbRadius;

  const _GlowingChampagneThumbShape({this.enabledThumbRadius = 6.0});

  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) =>
      Size.fromRadius(enabledThumbRadius + 4);

  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    required bool isDiscrete,
    required TextPainter labelPainter,
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required TextDirection textDirection,
    required double value,
    required double textScaleFactor,
    required Size sizeWithOverflow,
  }) {
    final canvas = context.canvas;
    canvas.drawCircle(
      center,
      enabledThumbRadius * 1.9,
      Paint()..color = const Color(0xFFE6C16E).withValues(alpha: 0.24),
    );
    canvas.drawCircle(
      center,
      enabledThumbRadius,
      Paint()..color = const Color(0xFFF6E3AC),
    );
    canvas.drawCircle(
      center,
      enabledThumbRadius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = const Color(0xFF9E1C3F),
    );
  }
}

/// Custom seekbar track with iridescent glowing trail for Aurora theme.
class _AuroraGlowSliderTrackShape extends SliderTrackShape with BaseSliderTrackShape {
  final Color? artTint;
  const _AuroraGlowSliderTrackShape({this.artTint});

  @override
  void paint(
    PaintingContext context,
    Offset offset, {
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required Animation<double> enableAnimation,
    required TextDirection textDirection,
    required Offset thumbCenter,
    Offset? secondaryOffset,
    bool isDiscrete = false,
    bool isEnabled = false,
    double additionalActiveTrackHeight = 2,
  }) {
    final trackRect = getPreferredRect(
      parentBox: parentBox,
      offset: offset,
      sliderTheme: sliderTheme,
      isEnabled: isEnabled,
      isDiscrete: isDiscrete,
    );
    final radius = Radius.circular(trackRect.height / 2);
    context.canvas.drawRRect(
      RRect.fromRectAndRadius(trackRect, radius),
      Paint()..color = sliderTheme.inactiveTrackColor ?? Colors.white12,
    );

    final activeRect = Rect.fromLTRB(
      trackRect.left,
      trackRect.top,
      thumbCenter.dx.clamp(trackRect.left, trackRect.right),
      trackRect.bottom,
    );
    if (activeRect.width > 0) {
      final trailEnd = artTint != null
          ? Color.lerp(ArgonColors.auroraViolet, artTint, 0.35)!
          : ArgonColors.auroraViolet;
      final glowRect = activeRect.inflate(2.2);
      context.canvas.drawRRect(
        RRect.fromRectAndRadius(glowRect, radius),
        Paint()..color = ArgonColors.auroraTeal.withValues(alpha: 0.22),
      );
      context.canvas.drawRRect(
        RRect.fromRectAndRadius(activeRect, radius),
        Paint()
          ..shader = LinearGradient(
            colors: [
              trailEnd,
              ArgonColors.auroraTeal,
              ArgonColors.auroraGreen,
            ],
          ).createShader(trackRect),
      );
    }
  }
}

class _AuroraGlowThumbShape extends SliderComponentShape {
  final double enabledThumbRadius;
  const _AuroraGlowThumbShape({this.enabledThumbRadius = 6.0});

  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) =>
      Size.fromRadius(enabledThumbRadius + 5);

  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    required bool isDiscrete,
    required TextPainter labelPainter,
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required TextDirection textDirection,
    required double value,
    required double textScaleFactor,
    required Size sizeWithOverflow,
  }) {
    final canvas = context.canvas;
    canvas.drawCircle(
      center,
      enabledThumbRadius * 2.0,
      Paint()..color = ArgonColors.auroraTeal.withValues(alpha: 0.24),
    );
    canvas.drawCircle(
      center,
      enabledThumbRadius,
      Paint()..color = ArgonColors.auroraGreen,
    );
    canvas.drawCircle(
      center,
      enabledThumbRadius * 0.52,
      Paint()..color = Colors.white,
    );
  }
}

/// Subtle 3D perspective tilt wrapper for album & playlist cards on desktop hover.
/// Max tilt is restrained to ~3 degrees so motion feels tactile and premium, never gimmicky.
class Subtle3DTiltHover extends StatefulWidget {
  final Widget child;
  final double maxTiltRadians;
  final double hoverScale;
  final ValueChanged<bool>? onHoverChanged;

  const Subtle3DTiltHover({
    super.key,
    required this.child,
    this.maxTiltRadians = 0.052, // ~3.0 degrees
    this.hoverScale = 1.02,
    this.onHoverChanged,
  });

  @override
  State<Subtle3DTiltHover> createState() => _Subtle3DTiltHoverState();
}

class _Subtle3DTiltHoverState extends State<Subtle3DTiltHover> {
  bool _hovered = false;
  double _normX = 0.0;
  double _normY = 0.0;

  void _updateTilt(PointerEvent event) {
    if (AppSettings().reduceMotion) return;
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || box.size.width <= 0 || box.size.height <= 0) return;
    final local = event.localPosition;
    final nx = ((local.dx / box.size.width) * 2.0 - 1.0).clamp(-1.0, 1.0);
    final ny = ((local.dy / box.size.height) * 2.0 - 1.0).clamp(-1.0, 1.0);
    if ((nx - _normX).abs() > 0.02 || (ny - _normY).abs() > 0.02) {
      setState(() {
        _normX = nx;
        _normY = ny;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppSettings();
    final isTouchOnly = !kIsWeb && (Platform.isAndroid || Platform.isIOS);
    if (isTouchOnly || s.reduceMotion || s.gamingMode) {
      return widget.child;
    }

    final rx = _hovered ? -_normY * widget.maxTiltRadians : 0.0;
    final ry = _hovered ? _normX * widget.maxTiltRadians : 0.0;
    final scale = _hovered ? widget.hoverScale : 1.0;

    return MouseRegion(
      onEnter: (e) {
        setState(() => _hovered = true);
        widget.onHoverChanged?.call(true);
        _updateTilt(e);
      },
      onHover: _updateTilt,
      onExit: (_) {
        setState(() {
          _hovered = false;
          _normX = 0.0;
          _normY = 0.0;
        });
        widget.onHoverChanged?.call(false);
      },
      child: _hovered
          ? AnimatedContainer(
              duration: ArgonMotion.getDuration(const Duration(milliseconds: 160), false),
              curve: ArgonMotion.outExpo,
              transformAlignment: Alignment.center,
              transform: Matrix4.identity()
                ..setEntry(3, 2, 0.0011)
                ..rotateX(rx)
                ..rotateY(ry)
                ..scaleByDouble(scale, scale, 1.0, 1.0),
              child: widget.child,
            )
          : widget.child,
    );
  }
}

/// Compact animated 5-bar waveform feedback for the volume control.
/// Smoothly scales contour bars with live volume and collapses cleanly when muted.
class VolumeWaveformIndicator extends StatelessWidget {
  final double volume;
  final bool isPlaying;
  final Color? color;
  final VoidCallback? onTap;

  const VolumeWaveformIndicator({
    super.key,
    required this.volume,
    this.isPlaying = false,
    this.color,
    this.onTap,
  });

  static const List<double> _contourWeights = [0.42, 0.82, 1.0, 0.72, 0.48];

  @override
  Widget build(BuildContext context) {
    final theme = ArgonTheme.of(context);
    final v = volume.clamp(0.0, 1.0);
    final isMuted = v <= 0.01;
    final activeColor = color ?? theme.accent;
    final mutedColor = theme.textMuted;
    final duration = AppSettings().reduceMotion
        ? Duration.zero
        : const Duration(milliseconds: 170);

    return Tooltip(
      message: isMuted ? 'Unmute volume' : 'Volume ${(v * 100).round()}% (Click to mute)',
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
          child: SizedBox(
            width: 22,
            height: 16,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: List.generate(_contourWeights.length, (i) {
                final threshold = i / _contourWeights.length;
                final barEnergy = isMuted
                    ? 0.0
                    : ((v - threshold * 0.45) / (1.0 - threshold * 0.45)).clamp(0.0, 1.0);
                final height = isMuted
                    ? 2.2
                    : (3.0 + 12.5 * _contourWeights[i] * (0.25 + 0.75 * barEnergy));
                final barColor = isMuted
                    ? mutedColor.withValues(alpha: 0.45)
                    : (barEnergy > 0.05
                        ? activeColor.withValues(alpha: isPlaying ? 0.92 : 0.75)
                        : theme.textSecondary.withValues(alpha: 0.32));
                return AnimatedContainer(
                  duration: duration,
                  curve: Curves.easeOutCubic,
                  width: 2.6,
                  height: height,
                  decoration: BoxDecoration(
                    color: barColor,
                    borderRadius: BorderRadius.circular(2),
                  ),
                );
              }),
            ),
          ),
        ),
      ),
    );
  }
}

/// Album-art-inspired subtle skeleton shimmer for artwork and shelf loading states.
/// Uses the active theme & optional artwork-seed hue for a quiet, refined luminance sweep.
/// Lightweight zero-ticker tonal placeholder for loading album artwork.
/// Avoids spawning dozens of concurrent 165Hz AnimationControllers during fast scroll.
class AlbumArtSkeletonShimmer extends StatelessWidget {
  final double? width;
  final double? height;
  final BorderRadius borderRadius;
  final Color? tintColor;
  final IconData? centerIcon;

  const AlbumArtSkeletonShimmer({
    super.key,
    this.width,
    this.height,
    this.borderRadius = const BorderRadius.all(Radius.circular(12)),
    this.tintColor,
    this.centerIcon,
  });

  @override
  Widget build(BuildContext context) {
    final theme = ArgonTheme.of(context);
    final tint = tintColor ?? theme.accent;
    final base = Color.lerp(theme.surfaceElevated, tint, theme.isLight ? 0.08 : 0.12)!;
    final deep = Color.lerp(theme.surfaceCard, tint, theme.isLight ? 0.04 : 0.06)!;
    final highlight = Color.lerp(
      base,
      theme.isLight ? Colors.white : tint,
      theme.isLight ? 0.36 : 0.16,
    )!;

    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [deep, base, highlight, deep],
          stops: const [0.0, 0.38, 0.56, 1.0],
        ),
      ),
      child: centerIcon == null
          ? null
          : Center(
              child: Icon(
                centerIcon,
                size: (width != null ? (width! * 0.32).clamp(18.0, 56.0) : 32.0),
                color: theme.textMuted.withValues(alpha: 0.22),
              ),
            ),
    );
  }
}

/// Fluid lift-and-glow decorator for ReorderableListView queue items.
Widget buildFluidQueueProxyDecorator(
  Widget child,
  int index,
  Animation<double> animation,
  ArgonThemeData theme,
) {
  return AnimatedBuilder(
    animation: animation,
    builder: (context, _) {
      final t = Curves.easeOutCubic.transform(animation.value);
      final scale = lerpDouble(1.0, 1.022, t) ?? 1.0;
      final elevation = lerpDouble(0.0, 14.0, t) ?? 0.0;
      return Transform.scale(
        scale: scale,
        child: Material(
          color: Colors.transparent,
          elevation: elevation,
          shadowColor: theme.accent.withValues(alpha: 0.24 * t),
          borderRadius: BorderRadius.circular(10),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: theme.surfaceElevated.withValues(alpha: 0.94),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: theme.accent.withValues(alpha: 0.38 * t),
                width: 1.0,
              ),
            ),
            child: child,
          ),
        ),
      );
    },
    child: child,
  );
}

class _WaveProgressTrackShape extends SliderTrackShape {
  final Color activeColor;
  final Color secondaryColor;
  final Color inactiveColor;

  const _WaveProgressTrackShape({
    required this.activeColor,
    required this.secondaryColor,
    required this.inactiveColor,
  });

  @override
  Rect getPreferredRect({
    required RenderBox parentBox,
    Offset offset = Offset.zero,
    required SliderThemeData sliderTheme,
    bool isEnabled = false,
    bool isDiscrete = false,
  }) {
    final trackHeight = sliderTheme.trackHeight ?? 3.2;
    final trackLeft = offset.dx + 10;
    final trackTop = offset.dy + (parentBox.size.height - trackHeight) / 2;
    final trackWidth = (parentBox.size.width - 20).clamp(1.0, double.infinity);
    return Rect.fromLTWH(trackLeft, trackTop, trackWidth, trackHeight);
  }

  @override
  void paint(
    PaintingContext context,
    Offset offset, {
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required Animation<double> enableAnimation,
    required Offset thumbCenter,
    Offset? secondaryOffset,
    bool isEnabled = false,
    bool isDiscrete = false,
    required TextDirection textDirection,
  }) {
    final canvas = context.canvas;
    final rect = getPreferredRect(
      parentBox: parentBox,
      offset: offset,
      sliderTheme: sliderTheme,
    );
    final cy = rect.center.dy;
    final splitX = thumbCenter.dx.clamp(rect.left, rect.right);

    canvas.drawLine(
      Offset(splitX, cy),
      Offset(rect.right, cy),
      Paint()
        ..color = inactiveColor
        ..strokeWidth = rect.height
        ..strokeCap = StrokeCap.round,
    );

    final activeSpan = splitX - rect.left;
    if (activeSpan > 12) {
      final crestStart = rect.left + activeSpan * 0.14;
      final crestMid = rect.left + activeSpan * 0.54;
      final crestEnd = rect.left + activeSpan * 0.92;
      final outerWave = Path()
        ..moveTo(crestStart, cy)
        ..quadraticBezierTo(crestMid, cy - 9.5, crestEnd, cy)
        ..close();
      canvas.drawPath(outerWave, Paint()..color = activeColor.withValues(alpha: 0.42));

      final innerWave = Path()
        ..moveTo(rect.left + activeSpan * 0.34, cy)
        ..quadraticBezierTo(rect.left + activeSpan * 0.65, cy - 6.5, crestEnd, cy)
        ..close();
      canvas.drawPath(
        innerWave,
        Paint()..color = Color.lerp(activeColor, Colors.white, 0.45)!.withValues(alpha: 0.72),
      );
    }

    canvas.drawLine(
      Offset(rect.left, cy),
      Offset(splitX, cy),
      Paint()
        ..color = activeColor
        ..strokeWidth = rect.height
        ..strokeCap = StrokeCap.round,
    );
  }
}

class _WaveHaloThumbShape extends SliderComponentShape {
  final Color ringColor;
  final double radius;

  const _WaveHaloThumbShape({required this.ringColor, required this.radius});

  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) => Size.fromRadius(radius + 3);

  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    required bool isDiscrete,
    required TextPainter labelPainter,
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required TextDirection textDirection,
    required double value,
    required double textScaleFactor,
    required Size sizeWithOverflow,
  }) {
    final canvas = context.canvas;
    canvas.drawCircle(
      center,
      radius + 3.5,
      Paint()..color = Colors.white.withValues(alpha: 0.22),
    );
    canvas.drawCircle(center, radius, Paint()..color = Colors.white);
    canvas.drawCircle(center, radius * 0.55, Paint()..color = ringColor);
  }
}

class _SquiggleProgressTrackShape extends SliderTrackShape {
  final Color activeColor;
  final Color inactiveColor;

  const _SquiggleProgressTrackShape({
    required this.activeColor,
    required this.inactiveColor,
  });

  @override
  Rect getPreferredRect({
    required RenderBox parentBox,
    Offset offset = Offset.zero,
    required SliderThemeData sliderTheme,
    bool isEnabled = false,
    bool isDiscrete = false,
  }) {
    final trackHeight = sliderTheme.trackHeight ?? 3.0;
    final trackLeft = offset.dx + 10;
    final trackTop = offset.dy + (parentBox.size.height - trackHeight) / 2;
    final trackWidth = (parentBox.size.width - 20).clamp(1.0, double.infinity);
    return Rect.fromLTWH(trackLeft, trackTop, trackWidth, trackHeight);
  }

  @override
  void paint(
    PaintingContext context,
    Offset offset, {
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required Animation<double> enableAnimation,
    required Offset thumbCenter,
    Offset? secondaryOffset,
    bool isEnabled = false,
    bool isDiscrete = false,
    required TextDirection textDirection,
  }) {
    final canvas = context.canvas;
    final rect = getPreferredRect(
      parentBox: parentBox,
      offset: offset,
      sliderTheme: sliderTheme,
    );
    final cy = rect.center.dy;
    final splitX = thumbCenter.dx.clamp(rect.left, rect.right);

    canvas.drawLine(
      Offset(splitX + 3, cy),
      Offset(rect.right, cy),
      Paint()
        ..color = inactiveColor
        ..strokeWidth = rect.height
        ..strokeCap = StrokeCap.round,
    );

    final activeEnd = (splitX - 3).clamp(rect.left, rect.right);
    final span = activeEnd - rect.left;
    if (span > 2) {
      final path = Path();
      final steps = (span / 3).round().clamp(8, 96);
      for (int i = 0; i <= steps; i++) {
        final t = i / steps;
        final x = rect.left + span * t;
        final y = cy + sin((x - rect.left) * 0.24) * 3.8;
        if (i == 0) {
          path.moveTo(x, y);
        } else {
          path.lineTo(x, y);
        }
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = Color.lerp(activeColor, Colors.white, 0.25)!
          ..strokeWidth = rect.height
          ..strokeCap = StrokeCap.round
          ..style = PaintingStyle.stroke,
      );
    }
  }
}

class _VerticalPillThumbShape extends SliderComponentShape {
  final Color color;
  final double height;

  const _VerticalPillThumbShape({required this.color, required this.height});

  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) => Size(6, height);

  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    required bool isDiscrete,
    required TextPainter labelPainter,
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required TextDirection textDirection,
    required double value,
    required double textScaleFactor,
    required Size sizeWithOverflow,
  }) {
    context.canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: center, width: 3.6, height: height),
        const Radius.circular(2),
      ),
      Paint()..color = color,
    );
  }
}
