import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart' hide RepeatMode;
import 'package:flutter/services.dart';
import '../../core/settings/app_settings.dart';
import '../../core/theme/argon_theme.dart';
import '../../core/theme/argon_typography.dart';
import '../../core/theme/dynamic_theme_service.dart';
import '../../core/utils/audio_quality_formatter.dart';
import '../../core/widgets/argon_artwork.dart';
import '../../core/widgets/lossless_badge.dart';
import '../../domain/audio_engine/audio_bookmark_service.dart';
import '../../domain/models/music_models.dart';
import '../controllers/player_controller.dart';
import '../screens/artist_screen.dart';
import '../screens/fullscreen_lyrics_screen.dart';
import '../shell/page_transition.dart';
import '../widgets/lyrics/synced_lyrics_view.dart';
import '../widgets/player/argon_now_playing_styles.dart';
import '../widgets/player/music_video_player_widget.dart';
import '../widgets/remote/phone_remote_sheet.dart';
import '../widgets/settings/argon_audio_lab_sheet.dart';
import '../widgets/sleep/sleep_timer_modal.dart';
import '../widgets/visualizer/visualizer_widget.dart';
import 'tv_focus_widgets.dart';
import 'tv_kinetic_ambient.dart';

/// Full-bleed 10-foot TV Now Playing Stage:
/// - Full-screen background: plays synced Music Video (when selected) or subtle
///   pigment wash transitioning seamlessly to unobstructed full-bleed Kinetic Motion
///   when idle and the playbar minimizes.
/// - Clean floating header slot (`topBar`) at top that auto-hides when idle.
/// - Synced Lyrics prominently placed on center-right (replacing oversized artist walls),
///   while About the Artist lives cleanly as a pill action button.
/// - Bottom full-width progress bar (`ValueListenableBuilder` isolated) + single clean
///   transport & action strip designed for 960x540dp, 1080p, and 4K TVs with zero clipping.
/// - Dual-mode presentation: Minimalist Focus & Editorial Studio (`NOW SPINNING · EDITORIAL STUDIO`,
///   `Pull-Quote Lyrics`).
class TvNowPlayingStage extends StatefulWidget {
  final ArgonThemeData theme;
  final TvMetrics metrics;
  final PlayerController controller;
  final TvAdaptiveQualityController? adaptiveQuality;
  final bool hasMusicVideo;
  final VoidCallback onOpenMusicVideo;
  final VoidCallback? onOpenAmbient;
  final Widget? topBar;

  const TvNowPlayingStage({
    super.key,
    required this.theme,
    required this.metrics,
    required this.controller,
    this.adaptiveQuality,
    required this.hasMusicVideo,
    required this.onOpenMusicVideo,
    this.onOpenAmbient,
    this.topBar,
  });

  @override
  State<TvNowPlayingStage> createState() => _TvNowPlayingStageState();
}

class _TvNowPlayingStageState extends State<TvNowPlayingStage> {
  String _rightPane = 'lyrics'; // 'lyrics' | 'queue' | 'stats'
  bool _showVisualizer = false;
  bool _showVinylTurntable = true;
  bool _useVideoBackground = false;
  bool _isPlaybarMinimized = false;
  Timer? _idleMinimizeTimer;
  int _seekHoldStreak = 0;
  DateTime _lastSeekAt = DateTime.fromMillisecondsSinceEpoch(0);
  Color? _pigmentColor;
  String? _pigmentCoverUrl;

  @override
  void initState() {
    super.initState();
    _extractPigment();
    _resetIdleTimer();
  }

  @override
  void didUpdateWidget(covariant TvNowPlayingStage oldWidget) {
    super.didUpdateWidget(oldWidget);
    _extractPigment();
    if (oldWidget.controller.currentTrack?.id != widget.controller.currentTrack?.id) {
      if (!widget.hasMusicVideo) {
        _useVideoBackground = false;
      }
      _wakePlaybar();
    }
  }

  @override
  void dispose() {
    _idleMinimizeTimer?.cancel();
    super.dispose();
  }

  void _wakePlaybar() {
    if (_isPlaybarMinimized && mounted) {
      setState(() => _isPlaybarMinimized = false);
    }
    _resetIdleTimer();
  }

