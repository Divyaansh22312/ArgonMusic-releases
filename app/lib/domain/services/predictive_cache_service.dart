import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import '../../core/settings/app_settings.dart';
import '../models/music_models.dart';

class _CachedUrlEntry {
  final String url;
  final DateTime expiresAt;
  const _CachedUrlEntry(this.url, this.expiresAt);
  bool get isValid => DateTime.now().isBefore(expiresAt);
}

class _DiskCacheEntry {
  final String trackId;
  final String fileName;
  final int sizeBytes;
  int lastAccessedMs;

  _DiskCacheEntry({
    required this.trackId,
    required this.fileName,
    required this.sizeBytes,
    required this.lastAccessedMs,
  });

  Map<String, dynamic> toJson() => {
        'trackId': trackId,
        'fileName': fileName,
        'sizeBytes': sizeBytes,
        'lastAccessedMs': lastAccessedMs,
      };

  factory _DiskCacheEntry.fromJson(Map<String, dynamic> json) => _DiskCacheEntry(
        trackId: json['trackId'] as String? ?? '',
        fileName: json['fileName'] as String? ?? '',
        sizeBytes: (json['sizeBytes'] as num?)?.toInt() ?? 0,
        lastAccessedMs: (json['lastAccessedMs'] as num?)?.toInt() ?? 0,
      );
}

/// Hybrid Memory + Disk LRU Predictive Song Caching Service (v3.9.37).
///
/// Features:
/// - TTL-validated resolved stream URL cache (auto-invalidates expired streaming URLs)
/// - Persistent disk-backed LRU audio cache bounded by [AppSettings.songCacheLimitMb]
/// - Atomic `.part` -> final file writes so partial downloads never corrupt playback
/// - Background prefetch of the next 2 upcoming queue tracks for instant zero-lag skips
class PredictiveCacheService extends ChangeNotifier {
  static final PredictiveCacheService _instance = PredictiveCacheService._internal();
  factory PredictiveCacheService() => _instance;
  PredictiveCacheService._internal();

  static PredictiveCacheService get instance => _instance;

  static const Duration _urlTtl = Duration(minutes: 40);
  static const int _maxUrlEntries = 64;
  static const int _maxSingleFileBytes = 64 * 1024 * 1024; // 64 MB cap per cached track

  final Set<String> _prefetchedIds = {};
  final Map<String, _CachedUrlEntry> _resolvedStreamUrls = {};
  final Map<String, _DiskCacheEntry> _diskEntries = {};
  final Set<String> _inFlightDownloads = {};
  http.Client? _sharedClient;
  http.Client get _httpClient => _sharedClient ??= http.Client();
  Directory? _cacheDir;
  bool _diskIndexLoaded = false;

  int _cacheHits = 0;
  int _cacheMisses = 0;
  int _prefetchedCount = 0;
  int _totalDiskBytes = 0;

  Set<String> get prefetchedIds => Set.unmodifiable(_prefetchedIds);
  int get cacheHits => _cacheHits;
  int get cacheMisses => _cacheMisses;
  int get prefetchedCount => _prefetchedCount;
  int get cachedTrackCount => _diskEntries.length;
  int get cacheSizeBytes => _totalDiskBytes;
  double get cacheHitRate {
    final total = _cacheHits + _cacheMisses;
    return total == 0 ? 0.0 : _cacheHits / total;
  }

  @visibleForTesting
  void setCacheDirectoryForTesting(Directory? dir) {
    _cacheDir = dir;
    _diskIndexLoaded = false;
    _diskEntries.clear();
    _totalDiskBytes = 0;
  }

  bool isTrackPrefetched(String trackId) =>
      _prefetchedIds.contains(trackId) || _diskEntries.containsKey(trackId);
  bool isPrefetched(String trackId) => isTrackPrefetched(trackId);

  /// Returns a valid non-expired cached stream URL if available.
  String? getResolvedUrl(String trackId) {
    final entry = _resolvedStreamUrls[trackId];
    if (entry == null) return null;
    if (!entry.isValid) {
      _resolvedStreamUrls.remove(trackId);
      return null;
    }
    return entry.url;
  }

  /// Returns a verified local disk cache file path for instant offline/zero-buffer replay.
  Future<String?> getCachedAudioPath(String trackId) async {
    await _ensureDiskIndexLoaded();
    final entry = _diskEntries[trackId];
    if (entry == null || _cacheDir == null) return null;
    final file = File(p.join(_cacheDir!.path, entry.fileName));
    if (!await file.exists() || await file.length() < 4096) {
      _diskEntries.remove(trackId);
      _recomputeDiskBytes();
      unawaited(_persistDiskIndex());
      return null;
    }
    entry.lastAccessedMs = DateTime.now().millisecondsSinceEpoch;
    _cacheHits++;
    await _persistDiskIndex();
    notifyListeners();
    return file.path;
  }

  void markPrefetched(String trackId) {
    _prefetchedIds.add(trackId);
    _prefetchedCount++;
    notifyListeners();
  }

