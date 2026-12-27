import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:flutter/foundation.dart';
import '../../core/services/rust_service.dart';
import '../../core/settings/app_settings.dart';
import '../../core/widgets/argon_artwork.dart';
import '../../src/rust/api/ytm.dart';
import '../../src/rust/innertube.dart';
import '../../data/lyrics/lyricsplus_client.dart';
import '../analytics/music_age_calculator.dart';
import '../auth/youtube_auth_service.dart';
import '../auth/youtube_library_sync_service.dart';
import '../models/genre_models.dart';
import '../search/innertube_search_service.dart';
import '../search/search_relevance_ranker.dart';
import '../models/music_models.dart';
import '../models/quality_tier.dart';
import '../video/video_stream_resolver.dart';
import 'music_provider.dart';

/// In-app native YouTube Music client.
/// Directly communicates with InnerTube via native Rust reqwest bindings (no local server, no port).
class YouTubeMusicProvider implements MusicProvider {
  @override
  String get id => 'youtube';

  @override
  String get displayName => 'Streaming';

  @override
  bool isEnabled = true;

  YouTubeMusicProvider();

  @override
  Future<bool> initialize() async {
    // Native client is built directly into rust_core; no local server needed.
    return true;
  }

  bool get isAuthenticated {
    if (!RustService.isRustReady) return false;
    try {
      return ytmIsAuthenticated();
    } catch (_) {
      return false;
    }
  }

  EngineHealthStatus getEngineStatus() {
    if (!RustService.isRustReady) {
      return EngineHealthStatus(
        status: RustService.initError != null ? 'Degraded' : 'Initializing',
        details: RustService.initError != null
            ? 'Native initialization error: ${RustService.initError} (DLL: ${RustService.resolvedDllPath})'
            : 'Waiting for RustLib.init() to complete...',
        version: 1,
        activeClient: 'NONE',
      );
    }
    try {
      return ytmGetEngineStatus();
    } catch (e) {
      return EngineHealthStatus(
        status: 'Degraded',
        details: 'Failed to inspect engine: $e',
        version: 1,
        activeClient: 'UNKNOWN',
      );
    }
  }

  bool _isReady() => RustService.isRustReady;

  Future<String> updateEngine({String? remoteUrl}) async {
    if (!_isReady()) return 'Engine unavailable';
    try {
      return await ytmUpdateEngine(remoteUrl: remoteUrl);
    } catch (e) {
      return 'Engine update failed: $e';
    }
  }

  Future<bool> likeTrack(String videoId, bool isLike) async {
    if (!_isReady()) return false;
    try {
      return await ytmLikeTrack(videoId: videoId, isLike: isLike);
    } catch (e) {
      debugPrint('Native ytmLikeTrack error: $e');
      return false;
    }
  }

  Future<List<Track>> getLibrary() async {
    if (!_isReady()) return [];
    try {
      final items = await ytmGetLibrary();
      return items.map((item) {
        return Track(
          id: item.id,
          title: item.title,
          artistName: item.artist.isNotEmpty ? item.artist : 'Unknown Artist',
          albumName: (item.album.isNotEmpty && !PlaybackContext.isSeparator(item.album)) ? item.album : '',
          durationMs: item.durationMs.toInt(),
          coverUrl: item.thumbnailUrl.isNotEmpty ? item.thumbnailUrl : null,
          sourceProviderId: id,
          isLossless: false, // Strictly lossy per honesty policy
          codec: 'OPUS',
          bitrateKbps: 160,
        );
      }).toList();
    } catch (e) {
      debugPrint('Native ytmGetLibrary error: $e');
      return [];
    }
  }

  static const String _webRemixVersion = '1.20260707.12.00';
  static const Map<String, String> _innerTubeHeaders = {
    'Content-Type': 'application/json',
    'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36',
    'Origin': 'https://music.youtube.com',
    'Referer': 'https://music.youtube.com/',
  };

  static final Map<String, ({AlbumPageData data, DateTime timestamp})> _albumPageCache = {};

  @visibleForTesting
  static void seedAlbumCacheForTesting(String key, AlbumPageData data) {
    _albumPageCache[key] = (data: data, timestamp: DateTime.now());
  }

  @visibleForTesting
  static void clearAlbumCacheForTesting() {
    _albumPageCache.clear();
  }

  static Future<Map<String, dynamic>?> _postInnerTube(
    String endpoint,
    Map<String, dynamic> payload, {
    Duration timeout = const Duration(seconds: 6),
    http.Client? client,
    bool authenticated = false,
  }) async {
    final c = client ?? http.Client();
    try {
      final url = Uri.parse('https://music.youtube.com/youtubei/v1/$endpoint?prettyPrint=false');
      final body = jsonEncode({
        'context': {
          'client': {
            'clientName': 'WEB_REMIX',
            'clientVersion': _webRemixVersion,
            'hl': 'en',
            'gl': 'US',
          }
        },
        ...payload,
      });
      final headers = <String, String>{..._innerTubeHeaders};
      if (authenticated) {
        headers.addAll(YouTubeAuthService().buildInnerTubeAuthHeaders());
      }
      final resp = await c.post(url, headers: headers, body: body).timeout(timeout);
      if (resp.statusCode != 200) return null;
      return jsonDecode(resp.body) as Map<String, dynamic>;
    } catch (e) {
      debugPrint('[YouTubeMusicProvider] InnerTube $endpoint error: $e');
      return null;
    } finally {
      if (client == null) {
        c.close();
      }
    }
  }

  static bool isValidAlbumBrowseId(String id) {
    final trimmed = id.trim();
    return trimmed.startsWith('MPRE') ||
        trimmed.startsWith('OLAK') ||
        trimmed.startsWith('VLOLAK');
  }

  static String? _extractLastThumb(Map<String, dynamic>? thumbContainer) {
    final thumbs = thumbContainer?['musicThumbnailRenderer']?['thumbnail']?['thumbnails'] as List<dynamic>?;
    if (thumbs == null || thumbs.isEmpty) return null;
    final raw = thumbs.last['url'] as String?;
    if (raw == null || raw.isEmpty) return null;
    return ArtworkUtils.getHighResUrl(raw, targetSize: 1200);
  }

  static bool _hasExplicitBadge(Map<String, dynamic> renderer) {
    final badges = renderer['badges'] as List<dynamic>?;
    if (badges == null) return false;
    for (final b in badges) {
      final iconType = b?['musicInlineBadgeRenderer']?['icon']?['iconType'] as String?;
      if (iconType == 'MUSIC_EXPLICIT_BADGE') return true;
    }
    return false;
  }

  @override
  Future<HomeFeed> getHomeFeed() async {
    final nativeFuture = _isReady() ? ytmGetHome().catchError((_) => <InnerTubeShelf>[]) : Future.value(<InnerTubeShelf>[]);
    final albumShelvesFuture = _fetchBrowseAlbumShelves('FEmusic_home');

    final results = await Future.wait([nativeFuture, albumShelvesFuture]);
    final shelves = results[0] as List<InnerTubeShelf>;
    final albumShelves = results[1] as List<HomeSection>;

    final sections = <HomeSection>[];
    final seenAlbumTitles = <String>{};

    for (final shelf in shelves) {
      final items = shelf.items.map((item) {
        return Track(
          id: item.id,
          title: item.title,
          artistName: item.artist.isNotEmpty ? item.artist : 'YouTube Artist',
          albumName: item.album.isNotEmpty ? item.album : 'YouTube Music',
          durationMs: item.durationMs.toInt(),
          coverUrl: item.thumbnailUrl.isNotEmpty ? item.thumbnailUrl : null,
          sourceProviderId: id,
          isLossless: false,
          codec: 'OPUS',
          bitrateKbps: 160,
        );
      }).toList();

      sections.add(HomeSection(
        title: shelf.title.isNotEmpty ? shelf.title : 'Featured',
        items: items,
      ));
    }

    for (final albSec in albumShelves) {
      final key = albSec.title.toLowerCase().trim();
      if (seenAlbumTitles.add(key)) {
        sections.add(albSec);
      }
    }

    return HomeFeed(sections: sections);
  }

  Future<HomeFeed> getExploreFeed() async {
    final nativeFuture = _isReady() ? ytmGetExplore().catchError((_) => <InnerTubeShelf>[]) : Future.value(<InnerTubeShelf>[]);
    final albumShelvesFuture = _fetchBrowseAlbumShelves('FEmusic_explore');

    final results = await Future.wait([nativeFuture, albumShelvesFuture]);
    final shelves = results[0] as List<InnerTubeShelf>;
    final albumShelves = results[1] as List<HomeSection>;

    final sections = <HomeSection>[];
    for (final shelf in shelves) {
      final items = shelf.items.map((item) {
        return Track(
          id: item.id,
          title: item.title,
          artistName: item.artist.isNotEmpty ? item.artist : 'Artist',
          albumName: item.album.isNotEmpty ? item.album : 'Explore',
          durationMs: item.durationMs.toInt(),
          coverUrl: item.thumbnailUrl.isNotEmpty ? item.thumbnailUrl : null,
          sourceProviderId: id,
          isLossless: false,
          codec: 'OPUS',
          bitrateKbps: 160,
        );
      }).toList();

      sections.add(HomeSection(
        title: shelf.title.isNotEmpty ? shelf.title : 'Explore',
        items: items,
      ));
    }

    for (final albSec in albumShelves) {
      if (albSec.items.isNotEmpty) {
        sections.add(albSec);
      }
    }

    return HomeFeed(sections: sections);
  }

  Future<List<HomeSection>> _fetchBrowseAlbumShelves(String browseId) async {
    final data = await _postInnerTube('browse', {'browseId': browseId});
    if (data == null) return const [];
    return parseTwoRowAlbumShelves(data);
  }

  static List<HomeSection> parseTwoRowAlbumShelves(Map<String, dynamic> data) {
    final sections = data['contents']?['singleColumnBrowseResultsRenderer']?['tabs']?[0]
        ?['tabRenderer']?['content']?['sectionListRenderer']?['contents'] as List<dynamic>?;
    if (sections == null) return const [];

    final out = <HomeSection>[];
    for (final sec in sections) {
      final carousel = sec['musicCarouselShelfRenderer'] as Map<String, dynamic>?;
      if (carousel == null) continue;
      final shelfTitle = carousel['header']?['musicCarouselShelfBasicHeaderRenderer']
          ?['title']?['runs']?[0]?['text'] as String? ?? '';
      final contents = carousel['contents'] as List<dynamic>? ?? const [];
      final albums = <Album>[];

      for (final item in contents) {
        final twoRow = item['musicTwoRowItemRenderer'] as Map<String, dynamic>?;
        if (twoRow == null) continue;
        final nav = twoRow['navigationEndpoint']?['browseEndpoint'] as Map<String, dynamic>?;
        final bId = nav?['browseId'] as String? ?? '';
        final pageType = nav?['browseEndpointContextSupportedConfigs']
            ?['browseEndpointContextMusicConfig']?['pageType'] as String? ?? '';
        if (!isValidAlbumBrowseId(bId) && pageType != 'MUSIC_PAGE_TYPE_ALBUM') {
          continue;
        }
        final title = twoRow['title']?['runs']?[0]?['text'] as String? ?? '';
        if (title.isEmpty || PlaybackContext.isSeparator(title)) continue;

        final subRuns = twoRow['subtitle']?['runs'] as List<dynamic>? ?? const [];
        String artistName = '';
        String? artistId;
        int? releaseYear;
        String? albumType;
        for (final sub in subRuns) {
          final txt = (sub['text'] as String? ?? '').trim();
          if (txt.isEmpty || PlaybackContext.isSeparator(txt)) continue;
          final subNav = sub['navigationEndpoint']?['browseEndpoint'] as Map<String, dynamic>?;
          final subPageType = subNav?['browseEndpointContextSupportedConfigs']
              ?['browseEndpointContextMusicConfig']?['pageType'] as String? ?? '';
          final subBId = subNav?['browseId'] as String?;
          if (RegExp(r'^\d{4}$').hasMatch(txt)) {
            releaseYear ??= int.tryParse(txt);
          } else if (txt.toLowerCase() == 'album' || txt.toLowerCase() == 'ep' || txt.toLowerCase() == 'single') {
            albumType ??= txt;
          } else if (subPageType == 'MUSIC_PAGE_TYPE_ARTIST' || (subBId?.startsWith('UC') ?? false)) {
            if (artistName.isEmpty) {
              artistName = txt;
              artistId = subBId;
            }
          } else if (artistName.isEmpty) {
            artistName = txt;
          }
        }

        final cover = _extractLastThumb(twoRow['thumbnailRenderer'] as Map<String, dynamic>?);
        albums.add(Album(
          id: bId,
          title: title,
          artistName: artistName.isNotEmpty ? artistName : 'Various Artists',
          artistId: artistId,
          coverUrl: cover,
          releaseYear: releaseYear,
          albumType: albumType,
          sourceProviderId: 'youtube',
        ));
      }

      if (albums.length >= 2) {
        final normalizedTitle = shelfTitle.toLowerCase().contains('new')
            ? 'Albums for you'
            : (shelfTitle.isNotEmpty ? shelfTitle : 'Albums for you');
        out.add(HomeSection(title: normalizedTitle, items: albums));
      }
    }
    return out;
  }

  @visibleForTesting
  static ({String? hint, String? id}) parseUnfilteredTopResultHint(Map<String, dynamic>? data) {
    return InnerTubeSearchService.parseTopResultHint(data);
  }

  Future<List<String>> getSearchSuggestions(String query) async {
    return InnerTubeSearchService.fetchSuggestions(
      query,
      postFn: (ep, payload) => _postInnerTube(ep, payload, authenticated: isAuthenticated),
    );
  }

  @override
  Future<SearchResults> search(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const SearchResults();

    try {
      var res = await InnerTubeSearchService.searchAll(
        trimmed,
        postFn: (ep, payload) => _postInnerTube(ep, payload, authenticated: isAuthenticated),
        artworkUrlMapper: (raw) =>
            (raw != null && raw.isNotEmpty) ? ArtworkUtils.getHighResUrl(raw, targetSize: 1200) : null,
      );

      // Native Rust fallback if Dart InnerTube returned empty tracks
      if (res.tracks.isEmpty && _isReady()) {
        final nativeTracks = await ytmSearch(query: trimmed).catchError((_) => <InnerTubeTrack>[]);
        if (nativeTracks.isNotEmpty) {
          final fallbackTracks = nativeTracks.map((t) {
            return Track(
              id: t.id,
              title: t.title,
              artistName: t.artist.isNotEmpty ? t.artist : 'Unknown Artist',
              albumName: (t.album.isNotEmpty &&
                      !PlaybackContext.isSeparator(t.album) &&
                      t.album.toLowerCase() != 'streaming')
                  ? t.album
                  : '',
              durationMs: t.durationMs.toInt(),
              coverUrl: t.thumbnailUrl.isNotEmpty ? t.thumbnailUrl : null,
              sourceProviderId: id,
              isLossless: false,
            );
          }).toList();
          res = res.copyWith(
            tracks: SearchRelevanceRanker.rankTracks(trimmed, fallbackTracks),
          );
        }
      }
      return res;
    } catch (e) {
      debugPrint('Native/InnerTube search error: $e');
      return const SearchResults();
    }
  }

