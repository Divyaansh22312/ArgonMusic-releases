import 'dart:async';
import 'dart:convert';
import 'package:drift/drift.dart' show Value, InsertMode;
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../../core/database/app_database.dart';
import '../../core/widgets/argon_artwork.dart';
import '../models/music_models.dart';
import '../providers/youtube_music_provider.dart';
import 'youtube_auth_service.dart';

class SyncedLibraryPlaylist {
  final String browseId;
  final String title;
  final String subtitle;
  final String? coverUrl;

  const SyncedLibraryPlaylist({
    required this.browseId,
    required this.title,
    this.subtitle = '',
    this.coverUrl,
  });

  /// Deterministic local DB ID so repeated syncs update instead of duplicating.
  String get localDbId {
    final normalized = browseId.startsWith('VL') ? browseId : browseId;
    return 'yt_pl_$normalized';
  }
}

class SyncedLibraryAlbum {
  final String browseId;
  final String title;
  final String artistName;
  final String? coverUrl;
  final int? releaseYear;

  const SyncedLibraryAlbum({
    required this.browseId,
    required this.title,
    required this.artistName,
    this.coverUrl,
    this.releaseYear,
  });
}

class LibrarySyncResult {
  final int playlistsSynced;
  final int albumsSynced;
  final int likedTracksSynced;
  final String? error;
  final DateTime timestamp;

  const LibrarySyncResult({
    this.playlistsSynced = 0,
    this.albumsSynced = 0,
    this.likedTracksSynced = 0,
    this.error,
    required this.timestamp,
  });

  int get totalSynced => playlistsSynced + albumsSynced + likedTracksSynced;

  bool get hasError => error != null && error!.isNotEmpty;

  String toUserMessage() {
    if (hasError && totalSynced == 0) {
      return error!;
    }
    final parts = <String>[];
    if (playlistsSynced > 0) {
      parts.add('$playlistsSynced ${playlistsSynced == 1 ? "playlist" : "playlists"}');
    }
    if (albumsSynced > 0) {
      parts.add('$albumsSynced ${albumsSynced == 1 ? "album" : "albums"}');
    }
    if (likedTracksSynced > 0) {
      parts.add('$likedTracksSynced liked ${likedTracksSynced == 1 ? "song" : "songs"}');
    }
    if (parts.isEmpty) {
      return 'Library is up to date';
    }
    return 'Synced ${parts.join(", ")}';
  }
}

/// Syncs authenticated account playlists, saved albums, and liked songs into
/// the local SQLite database additively (never deletes local playlists/likes).
class YouTubeLibrarySyncService extends ChangeNotifier {
  static final YouTubeLibrarySyncService instance = YouTubeLibrarySyncService._internal();
  factory YouTubeLibrarySyncService() => instance;

  YouTubeLibrarySyncService._internal();

  static const String _webRemixVersion = '1.20260707.12.00';
  static const String localPlaylistPrefix = 'yt_pl_';
  static const Duration autoSyncCooldown = Duration(minutes: 10);

  bool _isSyncing = false;
  DateTime? _lastSyncAt;
  LibrarySyncResult? _lastResult;
  AppDatabase? _boundDb;
  bool _listenerRegistered = false;

  bool get isSyncing => _isSyncing;
  DateTime? get lastSyncAt => _lastSyncAt;
  LibrarySyncResult? get lastResult => _lastResult;
  String? get lastError => _lastResult?.error;

  /// Binds the active database and listens for sign-in events so the user's
  /// library automatically populates right after signing in.
  void bindDatabase(AppDatabase db) {
    _boundDb = db;
    if (!_listenerRegistered) {
      _listenerRegistered = true;
      YouTubeAuthService().addOnAuthenticatedListener(_handleAuthConnected);
    }
  }

  void _handleAuthConnected() {
    final db = _boundDb;
    if (db == null) return;
    unawaited(syncNow(db, force: true));
  }

  /// Extracts the underlying remote browse ID from a synced playlist's DB ID.
  static String stripLocalPrefix(String playlistId) {
    if (playlistId.startsWith(localPlaylistPrefix)) {
      return playlistId.substring(localPlaylistPrefix.length);
    }
    return playlistId;
  }

