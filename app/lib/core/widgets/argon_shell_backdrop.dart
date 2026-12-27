import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import '../settings/app_settings.dart';
import '../theme/argon_custom_theme.dart';
import '../theme/argon_theme.dart';
import '../theme/theme_effects_layer.dart';
import 'argon_artwork.dart';
import '../../presentation/controllers/player_controller.dart';
import '../../domain/models/music_models.dart';

/// Shared Pre-Blurred Artwork & Gradient Ambient Texture (Behind Shell)
/// Respects ALL user-selected ArgonTheme variants (Dark Ice-White, Dark Gold,
/// Black & Purple, Argon Festive, Royal Aurum, Obsidian Bloom, Ivory & Gold, Forest Green,
/// Pure Minimal, Custom Accent, Dynamic Art) with subtle animated organic/botanical
/// and ambient bloom layers that honor reduceMotion, batterySaverMode, and highPerformanceMode.
class ArgonShellBackdrop extends StatefulWidget {
  final PlayerController controller;
  final Widget child;

  const ArgonShellBackdrop({
    super.key,
    required this.controller,
    required this.child,
  });

  @override
  State<ArgonShellBackdrop> createState() => _ArgonShellBackdropState();
}

class _ArgonShellBackdropState extends State<ArgonShellBackdrop> {
  String? _lastTrackKey;

  @override
  void initState() {
    super.initState();
    _lastTrackKey = _trackKey(widget.controller.currentTrack);
    widget.controller.addListener(_onControllerTick);
  }