  Future<List<Album>> _searchInnerTubeAlbums(
    String query, {
    http.Client? client,
    bool fetchUnfilteredFallback = true,
  }) async {
    final filteredData = await _postInnerTube(
      'search',
      {
        'query': query,
        'params': 'EgWKAQIYAWoMEAMQBBAJEAoQBRAV', // Albums filter
      },
      client: client,
    );
    final albums = filteredData != null ? parseAlbumSearchResponse(filteredData) : <Album>[];
    if (albums.length >= 3 || !fetchUnfilteredFallback) return albums;

    // Also inspect unfiltered search (e.g. Top Result card shelf) if Albums filter was sparse
    final unfilteredData = await _postInnerTube('search', {'query': query}, client: client);
    if (unfilteredData != null) {
      final extra = parseAlbumSearchResponse(unfilteredData);
      final seen = albums.map((a) => a.id).toSet();
      for (final a in extra) {
        if (seen.add(a.id)) albums.add(a);
      }
    }
    return albums;
  }

  @visibleForTesting
  static List<Album> parseAlbumSearchResponse(Map<String, dynamic> data) {
    return InnerTubeSearchService.parseAlbumsFromSearchResponse(
      data,
      artworkUrlMapper: (raw) =>
          (raw != null && raw.isNotEmpty) ? ArtworkUtils.getHighResUrl(raw, targetSize: 1200) : null,
    );
  }

  @override
  Future<AudioStreamSource> getStream(String id, AudioQualityTier quality) async {
    if (!_isReady()) {
      throw StateError('Native Rust audio engine is not available for stream resolution');
    }

    final isPremium = AppSettings().youtubePremiumAudio;
    String primaryTier;
    switch (quality) {
      case AudioQualityTier.low:
        primaryTier = 'low';
        break;
      case AudioQualityTier.medium:
        primaryTier = 'medium';
        break;
      case AudioQualityTier.high:
        primaryTier = isPremium ? '256' : 'high';
        break;
      case AudioQualityTier.ultra:
        primaryTier = isPremium ? '256' : '320';
        break;
      case AudioQualityTier.lossless:
        primaryTier = isPremium ? '256' : 'best';
        break;
    }

    final tiersToAttempt = <String>[
      primaryTier,
      if (primaryTier != 'high') 'high',
      if (primaryTier != 'medium') 'medium',
      if (primaryTier != 'low') 'low',
    ];

    for (final tierStr in tiersToAttempt) {
      try {
        final res = await ytmResolveStream(videoId: id, qualityTier: tierStr);
        if (res.url.isNotEmpty) {
          final durMs = res.durationMs > BigInt.zero ? res.durationMs.toInt() : null;
          return AudioStreamSource(
            url: res.url,
            isLocalFile: false,
            codec: res.codec.toLowerCase() == 'opus' ? 'opus' : 'aac',
            bitrateKbps: res.bitrateKbps,
            sampleRate: res.sampleRate,
            bitDepth: 16,
            isLossless: false,
            durationMs: durMs,
          );
        }
      } catch (e) {
        debugPrint('Native ytmResolveStream tier $tierStr error: $e');
      }
    }

    // Secondary fallback: Attempt direct MP4 stream resolution via VideoStreamResolver (audio mode)
    try {
      final videoStream = await VideoStreamResolver().resolveVideoStream(
        id,
        qualityPreference: '360p',
        strictOfficialMatch: false,
        minHeight: 360,
        preferHls: false,
      );
      if (videoStream != null && videoStream.url.isNotEmpty) {
        return AudioStreamSource(
          url: videoStream.url,
          isLocalFile: false,
          codec: 'aac',
          bitrateKbps: 160,
          sampleRate: 48000,
          bitDepth: 16,
          isLossless: false,
        );
      }
    } catch (e) {
      debugPrint('[YouTubeMusicProvider] VideoStreamResolver fallback failed: $e');
    }

    throw StateError('Could not resolve stream for track: $id');
  }

  @override
  Future<List<Track>> getRelated(String id) async {
    if (!_isReady()) return [];
    try {
      final related = await ytmGetRelated(videoId: id);
      return related.map((item) {
        return Track(
          id: item.id,
          title: item.title,
          artistName: item.artist.isNotEmpty ? item.artist : 'Unknown Artist',
          albumName: (item.album.isNotEmpty && !PlaybackContext.isSeparator(item.album)) ? item.album : '',
          durationMs: item.durationMs.toInt(),
          coverUrl: item.thumbnailUrl.isNotEmpty ? item.thumbnailUrl : null,
          sourceProviderId: this.id,
          isLossless: false,
          codec: 'OPUS',
          bitrateKbps: 160,
        );
      }).toList();
    } catch (e) {
      debugPrint('Native ytmGetRelated error: $e');
      return [];
    }
  }

  @override
  Future<Track> getTrack(String id) async {
    final results = await search(id);
    if (results.tracks.isNotEmpty) {
      return results.tracks.first;
    }
    return Track(
      id: id,
      title: 'Track',
      artistName: 'Unknown Artist',
      albumName: '',
      durationMs: 0,
      sourceProviderId: this.id,
      isLossless: false,
    );
  }

  @override
  Future<String?> getLyrics(String id) async {
    try {
      final client = http.Client();
      final headers = {
        'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36',
        'Content-Type': 'application/json',
        'X-YouTube-Client-Name': '67',
        'X-YouTube-Client-Version': '1.20231204.01.00',
        'Origin': 'https://music.youtube.com',
        'Referer': 'https://music.youtube.com/',
      };

      // 1. Query Next endpoint to discover lyrics browseId tab
      final nextUri = Uri.parse('https://music.youtube.com/youtubei/v1/next?prettyPrint=false');
      final nextPayload = jsonEncode({
        'context': {
          'client': {
            'clientName': 'WEB_REMIX',
            'clientVersion': '1.20231204.01.00',
            'hl': 'en',
          }
        },
        'videoId': id,
      });

      final nextResp = await client
          .post(nextUri, headers: headers, body: nextPayload)
          .timeout(const Duration(seconds: 3));
      if (nextResp.statusCode != 200) return null;

      final nextData = jsonDecode(nextResp.body) as Map<String, dynamic>;
      final tabs = nextData['contents']?['singleColumnMusicWatchNextResultsRenderer']
          ?['tabbedRenderer']?['watchNextTabbedResultsRenderer']?['tabs'] as List<dynamic>?;
      if (tabs == null || tabs.isEmpty) return null;

      String? lyricsBrowseId;
      for (final tab in tabs) {
        final tr = tab['tabRenderer'] as Map<String, dynamic>?;
        if (tr == null) continue;
        final endpoint = tr['endpoint']?['browseEndpoint'];
        final browseId = endpoint?['browseId'] as String?;
        if (browseId != null && (browseId.startsWith('MPLY') || browseId == 'FEmusic_lyrics')) {
          lyricsBrowseId = browseId;
          break;
        }
      }

      if (lyricsBrowseId == null) return null;

      // 2. Query Browse endpoint with lyrics browseId
      final browseUri = Uri.parse('https://music.youtube.com/youtubei/v1/browse?prettyPrint=false');
      final browsePayload = jsonEncode({
        'context': {
          'client': {
            'clientName': 'WEB_REMIX',
            'clientVersion': '1.20231204.01.00',
            'hl': 'en',
          }
        },
        'browseId': lyricsBrowseId,
      });

      final browseResp = await client
          .post(browseUri, headers: headers, body: browsePayload)
          .timeout(const Duration(seconds: 3));
      if (browseResp.statusCode != 200) return null;

      final browseData = jsonDecode(browseResp.body) as Map<String, dynamic>;
      final sections = browseData['contents']?['sectionListRenderer']?['contents'] as List<dynamic>?;
      if (sections == null || sections.isEmpty) return null;

      final descShelf = sections[0]?['musicDescriptionShelfRenderer'] as Map<String, dynamic>?;
      final runs = descShelf?['description']?['runs'] as List<dynamic>?;
      if (runs != null && runs.isNotEmpty) {
        final buffer = StringBuffer();
        for (final run in runs) {
          final t = run['text']?.toString();
          if (t != null) buffer.write(t);
        }
        final lyricsText = buffer.toString().trim();
        if (lyricsText.isNotEmpty) {
          return lyricsText;
        }
      }
      return null;
    } catch (e) {
      debugPrint('[YouTubeMusicProvider] InnerTube getLyrics error: $e');
      return null;
    }
  }

  Future<List<Track>> getAlbumTracks(String albumId) async {
    final page = await getAlbumPage(albumId);
    if (page != null && page.tracks.isNotEmpty) {
      return page.tracks;
    }
    if (!isValidAlbumBrowseId(albumId)) {
      final resolved = await resolveAlbumPage(
        Album(id: albumId, title: albumId, artistName: '', sourceProviderId: id),
      );
      if (resolved != null && resolved.tracks.isNotEmpty) {
        return resolved.tracks;
      }
    }
    if (!_isReady()) return [];
    try {
      final browseId = albumId.startsWith('OLAK') ? 'VL$albumId' : albumId;
      final items = await ytmBrowseAlbumOrPlaylist(browseId: browseId);
      return items.map((t) => Track(
        id: t.id,
        title: t.title,
        artistName: t.artist.isNotEmpty ? t.artist : 'Artist',
        albumName: (t.album.isNotEmpty && !PlaybackContext.isSeparator(t.album) && t.album.toLowerCase() != 'streaming') ? t.album : '',
        durationMs: t.durationMs.toInt(),
        coverUrl: t.thumbnailUrl.isNotEmpty ? t.thumbnailUrl : null,
        sourceProviderId: id,
        isLossless: false,
        codec: null,
        bitrateKbps: null,
      )).toList();
    } catch (e) {
      debugPrint('Native ytmBrowseAlbumOrPlaylist error: $e');
      return [];
    }
  }

  Future<List<Track>> getPlaylistTracks(String playlistId) async {
    final cleanId = playlistId.startsWith('yt_pl_') ? playlistId.substring(6) : playlistId;
    final browseId = cleanId.startsWith('VL')
        ? cleanId
        : (cleanId.startsWith('PL') || cleanId.startsWith('OLAK') ? 'VL$cleanId' : cleanId);

    if (_isReady()) {
      try {
        final items = await ytmBrowseAlbumOrPlaylist(browseId: browseId);
        if (items.isNotEmpty) {
          return items
              .map((t) => Track(
                    id: t.id,
                    title: t.title,
                    artistName: t.artist.isNotEmpty ? t.artist : 'Artist',
                    albumName: (t.album.isNotEmpty &&
                            !PlaybackContext.isSeparator(t.album) &&
                            t.album.toLowerCase() != 'streaming')
                        ? t.album
                        : '',
                    durationMs: t.durationMs.toInt(),
                    coverUrl: t.thumbnailUrl.isNotEmpty ? t.thumbnailUrl : null,
                    sourceProviderId: id,
                    isLossless: false,
                    codec: null,
                    bitrateKbps: null,
                  ))
              .toList();
        }
      } catch (e) {
        debugPrint('Native ytmBrowseAlbumOrPlaylist error: $e');
      }
    }

    // Authenticated Dart InnerTube fallback (handles private playlists & cases where native core returns empty)
    try {
      final resp = await _postInnerTube(
        'browse',
        {'browseId': browseId},
        timeout: const Duration(seconds: 10),
        authenticated: YouTubeAuthService().isAuthenticated,
      );
      if (resp != null) {
        final tracks = YouTubeLibrarySyncService.parseLikedTracksResponse(resp);
        if (tracks.isNotEmpty) return tracks;
      }
    } catch (e) {
      debugPrint('[YouTubeMusicProvider] getPlaylistTracks Dart fallback error: $e');
    }
    return [];
  }

  Future<Album?> getAlbum(String id) async {
    final page = await getAlbumPage(id);
    return page?.album;
  }

  Future<AlbumPageData?> getAlbumPage(
    String browseId, {
    Album? fallbackAlbum,
    http.Client? client,
  }) async {
    final cleanId = browseId.trim();
    if (cleanId.isEmpty) return null;

    final now = DateTime.now();
    final cached = _albumPageCache[cleanId];
    if (cached != null && now.difference(cached.timestamp).inHours < 12) {
      return cached.data;
    }

    final effectiveBrowseId = cleanId.startsWith('OLAK') ? 'VL$cleanId' : cleanId;
    if (isValidAlbumBrowseId(cleanId) || effectiveBrowseId.startsWith('VL')) {
      final browseCandidates = <String>[
        effectiveBrowseId,
        if (effectiveBrowseId != cleanId) cleanId,
      ];
      for (final candidateId in browseCandidates) {
        final data = await _postInnerTube(
          'browse',
          {'browseId': candidateId},
          client: client,
        );
        if (data != null) {
          final parsed = parseAlbumBrowseData(data, fallbackAlbum: fallbackAlbum);
          if (parsed != null && parsed.tracks.isNotEmpty) {
            _albumPageCache[cleanId] = (data: parsed, timestamp: now);
            return parsed;
          }
        }
      }
    }

    // Native Rust fallback if available
    if (_isReady() && isValidAlbumBrowseId(cleanId)) {
      try {
        final items = await ytmBrowseAlbumOrPlaylist(browseId: effectiveBrowseId);
        if (items.isNotEmpty) {
          final tracks = items.asMap().entries.map((entry) {
            final t = entry.value;
            return Track(
              id: t.id,
              title: t.title,
              artistName: t.artist.isNotEmpty ? t.artist : (fallbackAlbum?.artistName ?? 'Artist'),
              albumName: t.album.isNotEmpty ? t.album : (fallbackAlbum?.title ?? ''),
              durationMs: t.durationMs.toInt(),
              coverUrl: t.thumbnailUrl.isNotEmpty ? t.thumbnailUrl : fallbackAlbum?.coverUrl,
              sourceProviderId: id,
              trackNumber: entry.key + 1,
            );
          }).toList();
          final resolvedAlbum = (fallbackAlbum ??
                  Album(
                    id: cleanId,
                    title: tracks.first.albumName.isNotEmpty ? tracks.first.albumName : cleanId,
                    artistName: tracks.first.artistName,
                    coverUrl: tracks.first.coverUrl,
                    sourceProviderId: id,
                  ))
              .copyWith(trackCount: tracks.length);
          final page = AlbumPageData(album: resolvedAlbum, tracks: tracks);
          _albumPageCache[cleanId] = (data: page, timestamp: now);
          return page;
        }
      } catch (e) {
        debugPrint('[YouTubeMusicProvider] getAlbumPage native fallback error: $e');
      }
    }

    return null;
  }

