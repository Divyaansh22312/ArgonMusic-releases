import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../../domain/lyrics/lrc_parser.dart';
import '../../domain/models/lyrics_models.dart';
import 'lrclib_client.dart';

class NetEaseLyricsClient {
  static const String searchUrl = 'https://music.163.com/api/search/get/web';
  static const String lyricUrl = 'https://music.163.com/api/song/lyric';

  final http.Client _client;
  final Map<String, LyricsData> _cache = {};

  NetEaseLyricsClient({http.Client? client}) : _client = client ?? http.Client();

  Future<LyricsData?> getLyrics({
    required String trackId,
    required String trackTitle,
    required String artistName,
    int? durationMs,
  }) async {
    final cacheKey = '$trackTitle::$artistName';
    if (_cache.containsKey(cacheKey)) {
      return _cache[cacheKey];
    }

    final effectiveTitle = LrclibClient.cleanTrackTitle(trackTitle);
    final query = (artistName.isNotEmpty && artistName.toLowerCase() != 'unknown artist')
        ? '$effectiveTitle $artistName'
        : effectiveTitle;

    try {
      final searchUri = Uri.parse(searchUrl).replace(queryParameters: {
        's': query,
        'type': '1',
        'offset': '0',
        'total': 'true',
        'limit': '1',
      });

      final searchRes = await _client.get(
        searchUri,
        headers: {
          'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36',
          'Referer': 'https://music.163.com/',
        },
      ).timeout(const Duration(seconds: 4));

      if (searchRes.statusCode != 200) return null;

      final decoded = jsonDecode(searchRes.body);
      if (decoded is! Map<String, dynamic>) return null;
      final result = decoded['result'];
      if (result is! Map<String, dynamic>) return null;
      final songs = result['songs'] as List?;
      if (songs == null || songs.isEmpty) return null;

      final firstSong = songs.first;
      if (firstSong is! Map) return null;
      final songId = firstSong['id']?.toString();
      if (songId == null || songId.isEmpty) return null;

      final lyricUri = Uri.parse(lyricUrl).replace(queryParameters: {
        'os': 'pc',
        'id': songId,
        'lv': '-1',
        'kv': '-1',
        'tv': '-1',
      });

      final lyricRes = await _client.get(
        lyricUri,
        headers: {
          'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36',
          'Referer': 'https://music.163.com/',
        },
      ).timeout(const Duration(seconds: 4));

      if (lyricRes.statusCode != 200) return null;

      final lyricJson = jsonDecode(lyricRes.body) as Map<String, dynamic>;
      final rawLrc = lyricJson['lrc']?['lyric'] as String?;
      if (rawLrc == null || rawLrc.trim().isEmpty) return null;

      final parsed = LrcParser.parse(
        rawLrc,
        trackId: trackId,
        source: 'NetEase',
        totalTrackDurationMs: durationMs,
      );

      if (parsed.isNotEmpty) {
        _cache[cacheKey] = parsed;
        return parsed;
      }
    } catch (e) {
      debugPrint('[NetEaseLyricsClient] Error fetching lyrics for "$query": $e');
    }
    return null;
  }
}
