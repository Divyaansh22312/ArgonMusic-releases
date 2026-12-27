import 'dart:async';
import 'dart:io';
import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart' hide RepeatMode;
import 'package:flutter/services.dart';
import '../../core/database/app_database.dart';
import '../../core/settings/app_settings.dart';
import '../../core/theme/argon_colors.dart';
import '../../core/theme/argon_theme.dart';
import '../../core/theme/argon_typography.dart';
import '../../core/theme/collection_palette.dart';
import '../../core/widgets/argon_artwork.dart';
import '../../core/widgets/argon_motion_widgets.dart';
import '../../domain/auth/youtube_library_sync_service.dart';
import '../../domain/models/music_models.dart';
import '../../domain/downloads/download_manager.dart';
import '../../domain/playlists/playlist_cover_models.dart';
import '../../domain/playlists/playlist_cover_service.dart';
import '../../domain/providers/youtube_music_provider.dart';
import '../../domain/recommendations/personalized_mix_service.dart';
import '../controllers/player_controller.dart';
import '../widgets/common/offline_badge.dart';
import '../widgets/common/argon_flow_header.dart';
import '../widgets/library/add_to_playlist_dialog.dart';
import '../widgets/player/clickable_artist_text.dart';
import '../widgets/common/swipeable_track_row.dart';
import '../widgets/player/track_context_menu.dart';
import '../widgets/player/track_share_dialog.dart';
import '../widgets/playlists/animated_playlist_cover.dart';
import '../widgets/playlists/collection_customizer_overlay.dart';
import '../widgets/playlists/cover_studio_dialog.dart';
import '../widgets/playlists/ipod_cover_flow_view.dart';
import 'fullscreen_now_playing.dart';
import '../widgets/playlists/playlist_cover_customizer_sheet.dart';
import 'home_screen.dart';

/// Editorial Album & Playlist detail screen styled after modern full-bleed
/// music collection pages with per-item curated color palettes (Obsidian Black,
/// Light Sky Blue, Midnight Cobalt, etc.) harmonized with ArgonMusic's theme.
class DetailScreen extends StatefulWidget {
  final dynamic item; // Album, Playlist, Artist, or LocalPlaylist
  final VoidCallback onBack;
  final PlayerController controller;
  final ValueChanged<dynamic>? onOpenDetail;

  const DetailScreen({
    super.key,
    required this.item,
    required this.onBack,
    required this.controller,
    this.onOpenDetail,
  });

  @override
  State<DetailScreen> createState() => _DetailScreenState();
}

class _DetailScreenState extends State<DetailScreen> {
  ArgonThemeData get theme => ArgonTheme.of(context);
  int? _hoveredIndex;
  List<Track> _tracks = [];
  Album? _resolvedAlbum;
  bool _isLoading = true;
  String? _errorMessage;
  bool _showPlaylistSearch = false;
  String _playlistFilter = '';
  bool _isSavingPlaylist = false;
  bool _savedToLibrary = false;
  bool _isAlbumSaved = false;
  bool _descriptionExpanded = false;
  Color? _artworkColor;
  String? _artworkColorUrl;
  final ScrollController _scrollController = ScrollController();
  final ValueNotifier<double> _scrollOffsetNotifier = ValueNotifier<double>(0.0);
  bool _showCollectionCustomizer = false;
  bool _coverFlowMode = false;
  CustomPlaylistCoverConfig? _customCollectionConfig;

  String get _collectionCustomizationId {
    final item = widget.item;
    if (item is LocalPlaylist) return item.id;
    if (item is Playlist) return item.id;
    if (item is Album) return 'album_${item.id.isNotEmpty ? item.id : item.title}';
    return 'collection_${item.hashCode}';
  }

  void _loadSavedCollectionCustomization() {
    _customCollectionConfig =
        PlaylistCoverService.instance.getSavedConfig(_collectionCustomizationId);
  }