  /// Resolves any [Album] — even one created only from a track's album name or
  /// synthetic slug ID — to its real YouTube Music album browse page and tracks.
  Future<AlbumPageData?> resolveAlbumPage(Album album, {http.Client? client}) async {
    final cacheKey = '${album.id}|${album.title.toLowerCase().trim()}|${album.artistName.toLowerCase().trim()}';
    final now = DateTime.now();
    final cached = _albumPageCache[cacheKey];
    if (cached != null && now.difference(cached.timestamp).inHours < 12) {
      return cached.data;
    }

    // 1. Direct browse if ID is already a real InnerTube album/playlist ID
    if (isValidAlbumBrowseId(album.id)) {
      final direct = await getAlbumPage(album.id, fallbackAlbum: album, client: client);
      if (direct != null && direct.tracks.isNotEmpty) {
        _albumPageCache[cacheKey] = (data: direct, timestamp: now);
        return direct;
      }
    }

    // 2. Search InnerTube Albums to discover the canonical MPREb_... browseId
    final titleClean = album.title.trim();
    final artistClean = album.artistName.trim();
    if (titleClean.isEmpty) return null;

    var candidates = await _searchInnerTubeAlbums(
      artistClean.isNotEmpty && artistClean.toLowerCase() != 'unknown artist'
          ? '$titleClean $artistClean'
          : titleClean,
      client: client,
    );
    if (candidates.isEmpty && artistClean.isNotEmpty) {
      candidates = await _searchInnerTubeAlbums(titleClean, client: client);
    }

    if (candidates.isNotEmpty) {
      final normTitle = titleClean.toLowerCase();
      final normArtist = artistClean.toLowerCase();
      candidates.sort((a, b) {
        int score(Album alb) {
          var s = 0;
          final t = alb.title.toLowerCase().trim();
          final ar = alb.artistName.toLowerCase().trim();
          if (t == normTitle) {
            s += 100;
          } else if (t.contains(normTitle) || normTitle.contains(t)) {
            s += 50;
          }
          if (normArtist.isNotEmpty && (ar.contains(normArtist) || normArtist.contains(ar))) {
            s += 60;
          }
          if (alb.id.startsWith('MPRE')) s += 20;
          return s;
        }
        return score(b).compareTo(score(a));
      });

      for (final match in candidates.take(2)) {
        final page = await getAlbumPage(match.id, fallbackAlbum: match, client: client);
        if (page != null && page.tracks.isNotEmpty) {
          _albumPageCache[cacheKey] = (data: page, timestamp: now);
          return page;
        }
      }
    }

    // 3. Final fallback: search tracks by album + artist and filter matching album tracks
    if (_isReady()) {
      try {
        final query = artistClean.isNotEmpty ? '$titleClean $artistClean' : titleClean;
        final searchRes = await ytmSearch(query: query);
        final normTitle = titleClean.toLowerCase();
        final matching = searchRes
            .where((t) =>
                t.album.toLowerCase().trim() == normTitle ||
                t.album.toLowerCase().contains(normTitle))
            .toList();
        final chosen = matching.isNotEmpty ? matching : searchRes.take(8).toList();
        if (chosen.isNotEmpty) {
          final tracks = chosen.asMap().entries.map((e) {
            final t = e.value;
            return Track(
              id: t.id,
              title: t.title,
              artistName: t.artist.isNotEmpty ? t.artist : artistClean,
              albumName: t.album.isNotEmpty ? t.album : titleClean,
              durationMs: t.durationMs.toInt(),
              coverUrl: t.thumbnailUrl.isNotEmpty ? t.thumbnailUrl : album.coverUrl,
              sourceProviderId: id,
              trackNumber: e.key + 1,
            );
          }).toList();
          final page = AlbumPageData(
            album: album.copyWith(trackCount: tracks.length),
            tracks: tracks,
          );
          _albumPageCache[cacheKey] = (data: page, timestamp: now);
          return page;
        }
      } catch (_) {}
    }

    return null;
  }

  @visibleForTesting
  static AlbumPageData? parseAlbumBrowseData(
    Map<String, dynamic> bData, {
    Album? fallbackAlbum,
  }) {
    final twoColTabs = bData['contents']?['twoColumnBrowseResultsRenderer']?['tabs'] as List<dynamic>?;
    final singleColTabs = bData['contents']?['singleColumnBrowseResultsRenderer']?['tabs'] as List<dynamic>?;

    final header = (twoColTabs?[0]?['tabRenderer']?['content']?['sectionListRenderer']
            ?['contents']?[0]?['musicResponsiveHeaderRenderer'] ??
        twoColTabs?[0]?['tabRenderer']?['content']?['sectionListRenderer']
            ?['contents']?[0]?['musicEditablePlaylistDetailHeaderRenderer']?['header']?['musicResponsiveHeaderRenderer'] ??
        bData['header']?['musicResponsiveHeaderRenderer'] ??
        bData['header']?['musicEditablePlaylistDetailHeaderRenderer']?['header']?['musicResponsiveHeaderRenderer'] ??
        bData['header']?['musicDetailHeaderRenderer']) as Map<String, dynamic>?;

    String title = header?['title']?['runs']?[0]?['text'] as String? ?? fallbackAlbum?.title ?? '';
    String artistName = fallbackAlbum?.artistName ?? '';
    String? artistId = fallbackAlbum?.artistId;
    int? releaseYear = fallbackAlbum?.releaseYear;
    String? albumType = fallbackAlbum?.albumType;
    String? genre = fallbackAlbum?.genre;
    String? description = fallbackAlbum?.description;
    bool isExplicit = fallbackAlbum?.isExplicit ?? false;
    String? coverUrl = fallbackAlbum?.coverUrl;

    if (header != null) {
      final headerCover = _extractLastThumb(header['thumbnail'] as Map<String, dynamic>?);
      if (headerCover != null) coverUrl = headerCover;

      final strapRuns = header['straplineTextOne']?['runs'] as List<dynamic>?;
      if (strapRuns != null && strapRuns.isNotEmpty) {
        final parts = <String>[];
        for (final r in strapRuns) {
          final txt = (r['text'] as String? ?? '').trim();
          if (txt.isEmpty || PlaybackContext.isSeparator(txt)) continue;
          parts.add(txt);
          final bId = r['navigationEndpoint']?['browseEndpoint']?['browseId'] as String?;
          if (artistId == null && bId != null && bId.startsWith('UC')) {
            artistId = bId;
          }
        }
        if (parts.isNotEmpty) artistName = parts.join(', ');
      }

      final subRuns = header['subtitle']?['runs'] as List<dynamic>? ?? const [];
      for (final r in subRuns) {
        final txt = (r['text'] as String? ?? '').trim();
        if (txt.isEmpty || PlaybackContext.isSeparator(txt)) continue;
        final lower = txt.toLowerCase();
        final bId = r['navigationEndpoint']?['browseEndpoint']?['browseId'] as String?;
        final pageType = r['navigationEndpoint']?['browseEndpoint']
            ?['browseEndpointContextSupportedConfigs']?['browseEndpointContextMusicConfig']
            ?['pageType'] as String?;
        if (RegExp(r'^\d{4}$').hasMatch(txt)) {
          releaseYear = int.tryParse(txt);
        } else if (lower == 'album' || lower == 'ep' || lower == 'single') {
          albumType = txt;
        } else if (pageType == 'MUSIC_PAGE_TYPE_ARTIST' || (bId?.startsWith('UC') ?? false)) {
          if (artistName.isEmpty) artistName = txt;
          artistId ??= bId;
        } else if (genre == null &&
            !lower.contains('song') &&
            !lower.contains('minute') &&
            !lower.contains('hour')) {
          genre = txt;
        }
      }

      final descRuns = (header['description']?['musicDescriptionShelfRenderer']?['description']?['runs'] ??
          header['description']?['runs']) as List<dynamic>?;
      if (descRuns != null && descRuns.isNotEmpty) {
        final dText = descRuns.map((x) => x['text'] ?? '').join('').trim();
        if (dText.isNotEmpty) description = dText;
      }

      if (_hasExplicitBadge(header)) isExplicit = true;
    }

    // Fallback background/microformat metadata
    final micro = bData['microformat']?['microformatDataRenderer'] as Map<String, dynamic>?;
    if (title.isEmpty && micro != null) {
      title = micro['title'] as String? ?? '';
    }
    if ((coverUrl == null || coverUrl.isEmpty) && micro != null) {
      final mThumbs = micro['thumbnail']?['thumbnails'] as List<dynamic>?;
      if (mThumbs != null && mThumbs.isNotEmpty) {
        coverUrl = ArtworkUtils.getHighResUrl(mThumbs.last['url'] as String?, targetSize: 1200);
      }
    }

    final secContents = (bData['contents']?['twoColumnBrowseResultsRenderer']?['secondaryContents']
            ?['sectionListRenderer']?['contents'] ??
        twoColTabs?[0]?['tabRenderer']?['content']?['sectionListRenderer']?['contents'] ??
        singleColTabs?[0]?['tabRenderer']?['content']?['sectionListRenderer']?['contents']) as List<dynamic>?;

    final tracks = <Track>[];
    for (final sec in secContents ?? const []) {
      final descShelf = sec['musicDescriptionShelfRenderer'] as Map<String, dynamic>?;
      if (descShelf != null && (description == null || description.isEmpty)) {
        final runs = descShelf['description']?['runs'] as List<dynamic>?;
        final dText = runs?.map((x) => x['text'] ?? '').join('').trim();
        if (dText != null && dText.isNotEmpty) description = dText;
      }

      final shelfItems = (sec['musicShelfRenderer']?['contents'] ??
          sec['musicPlaylistShelfRenderer']?['contents']) as List<dynamic>?;
      if (shelfItems == null) continue;

      for (final item in shelfItems) {
        final r = item['musicResponsiveListItemRenderer'] as Map<String, dynamic>?;
        if (r == null) continue;
        final cols = r['flexColumns'] as List<dynamic>? ?? const [];
        if (cols.isEmpty) continue;

        final trackTitle = cols[0]?['musicResponsiveListItemFlexColumnRenderer']
            ?['text']?['runs']?[0]?['text'] as String? ?? '';
        if (trackTitle.isEmpty || PlaybackContext.isSeparator(trackTitle)) continue;

        final vid = (r['playlistItemData']?['videoId'] as String?) ??
            (cols[0]?['musicResponsiveListItemFlexColumnRenderer']?['text']?['runs']?[0]
                ?['navigationEndpoint']?['watchEndpoint']?['videoId'] as String?) ??
            (r['overlay']?['musicItemThumbnailOverlayRenderer']?['content']
                ?['musicPlayButtonRenderer']?['playNavigationEndpoint']?['watchEndpoint']
                ?['videoId'] as String?) ??
            '';
        if (vid.isEmpty) continue;

        final trackArtistParts = <String>[];
        if (cols.length > 1) {
          final runs = cols[1]?['musicResponsiveListItemFlexColumnRenderer']
              ?['text']?['runs'] as List<dynamic>? ?? const [];
          for (final run in runs) {
            final txt = (run['text'] as String? ?? '').trim();
            if (txt.isEmpty || PlaybackContext.isSeparator(txt)) continue;
            if (DurationParser.parse(txt) > 0) continue;
            if (!txt.toLowerCase().endsWith('plays') && !txt.toLowerCase().endsWith('views')) {
              trackArtistParts.add(txt);
            }
          }
        }
        final trackArtist = trackArtistParts.isNotEmpty
            ? trackArtistParts.join(', ')
            : (artistName.isNotEmpty ? artistName : 'Artist');

        int durMs = 0;
        final fixedCols = r['fixedColumns'] as List<dynamic>?;
        if (fixedCols != null && fixedCols.isNotEmpty) {
          final durText = fixedCols[0]?['musicResponsiveListItemFixedColumnRenderer']
              ?['text']?['runs']?[0]?['text'] as String?;
          durMs = DurationParser.parse(durText);
        }
        if (durMs == 0) {
          for (int ci = 1; ci < cols.length; ci++) {
            final runs = cols[ci]?['musicResponsiveListItemFlexColumnRenderer']
                ?['text']?['runs'] as List<dynamic>? ?? const [];
            for (final run in runs) {
              final txt = (run['text'] as String? ?? '').trim();
              final parsedDur = DurationParser.parse(txt);
              if (parsedDur > 0 && txt.contains(':')) {
                durMs = parsedDur;
                break;
              }
            }
            if (durMs > 0) break;
          }
        }

        final itemThumb = _extractLastThumb(r['thumbnail'] as Map<String, dynamic>?) ?? coverUrl;
        final indexStr = r['index']?['runs']?[0]?['text'] as String?;
        final trackNum = int.tryParse(indexStr ?? '') ?? (tracks.length + 1);

        tracks.add(Track(
          id: vid,
          title: trackTitle,
          artistName: trackArtist,
          albumName: title,
          durationMs: durMs,
          coverUrl: itemThumb,
          sourceProviderId: 'youtube',
          isLossless: false,
          trackNumber: trackNum,
        ));
      }
    }

    if (title.isEmpty && tracks.isEmpty) return null;

    final resolvedId = fallbackAlbum?.id ??
        (bData['responseContext']?['serviceTrackingParams']
            ?.expand((s) => (s['params'] as List<dynamic>? ?? const []))
            ?.firstWhere((p) => p['key'] == 'browse_id', orElse: () => null)?['value'] as String?) ??
        '';

    return AlbumPageData(
      album: Album(
        id: resolvedId,
        title: title.isNotEmpty ? title : (fallbackAlbum?.title ?? 'Album'),
        artistName: artistName.isNotEmpty ? artistName : 'Various Artists',
        artistId: artistId,
        coverUrl: coverUrl,
        releaseYear: releaseYear,
        trackCount: tracks.isNotEmpty ? tracks.length : fallbackAlbum?.trackCount,
        genre: genre,
        description: description,
        albumType: albumType ?? 'Album',
        isExplicit: isExplicit,
        sourceProviderId: 'youtube',
      ),
      tracks: tracks,
    );
  }

