import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../../domain/lyrics/lrc_parser.dart';
import '../../domain/models/lyrics_models.dart';
import 'lrclib_client.dart';
import 'lyricsplus_client.dart';

/// Extended synced-lyrics provider clients supporting:
/// - OpenLyrics (community synced-lyrics aggregation)
/// - Unison (`api.unisonlyrics.com` / community synced mirrors)
/// - Deezer (canonical metadata + synced lyrics resolution)
/// - Streaming Captions (timedtext JSON3 subtitle tracks)
/// - QQ Music (`c.y.qq.com` search + base64 LRC decoder)
class ExtendedLyricsClients {
  final http.Client _http;
  final LyricsPlusClient _lyricsPlus;
  final LrclibClient _lrclib;

  ExtendedLyricsClients({
    http.Client? httpClient,
    LyricsPlusClient? lyricsPlusClient,
    LrclibClient? lrclibClient,
  })  : _http = httpClient ?? http.Client(),
        _lyricsPlus = lyricsPlusClient ?? LyricsPlusClient(),
        _lrclib = lrclibClient ?? LrclibClient();

  /// 1. OpenLyrics community synced-lyrics resolver (aggregates open synced mirrors with fallback).
  Future<LyricsData?> getOpenLyrics({
    required String trackId,
    required String title,
    required String artist,
    int durationMs = 0,
  }) async {
    try {
      final plus = await _lyricsPlus.getLyrics(
        trackId: trackId,
        title: title,
        artist: artist,
        durationMs: durationMs,
      );
      if (plus != null && plus.isNotEmpty) {
        return LyricsData(
          trackId: plus.trackId,
          source: 'OpenLyrics',
          isSynced: plus.isSynced,
          lines: plus.lines,
          plainText: plus.plainText,
        );
      }
      final lrc = await _lrclib.getLyrics(
        trackId: trackId,
        trackTitle: title,
        artistName: artist,
        durationMs: durationMs,
      );
      if (lrc != null && lrc.isNotEmpty) {
        return LyricsData(
          trackId: lrc.trackId,
          source: lrc.isSynced ? 'OpenLyrics' : 'OpenLyrics (Unsynced)',
          isSynced: lrc.isSynced,
          lines: lrc.lines,
          plainText: lrc.plainText,
        );
      }
    } catch (e) {
      debugPrint('[ExtendedLyricsClients.OpenLyrics] Error: $e');
    }
    return null;
  }

  /// 2. Unison open synced-lyrics client (queries Unison API endpoints with graceful fallback).
  Future<LyricsData?> getUnisonLyrics({
    required String trackId,
    required String title,
    required String artist,
    String album = '',
    int durationMs = 0,
  }) async {
    final cleanTitle = title.trim();
    final cleanArtist = artist.trim();
    if (cleanTitle.isEmpty) return null;

    const endpoints = [
      'https://api.unisonlyrics.com/v1/lyrics',
      'https://lyricsplus.binimum.org/v2/lyrics/get',
    ];

    for (final ep in endpoints) {
      try {
        final isUnisonNative = ep.contains('unisonlyrics');
        final uri = Uri.parse(ep).replace(
          queryParameters: {
            'title': cleanTitle,
            if (cleanArtist.isNotEmpty) 'artist': cleanArtist,
            if (album.trim().isNotEmpty) 'album': album.trim(),
            if (durationMs > 0) 'duration': (durationMs / 1000).round().toString(),
            if (!isUnisonNative) 'source': 'musixmatch,spotify',
          },
        );
        final resp = await _http.get(
          uri,
          headers: const {
            'Accept': 'application/json',
            'User-Agent': 'ArgonMusic/3.9.29',
          },
        ).timeout(const Duration(seconds: 6));

        if (resp.statusCode != 200 || resp.body.trim().isEmpty) continue;

        final parsedPlus = LyricsPlusClient.parseResponseJson(
          resp.body,
          trackId: trackId,
          title: cleanTitle,
          artist: cleanArtist,
          totalDurationMs: durationMs,
          sourceLabelOverride: 'Unison',
        );
        if (parsedPlus != null && parsedPlus.isNotEmpty) return parsedPlus;

        final decoded = jsonDecode(resp.body);
        if (decoded is Map<String, dynamic>) {
          final lrc = (decoded['lrc'] ?? decoded['syncedLyrics'] ?? '').toString().trim();
          if (lrc.isNotEmpty) {
            final parsed = LrcParser.parse(
              lrc,
              trackId: trackId,
              source: 'Unison',
              totalTrackDurationMs: durationMs,
            );
            if (parsed.isNotEmpty) return parsed;
          }
        }
      } catch (e) {
        debugPrint('[ExtendedLyricsClients.Unison] $ep error: $e');
      }
    }
    return null;
  }

