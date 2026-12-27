import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../../domain/models/lyrics_models.dart';
import '../../domain/models/music_models.dart';

/// Client for LyricsPlus V2 API (Apple Music, Musixmatch, Spotify & community word-synced lyrics).
/// Also extracts structured songParts (Verse/PreChorus/Chorus/Bridge) and songWriters metadata.
class LyricsPlusClient {
  static const List<String> _endpoints = [
    'https://lyricsplus.binimum.org/v2/lyrics/get',
    'https://lyricsplus-api.vercel.app/v2/lyrics/get',
  ];

  final http.Client _httpClient;

  static final Map<String, int> _chorusHintsByKey = {};
  static final Map<String, List<String>> _writersByKey = {};

  LyricsPlusClient({http.Client? httpClient})
      : _httpClient = httpClient ?? http.Client();

  static String _cacheKey(String title, String artist) =>
      '${title.trim().toLowerCase()}|${artist.trim().toLowerCase()}';

  static int? getCachedChorusStartMs(Track track) {
    return _chorusHintsByKey[track.id] ??
        _chorusHintsByKey[_cacheKey(track.title, track.artistName)];
  }

  static List<String> getCachedSongWriters(Track track) {
    return _writersByKey[track.id] ??
        _writersByKey[_cacheKey(track.title, track.artistName)] ??
        const [];
  }

  Future<LyricsData?> getLyrics({
    required String trackId,
    required String title,
    required String artist,
    String album = '',
    int durationMs = 0,
    String sourceFilter = 'apple,lyricsplus,musixmatch,spotify',
    String? sourceLabelOverride,
  }) async {
    final cleanTitle = title.trim();
    final cleanArtist = artist.trim();
    if (cleanTitle.isEmpty || cleanArtist.isEmpty) return null;

    final queryParams = <String, String>{
      'title': cleanTitle,
      'artist': cleanArtist,
      'source': sourceFilter,
      if (album.trim().isNotEmpty) 'album': album.trim(),
      if (durationMs > 0) 'duration': (durationMs / 1000).round().toString(),
    };

    for (final base in _endpoints) {
      try {
        final uri = Uri.parse(base).replace(queryParameters: queryParams);
        final resp = await _httpClient.get(
          uri,
          headers: const {
            'Accept': 'application/json',
            'User-Agent': 'ArgonMusic/3.9.29',
          },
        ).timeout(const Duration(seconds: 7));

        if (resp.statusCode != 200 || resp.body.trim().isEmpty) continue;

        final parsed = parseResponseJson(
          resp.body,
          trackId: trackId,
          title: cleanTitle,
          artist: cleanArtist,
          totalDurationMs: durationMs,
          sourceLabelOverride: sourceLabelOverride,
        );
        if (parsed != null && parsed.isNotEmpty) {
          return parsed;
        }
      } catch (e) {
        debugPrint('[LyricsPlusClient] Endpoint $base error: $e');
      }
    }
    return null;
  }

