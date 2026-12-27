import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import '../../core/settings/app_settings.dart';
import '../../core/theme/argon_theme.dart';
import '../../core/theme/argon_typography.dart';
import '../../core/widgets/argon_artwork.dart';
import '../../domain/models/lyrics_models.dart';
import '../../domain/models/music_models.dart';
import '../../domain/visualizer/visualizer_service.dart';
import '../controllers/player_controller.dart';
import '../widgets/visualizer/constellation_lyrics_engine.dart';
import '../widgets/visualizer/kinetic_ambient_painters.dart';
import 'tv_focus_widgets.dart';

/// Human-friendly labels for all 6 Kinetic Motion styles on TV.
String tvKineticStyleLabel(String style) => switch (style) {
      'kinetic_stack' => 'Kinetic Stack',
      'kinetic_stage_poster' => 'Kinetic Stage (Poster)',
      'kinetic_stage_metro' => 'Kinetic Stage (Metro)',
      'echo_wave' => 'Echo Wave',
      'constellation_web' => 'Constellation Web',
      'kinetic_type' => 'Kinetic Type',
      _ => 'Kinetic Stack',
    };

/// TV-adapted Ambient Kinetic Motion engine reusing ArgonMusic's existing painters
/// (Kinetic Stack, Kinetic Stage Poster/Metro, Echo Wave, Constellation Web, Kinetic Type)
/// with adaptive 1080p/4K scaling, 30/60fps throttling, pause-when-hidden, music-reactive
/// fallback, Reduce Motion support, and OLED burn-in slow drift + periodic repositioning.
class TvKineticAmbientView extends StatefulWidget {
  final ArgonThemeData theme;
  final TvMetrics metrics;
  final PlayerController controller;
  final TvAdaptiveQualityController? adaptiveQuality;
  final bool asBackground;
  final bool subtleBackdrop;
  final bool isVisible;
  final VoidCallback? onDismiss;
  final String? styleOverride;

  const TvKineticAmbientView({
    super.key,
    required this.theme,
    required this.metrics,
    required this.controller,
    this.adaptiveQuality,
    this.asBackground = false,
    this.subtleBackdrop = false,
    this.isVisible = true,
    this.onDismiss,
    this.styleOverride,
  });

  @override
  State<TvKineticAmbientView> createState() => _TvKineticAmbientViewState();
}