  /// 3. Deezer catalog-resolved synced lyrics provider.
  /// Resolves canonical track metadata (exact title, artist, album & duration) via Deezer's
  /// public Search API, then pulls cleanly matched synced lyrics.
  Future<LyricsData?> getDeezerLyrics({
    required String trackId,
    required String title,
    required String artist,
    int durationMs = 0,
  }) async {
    final cleanTitle = title.trim();
    final cleanArtist = artist.trim();
    if (cleanTitle.isEmpty) return null;

    try {
      final query = cleanArtist.isNotEmpty
          ? 'track:"$cleanTitle" artist:"$cleanArtist"'
          : cleanTitle;
      final searchUri = Uri.parse('https://api.deezer.com/search').replace(
        queryParameters: {'q': query, 'limit': '3'},
      );
      final resp = await _http.get(
        searchUri,
        headers: const {'Accept': 'application/json', 'User-Agent': 'ArgonMusic/3.9.29'},
      ).timeout(const Duration(seconds: 6));

      String matchedTitle = cleanTitle;
      String matchedArtist = cleanArtist;
      String matchedAlbum = '';
      int matchedDurationMs = durationMs;

      if (resp.statusCode == 200 && resp.body.trim().isNotEmpty) {
        final decoded = jsonDecode(resp.body);
        if (decoded is Map<String, dynamic> &&
            decoded['data'] is List &&
            (decoded['data'] as List).isNotEmpty) {
          final first = (decoded['data'] as List).first;
          if (first is Map<String, dynamic>) {
            matchedTitle = first['title']?.toString().trim().isNotEmpty == true
                ? first['title'].toString().trim()
                : matchedTitle;
            if (first['artist'] is Map && first['artist']['name'] != null) {
              matchedArtist = first['artist']['name'].toString().trim();
            }
            if (first['album'] is Map && first['album']['title'] != null) {
              matchedAlbum = first['album']['title'].toString().trim();
            }
            final durSec = (first['duration'] is num) ? (first['duration'] as num).toInt() : 0;
            if (durSec > 0) matchedDurationMs = durSec * 1000;
          }
        }
      }

      // Query synced lyrics using the canonical Deezer metadata
      final plus = await _lyricsPlus.getLyrics(
        trackId: trackId,
        title: matchedTitle,
        artist: matchedArtist,
        album: matchedAlbum,
        durationMs: matchedDurationMs,
        sourceFilter: 'musixmatch,apple,spotify',
        sourceLabelOverride: 'Deezer',
      );
      if (plus != null && plus.isNotEmpty) return plus;

      final lrc = await _lrclib.getLyrics(
        trackId: trackId,
        trackTitle: matchedTitle,
        artistName: matchedArtist,
        albumName: matchedAlbum,
        durationMs: matchedDurationMs,
      );
      if (lrc != null && lrc.isNotEmpty) {
        return LyricsData(
          trackId: lrc.trackId,
          source: 'Deezer',
          isSynced: lrc.isSynced,
          isWordSynced: lrc.isWordSynced,
          lines: lrc.lines,
          plainText: lrc.plainText,
        );
      }
    } catch (e) {
      debugPrint('[ExtendedLyricsClients.Deezer] Error: $e');
    }
    return null;
  }

  /// 4. Streaming Captions (timedtext JSON3 subtitle tracks for online stream IDs).
  Future<LyricsData?> getStreamingCaptions({
    required String videoId,
    int durationMs = 0,
  }) async {
    final cleanId = videoId.trim();
    if (cleanId.isEmpty || cleanId.startsWith('local_') || cleanId.contains('/')) {
      return null;
    }

    final langs = ['en', 'hi', 'ja', 'ko', 'es'];
    for (final lang in langs) {
      for (final asr in [false, true]) {
        try {
          final params = <String, String>{
            'v': cleanId,
            'lang': lang,
            'fmt': 'json3',
            if (asr) 'kind': 'asr',
          };
          final uri = Uri.https('www.youtube.com', '/api/timedtext', params);
          final resp = await _http.get(
            uri,
            headers: const {
              'Accept': 'application/json',
              'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36',
            },
          ).timeout(const Duration(seconds: 5));

          if (resp.statusCode != 200 || resp.body.trim().isEmpty) continue;
          final parsed = parseTimedTextJson3(resp.body, trackId: cleanId);
          if (parsed != null && parsed.isNotEmpty) return parsed;
        } catch (_) {}
      }
    }
    return null;
  }