  void _ensureArtworkColor(String? url) {
    final trimmed = url?.trim();
    if (trimmed == null || trimmed.isEmpty || _artworkColorUrl == trimmed) return;
    _artworkColorUrl = trimmed;
    final cached = ArtworkColorExtractor.peekCached(trimmed);
    if (cached != null) {
      _artworkColor = cached;
      return;
    }
    ArtworkColorExtractor.extract(trimmed).then((col) {
      if (mounted && col != null && _artworkColorUrl == trimmed && _artworkColor != col) {
        setState(() => _artworkColor = col);
      }
    });
  }

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScrollOffset);
    _loadSavedCollectionCustomization();
    DownloadManager.instance.addListener(_onDownloadChanged);
    widget.controller.addListener(_onControllerChanged);
    _loadRealTracks();
    _checkAlbumSavedState();
  }

  void _onScrollOffset() {
    if (_scrollController.hasClients) {
      _scrollOffsetNotifier.value = _scrollController.offset;
    }
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScrollOffset);
    _scrollController.dispose();
    _scrollOffsetNotifier.dispose();
    DownloadManager.instance.removeListener(_onDownloadChanged);
    widget.controller.removeListener(_onControllerChanged);
    super.dispose();
  }

  void _onControllerChanged() {
    if (!mounted) return;
    final current = widget.controller.currentTrack;
    if (current != null && current.durationMs > 0) {
      final idx = _tracks.indexWhere((t) => t.id == current.id);
      if (idx != -1 &&
          (_tracks[idx].durationMs != current.durationMs ||
              _tracks[idx].codec != current.codec)) {
        setState(() {
          _tracks[idx] = _tracks[idx].copyWith(
            durationMs: current.durationMs,
            codec: current.codec,
            bitrateKbps: current.bitrateKbps,
          );
        });
      }
    }
  }

  void _onDownloadChanged() {
    if (!mounted) return;
    final item = widget.item;
    if (item is Playlist &&
        (item.id == 'downloads' || item.title.toLowerCase() == 'downloads')) {
      _loadRealTracks();
    } else {
      setState(() {});
    }
  }

  @override
  void didUpdateWidget(covariant DetailScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.item != widget.item) {
      _resolvedAlbum = null;
      _descriptionExpanded = false;
      _savedToLibrary = false;
      _artworkColor = null;
      _artworkColorUrl = null;
      _showCollectionCustomizer = false;
      _loadSavedCollectionCustomization();
      _loadRealTracks();
      _checkAlbumSavedState();
    }
  }

  Future<void> _checkAlbumSavedState() async {
    final item = widget.item;
    if (item is! Album) return;
    final target = _resolvedAlbum ?? item;
    final saved = await widget.controller.database.isAlbumSaved(
      target.id,
      title: target.title,
      artistName: target.artistName,
    );
    if (mounted) {
      setState(() => _isAlbumSaved = saved);
    }
  }

  Future<void> _toggleSaveAlbum(Album album) async {
    if (_isAlbumSaved) {
      await widget.controller.database.unsaveAlbum(album.id);
      if (mounted) {
        setState(() => _isAlbumSaved = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Removed "${album.title}" from Library Albums')),
        );
      }
    } else {
      await widget.controller.database.saveAlbum(
        albumId: album.id.isNotEmpty ? album.id : '${album.artistName}_${album.title}',
        title: album.title,
        artistName: album.artistName,
        artistId: album.artistId,
        coverUrl: album.coverUrl,
        releaseYear: album.releaseYear,
        trackCount: _tracks.isNotEmpty ? _tracks.length : album.trackCount,
        genre: album.genre,
        description: album.description,
        sourceProviderId: album.sourceProviderId,
      );
      if (mounted) {
        setState(() => _isAlbumSaved = true);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Saved "${album.title}" to Library Albums')),
        );
      }
    }
  }

  Future<void> _loadRealTracks() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final item = widget.item;
      List<Track> resolved = [];
      Album? resolvedAlbum;

      if (item is Album) {
        if (item.sourceProviderId == 'local') {
          resolved = widget.controller.localProvider.tracksForAlbum(item);
          if (resolved.isEmpty) {
            final res = await widget.controller.repository.unifiedSearch(item.title);
            resolved = res.tracks
                .where((t) =>
                    t.albumName.toLowerCase().trim() ==
                    item.title.toLowerCase().trim())
                .toList();
          }
        } else if (item.sourceProviderId == 'subsonic') {
          final res = await widget.controller.repository.unifiedSearch(
            '${item.title} ${item.artistName}'.trim(),
          );
          resolved = res.tracks
              .where((t) =>
                  t.albumName.toLowerCase().trim() ==
                  item.title.toLowerCase().trim())
              .toList();
        } else {
          final page = await widget.controller.repository.youtubeProvider
              .resolveAlbumPage(item);
          if (page != null) {
            resolvedAlbum = page.album;
            resolved = page.tracks;
          }
          if (resolved.isEmpty &&
              YouTubeMusicProvider.isValidAlbumBrowseId(item.id)) {
            resolved = await widget.controller.repository.youtubeProvider
                .getAlbumTracks(item.id);
          }
        }
        if (resolved.isEmpty && HomeScreen.devMockDataEnabled) {
          resolved = List.generate(
            item.trackCount ?? 3,
            (i) => Track(
              id: '${item.id}_t${i + 1}',
              title: "${item.title} — Part ${i + 1}",
              artistName: item.artistName,
              albumName: item.title,
              durationMs: 240000 + i * 30000,
              coverUrl: item.coverUrl,
              sourceProviderId: item.sourceProviderId,
              isLossless: true,
              trackNumber: i + 1,
            ),
          );
        }
      } else if (item is Playlist) {
        if (item.id == 'liked_songs' ||
            item.title.toLowerCase() == 'liked songs') {
          final liked = await widget.controller.database.getAllLikedTracks();
          resolved = liked
              .map((t) => Track(
                    id: t.trackId,
                    title: t.title,
                    artistName: t.artistName,
                    albumName: t.albumName,
                    durationMs: t.durationMs,
                    coverUrl: t.coverUrl,
                    sourceProviderId: t.sourceProviderId,
                    isLossless: t.isLossless,
                    localPath: t.localPath,
                  ))
              .toList();
        } else if (item.id == 'downloads' ||
            item.title.toLowerCase() == 'downloads') {
          final completed = DownloadManager.instance.completedTasks;
          resolved = completed.map((t) => t.track).toList();
        } else if (item.id == 'history' ||
            item.title.toLowerCase() == 'history' ||
            item.title.toLowerCase() == 'listening history') {
          final hist = await widget.controller.database
              .getDeduplicatedListeningHistory(limit: 100);
          resolved = hist
              .map((h) => Track(
                    id: h.trackId,
                    title: h.title,
                    artistName: h.artistName,
                    albumName: h.albumName ?? '',
                    durationMs: h.durationMs,
                    coverUrl: h.coverUrl,
                    sourceProviderId: h.sourceProviderId,
                    isLossless: h.sourceProviderId != 'youtube',
                  ))
              .toList();
        } else if (item.tracks != null && item.tracks!.isNotEmpty) {
          resolved = List<Track>.from(item.tracks!);
        } else if (item.isAiGenerated) {
          final spec = PersonalizedMixService.findPresetById(
                item.id,
                title: item.title,
              ) ??
              PersonalizedMixSpec(
                id: item.id,
                title: item.title,
                subtitle: item.description ?? 'Personalized Mix',
                description:
                    item.description ?? 'Curated for your listening taste',
                vibe: item.mixVibe ?? 'daily',
                seedQueries: [item.title],
              );
          final generated =
              await widget.controller.generatePersonalizedMixPlaylist(spec);
          resolved = generated.tracks ?? <Track>[];
        } else if (YouTubeLibrarySyncService.isSyncedPlaylistId(item.id)) {
          resolved = await YouTubeLibrarySyncService.hydrateSyncedPlaylistTracks(
            widget.controller.database,
            playlistId: item.id,
            description: item.description,
          );
        } else {
          final dbTracks =
              await widget.controller.database.getTracksForPlaylist(item.id);
          if (dbTracks.isNotEmpty) {
            resolved = dbTracks
                .map((t) => Track(
                      id: t.trackId,
                      title: t.trackTitle,
                      artistName: t.artistName,
                      albumName: t.albumName,
                      durationMs: t.durationMs,
                      coverUrl: t.coverUrl,
                      sourceProviderId: t.sourceProviderId,
                      isLossless: t.isLossless || t.sourceProviderId != 'youtube',
                      localPath: t.localPath,
                    ))
                .toList();
          } else {
            final ytProvider = YouTubeMusicProvider();
            resolved = await ytProvider.getPlaylistTracks(item.id);
          }
        }
      } else if (item is LocalPlaylist) {
        if (YouTubeLibrarySyncService.isSyncedPlaylistId(item.id)) {
          resolved = await YouTubeLibrarySyncService.hydrateSyncedPlaylistTracks(
            widget.controller.database,
            playlistId: item.id,
            description: item.description,
          );
        } else {
          final dbTracks =
              await widget.controller.database.getTracksForPlaylist(item.id);
          resolved = dbTracks
              .map((t) => Track(
                    id: t.trackId,
                    title: t.trackTitle,
                    artistName: t.artistName,
                    albumName: t.albumName,
                    durationMs: t.durationMs,
                    coverUrl: t.coverUrl,
                    sourceProviderId: t.sourceProviderId,
                    isLossless: t.isLossless || t.sourceProviderId != 'youtube',
                    localPath: t.localPath,
                  ))
              .toList();
        }
      } else if (item is Artist) {
        final res = await widget.controller.repository.unifiedSearch(item.name);
        resolved = res.tracks
            .where((t) =>
                t.artistName.toLowerCase().contains(item.name.toLowerCase()))
            .take(25)
            .toList();
        if (resolved.isEmpty) {
          resolved = res.tracks.take(20).toList();
        }
      } else if (item is Map<String, dynamic>) {
        final id = item['id'] as String? ?? '';
        final dbTracks =
            await widget.controller.database.getTracksForPlaylist(id);
        resolved = dbTracks
            .map((t) => Track(
                  id: t.trackId,
                  title: t.trackTitle,
                  artistName: t.artistName,
                  albumName: t.albumName,
                  durationMs: t.durationMs,
                  coverUrl: t.coverUrl,
                  sourceProviderId: t.sourceProviderId,
                  isLossless: t.sourceProviderId != 'youtube',
                ))
            .toList();
      }

      if (mounted) {
        setState(() {
          _resolvedAlbum = resolvedAlbum;
          _tracks = resolved;
          _isLoading = false;
        });
        if (resolvedAlbum != null) {
          _checkAlbumSavedState();
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorMessage = "Failed to load collection: $e";
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _refreshAiMix(Playlist playlist) async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });
    try {
      final spec = PersonalizedMixService.findPresetById(
            playlist.id,
            title: playlist.title,
          ) ??
          PersonalizedMixSpec(
            id: playlist.id,
            title: playlist.title,
            subtitle: playlist.description ?? 'Personalized Mix',
            description:
                playlist.description ?? 'Curated for your listening taste',
            vibe: playlist.mixVibe ?? 'daily',
            seedQueries: [playlist.title],
          );
      final used = _tracks.map(PersonalizedMixService.trackKey).toSet();
      final refreshed = await widget.controller.generatePersonalizedMixPlaylist(
        spec,
        excludeTrackKeys: used,
      );
      if (mounted) {
        setState(() {
          _tracks = refreshed.tracks ?? _tracks;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _errorMessage = 'Could not refresh mix: $e';
        });
      }
    }
  }

  Future<void> _savePlaylistToLibrary(Playlist playlist) async {
    if (_isSavingPlaylist || _tracks.isEmpty) return;
    setState(() => _isSavingPlaylist = true);
    try {
      final newId = 'pl_saved_${DateTime.now().millisecondsSinceEpoch}';
      await widget.controller.database.createPlaylist(
        id: newId,
        name: playlist.title,
        description:
            playlist.description ?? 'Saved from ${playlist.ownerName ?? 'Argon'}',
      );
      int orderIdx = 0;
      for (final t in _tracks) {
        await widget.controller.database.addTrackToPlaylist(
          LocalPlaylistTracksCompanion.insert(
            id: '${newId}_${t.id}_$orderIdx',
            playlistId: newId,
            trackId: t.id,
            trackTitle: t.title,
            artistName: t.artistName,
            albumName: t.albumName,
            durationMs: t.durationMs,
            coverUrl: Value(t.coverUrl),
            sourceProviderId: t.sourceProviderId,
            sortOrder: Value(orderIdx),
          ),
        );
        orderIdx++;
      }
      if (mounted) {
        setState(() {
          _isSavingPlaylist = false;
          _savedToLibrary = true;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text(
                  'Saved "${playlist.title}" (${_tracks.length} tracks) to Your Library!')),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isSavingPlaylist = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to save playlist: $e')),
        );
      }
    }
  }

  Future<void> _showAddSongsToPlaylistDialog(String playlistId, String playlistTitle) async {
    final searchCtrl = TextEditingController();
    List<Track> results = widget.controller.localProvider.scannedTracks.take(15).toList();
    bool searching = false;
    final addedIds = _tracks.map((t) => t.id).toSet();

    try {
      await showDialog<void>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setDlgState) {
            Future<void> runQuery(String q) async {
              final trimmed = q.trim();
              if (trimmed.isEmpty) {
                setDlgState(() {
                  searching = false;
                  results = widget.controller.localProvider.scannedTracks.take(15).toList();
                });
                return;
              }
              setDlgState(() => searching = true);
              try {
                final res = await widget.controller.repository.unifiedSearch(trimmed);
                if (ctx.mounted) {
                  setDlgState(() {
                    results = res.tracks.take(20).toList();
                    searching = false;
                  });
                }
              } catch (_) {
                if (ctx.mounted) setDlgState(() => searching = false);
              }
            }

            return Dialog(
              backgroundColor: theme.surfaceCard,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
                side: BorderSide(color: theme.borderLight),
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520, maxHeight: 540),
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.playlist_add_rounded, color: theme.accent, size: 22),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Add Songs to "$playlistTitle"',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: theme.textPrimary,
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          IconButton(
                            icon: Icon(Icons.close_rounded, color: theme.textMuted),
                            onPressed: () => Navigator.of(ctx).pop(),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: searchCtrl,
                        autofocus: true,
                        onSubmitted: runQuery,
                        style: TextStyle(color: theme.textPrimary, fontSize: 14),
                        decoration: InputDecoration(
                          hintText: 'Search songs or artists to add...',
                          hintStyle: TextStyle(color: theme.textMuted, fontSize: 13),
                          prefixIcon: Icon(Icons.search_rounded, color: theme.textMuted),
                          suffixIcon: IconButton(
                            icon: Icon(Icons.arrow_forward_rounded, color: theme.accent),
                            onPressed: () => runQuery(searchCtrl.text),
                          ),
                          filled: true,
                          fillColor: theme.surfaceElevated,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(color: theme.borderSubtle),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Expanded(
                        child: searching
                            ? Center(child: CircularProgressIndicator(color: theme.accent))
                            : results.isEmpty
                                ? Center(
                                    child: Text(
                                      'Search for any song above and click + to add it.',
                                      style: TextStyle(color: theme.textMuted, fontSize: 13),
                                    ),
                                  )
                                : ListView.separated(
                                    itemCount: results.length,
                                    separatorBuilder: (_, __) => Divider(height: 1, color: theme.borderSubtle),
                                    itemBuilder: (_, idx) {
                                      final t = results[idx];
                                      final already = addedIds.contains(t.id);
                                      return ListTile(
                                        contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                                        leading: ArgonArtworkImage(
                                          url: t.coverUrl,
                                          width: 42,
                                          height: 42,
                                          borderRadius: BorderRadius.circular(8),
                                          fallbackIcon: Icons.music_note_rounded,
                                        ),
                                        title: Text(
                                          t.title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(color: theme.textPrimary, fontWeight: FontWeight.w600, fontSize: 13.5),
                                        ),
                                        subtitle: Text(
                                          t.artistName,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(color: theme.textSecondary, fontSize: 12),
                                        ),
                                        trailing: IconButton(
                                          icon: Icon(
                                            already ? Icons.check_circle_rounded : Icons.add_circle_outline_rounded,
                                            color: already ? ArgonColors.success : theme.accent,
                                          ),
                                          onPressed: already
                                              ? null
                                              : () async {
                                                  final entryId = '${playlistId}_${t.id}_${DateTime.now().millisecondsSinceEpoch}';
                                                  await widget.controller.database.addTrackToPlaylist(
                                                    LocalPlaylistTracksCompanion.insert(
                                                      id: entryId,
                                                      playlistId: playlistId,
                                                      trackId: t.id,
                                                      trackTitle: t.title,
                                                      artistName: t.artistName,
                                                      albumName: t.albumName,
                                                      durationMs: t.durationMs,
                                                      coverUrl: Value(t.coverUrl),
                                                      sourceProviderId: t.sourceProviderId,
                                                      isLossless: Value(t.isLossless),
                                                      localPath: Value(t.localPath),
                                                      sortOrder: Value(_tracks.length),
                                                    ),
                                                  );
                                                  addedIds.add(t.id);
                                                  if (mounted) {
                                                    setState(() => _tracks = [..._tracks, t]);
                                                  }
                                                  if (ctx.mounted) setDlgState(() {});
                                                },
                                        ),
                                      );
                                    },
                                  ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      );
    } finally {
      searchCtrl.dispose();
    }
  }

  Widget _buildPlaylistCollageArtwork(
      List<String> urls, double size, Color accentColor) {
    final padded = List<String>.generate(4, (i) => urls[i % urls.length]);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(
            color: accentColor.withValues(alpha: 0.32),
            blurRadius: 24,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: GridView.count(
          crossAxisCount: 2,
          physics: const NeverScrollableScrollPhysics(),
          padding: EdgeInsets.zero,
          mainAxisSpacing: 0,
          crossAxisSpacing: 0,
          children: padded.map((url) {
            return ArgonArtworkImage(
              url: url,
              width: size / 2,
              height: size / 2,
              targetResolution: 600,
              borderRadius: BorderRadius.zero,
              fallbackIcon: Icons.music_note_rounded,
            );
          }).toList(),
        ),
      ),
    );
  }

  String _formatDuration(int ms) {
    if (ms <= 0) return "-";
    return DurationParser.format(ms);
  }

  String _formatTotalDuration(List<Track> tracks) {
    final knownTracks = tracks.where((t) => t.durationMs > 0).toList();
    final totalMs = knownTracks.fold<int>(0, (sum, t) => sum + t.durationMs);
    if (totalMs <= 0) return "";
    final totalSec = totalMs ~/ 1000;
    final totalMin = totalSec ~/ 60;
    final hours = totalMin ~/ 60;
    final mins = totalMin % 60;

    if (hours > 0) {
      return "$hours hr $mins min";
    }
    if (mins > 0) {
      return "$mins min";
    }
    return "$totalSec sec";
  }

  Future<void> _showPlaylistSplitterSheet(
      String playlistId, String baseTitle) async {
    String mode = 'track_count';
    int maxTracks = 15;
    int maxMinutes = 30;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          title: const Text('Playlist Splitter'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                value: mode,
                items: const [
                  DropdownMenuItem(value: 'artist', child: Text('Split by Artist')),
                  DropdownMenuItem(
                      value: 'source', child: Text('Split by Genre / Source')),
                  DropdownMenuItem(
                      value: 'duration', child: Text('Split by Max Duration')),
                  DropdownMenuItem(
                      value: 'track_count',
                      child: Text('Split by Number of Tracks')),
                ],
                onChanged: (v) {
                  if (v != null) setDlgState(() => mode = v);
                },
                decoration: const InputDecoration(labelText: 'Split Strategy'),
              ),
              const SizedBox(height: 12),
              if (mode == 'track_count')
                DropdownButtonFormField<int>(
                  value: maxTracks,
                  items: [10, 15, 25, 40]
                      .map((n) => DropdownMenuItem(
                          value: n, child: Text('$n tracks per playlist')))
                      .toList(),
                  onChanged: (v) => setDlgState(() => maxTracks = v ?? 15),
                  decoration: const InputDecoration(labelText: 'Chunk Size'),
                ),
              if (mode == 'duration')
                DropdownButtonFormField<int>(
                  value: maxMinutes,
                  items: [15, 30, 45, 60]
                      .map((n) => DropdownMenuItem(
                          value: n,
                          child: Text('$n minutes max per playlist')))
                      .toList(),
                  onChanged: (v) => setDlgState(() => maxMinutes = v ?? 30),
                  decoration: const InputDecoration(labelText: 'Max Duration'),
                ),
            ],
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Cancel')),
            FilledButton(
              onPressed: () async {
                Navigator.of(ctx).pop();
                await _executeSplit(baseTitle, mode,
                    maxTracks: maxTracks, maxMinutes: maxMinutes);
              },
              child: const Text('Split Playlist'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _executeSplit(
    String baseTitle,
    String mode, {
    required int maxTracks,
    required int maxMinutes,
  }) async {
    final Map<String, List<Track>> buckets = {};
    if (mode == 'artist') {
      for (final t in _tracks) {
        final key =
            t.artistName.trim().isNotEmpty ? t.artistName.trim() : 'Various';
        buckets.putIfAbsent(key, () => []).add(t);
      }
    } else if (mode == 'source') {
      for (final t in _tracks) {
        final key = t.isLossless
            ? 'Hi-Res Lossless'
            : (t.sourceProviderId == 'local'
                ? 'Local Collection'
                : 'Streaming Picks');
        buckets.putIfAbsent(key, () => []).add(t);
      }
    } else if (mode == 'duration') {
      int part = 1;
      int curMs = 0;
      final limitMs = maxMinutes * 60 * 1000;
      for (final t in _tracks) {
        final dur = t.durationMs > 0 ? t.durationMs : 210000;
        if (buckets['Part $part'] != null && curMs + dur > limitMs) {
          part++;
          curMs = 0;
        }
        buckets.putIfAbsent('Part $part', () => []).add(t);
        curMs += dur;
      }
    } else {
      for (int i = 0; i < _tracks.length; i += maxTracks) {
        final part = (i ~/ maxTracks) + 1;
        buckets['Part $part'] =
            _tracks.sublist(i, (i + maxTracks).clamp(0, _tracks.length));
      }
    }

    int created = 0;
    for (final entry in buckets.entries) {
      if (entry.value.isEmpty) continue;
      final newId =
          'pl_split_${DateTime.now().millisecondsSinceEpoch}_$created';
      await widget.controller.database.createPlaylist(
        id: newId,
        name: '$baseTitle · ${entry.key}',
        description: 'Split from $baseTitle (${entry.value.length} tracks)',
      );
      int orderIdx = 0;
      for (final t in entry.value) {
        await widget.controller.database.addTrackToPlaylist(
          LocalPlaylistTracksCompanion.insert(
            id: '${newId}_${t.id}_$orderIdx',
            playlistId: newId,
            trackId: t.id,
            trackTitle: t.title,
            artistName: t.artistName,
            albumName: t.albumName,
            durationMs: t.durationMs,
            coverUrl: Value(t.coverUrl),
            sourceProviderId: t.sourceProviderId,
            sortOrder: Value(orderIdx),
          ),
        );
        orderIdx++;
      }
      created++;
    }
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text('Split into $created new playlists in Your Library!')),
      );
    }
  }

  Widget _buildCircleOverlayButton({
    required CollectionPalette palette,
    required IconData icon,
    required String tooltip,
    required VoidCallback onPressed,
    Color? iconColor,
  }) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: palette.overlayButtonBg,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          child: SizedBox(
            width: 38,
            height: 38,
            child: Icon(icon,
                color: iconColor ?? palette.overlayButtonFg, size: 20),
          ),
        ),
      ),
    );
  }

  Widget _buildSkeletonRows(CollectionPalette palette, bool isMobile) {
    return SliverPadding(
      padding: EdgeInsets.symmetric(horizontal: isMobile ? 16 : 32, vertical: 8),
      sliver: SliverList(
        delegate: SliverChildBuilderDelegate(
          (context, index) {
            return Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 14),
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: palette.divider)),
              ),
              child: Row(
                children: [
                  Container(
                    width: 22,
                    height: 12,
                    decoration: BoxDecoration(
                      color: palette.textPrimary.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Container(
                      height: 14,
                      decoration: BoxDecoration(
                        color: palette.textPrimary.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                  ),
                  const SizedBox(width: 24),
                  Container(
                    width: 36,
                    height: 12,
                    decoration: BoxDecoration(
                      color: palette.textPrimary.withValues(alpha: 0.10),
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ],
              ),
            );
          },
          childCount: 6,
        ),
      ),
    );
  }

  void _shareCollection(String title, String artistName) {
    final item = widget.item;
    String? coverUrl;
    String? id;
    String type = 'album';
    if (item is Album) {
      coverUrl = _resolvedAlbum?.coverUrl ?? item.coverUrl;
      id = item.id;
      type = 'album';
    } else if (item is Playlist) {
      coverUrl = item.coverUrl;
      id = item.id;
      type = 'playlist';
    } else if (item is LocalPlaylist) {
      coverUrl = _tracks.isNotEmpty ? _tracks.first.coverUrl : null;
      id = item.id;
      type = 'playlist';
    }
    TrackShareDialog.showCollection(
      context,
      type: type,
      title: title,
      subtitle: artistName,
      coverUrl: coverUrl,
      id: id,
    );
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final activeAlbum = item is Album ? (_resolvedAlbum ?? item) : null;

    String title = "Collection";
    String artistName = "";
    String? artistId;
    String typeLabel = "ALBUM";
    String? descriptionLine;
    String? coverUrl;
    String? releaseYear;
    String? genre;
    bool isExplicit = false;

    if (activeAlbum != null) {
      title = activeAlbum.title;
      artistName = activeAlbum.artistName;
      artistId = activeAlbum.artistId;
      typeLabel = (activeAlbum.albumType?.toUpperCase() == 'SINGLE' ||
              activeAlbum.albumType?.toUpperCase() == 'EP')
          ? 'ALBUM'
          : 'ALBUM';
      coverUrl = activeAlbum.coverUrl ??
          (_tracks.isNotEmpty ? _tracks.first.coverUrl : null);
      releaseYear = activeAlbum.releaseYear?.toString();
      genre = activeAlbum.genre;
      descriptionLine = activeAlbum.description;
      isExplicit = activeAlbum.isExplicit;
    } else if (item is Playlist) {
      title = item.title;
      descriptionLine = item.description;
      if (item.id == 'liked_songs' ||
          item.title.toLowerCase() == 'liked songs') {
        artistName = "Your Favorite Tracks";
        typeLabel = "LIKED SONGS";
      } else if (item.id == 'downloads' ||
          item.title.toLowerCase() == 'downloads') {
        artistName = "Offline Tracks";
        typeLabel = "DOWNLOADS";
      } else if (item.id == 'history' ||
          item.title.toLowerCase() == 'history' ||
          item.title.toLowerCase() == 'listening history') {
        artistName = "Listening History";
        typeLabel = "HISTORY";
      } else if (item.isAiGenerated) {
        artistName = item.ownerName ?? "Made for You • Argon";
        typeLabel = "MADE FOR YOU • MIX";
      } else if (item.sourceProviderId == 'local') {
        artistName = AppSettings().formatPlaylistCreatorDescription(item.description);
        descriptionLine = null;
        typeLabel = "PLAYLIST";
      } else {
        artistName = item.ownerName ?? "Playlist";
        typeLabel = "PLAYLIST";
      }
      coverUrl = item.coverUrl;
    } else if (item is LocalPlaylist) {
      title = item.name;
      artistName = AppSettings().formatPlaylistCreatorDescription(item.description);
      descriptionLine = null;
      typeLabel = "PLAYLIST";
    } else if (item is Artist) {
      title = item.name;
      artistName = "Artist";
      typeLabel = "ARTIST";
      coverUrl = item.avatarUrl;
    } else if (item is Map<String, dynamic>) {
      title = item["name"] ?? "Playlist";
      artistName = "Collection";
      typeLabel = "PLAYLIST";
    }

    final isPlaylistView = item is Playlist || item is LocalPlaylist;
    final filterLower = _playlistFilter.trim().toLowerCase();
    final visibleTracks = filterLower.isEmpty
        ? _tracks
        : _tracks.where((t) {
            return t.title.toLowerCase().contains(filterLower) ||
                t.artistName.toLowerCase().contains(filterLower) ||
                t.albumName.toLowerCase().contains(filterLower);
          }).toList();

    final trackCoverUrls = <String>[
      ..._tracks.map((t) => t.coverUrl ?? '').where((u) => u.isNotEmpty),
      if (item is Playlist) ...item.coverUrls.where((u) => u.isNotEmpty),
    ];
    final uniqueCoverUrls = <String>[];
    final seenArt = <String>{};
    for (final u in trackCoverUrls) {
      if (seenArt.add(u)) {
        uniqueCoverUrls.add(u);
        if (uniqueCoverUrls.length >= 4) break;
      }
    }

    final effectiveArtworkUrl =
        (coverUrl != null && coverUrl.isNotEmpty)
            ? coverUrl
            : (uniqueCoverUrls.isNotEmpty ? uniqueCoverUrls.first : null);
    _ensureArtworkColor(effectiveArtworkUrl);
    final customAccentOverride = _customCollectionConfig?.accentColorValue != null
        ? Color(_customCollectionConfig!.accentColorValue!)
        : null;
    final palette = CollectionPalette.resolve(
      key: '${activeAlbum?.id ?? title}|$artistName',
      theme: theme,
      artworkTint: customAccentOverride ?? _artworkColor,
    );

    final hasLossless = _tracks.any((t) => t.isLossless);
    final totalDurationStr = _formatTotalDuration(_tracks);

    final effectiveBlurb = (descriptionLine != null &&
            descriptionLine.trim().isNotEmpty)
        ? descriptionLine.trim()
        : (activeAlbum != null && _tracks.isNotEmpty
            ? '${activeAlbum.albumType ?? 'Album'} by $artistName'
                '${releaseYear != null ? ' ($releaseYear)' : ''} · '
                '${_tracks.length} ${_tracks.length == 1 ? 'song' : 'songs'}'
                '${totalDurationStr.isNotEmpty ? ' · $totalDurationStr' : ''}.'
            : null);

    return LayoutBuilder(
      builder: (context, constraints) {
        final isMobile = constraints.maxWidth < 640;
        final heroExpandedHeight = isMobile ? 360.0 : 200.0;

        Widget buildArtworkWidget(double size, {bool fullBleed = false}) {
          final radius =
              fullBleed ? BorderRadius.zero : BorderRadius.circular(18);
          final customImg = _customCollectionConfig?.customImagePath;
          if (customImg != null && customImg.isNotEmpty && File(customImg).existsSync()) {
            return ClipRRect(
              borderRadius: radius,
              child: Image.file(
                File(customImg),
                width: size,
                height: size,
                fit: BoxFit.cover,
              ),
            );
          }
          final plId = item is LocalPlaylist
              ? item.id
              : (item is Playlist ? item.id : null);
          final hasCustomCover = plId != null &&
              (AppSettings().getCustomPlaylistCover(plId) != null ||
                  PlaylistCoverService.instance.getSavedConfig(plId) != null);

          if ((item is LocalPlaylist ||
                  (item is Playlist && (coverUrl == null || coverUrl.isEmpty))) &&
              !hasCustomCover &&
              uniqueCoverUrls.isNotEmpty) {
            if (uniqueCoverUrls.length == 1) {
              return ArgonArtworkImage(
                url: uniqueCoverUrls.first,
                width: size,
                height: size,
                fit: BoxFit.cover,
                targetResolution: 1200,
                borderRadius: radius,
                showDepthShadow: !fullBleed,
                depthShadowColor: palette.heroTop,
                showGlassBorder: !fullBleed,
                fallbackIcon: Icons.queue_music_rounded,
              );
            }
            if (fullBleed) {
              final padded =
                  List<String>.generate(4, (i) => uniqueCoverUrls[i % uniqueCoverUrls.length]);
              return GridView.count(
                crossAxisCount: 2,
                physics: const NeverScrollableScrollPhysics(),
                padding: EdgeInsets.zero,
                children: padded
                    .map((u) => ArgonArtworkImage(
                          url: u,
                          width: size / 2,
                          height: size / 2,
                          targetResolution: 600,
                          borderRadius: BorderRadius.zero,
                          showGlassBorder: false,
                        ))
                    .toList(),
              );
            }
            return _buildPlaylistCollageArtwork(
                uniqueCoverUrls, size, palette.accentHighlight);
          }
          if (plId != null &&
              (item is LocalPlaylist ||
                  (item is Playlist && (coverUrl == null || coverUrl.isEmpty)))) {
            final resolvedPlaylistId = plId;
            return GestureDetector(
              onTap: () {
                PlaylistCoverCustomizerSheet.show(
                  context,
                  playlistId: resolvedPlaylistId,
                  playlistTitle: title,
                  trackCoverUrls: uniqueCoverUrls,
                );
              },
              child: AnimatedPlaylistCover(
                playlistId: resolvedPlaylistId,
                title: title,
                fallbackColorValue: item is LocalPlaylist ? item.colorValue : null,
                fallbackIconCode: item is LocalPlaylist ? item.iconCode : null,
                trackCoverUrls: uniqueCoverUrls,
                width: size,
                height: size,
                borderRadius: radius,
              ),
            );
          }
          return ArgonArtworkImage(
            url: coverUrl,
            width: size,
            height: size,
            fit: BoxFit.cover,
            targetResolution: 1200,
            borderRadius: item is Artist && !fullBleed
                ? BorderRadius.circular(size / 2)
                : radius,
            showDepthShadow: !fullBleed,
            depthShadowColor: palette.heroTop,
            showGlassBorder: !fullBleed,
            fallbackIcon: item is Artist
                ? Icons.person_rounded
                : (item is Album
                    ? Icons.album_rounded
                    : Icons.queue_music_rounded),
          );
        }

        final isAlbumView = activeAlbum != null;
        final isUserCreatedPlaylist = (item is LocalPlaylist) ||
            (item is Playlist &&
                item.sourceProviderId == 'local' &&
                item.id != 'liked_songs' &&
                item.id != 'downloads' &&
                item.id != 'history' &&
                !item.isAiGenerated);
        final createdPlaylistId = item is LocalPlaylist
            ? item.id
            : (isUserCreatedPlaylist ? (item as Playlist).id : null);
        // Always paint albums and playlists with a rich atmospheric background derived from cover art colors
        final effectiveBg = palette.background;

        return Scaffold(
          backgroundColor: effectiveBg,
          body: Stack(
            children: [
              ArgonFlowBackdrop(
                scrollOffset: _scrollOffsetNotifier,
                accentColor: customAccentOverride ?? palette.heroTop,
                baseColor: effectiveBg,
                coverUrl: effectiveArtworkUrl,
                enabled: true,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 420),
                  curve: Curves.easeOutCubic,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        palette.heroTop.withValues(alpha: theme.isLight ? 0.36 : 0.48),
                        palette.heroMid.withValues(alpha: theme.isLight ? 0.28 : 0.44),
                        effectiveBg.withValues(alpha: 0.90),
                      ],
                      stops: const [0.0, 0.36, 0.80],
                    ),
                  ),
                  child: ListenableBuilder(
                  listenable: widget.controller,
                  builder: (context, _) {
                    final isPlayingThisCollection = widget.controller.isPlaying &&
                        _tracks.any(
                            (t) => t.id == widget.controller.currentTrack?.id);

                    return CustomScrollView(
                      controller: _scrollController,
                      cacheExtent: 1200,
                      physics: AppSettings().scrollPhysics,
                      slivers: [
                        // 1. Immersive Full-Bleed / Atmospheric Hero Artwork + Floating SS Top Controls
                        SliverAppBar(
                          pinned: true,
                          expandedHeight: heroExpandedHeight,
                          backgroundColor: Colors.transparent,
                          surfaceTintColor: Colors.transparent,
                          leadingWidth: 58,
                          leading: Padding(
                            padding: const EdgeInsets.only(left: 12, top: 6, bottom: 6),
                            child: _buildCircleOverlayButton(
                              palette: palette,
                              icon: Icons.arrow_back_rounded,
                              tooltip: 'Back',
                              onPressed: widget.onBack,
                            ),
                          ),
                          actions: [
                            if (_tracks.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(right: 6),
                                child: _buildCircleOverlayButton(
                                  palette: palette,
                                  icon: _coverFlowMode
                                      ? Icons.view_list_rounded
                                      : Icons.view_carousel_rounded,
                                  tooltip: _coverFlowMode
                                      ? 'List View'
                                      : 'iPod Cover Flow View',
                                  iconColor: _coverFlowMode
                                      ? palette.accentHighlight
                                      : palette.overlayButtonFg,
                                  onPressed: () {
                                    setState(() => _coverFlowMode = !_coverFlowMode);
                                    AppSettings().setPlaylistViewMode(
                                      _coverFlowMode ? 'cover_flow' : 'list',
                                    );
                                  },
                                ),
                              ),
                            if (typeLabel != 'DOWNLOADS' && _tracks.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(right: 6),
                                child: _buildCircleOverlayButton(
                                  palette: palette,
                                  icon: DownloadManager.instance.areAllTracksDownloaded(_tracks)
                                      ? Icons.download_done_rounded
                                      : Icons.download_for_offline_rounded,
                                  tooltip: 'Download All Songs',
                                  iconColor: DownloadManager.instance.areAllTracksDownloaded(_tracks)
                                      ? const Color(0xFF10B981)
                                      : palette.overlayButtonFg,
                                  onPressed: () {
                                    final queued = DownloadManager.instance.downloadAllTracks(_tracks);
                                    if (mounted) {
                                      ScaffoldMessenger.of(context).showSnackBar(
                                        SnackBar(
                                          content: Text(queued > 0
                                              ? 'Downloading $queued song${queued == 1 ? '' : 's'}...'
                                              : 'All songs are already downloaded!'),
                                        ),
                                      );
                                    }
                                  },
                                ),
                              ),
                            if (item is Album || item is Playlist || item is LocalPlaylist)
                              Padding(
                                padding: const EdgeInsets.only(right: 6),
                                child: _buildCircleOverlayButton(
                                  palette: palette,
                                  icon: Icons.palette_rounded,
                                  tooltip: 'Customize Colors & Artwork',
                                  iconColor: _showCollectionCustomizer
                                      ? palette.accentHighlight
                                      : palette.overlayButtonFg,
                                  onPressed: () => setState(() {
                                    _showCollectionCustomizer = !_showCollectionCustomizer;
                                  }),
                                ),
                              ),
                      if (activeAlbum != null)
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: _buildCircleOverlayButton(
                            palette: palette,
                            icon: _isAlbumSaved
                                ? Icons.check_rounded
                                : Icons.add_rounded,
                            tooltip: _isAlbumSaved
                                ? 'Saved in Library'
                                : 'Save Album to Library',
                            iconColor: _isAlbumSaved
                                ? palette.accentHighlight
                                : palette.overlayButtonFg,
                            onPressed: () => _toggleSaveAlbum(activeAlbum),
                          ),
                        )
                      else if (isUserCreatedPlaylist && createdPlaylistId != null)
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: _buildCircleOverlayButton(
                            palette: palette,
                            icon: Icons.add_rounded,
                            tooltip: 'Add Songs to Playlist',
                            onPressed: () =>
                                _showAddSongsToPlaylistDialog(createdPlaylistId, title),
                          ),
                        )
                      else if (item is Playlist &&
                          !isUserCreatedPlaylist &&
                          item.id != 'liked_songs' &&
                          item.id != 'downloads' &&
                          item.id != 'history' &&
                          _tracks.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: _buildCircleOverlayButton(
                            palette: palette,
                            icon: _savedToLibrary
                                ? Icons.check_rounded
                                : Icons.add_rounded,
                            tooltip: _savedToLibrary
                                ? 'Saved to Library'
                                : 'Save Playlist',
                            iconColor: _savedToLibrary
                                ? palette.accentHighlight
                                : palette.overlayButtonFg,
                            onPressed: _savedToLibrary
                                ? () {}
                                : () => _savePlaylistToLibrary(item),
                          ),
                        ),
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: _buildCircleOverlayButton(
                          palette: palette,
                          icon: Icons.share_rounded,
                          tooltip: 'Share',
                          onPressed: () => _shareCollection(title, artistName),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.only(right: 12),
                        child: PopupMenuButton<String>(
                          tooltip: 'More options',
                          color: theme.surfaceCard,
                          icon: Container(
                            width: 38,
                            height: 38,
                            decoration: BoxDecoration(
                              color: palette.overlayButtonBg,
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              Icons.more_vert_rounded,
                              color: palette.overlayButtonFg,
                              size: 20,
                            ),
                          ),
                          onSelected: (val) async {
                            if (val == 'queue' && _tracks.isNotEmpty) {
                              for (final t in _tracks) {
                                widget.controller.addToQueue(t);
                              }
                              if (mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                      content: Text(
                                          'Added ${_tracks.length} tracks to queue.')),
                                );
                              }
                            } else if (val == 'download' && _tracks.isNotEmpty) {
                              final queued = DownloadManager.instance.downloadAllTracks(_tracks);
                              if (mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                      content: Text(queued > 0
                                          ? 'Queued $queued tracks for offline download.'
                                          : 'All tracks already downloaded!')),
                                );
                              }
                            } else if (val == 'download_mvs' && _tracks.isNotEmpty) {
                              if (mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      'Downloading music videos for ${_tracks.length} tracks in background...',
                                    ),
                                  ),
                                );
                              }
                              unawaited(DownloadManager.instance.downloadAllMusicVideos(_tracks));
                            } else if (val == 'artist' &&
                                artistName.isNotEmpty) {
                              final srcId = activeAlbum?.sourceProviderId ?? 'youtube';
                              widget.onOpenDetail?.call(Artist(
                                id: artistId ?? artistName,
                                name: artistName,
                                sourceProviderId: srcId,
                              ));
                            } else if (val == 'cover' &&
                                (item is LocalPlaylist || item is Playlist)) {
                              final plId = item is LocalPlaylist
                                  ? item.id
                                  : (item as Playlist).id;
                              final changed = await CoverStudioDialog.show(
                                context,
                                playlistId: plId,
                                initialTitle: title,
                              );
                              if (changed && mounted) setState(() {});
                            } else if (val == 'split' &&
                                item is LocalPlaylist &&
                                _tracks.length >= 2) {
                              await _showPlaylistSplitterSheet(item.id, title);
                            } else if (val == 'refresh' &&
                                item is Playlist &&
                                item.isAiGenerated) {
                              await _refreshAiMix(item);
                            }
                          },
                          itemBuilder: (ctx) => [
                            if (activeAlbum != null && artistName.isNotEmpty)
                              PopupMenuItem(
                                value: 'artist',
                                child: Text('Go to $artistName',
                                    style: TextStyle(color: theme.textPrimary)),
                              ),
                            if (_tracks.isNotEmpty)
                              PopupMenuItem(
                                value: 'queue',
                                child: Text('Add all to queue',
                                    style: TextStyle(color: theme.textPrimary)),
                              ),
                            if (typeLabel != 'DOWNLOADS' && _tracks.isNotEmpty)
                              PopupMenuItem(
                                value: 'download',
                                child: Text('Download all songs',
                                    style: TextStyle(color: theme.textPrimary)),
                              ),
                            if (_tracks.isNotEmpty)
                              PopupMenuItem(
                                value: 'download_mvs',
                                child: Text('Download all music videos (offline MV)',
                                    style: TextStyle(color: theme.textPrimary)),
                              ),
                            if (item is Playlist && item.isAiGenerated)
                              PopupMenuItem(
                                value: 'refresh',
                                child: Text('Refresh Mix',
                                    style: TextStyle(color: theme.textPrimary)),
                              ),
                            if (item is LocalPlaylist || item is Playlist)
                              PopupMenuItem(
                                value: 'cover',
                                child: Text('Cover Studio & Adaptive Theme',
                                    style: TextStyle(color: theme.textPrimary)),
                              ),
                            if (item is LocalPlaylist && _tracks.length >= 2)
                              PopupMenuItem(
                                value: 'split',
                                child: Text('Playlist Splitter',
                                    style: TextStyle(color: theme.textPrimary)),
                              ),
                          ],
                        ),
                      ),
                    ],
                    flexibleSpace: FlexibleSpaceBar(
                      collapseMode: CollapseMode.parallax,
                      titlePadding: const EdgeInsetsDirectional.only(
                          start: 60, bottom: 14, end: 136),
                      title: LayoutBuilder(
                        builder: (context, flexConstraints) {
                          final isCollapsed = flexConstraints.maxHeight <= 104;
                          if (!isCollapsed) return const SizedBox.shrink();
                          return Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              color: palette.textPrimary,
                            ),
                          );
                        },
                      ),
                      background: Stack(
                        fit: StackFit.expand,
                        children: [
                          if (isMobile) ...[
                            // Full-bleed edge-to-edge album & playlist hero art (Apple Music / Dial style)
                            buildArtworkWidget(constraints.maxWidth,
                                fullBleed: true),
                            DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [
                                    Colors.black.withValues(alpha: 0.28),
                                    Colors.transparent,
                                    palette.heroMid.withValues(alpha: 0.52),
                                    effectiveBg,
                                  ],
                                  stops: const [0.0, 0.34, 0.72, 1.0],
                                ),
                              ),
                            ),
                          ] else ...[
                            // Desktop: zero-saveLayer micro-decoded ambient cover backdrop + floating album cover
                            if (effectiveArtworkUrl != null && effectiveArtworkUrl.isNotEmpty)
                              Positioned.fill(
                                child: ArgonArtworkImage(
                                  url: effectiveArtworkUrl,
                                  width: constraints.maxWidth,
                                  height: heroExpandedHeight,
                                  fit: BoxFit.cover,
                                  targetResolution: 32,
                                  filterQuality: FilterQuality.medium,
                                  borderRadius: BorderRadius.zero,
                                  showGlassBorder: false,
                                  showDepthShadow: false,
                                ),
                              ),
                            DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [
                                    palette.heroTop.withValues(alpha: 0.62),
                                    palette.heroMid.withValues(alpha: 0.78),
                                    effectiveBg,
                                  ],
                                  stops: const [0.0, 0.56, 1.0],
                                ),
                              ),
                            ),
                            SafeArea(
                              bottom: false,
                              child: Center(
                                child: Padding(
                                  padding: const EdgeInsets.only(top: 10, bottom: 8),
                                  child: buildArtworkWidget(172),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),

                  // 2. Centered SS-style Editorial Header, Play/Shuffle Pills & Description
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(
                          isMobile ? 20 : 40, 4, isMobile ? 20 : 40, 12),
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 680),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              if (isAlbumView) ...[
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 6,
                                  alignment: WrapAlignment.center,
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                                      decoration: BoxDecoration(
                                        color: palette.accentHighlight.withValues(alpha: 0.16),
                                        borderRadius: BorderRadius.circular(14),
                                        border: Border.all(
                                          color: palette.accentHighlight.withValues(alpha: 0.4),
                                        ),
                                      ),
                                      child: Text(
                                        activeAlbum.releaseYear != null && activeAlbum.releaseYear! > 0
                                            ? 'ALBUM · ${activeAlbum.releaseYear}'
                                            : 'ALBUM',
                                        style: TextStyle(
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w800,
                                          letterSpacing: 1.0,
                                          color: palette.accentHighlight,
                                        ),
                                      ),
                                    ),
                                    if (_tracks.isNotEmpty)
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                                        decoration: BoxDecoration(
                                          color: palette.overlayButtonBg,
                                          borderRadius: BorderRadius.circular(14),
                                        ),
                                        child: Text(
                                          '${_tracks.length} tracks · ${(_tracks.fold<int>(0, (sum, t) => sum + t.durationMs) / 60000).round()} min',
                                          style: TextStyle(
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w600,
                                            color: palette.textSecondary,
                                          ),
                                        ),
                                      ),
                                    if (_tracks.any((t) => t.isLossless))
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFF10B981).withValues(alpha: 0.18),
                                          borderRadius: BorderRadius.circular(14),
                                          border: Border.all(
                                            color: const Color(0xFF10B981).withValues(alpha: 0.45),
                                          ),
                                        ),
                                        child: const Text(
                                          'LOSSLESS',
                                          style: TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w800,
                                            letterSpacing: 0.8,
                                            color: Color(0xFF10B981),
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 10),
                              ],
                              // Title + optional [E] Explicit badge
                              Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Flexible(
                                    child: Text(
                                      title,
                                      textAlign: TextAlign.center,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontFamily: ArgonTypography.fontFamily,
                                        fontSize: isMobile ? 24 : 30,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: -0.5,
                                        color: palette.textPrimary,
                                      ),
                                    ),
                                  ),
                                  if (isExplicit) ...[
                                    const SizedBox(width: 8),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 5, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: palette.textPrimary
                                            .withValues(alpha: 0.72),
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                      child: Text(
                                        'E',
                                        style: TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w900,
                                          color: palette.background,
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),

                              if (artistName.isNotEmpty) ...[
                                const SizedBox(height: 4),
                                if (typeLabel == "LIKED SONGS" ||
                                    typeLabel == "DOWNLOADS" ||
                                    typeLabel == "HISTORY" ||
                                    typeLabel == "MADE FOR YOU • MIX" ||
                                    item is LocalPlaylist ||
                                    (item is Playlist && item.sourceProviderId == 'local'))
                                  Text(
                                    artistName,
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: isMobile ? 16 : 18,
                                      fontWeight: FontWeight.w600,
                                      color: palette.textSecondary,
                                    ),
                                  )
                                else
                                  InkWell(
                                    onTap: () {
                                      final srcId = activeAlbum?.sourceProviderId ?? 'youtube';
                                      widget.onOpenDetail?.call(Artist(
                                        id: artistId ?? artistName,
                                        name: artistName,
                                        sourceProviderId: srcId,
                                      ));
                                    },
                                    borderRadius: BorderRadius.circular(6),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 6, vertical: 2),
                                      child: Text(
                                        artistName,
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          fontSize: isMobile ? 16 : 18,
                                          fontWeight: FontWeight.w600,
                                          color: palette.textPrimary
                                              .withValues(alpha: 0.92),
                                        ),
                                      ),
                                    ),
                                  ),
                              ],

                              const SizedBox(height: 6),
                              // Genre • Year • ALBUM • Audio Quality line
                              Wrap(
                                alignment: WrapAlignment.center,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                spacing: 6,
                                runSpacing: 4,
                                children: [
                                  Text(
                                    typeLabel,
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: 0.8,
                                      color: palette.textMuted,
                                    ),
                                  ),
                                  if (genre != null && genre.isNotEmpty) ...[
                                    Text('•',
                                        style: TextStyle(
                                            color: palette.textMuted)),
                                    Text(
                                      genre,
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        color: palette.textSecondary,
                                      ),
                                    ),
                                  ],
                                  if (releaseYear != null &&
                                      releaseYear.isNotEmpty) ...[
                                    Text('•',
                                        style: TextStyle(
                                            color: palette.textMuted)),
                                    Text(
                                      releaseYear,
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        color: palette.textSecondary,
                                      ),
                                    ),
                                  ],
                                  if (_tracks.isNotEmpty) ...[
                                    Text('•',
                                        style: TextStyle(
                                            color: palette.textMuted)),
                                    Text(
                                      "${_tracks.length} songs${totalDurationStr.isNotEmpty ? ' • $totalDurationStr' : ''}",
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w500,
                                        color: palette.textSecondary,
                                      ),
                                    ),
                                  ],
                                  if (hasLossless) ...[
                                    Text('•',
                                        style: TextStyle(
                                            color: palette.textMuted)),
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(Icons.spatial_audio_rounded,
                                            size: 13,
                                            color: palette.textSecondary),
                                        const SizedBox(width: 3),
                                        Text(
                                          'Lossless',
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w700,
                                            color: palette.textSecondary,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ],
                              ),

                              SizedBox(height: isMobile ? 16 : 12),

                              // Action Bar: Album style [Shuffle Pill] + [Play Pill] + [+ Save circle]
                              if (isAlbumView)
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    SizedBox(
                                      height: 48,
                                      child: TextButton.icon(
                                        style: TextButton.styleFrom(
                                          backgroundColor: palette.secondaryButtonBg,
                                          foregroundColor: palette.secondaryButtonFg,
                                          padding: const EdgeInsets.symmetric(horizontal: 16),
                                          shape: const StadiumBorder(),
                                        ),
                                        icon: const Icon(Icons.shuffle_rounded, size: 19),
                                        label: const Text(
                                          'Shuffle',
                                          style: TextStyle(
                                            fontWeight: FontWeight.w700,
                                            fontSize: 14,
                                          ),
                                        ),
                                        onPressed: () {
                                          if (_tracks.isEmpty) return;
                                          final shuffled = List<Track>.from(_tracks)..shuffle();
                                          widget.controller.playQueue(
                                            shuffled,
                                            startIndex: 0,
                                            context: PlaybackContext(
                                              title: title,
                                              type: PlaybackContextType.album,
                                            ),
                                          );
                                        },
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: SizedBox(
                                        height: 48,
                                        child: ElevatedButton.icon(
                                          style: ElevatedButton.styleFrom(
                                            backgroundColor: Colors.white,
                                            foregroundColor: Colors.black,
                                            elevation: 0,
                                            shape: const StadiumBorder(),
                                          ),
                                          icon: Icon(
                                            isPlayingThisCollection
                                                ? Icons.pause_rounded
                                                : Icons.play_arrow_rounded,
                                            size: 24,
                                          ),
                                          label: Text(
                                            isPlayingThisCollection ? 'Pause' : 'Play',
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w700,
                                              fontSize: 15,
                                            ),
                                          ),
                                          onPressed: () {
                                            if (_tracks.isEmpty) return;
                                            if (isPlayingThisCollection) {
                                              widget.controller.togglePlayPause();
                                            } else {
                                              widget.controller.playQueue(
                                                _tracks,
                                                startIndex: 0,
                                                context: PlaybackContext(
                                                  title: title,
                                                  type: PlaybackContextType.album,
                                                ),
                                              );
                                            }
                                          },
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    SizedBox(
                                      width: 48,
                                      height: 48,
                                      child: IconButton(
                                        style: IconButton.styleFrom(
                                          backgroundColor: palette.secondaryButtonBg,
                                          foregroundColor: _isAlbumSaved
                                              ? palette.accentHighlight
                                              : palette.secondaryButtonFg,
                                          shape: const CircleBorder(),
                                        ),
                                        icon: Icon(
                                          _isAlbumSaved ? Icons.check_rounded : Icons.add_rounded,
                                          size: 22,
                                        ),
                                        tooltip: _isAlbumSaved ? 'Saved Album' : 'Save Album',
                                        onPressed: () => _toggleSaveAlbum(activeAlbum),
                                      ),
                                    ),
                                  ],
                                )
                              else
                              // Two Equal-Width Pill-Rounded Action Buttons (Play & Shuffle for Playlists)
                              Row(
                                children: [
                                  Expanded(
                                    child: SizedBox(
                                      height: 46,
                                      child: ElevatedButton.icon(
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: palette.playButtonBg,
                                          foregroundColor: palette.playButtonFg,
                                          elevation: 0,
                                          shape: RoundedRectangleBorder(
                                            borderRadius:
                                                BorderRadius.circular(14),
                                          ),
                                        ),
                                        icon: Icon(
                                          isPlayingThisCollection
                                              ? Icons.pause_rounded
                                              : Icons.play_arrow_rounded,
                                          size: 22,
                                        ),
                                        label: Text(
                                          isPlayingThisCollection
                                              ? 'Pause'
                                              : 'Play',
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w700,
                                            fontSize: 15,
                                          ),
                                        ),
                                        onPressed: () {
                                          if (_tracks.isEmpty) return;
                                          if (isPlayingThisCollection) {
                                            widget.controller.togglePlayPause();
                                          } else {
                                            widget.controller.playQueue(
                                              _tracks,
                                              startIndex: 0,
                                              context: PlaybackContext(
                                                title: title,
                                                type: item is Album
                                                    ? PlaybackContextType.album
                                                    : PlaybackContextType
                                                        .playlist,
                                              ),
                                            );
                                          }
                                        },
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: SizedBox(
                                      height: 46,
                                      child: TextButton.icon(
                                        style: TextButton.styleFrom(
                                          backgroundColor:
                                              palette.secondaryButtonBg,
                                          foregroundColor:
                                              palette.secondaryButtonFg,
                                          shape: RoundedRectangleBorder(
                                            borderRadius:
                                                BorderRadius.circular(14),
                                          ),
                                        ),
                                        icon: const Icon(Icons.shuffle_rounded,
                                            size: 19),
                                        label: const Text(
                                          'Shuffle',
                                          style: TextStyle(
                                            fontWeight: FontWeight.w700,
                                            fontSize: 15,
                                          ),
                                        ),
                                        onPressed: () {
                                          if (_tracks.isEmpty) return;
                                          final shuffled =
                                              List<Track>.from(_tracks)
                                                ..shuffle();
                                          widget.controller.playQueue(
                                            shuffled,
                                            startIndex: 0,
                                            context: PlaybackContext(
                                              title: title,
                                              type: item is Album
                                                  ? PlaybackContextType.album
                                                  : PlaybackContextType
                                                      .playlist,
                                            ),
                                          );
                                        },
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  SizedBox(
                                    width: 46,
                                    height: 46,
                                    child: ListenableBuilder(
                                      listenable: widget.controller,
                                      builder: (context, _) {
                                        final isLoopingAll = widget.controller.repeatMode == RepeatMode.all;
                                        return IconButton(
                                          style: IconButton.styleFrom(
                                            backgroundColor: isLoopingAll
                                                ? palette.accentHighlight.withValues(alpha: 0.22)
                                                : palette.secondaryButtonBg,
                                            foregroundColor: isLoopingAll
                                                ? palette.accentHighlight
                                                : palette.secondaryButtonFg,
                                            shape: RoundedRectangleBorder(
                                              borderRadius: BorderRadius.circular(14),
                                              side: isLoopingAll
                                                  ? BorderSide(color: palette.accentHighlight.withValues(alpha: 0.65), width: 1.2)
                                                  : BorderSide.none,
                                            ),
                                          ),
                                          icon: const Icon(Icons.repeat_rounded, size: 20),
                                          tooltip: isLoopingAll ? 'Looping Playlist (Tap to disable)' : 'Loop Playlist',
                                          onPressed: () {
                                            if (_tracks.isEmpty) return;
                                            if (isLoopingAll && isPlayingThisCollection) {
                                              widget.controller.setRepeatMode(RepeatMode.off);
                                            } else {
                                              widget.controller.setRepeatMode(RepeatMode.all);
                                              if (!isPlayingThisCollection) {
                                                widget.controller.playQueue(
                                                  _tracks,
                                                  startIndex: 0,
                                                  context: PlaybackContext(
                                                    title: title,
                                                    type: item is Album
                                                        ? PlaybackContextType.album
                                                        : PlaybackContextType.playlist,
                                                  ),
                                                );
                                              }
                                            }
                                          },
                                        );
                                      },
                                    ),
                                  ),
                                ],
                              ),

                              if (isPlaylistView && (_tracks.isNotEmpty || isUserCreatedPlaylist)) ...[
                                // Prominent, centered Download All action button for playlists & mixes
                                if (typeLabel != 'DOWNLOADS' && _tracks.isNotEmpty) ...[
                                  const SizedBox(height: 8),
                                  Builder(
                                    builder: (context) {
                                      final totalCount = _tracks.length;
                                      final downloadedCount = _tracks
                                          .where((t) => DownloadManager.instance.isDownloaded(t.id))
                                          .length;
                                      final allDownloaded = downloadedCount >= totalCount;
                                      final downloadingCount = _tracks
                                          .where((t) {
                                            final st = DownloadManager.instance.tasks[t.id]?.status;
                                            return st == DownloadStatus.downloading ||
                                                st == DownloadStatus.queued;
                                          })
                                          .length;
                                      final label = allDownloaded
                                          ? 'All $totalCount Songs Downloaded'
                                          : downloadingCount > 0
                                              ? 'Downloading ($downloadedCount/$totalCount)...'
                                              : 'Download All ($totalCount Songs)';
                                      return Center(
                                        child: ConstrainedBox(
                                          constraints: const BoxConstraints(maxWidth: 340),
                                          child: SizedBox(
                                            width: double.infinity,
                                            child: FilledButton.icon(
                                              key: const Key('playlist_centered_download_all_btn'),
                                              style: FilledButton.styleFrom(
                                                backgroundColor: allDownloaded
                                                    ? palette.accentHighlight.withValues(alpha: 0.22)
                                                    : palette.accentHighlight,
                                                foregroundColor: allDownloaded
                                                    ? palette.accentHighlight
                                                    : (palette.accentHighlight.computeLuminance() > 0.36
                                                        ? const Color(0xFF140A0D)
                                                        : Colors.white),
                                                padding: const EdgeInsets.symmetric(
                                                  horizontal: 18,
                                                  vertical: 10,
                                                ),
                                                shape: RoundedRectangleBorder(
                                                  borderRadius: BorderRadius.circular(14),
                                                  side: allDownloaded
                                                      ? BorderSide(
                                                          color: palette.accentHighlight.withValues(alpha: 0.6),
                                                        )
                                                      : BorderSide.none,
                                                ),
                                              ),
                                              icon: Icon(
                                                allDownloaded
                                                    ? Icons.download_done_rounded
                                                    : (downloadingCount > 0
                                                        ? Icons.downloading_rounded
                                                        : Icons.download_for_offline_rounded),
                                                size: 20,
                                              ),
                                              label: Text(
                                                label,
                                                style: const TextStyle(
                                                  fontSize: 13.5,
                                                  fontWeight: FontWeight.w800,
                                                ),
                                              ),
                                              onPressed: allDownloaded
                                                  ? null
                                                  : () {
                                                      final queued = DownloadManager.instance
                                                          .downloadAllTracks(_tracks);
                                                      ScaffoldMessenger.of(context).showSnackBar(
                                                        SnackBar(
                                                          content: Text(queued > 0
                                                              ? 'Queued $queued songs for offline download.'
                                                              : 'All songs in this playlist are already downloaded.'),
                                                        ),
                                                      );
                                                    },
                                            ),
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                                ],
                                const SizedBox(height: 10),
                                Wrap(
                                  alignment: WrapAlignment.center,
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: [
                                    if (isUserCreatedPlaylist && createdPlaylistId != null)
                                      OutlinedButton.icon(
                                        style: OutlinedButton.styleFrom(
                                          foregroundColor: palette.textPrimary,
                                          side: BorderSide(color: palette.divider),
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 14, vertical: 8),
                                          shape: RoundedRectangleBorder(
                                              borderRadius: BorderRadius.circular(12)),
                                        ),
                                        icon: const Icon(Icons.add_rounded, size: 17),
                                        label: const Text(
                                          'Add Songs',
                                          style: TextStyle(
                                              fontWeight: FontWeight.w600,
                                              fontSize: 12.5),
                                        ),
                                        onPressed: () => _showAddSongsToPlaylistDialog(
                                            createdPlaylistId, title),
                                      ),
                                    if (item is Playlist &&
                                        !isUserCreatedPlaylist &&
                                        item.id != 'liked_songs' &&
                                        item.id != 'downloads' &&
                                        item.id != 'history')
                                      OutlinedButton.icon(
                                        style: OutlinedButton.styleFrom(
                                          foregroundColor: _savedToLibrary
                                              ? palette.accentHighlight
                                              : palette.textPrimary,
                                          side: BorderSide(
                                              color: _savedToLibrary
                                                  ? palette.accentHighlight
                                                  : palette.divider),
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 14, vertical: 8),
                                          shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(12)),
                                        ),
                                        icon: Icon(
                                          _savedToLibrary
                                              ? Icons.check_circle_rounded
                                              : Icons.library_add_rounded,
                                          size: 16,
                                        ),
                                        label: Text(
                                          _savedToLibrary
                                              ? 'Saved'
                                              : 'Save Playlist',
                                          style: const TextStyle(
                                              fontWeight: FontWeight.w600,
                                              fontSize: 12.5),
                                        ),
                                        onPressed: _savedToLibrary
                                            ? null
                                            : () =>
                                                _savePlaylistToLibrary(item),
                                      ),
                                    if (item is Playlist && item.isAiGenerated)
                                      OutlinedButton.icon(
                                        style: OutlinedButton.styleFrom(
                                          foregroundColor: palette.textPrimary,
                                          side: BorderSide(
                                              color: palette.divider),
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 14, vertical: 8),
                                          shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(12)),
                                        ),
                                        icon: const Icon(Icons.refresh_rounded,
                                            size: 16),
                                        label: const Text(
                                          'Refresh Mix',
                                          style: TextStyle(
                                              fontWeight: FontWeight.w600,
                                              fontSize: 12.5),
                                        ),
                                        onPressed: _isLoading
                                            ? null
                                            : () => _refreshAiMix(item),
                                      ),
                                    if (_tracks.isNotEmpty)
                                      OutlinedButton.icon(
                                        style: OutlinedButton.styleFrom(
                                          foregroundColor: palette.textPrimary,
                                          side:
                                              BorderSide(color: palette.divider),
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 14, vertical: 8),
                                          shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(12)),
                                        ),
                                        icon: const Icon(
                                            Icons.playlist_play_rounded,
                                            size: 18),
                                        label: const Text(
                                          'Queue',
                                          style: TextStyle(
                                              fontWeight: FontWeight.w600,
                                              fontSize: 12.5),
                                        ),
                                        onPressed: () {
                                          for (final t in _tracks) {
                                            widget.controller.addToQueue(t);
                                          }
                                          ScaffoldMessenger.of(context)
                                              .showSnackBar(
                                            SnackBar(
                                                content: Text(
                                                    'Added ${_tracks.length} tracks to queue.')),
                                          );
                                        },
                                      ),
                                  ],
                                ),
                              ],

                              // Editorial Description / Summary Blurb (expandable on tap)
                              if (effectiveBlurb != null &&
                                  effectiveBlurb.isNotEmpty) ...[
                                const SizedBox(height: 18),
                                GestureDetector(
                                  onTap: () => setState(() =>
                                      _descriptionExpanded =
                                          !_descriptionExpanded),
                                  child: Align(
                                    alignment: Alignment.centerLeft,
                                    child: Text(
                                      effectiveBlurb,
                                      maxLines: _descriptionExpanded ? 12 : 3,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 13.5,
                                        height: 1.45,
                                        color: palette.textSecondary,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),

                  // 3. Playlist Search + Desktop Column Headers
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(
                          isMobile ? 16 : 32, 8, isMobile ? 16 : 32, 6),
                      child: Column(
                        children: [
                          if (isPlaylistView && _tracks.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: Row(
                                children: [
                                  if (_showPlaylistSearch)
                                    Expanded(
                                      child: TextField(
                                        autofocus: true,
                                        onChanged: (v) =>
                                            setState(() => _playlistFilter = v),
                                        style: TextStyle(
                                            color: palette.textPrimary,
                                            fontSize: 13),
                                        decoration: InputDecoration(
                                          hintText: 'Find in $title...',
                                          hintStyle: TextStyle(
                                              color: palette.textMuted,
                                              fontSize: 13),
                                          prefixIcon: Icon(Icons.search_rounded,
                                              size: 18,
                                              color: palette.textMuted),
                                          suffixIcon: IconButton(
                                            icon: Icon(Icons.close_rounded,
                                                size: 16,
                                                color: palette.textMuted),
                                            onPressed: () => setState(() {
                                              _showPlaylistSearch = false;
                                              _playlistFilter = '';
                                            }),
                                          ),
                                          isDense: true,
                                          filled: true,
                                          fillColor: palette.surfaceElevated,
                                          contentPadding:
                                              const EdgeInsets.symmetric(
                                                  horizontal: 12, vertical: 8),
                                          border: OutlineInputBorder(
                                            borderRadius:
                                                BorderRadius.circular(10),
                                            borderSide: BorderSide(
                                                color: palette.divider),
                                          ),
                                          enabledBorder: OutlineInputBorder(
                                            borderRadius:
                                                BorderRadius.circular(10),
                                            borderSide: BorderSide(
                                                color: palette.divider),
                                          ),
                                        ),
                                      ),
                                    )
                                  else ...[
                                    const Spacer(),
                                    InkWell(
                                      borderRadius: BorderRadius.circular(8),
                                      onTap: () => setState(
                                          () => _showPlaylistSearch = true),
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 8, vertical: 4),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(Icons.search_rounded,
                                                size: 16,
                                                color: palette.textSecondary),
                                            const SizedBox(width: 4),
                                            Text(
                                              'Find in playlist',
                                              style: TextStyle(
                                                  fontSize: 12,
                                                  color: palette.textSecondary),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          if (!isMobile && _tracks.isNotEmpty) ...[
                            Row(
                              children: [
                                SizedBox(
                                  width: 32,
                                  child: Text("#",
                                      style: TextStyle(
                                          color: palette.textMuted,
                                          fontSize: 12)),
                                ),
                                const SizedBox(width: 12),
                                if (isPlaylistView) const SizedBox(width: 52),
                                Expanded(
                                  flex: 5,
                                  child: Text("TITLE",
                                      style: TextStyle(
                                          color: palette.textMuted,
                                          fontSize: 11,
                                          fontWeight: FontWeight.bold)),
                                ),
                                Expanded(
                                  flex: 4,
                                  child: Text("ALBUM",
                                      style: TextStyle(
                                          color: palette.textMuted,
                                          fontSize: 11,
                                          fontWeight: FontWeight.bold)),
                                ),
                                SizedBox(
                                  width: 80,
                                  child: Text("QUALITY",
                                      style: TextStyle(
                                          color: palette.textMuted,
                                          fontSize: 11,
                                          fontWeight: FontWeight.bold)),
                                ),
                                SizedBox(
                                  width: 50,
                                  child: Text("TIME",
                                      textAlign: TextAlign.right,
                                      style: TextStyle(
                                          color: palette.textMuted,
                                          fontSize: 11,
                                          fontWeight: FontWeight.bold)),
                                ),
                                const SizedBox(width: 32),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Divider(color: palette.divider, height: 1),
                          ],
                        ],
                      ),
                    ),
                  ),

                  // 4. Body: Loading, Error, Empty, or Clean Numbered Track Rows
                  if (_isLoading)
                    _buildSkeletonRows(palette, isMobile)
                  else if (_errorMessage != null)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                            vertical: 40, horizontal: 24),
                        child: Center(
                          child: Column(
                            children: [
                              Icon(Icons.error_outline_rounded,
                                  color: palette.textMuted, size: 40),
                              const SizedBox(height: 12),
                              Text(
                                _errorMessage!,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                    color: palette.textSecondary, fontSize: 13),
                              ),
                              const SizedBox(height: 14),
                              OutlinedButton.icon(
                                onPressed: _loadRealTracks,
                                icon: const Icon(Icons.refresh_rounded, size: 16),
                                label: const Text("Retry"),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: palette.textPrimary,
                                  side: BorderSide(color: palette.divider),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    )
                  else if (_tracks.isEmpty)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                            vertical: 48, horizontal: 24),
                        child: Center(
                          child: Column(
                            children: [
                              Icon(Icons.album_outlined,
                                  color: palette.textMuted, size: 44),
                              const SizedBox(height: 12),
                              Text(
                                isUserCreatedPlaylist
                                    ? "This playlist has no songs yet"
                                    : "This collection is empty",
                                style: TextStyle(
                                    color: palette.textPrimary,
                                    fontSize: 15,
                                    fontWeight: FontWeight.bold),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                isUserCreatedPlaylist
                                    ? "Add songs right here or from any song's menu"
                                    : "Try searching for another release or checking your network connection",
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                    color: palette.textMuted, fontSize: 13),
                              ),
                              if (isUserCreatedPlaylist && createdPlaylistId != null) ...[
                                const SizedBox(height: 16),
                                ElevatedButton.icon(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: palette.playButtonBg,
                                    foregroundColor: palette.playButtonFg,
                                    shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(12)),
                                  ),
                                  icon: const Icon(Icons.add_rounded, size: 18),
                                  label: const Text('Add Songs'),
                                  onPressed: () => _showAddSongsToPlaylistDialog(
                                      createdPlaylistId, title),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    )
                  else if (_coverFlowMode)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: IPodCoverFlowView(
                          tracks: visibleTracks,
                          currentPlayingTrackId: widget.controller.currentTrack?.id,
                          onOpenTrackFullscreen: (idx) {
                            final chosen = visibleTracks[idx];
                            final origIdx = _tracks.indexOf(chosen);
                            widget.controller.playQueue(
                              _tracks,
                              startIndex: origIdx >= 0 ? origIdx : idx,
                            );
                            Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => FullscreenNowPlaying(
                                  controller: widget.controller,
                                  onClose: () => Navigator.of(context).pop(),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    )
                  else
                    SliverPadding(
                      padding: EdgeInsets.symmetric(
                          horizontal: isMobile ? 16 : 32, vertical: 4),
                      sliver: SliverList(
                        delegate: SliverChildBuilderDelegate(
                          (context, index) {
                            final track = visibleTracks[index];
                            final originalIndex = _tracks.indexOf(track);
                            final isHovered = _hoveredIndex == index;
                            final isCurrentTrack =
                                widget.controller.currentTrack?.id == track.id;

                            final showTrackArtistSub = !isMobile
                                ? true
                                : (track.artistName.isNotEmpty &&
                                    track.artistName.toLowerCase().trim() !=
                                        artistName.toLowerCase().trim());

                            return SwipeableTrackRow(
                              track: track,
                              controller: widget.controller,
                              borderRadius: BorderRadius.circular(10),
                              child: MouseRegion(
                              onEnter: (_) =>
                                  setState(() => _hoveredIndex = index),
                              onExit: (_) =>
                                  setState(() => _hoveredIndex = null),
                              child: InkWell(
                                onTap: () {
                                  if (isCurrentTrack) {
                                    widget.controller.togglePlayPause();
                                  } else {
                                    widget.controller.playQueue(
                                      _tracks,
                                      startIndex: originalIndex >= 0
                                          ? originalIndex
                                          : index,
                                      context: PlaybackContext(
                                        title: title,
                                        type: item is Album
                                            ? PlaybackContextType.album
                                            : PlaybackContextType.playlist,
                                      ),
                                    );
                                  }
                                },
                                borderRadius: BorderRadius.circular(10),
                                child: Container(
                                  padding: EdgeInsets.symmetric(
                                    horizontal: isMobile ? 4 : 10,
                                    vertical: isMobile ? 13 : 10,
                                  ),
                                  decoration: BoxDecoration(
                                    color: isCurrentTrack
                                        ? palette.accentHighlight
                                            .withValues(alpha: 0.14)
                                        : (isHovered
                                            ? palette.textPrimary
                                                .withValues(alpha: 0.05)
                                            : Colors.transparent),
                                    borderRadius: isCurrentTrack || isHovered
                                        ? BorderRadius.circular(10)
                                        : null,
                                    border: isCurrentTrack
                                        ? Border.all(
                                            color: palette.accentHighlight
                                                .withValues(alpha: 0.35),
                                          )
                                        : Border(
                                            bottom: BorderSide(
                                              color: palette.divider,
                                              width: 0.8,
                                            ),
                                          ),
                                  ),
                                  child: Row(
                                    children: [
                                      SizedBox(
                                        width: 30,
                                        child: isHovered && !isMobile
                                            ? Icon(
                                                (isCurrentTrack &&
                                                        widget.controller
                                                            .isPlaying)
                                                    ? Icons.pause_rounded
                                                    : Icons.play_arrow_rounded,
                                                color: palette.accentHighlight,
                                                size: 20,
                                              )
                                            : (isCurrentTrack
                                                ? EqualizerBars(
                                                    isPlaying: widget
                                                        .controller.isPlaying,
                                                    color:
                                                        palette.accentHighlight,
                                                  )
                                                : Text(
                                                    "${track.trackNumber ?? (index + 1)}",
                                                    style: TextStyle(
                                                      color: palette.textMuted,
                                                      fontSize: 14,
                                                      fontWeight:
                                                          FontWeight.w500,
                                                    ),
                                                  )),
                                      ),
                                      const SizedBox(width: 10),
                                      if (isPlaylistView) ...[
                                        ArgonArtworkImage(
                                          url: track.coverUrl,
                                          width: 40,
                                          height: 40,
                                          targetResolution: 200,
                                          borderRadius:
                                              BorderRadius.circular(6),
                                          fallbackIcon:
                                              Icons.music_note_rounded,
                                        ),
                                        const SizedBox(width: 12),
                                      ],
                                      Expanded(
                                        flex: 5,
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Row(
                                              children: [
                                                Flexible(
                                                  child: Text(
                                                    track.title,
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: TextStyle(
                                                      fontFamily: ArgonTypography
                                                          .fontFamily,
                                                      fontSize:
                                                          isMobile ? 15 : 14,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                      color: isCurrentTrack
                                                          ? palette
                                                              .accentHighlight
                                                          : palette.textPrimary,
                                                    ),
                                                  ),
                                                ),
                                                OfflineBadge(trackId: track.id),
                                              ],
                                            ),
                                            if (showTrackArtistSub) ...[
                                              const SizedBox(height: 2),
                                              ClickableArtistText(
                                                rawArtistString:
                                                    track.artistName,
                                                onArtistTap: (artist) {
                                                  widget.onOpenDetail
                                                      ?.call(Artist(
                                                    id: artist,
                                                    name: artist,
                                                    sourceProviderId:
                                                        track.sourceProviderId,
                                                  ));
                                                },
                                                style: TextStyle(
                                                  fontSize: 12,
                                                  color: palette.textSecondary,
                                                ),
                                              ),
                                            ],
                                          ],
                                        ),
                                      ),
                                      if (!isMobile) ...[
                                        Expanded(
                                          flex: 4,
                                          child: InkWell(
                                            onTap: () {
                                              final alb = activeAlbum != null
                                                  ? activeAlbum.title
                                                  : (track.albumName
                                                              .isNotEmpty &&
                                                          !PlaybackContext
                                                              .isSeparator(track
                                                                  .albumName) &&
                                                          track.albumName
                                                                  .toLowerCase() !=
                                                              'streaming'
                                                      ? track.albumName
                                                      : '');
                                              if (alb.isNotEmpty) {
                                                widget.onOpenDetail?.call(Album(
                                                  id: alb,
                                                  title: alb,
                                                  artistName: track.artistName,
                                                  coverUrl: track.coverUrl,
                                                  sourceProviderId:
                                                      track.sourceProviderId,
                                                ));
                                              }
                                            },
                                            borderRadius:
                                                BorderRadius.circular(4),
                                            child: Text(
                                              activeAlbum != null
                                                  ? activeAlbum.title
                                                  : (track.albumName
                                                              .isNotEmpty &&
                                                          !PlaybackContext
                                                              .isSeparator(track
                                                                  .albumName) &&
                                                          track.albumName
                                                                  .toLowerCase() !=
                                                              'streaming'
                                                      ? track.albumName
                                                      : '-'),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                  fontSize: 12,
                                                  color: palette.textSecondary),
                                            ),
                                          ),
                                        ),
                                        SizedBox(
                                          width: 80,
                                          child: Align(
                                            alignment: Alignment.centerLeft,
                                            child: track.isLossless
                                                ? Container(
                                                    padding: const EdgeInsets
                                                        .symmetric(
                                                        horizontal: 6,
                                                        vertical: 2),
                                                    decoration: BoxDecoration(
                                                      color: palette
                                                          .accentHighlight
                                                          .withValues(
                                                              alpha: 0.14),
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                              4),
                                                      border: Border.all(
                                                        color: palette
                                                            .accentHighlight
                                                            .withValues(
                                                                alpha: 0.4),
                                                        width: 1,
                                                      ),
                                                    ),
                                                    child: Text(
                                                      "LOSSLESS",
                                                      style: TextStyle(
                                                        fontSize: 9,
                                                        fontWeight:
                                                            FontWeight.bold,
                                                        color: palette
                                                            .accentHighlight,
                                                      ),
                                                    ),
                                                  )
                                                : Text(
                                                    track.codec != null &&
                                                            track.bitrateKbps !=
                                                                null &&
                                                            track.bitrateKbps! >
                                                                0
                                                        ? "${track.codec!.toUpperCase()} ${track.bitrateKbps}k"
                                                        : "-",
                                                    style: TextStyle(
                                                      fontSize: 10,
                                                      color: palette.textMuted,
                                                      fontFamily: ArgonTypography
                                                          .fontFamily,
                                                    ),
                                                  ),
                                          ),
                                        ),
                                      ],
                                      if (isHovered && !isMobile) ...[
                                        Builder(
                                          builder: (context) {
                                            final isLiked = widget.controller
                                                .isTrackLikedSync(track.id);
                                            return IconButton(
                                              icon: Icon(
                                                isLiked
                                                    ? Icons.favorite_rounded
                                                    : Icons
                                                        .favorite_border_rounded,
                                                color: isLiked
                                                    ? ArgonColors.argonPink
                                                    : palette.textMuted,
                                                size: 18,
                                              ),
                                              onPressed: () => widget.controller
                                                  .toggleLikeTrack(track),
                                              tooltip:
                                                  isLiked ? "Unlike" : "Like",
                                            );
                                          },
                                        ),
                                        IconButton(
                                          icon: Icon(Icons.playlist_add_rounded,
                                              color: palette.textMuted,
                                              size: 20),
                                          onPressed: () =>
                                              AddToPlaylistDialog.show(context,
                                                  widget.controller, track),
                                          tooltip: "Add to Playlist",
                                        ),
                                      ],
                                      if (!isMobile || track.durationMs > 0)
                                        SizedBox(
                                          width: 46,
                                          child: Text(
                                            _formatDuration(track.durationMs),
                                            textAlign: TextAlign.right,
                                            style: TextStyle(
                                                fontSize: 12,
                                                color: palette.textMuted),
                                          ),
                                        ),
                                      IconButton(
                                        icon: Icon(Icons.more_vert_rounded,
                                            color: palette.textMuted, size: 19),
                                        padding: EdgeInsets.zero,
                                        constraints: const BoxConstraints(
                                            minWidth: 32, minHeight: 32),
                                        onPressed: () => TrackContextMenu.show(
                                          context,
                                          controller: widget.controller,
                                          track: track,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              ),
                            );
                          },
                          childCount: visibleTracks.length,
                        ),
                      ),
                    ),
                  const SliverToBoxAdapter(child: SizedBox(height: 120)),
                ],
              );
            },
          ),
          ),
              ),
              if (_showCollectionCustomizer)
                CollectionCustomizerOverlay(
                  collectionId: _collectionCustomizationId,
                  collectionTitle: title,
                  initialAccentColor: customAccentOverride ?? palette.accentHighlight,
                  trackCoverUrls: uniqueCoverUrls,
                  onConfigChanged: (cfg) {
                    setState(() => _customCollectionConfig = cfg);
                  },
                  onClose: () => setState(() => _showCollectionCustomizer = false),
                ),
            ],
          ),
        );
      },
    );
  }
}
