import 'dart:async';
import 'package:flutter/material.dart';
import 'package:drift/drift.dart' as drift;
import '../../../core/database/app_database.dart';
import '../../../core/theme/argon_theme.dart';
import '../../../core/theme/argon_typography.dart';
import '../../../core/widgets/glass_container.dart';
import '../../../domain/services/spotify_import_service.dart';
import '../../../domain/services/youtube_playlist_import_service.dart';
import '../../controllers/player_controller.dart';

void showSpotifyImportDialog(BuildContext context, PlayerController controller) {
  showDialog(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => SpotifyImportDialog(controller: controller),
  );
}

class SpotifyImportDialog extends StatefulWidget {
  final PlayerController controller;

  const SpotifyImportDialog({super.key, required this.controller});

  @override
  State<SpotifyImportDialog> createState() => _SpotifyImportDialogState();
}

enum _ImportStage {
  input,
  matching,
  review,
  completed,
}

class _SpotifyImportDialogState extends State<SpotifyImportDialog> {
  final _urlController = TextEditingController();
  final _pasteController = TextEditingController();
  final _fileContentController = TextEditingController();

  int _selectedTab = 0; // 0: Link, 1: Paste Text, 2: CSV/JSON
  _ImportStage _stage = _ImportStage.input;
  bool _isLoading = false;
  String? _errorMessage;

  late final SpotifyImportService _service;
  SpotifyPlaylistData? _playlistData;
  final List<SpotifyMatchResult> _matchResults = [];

  StreamSubscription<SpotifyMatchResult>? _matchingSub;
  int _matchedCount = 0;
  int _totalToMatch = 0;
  bool _isCancelled = false;

  @override
  void initState() {
    super.initState();
    _service = SpotifyImportService(repository: widget.controller.repository);
  }

  @override
  void dispose() {
    _matchingSub?.cancel();
    _urlController.dispose();
    _pasteController.dispose();
    _fileContentController.dispose();
    super.dispose();
  }

  Future<void> _startImport() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      List<SpotifyRawTrack> rawTracks = [];
      String playlistName = 'Imported Playlist';
      String playlistDesc = '';

      if (_selectedTab == 0) {
        // Link mode (supports Spotify links, short links, AND YouTube/YTM playlist links)
        final rawUrl = _urlController.text.trim();
        final ytId = YouTubePlaylistImportService.extractPlaylistId(rawUrl);
        if (ytId != null && !SpotifyImportService.looksLikeSpotifyUrl(rawUrl)) {
          final ytService = YouTubePlaylistImportService(repository: widget.controller.repository);
          final ytData = await ytService.fetchPlaylist(ytId);
          playlistName = ytData.name;
          playlistDesc = ytData.description;
          rawTracks = ytData.tracks
              .map((t) => SpotifyRawTrack(
                    title: t.title,
                    artist: t.artist,
                    album: t.album,
                    durationMs: t.durationMs,
                    coverUrl: t.coverUrl,
                  ))
              .toList();
          if (rawTracks.isEmpty) {
            throw StateError('The playlist "$playlistName" had no readable tracks (it may be private or empty).');
          }
        } else {
          final resolvedUrl = await _service.resolveShortLinkIfNeeded(rawUrl);
          final playlistId = SpotifyImportService.extractPlaylistId(resolvedUrl);
          if (playlistId == null) {
            throw ArgumentError('Please enter a valid playlist URL or URI');
          }

          final data = await _service.fetchPlaylist(playlistId);
          playlistName = data.name;
          playlistDesc = data.description;
          rawTracks = data.tracks;

          if (rawTracks.isEmpty) {
            throw StateError('The playlist "$playlistName" had no readable tracks (it may be private or restricted). Please paste the track list or use CSV/JSON export below.');
          }
        }
      } else if (_selectedTab == 1) {
        // Paste Text mode
        final text = _pasteController.text.trim();
        if (text.isEmpty) {
          throw ArgumentError('Please paste at least one song line (e.g. "Artist - Title")');
        }
        rawTracks = SpotifyImportService.parsePastedText(text);
        playlistName = 'Pasted Playlist (${rawTracks.length} tracks)';
      } else {
        // CSV / JSON mode
        final content = _fileContentController.text.trim();
        if (content.isEmpty) {
          throw ArgumentError('Please paste or upload CSV or JSON content');
        }

        if (content.startsWith('[') || content.startsWith('{')) {
          rawTracks = SpotifyImportService.parseJson(content);
          playlistName = 'JSON Export (${rawTracks.length} tracks)';
        } else {
          rawTracks = SpotifyImportService.parseCsv(content);
          playlistName = 'CSV Export (${rawTracks.length} tracks)';
        }
      }