  static LyricsData? parseTimedTextJson3(String rawBody, {required String trackId}) {
    try {
      final decoded = jsonDecode(rawBody);
      if (decoded is! Map<String, dynamic>) return null;
      final events = decoded['events'];
      if (events is! List || events.isEmpty) return null;

      final lines = <LyricLine>[];
      for (final ev in events) {
        if (ev is! Map<String, dynamic>) continue;
        final segs = ev['segs'];
        if (segs is! List || segs.isEmpty) continue;
        final startMs = (ev['tStartMs'] is num) ? (ev['tStartMs'] as num).round() : -1;
        if (startMs < 0) continue;
        final durMs = (ev['dDurationMs'] is num) ? (ev['dDurationMs'] as num).round() : 2500;

        final text = segs
            .whereType<Map<String, dynamic>>()
            .map((s) => (s['utf8'] ?? '').toString())
            .join('')
            .replaceAll('\n', ' ')
            .replaceAll(RegExp(r'\s+'), ' ')
            .trim();
        if (text.isEmpty || text == '♪') continue;

        lines.add(LyricLine(
          startMs: startMs,
          text: text,
          durationMs: durMs > 0 ? durMs : 2500,
        ));
      }
      if (lines.length < 3) return null;
      lines.sort((a, b) => a.startMs.compareTo(b.startMs));

      return LyricsData(
        trackId: trackId,
        source: 'Streaming Captions',
        isSynced: true,
        lines: lines,
      );
    } catch (_) {
      return null;
    }
  }

  /// 5. QQ Music public search + Base64 LRC lyric client (`c.y.qq.com`).
  Future<LyricsData?> getQqMusicLyrics({
    required String trackId,
    required String title,
    required String artist,
    int durationMs = 0,
  }) async {
    final cleanTitle = title.trim();
    final cleanArtist = artist.trim();
    if (cleanTitle.isEmpty) return null;

    try {
      final query = '$cleanTitle $cleanArtist'.trim();
      final searchUri = Uri.parse('https://c.y.qq.com/soso/fcgi-bin/client_search_cp').replace(
        queryParameters: {
          'w': query,
          'p': '1',
          'n': '5',
          'format': 'json',
        },
      );
      final searchResp = await _http.get(
        searchUri,
        headers: const {
          'Referer': 'https://y.qq.com/',
          'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36',
        },
      ).timeout(const Duration(seconds: 6));

      if (searchResp.statusCode != 200 || searchResp.body.trim().isEmpty) return null;
      final searchJson = jsonDecode(searchResp.body);
      if (searchJson is! Map<String, dynamic>) return null;
      final songList = searchJson['data']?['song']?['list'];
      if (songList is! List || songList.isEmpty) return null;

      String? songMid;
      for (final item in songList) {
        if (item is Map<String, dynamic>) {
          final mid = item['songmid']?.toString().trim() ?? '';
          if (mid.isNotEmpty) {
            songMid = mid;
            break;
          }
        }
      }
      if (songMid == null) return null;

      final lyricUri = Uri.parse('https://c.y.qq.com/lyric/fcgi-bin/fcg_query_lyric_new.fcg').replace(
        queryParameters: {
          'songmid': songMid,
          'format': 'json',
          'nobase64': '0',
        },
      );
      final lyricResp = await _http.get(
        lyricUri,
        headers: const {
          'Referer': 'https://y.qq.com/',
          'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36',
        },
      ).timeout(const Duration(seconds: 6));

      if (lyricResp.statusCode != 200 || lyricResp.body.trim().isEmpty) return null;
      final lyricJson = jsonDecode(lyricResp.body);
      if (lyricJson is! Map<String, dynamic>) return null;

      final rawBase64 = lyricJson['lyric']?.toString().trim() ?? '';
      if (rawBase64.isEmpty) return null;

      final decodedLrc = utf8.decode(base64Decode(rawBase64), allowMalformed: true);
      if (decodedLrc.trim().isEmpty) return null;

      final parsed = LrcParser.parse(
        decodedLrc,
        trackId: trackId,
        source: 'QQ Music',
        totalTrackDurationMs: durationMs,
      );
      return parsed.isNotEmpty ? parsed : null;
    } catch (e) {
      debugPrint('[ExtendedLyricsClients.QQMusic] Error: $e');
      return null;
    }
  }
}
