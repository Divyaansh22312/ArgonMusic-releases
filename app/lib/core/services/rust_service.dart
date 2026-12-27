import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated_io.dart';
import 'package:path/path.dart' as p;

import '../../src/rust/frb_generated.dart';

class RustService {
  static final RustService _instance = RustService._internal();
  factory RustService() => _instance;
  RustService._internal();

  static Completer<void> _readyCompleter = Completer<void>();

  /// Shared future that completes ONLY after RustLib.init() has successfully finished.
  static Future<void> get rustReady => _readyCompleter.future;

  static bool _isReady = false;
  static bool get isRustReady => _isReady;

  static Object? _initError;
  static Object? get initError => _initError;

  static StackTrace? _initStackTrace;
  static StackTrace? get initStackTrace => _initStackTrace;

  static String? _resolvedDllPath;
  static String? get resolvedDllPath => _resolvedDllPath;

  /// Initializes the Rust native library.
  /// Must be called after WidgetsFlutterBinding.ensureInitialized() and BEFORE runApp().
  /// If it throws, the error is preserved in [initError] and rethrown so callers can show it.
  static Future<void> initialize({String? customDllPath}) async {
    if (_isReady) return;

    try {
      ExternalLibrary? extLib;

      if (Platform.isWindows) {
        // Resolve DLL path next to the executable
        final exeDir = File(Platform.resolvedExecutable).parent.path;
        final candidatePath = customDllPath ?? p.join(exeDir, 'rust_core.dll');
        _resolvedDllPath = candidatePath;

        if (File(candidatePath).existsSync()) {
          debugPrint("[RustService] Loading rust_core.dll from: $candidatePath");
          extLib = ExternalLibrary.open(candidatePath);
        } else {
          // Check common dev build locations if running via flutter run
          final devPaths = [
            p.join(Directory.current.path, '..', 'rust_core', 'target', 'release', 'rust_core.dll'),
            p.join(Directory.current.path, '..', 'rust_core', 'target', 'debug', 'rust_core.dll'),
            p.join(exeDir, '..', '..', 'plugins', 'rust_core', 'Release', 'rust_core.dll'),
          ];

          String? foundDevPath;
          for (final dp in devPaths) {
            if (File(dp).existsSync()) {
              foundDevPath = dp;
              break;
            }
          }

          if (foundDevPath != null) {
            _resolvedDllPath = foundDevPath;
            debugPrint("[RustService] Dev fallback: loading rust_core.dll from: $foundDevPath");
            extLib = ExternalLibrary.open(foundDevPath);
          } else {
            debugPrint("[RustService] DLL not found at $candidatePath; falling back to default FRB loader");
          }
        }
      }

      if (Platform.isAndroid) {
        try {
          DynamicLibrary.open('libc++_shared.so');
          debugPrint("[RustService] Pre-loaded libc++_shared.so successfully.");
        } catch (e) {
          debugPrint("[RustService] Note on pre-loading libc++_shared.so: $e");
        }
      }

      await RustLib.init(externalLibrary: extLib);
      _isReady = true;
      if (!_readyCompleter.isCompleted) {
        _readyCompleter.complete();
      }
      debugPrint("[RustService] RustLib initialized successfully.");
    } catch (e, st) {
      _initError = e;
      _initStackTrace = st;
      if (!_readyCompleter.isCompleted) {
        _readyCompleter.completeError(e, st);
      }
      debugPrint("[RustService] CRITICAL: RustLib.init() failed: $e\nPath: $_resolvedDllPath\n$st");
      rethrow;
    }
  }

  /// Mark ready for unit/widget tests without native library
  @visibleForTesting
  static void markReadyForTesting() {
    _isReady = true;
    if (!_readyCompleter.isCompleted) {
      _readyCompleter.complete();
    }
  }

  /// Reset state for testing
  @visibleForTesting
  static void resetForTesting() {
    _isReady = false;
    _initError = null;
    _initStackTrace = null;
    _resolvedDllPath = null;
    _readyCompleter = Completer<void>();
  }
}
