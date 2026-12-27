import 'package:flutter/material.dart' hide RepeatMode;
import '../../core/settings/app_settings.dart';
import '../../core/theme/argon_theme.dart';
import '../../core/theme/argon_typography.dart';
import '../../core/widgets/argon_artwork.dart';
import '../../core/widgets/argon_motion_widgets.dart';
import '../../core/widgets/glass_container.dart';
import '../../domain/downloads/download_manager.dart';
import '../../domain/models/music_models.dart';
import '../../domain/audio_engine/spatial_audio_service.dart';
import '../../domain/listen_together/listen_together_service.dart';
import '../../domain/remote/phone_remote_service.dart';
import '../controllers/player_controller.dart';
import '../widgets/remote/phone_remote_sheet.dart';
import '../widgets/audio_engine/spatial_audio_sheet.dart';
import '../widgets/common/offline_badge.dart';
import '../widgets/common/quick_style_switcher.dart';
import '../widgets/player/audio_device_picker_sheet.dart';
import '../widgets/player/clickable_artist_text.dart';
import '../widgets/sleep/sleep_timer_modal.dart';
import '../widgets/player/mini_player_dialog.dart';
import '../widgets/player/track_context_menu.dart';
import '../widgets/settings/listen_together_modal.dart';
import '../screens/constellation_ambient_screen.dart';

class ArgonBottomPlayerBar extends StatelessWidget {
  final PlayerController controller;
  final VoidCallback onOpenSignalPath;
  final VoidCallback? onOpenFullscreen;
  final ValueChanged<dynamic>? onOpenDetail;

  const ArgonBottomPlayerBar({
    super.key,
    required this.controller,
    required this.onOpenSignalPath,
    this.onOpenFullscreen,
    this.onOpenDetail,
  });

  String _formatTime(int ms) {
    final totalSec = ms ~/ 1000;
    final min = totalSec ~/ 60;
    final sec = totalSec % 60;
    return "$min:${sec.toString().padLeft(2, '0')}";
  }

