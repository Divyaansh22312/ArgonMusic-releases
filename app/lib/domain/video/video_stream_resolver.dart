import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../../core/settings/app_settings.dart';
import '../downloads/download_manager.dart';

class VideoSyncSegment {
  final int primaryStartMs;
  final int counterpartStartMs;
  final int durationMs;

  const VideoSyncSegment({
    required this.primaryStartMs,
    required this.counterpartStartMs,
    required this.durationMs,
  });
}

class VideoAlignmentInfo {
  final List<VideoSyncSegment> segments;
  final int autoOffsetMs;
  final String source;

  const VideoAlignmentInfo({
    this.segments = const [],
    this.autoOffsetMs = 0,
    this.source = 'none',
  });

  bool get hasAlignment => segments.isNotEmpty || autoOffsetMs != 0;

  /// Maps an audio master-clock position (ms) to the corresponding music video timestamp (ms),
  /// honoring YouTube Music piecewise `segmentMap` (skipping MV intros/skits/intermissions)
  /// or a scalar intro offset + user fine-tune offset.
  int mapAudioToVideoMs(int audioPosMs, {int userOffsetMs = 0, int maxVideoDurationMs = 86400000}) {
    final maxDur = maxVideoDurationMs > 0 ? maxVideoDurationMs : 86400000;
    if (segments.isNotEmpty) {
      VideoSyncSegment? active;
      for (final seg in segments) {
        if (audioPosMs >= seg.primaryStartMs &&
            audioPosMs <= seg.primaryStartMs + seg.durationMs) {
          active = seg;
          break;
        }
      }
      if (active != null) {
        final mapped = active.counterpartStartMs + (audioPosMs - active.primaryStartMs) + userOffsetMs;
        return mapped.clamp(0, maxDur);
      }
      // Extrapolate from nearest segment (before first or after last)
      final ref = audioPosMs < segments.first.primaryStartMs ? segments.first : segments.last;
      final mapped = ref.counterpartStartMs + (audioPosMs - ref.primaryStartMs) + userOffsetMs;
      return mapped.clamp(0, maxDur);
    }
    return (audioPosMs + autoOffsetMs + userOffsetMs).clamp(0, maxDur);
  }
}

class ResolvedVideoStream {
  final String url;
  final int width;
  final int height;
  final int bitrate;
  final String qualityLabel;
  final String mimeType;
  final Map<String, String> httpHeaders;
  final List<ResolvedVideoStream> fallbacks;
  final List<int> availableHeights;
  final String matchedTitle;
  final bool hasAudio;
  final String? resolvedVideoId;
  final String? companionAudioUrl;
  final VideoAlignmentInfo alignment;
  final int contentLength;
  final int durationMs;

  const ResolvedVideoStream({
    required this.url,
    required this.width,
    required this.height,
    required this.bitrate,
    required this.qualityLabel,
    required this.mimeType,
    this.httpHeaders = const {},
    this.fallbacks = const [],
    this.availableHeights = const [],
    this.matchedTitle = '',
    this.hasAudio = true,
    this.resolvedVideoId,
    this.companionAudioUrl,
    this.alignment = const VideoAlignmentInfo(),
    this.contentLength = 0,
    this.durationMs = 0,
  });

  ResolvedVideoStream copyWith({
    String? url,
    Map<String, String>? httpHeaders,
    String? resolvedVideoId,
    String? companionAudioUrl,
    VideoAlignmentInfo? alignment,
    List<int>? availableHeights,
    List<ResolvedVideoStream>? fallbacks,
    int? durationMs,
  }) {
    return ResolvedVideoStream(
      url: url ?? this.url,
      width: width,
      height: height,
      bitrate: bitrate,
      qualityLabel: qualityLabel,
      mimeType: mimeType,
      httpHeaders: httpHeaders ?? this.httpHeaders,
      fallbacks: fallbacks ?? this.fallbacks,
      availableHeights: availableHeights ?? this.availableHeights,
      matchedTitle: matchedTitle,
      hasAudio: hasAudio,
      resolvedVideoId: resolvedVideoId ?? this.resolvedVideoId,
      companionAudioUrl: companionAudioUrl ?? this.companionAudioUrl,
      alignment: alignment ?? this.alignment,
      contentLength: contentLength,
      durationMs: durationMs ?? this.durationMs,
    );
  }

  double get aspectRatio => height > 0 ? width / height : 16 / 9;
}

class _ProxiedStreamEntry {
  final String url;
  final Map<String, String> headers;
  final String mimeType;
  int contentLength;

  _ProxiedStreamEntry({
    required this.url,
    required this.headers,
    required this.mimeType,
    required this.contentLength,
  });
}

class _HlsVariant {
  final int width;
  final int height;
  final int bandwidth;
  final String codecs;
  final String streamInfLine;
  final String playlistUrl;

  const _HlsVariant({
    required this.width,
    required this.height,
    required this.bandwidth,
    required this.codecs,
    required this.streamInfLine,
    required this.playlistUrl,
  });
}

/// Resolves 720p/1080p Official Music Videos & Official Lyric Videos via YouTube InnerTube.
/// Serves filtered HD-only HLS master playlists (>= 720p with built-in AAC audio) over a
/// loopback HTTP server so players never drop to 360p and rejects random / non-official uploads.
class VideoStreamResolver {
  static final VideoStreamResolver _instance = VideoStreamResolver._internal();
  factory VideoStreamResolver({http.Client? httpClient}) {
    if (httpClient != null) {
      _instance.httpClient = httpClient;
    }
    return _instance;
  }
  VideoStreamResolver._internal();

  void trimCaches() {
    if (_cache.length > 24) _cache.clear();
    if (_counterpartCache.length > 48) _counterpartCache.clear();
    if (_counterpartSegmentsCache.length > 32) _counterpartSegmentsCache.clear();
    if (_sponsorBlockSegmentsCache.length > 32) _sponsorBlockSegmentsCache.clear();
    if (_sponsorBlockIntroCache.length > 48) _sponsorBlockIntroCache.clear();
    if (_availabilityCache.length > 64) _availabilityCache.clear();
    if (_hlsPlaylists.length > 12) _hlsPlaylists.clear();
    if (_proxiedStreams.length > 24) _proxiedStreams.clear();
  }

  http.Client httpClient = http.Client();
  final Map<String, ResolvedVideoStream> _cache = {};
  final Map<String, String?> _counterpartCache = {};
  final Map<String, List<VideoSyncSegment>> _counterpartSegmentsCache = {};
  final Map<String, List<VideoSyncSegment>> _sponsorBlockSegmentsCache = {};
  final Map<String, int> _sponsorBlockIntroCache = {};
  final Map<String, String?> _availabilityCache = {};
  final Map<String, String> _hlsPlaylists = {};
  final Map<String, _ProxiedStreamEntry> _proxiedStreams = {};
  HttpServer? _hlsServer;
  HttpClient? _proxyHttpClient;
  int? _hlsPort;
  String? _cachedVisitorData;
  int _cachedSts = 20779;
  DateTime? _visitorFetchedAt;

  static const String _playerEndpoint = 'https://www.youtube.com/youtubei/v1/player?prettyPrint=false';
  static const String _searchEndpoint = 'https://www.youtube.com/youtubei/v1/search?prettyPrint=false';
  static const String _ytmNextEndpoint = 'https://music.youtube.com/youtubei/v1/next?prettyPrint=false';

  static ({int minHeight, int maxHeight}) qualityBounds(
    String qualityPreference, {
    bool isMobile = false,
    bool isTv = false,
  }) {
    final norm = AppSettings.normalizeMusicVideoQuality(qualityPreference);
    switch (norm) {
      case 'Data Saver':
      case '360p':
        return (minHeight: 240, maxHeight: 360);
      case '480p':
        return (minHeight: 360, maxHeight: 480);
      case '720p':
        return (minHeight: 480, maxHeight: 720);
      case '1080p':
        return (minHeight: 720, maxHeight: 1080);
      case '1440p':
        return (minHeight: 720, maxHeight: 1440);
      case '2160p':
        return (minHeight: 720, maxHeight: 2160);
      case 'Auto':
      default:
        if (isTv) return (minHeight: 720, maxHeight: 2160);
        return isMobile
            ? (minHeight: 360, maxHeight: 720)
            : (minHeight: 480, maxHeight: 1080);
    }
  }

  /// Human-readable quality label matching Argon TV indicators (4K, 2K, 1080p, etc.).
  static String formatQualityBadge(int height, {String? fallbackLabel}) {
    if (height >= 2160) return '4K · 2160p';
    if (height >= 1440) return '2K · 1440p';
    if (height >= 1080) return '1080p';
    if (height >= 720) return '720p';
    if (height >= 480) return '480p';
    if (height >= 360) return '360p';
    return (fallbackLabel != null && fallbackLabel.isNotEmpty)
        ? fallbackLabel
        : '${height}p';
  }

  /// Extracts a counterpart video ID (`MUSIC_VIDEO_TYPE_OMV` / video counterpart) AND its
  /// piecewise timestamp `segmentMap` from an InnerTube `/next` response.
  @visibleForTesting
  static ({String? videoId, List<VideoSyncSegment> segments}) extractCounterpartWithSegments(
    Map<String, dynamic> nextJson,
  ) {
    String? found;
    final segments = <VideoSyncSegment>[];

    void parseSegmentMap(dynamic segMap) {
      if (segMap is! Map) return;
      final list = segMap['segment'] as List?;
      if (list == null) return;
      for (final entry in list) {
        if (entry is! Map) continue;
        final pStart = int.tryParse(entry['primaryVideoStartTimeMilliseconds']?.toString() ?? '');
        final cStart = int.tryParse(entry['counterpartVideoStartTimeMilliseconds']?.toString() ?? '');
        final dur = int.tryParse(entry['durationMilliseconds']?.toString() ?? '');
        if (pStart != null && cStart != null && dur != null && dur > 0) {
          segments.add(VideoSyncSegment(
            primaryStartMs: pStart,
            counterpartStartMs: cStart,
            durationMs: dur,
          ));
        }
      }
      segments.sort((a, b) => a.primaryStartMs.compareTo(b.primaryStartMs));
    }

    void walk(dynamic node) {
      if (found != null) return;
      if (node is Map) {
        final wrapper = node['playlistPanelVideoWrapperRenderer'];
        if (wrapper is Map) {
          final counterparts = wrapper['counterpart'] as List?;
          if (counterparts != null) {
            for (final cp in counterparts) {
              if (cp is! Map) continue;
              final cpRenderer = cp['counterpartRenderer']?['playlistPanelVideoRenderer'] as Map?;
              if (cpRenderer != null) {
                final nav = cpRenderer['navigationEndpoint']?['watchEndpoint'] as Map?;
                final vId = (cpRenderer['videoId'] ?? nav?['videoId'])?.toString() ?? '';
                final mvType = nav?['watchEndpointMusicSupportedConfigs']
                        ?['watchEndpointMusicConfig']?['musicVideoType']
                    ?.toString();
                if (RegExp(r'^[a-zA-Z0-9_-]{11}$').hasMatch(vId) &&
                    (mvType == null || mvType != 'MUSIC_VIDEO_TYPE_ATV')) {
                  found = vId;
                  parseSegmentMap(cp['segmentMap']);
                  if (segments.isEmpty) {
                    parseSegmentMap(cp['counterpartRenderer']?['segmentMap']);
                  }
                  return;
                }
              }
            }
          }
        }
        for (final v in node.values) {
          walk(v);
          if (found != null) return;
        }
      } else if (node is List) {
        for (final item in node) {
          walk(item);
          if (found != null) return;
        }
      }
    }

    walk(nextJson);
    return (videoId: found, segments: segments);
  }

