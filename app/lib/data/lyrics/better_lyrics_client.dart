import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../../domain/models/lyrics_models.dart';
import '../../domain/lyrics/lrc_parser.dart';

/// High-precision Lyrics Client fetching word/syllable-synced TTML from BetterLyrics
/// and high-precision duration-scored results from KuGou / fallback endpoints.
class BetterLyricsClient {
  static const String _betterLyricsUrl = 'https://lyrics-api.boidu.dev/getLyrics';
  static const String _kugouSearchUrl = 'https://lyrics.kugou.com/search';
  static const String _kugouDownloadUrl = 'https://lyrics.kugou.com/download';

  final http.Client _httpClient;

  BetterLyricsClient({http.Client? httpClient})
      : _httpClient = httpClient ?? http.Client();

  /// Fetches word-level / syllable-level or precise synced lyrics from BetterLyrics (TTML).
  Future<LyricsData?> getBetterLyrics({
    required String trackId,
    required String title,
    required String artist,
    String? album,
    int? durationMs,
  }) async {
    final cleanTitle = _normalizeQuery(title);
    final cleanArtist = _normalizeQuery(artist);
    if (cleanTitle.isEmpty) return null;

    try {
      final durationSec = durationMs != null && durationMs > 0
          ? (durationMs / 1000).round().toString()
          : '';
      final params = <String, String>{
        's': cleanTitle,
        'a': cleanArtist,
        if (album != null && album.trim().isNotEmpty) 'al': album.trim(),
        if (durationSec.isNotEmpty) 'd': durationSec,
      };
      final uri = Uri.parse(_betterLyricsUrl).replace(queryParameters: params);
      final resp = await _httpClient.get(
        uri,
        headers: const {
          'Accept': 'application/json',
          'User-Agent': 'ArgonMusic/3.0',
        },
      ).timeout(const Duration(seconds: 7));

      if (resp.statusCode == 200) {
        final decoded = jsonDecode(utf8.decode(resp.bodyBytes));
        if (decoded is Map<String, dynamic>) {
          final ttml = decoded['ttml']?.toString();
          if (ttml != null && ttml.contains('<p')) {
            final parsed = parseTtml(
              ttml,
              trackId: trackId,
              source: 'BetterLyrics (Word-Synced)',
              totalTrackDurationMs: durationMs,
            );
            if (parsed != null && parsed.lines.isNotEmpty) {
              return parsed;
            }
          }
          final lrc = decoded['lrc']?.toString() ?? decoded['syncedLyrics']?.toString();
          if (lrc != null && lrc.trim().isNotEmpty) {
            return LrcParser.parse(
              lrc,
              trackId: trackId,
              source: 'BetterLyrics (Synced)',
              totalTrackDurationMs: durationMs,
            );
          }
        }
      }
    } catch (e) {
      debugPrint('[BetterLyricsClient] BetterLyrics error: $e');
    }

    return null;
  }