  /// Evicts a stale or expired cached URL for [trackId] so resume/recovery always fetches fresh audio.
  void invalidateUrl(String trackId) {
    _resolvedStreamUrls.remove(trackId);
    _prefetchedIds.remove(trackId);
  }

  /// Stores a freshly resolved URL with a 40-minute expiry window and optionally kicks off disk caching.
  void cacheResolvedUrl(String trackId, String url, {bool downloadToDisk = false}) {
    if (url.isEmpty) return;
    while (_resolvedStreamUrls.length >= _maxUrlEntries) {
      _resolvedStreamUrls.remove(_resolvedStreamUrls.keys.first);
    }
    _resolvedStreamUrls[trackId] = _CachedUrlEntry(url, DateTime.now().add(_urlTtl));
    _prefetchedIds.add(trackId);
    if (downloadToDisk &&
        url.startsWith('http') &&
        !Platform.environment.containsKey('FLUTTER_TEST')) {
      unawaited(_downloadAudioToDiskCache(trackId, url));
    }
  }

  /// Invoked when active playback track or queue index changes.
  void onTrackChanged({
    required Track? currentTrack,
    required List<Track> queue,
    required int currentIndex,
    Future<String?> Function(Track track)? streamUrlResolver,
  }) {
    if (!AppSettings().predictiveCaching) return;
    if (currentTrack == null || queue.isEmpty || currentIndex < 0) return;

    if (_prefetchedIds.contains(currentTrack.id) || _diskEntries.containsKey(currentTrack.id)) {
      _cacheHits++;
    } else {
      _cacheMisses++;
    }

    // Identify next 2 candidate tracks to predictive cache (i + 1, i + 2)
    final candidates = <Track>[];
    if (currentIndex + 1 < queue.length) {
      candidates.add(queue[currentIndex + 1]);
    }
    if (currentIndex + 2 < queue.length) {
      candidates.add(queue[currentIndex + 2]);
    }

    for (final nextTrack in candidates) {
      if (nextTrack.localPath != null && nextTrack.localPath!.isNotEmpty) continue;
      if (!_prefetchedIds.contains(nextTrack.id) && !_diskEntries.containsKey(nextTrack.id)) {
        _precacheTrack(nextTrack, streamUrlResolver);
      }
    }
  }

  Future<void> _precacheTrack(
    Track track,
    Future<String?> Function(Track track)? resolver,
  ) async {
    _prefetchedIds.add(track.id);
    _prefetchedCount++;
    notifyListeners();

    try {
      if (resolver != null) {
        final url = await resolver(track);
        if (url != null && url.isNotEmpty) {
          _resolvedStreamUrls[track.id] = _CachedUrlEntry(url, DateTime.now().add(_urlTtl));
          if (url.startsWith('http') && !Platform.environment.containsKey('FLUTTER_TEST')) {
            unawaited(_downloadAudioToDiskCache(track.id, url));
          }
        }
      }
    } catch (e) {
      debugPrint('[PredictiveCache] Pre-warm note for ${track.id}: $e');
    }
  }

  Future<void> _ensureDiskIndexLoaded() async {
    if (_diskIndexLoaded) return;
    _diskIndexLoaded = true;
    // In Flutter widget tests, do not touch the host OS temp directory unless
    // explicitly injected via setCacheDirectoryForTesting.
    if (Platform.environment.containsKey('FLUTTER_TEST') && _cacheDir == null) {
      return;
    }
    try {
      if (_cacheDir == null) {
        final base = await getTemporaryDirectory();
        _cacheDir = Directory(p.join(base.path, 'argon_song_cache'));
      }
      if (!await _cacheDir!.exists()) {
        await _cacheDir!.create(recursive: true);
      }
      final idxFile = File(p.join(_cacheDir!.path, 'index.json'));
      if (await idxFile.exists()) {
        final decoded = jsonDecode(await idxFile.readAsString());
        if (decoded is List) {
          for (final raw in decoded) {
            if (raw is Map<String, dynamic>) {
              final entry = _DiskCacheEntry.fromJson(raw);
              if (entry.trackId.isNotEmpty && entry.fileName.isNotEmpty) {
                final f = File(p.join(_cacheDir!.path, entry.fileName));
                if (await f.exists()) {
                  _diskEntries[entry.trackId] = entry;
                  _prefetchedIds.add(entry.trackId);
                }
              }
            }
          }
        }
      }
      _recomputeDiskBytes();
    } catch (e) {
      debugPrint('[PredictiveCache] Disk index init note: $e');
    }
  }

