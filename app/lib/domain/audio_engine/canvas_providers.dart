import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

/// Motion / Animated Cover Artwork resolution result.
class MotionArtworkResult {
  final String videoUrl;
  final String? previewImageUrl;
  final String providerName;
  final bool isHls;
  final bool isVertical;

  const MotionArtworkResult({
    required this.videoUrl,
    this.previewImageUrl,
    required this.providerName,
    this.isHls = false,
    this.isVertical = false,
  });
}

/// Resolves live animated album cover arts and Canvas loops from public community
/// Canvas registries (supporting Spotify Canvas-compatible 9:16 MP4 loops) and
/// Apple Music catalog editorialVideo motion artwork.
/// All results (including misses) are cached in-memory with bounded LRU eviction
/// so scrolling and track switching stay zero-jank.
class MotionArtworkResolver {
  static final MotionArtworkResolver instance = MotionArtworkResolver._internal();
  MotionArtworkResolver._internal();

  final http.Client _http = http.Client();
  final Map<String, MotionArtworkResult?> _cache = {};
  final Map<String, Future<MotionArtworkResult?>> _inFlight = {};

  static String? _appleBearerToken;
  static DateTime? _appleTokenFetchedAt;
  static List<Map<String, dynamic>>? _communityCanvasItems;
  static DateTime? _communityFetchedAt;
  static String? _lastCustomFeedUrl;

  static const String _communityUrl = '';
  String? customCanvasFeedUrl;

  /// Optional test seam for validating community/Spotify Canvas matching offline.
  @visibleForTesting
  static void setCommunityItemsForTesting(List<Map<String, dynamic>>? items) {
    _communityCanvasItems = items;
    _communityFetchedAt = items == null ? null : DateTime.now();
  }

  Future<MotionArtworkResult?> resolve({
    required String title,
    required String artist,
    String? album,
    String? videoId,
  }) async {
    final normTitle = _cleanTitle(title);
    final normArtist = _cleanArtist(artist);
    if (normTitle.isEmpty || normArtist.isEmpty || normArtist == 'unknown artist') {
      return null;
    }

    final key = '$normTitle|$normArtist|${(album ?? "").toLowerCase().trim()}|${videoId ?? ""}';
    if (_cache.containsKey(key)) return _cache[key];

    if (_inFlight.containsKey(key)) {
      return _inFlight[key];
    }

    final future = _resolveInternal(
      normTitle: normTitle,
      normArtist: normArtist,
      album: album,
      videoId: videoId,
    );
    _inFlight[key] = future;

    try {
      final res = await future;
      if (_cache.length >= 160) {
        _cache.remove(_cache.keys.first);
      }
      _cache[key] = res;
      return res;
    } finally {
      _inFlight.remove(key);
    }
  }

  Future<MotionArtworkResult?> _resolveInternal({
    required String normTitle,
    required String normArtist,
    String? album,
    String? videoId,
  }) async {
    // 1. Community animated canvas registry (MP4 / HLS)
    final community = await _fetchCommunityCanvas(
      title: normTitle,
      artist: normArtist,
      album: album,
      videoId: videoId,
    );
    if (community != null) return community;

    // 2. Apple Music catalog editorialVideo (HLS .m3u8 supported natively on ExoPlayer & Media Foundation)
    final apple = await _fetchAppleMusicMotion(title: normTitle, artist: normArtist, album: album);
    if (apple != null) return apple;

    return null;
  }

  Future<MotionArtworkResult?> _fetchCommunityCanvas({
    required String title,
    required String artist,
    String? album,
    String? videoId,
  }) async {
    try {
      final now = DateTime.now();
      final customFeed = customCanvasFeedUrl?.trim();
      final feedUrl = (customFeed != null && customFeed.startsWith('http')) ? customFeed : _communityUrl;
      if (_communityCanvasItems == null ||
          _communityFetchedAt == null ||
          _lastCustomFeedUrl != customFeed ||
          now.difference(_communityFetchedAt!).inMinutes > 30) {
        final collected = <Map<String, dynamic>>[];
        final feedUrls = <String>{_communityUrl, if (feedUrl != _communityUrl) feedUrl};
        for (final srcUrl in feedUrls) {
          try {
            final resp = await _http.get(Uri.parse(srcUrl)).timeout(const Duration(seconds: 5));
            if (resp.statusCode == 200) {
              final decoded = jsonDecode(resp.body);
              final rawList = decoded is List
                  ? decoded
                  : (decoded is Map<String, dynamic> ? (decoded['items'] ?? decoded['canvases']) : null);
              if (rawList is List) {
                collected.addAll(
                  rawList.whereType<Map>().map((m) => Map<String, dynamic>.from(m)),
                );
              }
            }
          } catch (_) {}
        }
        if (collected.isNotEmpty) {
          _communityCanvasItems = collected;
          _communityFetchedAt = now;
          _lastCustomFeedUrl = customFeed;
        }
      }
      final items = _communityCanvasItems;
      if (items == null || items.isEmpty) return null;

      final cleanAlb = album != null ? _cleanTitle(album) : '';
      final spotifyId = (videoId != null && videoId.startsWith('spotify:'))
          ? videoId.substring('spotify:'.length)
          : videoId;
      for (final item in items) {
        final url = (item['url'] ?? item['canvasUrl'] ?? item['canvas_url'])?.toString() ?? '';
        if (!url.startsWith('http')) continue;
        final itemSpotifyId = (item['spotifyId'] ?? item['trackId'] ?? item['track_id'])?.toString();
        final idMatch = spotifyId != null &&
            spotifyId.isNotEmpty &&
            itemSpotifyId != null &&
            itemSpotifyId == spotifyId;
        final itemSong = _cleanTitle((item['song'] ?? item['title'] ?? '').toString());
        final itemArtist = _cleanArtist((item['artist'] ?? '').toString());
        final itemAlbum = _cleanTitle((item['album'] ?? '').toString());
        final artistOk = itemArtist.isNotEmpty &&
            (itemArtist == artist || itemArtist.contains(artist) || artist.contains(itemArtist));
        final songOk = itemSong.isNotEmpty && (itemSong == title || itemSong.contains(title) || title.contains(itemSong));
        final albumOk = cleanAlb.isNotEmpty && itemAlbum.isNotEmpty && itemAlbum == cleanAlb;
        if (idMatch || (artistOk && (songOk || albumOk))) {
          final isCanvasHost = url.contains('canvaz') || url.contains('scdn.co') || item['type']?.toString().toLowerCase() == 'canvas';
          final isVertical = item['isVertical'] == true || item['aspect']?.toString() == '9:16' || isCanvasHost;
          return MotionArtworkResult(
            videoUrl: url,
            previewImageUrl: item['preview']?.toString() ?? item['thumbnail']?.toString(),
            providerName: 'Motion Artwork',
            isHls: url.contains('.m3u8'),
            isVertical: isVertical,
          );
        }
      }
    } catch (_) {}
    return null;
  }