  /// Extracts a counterpart video ID (`MUSIC_VIDEO_TYPE_OMV` / video counterpart) from an InnerTube `/next` response.
  @visibleForTesting
  static String? extractCounterpartVideoId(Map<String, dynamic> nextJson) {
    return extractCounterpartWithSegments(nextJson).videoId;
  }

  /// Converts SponsorBlock `music_offtopic` skip segments `[startSec, endSec]` into continuous
  /// piecewise music segments mapping audio timestamps -> music video timestamps, skipping both
  /// intro skits AND mid-song intermissions/outros cleanly.
  @visibleForTesting
  static List<VideoSyncSegment> buildSponsorBlockSyncSegments(
    List<({int startMs, int endMs})> offtopicGaps, {
    int mvDurationMs = 0,
    int trackDurationMs = 0,
  }) {
    if (offtopicGaps.isEmpty) return const [];
    final sorted = List<({int startMs, int endMs})>.from(offtopicGaps)
      ..sort((a, b) => a.startMs.compareTo(b.startMs));
    final merged = <({int startMs, int endMs})>[];
    for (final g in sorted) {
      if (g.endMs <= g.startMs + 800) continue;
      if (merged.isEmpty || g.startMs > merged.last.endMs + 500) {
        merged.add(g);
      } else if (g.endMs > merged.last.endMs) {
        merged[merged.length - 1] = (startMs: merged.last.startMs, endMs: g.endMs);
      }
    }
    if (merged.isEmpty) return const [];

    final effectiveMvEndMs = mvDurationMs > 0
        ? mvDurationMs
        : (trackDurationMs > 0 ? trackDurationMs + 180000 : merged.last.endMs + 240000);

    final segments = <VideoSyncSegment>[];
    int primaryCursor = 0;
    int counterpartCursor = 0;
    for (final gap in merged) {
      if (gap.startMs > counterpartCursor + 500) {
        final dur = gap.startMs - counterpartCursor;
        segments.add(VideoSyncSegment(
          primaryStartMs: primaryCursor,
          counterpartStartMs: counterpartCursor,
          durationMs: dur,
        ));
        primaryCursor += dur;
      }
      if (gap.endMs > counterpartCursor) {
        counterpartCursor = gap.endMs;
      }
    }
    if (effectiveMvEndMs > counterpartCursor + 500) {
      segments.add(VideoSyncSegment(
        primaryStartMs: primaryCursor,
        counterpartStartMs: counterpartCursor,
        durationMs: effectiveMvEndMs - counterpartCursor,
      ));
    }
    return segments;
  }

  /// Queries SponsorBlock's public `music_offtopic` API for intro + mid-song + outro non-music segments.
  Future<({int introOffsetMs, List<VideoSyncSegment> segments})> fetchSponsorBlockAlignment(
    String mvVideoId, {
    int mvDurationMs = 0,
    int trackDurationMs = 0,
  }) async {
    final id = mvVideoId.trim();
    if (!RegExp(r'^[a-zA-Z0-9_-]{11}$').hasMatch(id)) {
      return (introOffsetMs: 0, segments: const <VideoSyncSegment>[]);
    }
    if (_sponsorBlockSegmentsCache.containsKey(id)) {
      return (
        introOffsetMs: _sponsorBlockIntroCache[id] ?? 0,
        segments: _sponsorBlockSegmentsCache[id]!,
      );
    }
    try {
      final uri = Uri.parse(
        'https://sponsor.ajay.app/api/skipSegments?videoID=$id&categories=%5B%22music_offtopic%22%5D',
      );
      final resp = await httpClient.get(uri).timeout(const Duration(milliseconds: 4500));
      if (resp.statusCode == 200 && resp.body.isNotEmpty) {
        final decoded = jsonDecode(resp.body);
        if (decoded is List) {
          int introEndMs = 0;
          int reportedVideoDurMs = mvDurationMs;
          final gaps = <({int startMs, int endMs})>[];
          for (final item in decoded) {
            if (item is Map && item['segment'] is List) {
              final votes = (item['votes'] as num?)?.toInt() ?? 0;
              final locked = (item['locked'] as num?)?.toInt() ?? 0;
              if (votes < 0 && locked == 0) continue;
              final vdSec = (item['videoDuration'] as num?)?.toDouble() ?? 0.0;
              if (vdSec > 0 && reportedVideoDurMs <= 0) {
                reportedVideoDurMs = (vdSec * 1000).round();
              }
              final seg = item['segment'] as List;
              if (seg.length >= 2) {
                final startSec = (seg[0] as num?)?.toDouble() ?? 999.0;
                final endSec = (seg[1] as num?)?.toDouble() ?? 0.0;
                if (endSec > startSec + 1.0) {
                  final startMs = (startSec * 1000).round();
                  final endMs = (endSec * 1000).round();
                  gaps.add((startMs: startMs, endMs: endMs));
                  if (startSec <= 3.5 && endSec <= 120.0 && endMs > introEndMs) {
                    introEndMs = endMs;
                  }
                }
              }
            }
          }
          final builtSegments = buildSponsorBlockSyncSegments(
            gaps,
            mvDurationMs: reportedVideoDurMs,
            trackDurationMs: trackDurationMs,
          );
          _sponsorBlockIntroCache[id] = introEndMs;
          _sponsorBlockSegmentsCache[id] = builtSegments;
          return (introOffsetMs: introEndMs, segments: builtSegments);
        }
      }
    } catch (_) {}
    _sponsorBlockIntroCache[id] = 0;
    _sponsorBlockSegmentsCache[id] = const [];
    return (introOffsetMs: 0, segments: const <VideoSyncSegment>[]);
  }

  /// Queries SponsorBlock's public `music_offtopic` API to detect non-music intro skits
  /// at the start of an official music video (e.g. `[0.0, 24.5s]` -> returns `24500`).
  Future<int> fetchSponsorBlockIntroOffsetMs(String mvVideoId) async {
    final res = await fetchSponsorBlockAlignment(mvVideoId);
    return res.introOffsetMs;
  }

  /// Queries YouTube Music's `/next` endpoint for the official music video counterpart of an audio track ID.
  Future<String?> resolveCounterpartVideoId(String trackId) async {
    final trimmed = trackId.trim();
    if (!RegExp(r'^[a-zA-Z0-9_-]{11}$').hasMatch(trimmed)) return null;
    if (_counterpartCache.containsKey(trimmed)) {
      return _counterpartCache[trimmed];
    }
    try {
      final resp = await httpClient.post(
        Uri.parse(_ytmNextEndpoint),
        headers: const {
          'Content-Type': 'application/json',
          'Origin': 'https://music.youtube.com',
          'User-Agent':
              'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36',
        },
        body: jsonEncode({
          'context': {
            'client': {
              'clientName': 'WEB_REMIX',
              'clientVersion': '1.20260707.12.00',
              'hl': 'en',
              'gl': 'US',
            },
          },
          'videoId': trimmed,
          'playlistId': 'RDAMVM$trimmed',
          'isAudioOnly': true,
          'enablePersistentPlaylistPanel': true,
        }),
      ).timeout(const Duration(seconds: 7));
      if (resp.statusCode == 200) {
        final json = jsonDecode(resp.body) as Map<String, dynamic>;
        final parsed = extractCounterpartWithSegments(json);
        _counterpartCache[trimmed] = parsed.videoId;
        if (parsed.videoId != null && parsed.segments.isNotEmpty) {
          _counterpartSegmentsCache['${trimmed}_${parsed.videoId}'] = parsed.segments;
        }
        return parsed.videoId;
      }
    } catch (e) {
      debugPrint('[VideoStreamResolver] resolveCounterpartVideoId note: $e');
    }
    _counterpartCache[trimmed] = null;
    return null;
  }

  /// Probes whether a track has an official music video or lyric video available so UI toggles can hide cleanly.
  Future<String?> probeVideoAvailability({
    required String videoId,
    required String title,
    String? artist,
    int trackDurationMs = 0,
    String? musicVideoType,
  }) async {
    final trimmed = videoId.trim();
    final isValidId = RegExp(r'^[a-zA-Z0-9_-]{11}$').hasMatch(trimmed);
    if (isValidId &&
        (musicVideoType == 'MUSIC_VIDEO_TYPE_OMV' ||
            musicVideoType == 'MUSIC_VIDEO_TYPE_UGC')) {
      return trimmed;
    }
    final cacheKey = '${trimmed}_${title}_${artist ?? ""}';
    if (_availabilityCache.containsKey(cacheKey)) {
      return _availabilityCache[cacheKey];
    }
    String? resolved;
    if (isValidId) {
      resolved = await resolveCounterpartVideoId(trimmed);
    }
    if (resolved == null && title.trim().isNotEmpty) {
      resolved = await searchVideoId(
        title: title,
        artist: artist,
        trackDurationMs: trackDurationMs,
      );
    }
    _availabilityCache[cacheKey] = resolved;
    return resolved;
  }

  @visibleForTesting
  static void seedProbeCacheForTesting({
    required String videoId,
    required String title,
    String? artist,
    String? resolvedVideoId,
  }) {
    final cacheKey = '${videoId.trim()}_${title}_${artist ?? ""}';
    _instance._availabilityCache[cacheKey] = resolvedVideoId;
  }

