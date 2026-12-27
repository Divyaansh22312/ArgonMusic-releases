import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import '../../domain/visualizer/visualizer_service.dart';
import 'argon_colors.dart';
import 'argon_custom_theme.dart';
import 'argon_theme.dart';
import 'dynamic_theme_service.dart';

/// Singleton cache for compiled fragment shaders and theme atmospheric metrics.
class ThemeShaderCache {
  static ui.FragmentProgram? _auroraProgram;
  static bool _auroraLoadAttempted = false;

  static ui.FragmentProgram? get auroraProgram => _auroraProgram;

  static Future<ui.FragmentProgram?> ensureAuroraLoaded() async {
    if (_auroraLoadAttempted) return _auroraProgram;
    _auroraLoadAttempted = true;
    try {
      _auroraProgram = await ui.FragmentProgram.fromAsset('shaders/aurora.frag');
    } catch (_) {
      _auroraProgram = null;
    }
    return _auroraProgram;
  }
}

/// Lightweight shared scroll & hover hue driver for Aurora's iridescent glass edges.
class ThemeIridescentController {
  ThemeIridescentController._();
  static final ValueNotifier<double> huePhaseNotifier = ValueNotifier<double>(0.0);

  static double _lastOffset = 0.0;

  static void updateFromScrollOffset(double pixels) {
    if ((pixels - _lastOffset).abs() < 6.0) return;
    _lastOffset = pixels;
    huePhaseNotifier.value = (pixels * 0.0022) % 1.0;
  }
}

class _SnowFlake {
  double x; // Normalized 0..1
  double y; // Normalized 0..1
  final int depthLayer; // 0 = far, 1 = mid, 2 = near
  final double radius;
  final double fallSpeed; // Screens per second
  final double swayAmp;
  final double swayFreq;
  final double swayPhase;
  final double twinklePhase;
  final double baseAlpha;
  final bool hasCrystal;

  _SnowFlake({
    required this.x,
    required this.y,
    required this.depthLayer,
    required this.radius,
    required this.fallSpeed,
    required this.swayAmp,
    required this.swayFreq,
    required this.swayPhase,
    required this.twinklePhase,
    required this.baseAlpha,
    required this.hasCrystal,
  });
}

/// Pooled, lifecycle-aware, frame-time-adaptive particle system for Christmas / Argon Festive.
class PooledSnowfallController {
  static const int maxPoolSize = 160;
  final List<_SnowFlake> _pool;
  double _elapsedSeconds = 0.0;
  double _lastTickSeconds = 0.0;
  double _smoothedFrameMs = 16.6;
  double _budgetScale = 1.0;

  PooledSnowfallController({int seed = 20251225}) : _pool = _buildPool(seed);

  static List<_SnowFlake> _buildPool(int seed) {
    final rng = math.Random(seed);
    return List<_SnowFlake>.generate(maxPoolSize, (i) {
      final layer = i < 70 ? 0 : (i < 128 ? 1 : 2);
      final radius = switch (layer) {
        0 => 1.2 + rng.nextDouble() * 0.85,
        1 => 2.1 + rng.nextDouble() * 1.15,
        _ => 3.3 + rng.nextDouble() * 1.6,
      };
      final fallSpeed = switch (layer) {
        0 => 0.028 + rng.nextDouble() * 0.018,
        1 => 0.052 + rng.nextDouble() * 0.028,
        _ => 0.082 + rng.nextDouble() * 0.036,
      };
      final swayAmp = switch (layer) {
        0 => 0.010 + rng.nextDouble() * 0.008,
        1 => 0.018 + rng.nextDouble() * 0.012,
        _ => 0.026 + rng.nextDouble() * 0.016,
      };
      final baseAlpha = switch (layer) {
        0 => 0.28 + rng.nextDouble() * 0.16,
        1 => 0.45 + rng.nextDouble() * 0.22,
        _ => 0.65 + rng.nextDouble() * 0.25,
      };
      return _SnowFlake(
        x: rng.nextDouble(),
        y: rng.nextDouble(),
        depthLayer: layer,
        radius: radius,
        fallSpeed: fallSpeed,
        swayAmp: swayAmp,
        swayFreq: 0.45 + rng.nextDouble() * 0.55,
        swayPhase: rng.nextDouble() * math.pi * 2,
        twinklePhase: rng.nextDouble() * math.pi * 2,
        baseAlpha: baseAlpha,
        hasCrystal: layer == 2 && i % 3 == 0,
      );
    }, growable: false);
  }

