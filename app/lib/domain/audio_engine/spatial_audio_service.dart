import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import '../../core/services/rust_service.dart';
import '../../core/settings/app_settings.dart';
import '../../src/rust/api/player.dart';
import 'spatial_audio_models.dart';

/// Manages Spatial Audio, 6 Acoustic DSP Profiles (Dolby Atmos, Dolby Resonance,
/// Dirac Live, DTS:X, Meridian, THX), HRTF Binaural Rendering, and Crossfeed.
class SpatialAudioService extends ChangeNotifier {
  static final SpatialAudioService instance = SpatialAudioService._internal();
  SpatialAudioService._internal() {
    _loadSettings();
  }

  SpatialAudioSettings _settings = const SpatialAudioSettings();
  SpatialAudioSettings get settings => _settings;

  bool get isEnabled => _settings.isEnabled;
  SpatialMode get mode => _settings.mode;
  double get strengthPercent => _settings.strengthPercent;

  /// Pushes the current spatial DSP configuration directly into the Rust audio pipeline.
  void syncToRustEngine() {
    if (!RustService.isRustReady || Platform.environment.containsKey('FLUTTER_TEST')) {
      return;
    }
    try {
      setSpatialAudioProfile(
        enabled: _settings.isEnabled,
        mode: _settings.mode.name,
        strengthPercent: _settings.strengthPercent,
        roomSizePercent: _settings.roomSizePercent,
      );
    } catch (_) {}
  }

  void setEnabled(bool enabled) {
    _settings = _settings.copyWith(isEnabled: enabled);
    AppSettings().setSpatialAudio(enabled);
    if (enabled && _settings.mode == SpatialMode.dolbyAtmos) {
      AppSettings().setDolbyAtmosEnabled(true);
    } else if (!enabled) {
      AppSettings().setDolbyAtmosEnabled(false);
    }
    syncToRustEngine();
    _saveSettings();
    notifyListeners();
  }

  void setMode(SpatialMode mode, {bool autoEnable = false}) {
    final nextEnabled = autoEnable ? true : _settings.isEnabled;
    _settings = _settings.copyWith(mode: mode, isEnabled: nextEnabled);
    if (autoEnable) {
      AppSettings().setSpatialAudio(true);
    }
    AppSettings().setDolbyAtmosEnabled(nextEnabled && mode == SpatialMode.dolbyAtmos);
    syncToRustEngine();
    _saveSettings();
    notifyListeners();
  }

  void setStrengthPercent(double val) {
    _settings = _settings.copyWith(strengthPercent: val.clamp(0.0, 100.0));
    syncToRustEngine();
    _saveSettings();
    notifyListeners();
  }

  void setRoomSizePercent(double val) {
    _settings = _settings.copyWith(roomSizePercent: val.clamp(0.0, 100.0));
    syncToRustEngine();
    _saveSettings();
    notifyListeners();
  }

  void setEarlyReflectionsDb(double val) {
    _settings = _settings.copyWith(earlyReflectionsDb: val.clamp(-30.0, 0.0));
    _saveSettings();
    notifyListeners();
  }

  void setCrossfeed(double cutoffHz, double feedDb) {
    _settings = _settings.copyWith(
      crossfeedCutoffHz: cutoffHz.clamp(400.0, 1500.0),
      crossfeedAttenuationDb: feedDb.clamp(-12.0, -1.0),
    );
    _saveSettings();
    notifyListeners();
  }

  /// Verifies mono compatibility on a stereo buffer
  bool verifyMonoCompatibility(List<double> left, List<double> right) {
    if (left.length != right.length || left.isEmpty) return true;
    double sumOriginalEnergy = 0.0;
    double sumMonoEnergy = 0.0;

    for (int i = 0; i < left.length; i++) {
      final l = left[i];
      final r = right[i];
      sumOriginalEnergy += (l * l + r * r) * 0.5;
      final mono = (l + r) * 0.5;
      sumMonoEnergy += mono * mono;
    }

    if (sumOriginalEnergy <= 1e-9) return true;
    final ratio = sumMonoEnergy / sumOriginalEnergy;
    // Less than 1 dB loss indicates excellent mono compatibility
    return ratio >= 0.794; // 10^(-1.0/10) ~ 0.794
  }

  Future<File> _getStorageFile() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/argon_spatial_audio.json');
  }

  Future<void> _saveSettings() async {
    try {
      final file = await _getStorageFile();
      await file.writeAsString(jsonEncode(_settings.toJson()));
    } catch (_) {}
  }

  Future<void> _loadSettings() async {
    try {
      final file = await _getStorageFile();
      if (await file.exists()) {
        final content = await file.readAsString();
        final map = jsonDecode(content) as Map<String, dynamic>;
        _settings = SpatialAudioSettings.fromJson(map);
        syncToRustEngine();
        notifyListeners();
      }
    } catch (_) {}
  }
}
