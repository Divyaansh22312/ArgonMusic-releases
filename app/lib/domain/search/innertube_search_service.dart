import 'dart:convert';
import 'package:http/http.dart' as http;
import '../models/music_models.dart';
import 'search_relevance_ranker.dart';

typedef InnerTubePostFn = Future<Map<String, dynamic>?> Function(
  String endpoint,
  Map<String, dynamic> payload,
);

/// Multi-request InnerTube search candidate gatherer, metadata parser,
/// deduplicator, and short-TTL result cache.
class InnerTubeSearchService {
  InnerTubeSearchService._();

  static const String webRemixVersion = '1.20260707.12.00';
  static const Map<String, String> defaultHeaders = {
    'Content-Type': 'application/json',
    'User-Agent':
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36',
    'Origin': 'https://music.youtube.com',
    'Referer': 'https://music.youtube.com/',
  };

  static const String songsParams = 'EgWKAQIIAWoMEAMQBBAJEAoQBRAV';
  static const String videosParams = 'EgWKAQIQAWoMEAMQBBAJEAoQBRAV';
  static const String albumsParams = 'EgWKAQIYAWoMEAMQBBAJEAoQBRAV';
  static const String artistsParams = 'EgWKAQIgAWoMEAMQBBAJEAoQBRAV';
  static const String playlistsParams = 'EgWKAQIoAWoMEAMQBBAJEAoQBRAV';

  static final Map<String, ({SearchResults results, DateTime at})> _searchCache = {};
  static final Map<String, ({List<String> suggestions, DateTime at})> _suggestionsCache = {};
  static const Duration _cacheTtl = Duration(minutes: 2);
  static const int _maxCacheEntries = 48;

  static void clearCache() {
    _searchCache.clear();
    _suggestionsCache.clear();
  }

  static Future<Map<String, dynamic>?> defaultPostInnerTube(
    String endpoint,
    Map<String, dynamic> payload, {
    http.Client? client,
    Map<String, String>? extraHeaders,
    Duration timeout = const Duration(seconds: 7),
  }) async {
    final c = client ?? http.Client();
    try {
      final url = Uri.parse('https://music.youtube.com/youtubei/v1/$endpoint?prettyPrint=false');
      final body = jsonEncode({
        'context': {
          'client': {
            'clientName': 'WEB_REMIX',
            'clientVersion': webRemixVersion,
            'hl': 'en',
            'gl': 'US',
          }
        },
        ...payload,
      });
      final headers = <String, String>{...defaultHeaders, ...?extraHeaders};
      final resp = await c.post(url, headers: headers, body: body).timeout(timeout);
      if (resp.statusCode != 200) return null;
      return jsonDecode(resp.body) as Map<String, dynamic>;
    } catch (_) {
      return null;
    } finally {
      if (client == null) c.close();
    }
  }

  /// Fetches live typed-query autocomplete suggestions from InnerTube.
  static Future<List<String>> fetchSuggestions(
    String query, {
    InnerTubePostFn? postFn,
    bool useCache = true,
  }) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const [];
    final key = trimmed.toLowerCase();
    if (useCache) {
      final cached = _suggestionsCache[key];
      if (cached != null && DateTime.now().difference(cached.at) < _cacheTtl) {
        return cached.suggestions;
      }
    }