  Future<Artist?> getArtist(String id) async => null;

  Future<ArtistPageData?> getArtistPage(String artistIdOrName) async {
    try {
      String channelId = artistIdOrName.trim();
      String? resolvedAvatar;

      // 1. If not a UC channel ID, search for the artist channel
      if (!channelId.startsWith('UC')) {
        final searchData = await _postInnerTube('search', {
          'query': artistIdOrName,
          'params': 'EgWKAQIgAWoMEAMQBBAJEAoQBRAV', // Artists filter
        });
        void extractArtistFromSearch(Map<String, dynamic> sData) {
          final tabs = sData['contents']?['tabbedSearchResultsRenderer']?['tabs'] as List<dynamic>?;
          final secs = tabs?[0]?['tabRenderer']?['content']?['sectionListRenderer']?['contents'] as List<dynamic>?;
          for (final sec in secs ?? []) {
            final cardShelf = sec['musicCardShelfRenderer'] as Map<String, dynamic>?;
            if (cardShelf != null) {
              final titleRun = cardShelf['title']?['runs']?[0] as Map<String, dynamic>?;
              final nav = (titleRun?['navigationEndpoint']?['browseEndpoint'] ??
                  cardShelf['onTap']?['browseEndpoint']) as Map<String, dynamic>?;
              final bId = nav?['browseId'] as String?;
              if (bId != null && bId.startsWith('UC')) {
                channelId = bId;
                resolvedAvatar ??= _extractLastThumb(cardShelf['thumbnail'] as Map<String, dynamic>?);
                return;
              }
            }

            final items = (sec['musicShelfRenderer']?['contents'] ??
                sec['itemSectionRenderer']?['contents']) as List<dynamic>? ?? const [];
            for (final itm in items) {
              final r = itm['musicResponsiveListItemRenderer'] as Map<String, dynamic>?;
              if (r == null) continue;
              final nav = r['navigationEndpoint']?['browseEndpoint'] as Map<String, dynamic>?;
              final bId = nav?['browseId'] as String?;
              final pageType = nav?['browseEndpointContextSupportedConfigs']
                  ?['browseEndpointContextMusicConfig']?['pageType'] as String?;
              final title = r['flexColumns']?[0]?['musicResponsiveListItemFlexColumnRenderer']
                  ?['text']?['runs']?[0]?['text'] as String? ?? '';
              final isExactMatch = title.toLowerCase().trim() == artistIdOrName.toLowerCase().trim();
              if (bId != null && (pageType == 'MUSIC_PAGE_TYPE_ARTIST' || bId.startsWith('UC'))) {
                if (isExactMatch || !channelId.startsWith('UC')) {
                  channelId = bId;
                  resolvedAvatar = _extractLastThumb(r['thumbnail'] as Map<String, dynamic>?) ?? resolvedAvatar;
                  if (isExactMatch) return;
                }
              }
            }
          }
        }

        if (searchData != null) {
          extractArtistFromSearch(searchData);
        }
        if (!channelId.startsWith('UC')) {
          final fbData = await _postInnerTube('search', {'query': artistIdOrName});
          if (fbData != null) {
            extractArtistFromSearch(fbData);
          }
        }
      }

      if (!channelId.startsWith('UC')) {
        return null;
      }

      // 2. Browse the artist channel
      final bData = await _postInnerTube('browse', {'browseId': channelId});
      if (bData == null) return null;

      var page = parseArtistBrowseData(
        bData,
        fallbackArtistName: artistIdOrName,
        fallbackAvatar: resolvedAvatar,
        artistId: channelId,
      );

      // 3. Ensure albums/singles are populated even when artist page omits preview rows
      if (page.albums.isEmpty && page.albumsBrowseId != null) {
        final fullAlbums = await getArtistDiscography(
          page.albumsBrowseId!,
          page.albumsParams ?? '',
          artistName: page.name,
          artistId: channelId,
        );
        if (fullAlbums.isNotEmpty) {
          page = ArtistPageData(
            name: page.name,
            avatarUrl: page.avatarUrl,
            audienceSize: page.audienceSize,
            bio: page.bio,
            popularSongs: page.popularSongs,
            videos: page.videos,
            albums: fullAlbums,
            singlesAndEps: page.singlesAndEps,
            playlists: page.playlists,
            relatedArtists: page.relatedArtists,
            albumsBrowseId: page.albumsBrowseId,
            albumsParams: page.albumsParams,
            singlesBrowseId: page.singlesBrowseId,
            singlesParams: page.singlesParams,
          );
        }
      }
      if (page.albums.isEmpty) {
        final targetArtist = page.name.isNotEmpty ? page.name : artistIdOrName;
        final searchedAlbums = await _searchInnerTubeAlbums(targetArtist);
        final normTarget = targetArtist.toLowerCase().trim();
        final matchedAlbums = searchedAlbums
            .where((a) =>
                a.artistId == channelId ||
                a.artistName.toLowerCase().contains(normTarget) ||
                normTarget.contains(a.artistName.toLowerCase()))
            .toList();
        if (matchedAlbums.isNotEmpty) {
          page = ArtistPageData(
            name: page.name,
            avatarUrl: page.avatarUrl,
            audienceSize: page.audienceSize,
            bio: page.bio,
            popularSongs: page.popularSongs,
            videos: page.videos,
            albums: matchedAlbums,
            singlesAndEps: page.singlesAndEps,
            playlists: page.playlists,
            relatedArtists: page.relatedArtists,
            albumsBrowseId: page.albumsBrowseId,
            albumsParams: page.albumsParams,
            singlesBrowseId: page.singlesBrowseId,
            singlesParams: page.singlesParams,
          );
        }
      }
      return page;
    } catch (e) {
      debugPrint('[YouTubeMusicProvider] Error fetching artist page: $e');
      return null;
    }
  }

  static String? _extractTwoRowBrowseId(Map<String, dynamic> r) {
    final direct = r['navigationEndpoint']?['browseEndpoint']?['browseId'] as String?;
    if (direct != null && direct.isNotEmpty) return direct;
    final fromTitle = r['title']?['runs']?[0]?['navigationEndpoint']?['browseEndpoint']?['browseId'] as String?;
    if (fromTitle != null && fromTitle.isNotEmpty) return fromTitle;
    final fromTap = r['onTap']?['browseEndpoint']?['browseId'] as String?;
    if (fromTap != null && fromTap.isNotEmpty) return fromTap;
    return null;
  }

  static Album? _parseArtistAlbumEntry(
    Map<String, dynamic> item, {
    required String artistName,
    String? artistId,
    String fallbackIdPrefix = 'album',
    String? defaultAlbumType,
  }) {
    final r = item['musicTwoRowItemRenderer'] as Map<String, dynamic>?;
    if (r != null) {
      final title = r['title']?['runs']?[0]?['text'] as String? ?? '';
      if (title.isEmpty || PlaybackContext.isSeparator(title)) return null;

      final bId = _extractTwoRowBrowseId(r) ?? '';
      final tThumbs = r['thumbnailRenderer']?['musicThumbnailRenderer']?['thumbnail']?['thumbnails'] as List<dynamic>?;
      final cover = tThumbs != null && tThumbs.isNotEmpty
          ? ArtworkUtils.getHighResUrl(tThumbs.last['url'] as String?, targetSize: 1200)
          : null;

      final subRuns = r['subtitle']?['runs'] as List<dynamic>?;
      int? releaseYear;
      String? albumType = defaultAlbumType;
      for (final sub in subRuns ?? []) {
        final txt = (sub['text'] as String? ?? '').trim();
        if (RegExp(r'^\d{4}$').hasMatch(txt)) {
          releaseYear = int.tryParse(txt);
        } else if (txt.toLowerCase() == 'album' || txt.toLowerCase() == 'ep' || txt.toLowerCase() == 'single') {
          albumType = txt;
        }
      }

      return Album(
        id: bId.isNotEmpty ? bId : '${fallbackIdPrefix}_${title.hashCode}',
        title: title,
        artistName: artistName,
        artistId: artistId,
        coverUrl: cover,
        releaseYear: releaseYear,
        albumType: albumType,
        isExplicit: _hasExplicitBadge(r),
        sourceProviderId: 'youtube',
      );
    }

    final listItem = item['musicResponsiveListItemRenderer'] as Map<String, dynamic>?;
    if (listItem != null) {
      final cols = listItem['flexColumns'] as List<dynamic>? ?? const [];
      if (cols.isEmpty) return null;
      final title = cols[0]?['musicResponsiveListItemFlexColumnRenderer']?['text']?['runs']?[0]?['text'] as String? ?? '';
      if (title.isEmpty || PlaybackContext.isSeparator(title)) return null;

      final bId = listItem['navigationEndpoint']?['browseEndpoint']?['browseId'] as String? ??
          cols[0]?['musicResponsiveListItemFlexColumnRenderer']?['text']?['runs']?[0]?['navigationEndpoint']?['browseEndpoint']?['browseId'] as String? ??
          '';
      final cover = _extractLastThumb(listItem['thumbnail'] as Map<String, dynamic>?);
      int? releaseYear;
      String? albumType = defaultAlbumType;
      if (cols.length > 1) {
        final runs = cols[1]?['musicResponsiveListItemFlexColumnRenderer']?['text']?['runs'] as List<dynamic>? ?? const [];
        for (final sub in runs) {
          final txt = (sub['text'] as String? ?? '').trim();
          if (RegExp(r'^\d{4}$').hasMatch(txt)) {
            releaseYear ??= int.tryParse(txt);
          } else if (txt.toLowerCase() == 'album' || txt.toLowerCase() == 'ep' || txt.toLowerCase() == 'single') {
            albumType ??= txt;
          }
        }
      }
      return Album(
        id: bId.isNotEmpty ? bId : '${fallbackIdPrefix}_${title.hashCode}',
        title: title,
        artistName: artistName,
        artistId: artistId,
        coverUrl: cover,
        releaseYear: releaseYear,
        albumType: albumType,
        isExplicit: _hasExplicitBadge(listItem),
        sourceProviderId: 'youtube',
      );
    }

    return null;
  }

