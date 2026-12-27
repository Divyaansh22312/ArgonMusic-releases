import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../../core/services/des_ecb.dart';
import '../models/music_models.dart';
import 'track_matcher.dart';

/// High-bitrate 320kbps AAC audio resolver for JioSaavn catalog streams.
/// Resolves high-fidelity studio renditions where standard streaming is limited to 128k/160k lossy Opus.
class JioSaavnAudioResolver {
  static const String _baseUrl = 'https://www.jiosaavn.com/api.php';
  static const String _desKey = '38346591';
  static const int _maxCacheEntries = 64;
  static final Map<String, AudioStreamSource> _streamCache = {};
  static final http.Client _sharedClient = http.Client();

  final http.Client _client;

  JioSaavnAudioResolver({http.Client? client})
      : _client = client ??
            (Platform.environment.containsKey('FLUTTER_TEST')
                ? http.Client()
                : _sharedClient);

  static void clearCache() => _streamCache.clear();
  static void invalidateCache(String trackId) => _streamCache.remove(trackId);

  /// Resolves a 320kbps AAC stream for [targetTrack] if a strict verified original match exists.
  Future<AudioStreamSource?> resolveHighQualityStream(Track targetTrack) async {
    final cached = _streamCache[targetTrack.id];
    if (cached != null) return cached;

    final cleanTitle = TrackMatcher.cleanTitle(targetTrack.title);
    final primaryArtist = TrackMatcher.primaryArtist(targetTrack.artistName);
    if (cleanTitle.isEmpty || primaryArtist.isEmpty) return null;

    final primaryQuery = '$cleanTitle $primaryArtist'.trim();
    final AudioStreamSource? result = await _executeSaavnSearch(targetTrack, primaryQuery);

    if (result != null) {
      if (_streamCache.length >= _maxCacheEntries) {
        _streamCache.remove(_streamCache.keys.first);
      }
      _streamCache[targetTrack.id] = result;
    }
    return result;
  }

