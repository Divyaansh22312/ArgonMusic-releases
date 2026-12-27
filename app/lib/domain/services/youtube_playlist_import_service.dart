import 'dart:convert';
import 'package:drift/drift.dart';
import 'package:http/http.dart' as http;
import '../../core/database/app_database.dart';
import '../models/music_models.dart';
import '../providers/unified_music_repository.dart';
import 'track_matcher.dart';

class YouTubeRawTrack {
  final String title;
  final String artist;
  final String album;
  final int durationMs;
  final String? videoId;
  final String? coverUrl;

  const YouTubeRawTrack({
    required this.title,
    required this.artist,
    this.album = '',
    this.durationMs = 0,
    this.videoId,
    this.coverUrl,
  });

  Map<String, dynamic> toJson() => {
    'title': title,
    'artist': artist,
    'album': album,
    'duration_ms': durationMs,
    if (videoId != null) 'video_id': videoId,
    if (coverUrl != null) 'cover_url': coverUrl,
  };
}

class YouTubePlaylistData {
  final String id;
  final String name;
  final String description;
  final List<YouTubeRawTrack> tracks;

  const YouTubePlaylistData({
    required this.id,
    required this.name,
    this.description = '',
    required this.tracks,
  });
}

enum YouTubeMatchConfidence {
  confident, // >= 0.70: Auto-imported
  uncertain, // 0.40 - 0.69: Available for user review
  unmatched, // < 0.40: No reliable match found
}

class YouTubeMatchResult {
  final YouTubeRawTrack sourceTrack;
  Track? matchedTrack;
  final List<Track> candidateTracks;
  final double confidenceScore;
  final YouTubeMatchConfidence confidence;
  final String matchReason;

  YouTubeMatchResult({
    required this.sourceTrack,
    this.matchedTrack,
    this.candidateTracks = const [],
    required this.confidenceScore,
    required this.confidence,
    required this.matchReason,
  });
}

class YouTubeImportSummary {
  final String playlistName;
  final int totalTracks;
  final int confidentCount;
  final int uncertainCount;
  final int unmatchedCount;
  final List<YouTubeMatchResult> results;

  const YouTubeImportSummary({
    required this.playlistName,
    required this.totalTracks,
    required this.confidentCount,
    required this.uncertainCount,
    required this.unmatchedCount,
    required this.results,
  });

  String get summaryText =>
      '$confidentCount of $totalTracks imported (${((confidentCount / (totalTracks > 0 ? totalTracks : 1)) * 100).toStringAsFixed(1)}%)';
}

class YouTubePlaylistImportService {
  final UnifiedMusicRepository repository;
  final http.Client _client;

  YouTubePlaylistImportService({
    required this.repository,
    http.Client? client,
  }) : _client = client ?? http.Client();

  /// Parse YouTube Music / YouTube playlist ID from URL or raw ID
  static String? extractPlaylistId(String input) {
    final trimmed = input.trim();
    if (trimmed.isEmpty) return null;

    // https://music.youtube.com/playlist?list=PL1234567890
    // https://www.youtube.com/playlist?list=PL1234567890
    final uri = Uri.tryParse(trimmed);
    if (uri != null && uri.queryParameters.containsKey('list')) {
      return uri.queryParameters['list'];
    }

    // Direct list parameter or ID format (PL..., RD..., OLAK5uy_...)
    if (RegExp(r'^(PL|RD|OLAK5uy_|VLPL|FL)[a-zA-Z0-9_\-]+$').hasMatch(trimmed)) {
      return trimmed;
    }

    final match = RegExp(r'list=([a-zA-Z0-9_\-]+)').firstMatch(trimmed);
    if (match != null) {
      return match.group(1);
    }

    return null;
  }

