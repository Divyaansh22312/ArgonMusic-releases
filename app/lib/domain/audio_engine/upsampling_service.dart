import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'upsampling_models.dart';

/// Manages high-resolution sinc resampler upsampling configuration.
class UpsamplingService extends ChangeNotifier {
  static final UpsamplingService instance = UpsamplingService._internal();
  UpsamplingService._internal() {
    _loadConfig();
  }

  UpsamplingConfig _config = const UpsamplingConfig();
  UpsamplingConfig get config => _config;

  bool get isEnabled => _config.isEnabled;
  int get targetSampleRate => _config.targetSampleRate;
  UpsamplingFilterType get filterType => _config.filterType;

  void setEnabled(bool enabled) {
    _config = _config.copyWith(isEnabled: enabled);
    _saveConfig();
    notifyListeners();
  }

  void setTargetSampleRate(int rate) {
    _config = _config.copyWith(targetSampleRate: rate);
    _saveConfig();
    notifyListeners();
  }

  void setFilterType(UpsamplingFilterType filter) {
    _config = _config.copyWith(filterType: filter);
    _saveConfig();
    notifyListeners();
  }

  Future<File> _getStorageFile() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/argon_upsampling.json');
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
        _config = UpsamplingConfig.fromJson(map);
        notifyListeners();
      }
    } catch (_) {}
  }
}