  double get elapsedSeconds => _elapsedSeconds;
  double get smoothedFrameMs => _smoothedFrameMs;
  double get budgetScale => _budgetScale;
  List<_SnowFlake> get pool => _pool;

  static int targetCountForIntensity(String intensity) {
    switch (intensity) {
      case 'Off':
        return 0;
      case 'Light':
        return 45;
      case 'Heavy':
        return 160;
      case 'Medium':
      default:
        return 95;
    }
  }

  int activeFlakeCount(String intensity, {bool reduceMotion = false}) {
    final target = targetCountForIntensity(intensity);
    if (target == 0) return 0;
    final cap = reduceMotion ? (target * 0.65).round() : (target * _budgetScale).round();
    return cap.clamp(math.min(18, target), maxPoolSize);
  }

  /// Advances particle simulation deterministically by [dtSeconds] and adapts particle
  /// count automatically if measured frame time rises above the 60 fps budget.
  void step(double dtSeconds, {double? measuredFrameMs, double speedScale = 1.0}) {
    final clampedDt = dtSeconds.clamp(0.0, 0.05);
    final frameMs = measuredFrameMs ?? (dtSeconds * 1000.0).clamp(4.0, 60.0);
    _smoothedFrameMs = _smoothedFrameMs * 0.85 + frameMs * 0.15;

    if (_smoothedFrameMs > 18.5) {
      _budgetScale = math.max(0.40, _budgetScale - 0.05);
    } else if (_smoothedFrameMs < 15.0 && _budgetScale < 1.0) {
      _budgetScale = math.min(1.0, _budgetScale + 0.02);
    }

    final effectiveDt = clampedDt * speedScale;
    _elapsedSeconds += effectiveDt;
    for (int i = 0; i < _pool.length; i++) {
      final f = _pool[i];
      f.y = (f.y + f.fallSpeed * effectiveDt) % 1.0;
    }
  }

  void tickElapsed(Duration elapsed, {double speedScale = 1.0}) {
    final nowSec = elapsed.inMicroseconds / 1000000.0;
    if (_lastTickSeconds <= 0.0) {
      _lastTickSeconds = nowSec;
      return;
    }
    final dt = nowSec - _lastTickSeconds;
    _lastTickSeconds = nowSec;
    if (dt > 0) {
      step(dt, speedScale: speedScale);
    }
  }

  void resetClock() {
    _lastTickSeconds = 0.0;
  }
}

/// Lightweight, single-painter, non-blocking 3-depth snowfall overlay.
class FestiveSnowfallLayer extends StatefulWidget {
  final String intensity;
  final bool reduceMotion;
  final bool highPerformanceMode;
  final double opacityScale;
  final PooledSnowfallController? controllerOverride;

  const FestiveSnowfallLayer({
    super.key,
    required this.intensity,
    required this.reduceMotion,
    this.highPerformanceMode = false,
    this.opacityScale = 1.0,
    this.controllerOverride,
  });

  @override
  State<FestiveSnowfallLayer> createState() => FestiveSnowfallLayerState();
}

