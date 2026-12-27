import 'package:flutter/material.dart';
import '../../core/settings/app_settings.dart';
import '../../core/theme/argon_theme.dart';
import '../../core/theme/argon_typography.dart';
import '../../core/widgets/argon_artwork.dart';
import '../../core/widgets/argon_motion_widgets.dart';
import '../../core/widgets/glass_container.dart';
import '../../domain/models/music_models.dart';
import '../controllers/player_controller.dart';
import '../screens/fullscreen_lyrics_screen.dart';
import '../widgets/common/offline_badge.dart';
import '../widgets/lyrics/synced_lyrics_view.dart';
import '../widgets/player/clickable_artist_text.dart';
import '../widgets/sleep/sleep_timer_modal.dart';

class ArgonRightPanel extends StatefulWidget {
  final PlayerController controller;
  final VoidCallback onOpenSignalPath;

  const ArgonRightPanel({
    super.key,
    required this.controller,
    required this.onOpenSignalPath,
  });

  @override
  State<ArgonRightPanel> createState() => _ArgonRightPanelState();
}

class _ArgonRightPanelState extends State<ArgonRightPanel> {
  bool _showLyrics = false;

  @override
  void initState() {
    super.initState();
    widget.controller.toggleLyricsPanelRequestNotifier.addListener(_onToggleLyricsRequested);
  }

  @override
  void dispose() {
    widget.controller.toggleLyricsPanelRequestNotifier.removeListener(_onToggleLyricsRequested);
    super.dispose();
  }

  void _onToggleLyricsRequested() {
    if (!mounted) return;
    setState(() => _showLyrics = !_showLyrics);
  }