      if (rawTracks.isEmpty) {
        throw StateError('No valid tracks could be parsed from the provided input.');
      }

      _playlistData = SpotifyPlaylistData(
        id: 'imported_${DateTime.now().millisecondsSinceEpoch}',
        name: playlistName,
        description: playlistDesc,
        tracks: rawTracks,
      );

      // Begin background matching
      _beginMatching(rawTracks);
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _errorMessage = e.toString().replaceFirst('Exception: ', '').replaceFirst('StateError: ', '');
        });
      }
    }
  }

  void _beginMatching(List<SpotifyRawTrack> tracks) {
    setState(() {
      _isLoading = false;
      _stage = _ImportStage.matching;
      _matchResults.clear();
      _matchedCount = 0;
      _totalToMatch = tracks.length;
      _isCancelled = false;
    });

    _matchingSub = _service.matchAllTracks(tracks).listen(
      (result) {
        if (!mounted || _isCancelled) return;
        setState(() {
          _matchResults.add(result);
          _matchedCount = _matchResults.length;
        });
      },
      onError: (err) {
        if (!mounted) return;
        setState(() {
          _errorMessage = 'Matching interrupted: $err';
          _stage = _ImportStage.review;
        });
      },
      onDone: () {
        if (!mounted || _isCancelled) return;
        setState(() {
          _stage = _ImportStage.review;
        });
      },
    );
  }

  void _cancelMatching() {
    _isCancelled = true;
    _matchingSub?.cancel();
    setState(() {
      _stage = _ImportStage.review;
    });
  }

  Future<void> _commitImport() async {
    setState(() => _isLoading = true);

    try {
      final name = _playlistData?.name ?? 'Imported Playlist';
      final desc = _playlistData?.description ?? 'Imported into ArgonMusic';

      // 1. Create target playlist
      final playlistId = 'pl_${DateTime.now().millisecondsSinceEpoch}';
      await widget.controller.database.createPlaylist(
        id: playlistId,
        name: name,
        description: desc,
      );

      // 2. Add matched tracks
      int sortOrder = 0;
      for (final res in _matchResults) {
        final track = res.matchedTrack;
        if (track == null) continue; // Skip unmatched tracks

        final entryId = 'plt_${DateTime.now().millisecondsSinceEpoch}_${sortOrder}_${track.id}';
        await widget.controller.database.addTrackToPlaylist(
          LocalPlaylistTracksCompanion(
            id: drift.Value(entryId),
            playlistId: drift.Value(playlistId),
            trackId: drift.Value(track.id),
            trackTitle: drift.Value(track.title),
            artistName: drift.Value(track.artistName),
            albumName: drift.Value(track.albumName),
            durationMs: drift.Value(track.durationMs),
            coverUrl: drift.Value(track.coverUrl),
            sourceProviderId: drift.Value(track.sourceProviderId),
            isLossless: drift.Value(track.isLossless),
            localPath: drift.Value(track.localPath),
            sortOrder: drift.Value(sortOrder++),
          ),
        );
      }

      if (mounted) {
        setState(() {
          _isLoading = false;
          _stage = _ImportStage.completed;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _errorMessage = 'Failed to save imported playlist: $e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 580, maxHeight: 680),
        child: GlassContainer(
          borderRadius: BorderRadius.circular(20),
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildHeader(),
              const SizedBox(height: 16),
              Expanded(
                child: _buildStageContent(),
              ),
              const SizedBox(height: 16),
              _buildFooter(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader() {
    final theme = ArgonTheme.of(context);
    return Row(
      children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: const Color(0xFF1DB954).withValues(alpha: 0.15),
            shape: BoxShape.circle,
          ),
          child: const Icon(Icons.playlist_add_check_rounded, color: Color(0xFF1DB954), size: 22),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text("Import External Playlist", style: ArgonTypography.sectionTitleOf(context)),
              Text(
                _stage == _ImportStage.input
                    ? "Convert playlist links, CSV exports, or pasted song lists into local playlists"
                    : (_stage == _ImportStage.matching
                        ? "Matching tracks on streaming catalog with duration scoring..."
                        : (_stage == _ImportStage.review
                            ? "Review match results before saving to Library"
                            : "Import completed successfully")),
                style: TextStyle(fontSize: 12, color: theme.textSecondary),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildStageContent() {
    switch (_stage) {
      case _ImportStage.input:
        return _buildInputStage();
      case _ImportStage.matching:
        return _buildMatchingStage();
      case _ImportStage.review:
        return _buildReviewStage();
      case _ImportStage.completed:
        return _buildCompletedStage();
    }
  }

  Widget _buildInputStage() {
    final theme = ArgonTheme.of(context);
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Mode Selector Tabs
          Row(
            children: [
              _buildTabButton(0, "Link / URL", Icons.link_rounded),
              const SizedBox(width: 8),
              _buildTabButton(1, "Paste Text", Icons.text_snippet_rounded),
              const SizedBox(width: 8),
              _buildTabButton(2, "CSV / JSON", Icons.file_present_rounded),
            ],
          ),
          const SizedBox(height: 16),

          if (_selectedTab == 0) ...[
            TextField(
              controller: _urlController,
              style: TextStyle(fontSize: 13, color: theme.textPrimary),
              decoration: InputDecoration(
                hintText: "Paste a public playlist link or URI",
                hintStyle: TextStyle(fontSize: 12, color: theme.textMuted),
                labelText: "External Playlist Link or URI",
                labelStyle: TextStyle(color: theme.accent),
                prefixIcon: Icon(Icons.link_rounded, color: theme.accent, size: 20),
                filled: true,
                fillColor: theme.surfaceElevated.withValues(alpha: 0.45),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              "Works with public playlist links. If a playlist is private or restricted, use the Paste Text or CSV/JSON tab.",
              style: TextStyle(fontSize: 11, color: theme.textMuted),
            ),
          ] else if (_selectedTab == 1) ...[
            TextField(
              controller: _pasteController,
              maxLines: 7,
              style: TextStyle(fontSize: 12, color: theme.textPrimary, fontFamily: 'monospace'),
              decoration: InputDecoration(
                hintText: "Paste songs (one per line):\nArtist - Song Title\nQueen - Bohemian Rhapsody\nDaft Punk - Get Lucky\nThe Weeknd - Blinding Lights",
                hintStyle: TextStyle(fontSize: 11, color: theme.textMuted),
                labelText: "Pasted Track List",
                labelStyle: TextStyle(color: theme.accent),
                filled: true,
                fillColor: theme.surfaceElevated.withValues(alpha: 0.45),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
          ] else ...[
            TextField(
              controller: _fileContentController,
              maxLines: 7,
              style: TextStyle(fontSize: 12, color: theme.textPrimary, fontFamily: 'monospace'),
              decoration: InputDecoration(
                hintText: "Paste CSV or JSON export (e.g. Exportify, Soundiiz, TuneMyMusic):\nTrack Name,Artist Name(s),Album Name,Duration (ms)\nStarboy,The Weeknd,Starboy,230000",
                hintStyle: TextStyle(fontSize: 11, color: theme.textMuted),
                labelText: "CSV or JSON Content",
                labelStyle: TextStyle(color: theme.accent),
                filled: true,
                fillColor: theme.surfaceElevated.withValues(alpha: 0.45),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
          ],

          if (_errorMessage != null) ...[
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: Colors.redAccent.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: Colors.redAccent, width: 0.8),
              ),
              child: Row(
                children: [
                  const Icon(Icons.error_outline_rounded, size: 16, color: Colors.redAccent),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _errorMessage!,
                      style: const TextStyle(fontSize: 11, color: Colors.redAccent),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildTabButton(int index, String label, IconData icon) {
    final theme = ArgonTheme.of(context);
    final isSelected = _selectedTab == index;
    return InkWell(
      onTap: () => setState(() {
        _selectedTab = index;
        _errorMessage = null;
      }),
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: isSelected ? const Color(0xFF1DB954).withValues(alpha: 0.2) : theme.surfaceElevated.withValues(alpha: 0.45),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: isSelected ? const Color(0xFF1DB954) : theme.borderSubtle,
            width: 1,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 16, color: isSelected ? const Color(0xFF1DB954) : theme.textSecondary),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                color: isSelected ? theme.textPrimary : theme.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMatchingStage() {
    final theme = ArgonTheme.of(context);
    final progress = _totalToMatch > 0 ? (_matchedCount / _totalToMatch) : 0.0;
    final confidentCount = _matchResults.where((r) => r.confidence == MatchConfidence.confident).length;
    final uncertainCount = _matchResults.where((r) => r.confidence == MatchConfidence.uncertain).length;
    final unmatchedCount = _matchResults.where((r) => r.confidence == MatchConfidence.unmatched).length;

    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        LinearProgressIndicator(
          value: progress,
          backgroundColor: theme.dividerColor,
          color: const Color(0xFF1DB954),
          minHeight: 8,
          borderRadius: BorderRadius.circular(4),
        ),
        const SizedBox(height: 16),
        Text(
          "Matching track $_matchedCount of $_totalToMatch (${(progress * 100).toStringAsFixed(0)}%)",
          style: TextStyle(fontWeight: FontWeight.bold, color: theme.textPrimary, fontSize: 14),
        ),
        const SizedBox(height: 8),
        Text(
          "$confidentCount Confident  •  $uncertainCount Uncertain  •  $unmatchedCount Unmatched",
          style: TextStyle(color: theme.textSecondary, fontSize: 12),
        ),
        const SizedBox(height: 24),
        OutlinedButton.icon(
          onPressed: _cancelMatching,
          icon: const Icon(Icons.pause_rounded, size: 18),
          label: const Text("Stop & Review Current Matches"),
          style: OutlinedButton.styleFrom(foregroundColor: theme.textSecondary),
        ),
      ],
    );
  }

  Widget _buildReviewStage() {
    final theme = ArgonTheme.of(context);
    final total = _matchResults.length;
    final confidentCount = _matchResults.where((r) => r.confidence == MatchConfidence.confident).length;
    final uncertainList = _matchResults.where((r) => r.confidence == MatchConfidence.uncertain).toList();
    final unmatchedList = _matchResults.where((r) => r.confidence == MatchConfidence.unmatched).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Summary Badge
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: const Color(0xFF1DB954).withValues(alpha: 0.15),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: const Color(0xFF1DB954), width: 0.8),
          ),
          child: Row(
            children: [
              const Icon(Icons.check_circle_outline_rounded, color: Color(0xFF1DB954), size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  "$confidentCount of $total tracks confidently matched (${((confidentCount / (total > 0 ? total : 1)) * 100).toStringAsFixed(1)}%)",
                  style: TextStyle(fontWeight: FontWeight.bold, color: theme.textPrimary, fontSize: 13),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        Expanded(
          child: ListView(
            children: [
              if (uncertainList.isNotEmpty) ...[
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    "Uncertain Matches - Tap to adjust",
                    style: TextStyle(fontWeight: FontWeight.bold, color: Colors.amber, fontSize: 12),
                  ),
                ),
                ...uncertainList.map((res) => _buildReviewItem(res, isUncertain: true)),
              ],
              if (unmatchedList.isNotEmpty) ...[
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    "Unmatched Tracks (${unmatchedList.length})",
                    style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.redAccent, fontSize: 12),
                  ),
                ),
                ...unmatchedList.map((res) => _buildReviewItem(res, isUncertain: false)),
              ],
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  "Confident Matches ($confidentCount)",
                  style: TextStyle(fontWeight: FontWeight.bold, color: theme.textSecondary, fontSize: 12),
                ),
              ),
              ..._matchResults.where((r) => r.confidence == MatchConfidence.confident).take(30).map(
                    (res) => ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.check_circle_rounded, color: Color(0xFF1DB954), size: 18),
                      title: Text(res.sourceTrack.title, style: TextStyle(fontSize: 13, color: theme.textPrimary)),
                      subtitle: Text("${res.sourceTrack.artist} → ${res.matchedTrack?.artistName ?? ''}", style: TextStyle(fontSize: 11, color: theme.textSecondary)),
                    ),
                  ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildReviewItem(SpotifyMatchResult res, {required bool isUncertain}) {
    final theme = ArgonTheme.of(context);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: theme.surfaceElevated.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: isUncertain ? Colors.amber.withValues(alpha: 0.5) : Colors.redAccent.withValues(alpha: 0.5),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                isUncertain ? Icons.help_outline_rounded : Icons.cancel_outlined,
                size: 16,
                color: isUncertain ? Colors.amber : Colors.redAccent,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  "${res.sourceTrack.title} • ${res.sourceTrack.artist}",
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: theme.textPrimary),
                ),
              ),
            ],
          ),
          if (res.candidateTracks.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text("Selected streaming match:", style: TextStyle(fontSize: 10, color: theme.textMuted)),
            DropdownButton<String>(
              isExpanded: true,
              value: res.matchedTrack?.id,
              dropdownColor: theme.surfaceCard,
              style: TextStyle(fontSize: 12, color: theme.textPrimary),
              items: [
                ...res.candidateTracks.map((c) => DropdownMenuItem(
                      value: c.id,
                      child: Text("${c.title} • ${c.artistName} (${(c.durationMs / 1000).toStringAsFixed(0)}s)", overflow: TextOverflow.ellipsis),
                    )),
                const DropdownMenuItem(
                  value: null,
                  child: Text("[ Skip this track ]", style: TextStyle(color: Colors.redAccent)),
                ),
              ],
              onChanged: (newId) {
                setState(() {
                  res.matchedTrack = newId != null ? res.candidateTracks.firstWhere((t) => t.id == newId) : null;
                });
              },
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildCompletedStage() {
    final theme = ArgonTheme.of(context);
    final importedCount = _matchResults.where((r) => r.matchedTrack != null).length;
    final total = _matchResults.length;

    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.check_circle_rounded, color: Color(0xFF1DB954), size: 56),
          const SizedBox(height: 16),
          Text(
            "Import Complete!",
            style: ArgonTypography.heroTitleOf(context).copyWith(fontSize: 22),
          ),
          const SizedBox(height: 8),
          Text(
            "$importedCount of $total tracks saved to \"${_playlistData?.name ?? 'Library'}\"",
            style: TextStyle(color: theme.textSecondary, fontSize: 13),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 24),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF1DB954),
              foregroundColor: Colors.black,
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            onPressed: () => Navigator.of(context).pop(),
            child: const Text("View in Library", style: TextStyle(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  Widget _buildFooter() {
    final theme = ArgonTheme.of(context);
    if (_stage == _ImportStage.matching || _stage == _ImportStage.completed) {
      return const SizedBox.shrink();
    }

    return Row(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text("Close", style: TextStyle(color: theme.textSecondary)),
        ),
        const SizedBox(width: 12),
        if (_stage == _ImportStage.input)
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF1DB954),
              foregroundColor: Colors.black,
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            onPressed: _isLoading ? null : _startImport,
            child: _isLoading
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black),
                  )
                : const Text("Import Playlist", style: TextStyle(fontWeight: FontWeight.bold)),
          )
        else if (_stage == _ImportStage.review)
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF1DB954),
              foregroundColor: Colors.black,
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            onPressed: _isLoading ? null : _commitImport,
            child: _isLoading
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black),
                  )
                : const Text("Save to Library", style: TextStyle(fontWeight: FontWeight.bold)),
          ),
      ],
    );
  }
}
