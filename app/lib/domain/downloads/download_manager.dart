import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../core/database/app_database.dart';
import '../../core/settings/app_settings.dart';
import '../models/music_models.dart';
import '../providers/unified_music_repository.dart';
import '../video/video_stream_resolver.dart';
import 'audio_tag_embedder.dart';

enum DownloadStatus {
  queued,
  downloading,
  completed,
  failed,
  paused,
  cancelled,
}

class DownloadTask {
  final Track track;
  DownloadStatus status;
  double progress;
  int bytesDownloaded;
  int totalBytes;
  int speedBytesPerSecond;
  String? filePath;
  String? error;
  DateTime startedAt;
  int retryCount;

  DownloadTask({
    required this.track,
    this.status = DownloadStatus.queued,
    this.progress = 0.0,
    this.bytesDownloaded = 0,
    this.totalBytes = 0,
    this.speedBytesPerSecond = 0,
    this.filePath,
    this.error,
    DateTime? startedAt,
    this.retryCount = 0,
  }) : startedAt = startedAt ?? DateTime.now();

  String get id => track.id;

  String get formattedSpeed {
    if (speedBytesPerSecond >= 1024 * 1024) {
      return '${(speedBytesPerSecond / (1024 * 1024)).toStringAsFixed(1)} MB/s';
    } else if (speedBytesPerSecond >= 1024) {
      return '${(speedBytesPerSecond / 1024).toStringAsFixed(0)} KB/s';
    } else if (speedBytesPerSecond > 0) {
      return '$speedBytesPerSecond B/s';
    }
    return '';
  }

  String get formattedProgress {
    final speedStr = formattedSpeed;
    final suffix = speedStr.isNotEmpty ? ' • $speedStr' : '';
    if (totalBytes > 0) {
      final curMb = (bytesDownloaded / (1024 * 1024)).toStringAsFixed(1);
      final totMb = (totalBytes / (1024 * 1024)).toStringAsFixed(1);
      return '$curMb MB / $totMb MB (${(progress * 100).toStringAsFixed(0)}%)$suffix';
    }
    return '${(bytesDownloaded / (1024 * 1024)).toStringAsFixed(1)} MB$suffix';
  }
}

class DownloadManager extends ChangeNotifier {
  static DownloadManager? _instance;
  static DownloadManager get instance => _instance ??= DownloadManager._internal();
  factory DownloadManager() => instance;

  DownloadManager._internal();

  UnifiedMusicRepository? repository;
  AppDatabase? _database;
  final Map<String, DownloadTask> _tasks = {};
  final List<String> _downloadQueue = [];
  final Map<String, String> _downloadedVideoPaths = {};
  final Set<String> _activeVideoDownloadIds = {};
  int _activeDownloadsCount = 0;

  /// Sanitizes a track's title & artist into a clean, cross-platform filename
  /// (`Song Title - Artist.ext`) instead of opaque catalog IDs.
  static String buildSanitizedSongFilename(Track track, String ext, {String? fallbackId}) {
    String cleanPart(String raw) {
      return raw
          .replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1F]'), ' ')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim()
          .replaceAll(RegExp(r'^\.+|\.+$'), '');
    }

