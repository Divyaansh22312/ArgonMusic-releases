import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' hide RepeatMode;
import 'package:flutter/services.dart';

import '../../core/platform/windows_integration_service.dart';
import '../../core/settings/app_settings.dart';
import '../../core/theme/dynamic_theme_service.dart';
import '../../core/widgets/argon_artwork.dart';
import '../../domain/models/music_models.dart';
import '../../domain/visualizer/visualizer_service.dart';
import '../controllers/player_controller.dart';
import '../widgets/visualizer/ambient_studio_view.dart';
import '../widgets/visualizer/constellation_lyrics_engine.dart';
import '../widgets/visualizer/kinetic_ambient_painters.dart';

/// Color & backdrop preset for [ConstellationAmbientScreen].
class ConstellationPalette {
  final String id;
  final String label;
  final Color deepBase;
  final Color midSilk;
  final Color brightGlow;
  final Color clockTint;
  final Color borderGlow;
  final Color inkColor;
  final Color accentColor;
  final Color secondaryGlow;
  final bool isLight;
  final bool usesCoverArt;

  const ConstellationPalette({
    required this.id,
    required this.label,
    required this.deepBase,
    required this.midSilk,
    required this.brightGlow,
    required this.clockTint,
    required this.borderGlow,
    this.inkColor = Colors.white,
    this.accentColor = const Color(0xFFFF5E6C),
    this.secondaryGlow = const Color(0xFF34D399),
    this.isLight = false,
    this.usesCoverArt = false,
  });

  static const ConstellationPalette crimson = ConstellationPalette(
    id: 'crimson',
    label: 'Crimson Velvet',
    deepBase: Color(0xFF1A0205),
    midSilk: Color(0xFF6B0812),
    brightGlow: Color(0xFFB81422),
    clockTint: Color(0xFFF6C6C9),
    borderGlow: Color(0xFFFFFFFF),
    accentColor: Color(0xFFFF5E6C),
    secondaryGlow: Color(0xFFFF85A1),
  );

  static const ConstellationPalette black = ConstellationPalette(
    id: 'black',
    label: 'Pure Black',
    deepBase: Color(0xFF000000),
    midSilk: Color(0xFF060608),
    brightGlow: Color(0xFF141418),
    clockTint: Color(0xFFFFFFFF),
    borderGlow: Color(0xFFFF6A3D),
    accentColor: Color(0xFFFF5E6C),
    secondaryGlow: Color(0xFF34D399),
  );

  static const ConstellationPalette white = ConstellationPalette(
    id: 'white',
    label: 'Pure White',
    deepBase: Color(0xFFF7F7F5),
    midSilk: Color(0xFFEBEAE4),
    brightGlow: Color(0xFFDCDAD2),
    clockTint: Color(0xFF16161A),
    borderGlow: Color(0xFF18181E),
    inkColor: Color(0xFF141418),
    accentColor: Color(0xFFE11D48),
    secondaryGlow: Color(0xFF2563EB),
    isLight: true,
  );

  static const ConstellationPalette blue = ConstellationPalette(
    id: 'blue',
    label: 'Electric Blue',
    deepBase: Color(0xFF030A1C),
    midSilk: Color(0xFF0E295E),
    brightGlow: Color(0xFF1D4ED8),
    clockTint: Color(0xFFDCEBFF),
    borderGlow: Color(0xFF60A5FA),
    accentColor: Color(0xFF38BDF8),
    secondaryGlow: Color(0xFF34D399),
  );

  static const ConstellationPalette obsidian = ConstellationPalette(
    id: 'obsidian',
    label: 'Midnight Obsidian',
    deepBase: Color(0xFF05070E),
    midSilk: Color(0xFF14213D),
    brightGlow: Color(0xFF2B4C8C),
    clockTint: Color(0xFFDCE8FF),
    borderGlow: Color(0xFFFFFFFF),
    accentColor: Color(0xFF60A5FA),
    secondaryGlow: Color(0xFF38BDF8),
  );

  static const ConstellationPalette gold = ConstellationPalette(
    id: 'gold',
    label: 'Royal Noir',
    deepBase: Color(0xFF140708),
    midSilk: Color(0xFF4A181F),
    brightGlow: Color(0xFF9C6D2E),
    clockTint: Color(0xFFF5DFB0),
    borderGlow: Color(0xFFFFF5DC),
    accentColor: Color(0xFFE6C16E),
    secondaryGlow: Color(0xFFF59E0B),
  );

  static const ConstellationPalette emerald = ConstellationPalette(
    id: 'emerald',
    label: 'Emerald Dusk',
    deepBase: Color(0xFF04140E),
    midSilk: Color(0xFF0C3B2B),
    brightGlow: Color(0xFF10B981),
    clockTint: Color(0xFFD1FAE5),
    borderGlow: Color(0xFF34D399),
    accentColor: Color(0xFF34D399),
    secondaryGlow: Color(0xFF2DD4BF),
  );

  static const ConstellationPalette violet = ConstellationPalette(
    id: 'violet',
    label: 'Ultraviolet',
    deepBase: Color(0xFF0E041A),
    midSilk: Color(0xFF3B1266),
    brightGlow: Color(0xFF9333EA),
    clockTint: Color(0xFFF3E8FF),
    borderGlow: Color(0xFFE879F9),
    accentColor: Color(0xFFFF409A),
    secondaryGlow: Color(0xFF4ADE80),
  );

  static ConstellationPalette fromCoverArt(Color accent) {
    final hsl = HSLColor.fromColor(accent);
    final vividAccent = hsl
        .withSaturation(hsl.saturation.clamp(0.55, 1.0))
        .withLightness(hsl.lightness.clamp(0.52, 0.70))
        .toColor();
    final border = Color.lerp(vividAccent, const Color(0xFFFF7A45), 0.35) ?? vividAccent;
    return ConstellationPalette(
      id: 'cover_art',
      label: 'Cover Art',
      deepBase: const Color(0xFF060608),
      midSilk: hsl.withLightness(0.18).toColor(),
      brightGlow: vividAccent,
      clockTint: Colors.white,
      borderGlow: border,
      inkColor: Colors.white,
      accentColor: vividAccent,
      secondaryGlow: const Color(0xFF4ADE80),
      usesCoverArt: true,
    );
  }

  static ConstellationPalette fromDynamicAccent(Color accent) {
    final hsl = HSLColor.fromColor(accent);
    final deep = hsl
        .withLightness(0.06)
        .withSaturation((hsl.saturation * 0.85).clamp(0.35, 0.90))
        .toColor();
    final mid = hsl
        .withLightness(0.22)
        .withSaturation((hsl.saturation * 0.95).clamp(0.45, 0.95))
        .toColor();
    final bright = hsl
        .withLightness(0.40)
        .withSaturation((hsl.saturation).clamp(0.50, 1.0))
        .toColor();
    final vivid = hsl
        .withLightness(0.60)
        .withSaturation(hsl.saturation.clamp(0.55, 1.0))
        .toColor();
    final tint = Color.lerp(Colors.white, accent, 0.22) ?? Colors.white;
    return ConstellationPalette(
      id: 'album',
      label: 'Album Gradient',
      deepBase: deep,
      midSilk: mid,
      brightGlow: bright,
      clockTint: tint,
      borderGlow: Colors.white,
      accentColor: vivid,
      secondaryGlow: const Color(0xFF4ADE80),
    );
  }

