import 'dart:io';
import 'package:flutter/foundation.dart';

class CrashLogger {
  static final CrashLogger _instance = CrashLogger._internal();
  factory CrashLogger() => _instance;
  CrashLogger._internal();

  static const String logPath = 'logs/crash.log';
  static const String sessionMarkerPath = 'logs/.session_active';
  static const String lastAckPath = 'logs/.last_ack_crash';
  static bool _initialized = false;
  static String? previousCrashReport;

  @visibleForTesting
  static void resetForTesting() {
    _initialized = false;
    previousCrashReport = null;
  }

  static void init() {
    if (_initialized) return;
    _initialized = true;

    // Check if the previous run terminated unexpectedly
    _detectPreviousCrash();

    // Mark current session as active
    _markSessionActive();

    FlutterError.onError = (FlutterErrorDetails details) {
      FlutterError.presentError(details);
      logError(
        'FLUTTER_ERROR',
        details.exceptionAsString(),
        stackTrace: details.stack,
      );
    };

    PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
      logError(
        'ASYNC_PLATFORM_ERROR',
        error.toString(),
        stackTrace: stack,
      );
      return true; // Gracefully handle asynchronous exceptions without terminating the process
    };
  }

  static List<File> _getCandidateCrashFiles() {
    final list = <File>[File(logPath)];
    try {
      if (Platform.isAndroid) {
        list.addAll([
          File('/data/user/0/com.argonmusic.app/files/logs/crash.log'),
          File('/data/user/0/com.argonmusic.argonmusic/files/logs/crash.log'),
          File('/data/data/com.argonmusic.app/files/logs/crash.log'),
          File('/data/data/com.argonmusic.argonmusic/files/logs/crash.log'),
        ]);
      }
    } catch (_) {}
    return list;
  }

  static void _detectPreviousCrash() {
    try {
      final sessionFile = File(sessionMarkerPath);
      final candidateFiles = _getCandidateCrashFiles();

      File? existingCrashFile;
      for (final f in candidateFiles) {
        if (f.existsSync() && f.lengthSync() > 0) {
          existingCrashFile = f;
          break;
        }
      }

      if (existingCrashFile != null) {
        final lines = existingCrashFile.readAsLinesSync();
        final recent = lines.length > 50 ? lines.sublist(lines.length - 50) : lines;
        final logContent = recent.join('\n');

        final ackFile = File(lastAckPath);
        final lastAck = ackFile.existsSync() ? ackFile.readAsStringSync().trim() : '';

        // Only trigger if an actual fatal crash marker exists in the log and hasn't been acknowledged
        final hasFatalMarker = logContent.contains('FATAL') ||
            logContent.contains('RUST_PANIC') ||
            logContent.contains('SIGSEGV') ||
            logContent.contains('CRASH') ||
            logContent.contains('UNHANDLED');

        if (hasFatalMarker && logContent.isNotEmpty && logContent != lastAck) {
          previousCrashReport = logContent;
        }
      } else if (!Platform.isAndroid && sessionFile.existsSync()) {
        // On desktop only: if session was interrupted with an unclean exit and no log
        final ackFile = File(lastAckPath);
        final lastAck = ackFile.existsSync() ? ackFile.readAsStringSync().trim() : '';
        const msg = 'ArgonMusic closed unexpectedly. Check Event Viewer or system logs.';
        if (lastAck != msg) {
          previousCrashReport = msg;
        }
      }
    } catch (_) {}
  }

  static void _markSessionActive() {
    try {
      final file = File(sessionMarkerPath);
      if (!file.parent.existsSync()) {
        file.parent.createSync(recursive: true);
      }
      file.writeAsStringSync('${DateTime.now().toUtc().toIso8601String()} PID:$pid');
    } catch (_) {}
  }

  static void markCleanExit() {
    try {
      final file = File(sessionMarkerPath);
      if (file.existsSync()) {
        file.deleteSync();
      }
    } catch (_) {}
  }

  static void acknowledgePreviousCrash() {
    try {
      previousCrashReport = null;
      final sessionFile = File(sessionMarkerPath);
      if (sessionFile.existsSync()) {
        sessionFile.deleteSync();
      }
      for (final crashFile in _getCandidateCrashFiles()) {
        if (crashFile.existsSync()) {
          final ackFile = File(lastAckPath);
          final lines = crashFile.readAsLinesSync();
          final recent = lines.length > 50 ? lines.sublist(lines.length - 50) : lines;
          ackFile.writeAsStringSync(recent.join('\n'));
          break;
        }
      }
    } catch (_) {}
  }

  static void logError(String tag, String message, {StackTrace? stackTrace}) {
    try {
      final sanitizedMsg = _sanitize(message);
      final sanitizedStack = stackTrace != null ? _sanitize(stackTrace.toString()) : '';
      final timestamp = DateTime.now().toUtc().toIso8601String();

      final logEntry = StringBuffer()
        ..writeln('[$timestamp UTC] [$tag] $sanitizedMsg');
      if (sanitizedStack.isNotEmpty) {
        logEntry.writeln(sanitizedStack);
      }
      logEntry.writeln('------------------------------------------------------------');

      final file = File(logPath);
      if (!file.parent.existsSync()) {
        file.parent.createSync(recursive: true);
      }
      file.writeAsStringSync(logEntry.toString(), mode: FileMode.append, flush: true);
    } catch (_) {}
  }

  static String _sanitize(String input) {
    var out = input;
    // Strip cookie strings & session tokens
    out = out.replaceAll(RegExp(r'cookie\s*:\s*[^\n\r]+', caseSensitive: false), 'cookie: [REDACTED]');
    out = out.replaceAll(
      RegExp(r'(SAPISID|__Secure-3PAPISID|__Secure-1PAPISID|LOGIN_INFO)=[^;\s]+', caseSensitive: false),
      '[COOKIE_REDACTED]',
    );
    // Strip auth tokens, Google API keys & bearer credentials
    out = out.replaceAll(RegExp(r'bearer\s+[a-zA-Z0-9_\-\.]+', caseSensitive: false), 'Bearer [REDACTED]');
    out = out.replaceAll(RegExp(r'AIza[0-9A-Za-z\-_]{20,}'), '[API_KEY_REDACTED]');
    out = out.replaceAllMapped(
      RegExp(r'(token|auth|key|secret|password)=([^\s&]+)', caseSensitive: false),
      (m) => '${m.group(1)}=[REDACTED]',
    );
    // Strip YouTube signature and tracking URL query parameters
    out = out.replaceAll(RegExp(r'sig=[^\s&]+'), 'sig=[REDACTED]');
    out = out.replaceAll(RegExp(r'lsig=[^\s&]+'), 'lsig=[REDACTED]');
    out = out.replaceAll(RegExp(r'spc=[^\s&]+'), 'spc=[REDACTED]');
    out = out.replaceAll(RegExp(r'bui=[^\s&]+'), 'bui=[REDACTED]');
    return out;
  }

  static Future<List<String>> getRecentLogs({int limit = 50}) async {
    try {
      final file = File(logPath);
      if (!await file.exists()) return [];
      final lines = await file.readAsLines();
      if (lines.length > limit) {
        return lines.sublist(lines.length - limit);
      }
      return lines;
    } catch (_) {
      return [];
    }
  }

  static Future<void> clearLogs() async {
    try {
      for (final file in _getCandidateCrashFiles()) {
        if (await file.exists()) {
          await file.delete();
        }
      }
    } catch (_) {}
  }
}