  @override
  Widget build(BuildContext context) {
    final track = widget.controller.currentTrack;
    final theme = ArgonTheme.of(context);

    return GlassContainer(
      margin: const EdgeInsets.fromLTRB(0, 12, 12, 12),
      padding: const EdgeInsets.all(16),
      borderRadius: ArgonRadii.radiusXl,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      widget.controller.playbackContext.typeLabel,
                      style: TextStyle(
                        fontFamily: ArgonTypography.fontFamily,
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1.2,
                        color: theme.textMuted,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      widget.controller.displayContextTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: ArgonTypography.fontFamily,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: theme.textPrimary,
                      ),
                    ),
                  ],
                ),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    icon: Icon(
                      _showLyrics ? Icons.lyrics_rounded : Icons.lyrics_outlined,
                      size: 20,
                      color: _showLyrics ? theme.accent : theme.textSecondary,
                    ),
                    onPressed: () {
                      if (AppSettings().openLyricsInFullscreenByDefault) {
                        FullscreenLyricsScreen.show(context, widget.controller);
                      } else {
                        setState(() => _showLyrics = !_showLyrics);
                      }
                    },
                    tooltip: _showLyrics ? "Hide Lyrics" : "Show Lyrics",
                  ),
                  IconButton(
                    key: const Key('right_panel_fullscreen_lyrics_button'),
                    icon: Icon(
                      Icons.open_in_full_rounded,
                      size: 18,
                      color: theme.accent,
                    ),
                    onPressed: () => FullscreenLyricsScreen.show(context, widget.controller),
                    tooltip: "Fullscreen Lyrics (L)",
                  ),
                  IconButton(
                    icon: Icon(
                      widget.controller.sleepTimer.isActive ? Icons.bedtime_rounded : Icons.bedtime_outlined,
                      size: 20,
                      color: widget.controller.sleepTimer.isActive ? theme.accent : theme.textSecondary,
                    ),
                    onPressed: () => showSleepTimerModal(context, widget.controller),
                    tooltip: "Sleep Timer",
                  ),
                  IconButton(
                    icon: Icon(Icons.close_rounded, size: 18, color: theme.textSecondary),
                    onPressed: widget.controller.toggleRightPanel,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Large Hero Artwork (when lyrics mode is off)
          if (!_showLyrics) ...[
            Center(
              child: ArgonArtworkImage(
                url: track?.coverUrl,
                width: 200,
                height: 200,
                borderRadius: ArgonRadii.radiusLg,
                showDepthShadow: true,
                showGlassBorder: true,
              ),
            ),
            const SizedBox(height: 14),
          ],

          // Title & Artist with Like Button (Elevated prominence for active track)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: theme.accent.withValues(alpha: theme.isLight ? 0.08 : 0.11),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: theme.accent.withValues(alpha: 0.28)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (track != null)
                        Row(
                          children: [
                            Container(
                              width: 7,
                              height: 7,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: track.isLossless
                                    ? const Color(0xFF34D399)
                                    : theme.accent,
                                boxShadow: [
                                  BoxShadow(
                                    color: (track.isLossless
                                            ? const Color(0xFF34D399)
                                            : theme.accent)
                                        .withValues(alpha: 0.55),
                                    blurRadius: 6,
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                track.isLossless ? 'NOW PLAYING · LOSSLESS' : 'NOW PLAYING',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontFamily: ArgonTypography.fontFamily,
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 1.0,
                                  color: track.isLossless
                                      ? const Color(0xFF34D399)
                                      : theme.accent,
                                ),
                              ),
                            ),
                          ],
                        ),
                      const SizedBox(height: 3),
                      Text(
                        track?.title ?? "No Song Selected",
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: ArgonTypography.fontFamily,
                          fontSize: 16.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.35,
                          color: theme.textPrimary,
                        ),
                      ),
                      if (track?.artistName != null && track!.artistName.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        ClickableArtistText(
                          rawArtistString: track.artistName,
                          style: TextStyle(
                            fontFamily: ArgonTypography.fontFamily,
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                            color: theme.textPrimary.withValues(alpha: 0.78),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (track != null)
                  HeartBurstButton(
                    isLiked: widget.controller.isTrackLikedSync(track.id),
                    size: 20,
                    onToggle: () => widget.controller.toggleLikeTrack(track),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // Either Lyrics or Queue with Drag-to-Reorder
          if (_showLyrics)
            Expanded(
              child: Container(
                decoration: BoxDecoration(
                  color: theme.isLight ? Colors.black.withValues(alpha: 0.04) : Colors.black.withValues(alpha: 0.3),
                  borderRadius: ArgonRadii.radiusLg,
                  border: Border.all(color: theme.borderSubtle),
                ),
                child: ClipRRect(
                  borderRadius: ArgonRadii.radiusLg,
                  child: SyncedLyricsView(
                    controller: widget.controller,
                    isCompact: true,
                  ),
                ),
              ),
            )
          else ...[
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text.rich(
                    TextSpan(
                      text: "Next in Queue",
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.2,
                        color: theme.textPrimary,
                      ),
                      children: [
                        TextSpan(
                          text: " (${widget.controller.queue.length})",
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.normal,
                            color: theme.textMuted,
                          ),
                        ),
                      ],
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text("Autoplay", style: TextStyle(fontSize: 10, color: theme.textMuted)),
                    const SizedBox(width: 4),
                    SizedBox(
                      height: 20,
                      width: 34,
                      child: FittedBox(
                        fit: BoxFit.contain,
                        child: Switch(
                          value: AppSettings().autoplay,
                          activeThumbColor: theme.playButtonForeground,
                          activeTrackColor: theme.accent,
                          onChanged: (val) {
                            AppSettings().setAutoplay(val);
                            setState(() {});
                          },
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    if (widget.controller.queue.isNotEmpty)
                      TextButton(
                        onPressed: widget.controller.clearQueue,
                        style: TextButton.styleFrom(
                          padding: EdgeInsets.zero,
                          minimumSize: const Size(36, 20),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        child: Text("Clear", style: TextStyle(fontSize: 11, color: theme.textMuted)),
                      ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 6),

            Expanded(
              child: widget.controller.queue.isEmpty
                  ? Center(
                      child: Text(
                        "Queue is empty\nPlay a song to start queue",
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 12, color: theme.textMuted),
                      ),
                    )
                  : ReorderableListView.builder(
                      itemCount: widget.controller.queue.length,
                      onReorder: widget.controller.reorderQueue,
                      buildDefaultDragHandles: false,
                      proxyDecorator: (child, index, animation) =>
                          buildFluidQueueProxyDecorator(child, index, animation, theme),
                      itemBuilder: (context, idx) {
                        final qTrack = widget.controller.queue[idx];
                        final isCurrent = idx == widget.controller.queueIndex;

                        String getSectionTitle(int i) {
                          if (i == widget.controller.queueIndex) return "Now playing";
                          if (i < widget.controller.queueIndex) return "History";
                          final t = widget.controller.queue[i];
                          if (widget.controller.isUserQueued(t.id)) return "Next in queue";
                          if (widget.controller.isAutoplay(t.id)) return "Autoplay";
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
                          key: ValueKey("queue_col_${qTrack.id}_$idx"),
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (showSectionHeader)
                              Padding(
                                padding: const EdgeInsets.fromLTRB(4, 12, 4, 6),
                                child: Row(
                                  children: [
                                    Text(
                                      currentSection.toUpperCase(),
                                      style: TextStyle(
                                        fontSize: 10,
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
                            Container(
                              margin: const EdgeInsets.symmetric(vertical: 3),
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                              decoration: BoxDecoration(
                                color: isCurrent
                                    ? theme.accent.withValues(alpha: theme.isLight ? 0.14 : 0.18)
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(10),
                                border: isCurrent
                                    ? Border(
                                        left: BorderSide(color: theme.accent, width: 3),
                                      )
                                    : null,
                              ),
                              child: Row(
                                children: [
                                  SizedBox(
                                    width: 22,
                                    child: isCurrent
                                        ? EqualizerBars(
                                            isPlaying: widget.controller.isPlaying,
                                            height: 12,
                                            barWidth: 2.2,
                                            color: theme.accent,
                                          )
                                        : Text(
                                            "${idx + 1}",
                                            style: TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w700,
                                              color: theme.textSecondary,
                                            ),
                                          ),
                                  ),
                                  const SizedBox(width: 8),
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(6),
                                    child: ArgonArtworkImage(
                                      url: qTrack.coverUrl,
                                      width: 34,
                                      height: 34,
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: InkWell(
                                      onTap: () => widget.controller.playQueue(widget.controller.queue, startIndex: idx),
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            children: [
                                              Flexible(
                                                child: Text(
                                                  qTrack.title,
                                                  maxLines: 1,
                                                  overflow: TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                    fontFamily: ArgonTypography.fontFamily,
                                                    fontSize: isCurrent ? 14 : 13.5,
                                                    fontWeight: isCurrent ? FontWeight.w800 : FontWeight.w600,
                                                    color: isCurrent ? theme.accent : theme.textPrimary,
                                                  ),
                                                ),
                                              ),
                                              OfflineBadge(trackId: qTrack.id),
                                            ],
                                          ),
                                          const SizedBox(height: 1.5),
                                          Text(
                                            qTrack.artistName,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontFamily: ArgonTypography.fontFamily,
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w500,
                                              color: isCurrent
                                                  ? theme.textPrimary.withValues(alpha: 0.85)
                                                  : theme.textPrimary.withValues(alpha: 0.70),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    qTrack.formattedDuration,
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      color: theme.textSecondary,
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  IconButton(
                                    icon: Icon(Icons.remove_circle_outline_rounded, size: 14, color: theme.textMuted),
                                    onPressed: () => widget.controller.removeFromQueue(idx),
                                    padding: EdgeInsets.zero,
                                    constraints: const BoxConstraints(),
                                    tooltip: "Remove from queue",
                                  ),
                                  const SizedBox(width: 6),
                                  ReorderableDragStartListener(
                                    index: idx,
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                                      child: Icon(Icons.drag_handle_rounded, size: 16, color: theme.textMuted),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        );
                      },
                    ),
            ),
          ],
        ],
      ),
    );
  }
}
