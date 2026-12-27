import 'dart:convert';
import 'package:http/http.dart' as http;
import '../../data/lyrics/local_lyrics_finder.dart';
import '../../data/lyrics/lrclib_client.dart';
import '../lyrics/lyrics_repository.dart';
import '../models/music_models.dart';
import '../providers/local_library_provider.dart';
import '../providers/youtube_music_provider.dart';
import 'search_normalizer.dart';

class _RawYouTubeLyricCandidate {
  final String videoId;
  final String rawTitle;
  final String channelName;
  final String snippet;
  final int durationMs;
  final String? thumbnailUrl;

  const _RawYouTubeLyricCandidate({
    required this.videoId,
    required this.rawTitle,
    required this.channelName,
    required this.snippet,
    required this.durationMs,
    this.thumbnailUrl,
  });
}

/// Advanced lyric-to-song resolver combining:
/// 1. Local & cached lyrics (LRC sidecars + in-memory LyricsRepository hits)
/// 2. YouTube WEB InnerTube lyric/caption/description search + title/artist extraction
/// 3. Canonical YouTube Music audio track resolution + LRCLIB lyric line verification
class LyricSearchService {
  final LrclibClient _lrclibClient;
  final http.Client _httpClient;

  static final Map<String, ({List<LyricMatchResult> results, DateTime at})> _cache = {};
  static const Duration _cacheTtl = Duration(minutes: 5);

  LyricSearchService({
    LrclibClient? lrclibClient,
    http.Client? httpClient,
  })  : _lrclibClient = lrclibClient ?? LrclibClient(),
        _httpClient = httpClient ?? http.Client();

  static void clearCache() => _cache.clear();

  /// Heuristic determining whether a query looks like a lyric phrase rather than
  /// a single artist/title lookup (used to auto-trigger lyric search on All/Songs).
  static bool looksLikeLyricQuery(String query, {List<Track> existingTracks = const []}) {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return false;
    final normQ = SearchNormalizer.normalizePlain(trimmed);
    final words = normQ.split(' ').where((w) => w.isNotEmpty).toList();
    if (words.isEmpty) return false;
    if (normQ.contains('lyric')) return true;
    if (words.length >= 4) {
      // If an existing track already matches the whole query as its title, it's a title search
      final hasExactTitleMatch = existingTracks.any((t) {
        final nt = SearchNormalizer.normalizeTitlePlain(t.title);
        return nt == normQ || (nt.length >= 6 && normQ.contains(nt) && nt.split(' ').length >= 3);
      });
      if (!hasExactTitleMatch) return true;
    }
    if (words.length >= 3 && existingTracks.isEmpty) return true;
    return false;
  }

  /// Extracts a clean (title, artist) pair from YouTube lyric-video titles such as:
  /// - "Journey - Don't Stop Believin' (just a small town girl...) [Lyrics]"
  /// - "Kuch Kuch Hota Hai Lyrics Video - |Shahrukh Khan|Alka Yagnik"
  /// - "Blinding Lights (Lyrics) - The Weeknd"
  static ({String title, String artist}) extractSongMetadata(
    String rawTitle, {
    String fallbackArtist = '',
  }) {
    var s = rawTitle.trim();
    // Strip bracketed & parenthesized lyric/audio/video tags
    s = s.replaceAll(
      RegExp(
        r'[\(\[\{][^)\]}]*(?:lyrics?|lyric\s*video|official|audio|music\s*video|hd|4k|visualizer|slowed|reverb|karaoke|sub\s*español|eng\s*sub|full\s*song|with\s*lyrics)[^)\]}]*[\)\]\}]',
        caseSensitive: false,
      ),
      ' ',
    );
    // Strip trailing pipe metadata (e.g. "| Shahrukh Khan | Alka Yagnik")
    final pipeParts = s.split('|').map((p) => p.trim()).where((p) => p.isNotEmpty).toList();
    if (pipeParts.length >= 2) {
      s = pipeParts.first;
    }
    // Strip leftover trailing "Lyrics" / "Lyrics Video"
    s = s.replaceAll(
      RegExp(r'\b(?:official\s*)?(?:lyric\s*video|lyrics?\s*video|lyrics?)\b', caseSensitive: false),
      ' ',
    );
    // Remove leftover empty parens/brackets
    s = s.replaceAll(RegExp(r'[\(\[\{]\s*[\)\]\}]'), ' ');
    s = s.replaceAll(RegExp(r'\s+'), ' ').trim();

    String title = s;
    String artist = fallbackArtist.trim();

    // Split on " - " or " – " or " — "
    final dashMatch = RegExp(r'^(.+?)\s+[-–—]\s+(.+)$').firstMatch(s);
    if (dashMatch != null) {
      final left = dashMatch.group(1)!.trim();
      final right = dashMatch.group(2)!.trim();
      // Heuristic: usually "Artist - Song Title", unless left looks longer / contains "by"
      if (left.isNotEmpty && right.isNotEmpty) {
        if (right.toLowerCase().startsWith('by ')) {
          title = left;
          artist = right.substring(3).trim();
        } else {
          artist = left;
          title = right;
        }
      }
    }

    // Strip any trailing parenthesized lyric quote if title still has one
    title = title
        .replaceAll(RegExp(r'\s*\([^)]{16,}\)\s*$'), '')
        .replaceAll(RegExp(r'^[-–—:\s]+|[-–—:\s]+$'), '')
        .trim();
    artist = artist.replaceAll(RegExp(r'^[-–—:\s]+|[-–—:\s]+$'), '').trim();

    // Clean generic channel names like "7clouds", "ChilledCow", "Royal Vibes"
    final artistLower = artist.toLowerCase();
    if (artistLower.contains('lyrics') ||
        artistLower == '7clouds' ||
        artistLower == 'vibe music' ||
        artistLower == 'syrebralvibes' ||
        artistLower == 'cloudkid') {
      artist = '';
    }

    return (
      title: title.isNotEmpty ? title : rawTitle.trim(),
      artist: artist,
    );
  }