class FestiveSnowfallLayerState extends State<FestiveSnowfallLayer>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final PooledSnowfallController _snow;
  Ticker? _ticker;
  bool _isLifecyclePaused = false;
  final ValueNotifier<int> _paintRevision = ValueNotifier<int>(0);

  @visibleForTesting
  PooledSnowfallController get snowController => _snow;

  @visibleForTesting
  bool get isPausedByLifecycle => _isLifecyclePaused;

  @visibleForTesting
  bool get isTickerRunning => _ticker?.isActive ?? false;

  @override
  void initState() {
    super.initState();
    _snow = widget.controllerOverride ?? PooledSnowfallController();
    WidgetsBinding.instance.addObserver(this);
    _syncTickerState();
  }

  @override
  void didUpdateWidget(covariant FestiveSnowfallLayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.intensity != widget.intensity ||
        oldWidget.reduceMotion != widget.reduceMotion ||
        oldWidget.highPerformanceMode != widget.highPerformanceMode) {
      _syncTickerState();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // On desktop (Windows/macOS/Linux), losing focus emits AppLifecycleState.inactive while
    // the window remains visible on screen; only pause when actually paused/hidden/detached.
    final shouldPause = state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached;
    if (_isLifecyclePaused != shouldPause) {
      _isLifecyclePaused = shouldPause;
      _syncTickerState();
    }
  }

  double _lastPaintSec = 0.0;

  void _syncTickerState() {
    // Cap snowfall repaints to ~30fps so 165Hz displays stay cool & <1% idle CPU
    final shouldAnimate = widget.intensity != 'Off' &&
        !widget.highPerformanceMode &&
        !_isLifecyclePaused &&
        !Platform.environment.containsKey('FLUTTER_TEST');

    if (shouldAnimate) {
      _ticker ??= createTicker((elapsed) {
        final nowSec = elapsed.inMicroseconds / 1000000.0;
        if (nowSec - _lastPaintSec < 0.032) return;
        _lastPaintSec = nowSec;
        final speedScale = widget.reduceMotion ? 0.35 : 1.0;
        _snow.tickElapsed(elapsed, speedScale: speedScale);
        _paintRevision.value++;
      });
      if (!_ticker!.isActive) {
        _lastPaintSec = 0.0;
        _snow.resetClock();
        _ticker!.start();
      }
    } else {
      _ticker?.stop();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ticker?.dispose();
    _paintRevision.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.intensity == 'Off') return const SizedBox.shrink();

    return IgnorePointer(
      child: RepaintBoundary(
        child: ValueListenableBuilder<int>(
          valueListenable: _paintRevision,
          builder: (context, _, _) {
            final count = _snow.activeFlakeCount(
              widget.intensity,
              reduceMotion: widget.reduceMotion,
            );
            return CustomPaint(
              painter: _PooledSnowPainter(
                flakes: _snow.pool,
                activeCount: count,
                elapsedSeconds: _snow.elapsedSeconds,
                reduceMotion: widget.reduceMotion,
                opacityScale: widget.opacityScale,
              ),
              size: Size.infinite,
            );
          },
        ),
      ),
    );
  }
}

class _PooledSnowPainter extends CustomPainter {
  final List<_SnowFlake> flakes;
  final int activeCount;
  final double elapsedSeconds;
  final bool reduceMotion;
  final double opacityScale;