  void _resetIdleTimer() {
    _idleMinimizeTimer?.cancel();
    if (Platform.environment.containsKey('FLUTTER_TEST')) return;
    if (!widget.controller.isPlaying) return;
    _idleMinimizeTimer = Timer(const Duration(seconds: 6), () {
      if (mounted && widget.controller.isPlaying) {
        setState(() => _isPlaybarMinimized = true);
      }
    });
  }

  void _extractPigment() {
    final url = widget.controller.currentTrack?.coverUrl;
    if (url == _pigmentCoverUrl) return;
    _pigmentCoverUrl = url;
    _pigmentColor = DynamicThemeService().currentDynamicColor;
  }

  void _seekStep(int direction) {
    _wakePlaybar();
    final now = DateTime.now();
    if (now.difference(_lastSeekAt).inMilliseconds < 420) {
      _seekHoldStreak = (_seekHoldStreak + 1).clamp(0, 12);
    } else {
      _seekHoldStreak = 0;
    }
    _lastSeekAt = now;
    final stepMs = _seekHoldStreak >= 5
        ? 35000
        : (_seekHoldStreak >= 2 ? 20000 : 10000);
    final dur = widget.controller.durationMs;
    final nextPos = (widget.controller.positionMs + direction * stepMs)
        .clamp(0, dur > 0 ? dur : 3600000);
    widget.controller.seek(nextPos);
  }