  /// Finds the best matching lyric line inside [lyricsText] for [query].
  static ({String snippet, double score})? findBestLyricSnippet(
    String query,
    String lyricsText,
  ) {
    final normQ = SearchNormalizer.normalizePlain(query);
    if (normQ.isEmpty || lyricsText.trim().isEmpty) return null;
    final qTokens = normQ.split(' ').where((t) => t.length >= 2).toList();
    if (qTokens.isEmpty) return null;

    final lines = lyricsText
        .split(RegExp(r'\r?\n'))
        .map((l) => l.replaceAll(RegExp(r'\[\d+:\d+(?:\.\d+)?\]'), '').trim())
        .where((l) => l.isNotEmpty)
        .toList();
    if (lines.isEmpty) return null;

    String? bestLine;
    double bestScore = 0.0;

    // Check individual lines and sliding 2-line pairs (users often search across line breaks)
    for (int i = 0; i < lines.length; i++) {
      final candidates = <String>[
        lines[i],
        if (i + 1 < lines.length) '${lines[i]} ${lines[i + 1]}',
      ];
      for (final rawLine in candidates) {
        final normLine = SearchNormalizer.normalizePlain(rawLine);
        if (normLine.isEmpty) continue;
        if (normLine.contains(normQ)) {
          return (snippet: rawLine, score: 1.0);
        }
        int matched = 0;
        for (final tok in qTokens) {
          if (normLine.contains(tok)) matched++;
        }
        final ratio = matched / qTokens.length;
        if (ratio > bestScore) {
          bestScore = ratio;
          bestLine = rawLine;
        }
      }
    }

    if (bestLine != null && bestScore >= 0.65) {
      return (snippet: bestLine, score: bestScore * 0.9);
    }
    return null;
  }

  /// Searches for songs matching a lyric query across local sidecars, cached lyrics,
  /// YouTube WEB InnerTube caption/lyric indexing, and LRCLIB verification.
  Future<List<LyricMatchResult>> searchByLyrics(
    String query, {
    LocalLibraryProvider? localProvider,
    LyricsRepository? lyricsRepository,
    YouTubeMusicProvider? youtubeProvider,
    bool useCache = true,
  }) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const [];