  @override
  void didUpdateWidget(covariant ArgonShellBackdrop oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onControllerTick);
      _lastTrackKey = _trackKey(widget.controller.currentTrack);
      widget.controller.addListener(_onControllerTick);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerTick);
    super.dispose();
  }

  String _trackKey(Track? t) => '${t?.id ?? ''}|${t?.coverUrl ?? ''}';

  void _onControllerTick() {
    final nextKey = _trackKey(widget.controller.currentTrack);
    if (nextKey != _lastTrackKey && mounted) {
      setState(() => _lastTrackKey = nextKey);
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = AppSettings();

    return Stack(
      children: [
        Positioned.fill(
          child: RepaintBoundary(
            child: ListenableBuilder(
              listenable: Listenable.merge([settings, ArtworkColorExtractor.colorVersionNotifier]),
              builder: (context, _) {
                final track = widget.controller.currentTrack;
                if (settings.appleFluidUiMode &&
                    track != null &&
                    (track.coverUrl ?? '').trim().isNotEmpty &&
                    ArtworkColorExtractor.peekCached(track.coverUrl) == null) {
                  ArtworkColorExtractor.extract(track.coverUrl);
                }
                final albumTint = ArtworkColorExtractor.peekCached(track?.coverUrl);
                final theme = ArgonTheme.of(context);
                final pattern = theme.resolvedPattern;
                final isFlat = settings.reduceTransparency || settings.highPerformanceMode;
                final isMinimalist = settings.minimalistMode;
                final isAurora = pattern == ArgonThemePattern.aurora;
                final isSnowTheme = pattern == ArgonThemePattern.snow;
                final showShellSnow = isSnowTheme &&
                    !settings.snowOnlyOnPlayerScreen &&
                    settings.snowIntensity != 'Off';
                final bool wantsSpecialAnim =
                    (theme.themeId == 'royal_aurum' &&
                        (settings.velvetBackgroundAnimation ||
                            settings.goldParticleEffects)) ||
                    theme.themeId == 'obsidian_bloom' ||
                    theme.themeId == 'argon_festive' ||
                    pattern == ArgonThemePattern.nebula ||
                    pattern == ArgonThemePattern.ember ||
                    pattern == ArgonThemePattern.lagoon ||
                    pattern == ArgonThemePattern.arcticMoss ||
                    pattern == ArgonThemePattern.seigaiha;
                final bool animateBackdrop = wantsSpecialAnim &&
                    !settings.reduceMotion &&
                    !settings.batterySaverMode &&
                    !settings.highPerformanceMode &&
                    !settings.gamingMode &&
                    !isMinimalist;

                return Stack(
                  fit: StackFit.expand,
                  children: [
                    ColoredBox(
                      color: theme.background,
                      child: isAurora
                          ? AuroraShaderBackdrop(
                              reduceMotion: settings.reduceMotion || settings.batterySaverMode,
                              highPerformanceMode: settings.highPerformanceMode || isMinimalist,
                              isLight: theme.isLight,
                            )
                          : (isFlat &&
                                  pattern != ArgonThemePattern.riso &&
                                  pattern != ArgonThemePattern.seigaiha &&
                                  pattern != ArgonThemePattern.chesterfield &&
                                  !isSnowTheme
                              ? const SizedBox.expand()
                              : AnimatedSwitcher(
                                  duration: settings.reduceMotion
                                      ? Duration.zero
                                      : const Duration(milliseconds: 550),
                                  switchInCurve: Curves.easeOutCubic,
                                  switchOutCurve: Curves.easeInCubic,
                                  child: _AmbientBloomCanvas(
                                    key: ValueKey(
                                      '${track?.id ?? 'idle'}_${theme.themeId}_${pattern.name}_${theme.background.toARGB32()}_${theme.accent.toARGB32()}_${isMinimalist}_${settings.appleFluidUiMode}_${albumTint?.toARGB32() ?? 0}_${settings.velvetBackgroundAnimation}_${settings.goldParticleEffects}_${settings.royalDynamicAlbumGlow}_${settings.royalAnimationIntensity}',
                                    ),
                                    track: track,
                                    theme: theme,
                                    isMinimalist: isMinimalist,
                                    isAppleFluid: settings.appleFluidUiMode,
                                    albumTint: albumTint,
                                    animate: animateBackdrop,
                                  ),
                                )),
                    ),
                    if (settings.translucentCoverArtUiMode &&
                        !settings.gamingMode &&
                        track != null &&
                        (track.coverUrl ?? '').trim().isNotEmpty)
                      IgnorePointer(
                        key: const Key('translucent_cover_art_backdrop_layer'),
                        child: AnimatedSwitcher(
                          duration: settings.reduceMotion
                              ? Duration.zero
                              : const Duration(milliseconds: 550),
                          switchInCurve: Curves.easeOutCubic,
                          switchOutCurve: Curves.easeInCubic,
                          child: Stack(
                            key: ValueKey('cover_veil_${track.id}_${track.coverUrl}'),
                            fit: StackFit.expand,
                            children: [
                              // Zero-saveLayer ultra-lean ambient cover veil:
                              // Decoding at 160px and bilinearly stretching preserves recognizable
                              // soft album art without heavy GPU blur render targets.
                              Image.network(
                                ArtworkUtils.getHighResUrl(track.coverUrl, targetSize: 320),
                                width: double.infinity,
                                height: double.infinity,
                                fit: BoxFit.cover,
                                cacheWidth: 160,
                                filterQuality: FilterQuality.medium,
                                color: Colors.white.withValues(
                                  alpha: (settings.translucentCoverArtOpacity * 1.65)
                                      .clamp(0.18, 0.58),
                                ),
                                colorBlendMode: BlendMode.modulate,
                                errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                              ),
                              DecoratedBox(
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                    colors: [
                                      theme.background.withValues(
                                          alpha: theme.isLight ? 0.42 : 0.34),
                                      theme.background.withValues(
                                          alpha: theme.isLight ? 0.24 : 0.18),
                                      theme.background.withValues(
                                          alpha: theme.isLight ? 0.52 : 0.46),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    if (showShellSnow)
                      FestiveSnowfallLayer(
                        key: const Key('shell_snowfall_backdrop_layer'),
                        intensity: settings.snowIntensity,
                        reduceMotion: settings.reduceMotion || settings.batterySaverMode,
                        highPerformanceMode: settings.highPerformanceMode,
                        opacityScale: 0.92,
                      ),
                  ],
                );
              },
            ),
          ),
        ),
        // Foreground shell contents completely decoupled from backdrop ListenableBuilder rebuilds
        Positioned.fill(child: widget.child),
      ],
    );
  }
}

class _AmbientBloomCanvas extends StatefulWidget {
  final Track? track;
  final ArgonThemeData theme;
  final bool isMinimalist;
  final bool isAppleFluid;
  final Color? albumTint;
  final bool animate;

  const _AmbientBloomCanvas({
    super.key,
    this.track,
    required this.theme,
    required this.isMinimalist,
    this.isAppleFluid = false,
    this.albumTint,
    required this.animate,
  });

  @override
  State<_AmbientBloomCanvas> createState() => _AmbientBloomCanvasState();
}

class _AmbientBloomCanvasState extends State<_AmbientBloomCanvas>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  Ticker? _ticker;
  final ValueNotifier<double> _phaseNotifier = ValueNotifier<double>(0.35);
  double _lastPaintSec = 0.0;
  bool _lifecyclePaused = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _syncTicker();
  }

  @override
  void didUpdateWidget(covariant _AmbientBloomCanvas oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.animate != widget.animate) {
      _syncTicker();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final paused = state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached;
    if (_lifecyclePaused != paused) {
      _lifecyclePaused = paused;
      _syncTicker();
    }
  }

  void _syncTicker() {
    final allowAnim = widget.animate &&
        !_lifecyclePaused &&
        !Platform.environment.containsKey('FLUTTER_TEST');
    if (allowAnim) {
      _ticker ??= createTicker((elapsed) {
        final nowSec = elapsed.inMicroseconds / 1000000.0;
        // Cap backdrop animation to ~12 fps: 18-second ambient silk/nebula drift looks
        // identical at 12fps while cutting fullscreen GPU shader fill-rate in half.
        if (nowSec - _lastPaintSec < 0.083) return;
        _lastPaintSec = nowSec;
        _phaseNotifier.value = (nowSec / 18.0) % 1.0;
      });
      if (!_ticker!.isActive) {
        _lastPaintSec = 0.0;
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
    _phaseNotifier.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final (primaryHue, secondaryHue) = _extractHues(widget.track);

    if (!widget.animate || Platform.environment.containsKey('FLUTTER_TEST')) {
      return CustomPaint(
        painter: _AmbientBloomPainter(
          primaryHue: primaryHue,
          secondaryHue: secondaryHue,
          theme: widget.theme,
          isMinimalist: widget.isMinimalist,
          isAppleFluid: widget.isAppleFluid,
          albumTint: widget.albumTint,
          phase: 0.35,
        ),
        size: Size.infinite,
      );
    }

    return ValueListenableBuilder<double>(
      valueListenable: _phaseNotifier,
      builder: (context, phase, _) {
        return CustomPaint(
          painter: _AmbientBloomPainter(
            primaryHue: primaryHue,
            secondaryHue: secondaryHue,
            theme: widget.theme,
            isMinimalist: widget.isMinimalist,
            isAppleFluid: widget.isAppleFluid,
            albumTint: widget.albumTint,
            phase: phase,
          ),
          size: Size.infinite,
        );
      },
    );
  }

  (double, double) _extractHues(Track? track) {
    if (track == null) {
      return (215.0, 260.0);
    }
    final seed = (track.title.hashCode ^ track.artistName.hashCode).abs();
    final primary = (seed % 360).toDouble();
    final secondary = ((primary + 45) % 360).toDouble();
    return (primary, secondary);
  }
}

class _AmbientBloomPainter extends CustomPainter {
  final double primaryHue;
  final double secondaryHue;
  final ArgonThemeData theme;
  final bool isMinimalist;
  final bool isAppleFluid;
  final Color? albumTint;
  final double phase;

  _AmbientBloomPainter({
    required this.primaryHue,
    required this.secondaryHue,
    required this.theme,
    required this.isMinimalist,
    this.isAppleFluid = false,
    this.albumTint,
    required this.phase,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;

    final rect = Offset.zero & size;
    final drift = math.sin(phase * math.pi * 2);
    final cosDrift = math.cos(phase * math.pi * 2);

    // 1. Base User Theme Background
    canvas.drawRect(rect, Paint()..color = theme.background);

    // Minimalist Mode: Whisper-clean tonal wash matching the active user theme
    if (isMinimalist) {
      final topGlowCenter = Offset(size.width * 0.5, -size.height * 0.15);
      final topRadius = (size.width * 0.8).clamp(320.0, 1000.0);
      canvas.drawCircle(
        topGlowCenter,
        topRadius,
        Paint()
          ..shader = RadialGradient(
            colors: [
              theme.accent.withValues(alpha: theme.isLight ? 0.06 : 0.07),
              Colors.transparent,
            ],
            stops: const [0.0, 1.0],
          ).createShader(Rect.fromCircle(center: topGlowCenter, radius: topRadius)),
      );
      return;
    }

    // Apple Fluid UI Mode: Rich album-tinted atmospheric mesh wash
    if (isAppleFluid) {
      final primaryTint = albumTint ??
          HSLColor.fromAHSL(1.0, primaryHue, 0.55, 0.45).toColor();
      final crimsonAccent = const Color(0xFFFA2D48);
      final topCenter = Offset(size.width * (0.22 + drift * 0.04), size.height * 0.10);
      final topRadius = (size.width * 0.72).clamp(320.0, 960.0);
      canvas.drawCircle(
        topCenter,
        topRadius,
        Paint()
          ..shader = RadialGradient(
            colors: [
              primaryTint.withValues(alpha: theme.isLight ? 0.16 : 0.28),
              primaryTint.withValues(alpha: theme.isLight ? 0.05 : 0.09),
              Colors.transparent,
            ],
            stops: const [0.0, 0.55, 1.0],
          ).createShader(Rect.fromCircle(center: topCenter, radius: topRadius)),
      );

      final bottomCenter = Offset(size.width * (0.82 - drift * 0.04), size.height * 0.78);
      final bottomRadius = (size.width * 0.62).clamp(280.0, 860.0);
      canvas.drawCircle(
        bottomCenter,
        bottomRadius,
        Paint()
          ..shader = RadialGradient(
            colors: [
              crimsonAccent.withValues(alpha: theme.isLight ? 0.11 : 0.18),
              Colors.transparent,
            ],
            stops: const [0.0, 1.0],
          ).createShader(Rect.fromCircle(center: bottomCenter, radius: bottomRadius)),
      );
      return;
    }

    if (theme.themeId == 'obsidian_bloom') {
      _paintObsidianBloomBotanical(canvas, size, rect, drift, cosDrift);
      return;
    }

    if (theme.themeId == 'argon_festive') {
      _paintArgonFestiveSnow(canvas, size, rect, drift, cosDrift);
      return;
    }

    if (theme.themeId == 'royal_aurum') {
      _paintRoyalAurumVelvet(canvas, size, rect, drift, cosDrift);
      return;
    }

    final pattern = theme.resolvedPattern;
    if (pattern != ArgonThemePattern.none &&
        pattern != ArgonThemePattern.aurora &&
        pattern != ArgonThemePattern.snow) {
      paintThemePatternBackdrop(
        canvas: canvas,
        size: size,
        theme: theme,
        pattern: pattern,
        phase: phase,
        reduceMotion: AppSettings().reduceMotion || AppSettings().highPerformanceMode,
      );
      return;
    }

    if (theme.isLight) {
      final trCenter = Offset(
        size.width * (0.85 + drift * 0.03),
        size.height * (0.15 + cosDrift * 0.03),
      );
      final trRadius = (size.width * 0.60).clamp(300.0, 900.0);
      canvas.drawCircle(
        trCenter,
        trRadius,
        Paint()
          ..shader = RadialGradient(
            colors: [
              theme.accent.withValues(alpha: 0.14),
              theme.accent.withValues(alpha: 0.05),
              Colors.transparent,
            ],
            stops: const [0.0, 0.50, 1.0],
          ).createShader(Rect.fromCircle(center: trCenter, radius: trRadius)),
      );

      final blCenter = Offset(
        size.width * (0.15 - drift * 0.03),
        size.height * (0.80 - cosDrift * 0.025),
      );
      final blRadius = (size.width * 0.55).clamp(260.0, 800.0);
      canvas.drawCircle(
        blCenter,
        blRadius,
        Paint()
          ..shader = RadialGradient(
            colors: [
              theme.backgroundSecondary.withValues(alpha: 0.65),
              theme.backgroundSecondary.withValues(alpha: 0.18),
              Colors.transparent,
            ],
            stops: const [0.0, 0.50, 1.0],
          ).createShader(Rect.fromCircle(center: blCenter, radius: blRadius)),
      );

      canvas.drawRect(
        rect,
        Paint()
          ..shader = RadialGradient(
            radius: 0.95,
            colors: [
              Colors.transparent,
              theme.backgroundSecondary.withValues(alpha: 0.18),
              theme.backgroundSecondary.withValues(alpha: 0.45),
            ],
            stops: const [0.45, 0.75, 1.0],
          ).createShader(rect),
      );
      return;
    }

    // 2. Dark Theme Top-Right Ambient Bloom (animated slow drift + theme pulse)
    final trackBloom = HSLColor.fromAHSL(0.11, primaryHue, 0.45, 0.42).toColor();
    final accentMix = 0.35;
    final primaryColor = Color.lerp(trackBloom, theme.accent.withValues(alpha: 0.14), accentMix)!;

    final trCenter = Offset(
      size.width * (0.82 + drift * 0.04),
      size.height * (0.18 + cosDrift * 0.04),
    );
    final trRadius = (size.width * (0.55 + drift * 0.03)).clamp(280.0, 880.0);
    canvas.drawCircle(
      trCenter,
      trRadius,
      Paint()
        ..shader = RadialGradient(
          colors: [
            primaryColor,
            primaryColor.withValues(alpha: 0.04),
            Colors.transparent,
          ],
          stops: const [0.0, 0.55, 1.0],
        ).createShader(Rect.fromCircle(center: trCenter, radius: trRadius)),
    );

    // 3. Bottom-Left Secondary Bloom
    final secondaryColor = HSLColor.fromAHSL(0.08, secondaryHue, 0.40, 0.35).toColor();
    final blCenter = Offset(
      size.width * (0.15 - drift * 0.035),
      size.height * (0.75 - cosDrift * 0.035),
    );
    final blRadius = (size.width * 0.50).clamp(240.0, 750.0);
    canvas.drawCircle(
      blCenter,
      blRadius,
      Paint()
        ..shader = RadialGradient(
          colors: [
            Color.lerp(secondaryColor, theme.secondaryAccent.withValues(alpha: 0.12), 0.35)!,
            secondaryColor.withValues(alpha: 0.02),
            Colors.transparent,
          ],
          stops: const [0.0, 0.50, 1.0],
        ).createShader(Rect.fromCircle(center: blCenter, radius: blRadius)),
    );

    // 4. Subtle Vignette Mask preserving theme background contrast
    canvas.drawRect(
      rect,
      Paint()
        ..shader = RadialGradient(
          radius: 0.9,
          colors: [
            Colors.transparent,
            theme.background.withValues(alpha: 0.38),
            theme.background.withValues(alpha: 0.82),
          ],
          stops: const [0.35, 0.70, 1.0],
        ).createShader(rect),
    );
  }

  void _paintObsidianBloomBotanical(
    Canvas canvas,
    Size size,
    Rect rect,
    double drift,
    double cosDrift,
  ) {
    // Deep forest organic gradient backdrop
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            theme.background,
            theme.backgroundSecondary,
            theme.background,
          ],
        ).createShader(rect),
    );

    // Emerald forest canopy glow (top-right & bottom-left)
    final topGlow = Offset(
      size.width * (0.80 + drift * 0.04),
      size.height * (0.16 + cosDrift * 0.03),
    );
    final topRadius = (size.width * 0.62).clamp(280.0, 920.0);
    canvas.drawCircle(
      topGlow,
      topRadius,
      Paint()
        ..shader = RadialGradient(
          colors: [
            theme.accent.withValues(alpha: 0.16),
            theme.surfaceElevated.withValues(alpha: 0.10),
            Colors.transparent,
          ],
          stops: const [0.0, 0.5, 1.0],
        ).createShader(Rect.fromCircle(center: topGlow, radius: topRadius)),
    );

    final botGlow = Offset(
      size.width * (0.14 - drift * 0.03),
      size.height * (0.84 - cosDrift * 0.03),
    );
    final botRadius = (size.width * 0.52).clamp(240.0, 780.0);
    canvas.drawCircle(
      botGlow,
      botRadius,
      Paint()
        ..shader = RadialGradient(
          colors: [
            theme.secondaryAccent.withValues(alpha: 0.11),
            theme.surfaceCard.withValues(alpha: 0.14),
            Colors.transparent,
          ],
          stops: const [0.0, 0.55, 1.0],
        ).createShader(Rect.fromCircle(center: botGlow, radius: botRadius)),
    );

    // Subtle animated botanical leaf silhouettes along corners
    final leafFill = Paint()
      ..style = PaintingStyle.fill
      ..color = theme.accent.withValues(alpha: 0.045);
    final leafVein = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.1
      ..color = theme.secondaryAccent.withValues(alpha: 0.075);

    _drawBotanicalLeaf(
      canvas,
      origin: Offset(size.width * 0.96, size.height * 0.05),
      length: size.shortestSide * 0.42,
      angle: 2.35 + drift * 0.045,
      fill: leafFill,
      vein: leafVein,
    );
    _drawBotanicalLeaf(
      canvas,
      origin: Offset(size.width * 0.88, size.height * 0.02),
      length: size.shortestSide * 0.30,
      angle: 2.05 + cosDrift * 0.04,
      fill: leafFill,
      vein: leafVein,
    );
    _drawBotanicalLeaf(
      canvas,
      origin: Offset(size.width * 0.04, size.height * 0.96),
      length: size.shortestSide * 0.40,
      angle: -0.78 - drift * 0.045,
      fill: leafFill,
      vein: leafVein,
    );
    _drawBotanicalLeaf(
      canvas,
      origin: Offset(size.width * 0.12, size.height * 0.98),
      length: size.shortestSide * 0.27,
      angle: -1.12 - cosDrift * 0.035,
      fill: leafFill,
      vein: leafVein,
    );

    // Soft floating emerald spores
    final sporePaint = Paint()..style = PaintingStyle.fill;
    for (int i = 0; i < 10; i++) {
      final seed = (i * 73 + 19) % 100 / 100.0;
      final sx = size.width * ((0.1 + seed * 0.8 + drift * 0.02 * (i.isEven ? 1 : -1)).clamp(0.02, 0.98));
      final sy = size.height * ((0.12 + ((i * 37) % 100) / 120.0 + cosDrift * 0.02).clamp(0.05, 0.95));
      sporePaint.color = (i.isEven ? theme.accent : theme.secondaryAccent)
          .withValues(alpha: 0.08 + 0.06 * ((drift + 1) * 0.5));
      canvas.drawCircle(Offset(sx, sy), 1.8 + (i % 3) * 0.9, sporePaint);
    }
  }

  void _drawBotanicalLeaf(
    Canvas canvas, {
    required Offset origin,
    required double length,
    required double angle,
    required Paint fill,
    required Paint vein,
  }) {
    canvas.save();
    canvas.translate(origin.dx, origin.dy);
    canvas.rotate(angle);

    final leafPath = Path()
      ..moveTo(0, 0)
      ..cubicTo(
        length * 0.30,
        -length * 0.24,
        length * 0.72,
        -length * 0.18,
        length,
        0,
      )
      ..cubicTo(
        length * 0.72,
        length * 0.18,
        length * 0.30,
        length * 0.24,
        0,
        0,
      )
      ..close();

    canvas.drawPath(leafPath, fill);
    canvas.drawLine(Offset.zero, Offset(length * 0.88, 0), vein);
    for (int i = 1; i <= 3; i++) {
      final rx = length * (0.22 * i);
      final ry = length * (0.11 - i * 0.015);
      canvas.drawLine(Offset(rx, 0), Offset(rx + length * 0.10, -ry), vein);
      canvas.drawLine(Offset(rx, 0), Offset(rx + length * 0.10, ry), vein);
    }
    canvas.restore();
  }

  /// Argon Festive: Deep burgundy winter wash (#160709 -> #260C12), crimson-and-white radial aura,
  /// and very subtle animated snowfall particles in the background.
  void _paintArgonFestiveSnow(
    Canvas canvas,
    Size size,
    Rect rect,
    double drift,
    double cosDrift,
  ) {
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            theme.background,
            theme.backgroundSecondary,
            theme.background,
          ],
        ).createShader(rect),
    );

    final topRight = Offset(
      size.width * (0.82 + drift * 0.03),
      size.height * (0.14 + cosDrift * 0.03),
    );
    final topRadius = (size.width * 0.62).clamp(260.0, 820.0);
    canvas.drawCircle(
      topRight,
      topRadius,
      Paint()
        ..shader = RadialGradient(
          colors: [
            theme.accent.withValues(alpha: 0.16),
            theme.secondaryAccent.withValues(alpha: 0.06),
            Colors.transparent,
          ],
          stops: const [0.0, 0.45, 1.0],
        ).createShader(Rect.fromCircle(center: topRight, radius: topRadius)),
    );

    final bottomLeft = Offset(
      size.width * (0.16 - drift * 0.025),
      size.height * (0.82 - cosDrift * 0.025),
    );
    final blRadius = (size.width * 0.48).clamp(220.0, 680.0);
    canvas.drawCircle(
      bottomLeft,
      blRadius,
      Paint()
        ..shader = RadialGradient(
          colors: [
            Colors.white.withValues(alpha: 0.05),
            theme.accent.withValues(alpha: 0.05),
            Colors.transparent,
          ],
          stops: const [0.0, 0.50, 1.0],
        ).createShader(Rect.fromCircle(center: bottomLeft, radius: blRadius)),
    );
  }

  /// Royal Aurum: Animated Velvet burgundy gradient, album-art-reactive ruby ambient glow,
  /// and subtle floating Gold Dust particles governed by AppSettings toggles.
  void _paintRoyalAurumVelvet(
    Canvas canvas,
    Size size,
    Rect rect,
    double drift,
    double cosDrift,
  ) {
    final settings = AppSettings();
    final isSubtle = settings.royalAnimationIntensity == 'Subtle';
    final motionAmp = settings.velvetBackgroundAnimation
        ? (isSubtle ? 0.02 : 0.055)
        : 0.0;

    final velDrift = drift * motionAmp;
    final velCos = cosDrift * motionAmp;

    // Deep wine velvet base
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment(-0.8 + velDrift * 4, -1.0),
          end: Alignment(0.8 - velCos * 4, 1.0),
          colors: [
            theme.background,
            theme.backgroundSecondary,
            const Color(0xFF1A050C),
          ],
        ).createShader(rect),
    );

    // Velvet flowing ruby highlights
    final rubyOrigin = Offset(
      size.width * (0.76 + velDrift * 2.2),
      size.height * (0.22 + velCos * 2.0),
    );
    final rubyRadius = (size.width * (0.64 + velDrift.abs() * 0.9)).clamp(280.0, 960.0);
    final trackHueTint = HSLColor.fromAHSL(0.26, primaryHue, 0.58, 0.40).toColor();
    final rubyBase = settings.royalDynamicAlbumGlow
        ? Color.lerp(const Color(0xFFB51D48).withValues(alpha: 0.32), trackHueTint, 0.45)!
        : const Color(0xFFB51D48).withValues(alpha: 0.28);

    canvas.drawCircle(
      rubyOrigin,
      rubyRadius,
      Paint()
        ..shader = RadialGradient(
          colors: [
            rubyBase,
            const Color(0xFF7A1230).withValues(alpha: 0.12),
            Colors.transparent,
          ],
          stops: const [0.0, 0.52, 1.0],
        ).createShader(Rect.fromCircle(center: rubyOrigin, radius: rubyRadius)),
    );

    // Secondary drifting velvet fold
    if (settings.velvetBackgroundAnimation) {
      final foldCenter = Offset(
        size.width * (0.48 + velCos * 2.6),
        size.height * (0.52 - velDrift * 2.2),
      );
      final foldRadius = (size.width * 0.55).clamp(240.0, 820.0);
      canvas.drawCircle(
        foldCenter,
        foldRadius,
        Paint()
          ..shader = RadialGradient(
            colors: [
              const Color(0xFF8C1638).withValues(alpha: isSubtle ? 0.14 : 0.24),
              Colors.transparent,
            ],
            stops: const [0.0, 1.0],
          ).createShader(Rect.fromCircle(center: foldCenter, radius: foldRadius)),
      );
    }

    // Warm Champagne subtle bottom-left glow
    final goldCenter = Offset(
      size.width * (0.18 - velDrift * 2.0),
      size.height * (0.78 - velCos * 1.8),
    );
    final goldRadius = (size.width * 0.54).clamp(240.0, 780.0);
    canvas.drawCircle(
      goldCenter,
      goldRadius,
      Paint()
        ..shader = RadialGradient(
          colors: [
            theme.accent.withValues(alpha: settings.velvetBackgroundAnimation ? 0.18 : 0.10),
            Colors.transparent,
          ],
          stops: const [0.0, 1.0],
        ).createShader(Rect.fromCircle(center: goldCenter, radius: goldRadius)),
    );

    if (settings.goldParticleEffects) {
      paintRoyalGoldDust(
        canvas,
        size,
        phase,
        opacityScale: isSubtle ? 0.72 : 1.0,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _AmbientBloomPainter oldDelegate) {
    return oldDelegate.primaryHue != primaryHue ||
        oldDelegate.secondaryHue != secondaryHue ||
        oldDelegate.theme.themeId != theme.themeId ||
        oldDelegate.theme.background != theme.background ||
        oldDelegate.theme.accent != theme.accent ||
        oldDelegate.isMinimalist != isMinimalist ||
        oldDelegate.isAppleFluid != isAppleFluid ||
        oldDelegate.albumTint != albumTint ||
        (oldDelegate.phase - phase).abs() > 0.002;
  }
}

/// Shared deterministic subtle snowfall particle painter used by Argon Festive.
void paintFestiveSnowflakes(
  Canvas canvas,
  Size size,
  double phase, {
  double opacityScale = 1.0,
}) {
  if (size.width <= 0 || size.height <= 0) return;
  const count = 34;
  final paint = Paint()..style = PaintingStyle.fill;
  final strokePaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 0.8;

  for (int i = 0; i < count; i++) {
    final seedX = ((i * 73 + 19) % 100) / 100.0;
    final seedY = ((i * 41 + 7) % 100) / 100.0;
    final speed = 0.65 + (i % 5) * 0.18;
    final radius = 1.2 + (i % 4) * 0.65;
    final sway = math.sin(phase * math.pi * 2 * (1 + (i % 3)) + i) * 14.0;
    final x = (seedX * size.width + sway) % size.width;
    final y = ((seedY + phase * speed) % 1.0) * size.height;
    final alpha = ((0.18 + (i % 5) * 0.07) * opacityScale).clamp(0.05, 0.55);

    paint.color = Colors.white.withValues(alpha: alpha);
    canvas.drawCircle(Offset(x, y), radius, paint);

    // Every 6th flake gets a faint 6-point winter crystal sparkle
    if (i % 6 == 0) {
      strokePaint.color = Colors.white.withValues(alpha: alpha * 0.7);
      final arm = radius * 2.1;
      for (int a = 0; a < 3; a++) {
        final ang = (a * math.pi / 3) + phase * 1.2;
        final dx = math.cos(ang) * arm;
        final dy = math.sin(ang) * arm;
        canvas.drawLine(Offset(x - dx, y - dy), Offset(x + dx, y + dy), strokePaint);
      }
    }
  }
}

/// Shared deterministic floating Gold Dust painter used by Royal Aurum.
void paintRoyalGoldDust(
  Canvas canvas,
  Size size,
  double phase, {
  double opacityScale = 1.0,
}) {
  if (size.width <= 0 || size.height <= 0) return;
  const count = 42;
  final paint = Paint()..style = PaintingStyle.fill;
  final haloPaint = Paint()..style = PaintingStyle.fill;
  final glintPaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 0.85
    ..strokeCap = StrokeCap.round;

  for (int i = 0; i < count; i++) {
    final seedX = ((i * 67 + 23) % 100) / 100.0;
    final seedY = ((i * 53 + 11) % 100) / 100.0;
    final speed = 0.45 + (i % 4) * 0.18;
    final sway = math.cos(phase * math.pi * 2 * (1 + (i % 2)) + i * 0.7) * 16.0;
    final x = (seedX * size.width + sway + size.width) % size.width;
    // Gently drifts upward like gilded embers / dust motes
    final y = ((seedY - phase * speed + 2.0) % 1.0) * size.height;
    final radius = 1.2 + (i % 4) * 0.7;
    final shimmer = 0.55 + 0.45 * math.sin(phase * math.pi * 4 + i * 1.1);
    final alpha = ((0.22 + (i % 4) * 0.09) * shimmer * opacityScale).clamp(0.08, 0.76);
    final goldColor = i % 2 == 0
        ? const Color(0xFFFCE8B2)
        : const Color(0xFFE6C16E);

    // Soft gilded halo (zero GPU blur passes)
    haloPaint.color = goldColor.withValues(alpha: alpha * 0.30);
    canvas.drawCircle(Offset(x, y), radius * 2.6, haloPaint);

    paint.color = goldColor.withValues(alpha: alpha);
    canvas.drawCircle(Offset(x, y), radius, paint);

    // Every 5th mote gets a subtle 4-point champagne glint
    if (i % 5 == 0 && shimmer > 0.72) {
      glintPaint.color = const Color(0xFFFFF7DE).withValues(alpha: alpha * 0.85);
      final arm = radius * 2.8;
      canvas.drawLine(Offset(x - arm, y), Offset(x + arm, y), glintPaint);
      canvas.drawLine(Offset(x, y - arm), Offset(x, y + arm), glintPaint);
    }
  }
}

/// Lightweight ambient particle overlay for Now Playing & Lyrics screens when Argon Festive
/// (snowfall) or Royal Aurum (gold dust) is active.
class ThemeAmbientParticleOverlay extends StatefulWidget {
  const ThemeAmbientParticleOverlay({super.key});

  @override
  State<ThemeAmbientParticleOverlay> createState() =>
      _ThemeAmbientParticleOverlayState();
}

class _ThemeAmbientParticleOverlayState
    extends State<ThemeAmbientParticleOverlay>
    with SingleTickerProviderStateMixin {
  AnimationController? _controller;

  @override
  void initState() {
    super.initState();
    AppSettings().addListener(_onSettingsChanged);
    _syncController();
  }

  void _onSettingsChanged() {
    if (!mounted) return;
    _syncController();
    setState(() {});
  }

  void _syncController() {
    final wantAnim = !AppSettings().reduceMotion &&
        !AppSettings().highPerformanceMode &&
        !Platform.environment.containsKey('FLUTTER_TEST');
    if (wantAnim && _controller == null) {
      _controller = AnimationController(
        vsync: this,
        duration: const Duration(seconds: 24),
      )..repeat();
    } else if (!wantAnim && _controller != null) {
      _controller?.dispose();
      _controller = null;
    }
  }

  @override
  void dispose() {
    AppSettings().removeListener(_onSettingsChanged);
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = ArgonTheme.of(context);
    final settings = AppSettings();
    final isFestive = theme.resolvedPattern == ArgonThemePattern.snow;
    final isRoyal = theme.themeId == 'royal_aurum' && settings.goldParticleEffects;

    if (isFestive) {
      if (settings.snowIntensity == 'Off') return const SizedBox.shrink();
      return FestiveSnowfallLayer(
        key: const Key('player_snowfall_layer'),
        intensity: settings.snowIntensity,
        reduceMotion: settings.reduceMotion || settings.batterySaverMode,
        highPerformanceMode: settings.highPerformanceMode,
        opacityScale: 0.90,
      );
    }

    if (!isRoyal) return const SizedBox.shrink();

    final painterBuilder = (double phase) => CustomPaint(
          painter: _ParticleOverlayPainter(
            phase: phase,
            isFestive: false,
            subtle: settings.royalAnimationIntensity == 'Subtle',
          ),
          size: Size.infinite,
        );

    return IgnorePointer(
      child: RepaintBoundary(
        child: _controller == null
            ? painterBuilder(0.25)
            : AnimatedBuilder(
                animation: _controller!,
                builder: (_, _) => painterBuilder(_controller!.value),
              ),
      ),
    );
  }
}

class _ParticleOverlayPainter extends CustomPainter {
  final double phase;
  final bool isFestive;
  final bool subtle;

  _ParticleOverlayPainter({
    required this.phase,
    required this.isFestive,
    required this.subtle,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (isFestive) {
      paintFestiveSnowflakes(canvas, size, phase, opacityScale: 0.72);
    } else {
      paintRoyalGoldDust(
        canvas,
        size,
        phase,
        opacityScale: subtle ? 0.45 : 0.78,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _ParticleOverlayPainter oldDelegate) =>
      oldDelegate.isFestive != isFestive ||
      oldDelegate.subtle != subtle ||
      (oldDelegate.phase - phase).abs() > 0.002;
}
