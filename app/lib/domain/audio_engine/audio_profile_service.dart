import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'audio_profile_models.dart';

/// Manages Audio Profiles and automatic switching based on active playback device.
class AudioProfileService extends ChangeNotifier {
  static final AudioProfileService instance = AudioProfileService._internal();
  AudioProfileService._internal() {
    _loadProfiles();
  }

  final List<AudioProfile> _profiles = [...AudioProfile.defaultProfiles];
  AudioProfile _activeProfile = AudioProfile.flat;
  bool _autoSwitchingEnabled = true;
  String _currentDeviceName = 'Default Output';
  AudioDeviceTrigger _currentDeviceTrigger = AudioDeviceTrigger.any;

  List<AudioProfile> get profiles => List.unmodifiable(_profiles);
  AudioProfile get activeProfile => _activeProfile;
  bool get autoSwitchingEnabled => _autoSwitchingEnabled;
  String get currentDeviceName => _currentDeviceName;
  AudioDeviceTrigger get currentDeviceTrigger => _currentDeviceTrigger;

  void setAutoSwitchingEnabled(bool enabled) {
    _autoSwitchingEnabled = enabled;
    notifyListeners();
  }

  /// Activate a profile explicitly
  void selectProfile(String profileId) {
    final found = _profiles.firstWhere(
      (p) => p.id == profileId,
      orElse: () => AudioProfile.flat,
    );
    _activeProfile = found;
    _saveProfiles();
    notifyListeners();
  }

  /// Handles device hot-plug or output endpoint change.
  /// Automatically selects corresponding Audio Profile if auto-switching is enabled.
  void onDeviceChanged(String deviceName, AudioDeviceTrigger trigger) {
    _currentDeviceName = deviceName;
    _currentDeviceTrigger = trigger;

    if (!_autoSwitchingEnabled) {
      notifyListeners();
      return;
    }

    // Find profile specifically matching device trigger
    AudioProfile? matched;
    for (final p in _profiles) {
      if (p.deviceTrigger == trigger) {
        if (trigger == AudioDeviceTrigger.bluetooth && p.bluetoothDeviceName != null) {
          if (deviceName.toLowerCase().contains(p.bluetoothDeviceName!.toLowerCase())) {
            matched = p;
            break;
          }
        } else {
          matched = p;
          break;
        }
      }
    }

    if (matched != null && matched.id != _activeProfile.id) {
      _activeProfile = matched;
      _saveProfiles();
    }
    notifyListeners();
  }

  /// Add custom profile
  void saveCustomProfile(AudioProfile profile) {
    final idx = _profiles.indexWhere((p) => p.id == profile.id);
    if (idx >= 0) {
      _profiles[idx] = profile;
    } else {
      _profiles.add(profile);
    }
    if (_activeProfile.id == profile.id) {
      _activeProfile = profile;
    }
    _saveProfiles();
    notifyListeners();
  }

  /// Delete custom profile
  void deleteCustomProfile(String profileId) {
    _profiles.removeWhere((p) => p.id == profileId && !p.isBuiltIn);
    if (_activeProfile.id == profileId) {
      _activeProfile = AudioProfile.flat;
    }
    _saveProfiles();
    notifyListeners();
  }

  /// Export profiles as JSON string
  String exportProfilesJson() {
    final list = _profiles.map((p) => p.toJson()).toList();
    return const JsonEncoder.withIndent('  ').convert(list);
  }

  /// Import profiles from JSON string
  bool importProfilesJson(String jsonString) {
    try {
      final decoded = jsonDecode(jsonString);
      if (decoded is List) {
        for (final item in decoded) {
          if (item is Map<String, dynamic>) {
            final p = AudioProfile.fromJson(item);
            saveCustomProfile(p.copyWith(isBuiltIn: false));
          }
        }
        return true;
      }
    } catch (_) {}
    return false;
  }

  Future<File> _getStorageFile() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/argon_audio_profiles.json');
  }

  Future<void> _saveProfiles() async {
    try {
      final file = await _getStorageFile();
      final customOnly = _profiles.where((p) => !p.isBuiltIn).map((p) => p.toJson()).toList();
      final data = {
        'activeProfileId': _activeProfile.id,
        'autoSwitchingEnabled': _autoSwitchingEnabled,
        'customProfiles': customOnly,
      };
      await file.writeAsString(jsonEncode(data));
    } catch (_) {}
  }

  Future<void> _loadProfiles() async {
    try {
      final file = await _getStorageFile();
      if (await file.exists()) {
        final content = await file.readAsString();
        final data = jsonDecode(content) as Map<String, dynamic>;
        _autoSwitchingEnabled = data['autoSwitchingEnabled'] as bool? ?? true;
        final customList = data['customProfiles'] as List<dynamic>? ?? [];
        for (final item in customList) {
          if (item is Map<String, dynamic>) {
            final p = AudioProfile.fromJson(item);
            if (!_profiles.any((existing) => existing.id == p.id)) {
              _profiles.add(p);
            }
          }
        }
        final activeId = data['activeProfileId'] as String?;
        if (activeId != null) {
          _activeProfile = _profiles.firstWhere(
            (p) => p.id == activeId,
            orElse: () => AudioProfile.flat,
          );
        }
        notifyListeners();
      }
    } catch (_) {}
  }
}