    // Strip user-typed "lyrics" keyword when matching lyric lines
    final cleanPhrase = trimmed
        .replaceAll(RegExp(r'\b(?:lyrics?|song\s*lyrics?)\b', caseSensitive: false), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    final effectivePhrase = cleanPhrase.isNotEmpty ? cleanPhrase : trimmed;

    final cacheKey = effectivePhrase.toLowerCase();
    if (useCache) {
      final cached = _cache[cacheKey];
      if (cached != null && DateTime.now().difference(cached.at) < _cacheTtl) {
        return cached.results;
      }
    }

    final List<LyricMatchResult> matches = [];
    final Set<String> seenTrackKeys = {};

    void addMatch(LyricMatchResult m) {
      final k = '${SearchNormalizer.normalizeTitlePlain(m.track.title)}|${SearchNormalizer.normalizePlain(m.track.artistName)}';
      if (k.length > 1 && seenTrackKeys.add(k)) {
        matches.add(m);
      }
    }

    // 1. Search local library sidecar .lrc files (if local library has tracks)
    if (localProvider != null && localProvider.scannedTracks.isNotEmpty) {
      for (final t in localProvider.scannedTracks.take(80)) {
        final path = t.localPath;
        if (path == null || path.isEmpty) continue;
        try {
          final lrc = await LocalLyricsFinder.findSidecarLrc(
            trackId: t.id,
            localPath: path,
            durationMs: t.durationMs,
          );
          if (lrc != null && lrc.lines.isNotEmpty) {
            final full = lrc.lines.map((l) => l.text).join('\n');
            final hit = findBestLyricSnippet(effectivePhrase, full);
            if (hit != null) {
              addMatch(LyricMatchResult(
                track: t,
                matchedSnippet: hit.snippet,
                sourceLabel: 'Local Lyrics',
                confidence: hit.score,
              ));
            }
          }
        } catch (_) {}
      }
    }

    // 2. Search YouTube WEB InnerTube (indexes descriptions, lyric titles, and captions)
    final rawCandidates = await _searchYouTubeWebForLyrics(effectivePhrase);

    // 3. Resolve canonical YouTube Music official tracks + verify lyrics via LRCLIB in parallel
    final topRaw = rawCandidates.take(5).toList();
    final resolvedFutures = topRaw.map((raw) async {
      final parsed = extractSongMetadata(raw.rawTitle, fallbackArtist: raw.channelName);
      Track resolvedTrack = Track(
        id: raw.videoId,
        title: parsed.title,
        artistName: parsed.artist.isNotEmpty ? parsed.artist : raw.channelName,
        albumName: 'Lyric Match',
        durationMs: raw.durationMs,
        coverUrl: raw.thumbnailUrl,
        sourceProviderId: 'youtube',
      );

      // Prefer official YTM audio track when YouTubeMusicProvider is enabled
      if (youtubeProvider != null && youtubeProvider.isEnabled && parsed.title.isNotEmpty) {
        try {
          final lookupQ = parsed.artist.isNotEmpty
              ? '${parsed.title} ${parsed.artist}'
              : parsed.title;
          final ytmRes = await youtubeProvider
              .search(lookupQ)
              .timeout(const Duration(seconds: 4));
          if (ytmRes.tracks.isNotEmpty) {
            resolvedTrack = ytmRes.tracks.first;
          }
        } catch (_) {}
      }

      // Check LRCLIB to extract exact matched lyric line (if available)
      String snippet = raw.snippet;
      double conf = 0.78;
      String sourceLabel = 'Lyric Index';

      try {
        final lyr = lyricsRepository != null
            ? await lyricsRepository.getLyricsForTrack(resolvedTrack).timeout(const Duration(seconds: 3))
            : await _lrclibClient.getLyrics(
                trackId: resolvedTrack.id,
                trackTitle: resolvedTrack.title,
                artistName: resolvedTrack.artistName,
                durationMs: resolvedTrack.durationMs > 0 ? resolvedTrack.durationMs : null,
              );
        if (lyr != null && !lyr.isEmpty) {
          final body = lyr.plainText ?? lyr.lines.map((l) => l.text).join('\n');
          final hit = findBestLyricSnippet(effectivePhrase, body);
          if (hit != null) {
            snippet = hit.snippet;
            conf = 0.88 + (hit.score * 0.12);
            sourceLabel = 'Verified Lyrics';
          }
        }
      } catch (_) {}

      if (snippet.isEmpty) {
        snippet = 'Matched "$effectivePhrase"';
      }

      return LyricMatchResult(
        track: resolvedTrack,
        matchedSnippet: snippet,
        sourceLabel: sourceLabel,
        confidence: conf,
      );
    }).toList();

    final resolvedList = await Future.wait(resolvedFutures);
    resolvedList.sort((a, b) => b.confidence.compareTo(a.confidence));
    for (final m in resolvedList) {
      addMatch(m);
    }

    if (useCache && matches.isNotEmpty) {
      if (_cache.length >= 32) {
        _cache.remove(_cache.keys.first);
      }
      _cache[cacheKey] = (results: matches, at: DateTime.now());
    }

    return matches;
  }

