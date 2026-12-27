import 'dart:async';
import 'dart:io' show Platform;
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import '../../core/settings/app_settings.dart';
import 'audio_fft.dart';
import 'visualizer_native.dart';
import 'visualizer_preset.dart';

/// Central visualizer controller and audio analysis service.
///
/// Features:
/// - Reactive subscription counting: native audio tap runs ONLY when at least one
///   visualizer widget is actively mounted on screen. Zero overhead when closed.
/// - Adaptive quality scaling: monitors display frame rate; throttles heavy rendering
///   if frame drops are detected (< 55 FPS).
/// - Lifecycle-aware: automatically pauses processing when the application is minimized,
///   hidden, or in the background.
/// - Built-in and custom user preset management with atomic JSON persistence.
class VisualizerService with WidgetsBindingObserver {
  static VisualizerService? _instance;
  static VisualizerService get instance => _instance ??= VisualizerService._();

  final AppSettings _settings = AppSettings();
  final VisualizerNative _native = VisualizerNative.instance;

  // Presets
  late VisualizerPreset _currentPreset;
  final List<VisualizerPreset> _customPresets = [];

  // Audio FFT engine
  AudioFft? _fft;
  static const int fftSize = 1024;
  final Float32List _sampleBuffer = Float32List(fftSize);

  // Consumers & Ticking
  int _consumerCount = 0;
  Ticker? _ticker;
  Timer? _fallbackTimer;
  bool _isTicking = false;
  bool _isAppPaused = false;
  bool _keepAliveInBackground = false;

  /// Allows background desktop overlays (e.g., Windows Desktop Widget)
  /// to keep FFT extraction running while the main window is minimized/unfocused.
  void setKeepAliveInBackground(bool val) {
    if (_keepAliveInBackground == val) return;
    _keepAliveInBackground = val;
    if (val) {
      if (_consumerCount > 0) {
        _native.setActive(true);
      }
    } else if (_isAppPaused) {
      _native.setActive(false);
    }
    _syncTickDriver();
  }

  // Frame notifier
  final ValueNotifier<FftFrame> frameNotifier = ValueNotifier<FftFrame>(FftFrame.empty(48));

  // Adaptive quality monitoring
  double _fps = 60.0;
  bool _isDegradedPerformance = false;
  int _frameCount = 0;
  int _fpsMeasureStartMs = 0;

  VisualizerService._() {
    WidgetsBinding.instance.addObserver(this);
    _loadPresets();
  }

  void _loadPresets() {
    // 1. Load custom presets from AppSettings
    _customPresets.clear();
    for (final rawJson in _settings.visualizerCustomPresetsJson) {
      final preset = VisualizerPreset.fromJsonString(rawJson);
      if (preset != null && !preset.isBuiltIn) {
        _customPresets.add(preset);
      }
    }

    // 2. Select initial preset from settings
    final targetId = _settings.visualizerSelectedPresetId;
    final all = allPresets;
    _currentPreset = all.firstWhere(
      (p) => p.id == targetId,
      orElse: () => VisualizerPresets.neonHorizon,
    );

    _recreateFftEngine();
  }

  void _recreateFftEngine() {
    _fft = AudioFft(
      fftSize: fftSize,
      bandCount: _currentPreset.barCount,
      window: FftWindow.hann,
      sensitivity: _currentPreset.sensitivity,
      decaySpeed: _currentPreset.smoothing,
      attackSpeed: _currentPreset.attackSpeed,
    );
  }

  /// All available presets: built-in presets followed by user custom presets.
  List<VisualizerPreset> get allPresets => [
        ...VisualizerPresets.builtInPresets,
        ...VisualizerPresets.shaderPresets,
        ..._customPresets,
      ];

  /// Current active preset.
  VisualizerPreset get currentPreset => _currentPreset;

  /// Current estimated display FPS.
  double get fps => _fps;

  /// Whether adaptive scaling is currently throttling visual details.
  bool get isDegradedPerformance => _isDegradedPerformance && _settings.visualizerAdaptiveQuality;

  /// Select an active preset by ID.
  void selectPreset(String id) {
    final match = allPresets.firstWhere((p) => p.id == id, orElse: () => _currentPreset);
    _currentPreset = match;
    _settings.setVisualizerSelectedPresetId(match.id);
    _recreateFftEngine();
  }

  /// Saves a new or updated custom preset.
  void saveCustomPreset(VisualizerPreset preset) {
    final idx = _customPresets.indexWhere((p) => p.id == preset.id);
    if (idx >= 0) {
      _customPresets[idx] = preset;
    } else {
      _customPresets.add(preset);
    }
    _persistCustomPresets();
    if (_currentPreset.id == preset.id) {
      _currentPreset = preset;
      _recreateFftEngine();
    }
  }

  /// Deletes a custom preset by ID.
  void deleteCustomPreset(String id) {
    _customPresets.removeWhere((p) => p.id == id);
    _persistCustomPresets();
    if (_currentPreset.id == id) {
      selectPreset(VisualizerPresets.neonHorizon.id);
    }
  }