  _PooledSnowPainter({
    required this.flakes,
    required this.activeCount,
    required this.elapsedSeconds,
    required this.reduceMotion,
    required this.opacityScale,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0 || activeCount <= 0) return;

    final fillPaint = Paint()..style = PaintingStyle.fill;
    // Zero MaskFilter.blur: soft layered translucent circles look identical with 0 GPU blur passes
    final haloPaint = Paint()..style = PaintingStyle.fill;
    final crystalPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.85
      ..strokeCap = StrokeCap.round;

    final limit = math.min(activeCount, flakes.length);
    for (int i = 0; i < limit; i++) {
      final f = flakes[i];
      final sway = reduceMotion
          ? 0.0
          : math.sin(elapsedSeconds * f.swayFreq * math.pi * 2 + f.swayPhase) *
              f.swayAmp *
              size.width;
      final px = ((f.x * size.width) + sway) % size.width;
      final py = (f.y * size.height) % size.height;

      final twinkle = reduceMotion
          ? 0.92
          : (0.76 + 0.24 * math.sin(elapsedSeconds * 1.9 + f.twinklePhase));
      final alpha = (f.baseAlpha * twinkle * opacityScale).clamp(0.06, 0.92);

      final center = Offset(px, py);

      // Depth layer 1 & 2 get subtle softness halo without heavy blur passes
      if (f.depthLayer == 2) {
        haloPaint.color = const Color(0xFFFFFFFF).withValues(alpha: alpha * 0.35);
        canvas.drawCircle(center, f.radius * 1.65, haloPaint);
      } else if (f.depthLayer == 1) {
        fillPaint.color = const Color(0xFFEAF6FF).withValues(alpha: alpha * 0.30);
        canvas.drawCircle(center, f.radius * 1.4, fillPaint);
      }

      fillPaint.color = Colors.white.withValues(alpha: alpha);
      canvas.drawCircle(center, f.radius, fillPaint);

      if (f.hasCrystal) {
        crystalPaint.color = Colors.white.withValues(alpha: alpha * 0.72);
        final arm = f.radius * 1.55;
        final rot = reduceMotion ? 0.2 : elapsedSeconds * 0.35 + f.swayPhase;
        for (int a = 0; a < 3; a++) {
          final ang = rot + a * (math.pi / 3);
          final dx = math.cos(ang) * arm;
          final dy = math.sin(ang) * arm;
          canvas.drawLine(Offset(px - dx, py - dy), Offset(px + dx, py + dy), crystalPaint);
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _PooledSnowPainter oldDelegate) =>
      oldDelegate.activeCount != activeCount ||
      oldDelegate.reduceMotion != reduceMotion ||
      (oldDelegate.opacityScale - opacityScale).abs() > 0.01 ||
      (oldDelegate.elapsedSeconds - elapsedSeconds).abs() > 0.001;
}

/// Animated Aurora Dark atmospheric background with reduced-resolution cached shader + starfield + beat glow.
class AuroraShaderBackdrop extends StatefulWidget {
  final bool reduceMotion;
  final bool highPerformanceMode;
  final bool isLight;

  const AuroraShaderBackdrop({
    super.key,
    required this.reduceMotion,
    required this.highPerformanceMode,
    required this.isLight,
  });

  @override
  State<AuroraShaderBackdrop> createState() => _AuroraShaderBackdropState();
}

class _AuroraShaderBackdropState extends State<AuroraShaderBackdrop>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  Ticker? _ticker;
  double _time = 0.0;
  int _lastTickMs = 0;
  double _smoothedBeat = 0.0;
  bool _isLifecyclePaused = false;
  ui.FragmentProgram? _program;
  final ValueNotifier<int> _repaintTick = ValueNotifier<int>(0);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _program = ThemeShaderCache.auroraProgram;
    if (_program == null && !Platform.environment.containsKey('FLUTTER_TEST')) {
      ThemeShaderCache.ensureAuroraLoaded().then((prog) {
        if (mounted && prog != null) {
          setState(() => _program = prog);
        }
      });
    }
    VisualizerService.instance.frameNotifier.addListener(_onFftFrame);
    _syncTicker();
  }

  void _onFftFrame() {
    if (widget.reduceMotion || widget.highPerformanceMode || widget.isLight) {
      _smoothedBeat = 0.0;
      return;
    }
    final bands = VisualizerService.instance.frameNotifier.value.bands;
    if (bands.isEmpty) return;
    double bass = 0.0;
    final count = math.min(5, bands.length);
    for (int i = 0; i < count; i++) {
      bass += bands[i];
    }
    bass /= count;
    _smoothedBeat = (_smoothedBeat * 0.72 + bass * 0.28).clamp(0.0, 1.0);
  }

  @override
  void didUpdateWidget(covariant AuroraShaderBackdrop oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.reduceMotion != widget.reduceMotion ||
        oldWidget.highPerformanceMode != widget.highPerformanceMode ||
        oldWidget.isLight != widget.isLight) {
      _syncTicker();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final paused = state != AppLifecycleState.resumed;
    if (_isLifecyclePaused != paused) {
      _isLifecyclePaused = paused;
      _syncTicker();
    }
  }

  void _syncTicker() {
    final animate = !widget.reduceMotion &&
        !widget.highPerformanceMode &&
        !_isLifecyclePaused &&
        !Platform.environment.containsKey('FLUTTER_TEST');

    if (animate) {
      // Throttle Aurora full-screen shader to ~12 fps on desktop (83ms) and ~20 fps
      // on mobile so the slow organic drift stays silky without burning GPU/CPU.
      final minIntervalMs = Platform.isWindows || Platform.isLinux ? 83 : 50;
      _ticker ??= createTicker((elapsed) {
        final ms = elapsed.inMilliseconds;
        if (ms - _lastTickMs < minIntervalMs) return;
        _lastTickMs = ms;
        _time = ms / 1000.0;
        _repaintTick.value++;
      });
      if (!_ticker!.isActive) _ticker!.start();
    } else {
      _ticker?.stop();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    VisualizerService.instance.frameNotifier.removeListener(_onFftFrame);
    _ticker?.dispose();
    _repaintTick.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: ListenableBuilder(
        listenable: Listenable.merge([_repaintTick, DynamicThemeService()]),
        builder: (context, _) {
          final artColor = DynamicThemeService().currentDynamicColor;
          return CustomPaint(
            painter: _AuroraSkyPainter(
              program: widget.isLight ? null : _program,
              time: _time,
              beat: widget.reduceMotion ? 0.0 : _smoothedBeat,
              reduceMotion: widget.reduceMotion,
              isLight: widget.isLight,
              artColor: artColor,
            ),
            size: Size.infinite,
          );
        },
      ),
    );
  }
}

class _AuroraSkyPainter extends CustomPainter {
  final ui.FragmentProgram? program;
  final double time;
  final double beat;
  final bool reduceMotion;
  final bool isLight;
  final Color? artColor;

