import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/settings/app_settings.dart';
import '../../core/shortcuts/app_shortcuts.dart';
import '../../core/theme/argon_theme.dart';
import '../../core/theme/dynamic_theme_service.dart';
import '../../core/widgets/argon_artwork.dart';
import '../../core/widgets/argon_motion_widgets.dart';
import '../../core/widgets/argon_shell_backdrop.dart';
import '../../core/widgets/glass_container.dart';
import '../controllers/player_controller.dart';
import '../widgets/lyrics/synced_lyrics_view.dart';
import '../widgets/visualizer/visualizer_widget.dart';

/// Immersive Fullscreen Lyrics experience across Windows, Phone, and TV.
/// - Auto-hides chrome & controls after 3 seconds of no input
/// - Reappears immediately on tap, mouse move, scroll, or key press
/// - Supports swipe down, Esc, Back, or pressing L again to exit
class FullscreenLyricsScreen extends StatefulWidget {
  final PlayerController controller;

  const FullscreenLyricsScreen({
    super.key,
    required this.controller,
  });

  static Future<void> show(BuildContext context, PlayerController controller) {
    return Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => FullscreenLyricsScreen(controller: controller),
      ),
    );
  }

  @override
  State<FullscreenLyricsScreen> createState() => _FullscreenLyricsScreenState();
}