  void _persistCustomPresets() {
    final jsonList = _customPresets.map((p) => p.toJsonString()).toList();
    _settings.setVisualizerCustomPresetsJson(jsonList);
  }

  /// Exports a preset as a formatted JSON string.
  String exportPresetJson(VisualizerPreset preset) {
    return preset.toJsonString();
  }

  /// Imports a preset from a JSON string. Returns the imported preset or null if invalid.
  VisualizerPreset? importPresetJson(String jsonStr) {
    final preset = VisualizerPreset.fromJsonString(jsonStr);
    if (preset != null) {
      // Create unique ID if imported
      final uniqueId = 'custom_${DateTime.now().millisecondsSinceEpoch}_${math.Random().nextInt(9999)}';
      final imported = preset.copyWith(id: uniqueId, isBuiltIn: false);
      saveCustomPreset(imported);
      selectPreset(imported.id);
      return imported;
    }
    return null;
  }

  // CONSUMER LIFECYCLE MANAGEMENT

  /// Called when a visualizer component mounts on screen.
  void addConsumer() {
    _consumerCount++;
    if (_consumerCount == 1) {
      _startProcessing();
    }
  }

  /// Called when a visualizer component unmounts from screen.
  void removeConsumer() {
    if (_consumerCount > 0) {
      _consumerCount--;
      if (_consumerCount == 0) {
        _stopProcessing();
      }
    }
  }

  void _startProcessing() {
    if (_isTicking) return;
    _isTicking = true;
    _native.setActive(true);

    if (kIsWeb || Platform.environment.containsKey('FLUTTER_TEST')) return;

    _fpsMeasureStartMs = DateTime.now().millisecondsSinceEpoch;
    _frameCount = 0;
    _syncTickDriver();
  }

  void _syncTickDriver() {
    if (!_isTicking || kIsWeb || Platform.environment.containsKey('FLUTTER_TEST')) {
      return;
    }

    // When minimized/paused on desktop with background consumers (Desktop Widget),
    // Flutter stops vsync Tickers, so switch to a Timer.periodic driver.
    if (_isAppPaused && _keepAliveInBackground) {
      _ticker?.stop();
      _ticker?.dispose();
      _ticker = null;
      if (_fallbackTimer == null || !_fallbackTimer!.isActive) {
        _fallbackTimer?.cancel();
        _fallbackTimer = Timer.periodic(const Duration(milliseconds: 33), (_) {
          if (!_isTicking || (_isAppPaused && !_keepAliveInBackground)) return;
          _processFrame();
        });
      }
      return;
    }

    if (_isAppPaused && !_keepAliveInBackground) {
      _ticker?.stop();
      _fallbackTimer?.cancel();
      _fallbackTimer = null;
      return;
    }

    // Active foreground window: prefer vsync Ticker, with Timer fallback
    _fallbackTimer?.cancel();
    _fallbackTimer = null;
    if (_ticker == null) {
      try {
        _ticker = Ticker(_onTick);
        _ticker!.start();
      } catch (_) {
        _fallbackTimer = Timer.periodic(const Duration(milliseconds: 16), (_) {
          _processFrame();
        });
      }
    } else if (!_ticker!.isActive) {
      _ticker!.start();
    }
  }

  void _stopProcessing() {
    if (!_isTicking) return;
    _isTicking = false;
    _ticker?.stop();
    _ticker?.dispose();
    _ticker = null;
    _fallbackTimer?.cancel();
    _fallbackTimer = null;

    _native.setActive(false);
    frameNotifier.value = FftFrame.empty(_currentPreset.barCount);
  }

  void _onTick(Duration elapsed) {
    if ((_isAppPaused && !_keepAliveInBackground) || !_isTicking) return;
    _processFrame();
  }

  void _processFrame() {
    final nowMs = DateTime.now().millisecondsSinceEpoch;

    // Measure FPS
    _frameCount++;
    final deltaSec = (nowMs - _fpsMeasureStartMs) / 1000.0;
    if (deltaSec >= 1.0) {
      _fps = _frameCount / deltaSec;
      _frameCount = 0;
      _fpsMeasureStartMs = nowMs;

      // Adaptive degradation: if FPS < 52, trigger low-power reduction
      _isDegradedPerformance = _fps < 52.0;
    }

    // Read audio samples from native buffer
    _native.getRecentSamples(_sampleBuffer);
    if (_fft != null) {
      final frame = _fft!.process(_sampleBuffer);
      frameNotifier.value = frame;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.paused:
      case AppLifecycleState.inactive:
      case AppLifecycleState.detached:
      case AppLifecycleState.hidden:
        _isAppPaused = true;
        if (!_keepAliveInBackground) {
          _native.setActive(false);
        }
        _syncTickDriver();
        break;
      case AppLifecycleState.resumed:
        _isAppPaused = false;
        if (_consumerCount > 0) {
          _native.setActive(true);
        }
        _syncTickDriver();
        break;
    }
  }

  /// Clean up all resources.
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _stopProcessing();
    frameNotifier.dispose();
  }
}