  _AuroraSkyPainter({
    required this.program,
    required this.time,
    required this.beat,
    required this.reduceMotion,
    required this.isLight,
    required this.artColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    final rect = Offset.zero & size;

    if (isLight) {
      _paintAuroraLight(canvas, size, rect);
      return;
    }

    if (program != null && !reduceMotion) {
      // Reduced resolution (0.35x) shader evaluation upscaled smoothly onto the viewport
      const double scale = 0.35;
      final scaledW = math.max(1.0, size.width * scale);
      final scaledH = math.max(1.0, size.height * scale);

      final shader = program!.fragmentShader();
      shader.setFloat(0, scaledW);
      shader.setFloat(1, scaledH);
      shader.setFloat(2, time);
      shader.setFloat(3, beat);
      shader.setFloat(4, reduceMotion ? 1.0 : 0.0);

      void setVec4(int idx, Color c, [double? alphaOverride]) {
        shader.setFloat(idx, c.r);
        shader.setFloat(idx + 1, c.g);
        shader.setFloat(idx + 2, c.b);
        shader.setFloat(idx + 3, alphaOverride ?? c.a);
      }

      setVec4(5, ArgonColors.auroraDarkBgTop);
      setVec4(9, ArgonColors.auroraDarkBgBottom);
      setVec4(13, ArgonColors.auroraTeal);
      setVec4(17, ArgonColors.auroraGreen);
      setVec4(21, ArgonColors.auroraViolet);
      setVec4(25, ArgonColors.auroraMagenta);
      setVec4(
        29,
        artColor ?? ArgonColors.auroraTeal,
        artColor != null ? 0.32 : 0.0,
      );

      canvas.save();
      canvas.scale(1.0 / scale, 1.0 / scale);
      canvas.drawRect(
        Rect.fromLTWH(0, 0, scaledW, scaledH),
        Paint()
          ..shader = shader
          ..filterQuality = FilterQuality.medium,
      );
      canvas.restore();
    } else {
      // Calm static / CPU fallback Aurora gradient
      canvas.drawRect(
        rect,
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              ArgonColors.auroraDarkBgTop,
              ArgonColors.auroraDarkBgBottom,
              Color(0xFF070C18),
            ],
          ).createShader(rect),
      );

      final drift = reduceMotion ? 0.0 : math.sin(time * 0.45) * 0.06;
      final glowBoost = reduceMotion ? 0.0 : beat * 0.14;
      final ribbon1 = Offset(size.width * (0.34 + drift), size.height * 0.25);
      final r1 = size.width * 0.56;
      canvas.drawCircle(
        ribbon1,
        r1,
        Paint()
          ..shader = RadialGradient(
            colors: [
              ArgonColors.auroraTeal.withValues(alpha: 0.20 + glowBoost),
              ArgonColors.auroraGreen.withValues(alpha: 0.10 + glowBoost * 0.5),
              Colors.transparent,
            ],
            stops: const [0.0, 0.48, 1.0],
          ).createShader(Rect.fromCircle(center: ribbon1, radius: r1)),
      );

      final ribbon2 = Offset(size.width * (0.72 - drift), size.height * 0.34);
      final r2 = size.width * 0.50;
      canvas.drawCircle(
        ribbon2,
        r2,
        Paint()
          ..shader = RadialGradient(
            colors: [
              ArgonColors.auroraViolet.withValues(alpha: 0.18 + glowBoost),
              ArgonColors.auroraMagenta.withValues(alpha: 0.08),
              Colors.transparent,
            ],
            stops: const [0.0, 0.50, 1.0],
          ).createShader(Rect.fromCircle(center: ribbon2, radius: r2)),
      );
    }