  static ConstellationPalette resolve(String id, Color dynamicAccent) {
    switch (id) {
      case 'cover_art':
        return fromCoverArt(dynamicAccent);
      case 'black':
        return black;
      case 'white':
        return white;
      case 'blue':
        return blue;
      case 'album':
        return fromDynamicAccent(dynamicAccent);
      case 'obsidian':
        return obsidian;
      case 'gold':
        return gold;
      case 'emerald':
        return emerald;
      case 'violet':
        return violet;
      case 'crimson':
      default:
        return crimson;
    }
  }

  static const List<String> order = [
    'cover_art',
    'crimson',
    'black',
    'white',
    'blue',
    'album',
    'obsidian',
    'gold',
    'emerald',
    'violet',
  ];
}

/// Fullscreen Desktop Ambient Lock-Screen & Constellation Synced Lyric Visualizer.
///
/// Features:
/// - Flowing velvet abstract background (Crimson Velvet / Dynamic Album Art / Obsidian / Gold)
/// - Luminous glowing screen-edge perimeter light reacting softly to audio energy
/// - Classic serif date & clock header
/// - Geometric constellation lyric web with gliding white crosshair target reticle
/// - Faint centered artist/track watermark
/// - Translucent glass Lock Card mode with quick toggle from bottom-right cover thumbnail
class ConstellationAmbientScreen extends StatefulWidget {
  final PlayerController controller;
  final bool startInLockMode;
  final bool autoFullscreenOnDesktop;

  const ConstellationAmbientScreen({
    super.key,
    required this.controller,
    this.startInLockMode = false,
    this.autoFullscreenOnDesktop = true,
  });

  static bool _isCurrentlyOpen = false;
  static bool get isCurrentlyOpen => _isCurrentlyOpen;

  static Future<void> show(
    BuildContext context,
    PlayerController controller, {
    bool startInLockMode = false,
    bool autoFullscreenOnDesktop = true,
  }) async {
    if (_isCurrentlyOpen) return;
    _isCurrentlyOpen = true;
    try {
      await Navigator.of(context, rootNavigator: true).push(
        PageRouteBuilder<void>(
          opaque: true,
          transitionDuration: const Duration(milliseconds: 340),
          reverseTransitionDuration: const Duration(milliseconds: 240),
          pageBuilder: (_, __, ___) => ConstellationAmbientScreen(
            controller: controller,
            startInLockMode: startInLockMode,
            autoFullscreenOnDesktop: autoFullscreenOnDesktop,
          ),
          transitionsBuilder: (_, animation, __, child) {
            return FadeTransition(
              opacity: CurvedAnimation(
                parent: animation,
                curve: Curves.easeOutCubic,
              ),
              child: child,
            );
          },
        ),
      );
    } finally {
      _isCurrentlyOpen = false;
    }
  }

  @override
  State<ConstellationAmbientScreen> createState() =>
      _ConstellationAmbientScreenState();
}

