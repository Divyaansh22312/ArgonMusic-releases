import 'package:flutter/material.dart';
import '../../../core/theme/argon_theme.dart';
import '../../../core/theme/argon_typography.dart';
import '../../../core/widgets/argon_artwork.dart';
import '../../../core/widgets/glass_container.dart';
import '../../../domain/history/where_did_i_hear_this_service.dart';
import '../../../domain/models/music_models.dart';
import '../../controllers/player_controller.dart';

/// Modal bottom sheet for "Where Did I Hear This?" personal history search engine.
class WhereDidIHearThisSheet extends StatefulWidget {
  final PlayerController controller;

  const WhereDidIHearThisSheet({super.key, required this.controller});

  static Future<void> show(BuildContext context, {required PlayerController controller}) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => WhereDidIHearThisSheet(controller: controller),
    );
  }

  @override
  State<WhereDidIHearThisSheet> createState() => _WhereDidIHearThisSheetState();
}

class _WhereDidIHearThisSheetState extends State<WhereDidIHearThisSheet> with SingleTickerProviderStateMixin {
  late final WhereDidIHearThisService _service;
  final TextEditingController _searchController = TextEditingController();
  late final TabController _tabController;

  ArgonThemeData get theme => ArgonTheme.of(context);

  bool _isLoading = false;
  List<ClueSearchResult> _results = [];
  List<ListeningSession> _sessions = [];
  List<HistoricalQueueSnapshot> _oldQueues = [];

  ClueDateFilter _dateFilter = ClueDateFilter.allTime;
  String? _selectedArtist;
  String? _selectedAlbum;

  final List<String> _quickClues = [
    "That song I played yesterday evening",
    "Songs I listened to last Sunday",
    "That artist I played around Diwali",
    "Songs I frequently listened to but haven't played recently",
    "Played this morning",
    "Played last weekend",
  ];

  @override
  void initState() {
    super.initState();
    _service = WhereDidIHearThisService(database: widget.controller.database);
    _tabController = TabController(length: 3, vsync: this);
    _loadInitialData();
  }