  /// Fetches playlist metadata and track list from YouTube Music / YouTube
  Future<YouTubePlaylistData> fetchPlaylist(String playlistId) async {
    final cleanId = playlistId.trim();
    final tracks = <YouTubeRawTrack>[];
    String playlistName = 'Online Playlist';

    // 1. Primary: Direct InnerTube WEB_REMIX browse (reliable for PL..., OLAK5uy_..., RD..., VL... + continuations)
    try {
      final ytmData = await _fetchViaInnerTubeYtm(cleanId);
      if (ytmData != null && ytmData.tracks.isNotEmpty) {
        return ytmData;
      }
      if (ytmData != null && ytmData.name.isNotEmpty) {
        playlistName = ytmData.name;
      }
    } catch (_) {}

    // 2. Fallback: Regular YouTube WEB InnerTube browse (handles standard YouTube video playlists)
    try {
      final webData = await _fetchViaInnerTubeWeb(cleanId);
      if (webData != null && webData.tracks.isNotEmpty) {
        return webData;
      }
      if (webData != null && webData.name.isNotEmpty && playlistName == 'Online Playlist') {
        playlistName = webData.name;
      }
    } catch (_) {}

    // 3. Fallback: Query repository's YouTube provider (getPlaylistTracks -> getAlbumTracks)
    try {
      final providerTracks = await repository.youtubeProvider.getPlaylistTracks(cleanId);
      final resolved = providerTracks.isNotEmpty
          ? providerTracks
          : await repository.youtubeProvider.getAlbumTracks(cleanId);
      if (resolved.isNotEmpty) {
        if (playlistName == 'Online Playlist' && resolved.first.albumName.isNotEmpty) {
          playlistName = resolved.first.albumName;
        }
        for (final t in resolved) {
          tracks.add(YouTubeRawTrack(
            title: t.title,
            artist: t.artistName,
            album: t.albumName,
            durationMs: t.durationMs,
            videoId: t.id,
            coverUrl: t.coverUrl,
          ));
        }
        return YouTubePlaylistData(
          id: cleanId,
          name: playlistName,
          tracks: tracks,
        );
      }
    } catch (_) {}

    // 4. Final metadata fallback: oEmbed for playlist title
    try {
      final rawListId = cleanId.startsWith('VL') ? cleanId.substring(2) : cleanId;
      final oembedUri = Uri.parse(
        'https://www.youtube.com/oembed?url=https://www.youtube.com/playlist?list=$rawListId&format=json',
      );
      final res = await _client.get(oembedUri).timeout(const Duration(seconds: 5));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        if (data is Map && data.containsKey('title')) {
          playlistName = data['title'].toString();
        }
      }
    } catch (_) {}