class _FullscreenLyricsScreenState extends State<FullscreenLyricsScreen>
    with SingleTickerProviderStateMixin {
  bool _chromeVisible = true;
  bool _isExiting = false;
  Timer? _hideTimer;
  late final AnimationController _ambientController;
  final FocusNode _focusNode = FocusNode();
  Offset? _pointerDownPos;
  Duration? _pointerDownAt;

  @override
  void initState() {
    super.initState();
    _ambientController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 12),
    );
    if (!AppSettings().reduceMotion) {
      _ambientController.repeat(reverse: true);
    }
    _bumpChromeTimer();
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    _ambientController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _bumpChromeTimer() {
    if (!mounted) return;
    if (!_chromeVisible) {
      setState(() => _chromeVisible = true);
    }
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) {
        setState(() => _chromeVisible = false);
      }
    });
  }

  void _exitFullscreen() {
    if (_isExiting || !mounted) return;
    _isExiting = true;
    if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    }
  }

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (event is KeyDownEvent) {
      _bumpChromeTimer();
      final key = event.logicalKey;
      if (key == LogicalKeyboardKey.escape ||
          key == LogicalKeyboardKey.goBack ||
          key == LogicalKeyboardKey.browserBack ||
          AppShortcutManager.instance
              .getShortcut(AppShortcutAction.fullscreenLyrics)
              .matchesEvent(event)) {
        _exitFullscreen();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.space || key == LogicalKeyboardKey.select) {
        widget.controller.togglePlayPause();
        return KeyEventResult.handled;
      }
    }
    return KeyEventResult.ignored;
  }

  String _formatTime(int ms) {
    final totalSec = (ms / 1000).floor().clamp(0, 359999);
    final m = totalSec ~/ 60;
    final s = totalSec % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final settings = AppSettings();
    return PopScope(
      canPop: true,
      child: Focus(
        focusNode: _focusNode,
        autofocus: true,
        onKeyEvent: _handleKeyEvent,
        child: MouseRegion(
          onHover: (_) => _bumpChromeTimer(),
          child: Listener(
            behavior: HitTestBehavior.translucent,
            onPointerDown: (event) {
              _bumpChromeTimer();
              _pointerDownPos = event.position;
              _pointerDownAt = event.timeStamp;
            },
            onPointerUp: (event) {
              final start = _pointerDownPos;
              final startTime = _pointerDownAt;
              _pointerDownPos = null;
              _pointerDownAt = null;
              if (start != null && startTime != null) {
                final dy = event.position.dy - start.dy;
                final dx = (event.position.dx - start.dx).abs();
                final elapsedMs = (event.timeStamp - startTime).inMilliseconds.clamp(1, 10000);
                final velocityY = (dy * 1000.0) / elapsedMs;
                final startedInTopBand = start.dy < 150;
                if (dy > 90 &&
                    dy > dx * 1.5 &&
                    (startedInTopBand || (dy > 180 && velocityY > 550))) {
                  _exitFullscreen();
                }
              }
            },
            onPointerCancel: (_) {
              _pointerDownPos = null;
              _pointerDownAt = null;
            },
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onTap: _bumpChromeTimer,
              onVerticalDragEnd: (details) {
                if ((details.primaryVelocity ?? 0) > 220) {
                  _exitFullscreen();
                } else {
                  _bumpChromeTimer();
                }
              },
              child: ListenableBuilder(
                listenable: Listenable.merge([widget.controller, settings, DynamicThemeService()]),
                builder: (context, _) {
                  final theme = ArgonTheme.of(context);
                  final track = widget.controller.currentTrack;
                  final bgStyle = settings.lyricsBackgroundStyle;
                  final artColor = DynamicThemeService().currentDynamicColor ?? theme.accent;

                  return Scaffold(
                    key: const Key('fullscreen_lyrics_screen'),
                    backgroundColor: theme.background,
                    body: Stack(
                      children: [
                        // 1. Animated Background Layer
                        if (bgStyle == 'Visualizer') ...[
                          Positioned.fill(
                            child: ColoredBox(color: theme.background),
                          ),
                          const Positioned.fill(
                            child: Opacity(
                              opacity: 0.45,
                              child: VisualizerWidget(
                                showSpectrum: true,
                                showParticles: true,
                                showBackgroundGlow: true,
                              ),
                            ),
                          ),
                        ] else if (bgStyle == 'Album Gradient') ...[
                          Positioned.fill(
                            child: AnimatedBuilder(
                              animation: _ambientController,
                              builder: (_, _) {
                                final drift = settings.reduceMotion
                                    ? 0.0
                                    : (_ambientController.value - 0.5) * 0.28;
                                return DecoratedBox(
                                  decoration: BoxDecoration(
                                    gradient: RadialGradient(
                                      center: Alignment(drift, -0.3 + drift * 0.5),
                                      radius: 1.35,
                                      colors: [
                                        artColor.withValues(alpha: theme.isLight ? 0.24 : 0.36),
                                        theme.secondaryAccent.withValues(
                                          alpha: theme.isLight ? 0.12 : 0.18,
                                        ),
                                        theme.background,
                                      ],
                                      stops: const [0.0, 0.48, 1.0],
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                        ] else
                          Positioned.fill(
                            child: ColoredBox(color: theme.background),
                          ),

                        // Atmospheric Snowfall / Gold Dust when applicable
                        if (theme.themeId == 'argon_festive' || theme.themeId == 'royal_aurum')
                          const Positioned.fill(
                            child: ThemeAmbientParticleOverlay(),
                          ),

                        // 2. Main Big Typography Lyrics Stage (2D Synced or True 3D Perspective Lyrics with Live Translation & Style Studio)
                        Positioned.fill(
                          child: SafeArea(
                            child: SyncedLyricsView(
                              key: ValueKey(
                                settings.lyrics3dMode
                                    ? 'fullscreen_3d_lyrics_view'
                                    : 'fullscreen_synced_lyrics_view',
                              ),
                              controller: widget.controller,
                              isCompact: false,
                              isFullscreenMode: true,
                              onUserInteraction: _bumpChromeTimer,
                            ),
                          ),
                        ),

                        // 3. Top Auto-Hiding Chrome
                        Positioned(
                          top: 0,
                          left: 0,
                          right: 0,
                          child: IgnorePointer(
                            ignoring: !_chromeVisible,
                            child: AnimatedOpacity(
                              key: const Key('fullscreen_lyrics_top_chrome'),
                              opacity: _chromeVisible ? 1.0 : 0.0,
                              duration: const Duration(milliseconds: 220),
                              child: SafeArea(
                                bottom: false,
                                child: Container(
                                  margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                                  child: GlassContainer(
                                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                                    borderRadius: BorderRadius.circular(18),
                                    child: Row(
                                      children: [
                                        if (track?.coverUrl != null) ...[
                                          ArgonArtworkImage(
                                            url: track!.coverUrl,
                                            width: 40,
                                            height: 40,
                                            targetResolution: 200,
                                            borderRadius: BorderRadius.circular(8),
                                            showDepthShadow: false,
                                            showGlassBorder: false,
                                          ),
                                          const SizedBox(width: 12),
                                        ],
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Text(
                                                track?.title ?? 'Fullscreen Lyrics',
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  color: theme.textPrimary,
                                                  fontWeight: FontWeight.bold,
                                                  fontSize: 14,
                                                ),
                                              ),
                                              Text(
                                                track?.artistName ?? 'ArgonMusic',
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  color: theme.textSecondary,
                                                  fontSize: 12,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        // 3D Perspective Lyrics 1-tap pill
                                        GestureDetector(
                                          key: const Key('fullscreen_lyrics_3d_toggle'),
                                          onTap: () {
                                            _bumpChromeTimer();
                                            settings.setLyrics3dMode(!settings.lyrics3dMode);
                                            setState(() {});
                                          },
                                          child: AnimatedContainer(
                                            duration: const Duration(milliseconds: 200),
                                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                            decoration: BoxDecoration(
                                              color: settings.lyrics3dMode
                                                  ? theme.accent
                                                  : theme.surfaceCard.withValues(alpha: 0.7),
                                              borderRadius: BorderRadius.circular(16),
                                              border: Border.all(
                                                color: settings.lyrics3dMode
                                                    ? theme.accent
                                                    : theme.borderSubtle,
                                              ),
                                            ),
                                            child: Text(
                                              '3D',
                                              style: TextStyle(
                                                fontSize: 11.5,
                                                fontWeight: FontWeight.w800,
                                                color: settings.lyrics3dMode
                                                    ? theme.playButtonForeground
                                                    : theme.textPrimary,
                                              ),
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        // Karaoke Mode 1-tap pill (vocal cut + pop-out singing lyrics)
                                        GestureDetector(
                                          key: const Key('fullscreen_lyrics_karaoke_toggle'),
                                          onTap: () {
                                            _bumpChromeTimer();
                                            final next = !settings.karaokeModeEnabled;
                                            widget.controller.updateKaraokeMode(next);
                                            setState(() {});
                                          },
                                          child: AnimatedContainer(
                                            duration: const Duration(milliseconds: 220),
                                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                            decoration: BoxDecoration(
                                              gradient: settings.karaokeModeEnabled
                                                  ? const LinearGradient(
                                                      colors: [Color(0xFFEC4899), Color(0xFFF59E0B)],
                                                    )
                                                  : null,
                                              color: settings.karaokeModeEnabled
                                                  ? null
                                                  : theme.surfaceCard.withValues(alpha: 0.7),
                                              borderRadius: BorderRadius.circular(16),
                                              border: Border.all(
                                                color: settings.karaokeModeEnabled
                                                    ? const Color(0xFFFFD166)
                                                    : theme.borderSubtle,
                                              ),
                                            ),
                                            child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Icon(
                                                  Icons.mic_external_on_rounded,
                                                  size: 15,
                                                  color: settings.karaokeModeEnabled
                                                      ? Colors.white
                                                      : theme.textSecondary,
                                                ),
                                                const SizedBox(width: 5),
                                                Text(
                                                  settings.karaokeModeEnabled ? 'KARAOKE ON' : 'Karaoke',
                                                  style: TextStyle(
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.w800,
                                                    color: settings.karaokeModeEnabled
                                                        ? Colors.white
                                                        : theme.textPrimary,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        IconButton(
                                          key: const Key('fullscreen_lyrics_exit_button'),
                                          tooltip: 'Exit Fullscreen Lyrics (Esc)',
                                          icon: Icon(
                                            Icons.fullscreen_exit_rounded,
                                            color: theme.textPrimary,
                                          ),
                                          onPressed: _exitFullscreen,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),

                        // 4. Bottom Auto-Hiding Transport Controls + Always-Visible Thin Progress Line
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IgnorePointer(
                                ignoring: !_chromeVisible,
                                child: AnimatedOpacity(
                                  key: const Key('fullscreen_lyrics_bottom_chrome'),
                                  opacity: _chromeVisible ? 1.0 : 0.0,
                                  duration: const Duration(milliseconds: 220),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                                    child: GlassContainer(
                                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                                      borderRadius: BorderRadius.circular(20),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          IconButton(
                                            icon: Icon(Icons.skip_previous_rounded, color: theme.textPrimary),
                                            onPressed: () {
                                              _bumpChromeTimer();
                                              widget.controller.previous();
                                            },
                                          ),
                                          const SizedBox(width: 6),
                                          MorphingPlayPauseButton(
                                            isPlaying: widget.controller.isPlaying,
                                            size: 40,
                                            iconSize: 22,
                                            onTap: () {
                                              _bumpChromeTimer();
                                              widget.controller.togglePlayPause();
                                            },
                                          ),
                                          const SizedBox(width: 6),
                                          IconButton(
                                            icon: Icon(Icons.skip_next_rounded, color: theme.textPrimary),
                                            onPressed: () {
                                              _bumpChromeTimer();
                                              widget.controller.next();
                                            },
                                          ),
                                          const SizedBox(width: 12),
                                          ValueListenableBuilder<int>(
                                            valueListenable: widget.controller.positionNotifier,
                                            builder: (_, pos, _) {
                                              final dur = widget.controller.durationMs;
                                              return Text(
                                                '${_formatTime(pos)} / ${_formatTime(dur)}',
                                                style: TextStyle(color: theme.textMuted, fontSize: 11.5),
                                              );
                                            },
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              // Thin Progress Line (remains visible smoothly during immersive view)
                              ValueListenableBuilder<int>(
                                valueListenable: widget.controller.positionNotifier,
                                builder: (_, pos, _) {
                                  final dur = widget.controller.durationMs;
                                  final pct = dur > 0 ? (pos / dur).clamp(0.0, 1.0) : 0.0;
                                  return SizedBox(
                                    key: const Key('fullscreen_lyrics_progress_line'),
                                    height: 3.5,
                                    width: double.infinity,
                                    child: LinearProgressIndicator(
                                      value: pct,
                                      backgroundColor: theme.isLight
                                          ? Colors.black.withValues(alpha: 0.12)
                                          : Colors.white.withValues(alpha: 0.12),
                                      valueColor: AlwaysStoppedAnimation<Color>(theme.accent),
                                    ),
                                  );
                                },
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}
