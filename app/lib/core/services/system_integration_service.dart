import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import '../settings/app_settings.dart';

/// Unified platform integration bridge for:
/// - Runtime permissions (Storage / Media Audio, Notifications, Microphone)
/// - Randomized fun notifications (2–12 hours)
/// - Android Auto / Bluetooth Car Stereo driving detection
/// - Native microphone PCM capture for HumSearch
/// - Native Android Share Sheet (images / audio / QR)
class SystemIntegrationService {
  static final SystemIntegrationService instance = SystemIntegrationService._internal();
  SystemIntegrationService._internal();

  static const MethodChannel _channel = MethodChannel('com.argonmusic.player/system');

  Timer? _desktopFunTimer;

  static const List<String> funMessages = [
    'Your vibe is calling. Open ArgonMusic.',
    'Still listening to silence?',
    'Ready for your next lossless session?',
    'A Forgotten Gem in your library misses you.',
    'Spin a quick round of Guess The Track.',
    'Midnight groove ready in ArgonMusic.',
  ];

  Future<Map<String, bool>> checkPermissions() async {
    if (kIsWeb || (!Platform.isAndroid && !Platform.isWindows)) {
      return const {'notifications': true, 'storage': true, 'mic': true};
    }
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>('checkPermissions');
      return {
        'notifications': raw?['notifications'] == true,
        'storage': raw?['storage'] == true,
        'mic': raw?['mic'] == true,
      };
    } catch (_) {
      return const {'notifications': false, 'storage': false, 'mic': false};
    }
  }

  Future<Map<String, bool>> requestPermissions({bool includeMic = false}) async {
    if (kIsWeb || (!Platform.isAndroid && !Platform.isWindows)) {
      return const {'notifications': true, 'storage': true, 'mic': true};
    }
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>('requestPermissions', {
        'includeMic': includeMic,
      });
      return {
        'notifications': raw?['notifications'] == true,
        'storage': raw?['storage'] == true,
        'mic': raw?['mic'] == true,
      };
    } catch (_) {
      return const {'notifications': false, 'storage': false, 'mic': false};
    }
  }

  /// Syncs randomized 2-to-12-hour fun notifications on Android via AlarmManager
  /// or lightweight in-session random timer on Windows desktop (no daemon after exit).
  Future<void> syncFunNotificationsSchedule({void Function(String message)? onDesktopNotify}) async {
    if (Platform.environment.containsKey('FLUTTER_TEST')) return;
    final enabled = AppSettings().funNotificationsEnabled;
    if (Platform.isAndroid) {
      try {
        await _channel.invokeMethod('scheduleFunNotifications', {'enabled': enabled});
      } catch (_) {}
      return;
    }

    _desktopFunTimer?.cancel();
    if (!enabled || onDesktopNotify == null) return;
    final rng = math.Random();
    const hours = [2, 3, 4, 6, 8, 10, 12];
    final nextDelay = Duration(hours: hours[rng.nextInt(hours.length)]);
    _desktopFunTimer = Timer(nextDelay, () {
      final msg = funMessages[rng.nextInt(funMessages.length)];
      onDesktopNotify(msg);
      syncFunNotificationsSchedule(onDesktopNotify: onDesktopNotify);
    });
  }

  Future<void> triggerFunNotificationNow() async {
    if (Platform.isAndroid) {
      try {
        await _channel.invokeMethod('triggerFunNotificationNow');
      } catch (_) {}
    }
  }

  Future<Map<String, dynamic>> detectDrivingMode() async {
    if (kIsWeb || !Platform.isAndroid) {
      return const {'isDriving': false, 'isCarUi': false, 'deviceName': ''};
    }
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>('detectDrivingMode');
      return raw ?? const {'isDriving': false, 'isCarUi': false, 'deviceName': ''};
    } catch (_) {
      return const {'isDriving': false, 'isCarUi': false, 'deviceName': ''};
    }
  }

  Future<List<int>> captureHumPcm({int durationMs = 5500}) async {
    if (kIsWeb || (!Platform.isAndroid && !Platform.isWindows)) {
      return const [];
    }
    final res = await _channel.invokeListMethod<int>('startHumCapture', {
      'durationMs': durationMs,
    });
    return res ?? const [];
  }

  Future<void> stopHumCapture() async {
    if (Platform.isAndroid || Platform.isWindows) {
      try {
        await _channel.invokeMethod('stopHumCapture');
      } catch (_) {}
    }
  }

  /// Opens native Android SAF ACTION_OPEN_DOCUMENT_TREE so the user can grant
  /// persistent folder access on Android 11-15+ and returns `{path, treeUri}`.
  Future<Map<String, String>?> pickAndPersistLocalFolder() async {
    if (kIsWeb || !Platform.isAndroid) return null;
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>('pickAndPersistLocalFolder');
      if (raw == null) return null;
      final path = raw['path']?.toString().trim() ?? '';
      final treeUri = raw['treeUri']?.toString().trim() ?? '';
      if (path.isEmpty) return null;
      return {'path': path, 'treeUri': treeUri};
    } catch (_) {
      return null;
    }
  }

  /// Returns all persisted Android SAF folder grants as `displayPath -> treeUri`.
  Future<Map<String, String>> getPersistedSafFolders() async {
    if (kIsWeb || !Platform.isAndroid) return const {};
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>('getPersistedSafFolders');
      if (raw == null) return const {};
      return raw.map((k, v) => MapEntry(k, v?.toString() ?? ''));
    } catch (_) {
      return const {};
    }
  }

  Future<void> removePersistedSafFolder(String path) async {
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      await _channel.invokeMethod('removePersistedSafFolder', {'path': path});
    } catch (_) {}
  }

  Future<List<Map<String, dynamic>>> scanSafAudioFolders(List<String> folders) async {
    if (kIsWeb || !Platform.isAndroid) return const [];
    try {
      final raw = await _channel.invokeListMethod<dynamic>('scanSafAudioFolders', {
        'folders': folders,
      });
      if (raw == null) return const [];
      return raw.whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList();
    } catch (_) {
      return const [];
    }
  }

  Future<String?> resolveSafAudioUri(String docUri, {required String fileName}) async {
    if (kIsWeb || !Platform.isAndroid || docUri.trim().isEmpty) return null;
    try {
      final res = await _channel.invokeMethod<String>('resolveSafAudioUri', {
        'docUri': docUri,
        'fileName': fileName,
      });
      return res;
    } catch (_) {
      return null;
    }
  }

  /// Saves a PNG image cleanly to the user's Gallery (`Pictures/ArgonMusic`) on Android
  /// via scoped-storage MediaStore, or `Pictures/ArgonMusic` / `Downloads/ArgonMusic` on desktop.
  Future<({bool ok, String? displayPath, String? error})> saveImageToGallery({
    required Uint8List pngBytes,
    required String fileName,
  }) async {
    final safeName = fileName.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
    final finalName = safeName.toLowerCase().endsWith('.png') ? safeName : '$safeName.png';

    if (!kIsWeb && Platform.isAndroid) {
      try {
        final res = await _channel.invokeMethod<dynamic>('saveImageToGallery', {
          'bytes': pngBytes,
          'fileName': finalName,
        });
        if (res is Map) {
          return (
            ok: res['ok'] == true,
            displayPath: res['displayPath']?.toString(),
            error: res['error']?.toString(),
          );
        }
      } catch (e) {
        return (ok: false, displayPath: null, error: e.toString());
      }
    }

    try {
      Directory? targetDir;
      if (!kIsWeb && Platform.isWindows) {
        final userProfile = Platform.environment['USERPROFILE'];
        if (userProfile != null && userProfile.isNotEmpty) {
          final pics = Directory(p.join(userProfile, 'Pictures', 'ArgonMusic'));
          try {
            if (!pics.existsSync()) pics.createSync(recursive: true);
            targetDir = pics;
          } catch (_) {}
        }
      }
      if (targetDir == null) {
        try {
          final dl = await getDownloadsDirectory();
          if (dl != null) {
            final sub = Directory(p.join(dl.path, 'ArgonMusic'));
            if (!sub.existsSync()) sub.createSync(recursive: true);
            targetDir = sub;
          }
        } catch (_) {}
      }
      if (targetDir == null) {
        final docs = await getApplicationDocumentsDirectory();
        final sub = Directory(p.join(docs.path, 'ArgonMusic_Cards'));
        if (!sub.existsSync()) sub.createSync(recursive: true);
        targetDir = sub;
      }
      final file = File(p.join(targetDir.path, finalName));
      await file.writeAsBytes(pngBytes, flush: true);
      return (ok: true, displayPath: file.path, error: null);
    } catch (e) {
      return (ok: false, displayPath: null, error: e.toString());
    }
  }

  Future<bool> shareFile({
    required String filePath,
    String mimeType = 'image/png',
    String text = '',
  }) async {
    if (Platform.isAndroid) {
      try {
        final ok = await _channel.invokeMethod<bool>('shareFile', {
          'path': filePath,
          'mimeType': mimeType,
          'text': text,
        });
        return ok ?? false;
      } catch (_) {
        return false;
      }
    }
    return false;
  }

  Future<bool> shareToWhatsApp({
    required String filePath,
    String mimeType = 'image/png',
    String text = '',
  }) async {
    if (!Platform.isAndroid) return false;
    try {
      final ok = await _channel.invokeMethod<bool>('shareToApp', {
        'path': filePath,
        'mimeType': mimeType,
        'text': text,
        'targetPackage': 'com.whatsapp',
      });
      return ok ?? false;
    } catch (_) {
      return shareFile(filePath: filePath, mimeType: mimeType, text: text);
    }
  }

  Future<bool> shareToInstagram({
    required String filePath,
    String mimeType = 'image/png',
    String text = '',
  }) async {
    if (!Platform.isAndroid) return false;
    try {
      final ok = await _channel.invokeMethod<bool>('shareToApp', {
        'path': filePath,
        'mimeType': mimeType,
        'text': text,
        'targetPackage': 'com.instagram.android',
      });
      return ok ?? false;
    } catch (_) {
      return shareFile(filePath: filePath, mimeType: mimeType, text: text);
    }
  }

  Future<bool> shareToInstagramStory({
    required String filePath,
    String mimeType = 'image/png',
    String contentUrl = '',
    String bgTopHex = '#0A0A12',
    String bgBottomHex = '#07070B',
  }) async {
    if (!Platform.isAndroid) return false;
    try {
      final ok = await _channel.invokeMethod<bool>('shareToInstagramStory', {
        'path': filePath,
        'mimeType': mimeType,
        'contentUrl': contentUrl,
        'bgTop': bgTopHex,
        'bgBottom': bgBottomHex,
      });
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<({bool ok, String? error})> extractStoryAudioClip({
    required String input,
    required String outWavPath,
    int startMs = 0,
    int durationMs = 15000,
  }) async {
    if (!Platform.isAndroid) {
      return (ok: false, error: 'Android-only native audio extractor');
    }
    try {
      final res = await _channel.invokeMethod<dynamic>('extractStoryAudioClip', {
        'input': input,
        'outWavPath': outWavPath,
        'startMs': startMs,
        'durationMs': durationMs,
      });
      if (res is Map) {
        return (
          ok: res['ok'] == true,
          error: res['error']?.toString(),
        );
      }
      return (ok: res == true, error: null);
    } catch (e) {
      return (ok: false, error: e.toString());
    }
  }

  Future<({bool ok, String? error})> createStoryVideo({
    required String imagePath,
    required String wavPath,
    required String outMp4Path,
    int pausedPosMs = 0,
    String lyricsJson = '[]',
    String textMode = 'liveLyrics',
    String quoteText = '',
    String accentHex = '#A855F7',
  }) async {
    if (!Platform.isAndroid) {
      return (ok: false, error: 'Story video muxing requires Android');
    }
    try {
      final res = await _channel.invokeMethod<dynamic>('createStoryVideo', {
        'imagePath': imagePath,
        'wavPath': wavPath,
        'outMp4Path': outMp4Path,
        'pausedPosMs': pausedPosMs,
        'lyricsJson': lyricsJson,
        'textMode': textMode,
        'quoteText': quoteText,
        'accentHex': accentHex,
      });
      if (res is Map) {
        return (
          ok: res['ok'] == true,
          error: res['error']?.toString(),
        );
      }
      return (ok: res == true, error: null);
    } catch (e) {
      return (ok: false, error: e.toString());
    }
  }

  Future<bool> isAndroidTv() async {
    if (!Platform.isAndroid || Platform.environment.containsKey('FLUTTER_TEST')) {
      return false;
    }
    try {
      final res = await _channel.invokeMethod<bool>('isAndroidTv');
      return res == true;
    } catch (_) {
      return false;
    }
  }

  /// Keeps screen awake strictly while TV/player is in foreground and actively playing.
  Future<void> setKeepScreenOn(bool enabled) async {
    if (!Platform.isAndroid || Platform.environment.containsKey('FLUTTER_TEST')) {
      return;
    }
    try {
      await _channel.invokeMethod('setKeepScreenOn', {'enabled': enabled});
    } catch (_) {}
  }

  /// Launches direct voice speech-to-text on Android (native RecognizerIntent)
  /// or Windows PC (built-in .NET System.Speech dictation engine) and returns
  /// the recognized query string, or null if cancelled/unavailable.
  Future<String?> launchVoiceSearch({String prompt = 'Search ArgonMusic'}) async {
    if (Platform.environment.containsKey('FLUTTER_TEST')) {
      return null;
    }
    if (Platform.isAndroid) {
      try {
        await requestPermissions(includeMic: true);
        final res = await _channel.invokeMethod<String>('launchVoiceSearch', {
          'prompt': prompt,
        });
        final trimmed = res?.trim();
        return (trimmed != null && trimmed.isNotEmpty) ? trimmed : null;
      } catch (_) {
        return null;
      }
    }
    if (Platform.isWindows) {
      try {
        const psScript = r'''
Add-Type -AssemblyName System.Speech
$rec = New-Object System.Speech.Recognition.SpeechRecognitionEngine
try {
  $rec.SetInputToDefaultAudioDevice()
  $rec.LoadGrammar((New-Object System.Speech.Recognition.DictationGrammar))
  $res = $rec.Recognize([System.TimeSpan]::FromSeconds(6))
  if ($res -ne $null -and $res.Text) { Write-Output $res.Text }
} finally {
  $rec.Dispose()
}
''';
        final proc = await Process.run(
          'powershell',
          ['-NoProfile', '-NonInteractive', '-Command', psScript],
        ).timeout(const Duration(seconds: 9));
        final out = proc.stdout.toString().trim();
        return out.isNotEmpty ? out : null;
      } catch (_) {
        return null;
      }
    }
    return null;
  }

  /// Consumes any pending system search intent query (e.g. Android TV Assistant / Search key).
  Future<String?> consumePendingSearchQuery() async {
    if (!Platform.isAndroid || Platform.environment.containsKey('FLUTTER_TEST')) {
      return null;
    }
    try {
      final res = await _channel.invokeMethod<String>('consumePendingSearchQuery');
      final trimmed = res?.trim();
      return (trimmed != null && trimmed.isNotEmpty) ? trimmed : null;
    } catch (_) {
      return null;
    }
  }

  /// Sets native Android Activity orientation (SENSOR_LANDSCAPE / UNSPECIFIED)
  /// and WindowInsetsControllerCompat immersive sticky mode for music video playback.
  Future<void> setVideoImmersiveLandscape({
    required bool landscape,
    required bool immersive,
  }) async {
    if (!Platform.isAndroid || Platform.environment.containsKey('FLUTTER_TEST')) {
      return;
    }
    try {
      await _channel.invokeMethod('setVideoImmersiveLandscape', {
        'landscape': landscape,
        'immersive': immersive,
      });
    } catch (_) {}
  }
}