  Future<List<_RawYouTubeLyricCandidate>> _searchYouTubeWebForLyrics(String phrase) async {
    try {
      final url = Uri.parse('https://www.youtube.com/youtubei/v1/search?prettyPrint=false');
      final quotedQuery = phrase.contains('"') ? '$phrase song lyrics' : '"$phrase" song lyrics';
      final body = jsonEncode({
        'context': {
          'client': {
            'clientName': 'WEB',
            'clientVersion': '2.20241120.01.00',
            'hl': 'en',
            'gl': 'US',
          }
        },
        'query': quotedQuery,
      });

      final resp = await _httpClient
          .post(
            url,
            headers: const {
              'Content-Type': 'application/json',
              'User-Agent':
                  'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36',
            },
            body: body,
          )
          .timeout(const Duration(seconds: 6));

      if (resp.statusCode != 200) return const [];
      final data = jsonDecode(resp.body) as Map<String, dynamic>;
      var parsed = parseWebVideoRenderers(data);

      // If exact quoted phrase returned few hits, retry without quotes (handles minor typos/paraphrases)
      if (parsed.isEmpty) {
        final looseBody = jsonEncode({
          'context': {
            'client': {
              'clientName': 'WEB',
              'clientVersion': '2.20241120.01.00',
              'hl': 'en',
              'gl': 'US',
            }
          },
          'query': '$phrase lyrics',
        });
        final looseResp = await _httpClient
            .post(
              url,
              headers: const {
                'Content-Type': 'application/json',
                'User-Agent':
                    'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36',
              },
              body: looseBody,
            )
            .timeout(const Duration(seconds: 6));
        if (looseResp.statusCode == 200) {
          parsed = parseWebVideoRenderers(
            jsonDecode(looseResp.body) as Map<String, dynamic>,
          );
        }
      }
      return parsed;
    } catch (_) {
      return const [];
    }
  }

  /// Parses `videoRenderer` entries from YouTube WEB InnerTube search responses.
  static List<_RawYouTubeLyricCandidate> parseWebVideoRenderers(Map<String, dynamic> data) {
    final results = <_RawYouTubeLyricCandidate>[];
    final seenIds = <String>{};

    void walk(dynamic node) {
      if (node is Map<String, dynamic>) {
        final vr = node['videoRenderer'] as Map<String, dynamic>?;
        if (vr != null) {
          final videoId = vr['videoId'] as String? ?? '';
          final titleRuns = vr['title']?['runs'] as List<dynamic>?;
          final rawTitle = titleRuns?.map((r) => r['text']?.toString() ?? '').join() ?? '';
          final ownerRuns = vr['ownerText']?['runs'] as List<dynamic>?;
          final channelName = ownerRuns?.map((r) => r['text']?.toString() ?? '').join() ?? '';
          final lengthText = vr['lengthText']?['simpleText']?.toString() ?? '';
          final durationMs = DurationParser.parse(lengthText);

          // Skip Shorts (<45s) and long compilations/podcasts (>12m)
          final validDur = durationMs == 0 || (durationMs >= 45000 && durationMs <= 720000);
          final lowTitle = rawTitle.toLowerCase();
          final isNoise = lowTitle.contains('#shorts') ||
              lowTitle.contains('1 hour') ||
              lowTitle.contains('full album') ||
              lowTitle.contains('karaoke instrumental');

          if (videoId.isNotEmpty &&
              rawTitle.isNotEmpty &&
              validDur &&
              !isNoise &&
              seenIds.add(videoId)) {
            String snippet = '';
            final snippets = vr['detailedMetadataSnippets'] as List<dynamic>?;
            if (snippets != null && snippets.isNotEmpty) {
              final sRuns = snippets.first['snippetText']?['runs'] as List<dynamic>?;
              if (sRuns != null) {
                snippet = sRuns.map((r) => r['text']?.toString() ?? '').join().trim();
              }
            }
            final thumbs = vr['thumbnail']?['thumbnails'] as List<dynamic>?;
            final thumbUrl = thumbs != null && thumbs.isNotEmpty
                ? thumbs.last['url']?.toString()
                : null;

            results.add(_RawYouTubeLyricCandidate(
              videoId: videoId,
              rawTitle: rawTitle,
              channelName: channelName,
              snippet: snippet,
              durationMs: durationMs,
              thumbnailUrl: thumbUrl,
            ));
          }
          return;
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

    walk(data);
    return results;
  }
}
