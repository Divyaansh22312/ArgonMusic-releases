import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../../../domain/models/lyrics_models.dart';
import 'lrclib_client.dart';

/// Client for lrc.red open timed lyrics and metadata service.
/// Provides synchronized line-level and word-level TTML/LRC lyrics.
class LrcRedClient {
  static const String baseUrl = 'https://lrc.red';
  static const String userAgent = 'ArgonMusic/2.14.0 (https://argonmusic.vercel.app; support@argonmusic.app)';

  final http.Client _client;

  LrcRedClient({http.Client? client}) : _client = client ?? http.Client();

  /// Fetches synchronized lyrics from lrc.red using track metadata.
  Future<LyricsData?> getLyrics({
    required String trackId,
    required String trackTitle,
    required String artistName,
    String? albumName,
    int? durationMs,
  }) async {
    try {
      final cleanTitle = LrclibClient.cleanTrackTitle(trackTitle);
      final query = '$cleanTitle $artistName'.trim();
      if (query.isEmpty) return null;

      final searchUri = Uri.parse('$baseUrl/search.json?q=${Uri.encodeComponent(query)}');
      final searchResp = await _client.get(
        searchUri,
        headers: {
          'User-Agent': userAgent,
          'Accept': 'application/json',
        },
      ).timeout(const Duration(seconds: 4));

      if (searchResp.statusCode != 200) {
        return null;
      }

      final searchData = jsonDecode(searchResp.body) as Map<String, dynamic>;
      final hits = searchData['hits'] as List<dynamic>?;
      if (hits == null || hits.isEmpty) {
        return null;
      }

      // Best hit selection based on duration closeness or title similarity
      Map<String, dynamic>? bestHit;
      if (durationMs != null && durationMs > 0) {
        final targetSec = durationMs / 1000.0;
        double minDelta = double.infinity;
        for (final hit in hits) {
          final h = hit as Map<String, dynamic>;
          final hitDur = (h['duration'] as num?)?.toDouble() ?? 0.0;
          if (hitDur > 0) {
            final delta = (hitDur - targetSec).abs();
            if (delta < minDelta && delta <= 12.0) {
              minDelta = delta;
              bestHit = h;
            }
          }
        }
      }
      bestHit ??= hits.first as Map<String, dynamic>;

      final isrc = bestHit['isrc'] as String?;
      if (isrc == null || isrc.isEmpty) {
        return null;
      }

      // Fetch TTML lyrics
      final ttmlUri = Uri.parse('$baseUrl/s/$isrc.ttml');
      final ttmlResp = await _client.get(
        ttmlUri,
        headers: {
          'User-Agent': userAgent,
          'Accept': 'application/xml, text/xml, */*',
        },
      ).timeout(const Duration(seconds: 4));

      if (ttmlResp.statusCode == 200 && ttmlResp.body.isNotEmpty) {
        final parsed = parseTtml(ttmlResp.body, trackId: trackId);
        if (parsed != null && parsed.lines.isNotEmpty) {
          return parsed;
        }
      }

      // Fallback: Check JSON metadata endpoint
      final jsonUri = Uri.parse('$baseUrl/s/$isrc.json');
      final jsonResp = await _client.get(
        jsonUri,
        headers: {'User-Agent': userAgent, 'Accept': 'application/json'},
      ).timeout(const Duration(seconds: 3));

      if (jsonResp.statusCode == 200) {
        final trackJson = jsonDecode(jsonResp.body) as Map<String, dynamic>;
        final ttmlUrl = trackJson['files']?['ttml'] as String?;
        if (ttmlUrl != null && ttmlUrl.isNotEmpty) {
          final directResp = await _client.get(
            Uri.parse(ttmlUrl),
            headers: {'User-Agent': userAgent},
          ).timeout(const Duration(seconds: 4));
          if (directResp.statusCode == 200) {
            return parseTtml(directResp.body, trackId: trackId);
          }
        }
      }
    } catch (e) {
      debugPrint('[LrcRedClient] Fetch error for $trackTitle: $e');
    }
    return null;
  }

