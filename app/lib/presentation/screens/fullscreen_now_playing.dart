import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart' hide RepeatMode;
import 'package:flutter/services.dart';
import '../../core/platform/windows_integration_service.dart';
import '../../core/services/system_integration_service.dart';
import '../../core/settings/app_settings.dart';
import '../../core/theme/argon_motion.dart';
import '../../core/theme/argon_theme.dart';
import '../../core/theme/argon_typography.dart';
import '../../core/theme/theme_effects_layer.dart';
import '../../core/widgets/argon_artwork.dart';
import '../../core/widgets/argon_motion_widgets.dart';
import '../../core/widgets/argon_shell_backdrop.dart';
import '../../core/widgets/glass_container.dart';
import '../../domain/downloads/download_manager.dart';
import '../../domain/models/lyrics_models.dart';
import '../../domain/models/music_models.dart';
import '../controllers/player_controller.dart';
import '../widgets/audio_engine/spatial_audio_sheet.dart';
import '../widgets/common/offline_badge.dart';
import '../widgets/library/add_to_playlist_dialog.dart';
import '../widgets/lyrics/synced_lyrics_view.dart';
import '../widgets/player/audio_device_picker_sheet.dart';
import '../widgets/player/clickable_artist_text.dart';
import '../widgets/player/track_share_dialog.dart';
import '../widgets/sleep/sleep_timer_modal.dart';
import '../widgets/visualizer/visualizer_widget.dart';
import '../widgets/visualizer/album_artwork_visualizer.dart';
import 'visualizer/visualizer_screen.dart';
import '../../domain/audio_engine/best_part_service.dart';
import '../../domain/audio_engine/spatial_audio_service.dart';
import '../../domain/audio_engine/audio_bookmark_service.dart';
import '../../domain/video/video_stream_resolver.dart';
import '../../domain/visualizer/visualizer_service.dart';
import '../screens/car_mode_screen.dart';
import '../screens/constellation_ambient_screen.dart';
import '../screens/fullscreen_lyrics_screen.dart';
import '../widgets/social/lyric_story_card_dialog.dart';
import '../widgets/social/story_studio_sheet.dart';
import '../widgets/sonic_match/sonic_match_sheet.dart';
import '../widgets/player/cinematic_mode_stage.dart';
import '../widgets/player/editorial_studio_player.dart';
import '../widgets/player/holodeck_artwork.dart';
import '../widgets/player/landscape_now_playing_layouts.dart';
import '../widgets/player/cast_controller_sheet.dart';
import '../widgets/player/argon_now_playing_styles.dart';
import '../widgets/player/music_video_player_widget.dart';
import '../widgets/player/pixel_shift_artwork.dart';
import '../widgets/audio_engine/animated_artwork_widget.dart';
import '../widgets/universe/musical_universe_widget.dart';
import '../widgets/audio_engine/audio_bookmarks_sheet.dart';
import '../widgets/player/song_info_dialog.dart';
import '../widgets/settings/equalizer_sheet.dart';

/// Fullscreen Now Playing screen with ultra-sharp high-res artwork,
/// single-pass pre-blurred ambient lighting (zero live full-screen BackdropFilter),
/// animated play/pause scale, hero transition, gesture navigation, word-synced lyrics,
/// queue sheet, output device picker, and liquid glass transport panel.
class FullscreenNowPlaying extends StatefulWidget {
  final PlayerController controller;
  final VoidCallback onClose;
  final bool enableAmbientAnimation;
  final void Function(dynamic item)? onOpenDetail;
  final bool startInMusicVideo;
  final bool startInVisualizer;

  const FullscreenNowPlaying({
    super.key,
    required this.controller,
    required this.onClose,
    this.enableAmbientAnimation = true,
    this.onOpenDetail,
    this.startInMusicVideo = false,
    this.startInVisualizer = false,
  });

  @override
  State<FullscreenNowPlaying> createState() => _FullscreenNowPlayingState();
}

class _FullscreenNowPlayingState extends State<FullscreenNowPlaying> with SingleTickerProviderStateMixin {
  final GlobalKey<MusicVideoPlayerWidgetState> _videoKey = GlobalKey<MusicVideoPlayerWidgetState>();
  final GlobalKey _rootVideoStackKey = GlobalKey();
  final GlobalKey _videoAnchorKey = GlobalKey();
  Rect? _inlineVideoRect;
  BorderRadius _inlineVideoRadius = BorderRadius.circular(24);
  bool _videoMeasureScheduled = false;
  bool _showLyrics = false;
  bool _showVisualizer = false;
  bool _showMusicVideo = false;
  bool _isVideoFullscreen = false;
  bool _isVideoLandscape = false;
  bool _showUniverse = false;
  bool _immersiveStyle = true;
  bool _hasMusicVideo = false;
  String? _probedTrackKey;
  String? _lastTrackId;
  double? _lastScaleTarget;
  late final AnimationController _scaleController;

  ArgonThemeData get theme => ArgonTheme.of(context);

  bool get _isMediaPlayingNow => widget.controller.isPlaying;

  void _togglePlayPauseOrVideo() {
    widget.controller.togglePlayPause();
  }

  void _seekAudioOrVideo(int targetMs) {
    widget.controller.seek(targetMs);
  }

  void _applyOrientationAndWindowChrome() {
    if (Platform.environment.containsKey('FLUTTER_TEST')) return;
    if (Platform.isAndroid) {
      final immersive = _isVideoFullscreen || _isVideoLandscape;
      if (immersive) {
        SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
      } else {
        SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      }
      unawaited(SystemIntegrationService.instance.setVideoImmersiveLandscape(
        landscape: _isVideoLandscape,
        immersive: immersive,
      ));
    } else if (Platform.isIOS) {
      if (_isVideoFullscreen || _isVideoLandscape) {
        SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
        if (_isVideoLandscape) {
          SystemChrome.setPreferredOrientations([
            DeviceOrientation.landscapeLeft,
            DeviceOrientation.landscapeRight,
          ]);
        } else {
          SystemChrome.setPreferredOrientations([
            DeviceOrientation.landscapeLeft,
            DeviceOrientation.landscapeRight,
            DeviceOrientation.portraitUp,
          ]);
        }
      } else {
        SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
        SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
      }
    } else if (Platform.isWindows) {
      unawaited(WindowsIntegrationService.instance.setFullscreen(_isVideoFullscreen));
    }
  }

  void _setVideoFullscreen(bool fullscreen) {
    if (_isVideoFullscreen == fullscreen) return;
    _isVideoFullscreen = fullscreen;
    if (Platform.isAndroid || Platform.isIOS) {
      // Auto-rotate into immersive landscape when entering fullscreen video on phones; restore portrait on exit
      _isVideoLandscape = fullscreen;
    }
    _applyOrientationAndWindowChrome();
  }

  void _toggleVideoFullscreen() {
    setState(() {
      _setVideoFullscreen(!_isVideoFullscreen);
    });
  }

  void _toggleVideoLandscape() {
    setState(() {
      _isVideoLandscape = !_isVideoLandscape;
      if (_isVideoLandscape && !_isVideoFullscreen) {
        _isVideoFullscreen = true;
      }
      _applyOrientationAndWindowChrome();
    });
  }

  void _exitMusicVideoMode() {
    if (!_showMusicVideo) return;
    _showMusicVideo = false;
    _isVideoLandscape = false;
    _setVideoFullscreen(false);
    _applyOrientationAndWindowChrome();
  }

  Future<void> _probeVideoAvailability(Track? track) async {
    if (track == null) {
      if (_hasMusicVideo || _probedTrackKey != null) {
        setState(() {
          _hasMusicVideo = false;
          _probedTrackKey = null;
          _showMusicVideo = false;
          _setVideoFullscreen(false);
        });
      }
      return;
    }
    final key = '${track.id}_${track.title}_${track.artistName}';
    if (_probedTrackKey == key) return;
    _probedTrackKey = key;

    if (track.musicVideoType == 'MUSIC_VIDEO_TYPE_OMV' ||
        track.musicVideoType == 'MUSIC_VIDEO_TYPE_UGC') {
      if (mounted) setState(() => _hasMusicVideo = true);
      return;
    }

    final resolved = await VideoStreamResolver().probeVideoAvailability(
      videoId: track.id,
      title: track.title,
      artist: track.artistName,
      trackDurationMs: track.durationMs,
      musicVideoType: track.musicVideoType,
    );
    if (!mounted || _probedTrackKey != key) return;
    setState(() {
      _hasMusicVideo = resolved != null;
      if (!_hasMusicVideo && _showMusicVideo) {
        _exitMusicVideoMode();
      }
    });
  }

  void _closeFullscreen() {
    if (_showMusicVideo) {
      _exitMusicVideoMode();
    }
    widget.onClose();
  }

  void _onOpenMusicVideoRequested() {
    if (!mounted) return;
    setState(() {
      _showMusicVideo = true;
      _showLyrics = false;
      _showVisualizer = false;
      _showUniverse = false;
    });
  }

  void _openLyricsOrFullscreen() {
    if (AppSettings().openLyricsInFullscreenByDefault) {
      FullscreenLyricsScreen.show(context, widget.controller);
      return;
    }
    setState(() {
      _showLyrics = !_showLyrics;
      if (_showLyrics) {
        _exitMusicVideoMode();
        _showVisualizer = false;
        _showUniverse = false;
        _showMusicVideo = false;
      }
    });
  }

  void _onToggleLyricsRequested() {
    if (!mounted) return;
    _openLyricsOrFullscreen();
  }

