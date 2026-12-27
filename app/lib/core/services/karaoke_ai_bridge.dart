import 'dart:async';
import 'dart:convert';
import 'dart:ffi' as ffi;
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'rust_service.dart';

typedef _PrepareC = ffi.Int32 Function(ffi.Pointer<ffi.Uint8>);
typedef _PrepareDart = int Function(ffi.Pointer<ffi.Uint8>);

typedef _StatusC = ffi.Int32 Function(ffi.Pointer<ffi.Uint8>, ffi.Size);
typedef _StatusDart = int Function(ffi.Pointer<ffi.Uint8>, int);

typedef _UnloadC = ffi.Int32 Function();
typedef _UnloadDart = int Function();

typedef _MallocC = ffi.Pointer<ffi.Void> Function(ffi.Size);
typedef _MallocDart = ffi.Pointer<ffi.Void> Function(int);

typedef _FreeC = ffi.Void Function(ffi.Pointer<ffi.Void>);
typedef _FreeDart = void Function(ffi.Pointer<ffi.Void>);

/// Cross-platform native bridge to ArgonMusic's Rust AI Karaoke engine
/// (Open-Unmix UMX-HQ ONNX neural vocal separation via ONNX Runtime).
class KaraokeAiBridge {
  KaraokeAiBridge._();
  static final KaraokeAiBridge instance = KaraokeAiBridge._();

  final ValueNotifier<String> statusNotifier = ValueNotifier<String>('not_downloaded');

  _PrepareDart? _prepareFn;
  _StatusDart? _statusFn;
  _UnloadDart? _unloadFn;
  _MallocDart? _malloc;
  _FreeDart? _free;
  Timer? _pollTimer;
  bool _resolved = false;

  bool get isReady => statusNotifier.value == 'ready';
  bool get isDownloading => statusNotifier.value.startsWith('downloading:');
  int get downloadPercent {
    final s = statusNotifier.value;
    if (!s.startsWith('downloading:')) return 0;
    return int.tryParse(s.substring('downloading:'.length)) ?? 0;
  }

  void _ensureLoaded() {
    if (_resolved) return;
    _resolved = true;
    if (kIsWeb || Platform.environment.containsKey('FLUTTER_TEST') || !RustService.isRustReady) {
      return;
    }
    try {
      final lib = Platform.isAndroid
          ? ffi.DynamicLibrary.open('librust_core.so')
          : (Platform.isWindows ? ffi.DynamicLibrary.open('rust_core.dll') : null);
      if (lib == null) return;
      final libc = Platform.isWindows
          ? ffi.DynamicLibrary.open('msvcrt.dll')
          : (Platform.isAndroid
              ? ffi.DynamicLibrary.open('libc.so')
              : ffi.DynamicLibrary.process());
      _prepareFn = lib.lookupFunction<_PrepareC, _PrepareDart>('argon_karaoke_ai_prepare');
      _statusFn = lib.lookupFunction<_StatusC, _StatusDart>('argon_karaoke_ai_status');
      try {
        _unloadFn = lib.lookupFunction<_UnloadC, _UnloadDart>('argon_karaoke_ai_unload');
      } catch (_) {}
      _malloc = libc.lookupFunction<_MallocC, _MallocDart>('malloc');
      _free = libc.lookupFunction<_FreeC, _FreeDart>('free');
    } catch (e) {
      debugPrint('KaraokeAiBridge native lookup skipped: $e');
    }
  }

  /// Queries the live Rust AI Karaoke engine status without blocking UI.
  String refreshStatus() {
    _ensureLoaded();
    final statusFn = _statusFn;
    final malloc = _malloc;
    final free = _free;
    if (statusFn == null || malloc == null || free == null) {
      return statusNotifier.value;
    }
    const int cap = 256;
    final ptr = malloc(cap).cast<ffi.Uint8>();
    if (ptr == ffi.nullptr) return statusNotifier.value;
    try {
      final len = statusFn(ptr, cap);
      if (len > 0) {
        final bytes = ptr.asTypedList(len);
        final next = utf8.decode(bytes, allowMalformed: true);
        if (next != statusNotifier.value) {
          statusNotifier.value = next;
        }
        return next;
      }
    } catch (_) {
    } finally {
      free(ptr.cast<ffi.Void>());
    }
    return statusNotifier.value;
  }

  /// Ensures the MIT Open-Unmix UMX-HQ ONNX model is downloaded & loaded in the background.
  Future<void> ensureModelPrepared() async {
    if (kIsWeb || Platform.environment.containsKey('FLUTTER_TEST')) return;
    _ensureLoaded();
    final prepareFn = _prepareFn;
    final malloc = _malloc;
    final free = _free;
    if (prepareFn == null || malloc == null || free == null) return;

    final current = refreshStatus();
    if (current == 'ready') return;

    try {
      final supportDir = await getApplicationSupportDirectory();
      final modelsDir = p.join(supportDir.path, 'models');
      await Directory(modelsDir).create(recursive: true);

      final encoded = utf8.encode(modelsDir);
      final ptr = malloc(encoded.length + 1).cast<ffi.Uint8>();
      if (ptr == ffi.nullptr) return;
      try {
        final list = ptr.asTypedList(encoded.length + 1);
        list.setRange(0, encoded.length, encoded);
        list[encoded.length] = 0;
        prepareFn(ptr);
      } finally {
        free(ptr.cast<ffi.Void>());
      }
      _startPollingStatus();
    } catch (e) {
      debugPrint('KaraokeAiBridge prepare error: $e');
    }
  }

  /// No-op when Karaoke Mode is OFF so we NEVER eagerly load the 50 MB ONNX neural
  /// model (~350-450 MB RAM) into memory at startup.
  Future<void> warmIfCachedOnDisk() async {
    return;
  }

  /// Drops the loaded ONNX Runtime session immediately when Karaoke Mode turns OFF.
  void unloadModel() {
    if (kIsWeb || Platform.environment.containsKey('FLUTTER_TEST')) return;
    _ensureLoaded();
    try {
      _unloadFn?.call();
      refreshStatus();
    } catch (_) {}
  }

  void _startPollingStatus() {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(const Duration(milliseconds: 350), (timer) {
      final s = refreshStatus();
      if (s == 'ready' || s.startsWith('error:')) {
        timer.cancel();
        _pollTimer = null;
      }
    });
  }

  void dispose() {
    _pollTimer?.cancel();
    _pollTimer = null;
  }
}
