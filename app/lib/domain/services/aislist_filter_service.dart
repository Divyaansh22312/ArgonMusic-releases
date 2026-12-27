import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import '../../core/settings/app_settings.dart';
import '../models/music_models.dart';

/// Filters AI-generated music channels using the community-maintained AiSList blocklist
/// (AiSList, aisloplist.com, CC BY-NC 4.0) with ETag-cached local persistence.
class AiSListFilterService extends ChangeNotifier {
  static final AiSListFilterService instance = AiSListFilterService._();
  AiSListFilterService._();

  static const String blocklistUrl =
      'https://raw.githubusercontent.com/Override92/AiSList/main/AiSList/aislist_blocklist.txt';

  final Set<String> _blockedNamesNormalized = {};
  final Set<String> _blockedChannelIds = {};
  bool _loaded = false;
  bool _isRefreshing = false;
  DateTime? _lastCheckedAt;
  http.Client _http = http.Client();

  int get blockedCount => _blockedNamesNormalized.length + _blockedChannelIds.length;
  bool get isLoaded => _loaded;

  @visibleForTesting
  void setHttpClientForTesting(http.Client client) {
    _http = client;
  }

  @visibleForTesting
  void seedEntriesForTesting(Iterable<String> rawLines) {
    _blockedNamesNormalized.clear();
    _blockedChannelIds.clear();
    _parseLines(rawLines.join('\n'));
    _loaded = true;
    notifyListeners();
  }

  static String _normalize(String raw) {
    return raw
        .toLowerCase()
        .replaceAll(RegExp(r'\s*-\s*topic$'), '')
        .replaceAll(RegExp(r'[^a-z0-9\s]+'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  static (Set<String>, Set<String>) _parseLinesStatic(String body) {
    final nextNames = <String>{};
    final nextIds = <String>{};
    final channelIdRe = RegExp(r'^UC[a-zA-Z0-9_-]{20,}$');
    final splitRe = RegExp(r'[|\t,]');
    final topicRe = RegExp(r'\s*-\s*topic$');
    final nonAlnumRe = RegExp(r'[^a-z0-9\s]+');
    final wsRe = RegExp(r'\s+');
    for (final rawLine in body.split('\n')) {
      final line = rawLine.trim();
      if (line.isEmpty || line.startsWith('#') || line.startsWith('//')) continue;
      final parts = line.split(splitRe);
      for (final part in parts) {
        final token = part.trim();
        if (token.isEmpty) continue;
        if (channelIdRe.hasMatch(token)) {
          nextIds.add(token);
        } else {
          final norm = token
              .toLowerCase()
              .replaceAll(topicRe, '')
              .replaceAll(nonAlnumRe, ' ')
              .replaceAll(wsRe, ' ')
              .trim();
          if (norm.length >= 2) {
            nextNames.add(norm);
          }
        }
      }
    }
    return (nextNames, nextIds);
  }

  void _applyParsed((Set<String>, Set<String>) parsed) {
    final (nextNames, nextIds) = parsed;
    if (nextNames.isNotEmpty || nextIds.isNotEmpty) {
      _blockedNamesNormalized
        ..clear()
        ..addAll(nextNames);
      _blockedChannelIds
        ..clear()
        ..addAll(nextIds);
    }
  }

  void _parseLines(String body) {
    _applyParsed(_parseLinesStatic(body));
  }

  File? _cacheFile() {
    final dir = AppSettings.cachedSupportDirPath;
    if (dir == null || dir.isEmpty) return null;
    return File(p.join(dir, 'aislist_blocklist.txt'));
  }

  File? _etagFile() {
    final dir = AppSettings.cachedSupportDirPath;
    if (dir == null || dir.isEmpty) return null;
    return File(p.join(dir, 'aislist_blocklist.etag'));
  }

  Future<void> ensureLoaded({bool forceRefresh = false}) async {
    if (Platform.environment.containsKey('FLUTTER_TEST')) return;
    if (!_loaded) {
      _loaded = true;
      try {
        final f = _cacheFile();
        if (f != null && f.existsSync()) {
          final raw = await f.readAsString();
          final parsed = await Isolate.run(() => _parseLinesStatic(raw));
          _applyParsed(parsed);
        }
      } catch (_) {}
    }

    final now = DateTime.now();
    if (!forceRefresh &&
        _lastCheckedAt != null &&
        now.difference(_lastCheckedAt!).inHours < 12 &&
        blockedCount > 0) {
      return;
    }
    if (_isRefreshing) return;
    _isRefreshing = true;
    _lastCheckedAt = now;

    try {
      final headers = <String, String>{
        'User-Agent': 'ArgonMusic/3.9.35',
      };
      final etagF = _etagFile();
      if (!forceRefresh && etagF != null && etagF.existsSync()) {
        final savedEtag = (await etagF.readAsString()).trim();
        if (savedEtag.isNotEmpty && blockedCount > 0) {
          headers['If-None-Match'] = savedEtag;
        }
      }

      final resp = await _http
          .get(Uri.parse(blocklistUrl), headers: headers)
          .timeout(const Duration(seconds: 8));
      if (resp.statusCode == 200 && resp.body.isNotEmpty) {
        final parsed = await Isolate.run(() => _parseLinesStatic(resp.body));
        _applyParsed(parsed);
        final f = _cacheFile();
        if (f != null) {
          await f.writeAsString(resp.body);
        }
        final etag = resp.headers['etag'];
        if (etag != null && etag.isNotEmpty && etagF != null) {
          await etagF.writeAsString(etag);
        }
        notifyListeners();
      }
    } catch (e) {
      debugPrint('[AiSList] Refresh note: $e');
    } finally {
      _isRefreshing = false;
    }
  }

  /// Returns true if [track] matches a channel/artist on the AiSList blocklist.
  bool isBlockedTrack(Track track) {
    if (!AppSettings().hideAiGeneratedSongs) return false;
    if (blockedCount == 0) return false;

    final rawArtist = track.artistName.trim();
    if (rawArtist.isEmpty) return false;
    if (_blockedChannelIds.contains(rawArtist)) return true;

    final fullNorm = _normalize(rawArtist);
    if (_blockedNamesNormalized.contains(fullNorm)) return true;

    // Also check individual artists separated by comma, &, or feat.
    final parts = rawArtist.split(RegExp(r'[,&•/]|\bfeat\.?\b|\bft\.?\b', caseSensitive: false));
    for (final part in parts) {
      final n = _normalize(part);
      if (n.length >= 2 && _blockedNamesNormalized.contains(n)) {
        return true;
      }
    }
    return false;
  }

  /// Filters AI-generated tracks out when `hideAiGeneratedSongs` is enabled.
  List<Track> filterTracks(List<Track> tracks) {
    if (!AppSettings().hideAiGeneratedSongs || blockedCount == 0 || tracks.isEmpty) {
      return tracks;
    }
    return tracks.where((t) => !isBlockedTrack(t)).toList();
  }
}
