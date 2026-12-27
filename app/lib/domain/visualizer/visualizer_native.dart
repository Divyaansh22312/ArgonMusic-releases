import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';
import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import '../../core/services/rust_service.dart';

typedef _RustVisualizerSetActiveC = Void Function(Bool active);
typedef _RustVisualizerSetActiveDart = void Function(bool active);

typedef _RustVisualizerIsActiveC = Bool Function();
typedef _RustVisualizerIsActiveDart = bool Function();

typedef _RustVisualizerGetSamplesC = Size Function(Pointer<Float> outPtr, Size maxLen);
typedef _RustVisualizerGetSamplesDart = int Function(Pointer<Float> outPtr, int maxLen);

/// Direct FFI bridge to Rust audio tap in rust_core.
///
/// Features:
/// - Reuses a single pre-allocated native float buffer (0 heap allocations per frame).
/// - Safe fallback for unit tests and headless environments.
/// - Platform-aware library loading (rust_core.dll on Windows, librust_core.so on Android).
class VisualizerNative {
  static VisualizerNative? _instance;
  static VisualizerNative get instance => _instance ??= VisualizerNative._();

  DynamicLibrary? _dylib;
  _RustVisualizerSetActiveDart? _setActiveFn;
  _RustVisualizerIsActiveDart? _isActiveFn;
  _RustVisualizerGetSamplesDart? _getSamplesFn;

  Pointer<Float>? _nativeBuffer;
  static const int maxBufferSize = 4096;

  // Test simulation hook
  Float32List Function(int maxLen)? mockSampleProvider;
  bool _mockActive = false;

  VisualizerNative._() {
    _initDylib();
  }

  void _initDylib() {
    try {
      if (Platform.isWindows) {
        final candidatePath = RustService.resolvedDllPath;
        if (candidatePath != null && File(candidatePath).existsSync()) {
          _dylib = DynamicLibrary.open(candidatePath);
        } else {
          final exeDir = File(Platform.resolvedExecutable).parent.path;
          final fallbackPath = p.join(exeDir, 'rust_core.dll');
          if (File(fallbackPath).existsSync()) {
            _dylib = DynamicLibrary.open(fallbackPath);
          } else {
            // Try dev target paths
            final devPaths = [
              p.join(Directory.current.path, '..', 'rust_core', 'target', 'release', 'rust_core.dll'),
              p.join(Directory.current.path, '..', 'rust_core', 'target', 'debug', 'rust_core.dll'),
              'rust_core.dll',
            ];
            for (final dp in devPaths) {
              if (File(dp).existsSync()) {
                _dylib = DynamicLibrary.open(dp);
                break;
              }
            }
          }
        }
      } else if (Platform.isAndroid) {
        _dylib = DynamicLibrary.open('librust_core.so');
      } else {
        _dylib = DynamicLibrary.process();
      }

      if (_dylib != null) {
        _setActiveFn = _dylib!
            .lookup<NativeFunction<_RustVisualizerSetActiveC>>('rust_visualizer_set_active')
            .asFunction<_RustVisualizerSetActiveDart>();
        _isActiveFn = _dylib!
            .lookup<NativeFunction<_RustVisualizerIsActiveC>>('rust_visualizer_is_active')
            .asFunction<_RustVisualizerIsActiveDart>();
        _getSamplesFn = _dylib!
            .lookup<NativeFunction<_RustVisualizerGetSamplesC>>('rust_visualizer_get_samples')
            .asFunction<_RustVisualizerGetSamplesDart>();

        _nativeBuffer = calloc<Float>(maxBufferSize);
        debugPrint('[VisualizerNative] FFI bridge bound successfully.');
      }
    } catch (e) {
      debugPrint('[VisualizerNative] Native library not bound (falling back to mock/inert mode): $e');
    }
  }

  /// Activate or deactivate audio tap in rust_core.
  void setActive(bool active) {
    if (mockSampleProvider != null || _setActiveFn == null) {
      _mockActive = active;
      return;
    }
    try {
      _setActiveFn!(active);
    } catch (e) {
      debugPrint('[VisualizerNative] setActive error: $e');
    }
  }

  /// Query whether the audio tap is currently recording audio samples.
  bool isActive() {
    if (mockSampleProvider != null || _isActiveFn == null) {
      return _mockActive;
    }
    try {
      return _isActiveFn!();
    } catch (_) {
      return false;
    }
  }

  /// Copies recent audio samples into the provided `target` Float32List.
  /// Returns the number of samples retrieved.
  int getRecentSamples(Float32List target) {
    if (mockSampleProvider != null) {
      final mockData = mockSampleProvider!(target.length);
      final count = mockData.length < target.length ? mockData.length : target.length;
      target.setRange(0, count, mockData);
      return count;
    }

    if (_getSamplesFn == null || _nativeBuffer == null) {
      target.fillRange(0, target.length, 0.0);
      return 0;
    }

    final toRead = target.length < maxBufferSize ? target.length : maxBufferSize;
    try {
      final count = _getSamplesFn!(_nativeBuffer!, toRead);
      final nativeList = _nativeBuffer!.asTypedList(count);
      target.setRange(0, count, nativeList);
      return count;
    } catch (e) {
      debugPrint('[VisualizerNative] getRecentSamples error: $e');
      return 0;
    }
  }

  /// Clean up allocated native memory.
  void dispose() {
    if (_nativeBuffer != null) {
      calloc.free(_nativeBuffer!);
      _nativeBuffer = null;
    }
  }
}