  @override
  Widget build(BuildContext context) {
    final track = controller.currentTrack;
    final isLive = controller.isLiveOrUnknownDuration;
    final err = controller.playbackError;
    final theme = ArgonTheme.of(context);
    final isMinimalBar = AppSettings().isMinimalistCompactBar;
    final isEditorial = AppSettings().editorialStudioMode;
    final isBlocky = AppSettings().blockyUiMode;
    final editorialBg = theme.surfaceCard;
    final editorialInk = theme.textPrimary;
    final editorialRule = theme.borderLight.withValues(alpha: 0.35);

    final innerContent = LayoutBuilder(
        builder: (context, barConstraints) {
          final barWidth = barConstraints.maxWidth;
          final isNarrow = barWidth < 840;
          final isCompact = barWidth < 680;
          final isUltraNarrow = barWidth < 520;

          final leftWidth = isUltraNarrow
              ? (barWidth * 0.30).clamp(130.0, 160.0)
              : (isCompact ? 175.0 : (isNarrow ? 220.0 : 270.0));

          return Row(
            children: [
              // Left: Track Info & Artwork
              SizedBox(
                width: leftWidth,
                child: Row(
                  children: [
                    // Artwork with tap to open full-screen
                    PressableScale(
                      onPressed: track != null ? onOpenFullscreen : null,
                      child: track != null
                          ? ArgonArtworkImage(
                              url: track.coverUrl,
                              width: isCompact ? 40 : 48,
                              height: isCompact ? 40 : 48,
                              targetResolution: 300,
                              borderRadius: BorderRadius.circular(8),
                              showGlassBorder: true,
                            )
                          : Container(
                              width: isCompact ? 40 : 48,
                              height: isCompact ? 40 : 48,
                              decoration: BoxDecoration(
                                color: theme.surfaceCard,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: theme.borderSubtle, width: 1),
                              ),
                              child: Icon(
                                Icons.graphic_eq_rounded,
                                color: theme.accent,
                                size: isCompact ? 18 : 22,
                              ),
                            ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: GestureDetector(
                        onTap: track != null ? onOpenFullscreen : null,
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    track?.title ?? "No Track Playing",
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontFamily: isEditorial
                                          ? 'Georgia'
                                          : ArgonTypography.fontFamily,
                                      fontSize: isEditorial
                                          ? (isCompact ? 13 : 14.5)
                                          : (isCompact ? 12 : 13),
                                      fontWeight: isEditorial
                                          ? FontWeight.w700
                                          : FontWeight.w600,
                                      color: isEditorial
                                          ? editorialInk
                                          : theme.textPrimary,
                                    ),
                                  ),
                                ),
                                if (track != null && controller.isPlaying) ...[
                                  const SizedBox(width: 6),
                                  MiniLiveSpectrumBars(
                                    isPlaying: controller.isPlaying,
                                    color: theme.accent,
                                  ),
                                ],
                                if (track != null)
                                  OfflineBadge(trackId: track.id),
                              ],
                            ),
                            const SizedBox(height: 2),
                            if (err != null)
                              Text(
                                "Playback failed: $err",
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontFamily: ArgonTypography.fontFamily,
                                  fontSize: 11,
                                  color: Color(0xFFEF4444),
                                  fontWeight: FontWeight.w600,
                                ),
                              )
                            else if (track != null)
                              ClickableArtistText(
                                rawArtistString: track.artistName,
                                style: TextStyle(
                                  fontFamily: ArgonTypography.fontFamily,
                                  fontSize: isCompact ? 10 : 11,
                                  color: theme.textSecondary,
                                ),
                                onArtistTap: (artist) {
                                  onOpenDetail?.call(Artist(id: '', name: artist, sourceProviderId: 'youtube'));
                                },
                              )
                            else
                              Text(
                                "Select a track to start",
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontFamily: ArgonTypography.fontFamily,
                                  fontSize: isCompact ? 10 : 11,
                                  color: theme.textSecondary,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    if (err != null)
                      IconButton(
                        icon: const Icon(Icons.refresh_rounded, size: 18, color: Colors.orangeAccent),
                        tooltip: "Retry track",
                        onPressed: controller.retryCurrentTrack,
                      ),
                    if (track != null && !isCompact) ...[
                      HeartBurstButton(
                        isLiked: controller.isTrackLikedSync(track.id),
                        size: 18,
                        onToggle: () => controller.toggleLikeTrack(track),
                      ),
                      IconButton(
                        icon: Icon(Icons.more_vert_rounded, size: 18, color: theme.textMuted),
                        tooltip: "Track options",
                        onPressed: () => TrackContextMenu.show(context, controller: controller, track: track),
                      ),
                    ],
                  ],
                ),
              ),

              // Center: Controls & Scrubber Slider with Hover Tooltip
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Buttons row
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        if (!isCompact)
                          PressableScale(
                            onPressed: controller.toggleShuffle,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 4),
                              child: Icon(
                                Icons.shuffle_rounded,
                                size: 18,
                                color: controller.isShuffle ? theme.accent : theme.textMuted,
                              ),
                            ),
                          ),
                        PressableScale(
                          onPressed: controller.previous,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 4),
                            child: Icon(Icons.skip_previous_rounded, size: 22, color: theme.textPrimary),
                          ),
                        ),
                        const SizedBox(width: 4),
                        MorphingPlayPauseButton(
                          isPlaying: controller.isPlaying,
                          size: 34,
                          iconSize: 18,
                          onTap: controller.togglePlayPause,
                        ),
                        const SizedBox(width: 4),
                        PressableScale(
                          onPressed: controller.next,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 4),
                            child: Icon(Icons.skip_next_rounded, size: 22, color: theme.textPrimary),
                          ),
                        ),
                        if (!isCompact)
                          Tooltip(
                            message: controller.repeatModeTooltip,
                            child: PressableScale(
                              onPressed: controller.toggleRepeat,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 4),
                                child: Icon(
                                  controller.repeatMode == RepeatMode.one
                                      ? Icons.repeat_one_rounded
                                      : Icons.repeat_rounded,
                                  size: 18,
                                  color: controller.isRepeat ? theme.accent : theme.textMuted,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                    // Scrubber row with Hover Tooltip (Isolated position updates via RepaintBoundary)
                    RepaintBoundary(
                      child: ValueListenableBuilder<int>(
                        valueListenable: controller.positionNotifier,
                        builder: (context, livePos, _) {
                          final hasKnownDuration = controller.durationMs > 0;
                          final liveProgress = !hasKnownDuration
                              ? 0.0
                              : (livePos / controller.durationMs).clamp(0.0, 1.0);
                          return Row(
                            children: [
                              Text(
                                _formatTime(livePos),
                                style: ArgonTypography.timecodeOf(context).copyWith(fontSize: 10.5),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: HoverSeekSlider(
                                  progress: liveProgress,
                                  durationMs: controller.durationMs,
                                  isLiveOrUnknown: isLive && !hasKnownDuration,
                                  isBuffering: controller.isBuffering,
                                  formatTime: _formatTime,
                                  onSeek: (val) {
                                    if (hasKnownDuration) {
                                      final seekTarget = (val * controller.durationMs).toInt();
                                      controller.seek(seekTarget);
                                    }
                                  },
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                track == null
                                    ? "0:00"
                                    : (hasKnownDuration ? _formatTime(controller.durationMs) : (isLive ? "LIVE" : "--:--")),
                                style: ArgonTypography.timecodeOf(context).copyWith(
                                  fontSize: 10.5,
                                  color: isLive ? theme.accent : theme.textMuted,
                                  fontWeight: isLive ? FontWeight.w700 : FontWeight.w500,
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),

              // Right: Quality Badge, Volume, Queue Toggle, Fullscreen Toggle
              Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  // Bottom bar Signal Path chip removed in v3.0 (available in Fullscreen Now Playing & Settings)
                  if (!isUltraNarrow && !isMinimalBar) ...[
                    if (SpatialAudioService.instance.settings.isEnabled &&
                        SpatialAudioService.instance.settings.mode.isSignatureProfile) ...[
                      const SizedBox(width: 4),
                      InkWell(
                        borderRadius: BorderRadius.circular(4),
                        onTap: () => SpatialAudioSheet.show(context, controller: controller),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2.5),
                          decoration: BoxDecoration(
                            color: Colors.black,
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(color: Colors.white30, width: 0.8),
                          ),
                          child: Text(
                            SpatialAudioService.instance.settings.mode.shortLabel.toUpperCase(),
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 9,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 0.8,
                            ),
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(width: 4),
                  ],
                  // Audio Output Device Switcher (Live or Between Songs)
                  if (!isUltraNarrow)
                    Tooltip(
                      message: controller.pendingAudioDeviceId.isNotEmpty
                          ? 'Audio Output: ${controller.activeAudioDeviceName} (Switch queued for next song)'
                          : 'Audio Output: ${controller.activeAudioDeviceName} (Click to switch)',
                      child: PressableScale(
                        onPressed: () => AudioOutputDeviceSheet.show(
                          context,
                          controller: controller,
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                          child: Stack(
                            clipBehavior: Clip.none,
                            children: [
                              Icon(
                                Icons.speaker_group_rounded,
                                size: 18,
                                color: controller.pendingAudioDeviceId.isNotEmpty
                                    ? theme.warning
                                    : (controller.selectedAudioDeviceId != 'default'
                                        ? theme.accent
                                        : theme.textSecondary),
                              ),
                              if (controller.pendingAudioDeviceId.isNotEmpty)
                                Positioned(
                                  right: -2,
                                  top: -2,
                                  child: Container(
                                    width: 6,
                                    height: 6,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: theme.warning,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  // Volume Waveform Indicator + Slider (hidden on compact widths to prevent flex overflow)
                  if (!isCompact) ...[
                    VolumeWaveformIndicator(
                      volume: controller.volume,
                      isPlaying: controller.isPlaying,
                      color: theme.themeId == 'royal_aurum'
                          ? theme.accent
                          : (theme.themeId == 'argon_festive'
                              ? theme.secondaryAccent
                              : theme.accent),
                      onTap: () {
                        if (controller.volume > 0.01) {
                          controller.setVolume(0.0);
                        } else {
                          controller.setVolume(0.8);
                        }
                      },
                    ),
                    SizedBox(
                      key: const Key('bottom_bar_volume_slider'),
                      width: isNarrow ? 96 : 138,
                      child: SliderTheme(
                        data: SliderTheme.of(context).copyWith(
                          trackHeight: 5.5,
                          thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7.5),
                          overlayShape: const RoundSliderOverlayShape(overlayRadius: 15),
                          activeTrackColor: theme.themeId == 'argon_festive'
                              ? const Color(0xFFE5394F)
                              : theme.themeId == 'royal_aurum'
                                  ? theme.accent
                                  : theme.textPrimary,
                          inactiveTrackColor: theme.themeId == 'royal_aurum'
                              ? const Color(0x559E1C3F)
                              : theme.sliderInactiveTrack,
                          thumbColor: theme.themeId == 'argon_festive'
                              ? Colors.white
                              : theme.themeId == 'royal_aurum'
                                  ? const Color(0xFFF6E3AC)
                                  : theme.textPrimary,
                        ),
                        child: Slider(
                          value: controller.volume,
                          onChanged: controller.setVolume,
                        ),
                      ),
                    ),
                  ],
                  // Toggle Right Queue / Now Playing Panel
                  if (!isNarrow)
                    PressableScale(
                      onPressed: controller.toggleRightPanel,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                        child: Icon(
                          controller.isRightPanelOpen
                              ? Icons.view_sidebar_rounded
                              : Icons.view_sidebar_outlined,
                          size: 18,
                          color: controller.isRightPanelOpen ? theme.accent : theme.textSecondary,
                        ),
                      ),
                    ),
                  // Sleep Timer Button
                  if (!isCompact && !isMinimalBar)
                    PressableScale(
                      onPressed: () => showSleepTimerModal(context, controller),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                        child: Stack(
                          children: [
                            Icon(
                              controller.sleepTimer.isActive ? Icons.bedtime_rounded : Icons.bedtime_outlined,
                              size: 18,
                              color: controller.sleepTimer.isActive ? theme.accent : theme.textSecondary,
                            ),
                            if (controller.sleepTimer.isActive)
                              Positioned(
                                right: 0,
                                top: 0,
                                child: Container(
                                  width: 6,
                                  height: 6,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: theme.accent,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  // Listen Together Button
                  if (!isCompact && !isMinimalBar)
                    ListenableBuilder(
                      listenable: ListenTogetherService(),
                      builder: (context, _) {
                        final ltActive = ListenTogetherService().isSessionActive;
                        return Tooltip(
                          message: ltActive
                              ? "Listen Together (${ListenTogetherService().roomCode ?? 'Active'})"
                              : "Listen Together",
                          child: PressableScale(
                            onPressed: () => showListenTogetherModal(context, controller),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                              child: Icon(
                                ltActive ? Icons.group_work_rounded : Icons.group_work_outlined,
                                size: 18,
                                color: ltActive ? theme.accent : theme.textSecondary,
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  // E2E Encrypted Anywhere Phone Remote Button
                  if (!isCompact && !isMinimalBar)
                    ListenableBuilder(
                      listenable: PhoneRemoteService.instance,
                      builder: (context, _) {
                        final pr = PhoneRemoteService.instance;
                        final active = pr.isHostActive || pr.isClientApproved;
                        return Tooltip(
                          message: active
                              ? 'Phone Remote (${pr.approvedDeviceCount} connected · E2E)'
                              : 'Phone Remote (Scan QR · Any Network · E2E)',
                          child: PressableScale(
                            onPressed: () => PhoneRemoteSheet.show(
                              context,
                              controller: controller,
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                              child: Icon(
                                Icons.phonelink_rounded,
                                size: 18,
                                color: active ? theme.accent : theme.textSecondary,
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  // Mini Player Button
                  if (!isCompact)
                    PressableScale(
                      onPressed: () => showMiniPlayerDialog(context, controller),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                        child: Icon(
                          Icons.picture_in_picture_alt_rounded,
                          size: 18,
                          color: theme.textSecondary,
                        ),
                      ),
                    ),
                  // Download for Offline Button
                  if (track != null && !isMinimalBar)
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
                          tooltip = "Downloaded for offline playback (click to manage)";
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
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                              child: Icon(icon, size: 18, color: iconColor),
                            ),
                          ),
                        );
                      },
                    ),
                  // Constellation Ambient Display Button
                  if (!isCompact)
                    Tooltip(
                      message: "Constellation Ambient Display",
                      child: PressableScale(
                        key: const Key('constellation_ambient_button'),
                        onPressed: () =>
                            ConstellationAmbientScreen.show(context, controller),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 4, vertical: 4),
                          child: Icon(
                            Icons.track_changes_rounded,
                            size: 18,
                            color: theme.textSecondary,
                          ),
                        ),
                      ),
                    ),
                  // Fullscreen Now Playing Button
                  if (onOpenFullscreen != null)
                    PressableScale(
                      onPressed: track != null ? onOpenFullscreen : null,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                        child: Icon(
                          Icons.fullscreen_rounded,
                          size: 20,
                          color: track != null ? theme.textSecondary : theme.textSecondary.withValues(alpha: 0.3),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          );
        },
      );

    if (isEditorial) {
      final tint = ArtworkColorExtractor.peekCached(track?.coverUrl);
      final studioBarBg = tint != null
          ? (Color.lerp(editorialBg, tint, theme.isLight ? 0.04 : 0.07) ?? editorialBg)
          : editorialBg;
      return Container(
        key: const Key('editorial_studio_bottom_bar'),
        margin: EdgeInsets.zero,
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 7),
        decoration: BoxDecoration(
          color: studioBarBg,
          border: Border(
            top: BorderSide(
              color: editorialRule.withValues(alpha: theme.isLight ? 0.55 : 0.45),
              width: 0.8,
            ),
          ),
        ),
        child: innerContent,
      );
    }

    if (isBlocky) {
      final albumTint = ArtworkColorExtractor.peekCached(track?.coverUrl) ??
          ArtworkColorExtractor.latestExtractedColor ??
          const Color(0xFFFA2D48);
      final appleGlow = Color.lerp(albumTint, const Color(0xFFFA2D48), 0.40)!;
      return Container(
        key: const Key('blocky_bottom_bar'),
        margin: const EdgeInsets.fromLTRB(14, 0, 14, 12),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: theme.isLight
                ? [
                    Color.lerp(Colors.white, appleGlow, 0.12)!.withValues(alpha: 0.94),
                    Color.lerp(const Color(0xFFF6F2F4), appleGlow, 0.08)!.withValues(alpha: 0.92),
                  ]
                : [
                    Color.lerp(const Color(0xFF1D1F2A), appleGlow, 0.24)!.withValues(alpha: 0.92),
                    Color.lerp(const Color(0xFF12131B), appleGlow, 0.14)!.withValues(alpha: 0.95),
                  ],
          ),
          borderRadius: BorderRadius.circular(24),
          border: Border.all(
            color: appleGlow.withValues(alpha: theme.isLight ? 0.30 : 0.36),
            width: 1.1,
          ),
          boxShadow: [
            BoxShadow(
              color: theme.isLight
                  ? appleGlow.withValues(alpha: 0.14)
                  : Colors.black.withValues(alpha: 0.50),
              blurRadius: 24,
              spreadRadius: -3,
              offset: const Offset(0, 8),
            ),
            if (!theme.isLight)
              BoxShadow(
                color: appleGlow.withValues(alpha: 0.18),
                blurRadius: 18,
                spreadRadius: -5,
                offset: const Offset(0, 2),
              ),
          ],
        ),
        child: innerContent,
      );
    }

    if (isMinimalBar) {
      return Container(
        key: const Key('minimalist_bottom_bar'),
        margin: const EdgeInsets.fromLTRB(12, 0, 12, 10),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        decoration: BoxDecoration(
          color: theme.surfaceCard.withValues(alpha: theme.isLight ? 0.94 : 0.84),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: theme.textPrimary.withValues(alpha: theme.isLight ? 0.09 : 0.10),
            width: 0.8,
          ),
        ),
        child: innerContent,
      );
    }

    return GlassContainer(
      // Specular gradient glass bar (0 MB offscreen GPU framebuffer snapshots)
      useBackdropFilter: false,
      blurSigma: 16.0,
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      borderRadius: ArgonRadii.radiusXl,
      child: innerContent,
    );
  }
}