  Future<({String visitorData, int sts})> _ensureVisitorSession(String videoId) async {
    final now = DateTime.now();
    if (_cachedVisitorData != null &&
        _cachedVisitorData!.isNotEmpty &&
        _visitorFetchedAt != null &&
        now.difference(_visitorFetchedAt!).inMinutes < 15) {
      return (visitorData: _cachedVisitorData!, sts: _cachedSts);
    }
    // 1. Primary: InnerTube /visitor_id endpoint (reliable & fast, matches rust_core innertube.rs)
    try {
      final vdResp = await httpClient.post(
        Uri.parse('https://www.youtube.com/youtubei/v1/visitor_id?prettyPrint=false'),
        headers: const {
          'Content-Type': 'application/json',
          'X-Youtube-Client-Name': '5',
          'X-Youtube-Client-Version': '20.10.4',
          'User-Agent':
              'com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)',
        },
        body: jsonEncode({
          'context': {
            'client': {
              'clientName': 'IOS',
              'clientVersion': '20.10.4',
              'hl': 'en',
              'gl': 'US',
            },
          },
        }),
      ).timeout(const Duration(seconds: 6));
      if (vdResp.statusCode == 200 && vdResp.body.isNotEmpty) {
        final vdJson = jsonDecode(vdResp.body) as Map<String, dynamic>;
        final vd = vdJson['responseContext']?['visitorData']?.toString() ?? '';
        if (vd.isNotEmpty) {
          _cachedVisitorData = vd;
          _visitorFetchedAt = now;
          return (visitorData: vd, sts: _cachedSts);
        }
      }
    } catch (e) {
      debugPrint('[VideoStreamResolver] visitor_id endpoint note: $e');
    }

    // 2. Fallback: watch HTML scrape for VISITOR_DATA and signatureTimestamp
    try {
      final resp = await httpClient.get(
        Uri.parse('https://www.youtube.com/watch?v=$videoId'),
        headers: const {
          'User-Agent':
              'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36',
          'Accept-Language': 'en-US,en;q=0.9',
        },
      ).timeout(const Duration(seconds: 7));
      if (resp.statusCode == 200) {
        final html = resp.body;
        final vdMatch = RegExp(r'"VISITOR_DATA"\s*:\s*"([^"]+)"').firstMatch(html);
        final stsMatch = RegExp(r'"STS"\s*:\s*(\d+)').firstMatch(html);
        if (vdMatch != null && vdMatch.group(1)!.isNotEmpty) {
          _cachedVisitorData = vdMatch.group(1);
          _visitorFetchedAt = now;
        }
        if (stsMatch != null) {
          _cachedSts = int.tryParse(stsMatch.group(1)!) ?? _cachedSts;
        }
      }
    } catch (e) {
      debugPrint('[VideoStreamResolver] _ensureVisitorSession note: $e');
    }
    return (visitorData: _cachedVisitorData ?? '', sts: _cachedSts);
  }

  static final RegExp _parensNoise = RegExp(
    r'(\([^)]*\)|\[[^\]]*\])',
    caseSensitive: false,
  );
  static final RegExp _featNoise = RegExp(
    r'\b(feat\.?|ft\.?|featuring)\b.*$',
    caseSensitive: false,
  );
  static final RegExp _editionSuffixNoise = RegExp(
    r'\s*[-–—|]\s*(?:\d{4}\s+)?(?:remaster(?:ed)?(?:\s*\d{4})?|radio edit|single version|album version|original mix|extended mix|clean|explicit|bonus track|deluxe|from\s+["\x27].*|soundtrack).*$',
    caseSensitive: false,
  );