  /// Parses InnerTube artist browse JSON into structured [ArtistPageData].
  /// Deterministic and identical across Windows, Android, and unit test environments.
  static ArtistPageData parseArtistBrowseData(
    Map<String, dynamic> bData, {
    String? fallbackArtistName,
    String? fallbackAvatar,
    String? artistId,
  }) {
    final header = (bData['header']?['musicImmersiveHeaderRenderer'] ?? bData['header']?['musicVisualHeaderRenderer']) as Map<String, dynamic>?;

    final artistName = header?['title']?['runs']?[0]?['text'] as String? ?? fallbackArtistName ?? '';
    String? resolvedAvatar = fallbackAvatar;
    final thumbs = (header?['thumbnail']?['musicThumbnailRenderer']?['thumbnail']?['thumbnails'] ??
        header?['foregroundThumbnail']?['musicThumbnailRenderer']?['thumbnail']?['thumbnails']) as List<dynamic>?;
    if (thumbs != null && thumbs.isNotEmpty) {
      resolvedAvatar = thumbs.last['url'] as String?;
    }

    var bio = header?['description']?['runs']?[0]?['text'] as String?;
    final listenerRuns = header?['monthlyListenerCount']?['runs'] as List<dynamic>?;
    final subRuns = header?['subscriptionButton']?['subscribeButtonRenderer']?['subscriberCountText']?['runs'] as List<dynamic>?;
    var audienceSize = listenerRuns?.map((r) => r['text'] ?? '').join('') ??
        subRuns?.map((r) => r['text'] ?? '').join('');

      final popularSongs = <Track>[];
      final videos = <Track>[];
      final albums = <Album>[];
      final singlesAndEps = <Album>[];
      final playlists = <Playlist>[];
      final relatedArtists = <Artist>[];
      String? albumsBrowseId;
      String? albumsParams;
      String? singlesBrowseId;
      String? singlesParams;

      final tabs = (bData['contents']?['singleColumnBrowseResultsRenderer']?['tabs'] ??
          bData['contents']?['twoColumnBrowseResultsRenderer']?['tabs']) as List<dynamic>?;
      final secContents = (tabs?[0]?['tabRenderer']?['content']?['sectionListRenderer']?['contents'] ??
          bData['contents']?['twoColumnBrowseResultsRenderer']?['secondaryContents']?['sectionListRenderer']?['contents']) as List<dynamic>?;

      for (final sec in secContents ?? []) {
        // Bio & audience fallback from musicDescriptionShelfRenderer
        final descShelf = sec['musicDescriptionShelfRenderer'] as Map<String, dynamic>?;
        if (descShelf != null) {
          if (bio == null || bio.isEmpty) {
            final descRuns = descShelf['description']?['runs'] as List<dynamic>?;
            bio = descRuns?.map((x) => x['text'] ?? '').join('');
          }
          if (audienceSize == null || audienceSize.isEmpty) {
            final subheaderRuns = descShelf['subheader']?['runs'] as List<dynamic>?;
            audienceSize = subheaderRuns?.map((x) => x['text'] ?? '').join('');
          }
        }

        final shelf = (sec['musicShelfRenderer'] ?? sec['musicCarouselShelfRenderer']) as Map<String, dynamic>?;
        if (shelf == null) continue;

        final shelfTitle = (shelf['title']?['runs']?[0]?['text'] ?? shelf['header']?['musicCarouselShelfBasicHeaderRenderer']?['title']?['runs']?[0]?['text'] as String? ?? '').toLowerCase();

        final items = shelf['contents'] as List<dynamic>? ?? [];

        if (shelfTitle.contains('song') || shelfTitle.contains('top')) {
          for (final item in items) {
            final r = item['musicResponsiveListItemRenderer'] as Map<String, dynamic>?;
            if (r == null) continue;
            final cols = r['flexColumns'] as List<dynamic>? ?? [];
            if (cols.isEmpty) continue;
            final title = cols[0]['musicResponsiveListItemFlexColumnRenderer']?['text']?['runs']?[0]?['text'] as String? ?? '';
            if (title.isEmpty || PlaybackContext.isSeparator(title)) continue;

            final vid = r['playlistItemData']?['videoId'] as String? ??
                cols[0]['musicResponsiveListItemFlexColumnRenderer']?['text']?['runs']?[0]?['navigationEndpoint']?['watchEndpoint']?['videoId'] as String? ?? '';
            if (vid.isEmpty) continue;

            List<dynamic>? bylineRuns;
            if (cols.length > 1) {
              bylineRuns = cols[1]['musicResponsiveListItemFlexColumnRenderer']?['text']?['runs'] as List<dynamic>?;
            }
            final artistStr = bylineRuns?.map((x) => x['text'] ?? '').join('') ?? artistName;

            // Extract album name from flex columns if available
            String albumName = '';
            for (int ci = 1; ci < cols.length; ci++) {
              final colR = cols[ci]['musicResponsiveListItemFlexColumnRenderer'] as Map<String, dynamic>?;
              final colEndpoint = colR?['text']?['runs']?[0]?['navigationEndpoint']?['browseEndpoint'] as Map<String, dynamic>?;
              final colBId = colEndpoint?['browseId'] as String? ?? '';
              final colPageType = colEndpoint?['browseEndpointContextSupportedConfigs']?['browseEndpointContextMusicConfig']?['pageType'] as String? ?? '';
              if (colBId.startsWith('MPREb_') || colPageType == 'MUSIC_PAGE_TYPE_ALBUM') {
                albumName = colR?['text']?['runs']?[0]?['text'] as String? ?? '';
                break;
              }
            }

            final durText = r['fixedColumns']?[0]?['musicResponsiveListItemFixedColumnRenderer']?['text']?['runs']?[0]?['text'] as String?;
            final durMs = DurationParser.parse(durText);

            final tThumbs = r['thumbnail']?['musicThumbnailRenderer']?['thumbnail']?['thumbnails'] as List<dynamic>?;
            final cover = tThumbs != null && tThumbs.isNotEmpty ? tThumbs.last['url'] as String? : null;

            popularSongs.add(Track(
              id: vid,
              title: title,
              artistName: artistStr.isNotEmpty ? artistStr : artistName,
              albumName: albumName,
              durationMs: durMs,
              coverUrl: cover,
              sourceProviderId: 'youtube',
              isLossless: false,
              codec: 'OPUS',
              bitrateKbps: 160,
            ));
          }
        } else if (shelfTitle.contains('video')) {
          for (final item in items) {
            final twoRow = item['musicTwoRowItemRenderer'] as Map<String, dynamic>?;
            if (twoRow != null) {
              final title = twoRow['title']?['runs']?[0]?['text'] as String? ?? '';
              if (title.isEmpty || PlaybackContext.isSeparator(title)) continue;
              final watchEp = (twoRow['navigationEndpoint']?['watchEndpoint'] ??
                  twoRow['title']?['runs']?[0]?['navigationEndpoint']?['watchEndpoint']) as Map<String, dynamic>?;
              final vid = watchEp?['videoId'] as String? ?? '';
              if (vid.isEmpty) continue;
              final tThumbs = twoRow['thumbnailRenderer']?['musicThumbnailRenderer']?['thumbnail']?['thumbnails'] as List<dynamic>?;
              final cover = tThumbs != null && tThumbs.isNotEmpty
                  ? ArtworkUtils.getHighResUrl(tThumbs.last['url'] as String?, targetSize: 1200)
                  : null;
              final subRuns = twoRow['subtitle']?['runs'] as List<dynamic>?;
              final subArtist = subRuns?.firstOrNull?['text']?.toString().trim();
              videos.add(Track(
                id: vid,
                title: title,
                artistName: (subArtist != null && subArtist.isNotEmpty && !subArtist.toLowerCase().contains('view'))
                    ? subArtist
                    : artistName,
                albumName: '',
                durationMs: 0,
                coverUrl: cover,
                sourceProviderId: 'youtube',
                musicVideoType: 'MUSIC_VIDEO_TYPE_OMV',
                isVerifiedArtist: true,
              ));
              continue;
            }
            final r = item['musicResponsiveListItemRenderer'] as Map<String, dynamic>?;
            if (r == null) continue;
            final cols = r['flexColumns'] as List<dynamic>? ?? [];
            if (cols.isEmpty) continue;
            final title = cols[0]['musicResponsiveListItemFlexColumnRenderer']?['text']?['runs']?[0]?['text'] as String? ?? '';
            if (title.isEmpty || PlaybackContext.isSeparator(title)) continue;
            final vid = r['playlistItemData']?['videoId'] as String? ??
                cols[0]['musicResponsiveListItemFlexColumnRenderer']?['text']?['runs']?[0]?['navigationEndpoint']?['watchEndpoint']?['videoId'] as String? ??
                '';
            if (vid.isEmpty) continue;
            final durText = r['fixedColumns']?[0]?['musicResponsiveListItemFixedColumnRenderer']?['text']?['runs']?[0]?['text'] as String?;
            final durMs = DurationParser.parse(durText);
            final tThumbs = r['thumbnail']?['musicThumbnailRenderer']?['thumbnail']?['thumbnails'] as List<dynamic>?;
            final cover = tThumbs != null && tThumbs.isNotEmpty ? tThumbs.last['url'] as String? : null;
            videos.add(Track(
              id: vid,
              title: title,
              artistName: artistName,
              albumName: '',
              durationMs: durMs,
              coverUrl: cover,
              sourceProviderId: 'youtube',
              musicVideoType: 'MUSIC_VIDEO_TYPE_OMV',
              isVerifiedArtist: true,
            ));
          }
        } else if (shelfTitle.contains('album') || shelfTitle.contains('discography')) {
          final moreBtn = (shelf['header']?['musicCarouselShelfBasicHeaderRenderer']?['moreContentButton']?['buttonRenderer']?['navigationEndpoint']?['browseEndpoint'] ??
              shelf['bottomEndpoint']?['browseEndpoint']) as Map<String, dynamic>?;
          albumsBrowseId ??= moreBtn?['browseId'] as String?;
          albumsParams ??= moreBtn?['params'] as String?;

          for (final item in items) {
            final parsed = _parseArtistAlbumEntry(
              item as Map<String, dynamic>,
              artistName: artistName,
              artistId: artistId,
              fallbackIdPrefix: 'album',
              defaultAlbumType: 'Album',
            );
            if (parsed != null) albums.add(parsed);
          }
        } else if (shelfTitle.contains('single') || shelfTitle.contains('ep')) {
          final moreBtn = (shelf['header']?['musicCarouselShelfBasicHeaderRenderer']?['moreContentButton']?['buttonRenderer']?['navigationEndpoint']?['browseEndpoint'] ??
              shelf['bottomEndpoint']?['browseEndpoint']) as Map<String, dynamic>?;
          singlesBrowseId ??= moreBtn?['browseId'] as String?;
          singlesParams ??= moreBtn?['params'] as String?;

          for (final item in items) {
            final parsed = _parseArtistAlbumEntry(
              item as Map<String, dynamic>,
              artistName: artistName,
              artistId: artistId,
              fallbackIdPrefix: 'single',
              defaultAlbumType: 'Single',
            );
            if (parsed != null) singlesAndEps.add(parsed);
          }
        } else if (shelfTitle.contains('playlist') || shelfTitle.contains('featured on')) {
          for (final item in items) {
            final r = item['musicTwoRowItemRenderer'] as Map<String, dynamic>?;
            if (r == null) continue;
            final title = r['title']?['runs']?[0]?['text'] as String? ?? '';
            if (title.isEmpty || PlaybackContext.isSeparator(title)) continue;

            final bId = _extractTwoRowBrowseId(r) ?? '';
            final tThumbs = r['thumbnailRenderer']?['musicThumbnailRenderer']?['thumbnail']?['thumbnails'] as List<dynamic>?;
            final cover = tThumbs != null && tThumbs.isNotEmpty ? tThumbs.last['url'] as String? : null;

            playlists.add(Playlist(
              id: bId.isNotEmpty ? bId : 'pl_${title.hashCode}',
              title: title,
              description: artistName,
              coverUrl: cover,
              sourceProviderId: 'youtube',
            ));
          }
        } else if (shelfTitle.contains('fans') || shelfTitle.contains('like') || shelfTitle.contains('similar')) {
          for (final item in items) {
            final r = item['musicTwoRowItemRenderer'] as Map<String, dynamic>?;
            if (r == null) continue;
            final title = r['title']?['runs']?[0]?['text'] as String? ?? '';
            if (title.isEmpty || PlaybackContext.isSeparator(title)) continue;

            final bId = _extractTwoRowBrowseId(r) ?? '';
            final tThumbs = r['thumbnailRenderer']?['musicThumbnailRenderer']?['thumbnail']?['thumbnails'] as List<dynamic>?;
            final avatar = tThumbs != null && tThumbs.isNotEmpty ? tThumbs.last['url'] as String? : null;

            final subRuns = r['subtitle']?['runs'] as List<dynamic>?;
            final audience = subRuns?.map((x) => x['text'] ?? '').join('');

            relatedArtists.add(Artist(
              id: bId.isNotEmpty ? bId : title,
              name: title,
              avatarUrl: avatar,
              description: audience,
              sourceProviderId: 'youtube',
            ));
          }
        }
      }

      final highResAvatar = resolvedAvatar != null && resolvedAvatar.isNotEmpty
          ? ArtworkUtils.getHighResUrl(resolvedAvatar, targetSize: 1200)
          : null;

      return ArtistPageData(
        name: artistName,
        avatarUrl: highResAvatar,
        audienceSize: audienceSize,
        bio: bio,
        popularSongs: popularSongs,
        videos: videos,
        albums: albums,
        singlesAndEps: singlesAndEps,
        playlists: playlists,
        relatedArtists: relatedArtists,
        albumsBrowseId: albumsBrowseId,
        albumsParams: albumsParams,
        singlesBrowseId: singlesBrowseId,
        singlesParams: singlesParams,
      );
  }

  /// Fetches the full discography for an artist when browsing Albums or Singles & EPs.
  Future<List<Album>> getArtistDiscography(
    String browseId,
    String params, {
    String? artistName,
    String? artistId,
  }) async {
    try {
      final payload = <String, dynamic>{'browseId': browseId};
      if (params.isNotEmpty) payload['params'] = params;
      final data = await _postInnerTube('browse', payload);
      if (data == null) return [];

      final singleCol = data['contents']?['singleColumnBrowseResultsRenderer']?['tabs']?[0]?['tabRenderer']?['content']?['sectionListRenderer']?['contents'] as List<dynamic>?;
      final twoCol = data['contents']?['twoColumnBrowseResultsRenderer']?['secondaryContents']?['sectionListRenderer']?['contents'] as List<dynamic>?;
      final twoColTabs = data['contents']?['twoColumnBrowseResultsRenderer']?['tabs']?[0]?['tabRenderer']?['content']?['sectionListRenderer']?['contents'] as List<dynamic>?;
      final contents = singleCol ?? twoCol ?? twoColTabs;
      if (contents == null || contents.isEmpty) return [];

      final result = <Album>[];
      final seenIds = <String>{};

      void extractFromContainer(Map<String, dynamic> sec) {
        final grid = (sec['gridRenderer'] ?? sec['musicShelfRenderer'] ?? sec['musicCarouselShelfRenderer']) as Map<String, dynamic>?;
        if (grid != null) {
          final items = (grid['items'] ?? grid['contents']) as List<dynamic>? ?? [];
          for (final item in items) {
            final parsed = _parseArtistAlbumEntry(
              item as Map<String, dynamic>,
              artistName: artistName ?? '',
              artistId: artistId,
              fallbackIdPrefix: 'album',
            );
            if (parsed != null && seenIds.add(parsed.id)) {
              result.add(parsed);
            }
          }
        }
        final itemSec = sec['itemSectionRenderer']?['contents'] as List<dynamic>?;
        if (itemSec != null) {
          for (final sub in itemSec) {
            if (sub is Map<String, dynamic>) extractFromContainer(sub);
          }
        }
      }

      for (final sec in contents) {
        if (sec is Map<String, dynamic>) extractFromContainer(sec);
      }
      return result;
    } catch (e) {
      debugPrint('[YouTubeMusicProvider] Error fetching discography: $e');
      return [];
    }
  }

  Future<Playlist?> getPlaylist(String id) async => null;

  // --- Genre & Mood Caching (12-hour TTL) ---
  static List<GenreItem>? _cachedMoodsAndGenres;
  static DateTime? _moodsAndGenresCacheTime;
  static final Map<String, ({GenreCategoryDetails details, DateTime timestamp})> _categoryPageCache = {};

