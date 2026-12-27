import 'dart:convert';
import 'package:http/http.dart' as http;
import '../../domain/models/lyrics_models.dart';
import '../../domain/lyrics/lrc_parser.dart';

class LrclibClient {
  static const String baseUrl = 'https://lrclib.net/api';
  static const String userAgent = 'ArgonMusic/1.0.0 (https://github.com/argonmusic/argonmusic)';

  final http.Client _client;
  final Map<String, LyricsData> _cache = {};

  LrclibClient({http.Client? client}) : _client = client ?? http.Client();

  /// Cleans track title by stripping out video suffixes, brackets, and feature tags
  static String cleanTrackTitle(String title) {
    var cleaned = title;
    // Strip parenthesized / bracketed media tags: (Official Music Video), [Audio], (Lyric Video), etc.
    cleaned = cleaned.replaceAll(RegExp(r'\s*[\(\[\{](?:official\s*(?:music\s*)?(?:video|audio|visualizer|lyric\s*video|hd|4k)?|audio|lyrics?|remastered(?:\s*\d{4})?|deluxe|bonus\s*track|explicit|clean|live|extended)[\)\]\}]', caseSensitive: false), ' ');
    // Strip trailing "- Remastered...", "- Single", etc.
    cleaned = cleaned.replaceAll(RegExp(r'\s*-\s*(?:remastered(?:\s*\d{4})?|single|ep|live|bonus\s*track)$', caseSensitive: false), '');
    // Strip features "(feat. ...)" or "ft. ..."
    cleaned = cleaned.replaceAll(RegExp(r'\s*[\(\[\{]?(?:feat\.|ft\.)\s+[^)\]\}]+[\)\]\}]?', caseSensitive: false), ' ');
    cleaned = cleaned.replaceAll(RegExp(r'\s+'), ' ').trim();
    return cleaned.isNotEmpty ? cleaned : title;
  }

  /// Fetches lyrics from LRCLIB using exact match first, then fuzzy search.
  Future<LyricsData?> getLyrics({
    required String trackId,
    required String trackTitle,
    required String artistName,
    String? albumName,
    int? durationMs,
  }) async {
    final cacheKey = '$trackTitle::$artistName::${albumName ?? ""}';
    if (_cache.containsKey(cacheKey)) {
      return _cache[cacheKey];
    }

    final effectiveTitle = cleanTrackTitle(trackTitle);

    // 1. Try Exact Get Endpoint
    try {
      final queryParams = <String, String>{
        'track_name': effectiveTitle,
        'artist_name': artistName,
      };
      if (albumName != null && albumName.isNotEmpty) {
        queryParams['album_name'] = albumName;
      }
      if (durationMs != null && durationMs > 0) {
        queryParams['duration'] = (durationMs ~/ 1000).toString();
      }

      final uri = Uri.parse('$baseUrl/get').replace(queryParameters: queryParams);
      final response = await _client.get(
        uri,
        headers: {'User-Agent': userAgent},
      ).timeout(const Duration(seconds: 3));

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        final lyrics = _parseLrclibRecord(data, trackId, durationMs);
        if (lyrics != null && lyrics.isNotEmpty) {
          _cache[cacheKey] = lyrics;
          return lyrics;
        }
      }
    } catch (_) {
      // Fall through
    }

    // 2. Try Fuzzy Search Endpoint
    try {
      final searchQuery = '$artistName $effectiveTitle';
      final uri = Uri.parse('$baseUrl/search').replace(queryParameters: {'q': searchQuery});
      final response = await _client.get(
        uri,
        headers: {'User-Agent': userAgent},
      ).timeout(const Duration(seconds: 3));

      if (response.statusCode == 200) {
        final list = jsonDecode(response.body) as List<dynamic>;
        if (list.isNotEmpty) {
          // Find the best match: prefer synced lyrics first, closest duration
          Map<String, dynamic>? bestMatch;
          int bestScore = -1;

          for (final item in list) {
            final map = item as Map<String, dynamic>;
            int score = 0;
            final synced = map['syncedLyrics'] as String?;
            final plain = map['plainLyrics'] as String?;
            if (synced != null && synced.isNotEmpty) {
              score += 20;
            } else if (plain != null && plain.isNotEmpty) {
              score += 4;
            }
            final itemTitle = cleanTrackTitle((map['trackName'] ?? '').toString()).toLowerCase();
            final itemArtist = (map['artistName'] ?? '').toString().toLowerCase();
            final normTitle = effectiveTitle.toLowerCase();
            final normArtist = artistName.toLowerCase().trim();
            if (itemTitle == normTitle) {
              score += 30;
            } else if (itemTitle.contains(normTitle) || normTitle.contains(itemTitle)) {
              score += 12;
            }
            if (normArtist.isNotEmpty &&
                (itemArtist == normArtist || itemArtist.contains(normArtist))) {
              score += 25;
            }
            // Penalize live/acoustic/remix/slowed mismatches
            for (final variant in const ['live', 'acoustic', 'remix', 'slowed', 'reverb', 'sped up', 'karaoke']) {
              final wantVar = trackTitle.toLowerCase().contains(variant);
              final hasVar = (map['trackName'] ?? '').toString().toLowerCase().contains(variant);
              if (wantVar != hasVar) score -= 35;
            }
            if (durationMs != null && durationMs > 0 && map['duration'] != null) {
              final targetSec = durationMs ~/ 1000;
              final diff = ((map['duration'] as num).toInt() - targetSec).abs();
              if (diff <= 2) {
                score += 25;
              } else if (diff <= 5) {
                score += 12;
              } else if (diff <= 10) {
                score += 4;
              } else if (diff > 18) {
                score -= 40;
              }
            }

            if (score > bestScore) {
              bestScore = score;
              bestMatch = map;
            }
          }

          if (bestMatch != null) {
            final lyrics = _parseLrclibRecord(bestMatch, trackId, durationMs);
            if (lyrics != null && lyrics.isNotEmpty) {
              _cache[cacheKey] = lyrics;
              return lyrics;
            }
          }
        }
      }
    } catch (_) {
      // Ignored
    }

    return null;
  }

  LyricsData? _parseLrclibRecord(Map<String, dynamic> data, String trackId, int? durationMs) {
    final syncedLyrics = data['syncedLyrics'] as String?;
    final plainLyrics = data['plainLyrics'] as String?;
    final isInstrumental = data['instrumental'] as bool? ?? false;

    if (isInstrumental) {
      return LyricsData(
        trackId: trackId,
        source: 'LRCLIB (Instrumental)',
        isSynced: true,
        isInstrumental: true,
        lines: [
          LyricLine(
            startMs: 0,
            text: '♪ Instrumental Track ♪',
            durationMs: durationMs ?? 180000,
            isInstrumentalBreak: true,
          ),
        ],
      );
    }

    if (syncedLyrics != null && syncedLyrics.trim().isNotEmpty) {
      return LrcParser.parse(
        syncedLyrics,
        trackId: trackId,
        source: 'LRCLIB (Synced)',
        totalTrackDurationMs: durationMs,
      );
    }

    if (plainLyrics != null && plainLyrics.trim().isNotEmpty) {
      final plainLines = plainLyrics
          .split(RegExp(r'\r?\n'))
          .where((l) => l.trim().isNotEmpty)
          .map((l) => LyricLine(startMs: 0, text: l.trim()))
          .toList();

      return LyricsData(
        trackId: trackId,
        source: 'LRCLIB (Plain)',
        isSynced: false,
        lines: plainLines,
        plainText: plainLyrics,
      );
    }

    return null;
  }
}