class _ConstellationAmbientScreenState extends State<ConstellationAmbientScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ambientTicker;
  Timer? _clockTimer;
  Timer? _hideHudTimer;
  DateTime _now = DateTime.now();

  bool _showHud = true;
  bool _forceCardMode = false;
  bool _isLockMode = false;
  bool _isNativeFullscreen = false;
  bool _visualizerSubscribed = false;

  String? _cachedLyricsSig;
  List<ConstellationPhrase> _phrases = const [];

  // Smooth 60/120fps monotonic clock anchor so lyric animations never step at 20Hz FFI polls
  int _anchorPosMs = 0;
  final Stopwatch _posStopwatch = Stopwatch();

  static String styleLabel(String id) {
    switch (id) {
      case 'ambient_studio':
        return 'Ambient Studio';
      case 'kinetic_pulse':
        return 'Kinetic Lock';
      case 'kinetic_stack':
        return 'Kinetic Stack';
      case 'kinetic_stage':
        return 'Kinetic Stage';
      case 'kinetic_echo':
        return 'Echo Wave';
      case 'kinetic_prism':
        return 'Chromatic Drift';
      case 'kinetic_neon':
        return 'Neon Verse';
      case 'kinetic_timepiece':
        return 'Timepiece';
      case 'constellation':
      default:
        return 'Constellation';
    }
  }

  int _smoothPositionMs() {
    if (!widget.controller.isPlaying || !_posStopwatch.isRunning) {
      return widget.controller.positionNotifier.value;
    }
    final delta = _posStopwatch.elapsedMilliseconds.clamp(0, 260);
    return _anchorPosMs + delta;
  }

  void _onPositionPolled() {
    _anchorPosMs = widget.controller.positionNotifier.value;
    _posStopwatch
      ..reset()
      ..start();
  }

  @override
  void initState() {
    super.initState();
    _isLockMode = widget.startInLockMode;
    _anchorPosMs = widget.controller.positionNotifier.value;
    if (widget.controller.isPlaying) _posStopwatch.start();
    _ambientTicker = AnimationController(
      vsync: this,
      duration: Duration(seconds: AppSettings().reduceMotion ? 48 : 24),
    );
    if (!Platform.environment.containsKey('FLUTTER_TEST')) {
      _ambientTicker.repeat();
    }

    if (!kIsWeb && Platform.isWindows && widget.autoFullscreenOnDesktop) {
      _isNativeFullscreen = true;
      unawaited(WindowsIntegrationService.instance.setFullscreen(
        true,
        topmost: _isLockMode,
      ));
    } else if (!kIsWeb && Platform.isAndroid) {
      // 100% Play-Protect-safe edge-to-edge immersive ambient display on Android
      unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky));
      if (_isLockMode) {
        unawaited(_setAndroidLockscreenMode(true));
      }
    }

    _rebuildPhrasesIfNeeded();
    widget.controller.addListener(_onPlayerChanged);
    widget.controller.positionNotifier.addListener(_onPositionPolled);
    AppSettings().addListener(_onSettingsChanged);
    DynamicThemeService().addListener(_onThemeChanged);

    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      final current = DateTime.now();
      if (current.minute != _now.minute || current.day != _now.day) {
        if (mounted) setState(() => _now = current);
      }
    });

    _syncVisualizerSubscription();
    _armHudHideTimer();
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _hideHudTimer?.cancel();
    _posStopwatch.stop();
    widget.controller.removeListener(_onPlayerChanged);
    widget.controller.positionNotifier.removeListener(_onPositionPolled);
    AppSettings().removeListener(_onSettingsChanged);
    DynamicThemeService().removeListener(_onThemeChanged);
    if (_visualizerSubscribed) {
      _visualizerSubscribed = false;
      VisualizerService.instance.removeConsumer();
    }
    if (_isNativeFullscreen && !kIsWeb && Platform.isWindows) {
      _isNativeFullscreen = false;
      unawaited(WindowsIntegrationService.instance.setFullscreen(false));
    } else if (!kIsWeb && Platform.isAndroid) {
      unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
      unawaited(_setAndroidLockscreenMode(false));
    }
    _ambientTicker.dispose();
    super.dispose();
  }

  static const MethodChannel _lifecycleChannel = MethodChannel('com.argonmusic.app/lifecycle');

  Future<void> _setAndroidLockscreenMode(bool enabled) async {
    if (kIsWeb || !Platform.isAndroid || Platform.environment.containsKey('FLUTTER_TEST')) return;
    try {
      await _lifecycleChannel.invokeMethod('setLockscreenMode', {'enabled': enabled});
    } catch (_) {}
  }

  void _toggleNativeFullscreen() {
    if (kIsWeb || !Platform.isWindows) return;
    setState(() => _isNativeFullscreen = !_isNativeFullscreen);
    unawaited(WindowsIntegrationService.instance.setFullscreen(
      _isNativeFullscreen,
      topmost: _isNativeFullscreen && _isLockMode,
    ));
    _revealHud();
  }

  void _toggleLockMode() {
    setState(() => _isLockMode = !_isLockMode);
    if (!kIsWeb && Platform.isAndroid) {
      unawaited(_setAndroidLockscreenMode(_isLockMode));
    } else if (!kIsWeb && Platform.isWindows) {
      if (_isLockMode && !_isNativeFullscreen) {
        _isNativeFullscreen = true;
      }
      unawaited(WindowsIntegrationService.instance.setFullscreen(
        _isNativeFullscreen,
        topmost: _isNativeFullscreen && _isLockMode,
      ));
    }
    _revealHud();
  }

  void _syncVisualizerSubscription() {
    final want = widget.controller.isPlaying &&
        !Platform.environment.containsKey('FLUTTER_TEST');
    if (want && !_visualizerSubscribed) {
      _visualizerSubscribed = true;
      VisualizerService.instance.addConsumer();
    } else if (!want && _visualizerSubscribed) {
      _visualizerSubscribed = false;
      VisualizerService.instance.removeConsumer();
    }
  }

  void _onPlayerChanged() {
    if (!mounted) return;
    _anchorPosMs = widget.controller.positionNotifier.value;
    if (widget.controller.isPlaying) {
      _posStopwatch
        ..reset()
        ..start();
    } else {
      _posStopwatch.stop();
    }
    _rebuildPhrasesIfNeeded();
    _syncVisualizerSubscription();
    setState(() {});
  }

  void _onSettingsChanged() {
    if (!mounted) return;
    _ambientTicker.duration =
        Duration(seconds: AppSettings().reduceMotion ? 48 : 24);
    if (!_ambientTicker.isAnimating &&
        !Platform.environment.containsKey('FLUTTER_TEST')) {
      _ambientTicker.repeat();
    }
    _syncVisualizerSubscription();
    setState(() {});
  }

  void _onThemeChanged() {
    if (mounted) setState(() {});
  }

  void _rebuildPhrasesIfNeeded() {
    final lyrics = widget.controller.lyricsData;
    final track = widget.controller.currentTrack;
    final sig =
        '${track?.id ?? ''}|${lyrics?.trackId ?? ''}|${lyrics?.lines.length ?? 0}|${lyrics?.isSynced ?? false}';
    if (sig == _cachedLyricsSig) return;
    _cachedLyricsSig = sig;
    if (lyrics != null && lyrics.isSynced && lyrics.lines.isNotEmpty) {
      _phrases = ConstellationLyricsEngine.buildPhrases(
        lyrics,
        trackDurationMs: widget.controller.durationMs > 0
            ? widget.controller.durationMs
            : (track?.durationMs ?? 0),
      );
    } else {
      _phrases = const [];
    }
  }

  void _armHudHideTimer() {
    _hideHudTimer?.cancel();
    _hideHudTimer = Timer(const Duration(milliseconds: 2600), () {
      if (mounted && _showHud) {
        setState(() => _showHud = false);
      }
    });
  }

  void _revealHud() {
    if (!_showHud) {
      setState(() => _showHud = true);
    }
    _armHudHideTimer();
  }

  void _cyclePalette() {
    final settings = AppSettings();
    final idx = ConstellationPalette.order.indexOf(settings.constellationPalette);
    final next = ConstellationPalette
        .order[(idx + 1) % ConstellationPalette.order.length];
    settings.setConstellationPalette(next);
    _revealHud();
  }

  void _cycleStyle() {
    final settings = AppSettings();
    const styles = AppSettings.allowedConstellationStyles;
    final idx = styles.indexOf(settings.constellationStyle);
    final next = styles[(idx + 1) % styles.length];
    settings.setConstellationStyle(next);
    _revealHud();
  }

  void _toggleDesktopStage() {
    if (kIsWeb || !Platform.isWindows) return;
    final settings = AppSettings();
    final next = !settings.desktopStageEnabled;
    if (next) {
      settings.setDesktopStageBackdrop(settings.constellationPalette == 'album'
          ? 'cover_art'
          : settings.constellationPalette);
    }
    settings.setDesktopStageEnabled(next);
    _revealHud();
  }

  String _formatDate(DateTime dt) {
    const weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];
    return '${weekdays[dt.weekday - 1]} ${dt.day} ${months[dt.month - 1]}';
  }

  String _formatClock(DateTime dt) {
    final h = dt.hour.toString().padLeft(2, '0');
    final m = dt.minute.toString().padLeft(2, '0');
    return '$h:$m';
  }

  String _formatMs(int ms) {
    final sec = (ms / 1000).floor().clamp(0, 86400);
    final m = sec ~/ 60;
    final s = sec % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final settings = AppSettings();
    final dynamicAccent =
        DynamicThemeService().currentDynamicColor ?? const Color(0xFFB81422);
    final palette = ConstellationPalette.resolve(
      settings.constellationPalette,
      dynamicAccent,
    );
    final track = widget.controller.currentTrack;
    final isPlaying = widget.controller.isPlaying;

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            Navigator.of(context).maybePop(),
        const SingleActivator(LogicalKeyboardKey.space): () {
          widget.controller.togglePlayPause();
          _revealHud();
        },
        const SingleActivator(LogicalKeyboardKey.arrowRight): () {
          widget.controller.next();
          _revealHud();
        },
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () {
          widget.controller.previous();
          _revealHud();
        },
        const SingleActivator(LogicalKeyboardKey.keyC): () {
          setState(() => _forceCardMode = !_forceCardMode);
          _revealHud();
        },
        const SingleActivator(LogicalKeyboardKey.keyP): _cyclePalette,
        const SingleActivator(LogicalKeyboardKey.keyM): _cycleStyle,
        const SingleActivator(LogicalKeyboardKey.keyB): () {
          settings.setConstellationMotionBlur(!settings.constellationMotionBlur);
          _revealHud();
        },
        const SingleActivator(LogicalKeyboardKey.keyD): _toggleDesktopStage,
        const SingleActivator(LogicalKeyboardKey.bracketRight): () {
          settings.setDesktopStageScale(settings.desktopStageScale + 0.15);
          _revealHud();
        },
        const SingleActivator(LogicalKeyboardKey.bracketLeft): () {
          settings.setDesktopStageScale(settings.desktopStageScale - 0.15);
          _revealHud();
        },
        const SingleActivator(LogicalKeyboardKey.keyQ): () {
          settings.setConstellationShowQuote(!settings.constellationShowQuote);
          _revealHud();
        },
        const SingleActivator(LogicalKeyboardKey.keyG): () {
          settings.setConstellationGlowBorder(!settings.constellationGlowBorder);
          _revealHud();
        },
        const SingleActivator(LogicalKeyboardKey.keyL): _toggleLockMode,
        const SingleActivator(LogicalKeyboardKey.f11): () => Navigator.of(context).maybePop(),
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          backgroundColor: settings.constellationStyle == 'ambient_studio'
              ? Colors.black
              : palette.deepBase,
          body: settings.constellationStyle == 'ambient_studio'
              ? AmbientStudioView(
                  controller: widget.controller,
                  ticker: _ambientTicker,
                  startInLockMode: _isLockMode,
                  onExit: () => Navigator.of(context).maybePop(),
                  onCycleStyle: _cycleStyle,
                  onLockModeChanged: (locked) {
                    setState(() => _isLockMode = locked);
                    if (!kIsWeb && Platform.isAndroid) {
                      unawaited(_setAndroidLockscreenMode(locked));
                    }
                  },
                )
              : MouseRegion(
            cursor: _showHud ? SystemMouseCursors.basic : SystemMouseCursors.none,
            onHover: (_) => _revealHud(),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _revealHud,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  // 1. Flowing velvet / solid color / full-bleed Cover Art background
                  RepaintBoundary(
                    child: (palette.usesCoverArt &&
                            settings.constellationStyle != 'kinetic_timepiece' &&
                            track != null &&
                            (track.coverUrl ?? '').trim().isNotEmpty)
                        ? AnimatedBuilder(
                            animation: _ambientTicker,
                            child: RepaintBoundary(
                              child: ArgonArtworkImage(
                                url: track.coverUrl,
                                width: double.infinity,
                                height: double.infinity,
                                targetResolution: settings.gamingMode ? 480 : 640,
                                borderRadius: BorderRadius.zero,
                              ),
                            ),
                            builder: (context, coverChild) {
                              final phase = _ambientTicker.value * math.pi * 2;
                              final scale = settings.gamingMode
                                  ? 1.04
                                  : 1.06 + 0.03 * math.sin(phase);
                              final dx = settings.gamingMode
                                  ? 0.0
                                  : 10.0 * math.cos(phase * 0.7);
                              final dy = settings.gamingMode
                                  ? 0.0
                                  : 8.0 * math.sin(phase * 0.9);
                              return Stack(
                                fit: StackFit.expand,
                                children: [
                                  Transform.translate(
                                    offset: Offset(dx, dy),
                                    child: Transform.scale(
                                      scale: scale,
                                      child: coverChild,
                                    ),
                                  ),
                                  // Live atmospheric mist + drifting light haze for vivid cover-art ambiance
                                  CustomPaint(
                                    painter: _LiveAmbientAtmospherePainter(
                                      phase: phase,
                                      accent: palette.accentColor,
                                      secondary: palette.secondaryGlow,
                                    ),
                                  ),
                                  // Atmospheric vignette for crisp lyric legibility
                                  DecoratedBox(
                                    decoration: BoxDecoration(
                                      gradient: RadialGradient(
                                        center: Alignment.center,
                                        radius: 0.92,
                                        colors: [
                                          Colors.black.withValues(alpha: 0.24),
                                          Colors.black.withValues(alpha: 0.72),
                                        ],
                                        stops: const [0.25, 1.0],
                                      ),
                                    ),
                                  ),
                                ],
                              );
                            },
                          )
                        : (palette.id == 'black' || palette.id == 'white')
                            ? ColoredBox(color: palette.deepBase)
                            : AnimatedBuilder(
                                animation: _ambientTicker,
                                builder: (context, _) => CustomPaint(
                                  painter: _VelvetFlowPainter(
                                    phase: _ambientTicker.value * math.pi * 2,
                                    palette: palette,
                                    isChromaticDrift:
                                        settings.constellationStyle == 'kinetic_prism',
                                  ),
                                ),
                              ),
                  ),

                  // 2. Main stage driven smoothly at 60/120fps via monotonic interpolated clock
                  AnimatedBuilder(
                    animation: Listenable.merge([
                      _ambientTicker,
                      widget.controller.positionNotifier,
                    ]),
                    builder: (context, _) {
                      final posMs = _smoothPositionMs();
                      final frame = ConstellationLyricsEngine.evaluateAt(
                        _phrases,
                        posMs,
                        offsetMs: widget.controller.lyricsOffsetMs,
                      );
                      final showConstellation = !_forceCardMode &&
                          frame.phrase != null &&
                          frame.activeNodeIndex >= 0;
                      final activeStyle = settings.constellationStyle;
                      final fftBeat =
                          VisualizerService.instance.frameNotifier.value.beatIntensity;

                      final screenSize = MediaQuery.sizeOf(context);
                      final isNarrowPhone = screenSize.width < 560;
                      final effectiveScale = isNarrowPhone
                          ? (settings.desktopStageScale * 0.84).clamp(0.65, 1.50)
                          : settings.desktopStageScale;

                      CustomPainter lyricPainter;
                      if (activeStyle == 'kinetic_pulse') {
                        lyricPainter = KineticPulsePainter(
                          frame: frame,
                          primaryInk: palette.inkColor,
                          accentColor: palette.accentColor,
                          secondaryGlow: palette.secondaryGlow,
                          motionBlurEnabled: settings.constellationMotionBlur &&
                              !settings.reduceMotion,
                          fontFamily: settings.desktopWidgetLyricsFont,
                          beatIntensity: isPlaying ? fftBeat : 0.0,
                          phase: _ambientTicker.value * math.pi * 2,
                          scale: effectiveScale,
                        );
                      } else if (activeStyle == 'kinetic_stack') {
                        lyricPainter = KineticStackPainter(
                          frame: frame,
                          primaryInk: palette.inkColor,
                          accentInk: palette.accentColor,
                          motionBlurEnabled: settings.constellationMotionBlur &&
                              !settings.reduceMotion,
                          fontFamily: settings.desktopWidgetLyricsFont,
                          scale: effectiveScale,
                        );
                      } else if (activeStyle == 'kinetic_stage') {
                        lyricPainter = KineticStagePainter(
                          frame: frame,
                          primaryInk: palette.inkColor,
                          accentColor: palette.accentColor,
                          secondaryGlow: palette.secondaryGlow,
                          motionBlurEnabled: settings.constellationMotionBlur &&
                              !settings.reduceMotion,
                          fontFamily: settings.desktopWidgetLyricsFont,
                          beatIntensity: isPlaying ? fftBeat : 0.0,
                          scale: effectiveScale,
                        );
                      } else if (activeStyle == 'kinetic_echo') {
                        lyricPainter = KineticEchoWavePainter(
                          frame: frame,
                          primaryInk: palette.inkColor,
                          accentColor: palette.accentColor,
                          secondaryGlow: palette.secondaryGlow,
                          motionBlurEnabled: settings.constellationMotionBlur &&
                              !settings.reduceMotion,
                          fontFamily: settings.desktopWidgetLyricsFont,
                          beatIntensity: isPlaying ? fftBeat : 0.0,
                          phase: _ambientTicker.value * math.pi * 2,
                          scale: effectiveScale,
                        );
                      } else if (activeStyle == 'kinetic_prism') {
                        lyricPainter = KineticChromaticDriftPainter(
                          frame: frame,
                          primaryInk: palette.inkColor,
                          accentColor: palette.accentColor,
                          secondaryGlow: palette.secondaryGlow,
                          motionBlurEnabled: settings.constellationMotionBlur &&
                              !settings.reduceMotion,
                          fontFamily: settings.desktopWidgetLyricsFont,
                          beatIntensity: isPlaying ? fftBeat : 0.0,
                          phase: _ambientTicker.value * math.pi * 2,
                          scale: effectiveScale,
                        );
                      } else if (activeStyle == 'kinetic_neon') {
                        lyricPainter = KineticNeonVersePainter(
                          frame: frame,
                          primaryInk: palette.inkColor,
                          accentColor: palette.accentColor,
                          secondaryGlow: palette.secondaryGlow,
                          motionBlurEnabled: settings.constellationMotionBlur &&
                              !settings.reduceMotion,
                          fontFamily: settings.desktopWidgetLyricsFont,
                          beatIntensity: isPlaying ? fftBeat : 0.0,
                          phase: _ambientTicker.value * math.pi * 2,
                          scale: effectiveScale,
                        );
                      } else if (activeStyle == 'kinetic_timepiece') {
                        lyricPainter = KineticTimepiecePainter(
                          frame: frame,
                          phrases: _phrases,
                          primaryInk: palette.inkColor,
                          accentColor: palette.accentColor,
                          secondaryGlow: palette.secondaryGlow,
                          motionBlurEnabled: settings.constellationMotionBlur &&
                              !settings.reduceMotion,
                          fontFamily: settings.desktopWidgetLyricsFont,
                          beatIntensity: isPlaying ? fftBeat : 0.0,
                          phase: _ambientTicker.value * math.pi * 2,
                          scale: effectiveScale,
                        );
                      } else {
                        lyricPainter = ConstellationWebPainter(
                          frame: frame,
                          inkColor: palette.inkColor,
                          accentColor: palette.accentColor,
                          motionBlurEnabled: settings.constellationMotionBlur &&
                              !settings.reduceMotion,
                          fontFamily: settings.desktopWidgetLyricsFont,
                          scale: effectiveScale,
                        );
                      }

                      return Stack(
                        fit: StackFit.expand,
                        children: [
                          // Center subtle uppercase artist/track watermark (constellation mode)
                          if (track != null && activeStyle == 'constellation')
                            IgnorePointer(
                              child: AnimatedOpacity(
                                opacity: showConstellation ? 0.17 : 0.0,
                                duration: const Duration(milliseconds: 520),
                                child: Center(
                                  child: Padding(
                                    padding: EdgeInsets.only(
                                      top: isNarrowPhone ? 36 : 56,
                                      left: 20,
                                      right: 20,
                                    ),
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          track.artistName.toUpperCase(),
                                          textAlign: TextAlign.center,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontFamily: 'Georgia',
                                            fontSize: isNarrowPhone ? 20 : 34,
                                            fontWeight: FontWeight.w500,
                                            letterSpacing: isNarrowPhone ? 4.0 : 7.0,
                                            color: palette.inkColor,
                                          ),
                                        ),
                                        const SizedBox(height: 6),
                                        Text(
                                          track.title.toUpperCase(),
                                          textAlign: TextAlign.center,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: isNarrowPhone ? 12 : 15,
                                            fontWeight: FontWeight.w600,
                                            letterSpacing: isNarrowPhone ? 3.2 : 5.5,
                                            color: palette.inkColor,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),

                          // Veiled circular album cover revolving inside the Timepiece dial
                          if (activeStyle == 'kinetic_timepiece' &&
                              track != null &&
                              (track.coverUrl ?? '').trim().isNotEmpty)
                            Builder(
                              builder: (ctx) {
                                final dial = KineticTimepiecePainter.computeDialGeometry(
                                    MediaQuery.sizeOf(ctx));
                                final artDiameter = dial.radius * 1.56;
                                return Positioned(
                                  left: dial.center.dx - artDiameter * 0.5,
                                  top: dial.center.dy - artDiameter * 0.5,
                                  width: artDiameter,
                                  height: artDiameter,
                                  child: IgnorePointer(
                                    child: AnimatedOpacity(
                                      opacity: showConstellation ? 0.36 : 0.14,
                                      duration: const Duration(milliseconds: 420),
                                      child: ClipOval(
                                        child: Transform.rotate(
                                          angle: _ambientTicker.value * math.pi * 2 * 0.35,
                                          child: ArgonArtworkImage(
                                            url: track.coverUrl,
                                            width: artDiameter,
                                            height: artDiameter,
                                            targetResolution: 512,
                                            borderRadius: BorderRadius.zero,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),

                          // Active Kinetic / Constellation Synced Lyric Stage
                          Positioned.fill(
                            child: IgnorePointer(
                              child: AnimatedOpacity(
                                opacity: showConstellation ? 1.0 : 0.0,
                                duration: const Duration(milliseconds: 300),
                                child: RepaintBoundary(
                                  child: CustomPaint(
                                    key: ValueKey('ambient_painter_$activeStyle'),
                                    painter: lyricPainter,
                                  ),
                                ),
                              ),
                            ),
                          ),

                          // Translucent Argon-styled Bottom Pill Mini-Player for Neon Verse mode
                          if (activeStyle == 'kinetic_neon' &&
                              showConstellation &&
                              track != null)
                            Positioned(
                              left: 16,
                              right: 88,
                              bottom: 22,
                              child: SafeArea(
                                top: false,
                                child: Align(
                                  alignment: Alignment.bottomCenter,
                                  child: _buildNeonVersePlayerPill(
                                    track: track,
                                    isPlaying: isPlaying,
                                    posMs: posMs,
                                    palette: palette,
                                    activePhraseText: frame.phrase?.nodes
                                            .map((n) => n.text)
                                            .join(' ') ??
                                        '',
                                  ),
                                ),
                              ),
                            ),

                          // Translucent Glass Lock Card (when paused, intro, no lyrics, or toggled)
                          Center(
                            child: AnimatedSwitcher(
                              duration: const Duration(milliseconds: 420),
                              switchInCurve: Curves.easeOutCubic,
                              switchOutCurve: Curves.easeInCubic,
                              child: showConstellation
                                  ? const SizedBox.shrink(
                                      key: ValueKey('constellation_active'),
                                    )
                                  : _buildLockCard(
                                      track: track,
                                      isPlaying: isPlaying,
                                      posMs: posMs,
                                      palette: palette,
                                      showQuote: settings.constellationShowQuote,
                                      quote: settings.constellationQuote,
                                    ),
                            ),
                          ),

                          // Bottom-right compact album art badge (click to toggle card)
                          if (track != null)
                            Positioned(
                              right: 26,
                              bottom: 24,
                              child: AnimatedOpacity(
                                opacity: showConstellation ? 0.92 : 0.0,
                                duration: const Duration(milliseconds: 300),
                                child: IgnorePointer(
                                  ignoring: !showConstellation,
                                  child: Tooltip(
                                    message: 'Toggle Glass Player Card (C)',
                                    child: InkWell(
                                      onTap: () => setState(
                                          () => _forceCardMode = !_forceCardMode),
                                      borderRadius: BorderRadius.circular(10),
                                      child: Container(
                                        padding: const EdgeInsets.all(2),
                                        decoration: BoxDecoration(
                                          borderRadius: BorderRadius.circular(12),
                                          border: Border.all(
                                            color: Colors.white
                                                .withValues(alpha: 0.35),
                                            width: 1,
                                          ),
                                          boxShadow: [
                                            BoxShadow(
                                              color: Colors.black
                                                  .withValues(alpha: 0.45),
                                              blurRadius: 14,
                                            ),
                                          ],
                                        ),
                                        child: ArgonArtworkImage(
                                          url: track.coverUrl,
                                          width: 48,
                                          height: 48,
                                          targetResolution: 256,
                                          borderRadius:
                                              BorderRadius.circular(9),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      );
                    },
                  ),

                  // 3. Top-center Serif Date & Clock Header (SafeArea + responsive Android phone sizing)
                  Positioned(
                    top: 0,
                    left: 16,
                    right: 16,
                    child: SafeArea(
                      bottom: false,
                      child: Builder(
                        builder: (ctx) {
                          final w = MediaQuery.sizeOf(ctx).width;
                          final isNarrow = w < 560;
                          return Padding(
                            padding: EdgeInsets.only(top: isNarrow ? 54 : 26),
                            child: IgnorePointer(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    _formatDate(_now),
                                    style: TextStyle(
                                      fontFamily: 'Georgia',
                                      fontSize: isNarrow ? 13 : 16,
                                      fontWeight: FontWeight.w500,
                                      letterSpacing: 1.2,
                                      color: palette.clockTint.withValues(alpha: 0.86),
                                      shadows: const [
                                        Shadow(color: Colors.black54, blurRadius: 8),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    _formatClock(_now),
                                    style: TextStyle(
                                      fontFamily: 'Georgia',
                                      fontSize: isNarrow ? 46 : 78,
                                      height: 1.0,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: -1.0,
                                      color: palette.clockTint.withValues(alpha: 0.94),
                                      shadows: [
                                        Shadow(
                                          color: palette.deepBase.withValues(alpha: 0.8),
                                          blurRadius: 20,
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),

                  // 4. Luminous White Screen-Edge Perimeter Glow Border
                  if (settings.constellationGlowBorder)
                    Positioned.fill(
                      child: IgnorePointer(
                        child: RepaintBoundary(
                          child: ValueListenableBuilder(
                            valueListenable:
                                VisualizerService.instance.frameNotifier,
                            builder: (context, fftFrame, _) {
                              return AnimatedBuilder(
                                animation: _ambientTicker,
                                builder: (context, _) {
                                  final breath = 0.5 +
                                      0.5 *
                                          math.sin(
                                              _ambientTicker.value * math.pi * 6);
                                  final energy = isPlaying
                                      ? (0.55 +
                                              fftFrame.beatIntensity * 0.45 +
                                              breath * 0.12)
                                          .clamp(0.45, 1.0)
                                      : (0.45 + breath * 0.20);
                                  return CustomPaint(
                                    painter: _PerimeterGlowPainter(
                                      glowColor: palette.borderGlow,
                                      intensity: energy,
                                    ),
                                  );
                                },
                              );
                            },
                          ),
                        ),
                      ),
                    ),

                  // 5. Auto-hiding minimal controls HUD (horizontally scrollable & SafeArea-clamped on phones!)
                  Positioned(
                    top: 0,
                    left: 10,
                    right: 10,
                    child: SafeArea(
                      bottom: false,
                      child: Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: Align(
                          alignment: MediaQuery.sizeOf(context).width < 680
                              ? Alignment.topCenter
                              : Alignment.topRight,
                          child: AnimatedOpacity(
                            opacity: _showHud ? 1.0 : 0.0,
                            duration: const Duration(milliseconds: 240),
                            child: IgnorePointer(
                              ignoring: !_showHud,
                              child: SingleChildScrollView(
                                scrollDirection: Axis.horizontal,
                                child: Container(
                                  key: const Key('constellation_hud_bar'),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 6,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.black.withValues(alpha: 0.48),
                                    borderRadius: BorderRadius.circular(24),
                                    border: Border.all(
                                      color: Colors.white.withValues(alpha: 0.18),
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      _HudPillButton(
                                        icon: Icons.auto_awesome_motion_rounded,
                                        label: styleLabel(settings.constellationStyle),
                                        onTap: _cycleStyle,
                                      ),
                                      const SizedBox(width: 6),
                                      _HudPillButton(
                                        icon: Icons.palette_outlined,
                                        label: palette.label,
                                        onTap: _cyclePalette,
                                      ),
                                      const SizedBox(width: 6),
                                      _HudPillButton(
                                        icon: _forceCardMode
                                            ? Icons.auto_awesome_rounded
                                            : Icons.credit_card_rounded,
                                        label: _forceCardMode ? 'Lyrics' : 'Card',
                                        onTap: () {
                                          setState(
                                              () => _forceCardMode = !_forceCardMode);
                                          _revealHud();
                                        },
                                      ),
                                      const SizedBox(width: 4),
                                      _HudIconButton(
                                        icon: Icons.text_decrease_rounded,
                                        tooltip: 'Smaller Size ([)',
                                        onTap: () {
                                          settings.setDesktopStageScale(
                                              settings.desktopStageScale - 0.15);
                                          _revealHud();
                                        },
                                      ),
                                      _HudIconButton(
                                        icon: Icons.text_increase_rounded,
                                        tooltip: 'Larger Size (])',
                                        onTap: () {
                                          settings.setDesktopStageScale(
                                              settings.desktopStageScale + 0.15);
                                          _revealHud();
                                        },
                                      ),
                                      _HudIconButton(
                                        icon: settings.constellationMotionBlur
                                            ? Icons.motion_photos_on_rounded
                                            : Icons.motion_photos_off_rounded,
                                        tooltip: settings.constellationMotionBlur
                                            ? 'Motion Blur: On (B)'
                                            : 'Motion Blur: Off (B)',
                                        onTap: () {
                                          settings.setConstellationMotionBlur(
                                              !settings.constellationMotionBlur);
                                          _revealHud();
                                        },
                                      ),
                                      _HudIconButton(
                                        icon: settings.constellationGlowBorder
                                            ? Icons.crop_free_rounded
                                            : Icons.border_clear_rounded,
                                        tooltip: 'Toggle Edge Glow (G)',
                                        onTap: () {
                                          settings.setConstellationGlowBorder(
                                              !settings.constellationGlowBorder);
                                          _revealHud();
                                        },
                                      ),
                                      if (!kIsWeb && Platform.isWindows) ...[
                                        _HudIconButton(
                                          icon: settings.desktopStageEnabled
                                              ? Icons.desktop_windows_rounded
                                              : Icons.desktop_windows_outlined,
                                          tooltip: settings.desktopStageEnabled
                                              ? 'Live Desktop Screen: ON (D)'
                                              : 'Play on Desktop Screen (D)',
                                          onTap: _toggleDesktopStage,
                                        ),
                                        _HudIconButton(
                                          icon: _isLockMode
                                              ? Icons.lock_rounded
                                              : Icons.lock_open_rounded,
                                          tooltip: _isLockMode
                                              ? 'Lock-Screen Mode Active (L)'
                                              : 'Enable Lock-Screen Mode (L)',
                                          onTap: _toggleLockMode,
                                        ),
                                        _HudIconButton(
                                          icon: _isNativeFullscreen
                                              ? Icons.fullscreen_exit_rounded
                                              : Icons.fullscreen_rounded,
                                          tooltip: _isNativeFullscreen
                                              ? 'Windowed Mode (F11)'
                                              : 'True PC Fullscreen (F11)',
                                          onTap: _toggleNativeFullscreen,
                                        ),
                                      ],
                                      _HudIconButton(
                                        icon: Icons.close_rounded,
                                        tooltip: _isLockMode
                                            ? 'Unlock & Exit (Esc)'
                                            : 'Exit Ambient Stage (Esc)',
                                        onTap: () => Navigator.of(context).maybePop(),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildNeonVersePlayerPill({
    required Track track,
    required bool isPlaying,
    required int posMs,
    required ConstellationPalette palette,
    required String activePhraseText,
  }) {
    final durMs = math.max(
      1,
      widget.controller.durationMs > 0
          ? widget.controller.durationMs
          : track.durationMs,
    );
    final clampedPos = posMs.clamp(0, durMs);
    final progress = (clampedPos / durMs).clamp(0.0, 1.0);
    final repeatMode = widget.controller.repeatMode;

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 440),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (activePhraseText.trim().isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(
                activePhraseText,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: palette.inkColor.withValues(alpha: 0.54),
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                  letterSpacing: 0.4,
                ),
              ),
            ),
          Container(
            padding: const EdgeInsets.fromLTRB(8, 6, 12, 6),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.48),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: palette.accentColor.withValues(alpha: 0.24),
                width: 1,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.35),
                  blurRadius: 20,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: Row(
              children: [
                InkWell(
                  onTap: widget.controller.togglePlayPause,
                  borderRadius: BorderRadius.circular(999),
                  child: Container(
                    width: 36,
                    height: 36,
                    decoration: const BoxDecoration(
                      color: Colors.white,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                      color: const Color(0xFF0A0B10),
                      size: 21,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        track.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Row(
                        children: [
                          Text(
                            _formatMs(clampedPos),
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.56),
                              fontSize: 9.5,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                          Expanded(
                            child: SizedBox(
                              height: 18,
                              child: SliderTheme(
                                data: SliderTheme.of(context).copyWith(
                                  trackHeight: 2.2,
                                  thumbShape: const RoundSliderThumbShape(
                                    enabledThumbRadius: 4.5,
                                  ),
                                  overlayShape: const RoundSliderOverlayShape(
                                    overlayRadius: 9,
                                  ),
                                  activeTrackColor: palette.accentColor,
                                  inactiveTrackColor:
                                      Colors.white.withValues(alpha: 0.16),
                                  thumbColor: Colors.white,
                                ),
                                child: Slider(
                                  value: progress,
                                  onChanged: (v) =>
                                      widget.controller.seek((v * durMs).round()),
                                ),
                              ),
                            ),
                          ),
                          Text(
                            _formatMs(durMs),
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.56),
                              fontSize: 9.5,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 4),
                IconButton(
                  constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                  padding: EdgeInsets.zero,
                  icon: Icon(
                    repeatMode == RepeatMode.one
                        ? Icons.repeat_one_rounded
                        : Icons.repeat_rounded,
                    size: 18,
                    color: repeatMode == RepeatMode.off
                        ? Colors.white.withValues(alpha: 0.45)
                        : palette.accentColor,
                  ),
                  onPressed: widget.controller.toggleRepeat,
                  tooltip: 'Repeat Mode',
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLockCard({
    required Track? track,
    required bool isPlaying,
    required int posMs,
    required ConstellationPalette palette,
    required bool showQuote,
    required String quote,
  }) {
    final durMs = widget.controller.durationMs > 0
        ? widget.controller.durationMs
        : (track?.durationMs ?? 0);
    final progress = durMs > 0 ? (posMs / durMs).clamp(0.0, 1.0) : 0.0;

    final mqSize = MediaQuery.sizeOf(context);
    final isNarrow = mqSize.width < 520;
    final isShort = mqSize.height < 720;
    final cardWidth = (mqSize.width - 36).clamp(240.0, 340.0);
    final artSize = isShort ? 132.0 : (isNarrow ? 164.0 : 196.0);

    return SingleChildScrollView(
      key: const ValueKey('lock_card_view'),
      padding: EdgeInsets.only(
        top: isShort ? 118 : (isNarrow ? 128 : 110),
        bottom: 20,
        left: 18,
        right: 18,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (showQuote && quote.trim().isNotEmpty) ...[
            Text(
              '"${quote.trim()}"',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: 'Georgia',
                fontSize: isNarrow ? 15 : 18,
                fontStyle: FontStyle.italic,
                color: Colors.white.withValues(alpha: 0.88),
                shadows: const [Shadow(color: Colors.black54, blurRadius: 10)],
              ),
            ),
            SizedBox(height: isShort ? 14 : 22),
          ],
          ClipRRect(
            borderRadius: BorderRadius.circular(24),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
              child: Container(
                width: cardWidth,
                padding: EdgeInsets.all(isShort ? 14 : 18),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.36),
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.22),
                    width: 1.0,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.45),
                      blurRadius: 32,
                      offset: const Offset(0, 14),
                    ),
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (track != null)
                      ClipRRect(
                        borderRadius: BorderRadius.circular(16),
                        child: ArgonArtworkImage(
                          url: track.coverUrl,
                          width: artSize,
                          height: artSize,
                          targetResolution: 512,
                          borderRadius: BorderRadius.circular(16),
                        ),
                      )
                    else
                      Container(
                        width: artSize,
                        height: artSize,
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Icon(
                          Icons.music_note_rounded,
                          size: isShort ? 42 : 56,
                          color: Colors.white54,
                        ),
                      ),
                    const SizedBox(height: 16),
                    Text(
                      track?.title ?? 'Nothing Playing',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      track?.artistName ?? 'Play a song to start constellation lyrics',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.72),
                        fontSize: 12.5,
                      ),
                    ),
                    const SizedBox(height: 14),
                    // Progress bar
                    Row(
                      children: [
                        Text(
                          _formatMs(posMs),
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.65),
                            fontSize: 10.5,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(3),
                            child: LinearProgressIndicator(
                              value: progress,
                              minHeight: 3.5,
                              backgroundColor:
                                  Colors.white.withValues(alpha: 0.20),
                              valueColor:
                                  AlwaysStoppedAnimation<Color>(palette.clockTint),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          _formatMs(durMs),
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.65),
                            fontSize: 10.5,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    // Transport controls
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        IconButton(
                          icon: const Icon(Icons.skip_previous_rounded,
                              color: Colors.white, size: 26),
                          onPressed: widget.controller.previous,
                        ),
                        const SizedBox(width: 10),
                        Container(
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.18),
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.32),
                            ),
                          ),
                          child: IconButton(
                            icon: Icon(
                              isPlaying
                                  ? Icons.pause_rounded
                                  : Icons.play_arrow_rounded,
                              color: Colors.white,
                              size: 28,
                            ),
                            onPressed: widget.controller.togglePlayPause,
                          ),
                        ),
                        const SizedBox(width: 10),
                        IconButton(
                          icon: const Icon(Icons.skip_next_rounded,
                              color: Colors.white, size: 26),
                          onPressed: widget.controller.next,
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

class _HudPillButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _HudPillButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(18),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: Colors.white, size: 15),
            const SizedBox(width: 6),
            Text(
              label,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HudIconButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  const _HudIconButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: Icon(icon, color: Colors.white, size: 18),
        ),
      ),
    );
  }
}

/// Paints the deep moody flowing crimson/velvet abstract silk waves.
class _VelvetFlowPainter extends CustomPainter {
  final double phase;
  final ConstellationPalette palette;
  final bool isChromaticDrift;

  const _VelvetFlowPainter({
    required this.phase,
    required this.palette,
    this.isChromaticDrift = false,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    if (isChromaticDrift) {
      // Unique colorful minimal backdrop for Chromatic Drift (distinct from velvet modes)
      final prismBg = Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFF0A0D18),
            Color(0xFF130E24),
            Color(0xFF09131C),
          ],
        ).createShader(rect);
      canvas.drawRect(rect, prismBg);

      void drawPrismBloom(Offset center, double radius, Color color, double alpha) {
        final p = Paint()
          ..shader = RadialGradient(
            colors: [
              color.withValues(alpha: alpha),
              color.withValues(alpha: alpha * 0.30),
              color.withValues(alpha: 0.0),
            ],
            stops: const [0.0, 0.55, 1.0],
          ).createShader(Rect.fromCircle(center: center, radius: radius));
        canvas.drawCircle(center, radius, p);
      }

      final diag = math.sqrt(size.width * size.width + size.height * size.height);
      drawPrismBloom(
        Offset(
          size.width * (0.24 + 0.14 * math.sin(phase)),
          size.height * (0.28 + 0.10 * math.cos(phase * 0.85)),
        ),
        diag * 0.44,
        const Color(0xFFFF4D8D),
        0.38,
      );
      drawPrismBloom(
        Offset(
          size.width * (0.78 + 0.12 * math.cos(phase * 0.75)),
          size.height * (0.38 + 0.12 * math.sin(phase * 0.9)),
        ),
        diag * 0.44,
        const Color(0xFF00E5FF),
        0.36,
      );
      drawPrismBloom(
        Offset(
          size.width * (0.58 + 0.14 * math.sin(phase * 1.1 + 1.2)),
          size.height * (0.76 + 0.09 * math.cos(phase * 0.7)),
        ),
        diag * 0.42,
        const Color(0xFFA855F7),
        0.34,
      );
      drawPrismBloom(
        Offset(
          size.width * (0.22 + 0.10 * math.cos(phase * 0.65)),
          size.height * (0.78 + 0.08 * math.sin(phase * 1.0)),
        ),
        diag * 0.34,
        const Color(0xFFFFB020),
        0.26,
      );
      return;
    }

    // Base deep velvet gradient
    final bgPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          palette.deepBase,
          palette.midSilk.withValues(alpha: 0.78),
          palette.deepBase,
        ],
      ).createShader(rect);
    canvas.drawRect(rect, bgPaint);

    // 3 slowly drifting luminous velvet lobes
    void drawLobe(Offset center, double radius, Color color, double alpha) {
      final p = Paint()
        ..shader = RadialGradient(
          colors: [
            color.withValues(alpha: alpha),
            color.withValues(alpha: alpha * 0.35),
            color.withValues(alpha: 0.0),
          ],
          stops: const [0.0, 0.52, 1.0],
        ).createShader(Rect.fromCircle(center: center, radius: radius));
      canvas.drawCircle(center, radius, p);
    }

    final diag = math.sqrt(size.width * size.width + size.height * size.height);
    drawLobe(
      Offset(
        size.width * (0.30 + 0.14 * math.sin(phase)),
        size.height * (0.42 + 0.12 * math.cos(phase * 0.8)),
      ),
      diag * 0.52,
      palette.brightGlow,
      0.56,
    );
    drawLobe(
      Offset(
        size.width * (0.74 + 0.12 * math.cos(phase * 0.7)),
        size.height * (0.58 + 0.14 * math.sin(phase * 0.9)),
      ),
      diag * 0.48,
      palette.midSilk,
      0.68,
    );
    drawLobe(
      Offset(
        size.width * (0.52 + 0.10 * math.sin(phase * 1.2 + 1.4)),
        size.height * (0.28 + 0.08 * math.cos(phase * 0.6)),
      ),
      diag * 0.36,
      palette.brightGlow,
      0.32,
    );

    // Subtle silk shadow vignette for depth
    final vigPaint = Paint()
      ..shader = RadialGradient(
        center: Alignment.center,
        radius: 0.92,
        colors: [
          Colors.transparent,
          Colors.black.withValues(alpha: 0.52),
        ],
        stops: const [0.55, 1.0],
      ).createShader(rect);
    canvas.drawRect(rect, vigPaint);
  }

  @override
  bool shouldRepaint(covariant _VelvetFlowPainter oldDelegate) {
    return oldDelegate.phase != phase ||
        oldDelegate.palette.id != palette.id ||
        oldDelegate.isChromaticDrift != isChromaticDrift;
  }
}

/// Paints the luminous glowing white perimeter bezel light around the viewport edge.
class _PerimeterGlowPainter extends CustomPainter {
  final Color glowColor;
  final double intensity;

  const _PerimeterGlowPainter({
    required this.glowColor,
    required this.intensity,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const inset = 4.0;
    final rrect = RRect.fromRectAndRadius(
      Rect.fromLTWH(
        inset,
        inset,
        math.max(0, size.width - inset * 2),
        math.max(0, size.height - inset * 2),
      ),
      const Radius.circular(18),
    );

    // Wide soft outer bloom
    final outerGlow = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 10.0 + intensity * 6.0
      ..color = glowColor.withValues(alpha: 0.24 * intensity)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 14);
    canvas.drawRRect(rrect, outerGlow);

    // Medium crisp halo
    final midGlow = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4.5
      ..color = glowColor.withValues(alpha: 0.58 * intensity)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5);
    canvas.drawRRect(rrect, midGlow);

    // Razor-sharp inner white filament
    final coreLine = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0
      ..color = glowColor.withValues(alpha: (0.85 + 0.15 * intensity).clamp(0.0, 1.0));
    canvas.drawRRect(rrect, coreLine);
  }

  @override
  bool shouldRepaint(covariant _PerimeterGlowPainter oldDelegate) {
    return (oldDelegate.intensity - intensity).abs() > 0.015 ||
        oldDelegate.glowColor != glowColor;
  }
}

/// Soft animated fog/aurora haze layered gently over full-bleed Cover Art in Ambient Constellation
/// & Kinetic modes so the background always feels alive without hurting lyric legibility.
class _LiveAmbientAtmospherePainter extends CustomPainter {
  final double phase;
  final Color accent;
  final Color secondary;

  const _LiveAmbientAtmospherePainter({
    required this.phase,
    required this.accent,
    required this.secondary,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    final diag = math.sqrt(size.width * size.width + size.height * size.height);
    final c1 = Offset(
      size.width * (0.28 + 0.16 * math.sin(phase * 0.9)),
      size.height * (0.34 + 0.12 * math.cos(phase * 0.7)),
    );
    canvas.drawCircle(
      c1,
      diag * 0.42,
      Paint()
        ..shader = RadialGradient(
          colors: [
            accent.withValues(alpha: 0.26),
            accent.withValues(alpha: 0.08),
            Colors.transparent,
          ],
          stops: const [0.0, 0.50, 1.0],
        ).createShader(Rect.fromCircle(center: c1, radius: diag * 0.42)),
    );

    final c2 = Offset(
      size.width * (0.76 + 0.14 * math.cos(phase * 0.8)),
      size.height * (0.66 + 0.12 * math.sin(phase * 1.1)),
    );
    canvas.drawCircle(
      c2,
      diag * 0.38,
      Paint()
        ..shader = RadialGradient(
          colors: [
            secondary.withValues(alpha: 0.18),
            Colors.transparent,
          ],
          stops: const [0.0, 1.0],
        ).createShader(Rect.fromCircle(center: c2, radius: diag * 0.38)),
    );
  }

  @override
  bool shouldRepaint(covariant _LiveAmbientAtmospherePainter oldDelegate) {
    return (oldDelegate.phase - phase).abs() > 0.01 ||
        oldDelegate.accent != accent ||
        oldDelegate.secondary != secondary;
  }
}
