import 'package:flutter/material.dart';
import '../../../core/theme/argon_colors.dart';
import '../../../core/theme/argon_theme.dart';
import '../../../core/widgets/glass_container.dart';
import '../../../domain/models/music_models.dart';
import '../../../domain/services/spotify_import_service.dart';
import '../../../domain/services/youtube_playlist_import_service.dart';
import '../../controllers/player_controller.dart';

class YouTubePlaylistImportDialog extends StatefulWidget {
  final PlayerController controller;

  const YouTubePlaylistImportDialog({
    super.key,
    required this.controller,
  });

  static Future<void> show(BuildContext context, PlayerController controller) {
    return showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => YouTubePlaylistImportDialog(controller: controller),
    );
  }

  @override
  State<YouTubePlaylistImportDialog> createState() => _YouTubePlaylistImportDialogState();
}

class _YouTubePlaylistImportDialogState extends State<YouTubePlaylistImportDialog> {
  final TextEditingController _urlController = TextEditingController();
  final TextEditingController _fileContentController = TextEditingController();

  late final YouTubePlaylistImportService _importService;
  late final SpotifyImportService _spotifyService;

  int _selectedTab = 0; // 0: Link / ID, 1: CSV / JSON Text
  bool _isLoading = false;
  String? _statusText;
  YouTubeImportSummary? _summary;
  final Set<int> _selectedIndices = {};

  @override
  void initState() {
    super.initState();
    _importService = YouTubePlaylistImportService(repository: widget.controller.repository);
    _spotifyService = SpotifyImportService(repository: widget.controller.repository);
  }

  @override
  void dispose() {
    _urlController.dispose();
    _fileContentController.dispose();
    super.dispose();
  }

  Future<void> _startImport() async {
    setState(() {
      _isLoading = true;
      _statusText = 'Fetching playlist details...';
      _summary = null;
      _selectedIndices.clear();
    });

    try {
      List<YouTubeRawTrack> rawTracks = [];
      String playlistName = 'Imported Playlist';

      if (_selectedTab == 0) {
        final input = _urlController.text.trim();
        if (input.isEmpty) {
          throw Exception('Please paste a public playlist link or ID');
        }

        // Smart-detect external/Spotify playlist URLs as well as YouTube/YTM playlist URLs
        if (SpotifyImportService.looksLikeSpotifyUrl(input)) {
          final resolvedInput = await _spotifyService.resolveShortLinkIfNeeded(input);
          final spId = SpotifyImportService.extractPlaylistId(resolvedInput);
          if (spId == null) {
            throw Exception('Could not extract playlist ID from link');
          }
          final spData = await _spotifyService.fetchPlaylist(spId);
          playlistName = spData.name;
          rawTracks = spData.tracks
              .map((t) => YouTubeRawTrack(
                    title: t.title,
                    artist: t.artist,
                    album: t.album,
                    durationMs: t.durationMs,
                    coverUrl: t.coverUrl,
                  ))
              .toList();
          if (rawTracks.isEmpty) {
            throw Exception('No readable tracks found (playlist may be private). Try pasting the track list or CSV/JSON export.');
          }
        } else {
          final playlistId = YouTubePlaylistImportService.extractPlaylistId(input);
          if (playlistId != null) {
            final playlistData = await _importService.fetchPlaylist(playlistId);
            playlistName = playlistData.name;
            rawTracks = playlistData.tracks;
            if (rawTracks.isEmpty) {
              throw Exception('No tracks found in playlist or playlist is private.');
            }
          } else {
            // Fallback: check if user pasted a raw external playlist ID
            final spId = SpotifyImportService.extractPlaylistId(input);
            if (spId != null) {
              final spData = await _spotifyService.fetchPlaylist(spId);
              playlistName = spData.name;
              rawTracks = spData.tracks
                  .map((t) => YouTubeRawTrack(
                        title: t.title,
                        artist: t.artist,
                        album: t.album,
                        durationMs: t.durationMs,
                        coverUrl: t.coverUrl,
                      ))
                  .toList();
              if (rawTracks.isEmpty) {
                throw Exception('No readable tracks found in playlist.');
              }
            } else {
              throw Exception('Invalid playlist link or ID. Paste a public playlist URL or switch to CSV / JSON / Text.');
            }
          }
        }
      } else {
        final content = _fileContentController.text.trim();
        if (content.isEmpty) {
          throw Exception('Please paste CSV, JSON, or song lines ("Artist - Title")');
        }

        if (content.startsWith('[') || content.startsWith('{')) {
          rawTracks = YouTubePlaylistImportService.parseJson(content);
        } else if (content.contains(',') && content.split('\n').first.toLowerCase().contains('artist')) {
          rawTracks = YouTubePlaylistImportService.parseCsv(content);
        } else {
          final csvTry = content.contains(',') ? YouTubePlaylistImportService.parseCsv(content) : const <YouTubeRawTrack>[];
          if (csvTry.isNotEmpty && content.contains(',') && !content.contains(' - ')) {
            rawTracks = csvTry;
          } else {
            rawTracks = SpotifyImportService.parsePastedText(content)
                .map((t) => YouTubeRawTrack(title: t.title, artist: t.artist, album: t.album, durationMs: t.durationMs))
                .toList();
          }
        }

        if (rawTracks.isEmpty) {
          throw Exception('Could not parse any tracks from provided content');
        }
        playlistName = 'Imported Playlist (${rawTracks.length} tracks)';
      }

      setState(() {
        _statusText = 'Matching tracks against Argon audio sources...';
      });

      final summary = await _importService.matchTracks(
        playlistName,
        rawTracks,
        onProgress: (cur, tot) {
          if (mounted) {
            setState(() {
              _statusText = 'Matching $cur of $tot tracks...';
            });
          }
        },
      );

      // Pre-select all confident and uncertain matches
      for (int i = 0; i < summary.results.length; i++) {
        if (summary.results[i].confidence != YouTubeMatchConfidence.unmatched) {
          _selectedIndices.add(i);
        }
      }

      if (mounted) {
        setState(() {
          _summary = summary;
          _isLoading = false;
          _statusText = null;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _statusText = e.toString().replaceFirst('Exception: ', '');
        });
      }
    }
  }