  @override
  void dispose() {
    _searchController.dispose();
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _loadInitialData() async {
    setState(() => _isLoading = true);
    await _performSearch(_searchController.text);
    final sess = await _service.getListeningSessions();
    final queues = _service.getSavedQueueSnapshots();
    if (mounted) {
      setState(() {
        _sessions = sess;
        _oldQueues = queues;
        _isLoading = false;
      });
    }
  }

  Future<void> _performSearch(String query) async {
    setState(() => _isLoading = true);
    try {
      final res = await _service.searchWithClues(
        query: query,
        dateFilter: _dateFilter,
        artistFilter: _selectedArtist,
        albumFilter: _selectedAlbum,
      );
      if (mounted) {
        setState(() {
          _results = res;
          _isLoading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _applyClue(String clue) {
    _searchController.text = clue;
    _performSearch(clue);
  }

  void _playTrack(Track track) {
    widget.controller.playTrackItem(
      track,
      context: const PlaybackContext(
        title: "Where Did I Hear This",
        type: PlaybackContextType.playlist,
      ),
    );
    Navigator.of(context).pop();
  }

  void _playSession(ListeningSession session) {
    final tracks = session.toTracks();
    if (tracks.isEmpty) return;
    widget.controller.playQueue(
      tracks,
      startIndex: 0,
      context: PlaybackContext(
        title: "Session: ${session.timeLabel}",
        type: PlaybackContextType.playlist,
      ),
    );
    Navigator.of(context).pop();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text("Playing ${session.timeLabel} (${tracks.length} tracks)"),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  void _restoreQueue(HistoricalQueueSnapshot snapshot) {
    if (snapshot.tracks.isEmpty) return;
    widget.controller.playQueue(
      snapshot.tracks,
      startIndex: 0,
      context: PlaybackContext(
        title: "Recovered: ${snapshot.contextTitle}",
        type: PlaybackContextType.playlist,
      ),
    );
    Navigator.of(context).pop();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text("Restored old queue: ${snapshot.contextTitle} (${snapshot.tracks.length} tracks)"),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final screenHeight = MediaQuery.of(context).size.height;

    return Container(
      height: screenHeight * 0.88,
      decoration: BoxDecoration(
        color: theme.surfaceCard.withValues(alpha: 0.98),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        border: Border.all(color: theme.borderLight, width: 1),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.5),
            blurRadius: 30,
            offset: const Offset(0, -5),
          ),
        ],
      ),
      child: Column(
        children: [
          // Drag Handle
          const SizedBox(height: 10),
          Center(
            child: Container(
              width: 44,
              height: 4,
              decoration: BoxDecoration(
                color: theme.textMuted.withValues(alpha: 0.3),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 12),

          // Title & Header Bar
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: theme.accent.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(Icons.saved_search_rounded, color: theme.accent, size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        "Where Did I Hear This?",
                        style: TextStyle(
                          fontFamily: ArgonTypography.fontFamily,
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: theme.textPrimary,
                        ),
                      ),
                      Text(
                        "Search your listening history using clues and memory",
                        style: TextStyle(
                          fontSize: 11,
                          color: theme.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close_rounded, size: 22),
                  color: theme.textMuted,
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // Natural Clue Search Input Bar
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Container(
              decoration: BoxDecoration(
                color: theme.surfaceElevated,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: theme.borderLight),
              ),
              child: TextField(
                controller: _searchController,
                style: TextStyle(color: theme.textPrimary, fontSize: 13),
                onChanged: (val) => _performSearch(val),
                decoration: InputDecoration(
                  hintText: "Type a clue e.g. \"yesterday evening\", \"last Sunday\"...",
                  hintStyle: TextStyle(color: theme.textMuted, fontSize: 12),
                  prefixIcon: Icon(Icons.search_rounded, color: theme.accent, size: 20),
                  suffixIcon: _searchController.text.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.clear_rounded, size: 18),
                          color: theme.textMuted,
                          onPressed: () {
                            _searchController.clear();
                            _performSearch('');
                          },
                        )
                      : null,
                  border: InputBorder.none,
                  contentPadding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),

          // Quick Clue Suggestion Pills
          SizedBox(
            height: 32,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 20),
              itemCount: _quickClues.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (context, index) {
                final clue = _quickClues[index];
                final isSelected = _searchController.text == clue;
                return InkWell(
                  onTap: () => _applyClue(clue),
                  borderRadius: BorderRadius.circular(16),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(
                      color: isSelected ? theme.accent : theme.surfaceElevated,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: isSelected ? theme.accent : theme.borderLight,
                      ),
                    ),
                    child: Text(
                      clue,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                        color: isSelected ? Colors.black : theme.textPrimary,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 12),

          // Navigation Tabs: Clue Matches, Listening Sessions, Old Queues
          Container(
            height: 38,
            margin: const EdgeInsets.symmetric(horizontal: 20),
            decoration: BoxDecoration(
              color: theme.surfaceElevated,
              borderRadius: BorderRadius.circular(12),
            ),
            child: TabBar(
              controller: _tabController,
              indicator: BoxDecoration(
                color: theme.accent.withValues(alpha: 0.22),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: theme.accent, width: 1),
              ),
              labelColor: theme.accent,
              unselectedLabelColor: theme.textMuted,
              labelStyle: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
              tabs: [
                Tab(text: "Songs (${_results.length})"),
                Tab(text: "Sessions (${_sessions.length})"),
                Tab(text: "Old Queues (${_oldQueues.length})"),
              ],
            ),
          ),
          const SizedBox(height: 10),

          // Tab Content
          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
                : TabBarView(
                    controller: _tabController,
                    children: [
                      // 1. Matched Songs Tab
                      _buildMatchedSongsTab(),
                      // 2. Listening Sessions Tab
                      _buildSessionsTab(),
                      // 3. Old Queues Tab
                      _buildOldQueuesTab(),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildMatchedSongsTab() {
    if (_results.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.history_toggle_off_rounded, size: 48, color: theme.textMuted),
            const SizedBox(height: 12),
            Text(
              "No history matches found",
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: theme.textPrimary),
            ),
            const SizedBox(height: 4),
            Text(
              "Try another clue like \"yesterday evening\" or \"last Sunday\"",
              style: TextStyle(fontSize: 11, color: theme.textSecondary),
            ),
          ],
        ),
      );
    }

    return ListView.builder(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
      itemCount: _results.length,
      itemBuilder: (context, index) {
        final item = _results[index];
        final track = item.toTrack();

        return Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: GlassContainer(
            useBackdropFilter: false,
            padding: const EdgeInsets.all(10),
            borderRadius: BorderRadius.circular(14),
            onTap: () => _playTrack(track),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: ArgonArtworkImage(
                    url: track.coverUrl,
                    width: 44,
                    height: 44,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        track.title,
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 13,
                          color: theme.textPrimary,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        track.artistName,
                        style: TextStyle(fontSize: 11, color: theme.textSecondary),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: theme.accent.withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              "Played ${item.totalListenCount}×",
                              style: TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: theme.accent),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              item.clueMatchReason,
                              style: TextStyle(fontSize: 10, color: theme.textMuted),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.play_circle_fill_rounded, size: 28),
                  color: theme.accent,
                  onPressed: () => _playTrack(track),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildSessionsTab() {
    if (_sessions.isEmpty) {
      return Center(
        child: Text(
          "No past listening sessions recorded yet",
          style: TextStyle(fontSize: 12, color: theme.textMuted),
        ),
      );
    }

    return ListView.builder(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
      itemCount: _sessions.length,
      itemBuilder: (context, index) {
        final sess = _sessions[index];

        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: GlassContainer(
            useBackdropFilter: false,
            padding: const EdgeInsets.all(12),
            borderRadius: BorderRadius.circular(14),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: theme.accent.withValues(alpha: 0.12),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(Icons.playlist_play_rounded, color: theme.accent, size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        sess.timeLabel,
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: theme.textPrimary),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        "${sess.trackCount} tracks • ${(sess.totalDwellSeconds / 60).round()} mins listened",
                        style: TextStyle(fontSize: 11, color: theme.textSecondary),
                      ),
                      if (sess.events.isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(
                          sess.events.map((e) => e.title).take(3).join(', '),
                          style: TextStyle(fontSize: 10, color: theme.textMuted),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ],
                  ),
                ),
                FilledButton.tonal(
                  onPressed: () => _playSession(sess),
                  style: FilledButton.styleFrom(
                    backgroundColor: theme.accent.withValues(alpha: 0.18),
                    foregroundColor: theme.accent,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  child: const Text("Play Session", style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildOldQueuesTab() {
    if (_oldQueues.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.queue_music_rounded, size: 44, color: theme.textMuted),
            const SizedBox(height: 10),
            Text(
              "No old queue snapshots saved yet",
              style: TextStyle(fontSize: 13, color: theme.textSecondary),
            ),
            const SizedBox(height: 4),
            Text(
              "Queues are automatically preserved as you play music",
              style: TextStyle(fontSize: 11, color: theme.textMuted),
            ),
          ],
        ),
      );
    }

    return ListView.builder(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
      itemCount: _oldQueues.length,
      itemBuilder: (context, index) {
        final q = _oldQueues[index];

        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: GlassContainer(
            useBackdropFilter: false,
            padding: const EdgeInsets.all(12),
            borderRadius: BorderRadius.circular(14),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: theme.accent.withValues(alpha: 0.12),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(Icons.restore_page_rounded, color: theme.accent, size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        q.contextTitle,
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: theme.textPrimary),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 3),
                      Text(
                        "${q.timeLabel} • ${q.trackCount} songs",
                        style: TextStyle(fontSize: 11, color: theme.textSecondary),
                      ),
                    ],
                  ),
                ),
                FilledButton.tonal(
                  onPressed: () => _restoreQueue(q),
                  style: FilledButton.styleFrom(
                    backgroundColor: theme.accent.withValues(alpha: 0.18),
                    foregroundColor: theme.accent,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  child: const Text("Recover Queue", style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
