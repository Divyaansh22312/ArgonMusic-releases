import 'package:flutter/material.dart';

import '../../../core/theme/argon_theme.dart';
import '../../../core/theme/argon_typography.dart';
import '../../../core/widgets/argon_artwork.dart';
import '../../../core/widgets/argon_liquid_glass.dart';
import '../../../core/widgets/argon_motion_widgets.dart';
import '../../../domain/models/music_models.dart';
import '../../controllers/player_controller.dart';
import '../../screens/history_screen.dart';
import '../common/argon_scrollable_shelf.dart';
import '../player/track_context_menu.dart';

class PreviouslyListenedSection extends StatefulWidget {
  final PlayerController controller;
  final VoidCallback? onShowAll;

  const PreviouslyListenedSection({
    super.key,
    required this.controller,
    this.onShowAll,
  });

  @override
  State<PreviouslyListenedSection> createState() => _PreviouslyListenedSectionState();
}

class _PreviouslyListenedSectionState extends State<PreviouslyListenedSection> {
  List<Track> _tracks = [];

  @override
  void initState() {
    super.initState();
    _loadTracks();
  }

  Future<void> _loadTracks() async {
    try {
      final tracks = await widget.controller.getPreviouslyListenedTracks(limit: 20);
      if (mounted) {
        setState(() {
          _tracks = tracks;
        });
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: widget.controller.historyRevisionNotifier,
      builder: (context, _, child) {
        return FutureBuilder<List<Track>>(
          future: widget.controller.getPreviouslyListenedTracks(limit: 20),
          initialData: _tracks.isNotEmpty ? _tracks : null,
          builder: (context, snapshot) {
            final tracks = snapshot.data ?? _tracks;
            final hasHistory = tracks.isNotEmpty;
            final theme = ArgonTheme.of(context);

            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                // Header with "Show all" link
                LayoutBuilder(
                  builder: (context, headerConstraints) {
                    final showAllAction = hasHistory && headerConstraints.maxWidth >= 210;
                    return Row(
                      children: [
                        Expanded(
                          child: Text(
                            "Previously listened",
                            style: ArgonTypography.sectionTitleOf(context),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (showAllAction)
                          TextButton.icon(
                            key: const Key('previously_listened_show_all'),
                            onPressed: () {
                              if (widget.onShowAll != null) {
                                widget.onShowAll!();
                              } else {
                                Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) => HistoryScreen(controller: widget.controller),
                                  ),
                                );
                              }
                            },
                            icon: Icon(Icons.chevron_right_rounded, size: 16, color: theme.accent),
                            label: Text(
                              "Show all",
                              style: TextStyle(
                                color: theme.accent,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 14),

                if (!hasHistory) ...[
                  // Empty state when no history exists
                  _buildEmptyState(context),
                ] else ...[
                  // Horizontally paged columns with snap scrolling
                  _buildPagedColumns(tracks),
                ],
              ],
            );
          },
        );
      },
    );
  }

  Widget _buildEmptyState(BuildContext context) {
    final theme = ArgonTheme.of(context);
    return ArgonLiquidGlassSurface(
      borderRadius: BorderRadius.circular(12),
      child: Container(
        key: const Key('previously_listened_empty_state'),
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 22),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: theme.textPrimary.withValues(alpha: 0.06),
                shape: BoxShape.circle,
              ),
              child: Icon(Icons.history_rounded, size: 24, color: theme.textMuted),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    "Play something and it will show up here",
                    style: TextStyle(
                      color: theme.textPrimary,
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    "Your recent listens from local files and streaming will be kept here.",
                    style: TextStyle(color: theme.textSecondary, fontSize: 11),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPagedColumns(List<Track> tracks) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isMobile = constraints.maxWidth < 650;
        final rowsPerColumn = isMobile ? 3 : 4;
        final rowHeight = 52.0;
        final rowGap = 8.0;
        final totalHeight = (rowsPerColumn * rowHeight) + ((rowsPerColumn - 1) * rowGap);

        // Chunk tracks into columns of rowsPerColumn items
        final List<List<Track>> columns = [];
        for (int i = 0; i < tracks.length; i += rowsPerColumn) {
          final end = (i + rowsPerColumn < tracks.length) ? i + rowsPerColumn : tracks.length;
          columns.add(tracks.sublist(i, end));
        }

        final viewportFraction = isMobile
            ? 0.88
            : (constraints.maxWidth > 1100 ? 0.32 : 0.46);

        final pageController = PageController(viewportFraction: viewportFraction);
        return ArgonScrollableShelf(
          height: totalHeight,
          pageController: pageController,
          child: PageView.builder(
            key: const Key('previously_listened_paged_view'),
            controller: pageController,
            padEnds: false,
            physics: const BouncingScrollPhysics(),
            itemCount: columns.length,
            itemBuilder: (context, colIndex) {
              final columnTracks = columns[colIndex];
              return Padding(
                padding: const EdgeInsets.only(right: 12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: columnTracks.map((track) {
                    return Padding(
                      padding: EdgeInsets.only(bottom: track == columnTracks.last ? 0 : rowGap),
                      child: _CompactHistoryRow(
                        track: track,
                        controller: widget.controller,
                        height: rowHeight,
                      ),
                    );
                  }).toList(),
                ),
              );
            },
          ),
        );
      },
    );
  }
}

class _CompactHistoryRow extends StatefulWidget {
  final Track track;
  final PlayerController controller;
  final double height;

  const _CompactHistoryRow({
    required this.track,
    required this.controller,
    required this.height,
  });

  @override
  State<_CompactHistoryRow> createState() => _CompactHistoryRowState();
}

class _CompactHistoryRowState extends State<_CompactHistoryRow> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final theme = ArgonTheme.of(context);
        final isCurrentTrack = widget.controller.currentTrack?.id == widget.track.id;
        final isPlaying = isCurrentTrack && widget.controller.isPlaying;

        return MouseRegion(
          onEnter: (_) => setState(() => _isHovered = true),
          onExit: (_) => setState(() => _isHovered = false),
          child: GestureDetector(
            onTap: () => widget.controller.playTrackItem(widget.track),
            child: ArgonLiquidGlassSurface(
              borderRadius: BorderRadius.circular(8),
              padding: EdgeInsets.zero,
              color: isCurrentTrack
                  ? theme.accent.withValues(alpha: 0.12)
                  : (_isHovered
                      ? theme.textPrimary.withValues(alpha: 0.08)
                      : (theme.isLight ? theme.surfaceCard : Colors.white.withValues(alpha: 0.03))),
              child: SizedBox(
                height: widget.height,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: LayoutBuilder(
                    builder: (context, tileConstraints) {
                      if (tileConstraints.maxWidth < 80) {
                        return const SizedBox.shrink();
                      }
                      final showMore = tileConstraints.maxWidth >= 140;
                      return Row(
                    children: [
                      // Small sharp artwork with hover play overlay or equalizer bars
                      Stack(
                        alignment: Alignment.center,
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(6),
                            child: SizedBox(
                              width: 38,
                              height: 38,
                              child: widget.track.coverUrl != null && widget.track.coverUrl!.isNotEmpty
                                  ? ArgonArtworkImage(
                                      url: widget.track.coverUrl!,
                                      width: 38,
                                      height: 38,
                                      fit: BoxFit.cover,
                                    )
                                  : Container(
                                      color: theme.textPrimary.withValues(alpha: 0.06),
                                      child: Icon(Icons.music_note_rounded, size: 20, color: theme.textMuted),
                                    ),
                            ),
                          ),
                          if (isPlaying)
                            Container(
                              width: 38,
                              height: 38,
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.6),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Center(
                                child: EqualizerBars(
                                  isPlaying: true,
                                  height: 14,
                                  color: theme.isLight ? Colors.white : theme.accent,
                                ),
                              ),
                            )
                          else if (_isHovered)
                            Container(
                              width: 38,
                              height: 38,
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.5),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: const Center(
                                child: Icon(Icons.play_arrow_rounded, color: Colors.white, size: 22),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(width: 10),

                      // Track Title & Artist
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              widget.track.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: isCurrentTrack ? theme.accent : theme.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              widget.track.artistName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11,
                                color: theme.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),

                      if (showMore)
                        // Overflow Menu Action
                        IconButton(
                          icon: Icon(Icons.more_vert_rounded, size: 18, color: theme.textMuted),
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                          onPressed: () {
                            TrackContextMenu.show(
                              context,
                              controller: widget.controller,
                              track: widget.track,
                              onRemoveFromHistory: () => widget.controller.removeTrackFromHistory(widget.track.id),
                            );
                          },
                        ),
                    ],
                  );
                    },
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