    // Soft twinkling star field
    final starPaint = Paint()..style = PaintingStyle.fill;
    for (int i = 0; i < 42; i++) {
      final sx = (((i * 97 + 13) % 1000) / 1000.0) * size.width;
      final sy = (((i * 53 + 29) % 1000) / 1000.0) * (size.height * 0.65);
      final twinkle = reduceMotion
          ? 0.55
          : 0.28 + 0.55 * (0.5 + 0.5 * math.sin(time * (0.9 + (i % 4) * 0.3) + i));
      starPaint.color = const Color(0xFFF0F7FF).withValues(alpha: twinkle.clamp(0.10, 0.80));
      canvas.drawCircle(Offset(sx, sy), (i % 3 == 0) ? 1.35 : 0.85, starPaint);
    }
  }

  void _paintAuroraLight(Canvas canvas, Size size, Rect rect) {
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            ArgonColors.auroraLightBg,
            ArgonColors.auroraLightBgSecondary,
            Color(0xFFEAF7FA),
          ],
        ).createShader(rect),
    );
    final drift = reduceMotion ? 0.0 : math.sin(time * 0.4) * 0.04;
    final topGlow = Offset(size.width * (0.75 + drift), size.height * 0.18);
    final r = (size.width * 0.55).clamp(240.0, 760.0);
    canvas.drawCircle(
      topGlow,
      r,
      Paint()
        ..shader = RadialGradient(
          colors: [
            ArgonColors.auroraTeal.withValues(alpha: 0.22),
            ArgonColors.auroraGreen.withValues(alpha: 0.14),
            Colors.transparent,
          ],
        ).createShader(Rect.fromCircle(center: topGlow, radius: r)),
    );
  }

  @override
  bool shouldRepaint(covariant _AuroraSkyPainter oldDelegate) =>
      oldDelegate.program != program ||
      oldDelegate.reduceMotion != reduceMotion ||
      oldDelegate.isLight != isLight ||
      oldDelegate.artColor != artColor ||
      (oldDelegate.beat - beat).abs() > 0.02 ||
      (oldDelegate.time - time).abs() > 0.015;
}

/// Procedural pattern painters for Nebula, Riso, Seigaiha, Chesterfield, Ember, Lagoon, Arctic Moss.
void paintThemePatternBackdrop({
  required Canvas canvas,
  required Size size,
  required ArgonThemeData theme,
  required ArgonThemePattern pattern,
  required double phase,
  required bool reduceMotion,
}) {
  if (size.width <= 0 || size.height <= 0) return;
  final rect = Offset.zero & size;
  final drift = reduceMotion ? 0.0 : math.sin(phase * math.pi * 2);
  final cosDrift = reduceMotion ? 0.0 : math.cos(phase * math.pi * 2);

  canvas.drawRect(
    rect,
    Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [theme.background, theme.backgroundSecondary],
      ).createShader(rect),
  );

  switch (pattern) {
    case ArgonThemePattern.nebula:
      _paintNebula(canvas, size, theme, drift, cosDrift, phase, reduceMotion);
      break;
    case ArgonThemePattern.riso:
      _paintRiso(canvas, size, theme);
      break;
    case ArgonThemePattern.seigaiha:
      _paintSeigaiha(canvas, size, theme, drift);
      break;
    case ArgonThemePattern.chesterfield:
      _paintChesterfield(canvas, size, theme);
      break;
    case ArgonThemePattern.ember:
      _paintEmber(canvas, size, theme, drift, phase, reduceMotion);
      break;
    case ArgonThemePattern.lagoon:
      _paintLagoon(canvas, size, theme, drift, cosDrift);
      break;
    case ArgonThemePattern.arcticMoss:
      _paintArcticMoss(canvas, size, theme, drift);
      break;
    case ArgonThemePattern.none:
    case ArgonThemePattern.aurora:
    case ArgonThemePattern.snow:
      break;
  }
}