  /// Fetches duration-verified synced lyrics from KuGou as a high-precision backup.
  Future<LyricsData?> getKugouLyrics({
    required String trackId,
    required String title,
    required String artist,
    int? durationMs,
  }) async {
    final cleanTitle = _normalizeQuery(title);
    final cleanArtist = _normalizeQuery(artist);
    if (cleanTitle.isEmpty) return null;

    try {
      final keyword = cleanArtist.isNotEmpty ? '$cleanArtist - $cleanTitle' : cleanTitle;
      final searchUri = Uri.parse(_kugouSearchUrl).replace(queryParameters: {
        'ver': '1',
        'man': 'yes',
        'client': 'mobi',
        'keyword': keyword,
        if (durationMs != null && durationMs > 0) 'duration': '$durationMs',
        'hash': '',
      });

      final searchResp = await _httpClient.get(
        searchUri,
        headers: const {'User-Agent': 'ArgonMusic/3.0'},
      ).timeout(const Duration(seconds: 6));
      if (searchResp.statusCode != 200) return null;

      final searchJson = jsonDecode(utf8.decode(searchResp.bodyBytes));
      final candidates = searchJson is Map<String, dynamic>
          ? (searchJson['candidates'] as List<dynamic>? ?? const [])
          : const [];
      if (candidates.isEmpty) return null;

      Map<String, dynamic>? best;
      int bestScore = -1000;
      for (final raw in candidates) {
        if (raw is! Map<String, dynamic>) continue;
        final cDuration = (raw['duration'] as num?)?.toInt() ?? 0;
        final cTitle = (raw['song'] ?? '').toString().toLowerCase();
        final cSinger = (raw['singer'] ?? '').toString().toLowerCase();

        int score = (raw['score'] as num?)?.toInt() ?? 0;
        if (cTitle == cleanTitle.toLowerCase()) score += 40;
        if (cleanArtist.isNotEmpty && cSinger.contains(cleanArtist.toLowerCase())) {
          score += 30;
        }
        if (durationMs != null && durationMs > 0 && cDuration > 0) {
          final diffSec = ((cDuration - durationMs).abs() / 1000).round();
          if (diffSec <= 2) {
            score += 35;
          } else if (diffSec <= 6) {
            score += 15;
          } else if (diffSec > 15) {
            score -= 50;
          }
        }
        if (score > bestScore) {
          bestScore = score;
          best = raw;
        }
      }

      if (best == null || bestScore < 10) return null;
      final id = best['id']?.toString();
      final accesskey = best['accesskey']?.toString();
      if (id == null || accesskey == null) return null;

      final dlUri = Uri.parse(_kugouDownloadUrl).replace(queryParameters: {
        'ver': '1',
        'client': 'pc',
        'id': id,
        'accesskey': accesskey,
        'fmt': 'lrc',
        'charset': 'utf8',
      });
      final dlResp = await _httpClient.get(dlUri).timeout(const Duration(seconds: 6));
      if (dlResp.statusCode != 200) return null;

      final dlJson = jsonDecode(utf8.decode(dlResp.bodyBytes));
      final b64 = dlJson is Map<String, dynamic> ? dlJson['content']?.toString() : null;
      if (b64 == null || b64.isEmpty) return null;

      final lrc = utf8.decode(base64Decode(b64), allowMalformed: true);
      if (lrc.trim().isEmpty) return null;

      return LrcParser.parse(
        lrc,
        trackId: trackId,
        source: 'KuGou (Precision LRC)',
        totalTrackDurationMs: durationMs,
      );
    } catch (e) {
      debugPrint('[BetterLyricsClient] KuGou error: $e');
      return null;
    }
  }

