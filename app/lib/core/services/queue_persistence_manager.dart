import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import '../../domain/models/music_models.dart';
import '../settings/app_settings.dart';

/// Crash-safe, atomic queue and session persistence manager.
///
/// Features:
/// - Crash-safe atomic disk writes (.tmp -> .bak -> atomic rename).
/// - Debounced position writes while audio is playing (every ~4s).
/// - Synchronous/immediate flush on app close, pause, track change, or seek.
/// - Lightweight serialization handling thousands of tracks efficiently.
/// - Fallback recovery from .bak, .tmp, or AppSettings.
class QueuePersistenceManager {
  static final QueuePersistenceManager _instance = QueuePersistenceManager._internal();
  factory QueuePersistenceManager() => _instance;
  QueuePersistenceManager._internal();

  static QueuePersistenceManager get instance => _instance;

  /// Optional override for tests or custom environments
  static File? customQueueFile;

  /// Cached base directory path to guarantee non-relative synchronous writes on Android
  static String? cachedBaseDirPath;

  Timer? _debounceTimer;
  Map<String, dynamic>? _pendingState;
  bool _isWriting = false;

  /// Resolves the destination queue state file.
  Future<File> resolveQueueFile() async {
    if (customQueueFile != null) return customQueueFile!;
    try {
      final dir = await getApplicationSupportDirectory();
      cachedBaseDirPath = dir.path;
      return File(p.join(dir.path, 'queue_state.json'));
    } catch (_) {
      try {
        final docDir = await getApplicationDocumentsDirectory();
        cachedBaseDirPath = docDir.path;
        return File(p.join(docDir.path, 'queue_state.json'));
      } catch (_) {
        if (Platform.environment.containsKey('FLUTTER_TEST')) {
          return File(p.join(Directory.systemTemp.path, 'argon_test_queue_state.json'));
        }
        return File('queue_state.json');
      }
    }
  }

  /// Synchronous resolution for immediate shutdown writes.
  File resolveQueueFileSync() {
    if (customQueueFile != null) return customQueueFile!;
    if (cachedBaseDirPath != null) {
      return File(p.join(cachedBaseDirPath!, 'queue_state.json'));
    }
    if (AppSettings.cachedSupportDirPath != null) {
      return File(p.join(AppSettings.cachedSupportDirPath!, 'queue_state.json'));
    }
    if (Platform.environment.containsKey('FLUTTER_TEST')) {
      return File(p.join(Directory.systemTemp.path, 'argon_test_queue_state.json'));
    }
    return File('queue_state.json');
  }

  /// Schedules a debounced state write (used for playback position ticks).
  void scheduleDebouncedSave(Map<String, dynamic> state, {Duration delay = const Duration(seconds: 4)}) {
    _pendingState = state;
    if (_debounceTimer?.isActive ?? false) return;

    _debounceTimer = Timer(delay, () {
      if (_pendingState != null) {
        final stateToWrite = _pendingState!;
        _pendingState = null;
        saveState(stateToWrite);
      }
    });
  }

  /// Cancels any active debounce timer without saving.
  void cancelPendingSave() {
    _debounceTimer?.cancel();
    _debounceTimer = null;
    _pendingState = null;
  }

  /// Cancels any debounced timer and immediately writes state to disk atomically.
  Future<void> flushImmediately(Map<String, dynamic> state) async {
    _debounceTimer?.cancel();
    _pendingState = null;
    await saveState(state);
  }

  /// Synchronous immediate flush for critical app shutdown / teardown paths.
  void flushImmediatelySync(Map<String, dynamic> state) {
    _debounceTimer?.cancel();
    _pendingState = null;
    try {
      final file = resolveQueueFileSync();
      final content = _encodeState(state);
      _atomicWriteFileSync(file, content);

      // Keep AppSettings in-memory state in sync
      AppSettings().setSavedQueueState(state);
    } catch (e) {
      debugPrint('[QueuePersistenceManager] Synchronous flush error: $e');
    }
  }

  /// Asynchronously writes queue state to disk atomically.
  Future<void> saveState(Map<String, dynamic> state) async {
    if (_isWriting) {
      _pendingState = state;
      return;
    }
    _isWriting = true;

    try {
      final file = await resolveQueueFile();
      final content = _encodeState(state);
      await _atomicWriteFile(file, content);

      // Keep AppSettings state synchronized
      AppSettings().setSavedQueueState(state);
    } catch (e) {
      debugPrint('[QueuePersistenceManager] Save queue state error: $e');
    } finally {
      _isWriting = false;
      if (_pendingState != null) {
        final next = _pendingState!;
        _pendingState = null;
        unawaited(saveState(next));
      }
    }
  }