  /// Static catalogue fallback of genres and moods if offline or InnerTube unavailable.
  static final List<GenreItem> staticGenreCatalog = [
    // Languages and regions
    const GenreItem(title: 'Hindi', browseId: 'FEmusic_moods_and_genres_category', params: 'ggMPOg1uX2ZvbzNJMzJwRkFT', category: 'Languages and regions'),
    const GenreItem(title: 'Punjabi', browseId: 'FEmusic_moods_and_genres_category', params: 'ggMPOg1uXzVOUVlVbmRhRW1V', category: 'Languages and regions'),
    const GenreItem(title: 'Tamil', browseId: 'FEmusic_moods_and_genres_category', params: 'ggMPOg1uX293VTRxU0pTVzFr', category: 'Languages and regions'),
    const GenreItem(title: 'Telugu', browseId: 'FEmusic_moods_and_genres_category', params: 'ggMPOg1uXzZZRWR0eGZ6cTFF', category: 'Languages and regions'),
    const GenreItem(title: 'Bengali', browseId: 'FEmusic_moods_and_genres_category', params: 'ggMPOg1uX1ZEZzBvYUp0TGNI', category: 'Languages and regions'),
    const GenreItem(title: 'Marathi', browseId: 'FEmusic_moods_and_genres_category', params: 'ggMPOg1uX3ZvdEw5c0hVZWJ1', category: 'Languages and regions'),
    const GenreItem(title: 'Gujarati', browseId: 'FEmusic_moods_and_genres_category', params: 'ggMPOg1uX04wdnhnQk54cEdJ', category: 'Languages and regions'),
    const GenreItem(title: 'Bhojpuri', browseId: 'FEmusic_moods_and_genres_category', params: 'ggMPOg1uX05iYWtoenBuUkZX', category: 'Languages and regions'),
    const GenreItem(title: 'Devotional', browseId: 'FEmusic_moods_and_genres_category', params: 'ggMPOg1uX0lQVm1ablYxWml5', category: 'Languages and regions'),
    const GenreItem(title: 'Ghazal', browseId: 'FEmusic_moods_and_genres_category', params: 'ggMPOg1uXzFocFpzU1BvcE00', category: 'Languages and regions'),
    const GenreItem(title: 'Sufi', browseId: 'FEmusic_moods_and_genres_category', params: 'ggMPOg1uX2pQdUd1Y1E3V3pL', category: 'Languages and regions'),
    const GenreItem(title: 'Bollywood Retro', browseId: 'FEmusic_moods_and_genres_category', params: 'ggMPOg1uX3VwTml1eFl3aTNB', category: 'Languages and regions'),
    const GenreItem(title: 'Malayalam', browseId: 'FEmusic_moods_and_genres_category', params: 'ggMPOg1uX1NHTHk5Q0ZFTzhr', category: 'Languages and regions'),
    const GenreItem(title: 'Kannada', browseId: 'FEmusic_moods_and_genres_category', params: 'ggMPOg1uX3NKVXl5Y0RrbmZV', category: 'Languages and regions'),

    // Moods and activities
    const GenreItem(title: 'Chill', browseId: 'FEmusic_moods_and_genres_category', params: 'ggMPOg1uX1JOQWZFeDByc2Jm', category: 'Moods and activities'),
    const GenreItem(title: 'Focus', browseId: 'FEmusic_moods_and_genres_category', params: 'ggMPOg1uX2x3R2k0WlVnTXp3', category: 'Moods and activities'),
    const GenreItem(title: 'Energize', browseId: 'FEmusic_moods_and_genres_category', params: 'ggMPOg1uX2lRZUZiMnNrQnJW', category: 'Moods and activities'),
    const GenreItem(title: 'Workout', browseId: 'FEmusic_moods_and_genres_category', params: 'ggMPOg1uX0d4aXlsMW5hVlp1', category: 'Moods and activities'),
    const GenreItem(title: 'Commute', browseId: 'FEmusic_moods_and_genres_category', params: 'ggMPOg1uX044Z2o5WERLckpU', category: 'Moods and activities'),
    const GenreItem(title: 'Sleep', browseId: 'FEmusic_moods_and_genres_category', params: 'ggMPOg1uX0l1N3BHTmp3Q0FN', category: 'Moods and activities'),
    const GenreItem(title: 'Romance', browseId: 'FEmusic_moods_and_genres_category', params: 'ggMPOg1uX3U4cDRhSEZkSjBn', category: 'Moods and activities'),
    const GenreItem(title: 'Feel good', browseId: 'FEmusic_moods_and_genres_category', params: 'ggMPOg1uXzZQbDB5eThLRTQ3', category: 'Moods and activities'),
    const GenreItem(title: 'Party', browseId: 'FEmusic_moods_and_genres_category', params: 'ggMPOg1uX1A3WHR3d0h0cUZN', category: 'Moods and activities'),
    const GenreItem(title: 'Sad', browseId: 'FEmusic_moods_and_genres_category', params: 'ggMPOg1uX1pHTk1uV0hpZUVt', category: 'Moods and activities'),

    // All genres (Broad)
    const GenreItem(title: 'Pop', browseId: 'FEmusic_moods_and_genres_category', params: 'ggMPOg1uX1BvZFExYnlLSHpW', category: 'All genres'),
    const GenreItem(title: 'Hip-Hop', browseId: 'FEmusic_moods_and_genres_category', params: 'ggMPOg1uXzRCNnhjS3p5ZExP', category: 'All genres'),
    const GenreItem(title: 'Rock', browseId: 'FEmusic_moods_and_genres_category', params: 'ggMPOg1uXzJKTm5jUEZ5Uzlu', category: 'All genres'),
    const GenreItem(title: 'Electronic', browseId: 'FEmusic_moods_and_genres_category', params: 'ggMPOg1uX1d4c2t2c3dSZUFM', category: 'All genres'),
    const GenreItem(title: 'Lo-fi', browseId: 'FEmusic_moods_and_genres_category', params: 'ggMPOg1uX1JOQWZFeDByc2Jm', category: 'All genres'),
    const GenreItem(title: 'Jazz', browseId: 'FEmusic_moods_and_genres_category', params: 'ggMPOg1uXzV4blZ5R3p4Z01R', category: 'All genres'),
    const GenreItem(title: 'Classical', browseId: 'FEmusic_moods_and_genres_category', params: 'ggMPOg1uXzJ6VlZ5b3l4Vldz', category: 'All genres'),
    const GenreItem(title: 'R&B', browseId: 'FEmusic_moods_and_genres_category', params: 'ggMPOg1uX2h3Q0g1U21KZXFR', category: 'All genres'),
    const GenreItem(title: 'Indie', browseId: 'FEmusic_moods_and_genres_category', params: 'ggMPOg1uX3o4TExhUDF2a3hY', category: 'All genres'),
    const GenreItem(title: 'Metal', browseId: 'FEmusic_moods_and_genres_category', params: 'ggMPOg1uX3ZMTnhqVGh6aDFx', category: 'All genres'),
    const GenreItem(title: 'Country', browseId: 'FEmusic_moods_and_genres_category', params: 'ggMPOg1uX1h1UFRvTkN3cUpL', category: 'All genres'),
    const GenreItem(title: 'Acoustic', browseId: 'FEmusic_moods_and_genres_category', params: 'ggMPOg1uX1N5VlF6QnZ1eEVQ', category: 'All genres'),
    const GenreItem(title: 'Ambient', browseId: 'FEmusic_moods_and_genres_category', params: 'ggMPOg1uXzRUVVlyV1h5cEZZ', category: 'All genres'),
    const GenreItem(title: 'K-Pop', browseId: 'FEmusic_moods_and_genres_category', params: 'ggMPOg1uXzJ4V1p1UXJocDFN', category: 'All genres'),
    const GenreItem(title: 'Latin', browseId: 'FEmusic_moods_and_genres_category', params: 'ggMPOg1uXzJpQ0t0VnZzZldh', category: 'All genres'),
    const GenreItem(title: 'Reggae', browseId: 'FEmusic_moods_and_genres_category', params: 'ggMPOg1uX3BIVGg4a053c0pQ', category: 'All genres'),
    const GenreItem(title: 'Blues', browseId: 'FEmusic_moods_and_genres_category', params: 'ggMPOg1uXzRMTGR6Uk1rc1pI', category: 'All genres'),
    const GenreItem(title: 'Soul', browseId: 'FEmusic_moods_and_genres_category', params: 'ggMPOg1uXzFkTDFvWEF5b1FB', category: 'All genres'),
  ];

  Future<List<GenreItem>> getMoodsAndGenres() async {
    final now = DateTime.now();
    if (_cachedMoodsAndGenres != null &&
        _moodsAndGenresCacheTime != null &&
        now.difference(_moodsAndGenresCacheTime!).inHours < 12) {
      return _cachedMoodsAndGenres!;
    }

    if (!_isReady()) {
      return staticGenreCatalog;
    }

    try {
      final items = await ytmGetMoodsAndGenres();
      if (items.isNotEmpty) {
        final list = items.map((i) => GenreItem(
          title: i.title,
          browseId: i.browseId,
          params: i.params,
          category: i.category,
          thumbnailUrl: i.thumbnailUrl,
        )).toList();

        final existingTitles = list.map((e) => e.title.toLowerCase().trim()).toSet();
        for (final fallback in staticGenreCatalog) {
          if (!existingTitles.contains(fallback.title.toLowerCase().trim())) {
            list.add(fallback);
          }
        }

        _cachedMoodsAndGenres = list;
        _moodsAndGenresCacheTime = now;
        return list;
      }
    } catch (e) {
      debugPrint('Native ytmGetMoodsAndGenres error: $e');
    }

    return staticGenreCatalog;
  }

  Future<GenreCategoryDetails> getGenreCategoryPage(String params, {String? genreName}) async {
    final cacheKey = '$params|$genreName';
    final now = DateTime.now();
    final cached = _categoryPageCache[cacheKey];
    if (cached != null && now.difference(cached.timestamp).inHours < 12) {
      return cached.details;
    }

    if (_isReady() && params.isNotEmpty) {
      try {
        final page = await ytmGetGenreCategoryPage(params: params);
        final popularSongs = <Track>[];
        final albums = <Album>[];
        final playlists = <Playlist>[];
        final artists = <Artist>[];

        for (final shelf in page.shelves) {
          final titleLower = shelf.title.toLowerCase();
          final isSongShelf = titleLower.contains('song') || titleLower.contains('track');
          final isAlbumShelf = titleLower.contains('album') || titleLower.contains('single');
          final isPlaylistShelf = titleLower.contains('playlist') || titleLower.contains('mix');
          final isArtistShelf = titleLower.contains('artist');

          for (final item in shelf.items) {
            final t = Track(
              id: item.id,
              title: item.title,
              artistName: item.artist.isNotEmpty ? item.artist : (genreName ?? 'Various Artists'),
              albumName: item.album.isNotEmpty ? item.album : shelf.title,
              durationMs: item.durationMs.toInt(),
              coverUrl: item.thumbnailUrl.isNotEmpty ? item.thumbnailUrl : null,
              sourceProviderId: id,
              isLossless: false,
              codec: 'OPUS',
              bitrateKbps: 160,
            );

            if (isSongShelf) {
              popularSongs.add(t);
            } else if (isAlbumShelf) {
              albums.add(Album(
                id: item.id,
                title: item.title,
                artistName: item.artist.isNotEmpty ? item.artist : (genreName ?? 'Artist'),
                coverUrl: item.thumbnailUrl.isNotEmpty ? item.thumbnailUrl : null,
                sourceProviderId: id,
              ));
            } else if (isPlaylistShelf) {
              playlists.add(Playlist(
                id: item.id,
                title: item.title,
                description: item.artist,
                coverUrl: item.thumbnailUrl.isNotEmpty ? item.thumbnailUrl : null,
                sourceProviderId: id,
              ));
            } else if (isArtistShelf) {
              artists.add(Artist(
                id: item.id,
                name: item.title,
                avatarUrl: item.thumbnailUrl.isNotEmpty ? item.thumbnailUrl : null,
                sourceProviderId: id,
              ));
            } else {
              if (item.durationMs > BigInt.zero) {
                popularSongs.add(t);
              } else {
                playlists.add(Playlist(
                  id: item.id,
                  title: item.title,
                  description: item.artist,
                  coverUrl: item.thumbnailUrl.isNotEmpty ? item.thumbnailUrl : null,
                  sourceProviderId: id,
                ));
              }
            }
          }
        }

        if (popularSongs.length < 5 && genreName != null && genreName.isNotEmpty) {
          final searchRes = await search('$genreName songs');
          for (final t in searchRes.tracks) {
            if (!popularSongs.any((s) => s.id == t.id)) {
              popularSongs.add(t);
            }
          }
        }

        final details = GenreCategoryDetails(
          headerTitle: page.headerTitle.isNotEmpty ? page.headerTitle : (genreName ?? 'Genre'),
          heroThumbnail: page.heroThumbnail ?? (popularSongs.isNotEmpty ? popularSongs.first.coverUrl : null),
          popularSongs: popularSongs,
          albums: albums,
          playlists: playlists,
          artists: artists,
          relatedChips: page.relatedChips,
        );

        _categoryPageCache[cacheKey] = (details: details, timestamp: now);
        return details;
      } catch (e) {
        debugPrint('Native ytmGetGenreCategoryPage error: $e');
      }
    }

    // Fallback: search for genre content
    final targetName = genreName ?? 'Music';
    final searchSongs = await search('$targetName songs');
    final searchPlaylists = await search('$targetName playlists');

    final details = GenreCategoryDetails(
      headerTitle: targetName,
      heroThumbnail: searchSongs.tracks.isNotEmpty ? searchSongs.tracks.first.coverUrl : null,
      popularSongs: searchSongs.tracks.take(25).toList(),
      albums: searchSongs.albums.take(15).toList(),
      playlists: searchPlaylists.playlists.take(15).toList(),
      artists: searchSongs.artists.take(10).toList(),
      relatedChips: const [],
    );

    _categoryPageCache[cacheKey] = (details: details, timestamp: now);
    return details;
  }

  /// Fetches the most popular/representative playable track for an artist (used by Replay 26).
  Future<Track?> fetchArtistTopTrack(String artistName) async {
    final clean = artistName.trim();
    if (clean.isEmpty) return null;
    try {
      final res = await search('$clean popular songs');
      if (res.tracks.isNotEmpty) {
        final targetLower = clean.toLowerCase();
        final directMatch = res.tracks.where(
          (t) => t.artistName.toLowerCase().contains(targetLower),
        );
        return directMatch.isNotEmpty ? directMatch.first : res.tracks.first;
      }
    } catch (e) {
      debugPrint('[YouTubeMusicProvider] fetchArtistTopTrack error: $e');
    }
    return null;
  }

  /// Fetches a high-resolution YouTube Music playlist cover image for a recommended mix title/mood.
  static final Map<String, String> _playlistCoverCache = {};
  Future<String?> fetchRecommendedPlaylistCover(String queryTitle) async {
    final key = queryTitle.trim().toLowerCase();
    if (key.isEmpty) return null;
    if (_playlistCoverCache.containsKey(key)) {
      return _playlistCoverCache[key];
    }
    try {
      final payload = {
        'query': queryTitle,
        // InnerTube Playlists filter param
        'params': 'EgWKAQIoADoAQgQIARAA',
      };
      final json = await _postInnerTube(
        'search',
        payload,
        authenticated: YouTubeAuthService().isAuthenticated,
      );
      if (json != null) {
        final tabs = json['contents']?['tabbedSearchResultsRenderer']?['tabs'] as List?;
        final tabContent = tabs?.firstOrNull?['tabRenderer']?['content'];
        final sections = tabContent?['sectionListRenderer']?['contents'] as List?;
        if (sections != null) {
          for (final sec in sections) {
            final shelf = sec?['musicShelfRenderer']?['contents'] as List?;
            if (shelf == null) continue;
            for (final item in shelf) {
              final r = item?['musicResponsiveListItemRenderer'] as Map<String, dynamic>?;
              if (r == null) continue;
              final url = _extractLastThumb(r['thumbnail'] as Map<String, dynamic>?);
              if (url != null && url.isNotEmpty) {
                _playlistCoverCache[key] = url;
                return url;
              }
            }
          }
        }
      }
      // Secondary fallback: browse public song/playlist search thumbnails via search()
      final fallback = await search(queryTitle);
      for (final p in fallback.playlists) {
        if ((p.coverUrl ?? '').isNotEmpty) {
          _playlistCoverCache[key] = p.coverUrl!;
          return p.coverUrl;
        }
      }
      for (final t in fallback.tracks) {
        if ((t.coverUrl ?? '').isNotEmpty) {
          _playlistCoverCache[key] = t.coverUrl!;
          return t.coverUrl;
        }
      }
    } catch (e) {
      debugPrint('[YouTubeMusicProvider] fetchRecommendedPlaylistCover error: $e');
    }
    return null;
  }