  Future<void> _downloadAudioToDiskCache(String trackId, String url) async {
    if (_inFlightDownloads.contains(trackId) || _inFlightDownloads.isNotEmpty) return;
    final limitBytes = (AppSettings().songCacheLimitMb.clamp(64, 8192)) * 1024 * 1024;
    if (limitBytes <= 0) return;

    _inFlightDownloads.add(trackId);
    try {
      await _ensureDiskIndexLoaded();
      if (_cacheDir == null || _diskEntries.containsKey(trackId)) return;

      final hash = sha256.convert(utf8.encode(trackId)).toString().substring(0, 24);
      final fileName = '$hash.audio';
      final partFile = File(p.join(_cacheDir!.path, '$fileName.part'));
      final finalFile = File(p.join(_cacheDir!.path, fileName));

      try {
        final req = http.Request('GET', Uri.parse(url));
        req.headers['User-Agent'] = 'ArgonMusic/3.9.40';
        final resp = await _httpClient.send(req).timeout(const Duration(seconds: 18));
        if (resp.statusCode != 200 && resp.statusCode != 206) return;
        final contentLen = resp.contentLength ?? 0;
        if (contentLen > _maxSingleFileBytes) return;

        final sink = partFile.openWrite();
        int written = 0;
        try {
          await for (final chunk in resp.stream) {
            written += chunk.length;
            if (written > _maxSingleFileBytes) {
              await sink.close();
              if (await partFile.exists()) await partFile.delete();
              return;
            }
            sink.add(chunk);
          }
          await sink.flush();
          await sink.close();
        } catch (_) {
          await sink.close();
          if (await partFile.exists()) await partFile.delete();
          return;
        }

        if (written < 8192) {
          if (await partFile.exists()) await partFile.delete();
          return;
        }

        if (await finalFile.exists()) await finalFile.delete();
        await partFile.rename(finalFile.path);

        _diskEntries[trackId] = _DiskCacheEntry(
          trackId: trackId,
          fileName: fileName,
          sizeBytes: written,
          lastAccessedMs: DateTime.now().millisecondsSinceEpoch,
        );
        _recomputeDiskBytes();
        await _evictLruIfNeeded(limitBytes);
        await _persistDiskIndex();
        notifyListeners();
      } catch (e) {
        debugPrint('[PredictiveCache] Disk cache transfer note for $trackId: $e');
      }
    } catch (e) {
      debugPrint('[PredictiveCache] Disk cache write note for $trackId: $e');
    } finally {
      _inFlightDownloads.remove(trackId);
    }
  }

  /// Direct synchronous-friendly write helper (used by tests & stream teeing).
  Future<File?> storeBytesInDiskCache(String trackId, List<int> bytes) async {
    await _ensureDiskIndexLoaded();
    if (_cacheDir == null || bytes.isEmpty) return null;
    final hash = sha256.convert(utf8.encode(trackId)).toString().substring(0, 24);
    final fileName = '$hash.audio';
    final finalFile = File(p.join(_cacheDir!.path, fileName));
    await finalFile.writeAsBytes(bytes, flush: true);
    _diskEntries[trackId] = _DiskCacheEntry(
      trackId: trackId,
      fileName: fileName,
      sizeBytes: bytes.length,
      lastAccessedMs: DateTime.now().millisecondsSinceEpoch,
    );
    _prefetchedIds.add(trackId);
    _recomputeDiskBytes();
    final limitBytes = (AppSettings().songCacheLimitMb.clamp(64, 8192)) * 1024 * 1024;
    await _evictLruIfNeeded(limitBytes);
    await _persistDiskIndex();
    notifyListeners();
    return finalFile;
  }

  Future<void> _evictLruIfNeeded(int limitBytes) async {
    if (_totalDiskBytes <= limitBytes || _cacheDir == null) return;
    final sorted = _diskEntries.values.toList()
      ..sort((a, b) => a.lastAccessedMs.compareTo(b.lastAccessedMs));
    for (final oldest in sorted) {
      if (_totalDiskBytes <= limitBytes) break;
      final f = File(p.join(_cacheDir!.path, oldest.fileName));
      try {
        if (await f.exists()) await f.delete();
      } catch (_) {}
      _diskEntries.remove(oldest.trackId);
      _totalDiskBytes = (_totalDiskBytes - oldest.sizeBytes).clamp(0, 1 << 62);
    }
  }

  void _recomputeDiskBytes() {
    int total = 0;
    for (final e in _diskEntries.values) {
      total += e.sizeBytes;
    }
    _totalDiskBytes = total;
  }

  Future<void> _persistDiskIndex() async {
    if (_cacheDir == null) return;
    try {
      final idxFile = File(p.join(_cacheDir!.path, 'index.json'));
      final encoded = jsonEncode(_diskEntries.values.map((e) => e.toJson()).toList());
      await idxFile.writeAsString(encoded, flush: true);
    } catch (_) {}
  }

  void markCacheHit(String trackId) {
    if (_prefetchedIds.contains(trackId) || _diskEntries.containsKey(trackId)) {
      _cacheHits++;
      notifyListeners();
    }
  }

  Future<void> clearDiskCache() async {
    await _ensureDiskIndexLoaded();
    if (_cacheDir != null && await _cacheDir!.exists()) {
      try {
        for (final entity in _cacheDir!.listSync()) {
          if (entity is File) {
            await entity.delete();
          }
        }
      } catch (_) {}
    }
    _diskEntries.clear();
    _totalDiskBytes = 0;
    notifyListeners();
  }

  void clear() {
    _prefetchedIds.clear();
    _resolvedStreamUrls.clear();
    _cacheHits = 0;
    _cacheMisses = 0;
    _prefetchedCount = 0;
    notifyListeners();
  }
}