  /// Parses TTML XML (`<p begin="..." end="...">` and optional `<span begin="..." end="...">`)
  /// into structured word-synced [LyricsData].
  static LyricsData? parseTtml(
    String ttml, {
    required String trackId,
    String source = 'BetterLyrics (Word-Synced)',
    int? totalTrackDurationMs,
  }) {
    final pRegex = RegExp(
      r'<p\b([^>]*)>([\s\S]*?)</p>',
      caseSensitive: false,
    );
    final spanRegex = RegExp(
      r'<span\b([^>]*)>([\s\S]*?)</span>',
      caseSensitive: false,
    );
    final beginAttrRegex = RegExp(r'\bbegin="([^"]+)"', caseSensitive: false);
    final endAttrRegex = RegExp(r'\bend="([^"]+)"', caseSensitive: false);

    final List<LyricLine> lines = [];
    bool anyWordSync = false;

    for (final pMatch in pRegex.allMatches(ttml)) {
      final attrs = pMatch.group(1) ?? '';
      final inner = pMatch.group(2) ?? '';
      final pBeginStr = beginAttrRegex.firstMatch(attrs)?.group(1);
      final pEndStr = endAttrRegex.firstMatch(attrs)?.group(1);
      final pStartMs = _parseTtmlTimestamp(pBeginStr);
      if (pStartMs == null) continue;
      final pEndMs = _parseTtmlTimestamp(pEndStr);

      final List<LyricWord> words = [];
      for (final sMatch in spanRegex.allMatches(inner)) {
        final sAttrs = sMatch.group(1) ?? '';
        final rawWord = _decodeXmlEntities(_stripTags(sMatch.group(2) ?? '')).trim();
        if (rawWord.isEmpty) continue;
        final wStart = _parseTtmlTimestamp(beginAttrRegex.firstMatch(sAttrs)?.group(1));
        final wEnd = _parseTtmlTimestamp(endAttrRegex.firstMatch(sAttrs)?.group(1));
        if (wStart != null) {
          final dur = wEnd != null && wEnd >= wStart ? wEnd - wStart : 250;
          words.add(LyricWord(text: rawWord, startMs: wStart, durationMs: dur));
          anyWordSync = true;
        }
      }

      final cleanText = words.isNotEmpty
          ? words.map((w) => w.text).join(' ')
          : _decodeXmlEntities(_stripTags(inner)).replaceAll(RegExp(r'\s+'), ' ').trim();
      if (cleanText.isEmpty) continue;

      lines.add(LyricLine(
        startMs: pStartMs,
        durationMs: (pEndMs != null && pEndMs >= pStartMs) ? pEndMs - pStartMs : 0,
        text: cleanText,
        words: words,
      ));
    }

    if (lines.isEmpty) return null;
    lines.sort((a, b) => a.startMs.compareTo(b.startMs));

    // Fill missing line durations up to next line or track end.
    for (int i = 0; i < lines.length; i++) {
      if (lines[i].durationMs == 0) {
        final nextStart = i + 1 < lines.length
            ? lines[i + 1].startMs
            : (totalTrackDurationMs ?? (lines[i].startMs + 4000));
        final dur = (nextStart - lines[i].startMs).clamp(0, 60000);
        lines[i] = lines[i].copyWith(durationMs: dur);
      }
    }

    return LyricsData(
      trackId: trackId,
      source: source,
      isSynced: true,
      isWordSynced: anyWordSync,
      lines: lines,
      plainText: lines.map((l) => l.text).join('\n'),
    );
  }

  static int? _parseTtmlTimestamp(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    final trimmed = raw.trim();
    if (trimmed.endsWith('s')) {
      final secs = double.tryParse(trimmed.substring(0, trimmed.length - 1));
      return secs == null ? null : (secs * 1000).round();
    }
    if (trimmed.contains(':')) {
      final parts = trimmed.split(':');
      if (parts.length == 2) {
        final min = int.tryParse(parts[0]) ?? 0;
        final sec = double.tryParse(parts[1]) ?? 0.0;
        return ((min * 60 + sec) * 1000).round();
      } else if (parts.length == 3) {
        final hr = int.tryParse(parts[0]) ?? 0;
        final min = int.tryParse(parts[1]) ?? 0;
        final sec = double.tryParse(parts[2]) ?? 0.0;
        return ((hr * 3600 + min * 60 + sec) * 1000).round();
      }
    }
    final secVal = double.tryParse(trimmed);
    return secVal != null ? (secVal * 1000).round() : null;
  }

  static String _stripTags(String s) => s.replaceAll(RegExp(r'<[^>]+>'), ' ');

  static String _decodeXmlEntities(String s) => s
      .replaceAll('&amp;', '&')
      .replaceAll('&apos;', "'")
      .replaceAll('&#39;', "'")
      .replaceAll('&quot;', '"')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>');

  static String _normalizeQuery(String input) {
    return input
        .replaceAll(RegExp(r'\s*\((Official|Audio|Video|Lyrics?|Visuali[sz]er)[^)]*\)', caseSensitive: false), '')
        .replaceAll(RegExp(r'\s*\[(Official|Audio|Video|Lyrics?|Visuali[sz]er)[^\]]*\]', caseSensitive: false), '')
        .replaceAll(RegExp(r'\s*(feat\.|ft\.)\s+.*$', caseSensitive: false), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }
}