  /// Fetches Google/YouTube Music Replay stats when signed in with Google, querying
  /// InnerTube `FEmusic_listening_review` (official Recap browseId) in parallel with
  /// `FEmusic_history` into the canonical Replay map structure. Returns `null` if empty.
  Future<Map<String, dynamic>?> fetchAuthenticatedReplayStats({int? year}) async {
    if (!YouTubeAuthService().isAuthenticated && !isAuthenticated) return null;
    if (YouTubeAuthService().activeCookies == null ||
        YouTubeAuthService().activeCookies!.isEmpty) {
      return null;
    }

    try {
      final responses = await Future.wait<Map<String, dynamic>?>([
        _postInnerTube(
          'browse',
          {'browseId': 'FEmusic_listening_review'},
          timeout: const Duration(seconds: 8),
          authenticated: true,
        ).catchError((_) => null),
        _postInnerTube(
          'browse',
          {'browseId': 'FEmusic_history'},
          timeout: const Duration(seconds: 8),
          authenticated: true,
        ).catchError((_) => null),
      ]);

      final reviewJson = responses[0];
      final historyJson = responses[1];

      final reviewItems = reviewJson != null
          ? parseListeningReviewResponse(reviewJson)
          : const <Map<String, dynamic>>[];
      final historyItems = historyJson != null
          ? parseHistoryBrowseResponse(historyJson)
          : const <Map<String, dynamic>>[];

      final combined = <Map<String, dynamic>>[
        ...reviewItems,
        ...historyItems,
      ];
      if (combined.isEmpty) return null;

      return buildReplayStatsFromYtHistory(
        combined,
        year: year ?? DateTime.now().year,
      );
    } catch (e) {
      debugPrint('[YouTubeMusicProvider] fetchAuthenticatedReplayStats error: $e');
      return null;
    }
  }

  /// Parses InnerTube `FEmusic_listening_review` (Recap / Rewind) shelves & carousels
  /// cleanly into canonical history-style track entries (testable helper).
  static List<Map<String, dynamic>> parseListeningReviewResponse(
    Map<String, dynamic> root,
  ) {
    final results = <Map<String, dynamic>>[];

    String readRunsText(dynamic obj) {
      final runs = obj?['runs'] as List?;
      if (runs == null) return '';
      return runs.map((r) => (r?['text'] ?? '').toString()).join('').trim();
    }

    void walk(dynamic node, String currentSection) {
      if (node is List) {
        for (final el in node) {
          walk(el, currentSection);
        }
        return;
      }
      if (node is! Map) return;

      final shelf = node['musicShelfRenderer'] as Map<String, dynamic>?;
      if (shelf != null) {
        final title = readRunsText(shelf['title']);
        walk(shelf['contents'], title.isNotEmpty ? title : currentSection);
        return;
      }

      final carousel = node['musicCarouselShelfRenderer'] as Map<String, dynamic>?;
      if (carousel != null) {
        final headerTitle = readRunsText(
          carousel['header']?['musicCarouselShelfBasicHeaderRenderer']?['title'],
        );
        walk(
          carousel['contents'],
          headerTitle.isNotEmpty ? headerTitle : currentSection,
        );
        return;
      }

      final item = node['musicResponsiveListItemRenderer'] as Map<String, dynamic>?;
      if (item != null) {
        final cover = _extractLastThumb(item['thumbnail'] as Map<String, dynamic>?) ?? '';
        String videoId =
            (item['playlistItemData']?['videoId'] ?? '').toString().trim();
        final flexColumns = item['flexColumns'] as List?;
        String title = '';
        String artist = '';
        if (flexColumns != null && flexColumns.isNotEmpty) {
          final col0 = flexColumns[0]?['musicResponsiveListItemFlexColumnRenderer']?['text'];
          title = readRunsText(col0);
          final runs0 = col0?['runs'] as List?;
          if (videoId.isEmpty && runs0 != null && runs0.isNotEmpty) {
            videoId = (runs0.first?['navigationEndpoint']?['watchEndpoint']?['videoId'] ?? '')
                .toString()
                .trim();
          }
          if (flexColumns.length > 1) {
            final col1 = flexColumns[1]?['musicResponsiveListItemFlexColumnRenderer']?['text'];
            final runs1 = col1?['runs'] as List?;
            if (runs1 != null) {
              for (final r in runs1) {
                final t = (r?['text'] ?? '').toString().trim();
                if (t.isNotEmpty && t != '•' && t != '&' && t != ',') {
                  artist = t;
                  break;
                }
              }
            }
          }
        }
        if (title.isNotEmpty) {
          results.add({
            'trackId': videoId,
            'title': title,
            'artist': artist.isNotEmpty ? artist : 'Unknown Artist',
            'albumName': '',
            'coverUrl': cover,
            'durationMs': 210000,
            'section': currentSection.isNotEmpty ? currentSection : 'Recap',
          });
        }
        return;
      }

      final twoRow = node['musicTwoRowItemRenderer'] as Map<String, dynamic>?;
      if (twoRow != null) {
        final title = readRunsText(twoRow['title']);
        final subtitle = readRunsText(twoRow['subtitle']);
        final videoId = (twoRow['navigationEndpoint']?['watchEndpoint']?['videoId'] ?? '')
            .toString()
            .trim();
        final cover =
            _extractLastThumb(twoRow['thumbnailRenderer']?['musicThumbnailRenderer']?['thumbnail'] as Map<String, dynamic>?) ??
                '';
        if (title.isNotEmpty && videoId.isNotEmpty) {
          final artistPart = subtitle.split('•').first.trim();
          results.add({
            'trackId': videoId,
            'title': title,
            'artist': artistPart.isNotEmpty ? artistPart : 'Unknown Artist',
            'albumName': '',
            'coverUrl': cover,
            'durationMs': 210000,
            'section': currentSection.isNotEmpty ? currentSection : 'Recap',
          });
        }
        return;
      }

      for (final val in node.values) {
        if (val is Map || val is List) {
          walk(val, currentSection);
        }
      }
    }

    walk(root, 'Recap');
    return results;
  }

  /// Parses InnerTube `FEmusic_history` JSON sections and items cleanly (testable helper).
  static List<Map<String, dynamic>> parseHistoryBrowseResponse(
    Map<String, dynamic> root,
  ) {
    final results = <Map<String, dynamic>>[];

    List<dynamic>? findSections(Map<String, dynamic> json) {
      final singleCol = json['contents']?['singleColumnBrowseResultsRenderer'];
      final tabs = singleCol?['tabs'] as List?;
      final sectionList = tabs?.firstOrNull?['tabRenderer']?['content']?['sectionListRenderer'];
      return sectionList?['contents'] as List?;
    }

    String readRunsText(dynamic obj) {
      final runs = obj?['runs'] as List?;
      if (runs == null) return '';
      return runs.map((r) => (r?['text'] ?? '').toString()).join('').trim();
    }

    final sections = findSections(root);
    if (sections == null) return results;

    for (final sec in sections) {
      final shelf = sec?['musicShelfRenderer'] as Map<String, dynamic>?;
      if (shelf == null) continue;
      final sectionTitle = readRunsText(shelf['title']);
      final contents = shelf['contents'] as List?;
      if (contents == null) continue;

      for (final raw in contents) {
        final item = raw?['musicResponsiveListItemRenderer'] as Map<String, dynamic>?;
        if (item == null) continue;

        final cover = _extractLastThumb(item['thumbnail'] as Map<String, dynamic>?) ?? '';
        String videoId =
            (item['playlistItemData']?['videoId'] ?? '').toString().trim();
        final overlayVid = item['overlay']
                ?['musicItemThumbnailOverlayRenderer']
                ?['content']
                ?['musicPlayButtonRenderer']
                ?['playNavigationEndpoint']
                ?['watchEndpoint']
                ?['videoId']
            ?.toString()
            .trim();
        if (videoId.isEmpty && overlayVid != null && overlayVid.isNotEmpty) {
          videoId = overlayVid;
        }

        final flexColumns = item['flexColumns'] as List?;
        String title = '';
        String artist = '';
        String album = '';
        int durationMs = 0;

        if (flexColumns != null && flexColumns.isNotEmpty) {
          final col0 = flexColumns[0]?['musicResponsiveListItemFlexColumnRenderer']?['text'];
          title = readRunsText(col0);
          final runs0 = col0?['runs'] as List?;
          if (videoId.isEmpty && runs0 != null && runs0.isNotEmpty) {
            videoId = (runs0.first?['navigationEndpoint']?['watchEndpoint']?['videoId'] ?? '')
                .toString()
                .trim();
          }
        }

        if (flexColumns != null && flexColumns.length > 1) {
          final col1 = flexColumns[1]?['musicResponsiveListItemFlexColumnRenderer']?['text'];
          final runs1 = col1?['runs'] as List?;
          if (runs1 != null) {
            final parts = <String>[];
            for (final r in runs1) {
              final t = (r?['text'] ?? '').toString().trim();
              if (t.isEmpty || t == '•' || t == '&' || t == ',') continue;
              final pageType = r?['navigationEndpoint']
                      ?['browseEndpoint']
                      ?['browseEndpointContextSupportedConfigs']
                      ?['browseEndpointContextMusicConfig']
                      ?['pageType']
                  ?.toString();
              if (pageType == 'MUSIC_PAGE_TYPE_ALBUM') {
                album = t;
              } else {
                parts.add(t);
              }
            }
            if (parts.isNotEmpty) {
              artist = parts.first;
            }
            if (album.isEmpty && flexColumns.length > 2) {
              final col2 = flexColumns[2]?['musicResponsiveListItemFlexColumnRenderer']?['text'];
              album = readRunsText(col2);
            }
          }
        }

        final fixedCols = item['fixedColumns'] as List?;
        if (fixedCols != null && fixedCols.isNotEmpty) {
          final durText = readRunsText(
            fixedCols.first?['musicResponsiveListItemFixedColumnRenderer']?['text'],
          );
          if (durText.contains(':')) {
            durationMs = DurationParser.parse(durText);
          }
        }

        if (title.isEmpty) continue;
        results.add({
          'trackId': videoId,
          'title': title,
          'artist': artist.isNotEmpty ? artist : 'Unknown Artist',
          'albumName': album,
          'coverUrl': cover,
          'durationMs': durationMs > 0 ? durationMs : 210000,
          'section': sectionTitle,
        });
      }
    }
    return results;
  }

  /// Aggregates parsed YT Music history items into canonical Replay 26 structure.
  static Map<String, dynamic> buildReplayStatsFromYtHistory(
    List<Map<String, dynamic>> items, {
    required int year,
  }) {
    final now = DateTime.now();
    final songStats = <String, Map<String, dynamic>>{};
    final artistStats = <String, Map<String, dynamic>>{};
    final albumStats = <String, Map<String, dynamic>>{};
    final dailyMinutes = <String, int>{};
    final monthlySongStats = <int, Map<String, Map<String, dynamic>>>{};
    final hourlyPlays = List<int>.filled(24, 0);
    final collageCovers = <String>[];
    final seenCovers = <String>{};
    int totalDwellSec = 0;

    DateTime resolveSectionDate(String section, int idx) {
      final low = section.toLowerCase();
      if (low.contains('today')) return now;
      if (low.contains('yesterday')) return now.subtract(const Duration(days: 1));
      if (low.contains('week')) return now.subtract(Duration(days: 3 + (idx % 4)));
      const monthMap = {
        'january': 1, 'jan': 1, 'february': 2, 'feb': 2, 'march': 3, 'mar': 3,
        'april': 4, 'apr': 4, 'may': 5, 'june': 6, 'jun': 6, 'july': 7, 'jul': 7,
        'august': 8, 'aug': 8, 'september': 9, 'sept': 9, 'sep': 9,
        'october': 10, 'oct': 10, 'november': 11, 'nov': 11, 'december': 12, 'dec': 12,
      };
      for (final e in monthMap.entries) {
        if (low.contains(e.key)) {
          return DateTime(year, e.value, 1 + (idx % 24));
        }
      }
      return now.subtract(Duration(days: (idx ~/ 4).clamp(0, 60)));
    }

    for (int i = 0; i < items.length; i++) {
      final item = items[i];
      final title = (item['title'] ?? '').toString().trim();
      final artist = (item['artist'] ?? '').toString().trim();
      final album = (item['albumName'] ?? '').toString().trim();
      final cover = (item['coverUrl'] ?? '').toString().trim();
      final trackId = (item['trackId'] ?? '').toString().trim();
      final durMs = (item['durationMs'] as int?) ?? 210000;
      final dwellSec = (durMs / 1000).round().clamp(90, 480);
      totalDwellSec += dwellSec;

      final dt = resolveSectionDate((item['section'] ?? '').toString(), i);
      final dayKey =
          '${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
      dailyMinutes[dayKey] = (dailyMinutes[dayKey] ?? 0) + (dwellSec / 60).ceil();
      final pseudoHour = (dt.hour + (i * 3)) % 24;
      hourlyPlays[pseudoHour] += 1;

      if (cover.isNotEmpty && seenCovers.add(cover) && collageCovers.length < 16) {
        collageCovers.add(cover);
      }

      final songKey = '${title.toLowerCase()}|${artist.toLowerCase()}';
      final prevS = songStats[songKey];
      songStats[songKey] = {
        'trackId': trackId.isNotEmpty ? trackId : (prevS?['trackId'] ?? ''),
        'title': title,
        'artist': artist,
        'albumName': album.isNotEmpty ? album : (prevS?['albumName'] ?? ''),
        'coverUrl': cover.isNotEmpty ? cover : (prevS?['coverUrl'] ?? ''),
        'durationMs': durMs,
        'count': ((prevS?['count'] as int?) ?? 0) + 1,
        'dwellSec': ((prevS?['dwellSec'] as int?) ?? 0) + dwellSec,
      };

      final mMap = monthlySongStats.putIfAbsent(dt.month, () => {});
      final prevM = mMap[songKey];
      mMap[songKey] = {
        'trackId': trackId,
        'title': title,
        'artist': artist,
        'albumName': album,
        'coverUrl': cover,
        'durationMs': durMs,
        'count': ((prevM?['count'] as int?) ?? 0) + 1,
        'dwellSec': ((prevM?['dwellSec'] as int?) ?? 0) + dwellSec,
      };

      if (artist.isNotEmpty) {
        final primaryA = artist.split(RegExp(r',|&|\bfeat\.?\b', caseSensitive: false)).first.trim();
        final canon = primaryA.isNotEmpty ? primaryA : artist;
        final prevA = artistStats[canon];
        artistStats[canon] = {
          'name': canon,
          'count': ((prevA?['count'] as int?) ?? 0) + 1,
          'dwellSec': ((prevA?['dwellSec'] as int?) ?? 0) + dwellSec,
          'coverUrl': ((prevA?['coverUrl'] as String?)?.isNotEmpty == true)
              ? prevA!['coverUrl']
              : cover,
          'topTrackId': trackId,
          'topTrackTitle': title,
        };
      }

      if (album.isNotEmpty) {
        final prevAlb = albumStats[album];
        albumStats[album] = {
          'name': album,
          'artist': ((prevAlb?['artist'] as String?)?.isNotEmpty == true)
              ? prevAlb!['artist']
              : artist,
          'coverUrl': ((prevAlb?['coverUrl'] as String?)?.isNotEmpty == true)
              ? prevAlb!['coverUrl']
              : cover,
          'count': ((prevAlb?['count'] as int?) ?? 0) + 1,
          'dwellSec': ((prevAlb?['dwellSec'] as int?) ?? 0) + dwellSec,
          'topTrackId': trackId,
          'topTrackTitle': title,
        };
      }
    }

    int cmpDesc(Map<String, dynamic> a, Map<String, dynamic> b) {
      final cmp = (b['count'] as int).compareTo(a['count'] as int);
      return cmp != 0 ? cmp : (b['dwellSec'] as int).compareTo(a['dwellSec'] as int);
    }

    final sortedSongs = songStats.values.toList()..sort(cmpDesc);
    final sortedArtists = artistStats.values.toList()..sort(cmpDesc);
    final sortedAlbums = albumStats.values.toList()..sort(cmpDesc);

    String peakDayKey = '${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    int peakDayMinutes = 0;
    dailyMinutes.forEach((k, v) {
      if (v >= peakDayMinutes) {
        peakDayMinutes = v;
        peakDayKey = k;
      }
    });
    final pParts = peakDayKey.split('-');
    final peakMonth = int.tryParse(pParts.first) ?? now.month;
    final peakDay = int.tryParse(pParts.last) ?? now.day;

    const monthShorts = ['JAN', 'FEB', 'MAR', 'APR', 'MAY', 'JUN', 'JUL', 'AUG', 'SEPT', 'OCT', 'NOV', 'DEC'];
    const monthNames = [
      'January', 'February', 'March', 'April', 'May', 'June',
      'July', 'August', 'September', 'October', 'November', 'December',
    ];

    final monthlyTopSongs = <Map<String, dynamic>>[];
    for (int m = 1; m <= 12; m++) {
      final mm = monthlySongStats[m];
      if (mm == null || mm.isEmpty) continue;
      final list = mm.values.toList()..sort(cmpDesc);
      final best = Map<String, dynamic>.from(list.first);
      best['month'] = m;
      best['monthShort'] = monthShorts[m - 1];
      monthlyTopSongs.add(best);
    }

    final inferredGenres = ['Pop', 'Soundtrack', 'Indie', 'Electronic', 'R&B'];
    final musicAge = MusicAgeCalculator.compute(
      topSongs: sortedSongs.take(15).toList(),
      topGenres: inferredGenres
          .map((g) => <String, dynamic>{'name': g, 'count': 2})
          .toList(),
      topAlbums: sortedAlbums.take(8).toList(),
      referenceYear: year,
    );

    return {
      'year': year,
      'dataSource': 'YouTube Music',
      'totalPlays': items.length,
      'totalDwellSec': totalDwellSec,
      'totalMinutes': totalDwellSec ~/ 60,
      'totalHours': totalDwellSec ~/ 3600,
      'memberSince': 'Cloud Sync',
      'musicAge': musicAge.toMap(),
      'topSongs': sortedSongs.take(5).toList(),
      'topArtists': sortedArtists.take(5).toList(),
      'topAlbums': sortedAlbums.take(5).toList(),
      'biggestDay': {
        'month': peakMonth,
        'day': peakDay,
        'minutes': peakDayMinutes,
        'label': '$peakDay ${monthNames[(peakMonth - 1).clamp(0, 11)]}',
      },
      'dailyMinutes': dailyMinutes,
      'hourlyPlays': hourlyPlays,
      'peakHour': 21,
      'persona': {
        'title': 'YT Music Listener',
        'subtitle': 'Curated directly from your Google YouTube Music history.',
      },
      'topGenres': ['Hindi', 'Bollywood', 'Pop', 'Soundtrack', 'Indie'],
      'explored': {
        'songs': songStats.length,
        'artists': artistStats.length,
        'albums': albumStats.length,
      },
      'monthlyTopSongs': monthlyTopSongs,
      'collageCovers': collageCovers,
    };
  }