  /// Whether a playlist DB ID represents a synced account playlist.
  static bool isSyncedPlaylistId(String playlistId) {
    return playlistId.startsWith(localPlaylistPrefix);
  }

  /// Extracts an expected track count from synced playlist descriptions like
  /// "Synced playlist • Divyaansh Joshi • 29 tracks".
  static int? parseExpectedTrackCount(String? description) {
    if (description == null || description.isEmpty) return null;
    final match = RegExp(r'(\d+)\s*(?:tracks?|songs?)', caseSensitive: false)
        .firstMatch(description);
    return match != null ? int.tryParse(match.group(1)!) : null;
  }

  static String _normTrackSig(String title, String artist) {
    final t = title.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '').trim();
    final a = artist
        .toLowerCase()
        .split(RegExp(r',|&|feat\.?|ft\.?'))
        .first
        .replaceAll(RegExp(r'[^a-z0-9]+'), '')
        .trim();
    return '$t|$a';
  }

  static Track _trackFromDb(LocalPlaylistTrack t) => Track(
        id: t.trackId,
        title: t.trackTitle,
        artistName: t.artistName,
        albumName: t.albumName,
        durationMs: t.durationMs,
        coverUrl: t.coverUrl,
        sourceProviderId: t.sourceProviderId,
        isLossless: t.isLossless || t.sourceProviderId != 'youtube',
        localPath: t.localPath,
      );

  /// Ensures a synced YouTube playlist (`yt_pl_*`) has its remote tracks hydrated
  /// into `local_playlist_tracks` and non-destructively merged with any locally
  /// added tracks (`plt_*`).
  ///
  /// Fixes the bug where adding a single song to a synced playlist before opening it
  /// created 1 local row and caused `dbTracks.isNotEmpty` to hide all remote tracks.
  /// Also self-heals playlists that were previously affected.
  static Future<List<Track>> hydrateSyncedPlaylistTracks(
    AppDatabase db, {
    required String playlistId,
    String? description,
    Future<List<Track>> Function(String playlistId)? remoteFetcher,
  }) async {
    final existingDbTracks = await db.getTracksForPlaylist(playlistId);
    if (!isSyncedPlaylistId(playlistId)) {
      return existingDbTracks.map(_trackFromDb).toList();
    }

    final expectedCount = parseExpectedTrackCount(description);
    final hasHydratedRemoteRows = existingDbTracks.any(
      (t) =>
          t.id.startsWith('${playlistId}_sync_') ||
          (existingDbTracks.length > 1 && t.id.startsWith('${playlistId}_')),
    );
    // Hydrate if DB has no tracks, or has never been synced-hydrated yet (e.g. a user
    // added 1 track before ever opening the synced playlist, leaving only local rows).
    final needsHydration = existingDbTracks.isEmpty ||
        !hasHydratedRemoteRows ||
        (expectedCount != null &&
            expectedCount > 1 &&
            existingDbTracks.length < (expectedCount * 0.5).floor());

    if (!needsHydration) {
      return existingDbTracks.map(_trackFromDb).toList();
    }

    List<Track> remoteTracks = const [];
    try {
      final fetch = remoteFetcher ??
          ((String id) => YouTubeMusicProvider().getPlaylistTracks(id));
      remoteTracks = await fetch(playlistId);
    } catch (e) {
      debugPrint('[YouTubeLibrarySyncService] hydrateSyncedPlaylistTracks fetch error: $e');
    }

    if (remoteTracks.isEmpty) {
      return existingDbTracks.map(_trackFromDb).toList();
    }

    final existingById = <String>{for (final t in existingDbTracks) t.trackId};
    final existingBySig = <String>{
      for (final t in existingDbTracks) _normTrackSig(t.trackTitle, t.artistName),
    };

    // Preserve any locally added tracks (e.g. `plt_*`) that aren't in remoteTracks
    final remoteIdSet = <String>{for (final t in remoteTracks) t.id};
    final remoteSigSet = <String>{
      for (final t in remoteTracks) _normTrackSig(t.title, t.artistName),
    };
    final localExtras = existingDbTracks.where((t) {
      if (t.id.startsWith('${playlistId}_sync_')) return false;
      final sig = _normTrackSig(t.trackTitle, t.artistName);
      return !remoteIdSet.contains(t.trackId) &&
          !(sig.length > 3 && remoteSigSet.contains(sig));
    }).toList();

    // Persist remote tracks in original order without duplicating existing rows
    for (int i = 0; i < remoteTracks.length; i++) {
      final t = remoteTracks[i];
      final sig = _normTrackSig(t.title, t.artistName);
      if (existingById.contains(t.id) || (sig.length > 3 && existingBySig.contains(sig))) {
        continue;
      }
      try {
        await db.addTrackToPlaylist(
          LocalPlaylistTracksCompanion.insert(
            id: '${playlistId}_sync_${t.id}_$i',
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
            sortOrder: Value(i),
          ),
        );
        existingById.add(t.id);
        if (sig.length > 3) existingBySig.add(sig);
      } catch (_) {}
    }

    // Re-insert any local extras with sortOrder after the remote tracks so ordering is clean
    for (int j = 0; j < localExtras.length; j++) {
      final extra = localExtras[j];
      try {
        await db.addTrackToPlaylist(
          LocalPlaylistTracksCompanion(
            id: Value(extra.id),
            playlistId: Value(extra.playlistId),
            trackId: Value(extra.trackId),
            trackTitle: Value(extra.trackTitle),
            artistName: Value(extra.artistName),
            albumName: Value(extra.albumName),
            durationMs: Value(extra.durationMs),
            coverUrl: Value(extra.coverUrl),
            sourceProviderId: Value(extra.sourceProviderId),
            isLossless: Value(extra.isLossless),
            localPath: Value(extra.localPath),
            sortOrder: Value(remoteTracks.length + j),
          ),
        );
      } catch (_) {}
    }

    final merged = await db.getTracksForPlaylist(playlistId);
    return merged.map(_trackFromDb).toList();
  }

  /// Triggers an additive sync if signed in and not recently synced (or if [force] is true).
  Future<LibrarySyncResult?> syncNow(
    AppDatabase db, {
    bool force = false,
    http.Client? client,
  }) async {
    _boundDb = db;
    final auth = YouTubeAuthService();
    if (!auth.isAuthenticated || (auth.activeCookies?.trim().isEmpty ?? true)) {
      return null;
    }
    if (_isSyncing) return _lastResult;
    if (!force &&
        _lastSyncAt != null &&
        DateTime.now().difference(_lastSyncAt!) < autoSyncCooldown &&
        (_lastResult?.totalSynced ?? 0) > 0) {
      return _lastResult;
    }

    _isSyncing = true;
    notifyListeners();

    final httpClient = client ?? http.Client();
    final ownsClient = client == null;
    var playlistsCount = 0;
    var albumsCount = 0;
    var likedCount = 0;
    String? errorMsg;

    try {
      final results = await Future.wait([
        fetchLibraryPlaylists(client: httpClient),
        fetchLibraryAlbums(client: httpClient),
        fetchLikedTracks(client: httpClient),
      ]);

      final playlists = results[0] as List<SyncedLibraryPlaylist>;
      final albums = results[1] as List<SyncedLibraryAlbum>;
      final likedTracks = results[2] as List<Track>;

      // 1. Upsert playlists additively into local_playlists
      final existingPlaylists = await db.getAllPlaylists();
      final existingMap = {for (final pl in existingPlaylists) pl.id: pl};

      for (final pl in playlists) {
        final dbId = pl.localDbId;
        final desc = pl.subtitle.trim().isNotEmpty
            ? 'Synced playlist • ${pl.subtitle.trim()}'
            : 'Synced playlist';
        final existing = existingMap[dbId];
        if (existing == null) {
          await db.createPlaylist(
            id: dbId,
            name: pl.title,
            description: desc,
            colorValue: 0xFF6366F1,
            iconCode: 0xe4ed, // queue_music_rounded
          );
        } else if (existing.name != pl.title || existing.description != desc) {
          await db.renamePlaylist(dbId, pl.title);
        }
        playlistsCount++;
      }

      // 2. Upsert saved albums additively into saved_albums
      await db.initSavedAlbumsTable();
      for (final alb in albums) {
        await db.saveAlbum(
          albumId: alb.browseId,
          title: alb.title,
          artistName: alb.artistName.isNotEmpty ? alb.artistName : 'Artist',
          coverUrl: alb.coverUrl,
          releaseYear: alb.releaseYear,
          sourceProviderId: 'youtube',
        );
        albumsCount++;
      }

      // 3. Add liked songs non-destructively (never overwrite/remove local likes)
      final now = DateTime.now();
      for (final t in likedTracks) {
        if (t.id.isEmpty || t.title.isEmpty) continue;
        await db.into(db.localLikedTracks).insert(
          LocalLikedTracksCompanion.insert(
            trackId: t.id,
            title: t.title,
            artistName: t.artistName.isNotEmpty ? t.artistName : 'Artist',
            albumName: t.albumName,
            durationMs: t.durationMs,
            coverUrl: Value(t.coverUrl),
            sourceProviderId: 'youtube',
            likedAt: Value(now),
          ),
          mode: InsertMode.insertOrIgnore,
        );
        likedCount++;
      }

      if (playlistsCount == 0 && albumsCount == 0 && likedCount == 0) {
        // Check if session looks expired (e.g. cookies missing SAPISID)
        final headers = auth.buildInnerTubeAuthHeaders();
        if (!headers.containsKey('Authorization')) {
          errorMsg = 'Session is missing required auth token. Try signing in again.';
        }
      }

      _lastSyncAt = DateTime.now();
      _lastResult = LibrarySyncResult(
        playlistsSynced: playlistsCount,
        albumsSynced: albumsCount,
        likedTracksSynced: likedCount,
        error: errorMsg,
        timestamp: _lastSyncAt!,
      );
      return _lastResult;
    } catch (e) {
      debugPrint('[YouTubeLibrarySyncService] Sync failed: $e');
      _lastResult = LibrarySyncResult(
        playlistsSynced: playlistsCount,
        albumsSynced: albumsCount,
        likedTracksSynced: likedCount,
        error: 'Could not sync library right now. Check your connection and try again.',
        timestamp: DateTime.now(),
      );
      return _lastResult;
    } finally {
      if (ownsClient) {
        httpClient.close();
      }
      _isSyncing = false;
      notifyListeners();
    }
  }

  Future<Map<String, dynamic>?> _postBrowse(
    Map<String, dynamic> payload, {
    required http.Client client,
  }) async {
    final headers = <String, String>{
      'Content-Type': 'application/json',
      'User-Agent':
          'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36',
      'Origin': 'https://music.youtube.com',
      'Referer': 'https://music.youtube.com/',
      'Accept-Language': 'en-US,en;q=0.9',
      ...YouTubeAuthService().buildInnerTubeAuthHeaders(),
    };
    if (!headers.containsKey('Cookie')) return null;

    final body = jsonEncode({
      'context': {
        'client': {
          'clientName': 'WEB_REMIX',
          'clientVersion': _webRemixVersion,
          'hl': 'en',
          'gl': 'US',
        },
      },
      ...payload,
    });

    final uri = Uri.parse('https://music.youtube.com/youtubei/v1/browse?prettyPrint=false');
    final resp = await client.post(uri, headers: headers, body: body).timeout(const Duration(seconds: 12));
    if (resp.statusCode != 200) return null;
    final decoded = jsonDecode(utf8.decode(resp.bodyBytes));
    return decoded is Map<String, dynamic> ? decoded : null;
  }

  Future<List<SyncedLibraryPlaylist>> fetchLibraryPlaylists({required http.Client client}) async {
    final collected = <SyncedLibraryPlaylist>[];
    final seenIds = <String>{};

    var json = await _postBrowse({'browseId': 'FEmusic_liked_playlists'}, client: client);
    var pages = 0;
    while (json != null && pages < 4) {
      pages++;
      for (final pl in parseLibraryPlaylistsResponse(json)) {
        if (seenIds.add(pl.browseId)) {
          collected.add(pl);
        }
      }
      final continuation = extractContinuationToken(json);
      if (continuation == null || continuation.isEmpty) break;
      json = await _postBrowse({'continuation': continuation}, client: client);
    }
    return collected;
  }

  Future<List<SyncedLibraryAlbum>> fetchLibraryAlbums({required http.Client client}) async {
    final collected = <SyncedLibraryAlbum>[];
    final seenIds = <String>{};

    var json = await _postBrowse({'browseId': 'FEmusic_liked_albums'}, client: client);
    var pages = 0;
    while (json != null && pages < 4) {
      pages++;
      for (final alb in parseLibraryAlbumsResponse(json)) {
        if (seenIds.add(alb.browseId)) {
          collected.add(alb);
        }
      }
      final continuation = extractContinuationToken(json);
      if (continuation == null || continuation.isEmpty) break;
      json = await _postBrowse({'continuation': continuation}, client: client);
    }
    return collected;
  }

  Future<List<Track>> fetchLikedTracks({required http.Client client}) async {
    final collected = <Track>[];
    final seenIds = <String>{};

    var json = await _postBrowse({'browseId': 'FEmusic_liked_videos'}, client: client);
    var initial = json != null ? parseLikedTracksResponse(json) : <Track>[];
    if (initial.isEmpty) {
      // Fallback to VLLM (Liked Music playlist browseId)
      json = await _postBrowse({'browseId': 'VLLM'}, client: client);
      initial = json != null ? parseLikedTracksResponse(json) : <Track>[];
    }

    var pages = 0;
    while (json != null && pages < 3 && collected.length < 250) {
      pages++;
      final batch = pages == 1 ? initial : parseLikedTracksResponse(json);
      for (final t in batch) {
        if (seenIds.add(t.id)) {
          collected.add(t);
        }
      }
      final continuation = extractContinuationToken(json);
      if (continuation == null || continuation.isEmpty) break;
      json = await _postBrowse({'continuation': continuation}, client: client);
    }
    return collected;
  }

  // ---------------------------------------------------------------------------
  // Pure InnerTube response parsers (public static for unit testing)
  // ---------------------------------------------------------------------------

  @visibleForTesting
  static List<SyncedLibraryPlaylist> parseLibraryPlaylistsResponse(Map<String, dynamic> root) {
    final out = <SyncedLibraryPlaylist>[];
    final items = _collectLibraryItems(root);

    for (final item in items) {
      final twoRow = item['musicTwoRowItemRenderer'];
      if (twoRow is Map<String, dynamic>) {
        final browseId = (twoRow['navigationEndpoint']?['browseEndpoint']?['browseId'] as String?)?.trim() ?? '';
        final title = _extractRunsText(twoRow['title'] as Map<String, dynamic>?);
        if (browseId.isEmpty || title.isEmpty) continue;
        // Skip system placeholders & duplicate "Liked Music" (already shown as dedicated Liked Songs card)
        if (browseId == 'SE' ||
            browseId == 'VLSE' ||
            browseId == 'VLLM' ||
            browseId == 'LM' ||
            browseId == 'FEmusic_liked_videos') {
          continue;
        }
        final subtitle = _extractRunsText(twoRow['subtitle'] as Map<String, dynamic>?);
        final coverUrl = _extractThumbnail(twoRow['thumbnailRenderer'] as Map<String, dynamic>?);
        out.add(SyncedLibraryPlaylist(
          browseId: browseId,
          title: title,
          subtitle: subtitle,
          coverUrl: coverUrl,
        ));
        continue;
      }

      final respRow = item['musicResponsiveListItemRenderer'];
      if (respRow is Map<String, dynamic>) {
        final browseId = (respRow['navigationEndpoint']?['browseEndpoint']?['browseId'] as String?)?.trim() ?? '';
        if (browseId.isEmpty ||
            browseId == 'SE' ||
            browseId == 'VLSE' ||
            browseId == 'VLLM' ||
            browseId == 'LM') {
          continue;
        }
        final flexCols = respRow['flexColumns'] as List<dynamic>?;
        final title = _extractFlexColumnText(flexCols, 0);
        final subtitle = _extractFlexColumnText(flexCols, 1);
        final coverUrl = _extractThumbnail(respRow['thumbnail'] as Map<String, dynamic>?);
        if (title.isEmpty) continue;
        out.add(SyncedLibraryPlaylist(
          browseId: browseId,
          title: title,
          subtitle: subtitle,
          coverUrl: coverUrl,
        ));
      }
    }
    return out;
  }

  @visibleForTesting
  static List<SyncedLibraryAlbum> parseLibraryAlbumsResponse(Map<String, dynamic> root) {
    final out = <SyncedLibraryAlbum>[];
    final items = _collectLibraryItems(root);

    for (final item in items) {
      final twoRow = item['musicTwoRowItemRenderer'];
      if (twoRow is Map<String, dynamic>) {
        final browseId = (twoRow['navigationEndpoint']?['browseEndpoint']?['browseId'] as String?)?.trim() ?? '';
        final title = _extractRunsText(twoRow['title'] as Map<String, dynamic>?);
        if (browseId.isEmpty || title.isEmpty) continue;
        final subtitle = _extractRunsText(twoRow['subtitle'] as Map<String, dynamic>?);
        final meta = _parseAlbumSubtitle(subtitle);
        final coverUrl = _extractThumbnail(twoRow['thumbnailRenderer'] as Map<String, dynamic>?);
        out.add(SyncedLibraryAlbum(
          browseId: browseId,
          title: title,
          artistName: meta.artist,
          releaseYear: meta.year,
          coverUrl: coverUrl,
        ));
        continue;
      }

      final respRow = item['musicResponsiveListItemRenderer'];
      if (respRow is Map<String, dynamic>) {
        final browseId = (respRow['navigationEndpoint']?['browseEndpoint']?['browseId'] as String?)?.trim() ?? '';
        if (browseId.isEmpty) continue;
        final flexCols = respRow['flexColumns'] as List<dynamic>?;
        final title = _extractFlexColumnText(flexCols, 0);
        final subtitle = _extractFlexColumnText(flexCols, 1);
        if (title.isEmpty) continue;
        final meta = _parseAlbumSubtitle(subtitle);
        final coverUrl = _extractThumbnail(respRow['thumbnail'] as Map<String, dynamic>?);
        out.add(SyncedLibraryAlbum(
          browseId: browseId,
          title: title,
          artistName: meta.artist,
          releaseYear: meta.year,
          coverUrl: coverUrl,
        ));
      }
    }
    return out;
  }

  static List<Track> parseLikedTracksResponse(Map<String, dynamic> root) {
    final out = <Track>[];
    final items = _collectLibraryItems(root);

    for (final item in items) {
      final renderer = item['musicResponsiveListItemRenderer'];
      if (renderer is! Map<String, dynamic>) continue;

      final videoId = (renderer['playlistItemData']?['videoId'] as String?)?.trim() ??
          (renderer['overlay']?['musicItemThumbnailOverlayRenderer']?['content']
              ?['musicPlayButtonRenderer']?['playNavigationEndpoint']?['watchEndpoint']?['videoId'] as String?)?.trim() ??
          '';
      if (videoId.isEmpty) continue;

      final flexCols = renderer['flexColumns'] as List<dynamic>?;
      final fixedCols = renderer['fixedColumns'] as List<dynamic>?;
      final title = _extractFlexColumnText(flexCols, 0);
      if (title.isEmpty) continue;

      final secondCol = _extractFlexColumnRuns(flexCols, 1);
      final thirdCol = _extractFlexColumnText(flexCols, 2);

      var artist = '';
      var album = thirdCol;
      var durationMs = 0;

      for (final run in secondCol) {
        final text = (run['text'] as String?)?.trim() ?? '';
        if (text.isEmpty || text == '•' || text == '·' || text == '-') continue;
        final navPage = run['navigationEndpoint']?['browseEndpoint']
            ?['browseEndpointContextSupportedConfigs']?['browseEndpointContextMusicConfig']?['pageType'] as String?;
        if (navPage == 'MUSIC_PAGE_TYPE_ALBUM' && album.isEmpty) {
          album = text;
        } else if (RegExp(r'^\d{1,2}:\d{2}(?::\d{2})?$').hasMatch(text)) {
          durationMs = _parseDurationMs(text);
        } else if (artist.isEmpty && !text.toLowerCase().contains('views') && !text.toLowerCase().contains('plays')) {
          artist = text;
        }
      }

      if (durationMs == 0 && fixedCols != null && fixedCols.isNotEmpty) {
        final durText = _extractRunsText(
          fixedCols.first?['musicResponsiveListItemFixedColumnRenderer']?['text'] as Map<String, dynamic>?,
        );
        durationMs = _parseDurationMs(durText);
      }

      final coverUrl = _extractThumbnail(renderer['thumbnail'] as Map<String, dynamic>?);
      out.add(Track(
        id: videoId,
        title: title,
        artistName: artist.isNotEmpty ? artist : 'Artist',
        albumName: album,
        durationMs: durationMs,
        coverUrl: coverUrl,
        sourceProviderId: 'youtube',
        isLossless: false,
        codec: 'OPUS',
        bitrateKbps: 160,
      ));
    }
    return out;
  }

  static List<Map<String, dynamic>> _collectLibraryItems(Map<String, dynamic> root) {
    final items = <Map<String, dynamic>>[];

    void visitSections(dynamic sections) {
      if (sections is! List) return;
      for (final sec in sections) {
        if (sec is! Map<String, dynamic>) continue;
        final gridItems = sec['gridRenderer']?['items'];
        if (gridItems is List) {
          for (final g in gridItems) {
            if (g is Map<String, dynamic>) items.add(g);
          }
        }
        final shelfItems = sec['musicShelfRenderer']?['contents'];
        if (shelfItems is List) {
          for (final s in shelfItems) {
            if (s is Map<String, dynamic>) items.add(s);
          }
        }
        final playlistItems = sec['musicPlaylistShelfRenderer']?['contents'];
        if (playlistItems is List) {
          for (final p in playlistItems) {
            if (p is Map<String, dynamic>) items.add(p);
          }
        }
        final carouselItems = sec['musicCarouselShelfRenderer']?['contents'];
        if (carouselItems is List) {
          for (final c in carouselItems) {
            if (c is Map<String, dynamic>) items.add(c);
          }
        }
        final itemSection = sec['itemSectionRenderer']?['contents'];
        if (itemSection is List) {
          visitSections(itemSection);
        }
      }
    }

    // Standard singleColumnBrowseResultsRenderer
    visitSections(
      root['contents']?['singleColumnBrowseResultsRenderer']?['tabs']?[0]?['tabRenderer']
          ?['content']?['sectionListRenderer']?['contents'],
    );
    // Two-column layout (used by playlists / Liked Music on newer WEB_REMIX responses)
    visitSections(
      root['contents']?['twoColumnBrowseResultsRenderer']?['secondaryContents']
          ?['sectionListRenderer']?['contents'],
    );
    visitSections(
      root['contents']?['twoColumnBrowseResultsRenderer']?['tabs']?[0]?['tabRenderer']
          ?['content']?['sectionListRenderer']?['contents'],
    );

    // Continuation responses
    final contActions = root['onResponseReceivedActions'];
    if (contActions is List) {
      for (final act in contActions) {
        final contItems = act?['appendContinuationItemsAction']?['continuationItems'];
        if (contItems is List) {
          for (final c in contItems) {
            if (c is Map<String, dynamic>) items.add(c);
          }
        }
      }
    }
    final gridCont = root['continuationContents']?['gridContinuation']?['items'];
    if (gridCont is List) {
      for (final c in gridCont) {
        if (c is Map<String, dynamic>) items.add(c);
      }
    }
    final shelfCont = root['continuationContents']?['musicShelfContinuation']?['contents'];
    if (shelfCont is List) {
      for (final c in shelfCont) {
        if (c is Map<String, dynamic>) items.add(c);
      }
    }
    final playlistCont = root['continuationContents']?['musicPlaylistShelfContinuation']?['contents'];
    if (playlistCont is List) {
      for (final c in playlistCont) {
        if (c is Map<String, dynamic>) items.add(c);
      }
    }

    return items;
  }

  @visibleForTesting
  static String? extractContinuationToken(Map<String, dynamic> root) {
    String? findInList(dynamic list) {
      if (list is! List) return null;
      for (final item in list.reversed) {
        if (item is Map<String, dynamic>) {
          final tok = item['continuationItemRenderer']?['continuationEndpoint']
              ?['continuationCommand']?['token'] as String?;
          if (tok != null && tok.isNotEmpty) return tok;
        }
      }
      return null;
    }

    final gridTok = (root['continuationContents']?['gridContinuation']?['continuations']?[0]
        ?['nextContinuationData']?['continuation'] as String?);
    if (gridTok != null && gridTok.isNotEmpty) return gridTok;

    final shelfTok = (root['continuationContents']?['musicShelfContinuation']?['continuations']?[0]
        ?['nextContinuationData']?['continuation'] as String?);
    if (shelfTok != null && shelfTok.isNotEmpty) return shelfTok;

    final plTok = (root['continuationContents']?['musicPlaylistShelfContinuation']?['continuations']?[0]
        ?['nextContinuationData']?['continuation'] as String?);
    if (plTok != null && plTok.isNotEmpty) return plTok;

    final sections = root['contents']?['singleColumnBrowseResultsRenderer']?['tabs']?[0]
            ?['tabRenderer']?['content']?['sectionListRenderer']?['contents'] ??
        root['contents']?['twoColumnBrowseResultsRenderer']?['secondaryContents']
            ?['sectionListRenderer']?['contents'];
    if (sections is List) {
      for (final sec in sections) {
        if (sec is! Map<String, dynamic>) continue;
        final tok = findInList(sec['gridRenderer']?['items']) ??
            findInList(sec['musicShelfRenderer']?['contents']) ??
            findInList(sec['musicPlaylistShelfRenderer']?['contents']);
        if (tok != null) return tok;
      }
    }
    return null;
  }

  static String _extractRunsText(Map<String, dynamic>? node) {
    if (node == null) return '';
    final runs = node['runs'];
    if (runs is List) {
      return runs.map((r) => r is Map ? (r['text']?.toString() ?? '') : '').join('').trim();
    }
    return (node['simpleText']?.toString() ?? '').trim();
  }

  static List<Map<String, dynamic>> _extractFlexColumnRuns(List<dynamic>? flexCols, int index) {
    if (flexCols == null || index >= flexCols.length) return const [];
    final runs = flexCols[index]?['musicResponsiveListItemFlexColumnRenderer']?['text']?['runs'];
    if (runs is List) {
      return runs.whereType<Map<String, dynamic>>().toList();
    }
    return const [];
  }

  static String _extractFlexColumnText(List<dynamic>? flexCols, int index) {
    final runs = _extractFlexColumnRuns(flexCols, index);
    return runs.map((r) => r['text']?.toString() ?? '').join('').trim();
  }

  static String? _extractThumbnail(Map<String, dynamic>? container) {
    final thumbs = (container?['musicThumbnailRenderer']?['thumbnail']?['thumbnails'] ??
        container?['thumbnail']?['thumbnails']) as List<dynamic>?;
    if (thumbs == null || thumbs.isEmpty) return null;
    final raw = thumbs.last['url'] as String?;
    if (raw == null || raw.isEmpty) return null;
    return ArtworkUtils.getHighResUrl(raw, targetSize: 600);
  }

  static ({String artist, int? year}) _parseAlbumSubtitle(String subtitle) {
    if (subtitle.isEmpty) return (artist: 'Artist', year: null);
    final parts = subtitle
        .split(RegExp(r'\s*[•·]\s*'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    const skipWords = {'album', 'ep', 'single', 'compilation', 'playlist'};
    String artist = '';
    int? year;
    for (final part in parts) {
      final lower = part.toLowerCase();
      if (skipWords.contains(lower)) continue;
      if (RegExp(r'^\d{4}$').hasMatch(part)) {
        year = int.tryParse(part);
      } else if (artist.isEmpty) {
        artist = part;
      }
    }
    return (artist: artist.isNotEmpty ? artist : 'Artist', year: year);
  }

  static int _parseDurationMs(String text) {
    final parts = text.trim().split(':').map(int.tryParse).toList();
    if (parts.any((p) => p == null)) return 0;
    if (parts.length == 2) {
      return ((parts[0]! * 60) + parts[1]!) * 1000;
    } else if (parts.length == 3) {
      return ((parts[0]! * 3600) + (parts[1]! * 60) + parts[2]!) * 1000;
    }
    return 0;
  }
}
