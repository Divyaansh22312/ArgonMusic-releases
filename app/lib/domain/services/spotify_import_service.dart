import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../models/music_models.dart';
import '../providers/unified_music_repository.dart';

class SpotifyRawTrack {
  final String title;
  final String artist;
  final String album;
  final int durationMs;
  final String? isrc;
  final String? spotifyId;
  final String? coverUrl;

  const SpotifyRawTrack({
    required this.title,
    required this.artist,
    this.album = '',
    this.durationMs = 0,
    this.isrc,
    this.spotifyId,
    this.coverUrl,
  });

  Map<String, dynamic> toJson() => {
    'title': title,
    'artist': artist,
    'album': album,
    'duration_ms': durationMs,
    if (isrc != null) 'isrc': isrc,
    if (spotifyId != null) 'spotify_id': spotifyId,
    if (coverUrl != null) 'cover_url': coverUrl,
  };
}

class SpotifyPlaylistData {
  final String id;
  final String name;
  final String description;
  final List<SpotifyRawTrack> tracks;

  const SpotifyPlaylistData({
    required this.id,
    required this.name,
    this.description = '',
    required this.tracks,
  });
}

enum MatchConfidence {
  confident, // >= 0.70: Auto-imported
  uncertain, // 0.40 - 0.69: Available for user review
  unmatched, // < 0.40: No reliable match found
}

class SpotifyMatchResult {
  final SpotifyRawTrack sourceTrack;
  Track? matchedTrack;
  final List<Track> candidateTracks;
  final double confidenceScore;
  final MatchConfidence confidence;
  final String matchReason;

  SpotifyMatchResult({
    required this.sourceTrack,
    this.matchedTrack,
    this.candidateTracks = const [],
    required this.confidenceScore,
    required this.confidence,
    required this.matchReason,
  });
}

class SpotifyImportSummary {
  final String playlistName;
  final int totalTracks;
  final int confidentCount;
  final int uncertainCount;
  final int unmatchedCount;
  final List<SpotifyMatchResult> results;