  static String _normalizeForTokens(String raw) {
    return raw
        .toLowerCase()
        .replaceAll(_parensNoise, ' ')
        .replaceAll(_featNoise, ' ')
        .replaceAll(_editionSuffixNoise, ' ')
        .replaceAll(RegExp(r"[^\p{L}\p{N}\s]+", unicode: true), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  static List<String> _extractTokens(String normalized, {bool keepSingleChar = false}) {
    const stopWords = {'the', 'a', 'an', 'of', 'and', 'in', 'on', 'to', 'by', 'x', 'vs'};
    final raw = normalized.split(' ').where((t) => t.isNotEmpty).toList();
    final filtered = raw
        .where((t) => (keepSingleChar || t.length >= 2) && !stopWords.contains(t))
        .toList();
    if (filtered.isNotEmpty) return filtered;
    return raw;
  }

  /// Parses YouTube duration label like "3:42" or "1:04:10" into seconds.
  static int parseDurationTextSeconds(String? text) {
    if (text == null || text.trim().isEmpty) return 0;
    final parts = text.trim().split(':').map((e) => int.tryParse(e.trim())).toList();
    if (parts.any((p) => p == null)) return 0;
    if (parts.length == 2) return parts[0]! * 60 + parts[1]!;
    if (parts.length == 3) return parts[0]! * 3600 + parts[1]! * 60 + parts[2]!;
    return 0;
  }

  /// Strictly scores whether a YouTube video result is an original Official Music Video
  /// or Official Lyric Video matching [trackTitle] and [trackArtist].
  /// Returns null (disqualified) for random videos, covers, fan edits, reactions,
  /// audio-only tracks, topic tracks, shorts, live clips, or mismatched artists/durations.
  @visibleForTesting
  static int? scoreOfficialVideoCandidate({
    required String videoTitle,
    required String channelName,
    required String trackTitle,
    String? trackArtist,
    bool isVerifiedArtistOrOfficial = false,
    bool isYtmOfficialMv = false,
    int videoDurationSec = 0,
    int trackDurationMs = 0,
  }) {
    final vTitleLow = videoTitle.toLowerCase().trim();
    final vTitleCompact = vTitleLow
        .replaceAll(RegExp(r"[^\p{L}\p{N}\s]+", unicode: true), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    final channelLow = channelName.toLowerCase().trim();
    final trackTitleLow = trackTitle.toLowerCase();

    // 1. Disqualify shorts, reactions, covers, unofficial/modified mixes, audio-only, etc.
    const hardRejectTerms = [
      '#shorts',
      'youtube shorts',
      'reaction',
      'reacts to',
      'first time hearing',
      'karaoke',
      'instrumental',
      'backing track',
      'cover by',
      'piano cover',
      'guitar cover',
      'drum cover',
      'vocal cover',
      'nightcore',
      'slowed',
      'reverb',
      'sped up',
      '8d audio',
      'bass boosted',
      'mashup',
      'tutorial',
      'piano lesson',
      'guitar lesson',
      'how to play',
      'chords',
      'official audio',
      'audio only',
      '(audio)',
      '[audio]',
      'full album',
      'teaser',
      'trailer',
      'behind the scenes',
      'making of',
      'fanmade',
      'fan made',
      'fan video',
      'amv',
      'fmv',
      'gacha',
      'roblox',
      'minecraft',
      'tiktok',
      'fancam',
      'traduction',
    ];
    for (final term in hardRejectTerms) {
      if (vTitleLow.contains(term) && !trackTitleLow.contains(term)) {
        return null;
      }
    }

    // Reject remix / live / acoustic / cover unless track itself requests that version
    for (final conditional in ['cover', 'remix', 'live at', 'live on', 'live from', 'unplugged', 'concert', 'acoustic']) {
      final wordRe = RegExp(r'\b' + RegExp.escape(conditional) + r'\b', caseSensitive: false);
      if (wordRe.hasMatch(vTitleCompact) && !wordRe.hasMatch(trackTitleLow)) {
        return null;
      }
    }

    if (channelLow.endsWith(' - topic') || vTitleLow.contains('provided to youtube by')) {
      return null;
    }

    // 2. Title token verification — video must unmistakably belong to the requested song
    final cleanTrackNorm = _normalizeForTokens(trackTitle);
    final titleTokens = _extractTokens(cleanTrackNorm);
    if (titleTokens.isEmpty) return null;

    int matchedTitleTokens = 0;
    for (final tok in titleTokens) {
      if (RegExp(r'\b' + RegExp.escape(tok) + r'\b').hasMatch(vTitleCompact) ||
          vTitleCompact.contains(tok)) {
        matchedTitleTokens++;
      }
    }
    final titleCoverage = matchedTitleTokens / titleTokens.length;
    if (titleTokens.length <= 2) {
      if (matchedTitleTokens < titleTokens.length) return null;
    } else if (titleCoverage < 0.70 || matchedTitleTokens < 2) {
      return null;
    }

    // 3. Artist verification (when artist is known)
    final cleanArtist = (trackArtist ?? '').trim();
    final hasKnownArtist = cleanArtist.isNotEmpty &&
        cleanArtist.toLowerCase() != 'unknown artist' &&
        cleanArtist.toLowerCase() != 'various artists';
    bool artistMatchedInChannel = false;
    bool artistMatchedInTitle = false;
    if (hasKnownArtist) {
      final artistParts = cleanArtist
          .split(RegExp(r',|&|\bx\b|\bfeat\.?|\bft\.?|\band\b', caseSensitive: false))
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty)
          .toList();
      final channelCompact = channelLow.replaceAll(RegExp(r"[^\p{L}\p{N}]+", unicode: true), '');
      for (final part in artistParts) {
        final artistTokens = _extractTokens(_normalizeForTokens(part));
        if (artistTokens.isEmpty) continue;
        final joinedArtist = artistTokens.join('');
        // Require primary/full artist token match so common words like "the", "love", "music"
        // cannot falsely match an unrelated artist's video.
        if (artistTokens.every((t) => channelLow.contains(t)) ||
            (joinedArtist.length >= 4 && channelCompact.contains(joinedArtist))) {
          artistMatchedInChannel = true;
        }
        if (artistTokens.every((t) => vTitleCompact.contains(t)) ||
            (joinedArtist.length >= 5 && vTitleCompact.contains(joinedArtist))) {
          artistMatchedInTitle = true;
        }
      }
    }

    // 4. Tighter duration & non-music-video rejection (jukeboxes, trailers, teasers, compilations)
    if (vTitleLow.contains('jukebox') ||
        vTitleLow.contains('teaser') ||
        vTitleLow.contains('trailer') ||
        vTitleLow.contains('behind the scenes') ||
        vTitleLow.contains('making of') ||
        vTitleLow.contains('reaction') ||
        vTitleLow.contains('mashup')) {
      return null;
    }
    if (trackDurationMs > 0 && videoDurationSec > 0) {
      final trackSec = (trackDurationMs / 1000.0).round();
      if (videoDurationSec < 45 && trackSec >= 60) return null;
      if (videoDurationSec < (trackSec * 0.65).round()) return null;
      final upperBound = (trackSec + 120).clamp(120, trackSec * 2 + 90);
      if (videoDurationSec > upperBound) return null;
    }

    // 5. Require genuine Official Music Video OR Official Lyric/Visualizer signals
    final hasOfficialMusicVideoTag = vTitleLow.contains('official music video') ||
        vTitleLow.contains('official video') ||
        vTitleLow.contains('official mv') ||
        vTitleLow.contains('full video') ||
        vTitleLow.contains('video song') ||
        vTitleLow.contains('full song') ||
        vTitleLow.contains('(m/v)') ||
        vTitleLow.contains('[m/v]') ||
        vTitleLow.contains('(mv)') ||
        vTitleLow.contains('[mv]') ||
        vTitleLow.contains('(video)') ||
        vTitleLow.contains('[video]');
    final hasMusicVideoTag = vTitleLow.contains('music video');
    final hasOfficialVisualizerTag = vTitleLow.contains('official visualizer') ||
        vTitleLow.contains('official visualiser') ||
        vTitleLow.contains('(official)') ||
        vTitleLow.contains('[official]');
    final hasOfficialLyricTag = vTitleLow.contains('official lyric video') ||
        vTitleLow.contains('official lyrics video') ||
        vTitleLow.contains('official lyric') ||
        vTitleLow.contains('lyrical video') ||
        vTitleLow.contains('lyrical:');
    final hasLyricTag = vTitleLow.contains('lyric') || vTitleLow.contains('lyrics') || vTitleLow.contains('lyrical');

    const majorLabels = [
      'vevo',
      'records',
      'official',
      't-series',
      'sony music',
      'zee music',
      'yrf',
      'tips',
      'saregama',
      'universal',
      'warner',
      'atlantic',
      'columbia',
      'republic',
      'interscope',
      'spinnin',
      'monstercat',
      'nocopyrightsounds',
      'empire',
      'def jam',
      'rca',
      'capitol',
      'island',
    ];
    final isMajorLabelChannel = majorLabels.any((lbl) => channelLow.contains(lbl));
    final isLabelOrVevoChannel = isMajorLabelChannel ||
        isVerifiedArtistOrOfficial ||
        artistMatchedInChannel;

    // Require genuine artist match UNLESS it's a major-label official upload with exact clean title match
    if (hasKnownArtist && !artistMatchedInChannel && !artistMatchedInTitle) {
      final exactTitlePresent = cleanTrackNorm.length >= 4 && vTitleCompact.contains(cleanTrackNorm);
      if (!(isMajorLabelChannel && exactTitlePresent && (hasOfficialMusicVideoTag || isYtmOfficialMv))) {
        return null;
      }
    }

    // Fan lyric uploads on unverified third-party channels are strictly rejected
    if (hasLyricTag && !hasOfficialLyricTag && !isLabelOrVevoChannel) {
      return null;
    }

    int score = 0;
    if (vTitleLow.contains('official music video')) {
      score += 100;
    } else if (vTitleLow.contains('official video') || vTitleLow.contains('official mv')) {
      score += 90;
    } else if (vTitleLow.contains('(m/v)') || vTitleLow.contains('[m/v]')) {
      score += 85;
    } else if ((vTitleLow.contains('full video') ||
            vTitleLow.contains('video song') ||
            vTitleLow.contains('full song')) &&
        isLabelOrVevoChannel) {
      score += 85;
    } else if (hasMusicVideoTag && isLabelOrVevoChannel) {
      score += 80;
    } else if (isYtmOfficialMv && (artistMatchedInChannel || artistMatchedInTitle || isLabelOrVevoChannel)) {
      score += 78;
    } else if (hasOfficialVisualizerTag && isLabelOrVevoChannel) {
      score += 76;
    } else if (hasOfficialLyricTag) {
      score += 75;
    } else if (hasLyricTag && isLabelOrVevoChannel) {
      score += 60;
    } else if (isLabelOrVevoChannel && (artistMatchedInTitle || artistMatchedInChannel) && vTitleCompact.contains(cleanTrackNorm)) {
      // Genuine artist Vevo/label upload lacking "(Official Video)" suffix
      score += 55;
    } else {
      // Not an official music video or official lyric video
      return null;
    }

    if (isYtmOfficialMv) score += 12;
    if (isVerifiedArtistOrOfficial) score += 20;
    if (channelLow.contains('vevo')) score += 20;
    if (artistMatchedInChannel) score += 15;
    if (artistMatchedInTitle) score += 10;
    if (hasOfficialMusicVideoTag) score += 15;

    // Reject standalone lyrics if an official MV exists via natural score gap
    if (hasLyricTag && !hasOfficialMusicVideoTag) {
      score -= 15;
    }

    return score >= 45 ? score : null;
  }

  Future<ResolvedVideoStream?> resolveVideoStream(
    String videoId, {
    String? qualityPreference,
    String? title,
    String? artist,
    int? trackDurationMs,
    bool strictOfficialMatch = true,
    int? minHeight,
    int? maxHeight,
    bool preferHls = true,
    bool preferVideoOnly = false,
    bool isTv = false,
  }) async {
    // 0. Instant offline Music Video playback when already downloaded locally!
    final offlineMvPath = DownloadManager.instance.getDownloadedVideoPath(videoId);
    if (offlineMvPath != null && File(offlineMvPath).existsSync()) {
      return ResolvedVideoStream(
        url: offlineMvPath,
        width: 1280,
        height: 720,
        bitrate: 2500000,
        qualityLabel: 'Offline HD',
        mimeType: 'video/mp4',
        matchedTitle: title ?? 'Music Video',
        resolvedVideoId: videoId,
      );
    }
    if (AppSettings().offlineMode) {
      return null;
    }

    final pref = AppSettings.normalizeMusicVideoQuality(
      qualityPreference ?? AppSettings().musicVideoQuality,
    );
    final bounds = qualityBounds(
      pref,
      isMobile: !isTv && !kIsWeb && Platform.isAndroid,
      isTv: isTv,
    );
    final effectiveMinHeight = minHeight ?? bounds.minHeight;
    final effectiveMaxHeight = maxHeight ?? bounds.maxHeight;
    final cacheKey =
        '${videoId}_${title ?? ""}_${artist ?? ""}_${pref}_${effectiveMinHeight}_${effectiveMaxHeight}_${strictOfficialMatch}_${preferHls}_${preferVideoOnly}_$isTv';
    if (_cache.containsKey(cacheKey)) {
      return _cache[cacheKey];
    }

    final targetVideoId = videoId.trim();
    final isValidId = RegExp(r'^[a-zA-Z0-9_-]{11}$').hasMatch(targetVideoId);

    ResolvedVideoStream? resolved;
    String? chosenMvId;

    if (strictOfficialMatch || !isValidId) {
      final candidateQueue = <String>[];
      if (isValidId) {
        final cp = await resolveCounterpartVideoId(targetVideoId);
        if (cp != null && cp.isNotEmpty) {
          candidateQueue.add(cp);
        }
      }
      if (title != null && title.isNotEmpty) {
        final searched = await _searchRankedCandidateIds(
          title: title,
          artist: artist,
          trackDurationMs: trackDurationMs ?? 0,
        );
        for (final id in searched) {
          if (!candidateQueue.contains(id)) {
            candidateQueue.add(id);
          }
        }
      }
      for (final candidateId in candidateQueue.take(3)) {
        final cand = await _resolveFromInnerTube(
          candidateId,
          pref,
          minHeight: effectiveMinHeight,
          maxHeight: effectiveMaxHeight,
          requireWidescreen: strictOfficialMatch,
          preferHls: preferHls,
          preferVideoOnly: preferVideoOnly,
          rejectTopicTracks: strictOfficialMatch,
        );
        if (cand != null) {
          chosenMvId = candidateId;
          resolved = cand;
          break;
        }
      }

      // Only allow fallback to direct videoId when it is a valid YouTube ID and
      // (either strictOfficialMatch is false or videoId validates as official MV/lyric video)
      if (resolved == null && isValidId) {
        chosenMvId = targetVideoId;
        resolved = await _resolveFromInnerTube(
          targetVideoId,
          pref,
          minHeight: effectiveMinHeight,
          maxHeight: effectiveMaxHeight,
          requireWidescreen: strictOfficialMatch,
          preferHls: preferHls,
          preferVideoOnly: preferVideoOnly,
          verifyTitle: strictOfficialMatch ? title : null,
          verifyArtist: strictOfficialMatch ? artist : null,
          verifyDurationMs: strictOfficialMatch ? (trackDurationMs ?? 0) : 0,
          rejectTopicTracks: strictOfficialMatch,
        );
      }
    } else if (isValidId) {
      chosenMvId = targetVideoId;
      resolved = await _resolveFromInnerTube(
        targetVideoId,
        pref,
        minHeight: effectiveMinHeight,
        maxHeight: effectiveMaxHeight,
        requireWidescreen: strictOfficialMatch,
        preferHls: preferHls,
        preferVideoOnly: preferVideoOnly,
        rejectTopicTracks: false,
      );
    }

    if (resolved != null) {
      // Attach exact A/V alignment:
      // 1. Official YouTube Music `segmentMap` if available for (trackId -> mvId)
      // 2. Full SponsorBlock `music_offtopic` piecewise segments (intro + mid-song + outro skits)
      VideoAlignmentInfo alignment = const VideoAlignmentInfo();
      final mvDurMs = resolved.durationMs;
      final trackDur = trackDurationMs ?? 0;
      final needsDurationSync = chosenMvId != null &&
          (chosenMvId != targetVideoId ||
              (mvDurMs > 0 && trackDur > 0 && (mvDurMs - trackDur).abs() >= 3500));
      if (needsDurationSync) {
        final segs = _counterpartSegmentsCache['${targetVideoId}_$chosenMvId'];
        if (segs != null && segs.isNotEmpty) {
          alignment = VideoAlignmentInfo(
            segments: segs,
            autoOffsetMs: segs.first.counterpartStartMs - segs.first.primaryStartMs,
            source: 'segmentMap',
          );
        } else {
          final sb = await fetchSponsorBlockAlignment(
            chosenMvId,
            mvDurationMs: mvDurMs,
            trackDurationMs: trackDur,
          );
          if (sb.segments.isNotEmpty) {
            final firstSeg = sb.segments.first;
            alignment = VideoAlignmentInfo(
              segments: sb.segments,
              autoOffsetMs: firstSeg.counterpartStartMs - firstSeg.primaryStartMs,
              source: 'sponsorBlock',
            );
          } else if (sb.introOffsetMs > 0) {
            alignment = VideoAlignmentInfo(
              autoOffsetMs: sb.introOffsetMs,
              source: 'sponsorBlock',
            );
          }
        }
      }
      ResolvedVideoStream attachMeta(ResolvedVideoStream s) => s.copyWith(
            resolvedVideoId: s.resolvedVideoId ?? chosenMvId,
            alignment: s.alignment.hasAlignment ? s.alignment : alignment,
            durationMs: s.durationMs > 0 ? s.durationMs : mvDurMs,
            fallbacks: s.fallbacks.map(attachMeta).toList(),
          );
      resolved = attachMeta(resolved);
      if (_cache.length >= 16) {
        _cache.remove(_cache.keys.first);
      }
      _cache[cacheKey] = resolved;
    }
    return resolved;
  }

  /// Searches YouTube specifically for the track's Original Official Music Video first,
  /// and if none exists, searches for its Official Lyric Video.
  Future<String?> searchVideoId({
    required String title,
    String? artist,
    int trackDurationMs = 0,
  }) async {
    final ids = await _searchRankedCandidateIds(
      title: title,
      artist: artist,
      trackDurationMs: trackDurationMs,
    );
    return ids.isNotEmpty ? ids.first : null;
  }

  Future<List<String>> _searchRankedCandidateIds({
    required String title,
    String? artist,
    int trackDurationMs = 0,
  }) async {
    final cleanTitle = _normalizeForTokens(title);
    final hasArtist = artist != null &&
        artist.trim().isNotEmpty &&
        artist.toLowerCase() != 'unknown artist' &&
        artist.toLowerCase() != 'various artists';
    final cleanArtist = hasArtist ? _normalizeForTokens(artist) : '';

    final queries = <String>[
      if (cleanArtist.isNotEmpty) '$cleanArtist - $cleanTitle official music video' else '$cleanTitle official music video',
      if (cleanArtist.isNotEmpty) '$cleanArtist $cleanTitle official video' else '$cleanTitle official video',
      if (cleanArtist.isNotEmpty) '$cleanArtist - $cleanTitle official lyric video' else '$cleanTitle official lyric video',
    ];

    final scoredMap = <String, int>{};
    int overallBestScore = -1;

    void recordCandidate(String id, int score) {
      final prev = scoredMap[id];
      if (prev == null || score > prev) {
        scoredMap[id] = score;
      }
      if (score > overallBestScore) {
        overallBestScore = score;
      }
    }

    // Pass 1: YouTube WEB Search for Official Music Videos & Official Lyric Videos
    for (final query in queries) {
      try {
        final body = jsonEncode({
          'context': {
            'client': {
              'clientName': 'WEB',
              'clientVersion': '2.20260101.00.00',
              'hl': 'en',
              'gl': 'US',
            },
          },
          'query': query,
        });

        final response = await httpClient.post(
          Uri.parse(_searchEndpoint),
          headers: {
            'Content-Type': 'application/json',
            'Accept-Language': 'en-US,en;q=0.9',
            'User-Agent':
                'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36',
          },
          body: body,
        ).timeout(const Duration(seconds: 8));

        if (response.statusCode != 200) continue;

        final data = jsonDecode(response.body) as Map<String, dynamic>;
        final contents = data['contents']?['twoColumnSearchResultsRenderer']?['primaryContents']
            ?['sectionListRenderer']?['contents'] as List?;
        if (contents == null || contents.isEmpty) continue;

        for (final section in contents) {
          final items = section['itemSectionRenderer']?['contents'] as List?;
          if (items == null) continue;
          for (final item in items) {
            final vr = item['videoRenderer'];
            final id = vr?['videoId'] as String?;
            if (id == null) continue;

            final runs = vr['title']?['runs'] as List?;
            final vTitle = runs?.map((r) => r['text']?.toString() ?? '').join('') ?? '';
            final ownerRuns = vr['ownerText']?['runs'] as List?;
            final channel = ownerRuns?.map((r) => r['text']?.toString() ?? '').join('') ?? '';
            final lenText = vr['lengthText']?['simpleText']?.toString();
            final videoDurSec = parseDurationTextSeconds(lenText);
            final badges = vr['ownerBadges'] as List? ?? const [];
            final verified = badges.any((b) {
              final style = b['metadataBadgeRenderer']?['style']?.toString() ?? '';
              return style.contains('VERIFIED') || style.contains('ARTIST');
            });

            final candidateScore = scoreOfficialVideoCandidate(
              videoTitle: vTitle,
              channelName: channel,
              trackTitle: title,
              trackArtist: artist,
              isVerifiedArtistOrOfficial: verified,
              videoDurationSec: videoDurSec,
              trackDurationMs: trackDurationMs,
            );
            if (candidateScore != null) {
              recordCandidate(id, candidateScore);
            }
          }
        }

        // Stop early on the Official MV pass if we already found a strong official music video
        if (overallBestScore >= 90) break;
      } catch (e) {
        debugPrint('[VideoStreamResolver] searchVideoId ($query) error: $e');
      }
    }

    // Pass 2: YouTube Music Dedicated Videos Search (catches official MVs whose title lacks "(Official Video)")
    if (overallBestScore < 85) {
      try {
        final ytmQuery = cleanArtist.isNotEmpty ? '$cleanTitle $cleanArtist' : cleanTitle;
        final ytmResp = await httpClient.post(
          Uri.parse('https://music.youtube.com/youtubei/v1/search?prettyPrint=false'),
          headers: const {
            'Content-Type': 'application/json',
            'Origin': 'https://music.youtube.com',
            'Accept-Language': 'en-US,en;q=0.9',
            'User-Agent':
                'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36',
          },
          body: jsonEncode({
            'context': {
              'client': {
                'clientName': 'WEB_REMIX',
                'clientVersion': '1.20260707.12.00',
                'hl': 'en',
                'gl': 'US',
              },
            },
            'query': ytmQuery,
            'params': 'EgWKAQIQAWoMEAMQBBAJEAoQBRAV',
          }),
        ).timeout(const Duration(seconds: 7));
        if (ytmResp.statusCode == 200) {
          final ytmJson = jsonDecode(ytmResp.body) as Map<String, dynamic>;
          final tabs = ytmJson['contents']?['tabbedSearchResultsRenderer']?['tabs'] as List?;
          final sections = tabs?.firstOrNull?['tabRenderer']?['content']
              ?['sectionListRenderer']?['contents'] as List?;
          if (sections != null) {
            for (final sec in sections) {
              final items = sec['musicShelfRenderer']?['contents'] as List?;
              if (items == null) continue;
              for (final it in items) {
                final r = it['musicResponsiveListItemRenderer'] as Map<String, dynamic>?;
                if (r == null) continue;
                final id = r['playlistItemData']?['videoId']?.toString();
                if (id == null || !RegExp(r'^[a-zA-Z0-9_-]{11}$').hasMatch(id)) continue;
                final mvType = r['overlay']?['musicItemThumbnailOverlayRenderer']
                        ?['content']?['musicPlayButtonRenderer']?['playNavigationEndpoint']
                        ?['watchEndpoint']?['watchEndpointMusicSupportedConfigs']
                        ?['watchEndpointMusicConfig']?['musicVideoType']
                    ?.toString();
                if (mvType == 'MUSIC_VIDEO_TYPE_ATV' ||
                    mvType == 'MUSIC_VIDEO_TYPE_PODCAST_EPISODE') {
                  continue;
                }
                final cols = r['flexColumns'] as List? ?? const [];
                String colText(int idx) {
                  if (idx >= cols.length) return '';
                  final runs = cols[idx]['musicResponsiveListItemFlexColumnRenderer']
                      ?['text']?['runs'] as List?;
                  return runs?.map((e) => e['text']?.toString() ?? '').join('') ?? '';
                }
                final vTitle = colText(0);
                final metaLine = colText(1);
                final metaParts = metaLine.split('•').map((s) => s.trim()).toList();
                final channel = metaParts.isNotEmpty ? metaParts.first : '';
                int durSec = 0;
                for (final part in metaParts) {
                  final parsed = parseDurationTextSeconds(part);
                  if (parsed > 0) durSec = parsed;
                }
                final isOmv = mvType == 'MUSIC_VIDEO_TYPE_OMV' ||
                    mvType == 'MUSIC_VIDEO_TYPE_OFFICIAL_SOURCE_MUSIC';
                final candidateScore = scoreOfficialVideoCandidate(
                  videoTitle: vTitle,
                  channelName: channel,
                  trackTitle: title,
                  trackArtist: artist,
                  isVerifiedArtistOrOfficial: isOmv,
                  isYtmOfficialMv: isOmv,
                  videoDurationSec: durSec,
                  trackDurationMs: trackDurationMs,
                );
                if (candidateScore != null) {
                  recordCandidate(id, candidateScore);
                }
              }
            }
          }
        }
      } catch (e) {
        debugPrint('[VideoStreamResolver] YTM video search note: $e');
      }
    }

    final ranked = scoredMap.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return ranked.map((e) => e.key).toList();
  }

  Future<void> _ensureHlsProxyStarted() async {
    if (_hlsServer != null && _hlsPort != null) return;
    _proxyHttpClient ??= HttpClient()
      ..connectionTimeout = const Duration(seconds: 8)
      ..idleTimeout = const Duration(seconds: 15);
    _hlsServer = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _hlsPort = _hlsServer!.port;
    _hlsServer!.listen((HttpRequest req) async {
      if (req.uri.path == '/stream') {
        await _handleProxiedRangeStream(req);
        return;
      }
      try {
        final key = req.uri.queryParameters['k'];
        final body = key != null ? _hlsPlaylists[key] : null;
        if (body == null) {
          req.response.statusCode = HttpStatus.notFound;
        } else {
          req.response.statusCode = HttpStatus.ok;
          req.response.headers.set('Content-Type', 'application/vnd.apple.mpegurl');
          req.response.headers.set('Cache-Control', 'no-cache');
          req.response.write(body);
        }
      } catch (_) {
        req.response.statusCode = HttpStatus.internalServerError;
      } finally {
        await req.response.close();
      }
    });
  }

  /// Serves a seekable loopback proxy for InnerTube streams that reject open/non-Range HTTP
  /// requests (e.g. ANDROID/IOS adaptive MP4s returning 403 without bounded Range headers).
  Future<void> _handleProxiedRangeStream(HttpRequest req) async {
    try {
      final key = req.uri.queryParameters['k'];
      final entry = key != null ? _proxiedStreams[key] : null;
      if (entry == null) {
        req.response.statusCode = HttpStatus.notFound;
        await req.response.close();
        return;
      }

      final client = _proxyHttpClient ??= HttpClient()
        ..connectionTimeout = const Duration(seconds: 8)
        ..idleTimeout = const Duration(seconds: 15);

      int totalLen = entry.contentLength;
      if (totalLen <= 0) {
        final probeReq = await client.openUrl('GET', Uri.parse(entry.url));
        entry.headers.forEach((k, v) => probeReq.headers.set(k, v));
        probeReq.headers.set('Range', 'bytes=0-0');
        final probeResp = await probeReq.close().timeout(const Duration(seconds: 8));
        await probeResp.drain<void>();
        final cr = probeResp.headers.value('content-range');
        if (cr != null) {
          final slash = cr.lastIndexOf('/');
          if (slash != -1) {
            totalLen = int.tryParse(cr.substring(slash + 1).trim()) ?? 0;
            entry.contentLength = totalLen;
          }
        }
        if (totalLen <= 0 && probeResp.statusCode >= 400) {
          req.response.statusCode = probeResp.statusCode;
          await req.response.close();
          return;
        }
      }

      final rangeHdr = req.headers.value(HttpHeaders.rangeHeader);
      int start = 0;
      int end = totalLen > 0 ? totalLen - 1 : -1;
      bool isRange = false;
      if (rangeHdr != null) {
        final m = RegExp(r'bytes=(\d+)-(\d*)').firstMatch(rangeHdr);
        if (m != null) {
          isRange = true;
          start = int.parse(m.group(1)!);
          if (m.group(2)!.isNotEmpty) {
            end = int.parse(m.group(2)!);
          }
        }
      }
      if (totalLen > 0) {
        if (start >= totalLen) {
          req.response.statusCode = HttpStatus.requestedRangeNotSatisfiable;
          req.response.headers.set('Content-Range', 'bytes */$totalLen');
          await req.response.close();
          return;
        }
        if (end < start || end >= totalLen) {
          end = totalLen - 1;
        }
      }

      final cleanMime = entry.mimeType.split(';').first.trim();
      req.response.statusCode = isRange ? HttpStatus.partialContent : HttpStatus.ok;
      req.response.headers.set('Accept-Ranges', 'bytes');
      req.response.headers.set('Content-Type', cleanMime.isNotEmpty ? cleanMime : 'video/mp4');
      req.response.headers.set('Cache-Control', 'no-store');
      if (end >= start && totalLen > 0) {
        req.response.headers.set('Content-Length', (end - start + 1).toString());
        if (isRange) {
          req.response.headers.set('Content-Range', 'bytes $start-$end/$totalLen');
        }
      }

      if (req.method.toUpperCase() == 'HEAD') {
        await req.response.close();
        return;
      }

      const int chunkBytes = 1048576; // 1 MB bounded slices prevent YouTube Range 403/throttles
      int pos = start;
      bool clientDisconnected = false;
      req.response.done.catchError((_) {}).whenComplete(() {
        clientDisconnected = true;
      });

      while (!clientDisconnected && (end < 0 || pos <= end)) {
        int chunkEnd = pos + chunkBytes - 1;
        if (end >= 0 && chunkEnd > end) {
          chunkEnd = end;
        }
        final upReq = await client.openUrl('GET', Uri.parse(entry.url));
        entry.headers.forEach((k, v) => upReq.headers.set(k, v));
        upReq.headers.set('Range', 'bytes=$pos-$chunkEnd');
        final upResp = await upReq.close().timeout(const Duration(seconds: 10));
        if (upResp.statusCode != 206 && upResp.statusCode != 200) {
          await upResp.drain<void>();
          break;
        }
        int got = 0;
        await for (final chunk in upResp) {
          if (clientDisconnected) break;
          req.response.add(chunk);
          got += chunk.length;
        }
        if (got == 0) break;
        pos += got;
        if (upResp.statusCode == 200 && end < 0) break;
      }
      await req.response.close();
    } catch (_) {
      try {
        await req.response.close();
      } catch (_) {}
    }
  }

  Future<ResolvedVideoStream> _proxyDirectStream(ResolvedVideoStream s, String clientTag) async {
    if (_hlsPort != null && s.url.startsWith('http://127.0.0.1:$_hlsPort/')) {
      return s;
    }
    await _ensureHlsProxyStarted();
    final key = '${clientTag}_${s.height}_${DateTime.now().microsecondsSinceEpoch}';
    _proxiedStreams[key] = _ProxiedStreamEntry(
      url: s.url,
      headers: Map<String, String>.from(s.httpHeaders),
      mimeType: s.mimeType,
      contentLength: s.contentLength,
    );
    while (_proxiedStreams.length > 24) {
      _proxiedStreams.remove(_proxiedStreams.keys.first);
    }
    return s.copyWith(
      url: 'http://127.0.0.1:$_hlsPort/stream?k=$key',
      httpHeaders: const {},
    );
  }

  /// Fetches YouTube's master HLS manifest and builds an HD-only playlist (>= [minHeight]p,
  /// e.g. 1080p/720p H.264 + built-in AAC audio) so players never drop to 360p.
  Future<ResolvedVideoStream?> _buildFilteredHlsStream({
    required String videoId,
    required String hlsManifestUrl,
    required String userAgent,
    required String pref,
    required int minHeight,
    required int maxHeight,
    required bool requireWidescreen,
    String matchedTitle = '',
    int durationMs = 0,
  }) async {
    try {
      final resp = await httpClient
          .get(Uri.parse(hlsManifestUrl), headers: {'User-Agent': userAgent})
          .timeout(const Duration(seconds: 8));
      if (resp.statusCode != 200 || resp.body.isEmpty) return null;

      final lines = const LineSplitter().convert(resp.body);
      final headerLines = <String>[];
      final audioLines = <String>[];
      final subtitleLines = <String>[];
      final variants = <_HlsVariant>[];
      final allHlsHeights = <int>{};

      for (int i = 0; i < lines.length; i++) {
        final line = lines[i].trim();
        if (line.isEmpty) continue;
        if (line.startsWith('#EXTM3U') || line.startsWith('#EXT-X-VERSION') || line.startsWith('#EXT-X-INDEPENDENT-SEGMENTS')) {
          headerLines.add(line);
        } else if (line.startsWith('#EXT-X-MEDIA:')) {
          if (line.contains('TYPE=AUDIO')) {
            audioLines.add(line);
          } else if (line.contains('TYPE=SUBTITLES')) {
            subtitleLines.add(line);
          }
        } else if (line.startsWith('#EXT-X-STREAM-INF:') && i + 1 < lines.length) {
          final urlLine = lines[i + 1].trim();
          if (urlLine.startsWith('http')) {
            final resMatch = RegExp(r'RESOLUTION=(\d+)x(\d+)').firstMatch(line);
            final w = resMatch != null ? int.tryParse(resMatch.group(1)!) ?? 0 : 0;
            final h = resMatch != null ? int.tryParse(resMatch.group(2)!) ?? 0 : 0;
            final bwMatch = RegExp(r'BANDWIDTH=(\d+)').firstMatch(line);
            final bw = bwMatch != null ? int.tryParse(bwMatch.group(1)!) ?? 0 : 0;
            final codecMatch = RegExp(r'CODECS="([^"]+)"').firstMatch(line);
            final codecs = (codecMatch?.group(1) ?? '').toLowerCase();

            if (requireWidescreen && h > 0 && (w / h) < 1.2) continue;
            if (h > 0) allHlsHeights.add(h);
            if (h >= minHeight) {
              variants.add(_HlsVariant(
                width: w,
                height: h,
                bandwidth: bw,
                codecs: codecs,
                streamInfLine: line,
                playlistUrl: urlLine,
              ));
            }
          }
        }
      }

      if (variants.isEmpty) return null;

      final availableHeights = allHlsHeights.toList()
        ..sort((a, b) => b.compareTo(a));

      // When target maxHeight <= 1080, prefer H.264 (avc1) + mp4a.40.2 AAC for broadest compatibility;
      // when > 1080 (2K/4K), keep VP9/AV1/HEVC variants so 1440p & 2160p are never discarded!
      final avcVariants = variants.where((v) => v.codecs.contains('avc1')).toList();
      final pool = (maxHeight <= 1080 && avcVariants.isNotEmpty)
          ? List<_HlsVariant>.from(avcVariants)
          : List<_HlsVariant>.from(variants);

      final maxTargetHeight = maxHeight;
      pool.sort((a, b) {
        final aFits = a.height <= maxTargetHeight ? 1 : 0;
        final bFits = b.height <= maxTargetHeight ? 1 : 0;
        if (aFits != bFits) return bFits.compareTo(aFits);
        final cmpH = b.height.compareTo(a.height);
        if (cmpH != 0) return cmpH;
        // Prefer H.264 at equal height for hardware decode reliability
        final aAvc = a.codecs.contains('avc1') ? 1 : 0;
        final bAvc = b.codecs.contains('avc1') ? 1 : 0;
        if (aAvc != bAvc) return bAvc.compareTo(aAvc);
        // Prefer standard AAC-LC audio group "234" when available at same resolution
        final aHas234 = a.streamInfLine.contains('AUDIO="234"') ? 1 : 0;
        final bHas234 = b.streamInfLine.contains('AUDIO="234"') ? 1 : 0;
        if (aHas234 != bHas234) return bHas234.compareTo(aHas234);
        return b.bandwidth.compareTo(a.bandwidth);
      });

      final chosenVariants = pool.where((v) => v.height <= maxTargetHeight).toList();
      final finalVariants = chosenVariants.isNotEmpty ? chosenVariants : pool;
      final top = finalVariants.first;

      final selectedVariants = finalVariants.take(3).toList();
      final usedAudioGroups = <String>{};
      for (final v in selectedVariants) {
        final audioMatch = RegExp(r'AUDIO="([^"]+)"').firstMatch(v.streamInfLine);
        if (audioMatch != null) usedAudioGroups.add(audioMatch.group(1)!);
      }

      final sb = StringBuffer();
      if (headerLines.isEmpty) {
        sb.writeln('#EXTM3U');
        sb.writeln('#EXT-X-INDEPENDENT-SEGMENTS');
      } else {
        for (final h in headerLines) {
          sb.writeln(h);
        }
      }
      for (final a in audioLines) {
        if (usedAudioGroups.isEmpty || usedAudioGroups.any((g) => a.contains('GROUP-ID="$g"'))) {
          sb.writeln(a);
        }
      }
      for (final v in selectedVariants) {
        sb.writeln(v.streamInfLine);
        sb.writeln(v.playlistUrl);
      }

      await _ensureHlsProxyStarted();
      final playlistKey = '${videoId}_${pref}_${DateTime.now().millisecondsSinceEpoch}';
      _hlsPlaylists[playlistKey] = sb.toString();
      // Keep bounded memory for cached playlists
      while (_hlsPlaylists.length > 16) {
        _hlsPlaylists.remove(_hlsPlaylists.keys.first);
      }

      final proxyUrl = 'http://127.0.0.1:$_hlsPort/master.m3u8?k=$playlistKey';
      return ResolvedVideoStream(
        url: proxyUrl,
        width: top.width,
        height: top.height,
        bitrate: top.bandwidth,
        qualityLabel: formatQualityBadge(top.height),
        mimeType: 'application/vnd.apple.mpegurl',
        httpHeaders: const {},
        availableHeights: availableHeights,
        matchedTitle: matchedTitle,
        hasAudio: true,
        durationMs: durationMs,
        fallbacks: [
          // Unfiltered HLS URL fallback in case proxy access is ever restricted
          ResolvedVideoStream(
            url: hlsManifestUrl,
            width: top.width,
            height: top.height,
            bitrate: top.bandwidth,
            qualityLabel: formatQualityBadge(top.height),
            mimeType: 'application/vnd.apple.mpegurl',
            httpHeaders: {'User-Agent': userAgent},
            availableHeights: availableHeights,
            matchedTitle: matchedTitle,
            hasAudio: true,
            durationMs: durationMs,
          ),
        ],
      );
    } catch (e) {
      debugPrint('[VideoStreamResolver] _buildFilteredHlsStream error: $e');
      return null;
    }
  }

  Future<ResolvedVideoStream?> _resolveFromInnerTube(
    String videoId,
    String pref, {
    int minHeight = 480,
    int maxHeight = 1080,
    bool requireWidescreen = false,
    bool preferHls = true,
    bool preferVideoOnly = false,
    String? verifyTitle,
    String? verifyArtist,
    int verifyDurationMs = 0,
    bool rejectTopicTracks = true,
  }) async {
    final targetMinHeight = minHeight;

    ResolvedVideoStream? bestSoFar;
    final discoveredHeights = <int>{};
    // When user asks for 2K/4K (>1080p), keep probing until we hit >=1440p (or maxHeight)
    // instead of stopping early at VISIONOS's 1080p cap.
    final int satisfiedHeight = maxHeight > 1080 ? maxHeight : targetMinHeight;

    void mergeCandidate(ResolvedVideoStream? next) {
      if (next == null) return;
      discoveredHeights.addAll(next.availableHeights);
      if (next.height > 0) discoveredHeights.add(next.height);
      if (next.height < targetMinHeight) return;

      final mergedHeights = discoveredHeights.toList()..sort((a, b) => b.compareTo(a));
      if (bestSoFar == null) {
        bestSoFar = next.copyWith(availableHeights: mergedHeights);
        return;
      }
      if (!preferVideoOnly && next.hasAudio && !bestSoFar!.hasAudio) {
        bestSoFar = next.copyWith(
          companionAudioUrl: next.companionAudioUrl ?? bestSoFar!.companionAudioUrl,
          availableHeights: mergedHeights,
          fallbacks: [bestSoFar!, ...bestSoFar!.fallbacks, ...next.fallbacks].take(5).toList(),
        );
        return;
      }
      final nextFits = next.height <= maxHeight;
      final curFits = bestSoFar!.height <= maxHeight;
      final shouldReplace = (nextFits && !curFits) ||
          (nextFits == curFits &&
              (next.height > bestSoFar!.height ||
                  (next.height == bestSoFar!.height && next.bitrate > bestSoFar!.bitrate)));
      if (shouldReplace) {
        bestSoFar = next.copyWith(
          companionAudioUrl: next.companionAudioUrl ?? bestSoFar!.companionAudioUrl,
          availableHeights: mergedHeights,
          fallbacks: [bestSoFar!, ...bestSoFar!.fallbacks, ...next.fallbacks].take(5).toList(),
        );
      } else {
        bestSoFar = bestSoFar!.copyWith(
          companionAudioUrl: bestSoFar!.companionAudioUrl ?? next.companionAudioUrl,
          availableHeights: mergedHeights,
          fallbacks: [...bestSoFar!.fallbacks, next].take(5).toList(),
        );
      }
    }

    bool isSatisfied() =>
        bestSoFar != null &&
        bestSoFar!.height >= satisfiedHeight &&
        (preferVideoOnly || bestSoFar!.hasAudio);

    // Prioritize VISIONOS first on ALL platforms: streams directly (HTTP 200/206) without
    // PO-token Range blocks AND includes HLS manifests. ANDROID/IOS serve as proxied fallbacks
    // (for 2K/4K or tracks where VISIONOS isn't available).
    const clients = [
      (
        name: 'VISIONOS',
        version: '1.02',
        id: '101',
        make: 'Apple',
        model: 'RealityDevice17,1',
        ua: 'Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15',
        os: 'visionOS',
        osVer: '26.5.23O471',
      ),
      (
        name: 'ANDROID',
        version: '20.10.38',
        id: '3',
        make: 'Google',
        model: 'Pixel 8',
        ua: 'com.google.android.youtube/20.10.38 (Linux; U; Android 14; en_US; Pixel 8) gzip',
        os: 'Android',
        osVer: '14',
      ),
      (
        name: 'IOS',
        version: '20.10.4',
        id: '5',
        make: 'Apple',
        model: 'iPhone16,2',
        ua: 'com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X)',
        os: 'iPhone',
        osVer: '18.3.2.22D82',
      ),
    ];

    for (final c in clients) {
      mergeCandidate(await _queryInnerTubeClient(
        videoId: videoId,
        clientName: c.name,
        clientVersion: c.version,
        clientId: c.id,
        deviceMake: c.make,
        deviceModel: c.model,
        userAgent: c.ua,
        osName: c.os,
        osVersion: c.osVer,
        pref: pref,
        minHeight: targetMinHeight,
        maxHeight: maxHeight,
        requireWidescreen: requireWidescreen,
        preferHls: preferHls,
        preferVideoOnly: preferVideoOnly,
        verifyTitle: verifyTitle,
        verifyArtist: verifyArtist,
        verifyDurationMs: verifyDurationMs,
        rejectTopicTracks: rejectTopicTracks,
      ));
      if (isSatisfied()) {
        return bestSoFar;
      }
    }

    return bestSoFar;
  }

  /// Selects a video stream (adaptive video-only or muxed formats) from an InnerTube `/player` JSON payload.
  @visibleForTesting
  static ResolvedVideoStream? selectDirectVideoFromPlayerJson(
    Map<String, dynamic> data, {
    int minHeight = 240,
    int maxHeight = 1080,
    bool preferVideoOnly = false,
    bool requireWidescreen = false,
    Map<String, String> streamHeaders = const {},
  }) {
    final streamingData = data['streamingData'] as Map<String, dynamic>?;
    if (streamingData == null) return null;
    final vdTitle = data['videoDetails']?['title']?.toString() ?? '';
    final vdLenSec = int.tryParse(data['videoDetails']?['lengthSeconds']?.toString() ?? '') ?? 0;

    // Capture a lightweight audio-only URL from the MV for acoustic cross-correlation A/V alignment
    String? companionAudioUrl;
    if (streamingData['adaptiveFormats'] is List) {
      int bestAudioBr = 999999999;
      for (final f in (streamingData['adaptiveFormats'] as List).cast<Map<String, dynamic>>()) {
        final mime = (f['mimeType'] as String? ?? '').toLowerCase();
        final u = f['url'] as String?;
        if (mime.startsWith('audio/') && u != null && u.isNotEmpty) {
          final br = (f['bitrate'] as num?)?.toInt() ?? 128000;
          // Prefer low-bitrate audio (~48-130kbps) for ultra-fast acoustic envelope download
          if (br < bestAudioBr) {
            bestAudioBr = br;
            companionAudioUrl = u;
          }
        }
      }
    }

    final rawPool = <Map<String, dynamic>>[];
    final allVideoHeights = <int>{};
    if (preferVideoOnly && streamingData['adaptiveFormats'] is List) {
      for (final f in (streamingData['adaptiveFormats'] as List).cast<Map<String, dynamic>>()) {
        final mime = f['mimeType'] as String? ?? '';
        final hasUrl = f['url'] != null && (f['url'] as String).isNotEmpty;
        final h = f['height'] as int? ?? 0;
        final w = f['width'] as int? ?? 0;
        final isWidescreenOk = !requireWidescreen || h <= 0 || w / h >= 1.2;
        if (mime.startsWith('video/') && hasUrl && h > 0 && isWidescreenOk) {
          allVideoHeights.add(h);
          if (h >= minHeight) {
            rawPool.add({...f, '_muxed': false});
          }
        }
      }
    }
    if (streamingData['formats'] is List) {
      for (final f in (streamingData['formats'] as List).cast<Map<String, dynamic>>()) {
        final mime = f['mimeType'] as String? ?? '';
        final hasUrl = f['url'] != null && (f['url'] as String).isNotEmpty;
        final h = f['height'] as int? ?? 0;
        final w = f['width'] as int? ?? 0;
        final isWidescreenOk = !requireWidescreen || h <= 0 || w / h >= 1.2;
        if (mime.startsWith('video/') && hasUrl && h > 0 && isWidescreenOk) {
          allVideoHeights.add(h);
          if (h >= minHeight) {
            rawPool.add({...f, '_muxed': true});
          }
        }
      }
    }
    if (rawPool.isEmpty) return null;

    final landscapeOnly = rawPool.where((f) {
      final w = (f['width'] as num?)?.toDouble() ?? 0;
      final h = (f['height'] as num?)?.toDouble() ?? 0;
      return h <= 0 || w / h >= 1.2;
    }).toList();
    if (requireWidescreen && landscapeOnly.isEmpty) {
      return null;
    }
    final basePool = landscapeOnly.isNotEmpty ? landscapeOnly : rawPool;

    final availableHeights = (allVideoHeights.isNotEmpty
            ? allVideoHeights
            : basePool.map((f) => f['height'] as int? ?? 0).where((h) => h > 0))
        .toSet()
        .toList()
      ..sort((a, b) => b.compareTo(a));

    int codecRank(Map<String, dynamic> f) {
      final mime = (f['mimeType'] as String? ?? '').toLowerCase();
      if (mime.contains('avc1') || (mime.contains('mp4') && !mime.contains('av01') && !mime.contains('vp9'))) {
        return 3;
      }
      if (mime.contains('vp9') || mime.contains('vp09')) return 2;
      if (mime.contains('av01')) return 1;
      return 0;
    }

    // When maxHeight <= 1080, prefer H.264 if available at <= 1080p;
    // when maxHeight > 1080 (2K/4K), NEVER discard VP9/AV1 1440p/2160p in favor of 1080p H.264!
    final h264Pool = basePool.where((f) => codecRank(f) == 3).toList();
    final vp9OrH264Pool = basePool.where((f) => codecRank(f) >= 2).toList();
    final List<Map<String, dynamic>> workingPool;
    if (maxHeight <= 1080 && h264Pool.isNotEmpty) {
      workingPool = h264Pool;
    } else if (vp9OrH264Pool.isNotEmpty &&
        vp9OrH264Pool.any((f) => (f['height'] as int? ?? 0) > 1080 || maxHeight <= 1080)) {
      workingPool = vp9OrH264Pool;
    } else {
      workingPool = basePool;
    }

    final candidatePool = List<Map<String, dynamic>>.from(workingPool)
      ..sort((a, b) {
        final hA = a['height'] as int? ?? 0;
        final hB = b['height'] as int? ?? 0;
        final aFits = hA <= maxHeight ? 1 : 0;
        final bFits = hB <= maxHeight ? 1 : 0;
        if (aFits != bFits) return bFits.compareTo(aFits);
        final cmpH = hB.compareTo(hA);
        if (cmpH != 0) return cmpH;
        if (preferVideoOnly) {
          final aVidOnly = a['_muxed'] == false ? 1 : 0;
          final bVidOnly = b['_muxed'] == false ? 1 : 0;
          if (aVidOnly != bVidOnly) {
            return bVidOnly.compareTo(aVidOnly);
          }
        }
        final cmpCodec = codecRank(b).compareTo(codecRank(a));
        if (cmpCodec != 0) return cmpCodec;
        final brA = a['bitrate'] as int? ?? 0;
        final brB = b['bitrate'] as int? ?? 0;
        return brB.compareTo(brA);
      });

    ResolvedVideoStream toStream(Map<String, dynamic> fmt, [List<ResolvedVideoStream> fallbacks = const []]) {
      final h = fmt['height'] as int? ?? 720;
      return ResolvedVideoStream(
        url: fmt['url'] as String,
        width: fmt['width'] as int? ?? 1280,
        height: h,
        bitrate: fmt['bitrate'] as int? ?? 0,
        qualityLabel: formatQualityBadge(h, fallbackLabel: fmt['qualityLabel'] as String?),
        mimeType: fmt['mimeType'] as String? ?? 'video/mp4',
        httpHeaders: streamHeaders,
        availableHeights: availableHeights,
        matchedTitle: vdTitle,
        hasAudio: fmt['_muxed'] == true,
        companionAudioUrl: companionAudioUrl,
        fallbacks: fallbacks,
        contentLength: int.tryParse(fmt['contentLength']?.toString() ?? '') ?? 0,
        durationMs: vdLenSec * 1000,
      );
    }

    final chosenFormat = candidatePool.first;
    final chosenH = chosenFormat['height'] as int? ?? 0;
    // Include at least one H.264 1080p/720p fallback if chosen stream is >1080p VP9/AV1,
    // so weak TV decoders gracefully step down instead of erroring.
    final fallbackFormats = <Map<String, dynamic>>[];
    for (final f in candidatePool.skip(1)) {
      if (f['url'] == chosenFormat['url']) continue;
      fallbackFormats.add(f);
      if (fallbackFormats.length >= 3) break;
    }
    if (chosenH > 1080) {
      final h264Fallback = h264Pool.where((f) => (f['height'] as int? ?? 0) <= 1080).firstOrNull;
      if (h264Fallback != null && !fallbackFormats.any((f) => f['url'] == h264Fallback['url'])) {
        fallbackFormats.add(h264Fallback);
      }
    }
    final fallbackStreams = fallbackFormats.map((f) => toStream(f)).toList();
    return toStream(chosenFormat, fallbackStreams);
  }

  Future<ResolvedVideoStream?> _queryInnerTubeClient({
    required String videoId,
    required String clientName,
    required String clientVersion,
    required String clientId,
    required String deviceMake,
    required String deviceModel,
    required String userAgent,
    required String osName,
    required String osVersion,
    required String pref,
    required int minHeight,
    required int maxHeight,
    bool requireWidescreen = false,
    bool preferHls = true,
    bool preferVideoOnly = false,
    String? verifyTitle,
    String? verifyArtist,
    int verifyDurationMs = 0,
    bool rejectTopicTracks = true,
  }) async {
    try {
      final session = await _ensureVisitorSession(videoId);
      final payload = {
        'context': {
          'client': {
            'clientName': clientName,
            'clientVersion': clientVersion,
            'deviceMake': deviceMake,
            'deviceModel': deviceModel,
            'userAgent': userAgent,
            'osName': osName,
            'osVersion': osVersion,
            'hl': 'en',
            'gl': 'US',
            'timeZone': 'UTC',
            'utcOffsetMinutes': 0,
            if (session.visitorData.isNotEmpty) 'visitorData': session.visitorData,
          },
        },
        'videoId': videoId,
        'playbackContext': {
          'contentPlaybackContext': {
            'html5Preference': 'HTML5_PREF_WANTS',
            'signatureTimestamp': session.sts,
          },
        },
        'contentCheckOk': true,
        'racyCheckOk': true,
      };

      final response = await httpClient.post(
        Uri.parse(_playerEndpoint),
        headers: {
          'Content-Type': 'application/json',
          'X-Youtube-Client-Name': clientId,
          'X-Youtube-Client-Version': clientVersion,
          'Origin': 'https://www.youtube.com',
          'User-Agent': userAgent,
          if (session.visitorData.isNotEmpty) 'X-Goog-Visitor-Id': session.visitorData,
        },
        body: jsonEncode(payload),
      ).timeout(const Duration(seconds: 10));

      if (response.statusCode != 200) return null;

      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final playStatus = data['playabilityStatus']?['status']?.toString() ?? '';
      if (playStatus == 'LOGIN_REQUIRED' || playStatus == 'UNPLAYABLE') {
        _cachedVisitorData = null;
        _visitorFetchedAt = null;
      }
      final videoDetails = data['videoDetails'] as Map<String, dynamic>?;
      final vdTitle = videoDetails?['title']?.toString() ?? '';
      final vdAuthor = videoDetails?['author']?.toString() ?? '';
      final vdDurSec = int.tryParse(videoDetails?['lengthSeconds']?.toString() ?? '') ?? 0;

      // Disqualify auto-generated Topic art tracks unless non-strict mode explicitly requested
      if (rejectTopicTracks && vdAuthor.toLowerCase().trim().endsWith(' - topic')) {
        return null;
      }

      // Verify exact song + official video identity when called via fallback ID check
      if (verifyTitle != null && verifyTitle.isNotEmpty) {
        final validScore = scoreOfficialVideoCandidate(
          videoTitle: vdTitle,
          channelName: vdAuthor,
          trackTitle: verifyTitle,
          trackArtist: verifyArtist,
          videoDurationSec: vdDurSec,
          trackDurationMs: verifyDurationMs,
        );
        if (validScore == null) {
          return null;
        }
      }

      final streamingData = data['streamingData'] as Map<String, dynamic>?;
      if (streamingData == null) return null;

      var directVideo = selectDirectVideoFromPlayerJson(
        data,
        minHeight: minHeight,
        maxHeight: maxHeight,
        preferVideoOnly: preferVideoOnly,
        requireWidescreen: requireWidescreen,
        streamHeaders: {'User-Agent': userAgent},
      );

      // ANDROID & IOS googlevideo URLs reject non-Range / open-Range HTTP requests (403);
      // wrap them in our seekable bounded-Range loopback proxy so fvp and ExoPlayer play reliably.
      if (directVideo != null && (clientName == 'ANDROID' || clientName == 'IOS')) {
        final proxyTag = '${videoId}_$clientName';
        String? proxiedCompanionAudio = directVideo.companionAudioUrl;
        if (proxiedCompanionAudio != null && proxiedCompanionAudio.isNotEmpty) {
          final audioWrapped = await _proxyDirectStream(
            ResolvedVideoStream(
              url: proxiedCompanionAudio,
              width: 0,
              height: 0,
              bitrate: 128000,
              qualityLabel: 'audio',
              mimeType: 'audio/mp4',
              httpHeaders: {'User-Agent': userAgent},
            ),
            '${proxyTag}_aud',
          );
          proxiedCompanionAudio = audioWrapped.url;
        }
        final proxiedFallbacks = <ResolvedVideoStream>[];
        for (final fb in directVideo.fallbacks) {
          proxiedFallbacks.add(
            (await _proxyDirectStream(fb, proxyTag)).copyWith(
              companionAudioUrl: proxiedCompanionAudio,
            ),
          );
        }
        directVideo = (await _proxyDirectStream(directVideo, proxyTag))
            .copyWith(
              companionAudioUrl: proxiedCompanionAudio,
              fallbacks: proxiedFallbacks,
            );
      }

      final hlsUrl = streamingData['hlsManifestUrl'] as String?;
      ResolvedVideoStream? hlsStream;
      if (hlsUrl != null && hlsUrl.isNotEmpty) {
        hlsStream = await _buildFilteredHlsStream(
          videoId: videoId,
          hlsManifestUrl: hlsUrl,
          userAgent: userAgent,
          pref: pref,
          minHeight: minHeight,
          maxHeight: maxHeight,
          requireWidescreen: requireWidescreen,
          matchedTitle: vdTitle,
          durationMs: vdDurSec * 1000,
        );
      }

      // 1. Prefer filtered HD HLS when explicitly requested (with direct MP4 fallback)
      if (preferHls && hlsStream != null) {
        return directVideo != null
            ? hlsStream.copyWith(
                companionAudioUrl: directVideo.companionAudioUrl,
                fallbacks: [...hlsStream.fallbacks, directVideo, ...directVideo.fallbacks].take(5).toList(),
              )
            : hlsStream;
      }

      // 2. Direct MP4/WebM (with HLS fallback when available)
      if (directVideo != null) {
        if (hlsStream != null) {
          return directVideo.copyWith(
            fallbacks: [...directVideo.fallbacks, hlsStream, ...hlsStream.fallbacks].take(5).toList(),
          );
        }
        return directVideo;
      }

      return hlsStream;
    } catch (e) {
      debugPrint('[VideoStreamResolver] _queryInnerTubeClient ($clientName) error: $e');
    }
    return null;
  }

  /// Evicts cached video stream URLs and local HLS playlists for [videoId] so
  /// stalled or expired CDN streams can immediately re-resolve fresh URLs.
  void invalidateCache(String videoId) {
    final trimmed = videoId.trim();
    if (trimmed.isEmpty) return;
    final prefix = '${trimmed}_';
    _cache.removeWhere((k, _) => k == trimmed || k.startsWith(prefix));
    _counterpartCache.remove(trimmed);
    _availabilityCache.removeWhere((k, _) => k == trimmed || k.startsWith(prefix));
    _hlsPlaylists.removeWhere((k, _) => k.contains(trimmed));
    _proxiedStreams.removeWhere((k, _) => k.contains(trimmed));
    _sponsorBlockIntroCache.remove(trimmed);
    _sponsorBlockSegmentsCache.remove(trimmed);
    _cachedVisitorData = null;
  }

  void clearCache() {
    _cache.clear();
    _counterpartCache.clear();
    _availabilityCache.clear();
    _sponsorBlockIntroCache.clear();
    _sponsorBlockSegmentsCache.clear();
    _hlsPlaylists.clear();
    _proxiedStreams.clear();
  }

  /// Deterministically closes the local HLS loopback proxy server on app exit.
  Future<void> closeServer() async {
    final server = _hlsServer;
    _hlsServer = null;
    _hlsPort = null;
    _hlsPlaylists.clear();
    _proxiedStreams.clear();
    final pc = _proxyHttpClient;
    _proxyHttpClient = null;
    try {
      pc?.close(force: true);
    } catch (_) {}
    if (server != null) {
      try {
        await server.close(force: true);
      } catch (_) {}
    }
  }
}
