import 'dart:convert';
import 'package:http/http.dart' as http;
import '../../core/l10n/app_localizations.dart';
import '../../core/settings/app_settings.dart';
import '../models/lyrics_models.dart';

/// Fast batched lyrics translator supporting all 15+ major popular languages
/// (English, French, Spanish, Hindi, Bangla, German, Portuguese, Japanese, Korean,
/// Arabic, Russian, Indonesian, Italian, Turkish, Chinese) with bounded LRU caching
/// and resilient fallback.
class LyricsTranslationService {
  LyricsTranslationService._();
  static final LyricsTranslationService instance = LyricsTranslationService._();

  http.Client _http = http.Client();
  final Map<String, Map<int, String>> _cache = {};
  static const int _maxCacheEntries = 32;

  void setHttpClientForTesting(http.Client client) {
    _http = client;
  }

  void clearCache() => _cache.clear();

  /// Translates [lyrics] into [targetLanguage] (name or ISO code, e.g. 'Hindi', 'Bangla', 'fr').
  /// Returns a map from line index -> translated string.
  Future<Map<int, String>> translateLyrics(
    LyricsData lyrics, {
    String? targetLanguage,
  }) async {
    if (AppSettings().offlineMode) return const {};
    if (lyrics.lines.isEmpty) return const {};

    final langName = targetLanguage ?? AppSettings().translationLanguage;
    final targetCode = AppL10n.codeForLanguage(langName);
    final cacheKey = '${lyrics.trackId}|$targetCode|${lyrics.lines.length}';
    final cached = _cache[cacheKey];
    if (cached != null) return cached;

    final result = <int, String>{};
    final indexed = <(int, String)>[];
    for (int i = 0; i < lyrics.lines.length; i++) {
      final text = lyrics.lines[i].text.trim();
      if (text.isNotEmpty && text != '♪' && text != '...') {
        indexed.add((i, text));
      }
    }

    const int batchSize = 24;
    for (int start = 0; start < indexed.length; start += batchSize) {
      final end = (start + batchSize).clamp(0, indexed.length);
      final chunk = indexed.sublist(start, end);
      final joined = chunk.map((e) => e.$2).join('\n');
      bool batchOk = false;

      // Primary: Google Translate single endpoint with browser User-Agent
      try {
        final uri = Uri.https('translate.googleapis.com', '/translate_a/single', {
          'client': 'gtx',
          'sl': 'auto',
          'tl': targetCode,
          'dt': 't',
          'q': joined,
        });
        final resp = await _http.get(
          uri,
          headers: const {
            'User-Agent':
                'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/134.0.0.0 Safari/537.36',
            'Accept': 'application/json',
          },
        ).timeout(const Duration(seconds: 8));
        if (resp.statusCode == 200 && resp.body.isNotEmpty) {
          final decoded = jsonDecode(resp.body);
          if (decoded is List && decoded.isNotEmpty && decoded[0] is List) {
            final sb = StringBuffer();
            for (final seg in decoded[0] as List) {
              if (seg is List && seg.isNotEmpty && seg[0] is String) {
                sb.write(seg[0] as String);
              }
            }
            final translatedLines = sb.toString().split('\n');
            for (int j = 0; j < chunk.length && j < translatedLines.length; j++) {
              final tr = translatedLines[j].trim();
              if (tr.isNotEmpty && tr.toLowerCase() != chunk[j].$2.toLowerCase()) {
                result[chunk[j].$1] = tr;
              }
            }
            batchOk = true;
          }
        }
      } catch (_) {}

      // Secondary fallback: MyMemory free translation API (chunked cleanly)
      if (!batchOk) {
        try {
          final uri = Uri.https('api.mymemory.translated.net', '/get', {
            'q': joined.length > 480 ? joined.substring(0, 480) : joined,
            'langpair': 'autodetect|$targetCode',
          });
          final resp = await _http.get(uri).timeout(const Duration(seconds: 6));
          if (resp.statusCode == 200) {
            final map = jsonDecode(resp.body);
            final rd = map is Map ? map['responseData'] : null;
            final txt = rd is Map ? rd['translatedText']?.toString() : null;
            if (txt != null && txt.isNotEmpty) {
              final linesOut = txt.split('\n');
              for (int j = 0; j < chunk.length && j < linesOut.length; j++) {
                final tr = linesOut[j].trim();
                if (tr.isNotEmpty && tr.toLowerCase() != chunk[j].$2.toLowerCase()) {
                  result[chunk[j].$1] = tr;
                }
              }
            }
          }
        } catch (_) {}
      }
    }

    if (result.isNotEmpty) {
      while (_cache.length >= _maxCacheEntries) {
        _cache.remove(_cache.keys.first);
      }
      _cache[cacheKey] = result;
    }
    return result;
  }
}
