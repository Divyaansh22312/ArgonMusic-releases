import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import '../../core/settings/app_settings.dart';
import 'animated_artwork_models.dart';
import 'canvas_providers.dart';

/// Manages animated album cover configuration, battery/data saver policies, and sidecar detection.
class AnimatedArtworkService extends ChangeNotifier {
  static final AnimatedArtworkService instance = AnimatedArtworkService._internal();
  AnimatedArtworkService._internal() {
    _loadConfig();
  }

  AnimatedArtworkConfig _config = const AnimatedArtworkConfig();
  AnimatedArtworkConfig get config => _config;

  bool get isEnabled => _config.isEnabled;
  bool get dataSaverEnabled => _config.dataSaverEnabled;
  bool get synthesizedParallaxEnabled => _config.synthesizedParallaxEnabled;

  void setEnabled(bool enabled) {
    _config = _config.copyWith(isEnabled: enabled);
    _saveConfig();
    notifyListeners();
  }

  void setDataSaver(bool dataSaver) {
    _config = _config.copyWith(dataSaverEnabled: dataSaver);
    _saveConfig();
    notifyListeners();
  }

  void setSynthesizedParallaxEnabled(bool enabled) {
    _config = _config.copyWith(synthesizedParallaxEnabled: enabled);
    _saveConfig();
    notifyListeners();
  }

  void setParallaxSensitivity(double sensitivity) {
    _config = _config.copyWith(parallaxTiltSensitivity: sensitivity.clamp(0.1, 1.0));
    _saveConfig();
    notifyListeners();
  }

  /// Evaluates which artwork rendering mode should be used
  AnimatedArtworkType resolveArtworkType({
    String? sidecarPath,
    String? streamMotionUrl,
    bool isBatterySaverOn = false,
  }) {
    if (!_config.isEnabled) return AnimatedArtworkType.staticFallback;
    if (_config.pauseOnBatterySaver && isBatterySaverOn) return AnimatedArtworkType.staticFallback;

    if (sidecarPath != null && sidecarPath.isNotEmpty) {
      final ext = sidecarPath.split('.').last.toLowerCase();
      if (ext == 'mp4' || ext == 'webm') {
        return AnimatedArtworkType.sidecarVideo;
      } else if (ext == 'gif' || ext == 'webp') {
        return AnimatedArtworkType.sidecarAnimatedImage;
      }
    }

    if (streamMotionUrl != null && streamMotionUrl.isNotEmpty) {
      if (!_config.dataSaverEnabled) {
        return AnimatedArtworkType.sourceStream;
      }
    }

    if (_config.synthesizedParallaxEnabled) {
      return AnimatedArtworkType.synthesizedParallax;
    }

    return AnimatedArtworkType.staticFallback;
  }

  /// Resolves a live motion artwork URL from Apple Music / Tidal / Community Canvas
  /// respecting Wi-Fi-only & Battery Saver preferences.
  Future<MotionArtworkResult?> resolveLiveMotionArtwork({
    required String title,
    required String artist,
    String? album,
    String? trackId,
    bool isCellular = false,
  }) async {
    final appSettings = AppSettings();
    if (!appSettings.animatedCoverArt || appSettings.batterySaverMode) {
      return null;
    }
    if (isCellular && !appSettings.animatedArtCellular) {
      return null;
    }
    return MotionArtworkResolver.instance.resolve(
      title: title,
      artist: artist,
      album: album,
      videoId: trackId,
    );
  }

  Future<File> _getStorageFile() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/argon_animated_artwork.json');
  }

  Future<void> _saveConfig() async {
    try {
      final file = await _getStorageFile();
      await file.writeAsString(jsonEncode(_config.toJson()));
    } catch (_) {}
  }

  Future<void> _loadConfig() async {
    try {
      final file = await _getStorageFile();
      if (await file.exists()) {
        final content = await file.readAsString();
        final map = jsonDecode(content) as Map<String, dynamic>;
        _config = AnimatedArtworkConfig.fromJson(map);
        notifyListeners();
      }
    } catch (_) {}
  }
}
