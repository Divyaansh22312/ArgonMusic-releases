import 'package:flutter/material.dart';
import '../../../core/theme/argon_colors.dart';
import '../../../core/theme/argon_typography.dart';
import '../../../domain/audio_engine/audio_bookmark_models.dart';
import '../../../domain/audio_engine/audio_bookmark_service.dart';
import '../../../domain/models/music_models.dart';
import '../../controllers/player_controller.dart';

/// Modal bottom sheet for Audio Bookmarks, Chapter Markers, and A-B Loop repetition.
class AudioBookmarksSheet extends StatefulWidget {
  final PlayerController controller;
  final Track? currentTrack;

  const AudioBookmarksSheet({super.key, required this.controller, this.currentTrack});

  static Future<void> show(BuildContext context, {required PlayerController controller, Track? currentTrack}) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => AudioBookmarksSheet(controller: controller, currentTrack: currentTrack),
    );
  }

  @override
  State<AudioBookmarksSheet> createState() => _AudioBookmarksSheetState();
}

class _AudioBookmarksSheetState extends State<AudioBookmarksSheet> with SingleTickerProviderStateMixin {
  final AudioBookmarkService _service = AudioBookmarkService.instance;
  late TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _service.addListener(_onServiceChanged);
  }

  @override
  void dispose() {
    _service.removeListener(_onServiceChanged);
    _tabController.dispose();
    super.dispose();
  }

  void _onServiceChanged() {
    if (mounted) setState(() {});
  }

  void _showAddBookmarkDialog() {
    final curPosMs = widget.controller.positionMs;
    final track = widget.currentTrack ?? widget.controller.currentTrack;
    if (track == null) return;

    final noteController = TextEditingController();
    bool isChapter = false;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (dialogCtx, setDialogState) => AlertDialog(
          backgroundColor: const Color(0xFF1E1E28),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Text('Add Bookmark', style: ArgonTypography.titleMedium.copyWith(color: ArgonColors.textPrimary)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Bookmark at position: ${_formatTime(curPosMs)}',
                style: ArgonTypography.bodyMedium.copyWith(color: ArgonColors.accentPrimary, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: noteController,
                style: const TextStyle(color: ArgonColors.textPrimary, fontSize: 13),
                decoration: InputDecoration(
                  labelText: 'Optional Note / Description',
                  labelStyle: const TextStyle(color: ArgonColors.textSecondary),
                  filled: true,
                  fillColor: Colors.black26,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                ),
              ),
              const SizedBox(height: 8),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                activeColor: ArgonColors.accentPrimary,
                value: isChapter,
                onChanged: (val) => setDialogState(() => isChapter = val ?? false),
                title: const Text('Mark as Chapter Point', style: TextStyle(color: Colors.white70, fontSize: 13)),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel', style: TextStyle(color: ArgonColors.textSecondary)),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: ArgonColors.accentPrimary),
              onPressed: () {
                _service.addBookmark(
                  trackId: track.id,
                  trackTitle: track.title,
                  artist: track.artistName,
                  positionMs: curPosMs,
                  note: noteController.text.trim(),
                  isChapter: isChapter,
                );
                Navigator.pop(ctx);
              },
              child: const Text('Save Bookmark', style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      ),
    );
  }

  void _showExportDialog() {
    final track = widget.currentTrack ?? widget.controller.currentTrack;
    showDialog(
      context: context,
      builder: (ctx) => SimpleDialog(
        backgroundColor: const Color(0xFF1E1E28),
        title: Text('Export Bookmarks', style: ArgonTypography.titleMedium.copyWith(color: ArgonColors.textPrimary)),
        children: [
          ListTile(
            leading: const Icon(Icons.table_chart_outlined, color: ArgonColors.accentPrimary),
            title: const Text('Export as CSV', style: TextStyle(color: Colors.white)),
            onTap: () {
              Navigator.pop(ctx);
              final csv = _service.exportToCsv(trackId: track?.id);
              _showExportResultDialog('CSV Export', csv);
            },
          ),
          ListTile(
            leading: const Icon(Icons.code_outlined, color: ArgonColors.accentPrimary),
            title: const Text('Export as JSON', style: TextStyle(color: Colors.white)),
            onTap: () {
              Navigator.pop(ctx);
              final json = _service.exportToJson(trackId: track?.id);
              _showExportResultDialog('JSON Export', json);
            },
          ),
          if (track != null)
            ListTile(
              leading: const Icon(Icons.album_outlined, color: ArgonColors.accentPrimary),
              title: const Text('Export as CUE Sheet', style: TextStyle(color: Colors.white)),
              onTap: () {
                Navigator.pop(ctx);
                final cue = _service.exportToCueSheet(track.title, track.artistName, trackId: track.id);
                _showExportResultDialog('CUE Sheet Export', cue);
              },
            ),
        ],
      ),
    );
  }

  void _showExportResultDialog(String title, String content) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1E1E28),
        title: Text(title, style: ArgonTypography.titleMedium.copyWith(color: ArgonColors.textPrimary)),
        content: SizedBox(
          width: 500,
          child: TextField(
            readOnly: true,
            maxLines: 10,
            controller: TextEditingController(text: content),
            style: const TextStyle(color: Colors.white70, fontSize: 11, fontFamily: 'monospace'),
            decoration: InputDecoration(
              filled: true,
              fillColor: Colors.black26,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
            ),
          ),
        ),
        actions: [
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: ArgonColors.accentPrimary),
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close', style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  String _formatTime(int ms) {
    final sec = (ms / 1000).floor();
    final m = (sec % 3600) ~/ 60;
    final s = sec % 60;
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final track = widget.currentTrack ?? widget.controller.currentTrack;
    final curPosMs = widget.controller.positionMs;
    final trackBookmarks = track != null ? _service.getBookmarksForTrack(track.id) : <AudioBookmark>[];
    final allBookmarks = _service.allBookmarks;
    final loop = _service.currentLoop;

    return Container(
      height: MediaQuery.of(context).size.height * 0.88,
      decoration: const BoxDecoration(
        color: Color(0xFF14141E),
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        border: Border(top: BorderSide(color: Color(0x33A78BFA), width: 1.5)),
      ),
      child: Column(
        children: [
          // Drag handle
          Center(
            child: Container(
              margin: const EdgeInsets.only(top: 10, bottom: 8),
              width: 38,
              height: 4,
              decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(2)),
            ),
          ),

          // Header
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: ArgonColors.accentPrimary.withOpacity(0.15),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.bookmark_outline, color: ArgonColors.accentPrimary, size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Audio Bookmarks & A-B Loop',
                        style: ArgonTypography.titleMedium.copyWith(color: ArgonColors.textPrimary, fontWeight: FontWeight.bold),
                      ),
                      Text(
                        track != null ? track.title : 'Saved playback positions',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ArgonTypography.bodySmall.copyWith(color: ArgonColors.textSecondary),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Export',
                  icon: const Icon(Icons.ios_share_outlined, color: ArgonColors.accentPrimary),
                  onPressed: _showExportDialog,
                ),
                IconButton(
                  icon: const Icon(Icons.close, color: ArgonColors.textSecondary),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
          ),

          // A-B Loop Section Card
          Container(
            margin: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFF1E1E2C),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: loop.isActive ? ArgonColors.accentPrimary : Colors.white10),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.repeat, size: 18, color: ArgonColors.accentPrimary),
                        const SizedBox(width: 6),
                        Text(
                          'A-B Repeat Loop',
                          style: ArgonTypography.bodyMedium.copyWith(color: ArgonColors.textPrimary, fontWeight: FontWeight.bold),
                        ),
                      ],
                    ),
                    if (loop.pointAMs != null)
                      TextButton(
                        onPressed: () => _service.clearAbLoop(),
                        child: const Text('Clear', style: TextStyle(color: Colors.white38, fontSize: 11)),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    // Point A Button
                    Expanded(
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          side: BorderSide(color: loop.pointAMs != null ? ArgonColors.accentPrimary : Colors.white24),
                          backgroundColor: loop.pointAMs != null ? ArgonColors.accentPrimary.withOpacity(0.1) : null,
                        ),
                        onPressed: () {
                          if (track != null) _service.setPointA(track.id, curPosMs);
                        },
                        child: Text(
                          loop.pointAMs != null ? 'A: ${loop.formattedPointA}' : 'Set A (${_formatTime(curPosMs)})',
                          style: TextStyle(color: loop.pointAMs != null ? ArgonColors.accentPrimary : Colors.white70, fontSize: 12),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),

                    // Point B Button
                    Expanded(
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          side: BorderSide(color: loop.pointBMs != null ? ArgonColors.accentPrimary : Colors.white24),
                          backgroundColor: loop.pointBMs != null ? ArgonColors.accentPrimary.withOpacity(0.1) : null,
                        ),
                        onPressed: () {
                          if (track != null) _service.setPointB(track.id, curPosMs);
                        },
                        child: Text(
                          loop.pointBMs != null ? 'B: ${loop.formattedPointB}' : 'Set B (${_formatTime(curPosMs)})',
                          style: TextStyle(color: loop.pointBMs != null ? ArgonColors.accentPrimary : Colors.white70, fontSize: 12),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),

                    // Toggle Loop Button
                    ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: loop.isActive ? ArgonColors.accentPrimary : const Color(0xFF2E2E3E),
                        foregroundColor: loop.isActive ? Colors.black : Colors.white70,
                      ),
                      onPressed: loop.isReady ? () => _service.toggleAbLoop() : null,
                      child: Text(loop.isActive ? 'LOOP ON' : 'LOOP', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 11)),
                    ),
                  ],
                ),
              ],
            ),
          ),

          // Add Bookmark Quick Action Bar
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
            child: SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: ArgonColors.accentPrimary,
                  foregroundColor: Colors.black,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                onPressed: _showAddBookmarkDialog,
                icon: const Icon(Icons.add_location_alt_outlined, size: 18),
                label: Text(
                  'Bookmark Current Time (${_formatTime(curPosMs)})',
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                ),
              ),
            ),
          ),

          // Tabs
          TabBar(
            controller: _tabController,
            indicatorColor: ArgonColors.accentPrimary,
            labelColor: ArgonColors.accentPrimary,
            unselectedLabelColor: Colors.white38,
            tabs: [
              Tab(text: 'This Track (${trackBookmarks.length})'),
              Tab(text: 'All Bookmarks (${allBookmarks.length})'),
            ],
          ),

          // Tab views
          Expanded(
            child: TabBarView(
              controller: _tabController,
              children: [
                _buildBookmarkList(trackBookmarks),
                _buildBookmarkList(allBookmarks, showTrackName: true),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBookmarkList(List<AudioBookmark> list, {bool showTrackName = false}) {
    if (list.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.bookmark_border, size: 36, color: Colors.white24),
            const SizedBox(height: 8),
            Text('No bookmarks saved yet', style: ArgonTypography.bodyMedium.copyWith(color: Colors.white38)),
          ],
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
      itemCount: list.length,
      itemBuilder: (ctx, idx) {
        final b = list[idx];
        return Container(
          margin: const EdgeInsets.only(bottom: 8),
          decoration: BoxDecoration(
            color: const Color(0xFF1B1B26),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: b.isChapterMarker ? ArgonColors.accentPrimary.withOpacity(0.4) : Colors.white10),
          ),
          child: ListTile(
            leading: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              decoration: BoxDecoration(
                color: b.isChapterMarker ? ArgonColors.accentPrimary.withOpacity(0.2) : Colors.white10,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                b.formattedPosition,
                style: TextStyle(
                  color: b.isChapterMarker ? ArgonColors.accentPrimary : Colors.white70,
                  fontWeight: FontWeight.bold,
                  fontSize: 12,
                ),
              ),
            ),
            title: Text(
              b.note.isNotEmpty ? b.note : (b.isChapterMarker ? 'Chapter Marker' : 'Bookmark'),
              style: ArgonTypography.bodyMedium.copyWith(color: ArgonColors.textPrimary, fontWeight: FontWeight.bold),
            ),
            subtitle: showTrackName
                ? Text('${b.trackTitle} • ${b.artist}', style: ArgonTypography.bodySmall.copyWith(color: ArgonColors.textSecondary))
                : (b.isChapterMarker ? const Text('Chapter Point', style: TextStyle(color: ArgonColors.accentPrimary, fontSize: 11)) : null),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  icon: const Icon(Icons.play_arrow, color: ArgonColors.accentPrimary),
                  onPressed: () {
                    widget.controller.seek(b.positionMs);
                  },
                ),
                IconButton(
                  icon: const Icon(Icons.delete_outline, size: 18, color: Colors.white24),
                  onPressed: () => _service.deleteBookmark(b.id),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