void _paintNebula(
  Canvas canvas,
  Size size,
  ArgonThemeData theme,
  double drift,
  double cosDrift,
  double phase,
  bool reduceMotion,
) {
  final c1 = Offset(size.width * (0.28 + drift * 0.03), size.height * 0.28);
  final r1 = (size.width * 0.56).clamp(240.0, 820.0);
  canvas.drawCircle(
    c1,
    r1,
    Paint()
      ..shader = RadialGradient(
        colors: [
          theme.accent.withValues(alpha: 0.22),
          theme.secondaryAccent.withValues(alpha: 0.09),
          Colors.transparent,
        ],
      ).createShader(Rect.fromCircle(center: c1, radius: r1)),
  );

  final c2 = Offset(size.width * (0.76 - cosDrift * 0.03), size.height * 0.68);
  final r2 = (size.width * 0.50).clamp(220.0, 740.0);
  canvas.drawCircle(
    c2,
    r2,
    Paint()
      ..shader = RadialGradient(
        colors: [
          theme.secondaryAccent.withValues(alpha: 0.16),
          theme.accent.withValues(alpha: 0.06),
          Colors.transparent,
        ],
      ).createShader(Rect.fromCircle(center: c2, radius: r2)),
  );

  final starPaint = Paint()..style = PaintingStyle.fill;
  for (int i = 0; i < 64; i++) {
    final sx = (((i * 89 + 17) % 1000) / 1000.0) * size.width;
    final sy = (((i * 61 + 31) % 1000) / 1000.0) * size.height;
    final twinkle = reduceMotion
        ? 0.55
        : 0.30 + 0.55 * (0.5 + 0.5 * math.sin(phase * math.pi * 4 + i));
    starPaint.color = Colors.white.withValues(alpha: twinkle.clamp(0.12, 0.85));
    canvas.drawCircle(Offset(sx, sy), (i % 5 == 0) ? 1.45 : 0.8, starPaint);
  }
}

void _paintRiso(Canvas canvas, Size size, ArgonThemeData theme) {
  // Subtle risograph halftone dot grid + micro-misregistered print ink wash
  final dotPaint = Paint()
    ..color = (theme.isLight ? Colors.black : Colors.white).withValues(alpha: 0.04)
    ..style = PaintingStyle.fill;
  const step = 18.0;
  for (double y = 0; y < size.height; y += step) {
    final rowOffset = ((y ~/ step).isOdd) ? step * 0.5 : 0.0;
    for (double x = rowOffset; x < size.width; x += step) {
      canvas.drawCircle(Offset(x, y), 1.15, dotPaint);
    }
  }

  // Slight off-register flat ink washes in pink & blue + touch of yellow
  final pinkCenter = Offset(size.width * 0.85, size.height * 0.15);
  canvas.drawCircle(
    pinkCenter,
    size.width * 0.24,
    Paint()..color = theme.accent.withValues(alpha: theme.isLight ? 0.07 : 0.10),
  );
  canvas.drawCircle(
    pinkCenter.translate(-6, 5),
    size.width * 0.24,
    Paint()..color = theme.secondaryAccent.withValues(alpha: theme.isLight ? 0.06 : 0.09),
  );
  canvas.drawCircle(
    Offset(size.width * 0.12, size.height * 0.86),
    size.width * 0.18,
    Paint()..color = ArgonColors.risoLightYellow.withValues(alpha: theme.isLight ? 0.07 : 0.06),
  );
}

void _paintSeigaiha(
  Canvas canvas,
  Size size,
  ArgonThemeData theme,
  double drift,
) {
  final linePaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1.05
    ..color = theme.accent.withValues(alpha: theme.isLight ? 0.08 : 0.11);
  final altPaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 0.9
    ..color = theme.secondaryAccent.withValues(alpha: theme.isLight ? 0.06 : 0.08);

  const double r = 34.0;
  final yShift = drift * 2.5;
  final rows = (size.height / (r * 0.55)).ceil() + 2;
  final cols = (size.width / (r * 1.4)).ceil() + 2;

  for (int row = 0; row < rows; row++) {
    final cy = row * (r * 0.55) + yShift;
    final xOffset = row.isOdd ? r * 0.72 : 0.0;
    for (int col = -1; col < cols; col++) {
      final cx = col * (r * 1.44) + xOffset;
      for (int ring = 1; ring <= 3; ring++) {
        final rr = r * (ring / 3.0);
        canvas.drawArc(
          Rect.fromCircle(center: Offset(cx, cy), radius: rr),
          math.pi,
          math.pi,
          false,
          ring == 2 ? altPaint : linePaint,
        );
      }
    }
  }
}