  Future<void> _savePlaylist() async {
    if (_summary == null) return;
    setState(() => _isLoading = true);

    try {
      final tracksToSave = <Track>[];
      for (int i = 0; i < _summary!.results.length; i++) {
        if (_selectedIndices.contains(i)) {
          final matched = _summary!.results[i].matchedTrack;
          if (matched != null) {
            tracksToSave.add(matched);
          }
        }
      }

      final savedCount = await _importService.saveToDatabase(
        _summary!.playlistName,
        tracksToSave,
        widget.controller.db,
      );

      if (mounted) {
        Navigator.of(context).pop();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Successfully imported $savedCount tracks into "${_summary!.playlistName}"!'),
            backgroundColor: ArgonColors.mintGreen,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _statusText = 'Failed to save playlist: $e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = ArgonTheme.of(context);

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: GlassContainer(
        borderRadius: BorderRadius.circular(20),
        padding: const EdgeInsets.all(22),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600, maxHeight: 680),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: ArgonColors.accentIce.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Icon(Icons.playlist_add_rounded, color: ArgonColors.accentIce, size: 22),
                      ),
                      const SizedBox(width: 12),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            "Import Playlist",
                            style: TextStyle(
                              color: theme.textPrimary,
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          Text(
                            "Import from online playlist URL or CSV/JSON exports",
                            style: TextStyle(color: theme.textSecondary, fontSize: 12),
                          ),
                        ],
                      ),
                    ],
                  ),
                  IconButton(
                    icon: Icon(Icons.close_rounded, color: theme.textSecondary),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // Tab Selector
              if (_summary == null) ...[
                Row(
                  children: [
                    _buildTab(0, "Playlist Link / ID"),
                    const SizedBox(width: 8),
                    _buildTab(1, "Text / CSV / JSON"),
                  ],
                ),
                const SizedBox(height: 16),

                if (_selectedTab == 0)
                  TextField(
                    controller: _urlController,
                    style: TextStyle(color: theme.textPrimary, fontSize: 13),
                    decoration: InputDecoration(
                      hintText: "Paste any public playlist link or ID",
                      hintStyle: TextStyle(color: theme.textSecondary, fontSize: 13),
                      filled: true,
                      fillColor: theme.surfaceCard,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide(color: theme.borderSubtle),
                      ),
                      prefixIcon: Icon(Icons.link_rounded, color: theme.accent),
                    ),
                  )
                else
                  TextField(
                    controller: _fileContentController,
                    maxLines: 5,
                    style: TextStyle(color: theme.textPrimary, fontSize: 12),
                    decoration: InputDecoration(
                      hintText: "Paste exported playlist content (CSV headers: Title, Artist, Album or JSON array)",
                      hintStyle: TextStyle(color: theme.textSecondary, fontSize: 12),
                      filled: true,
                      fillColor: theme.surfaceCard,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide(color: theme.borderSubtle),
                      ),
                    ),
                  ),
                const SizedBox(height: 16),

                if (_statusText != null && _summary == null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text(
                      _statusText!,
                      style: TextStyle(
                        color: _statusText!.contains('Matching') ? theme.accent : Colors.redAccent,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),

                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: theme.accent,
                    foregroundColor: Colors.black,
                    minimumSize: const Size(double.infinity, 44),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  icon: _isLoading
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black),
                        )
                      : const Icon(Icons.search_rounded, size: 18),
                  label: Text(_isLoading ? "Processing..." : "Scan & Match Tracks"),
                  onPressed: _isLoading ? null : _startImport,
                ),
              ],

              // Review and Match Results List
              if (_summary != null) ...[
                // Summary Pills
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: theme.surfaceCard,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: theme.borderSubtle),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      _buildPill("Matched", _summary!.confidentCount, ArgonColors.mintGreen),
                      _buildPill("Uncertain", _summary!.uncertainCount, Colors.amberAccent),
                      _buildPill("Unmatched", _summary!.unmatchedCount, Colors.redAccent),
                    ],
                  ),
                ),
                const SizedBox(height: 12),

                Expanded(
                  child: ListView.builder(
                    itemCount: _summary!.results.length,
                    itemBuilder: (context, idx) {
                      final res = _summary!.results[idx];
                      final isSelected = _selectedIndices.contains(idx);
                      final isUnmatched = res.confidence == YouTubeMatchConfidence.unmatched;

                      return CheckboxListTile(
                        value: isSelected,
                        activeColor: theme.accent,
                        checkColor: Colors.black,
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        onChanged: isUnmatched
                            ? null
                            : (val) {
                                setState(() {
                                  if (val == true) {
                                    _selectedIndices.add(idx);
                                  } else {
                                    _selectedIndices.remove(idx);
                                  }
                                });
                              },
                        title: Text(
                          res.sourceTrack.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: theme.textPrimary,
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        subtitle: Text(
                          "${res.sourceTrack.artist} • ${res.matchReason}",
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: theme.textSecondary, fontSize: 11),
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 12),

                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: theme.textPrimary,
                          side: BorderSide(color: theme.borderSubtle),
                          minimumSize: const Size(0, 44),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        onPressed: () => setState(() => _summary = null),
                        child: const Text("Scan Another"),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: theme.accent,
                          foregroundColor: Colors.black,
                          minimumSize: const Size(0, 44),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        onPressed: _selectedIndices.isEmpty || _isLoading ? null : _savePlaylist,
                        child: Text("Import ${_selectedIndices.length} Tracks"),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTab(int index, String label) {
    final theme = ArgonTheme.of(context);
    final isSelected = _selectedTab == index;
    return Expanded(
      child: GestureDetector(
        onTap: () => setState(() => _selectedTab = index),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            color: isSelected ? theme.accent.withValues(alpha: 0.15) : theme.surfaceCard,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: isSelected ? theme.accent : theme.borderSubtle,
            ),
          ),
          child: Center(
            child: Text(
              label,
              style: TextStyle(
                color: isSelected ? theme.accent : theme.textSecondary,
                fontSize: 12,
                fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPill(String title, int count, Color color) {
    return Column(
      children: [
        Text(
          count.toString(),
          style: TextStyle(color: color, fontSize: 16, fontWeight: FontWeight.bold),
        ),
        Text(
          title,
          style: TextStyle(color: color.withValues(alpha: 0.8), fontSize: 11),
        ),
      ],
    );
  }
}