    return YouTubePlaylistData(
      id: cleanId,
      name: playlistName,
      tracks: tracks,
    );
  }

  Future<YouTubePlaylistData?> _fetchViaInnerTubeYtm(String playlistId) async {
    final browseId = playlistId.startsWith('VL') ? playlistId : 'VL$playlistId';
    final uri = Uri.parse('https://music.youtube.com/youtubei/v1/browse?prettyPrint=false');
    final headers = <String, String>{
      'Content-Type': 'application/json',
      'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36',
      'Origin': 'https://music.youtube.com',
      'Referer': 'https://music.youtube.com/',
    };
    final contextObj = {
      'client': {
        'clientName': 'WEB_REMIX',
        'clientVersion': '1.20250219.01.00',
        'hl': 'en',
        'gl': 'US',
      },
    };

    final resp = await _client
        .post(
          uri,
          headers: headers,
          body: jsonEncode({'context': contextObj, 'browseId': browseId}),
        )
        .timeout(const Duration(seconds: 12));
    if (resp.statusCode != 200) return null;

    final data = jsonDecode(resp.body) as Map<String, dynamic>;
    final parsed = parseInnerTubePlaylistJson(playlistId, data);
    final tracks = List<YouTubeRawTrack>.from(parsed.tracks);
    final seenIds = tracks.map((t) => t.videoId).whereType<String>().toSet();

    // Follow up to 35 continuation pages (supports 1,000 to 3,500+ track playlists cleanly!)
    String? continuation = _extractContinuationToken(data);
    int pages = 0;
    while (continuation != null && continuation.isNotEmpty && pages < 35 && tracks.length < 3500) {
      pages++;
      try {
        final contUri = Uri.parse(
          'https://music.youtube.com/youtubei/v1/browse?ctoken=${Uri.encodeQueryComponent(continuation)}&continuation=${Uri.encodeQueryComponent(continuation)}&type=next&prettyPrint=false',
        );
        final contResp = await _client
            .post(
              contUri,
              headers: headers,
              body: jsonEncode({'context': contextObj, 'continuation': continuation}),
            )
            .timeout(const Duration(seconds: 10));
        if (contResp.statusCode != 200) break;
        final contJson = jsonDecode(contResp.body) as Map<String, dynamic>;
        final more = parseInnerTubePlaylistJson(playlistId, contJson);
        int addedOnPage = 0;
        for (final t in more.tracks) {
          if (t.videoId != null && seenIds.contains(t.videoId)) continue;
          if (t.videoId != null) seenIds.add(t.videoId!);
          tracks.add(t);
          addedOnPage++;
        }
        if (addedOnPage == 0) break;
        final nextToken = _extractContinuationToken(contJson);
        if (nextToken == continuation) break;
        continuation = nextToken;
      } catch (_) {
        break;
      }
    }

    return YouTubePlaylistData(
      id: playlistId,
      name: parsed.name,
      tracks: tracks,
    );
  }

  Future<YouTubePlaylistData?> _fetchViaInnerTubeWeb(String playlistId) async {
    final browseId = playlistId.startsWith('VL') ? playlistId : 'VL$playlistId';
    final uri = Uri.parse('https://www.youtube.com/youtubei/v1/browse?prettyPrint=false');
    final resp = await _client
        .post(
          uri,
          headers: const {
            'Content-Type': 'application/json',
            'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36',
            'Origin': 'https://www.youtube.com',
          },
          body: jsonEncode({
            'context': {
              'client': {
                'clientName': 'WEB',
                'clientVersion': '2.20250219.01.00',
                'hl': 'en',
                'gl': 'US',
              },
            },
            'browseId': browseId,
          }),
        )
        .timeout(const Duration(seconds: 12));
    if (resp.statusCode != 200) return null;
    final data = jsonDecode(resp.body) as Map<String, dynamic>;
    return parseInnerTubePlaylistJson(playlistId, data);
  }

  /// Parses tracks & playlist title from either WEB_REMIX (`musicResponsiveListItemRenderer`)
  /// or standard YouTube WEB (`playlistVideoRenderer`) InnerTube browse JSON.
  static YouTubePlaylistData parseInnerTubePlaylistJson(
    String playlistId,
    Map<String, dynamic> root,
  ) {
    String title = _extractPlaylistTitle(root) ?? 'Online Playlist';
    final tracks = <YouTubeRawTrack>[];
    final seen = <String>{};

    void walk(dynamic node) {
      if (node is List) {
        for (final item in node) {
          walk(item);
        }
        return;
      }
      if (node is! Map) return;

      // 1. YouTube Music track row
      final ytmItem = node['musicResponsiveListItemRenderer'];
      if (ytmItem is Map) {
        final parsed = _parseYtmResponsiveItem(ytmItem);
        if (parsed != null) {
          final key = parsed.videoId ?? '${parsed.title}_${parsed.artist}';
          if (seen.add(key)) {
            tracks.add(parsed);
          }
        }
        return;
      }

      // 2. Standard YouTube playlist video row
      final ytVideo = node['playlistVideoRenderer'];
      if (ytVideo is Map) {
        final parsed = _parseWebPlaylistVideo(ytVideo);
        if (parsed != null) {
          final key = parsed.videoId ?? '${parsed.title}_${parsed.artist}';
          if (seen.add(key)) {
            tracks.add(parsed);
          }
        }
        return;
      }

      for (final val in node.values) {
        if (val is Map || val is List) {
          walk(val);
        }
      }
    }

    walk(root);
    return YouTubePlaylistData(
      id: playlistId,
      name: title,
      tracks: tracks,
    );
  }

  static String? _extractPlaylistTitle(Map<String, dynamic> root) {
    String? found;
    void walk(dynamic node) {
      if (found != null) return;
      if (node is List) {
        for (final item in node) {
          walk(item);
          if (found != null) return;
        }
        return;
      }
      if (node is! Map) return;
      for (final headerKey in const [
        'musicResponsiveHeaderRenderer',
        'musicDetailHeaderRenderer',
        'musicEditablePlaylistDetailHeaderRenderer',
        'playlistHeaderRenderer',
        'pageHeaderViewModel',
      ]) {
        final h = node[headerKey];
        if (h is Map) {
          final t = _runsText(h['title']) ??
              h['title']?['dynamicTextViewModel']?['text']?['content']?.toString();
          if (t != null && t.trim().isNotEmpty) {
            found = t.trim();
            return;
          }
        }
      }
      for (final val in node.values) {
        if (val is Map || val is List) {
          walk(val);
          if (found != null) return;
        }
      }
    }
    walk(root);
    return found;
  }

  static String? _extractContinuationToken(dynamic node) {
    if (node is List) {
      for (final item in node) {
        final token = _extractContinuationToken(item);
        if (token != null) return token;
      }
      return null;
    }
    if (node is! Map) return null;
    final nextCont = node['nextContinuationData'];
    if (nextCont is Map && nextCont['continuation'] is String) {
      return nextCont['continuation'] as String;
    }
    final contCmd = node['continuationCommand'];
    if (contCmd is Map && contCmd['token'] is String) {
      return contCmd['token'] as String;
    }
    for (final val in node.values) {
      if (val is Map || val is List) {
        final token = _extractContinuationToken(val);
        if (token != null) return token;
      }
    }
    return null;
  }

  static String? _runsText(dynamic obj) {
    if (obj is String) return obj;
    if (obj is Map) {
      if (obj['simpleText'] is String) return obj['simpleText'] as String;
      if (obj['runs'] is List) {
        final buf = StringBuffer();
        for (final r in obj['runs'] as List) {
          if (r is Map && r['text'] is String) {
            buf.write(r['text']);
          }
        }
        final s = buf.toString().trim();
        return s.isEmpty ? null : s;
      }
    }
    return null;
  }

  static YouTubeRawTrack? _parseYtmResponsiveItem(Map item) {
    String? videoId = item['playlistItemData']?['videoId']?.toString();
    videoId ??= item['overlay']?['musicItemThumbnailOverlayRenderer']?['content']
            ?['musicPlayButtonRenderer']?['playNavigationEndpoint']?['watchEndpoint']?['videoId']
        ?.toString();

    final flexCols = item['flexColumns'] as List<dynamic>? ?? const [];
    String title = '';
    String artist = '';
    String album = '';

    if (flexCols.isNotEmpty) {
      final col0 = flexCols[0]?['musicResponsiveListItemFlexColumnRenderer']?['text'];
      title = _runsText(col0) ?? '';
      if (videoId == null && col0 is Map && col0['runs'] is List && (col0['runs'] as List).isNotEmpty) {
        videoId = (col0['runs'] as List).first?['navigationEndpoint']?['watchEndpoint']?['videoId']?.toString();
      }
    }
    if (flexCols.length > 1) {
      final col1 = flexCols[1]?['musicResponsiveListItemFlexColumnRenderer']?['text'];
      if (col1 is Map && col1['runs'] is List) {
        final parts = <String>[];
        for (final r in col1['runs'] as List) {
          final txt = (r is Map ? r['text']?.toString() : null)?.trim() ?? '';
          if (txt.isEmpty || txt == '•' || txt == '·' || txt == ' • ') continue;
          if (RegExp(r'^\d+:\d{2}(:\d{2})?$').hasMatch(txt)) continue;
          if (RegExp(r'plays$|views$', caseSensitive: false).hasMatch(txt)) continue;
          parts.add(txt);
        }
        if (parts.isNotEmpty) artist = parts.first;
        if (parts.length > 1 && flexCols.length <= 2) album = parts[1];
      } else {
        artist = _runsText(col1) ?? '';
      }
    }
    if (flexCols.length > 2) {
      final col2 = flexCols[2]?['musicResponsiveListItemFlexColumnRenderer']?['text'];
      album = _runsText(col2) ?? album;
    }

    int durationMs = 0;
    final fixedCols = item['fixedColumns'] as List<dynamic>? ?? const [];
    for (final fc in fixedCols) {
      final txt = _runsText(fc?['musicResponsiveListItemFixedColumnRenderer']?['text']);
      if (txt != null && txt.contains(':')) {
        durationMs = _parseDuration(txt);
        if (durationMs > 0) break;
      }
    }

    String? coverUrl;
    final thumbs = item['thumbnail']?['musicThumbnailRenderer']?['thumbnail']?['thumbnails'];
    if (thumbs is List && thumbs.isNotEmpty) {
      coverUrl = thumbs.last?['url']?.toString();
    }

    if (title.isEmpty && (videoId == null || videoId.isEmpty)) return null;
    if (title.isEmpty) title = 'Unknown Track';
    if (artist.isEmpty) artist = 'Unknown Artist';

    return YouTubeRawTrack(
      title: title,
      artist: artist,
      album: album,
      durationMs: durationMs,
      videoId: videoId,
      coverUrl: coverUrl,
    );
  }

  static YouTubeRawTrack? _parseWebPlaylistVideo(Map item) {
    final videoId = item['videoId']?.toString();
    final title = _runsText(item['title']) ?? '';
    if (title.isEmpty || title == '[Deleted video]' || title == '[Private video]') return null;
    final artist = _runsText(item['shortBylineText']) ?? 'Unknown Artist';
    final lengthSec = int.tryParse(item['lengthSeconds']?.toString() ?? '') ?? 0;
    final durationMs = lengthSec > 0
        ? lengthSec * 1000
        : _parseDuration(_runsText(item['lengthText']));
    String? coverUrl;
    final thumbs = item['thumbnail']?['thumbnails'];
    if (thumbs is List && thumbs.isNotEmpty) {
      coverUrl = thumbs.last?['url']?.toString();
    }
    return YouTubeRawTrack(
      title: title,
      artist: artist,
      durationMs: durationMs,
      videoId: videoId,
      coverUrl: coverUrl,
    );
  }

  static int _parseDuration(dynamic val) {
    if (val == null) return 0;
    final s = val.toString().trim();
    if (s.isEmpty) return 0;
    if (s.contains(':')) {
      final parts = s.split(':');
      if (parts.length == 2) {
        final m = int.tryParse(parts[0]) ?? 0;
        final sec = int.tryParse(parts[1]) ?? 0;
        return (m * 60 + sec) * 1000;
      } else if (parts.length == 3) {
        final h = int.tryParse(parts[0]) ?? 0;
        final m = int.tryParse(parts[1]) ?? 0;
        final sec = int.tryParse(parts[2]) ?? 0;
        return (h * 3600 + m * 60 + sec) * 1000;
      }
    }
    final numVal = int.tryParse(s) ?? 0;
    if (numVal < 3600 && numVal > 0) {
      return numVal * 1000;
    }
    return numVal;
  }

  /// Parses CSV playlist exports (Soundiiz, TuneMyMusic, Google Takeout)
  static List<YouTubeRawTrack> parseCsv(String csvContent) {
    final lines = csvContent.split(RegExp(r'\r?\n'));
    if (lines.isEmpty) return [];

    final tracks = <YouTubeRawTrack>[];
    final header = lines.first.toLowerCase();
    final isHeaderPresent = header.contains('title') || header.contains('track');

    final startIndex = isHeaderPresent ? 1 : 0;
    int titleIdx = 0;
    int artistIdx = 1;
    int albumIdx = 2;
    int durationIdx = -1;

    if (isHeaderPresent) {
      final cols = _splitCsvLine(lines.first.toLowerCase());
      for (int i = 0; i < cols.length; i++) {
        final col = cols[i].trim();
        if (col == 'title' || col == 'track name' || col == 'track') titleIdx = i;
        if (col == 'artist' || col == 'artist name') artistIdx = i;
        if (col == 'album' || col == 'album name') albumIdx = i;
        if (col.contains('duration')) durationIdx = i;
      }
    }

    for (int i = startIndex; i < lines.length; i++) {
      final line = lines[i].trim();
      if (line.isEmpty) continue;
      final parts = _splitCsvLine(line);
      if (parts.isEmpty) continue;

      final title = titleIdx < parts.length ? parts[titleIdx] : parts.first;
      final artist = artistIdx < parts.length ? parts[artistIdx] : '';
      final album = albumIdx < parts.length ? parts[albumIdx] : '';
      final durationMs = (durationIdx >= 0 && durationIdx < parts.length)
          ? _parseDuration(parts[durationIdx])
          : 0;

      if (title.isNotEmpty) {
        tracks.add(YouTubeRawTrack(
          title: title,
          artist: artist,
          album: album,
          durationMs: durationMs,
        ));
      }
    }

    return tracks;
  }

  /// Parses JSON playlist exports
  static List<YouTubeRawTrack> parseJson(String jsonContent) {
    try {
      final dynamic parsed = jsonDecode(jsonContent);
      final List<dynamic> items;
      if (parsed is List) {
        items = parsed;
      } else if (parsed is Map && parsed.containsKey('tracks') && parsed['tracks'] is List) {
        items = parsed['tracks'] as List<dynamic>;
      } else {
        return [];
      }

      final tracks = <YouTubeRawTrack>[];
      for (final item in items) {
        if (item is! Map) continue;
        final title = (item['title'] ?? item['name'] ?? item['track_name'] ?? '').toString();
        final artist = (item['artist'] ?? item['artist_name'] ?? '').toString();
        final album = (item['album'] ?? item['album_name'] ?? '').toString();
        final duration = _parseDuration(item['duration_ms'] ?? item['durationMs'] ?? item['duration']);

        if (title.isNotEmpty) {
          tracks.add(YouTubeRawTrack(
            title: title,
            artist: artist,
            album: album,
            durationMs: duration,
          ));
        }
      }
      return tracks;
    } catch (_) {
      return [];
    }
  }

  static List<YouTubeRawTrack> parseCsvText(String csv) => parseCsv(csv);
  static List<YouTubeRawTrack> parseJsonText(String json) => parseJson(json);

  /// Matches imported raw tracks against ArgonMusic sources, prioritizing lossless FLAC
  Future<YouTubeImportSummary> matchTracks(
    String playlistName,
    List<YouTubeRawTrack> rawTracks, {
    void Function(int current, int total)? onProgress,
  }) async {
    final results = <YouTubeMatchResult>[];
    int confident = 0;
    int uncertain = 0;
    int unmatched = 0;

    for (int i = 0; i < rawTracks.length; i++) {
      final raw = rawTracks[i];
      onProgress?.call(i + 1, rawTracks.length);

      final dummyTrack = Track(
        id: raw.videoId ?? 'raw_$i',
        title: raw.title,
        artistName: raw.artist,
        albumName: raw.album,
        durationMs: raw.durationMs,
        sourceProviderId: 'youtube',
      );

      Track? bestMatch;
      double score = 0.0;
      String reason = '';

      // 1. Look for direct lossless copy in local or Subsonic library
      try {
        final lossless = await repository.findLosslessMatch(dummyTrack);
        if (lossless != null) {
          bestMatch = lossless;
          score = 1.0;
          reason = 'Lossless match found (${lossless.sourceProviderId})';
        }
      } catch (_) {}

      // 1b. If the source track already carries an exact YouTube videoId, use it directly
      // instead of needlessly re-searching and risking mismatches or rate-limits.
      if (bestMatch == null &&
          raw.videoId != null &&
          raw.videoId!.trim().isNotEmpty &&
          RegExp(r'^[a-zA-Z0-9_\-]{11}$').hasMatch(raw.videoId!.trim())) {
        bestMatch = Track(
          id: raw.videoId!.trim(),
          title: raw.title,
          artistName: raw.artist.isNotEmpty ? raw.artist : 'Unknown Artist',
          albumName: raw.album,
          durationMs: raw.durationMs,
          coverUrl: raw.coverUrl ?? 'https://i.ytimg.com/vi/${raw.videoId!.trim()}/hqdefault.jpg',
          sourceProviderId: 'youtube',
        );
        score = 1.0;
        reason = 'Direct playlist track';
      }

      // 2. Otherwise search streaming catalog (for CSV/JSON/Spotify imported tracks)
      if (bestMatch == null) {
        try {
          final query = '${TrackMatcher.cleanTitle(raw.title)} ${TrackMatcher.primaryArtist(raw.artist)}'.trim();
          final searchRes = await repository.unifiedSearch(query);
          if (searchRes.tracks.isNotEmpty) {
            Track? topCandidate;
            double topScore = -1.0;
            for (final candidate in searchRes.tracks.take(6)) {
              final exact = TrackMatcher.isMatch(dummyTrack, candidate, maxDeltaMs: 12000);
              final s = exact ? 0.90 : 0.60;
              if (s > topScore) {
                topScore = s;
                topCandidate = candidate;
              }
              if (exact) break;
            }
            if (topCandidate != null) {
              bestMatch = topCandidate;
              score = topScore;
              reason = topScore >= 0.85 ? 'Exact streaming match' : 'Close match (review if needed)';
            }
          }
        } catch (_) {}
      }

      final confidence = score >= 0.70
          ? YouTubeMatchConfidence.confident
          : (score >= 0.40 ? YouTubeMatchConfidence.uncertain : YouTubeMatchConfidence.unmatched);

      if (confidence == YouTubeMatchConfidence.confident) confident++;
      if (confidence == YouTubeMatchConfidence.uncertain) uncertain++;
      if (confidence == YouTubeMatchConfidence.unmatched) unmatched++;

      results.add(YouTubeMatchResult(
        sourceTrack: raw,
        matchedTrack: bestMatch,
        confidenceScore: score,
        confidence: confidence,
        matchReason: reason.isNotEmpty ? reason : 'No compatible match found',
      ));
    }

    return YouTubeImportSummary(
      playlistName: playlistName,
      totalTracks: rawTracks.length,
      confidentCount: confident,
      uncertainCount: uncertain,
      unmatchedCount: unmatched,
      results: results,
    );
  }

  /// Saves imported matches into the SQLite AppDatabase as a user playlist
  Future<int> saveToDatabase(
    String playlistTitle,
    List<Track> tracks,
    AppDatabase database,
  ) async {
    if (tracks.isEmpty) return 0;
    final playlistId = 'pl_${DateTime.now().millisecondsSinceEpoch}';
    await database.createPlaylist(
      id: playlistId,
      name: playlistTitle,
      description: 'Imported from YouTube Music',
    );
    int added = 0;
    int sortOrder = 0;
    for (final track in tracks) {
      try {
        final entryId = 'plt_${DateTime.now().millisecondsSinceEpoch}_${sortOrder}_${track.id}';
        await database.addTrackToPlaylist(
          LocalPlaylistTracksCompanion(
            id: Value(entryId),
            playlistId: Value(playlistId),
            trackId: Value(track.id),
            trackTitle: Value(track.title),
            artistName: Value(track.artistName),
            albumName: Value(track.albumName),
            durationMs: Value(track.durationMs),
            coverUrl: Value(track.coverUrl),
            sourceProviderId: Value(track.sourceProviderId),
            isLossless: Value(track.isLossless),
            localPath: Value(track.localPath),
            sortOrder: Value(sortOrder++),
          ),
        );
        added++;
      } catch (_) {}
    }
    return added;
  }

  static List<String> _splitCsvLine(String line) {
    final result = <String>[];
    final buffer = StringBuffer();
    bool insideQuotes = false;

    for (int i = 0; i < line.length; i++) {
      final char = line[i];
      if (char == '"') {
        insideQuotes = !insideQuotes;
      } else if (char == ',' && !insideQuotes) {
        result.add(buffer.toString().trim());
        buffer.clear();
      } else {
        buffer.write(char);
      }
    }
    result.add(buffer.toString().trim());
    return result;
  }
}