  const SpotifyImportSummary({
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

class SpotifyImportService {
  final UnifiedMusicRepository repository;
  final http.Client _client;

  SpotifyImportService({
    required this.repository,
    http.Client? client,
  }) : _client = client ?? http.Client();

  /// Resolves short redirect links (e.g. spotify.link / spoti.fi) to a full Spotify playlist URL.
  Future<String> resolveShortLinkIfNeeded(String input) async {
    final trimmed = input.trim();
    final uri = Uri.tryParse(trimmed);
    if (uri == null) return trimmed;
    final host = uri.host.toLowerCase();
    if (host == 'spotify.link' || host == 'spoti.fi' || host.endsWith('.spotify.link')) {
      try {
        final req = http.Request('GET', uri)..followRedirects = true;
        req.headers['User-Agent'] =
            'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';
        final streamed = await _client.send(req).timeout(const Duration(seconds: 10));
        final resolvedUrl = streamed.request?.url.toString() ?? trimmed;
        await streamed.stream.drain<void>();
        return resolvedUrl;
      } catch (_) {
        return trimmed;
      }
    }
    return trimmed;
  }

  /// Parse Spotify playlist ID from URL or URI
  static String? extractPlaylistId(String input) {
    final trimmed = input.trim();
    if (trimmed.isEmpty) return null;

    // spotify:playlist:37i9dQZF1DXcBWIGoYBM5M
    if (trimmed.startsWith('spotify:playlist:')) {
      return trimmed.replaceFirst('spotify:playlist:', '').split('?').first;
    }

    // https://open.spotify.com/playlist/37i9dQZF1DXcBWIGoYBM5M?si=...
    // https://open.spotify.com/embed/playlist/37i9dQZF1DXcBWIGoYBM5M
    final reg = RegExp(r'playlist[/:]([a-zA-Z0-9]+)');
    final match = reg.firstMatch(trimmed);
    if (match != null) {
      return match.group(1);
    }

    // Alphanumeric ID directly
    if (RegExp(r'^[a-zA-Z0-9]{15,30}$').hasMatch(trimmed)) {
      return trimmed;
    }

    return null;
  }

  static bool looksLikeSpotifyUrl(String input) {
    final lower = input.trim().toLowerCase();
    return lower.contains('spotify.com/playlist') ||
        lower.contains('spotify.com/embed/playlist') ||
        lower.startsWith('spotify:playlist:') ||
        lower.contains('spotify.link/') ||
        lower.contains('spoti.fi/');
  }

  /// Fetches playlist details from Spotify.
  /// Tries Web API if accessToken provided, else uses embed hydration scraper.
  Future<SpotifyPlaylistData> fetchPlaylist(
    String playlistId, {
    String? accessToken,
  }) async {
    // 1. If accessToken provided, call Spotify Web API with scopes:
    // playlist-read-private, playlist-read-collaborative
    if (accessToken != null && accessToken.isNotEmpty) {
      return await _fetchViaWebApi(playlistId, accessToken);
    }

    // 2. Otherwise use the public Embed Hydration Scraper (No Auth required)
    return await _fetchViaEmbed(playlistId);
  }

  Future<SpotifyPlaylistData> _fetchViaWebApi(String playlistId, String token) async {
    debugPrint('[SpotifyImport] Requesting Spotify Web API: playlistId=$playlistId, scopes=[playlist-read-private, playlist-read-collaborative]');
    final tracks = <SpotifyRawTrack>[];
    String playlistName = 'Spotify Playlist';
    String playlistDesc = '';
    int offset = 0;
    const limit = 100;
    bool hasMore = true;

    while (hasMore) {
      final endpoint = Uri.parse('https://api.spotify.com/v1/playlists/$playlistId/tracks?limit=$limit&offset=$offset');
      final resp = await _client.get(
        endpoint,
        headers: {'Authorization': 'Bearer $token'},
      );

      debugPrint('[SpotifyImport] HTTP ${resp.statusCode} for $endpoint (received ${resp.bodyBytes.length} bytes)');

      if (resp.statusCode == 403) {
        throw StateError('Spotify API 403 Forbidden: App is in Development Mode or lacks required scopes (playlist-read-private). Use CSV/pasted list fallback below.');
      }
      if (resp.statusCode == 404) {
        throw StateError('Spotify API 404: Playlist not found or is private.');
      }
      if (resp.statusCode == 401) {
        throw StateError('Spotify API 401: Token expired or invalid.');
      }
      if (resp.statusCode != 200) {
        throw StateError('Spotify API error HTTP ${resp.statusCode}: ${resp.body}');
      }

      final data = jsonDecode(resp.body) as Map<String, dynamic>;
      final items = data['items'] as List<dynamic>? ?? [];

      for (final item in items) {
        final t = item['track'];
        if (t == null) continue; // Skip null tracks
        if (t['is_local'] == true) continue; // Skip local files not available online
        if (t['type'] == 'episode') continue; // Skip podcast episodes

        final title = t['name'] as String? ?? '';
        final artistsList = t['artists'] as List<dynamic>? ?? [];
        final artist = artistsList.isNotEmpty ? (artistsList[0]['name'] as String? ?? '') : '';
        final albumObj = t['album'] as Map<String, dynamic>?;
        final album = albumObj?['name'] as String? ?? '';
        final durationMs = t['duration_ms'] as int? ?? 0;
        final isrc = t['external_ids']?['isrc'] as String?;
        final spotifyId = t['id'] as String?;

        String? coverUrl;
        final images = albumObj?['images'] as List<dynamic>?;
        if (images != null && images.isNotEmpty) {
          coverUrl = images[0]['url'] as String?;
        }

        if (title.isNotEmpty) {
          tracks.add(SpotifyRawTrack(
            title: title,
            artist: artist,
            album: album,
            durationMs: durationMs,
            isrc: isrc,
            spotifyId: spotifyId,
            coverUrl: coverUrl,
          ));
        }
      }

      final total = data['total'] as int? ?? 0;
      offset += items.length;
      hasMore = items.isNotEmpty && offset < total;
    }

    return SpotifyPlaylistData(
      id: playlistId,
      name: playlistName,
      description: playlistDesc,
      tracks: tracks,
    );
  }

  Future<SpotifyPlaylistData> _fetchViaEmbed(String playlistId) async {
    final embedUrl = Uri.parse('https://open.spotify.com/embed/playlist/$playlistId');
    debugPrint('[SpotifyImport] Fetching public Spotify embed: $embedUrl');

    final resp = await _client.get(
      embedUrl,
      headers: {
        'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36',
        'Accept': 'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
        'Accept-Language': 'en-US,en;q=0.9',
      },
    ).timeout(const Duration(seconds: 15));

    debugPrint('[SpotifyImport] Embed HTTP status: ${resp.statusCode}, bytes: ${resp.bodyBytes.length}');

    if (resp.statusCode == 404) {
      throw StateError('Spotify playlist not found or is private (HTTP 404)');
    }
    if (resp.statusCode != 200) {
      throw StateError('Failed to load Spotify playlist (HTTP ${resp.statusCode})');
    }

    final html = resp.body;
    return parseEmbedHtml(playlistId, html);
  }

  static String _cleanEmbedText(String raw) {
    return raw.replaceAll('\u00a0', ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  /// Parses playlist data from Spotify embed HTML hydration payload
  static SpotifyPlaylistData parseEmbedHtml(String playlistId, String html) {
    // 1. Look for <script id="__NEXT_DATA__" type="application/json">...</script>
    final nextDataMatch = RegExp(
      r'<script[^>]*id="__NEXT_DATA__"[^>]*>(.*?)</script>',
      dotAll: true,
    ).firstMatch(html);
    if (nextDataMatch != null) {
      final jsonStr = nextDataMatch.group(1);
      if (jsonStr != null) {
        try {
          final data = jsonDecode(jsonStr) as Map<String, dynamic>;
          final entity = data['props']?['pageProps']?['state']?['data']?['entity'];
          if (entity is Map) {
            final name = _cleanEmbedText((entity['name'] ?? entity['title'] ?? 'Spotify Playlist').toString());
            final desc = _cleanEmbedText((entity['description'] ?? '').toString());
            final trackList = entity['trackList'] as List<dynamic>? ?? const [];

            String? playlistCover;
            final coverArt = entity['coverArt'];
            if (coverArt is Map && coverArt['sources'] is List && (coverArt['sources'] as List).isNotEmpty) {
              playlistCover = (coverArt['sources'] as List).first['url']?.toString();
            }

            final tracks = <SpotifyRawTrack>[];
            for (final item in trackList) {
              if (item is! Map) continue;
              final title = _cleanEmbedText((item['title'] ?? item['name'] ?? '').toString());
              final subtitle = _cleanEmbedText((item['subtitle'] ?? '').toString());
              final durationRaw = item['duration'] ?? item['duration_ms'] ?? 0;
              final durationMs = durationRaw is num ? durationRaw.toInt() : (int.tryParse(durationRaw.toString()) ?? 0);
              final isrc = item['isrc']?.toString();
              final uri = item['uri']?.toString();
              final spotifyId = (uri != null && uri.startsWith('spotify:track:'))
                  ? uri.replaceFirst('spotify:track:', '')
                  : item['uid']?.toString();

              if (title.isNotEmpty) {
                tracks.add(SpotifyRawTrack(
                  title: title,
                  artist: subtitle,
                  durationMs: durationMs,
                  isrc: isrc,
                  spotifyId: spotifyId,
                  coverUrl: playlistCover,
                ));
              }
            }

            if (tracks.isNotEmpty) {
              return SpotifyPlaylistData(
                id: playlistId,
                name: name.isNotEmpty ? name : 'Spotify Playlist',
                description: desc,
                tracks: tracks,
              );
            }
          }
        } catch (e) {
          debugPrint('[SpotifyImport] Failed to parse __NEXT_DATA__: $e');
        }
      }
    }

    // 2. Look for base64 <script id="initial-state">...</script> (alternate Spotify embed hydration)
    final initialStateMatch = RegExp(
      r'<script[^>]*id="initial-state"[^>]*>(.*?)</script>',
      dotAll: true,
    ).firstMatch(html);
    if (initialStateMatch != null) {
      final rawB64 = (initialStateMatch.group(1) ?? '').trim();
      if (rawB64.isNotEmpty) {
        try {
          final decodedStr = utf8.decode(base64Decode(rawB64));
          final data = jsonDecode(decodedStr) as Map<String, dynamic>;
          final entity = data['data']?['entity'] ?? data['state']?['data']?['entity'];
          if (entity is Map) {
            final name = _cleanEmbedText((entity['name'] ?? entity['title'] ?? 'Spotify Playlist').toString());
            final trackList = entity['trackList'] as List<dynamic>? ?? const [];
            final tracks = <SpotifyRawTrack>[];
            for (final item in trackList) {
              if (item is! Map) continue;
              final title = _cleanEmbedText((item['title'] ?? item['name'] ?? '').toString());
              final subtitle = _cleanEmbedText((item['subtitle'] ?? '').toString());
              final durationRaw = item['duration'] ?? item['duration_ms'] ?? 0;
              final durationMs = durationRaw is num ? durationRaw.toInt() : 0;
              if (title.isNotEmpty) {
                tracks.add(SpotifyRawTrack(title: title, artist: subtitle, durationMs: durationMs));
              }
            }
            if (tracks.isNotEmpty) {
              return SpotifyPlaylistData(id: playlistId, name: name, tracks: tracks);
            }
          }
        } catch (_) {}
      }
    }

    // Secondary fallback: parse HTML title for basic metadata
    final titleMatch = RegExp(r'<title>(.*?)<\/title>', caseSensitive: false).firstMatch(html);
    String rawTitle = titleMatch?.group(1) ?? 'Spotify Playlist';
    rawTitle = rawTitle.replaceAll(' | Spotify', '').replaceAll('Spotify - ', '').trim();

    return SpotifyPlaylistData(
      id: playlistId,
      name: rawTitle.isNotEmpty ? rawTitle : 'Spotify Playlist',
      description: 'Imported from Spotify ($playlistId)',
      tracks: const [],
    );
  }

  /// Parse tracks from a CSV file / export (e.g. Exportify / Soundiiz format)
  static List<SpotifyRawTrack> parseCsv(String csvContent) {
    final lines = const LineSplitter().convert(csvContent);
    if (lines.isEmpty) return const [];

    final tracks = <SpotifyRawTrack>[];
    int titleIdx = -1;
    int artistIdx = -1;
    int albumIdx = -1;
    int durationIdx = -1;
    int isrcIdx = -1;

    // Header inspection
    final headerCols = _splitCsvLine(lines[0]);
    for (int i = 0; i < headerCols.length; i++) {
      final h = headerCols[i].toLowerCase().trim().replaceAll('"', '');
      if (h == 'track name' || h == 'title' || h == 'song' || h == 'name') {
        titleIdx = i;
      } else if (h.contains('artist')) {
        artistIdx = i;
      } else if (h.contains('album')) {
        albumIdx = i;
      } else if (h.contains('duration') || h == 'ms') {
        durationIdx = i;
      } else if (h == 'isrc') {
        isrcIdx = i;
      }
    }

    // If headers not found, default to standard Exportify: 0: Spotify ID, 1: Track Name, 2: Artist, 3: Album
    if (titleIdx == -1 && headerCols.length >= 2) {
      titleIdx = 0;
      artistIdx = 1;
    }

    final startLine = (titleIdx != -1 && lines[0].toLowerCase().contains('artist')) ? 1 : 0;

    for (int i = startLine; i < lines.length; i++) {
      final line = lines[i].trim();
      if (line.isEmpty) continue;
      final cols = _splitCsvLine(line);
      if (cols.isEmpty) continue;

      final title = titleIdx >= 0 && titleIdx < cols.length ? cols[titleIdx].trim() : '';
      final artist = artistIdx >= 0 && artistIdx < cols.length ? cols[artistIdx].trim() : '';
      final album = albumIdx >= 0 && albumIdx < cols.length ? cols[albumIdx].trim() : '';
      int durMs = 0;
      if (durationIdx >= 0 && durationIdx < cols.length) {
        final dStr = cols[durationIdx].trim();
        durMs = int.tryParse(dStr) ?? 0;
        // In case duration was in seconds e.g. "212"
        if (durMs > 0 && durMs < 1000) {
          durMs *= 1000;
        }
      }
      final isrc = isrcIdx >= 0 && isrcIdx < cols.length ? cols[isrcIdx].trim() : null;

      if (title.isNotEmpty) {
        tracks.add(SpotifyRawTrack(
          title: title,
          artist: artist,
          album: album,
          durationMs: durMs,
          isrc: isrc?.isNotEmpty == true ? isrc : null,
        ));
      }
    }

    return tracks;
  }

  static List<String> _splitCsvLine(String line) {
    final result = <String>[];
    final sb = StringBuffer();
    bool inQuotes = false;

    for (int i = 0; i < line.length; i++) {
      final c = line[i];
      if (c == '"') {
        inQuotes = !inQuotes;
      } else if ((c == ',' || c == ';') && !inQuotes) {
        result.add(sb.toString().trim());
        sb.clear();
      } else {
        sb.write(c);
      }
    }
    result.add(sb.toString().trim());
    return result;
  }

  /// Parse tracks from JSON export array
  static List<SpotifyRawTrack> parseJson(String jsonContent) {
    try {
      final decoded = jsonDecode(jsonContent);
      final list = decoded is List ? decoded : (decoded is Map ? (decoded['tracks'] ?? decoded['items'] ?? []) : []);
      final tracks = <SpotifyRawTrack>[];

      for (final item in list) {
        if (item is Map<String, dynamic>) {
          final title = item['title'] ?? item['name'] ?? item['track_name'] ?? '';
          final artist = item['artist'] ?? item['artist_name'] ?? item['artists'] ?? '';
          final album = item['album'] ?? item['album_name'] ?? '';
          final durationMs = item['duration_ms'] ?? item['duration'] ?? 0;
          final isrc = item['isrc'];

          if (title.toString().trim().isNotEmpty) {
            tracks.add(SpotifyRawTrack(
              title: title.toString().trim(),
              artist: artist is List ? artist.join(', ') : artist.toString().trim(),
              album: album.toString().trim(),
              durationMs: durationMs is int ? durationMs : (int.tryParse(durationMs.toString()) ?? 0),
              isrc: isrc?.toString(),
            ));
          }
        }
      }
      return tracks;
    } catch (_) {
      return const [];
    }
  }

  /// Parse pasted text lines (e.g. "Artist - Title", "Title by Artist", or numbered lines)
  static List<SpotifyRawTrack> parsePastedText(String text) {
    final lines = const LineSplitter().convert(text);
    final tracks = <SpotifyRawTrack>[];

    for (final rawLine in lines) {
      var line = rawLine.trim();
      if (line.isEmpty) continue;

      // Remove leading numbering like "1. ", "01 - ", "[1] ", "2 - "
      line = line.replaceFirst(RegExp(r'^\s*\[?\d+[\]\.\)\-\:\s]+\s*'), '').trim();

      String title = '';
      String artist = '';

      if (line.contains(' - ')) {
        final parts = line.split(' - ');
        artist = parts[0].trim();
        title = parts.sublist(1).join(' - ').trim();
      } else if (line.contains(' by ')) {
        final parts = line.split(' by ');
        title = parts[0].trim();
        artist = parts.sublist(1).join(' by ').trim();
      } else if (line.contains(' – ')) {
        final parts = line.split(' – ');
        artist = parts[0].trim();
        title = parts.sublist(1).join(' – ').trim();
      } else {
        title = line;
      }

      if (title.isNotEmpty) {
        tracks.add(SpotifyRawTrack(
          title: title,
          artist: artist,
        ));
      }
    }

    return tracks;
  }

  /// Computes a composite match score [0.0, 1.0] between Spotify track and candidate YouTube track.
  static double scoreTrackMatch(SpotifyRawTrack source, Track candidate) {
    // 1. ISRC exact match bonus
    if (source.isrc != null && source.isrc!.isNotEmpty && candidate.id.isNotEmpty) {
      // If ISRC matches exactly, score is 1.0
      // (Future: when ISRC exposed by provider)
    }

    // 2. Title similarity (weight 0.45)
    final sTitle = _normalizeString(source.title);
    final cTitle = _normalizeString(candidate.title);
    double titleScore = 0.0;
    if (sTitle == cTitle) {
      titleScore = 1.0;
    } else if (cTitle.contains(sTitle) || sTitle.contains(cTitle)) {
      titleScore = 0.85;
    } else {
      titleScore = _tokenOverlap(sTitle, cTitle);
    }

    // 3. Artist similarity (weight 0.35)
    final sArtist = _normalizeString(source.artist);
    final cArtist = _normalizeString(candidate.artistName);
    double artistScore = 0.0;
    if (sArtist.isEmpty) {
      artistScore = 0.5; // Neutral if source had no artist
    } else if (sArtist == cArtist) {
      artistScore = 1.0;
    } else if (cArtist.contains(sArtist) || sArtist.contains(cArtist)) {
      artistScore = 0.85;
    } else {
      artistScore = _tokenOverlap(sArtist, cArtist);
    }

    // 4. Duration similarity (weight 0.20)
    double durationScore = 0.7; // default neutral if duration is unknown
    if (source.durationMs > 0 && candidate.durationMs > 0) {
      final delta = (source.durationMs - candidate.durationMs).abs();
      if (delta <= 5000) {
        durationScore = 1.0; // Within 5s
      } else if (delta <= 15000) {
        durationScore = 0.8; // Within 15s
      } else if (delta <= 30000) {
        durationScore = 0.5; // Within 30s
      } else if (delta <= 60000) {
        durationScore = 0.2; // Within 60s
      } else if (delta <= 180000) {
        durationScore = -0.5; // Moderate mismatch (1-3 min)
      } else {
        durationScore = -2.0; // Severe duration mismatch (e.g. 1-hour mix vs 3-minute song)
      }
    }

    final total = (titleScore * 0.45) + (artistScore * 0.35) + (durationScore * 0.20);
    return total.clamp(0.0, 1.0);
  }

  static String _normalizeString(String s) {
    return s
        .toLowerCase()
        .replaceAll(RegExp(r'\([^)]*\)'), '') // remove parenthesized annotations
        .replaceAll(RegExp(r'\[[^\]]*\]'), '') // remove bracketed annotations
        .replaceAll(RegExp(r'[^a-z0-9\s]'), '') // remove punctuation
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  static double _tokenOverlap(String a, String b) {
    final setA = a.split(' ').where((w) => w.length > 1).toSet();
    final setB = b.split(' ').where((w) => w.length > 1).toSet();
    if (setA.isEmpty || setB.isEmpty) return 0.0;
    final intersection = setA.intersection(setB).length;
    final union = setA.union(setB).length;
    return union > 0 ? (intersection / union) : 0.0;
  }

  /// Matches a single Spotify track against streaming catalog
  Future<SpotifyMatchResult> matchTrack(SpotifyRawTrack source) async {
    final cleanArtist = _cleanEmbedText(source.artist);
    final cleanTitle = _cleanEmbedText(source.title);
    final query = cleanArtist.isNotEmpty ? '$cleanArtist $cleanTitle' : cleanTitle;

    try {
      var searchRes = await repository.unifiedSearch(query);
      if (searchRes.tracks.isEmpty && cleanArtist.isNotEmpty) {
        // Retry with title + primary artist only (drops featured artists that hurt search)
        final primaryArtist = cleanArtist.split(RegExp(r'[,&]|feat\.|ft\.', caseSensitive: false)).first.trim();
        searchRes = await repository.unifiedSearch('$cleanTitle $primaryArtist'.trim());
      }
      if (searchRes.tracks.isEmpty) {
        return SpotifyMatchResult(
          sourceTrack: source,
          confidenceScore: 0.0,
          confidence: MatchConfidence.unmatched,
          matchReason: 'No search results found in streaming catalog',
        );
      }

      // Score each candidate track
      Track? bestTrack;
      double bestScore = -1.0;

      for (final candidate in searchRes.tracks) {
        final score = scoreTrackMatch(source, candidate);
        if (score > bestScore) {
          bestScore = score;
          bestTrack = candidate;
        }
      }

      if (bestTrack == null || bestScore < 0.40) {
        return SpotifyMatchResult(
          sourceTrack: source,
          candidateTracks: searchRes.tracks.take(5).toList(),
          confidenceScore: bestScore.clamp(0.0, 1.0),
          confidence: MatchConfidence.unmatched,
          matchReason: 'Low candidate confidence score (${(bestScore * 100).toStringAsFixed(0)}%)',
        );
      }

      final isConfident = bestScore >= 0.70;
      return SpotifyMatchResult(
        sourceTrack: source,
        matchedTrack: bestTrack,
        candidateTracks: searchRes.tracks.take(5).toList(),
        confidenceScore: bestScore,
        confidence: isConfident ? MatchConfidence.confident : MatchConfidence.uncertain,
        matchReason: isConfident
            ? 'Confident match (${(bestScore * 100).toStringAsFixed(0)}% match score)'
            : 'Uncertain match (${(bestScore * 100).toStringAsFixed(0)}% match score)',
      );
    } catch (e) {
      return SpotifyMatchResult(
        sourceTrack: source,
        confidenceScore: 0.0,
        confidence: MatchConfidence.unmatched,
        matchReason: 'Search failed: $e',
      );
    }
  }

  /// Batch match with progress callback, rate limiting, and resume support
  Stream<SpotifyMatchResult> matchAllTracks(
    List<SpotifyRawTrack> tracks, {
    Duration delayBetweenRequests = const Duration(milliseconds: 60),
    int startIndex = 0,
  }) async* {
    for (int i = startIndex; i < tracks.length; i++) {
      final track = tracks[i];
      final res = await matchTrack(track);
      yield res;
      if (delayBetweenRequests.inMilliseconds > 0 && i < tracks.length - 1) {
        await Future.delayed(delayBetweenRequests);
      }
    }
  }
}