    final title = cleanPart(track.title);
    final artist = cleanPart(track.artistName);
    final hasArtist = artist.isNotEmpty &&
        artist.toLowerCase() != 'unknown artist' &&
        artist.toLowerCase() != 'various artists';
    String base = title.isNotEmpty
        ? (hasArtist ? '$title - $artist' : title)
        : cleanPart(fallbackId ?? track.id);
    if (base.isEmpty) base = 'ArgonMusic_Track';
    if (base.length > 120) base = base.substring(0, 120).trim();
    final cleanExt = ext.replaceFirst(RegExp(r'^\.+'), '').toLowerCase();
    return '$base.$cleanExt';
  }

  File _resolveUniqueSongFile(Directory dir, Track track, String ext) {
    final primaryName = buildSanitizedSongFilename(track, ext);
    final primary = File(p.join(dir.path, primaryName));
    if (!primary.existsSync()) return primary;
    final existingPath = _tasks[track.id]?.filePath;
    if (existingPath != null && p.equals(existingPath, primary.path)) {
      return primary;
    }
    final stem = p.basenameWithoutExtension(primaryName);
    final shortId = track.id.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '');
    final suffix = shortId.length > 6 ? shortId.substring(0, 6) : shortId;
    return File(p.join(dir.path, '$stem ($suffix).$ext'));
  }

  bool isVideoDownloaded(String trackId) => getDownloadedVideoPath(trackId) != null;

  String? getDownloadedVideoPath(String trackId) {
    final cached = _downloadedVideoPaths[trackId];
    if (cached != null && File(cached).existsSync() && File(cached).lengthSync() > 4096) {
      return cached;
    }
    if (downloadsDir != null) {
      final mvDir = Directory(p.join(downloadsDir!.path, 'music_videos'));
      if (mvDir.existsSync()) {
        final legacy = File(p.join(mvDir.path, '$trackId.mp4'));
        if (legacy.existsSync() && legacy.lengthSync() > 4096) {
          _downloadedVideoPaths[trackId] = legacy.path;
          return legacy.path;
        }
      }
    }
    return null;
  }

  bool isVideoDownloading(String trackId) => _activeVideoDownloadIds.contains(trackId);

  Future<void> _loadVideoDownloadsIndex() async {
    if (downloadsDir == null) return;
    try {
      final idxFile = File(p.join(downloadsDir!.path, 'video_downloads_index.json'));
      if (!await idxFile.exists()) return;
      final map = jsonDecode(await idxFile.readAsString());
      if (map is Map) {
        for (final entry in map.entries) {
          final path = entry.value?.toString() ?? '';
          if (path.isNotEmpty && File(path).existsSync()) {
            _downloadedVideoPaths[entry.key.toString()] = path;
          }
        }
      }
    } catch (_) {}
  }

  Future<void> _persistVideoDownloadsIndex() async {
    if (downloadsDir == null) return;
    try {
      final idxFile = File(p.join(downloadsDir!.path, 'video_downloads_index.json'));
      await idxFile.writeAsString(jsonEncode(_downloadedVideoPaths), flush: true);
    } catch (_) {}
  }

  int downloadAllTracks(List<Track> tracks) {
    int queued = 0;
    for (final track in tracks) {
      if (!isDownloaded(track.id)) {
        queueDownload(track);
        queued++;
      }
    }
    if (queued > 0) {
      inAppDownloadEvent.value = 'Queued $queued song${queued == 1 ? '' : 's'} for offline download';
    }
    return queued;
  }

  /// Finds the verified Official Music Video for [track] and saves it locally so
  /// switching to Music Video mode works instantaneously without mobile data.
  Future<String?> downloadMusicVideo(Track track) async {
    final existing = getDownloadedVideoPath(track.id);
    if (existing != null) return existing;
    if (_activeVideoDownloadIds.contains(track.id)) return null;

    _activeVideoDownloadIds.add(track.id);
    notifyListeners();
    try {
      downloadsDir ??= await resolveDownloadsDirectory();
      final mvDir = Directory(p.join(downloadsDir!.path, 'music_videos'));
      if (!await mvDir.exists()) {
        await mvDir.create(recursive: true);
      }
      final stream = await VideoStreamResolver().resolveVideoStream(
        track.id,
        title: track.title,
        artist: track.artistName,
        trackDurationMs: track.durationMs,
        strictOfficialMatch: true,
        qualityPreference: '720p',
        preferHls: false,
      );
      if (stream == null || !stream.url.startsWith('http')) return null;

      final filename = buildSanitizedSongFilename(track, 'mp4');
      final tmpFile = File(p.join(mvDir.path, '${track.id}_mv.tmp'));
      final outFile = File(p.join(mvDir.path, filename));

      final client = _httpClient ?? http.Client();
      final req = http.Request('GET', Uri.parse(stream.url));
      req.headers.addAll(stream.httpHeaders);
      final resp = await client.send(req).timeout(const Duration(seconds: 25));
      if (resp.statusCode != 200 && resp.statusCode != 206) {
        await resp.stream.drain<void>();
        return null;
      }
      final sink = tmpFile.openWrite();
      await resp.stream.pipe(sink);
      await sink.close();
      if (await tmpFile.length() < 8192) {
        try {
          await tmpFile.delete();
        } catch (_) {}
        return null;
      }
      if (await outFile.exists()) await outFile.delete();
      await tmpFile.rename(outFile.path);
      _downloadedVideoPaths[track.id] = outFile.path;
      await _persistVideoDownloadsIndex();
      return outFile.path;
    } catch (e) {
      debugPrint('[DownloadManager] Music video download error for ${track.title}: $e');
      return null;
    } finally {
      _activeVideoDownloadIds.remove(track.id);
      notifyListeners();
    }
  }

  Future<int> downloadAllMusicVideos(List<Track> tracks) async {
    if (tracks.isEmpty) return 0;
    inAppDownloadEvent.value = 'Finding & downloading music videos for ${tracks.length} tracks...';
    int succeeded = 0;
    for (final track in tracks) {
      if (isVideoDownloaded(track.id)) {
        succeeded++;
        continue;
      }
      final path = await downloadMusicVideo(track);
      if (path != null) succeeded++;
    }
    inAppDownloadEvent.value =
        'Downloaded $succeeded/${tracks.length} music videos for instant offline playback';
    return succeeded;
  }
  static const int maxConcurrentDownloads = 2;
  http.Client? _httpClient;
  Directory? downloadsDir;
  bool _isInitialized = false;
  bool _dbTasksLoaded = false;

  /// User-facing in-app download event notifier for toasts/snackbars.
  final ValueNotifier<String?> inAppDownloadEvent = ValueNotifier<String?>(null);

  /// Optional hook to mock Wi-Fi connectivity in tests.
  bool Function()? wifiConnectivityChecker;

  Map<String, DownloadTask> get tasks => Map.unmodifiable(_tasks);
  List<DownloadTask> get allTasks => _tasks.values.toList();
  List<DownloadTask> get completedTasks =>
      _tasks.values.where((t) => t.status == DownloadStatus.completed).toList();
  List<DownloadTask> get activeTasks => _tasks.values
      .where((t) => t.status == DownloadStatus.downloading || t.status == DownloadStatus.queued)
      .toList();

  void addTaskForTesting(DownloadTask task) {
    _tasks[task.id] = task;
    notifyListeners();
  }

  void clearTasksForTesting() {
    _tasks.clear();
    notifyListeners();
  }

  /// Checks whether Wi-Fi or unmetered broadband network is active.
  Future<bool> isWifiAvailable() async {
    if (wifiConnectivityChecker != null) {
      return wifiConnectivityChecker!();
    }
    if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
      return true;
    }
    if (Platform.isAndroid && !Platform.environment.containsKey('FLUTTER_TEST')) {
      try {
        final nativeResult = await _downloadChannel
            .invokeMethod<bool>('isWifiOrUnmetered')
            .timeout(const Duration(seconds: 3));
        if (nativeResult != null) {
          return nativeResult;
        }
      } catch (e) {
        debugPrint('DownloadManager: Native Wi-Fi check note: $e');
      }
    }
    try {
      final interfaces = await NetworkInterface.list();
      if (interfaces.isEmpty) return true;
      for (final iface in interfaces) {
        final name = iface.name.toLowerCase();
        if (name.contains('wlan') ||
            name.contains('swlan') ||
            name.contains('wi-fi') ||
            name.contains('wifi') ||
            name.contains('eth') ||
            name.contains('ethernet')) {
          return true;
        }
      }
      final hasCellularOnly = interfaces.every((i) =>
          i.name.toLowerCase().contains('rmnet') ||
          i.name.toLowerCase().contains('ccmni') ||
          i.name.toLowerCase().contains('pdp') ||
          i.name.toLowerCase().contains('cellular'));
      return !hasCellularOnly;
    } catch (_) {
      return true;
    }
  }

  static Future<bool> _isDirectoryWritable(Directory dir) async {
    try {
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      // On Android 11+ Scoped Storage, an old downloads_index.json created by a previous
      // install/UID can exist in shared Downloads while denying read/write access.
      final existingIndex = File(p.join(dir.path, 'downloads_index.json'));
      if (await existingIndex.exists()) {
        try {
          await existingIndex.readAsString();
        } catch (_) {
          return false;
        }
      }
      final testFile = File(p.join(dir.path, '.test_write_${DateTime.now().microsecondsSinceEpoch}.tmp'));
      await testFile.writeAsString('ok');
      final ok = await testFile.exists();
      if (ok) {
        await testFile.delete();
      }
      return ok;
    } catch (_) {
      return false;
    }
  }

  /// Resolves the canonical writable downloads directory for the platform.
  /// Works across Android 8–16 (Scoped Storage & legacy permissions) and Desktop.
  static Future<Directory> resolveDownloadsDirectory({Directory? overrideDir}) async {
    if (overrideDir != null) {
      if (!await overrideDir.exists()) {
        await overrideDir.create(recursive: true);
      }
      return overrideDir;
    }

    if (Platform.isAndroid) {
      final custom = AppSettings().customDownloadPath;
      if (custom != null && custom.trim().isNotEmpty) {
        final customDir = Directory(custom.trim());
        if (await _isDirectoryWritable(customDir)) {
          return customDir;
        }
      }

      // Check standard Android folders if accessible, otherwise fall through cleanly
      // to app-scoped external/internal directories (guaranteed writable on Android 8-16).
      final candidatePaths = [
        '/storage/emulated/0/Download/ArgonDownloads',
        '/storage/emulated/0/Music/ArgonDownloads',
        '/storage/emulated/0/ArgonDownloads',
        '/storage/emulated/0/ArgonMusic',
      ];

      for (final path in candidatePaths) {
        final dir = Directory(path);
        if (await _isDirectoryWritable(dir)) {
          return dir;
        }
      }

      // App-scoped public-alias directories via path_provider (zero runtime permission required on API 26-36)
      try {
        final extDir = await getDownloadsDirectory();
        if (extDir != null) {
          final dir = Directory(p.join(extDir.path, 'ArgonDownloads'));
          if (await _isDirectoryWritable(dir)) return dir;
        }
      } catch (_) {}

      try {
        final extStorage = await getExternalStorageDirectory();
        if (extStorage != null) {
          final dir = Directory(p.join(extStorage.path, 'ArgonDownloads'));
          if (await _isDirectoryWritable(dir)) return dir;
        }
      } catch (_) {}

      try {
        final supportDir = await getApplicationSupportDirectory();
        final dir = Directory(p.join(supportDir.path, 'argonmusic', 'downloads'));
        if (await _isDirectoryWritable(dir)) return dir;
      } catch (_) {}

      try {
        final docsDir = await getApplicationDocumentsDirectory();
        final dir = Directory(p.join(docsDir.path, 'ArgonDownloads'));
        if (await _isDirectoryWritable(dir)) return dir;
      } catch (_) {}

      final fallback = Directory(p.join(Directory.systemTemp.path, 'argonmusic_downloads'));
      if (!await fallback.exists()) await fallback.create(recursive: true);
      return fallback;
    } else if (Platform.isIOS) {
      final base = await getApplicationSupportDirectory();
      final dir = Directory(p.join(base.path, 'argonmusic', 'downloads'));
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      return dir;
    } else {
      final custom = AppSettings().customDownloadPath;
      if (custom != null && custom.trim().isNotEmpty) {
        final customDir = Directory(custom.trim());
        if (await _isDirectoryWritable(customDir)) {
          return customDir;
        }
      }
      final docDir = await getApplicationDocumentsDirectory();
      final dir = Directory(p.join(docDir.path, 'ArgonDownloads'));
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      return dir;
    }
  }

  Future<void> _migrateOldDownloadsIfAny() async {
    if (!Platform.isAndroid || downloadsDir == null) return;
    try {
      final oldDirsToScan = <Directory>[];
      try {
        final base = await getApplicationSupportDirectory();
        oldDirsToScan.add(Directory(p.join(base.path, 'argonmusic', 'downloads')));
      } catch (_) {}
      oldDirsToScan.add(Directory('/storage/emulated/0/ArgonMusic'));
      oldDirsToScan.add(Directory('/storage/emulated/0/Music/ArgonMusic'));

      for (final oldDir in oldDirsToScan) {
        if (await oldDir.exists() && oldDir.path != downloadsDir!.path) {
          final entities = await oldDir.list().toList();
          for (final entity in entities) {
            if (entity is File) {
              final fileName = p.basename(entity.path);
              final newTarget = File(p.join(downloadsDir!.path, fileName));
              if (!await newTarget.exists()) {
                await entity.copy(newTarget.path);
                await entity.delete();
              } else {
                await entity.delete();
              }
            }
          }
        }
      }
    } catch (e) {
      debugPrint("DownloadManager: Note on migrating old downloads: $e");
    }
  }

  static const MethodChannel _downloadChannel = MethodChannel('com.argonmusic.app/downloads');

  void _notifyProgress(DownloadTask task, int progressPercent) {
    if (progressPercent == 0) {
      inAppDownloadEvent.value = '"${task.track.title}" is being downloaded...';
    }
    if (!Platform.isAndroid || Platform.environment.containsKey('FLUTTER_TEST')) return;
    _downloadChannel.invokeMethod('showProgress', {
      'id': task.id,
      'title': task.track.title,
      'artist': task.track.artistName,
      'progress': progressPercent,
    }).catchError((_) {});
  }

  void _notifyCompleted(DownloadTask task) {
    inAppDownloadEvent.value = '"${task.track.title}" downloaded!';
    if (!Platform.isAndroid || Platform.environment.containsKey('FLUTTER_TEST')) return;
    _downloadChannel.invokeMethod('showCompleted', {
      'id': task.id,
      'title': task.track.title,
      'artist': task.track.artistName,
    }).catchError((_) {});
  }

  void _cancelNotification(String taskId) {
    if (!Platform.isAndroid || Platform.environment.containsKey('FLUTTER_TEST')) return;
    _downloadChannel.invokeMethod('cancel', {
      'id': taskId,
    }).catchError((_) {});
  }

  void _scanMediaFile(String filePath) {
    if (!Platform.isAndroid || Platform.environment.containsKey('FLUTTER_TEST')) return;
    _downloadChannel.invokeMethod('scanFile', {
      'filePath': filePath,
    }).catchError((_) {});
  }

  Future<void> init({
    UnifiedMusicRepository? repo,
    AppDatabase? database,
    Directory? baseDir,
    http.Client? httpClient,
  }) async {
    repository = repo ?? repository;
    if (database != null && _database != database) {
      _database = database;
      _dbTasksLoaded = false;
    }
    _httpClient = httpClient ?? _httpClient ?? http.Client();

    if (Platform.environment.containsKey('FLUTTER_TEST') && baseDir == null) {
      downloadsDir ??= Directory(p.join(Directory.systemTemp.path, 'argonmusic_test_downloads'));
      _isInitialized = true;
      return;
    }

    if (!_isInitialized || baseDir != null || downloadsDir == null) {
      _isInitialized = true;
      try {
        downloadsDir = await resolveDownloadsDirectory(overrideDir: baseDir);
        await _migrateOldDownloadsIfAny();
      } catch (e, st) {
        debugPrint("DownloadManager resolveDownloadsDirectory note: $e\n$st");
        downloadsDir = Directory(p.join(Directory.systemTemp.path, 'argonmusic_downloads'));
        if (!downloadsDir!.existsSync()) {
          downloadsDir!.createSync(recursive: true);
        }
      }
    }

    if (_database != null && !_dbTasksLoaded) {
      _dbTasksLoaded = true;
      try {
        if (!_database!.isClosed) {
          await _database?.pauseActiveDownloads();
        }
      } catch (e) {
        debugPrint("DownloadManager pauseActiveDownloads note: $e");
      }

      await _loadPersistedDatabaseTasks();
      if (_tasks.isEmpty) {
        await _loadLegacyIndex();
      }
      _verifyCompletedFiles();
      notifyListeners();

      if (_downloadQueue.isNotEmpty) {
        _processQueue();
      }
    }
  }

  Future<void> _loadPersistedDatabaseTasks() async {
    if (_database == null || _database!.isClosed) return;
    try {
      final records = await _database!.getAllDownloadRecords();
      for (final r in records) {
        final trackId = r['track_id'] as String;
        final track = Track(
          id: trackId,
          title: r['title'] as String,
          artistName: r['artist_name'] as String,
          albumName: r['album_name'] as String? ?? '',
          durationMs: r['duration_ms'] as int? ?? 0,
          coverUrl: r['cover_url'] as String?,
          sourceProviderId: r['source_provider_id'] as String? ?? 'youtube',
          isLossless: (r['is_lossless'] == 1 || r['is_lossless'] == true),
          localPath: r['local_path'] as String?,
          trackNumber: r['track_number'] as int?,
        );

        final rawStatus = r['status'] as String? ?? 'queued';
        DownloadStatus status;
        switch (rawStatus) {
          case 'downloading':
            status = DownloadStatus.paused; // process paused on launch
            break;
          case 'completed':
            status = DownloadStatus.completed;
            break;
          case 'failed':
            status = DownloadStatus.failed;
            break;
          case 'paused':
            status = DownloadStatus.paused;
            break;
          case 'cancelled':
            continue; // omit cancelled records
          default:
            status = DownloadStatus.queued;
        }

        final task = DownloadTask(
          track: track,
          status: status,
          progress: (r['progress'] is num) ? (r['progress'] as num).toDouble() : (status == DownloadStatus.completed ? 1.0 : 0.0),
          bytesDownloaded: r['bytes_downloaded'] as int? ?? 0,
          totalBytes: r['total_bytes'] as int? ?? 0,
          filePath: r['local_path'] as String?,
          error: r['error_message'] as String?,
        );

        _tasks[trackId] = task;

        if (status == DownloadStatus.queued) {
          if (!_downloadQueue.contains(trackId)) {
            _downloadQueue.add(trackId);
          }
        }
      }
    } catch (e) {
      debugPrint("DownloadManager _loadPersistedDatabaseTasks note: $e");
    }
  }

  Future<void> _loadLegacyIndex() async {
    if (downloadsDir == null) return;
    await _loadVideoDownloadsIndex();
    final indexFile = File(p.join(downloadsDir!.path, 'downloads_index.json'));
    if (!await indexFile.exists()) return;

    try {
      final jsonStr = await indexFile.readAsString();
      final list = jsonDecode(jsonStr) as List<dynamic>;
      for (final item in list) {
        final map = item as Map<String, dynamic>;
        final track = Track(
          id: map['id'] as String,
          title: map['title'] as String,
          artistName: map['artistName'] as String,
          albumName: map['albumName'] as String? ?? '',
          durationMs: map['durationMs'] as int? ?? 0,
          coverUrl: map['coverUrl'] as String?,
          sourceProviderId: 'local_download',
          isLossless: map['isLossless'] as bool? ?? false,
          localPath: map['filePath'] as String?,
        );
        final file = File(map['filePath'] as String? ?? '');
        if (await file.exists()) {
          final task = DownloadTask(
            track: track,
            status: DownloadStatus.completed,
            progress: 1.0,
            bytesDownloaded: await file.length(),
            totalBytes: await file.length(),
            filePath: file.path,
          );
          _tasks[track.id] = task;
          await _saveTaskToDatabase(task);
        }
      }
    } catch (_) {}
  }

  void _verifyCompletedFiles() {
    final toRemove = <String>[];
    for (final task in _tasks.values) {
      if (task.status == DownloadStatus.completed) {
        final path = task.filePath ?? getDownloadedPath(task.id);
        if (path == null || !File(path).existsSync()) {
          toRemove.add(task.id);
        } else {
          task.filePath = path;
        }
      }
    }
    for (final id in toRemove) {
      _tasks.remove(id);
      _database?.deleteDownloadRecord(id);
    }
  }

  Future<void> _saveTaskToDatabase(DownloadTask task) async {
    if (_database == null) return;
    try {
      await _database!.saveDownloadRecord({
        'track_id': task.track.id,
        'title': task.track.title,
        'artist_name': task.track.artistName,
        'album_name': task.track.albumName,
        'duration_ms': task.track.durationMs,
        'cover_url': task.track.coverUrl,
        'source_provider_id': task.track.sourceProviderId,
        'is_lossless': task.track.isLossless,
        'local_path': task.filePath,
        'status': task.status.name,
        'progress': task.progress,
        'bytes_downloaded': task.bytesDownloaded,
        'total_bytes': task.totalBytes,
        'error_message': task.error,
        'track_number': task.track.trackNumber,
      });
    } catch (e) {
      debugPrint("DownloadManager _saveTaskToDatabase error: $e");
    }
  }

  Future<void> _persistIndex() async {
    if (downloadsDir == null) return;
    final indexFile = File(p.join(downloadsDir!.path, 'downloads_index.json'));
    final list = _tasks.values.where((t) => t.status == DownloadStatus.completed).map((t) => {
      'id': t.track.id,
      'title': t.track.title,
      'artistName': t.track.artistName,
      'albumName': t.track.albumName,
      'durationMs': t.track.durationMs,
      'coverUrl': t.track.coverUrl,
      'isLossless': t.track.isLossless,
      'filePath': t.filePath,
    }).toList();

    try {
      await indexFile.writeAsString(jsonEncode(list));
    } catch (_) {}
  }

  /// Checks if a track is completely downloaded and verified on disk.
  /// Strictly checks non-temp files. A .tmp file is never considered downloaded.
  bool isDownloaded(String trackId) {
    final task = _tasks[trackId];
    if (task != null && task.status == DownloadStatus.completed) {
      if (task.filePath != null && File(task.filePath!).existsSync()) {
        return true;
      }
    }
    if (downloadsDir != null && downloadsDir!.existsSync()) {
      for (final ext in ['opus', 'm4a', 'flac', 'mp3']) {
        final f = File(p.join(downloadsDir!.path, '$trackId.$ext'));
        if (f.existsSync() && f.lengthSync() > 0) return true;
      }
    }
    return false;
  }

  String? getDownloadedPath(String trackId) {
    final task = _tasks[trackId];
    if (task != null && task.status == DownloadStatus.completed && task.filePath != null) {
      if (File(task.filePath!).existsSync()) return task.filePath;
    }
    if (downloadsDir != null && downloadsDir!.existsSync()) {
      for (final ext in ['opus', 'm4a', 'flac', 'mp3']) {
        final f = File(p.join(downloadsDir!.path, '$trackId.$ext'));
        if (f.existsSync() && f.lengthSync() > 0) return f.path;
      }
    }
    return null;
  }

  bool areAllTracksDownloaded(List<Track> tracks) {
    if (tracks.isEmpty) return false;
    return tracks.every((t) => isDownloaded(t.id));
  }

  void download(Track track) => queueDownload(track);

  void queueDownload(Track track) {
    if (isDownloaded(track.id)) return;

    final existing = _tasks[track.id];
    if (existing != null &&
        (existing.status == DownloadStatus.queued ||
            existing.status == DownloadStatus.downloading)) {
      return;
    }

    final task = DownloadTask(
      track: track,
      status: DownloadStatus.queued,
    );
    _tasks[track.id] = task;
    if (!_downloadQueue.contains(track.id)) {
      _downloadQueue.add(track.id);
    }
    _saveTaskToDatabase(task);
    notifyListeners();

    _processQueue();
  }

  void queueAlbum(Album album, List<Track> tracks) {
    for (int i = 0; i < tracks.length; i++) {
      final t = tracks[i];
      final withNumber = t.trackNumber != null ? t : t.copyWith(trackNumber: i + 1);
      queueDownload(withNumber);
    }
  }

  void queuePlaylist(Playlist playlist, List<Track> tracks) {
    for (int i = 0; i < tracks.length; i++) {
      final t = tracks[i];
      final withNumber = t.trackNumber != null ? t : t.copyWith(trackNumber: i + 1);
      queueDownload(withNumber);
    }
  }

  void retry(String trackId) {
    final task = _tasks[trackId];
    if (task != null && task.status == DownloadStatus.failed) {
      task.status = DownloadStatus.queued;
      task.error = null;
      task.progress = 0.0;
      task.bytesDownloaded = 0;
      task.retryCount = 0;
      if (!_downloadQueue.contains(trackId)) {
        _downloadQueue.add(trackId);
      }
      _saveTaskToDatabase(task);
      notifyListeners();
      _processQueue();
    }
  }

  void pause(String trackId) {
    final task = _tasks[trackId];
    if (task == null) return;

    if (task.status == DownloadStatus.downloading) {
      task.status = DownloadStatus.paused;
      task.speedBytesPerSecond = 0;
      _activeDownloadsCount = (_activeDownloadsCount - 1).clamp(0, maxConcurrentDownloads);
      _database?.updateDownloadStatus(trackId, 'paused');
      _cancelNotification(trackId);
      notifyListeners();
      _processQueue();
    } else if (task.status == DownloadStatus.queued) {
      task.status = DownloadStatus.paused;
      _downloadQueue.remove(trackId);
      _database?.updateDownloadStatus(trackId, 'paused');
      _cancelNotification(trackId);
      notifyListeners();
    }
  }

  void resume(String trackId) {
    final task = _tasks[trackId];
    if (task != null && task.status == DownloadStatus.paused) {
      task.status = DownloadStatus.queued;
      task.error = null;
      task.retryCount = 0;
      if (!_downloadQueue.contains(trackId)) {
        _downloadQueue.add(trackId);
      }
      _database?.updateDownloadStatus(trackId, 'queued');
      notifyListeners();
      _processQueue();
    }
  }

  Future<void> cancel(String trackId) async {
    final task = _tasks[trackId];
    if (task != null) {
      _cancelNotification(trackId);
      task.status = DownloadStatus.cancelled;
      task.speedBytesPerSecond = 0;
      _downloadQueue.remove(trackId);
      if (downloadsDir != null) {
        final tmpFile = File(p.join(downloadsDir!.path, '$trackId.tmp'));
        if (await tmpFile.exists()) await tmpFile.delete();
      }
      if (task.filePath != null) {
        final f = File(task.filePath!);
        if (await f.exists()) await f.delete();
        final metaFile = File(p.setExtension(task.filePath!, '.meta.json'));
        if (await metaFile.exists()) await metaFile.delete();
        final tagFile = File(p.setExtension(task.filePath!, '.tags'));
        if (await tagFile.exists()) await tagFile.delete();
      }
      _tasks.remove(trackId);
      await _database?.deleteDownloadRecord(trackId);
      notifyListeners();
    }
  }

  Future<void> deleteDownload(String trackId) async {
    final task = _tasks[trackId];
    final path = task?.filePath ?? getDownloadedPath(trackId);
    if (path != null) {
      final f = File(path);
      if (await f.exists()) await f.delete();
      final metaFile = File(p.setExtension(path, '.meta.json'));
      if (await metaFile.exists()) await metaFile.delete();
      final tagFile = File(p.setExtension(path, '.tags'));
      if (await tagFile.exists()) await tagFile.delete();
    }
    if (downloadsDir != null) {
      final tmp = File(p.join(downloadsDir!.path, '$trackId.tmp'));
      if (await tmp.exists()) await tmp.delete();
    }
    _tasks.remove(trackId);
    await _database?.deleteDownloadRecord(trackId);
    await _persistIndex();
    notifyListeners();
  }

  Future<void> resumeAllWaiting() async {
    if (AppSettings().downloadWifiOnly && !await isWifiAvailable()) {
      return;
    }
    bool added = false;
    for (final task in _tasks.values) {
      if (task.status == DownloadStatus.paused) {
        task.status = DownloadStatus.queued;
        task.error = null;
        task.retryCount = 0;
        if (!_downloadQueue.contains(task.id)) {
          _downloadQueue.add(task.id);
        }
        _database?.updateDownloadStatus(task.id, 'queued');
        added = true;
      }
    }
    if (added) {
      notifyListeners();
      _processQueue();
    }
  }

  void onLifecycleResumed() {
    resumeAllWaiting();
  }

  /// Pauses all active downloads when the app is closing.
  Future<void> pauseAllForAppClose() async {
    _downloadQueue.clear();
    for (final task in _tasks.values) {
      if (task.status == DownloadStatus.downloading || task.status == DownloadStatus.queued) {
        task.status = DownloadStatus.paused;
        task.speedBytesPerSecond = 0;
        task.error = "Paused (app closed)";
      }
    }
    if (_database != null && !_database!.isClosed) {
      await _database?.pauseActiveDownloads();
    }
    notifyListeners();
  }

  Future<void> _processQueue() async {
    if (AppSettings().downloadWifiOnly) {
      final hasWifi = await isWifiAvailable();
      if (!hasWifi) {
        String? firstTitle;
        for (final id in List<String>.from(_downloadQueue)) {
          final t = _tasks[id];
          if (t != null && t.status == DownloadStatus.queued) {
            firstTitle ??= t.track.title;
            t.status = DownloadStatus.paused;
            t.error = "Paused: Waiting for Wi-Fi connection (Wi-Fi only enabled)";
            _database?.updateDownloadStatus(t.id, 'paused', error: t.error);
          }
        }
        if (firstTitle != null) {
          inAppDownloadEvent.value =
              'Paused "$firstTitle": Wi-Fi Only is enabled (disable in Settings to download on mobile data).';
        }
        notifyListeners();
        return;
      }
    }

    _spawnWorkers();
  }

  void _spawnWorkers() {
    while (_activeDownloadsCount < maxConcurrentDownloads && _downloadQueue.isNotEmpty) {
      final trackId = _downloadQueue.removeAt(0);
      final task = _tasks[trackId];
      if (task == null || task.status != DownloadStatus.queued) {
        continue;
      }

      _activeDownloadsCount++;
      task.status = DownloadStatus.downloading;
      task.error = null;
      _database?.updateDownloadStatus(task.id, 'downloading');
      notifyListeners();

      _runWorker(task);
    }
  }

  Future<void> _runWorker(DownloadTask task) async {
    try {
      if (task.status == DownloadStatus.paused || task.status == DownloadStatus.cancelled) {
        return;
      }
      _notifyProgress(task, 0);
      await _executeDownload(task);
      if (task.status == DownloadStatus.paused || task.status == DownloadStatus.cancelled) {
        _cancelNotification(task.id);
        return;
      }
      task.status = DownloadStatus.completed;
      task.progress = 1.0;
      task.speedBytesPerSecond = 0;
      task.error = null;
      await _saveTaskToDatabase(task);
      await _persistIndex();
      _notifyCompleted(task);
      if (task.filePath != null) {
        _scanMediaFile(task.filePath!);
      }
    } catch (e) {
      if (task.status != DownloadStatus.paused && task.status != DownloadStatus.cancelled) {
        if (task.retryCount < 3) {
          task.retryCount++;
          final backoffSec = 1 << task.retryCount;
          task.error = "Connection dropped. Retrying in ${backoffSec}s (attempt ${task.retryCount}/3)...";
          task.status = DownloadStatus.queued;
          task.speedBytesPerSecond = 0;
          _database?.updateDownloadStatus(task.id, 'queued', error: task.error);
          notifyListeners();
          Future.delayed(Duration(seconds: backoffSec), () {
            if (task.status == DownloadStatus.queued && !_downloadQueue.contains(task.id)) {
              _downloadQueue.insert(0, task.id);
              _processQueue();
            }
          });
        } else {
          task.status = DownloadStatus.failed;
          task.speedBytesPerSecond = 0;
          task.error = e.toString();
          _database?.updateDownloadStatus(task.id, 'failed', error: task.error);
          _cancelNotification(task.id);
          inAppDownloadEvent.value = 'Download failed for "${task.track.title}": ${task.error}';
        }
      }
    } finally {
      _activeDownloadsCount = (_activeDownloadsCount - 1).clamp(0, maxConcurrentDownloads);
      notifyListeners();
      if (task.status != DownloadStatus.paused && task.status != DownloadStatus.cancelled) {
        _processQueue();
      }
    }
  }

  int? _parseContentRangeTotal(String? header) {
    if (header == null) return null;
    final slashIdx = header.lastIndexOf('/');
    if (slashIdx != -1) {
      final str = header.substring(slashIdx + 1).trim();
      return int.tryParse(str);
    }
    return null;
  }

  Future<void> _executeDownload(DownloadTask task) async {
    if (downloadsDir == null ||
        (!Platform.environment.containsKey('FLUTTER_TEST') && !await _isDirectoryWritable(downloadsDir!))) {
      downloadsDir = await resolveDownloadsDirectory();
    }
    final targetDir = downloadsDir ?? Directory.systemTemp;
    if (!await targetDir.exists()) {
      await targetDir.create(recursive: true);
    }

    // In mock mode / synthetic test fallback where repository is not configured
    if (repository == null) {
      if (!Platform.environment.containsKey('FLUTTER_TEST')) {
        throw StateError('Music provider is not initialized yet. Please try downloading again.');
      }
      final tempFile = File(p.join(targetDir.path, '${task.id}.tmp'));
      final targetFile = File(p.join(targetDir.path, '${task.id}.opus'));
      final sink = tempFile.openWrite();
      const total = 1024 * 1024 * 2; // 2 MB synthetic track
      task.totalBytes = total;

      for (int i = 0; i < 4; i++) {
        if (task.status == DownloadStatus.paused || task.status == DownloadStatus.cancelled) {
          await sink.close();
          return;
        }
        sink.add(List.filled(total ~/ 4, 0));
        task.bytesDownloaded += total ~/ 4;
        task.progress = (task.bytesDownloaded / total).clamp(0.0, 1.0);
        notifyListeners();
        await Future.delayed(const Duration(milliseconds: 10));
      }
      await sink.close();

      try {
        await AudioTagEmbedder.embedTags(
          audioFile: tempFile,
          track: task.track,
          client: _httpClient,
        );
      } catch (e) {
        debugPrint("DownloadManager: Note on embedding tags: $e");
      }

      if (await targetFile.exists()) await targetFile.delete();
      await tempFile.rename(targetFile.path);
      task.filePath = targetFile.path;
      task.bytesDownloaded = total;
      task.progress = 1.0;
      task.speedBytesPerSecond = 0;
      return;
    }

    // Live stream resolution
    AudioStreamSource stream = await repository!.resolveStream(
      task.track,
      AppSettings().downloadQuality,
    );

    final ext = stream.codec.toLowerCase().contains('opus')
        ? 'opus'
        : (stream.isLossless ? 'flac' : 'm4a');
    final tempFile = File(p.join(targetDir.path, '${task.id}.tmp'));
    final targetFile = _resolveUniqueSongFile(targetDir, task.track, ext);

    int existingBytes = 0;
    if (await tempFile.exists()) {
      existingBytes = await tempFile.length();
    }

    final userAgent = Platform.isAndroid
        ? 'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/134.0.0.0 Mobile Safari/537.36'
        : 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/134.0.0.0 Safari/537.36';
    final client = _httpClient ?? http.Client();

    var uri = Uri.parse(stream.url);
    var request = http.Request('GET', uri);
    request.headers['User-Agent'] = userAgent;
    if (existingBytes > 0) {
      request.headers['Range'] = 'bytes=$existingBytes-';
    }

    http.StreamedResponse response = await client.send(request).timeout(const Duration(seconds: 25));

    // Auto re-resolve expired stream URLs (HTTP 403/410) or recover from 416 Range Not Satisfiable
    if (response.statusCode == 403 || response.statusCode == 410 || response.statusCode == 416) {
      await response.stream.drain<void>().catchError((_) {});
      if (response.statusCode == 416 && await tempFile.exists()) {
        await tempFile.delete();
        existingBytes = 0;
      }
      debugPrint("DownloadManager: Stream response (${response.statusCode}), re-resolving for ${task.id}...");
      stream = await repository!.resolveStream(task.track, AppSettings().downloadQuality);
      uri = Uri.parse(stream.url);
      request = http.Request('GET', uri);
      request.headers['User-Agent'] = userAgent;
      if (existingBytes > 0) {
        request.headers['Range'] = 'bytes=$existingBytes-';
      }
      response = await client.send(request).timeout(const Duration(seconds: 25));
    }

    if (response.statusCode != 200 && response.statusCode != 206) {
      throw Exception('HTTP error ${response.statusCode} while downloading stream');
    }

    FileMode openMode = FileMode.write;
    if (response.statusCode == 206) {
      openMode = FileMode.append;
      task.bytesDownloaded = existingBytes;
      final parsedTotal = _parseContentRangeTotal(response.headers['content-range']);
      task.totalBytes = parsedTotal ?? (existingBytes + (response.contentLength ?? 0));
    } else {
      openMode = FileMode.write;
      task.bytesDownloaded = 0;
      task.totalBytes = response.contentLength ?? 0;
    }

    final sink = tempFile.openWrite(mode: openMode);
    final stopwatch = Stopwatch()..start();
    int bytesSinceLastTick = 0;
    int lastTickMs = 0;

    try {
      await for (final chunk in response.stream) {
        if (task.status == DownloadStatus.paused || task.status == DownloadStatus.cancelled) {
          await sink.flush();
          await sink.close();
          task.speedBytesPerSecond = 0;
          return;
        }

        sink.add(chunk);
        task.bytesDownloaded += chunk.length;
        bytesSinceLastTick += chunk.length;

        final elapsedMs = stopwatch.elapsedMilliseconds;
        if (elapsedMs - lastTickMs >= 400) {
          final deltaSec = (elapsedMs - lastTickMs) / 1000.0;
          if (deltaSec > 0) {
            task.speedBytesPerSecond = (bytesSinceLastTick / deltaSec).round();
          }
          bytesSinceLastTick = 0;
          lastTickMs = elapsedMs;

          if (task.totalBytes > 0) {
            task.progress = (task.bytesDownloaded / task.totalBytes).clamp(0.0, 1.0);
          }
          _database?.updateDownloadProgress(
            task.id,
            progress: task.progress,
            bytesDownloaded: task.bytesDownloaded,
            totalBytes: task.totalBytes,
          );
          _notifyProgress(task, (task.progress * 100).round());
          notifyListeners();
        }
      }

      await sink.flush();
      await sink.close();
    } catch (e) {
      await sink.flush();
      await sink.close();
      task.speedBytesPerSecond = 0;
      rethrow;
    }

    // Verify written file size
    final actualBytes = await tempFile.length();
    if (actualBytes == 0) {
      throw Exception("Downloaded file is empty (0 bytes)");
    }
    if (task.totalBytes > 0 && actualBytes < task.totalBytes) {
      throw Exception("Incomplete download: received $actualBytes of ${task.totalBytes} bytes");
    }

    // Embed rich ID3/metadata tags and cover art
    try {
      await AudioTagEmbedder.embedTags(
        audioFile: tempFile,
        track: task.track,
        client: _httpClient,
      );
    } catch (e) {
      debugPrint("DownloadManager: Note on embedding tags: $e");
    }

    // Atomic rename: .tmp -> final audio file
    if (await targetFile.exists()) {
      await targetFile.delete();
    }
    await tempFile.rename(targetFile.path);

    task.filePath = targetFile.path;
    task.bytesDownloaded = actualBytes;
    task.totalBytes = actualBytes;
    task.progress = 1.0;
    task.speedBytesPerSecond = 0;
  }

  Future<int> getStorageUsageBytes() async {
    if (downloadsDir == null) return 0;
    int total = 0;
    try {
      if (await downloadsDir!.exists()) {
        await for (final entity in downloadsDir!.list(recursive: false)) {
          if (entity is File) {
            total += await entity.length();
          }
        }
      }
    } catch (_) {}
    return total;
  }

  Future<String> getStorageUsageFormatted() async {
    final bytes = await getStorageUsageBytes();
    final mb = bytes / (1024 * 1024);
    if (mb > 1024) {
      return '${(mb / 1024).toStringAsFixed(2)} GB';
    }
    return '${mb.toStringAsFixed(1)} MB';
  }

  Future<void> syncSmartDownloads(List<Track> likedTracks) async {
    if (!AppSettings().smartDownloadsLikedSongs) return;
    for (final t in likedTracks) {
      if (!isDownloaded(t.id)) {
        queueDownload(t);
      }
    }
  }

  @visibleForTesting
  void resetForTesting() {
    _tasks.clear();
    _downloadQueue.clear();
    _activeDownloadsCount = 0;
    repository = null;
    _httpClient = null;
    _database = null;
    downloadsDir = null;
    _isInitialized = false;
    _dbTasksLoaded = false;
  }

  @override
  void dispose() {
    _httpClient?.close();
    super.dispose();
  }
}