class _TvKineticAmbientViewState extends State<TvKineticAmbientView>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  Ticker? _ticker;
  Duration _lastPaintElapsed = Duration.zero;
  double _phase = 0.0;
  double _beatEnergy = 0.0;
  int _oledQuadrant = 0;
  Timer? _oledShiftTimer;

  String? _cachedLyricsKey;
  List<ConstellationPhrase> _phrases = const [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _rebuildPhrasesIfNeeded();
    _ticker = createTicker(_onTick);
    _syncTickerState();

    // Periodic OLED repositioning every 60s when visible & not in tests
    _oledShiftTimer = Timer.periodic(const Duration(seconds: 60), (_) {
      if (mounted && widget.isVisible && !AppSettings().reduceMotion) {
        setState(() => _oledQuadrant = (_oledQuadrant + 1) % 4);
      }
    });
  }

  @override
  void didUpdateWidget(covariant TvKineticAmbientView oldWidget) {
    super.didUpdateWidget(oldWidget);
    _rebuildPhrasesIfNeeded();
    if (oldWidget.isVisible != widget.isVisible ||
        oldWidget.subtleBackdrop != widget.subtleBackdrop) {
      _syncTickerState();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final active = state == AppLifecycleState.resumed && widget.isVisible;
    if (active) {
      if (!(_ticker?.isActive ?? false) && !AppSettings().reduceMotion) {
        _ticker?.start();
      }
    } else {
      _ticker?.stop();
    }
  }

  void _syncTickerState() {
    final reduceMotion = AppSettings().reduceMotion;
    if (widget.isVisible && !reduceMotion) {
      if (!(_ticker?.isActive ?? false)) {
        _ticker?.start();
      }
    } else {
      _ticker?.stop();
    }
  }

  void _onTick(Duration elapsed) {
    if (!mounted || !widget.isVisible) return;
    final fpsCap = widget.adaptiveQuality?.effectiveFpsCap ?? AppSettings().tvKineticFpsCap;
    final minIntervalUs = (1000000 / fpsCap.clamp(15, 60)).round();
    if ((elapsed - _lastPaintElapsed).inMicroseconds < minIntervalUs) return;

    final dt = ((elapsed - _lastPaintElapsed).inMicroseconds / 1000000.0).clamp(0.0, 0.1);
    _lastPaintElapsed = elapsed;

    final intensity = AppSettings().tvKineticIntensity;
    _phase += dt * (0.65 + intensity * 0.65);

    // Pull live visualizer energy when available, with gentle harmonic fallback
    double targetEnergy = 0.0;
    try {
      targetEnergy = VisualizerService.instance.frameNotifier.value.beatIntensity
          .clamp(0.0, 1.0);
    } catch (_) {}
    if (targetEnergy < 0.02 && widget.controller.isPlaying) {
      targetEnergy = (0.28 + 0.24 * math.sin(_phase * 2.1).abs()) * intensity;
    }
    _beatEnergy = _beatEnergy * 0.78 + targetEnergy * 0.22;

    _rebuildPhrasesIfNeeded();
    if (mounted) setState(() {});
  }

  void _rebuildPhrasesIfNeeded() {
    final track = widget.controller.currentTrack;
    final lyrics = widget.controller.lyricsData;
    final key = '${track?.id ?? 'none'}|${lyrics?.lines.length ?? 0}|${lyrics?.isSynced ?? false}';
    if (key == _cachedLyricsKey) return;
    _cachedLyricsKey = key;

    if (lyrics != null && lyrics.isSynced && lyrics.lines.isNotEmpty) {
      _phrases = ConstellationLyricsEngine.buildPhrases(
        lyrics,
        trackDurationMs: widget.controller.durationMs,
      );
      if (_phrases.isNotEmpty) return;
    }

    // Gentle fallback phrase from track metadata when lyrics are instrumental/unavailable
    final title = track?.title.trim().isNotEmpty == true ? track!.title : 'ArgonMusic TV';
    final artist = track?.artistName.trim().isNotEmpty == true ? track!.artistName : 'Ambient Studio';
    final synthetic = LyricsData(
      trackId: track?.id ?? 'ambient',
      isSynced: true,
      plainText: '$title\n$artist',
      lines: [
        LyricLine(startMs: 0, durationMs: 4000, text: title),
        LyricLine(startMs: 4000, durationMs: 4000, text: artist),
      ],
      source: 'ambient_fallback',
    );
    _phrases = ConstellationLyricsEngine.buildPhrases(synthetic, trackDurationMs: 8000);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _oledShiftTimer?.cancel();
    _ticker?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final settings = AppSettings();
    final reduceMotion = settings.reduceMotion;
    final style = widget.styleOverride ?? settings.tvKineticStyle;
    final intensity = settings.tvKineticIntensity;
    final t = widget.theme;
    final m = widget.metrics;
    final track = widget.controller.currentTrack;

    // Evaluate live constellation/lyric frame (looping safely for fallback phrases)
    final bool hasRealSynced = widget.controller.lyricsData?.isSynced == true &&
        (widget.controller.lyricsData?.lines.isNotEmpty ?? false);
    final int evalPosMs = hasRealSynced
        ? widget.controller.positionMs
        : ((_phase * 1000).round() % 8000);
    final frame = ConstellationLyricsEngine.evaluateAt(_phrases, evalPosMs);

    // Slow OLED burn-in drift (±16px Lissajous path; zero when Reduce Motion is enabled)
    final double driftX = reduceMotion ? 0.0 : math.sin(_phase * 0.14) * 16.0;
    final double driftY = reduceMotion ? 0.0 : math.cos(_phase * 0.11) * 12.0;

    final Color accent = t.accent;
    final Color secondary = Color.lerp(accent, const Color(0xFF38BDF8), 0.45) ?? accent;
    final Color deepBg = t.isLight
        ? t.background
        : (Color.lerp(const Color(0xFF06070D), accent, 0.10 + _beatEnergy * 0.08) ?? const Color(0xFF06070D));
    final Color ink = t.isLight ? const Color(0xFF141418) : Colors.white;

    final String fontFamily = style == 'kinetic_stage_poster' || settings.isTvEditorialMode
        ? ArgonTypography.displayFontFamily
        : ArgonTypography.fontFamily;
    final double painterScale = (m.scale * (0.95 + intensity * 0.35)).clamp(0.85, 1.85);
    final bool motionBlur = !reduceMotion &&
        (widget.adaptiveQuality?.quality ?? TvEffectQuality.high) == TvEffectQuality.high;

    Widget kineticCanvas;
    if (style == 'kinetic_type') {
      kineticCanvas = _buildKineticTypeLayer(
        frame: frame,
        track: track,
        ink: ink,
        accent: accent,
        fontFamily: fontFamily,
        metrics: m,
        reduceMotion: reduceMotion,
      );
    } else {
      final CustomPainter painter = switch (style) {
        'kinetic_stage_poster' => KineticStagePainter(
            frame: frame,
            primaryInk: ink,
            accentColor: accent,
            secondaryGlow: secondary,
            motionBlurEnabled: motionBlur,
            fontFamily: ArgonTypography.displayFontFamily,
            beatIntensity: reduceMotion ? 0.0 : _beatEnergy * intensity,
            scale: painterScale,
          ),
        'kinetic_stage_metro' => KineticStagePainter(
            frame: frame,
            primaryInk: ink,
            accentColor: secondary,
            secondaryGlow: accent,
            motionBlurEnabled: motionBlur,
            fontFamily: ArgonTypography.fontFamily,
            beatIntensity: reduceMotion ? 0.0 : _beatEnergy * intensity,
            scale: painterScale * 0.92,
          ),
        'echo_wave' => KineticEchoWavePainter(
            frame: frame,
            primaryInk: ink,
            accentColor: accent,
            secondaryGlow: secondary,
            motionBlurEnabled: motionBlur,
            fontFamily: fontFamily,
            beatIntensity: reduceMotion ? 0.0 : _beatEnergy * intensity,
            phase: reduceMotion ? 0.0 : _phase,
            scale: painterScale,
          ),
        'constellation_web' => ConstellationWebPainter(
            frame: frame,
            inkColor: ink,
            accentColor: accent,
            motionBlurEnabled: motionBlur,
            fontFamily: fontFamily,
            scale: painterScale,
          ),
        _ => KineticStackPainter(
            frame: frame,
            primaryInk: ink,
            accentInk: accent,
            motionBlurEnabled: motionBlur,
            fontFamily: fontFamily,
            scale: painterScale,
          ),
      };

      kineticCanvas = CustomPaint(
        painter: painter,
        size: Size.infinite,
      );
    }

    final Widget stage = RepaintBoundary(
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: RadialGradient(
            center: Alignment(
              reduceMotion ? 0.0 : math.sin(_phase * 0.18) * 0.35,
              reduceMotion ? -0.2 : math.cos(_phase * 0.13) * 0.25,
            ),
            radius: 1.25,
            colors: [
              Color.lerp(deepBg, accent, 0.22 * intensity) ?? deepBg,
              Color.lerp(deepBg, secondary, 0.10 * _beatEnergy) ?? deepBg,
              deepBg,
            ],
          ),
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (!widget.subtleBackdrop)
              Transform.translate(
                offset: Offset(driftX, driftY),
                child: Opacity(
                  opacity: widget.asBackground ? (0.45 * intensity).clamp(0.20, 0.65) : 0.96,
                  child: kineticCanvas,
                ),
              ),
            if (!widget.asBackground) _buildAmbientHudOverlay(t, m, track, style, driftX, driftY),
          ],
        ),
      ),
    );

    if (widget.asBackground) {
      return IgnorePointer(child: stage);
    }

    // Fullscreen / Idle Ambient mode: pressing K cycles styles; any other key wakes UI instantly!
    return Focus(
      autofocus: true,
      onKeyEvent: (_, event) {
        if (event is! KeyDownEvent) return KeyEventResult.ignored;
        final key = event.logicalKey;
        if (key == LogicalKeyboardKey.keyK ||
            key == LogicalKeyboardKey.channelDown ||
            key == LogicalKeyboardKey.gameButtonY) {
          AppSettings().cycleTvKineticStyle();
          if (mounted) setState(() {});
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.mediaPlayPause) {
          widget.controller.togglePlayPause();
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.mediaTrackNext) {
          widget.controller.next();
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.mediaTrackPrevious) {
          widget.controller.previous();
          return KeyEventResult.handled;
        }
        widget.onDismiss?.call();
        return KeyEventResult.handled;
      },
      child: GestureDetector(
        onTap: widget.onDismiss,
        child: stage,
      ),
    );
  }

  Widget _buildKineticTypeLayer({
    required ConstellationFrameState frame,
    required Track? track,
    required Color ink,
    required Color accent,
    required String fontFamily,
    required TvMetrics metrics,
    required bool reduceMotion,
  }) {
    final words = frame.phrase?.nodes.map((n) => n.text).toList() ??
        [track?.title ?? 'ArgonMusic', track?.artistName ?? 'TV Ambient'];
    final int activeIdx = frame.activeNodeIndex.clamp(0, math.max(0, words.length - 1)).toInt();
    final activeLine = words.join(' ');
    final activeWord = words.isNotEmpty ? words[activeIdx] : '';

    return Center(
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: metrics.overscanX * 1.4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedScale(
              scale: reduceMotion ? 1.0 : (1.0 + _beatEnergy * 0.08),
              duration: const Duration(milliseconds: 120),
              child: Text(
                activeWord.toUpperCase(),
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: fontFamily,
                  color: accent,
                  fontSize: metrics.heroTitleSize * 1.85,
                  fontWeight: FontWeight.w900,
                  letterSpacing: -1.5,
                  height: 0.96,
                ),
              ),
            ),
            const SizedBox(height: 18),
            Text(
              activeLine,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: fontFamily,
                color: ink.withValues(alpha: 0.78),
                fontSize: metrics.shelfTitleSize,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAmbientHudOverlay(
    ArgonThemeData t,
    TvMetrics m,
    Track? track,
    String style,
    double driftX,
    double driftY,
  ) {
    // Reposition badge gently across corners over time to prevent OLED burn-in
    final Alignment badgeAlign = switch (_oledQuadrant % 4) {
      0 => Alignment.bottomLeft,
      1 => Alignment.bottomRight,
      2 => Alignment.topRight,
      _ => Alignment.topLeft,
    };

    return Padding(
      padding: m.stagePadding,
      child: Stack(
        children: [
          Align(
            alignment: badgeAlign,
            child: Transform.translate(
              offset: Offset(driftX * 0.5, driftY * 0.5),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.48),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (track != null) ...[
                      ArgonArtworkImage(
                        url: track.coverUrl,
                        width: 58,
                        height: 58,
                        targetResolution: 160,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      const SizedBox(width: 14),
                    ],
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          track?.title ?? 'ArgonMusic TV Ambient',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: m.titleFontSize,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${track?.artistName ?? 'Playing'}  •  ${tvKineticStyleLabel(style)}  •  Press K to cycle · Any key to return',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: Colors.white70,
                            fontSize: m.captionFontSize * 0.9,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