  /// Parses TTML (Timed Text Markup Language) into structured [LyricsData].
  static LyricsData? parseTtml(String xmlContent, {required String trackId}) {
    try {
      final List<LyricLine> lines = [];
      // Regex matching <p begin="00:06.990" end="00:09.500">...</p>
      final pRegex = RegExp(
        r'<p\b[^>]*begin="([^"]+)"(?:[^>]*end="([^"]+)")?[^>]*>(.*?)</p>',
        dotAll: true,
        caseSensitive: false,
      );
      // Regex matching <span begin="00:06.990" end="00:07.250">Word</span>
      final spanRegex = RegExp(
        r'<span\b[^>]*begin="([^"]+)"(?:[^>]*end="([^"]+)")?[^>]*>(.*?)</span>',
        dotAll: true,
        caseSensitive: false,
      );

      final pMatches = pRegex.allMatches(xmlContent);
      int lastEndMs = 0;

      for (final match in pMatches) {
        final beginStr = match.group(1);
        final endStr = match.group(2);
        final innerContent = match.group(3) ?? '';

        if (beginStr == null) continue;
        final startMs = parseTimestamp(beginStr);
        final endMs = endStr != null ? parseTimestamp(endStr) : null;
        int durationMs = endMs != null ? (endMs - startMs).clamp(500, 30000) : 3500;

        // Parse word-level spans
        final List<LyricWord> words = [];
        final spanMatches = spanRegex.allMatches(innerContent);
        for (final sm in spanMatches) {
          final wBeginStr = sm.group(1);
          final wEndStr = sm.group(2);
          final wordRaw = sm.group(3) ?? '';
          final wordText = _cleanXmlEntities(wordRaw.replaceAll(RegExp(r'<[^>]*>'), ''));
          if (wordText.trim().isEmpty) continue;

          if (wBeginStr != null) {
            final wStart = parseTimestamp(wBeginStr);
            final wEnd = wEndStr != null ? parseTimestamp(wEndStr) : wStart + 300;
            words.add(LyricWord(
              text: wordText,
              startMs: wStart,
              durationMs: (wEnd - wStart).clamp(50, 8000),
            ));
          }
        }

        // Full line text without tags
        final cleanLineText = _cleanXmlEntities(
          innerContent.replaceAll(RegExp(r'<[^>]*>'), '').replaceAll(RegExp(r'\s+'), ' ').trim(),
        );

        if (cleanLineText.isNotEmpty || words.isNotEmpty) {
          // If break between lines is > 8 seconds, insert instrumental break
          if (lines.isNotEmpty && startMs - lastEndMs > 8000) {
            lines.add(LyricLine(
              text: '',
              startMs: lastEndMs + 500,
              durationMs: (startMs - lastEndMs - 1000).clamp(2000, 60000),
              isInstrumentalBreak: true,
            ));
          }

          lines.add(LyricLine(
            text: cleanLineText,
            startMs: startMs,
            durationMs: durationMs,
            words: words,
          ));

          lastEndMs = startMs + durationMs;
        }
      }

      if (lines.isEmpty) return null;

      return LyricsData(
        trackId: trackId,
        source: 'lrc.red (Word-Synced)',
        isSynced: true,
        lines: lines,
      );
    } catch (e) {
      debugPrint('[LrcRedClient] XML parse error: $e');
      return null;
    }
  }

  /// Parses timestamps like "00:06.990", "01:23.45", "00:01:23.456", or "83.5" to milliseconds.
  static int parseTimestamp(String timeStr) {
    try {
      final trimmed = timeStr.trim();
      final parts = trimmed.split(':');
      if (parts.length == 3) {
        // HH:MM:SS.mmm
        final h = int.tryParse(parts[0]) ?? 0;
        final m = int.tryParse(parts[1]) ?? 0;
        final s = double.tryParse(parts[2]) ?? 0.0;
        return ((h * 3600 + m * 60 + s) * 1000).round();
      } else if (parts.length == 2) {
        // MM:SS.mmm
        final m = int.tryParse(parts[0]) ?? 0;
        final s = double.tryParse(parts[1]) ?? 0.0;
        return ((m * 60 + s) * 1000).round();
      } else if (parts.length == 1) {
        // SS.mmm
        final s = double.tryParse(parts[0]) ?? 0.0;
        return (s * 1000).round();
      }
    } catch (_) {}
    return 0;
  }

  static String _cleanXmlEntities(String text) {
    return text
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&apos;', "'")
        .replaceAll('&#39;', "'");
  }
}