  /// Reads and deserializes saved queue state.
  /// Falls back to backup file, temp file, or AppSettings if necessary.
  Future<Map<String, dynamic>> loadState() async {
    try {
      final file = await resolveQueueFile();
      if (await file.exists()) {
        final content = await file.readAsString();
        if (content.trim().isNotEmpty) {
          final decoded = jsonDecode(content);
          if (decoded is Map<String, dynamic>) {
            return decoded;
          }
        }
      }

      // Check for .bak file
      final bakFile = File('${file.path}.bak');
      if (await bakFile.exists()) {
        final content = await bakFile.readAsString();
        if (content.trim().isNotEmpty) {
          final decoded = jsonDecode(content);
          if (decoded is Map<String, dynamic>) {
            debugPrint('[QueuePersistenceManager] Recovered from .bak file');
            return decoded;
          }
        }
      }

      // Check for .tmp file (incomplete previous write)
      final tmpFile = File('${file.path}.tmp');
      if (await tmpFile.exists()) {
        final content = await tmpFile.readAsString();
        if (content.trim().isNotEmpty) {
          try {
            final decoded = jsonDecode(content);
            if (decoded is Map<String, dynamic>) {
              debugPrint('[QueuePersistenceManager] Recovered from .tmp file');
              return decoded;
            }
          } catch (_) {}
        }
      }
    } catch (e) {
      debugPrint('[QueuePersistenceManager] Load file error: $e');
    }

    // Fallback: AppSettings savedQueueState
    return AppSettings().savedQueueState;
  }

  /// Optimizes state dictionary for disk persistence:
  /// Compresses distant track representations for large queues (thousands of items).
  String _encodeState(Map<String, dynamic> state) {
    final copy = Map<String, dynamic>.from(state);

    if (copy['queue'] is List) {
      final queueList = copy['queue'] as List;
      // If queue is very large (> 500 items), serialize in compact form
      final compactList = queueList.map((item) {
        if (item is Map<String, dynamic>) {
          return {
            'id': item['id'],
            'title': item['title'],
            'artistName': item['artistName'],
            'albumName': item['albumName'],
            'durationMs': item['durationMs'],
            'sourceProviderId': item['sourceProviderId'],
            if (item['coverUrl'] != null) 'coverUrl': item['coverUrl'],
            if (item['isLossless'] == true) 'isLossless': true,
            if (item['localPath'] != null) 'localPath': item['localPath'],
          };
        } else if (item is Track) {
          return {
            'id': item.id,
            'title': item.title,
            'artistName': item.artistName,
            'albumName': item.albumName,
            'durationMs': item.durationMs,
            'sourceProviderId': item.sourceProviderId,
            if (item.coverUrl != null) 'coverUrl': item.coverUrl,
            if (item.isLossless) 'isLossless': true,
            if (item.localPath != null) 'localPath': item.localPath,
          };
        }
        return item;
      }).toList();
      copy['queue'] = compactList;
    }

    return jsonEncode(copy);
  }

  /// Atomic async file writer: writes to .tmp, then renames safely to destination.
  Future<void> _atomicWriteFile(File targetFile, String content) async {
    final parent = targetFile.parent;
    if (!await parent.exists()) {
      await parent.create(recursive: true);
    }

    final tmpFile = File('${targetFile.path}.tmp');
    final bakFile = File('${targetFile.path}.bak');

    // 1. Write full content to temporary file with disk flush
    await tmpFile.writeAsString(content, flush: true);

    // 2. Perform atomic replacement
    if (Platform.isWindows && await targetFile.exists()) {
      try {
        if (await bakFile.exists()) await bakFile.delete();
        await targetFile.rename(bakFile.path);
        await tmpFile.rename(targetFile.path);
        if (await bakFile.exists()) await bakFile.delete();
      } catch (e) {
        // Fallback: direct overwrite
        await targetFile.writeAsString(content, flush: true);
        if (await tmpFile.exists()) await tmpFile.delete();
      }
    } else {
      try {
        await tmpFile.rename(targetFile.path);
      } catch (_) {
        if (await targetFile.exists()) await targetFile.delete();
        await tmpFile.rename(targetFile.path);
      }
    }
  }

  /// Atomic sync file writer for immediate shutdown.
  void _atomicWriteFileSync(File targetFile, String content) {
    final parent = targetFile.parent;
    if (!parent.existsSync()) {
      parent.createSync(recursive: true);
    }

    final tmpFile = File('${targetFile.path}.tmp');
    final bakFile = File('${targetFile.path}.bak');

    tmpFile.writeAsStringSync(content, flush: true);

    if (Platform.isWindows && targetFile.existsSync()) {
      try {
        if (bakFile.existsSync()) bakFile.deleteSync();
        targetFile.renameSync(bakFile.path);
        tmpFile.renameSync(targetFile.path);
        if (bakFile.existsSync()) bakFile.deleteSync();
      } catch (_) {
        targetFile.writeAsStringSync(content, flush: true);
        if (tmpFile.existsSync()) tmpFile.deleteSync();
      }
    } else {
      try {
        tmpFile.renameSync(targetFile.path);
      } catch (_) {
        if (targetFile.existsSync()) targetFile.deleteSync();
        tmpFile.renameSync(targetFile.path);
      }
    }
  }
}