    final post = postFn ?? ((ep, body) => defaultPostInnerTube(ep, body));
    final data = await post('music/get_search_suggestions', {'input': trimmed});
    final parsed = parseSuggestionsStrings(data);
    if (useCache && parsed.isNotEmpty) {
      if (_suggestionsCache.length >= _maxCacheEntries) {
        _suggestionsCache.remove(_suggestionsCache.keys.first);
      }
      _suggestionsCache[key] = (suggestions: parsed, at: DateTime.now());
    }
    return parsed;
  }

  /// Runs all search requests in parallel (songs filter, general/unfiltered,
  /// videos filter, albums filter, artists filter, playlists filter, and search
  /// suggestions), merges & deduplicates candidates, and ranks every tab.
  static Future<SearchResults> searchAll(
    String query, {
    InnerTubePostFn? postFn,
    SearchUserContext? userContext,
    bool useCache = true,
    String? Function(String?)? artworkUrlMapper,
  }) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const SearchResults();

    final cacheKey = trimmed.toLowerCase();
    if (useCache) {
      final cached = _searchCache[cacheKey];
      if (cached != null && DateTime.now().difference(cached.at) < _cacheTtl) {
        return cached.results;
      }
    }

    final post = postFn ?? ((ep, body) => defaultPostInnerTube(ep, body));
    final cleanedSongQuery = SearchRelevanceRanker.cleanQuery(trimmed);

    final responses = await Future.wait([
      post('search', {'query': trimmed}),
      post('search', {'query': cleanedSongQuery, 'params': songsParams}),
      post('search', {'query': trimmed, 'params': videosParams}),
      post('search', {'query': trimmed, 'params': albumsParams}),
      post('search', {'query': trimmed, 'params': artistsParams}),
      post('search', {'query': trimmed, 'params': playlistsParams}),
      post('music/get_search_suggestions', {'input': trimmed}),
    ]);

    final results = assembleFromResponses(
      trimmed,
      unfiltered: responses[0],
      songs: responses[1],
      videos: responses[2],
      albums: responses[3],
      artists: responses[4],
      playlists: responses[5],
      suggestions: responses[6],
      userContext: userContext,
      artworkUrlMapper: artworkUrlMapper,
    );

    if (useCache &&
        (results.tracks.isNotEmpty ||
            results.artists.isNotEmpty ||
            results.albums.isNotEmpty ||
            results.videos.isNotEmpty)) {
      if (_searchCache.length >= _maxCacheEntries) {
        _searchCache.remove(_searchCache.keys.first);
      }
      _searchCache[cacheKey] = (results: results, at: DateTime.now());
    }

    return results;
  }

  /// Pure synchronous assembly & ranking from raw InnerTube JSON payloads.
  /// Used both by live search and by offline evaluation / regression tests.
  static SearchResults assembleFromResponses(
    String query, {
    Map<String, dynamic>? unfiltered,
    Map<String, dynamic>? songs,
    Map<String, dynamic>? videos,
    Map<String, dynamic>? albums,
    Map<String, dynamic>? artists,
    Map<String, dynamic>? playlists,
    Map<String, dynamic>? suggestions,
    SearchUserContext? userContext,
    String? Function(String?)? artworkUrlMapper,
  }) {
    final mapThumb = artworkUrlMapper ?? _defaultThumbMapper;

    // 1. Parse tracks & videos from all relevant sources and merge richer metadata by videoId
    final mergedSongs = <String, Track>{};
    final mergedVideos = <String, Track>{};

    void mergeInto(Map<String, Track> target, Track t) {
      final existing = target[t.id];
      if (existing == null) {
        target[t.id] = t;
      } else {
        target[t.id] = _mergeTracks(existing, t);
      }
    }

    if (songs != null) {
      for (final t in parseTracksFromSearchResponse(songs, artworkUrlMapper: mapThumb)) {
        mergeInto(mergedSongs, t);
      }
    }

    if (suggestions != null) {
      for (final t in parseSuggestionTracks(suggestions, artworkUrlMapper: mapThumb)) {
        final mv = t.musicVideoType ?? '';
        if (mv == 'MUSIC_VIDEO_TYPE_ATV' || mv == 'MUSIC_VIDEO_TYPE_OFFICIAL_SOURCE_MUSIC') {
          mergeInto(mergedSongs, t);
        }
        if (mv == 'MUSIC_VIDEO_TYPE_OMV' || mv == 'MUSIC_VIDEO_TYPE_UGC' || mv == 'MUSIC_VIDEO_TYPE_OFFICIAL_SOURCE_MUSIC') {
          mergeInto(mergedVideos, t);
        }
      }
    }

    if (unfiltered != null) {
      for (final t in parseTracksFromSearchResponse(unfiltered, artworkUrlMapper: mapThumb)) {
        final mv = t.musicVideoType ?? '';
        if (mv == 'MUSIC_VIDEO_TYPE_ATV' ||
            mv == 'MUSIC_VIDEO_TYPE_OMV' ||
            mv == 'MUSIC_VIDEO_TYPE_OFFICIAL_SOURCE_MUSIC' ||
            t.isTopResultCard ||
            (t.playCount ?? 0) >= 1000000) {
          mergeInto(mergedSongs, t);
        } else if (mergedSongs.length < 5) {
          mergeInto(mergedSongs, t);
        }
        if (mv == 'MUSIC_VIDEO_TYPE_OMV' ||
            mv == 'MUSIC_VIDEO_TYPE_UGC' ||
            mv == 'MUSIC_VIDEO_TYPE_OFFICIAL_SOURCE_MUSIC') {
          mergeInto(mergedVideos, t);
        }
      }
    }

    if (videos != null) {
      for (final v in parseTracksFromSearchResponse(videos, artworkUrlMapper: mapThumb)) {
        mergeInto(mergedVideos, v);
      }
    }

    // 2. Parse albums, artists, playlists (merging unfiltered Top Result card if present)
    final mergedAlbums = <String, Album>{};
    for (final src in [albums, unfiltered]) {
      if (src == null) continue;
      for (final a in parseAlbumsFromSearchResponse(src, artworkUrlMapper: mapThumb)) {
        final prev = mergedAlbums[a.id];
        if (prev == null) {
          mergedAlbums[a.id] = a;
        } else {
          mergedAlbums[a.id] = Album(
            id: a.id,
            title: prev.title.isNotEmpty ? prev.title : a.title,
            artistName: prev.artistName != 'Various Artists' ? prev.artistName : a.artistName,
            artistId: prev.artistId ?? a.artistId,
            coverUrl: prev.coverUrl ?? a.coverUrl,
            releaseYear: prev.releaseYear ?? a.releaseYear,
            trackCount: prev.trackCount ?? a.trackCount,
            albumType: prev.albumType ?? a.albumType,
            isExplicit: prev.isExplicit || a.isExplicit,
            sourceProviderId: 'youtube',
            catalogRank: prev.catalogRank ?? a.catalogRank,
            isTopResultCard: prev.isTopResultCard || a.isTopResultCard,
          );
        }
      }
    }

    final mergedArtists = <String, Artist>{};
    for (final src in [artists, unfiltered]) {
      if (src == null) continue;
      for (final ar in parseArtistsFromSearchResponse(src, artworkUrlMapper: mapThumb)) {
        final prev = mergedArtists[ar.id];
        if (prev == null) {
          mergedArtists[ar.id] = ar;
        } else {
          mergedArtists[ar.id] = Artist(
            id: ar.id,
            name: prev.name,
            avatarUrl: prev.avatarUrl ?? ar.avatarUrl,
            description: prev.description ?? ar.description,
            sourceProviderId: 'youtube',
            monthlyAudience: prev.monthlyAudience ?? ar.monthlyAudience,
            isVerified: prev.isVerified || ar.isVerified,
            catalogRank: prev.catalogRank ?? ar.catalogRank,
            isTopResultCard: prev.isTopResultCard || ar.isTopResultCard,
          );
        }
      }
    }

    final mergedPlaylists = <String, Playlist>{};
    for (final src in [playlists, unfiltered]) {
      if (src == null) continue;
      for (final p in parsePlaylistsFromSearchResponse(src, artworkUrlMapper: mapThumb)) {
        mergedPlaylists.putIfAbsent(p.id, () => p);
      }
    }

    final topHint = parseTopResultHint(unfiltered);
    final rawDidYouMean = parseDidYouMean(unfiltered) ?? parseDidYouMean(songs);
    final suggestionStrings = parseSuggestionsStrings(suggestions);

    final rankedTracks = SearchRelevanceRanker.rankTracks(
      query,
      mergedSongs.values.toList(),
      userContext: userContext,
    );
    final rankedVideos = SearchRelevanceRanker.rankVideos(
      query,
      mergedVideos.values.toList(),
      userContext: userContext,
    );
    final rankedAlbums = SearchRelevanceRanker.rankAlbums(
      query,
      mergedAlbums.values.toList(),
    );
    final rankedArtists = SearchRelevanceRanker.rankArtists(
      query,
      mergedArtists.values.toList(),
    );
    final rankedPlaylists = SearchRelevanceRanker.rankPlaylists(
      query,
      mergedPlaylists.values.toList(),
    );

    final prelim = SearchResults(
      tracks: rankedTracks,
      albums: rankedAlbums,
      artists: rankedArtists,
      playlists: rankedPlaylists,
      videos: rankedVideos,
      topResultHint: topHint.hint,
      topResultId: topHint.id,
      didYouMean: rawDidYouMean,
      suggestions: suggestionStrings,
    );

    final finalDidYouMean = SearchRelevanceRanker.inferDidYouMean(query, prelim);
    return prelim.copyWith(didYouMean: finalDidYouMean);
  }

  static Track _mergeTracks(Track a, Track b) {
    final preferB = (b.musicVideoType == 'MUSIC_VIDEO_TYPE_ATV' &&
            a.musicVideoType != 'MUSIC_VIDEO_TYPE_ATV') ||
        ((b.playCount ?? 0) > (a.playCount ?? 0) && a.albumName.isEmpty);
    final primary = preferB ? b : a;
    final secondary = preferB ? a : b;
    return primary.copyWith(
      albumName: primary.albumName.isNotEmpty ? primary.albumName : secondary.albumName,
      durationMs: primary.durationMs > 0 ? primary.durationMs : secondary.durationMs,
      coverUrl: primary.coverUrl ?? secondary.coverUrl,
      playCount: _maxInt(primary.playCount, secondary.playCount),
      musicVideoType: primary.musicVideoType == 'MUSIC_VIDEO_TYPE_ATV'
          ? primary.musicVideoType
          : (secondary.musicVideoType == 'MUSIC_VIDEO_TYPE_ATV'
              ? secondary.musicVideoType
              : (primary.musicVideoType ?? secondary.musicVideoType)),
      isVerifiedArtist: primary.isVerifiedArtist || secondary.isVerifiedArtist,
      isTopResultCard: primary.isTopResultCard || secondary.isTopResultCard,
      isExplicit: primary.isExplicit || secondary.isExplicit,
      catalogRank: primary.catalogRank ?? secondary.catalogRank,
    );
  }

  static int? _maxInt(int? x, int? y) {
    if (x == null) return y;
    if (y == null) return x;
    return x >= y ? x : y;
  }

  static String? _defaultThumbMapper(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    return raw;
  }

  static String? _extractLastThumb(
    Map<String, dynamic>? thumbContainer,
    String? Function(String?) mapper,
  ) {
    final thumbs = thumbContainer?['musicThumbnailRenderer']?['thumbnail']?['thumbnails'] as List?;
    if (thumbs == null || thumbs.isEmpty) return null;
    final raw = thumbs.last?['url'] as String?;
    if (raw == null || raw.isEmpty) return null;
    return mapper(raw);
  }

  static bool _hasExplicitBadge(Map<String, dynamic> renderer) {
    final badges = (renderer['badges'] ?? renderer['subtitleBadges']) as List?;
    if (badges == null) return false;
    for (final b in badges) {
      final iconType = b?['musicInlineBadgeRenderer']?['icon']?['iconType'] as String?;
      if (iconType == 'MUSIC_EXPLICIT_BADGE') return true;
    }
    return false;
  }

  static int? parsePlayOrViewCount(String text) {
    final lower = text.trim().toLowerCase();
    if (!lower.contains('play') && !lower.contains('view')) return null;
    final m = RegExp(r'(\d+(?:\.\d+)?)\s*([kmb])?\s+(?:plays?|views?)', caseSensitive: false)
        .firstMatch(lower);
    if (m == null) return null;
    final base = double.tryParse(m.group(1) ?? '');
    if (base == null) return null;
    final suffix = (m.group(2) ?? '').toUpperCase();
    final mult = switch (suffix) {
      'B' => 1000000000,
      'M' => 1000000,
      'K' => 1000,
      _ => 1,
    };
    return (base * mult).round();
  }

  static bool _isDateOrTypeOrViews(String txt) {
    final l = txt.trim().toLowerCase();
    if (l.isEmpty) return true;
    if (l == 'song' ||
        l == 'video' ||
        l == 'album' ||
        l == 'ep' ||
        l == 'single' ||
        l == 'artist' ||
        l == 'playlist' ||
        l == 'episode' ||
        l == 'podcast' ||
        l == 'profile') {
      return true;
    }
    if (l.endsWith('plays') ||
        l.endsWith('play') ||
        l.endsWith('views') ||
        l.endsWith('view') ||
        l.endsWith('ago') ||
        l.contains('monthly audience') ||
        l.contains('subscribers')) {
      return true;
    }
    if (RegExp(r'^\d{4}$').hasMatch(l)) return true;
    if (RegExp(r'^(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)\b').hasMatch(l)) return true;
    return false;
  }

  static String? parseDidYouMean(Map<String, dynamic>? data) {
    if (data == null) return null;
    final tabs = data['contents']?['tabbedSearchResultsRenderer']?['tabs'] as List?;
    final secs = tabs?[0]?['tabRenderer']?['content']?['sectionListRenderer']?['contents'] as List?;
    if (secs == null) return null;

    String? readRenderer(Map<String, dynamic> m) {
      final dym = m['didYouMeanRenderer'] as Map<String, dynamic>?;
      if (dym != null) {
        final q = dym['correctedQueryEndpoint']?['searchEndpoint']?['query'] as String?;
        if (q != null && q.trim().isNotEmpty) return q.trim();
        final runs = dym['correctedQuery']?['runs'] as List?;
        final txt = runs?.map((r) => r?['text'] ?? '').join('').trim();
        if (txt != null && txt.isNotEmpty) return txt;
      }
      final srf = m['showingResultsForRenderer'] as Map<String, dynamic>?;
      if (srf != null) {
        final q = srf['correctedQueryEndpoint']?['searchEndpoint']?['query'] as String?;
        if (q != null && q.trim().isNotEmpty) return q.trim();
        final runs = srf['correctedQuery']?['runs'] as List?;
        final txt = runs?.map((r) => r?['text'] ?? '').join('').trim();
        if (txt != null && txt.isNotEmpty) return txt;
      }
      return null;
    }

    for (final sec in secs) {
      if (sec is! Map<String, dynamic>) continue;
      final direct = readRenderer(sec);
      if (direct != null) return direct;
      final itemContents = sec['itemSectionRenderer']?['contents'] as List?;
      for (final it in itemContents ?? const []) {
        if (it is Map<String, dynamic>) {
          final nested = readRenderer(it);
          if (nested != null) return nested;
        }
      }
    }
    return null;
  }

  static List<String> parseSuggestionsStrings(Map<String, dynamic>? data) {
    if (data == null) return const [];
    final contents = data['contents'] as List?;
    if (contents == null) return const [];
    final out = <String>[];
    final seen = <String>{};
    for (final sec in contents) {
      final items = sec?['searchSuggestionsSectionRenderer']?['contents'] as List?;
      for (final item in items ?? const []) {
        final sr = item?['searchSuggestionRenderer'] as Map<String, dynamic>?;
        if (sr == null) continue;
        final q = (sr['navigationEndpoint']?['searchEndpoint']?['query'] as String? ??
                (sr['suggestion']?['runs'] as List?)?.map((r) => r?['text'] ?? '').join('') ??
                '')
            .trim();
        if (q.isNotEmpty && seen.add(q.toLowerCase())) {
          out.add(q);
        }
      }
    }
    return out;
  }

  static List<Track> parseSuggestionTracks(
    Map<String, dynamic> data, {
    String? Function(String?)? artworkUrlMapper,
  }) {
    final mapper = artworkUrlMapper ?? _defaultThumbMapper;
    final contents = data['contents'] as List?;
    if (contents == null) return const [];
    final out = <Track>[];
    int rank = 0;
    for (final sec in contents) {
      final items = sec?['searchSuggestionsSectionRenderer']?['contents'] as List?;
      for (final item in items ?? const []) {
        final r = item?['musicResponsiveListItemRenderer'] as Map<String, dynamic>?;
        if (r != null) {
          final t = _parseTrackFromListItem(r, catalogRank: rank++, mapper: mapper);
          if (t != null) out.add(t);
        }
      }
    }
    return out;
  }

  static ({String? hint, String? id}) parseTopResultHint(Map<String, dynamic>? data) {
    if (data == null) return (hint: null, id: null);
    final tabs = data['contents']?['tabbedSearchResultsRenderer']?['tabs'] as List?;
    final secs = tabs?[0]?['tabRenderer']?['content']?['sectionListRenderer']?['contents'] as List?;
    if (secs == null) return (hint: null, id: null);

    for (final sec in secs) {
      final cardShelf = sec['musicCardShelfRenderer'] as Map<String, dynamic>?;
      if (cardShelf != null) {
        final titleRun = cardShelf['title']?['runs']?[0] as Map<String, dynamic>?;
        final nav = (titleRun?['navigationEndpoint'] ?? cardShelf['onTap']) as Map<String, dynamic>?;
        final videoId = nav?['watchEndpoint']?['videoId'] as String?;
        if (videoId != null && videoId.isNotEmpty) {
          return (hint: 'track', id: videoId);
        }
        final browse = nav?['browseEndpoint'] as Map<String, dynamic>?;
        final bId = browse?['browseId'] as String? ?? '';
        final pageType = browse?['browseEndpointContextSupportedConfigs']
                ?['browseEndpointContextMusicConfig']?['pageType'] as String? ??
            '';
        if (bId.startsWith('UC') || pageType == 'MUSIC_PAGE_TYPE_ARTIST') {
          return (hint: 'artist', id: bId);
        }
        if (bId.startsWith('MPRE') || bId.startsWith('OLAK') || pageType == 'MUSIC_PAGE_TYPE_ALBUM') {
          return (hint: 'album', id: bId);
        }
      }
    }

    for (final sec in secs) {
      final shelf = sec['musicShelfRenderer'] as Map<String, dynamic>?;
      if (shelf == null) continue;
      final shelfTitle = (shelf['title']?['runs']?[0]?['text'] as String? ?? '').toLowerCase().trim();
      if (shelfTitle == 'songs') return (hint: 'track', id: null);
      if (shelfTitle == 'artists') return (hint: 'artist', id: null);
      if (shelfTitle == 'albums') return (hint: 'album', id: null);
      break;
    }

    return (hint: null, id: null);
  }

  static List<Track> parseTracksFromSearchResponse(
    Map<String, dynamic> data, {
    String? Function(String?)? artworkUrlMapper,
  }) {
    final mapper = artworkUrlMapper ?? _defaultThumbMapper;
    final tabs = data['contents']?['tabbedSearchResultsRenderer']?['tabs'] as List?;
    final secs = tabs?[0]?['tabRenderer']?['content']?['sectionListRenderer']?['contents'] as List?;
    if (secs == null) return const [];

    final tracks = <Track>[];
    int rank = 0;

    for (final sec in secs) {
      final card = sec['musicCardShelfRenderer'] as Map<String, dynamic>?;
      if (card != null) {
        final ct = _parseTrackFromCardShelf(card, mapper: mapper);
        if (ct != null) tracks.add(ct);
        for (final sub in (card['contents'] as List? ?? const [])) {
          final r = sub['musicResponsiveListItemRenderer'] as Map<String, dynamic>?;
          if (r != null) {
            final t = _parseTrackFromListItem(r, catalogRank: rank++, mapper: mapper);
            if (t != null) tracks.add(t);
          }
        }
      }

      for (final key in const ['musicShelfRenderer', 'itemSectionRenderer']) {
        final items = sec[key]?['contents'] as List?;
        for (final itm in items ?? const []) {
          final r = itm['musicResponsiveListItemRenderer'] as Map<String, dynamic>?;
          if (r != null) {
            final t = _parseTrackFromListItem(r, catalogRank: rank++, mapper: mapper);
            if (t != null) tracks.add(t);
          }
        }
      }
    }
    return tracks;
  }

  static Track? _parseTrackFromCardShelf(
    Map<String, dynamic> card, {
    required String? Function(String?) mapper,
  }) {
    final titleRuns = card['title']?['runs'] as List?;
    final title = titleRuns?.map((r) => r?['text'] ?? '').join('').trim() ?? '';
    if (title.isEmpty) return null;

    final nav = (card['title']?['runs']?[0]?['navigationEndpoint'] ?? card['onTap'])
        as Map<String, dynamic>?;
    final videoId = nav?['watchEndpoint']?['videoId'] as String? ?? '';
    if (videoId.isEmpty) return null;

    final mvType = nav?['watchEndpoint']?['watchEndpointMusicSupportedConfigs']
            ?['watchEndpointMusicConfig']?['musicVideoType'] as String?;

    final artistParts = <String>[];
    String album = '';
    int durationMs = 0;
    int? playCount;
    bool hasVerifiedArtistChannel = false;

    for (final run in (card['subtitle']?['runs'] as List? ?? const [])) {
      final txt = (run['text'] as String? ?? '').trim();
      if (txt.isEmpty || PlaybackContext.isSeparator(txt)) continue;
      final lower = txt.toLowerCase();
      if (lower == 'episode' || lower == 'podcast' || lower == 'playlist' || lower == 'profile') {
        return null;
      }
      final pc = parsePlayOrViewCount(txt);
      if (pc != null) {
        playCount ??= pc;
        continue;
      }
      if (txt.contains(':')) {
        final d = DurationParser.parse(txt);
        if (d > 0) {
          if (durationMs == 0) durationMs = d;
          continue;
        }
      }
      if (_isDateOrTypeOrViews(txt)) continue;

      final browse = run['navigationEndpoint']?['browseEndpoint'] as Map<String, dynamic>?;
      final ptype = browse?['browseEndpointContextSupportedConfigs']
              ?['browseEndpointContextMusicConfig']?['pageType'] as String? ??
          '';
      final bId = browse?['browseId'] as String? ?? '';
      if (ptype == 'MUSIC_PAGE_TYPE_ALBUM') {
        if (album.isEmpty) album = txt;
      } else {
        if (ptype == 'MUSIC_PAGE_TYPE_ARTIST' || bId.startsWith('UC')) {
          hasVerifiedArtistChannel = true;
        }
        if (!artistParts.contains(txt)) artistParts.add(txt);
      }
    }

    if (artistParts.isEmpty) return null;
    if (durationMs > 0 && (durationMs < 30000 || durationMs > 900000)) return null;

    return Track(
      id: videoId,
      title: title,
      artistName: artistParts.join(', '),
      albumName: album,
      durationMs: durationMs,
      coverUrl: _extractLastThumb(card['thumbnail'] as Map<String, dynamic>?, mapper),
      sourceProviderId: 'youtube',
      playCount: playCount,
      musicVideoType: mvType,
      isVerifiedArtist: hasVerifiedArtistChannel,
      catalogRank: 0,
      isTopResultCard: true,
      isExplicit: _hasExplicitBadge(card),
    );
  }

  static Track? _parseTrackFromListItem(
    Map<String, dynamic> r, {
    required int catalogRank,
    required String? Function(String?) mapper,
  }) {
    final cols = r['flexColumns'] as List?;
    if (cols == null || cols.isEmpty) return null;

    final col0Runs = cols[0]?['musicResponsiveListItemFlexColumnRenderer']?['text']?['runs'] as List?;
    final title = col0Runs?.map((x) => x?['text'] ?? '').join('').trim() ?? '';
    if (title.isEmpty || PlaybackContext.isSeparator(title)) return null;

    final col0Nav = col0Runs?[0]?['navigationEndpoint'] as Map<String, dynamic>?;
    final rootNav = r['navigationEndpoint'] as Map<String, dynamic>?;
    final nav = col0Nav ?? rootNav;
    final mvType = nav?['watchEndpoint']?['watchEndpointMusicSupportedConfigs']
            ?['watchEndpointMusicConfig']?['musicVideoType'] as String? ??
        rootNav?['watchEndpoint']?['watchEndpointMusicSupportedConfigs']
            ?['watchEndpointMusicConfig']?['musicVideoType'] as String?;
    if (mvType != null && (mvType.contains('PODCAST') || mvType.contains('EPISODE'))) {
      return null;
    }

    final videoId = (r['playlistItemData']?['videoId'] as String?) ??
        (col0Nav?['watchEndpoint']?['videoId'] as String?) ??
        (rootNav?['watchEndpoint']?['videoId'] as String?) ??
        '';
    if (videoId.isEmpty) return null;

    // Reject episodes/podcasts/profiles masquerading in unfiltered shelves
    for (final col in cols.skip(1)) {
      final runs = col?['musicResponsiveListItemFlexColumnRenderer']?['text']?['runs'] as List? ?? const [];
      for (final run in runs) {
        final t = (run['text'] as String? ?? '').trim().toLowerCase();
        if (t == 'episode' || t == 'podcast' || t == 'profile') return null;
      }
    }

    final artistParts = <String>[];
    String album = '';
    int durationMs = 0;
    int? playCount;
    bool hasVerifiedArtistChannel = false;

    for (final col in cols.skip(1)) {
      final runs = col?['musicResponsiveListItemFlexColumnRenderer']?['text']?['runs'] as List? ?? const [];
      for (final run in runs) {
        final txt = (run['text'] as String? ?? '').trim();
        if (txt.isEmpty || PlaybackContext.isSeparator(txt)) continue;

        final pc = parsePlayOrViewCount(txt);
        if (pc != null) {
          playCount ??= pc;
          continue;
        }
        if (txt.contains(':')) {
          final d = DurationParser.parse(txt);
          if (d > 0) {
            if (durationMs == 0) durationMs = d;
            continue;
          }
        }
        if (_isDateOrTypeOrViews(txt)) continue;

        final browse = run['navigationEndpoint']?['browseEndpoint'] as Map<String, dynamic>?;
        final ptype = browse?['browseEndpointContextSupportedConfigs']
                ?['browseEndpointContextMusicConfig']?['pageType'] as String? ??
            '';
        final bId = browse?['browseId'] as String? ?? '';

        if (ptype == 'MUSIC_PAGE_TYPE_ALBUM' || bId.startsWith('MPRE')) {
          if (album.isEmpty) album = txt;
        } else if (ptype == 'MUSIC_PAGE_TYPE_ARTIST' ||
            ptype == 'MUSIC_PAGE_TYPE_USER_CHANNEL' ||
            bId.startsWith('UC')) {
          if (ptype == 'MUSIC_PAGE_TYPE_ARTIST') hasVerifiedArtistChannel = true;
          if (!artistParts.contains(txt)) artistParts.add(txt);
        } else if (artistParts.isEmpty) {
          artistParts.add(txt);
        } else if (album.isEmpty && cols.length >= 3) {
          album = txt;
        }
      }
    }

    if (durationMs == 0) {
      final fixedCols = r['fixedColumns'] as List?;
      for (final fc in fixedCols ?? const []) {
        final txt = (fc?['musicResponsiveListItemFixedColumnRenderer']?['text']?['runs'] as List?)
            ?.map((x) => x?['text'] ?? '')
            .join('');
        if (txt != null && txt.contains(':')) {
          final d = DurationParser.parse(txt);
          if (d > 0) {
            durationMs = d;
            break;
          }
        }
      }
    }

    if (artistParts.isEmpty) return null;
    if (durationMs > 0 && (durationMs < 30000 || durationMs > 900000)) return null;

    return Track(
      id: videoId,
      title: title,
      artistName: artistParts.join(', '),
      albumName: album,
      durationMs: durationMs,
      coverUrl: _extractLastThumb(r['thumbnail'] as Map<String, dynamic>?, mapper),
      sourceProviderId: 'youtube',
      playCount: playCount,
      musicVideoType: mvType,
      isVerifiedArtist: hasVerifiedArtistChannel,
      catalogRank: catalogRank,
      isExplicit: _hasExplicitBadge(r),
    );
  }

  static List<Album> parseAlbumsFromSearchResponse(
    Map<String, dynamic> data, {
    String? Function(String?)? artworkUrlMapper,
  }) {
    final mapper = artworkUrlMapper ?? _defaultThumbMapper;
    final tabs = data['contents']?['tabbedSearchResultsRenderer']?['tabs'] as List?;
    final secs = tabs?[0]?['tabRenderer']?['content']?['sectionListRenderer']?['contents'] as List?;
    if (secs == null) return const [];

    final albums = <Album>[];
    final seenIds = <String>{};
    int rank = 0;

    void tryAddFromRenderer(Map<String, dynamic> r) {
      final nav = r['navigationEndpoint']?['browseEndpoint'] as Map<String, dynamic>?;
      final bId = nav?['browseId'] as String? ?? '';
      final pageType = nav?['browseEndpointContextSupportedConfigs']
              ?['browseEndpointContextMusicConfig']?['pageType'] as String? ??
          '';
      if (!bId.startsWith('MPRE') &&
          !bId.startsWith('OLAK') &&
          !bId.startsWith('VLOLAK') &&
          pageType != 'MUSIC_PAGE_TYPE_ALBUM') {
        return;
      }
      if (bId.isEmpty || !seenIds.add(bId)) return;

      final cols = r['flexColumns'] as List? ?? const [];
      if (cols.isEmpty) return;
      final title = (cols[0]?['musicResponsiveListItemFlexColumnRenderer']?['text']?['runs'] as List?)
              ?.map((x) => x?['text'] ?? '')
              .join('')
              .trim() ??
          '';
      if (title.isEmpty || PlaybackContext.isSeparator(title)) return;

      final artistParts = <String>[];
      String? artistId;
      int? releaseYear;
      String? albumType;
      if (cols.length > 1) {
        final runs = cols[1]?['musicResponsiveListItemFlexColumnRenderer']?['text']?['runs'] as List? ?? const [];
        for (final run in runs) {
          final txt = (run['text'] as String? ?? '').trim();
          if (txt.isEmpty || PlaybackContext.isSeparator(txt)) continue;
          final rNav = run['navigationEndpoint']?['browseEndpoint'] as Map<String, dynamic>?;
          final rType = rNav?['browseEndpointContextSupportedConfigs']
                  ?['browseEndpointContextMusicConfig']?['pageType'] as String? ??
              '';
          final rId = rNav?['browseId'] as String?;
          if (RegExp(r'^\d{4}$').hasMatch(txt)) {
            releaseYear ??= int.tryParse(txt);
          } else if (const ['album', 'ep', 'single', 'compilation'].contains(txt.toLowerCase())) {
            albumType ??= txt;
          } else if (rType == 'MUSIC_PAGE_TYPE_ARTIST' || (rId?.startsWith('UC') ?? false)) {
            artistId ??= rId;
            if (!artistParts.contains(txt)) artistParts.add(txt);
          } else if (!_isDateOrTypeOrViews(txt)) {
            if (!artistParts.contains(txt)) artistParts.add(txt);
          }
        }
      }

      albums.add(Album(
        id: bId,
        title: title,
        artistName: artistParts.isNotEmpty ? artistParts.join(', ') : 'Various Artists',
        artistId: artistId,
        coverUrl: _extractLastThumb(r['thumbnail'] as Map<String, dynamic>?, mapper),
        releaseYear: releaseYear,
        albumType: albumType,
        isExplicit: _hasExplicitBadge(r),
        sourceProviderId: 'youtube',
        catalogRank: rank++,
      ));
    }

    for (final sec in secs) {
      final cardShelf = sec['musicCardShelfRenderer'] as Map<String, dynamic>?;
      if (cardShelf != null) {
        final titleRun = cardShelf['title']?['runs']?[0] as Map<String, dynamic>?;
        final nav = (titleRun?['navigationEndpoint']?['browseEndpoint'] ??
            cardShelf['onTap']?['browseEndpoint']) as Map<String, dynamic>?;
        final bId = nav?['browseId'] as String? ?? '';
        final pageType = nav?['browseEndpointContextSupportedConfigs']
                ?['browseEndpointContextMusicConfig']?['pageType'] as String? ??
            '';
        if ((bId.startsWith('MPRE') || bId.startsWith('OLAK') || pageType == 'MUSIC_PAGE_TYPE_ALBUM') &&
            bId.isNotEmpty &&
            seenIds.add(bId)) {
          final title = titleRun?['text'] as String? ?? '';
          final artistParts = <String>[];
          String? artistId;
          int? releaseYear;
          String? albumType;
          for (final run in (cardShelf['subtitle']?['runs'] as List? ?? const [])) {
            final txt = (run['text'] as String? ?? '').trim();
            if (txt.isEmpty || PlaybackContext.isSeparator(txt)) continue;
            final rNav = run['navigationEndpoint']?['browseEndpoint'] as Map<String, dynamic>?;
            final rType = rNav?['browseEndpointContextSupportedConfigs']
                    ?['browseEndpointContextMusicConfig']?['pageType'] as String? ??
                '';
            final rId = rNav?['browseId'] as String?;
            if (RegExp(r'^\d{4}$').hasMatch(txt)) {
              releaseYear ??= int.tryParse(txt);
            } else if (const ['album', 'ep', 'single', 'compilation'].contains(txt.toLowerCase())) {
              albumType ??= txt;
            } else if (rType == 'MUSIC_PAGE_TYPE_ARTIST' || (rId?.startsWith('UC') ?? false)) {
              artistId ??= rId;
              if (!artistParts.contains(txt)) artistParts.add(txt);
            } else if (!_isDateOrTypeOrViews(txt)) {
              if (!artistParts.contains(txt)) artistParts.add(txt);
            }
          }
          if (title.isNotEmpty) {
            albums.add(Album(
              id: bId,
              title: title,
              artistName: artistParts.isNotEmpty ? artistParts.join(', ') : 'Various Artists',
              artistId: artistId,
              coverUrl: _extractLastThumb(cardShelf['thumbnail'] as Map<String, dynamic>?, mapper),
              releaseYear: releaseYear,
              albumType: albumType,
              isExplicit: _hasExplicitBadge(cardShelf),
              sourceProviderId: 'youtube',
              catalogRank: 0,
              isTopResultCard: true,
            ));
          }
        }
        for (final itm in (cardShelf['contents'] as List? ?? const [])) {
          final r = itm['musicResponsiveListItemRenderer'] as Map<String, dynamic>?;
          if (r != null) tryAddFromRenderer(r);
        }
      }

      for (final key in const ['musicShelfRenderer', 'itemSectionRenderer']) {
        final shelfItems = sec[key]?['contents'] as List?;
        for (final itm in shelfItems ?? const []) {
          final r = itm['musicResponsiveListItemRenderer'] as Map<String, dynamic>?;
          if (r != null) tryAddFromRenderer(r);
        }
      }
    }

    return albums;
  }

  static List<Artist> parseArtistsFromSearchResponse(
    Map<String, dynamic> data, {
    String? Function(String?)? artworkUrlMapper,
  }) {
    final mapper = artworkUrlMapper ?? _defaultThumbMapper;
    final tabs = data['contents']?['tabbedSearchResultsRenderer']?['tabs'] as List?;
    final secs = tabs?[0]?['tabRenderer']?['content']?['sectionListRenderer']?['contents'] as List?;
    if (secs == null) return const [];

    final artists = <Artist>[];
    final seenIds = <String>{};
    int rank = 0;

    for (final sec in secs) {
      final cardShelf = sec['musicCardShelfRenderer'] as Map<String, dynamic>?;
      if (cardShelf != null) {
        final titleRun = cardShelf['title']?['runs']?[0] as Map<String, dynamic>?;
        final nav = (titleRun?['navigationEndpoint']?['browseEndpoint'] ??
            cardShelf['onTap']?['browseEndpoint']) as Map<String, dynamic>?;
        final bId = nav?['browseId'] as String? ?? '';
        final pageType = nav?['browseEndpointContextSupportedConfigs']
                ?['browseEndpointContextMusicConfig']?['pageType'] as String? ??
            '';
        if ((bId.startsWith('UC') || pageType == 'MUSIC_PAGE_TYPE_ARTIST') &&
            bId.isNotEmpty &&
            seenIds.add(bId)) {
          final name = (titleRun?['text'] as String? ?? '').trim();
          final subRuns = cardShelf['subtitle']?['runs'] as List? ?? const [];
          final audience = subRuns.map((x) => x['text'] ?? '').join('').trim();
          final audCount = SearchRelevanceRanker.parseAudienceCount(audience);
          final isVerified = audience.toLowerCase().contains('monthly audience') ||
              (audCount != null && audCount >= 10000);
          if (name.isNotEmpty) {
            artists.add(Artist(
              id: bId,
              name: name,
              avatarUrl: _extractLastThumb(cardShelf['thumbnail'] as Map<String, dynamic>?, mapper),
              description: audience.isNotEmpty ? audience : null,
              sourceProviderId: 'youtube',
              monthlyAudience: audCount,
              isVerified: isVerified,
              catalogRank: 0,
              isTopResultCard: true,
            ));
          }
        }
      }

      for (final key in const ['musicShelfRenderer', 'itemSectionRenderer']) {
        final items = sec[key]?['contents'] as List? ?? const [];
        for (final itm in items) {
          final r = itm['musicResponsiveListItemRenderer'] as Map<String, dynamic>?;
          if (r == null) continue;
          final nav = r['navigationEndpoint']?['browseEndpoint'] as Map<String, dynamic>?;
          final bId = nav?['browseId'] as String? ?? '';
          final pageType = nav?['browseEndpointContextSupportedConfigs']
                  ?['browseEndpointContextMusicConfig']?['pageType'] as String? ??
              '';
          if ((!bId.startsWith('UC') && pageType != 'MUSIC_PAGE_TYPE_ARTIST') ||
              bId.isEmpty ||
              !seenIds.add(bId)) {
            continue;
          }
          final cols = r['flexColumns'] as List? ?? const [];
          if (cols.isEmpty) continue;
          final name = (cols[0]?['musicResponsiveListItemFlexColumnRenderer']?['text']?['runs'] as List?)
                  ?.map((x) => x?['text'] ?? '')
                  .join('')
                  .trim() ??
              '';
          if (name.isEmpty) continue;
          String? audience;
          if (cols.length > 1) {
            final runs = cols[1]?['musicResponsiveListItemFlexColumnRenderer']?['text']?['runs'] as List? ?? const [];
            audience = runs.map((x) => x['text'] ?? '').join('').trim();
          }
          final audCount = SearchRelevanceRanker.parseAudienceCount(audience);
          final isVerified = (audience ?? '').toLowerCase().contains('monthly audience') ||
              (audCount != null && audCount >= 10000);
          artists.add(Artist(
            id: bId,
            name: name,
            avatarUrl: _extractLastThumb(r['thumbnail'] as Map<String, dynamic>?, mapper),
            description: audience,
            sourceProviderId: 'youtube',
            monthlyAudience: audCount,
            isVerified: isVerified,
            catalogRank: rank++,
          ));
        }
      }
    }
    return artists;
  }

  static List<Playlist> parsePlaylistsFromSearchResponse(
    Map<String, dynamic> data, {
    String? Function(String?)? artworkUrlMapper,
  }) {
    final mapper = artworkUrlMapper ?? _defaultThumbMapper;
    final tabs = data['contents']?['tabbedSearchResultsRenderer']?['tabs'] as List?;
    final secs = tabs?[0]?['tabRenderer']?['content']?['sectionListRenderer']?['contents'] as List?;
    if (secs == null) return const [];

    final playlists = <Playlist>[];
    final seenIds = <String>{};
    for (final sec in secs) {
      for (final key in const ['musicShelfRenderer', 'itemSectionRenderer']) {
        final items = sec[key]?['contents'] as List?;
        for (final itm in items ?? const []) {
          final r = itm['musicResponsiveListItemRenderer'] as Map<String, dynamic>?;
          if (r == null) continue;
          final nav = r['navigationEndpoint']?['browseEndpoint'] as Map<String, dynamic>?;
          final bId = nav?['browseId'] as String? ?? '';
          final pageType = nav?['browseEndpointContextSupportedConfigs']
                  ?['browseEndpointContextMusicConfig']?['pageType'] as String? ??
              '';
          if (!bId.startsWith('VL') &&
              !bId.startsWith('RDCLAK') &&
              pageType != 'MUSIC_PAGE_TYPE_PLAYLIST') {
            continue;
          }
          if (bId.isEmpty || !seenIds.add(bId)) continue;
          final cols = r['flexColumns'] as List? ?? const [];
          if (cols.isEmpty) continue;
          final title = (cols[0]?['musicResponsiveListItemFlexColumnRenderer']?['text']?['runs'] as List?)
                  ?.map((x) => x?['text'] ?? '')
                  .join('')
                  .trim() ??
              '';
          if (title.isEmpty) continue;
          String? owner;
          if (cols.length > 1) {
            final runs = cols[1]?['musicResponsiveListItemFlexColumnRenderer']?['text']?['runs'] as List? ?? const [];
            owner = runs.map((x) => x['text'] ?? '').join('').trim();
          }
          playlists.add(Playlist(
            id: bId,
            title: title,
            ownerName: owner,
            coverUrl: _extractLastThumb(r['thumbnail'] as Map<String, dynamic>?, mapper),
            sourceProviderId: 'youtube',
          ));
        }
      }
    }
    return playlists;
  }
}