void _paintChesterfield(Canvas canvas, Size size, ArgonThemeData theme) {
  // Subtle leather depth diamond tufting grid & brass button tacks
  final seamPaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1.2
    ..color = Colors.black.withValues(alpha: 0.34);
  final highlightSeam = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 0.7
    ..color = theme.accent.withValues(alpha: 0.08);
  final tackPaint = Paint()
    ..style = PaintingStyle.fill
    ..color = theme.accent.withValues(alpha: 0.24);

  const double cellW = 72.0;
  const double cellH = 54.0;
  final cols = (size.width / cellW).ceil() + 2;
  final rows = (size.height / cellH).ceil() + 2;

  for (int r = -1; r < rows; r++) {
    final y0 = r * cellH;
    final y1 = y0 + cellH;
    final yMid = y0 + cellH * 0.5;
    for (int c = -1; c < cols; c++) {
      final x0 = c * cellW + (r.isOdd ? cellW * 0.5 : 0.0);
      final xMid = x0 + cellW * 0.5;
      final x1 = x0 + cellW;

      canvas.drawLine(Offset(xMid, y0), Offset(x1, yMid), seamPaint);
      canvas.drawLine(Offset(x1, yMid), Offset(xMid, y1), seamPaint);
      canvas.drawLine(Offset(xMid + 1, y0 + 1), Offset(x1 + 1, yMid + 1), highlightSeam);
      canvas.drawCircle(Offset(xMid, y0), 2.2, tackPaint);
    }
  }
}

void _paintEmber(
  Canvas canvas,
  Size size,
  ArgonThemeData theme,
  double drift,
  double phase,
  bool reduceMotion,
) {
  final glow = Offset(size.width * (0.25 + drift * 0.03), size.height * 0.85);
  final radius = (size.width * 0.65).clamp(240.0, 860.0);
  canvas.drawCircle(
    glow,
    radius,
    Paint()
      ..shader = RadialGradient(
        colors: [
          theme.accent.withValues(alpha: theme.isLight ? 0.14 : 0.20),
          theme.secondaryAccent.withValues(alpha: 0.07),
          Colors.transparent,
        ],
      ).createShader(Rect.fromCircle(center: glow, radius: radius)),
  );
  if (!theme.isLight && !reduceMotion) {
    final sparkPaint = Paint()..style = PaintingStyle.fill;
    for (int i = 0; i < 20; i++) {
      final x = (((i * 71 + 19) % 100) / 100.0) * size.width;
      final y = (((i * 43 + 11) % 100) / 100.0 - phase * (0.4 + (i % 3) * 0.15) + 1.0) %
          1.0 *
          size.height;
      sparkPaint.color = theme.accent.withValues(alpha: 0.26);
      canvas.drawCircle(Offset(x, y), 1.3 + (i % 2) * 0.6, sparkPaint);
    }
  }
}

void _paintLagoon(
  Canvas canvas,
  Size size,
  ArgonThemeData theme,
  double drift,
  double cosDrift,
) {
  final c1 = Offset(size.width * (0.78 + drift * 0.04), size.height * 0.20);
  final r1 = (size.width * 0.58).clamp(240.0, 820.0);
  canvas.drawCircle(
    c1,
    r1,
    Paint()
      ..shader = RadialGradient(
        colors: [
          theme.accent.withValues(alpha: theme.isLight ? 0.15 : 0.18),
          theme.secondaryAccent.withValues(alpha: 0.07),
          Colors.transparent,
        ],
      ).createShader(Rect.fromCircle(center: c1, radius: r1)),
  );
  final c2 = Offset(size.width * (0.20 - cosDrift * 0.03), size.height * 0.78);
  final r2 = (size.width * 0.45).clamp(200.0, 680.0);
  canvas.drawCircle(
    c2,
    r2,
    Paint()
      ..shader = RadialGradient(
        colors: [
          theme.secondaryAccent.withValues(alpha: theme.isLight ? 0.11 : 0.14),
          Colors.transparent,
        ],
      ).createShader(Rect.fromCircle(center: c2, radius: r2)),
  );
}

void _paintArcticMoss(
  Canvas canvas,
  Size size,
  ArgonThemeData theme,
  double drift,
) {
  final c = Offset(size.width * (0.65 + drift * 0.025), size.height * 0.25);
  final r = (size.width * 0.62).clamp(250.0, 850.0);
  canvas.drawCircle(
    c,
    r,
    Paint()
      ..shader = RadialGradient(
        colors: [
          theme.accent.withValues(alpha: theme.isLight ? 0.14 : 0.16),
          theme.secondaryAccent.withValues(alpha: 0.06),
          Colors.transparent,
        ],
      ).createShader(Rect.fromCircle(center: c, radius: r)),
  );
}