  void _addBookmark(Track track) {
    final pos = widget.controller.positionMs;
    AudioBookmarkService.instance.addBookmark(
      trackId: track.id,
      trackTitle: track.title,
      artist: track.artistName,
      positionMs: pos,
      note: 'Saved from ArgonMusic TV at ${_fmtMs(pos)}',
    );
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        content: Text('Bookmark saved at ${_fmtMs(pos)}'),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  void _openAboutArtist(Track track) {
    _wakePlaybar();
    Navigator.of(context).push(
      ArgonFluidRoute(
        builder: (_) => ArtistScreen(
          artist: Artist(
            id: track.artistName,
            name: track.artistName,
            avatarUrl: track.coverUrl,
            sourceProviderId: track.sourceProviderId,
          ),
          controller: widget.controller,
          onBack: () => Navigator.of(context).pop(),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.theme;
    final m = widget.metrics;
    final settings = AppSettings();
    final isEditorial = settings.isTvEditorialMode;
    final track = widget.controller.currentTrack;
    final sp = widget.controller.currentSignalPath;
    final dur = widget.controller.durationMs.clamp(1, 36000000);

    if (track == null) {
      return Stack(
        fit: StackFit.expand,
        children: [
          if (widget.topBar != null)
            Positioned(top: 0, left: 0, right: 0, child: widget.topBar!),
          Center(
            child: TvEmptyErrorState(
              theme: t,
              metrics: m,
              icon: Icons.music_note_rounded,
              title: 'Nothing Playing Yet',
              message: 'Select any song from Home, Search, Explore, or Library to play on ArgonMusic TV.',
            ),
          ),
        ],
      );
    }

    final Color washAccent = _pigmentColor ?? t.accent;
    final Color washBg = t.isLight
        ? (Color.lerp(t.background, washAccent, 0.08) ?? t.background)
        : (Color.lerp(const Color(0xFF07080F), washAccent, 0.24) ?? t.background);
    final bool showVideoBg = _useVideoBackground &&
        widget.hasMusicVideo &&
        !settings.batterySaverMode;
    final bool compact = m.scale < 0.9;
    final animDur = settings.reduceMotion
        ? Duration.zero
        : const Duration(milliseconds: 280);

    return Listener(
      onPointerDown: (_) => _wakePlaybar(),
      child: Focus(
        canRequestFocus: false,
        onKeyEvent: (_, event) {
          if (event is KeyDownEvent || event is KeyRepeatEvent) {
            final wasMinimized = _isPlaybarMinimized;
            _wakePlaybar();
            if (event.logicalKey == LogicalKeyboardKey.mediaFastForward) {
              _seekStep(1);
              return KeyEventResult.handled;
            }
            if (event.logicalKey == LogicalKeyboardKey.mediaRewind) {
              _seekStep(-1);
              return KeyEventResult.handled;
            }
            if (event is KeyDownEvent && event.logicalKey == LogicalKeyboardKey.keyK) {
              AppSettings().cycleTvKineticStyle();
              setState(() {});
              return KeyEventResult.handled;
            }
            if (wasMinimized && event is KeyDownEvent) {
              return KeyEventResult.handled;
            }
          }
          return KeyEventResult.ignored;
        },
        child: Stack(
          fit: StackFit.expand,
          children: [
            // Layer 0a: Deep radial pigment backdrop
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: const Alignment(-0.45, -0.25),
                  radius: 1.35,
                  colors: [washBg, t.background],
                ),
              ),
            ),

            // Layer 0b: Full-bleed Background (Music Video if selected, else Kinetic Motion)
            if (showVideoBg)
              Positioned.fill(
                child: RepaintBoundary(
                  child: MusicVideoPlayerWidget(
                    videoId: track.id,
                    title: track.title,
                    artist: track.artistName,
                    trackDurationMs: track.durationMs,
                    controller: widget.controller,
                    isFullscreen: true,
                    isTvMode: true,
                    onBackToSong: () => setState(() => _useVideoBackground = false),
                  ),
                ),
              )
            else if (!settings.reduceMotion && !settings.batterySaverMode)
              Positioned.fill(
                child: TvKineticAmbientView(
                  theme: t,
                  metrics: m,
                  controller: widget.controller,
                  adaptiveQuality: widget.adaptiveQuality,
                  asBackground: true,
                  subtleBackdrop: !_isPlaybarMinimized,
                  isVisible: true,
                ),
              ),

            // Layer 0c: Legibility scrim (fades light when minimized so Music Video / Kinetic blooms cleanly)
            Positioned.fill(
              child: IgnorePointer(
                child: AnimatedOpacity(
                  opacity: _isPlaybarMinimized ? 0.18 : 1.0,
                  duration: animDur,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        stops: const [0.0, 0.25, 0.62, 1.0],
                        colors: t.isLight
                            ? [
                                t.background.withValues(alpha: 0.72),
                                t.background.withValues(alpha: 0.12),
                                t.background.withValues(alpha: 0.36),
                                t.background.withValues(alpha: 0.92),
                              ]
                            : [
                                Colors.black.withValues(alpha: 0.68),
                                Colors.black.withValues(alpha: 0.18),
                                Colors.black.withValues(alpha: 0.56),
                                Colors.black.withValues(alpha: 0.92),
                              ],
                      ),
                    ),
                  ),
                ),
              ),
            ),

            // Layer 1 & 2: Full-bleed Stage Chrome (Top bar + Center Lyrics + Bottom Playbar)
            AnimatedOpacity(
              opacity: _isPlaybarMinimized ? 0.0 : 1.0,
              duration: animDur,
              child: IgnorePointer(
                ignoring: _isPlaybarMinimized,
                child: FocusTraversalGroup(
                  child: Column(
                    children: [
                      if (widget.topBar != null) widget.topBar!,

                      // Middle: Open Left Stage (for Visualizer or unobstructed Motion/Video) + Prominent Lyrics Right
                      Expanded(
                        child: Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: m.overscanX,
                            vertical: compact ? 6 : 12,
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                flex: compact ? 4 : 5,
                                child: _showVisualizer
                                    ? ClipRRect(
                                        borderRadius: BorderRadius.circular(isEditorial ? 6 : 18),
                                        child: const VisualizerWidget(
                                          showSpectrum: true,
                                          showParticles: false,
                                          showBackgroundGlow: false,
                                        ),
                                      )
                                    : (_showVinylTurntable && !showVideoBg
                                        ? Center(
                                            child: ArgonVinylDisc(
                                              coverUrl: track.coverUrl,
                                              isPlaying: widget.controller.isPlaying,
                                              size: compact ? 220 : 320,
                                              accentColor: t.accent,
                                              showTonearm: true,
                                            ),
                                          )
                                        : const SizedBox.shrink()),
                              ),
                              SizedBox(width: compact ? 16 : 28),
                              Expanded(
                                flex: compact ? 6 : 5,
                                child: _buildRightPane(
                                  t,
                                  m,
                                  track,
                                  sp,
                                  editorial: isEditorial,
                                  compact: compact,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),

                      // Bottom Playbar (Cover + Title + Full-Width Seek Bar + Single-Row Controls)
                      _buildBottomPlaybar(
                        t,
                        m,
                        track,
                        sp,
                        dur,
                        isEditorial: isEditorial,
                        compact: compact,
                        showVideoBg: showVideoBg,
                      ),
                    ],
                  ),
                ),
              ),
            ),

            // Minimized Bottom Indicator Bar when Idle
            Positioned(
              left: m.overscanX,
              right: m.overscanX,
              bottom: compact ? 12 : 20,
              child: IgnorePointer(
                child: AnimatedOpacity(
                  opacity: _isPlaybarMinimized ? 0.92 : 0.0,
                  duration: animDur,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          ArgonArtworkImage(
                            url: track.coverUrl,
                            width: 30,
                            height: 30,
                            targetResolution: 96,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              '${track.title}  ·  ${track.artistName}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.88),
                                fontSize: compact ? 13 : 15,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          Text(
                            showVideoBg ? 'MUSIC VIDEO · PRESS ANY KEY' : 'KINETIC MOTION · PRESS ANY KEY',
                            style: TextStyle(
                              color: t.accent.withValues(alpha: 0.85),
                              fontSize: compact ? 10 : 11,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 1.0,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      ValueListenableBuilder<int>(
                        valueListenable: widget.controller.positionNotifier,
                        builder: (_, posMs, _) {
                          final val = (posMs.clamp(0, dur) / dur).clamp(0.0, 1.0);
                          return ClipRRect(
                            borderRadius: BorderRadius.circular(2),
                            child: LinearProgressIndicator(
                              value: val,
                              minHeight: 3,
                              backgroundColor: Colors.white.withValues(alpha: 0.16),
                              valueColor: AlwaysStoppedAnimation(t.accent),
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBottomPlaybar(
    ArgonThemeData t,
    TvMetrics m,
    Track track,
    dynamic sp,
    int dur, {
    required bool isEditorial,
    required bool compact,
    required bool showVideoBg,
  }) {
    final artSize = compact ? 62.0 : 84.0;
    final isLiked = widget.controller.isTrackLikedSync(track.id);
    final qualityLabel = AudioQualityFormatter.formatQualityLabel(
      sp: sp,
      track: track,
      useBulletSeparator: true,
    );

    return Container(
      padding: EdgeInsets.fromLTRB(
        m.overscanX,
        compact ? 8 : 12,
        m.overscanX,
        compact ? 14 : 22,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (isEditorial)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(
                'NOW SPINNING · EDITORIAL STUDIO',
                style: TextStyle(
                  color: t.accent,
                  fontSize: compact ? 10.5 : 12,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 2.0,
                ),
              ),
            ),

          // 1. Track Metadata Row (Cover + Bold Title + Artist + Quality Pill)
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(isEditorial ? 4 : 12),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.45),
                      blurRadius: 18,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: ArgonArtworkImage(
                  url: track.coverUrl,
                  width: artSize,
                  height: artSize,
                  targetResolution: 220,
                  borderRadius: BorderRadius.circular(isEditorial ? 4 : 12),
                ),
              ),
              SizedBox(width: compact ? 14 : 18),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      track.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: isEditorial
                            ? ArgonTypography.displayFontFamily
                            : ArgonTypography.fontFamily,
                        color: t.textPrimary,
                        fontSize: compact ? 21 : 28,
                        fontWeight: FontWeight.w900,
                        letterSpacing: -0.5,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      isEditorial
                          ? [
                              track.artistName,
                              if (track.albumName.isNotEmpty) track.albumName,
                              qualityLabel,
                            ].join('  ·  ')
                          : track.artistName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: t.textSecondary,
                        fontSize: compact ? 13.5 : 16.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              LosslessBadge(
                track: track,
                signalPath: sp,
                compact: compact,
              ),
              const SizedBox(width: 8),
              _iconBtn(
                t,
                compact: compact,
                icon: isLiked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                semantic: isLiked ? 'Unlike song' : 'Like song',
                selected: isLiked,
                onPressed: () => widget.controller.toggleLikeTrack(track),
              ),
            ],
          ),
          SizedBox(height: compact ? 10 : 14),

          // 2. Full-Width Sleek Seek Bar + Isolated Timestamps
          RepaintBoundary(
            child: ValueListenableBuilder<int>(
              valueListenable: widget.controller.positionNotifier,
              builder: (_, rawPosMs, _) {
                final pos = rawPosMs.clamp(0, dur);
                final progress = (pos / dur).clamp(0.0, 1.0);
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(3),
                      child: LinearProgressIndicator(
                        value: progress,
                        minHeight: compact ? 4 : 5,
                        backgroundColor: Colors.white.withValues(alpha: 0.18),
                        valueColor: AlwaysStoppedAnimation(t.accent),
                      ),
                    ),
                    const SizedBox(height: 5),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          _fmtMs(pos),
                          style: TextStyle(
                            color: t.textSecondary,
                            fontSize: compact ? 11.5 : 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          '-${_fmtMs((dur - pos).clamp(0, dur))}',
                          style: TextStyle(
                            color: t.textSecondary,
                            fontSize: compact ? 11.5 : 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ],
                );
              },
            ),
          ),
          SizedBox(height: compact ? 8 : 10),

          // 3. Single-Line Clean Transport + Action Pills Row (Zero Wrapping/Overflow)
          Row(
            children: [
              TvFocusableTile(
                key: const Key('tv_np_play_pause'),
                accent: t.accent,
                backgroundColor: t.accent,
                borderRadius: BorderRadius.circular(28),
                enableParallax: false,
                semanticLabel: widget.controller.isPlaying ? 'Pause' : 'Play',
                onPressed: widget.controller.togglePlayPause,
                child: Padding(
                  padding: EdgeInsets.all(compact ? 10 : 12),
                  child: Icon(
                    widget.controller.isPlaying
                        ? Icons.pause_rounded
                        : Icons.play_arrow_rounded,
                    color: t.playButtonForeground,
                    size: compact ? 24 : 28,
                  ),
                ),
              ),
              SizedBox(width: compact ? 6 : 8),
              _iconBtn(
                t,
                compact: compact,
                icon: Icons.skip_previous_rounded,
                semantic: 'Previous track',
                onPressed: widget.controller.previous,
              ),
              SizedBox(width: compact ? 4 : 6),
              _iconBtn(
                t,
                compact: compact,
                icon: Icons.skip_next_rounded,
                semantic: 'Next track',
                onPressed: widget.controller.next,
              ),
              SizedBox(width: compact ? 4 : 6),
              _iconBtn(
                t,
                compact: compact,
                icon: Icons.shuffle_rounded,
                semantic: 'Shuffle',
                selected: widget.controller.isShuffle,
                onPressed: widget.controller.toggleShuffle,
              ),
              SizedBox(width: compact ? 4 : 6),
              _iconBtn(
                t,
                compact: compact,
                icon: widget.controller.repeatMode == RepeatMode.one
                    ? Icons.repeat_one_rounded
                    : Icons.repeat_rounded,
                semantic: 'Repeat mode',
                selected: widget.controller.repeatMode != RepeatMode.off,
                onPressed: widget.controller.toggleRepeat,
              ),
              SizedBox(width: compact ? 10 : 16),

              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      _pill(
                        t,
                        m,
                        compact: compact,
                        icon: Icons.album_rounded,
                        label: _showVinylTurntable ? 'Vinyl ON' : 'Vinyl',
                        selected: _showVinylTurntable && !_showVisualizer,
                        onPressed: () {
                          _wakePlaybar();
                          setState(() {
                            _showVinylTurntable = !_showVinylTurntable;
                            if (_showVinylTurntable) _showVisualizer = false;
                          });
                        },
                      ),
                      const SizedBox(width: 8),
                      _pill(
                        t,
                        m,
                        compact: compact,
                        icon: Icons.phonelink_rounded,
                        label: 'Phone Remote',
                        onPressed: () {
                          _wakePlaybar();
                          PhoneRemoteSheet.show(
                            context,
                            controller: widget.controller,
                          );
                        },
                      ),
                      const SizedBox(width: 8),
                      _pill(
                        t,
                        m,
                        compact: compact,
                        icon: Icons.lyrics_rounded,
                        label: 'Fullscreen Lyrics',
                        onPressed: () =>
                            FullscreenLyricsScreen.show(context, widget.controller),
                      ),
                      const SizedBox(width: 8),
                      _pill(
                        t,
                        m,
                        compact: compact,
                        icon: Icons.person_rounded,
                        label: 'About Artist',
                        onPressed: () => _openAboutArtist(track),
                      ),
                      const SizedBox(width: 8),
                      _pill(
                        t,
                        m,
                        compact: compact,
                        icon: Icons.ondemand_video_rounded,
                        label: 'Video',
                        selected: showVideoBg || widget.hasMusicVideo,
                        onPressed: () {
                          if (widget.hasMusicVideo) {
                            setState(() => _useVideoBackground = !_useVideoBackground);
                          } else {
                            widget.onOpenMusicVideo();
                          }
                        },
                      ),
                      if (widget.onOpenAmbient != null) ...[
                        const SizedBox(width: 8),
                        _pill(
                          t,
                          m,
                          compact: compact,
                          icon: Icons.auto_awesome_rounded,
                          label: 'Ambient',
                          onPressed: widget.onOpenAmbient!,
                        ),
                      ],
                      const SizedBox(width: 8),
                      _pill(
                        t,
                        m,
                        compact: compact,
                        icon: Icons.radio_rounded,
                        label: 'Smart Radio',
                        onPressed: () => widget.controller.startSmartRadio(track),
                      ),
                      const SizedBox(width: 8),
                      _pill(
                        t,
                        m,
                        compact: compact,
                        icon: Icons.bedtime_rounded,
                        label: 'Sleep Timer',
                        onPressed: () =>
                            showSleepTimerModal(context, widget.controller),
                      ),
                      const SizedBox(width: 8),
                      _pill(
                        t,
                        m,
                        compact: compact,
                        icon: Icons.more_horiz_rounded,
                        label: 'More',
                        onPressed: () => _showMoreOptionsSheet(t, m, track, sp),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  void _showMoreOptionsSheet(
    ArgonThemeData t,
    TvMetrics m,
    Track track,
    dynamic sp,
  ) {
    final settings = AppSettings();
    showTvContextMenu(
      context,
      theme: t,
      metrics: m,
      title: track.title,
      subtitle: 'Player, Video & Visual Options',
      actions: [
        TvContextAction(
          icon: Icons.ondemand_video_rounded,
          label: 'Open Dedicated Music Video Player',
          onSelected: widget.onOpenMusicVideo,
        ),
        TvContextAction(
          icon: Icons.equalizer_rounded,
          label: _showVisualizer ? 'Hide Live Visualizer' : 'Show Live Visualizer',
          onSelected: () => setState(() => _showVisualizer = !_showVisualizer),
        ),
        TvContextAction(
          icon: Icons.auto_awesome_rounded,
          label: 'Cycle Kinetic Style (${tvKineticStyleLabel(settings.tvKineticStyle)})',
          onSelected: () {
            settings.cycleTvKineticStyle();
            if (mounted) setState(() {});
          },
        ),
        TvContextAction(
          icon: Icons.all_inclusive_rounded,
          label: settings.autoplay ? 'Autoplay: On (Tap to Turn Off)' : 'Autoplay: Off (Tap to Turn On)',
          onSelected: () {
            settings.setAutoplay(!settings.autoplay);
            if (mounted) setState(() {});
          },
        ),
        TvContextAction(
          icon: Icons.graphic_eq_rounded,
          label: 'Equalizer & Audio Lab',
          onSelected: () => ArgonAudioLabSheet.show(context),
        ),
        TvContextAction(
          icon: Icons.bookmark_add_rounded,
          label: 'Bookmark Current Position',
          onSelected: () => _addBookmark(track),
        ),
      ],
    );
  }

  Widget _buildRightPane(
    ArgonThemeData t,
    TvMetrics m,
    Track track,
    dynamic sp, {
    required bool editorial,
    required bool compact,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: editorial
            ? t.surfaceCard.withValues(alpha: 0.72)
            : Colors.black.withValues(alpha: 0.28),
        borderRadius: BorderRadius.circular(editorial ? 8 : 20),
        border: Border.all(
          color: editorial
              ? t.borderLight
              : Colors.white.withValues(alpha: 0.12),
        ),
      ),
      padding: EdgeInsets.all(compact ? 14 : 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _paneTab(
                t,
                m,
                id: 'lyrics',
                label: editorial ? 'Pull-Quote Lyrics' : 'Lyrics',
                compact: compact,
              ),
              const SizedBox(width: 8),
              _paneTab(
                t,
                m,
                id: 'queue',
                label: 'Queue (${widget.controller.queue.length})',
                compact: compact,
              ),
              const SizedBox(width: 8),
              _paneTab(t, m, id: 'stats', label: 'Stats', compact: compact),
            ],
          ),
          SizedBox(height: compact ? 10 : 14),
          Expanded(
            child: switch (_rightPane) {
              'queue' => _buildQueueList(t, m),
              'stats' => _buildAudioStatsPane(t, m, track, sp),
              _ => editorial
                  ? _buildEditorialPullQuoteLyrics(t, m)
                  : SyncedLyricsView(controller: widget.controller),
            },
          ),
        ],
      ),
    );
  }

  Widget _buildEditorialPullQuoteLyrics(ArgonThemeData t, TvMetrics m) {
    final lyrics = widget.controller.lyricsData;
    if (lyrics == null || lyrics.lines.isEmpty) {
      return SyncedLyricsView(controller: widget.controller);
    }
    final activeIdx = widget.controller.activeLyricLineIndex.clamp(0, lyrics.lines.length - 1);
    final prevLine = activeIdx > 0 ? lyrics.lines[activeIdx - 1].text : '';
    final curLine = lyrics.lines[activeIdx].text;
    final nextLine = activeIdx + 1 < lyrics.lines.length ? lyrics.lines[activeIdx + 1].text : '';

    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '“',
              style: TextStyle(
                fontFamily: ArgonTypography.displayFontFamily,
                color: t.accent,
                fontSize: m.heroTitleSize * 1.3,
                height: 0.7,
              ),
            ),
            if (prevLine.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(
                  prevLine,
                  style: TextStyle(
                    fontFamily: ArgonTypography.displayFontFamily,
                    color: t.textMuted,
                    fontSize: m.bodyFontSize * 0.88,
                    height: 1.35,
                  ),
                ),
              ),
            AnimatedSwitcher(
              duration: AppSettings().reduceMotion
                  ? Duration.zero
                  : const Duration(milliseconds: 220),
              child: Text(
                curLine,
                key: ValueKey('ed_lyric_$activeIdx'),
                style: TextStyle(
                  fontFamily: ArgonTypography.displayFontFamily,
                  fontStyle: FontStyle.italic,
                  color: t.textPrimary,
                  fontSize: m.shelfTitleSize * 1.1,
                  fontWeight: FontWeight.w800,
                  height: 1.25,
                ),
              ),
            ),
            if (nextLine.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 14),
                child: Text(
                  nextLine,
                  style: TextStyle(
                    fontFamily: ArgonTypography.displayFontFamily,
                    color: t.textSecondary.withValues(alpha: 0.7),
                    fontSize: m.bodyFontSize * 0.9,
                    height: 1.35,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildQueueList(ArgonThemeData t, TvMetrics m) {
    final queue = widget.controller.queue;
    if (queue.isEmpty) {
      return Center(
        child: Text(
          'Queue is empty',
          style: TextStyle(color: t.textSecondary, fontSize: m.bodyFontSize * 0.85),
        ),
      );
    }
    return ListView.separated(
      itemCount: queue.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (_, idx) {
        final qTrack = queue[idx];
        final isCur = idx == widget.controller.queueIndex;
        return TvFocusableTile(
          accent: t.accent,
          selected: isCur,
          backgroundColor: isCur ? t.accent.withValues(alpha: 0.18) : t.surfaceElevated,
          borderRadius: BorderRadius.circular(12),
          enableParallax: false,
          semanticLabel: 'Queue item ${idx + 1}: ${qTrack.title} by ${qTrack.artistName}',
          onPressed: () => widget.controller.jumpToQueueIndex(idx),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              children: [
                ArgonArtworkImage(
                  url: qTrack.coverUrl,
                  width: 44,
                  height: 44,
                  targetResolution: 120,
                  borderRadius: BorderRadius.circular(8),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        qTrack.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: isCur ? t.accent : t.textPrimary,
                          fontWeight: FontWeight.w700,
                          fontSize: m.titleFontSize * 0.85,
                        ),
                      ),
                      Text(
                        qTrack.artistName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: t.textSecondary,
                          fontSize: m.captionFontSize * 0.88,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildAudioStatsPane(
    ArgonThemeData t,
    TvMetrics m,
    Track track,
    dynamic sp,
  ) {
    final rows = <(String, String)>[
      ('Output Device', sp?.outputDevice?.toString() ?? 'HDMI / System Default'),
      ('Output Format', sp != null ? '${sp.outputSampleRate} Hz · ${sp.outputBitDepth}-bit' : '48000 Hz'),
      ('Source Codec', sp != null ? '${sp.sourceCodec} (${sp.sourceContainer})' : (track.codec ?? 'Opus')),
      ('Source Rate', sp != null ? '${sp.sourceSampleRate} Hz · ${sp.sourceBitDepth}-bit · ${sp.sourceChannels} ch' : '48000 Hz · 2 ch'),
      ('Bitrate', sp != null && sp.sourceBitrateKbps > 0 ? '${sp.sourceBitrateKbps} kbps' : 'VBR'),
      ('Lossless', (sp?.isLossless == true || track.isLossless) ? 'Yes (Lossless)' : 'Standard Stream'),
      ('Path Status', sp?.statusNote?.toString() ?? '32-bit float Rust DSP pipeline'),
    ];
    return ListView.separated(
      itemCount: rows.length,
      separatorBuilder: (_, _) => Divider(color: t.dividerColor, height: 14),
      itemBuilder: (_, idx) {
        final (k, v) = rows[idx];
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 155,
              child: Text(
                k,
                style: TextStyle(
                  color: t.textMuted,
                  fontSize: m.captionFontSize,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            Expanded(
              child: Text(
                v,
                style: TextStyle(
                  color: t.textPrimary,
                  fontSize: m.captionFontSize,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _paneTab(
    ArgonThemeData t,
    TvMetrics m, {
    required String id,
    required String label,
    bool compact = false,
  }) {
    final active = _rightPane == id;
    return TvFocusableTile(
      accent: t.accent,
      selected: active,
      backgroundColor: active
          ? t.accent.withValues(alpha: 0.22)
          : Colors.white.withValues(alpha: 0.08),
      borderRadius: BorderRadius.circular(14),
      enableParallax: false,
      semanticLabel: label,
      onPressed: () => setState(() => _rightPane = id),
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 12 : 16,
          vertical: compact ? 7 : 9,
        ),
        child: Text(
          label,
          style: TextStyle(
            color: active ? t.accent : t.textPrimary,
            fontWeight: FontWeight.w800,
            fontSize: compact ? 12.5 : m.captionFontSize,
          ),
        ),
      ),
    );
  }

  Widget _iconBtn(
    ArgonThemeData t, {
    required IconData icon,
    required String semantic,
    required VoidCallback onPressed,
    bool selected = false,
    bool compact = false,
  }) {
    return TvFocusableTile(
      accent: t.accent,
      selected: selected,
      backgroundColor: selected
          ? t.accent.withValues(alpha: 0.22)
          : Colors.white.withValues(alpha: 0.10),
      borderRadius: BorderRadius.circular(24),
      enableParallax: false,
      semanticLabel: semantic,
      onPressed: onPressed,
      child: Padding(
        padding: EdgeInsets.all(compact ? 9 : 11),
        child: Icon(
          icon,
          color: selected ? t.accent : t.textPrimary,
          size: compact ? 20 : 22,
        ),
      ),
    );
  }

  Widget _pill(
    ArgonThemeData t,
    TvMetrics m, {
    required IconData icon,
    required String label,
    required VoidCallback onPressed,
    bool selected = false,
    bool compact = false,
  }) {
    return TvFocusableTile(
      accent: t.accent,
      selected: selected,
      backgroundColor: selected
          ? t.accent.withValues(alpha: 0.22)
          : Colors.white.withValues(alpha: 0.10),
      borderRadius: BorderRadius.circular(18),
      enableParallax: false,
      semanticLabel: label,
      onPressed: onPressed,
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 11 : 14,
          vertical: compact ? 7 : 9,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: compact ? 15 : 17, color: selected ? t.accent : t.textSecondary),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                color: selected ? t.accent : t.textPrimary,
                fontWeight: FontWeight.w700,
                fontSize: compact ? 12 : m.captionFontSize * 0.9,
              ),
            ),
          ],
        ),
      ),
    );
  }

  static String _fmtMs(int ms) {
    final s = math.max(0, ms ~/ 1000);
    final mins = s ~/ 60;
    final secs = (s % 60).toString().padLeft(2, '0');
    return '$mins:$secs';
  }
}