  Future<AudioStreamSource?> _executeSaavnSearch(Track targetTrack, String query) async {
    try {
      final uri = Uri.parse(_baseUrl).replace(queryParameters: {
        '__call': 'search.getResults',
        '_format': 'json',
        '_marker': '0',
        'api_version': '4',
        'ctx': 'android',
        'q': query,
        'p': '1',
        'n': '8',
      });

      final res = await _client.get(
        uri,
        headers: {
          'User-Agent':
              'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/134.0.0.0 Safari/537.36',
          'Cookie': 'explicit_content=1',
          'Accept': 'application/json',
          'Accept-Language': 'en-IN,en;q=0.9',
        },
      ).timeout(const Duration(seconds: 4));

      if (res.statusCode != 200 || res.body.isEmpty) return null;

      final data = jsonDecode(res.body);
      final results = data['results'];
      if (results is! List || results.isEmpty) return null;

      for (final item in results) {
        if (item is! Map) continue;
        final rawTitle = (item['title'] ?? '').toString();
        // Unescape HTML entities like &quot;, &amp;
        final title = _unescapeHtml(rawTitle);
        final moreInfo = item['more_info'];
        if (moreInfo is! Map) continue;

        final durationStr = (moreInfo['duration'] ?? item['duration'] ?? '0').toString();
        final durationSec = int.tryParse(durationStr) ?? 0;
        final durationMs = durationSec * 1000;

        // Extract ONLY performing primary artists (NEVER composer/lyricist/writer `artists` list!)
        // Covers on JioSaavn list the cover singer under `primary_artists` and the original band
        // under `artists` (as songwriter/composer), which previously caused covers to hijack originals.
        final List<String> primaryArtistNames = [];
        final List<String> performingArtistNames = [];
        final artistMap = moreInfo['artistMap'];
        if (artistMap is Map) {
          if (artistMap['primary_artists'] is List) {
            final prim = (artistMap['primary_artists'] as List)
                .map((a) => a is Map ? _unescapeHtml(a['name']?.toString() ?? '') : '')
                .where((s) => s.isNotEmpty)
                .toList();
            primaryArtistNames.addAll(prim);
            performingArtistNames.addAll(prim);
          }
          if (artistMap['featured_artists'] is List) {
            performingArtistNames.addAll((artistMap['featured_artists'] as List)
                .map((a) => a is Map ? _unescapeHtml(a['name']?.toString() ?? '') : '')
                .where((s) => s.isNotEmpty));
          }
        }
        if (primaryArtistNames.isEmpty) {
          final singers = _unescapeHtml((moreInfo['singers'] ?? '').toString()).trim();
          if (singers.isNotEmpty) {
            primaryArtistNames.add(singers);
            performingArtistNames.add(singers);
          }
        }

        // Strict primary performing artist check: reject covers/tributes where target's
        // artist is not an actual primary performing artist!
        if (!TrackMatcher.matchesPrimaryArtist(targetTrack.artistName, primaryArtistNames)) {
          continue;
        }

        final candidateArtist = performingArtistNames.join(', ');
        final albumName = _unescapeHtml((moreInfo['album'] ?? '').toString());
        final subtitle = _unescapeHtml((item['subtitle'] ?? '').toString());

        // Reject cover/tribute/lullaby subtitles not requested by target
        if (subtitle.isNotEmpty) {
          final subVersions = TrackMatcher.extractVersions(subtitle, albumName: subtitle);
          final targetVersions = TrackMatcher.extractVersions(
            targetTrack.title,
            albumName: targetTrack.albumName,
          );
          if (!targetVersions.containsAll(subVersions)) {
            continue;
          }
        }

        final candidateTrack = Track(
          id: (item['id'] ?? '').toString(),
          title: title,
          artistName: candidateArtist,
          albumName: albumName,
          durationMs: durationMs,
          sourceProviderId: 'jiosaavn_hq',
        );

        // Strict 4-second duration match (covers/edits typically differ by 5-20+ seconds)
        if (!TrackMatcher.isMatch(targetTrack, candidateTrack, maxDeltaMs: 4000)) {
          continue;
        }

        // Match found! Decrypt media URL
        final encryptedUrl = (moreInfo['encrypted_media_url'] ?? '').toString();
        if (encryptedUrl.isEmpty) continue;

        final decryptedUrl = _decryptMediaUrl(encryptedUrl);
        if (decryptedUrl.isEmpty) continue;

        final has320 = (moreInfo['320kbps'] ?? '').toString().toLowerCase();
        final supports320 = has320 == 'true' || has320 == '1';

        final stream = _selectBestStream(decryptedUrl, supports320);
        if (stream == null) continue;

        return AudioStreamSource(
          url: stream.url,
          isLocalFile: false,
          codec: 'AAC',
          bitrateKbps: stream.bitrateKbps,
          sampleRate: 44100,
          bitDepth: 16,
          isLossless: false,
          durationMs: durationMs > 0 ? durationMs : null,
        );
      }
    } catch (e) {
      debugPrint('[JioSaavnAudioResolver] Lookup failed for "$query": $e');
    }

    return null;
  }

  String _decryptMediaUrl(String encryptedUrl) {
    try {
      return DesEcb.decryptBase64(encryptedUrl, _desKey).trim();
    } catch (_) {
      return '';
    }
  }

  _SaavnStreamResult? _selectBestStream(String decryptedUrl, bool supports320) {
    if (decryptedUrl.isEmpty) return null;
    // Upgrade cleartext http:// to https:// (Android enforces usesCleartextTraffic="false")
    final secureUrl = decryptedUrl.startsWith('http://')
        ? 'https://${decryptedUrl.substring(7)}'
        : decryptedUrl;

    final regex = RegExp(r'_(48|96|160|320)\.(mp4|aac|mp3)(?=[?#]|$)', caseSensitive: false);
    final match = regex.firstMatch(secureUrl);

    if (match == null) {
      return _SaavnStreamResult(secureUrl, 160);
    }

    final ext = match.group(2) ?? 'mp4';
    if (supports320) {
      final rewritten = secureUrl.replaceRange(match.start, match.end, '_320.$ext');
      return _SaavnStreamResult(rewritten, 320);
    }
    final rewritten = secureUrl.replaceRange(match.start, match.end, '_160.$ext');
    return _SaavnStreamResult(rewritten, 160);
  }

  static String _unescapeHtml(String text) {
    return text
        .replaceAll('&amp;', '&')
        .replaceAll('&quot;', '"')
        .replaceAll('&#039;', "'")
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>');
  }
}

class _SaavnStreamResult {
  final String url;
  final int bitrateKbps;
  const _SaavnStreamResult(this.url, this.bitrateKbps);
}