  /// Parses LyricsPlus JSON payload supporting both `Word` (`syllabus`/`pills`) and `Line` modes.
  static LyricsData? parseResponseJson(
    String rawBody, {
    required String trackId,
    String title = '',
    String artist = '',
    int totalDurationMs = 0,
    String? sourceLabelOverride,
  }) {
    try {
      final decoded = jsonDecode(rawBody);
      if (decoded is! Map<String, dynamic>) return null;

      final metadata = decoded['metadata'];
      if (metadata is Map<String, dynamic>) {
        _extractMetadata(
          metadata,
          trackId: trackId,
          title: title,
          artist: artist,
          totalDurationMs: totalDurationMs,
        );
      }

      final rawLines = decoded['lyrics'];
      if (rawLines is! List || rawLines.isEmpty) return null;

      final typeStr = (decoded['type'] ?? '').toString().toLowerCase();
      final lines = <LyricLine>[];
      bool hasAnyWordSync = false;

      for (final item in rawLines) {
        if (item is! Map<String, dynamic>) continue;
        final text = (item['text'] ?? '').toString().trim();
        final startMs = _readInt(item['time'] ?? item['startTime']) ?? 0;
        var lineDurationMs = _readInt(item['duration']) ?? 0;
        if (lineDurationMs <= 0 && item['endTime'] != null) {
          final endMs = _readInt(item['endTime']) ?? startMs;
          if (endMs > startMs) lineDurationMs = endMs - startMs;
        }

        final words = <LyricWord>[];
        final rawWords = (item['syllabus'] is List)
            ? item['syllabus'] as List
            : (item['pills'] is List ? item['pills'] as List : null);

        if (rawWords != null && rawWords.isNotEmpty) {
          for (final w in rawWords) {
            if (w is! Map<String, dynamic>) continue;
            final wText = (w['text'] ?? '').toString();
            if (wText.isEmpty) continue;
            final wStart = _readInt(w['time'] ?? w['startTime']) ?? startMs;
            var wDur = _readInt(w['duration']) ?? 0;
            if (wDur <= 0 && w['endTime'] != null) {
              final wEnd = _readInt(w['endTime']) ?? wStart;
              if (wEnd > wStart) wDur = wEnd - wStart;
            }
            words.add(LyricWord(
              text: wText,
              startMs: wStart,
              durationMs: wDur > 0 ? wDur : 200,
            ));
          }
          if (words.isNotEmpty) {
            hasAnyWordSync = true;
          }
        }

        final rebuiltText = text.isNotEmpty
            ? text
            : words.map((w) => w.text).join('').trim();
        if (rebuiltText.isEmpty) continue;

        lines.add(LyricLine(
          startMs: startMs,
          text: rebuiltText,
          words: words,
          durationMs: lineDurationMs > 0 ? lineDurationMs : 3000,
        ));
      }

      if (lines.isEmpty) return null;
      lines.sort((a, b) => a.startMs.compareTo(b.startMs));

      final isWordSynced = hasAnyWordSync || typeStr == 'word';
      final baseName = sourceLabelOverride ?? 'LyricsPlus';
      final sourceLabel =
          isWordSynced ? '$baseName (Word-Synced)' : '$baseName (Synced)';

      return LyricsData(
        trackId: trackId,
        source: sourceLabel,
        isSynced: true,
        isWordSynced: isWordSynced,
        lines: lines,
      );
    } catch (e) {
      debugPrint('[LyricsPlusClient] Parse error: $e');
      return null;
    }
  }

  static void _extractMetadata(
    Map<String, dynamic> metadata, {
    required String trackId,
    required String title,
    required String artist,
    required int totalDurationMs,
  }) {
    final key2 = (title.isNotEmpty && artist.isNotEmpty) ? _cacheKey(title, artist) : '';

    final writersRaw = metadata['songWriters'];
    if (writersRaw is List) {
      final writers = writersRaw
          .map((e) => e.toString().trim())
          .where((e) => e.isNotEmpty)
          .toList();
      if (writers.isNotEmpty) {
        _writersByKey[trackId] = writers;
        if (key2.isNotEmpty) _writersByKey[key2] = writers;
      }
    }

    final partsRaw = metadata['songParts'];
    if (partsRaw is List && partsRaw.isNotEmpty) {
      int? bestChorusMs;
      int longestChorusDur = -1;
      for (final p in partsRaw) {
        if (p is! Map<String, dynamic>) continue;
        final name = (p['name'] ?? '').toString().toLowerCase();
        final timeMs = _readInt(p['time'] ?? p['startTime']);
        final durMs = _readInt(p['duration']) ?? 0;
        if (timeMs == null || timeMs <= 0) continue;

        if (name.contains('chorus') && !name.contains('pre')) {
          final inSweetSpot = totalDurationMs <= 0 ||
              (timeMs >= totalDurationMs * 0.14 && timeMs <= totalDurationMs * 0.72);
          if (inSweetSpot && (bestChorusMs == null || durMs > longestChorusDur + 4000)) {
            bestChorusMs ??= timeMs;
            if (durMs > longestChorusDur) longestChorusDur = durMs;
          }
        }
      }
      if (bestChorusMs != null) {
        _chorusHintsByKey[trackId] = bestChorusMs;
        if (key2.isNotEmpty) _chorusHintsByKey[key2] = bestChorusMs;
      }
    }
  }

  static int? _readInt(dynamic value) {
    if (value is int) return value;
    if (value is num) return value.round();
    if (value is String) return int.tryParse(value.trim());
    return null;
  }
}