  Future<String?> _getAppleAnonymousToken() async {
    final now = DateTime.now();
    if (_appleBearerToken != null &&
        _appleTokenFetchedAt != null &&
        now.difference(_appleTokenFetchedAt!).inHours < 6) {
      return _appleBearerToken;
    }

    try {
      final browseResp = await _http.get(
        Uri.parse('https://music.apple.com/us/browse'),
        headers: const {
          'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/126.0.0.0 Safari/537.36',
        },
      ).timeout(const Duration(seconds: 6));
      if (browseResp.statusCode != 200) return null;

      final jsMatch = RegExp(r'/assets/index[^"\s]+\.js').firstMatch(browseResp.body);
      if (jsMatch == null) return null;

      final jsUrl = 'https://music.apple.com${jsMatch.group(0)}';
      final jsResp = await _http.get(Uri.parse(jsUrl)).timeout(const Duration(seconds: 6));
      if (jsResp.statusCode != 200) return null;

      final jwtMatch = RegExp(r'eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{20,}\.[A-Za-z0-9_-]{20,}')
          .firstMatch(jsResp.body);
      if (jwtMatch != null) {
        _appleBearerToken = jwtMatch.group(0);
        _appleTokenFetchedAt = now;
        return _appleBearerToken;
      }
    } catch (e) {
      debugPrint('[MotionArtwork] Apple Music token fetch note: $e');
    }
    return null;
  }

  Future<MotionArtworkResult?> _fetchAppleMusicMotion({
    required String title,
    required String artist,
    String? album,
  }) async {
    try {
      final token = await _getAppleAnonymousToken();
      if (token == null) return null;

      final term = (album != null && album.trim().isNotEmpty) ? '$album $artist' : '$title $artist';
      final uri = Uri.https('amp-api.music.apple.com', '/v1/catalog/us/search', {
        'term': term,
        'types': 'albums,songs',
        'limit': '5',
        'extend': 'editorialVideo',
      });

      final resp = await _http.get(uri, headers: {
        'Authorization': 'Bearer $token',
        'Origin': 'https://music.apple.com',
        'Referer': 'https://music.apple.com/',
        'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36',
      }).timeout(const Duration(seconds: 6));

      if (resp.statusCode != 200) return null;
      final json = jsonDecode(resp.body) as Map<String, dynamic>;
      final results = json['results'] as Map<String, dynamic>? ?? const {};

      for (final bucket in const ['albums', 'songs']) {
        final dataList = results[bucket]?['data'] as List<dynamic>? ?? const [];
        for (final item in dataList) {
          final attrs = (item as Map<String, dynamic>?)?['attributes'] as Map<String, dynamic>?;
          final edVideo = attrs?['editorialVideo'] as Map<String, dynamic>?;
          if (edVideo == null) continue;

          for (final motionKey in const ['motionDetailTall', 'motionDetailSquare', 'motionSquareVideo1x1']) {
            final variant = edVideo[motionKey] as Map<String, dynamic>?;
            final videoUrl = variant?['video']?.toString();
            if (videoUrl != null && videoUrl.isNotEmpty) {
              return MotionArtworkResult(
                videoUrl: videoUrl,
                providerName: 'Apple Motion Art',
                isHls: videoUrl.contains('.m3u8'),
                isVertical: motionKey == 'motionDetailTall',
              );
            }
          }
        }
      }
    } catch (e) {
      debugPrint('[MotionArtwork] Apple Motion lookup note: $e');
    }
    return null;
  }

  static String _cleanTitle(String raw) => raw
      .toLowerCase()
      .replaceAll(RegExp(r'\s*[\(\[].*?[\)\]]'), '')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  static String _cleanArtist(String raw) => raw
      .toLowerCase()
      .split(RegExp(r'[,&]|feat\.|ft\.'))
      .first
      .trim();

  void clearCache() => _cache.clear();
}