  @override
  void initState() {
    super.initState();
    _lastTrackId = widget.controller.currentTrack?.id;
    _showMusicVideo = widget.startInMusicVideo;
    _showVisualizer = !_showMusicVideo && widget.startInVisualizer;
    _scaleController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 320),
      value: widget.controller.isPlaying ? 1.0 : 0.94,
    );
    widget.controller.addListener(_handlePlayerChange);
    widget.controller.openMusicVideoNotifier.addListener(_onOpenMusicVideoRequested);
    widget.controller.toggleLyricsPanelRequestNotifier.addListener(_onToggleLyricsRequested);
    ArtworkColorExtractor.colorVersionNotifier.addListener(_onArtworkColorUpdated);
    unawaited(ArtworkColorExtractor.extract(widget.controller.currentTrack?.coverUrl));
    unawaited(_probeVideoAvailability(widget.controller.currentTrack));
  }

  void _onArtworkColorUpdated() {
    if (mounted) setState(() {});
  }

  void _handlePlayerChange() {
    if (!mounted) return;
    final track = widget.controller.currentTrack;
    final curId = track?.id;
    if (curId != _lastTrackId) {
      _lastTrackId = curId;
      unawaited(ArtworkColorExtractor.extract(track?.coverUrl));
      unawaited(_probeVideoAvailability(track));
    }
    final target = _isMediaPlayingNow ? 1.0 : 0.955;
    if (_lastScaleTarget != target) {
      _lastScaleTarget = target;
      if (AppSettings().reduceMotion) {
        _scaleController.value = target;
      } else {
        _scaleController.animateTo(
          target,
          duration: ArgonMotion.scaled(const Duration(milliseconds: 340)),
          curve: ArgonMotion.outExpo,
        );
      }
    }
    setState(() {});
  }

  @override
  void dispose() {
    if (_isVideoFullscreen || _isVideoLandscape) {
      _isVideoLandscape = false;
      _setVideoFullscreen(false);
      _applyOrientationAndWindowChrome();
    }
    ArtworkColorExtractor.colorVersionNotifier.removeListener(_onArtworkColorUpdated);
    widget.controller.removeListener(_handlePlayerChange);
    widget.controller.openMusicVideoNotifier.removeListener(_onOpenMusicVideoRequested);
    widget.controller.toggleLyricsPanelRequestNotifier.removeListener(_onToggleLyricsRequested);
    _scaleController.dispose();
    super.dispose();
  }

  String _formatTime(int ms) {
    if (ms <= 0) return "0:00";
    final totalSec = ms ~/ 1000;
    final min = totalSec ~/ 60;
    final sec = totalSec % 60;
    return "$min:${sec.toString().padLeft(2, '0')}";
  }

  Color _resolveAmbientColor(Track? track) {
    if (track == null) return const Color(0xFF1F232C);
    final extracted = ArtworkColorExtractor.peekCached(track.coverUrl);
    if (extracted != null) return extracted;
    // Restrained neutral charcoal-slate fallback until real cover pigment decodes
    return const Color(0xFF232630);
  }

  void _showQueueSheet(BuildContext context) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) {
        final queue = widget.controller.queue;
        final currentTrack = widget.controller.currentTrack;

        final theme = ArgonTheme.of(context);

        return DraggableScrollableSheet(
          initialChildSize: 0.65,
          minChildSize: 0.35,
          maxChildSize: 0.92,
          builder: (context, scrollController) {
            return GlassContainer(
              useBackdropFilter: false,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
              child: Column(
                children: [
                  // Handle
                  Container(
                    width: 44,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 16),
                    decoration: BoxDecoration(
                      color: theme.isLight ? Colors.black26 : Colors.white.withValues(alpha: 0.25),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),

                  // Header Row
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              "UP NEXT",
                              style: TextStyle(
                                letterSpacing: 1.5,
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                color: theme.textMuted,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              "Playback Queue (${queue.length} tracks)",
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                                color: theme.textPrimary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      // Autoplay toggle switch
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            "Autoplay",
                            style: TextStyle(
                              fontSize: 12,
                              color: theme.textSecondary,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Switch(
                            value: AppSettings().autoplay,
                            activeColor: theme.accent,
                            onChanged: (val) {
                              AppSettings().setAutoplay(val);
                              (ctx as Element).markNeedsBuild();
                            },
                          ),
                        ],
                      ),
                      if (queue.isNotEmpty)
                        TextButton.icon(
                          onPressed: () {
                            widget.controller.clearQueue();
                            Navigator.pop(ctx);
                          },
                          icon: Icon(Icons.clear_all_rounded, size: 18, color: theme.textSecondary),
                          label: Text(
                            "Clear",
                            style: TextStyle(color: theme.textSecondary, fontSize: 13),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Divider(color: theme.dividerColor, height: 1),

                  // Queue List
                  Expanded(
                    child: queue.isEmpty
                        ? Center(
                            child: Text(
                              "Queue is empty",
                              style: TextStyle(color: theme.textMuted, fontSize: 14),
                            ),
                          )
                        : ReorderableListView.builder(
                            scrollController: scrollController,
                            itemCount: queue.length,
                            buildDefaultDragHandles: false,
                            proxyDecorator: (child, index, animation) =>
                                buildFluidQueueProxyDecorator(child, index, animation, theme),
                            onReorder: (oldIdx, newIdx) {
                              widget.controller.reorderQueue(oldIdx, newIdx);
                              (ctx as Element).markNeedsBuild();
                            },
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            itemBuilder: (context, idx) {
                              final t = queue[idx];
                              final isNowPlaying = currentTrack?.id == t.id;

                              String getSectionTitle(int i) {
                                if (i == widget.controller.queueIndex) return "Now playing";
                                if (i < widget.controller.queueIndex) return "History";
                                final track = widget.controller.queue[i];
                                if (widget.controller.isUserQueued(track.id)) return "Next in queue";
                                if (widget.controller.isAutoplay(track.id)) return "Autoplay";
                                if (widget.controller.playbackContext.title.isNotEmpty &&
                                    !PlaybackContext.isSeparator(widget.controller.playbackContext.title)) {
                                  return "Next from ${widget.controller.playbackContext.title}";
                                }
                                return "Next in queue";
                              }

                              final currentSection = getSectionTitle(idx);
                              final showSectionHeader = idx == 0 || currentSection != getSectionTitle(idx - 1);
                              final isAutoplay = currentSection == "Autoplay";

                              return Column(
                                key: ValueKey("fs_queue_col_${t.id}_$idx"),
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  if (showSectionHeader)
                                    Padding(
                                      padding: const EdgeInsets.fromLTRB(8, 12, 8, 6),
                                      child: Row(
                                        children: [
                                          Text(
                                            currentSection.toUpperCase(),
                                            style: TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.bold,
                                              letterSpacing: 0.8,
                                              color: isAutoplay ? theme.accent : theme.textSecondary,
                                            ),
                                          ),
                                          if (isAutoplay) ...[
                                            const SizedBox(width: 6),
                                            Container(
                                              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                                              decoration: BoxDecoration(
                                                color: theme.accent.withValues(alpha: 0.15),
                                                borderRadius: BorderRadius.circular(4),
                                              ),
                                              child: Text("Radio", style: TextStyle(fontSize: 9, color: theme.accent, fontWeight: FontWeight.bold)),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                  InkWell(
                                    onTap: () {
                                      widget.controller.playQueue(queue, startIndex: idx);
                                      Navigator.pop(ctx);
                                    },
                                    borderRadius: BorderRadius.circular(12),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                      margin: const EdgeInsets.symmetric(vertical: 2),
                                      decoration: BoxDecoration(
                                        color: isNowPlaying
                                            ? (theme.isLight ? const Color(0x1FC9A24B) : Colors.white.withValues(alpha: 0.08))
                                            : Colors.transparent,
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                      child: Row(
                                        children: [
                                          SizedBox(
                                            width: 28,
                                            child: isNowPlaying
                                                ? EqualizerBars(
                                                    isPlaying: widget.controller.isPlaying,
                                                    color: theme.accent,
                                                  )
                                                : Text(
                                                    "${idx + 1}",
                                                    style: TextStyle(color: theme.textMuted, fontSize: 12),
                                                  ),
                                          ),
                                          const SizedBox(width: 8),
                                          ArgonArtworkImage(
                                            url: t.coverUrl,
                                            width: 38,
                                            height: 38,
                                            borderRadius: BorderRadius.circular(8),
                                            showGlassBorder: false,
                                          ),
                                          const SizedBox(width: 12),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              children: [
                                                Row(
                                                  children: [
                                                    Flexible(
                                                      child: Text(
                                                        t.title,
                                                        maxLines: 1,
                                                        overflow: TextOverflow.ellipsis,
                                                        style: TextStyle(
                                                          fontSize: 13,
                                                          fontWeight: FontWeight.w600,
                                                          color: isNowPlaying ? theme.accent : theme.textPrimary,
                                                        ),
                                                      ),
                                                    ),
                                                    OfflineBadge(trackId: t.id),
                                                  ],
                                                ),
                                                const SizedBox(height: 2),
                                                ClickableArtistText(
                                                  rawArtistString: t.artistName,
                                                  style: TextStyle(
                                                    fontSize: 11,
                                                    color: theme.textSecondary,
                                                  ),
                                                  onArtistTap: (artist) {
                                                    widget.onClose();
                                                    widget.onOpenDetail?.call(Artist(id: '', name: artist, sourceProviderId: 'youtube'));
                                                  },
                                                ),
                                              ],
                                            ),
                                          ),
                                          Text(
                                            t.formattedDuration,
                                            style: TextStyle(fontSize: 11, color: theme.textMuted),
                                          ),
                                          const SizedBox(width: 8),
                                          IconButton(
                                            icon: Icon(Icons.remove_circle_outline_rounded, size: 16, color: theme.textMuted),
                                            onPressed: () {
                                              widget.controller.removeFromQueue(idx);
                                              (ctx as Element).markNeedsBuild();
                                            },
                                            tooltip: "Remove from queue",
                                            padding: EdgeInsets.zero,
                                            constraints: const BoxConstraints(),
                                          ),
                                          const SizedBox(width: 6),
                                          ReorderableDragStartListener(
                                            index: idx,
                                            child: Padding(
                                              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                                              child: Icon(Icons.drag_handle_rounded, size: 18, color: theme.textMuted.withValues(alpha: 0.6)),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                              );
                            },
                          ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  void _showOutputDevicePicker(BuildContext context) {
    AudioOutputDeviceSheet.show(context, controller: widget.controller);
  }

  bool _cinematicControlsVisible = false;
  Timer? _cinematicHideTimer;

  void _revealCinematicControls() {
    if (!mounted) return;
    setState(() => _cinematicControlsVisible = true);
    _cinematicHideTimer?.cancel();
    _cinematicHideTimer = Timer(const Duration(seconds: 4), () {
      if (mounted) setState(() => _cinematicControlsVisible = false);
    });
  }

  void _scheduleVideoSlotMeasurement() {
    if (_videoMeasureScheduled || !mounted) return;
    _videoMeasureScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _videoMeasureScheduled = false;
      if (!mounted || !_showMusicVideo || _isVideoFullscreen) return;
      final rootObj = _rootVideoStackKey.currentContext?.findRenderObject();
      final anchorObj = _videoAnchorKey.currentContext?.findRenderObject();
      if (rootObj is! RenderBox || anchorObj is! RenderBox) return;
      if (!rootObj.hasSize || !anchorObj.hasSize) return;
      final topLeft = anchorObj.localToGlobal(Offset.zero, ancestor: rootObj);
      final measured = topLeft & anchorObj.size;
      if (measured.width <= 1 || measured.height <= 1) return;
      final prev = _inlineVideoRect;
      if (prev == null ||
          (prev.left - measured.left).abs() > 0.5 ||
          (prev.top - measured.top).abs() > 0.5 ||
          (prev.width - measured.width).abs() > 0.5 ||
          (prev.height - measured.height).abs() > 0.5) {
        setState(() => _inlineVideoRect = measured);
      }
    });
  }

  Widget _buildVideoSlotAnchor(BorderRadius radius) {
    if (_inlineVideoRadius != radius) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _inlineVideoRadius != radius) {
          setState(() => _inlineVideoRadius = radius);
        }
      });
    }
    _scheduleVideoSlotMeasurement();
    return NotificationListener<SizeChangedLayoutNotification>(
      onNotification: (_) {
        _scheduleVideoSlotMeasurement();
        return false;
      },
      child: SizeChangedLayoutNotifier(
        child: SizedBox.expand(
          key: _videoAnchorKey,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final track = widget.controller.currentTrack;
    final isLive = widget.controller.isLiveOrUnknownDuration;
    final theme = ArgonTheme.of(context);
    final rawAmbientColor = _resolveAmbientColor(track);
    final ambientColor = theme.themeId == 'obsidian_bloom'
        ? (Color.lerp(rawAmbientColor, theme.albumGlowColor, 0.58) ?? theme.albumGlowColor)
        : rawAmbientColor;
    final settings = AppSettings();
    final argonStyle = ArgonNowPlayingStyle.fromId(settings.nowPlayingStyle);

    Widget stage;
    if (argonStyle == ArgonNowPlayingStyle.vinyl && track != null) {
      stage = ArgonVinylFullscreenStage(
        controller: widget.controller,
        track: track,
        ambientColor: ambientColor,
        isPlaying: _isMediaPlayingNow,
        onClose: _closeFullscreen,
        onOpenStylePicker: () => _openArgonStylePicker(context),
        onOpenMoreActions: () => _showMoreActionsSheet(context, track),
        isLiked: widget.controller.isTrackLikedSync(track.id),
        onToggleLike: () => widget.controller.toggleLikeTrack(track),
      );
    } else if (argonStyle == ArgonNowPlayingStyle.videoLyrics && track != null) {
      stage = ArgonVideoLyricsStage(
        controller: widget.controller,
        track: track,
        hasMusicVideo: _hasMusicVideo,
        onClose: _closeFullscreen,
        onOpenStylePicker: () => _openArgonStylePicker(context),
        onOpenMoreActions: () => _showMoreActionsSheet(context, track),
        ambientColor: ambientColor,
      );
    } else if (settings.editorialStudioMode) {
      stage = EditorialStudioNowPlaying(
        controller: widget.controller,
        track: track,
        isLive: isLive,
        showMusicVideo: _showMusicVideo,
        showLyrics: _showLyrics,
        hasMusicVideo: _hasMusicVideo,
        musicVideoBuilder: (_showMusicVideo && track != null)
            ? _buildVideoSlotAnchor(BorderRadius.zero)
            : null,
        onClose: _closeFullscreen,
        onToggleLyrics: _openLyricsOrFullscreen,
        onToggleVideo: () {
          setState(() {
            if (_showMusicVideo) {
              _exitMusicVideoMode();
            } else {
              _showMusicVideo = true;
              _showLyrics = false;
              _showVisualizer = false;
              _showUniverse = false;
            }
          });
        },
        onOpenMoreActions: () => _showMoreActionsSheet(context, track),
        onOpenSignalPath: () {},
        onOpenQueue: () => _showQueueSheet(context),
        onOpenStylePicker: () => _openArgonStylePicker(context),
        onOpenDetail: widget.onOpenDetail,
      );
    } else if (settings.cinematicFocusMode) {
      stage = _buildCinematicFocusNowPlaying(context, track, isLive, ambientColor, theme);
    } else if (settings.isMinimalistFocusPlayer) {
      stage = _buildMinimalistNowPlaying(context, track, isLive, ambientColor, theme);
    } else {
      stage = _buildStandardStagePlayer(
        context: context,
        track: track,
        isLive: isLive,
        ambientColor: ambientColor,
        theme: theme,
      );
    }

    final screenSize = MediaQuery.sizeOf(context);
    final fallbackRect = Rect.fromCenter(
      center: Offset(screenSize.width * 0.5, screenSize.height * 0.36),
      width: (screenSize.width - 48).clamp(240.0, 560.0),
      height: (screenSize.height * 0.34).clamp(180.0, 320.0),
    );
    final videoRect = _isVideoFullscreen
        ? (Offset.zero & screenSize)
        : (_inlineVideoRect ?? fallbackRect);

    return PopScope(
      canPop: !_isVideoFullscreen,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _isVideoFullscreen) {
          setState(() => _setVideoFullscreen(false));
        }
      },
      child: CallbackShortcuts(
        bindings: {
          if (_isVideoFullscreen)
            const SingleActivator(LogicalKeyboardKey.escape): () {
              setState(() => _setVideoFullscreen(false));
            },
        },
        child: NotificationListener<ScrollNotification>(
          onNotification: (_) {
            if (_showMusicVideo && !_isVideoFullscreen) {
              _scheduleVideoSlotMeasurement();
            }
            return false;
          },
          child: Stack(
            key: _rootVideoStackKey,
            children: [
              // Layer 0: Underlying stage stays mounted so toggling fullscreen never reparents VideoPlayer
              IgnorePointer(
                ignoring: _isVideoFullscreen,
                child: stage,
              ),

              // Layer 1: Fullscreen opaque black backdrop
              if (_showMusicVideo && _isVideoFullscreen && track != null)
                const Positioned.fill(
                  child: ColoredBox(color: Colors.black),
                ),

              // Layer 2: Single persistent MusicVideoPlayerWidget across inline & fullscreen swaps
              if (_showMusicVideo &&
                  argonStyle != ArgonNowPlayingStyle.videoLyrics &&
                  argonStyle != ArgonNowPlayingStyle.vinyl &&
                  track != null)
                Positioned.fromRect(
                  rect: videoRect,
                  child: MusicVideoPlayerWidget(
                    key: _videoKey,
                    videoId: track.id,
                    title: track.title,
                    artist: track.artistName,
                    trackDurationMs: track.durationMs,
                    controller: widget.controller,
                    borderRadius: _isVideoFullscreen ? BorderRadius.zero : _inlineVideoRadius,
                    isFullscreen: _isVideoFullscreen,
                    isLandscapeLocked: _isVideoLandscape,
                    onToggleFullscreen: _toggleVideoFullscreen,
                    onToggleLandscape: (Platform.isAndroid || Platform.isIOS) ? _toggleVideoLandscape : null,
                    onBackToSong: () => setState(() => _exitMusicVideoMode()),
                    onVideoPlayingChanged: (_) {
                      if (mounted) setState(() {});
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  void _openArgonStylePicker(BuildContext context) {
    showArgonStylePicker(
      context,
      currentStyleId: AppSettings().nowPlayingStyle,
      onSelect: (styleId) {
        AppSettings().setNowPlayingStyle(styleId);
        if (mounted) {
          setState(() {
            if (styleId == ArgonNowPlayingStyle.lyricsFocus.id) {
              _showLyrics = true;
              _exitMusicVideoMode();
              _showVisualizer = false;
            } else if (styleId == ArgonNowPlayingStyle.videoLyrics.id ||
                styleId == ArgonNowPlayingStyle.vinyl.id) {
              _showLyrics = false;
              _exitMusicVideoMode();
              _showVisualizer = false;
            } else if (styleId == ArgonNowPlayingStyle.standard.id) {
              _showLyrics = false;
            }
          });
        }
      },
    );
  }

  Widget _buildStandardStagePlayer({
    required BuildContext context,
    required Track? track,
    required bool isLive,
    required Color ambientColor,
    required ArgonThemeData theme,
  }) {

    return Scaffold(
      backgroundColor: theme.background,
      body: ArgonSpringDismissWrapper(
        enabled: !_showUniverse,
        onDismiss: _closeFullscreen,
        onSwipeUp: _showUniverse ? null : () => FullscreenLyricsScreen.show(context, widget.controller),
        onSwipeLeft: _showUniverse ? null : widget.controller.next,
        onSwipeRight: _showUniverse ? null : widget.controller.previous,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isFestive = theme.themeId == 'argon_festive';
            final isRoyalAurum = theme.themeId == 'royal_aurum';
            final showFullBleedCover = _immersiveStyle &&
                !isRoyalAurum &&
                !_showMusicVideo &&
                !_showVisualizer &&
                !_showUniverse &&
                !_showLyrics;
            final isPortrait = constraints.maxHeight > constraints.maxWidth;
            final isPhoneLandscape = !isPortrait && constraints.maxHeight < 520;
            if (isPhoneLandscape && !_showMusicVideo && !_showVisualizer && !_showUniverse) {
              return StudioLandscapeStage(
                controller: widget.controller,
                track: track,
                ambientColor: ambientColor,
                onClose: _closeFullscreen,
                onOpenQueue: () => _showQueueSheet(context),
              );
            }
            final artHeight = isPortrait
                ? (constraints.maxHeight * 0.72).clamp(240.0, constraints.maxHeight * 0.78)
                : (constraints.maxHeight * 0.85);

            return Stack(
              children: [
                // 1. Fullscreen Ambient Cover Art Backdrop (zero ImageFiltered / Opacity saveLayer GPU bloat)
                if (track?.coverUrl != null && track!.coverUrl!.isNotEmpty)
                  Positioned.fill(
                    child: RepaintBoundary(
                      child: ClipRect(
                        child: Transform.scale(
                          scale: 1.25,
                          child: Image.network(
                            ArtworkUtils.getHighResUrl(track.coverUrl, targetSize: 120),
                            width: double.infinity,
                            height: double.infinity,
                            fit: BoxFit.cover,
                            cacheWidth: 32,
                            filterQuality: FilterQuality.medium,
                            gaplessPlayback: true,
                            color: Colors.white.withValues(
                              alpha: theme.isLight
                                  ? 0.35
                                  : (isRoyalAurum && !AppSettings().royalDynamicAlbumGlow
                                      ? 0.25
                                      : 0.58),
                            ),
                            colorBlendMode: BlendMode.modulate,
                            errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                          ),
                        ),
                      ),
                    ),
                  ),
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: RadialGradient(
                        center: const Alignment(0.0, -0.25),
                        radius: 1.45,
                        colors: theme.isLight
                            ? [
                                ambientColor.withValues(alpha: 0.14),
                                theme.background.withValues(alpha: 0.72),
                                theme.background.withValues(alpha: 0.94),
                              ]
                            : isFestive
                                ? [
                                    const Color(0xFFE5394F).withValues(alpha: 0.20),
                                    theme.backgroundSecondary.withValues(alpha: 0.74),
                                    theme.background.withValues(alpha: 0.94),
                                  ]
                                : isRoyalAurum
                                    ? [
                                        const Color(0xFF9E1C3F).withValues(alpha: AppSettings().royalDynamicAlbumGlow ? 0.26 : 0.16),
                                        theme.backgroundSecondary.withValues(alpha: 0.78),
                                        theme.background.withValues(alpha: 0.95),
                                      ]
                                    : [
                                        ambientColor.withValues(alpha: 0.22),
                                        theme.background.withValues(alpha: 0.55),
                                        theme.background.withValues(alpha: 0.88),
                                      ],
                        stops: const [0.0, 0.60, 1.0],
                      ),
                    ),
                  ),
                ),

                // Subtle Aurora shader backdrop behind artwork/lyrics when Aurora is active
                if (theme.themeId == 'aurora_dark')
                  Positioned.fill(
                    child: Opacity(
                      opacity: 0.42,
                      child: AuroraShaderBackdrop(
                        reduceMotion: AppSettings().reduceMotion || AppSettings().batterySaverMode,
                        highPerformanceMode: AppSettings().highPerformanceMode,
                        isLight: false,
                      ),
                    ),
                  ),

                if (showFullBleedCover)
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    height: artHeight,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        AnimatedArtworkWidget(
                          track: track,
                          width: constraints.maxWidth,
                          height: artHeight,
                          borderRadius: BorderRadius.zero,
                          staticChild: ArgonArtworkImage(
                            url: track?.coverUrl,
                            width: constraints.maxWidth,
                            height: artHeight,
                            fit: BoxFit.cover,
                            targetResolution: 1200,
                            borderRadius: BorderRadius.zero,
                            showDepthShadow: false,
                            showGlassBorder: false,
                          ),
                        ),
                        DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                Colors.transparent,
                                Colors.transparent,
                                theme.background.withValues(alpha: 0.42),
                                theme.background.withValues(alpha: 0.88),
                                theme.background,
                              ],
                              stops: const [0.0, 0.34, 0.62, 0.84, 1.0],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                // Reactive Background Visualizer (when enabled in settings or visualizer mode active)
                if (AppSettings().visualizerEnabled || _showVisualizer)
                  const Positioned.fill(
                    child: Opacity(
                      opacity: 0.40,
                      child: VisualizerWidget(
                        showSpectrum: false,
                        showParticles: true,
                        showBackgroundGlow: true,
                      ),
                    ),
                  ),

            // Protective dark gradient scrim so top bar elements are ALWAYS clear and legible even with bright/white album art
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: 200,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.black.withValues(alpha: 0.72),
                      Colors.black.withValues(alpha: 0.35),
                      Colors.transparent,
                    ],
                    stops: const [0.0, 0.55, 1.0],
                  ),
                ),
              ),
            ),

            // Ambient Snowfall (Argon Festive / Christmas) or Gold Dust (Royal Aurum)
            // Drawn cleanly above cover/lyrics backdrop and below interactive controls.
            if (isFestive || isRoyalAurum)
              const Positioned.fill(
                child: ThemeAmbientParticleOverlay(
                  key: Key('fullscreen_ambient_particles'),
                ),
              ),

            // 2. Main Content Canvas
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                child: Column(
                  children: [
                    // Top Bar: Minimize / Close + Album Name + Quality Chip
                    Row(
                      children: [
                        PressableScale(
                          onPressed: _closeFullscreen,
                          scaleDown: 0.90,
                          child: Container(
                            padding: const EdgeInsets.all(9),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.24),
                              shape: BoxShape.circle,
                              border: Border.all(color: Colors.white.withValues(alpha: 0.12), width: 0.8),
                            ),
                            child: const Icon(Icons.keyboard_arrow_down_rounded, size: 24, color: Colors.white),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                widget.controller.playbackContext.typeLabel,
                                style: TextStyle(
                                  letterSpacing: 1.2,
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.white.withValues(alpha: 0.72),
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.center,
                              ),
                              const SizedBox(height: 1),
                              Text(
                                widget.controller.displayContextTitle,
                                style: const TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.white,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.center,
                              ),
                            ],
                          ),
                        ),
                        if (track != null &&
                            SpatialAudioService.instance.settings.isEnabled &&
                            SpatialAudioService.instance.settings.mode.isSignatureProfile) ...[
                          const SizedBox(width: 8),
                          InkWell(
                            borderRadius: BorderRadius.circular(6),
                            onTap: () => SpatialAudioSheet.show(context, controller: widget.controller),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.72),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(color: Colors.white30, width: 0.8),
                              ),
                              child: Text(
                                SpatialAudioService.instance.settings.mode.title.toUpperCase(),
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: 0.9,
                                ),
                              ),
                            ),
                          ),
                        ],
                        ListenableBuilder(
                          listenable: widget.controller.sleepTimer,
                          builder: (context, _) {
                            if (!widget.controller.sleepTimer.isActive) return const SizedBox.shrink();
                            final remainingSec = widget.controller.sleepTimer.remainingSeconds;
                            final mins = (remainingSec / 60).ceil();
                            return Padding(
                              padding: const EdgeInsets.only(left: 8),
                              child: PressableScale(
                                onPressed: () => showSleepTimerModal(context, widget.controller),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                                  decoration: BoxDecoration(
                                    color: Colors.black.withValues(alpha: 0.36),
                                    borderRadius: BorderRadius.circular(20),
                                    border: Border.all(color: Colors.white.withValues(alpha: 0.22), width: 0.8),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(Icons.bedtime_outlined, size: 12, color: Colors.white),
                                      const SizedBox(width: 4),
                                      Text(
                                        '${mins}m',
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                        const SizedBox(width: 8),
                        // Minimalist-style 3-dot menu button (replaces both redundant menus in Argon Glass & Fluid)
                        Tooltip(
                          message: 'More options, modes & audio tools',
                          child: PressableScale(
                            key: const Key('standard_more_actions_button'),
                            onPressed: () => _showMoreActionsSheet(context, track),
                            scaleDown: 0.90,
                            child: Container(
                              padding: const EdgeInsets.all(9),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.24),
                                shape: BoxShape.circle,
                                border: Border.all(color: Colors.white.withValues(alpha: 0.12), width: 0.8),
                              ),
                              child: const Icon(Icons.more_horiz_rounded, size: 22, color: Colors.white),
                            ),
                          ),
                        ),
                      ],
                    ),

                    const Spacer(flex: 1),

                    // Center Stage: Immersive Bleed Artwork, Fitted Visualizer, Video, or Synced Lyrics
                    Expanded(
                      flex: 9,
                      child: Center(
                        child: AnimatedSwitcher(
                          duration: AppSettings().reduceMotion
                              ? Duration.zero
                              : const Duration(milliseconds: 260),
                          switchInCurve: Curves.easeOutCubic,
                          switchOutCurve: Curves.easeInCubic,
                          transitionBuilder: (child, anim) => FadeTransition(
                            opacity: anim,
                            child: ScaleTransition(
                              scale: Tween<double>(begin: 0.96, end: 1.0).animate(
                                CurvedAnimation(
                                  parent: anim,
                                  curve: Curves.easeOutCubic,
                                ),
                              ),
                              child: child,
                            ),
                          ),
                          child: _showMusicVideo
                              ? (track != null
                                  ? _buildVideoSlotAnchor(BorderRadius.circular(24))
                                  : const Center(key: ValueKey('std_no_video'), child: Text("No track selected", style: TextStyle(color: Colors.white60))))
                              : (_showVisualizer
                                  ? Stack(
                                      key: const ValueKey('std_visualizer'),
                                      alignment: Alignment.center,
                                    children: [
                                      const Positioned.fill(
                                        child: VisualizerWidget(
                                          showSpectrum: true,
                                          showParticles: true,
                                          showBackgroundGlow: true,
                                        ),
                                      ),
                                      // Album artwork pulsing at the center with fitted visualizer perimeter
                                      ValueListenableBuilder(
                                        valueListenable: VisualizerService.instance.frameNotifier,
                                        builder: (context, frame, _) {
                                          return AlbumArtworkVisualizer(
                                            frame: frame,
                                            preset: VisualizerService.instance.currentPreset,
                                            size: 240,
                                            borderRadius: BorderRadius.circular(24),
                                            child: ArgonArtworkImage(
                                              url: track?.coverUrl,
                                              width: 240,
                                              height: 240,
                                              targetResolution: 600,
                                              borderRadius: BorderRadius.circular(24),
                                              showDepthShadow: false,
                                            ),
                                          );
                                        },
                                      ),
                                      // Visualizer controls & Fullscreen launcher
                                      Positioned(
                                        bottom: 8,
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            FilledButton.tonalIcon(
                                              onPressed: () {
                                                final presets = VisualizerService.instance.allPresets;
                                                final current = VisualizerService.instance.currentPreset;
                                                final curIdx = presets.indexWhere((p) => p.id == current.id);
                                                final nextIdx = (curIdx + 1) % (presets.isNotEmpty ? presets.length : 1);
                                                final nextPreset = presets[nextIdx];
                                                VisualizerService.instance.selectPreset(nextPreset.id);
                                                setState(() {});
                                                ScaffoldMessenger.of(context).showSnackBar(
                                                  SnackBar(
                                                    content: Text('Preset: ${nextPreset.name} (${nextPreset.style.name.toUpperCase()})'),
                                                    duration: const Duration(seconds: 1),
                                                  ),
                                                );
                                              },
                                              icon: const Icon(Icons.palette_outlined, size: 16),
                                              label: Text(VisualizerService.instance.currentPreset.name),
                                              style: FilledButton.styleFrom(
                                                backgroundColor: theme.navSelectedBackground,
                                                foregroundColor: theme.accent,
                                                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                                              ),
                                            ),
                                            const SizedBox(width: 8),
                                            FilledButton.tonalIcon(
                                              onPressed: () {
                                                Navigator.of(context).push(
                                                  MaterialPageRoute(
                                                    builder: (_) => const VisualizerScreen(),
                                                  ),
                                                );
                                              },
                                              icon: const Icon(Icons.open_in_full_rounded, size: 16),
                                              label: const Text('Fullscreen'),
                                              style: FilledButton.styleFrom(
                                                backgroundColor: theme.navSelectedBackground,
                                                foregroundColor: theme.accent,
                                                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  )
                                : (_showUniverse
                                    ? (track != null
                                        ? MusicalUniverseWidget(
                                            key: const ValueKey('std_universe'),
                                            track: track,
                                            controller: widget.controller,
                                          )
                                        : const Center(key: ValueKey('std_no_universe'), child: Text("No track selected", style: TextStyle(color: Colors.white60))))
                                    : (_showLyrics
                                        ? SyncedLyricsView(
                                            key: const ValueKey('std_lyrics'),
                                            controller: widget.controller,
                                            isCompact: false,
                                          )
                                    : (_immersiveStyle
                                        // Full-bleed edge-to-edge cover shows through from the outer Stack;
                                        // long-press/double-tap (mobile) or right-click/hover (PC) opens mode picker.
                                        ? CoverArtModeTrigger(
                                            key: const ValueKey('std_art_immersive'),
                                            onOpenStylePicker: () => _openArgonStylePicker(context),
                                            onOpenMoreActions: () => _showMoreActionsSheet(context, track),
                                            child: SizedBox.expand(
                                              child: Stack(
                                                alignment: Alignment.bottomCenter,
                                                children: [
                                                  if (track != null)
                                                    Positioned(
                                                      bottom: 12,
                                                      child: _buildBestPartButton(context, track),
                                                    ),
                                                ],
                                              ),
                                            ),
                                          )
                                        // Standard Centered High-Res Artwork Mode (Argon Glass & Fluid)
                                        // Responsive LayoutBuilder prevents 380x380 clipping/squishing glitches in PC fullscreen!
                                        : LayoutBuilder(
                                            builder: (ctx, artBox) {
                                              final double artDim = math
                                                  .min(artBox.maxWidth, artBox.maxHeight)
                                                  .clamp(170.0, 420.0);
                                              return Center(
                                                child: CoverArtModeTrigger(
                                                  key: ValueKey('std_art_${AppSettings().nowPlayingStyle}'),
                                                  onOpenStylePicker: () => _openArgonStylePicker(context),
                                                  onOpenMoreActions: () => _showMoreActionsSheet(context, track),
                                                  child: ScaleTransition(
                                                    scale: _scaleController,
                                                    child: SizedBox(
                                                      width: artDim,
                                                      height: artDim,
                                                      child: Container(
                                                        decoration: BoxDecoration(
                                                          borderRadius: BorderRadius.circular(28),
                                                          boxShadow: [
                                                            BoxShadow(
                                                              color: ambientColor.withValues(alpha: theme.isLight ? 0.28 : 0.44),
                                                              blurRadius: 48,
                                                              spreadRadius: 2,
                                                              offset: const Offset(0, 18),
                                                            ),
                                                            BoxShadow(
                                                              color: Colors.black.withValues(alpha: 0.42),
                                                              blurRadius: 22,
                                                              offset: const Offset(0, 8),
                                                            ),
                                                          ],
                                                        ),
                                                        child: Stack(
                                                          alignment: Alignment.bottomCenter,
                                                          children: [
                                                            HoloDeckArtwork(
                                                              trackKey: track?.id ?? track?.title ?? 'none',
                                                              size: artDim,
                                                              accentColor: ambientColor,
                                                              borderRadius: BorderRadius.circular(28),
                                                              child: PixelShiftArtwork(
                                                                trackKey: track?.id ?? track?.title ?? 'none',
                                                                size: artDim,
                                                                borderRadius: BorderRadius.circular(28),
                                                                child: AnimatedArtworkWidget(
                                                                  track: track,
                                                                  size: artDim,
                                                                  borderRadius: BorderRadius.circular(28),
                                                                  staticChild: ArgonArtworkImage(
                                                                    url: track?.coverUrl,
                                                                    width: artDim,
                                                                    height: artDim,
                                                                    targetResolution: 900,
                                                                    borderRadius: BorderRadius.circular(28),
                                                                    showDepthShadow: false,
                                                                    depthShadowColor: ambientColor,
                                                                    showGlassBorder: true,
                                                                  ),
                                                                ),
                                                              ),
                                                            ),
                                                            if (track != null)
                                                              Positioned(
                                                                bottom: 12,
                                                                child: _buildBestPartButton(context, track),
                                                              ),
                                                          ],
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              );
                                            },
                                          )
                                      )))),
                        ),
                      ),
                    ),

                    const Spacer(flex: 1),

                    // Integrated Lower Transport Stage (replaces heavy floating AI card box)
                    GlassContainer(
                      useBackdropFilter: false,
                      color: showFullBleedCover
                          ? Colors.transparent
                          : theme.surfaceCard.withValues(alpha: theme.isLight ? 0.84 : 0.44),
                      borderColor: showFullBleedCover
                          ? Colors.transparent
                          : theme.borderSubtle.withValues(alpha: 0.45),
                      shadows: const [],
                      padding: EdgeInsets.fromLTRB(
                        showFullBleedCover ? 6 : 18,
                        showFullBleedCover ? 10 : 16,
                        showFullBleedCover ? 6 : 18,
                        showFullBleedCover ? 6 : 12,
                      ),
                      borderRadius: BorderRadius.circular(22),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          // Title + Artist + Like + Actions
                          Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Flexible(
                                          child: Text(
                                            track?.title ?? "No Song Playing",
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: ArgonTypography.sectionTitleOf(context).copyWith(
                                              fontSize: 25,
                                              letterSpacing: -0.45,
                                            ),
                                          ),
                                        ),
                                        if (track != null)
                                          OfflineBadge(trackId: track.id, size: 16),
                                      ],
                                    ),
                                    const SizedBox(height: 5),
                                    if (track != null)
                                      Wrap(
                                        crossAxisAlignment: WrapCrossAlignment.center,
                                        children: [
                                          ClickableArtistText(
                                            rawArtistString: track.artistName,
                                            style: TextStyle(
                                              fontSize: 14,
                                              fontWeight: FontWeight.w500,
                                              color: theme.textSecondary,
                                            ),
                                            onArtistTap: (artist) {
                                              widget.onClose();
                                              widget.onOpenDetail?.call(Artist(id: '', name: artist, sourceProviderId: 'youtube'));
                                            },
                                          ),
                                          if (track.albumName.isNotEmpty && track.albumName != '-' && !track.albumName.toLowerCase().contains('streaming')) ...[
                                            Text(" • ", style: TextStyle(fontSize: 14, color: theme.textSecondary.withValues(alpha: 0.6))),
                                            InkWell(
                                              onTap: () {
                                                widget.onClose();
                                                widget.onOpenDetail?.call(Album(
                                                  id: track.albumName,
                                                  title: track.albumName,
                                                  artistName: track.artistName,
                                                  coverUrl: track.coverUrl,
                                                  sourceProviderId: track.sourceProviderId,
                                                ));
                                              },
                                              child: Text(
                                                track.albumName,
                                                style: TextStyle(
                                                  fontSize: 14,
                                                  fontWeight: FontWeight.w500,
                                                  color: theme.textSecondary,
                                                  decoration: TextDecoration.underline,
                                                  decorationColor: theme.textSecondary.withValues(alpha: 0.5),
                                                ),
                                              ),
                                            ),
                                          ],
                                        ],
                                      )
                                    else
                                      Text(
                                        "Argon Music",
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w500,
                                          color: theme.textSecondary,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              if (track != null) ...[
                                HeartBurstButton(
                                  isLiked: widget.controller.isTrackLikedSync(track.id),
                                  size: 24,
                                  onToggle: () => widget.controller.toggleLikeTrack(track),
                                ),
                                const SizedBox(width: 8),

                                // Add to playlist (crisp high-contrast glass pill over artwork)
                                PressableScale(
                                  onPressed: () => AddToPlaylistDialog.show(context, widget.controller, track),
                                  child: Container(
                                    padding: const EdgeInsets.all(8),
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: showFullBleedCover
                                          ? Colors.white.withValues(alpha: theme.isLight ? 0.14 : 0.10)
                                          : Colors.transparent,
                                    ),
                                    child: Icon(
                                      Icons.playlist_add_rounded,
                                      size: 22,
                                      color: showFullBleedCover
                                          ? theme.textPrimary.withValues(alpha: 0.90)
                                          : theme.textSecondary,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 4),

                                // Share
                                PressableScale(
                                  onPressed: () => TrackShareDialog.show(context, track),
                                  child: Container(
                                    padding: const EdgeInsets.all(8),
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: showFullBleedCover
                                          ? Colors.white.withValues(alpha: theme.isLight ? 0.14 : 0.10)
                                          : Colors.transparent,
                                    ),
                                    child: Icon(
                                      Icons.share_rounded,
                                      size: 20,
                                      color: showFullBleedCover
                                          ? theme.textPrimary.withValues(alpha: 0.90)
                                          : theme.textSecondary,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 4),

                                // Download for Offline
                                ListenableBuilder(
                                  listenable: DownloadManager.instance,
                                  builder: (context, _) {
                                    final dm = DownloadManager.instance;
                                    final isDownloaded = dm.isDownloaded(track.id);
                                    final activeTask = dm.tasks[track.id];
                                    final isDownloading = activeTask?.status == DownloadStatus.downloading;
                                    final isQueued = activeTask?.status == DownloadStatus.queued;
                                    final isPaused = activeTask?.status == DownloadStatus.paused;
                                    final isFailed = activeTask?.status == DownloadStatus.failed;

                                    IconData icon;
                                    Color iconColor;
                                    String tooltip;

                                    if (isDownloaded) {
                                      icon = Icons.download_done_rounded;
                                      iconColor = theme.accent;
                                      tooltip = "Downloaded for offline listening";
                                    } else if (isDownloading) {
                                      icon = Icons.downloading_rounded;
                                      iconColor = theme.accent;
                                      tooltip = "Downloading: ${(activeTask!.progress * 100).toStringAsFixed(0)}%";
                                    } else if (isQueued) {
                                      icon = Icons.hourglass_top_rounded;
                                      iconColor = theme.textSecondary;
                                      tooltip = "Queued for download";
                                    } else if (isPaused) {
                                      icon = Icons.pause_circle_outline_rounded;
                                      iconColor = Colors.amber;
                                      tooltip = activeTask?.error ?? "Paused (tap to resume)";
                                    } else if (isFailed) {
                                      icon = Icons.error_outline_rounded;
                                      iconColor = Colors.redAccent;
                                      tooltip = "Download failed (tap to retry)";
                                    } else {
                                      icon = Icons.download_rounded;
                                      iconColor = theme.textSecondary;
                                      tooltip = "Download for offline listening";
                                    }

                                    return Tooltip(
                                      message: tooltip,
                                      child: PressableScale(
                                        onPressed: () {
                                          if (isDownloaded) {
                                            showDialog(
                                              context: context,
                                              builder: (ctx) => AlertDialog(
                                                backgroundColor: theme.surfaceCard,
                                                title: Text("Delete Download?", style: TextStyle(color: theme.textPrimary, fontSize: 16)),
                                                content: Text('Remove "${track.title}" from offline downloads?', style: TextStyle(color: theme.textSecondary)),
                                                actions: [
                                                  TextButton(
                                                    onPressed: () => Navigator.pop(ctx),
                                                    child: Text("Cancel", style: TextStyle(color: theme.textSecondary)),
                                                  ),
                                                  TextButton(
                                                    onPressed: () {
                                                      Navigator.pop(ctx);
                                                      dm.deleteDownload(track.id);
                                                      ScaffoldMessenger.of(context).showSnackBar(
                                                        SnackBar(content: Text('Deleted download: "${track.title}"')),
                                                      );
                                                    },
                                                    child: const Text("Delete", style: TextStyle(color: Colors.redAccent)),
                                                  ),
                                                ],
                                              ),
                                            );
                                          } else if (isDownloading || isQueued) {
                                            dm.pause(track.id);
                                          } else if (isPaused) {
                                            dm.resume(track.id);
                                          } else if (isFailed) {
                                            dm.retry(track.id);
                                          } else {
                                            dm.queueDownload(track);
                                            final statusAfter = dm.tasks[track.id]?.status;
                                            if (statusAfter != DownloadStatus.paused && statusAfter != DownloadStatus.failed) {
                                              ScaffoldMessenger.of(context).showSnackBar(
                                                SnackBar(content: Text('Queued "${track.title}" for offline download')),
                                              );
                                            }
                                          }
                                        },
                                        child: Container(
                                          padding: const EdgeInsets.all(8),
                                          decoration: BoxDecoration(
                                            shape: BoxShape.circle,
                                            color: showFullBleedCover
                                                ? Colors.white.withValues(alpha: theme.isLight ? 0.14 : 0.10)
                                                : Colors.transparent,
                                          ),
                                          child: Icon(
                                            icon,
                                            size: 21,
                                            color: (showFullBleedCover && iconColor == theme.textSecondary)
                                                ? theme.textPrimary.withValues(alpha: 0.90)
                                                : iconColor,
                                          ),
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              ],
                            ],
                          ),

                          const SizedBox(height: 12),

                          // Scrubber Slider with Hover Tooltip (Isolated position updates via RepaintBoundary)
                          RepaintBoundary(
                            child: ValueListenableBuilder<int>(
                              valueListenable: widget.controller.positionNotifier,
                              builder: (context, livePos, _) {
                                final hasKnownDuration = widget.controller.durationMs > 0;
                                final liveProgress = !hasKnownDuration
                                    ? 0.0
                                    : (livePos / widget.controller.durationMs).clamp(0.0, 1.0);
                                return Row(
                                  children: [
                                    Text(
                                      _formatTime(hasKnownDuration ? livePos.clamp(0, widget.controller.durationMs) : livePos),
                                      style: ArgonTypography.timecodeOf(context),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: HoverSeekSlider(
                                        progress: liveProgress,
                                        durationMs: widget.controller.durationMs,
                                        isLiveOrUnknown: isLive && !hasKnownDuration,
                                        isBuffering: widget.controller.isBuffering,
                                        formatTime: _formatTime,
                                        onSeek: (val) {
                                          if (hasKnownDuration) {
                                            final target = (val * widget.controller.durationMs).toInt();
                                            _seekAudioOrVideo(target);
                                          }
                                        },
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Text(
                                      hasKnownDuration ? _formatTime(widget.controller.durationMs) : (isLive ? "LIVE" : "--:--"),
                                      style: ArgonTypography.timecodeOf(context).copyWith(
                                        color: isLive && !hasKnownDuration ? theme.accent : theme.textMuted,
                                      ),
                                    ),
                                  ],
                                );
                              },
                            ),
                          ),

                          const SizedBox(height: 10),

                          // Primary Transport Row: Shuffle, Prev, Morphing Play/Pause, Next, Repeat
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                            children: [
                              Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  _buildTransportCircleButton(
                                    theme: theme,
                                    icon: Icons.shuffle_rounded,
                                    size: 22,
                                    color: widget.controller.isShuffle ? theme.accent : theme.textMuted,
                                    onTap: widget.controller.toggleShuffle,
                                  ),
                                  const SizedBox(height: 2),
                                  AnimatedContainer(
                                    duration: const Duration(milliseconds: 200),
                                    width: widget.controller.isShuffle ? 4 : 0,
                                    height: 4,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: theme.accent,
                                    ),
                                  ),
                                ],
                              ),
                              _buildTransportCircleButton(
                                theme: theme,
                                icon: Icons.skip_previous_rounded,
                                size: 32,
                                color: theme.themeId == 'royal_aurum' ? theme.accent : theme.textPrimary,
                                onTap: widget.controller.previous,
                              ),
                              MorphingPlayPauseButton(
                                isPlaying: _isMediaPlayingNow,
                                size: 62,
                                iconSize: 30,
                                onTap: _togglePlayPauseOrVideo,
                              ),
                              _buildTransportCircleButton(
                                theme: theme,
                                icon: Icons.skip_next_rounded,
                                size: 32,
                                color: theme.themeId == 'royal_aurum' ? theme.accent : theme.textPrimary,
                                onTap: widget.controller.next,
                              ),
                              Tooltip(
                                message: widget.controller.repeatModeTooltip,
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    PressableScale(
                                      onPressed: widget.controller.toggleRepeat,
                                      child: Container(
                                        padding: EdgeInsets.all(theme.themeId == 'royal_aurum' ? 10 : 6),
                                        decoration: theme.themeId == 'royal_aurum'
                                            ? BoxDecoration(
                                                shape: BoxShape.circle,
                                                color: const Color(0xAA2B0B15),
                                                border: Border.all(color: theme.accent.withValues(alpha: 0.36)),
                                              )
                                            : null,
                                        child: Icon(
                                          widget.controller.repeatMode == RepeatMode.one
                                              ? Icons.repeat_one_rounded
                                              : Icons.repeat_rounded,
                                          size: 22,
                                          color: widget.controller.isRepeat ? theme.accent : theme.textMuted,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    AnimatedContainer(
                                      duration: const Duration(milliseconds: 200),
                                      width: widget.controller.isRepeat ? 4 : 0,
                                      height: 4,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: theme.accent,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),

                          const SizedBox(height: 12),

                          // Minimalist-style clean footer (Lyrics/Song • Video? • Output • Queue)
                          // All secondary modes & settings live cleanly inside the top-right ••• menu
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                              children: [
                              Tooltip(
                                message: _showLyrics ? 'Back to Song Artwork' : 'Synced Lyrics',
                                child: PressableScale(
                                  onPressed: () {
                                    if (_showLyrics || _showVisualizer || _showUniverse || _showMusicVideo) {
                                      setState(() {
                                        _exitMusicVideoMode();
                                        _showLyrics = false;
                                        _showVisualizer = false;
                                        _showUniverse = false;
                                      });
                                    } else {
                                      _openLyricsOrFullscreen();
                                    }
                                  },
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                    decoration: BoxDecoration(
                                      color: showFullBleedCover
                                          ? Colors.white.withValues(alpha: theme.isLight ? 0.10 : 0.08)
                                          : Colors.transparent,
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          _showLyrics ? Icons.music_note_rounded : Icons.lyrics_outlined,
                                          size: 19,
                                          color: _showLyrics
                                              ? theme.accent
                                              : theme.textPrimary.withValues(alpha: 0.86),
                                        ),
                                        const SizedBox(width: 6),
                                        Text(
                                          _showLyrics ? 'Song' : 'Lyrics',
                                          style: TextStyle(
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w700,
                                            color: _showLyrics
                                                ? theme.accent
                                                : theme.textPrimary.withValues(alpha: 0.88),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                              if (_hasMusicVideo)
                                Tooltip(
                                  message: _showMusicVideo ? 'Back to Song' : 'Watch Music Video',
                                  child: PressableScale(
                                    onPressed: () {
                                      setState(() {
                                        if (_showMusicVideo) {
                                          _exitMusicVideoMode();
                                        } else {
                                          _showMusicVideo = true;
                                          _showLyrics = false;
                                          _showVisualizer = false;
                                          _showUniverse = false;
                                        }
                                      });
                                    },
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            Icons.ondemand_video_rounded,
                                            size: 19,
                                            color: _showMusicVideo ? theme.accent : theme.textSecondary,
                                          ),
                                          const SizedBox(width: 5),
                                          Text(
                                            'Video',
                                            style: TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w600,
                                              color: _showMusicVideo ? theme.accent : theme.textSecondary,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              Tooltip(
                                message: widget.controller.activeAudioDeviceName,
                                child: PressableScale(
                                  onPressed: () => _showOutputDevicePicker(context),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                    child: Icon(
                                      Icons.speaker_group_rounded,
                                      size: 20,
                                      color: widget.controller.pendingAudioDeviceId.isNotEmpty
                                          ? theme.warning
                                          : theme.textSecondary,
                                    ),
                                  ),
                                ),
                              ),
                              Tooltip(
                                message: 'Playback Queue (${widget.controller.queue.length})',
                                child: PressableScale(
                                  onPressed: () => _showQueueSheet(context),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          Icons.queue_music_rounded,
                                          size: 20,
                                          color: theme.textSecondary,
                                        ),
                                        const SizedBox(width: 5),
                                        Text(
                                          'Queue (${widget.controller.queue.length})',
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                            color: theme.textSecondary,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
              ],
            );
          },
        ),
      ),
    );
  }

  void _showMoreActionsSheet(BuildContext context, Track? track) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.85,
      ),
      builder: (ctx) {
        return Container(
          decoration: BoxDecoration(
            color: theme.isLight ? Colors.white : const Color(0xFF141419),
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
            border: Border.all(color: theme.borderSubtle),
          ),
          padding: EdgeInsets.fromLTRB(20, 16, 20, MediaQuery.of(ctx).padding.bottom + 20),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: theme.borderSubtle,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Icon(Icons.tune_rounded, size: 20, color: theme.accent),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        "Player Actions & Features",
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: theme.textPrimary),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    ActionChip(
                      avatar: Icon(Icons.speed_rounded, size: 17, color: theme.accent),
                      label: Text(
                        'Speed ${widget.controller.speed.toStringAsFixed(2)}x',
                        style: TextStyle(color: theme.textPrimary, fontWeight: FontWeight.w600, fontSize: 12.5),
                      ),
                      backgroundColor: theme.surfaceCard,
                      side: BorderSide(color: theme.borderLight),
                      onPressed: () {
                        Navigator.of(ctx).pop();
                        PlaybackSpeedSheet.show(context, widget.controller);
                      },
                    ),
                    ActionChip(
                      avatar: Icon(Icons.cast_rounded, size: 17, color: theme.accent),
                      label: Text(
                        'Cast Audio',
                        style: TextStyle(color: theme.textPrimary, fontWeight: FontWeight.w600, fontSize: 12.5),
                      ),
                      backgroundColor: theme.surfaceCard,
                      side: BorderSide(color: theme.borderLight),
                      onPressed: () {
                        Navigator.of(ctx).pop();
                        CastControllerSheet.show(context, widget.controller);
                      },
                    ),
                    ActionChip(
                      avatar: Icon(Icons.lock_clock_rounded, size: 17, color: theme.accent),
                      label: Text(
                        'Lockscreen Mode',
                        style: TextStyle(color: theme.textPrimary, fontWeight: FontWeight.w600, fontSize: 12.5),
                      ),
                      backgroundColor: theme.surfaceCard,
                      side: BorderSide(color: theme.borderLight),
                      onPressed: () {
                        Navigator.of(ctx).pop();
                        ConstellationAmbientScreen.show(
                          context,
                          widget.controller,
                          startInLockMode: true,
                          autoFullscreenOnDesktop: Platform.isWindows,
                        );
                      },
                    ),
                    ActionChip(
                      avatar: Icon(Icons.tune_rounded, size: 17, color: theme.accent),
                      label: Text(
                        'Customize Buttons',
                        style: TextStyle(color: theme.textPrimary, fontWeight: FontWeight.w600, fontSize: 12.5),
                      ),
                      backgroundColor: theme.surfaceCard,
                      side: BorderSide(color: theme.borderLight),
                      onPressed: () {
                        Navigator.of(ctx).pop();
                        PlayerButtonCustomizerSheet.show(context, widget.controller);
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                _buildActionTile(
                  icon: Icons.auto_awesome_rounded,
                  title: "Now Playing Mode (Cover / Vinyl / MV)",
                  subtitle: "Switch between Classic Cover, Vinyl Turntable, MV Cinema & Lyric Stage",
                  isActive: AppSettings().nowPlayingStyle != 'standard',
                  onTap: () {
                    Navigator.pop(ctx);
                    _openArgonStylePicker(context);
                  },
                ),
                _buildActionTile(
                  icon: _immersiveStyle ? Icons.crop_square_rounded : Icons.fullscreen_rounded,
                  title: _immersiveStyle ? "Switch to Framed Artwork" : "Switch to Full-Bleed Artwork",
                  subtitle: _immersiveStyle
                      ? "Show framed high-resolution square album art"
                      : "Expand cover art edge-to-edge behind player",
                  isActive: _immersiveStyle,
                  onTap: () {
                    Navigator.pop(ctx);
                    setState(() => _immersiveStyle = !_immersiveStyle);
                  },
                ),
                if (track != null && _hasMusicVideo)
                  _buildActionTile(
                    icon: Icons.ondemand_video_rounded,
                    title: _showMusicVideo ? "Back to Song View" : "Switch to Music Video",
                    subtitle: _showMusicVideo
                        ? "Return to artwork while audio continues uninterrupted"
                        : "Play official music video synced to the audio master clock",
                    isActive: _showMusicVideo,
                    onTap: () {
                      Navigator.pop(ctx);
                      setState(() {
                        if (_showMusicVideo) {
                          _exitMusicVideoMode();
                        } else {
                          _showMusicVideo = true;
                          _showLyrics = false;
                          _showVisualizer = false;
                          _showUniverse = false;
                        }
                      });
                    },
                  ),
                _buildActionTile(
                  icon: Icons.lyrics_rounded,
                  title: "Synced Lyrics",
                  subtitle: "Word-synced and time-aligned song lyrics",
                  isActive: _showLyrics,
                  onTap: () {
                    Navigator.pop(ctx);
                    _openLyricsOrFullscreen();
                  },
                ),
                _buildActionTile(
                  icon: Icons.mic_rounded,
                  title: "Karaoke Mode (Vocal Cut)",
                  subtitle: AppSettings().karaokeModeEnabled
                      ? "Active — vocals suppressed, sing along with live lyrics"
                      : "Cut lead vocals and sing along with pop-out lyrics",
                  isActive: AppSettings().karaokeModeEnabled,
                  onTap: () {
                    Navigator.pop(ctx);
                    final next = !AppSettings().karaokeModeEnabled;
                    widget.controller.updateKaraokeMode(next);
                    if (next) {
                      FullscreenLyricsScreen.show(context, widget.controller);
                    }
                  },
                ),
                _buildActionTile(
                  icon: Icons.auto_awesome_rounded,
                  title: "Musical Universe 3D",
                  subtitle: "Explore interactive 3D galaxy of connected songs",
                  isActive: _showUniverse,
                  onTap: () {
                    Navigator.pop(ctx);
                    setState(() {
                      _exitMusicVideoMode();
                      _showUniverse = !_showUniverse;
                      if (_showUniverse) {
                        _showLyrics = false;
                        _showVisualizer = false;
                      }
                    });
                  },
                ),
                _buildActionTile(
                  icon: Icons.equalizer_rounded,
                  title: "Audio Visualizer",
                  subtitle: "Live frequency spectrum and reactive canvas",
                  isActive: _showVisualizer,
                  onTap: () {
                    Navigator.pop(ctx);
                    setState(() {
                      _exitMusicVideoMode();
                      _showVisualizer = !_showVisualizer;
                      if (_showVisualizer) {
                        _showLyrics = false;
                        _showUniverse = false;
                      }
                    });
                  },
                ),
                _buildActionTile(
                  icon: Icons.track_changes_rounded,
                  title: "Constellation Ambient Display",
                  subtitle: "Crimson silk clock, glowing edge & crosshair lyric web",
                  onTap: () {
                    Navigator.pop(ctx);
                    ConstellationAmbientScreen.show(context, widget.controller);
                  },
                ),
                if (track != null)
                  _buildActionTile(
                    icon: Icons.auto_stories_rounded,
                    title: "Lyric Story Card Studio",
                    subtitle: "Custom lyrics, colors, cover art & fonts for Insta / WhatsApp",
                    onTap: () {
                      Navigator.pop(ctx);
                      LyricStoryCardDialog.show(
                        context,
                        track: track,
                        lyrics: widget.controller.lyricsData,
                        initialLineIndex: widget.controller.activeLyricLineIndex.clamp(0, 999),
                      );
                    },
                  ),
                if (track != null)
                  _buildActionTile(
                    icon: Icons.auto_awesome_outlined,
                    title: "Share to Story (9:16 Studio)",
                    subtitle: "Create a poster-grade 9:16 Story card with lyrics & QR",
                    onTap: () {
                      Navigator.pop(ctx);
                      StoryStudioSheet.show(
                        context,
                        track: track,
                        controller: widget.controller,
                        lyrics: widget.controller.lyricsData,
                      );
                    },
                  ),
                _buildActionTile(
                  icon: Icons.graphic_eq_rounded,
                  title: "Equalizer, Reverb & Sound FX",
                  subtitle: "7-band EQ, Reverb, Volume Boost & Headphone AutoEQ",
                  onTap: () {
                    Navigator.pop(ctx);
                    showEqualizerSheet(context, widget.controller);
                  },
                ),
                _buildActionTile(
                  icon: Icons.spatial_audio_off_rounded,
                  title: "Spatial Audio & 8D",
                  subtitle: "3D soundstage, crossfeed, and immersive binaural DSP",
                  isActive: SpatialAudioService.instance.isEnabled,
                  onTap: () {
                    Navigator.pop(ctx);
                    SpatialAudioSheet.show(context, controller: widget.controller);
                  },
                ),
                _buildActionTile(
                  icon: Icons.queue_music_rounded,
                  title: "Playback Queue (${widget.controller.queue.length})",
                  subtitle: "View, reorder, or clear upcoming songs",
                  onTap: () {
                    Navigator.pop(ctx);
                    _showQueueSheet(context);
                  },
                ),
                if (track != null)
                  _buildActionTile(
                    icon: Icons.playlist_add_rounded,
                    title: "Add to Playlist",
                    subtitle: "Save this track to any local or custom playlist",
                    onTap: () {
                      Navigator.pop(ctx);
                      AddToPlaylistDialog.show(context, widget.controller, track);
                    },
                  ),
                if (track != null)
                  ListenableBuilder(
                    listenable: DownloadManager.instance,
                    builder: (context, _) {
                      final dm = DownloadManager.instance;
                      final isDownloaded = dm.isDownloaded(track.id);
                      final task = dm.tasks[track.id];
                      final status = task?.status;
                      final title = isDownloaded
                          ? "Downloaded Offline (Remove)"
                          : status == DownloadStatus.downloading
                              ? "Downloading (${(task!.progress * 100).toStringAsFixed(0)}%)"
                              : status == DownloadStatus.queued
                                  ? "Queued for Download (Pause)"
                                  : status == DownloadStatus.paused
                                      ? "Download Paused (Resume)"
                                      : status == DownloadStatus.failed
                                          ? "Download Failed (Retry)"
                                          : "Download for Offline";
                      final subtitle = isDownloaded
                          ? "Saved locally for offline playback"
                          : status == DownloadStatus.paused
                              ? (task?.error ?? "Tap to resume offline download")
                              : "Save track & cover art for offline listening";
                      return _buildActionTile(
                        icon: isDownloaded
                            ? Icons.download_done_rounded
                            : (status == DownloadStatus.paused
                                ? Icons.pause_circle_outline_rounded
                                : Icons.download_rounded),
                        title: title,
                        subtitle: subtitle,
                        isActive: isDownloaded || status == DownloadStatus.downloading,
                        onTap: () {
                          Navigator.pop(ctx);
                          if (isDownloaded) {
                            dm.deleteDownload(track.id);
                            ScaffoldMessenger.of(this.context).showSnackBar(
                              SnackBar(content: Text('Deleted download: "${track.title}"')),
                            );
                          } else if (status == DownloadStatus.downloading || status == DownloadStatus.queued) {
                            dm.pause(track.id);
                          } else if (status == DownloadStatus.paused) {
                            dm.resume(track.id);
                          } else if (status == DownloadStatus.failed) {
                            dm.retry(track.id);
                          } else {
                            dm.queueDownload(track);
                            final after = dm.tasks[track.id]?.status;
                            if (after != DownloadStatus.paused && after != DownloadStatus.failed) {
                              ScaffoldMessenger.of(this.context).showSnackBar(
                                SnackBar(content: Text('Queued "${track.title}" for offline download')),
                              );
                            }
                          }
                        },
                      );
                    },
                  ),
                _buildActionTile(
                  icon: Icons.bedtime_rounded,
                  title: "Sleep Timer",
                  subtitle: widget.controller.sleepTimer.isActive ? "Active timer running" : "Set automatic playback shutoff",
                  isActive: widget.controller.sleepTimer.isActive,
                  onTap: () {
                    Navigator.pop(ctx);
                    showSleepTimerModal(context, widget.controller);
                  },
                ),
                _buildActionTile(
                  icon: Icons.speaker_group_rounded,
                  title: "Audio Output Device",
                  subtitle: "Route audio to headphones, Bluetooth, or speakers",
                  onTap: () {
                    Navigator.pop(ctx);
                    _showOutputDevicePicker(context);
                  },
                ),
                if (track != null)
                  _buildActionTile(
                    icon: Icons.track_changes_rounded,
                    title: "Sonic Match",
                    subtitle: "Find tracks with similar tempo, key & acoustic DNA",
                    onTap: () {
                      Navigator.pop(ctx);
                      SonicMatchSheet.show(context, controller: widget.controller, track: track);
                    },
                  ),
                _buildActionTile(
                  icon: Icons.bookmark_border_rounded,
                  title: "Audio Bookmarks & A-B Loop",
                  subtitle: "Save timestamp markers and practice repeats",
                  onTap: () {
                    Navigator.pop(ctx);
                    AudioBookmarksSheet.show(context, controller: widget.controller, currentTrack: track);
                  },
                ),
                _buildActionTile(
                  icon: Icons.directions_car_filled_rounded,
                  title: "Car Mode",
                  subtitle: "Large-touch driving interface",
                  onTap: () {
                    Navigator.pop(ctx);
                    CarModeScreen.show(context, widget.controller);
                  },
                ),
                if (track != null)
                  _buildActionTile(
                    icon: Icons.share_rounded,
                    title: "Share Track",
                    subtitle: "Share song link or lyric story card",
                    onTap: () {
                      Navigator.pop(ctx);
                      TrackShareDialog.show(context, track);
                    },
                  ),
                if (track != null)
                  _buildActionTile(
                    icon: Icons.info_outline_rounded,
                    title: "Song Information",
                    subtitle: "Credits, album, release year & metadata",
                    onTap: () {
                      Navigator.pop(ctx);
                      SongInfoDialog.show(context, widget.controller, track);
                    },
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildActionTile({
    required IconData icon,
    required String title,
    required String subtitle,
    bool isActive = false,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: isActive ? theme.accent.withValues(alpha: 0.18) : theme.surfaceElevated,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: isActive ? theme.accent : theme.borderSubtle,
                ),
              ),
              child: Icon(
                icon,
                size: 20,
                color: isActive ? theme.accent : theme.textPrimary,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: isActive ? theme.accent : theme.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(fontSize: 11, color: theme.textSecondary),
                  ),
                ],
              ),
            ),
            if (isActive)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: theme.accent.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  "ACTIVE",
                  style: TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: theme.accent),
                ),
              ),
            const SizedBox(width: 6),
            Icon(Icons.chevron_right_rounded, size: 18, color: theme.textMuted),
          ],
        ),
      ),
    );
  }

  Widget _buildTransportCircleButton({
    required ArgonThemeData theme,
    required IconData icon,
    required double size,
    required Color color,
    required VoidCallback onTap,
  }) {
    final isRoyal = theme.themeId == 'royal_aurum';
    return PressableScale(
      onPressed: onTap,
      child: Container(
        padding: EdgeInsets.all(isRoyal ? 10 : 6),
        decoration: isRoyal
            ? BoxDecoration(
                shape: BoxShape.circle,
                color: const Color(0xAA2B0B15),
                border: Border.all(
                  color: theme.accent.withValues(alpha: 0.42),
                  width: 1.0,
                ),
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFF9E1C3F).withValues(alpha: 0.25),
                    blurRadius: 10,
                  ),
                ],
              )
            : null,
        child: Icon(icon, size: size, color: color),
      ),
    );
  }

  Widget _buildBestPartButton(BuildContext context, Track track) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () {
          HapticFeedback.mediumImpact();
          final totalMs = widget.controller.durationMs > 0
              ? widget.controller.durationMs
              : (track.durationMs > 0 ? track.durationMs : 180000);
          final resolved = BestPartService.resolveBestPart(
            track: track,
            totalDurationMs: totalMs,
            lyrics: widget.controller.lyricsData,
          );
          widget.controller.seek(resolved.timestampMs);
          if (!widget.controller.isPlaying) {
            widget.controller.resume();
          }
          ScaffoldMessenger.of(context).hideCurrentSnackBar();
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.local_fire_department_rounded, color: Colors.orangeAccent, size: 20),
                  const SizedBox(width: 8),
                  Text(
                    "Jumped to ${resolved.label} • ${_formatTime(resolved.timestampMs)}",
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ],
              ),
              backgroundColor: const Color(0xEB1E1E24),
              behavior: SnackBarBehavior.floating,
              duration: const Duration(milliseconds: 1600),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
          );
        },
        borderRadius: BorderRadius.circular(999),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.48),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.16),
              width: 0.8,
            ),
          ),
          child: const Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.local_fire_department_rounded, color: Color(0xFFFFB454), size: 14),
              SizedBox(width: 5),
              Text(
                "Best Part",
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.15,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Helper for Minimalist Mode Screenshot-1 live synced lyric line preview above scrubber.
  static bool _isInstrumentalMarkerText(String t) {
    final clean = t.trim().toLowerCase();
    if (clean.isEmpty) return true;
    if (RegExp(r'^[♪♫🎵🎶•·.\-\s~]+$').hasMatch(clean)) return true;
    return clean == '(instrumental)' ||
        clean == '[instrumental]' ||
        clean == 'instrumental' ||
        clean == '(music)' ||
        clean == '[music]';
  }

  Widget _buildLiveLyricPreview(ArgonThemeData theme, Track? track) {
    return ValueListenableBuilder<int>(
      valueListenable: widget.controller.positionNotifier,
      builder: (context, pos, _) {
        final lyr = widget.controller.lyricsData;
        String previewText = '';
        bool isInstrumentalGap = false;
        if (lyr != null && lyr.lines.isNotEmpty) {
          final effPos = pos + widget.controller.lyricsOffsetMs;
          final firstVocalLine = lyr.lines.cast<LyricLine?>().firstWhere(
                (l) => l != null && !_isInstrumentalMarkerText(l.text),
                orElse: () => null,
              );
          if (firstVocalLine != null && effPos < firstVocalLine.startMs - 500) {
            // Intro bass/instrumental before vocals begin — never spoil the first lyric early
            isInstrumentalGap = true;
          } else {
            int activeIdx = -1;
            for (int i = 0; i < lyr.lines.length; i++) {
              if (effPos >= lyr.lines[i].startMs) {
                activeIdx = i;
              } else {
                break;
              }
            }
            if (activeIdx >= 0) {
              final cur = lyr.lines[activeIdx];
              final t = cur.text.trim();
              final next = (activeIdx + 1 < lyr.lines.length) ? lyr.lines[activeIdx + 1] : null;
              final wordEndMs = cur.words.isNotEmpty ? cur.words.last.endMs : null;
              final int? explicitEndMs = cur.endMs > cur.startMs ? cur.endMs : wordEndMs;

              if (_isInstrumentalMarkerText(t)) {
                isInstrumentalGap = true;
              } else if (explicitEndMs != null &&
                  explicitEndMs > cur.startMs &&
                  effPos > explicitEndMs + 1400 &&
                  (next == null || next.startMs - effPos > 900)) {
                isInstrumentalGap = true;
              } else if (explicitEndMs == null &&
                  next != null &&
                  (next.startMs - cur.startMs) > 9500 &&
                  (effPos - cur.startMs) > 5500 &&
                  (next.startMs - effPos) > 1000) {
                isInstrumentalGap = true;
              } else {
                previewText = t;
              }
            }
          }
        }
        final String label;
        if (isInstrumentalGap) {
          label = 'Feel the bass...';
        } else if (previewText.isNotEmpty) {
          label = previewText;
        } else {
          label = 'View synced lyrics';
        }
        final reduceMotion = AppSettings().reduceMotion;
        final isActiveLine = previewText.isNotEmpty || isInstrumentalGap;
        return InkWell(
          key: const Key('minimalist_lyric_preview'),
          borderRadius: BorderRadius.circular(10),
          onTap: () => setState(() => _showLyrics = true),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                if (isActiveLine) ...[
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 280),
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      color: theme.accent,
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: theme.accent.withValues(alpha: 0.65),
                          blurRadius: 8,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                Flexible(
                  child: AnimatedSwitcher(
                    duration: reduceMotion ? Duration.zero : const Duration(milliseconds: 340),
                    switchInCurve: const Cubic(0.22, 1.0, 0.36, 1.0),
                    switchOutCurve: Curves.easeInCubic,
                    layoutBuilder: (currentChild, previousChildren) => Stack(
                      alignment: Alignment.centerLeft,
                      children: [
                        ...previousChildren,
                        if (currentChild != null) currentChild,
                      ],
                    ),
                    transitionBuilder: (child, animation) {
                      if (reduceMotion) return child;
                      final slide = Tween<Offset>(
                        begin: const Offset(0.0, 0.42),
                        end: Offset.zero,
                      ).animate(animation);
                      return FadeTransition(
                        opacity: animation,
                        child: SlideTransition(
                          position: slide,
                          child: child,
                        ),
                      );
                    },
                    child: Text(
                      label,
                      key: ValueKey<String>(label),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: isActiveLine ? FontWeight.w700 : FontWeight.w600,
                        color: isActiveLine
                            ? (theme.isLight ? theme.textPrimary : Colors.white.withValues(alpha: 0.94))
                            : (theme.isLight ? theme.textSecondary : Colors.white.withValues(alpha: 0.72)),
                        shadows: isActiveLine && !theme.isLight
                            ? [
                                Shadow(
                                  color: theme.accent.withValues(alpha: 0.32),
                                  blurRadius: 10,
                                ),
                              ]
                            : null,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 18,
                  color: theme.isLight ? theme.textSecondary : Colors.white70,
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// Authentic Minimalist Focus Now-Playing experience inspired by studio audiophile players
  /// and matching edge-to-edge full-bleed cover with live synced lyric preview.
  Widget _buildMinimalistNowPlaying(
    BuildContext context,
    Track? track,
    bool isLive,
    Color ambientColor,
    ArgonThemeData theme,
  ) {
    Widget buildCenterpiece({required double artSize, bool forceArtwork = false}) {
      if (!forceArtwork && _showMusicVideo && track != null) {
        return _buildVideoSlotAnchor(BorderRadius.circular(20));
      }
      if (!forceArtwork && _showVisualizer) {
        final innerSize = (artSize * 0.65).clamp(160.0, 280.0);
        return Stack(
          key: const ValueKey('min_visualizer'),
          alignment: Alignment.center,
          children: [
            const Positioned.fill(
              child: VisualizerWidget(
                showSpectrum: true,
                showParticles: true,
                showBackgroundGlow: true,
              ),
            ),
            ValueListenableBuilder(
              valueListenable: VisualizerService.instance.frameNotifier,
              builder: (context, frame, _) {
                return AlbumArtworkVisualizer(
                  frame: frame,
                  preset: VisualizerService.instance.currentPreset,
                  size: innerSize,
                  borderRadius: BorderRadius.circular(20),
                  child: ArgonArtworkImage(
                    url: track?.coverUrl,
                    width: innerSize,
                    height: innerSize,
                    targetResolution: 600,
                    borderRadius: BorderRadius.circular(20),
                    showDepthShadow: false,
                  ),
                );
              },
            ),
          ],
        );
      }
      if (!forceArtwork && _showUniverse && track != null) {
        return MusicalUniverseWidget(
          key: const ValueKey('min_universe'),
          track: track,
          controller: widget.controller,
        );
      }
      if (!forceArtwork && _showLyrics) {
        return SyncedLyricsView(
          key: const ValueKey('min_lyrics'),
          controller: widget.controller,
          isCompact: false,
        );
      }
      return CoverArtModeTrigger(
        key: ValueKey('min_art_${AppSettings().nowPlayingStyle}'),
        onOpenStylePicker: () => _openArgonStylePicker(context),
        onOpenMoreActions: () => _showMoreActionsSheet(context, track),
        child: ScaleTransition(
          scale: _scaleController,
          child: HoloDeckArtwork(
            trackKey: track?.id ?? track?.title ?? 'none',
            size: artSize,
            accentColor: ambientColor,
            borderRadius: BorderRadius.circular(20),
            child: PixelShiftArtwork(
              trackKey: track?.id ?? track?.title ?? 'none',
              size: artSize,
              borderRadius: BorderRadius.circular(20),
              child: AnimatedArtworkWidget(
                track: track,
                size: artSize,
                borderRadius: BorderRadius.circular(20),
                staticChild: ArgonArtworkImage(
                  url: track?.coverUrl,
                  width: artSize,
                  height: artSize,
                  targetResolution: 1200,
                  borderRadius: BorderRadius.circular(20),
                  showDepthShadow: false,
                  showGlassBorder: false,
                ),
              ),
            ),
          ),
        ),
      );
    }

    Widget buildTopBar() {
      return Row(
        children: [
          PressableScale(
            onPressed: _closeFullscreen,
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Icon(
                Icons.keyboard_arrow_down_rounded,
                size: 28,
                color: theme.textPrimary,
              ),
            ),
          ),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 34,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 6),
                  decoration: BoxDecoration(
                    color: theme.textMuted.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                Text(
                  widget.controller.displayContextTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.2,
                    color: theme.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            icon: Icon(Icons.more_horiz_rounded, color: theme.textSecondary, size: 22),
            onPressed: () => _showMoreActionsSheet(context, track),
            tooltip: 'More options',
          ),
        ],
      );
    }

    Widget buildMetadataRow({bool isWide = false}) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  track?.title ?? 'No Song Playing',
                  maxLines: isWide ? 2 : 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: isWide ? 28 : 22,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.45,
                    color: theme.textPrimary,
                  ),
                ),
                const SizedBox(height: 4),
                if (track != null)
                  ClickableArtistText(
                    rawArtistString: track.artistName,
                    style: TextStyle(
                      fontSize: isWide ? 16 : 15,
                      fontWeight: FontWeight.w500,
                      color: theme.textSecondary,
                    ),
                    onArtistTap: (artist) {
                      widget.onClose();
                      widget.onOpenDetail?.call(
                        Artist(id: '', name: artist, sourceProviderId: 'youtube'),
                      );
                    },
                  )
                else
                  Text(
                    'ArgonMusic',
                    style: TextStyle(fontSize: isWide ? 16 : 15, color: theme.textSecondary),
                  ),
              ],
            ),
          ),
          if (track != null) ...[
            HeartBurstButton(
              isLiked: widget.controller.isTrackLikedSync(track.id),
              size: 22,
              onToggle: () => widget.controller.toggleLikeTrack(track),
            ),
          ],
        ],
      );
    }

    Widget buildScrubber() {
      return RepaintBoundary(
        child: ValueListenableBuilder<int>(
          valueListenable: widget.controller.positionNotifier,
          builder: (context, livePos, _) {
            final hasKnownDuration = widget.controller.durationMs > 0;
            final liveProgress = !hasKnownDuration
                ? 0.0
                : (livePos / widget.controller.durationMs).clamp(0.0, 1.0);
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                HoverSeekSlider(
                  progress: liveProgress,
                  durationMs: widget.controller.durationMs,
                  isLiveOrUnknown: isLive && !hasKnownDuration,
                  isBuffering: widget.controller.isBuffering,
                  formatTime: _formatTime,
                  onSeek: (val) {
                    if (hasKnownDuration) {
                      _seekAudioOrVideo((val * widget.controller.durationMs).toInt());
                    }
                  },
                ),
                const SizedBox(height: 4),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      _formatTime(hasKnownDuration ? livePos.clamp(0, widget.controller.durationMs) : livePos),
                      style: TextStyle(
                        fontSize: 11,
                        fontFeatures: const [FontFeature.tabularFigures()],
                        color: theme.textMuted,
                      ),
                    ),
                    Text(
                      hasKnownDuration
                          ? _formatTime(widget.controller.durationMs)
                          : (isLive ? 'LIVE' : '--:--'),
                      style: TextStyle(
                        fontSize: 11,
                        fontFeatures: const [FontFeature.tabularFigures()],
                        color: theme.textMuted,
                      ),
                    ),
                  ],
                ),
              ],
            );
          },
        ),
      );
    }

    Widget buildTransportRow({bool isWide = false}) {
      return Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          PressableScale(
            onPressed: widget.controller.toggleShuffle,
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Icon(
                Icons.shuffle_rounded,
                size: 20,
                color: widget.controller.isShuffle ? theme.accent : theme.textMuted,
              ),
            ),
          ),
          PressableScale(
            onPressed: widget.controller.previous,
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Icon(Icons.skip_previous_rounded, size: isWide ? 40 : 36, color: theme.textPrimary),
            ),
          ),
          MorphingPlayPauseButton(
            isPlaying: _isMediaPlayingNow,
            size: isWide ? 66 : 62,
            iconSize: isWide ? 32 : 30,
            onTap: _togglePlayPauseOrVideo,
          ),
          PressableScale(
            onPressed: widget.controller.next,
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Icon(Icons.skip_next_rounded, size: isWide ? 40 : 36, color: theme.textPrimary),
            ),
          ),
          PressableScale(
            onPressed: widget.controller.toggleRepeat,
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Icon(
                widget.controller.repeatMode == RepeatMode.one
                    ? Icons.repeat_one_rounded
                    : Icons.repeat_rounded,
                size: 20,
                color: widget.controller.isRepeat ? theme.accent : theme.textMuted,
              ),
            ),
          ),
        ],
      );
    }

    Widget buildUtilityFooter({bool includeVisualizerToggle = false}) {
      return Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          IconButton(
            icon: Icon(
              _showLyrics ? Icons.lyrics_rounded : Icons.lyrics_outlined,
              size: 20,
              color: _showLyrics ? theme.accent : theme.textMuted,
            ),
            tooltip: 'Lyrics',
            onPressed: _openLyricsOrFullscreen,
          ),
          IconButton(
            key: const Key('minimalist_fullscreen_lyrics_button'),
            icon: Icon(Icons.open_in_full_rounded, size: 18, color: theme.accent),
            tooltip: 'Fullscreen Lyrics (L)',
            onPressed: () => FullscreenLyricsScreen.show(context, widget.controller),
          ),
          if (includeVisualizerToggle)
            IconButton(
              icon: Icon(
                _showVisualizer ? Icons.graphic_eq_rounded : Icons.equalizer_rounded,
                size: 20,
                color: _showVisualizer ? theme.accent : theme.textMuted,
              ),
              tooltip: 'Visualizer',
              onPressed: () => setState(() {
                _showVisualizer = !_showVisualizer;
                if (_showVisualizer) {
                  _showUniverse = false;
                  _showMusicVideo = false;
                }
              }),
            ),
          IconButton(
            icon: Icon(
              Icons.loop_rounded,
              size: 20,
              color: AudioBookmarkService.instance.currentLoop.isActive
                  ? theme.accent
                  : theme.textMuted,
            ),
            tooltip: 'A-B Loop',
            onPressed: () => AudioBookmarksSheet.show(
              context,
              controller: widget.controller,
              currentTrack: track,
            ),
          ),
          IconButton(
            icon: Icon(Icons.speaker_group_outlined, size: 20, color: theme.textMuted),
            tooltip: 'Audio Output',
            onPressed: () => _showOutputDevicePicker(context),
          ),
          IconButton(
            icon: Icon(Icons.queue_music_rounded, size: 20, color: theme.textMuted),
            tooltip: 'Queue',
            onPressed: () => _showQueueSheet(context),
          ),
        ],
      );
    }

    return Scaffold(
      backgroundColor: theme.background,
      body: LayoutBuilder(
        builder: (context, constraints) {
          final isWideDesktop = constraints.maxWidth >= 820 && constraints.maxHeight >= 460;
          final isPhoneLandscape = constraints.maxWidth > constraints.maxHeight && constraints.maxHeight < 520;
          final isFullStageMode = _showMusicVideo || _showVisualizer || _showUniverse;
          final wideArtSize = (math.min(constraints.maxHeight * 0.62, constraints.maxWidth * 0.36)).clamp(280.0, 540.0);
          final isPortraitMinimalistCover = !isWideDesktop && !isPhoneLandscape && !isFullStageMode && !_showLyrics;

          // Dedicated Landscape Mode for Minimalist Phone Mode (feathered cover art left + synced lyrics right)
          if (isPhoneLandscape && !isFullStageMode) {
            return MinimalistLandscapeStage(
              controller: widget.controller,
              track: track,
              ambientColor: ambientColor,
              onClose: _closeFullscreen,
              onOpenQueue: () => _showQueueSheet(context),
            );
          }

          if (isPortraitMinimalistCover) {
            final minArtHeight = (constraints.maxHeight * 0.72).clamp(240.0, constraints.maxHeight * 0.78);
            final warmFade = theme.isLight
                ? Color.lerp(ambientColor, theme.background, 0.70)!
                : Color.lerp(ambientColor, const Color(0xFF140D06), 0.65)!;
            final deepFade = theme.isLight
                ? theme.background
                : Color.lerp(ambientColor, const Color(0xFF0A0704), 0.82)!;

            return GestureDetector(
              behavior: HitTestBehavior.translucent,
              onVerticalDragUpdate: (details) {
                if (details.primaryDelta != null && details.primaryDelta! > 12) {
                  _closeFullscreen();
                }
              },
              onVerticalDragEnd: (details) {
                final v = details.primaryVelocity;
                if (v != null) {
                  if (v > 120) {
                    _closeFullscreen();
                  } else if (v < -220) {
                    FullscreenLyricsScreen.show(context, widget.controller);
                  }
                }
              },
              onHorizontalDragEnd: (details) {
                if (details.primaryVelocity != null) {
                  if (details.primaryVelocity! < -220) {
                    widget.controller.next();
                  } else if (details.primaryVelocity! > 220) {
                    widget.controller.previous();
                  }
                }
              },
              child: Stack(
                children: [
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    height: minArtHeight,
                    child: CoverArtModeTrigger(
                      onOpenStylePicker: () => _openArgonStylePicker(context),
                      onOpenMoreActions: () => _showMoreActionsSheet(context, track),
                      child: AnimatedArtworkWidget(
                        track: track,
                        width: constraints.maxWidth,
                        height: minArtHeight,
                        borderRadius: BorderRadius.zero,
                        staticChild: ArgonArtworkImage(
                          url: track?.coverUrl,
                          width: constraints.maxWidth,
                          height: minArtHeight,
                          fit: BoxFit.cover,
                          targetResolution: 1200,
                          borderRadius: BorderRadius.zero,
                          showDepthShadow: false,
                          showGlassBorder: false,
                        ),
                      ),
                    ),
                  ),
                  Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Colors.black.withValues(alpha: 0.35),
                            Colors.transparent,
                            warmFade.withValues(alpha: 0.65),
                            warmFade.withValues(alpha: 0.96),
                            deepFade,
                          ],
                          stops: const [0.0, 0.20, 0.54, 0.70, 0.86],
                        ),
                      ),
                    ),
                  ),
                  SafeArea(
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(
                        24,
                        10,
                        24,
                        constraints.maxHeight < 680 ? 12 : 18,
                      ),
                      child: Column(
                        children: [
                          // Drag Handle + "Playing from <source>" + subtle close icon
                          Stack(
                            alignment: Alignment.center,
                            children: [
                              Align(
                                alignment: Alignment.centerLeft,
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(20),
                                  onTap: _closeFullscreen,
                                  child: Padding(
                                    padding: const EdgeInsets.all(6),
                                    child: Icon(
                                      Icons.keyboard_arrow_down_rounded,
                                      size: 24,
                                      color: Colors.white.withValues(alpha: 0.85),
                                    ),
                                  ),
                                ),
                              ),
                              Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    width: 36,
                                    height: 4,
                                    margin: const EdgeInsets.only(bottom: 6),
                                    decoration: BoxDecoration(
                                      color: Colors.white.withValues(alpha: 0.45),
                                      borderRadius: BorderRadius.circular(2),
                                    ),
                                  ),
                                  Text(
                                    'Playing from ${widget.controller.displayContextTitle}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600,
                                      color: Colors.white.withValues(alpha: 0.92),
                                      shadows: const [Shadow(color: Colors.black54, blurRadius: 4)],
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                          const Spacer(),
                          // Title + Artist (left) and circular Star/Favorite + ... (right)
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      track?.title ?? 'No Song Playing',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 23,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: -0.45,
                                        color: theme.isLight ? theme.textPrimary : Colors.white,
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    if (track != null)
                                      ClickableArtistText(
                                        rawArtistString: track.artistName,
                                        style: TextStyle(
                                          fontSize: 16,
                                          fontWeight: FontWeight.w500,
                                          color: theme.isLight
                                              ? theme.textSecondary
                                              : Colors.white.withValues(alpha: 0.78),
                                        ),
                                        onArtistTap: (artist) {
                                          widget.onClose();
                                          widget.onOpenDetail?.call(
                                            Artist(id: '', name: artist, sourceProviderId: 'youtube'),
                                          );
                                        },
                                      )
                                    else
                                      Text(
                                        'ArgonMusic',
                                        style: TextStyle(fontSize: 16, color: theme.textSecondary),
                                      ),
                                  ],
                                ),
                              ),
                              if (track != null) ...[
                                const SizedBox(width: 10),
                                Container(
                                  width: 40,
                                  height: 40,
                                  decoration: BoxDecoration(
                                    color: Colors.white.withValues(alpha: 0.14),
                                    shape: BoxShape.circle,
                                  ),
                                  child: Center(
                                    child: HeartBurstButton(
                                      isLiked: widget.controller.isTrackLikedSync(track.id),
                                      size: 20,
                                      onToggle: () => widget.controller.toggleLikeTrack(track),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Container(
                                  width: 40,
                                  height: 40,
                                  decoration: BoxDecoration(
                                    color: Colors.white.withValues(alpha: 0.14),
                                    shape: BoxShape.circle,
                                  ),
                                  child: IconButton(
                                    padding: EdgeInsets.zero,
                                    icon: const Icon(Icons.more_horiz_rounded, color: Colors.white, size: 20),
                                    onPressed: () => _showMoreActionsSheet(context, track),
                                  ),
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 12),
                          // Live active synced lyric line preview (tap -> am-lyrics style view)
                          _buildLiveLyricPreview(theme, track),
                          const SizedBox(height: 8),
                          // Minimalist Pill Scrubber + elapsed / -remaining
                          RepaintBoundary(
                            child: ValueListenableBuilder<int>(
                              valueListenable: widget.controller.positionNotifier,
                              builder: (context, livePos, _) {
                                final durMs = widget.controller.durationMs;
                                final hasKnownDuration = durMs > 0;
                                final liveProgress = !hasKnownDuration
                                    ? 0.0
                                    : (livePos / durMs).clamp(0.0, 1.0);
                                final remMs = hasKnownDuration ? math.max(0, durMs - livePos) : 0;
                                return Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    HoverSeekSlider(
                                      progress: liveProgress,
                                      durationMs: durMs,
                                      isLiveOrUnknown: isLive && !hasKnownDuration,
                                      isBuffering: widget.controller.isBuffering,
                                      formatTime: _formatTime,
                                      onSeek: (val) {
                                        if (hasKnownDuration) {
                                          _seekAudioOrVideo((val * durMs).toInt());
                                        }
                                      },
                                    ),
                                    const SizedBox(height: 2),
                                    Row(
                                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                      children: [
                                        Text(
                                          _formatTime(hasKnownDuration ? livePos.clamp(0, durMs) : livePos),
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            fontFeatures: const [FontFeature.tabularFigures()],
                                            color: Colors.white.withValues(alpha: 0.68),
                                          ),
                                        ),
                                        Text(
                                          hasKnownDuration
                                              ? '-${_formatTime(remMs)}'
                                              : (isLive ? 'LIVE' : '--:--'),
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            fontFeatures: const [FontFeature.tabularFigures()],
                                            color: Colors.white.withValues(alpha: 0.68),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                );
                              },
                            ),
                          ),
                          const SizedBox(height: 16),
                          // Oversized Minimalist Transport Controls: <<   ||   >>
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                            children: [
                              PressableScale(
                                onPressed: widget.controller.previous,
                                child: const Padding(
                                  padding: EdgeInsets.all(10),
                                  child: Icon(Icons.fast_rewind_rounded, size: 38, color: Colors.white),
                                ),
                              ),
                              MorphingPlayPauseButton(
                                isPlaying: _isMediaPlayingNow,
                                size: 64,
                                iconSize: 38,
                                onTap: _togglePlayPauseOrVideo,
                              ),
                              PressableScale(
                                onPressed: widget.controller.next,
                                child: const Padding(
                                  padding: EdgeInsets.all(10),
                                  child: Icon(Icons.fast_forward_rounded, size: 38, color: Colors.white),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Opacity(
                            opacity: 0.72,
                            child: buildUtilityFooter(includeVisualizerToggle: true),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            );
          }

          final narrowArtSize = (math.min(constraints.maxWidth - 48, constraints.maxHeight * 0.42)).clamp(200.0, 380.0);

          return GestureDetector(
            behavior: HitTestBehavior.translucent,
            onVerticalDragUpdate: (details) {
              if (details.primaryDelta != null && details.primaryDelta! > 12) {
                _closeFullscreen();
              }
            },
            onVerticalDragEnd: (details) {
              final v = details.primaryVelocity;
              if (v != null) {
                if (v > 120) {
                  _closeFullscreen();
                } else if (v < -220) {
                  FullscreenLyricsScreen.show(context, widget.controller);
                }
              }
            },
            onHorizontalDragEnd: (details) {
              if (details.primaryVelocity != null) {
                if (details.primaryVelocity! < -220) {
                  widget.controller.next();
                } else if (details.primaryVelocity! > 220) {
                  widget.controller.previous();
                }
              }
            },
            child: Stack(
              children: [
                // Soft fluid ambient backdrop reacting organically to track transitions
                Positioned.fill(
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 700),
                    curve: Curves.easeOutCubic,
                    decoration: BoxDecoration(
                      gradient: RadialGradient(
                        center: isWideDesktop && !isFullStageMode
                            ? const Alignment(-0.28, -0.05)
                            : const Alignment(0.0, -0.30),
                        radius: isWideDesktop ? 1.35 : 1.45,
                        colors: [
                          theme.isLight
                              ? theme.accent.withValues(alpha: 0.12)
                              : Color.lerp(ambientColor, theme.accent, 0.35)!.withValues(alpha: 0.28),
                          theme.background.withValues(alpha: 0.92),
                        ],
                        stops: const [0.0, 0.92],
                      ),
                    ),
                  ),
                ),

                SafeArea(
                  child: isWideDesktop
                      ? Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: (constraints.maxWidth * 0.04).clamp(24.0, 64.0),
                            vertical: 16,
                          ),
                          child: Center(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 1360),
                              child: Column(
                                children: [
                                  buildTopBar(),
                                  Expanded(
                                    child: isFullStageMode
                                        ? Column(
                                            children: [
                                              const SizedBox(height: 10),
                                              Expanded(
                                                child: Center(
                                                  child: AnimatedSwitcher(
                                                    duration: AppSettings().reduceMotion
                                                        ? Duration.zero
                                                        : const Duration(milliseconds: 260),
                                                    child: buildCenterpiece(artSize: wideArtSize),
                                                  ),
                                                ),
                                              ),
                                              const SizedBox(height: 16),
                                              ConstrainedBox(
                                                constraints: const BoxConstraints(maxWidth: 760),
                                                child: Column(
                                                  mainAxisSize: MainAxisSize.min,
                                                  children: [
                                                    buildMetadataRow(isWide: false),
                                                    const SizedBox(height: 10),
                                                    buildScrubber(),
                                                    const SizedBox(height: 10),
                                                    buildTransportRow(isWide: true),
                                                    const SizedBox(height: 8),
                                                    buildUtilityFooter(includeVisualizerToggle: true),
                                                  ],
                                                ),
                                              ),
                                            ],
                                          )
                                        : Row(
                                            crossAxisAlignment: CrossAxisAlignment.center,
                                            children: [
                                              Expanded(
                                                flex: 11,
                                                child: Center(
                                                  child: AnimatedSwitcher(
                                                    duration: AppSettings().reduceMotion
                                                        ? Duration.zero
                                                        : const Duration(milliseconds: 260),
                                                    child: buildCenterpiece(
                                                      artSize: wideArtSize,
                                                      forceArtwork: true,
                                                    ),
                                                  ),
                                                ),
                                              ),
                                              SizedBox(
                                                width: (constraints.maxWidth * 0.04).clamp(28.0, 64.0),
                                              ),
                                              Expanded(
                                                flex: 10,
                                                child: Center(
                                                  child: ConstrainedBox(
                                                    constraints: const BoxConstraints(maxWidth: 520),
                                                    child: Column(
                                                      mainAxisAlignment: MainAxisAlignment.center,
                                                      mainAxisSize: _showLyrics
                                                          ? MainAxisSize.max
                                                          : MainAxisSize.min,
                                                      children: [
                                                        if (_showLyrics) ...[
                                                          Expanded(
                                                            child: SyncedLyricsView(
                                                              key: const ValueKey('min_wide_lyrics'),
                                                              controller: widget.controller,
                                                              isCompact: false,
                                                            ),
                                                          ),
                                                          const SizedBox(height: 16),
                                                        ],
                                                        buildMetadataRow(isWide: !_showLyrics),
                                                        SizedBox(height: _showLyrics ? 12 : 20),
                                                        buildScrubber(),
                                                        SizedBox(height: _showLyrics ? 12 : 22),
                                                        buildTransportRow(isWide: true),
                                                        SizedBox(height: _showLyrics ? 10 : 20),
                                                        buildUtilityFooter(includeVisualizerToggle: true),
                                                      ],
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        )
                      : Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 520),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
                              child: Column(
                                children: [
                                  buildTopBar(),
                                  const Spacer(flex: 1),
                                  Expanded(
                                    flex: 10,
                                    child: Center(
                                      child: AnimatedSwitcher(
                                        duration: AppSettings().reduceMotion
                                            ? Duration.zero
                                            : const Duration(milliseconds: 260),
                                        child: buildCenterpiece(artSize: narrowArtSize),
                                      ),
                                    ),
                                  ),
                                  const Spacer(flex: 1),
                                  buildMetadataRow(),
                                  const SizedBox(height: 16),
                                  buildScrubber(),
                                  const SizedBox(height: 18),
                                  buildTransportRow(),
                                  const SizedBox(height: 18),
                                  buildUtilityFooter(),
                                ],
                              ),
                            ),
                          ),
                        ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  /// Enhanced Cinematic Focus Mode: 12 Better Lyrics / ytm-rs themes,
  /// translucent cover art backdrop, Spinning Record vinyl, reCover full-bleed canvas,
  /// live synced lyrics stage, and instant theme picker.
  Widget _buildCinematicFocusNowPlaying(
    BuildContext context,
    Track? track,
    bool isLive,
    Color ambientColor,
    ArgonThemeData theme,
  ) {
    return CinematicModeStage(
      controller: widget.controller,
      track: track,
      ambientColor: ambientColor,
      theme: theme,
      isPlaying: _isMediaPlayingNow,
      controlsVisible: _cinematicControlsVisible,
      onRevealControls: _revealCinematicControls,
      onToggleControls: () {
        if (_cinematicControlsVisible) {
          setState(() => _cinematicControlsVisible = false);
          _cinematicHideTimer?.cancel();
        } else {
          _revealCinematicControls();
        }
      },
      onClose: widget.onClose,
      onTogglePlayPause: _togglePlayPauseOrVideo,
      onShare: track == null
          ? null
          : () => TrackShareDialog.show(context, track),
    );
  }
}