  /// Fetches detailed Release & Credit metadata for a track:
  /// Album, Release Date, Performed by, Produced by, Written by, and Label / Copyright.
  static final Map<String, TrackCredits> _creditsCache = {};

  Future<TrackCredits> fetchTrackCredits(Track track) async {
    final cacheKey = '${track.id}|${track.title.toLowerCase()}';
    if (_creditsCache.containsKey(cacheKey)) {
      return _creditsCache[cacheKey]!;
    }

    String album = track.albumName.trim();
    if (album.toLowerCase() == 'streaming') album = '';
    String releaseDate = '';
    String performedBy = track.artistName.trim();
    String producedBy = '';
    String writtenBy = '';
    String label = '';

    final cachedWriters = LyricsPlusClient.getCachedSongWriters(track);
    if (cachedWriters.isNotEmpty) {
      writtenBy = cachedWriters.join(', ');
    }

    final vid = track.id.trim();
    if (vid.isNotEmpty && !vid.startsWith('local_') && !vid.contains('\\') && !vid.contains('/')) {
      try {
        final responses = await Future.wait([
          _postInnerTube(
            'player',
            {'videoId': vid},
            timeout: const Duration(seconds: 5),
            authenticated: YouTubeAuthService().isAuthenticated,
          ),
          _postInnerTube(
            'next',
            {'videoId': vid, 'enablePersistentPlaylistPanel': true},
            timeout: const Duration(seconds: 5),
            authenticated: YouTubeAuthService().isAuthenticated,
          ),
        ]);

        final playerJson = responses[0];
        final nextJson = responses[1];

        if (playerJson != null) {
          final parsed = parseCreditsFromPlayerResponse(playerJson);
          if (album.isEmpty && parsed.album.isNotEmpty) album = parsed.album;
          if (parsed.releaseDate.isNotEmpty) releaseDate = parsed.releaseDate;
          if (parsed.performedBy.isNotEmpty) performedBy = parsed.performedBy;
          if (parsed.producedBy.isNotEmpty) producedBy = parsed.producedBy;
          if (parsed.writtenBy.isNotEmpty && writtenBy.isEmpty) writtenBy = parsed.writtenBy;
          if (parsed.label.isNotEmpty) label = parsed.label;
        }

        if (nextJson != null) {
          final parsedNext = parseCreditsFromNextResponse(nextJson);
          if (album.isEmpty && parsedNext.album.isNotEmpty) album = parsedNext.album;
          if (releaseDate.isEmpty && parsedNext.releaseDate.isNotEmpty) {
            releaseDate = parsedNext.releaseDate;
          }
          if (parsedNext.performedBy.isNotEmpty) {
            performedBy = parsedNext.performedBy;
          }
          if (producedBy.isEmpty && parsedNext.producedBy.isNotEmpty) {
            producedBy = parsedNext.producedBy;
          }
          if (writtenBy.isEmpty && parsedNext.writtenBy.isNotEmpty) {
            writtenBy = parsedNext.writtenBy;
          }
          if (label.isEmpty && parsedNext.label.isNotEmpty) {
            label = parsedNext.label;
          }
        }
      } catch (e) {
        debugPrint('[YouTubeMusicProvider] fetchTrackCredits error: $e');
      }
    }

    final credits = TrackCredits(
      album: album,
      releaseDate: releaseDate,
      performedBy: performedBy,
      producedBy: producedBy,
      writtenBy: writtenBy,
      label: label,
    );
    _creditsCache[cacheKey] = credits;
    return credits;
  }

  /// Parses structured credits and release date from InnerTube `player` response.
  static TrackCredits parseCreditsFromPlayerResponse(Map<String, dynamic> playerJson) {
    String album = '';
    String releaseDate = '';
    final performers = <String>[];
    final producers = <String>[];
    final writers = <String>[];
    String label = '';

    final micro = playerJson['microformat']?['microformatDataRenderer'] as Map<String, dynamic>?;
    final rawPub = (micro?['publishDate'] ?? micro?['uploadDate'] ?? '').toString().trim();
    if (rawPub.isNotEmpty) {
      releaseDate = rawPub.split('T').first;
    }

    final desc = (playerJson['videoDetails']?['shortDescription'] ?? '').toString();
    if (desc.isNotEmpty) {
      final lines = desc.split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty).toList();
      for (int i = 0; i < lines.length; i++) {
        final line = lines[i];
        final low = line.toLowerCase();
        if (low.startsWith('provided to youtube by ')) {
          label = line.substring('provided to youtube by '.length).trim();
        } else if (low.startsWith('released on:')) {
          releaseDate = line.substring('released on:'.length).trim();
        } else if (line.startsWith('℗') || line.startsWith('©')) {
          if (label.isEmpty) label = line;
        } else if (low.startsWith('producer:')) {
          producers.add(line.substring('producer:'.length).trim());
        } else if (low.startsWith('music  producer:') || low.startsWith('music producer:')) {
          producers.add(line.split(':').sublist(1).join(':').trim());
        } else if (low.startsWith('associated performer:') || low.startsWith('vocals:') || low.startsWith('artist:')) {
          performers.add(line.split(':').sublist(1).join(':').trim());
        } else if (low.startsWith('composer:') ||
            low.startsWith('lyricist:') ||
            low.startsWith('writer:') ||
            low.startsWith('composer  lyricist:') ||
            low.startsWith('composer lyricist:')) {
          writers.add(line.split(':').sublist(1).join(':').trim());
        } else if (i == 2 &&
            album.isEmpty &&
            !low.contains('youtube') &&
            !low.contains('released on:') &&
            !line.contains('·') &&
            !line.startsWith('℗')) {
          album = line;
        }
      }
    }

    String joinUnique(List<String> items) {
      final seen = <String>{};
      final out = <String>[];
      for (final raw in items) {
        final v = raw.trim();
        if (v.isNotEmpty && seen.add(v.toLowerCase())) out.add(v);
      }
      return out.join(', ');
    }

    return TrackCredits(
      album: album,
      releaseDate: releaseDate,
      performedBy: joinUnique(performers),
      producedBy: joinUnique(producers),
      writtenBy: joinUnique(writers),
      label: label,
    );
  }

  /// Parses structured album/release/credits from InnerTube `next` response.
  static TrackCredits parseCreditsFromNextResponse(Map<String, dynamic> nextJson) {
    String album = '';
    String releaseDate = '';
    String performedBy = '';
    String producedBy = '';
    String writtenBy = '';
    String label = '';

    String readText(dynamic obj) {
      if (obj is! Map) return '';
      if (obj['simpleText'] is String) return (obj['simpleText'] as String).trim();
      final runs = obj['runs'] as List?;
      if (runs != null) {
        return runs.map((r) => (r?['text'] ?? '').toString()).join('').trim();
      }
      return '';
    }

    void walk(dynamic node) {
      if (node is Map) {
        // MusicDescriptionShelfRenderer or EngagementPanel sections
        if (node.containsKey('musicDescriptionShelfRenderer')) {
          final shelf = node['musicDescriptionShelfRenderer'] as Map;
          final desc = readText(shelf['description']);
          if (desc.isNotEmpty) {
            final parsed = parseCreditsFromPlayerResponse({
              'videoDetails': {'shortDescription': desc},
            });
            if (album.isEmpty && parsed.album.isNotEmpty) album = parsed.album;
            if (releaseDate.isEmpty && parsed.releaseDate.isNotEmpty) releaseDate = parsed.releaseDate;
            if (performedBy.isEmpty && parsed.performedBy.isNotEmpty) performedBy = parsed.performedBy;
            if (producedBy.isEmpty && parsed.producedBy.isNotEmpty) producedBy = parsed.producedBy;
            if (writtenBy.isEmpty && parsed.writtenBy.isNotEmpty) writtenBy = parsed.writtenBy;
            if (label.isEmpty && parsed.label.isNotEmpty) label = parsed.label;
          }
        }
        if (node.containsKey('videoDescriptionInfocardsSectionRenderer') ||
            node.containsKey('infoRowRenderer')) {
          final title = readText(node['infoRowRenderer']?['title'] ?? node['title']).toLowerCase();
          final defaultMd = readText(node['infoRowRenderer']?['defaultMetadata'] ?? node['subtitle']);
          if (title.contains('album') && album.isEmpty) album = defaultMd;
          if ((title.contains('performed by') || title.contains('artist')) && performedBy.isEmpty) {
            performedBy = defaultMd;
          }
          if (title.contains('produced by') && producedBy.isEmpty) producedBy = defaultMd;
          if (title.contains('written by') && writtenBy.isEmpty) writtenBy = defaultMd;
          if (title.contains('release') && releaseDate.isEmpty) releaseDate = defaultMd;
          if ((title.contains('source') || title.contains('label')) && label.isEmpty) label = defaultMd;
        }
        // Album & Year runs in MusicQueueRenderer / PlaylistPanelVideoRenderer longBylineText
        if (node.containsKey('longBylineText')) {
          final runs = node['longBylineText']?['runs'] as List?;
          if (runs != null) {
            for (final r in runs) {
              final text = (r?['text'] ?? '').toString().trim();
              final pageType = r?['navigationEndpoint']
                      ?['browseEndpoint']
                      ?['browseEndpointContextSupportedConfigs']
                      ?['browseEndpointContextMusicConfig']
                      ?['pageType']
                  ?.toString();
              if (pageType == 'MUSIC_PAGE_TYPE_ALBUM' && album.isEmpty && text.isNotEmpty) {
                album = text;
              }
              if (releaseDate.isEmpty && RegExp(r'^(19|20)\d{2}$').hasMatch(text)) {
                releaseDate = text;
              }
            }
          }
        }
        for (final v in node.values) {
          walk(v);
        }
      } else if (node is List) {
        for (final item in node) {
          walk(item);
        }
      }
    }

    walk(nextJson);

    return TrackCredits(
      album: album,
      releaseDate: releaseDate,
      performedBy: performedBy,
      producedBy: producedBy,
      writtenBy: writtenBy,
      label: label,
    );
  }
}

/// Structured credit and release information for a track displayed in SongInfoDialog.
class TrackCredits {
  final String album;
  final String releaseDate;
  final String performedBy;
  final String producedBy;
  final String writtenBy;
  final String label;

  const TrackCredits({
    this.album = '',
    this.releaseDate = '',
    this.performedBy = '',
    this.producedBy = '',
    this.writtenBy = '',
    this.label = '',
  });
}
