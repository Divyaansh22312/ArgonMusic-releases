import 'package:flutter/material.dart';

import '../../core/database/app_database.dart';
import '../../core/theme/argon_theme.dart';
import '../../core/theme/argon_typography.dart';
import '../../core/widgets/argon_artwork.dart';
import '../../core/widgets/argon_liquid_glass.dart';
import '../../core/widgets/argon_motion_widgets.dart';
import '../../domain/models/music_models.dart';
import '../controllers/player_controller.dart';
import '../widgets/history/where_did_i_hear_this_sheet.dart';
import '../widgets/common/argon_flow_header.dart';
import '../widgets/common/swipeable_track_row.dart';
import '../widgets/player/track_context_menu.dart';

class HistoryScreen extends StatefulWidget {
  final PlayerController controller;

  const HistoryScreen({super.key, required this.controller});

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  ArgonThemeData get theme => ArgonTheme.of(context);
  final TextEditingController _searchController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final ValueNotifier<double> _scrollOffset = ValueNotifier<double>(0.0);
  String _searchQuery = '';
  List<ListeningEvent> _events = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(() {
      if (_scrollController.hasClients) {
        _scrollOffset.value = _scrollController.offset;
      }
    });
    _loadEvents();
    _searchController.addListener(() {
      setState(() {
        _searchQuery = _searchController.text.trim().toLowerCase();
      });
    });
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _scrollOffset.dispose();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadEvents() async {
    try {
      final events = await widget.controller.database.getDeduplicatedListeningHistory(limit: 200);
      if (mounted) {
        setState(() {
          _events = events;
          _isLoading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _confirmClearHistory() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: theme.surfaceElevated,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text("Clear Listening History?", style: TextStyle(color: theme.textPrimary, fontWeight: FontWeight.bold)),
        content: Text(
          "This will delete all recorded listening history on this device. This cannot be undone.",
          style: TextStyle(color: theme.textSecondary, fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text("Cancel", style: TextStyle(color: theme.textMuted)),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text("Clear All"),
          ),
        ],
      ),
    );

    if (confirmed == true && mounted) {
      await widget.controller.clearListeningHistory();
      await _loadEvents();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("Listening history cleared")),
        );
      }
    }
  }

  Future<void> _removeTrack(String trackId, String title) async {
    await widget.controller.removeTrackFromHistory(trackId);
    await _loadEvents();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Removed "$title" from history')),
      );
    }
  }

  String _formatTimeAgo(DateTime dt) {
    final diff = DateTime.now().difference(dt);
    if (diff.inMinutes < 1) return "Just now";
    if (diff.inHours < 1) return "${diff.inMinutes}m ago";
    if (diff.inDays < 1) return "${diff.inHours}h ago";
    if (diff.inDays < 7) return "${diff.inDays}d ago";
    return "${dt.day}/${dt.month}/${dt.year}";
  }

  @override
  Widget build(BuildContext context) {
    // Filter events by search query
    final filtered = _events.where((e) {
      if (_searchQuery.isEmpty) return true;
      return e.title.toLowerCase().contains(_searchQuery) ||
          e.artistName.toLowerCase().contains(_searchQuery);
    }).toList();

    return Scaffold(
      backgroundColor: theme.background,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back_rounded, color: theme.textPrimary),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text("Listening History", style: ArgonTypography.sectionTitleOf(context)),
        actions: [
          if (_events.isNotEmpty)
            TextButton.icon(
              key: const Key('clear_history_button'),
              onPressed: _confirmClearHistory,
              icon: const Icon(Icons.delete_sweep_rounded, color: Colors.redAccent, size: 18),
              label: const Text(
                "Clear History",
                style: TextStyle(color: Colors.redAccent, fontSize: 13, fontWeight: FontWeight.w600),
              ),
            ),
          const SizedBox(width: 8),
        ],
      ),
      body: ValueListenableBuilder<int>(
        valueListenable: widget.controller.historyRevisionNotifier,
        builder: (context, _, child) {
          return Column(
            children: [
              // Search input
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                child: ArgonLiquidGlassSurface(
                  borderRadius: BorderRadius.circular(10),
                  child: TextField(
                    key: const Key('history_search_input'),
                    controller: _searchController,
                    style: TextStyle(color: theme.textPrimary, fontSize: 14),
                    decoration: InputDecoration(
                      hintText: "Search in history by title or artist...",
                      hintStyle: TextStyle(color: theme.textMuted, fontSize: 13),
                      prefixIcon: Icon(Icons.search_rounded, color: theme.textMuted, size: 20),
                      suffixIcon: _searchQuery.isNotEmpty
                          ? IconButton(
                              icon: Icon(Icons.clear_rounded, color: theme.textMuted, size: 18),
                              onPressed: () => _searchController.clear(),
                            )
                          : null,
                      border: InputBorder.none,
                      contentPadding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                  ),
                ),
              ),

              // "Where Did I Hear This?" Clue Engine Banner
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
                child: PressableScale(
                  onPressed: () => WhereDidIHearThisSheet.show(context, controller: widget.controller),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          theme.accent.withValues(alpha: 0.18),
                          theme.surfaceElevated,
                        ],
                      ),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: theme.accent.withValues(alpha: 0.35)),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.saved_search_rounded, color: theme.accent, size: 22),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                "Where Did I Hear This?",
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 12,
                                  color: theme.textPrimary,
                                ),
                              ),
                              Text(
                                "Search memory clues: \"yesterday evening\", \"last Sunday\"...",
                                style: TextStyle(fontSize: 10, color: theme.textSecondary),
                              ),
                            ],
                          ),
                        ),
                        Icon(Icons.arrow_forward_ios_rounded, size: 12, color: theme.textMuted),
                      ],
                    ),
                  ),
                ),
              ),

              // History list
              Expanded(
                child: _isLoading
                    ? Center(
                        child: CircularProgressIndicator(color: theme.accent, strokeWidth: 2),
                      )
                    : (filtered.isEmpty
                        ? _buildEmptyState()
                        : ArgonFlowBackdrop(
                            scrollOffset: _scrollOffset,
                            accentColor: theme.accent,
                            baseColor: theme.background,
                            coverUrl: filtered.first.coverUrl,
                            child: ListView.builder(
                              controller: _scrollController,
                              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                              itemCount: filtered.length,
                              itemBuilder: (context, index) {
                                final event = filtered[index];
                                return _buildHistoryItem(event);
                              },
                            ),
                          )),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildEmptyState() {
    final isSearching = _searchQuery.isNotEmpty;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              isSearching ? Icons.search_off_rounded : Icons.history_rounded,
              size: 48,
              color: theme.textMuted,
            ),
            const SizedBox(height: 16),
            Text(
              isSearching ? "No matches found" : "Play something and it will show up here",
              style: ArgonTypography.sectionTitleOf(context),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 6),
            Text(
              isSearching
                  ? 'No listening history matching "$_searchQuery"'
                  : "Tracks you listen to will appear in your history automatically.",
              style: ArgonTypography.bodyOf(context).copyWith(fontSize: 12),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHistoryItem(ListeningEvent event) {
    final track = Track(
      id: event.trackId,
      title: event.title,
      artistName: event.artistName,
      albumName: event.albumName ?? '',
      durationMs: event.durationMs,
      coverUrl: event.coverUrl,
      sourceProviderId: event.sourceProviderId,
    );

    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final isCurrentTrack = widget.controller.currentTrack?.id == event.trackId;
        final isPlaying = isCurrentTrack && widget.controller.isPlaying;

        return Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: SwipeableTrackRow(
            track: track,
            controller: widget.controller,
            borderRadius: BorderRadius.circular(10),
            child: ArgonLiquidGlassSurface(
            borderRadius: BorderRadius.circular(10),
            color: isCurrentTrack
                ? theme.accent.withValues(alpha: 0.12)
                : theme.surfaceCard.withValues(alpha: 0.5),
            child: ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
              leading: Stack(
                alignment: Alignment.center,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: SizedBox(
                      width: 44,
                      height: 44,
                      child: event.coverUrl != null && event.coverUrl!.isNotEmpty
                          ? ArgonArtworkImage(
                              url: event.coverUrl!,
                              width: 44,
                              height: 44,
                              fit: BoxFit.cover,
                            )
                          : Container(
                              color: theme.textPrimary.withValues(alpha: 0.05),
                              child: Icon(Icons.music_note_rounded, color: theme.textMuted, size: 22),
                            ),
                    ),
                  ),
                  if (isPlaying)
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.6),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Center(
                        child: EqualizerBars(
                          isPlaying: true,
                          height: 16,
                          color: theme.accent,
                        ),
                      ),
                    ),
                ],
              ),
              title: Text(
                event.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: 14,
                  color: isCurrentTrack ? theme.accent : theme.textPrimary,
                ),
              ),
              subtitle: Text(
                "${event.artistName} • ${_formatTimeAgo(event.timestamp)}",
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: theme.textSecondary),
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    icon: Icon(Icons.close_rounded, size: 18, color: theme.textMuted),
                    tooltip: "Remove from history",
                    onPressed: () => _removeTrack(event.trackId, event.title),
                  ),
                  IconButton(
                    icon: Icon(Icons.more_vert_rounded, size: 18, color: theme.textMuted),
                    onPressed: () => TrackContextMenu.show(
                      context,
                      controller: widget.controller,
                      track: track,
                      onRemoveFromHistory: () => _removeTrack(event.trackId, event.title),
                    ),
                  ),
                  IconButton(
                    icon: Icon(
                      isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                      color: isCurrentTrack ? theme.accent : theme.textPrimary,
                      size: 22,
                    ),
                    onPressed: () {
                      if (isCurrentTrack) {
                        widget.controller.togglePlayPause();
                      } else {
                        widget.controller.playTrackItem(track);
                      }
                    },
                  ),
                ],
              ),
              onTap: () {
                if (isCurrentTrack) {
                  widget.controller.togglePlayPause();
                } else {
                  widget.controller.playTrackItem(track);
                }
              },
            ),
            ),
          ),
        );
      },
    );
  }
}
