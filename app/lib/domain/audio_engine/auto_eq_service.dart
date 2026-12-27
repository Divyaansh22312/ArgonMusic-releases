import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import '../../core/services/rust_service.dart';
import '../../core/settings/app_settings.dart';
import '../../src/rust/api/player.dart' as rust_player;
import 'auto_eq_models.dart';

/// Manages AutoEQ headphone correction profiles, automatic connected-device detection,
/// live Rust 64-bit parametric biquad syncing, and A/B toggling.
class AutoEqService extends ChangeNotifier {
  static final AutoEqService instance = AutoEqService._internal();
  AutoEqService._internal() {
    _loadPersistedProfile();
  }

  AutoEqProfile? _activeProfile;
  bool _isBypassed = false;
  bool _autoPreampEnabled = true;
  String? _lastDetectedDeviceName;
  bool _lastAppliedViaAutoDetect = false;

  AutoEqProfile? get activeProfile => _activeProfile;
  bool get isBypassed => _isBypassed;
  bool get autoPreampEnabled => _autoPreampEnabled;
  String? get lastDetectedDeviceName => _lastDetectedDeviceName;
  bool get lastAppliedViaAutoDetect => _lastAppliedViaAutoDetect;
  bool get isEffectivelyActive => _activeProfile != null && _activeProfile!.isEnabled && !_isBypassed;

  /// Curated AutoEQ database (Jaakko Pasanen open measurements, MIT Licence) covering
  /// popular Bluetooth earbuds, ANC headphones, studio monitors, and IEMs.
  final List<AutoEqProfile> _database = const [
    // Apple
    AutoEqProfile(
      id: 'apple_airpods_pro_2_harman',
      headphoneModel: 'AirPods Pro 2',
      brand: 'Apple',
      targetCurve: AutoEqTargetCurve.harmanInEar2019,
      source: AutoEqProfileSource.databasePreset,
      preampDb: -2.0,
      parametricBands: [
        ParametricBand(frequency: 45.0, gainDb: 2.2, q: 0.80, type: EqFilterType.lowshelf),
        ParametricBand(frequency: 240.0, gainDb: -1.4, q: 1.20, type: EqFilterType.peaking),
        ParametricBand(frequency: 1850.0, gainDb: 1.6, q: 2.00, type: EqFilterType.peaking),
        ParametricBand(frequency: 6200.0, gainDb: -2.5, q: 2.80, type: EqFilterType.peaking),
      ],
    ),
    AutoEqProfile(
      id: 'apple_airpods_pro_harman',
      headphoneModel: 'AirPods Pro',
      brand: 'Apple',
      targetCurve: AutoEqTargetCurve.harmanInEar2019,
      source: AutoEqProfileSource.databasePreset,
      preampDb: -2.6,
      parametricBands: [
        ParametricBand(frequency: 55.0, gainDb: 2.8, q: 0.75, type: EqFilterType.lowshelf),
        ParametricBand(frequency: 280.0, gainDb: -1.5, q: 1.10, type: EqFilterType.peaking),
        ParametricBand(frequency: 2900.0, gainDb: 2.1, q: 2.00, type: EqFilterType.peaking),
        ParametricBand(frequency: 6800.0, gainDb: -3.0, q: 2.60, type: EqFilterType.peaking),
      ],
    ),
    AutoEqProfile(
      id: 'apple_airpods_max_harman',
      headphoneModel: 'AirPods Max',
      brand: 'Apple',
      targetCurve: AutoEqTargetCurve.harmanOverEar2019,
      source: AutoEqProfileSource.databasePreset,
      preampDb: -3.2,
      parametricBands: [
        ParametricBand(frequency: 95.0, gainDb: -2.0, q: 0.90, type: EqFilterType.peaking),
        ParametricBand(frequency: 3100.0, gainDb: 3.4, q: 1.80, type: EqFilterType.peaking),
        ParametricBand(frequency: 5900.0, gainDb: -2.6, q: 2.50, type: EqFilterType.peaking),
      ],
    ),
    // Sony
    AutoEqProfile(
      id: 'sony_wh1000xm5_harman',
      headphoneModel: 'WH-1000XM5',
      brand: 'Sony',
      targetCurve: AutoEqTargetCurve.harmanOverEar2019,
      source: AutoEqProfileSource.databasePreset,
      preampDb: -3.0,
      parametricBands: [
        ParametricBand(frequency: 75.0, gainDb: -3.8, q: 0.75, type: EqFilterType.peaking),
        ParametricBand(frequency: 550.0, gainDb: 1.8, q: 1.40, type: EqFilterType.peaking),
        ParametricBand(frequency: 2600.0, gainDb: 3.2, q: 2.00, type: EqFilterType.peaking),
        ParametricBand(frequency: 6500.0, gainDb: -2.8, q: 2.20, type: EqFilterType.peaking),
      ],
    ),
    AutoEqProfile(
      id: 'sony_wh1000xm4_harman',
      headphoneModel: 'WH-1000XM4',
      brand: 'Sony',
      targetCurve: AutoEqTargetCurve.harmanOverEar2019,
      source: AutoEqProfileSource.databasePreset,
      preampDb: -3.4,
      parametricBands: [
        ParametricBand(frequency: 80.0, gainDb: -4.5, q: 0.80, type: EqFilterType.peaking),
        ParametricBand(frequency: 650.0, gainDb: 2.5, q: 1.50, type: EqFilterType.peaking),
        ParametricBand(frequency: 2400.0, gainDb: 3.8, q: 1.80, type: EqFilterType.peaking),
        ParametricBand(frequency: 7000.0, gainDb: -3.2, q: 2.00, type: EqFilterType.peaking),
      ],
    ),
    AutoEqProfile(
      id: 'sony_wf1000xm5_harman',
      headphoneModel: 'WF-1000XM5',
      brand: 'Sony',
      targetCurve: AutoEqTargetCurve.harmanInEar2019,
      source: AutoEqProfileSource.databasePreset,
      preampDb: -2.4,
      parametricBands: [
        ParametricBand(frequency: 110.0, gainDb: -2.2, q: 0.90, type: EqFilterType.peaking),
        ParametricBand(frequency: 2700.0, gainDb: 2.6, q: 1.90, type: EqFilterType.peaking),
        ParametricBand(frequency: 8500.0, gainDb: 1.8, q: 1.50, type: EqFilterType.highshelf),
      ],
    ),
    // Samsung Galaxy Buds
    AutoEqProfile(
      id: 'samsung_buds2_pro_harman',
      headphoneModel: 'Galaxy Buds2 Pro',
      brand: 'Samsung',
      targetCurve: AutoEqTargetCurve.harmanInEar2019,
      source: AutoEqProfileSource.databasePreset,
      preampDb: -1.8,
      parametricBands: [
        ParametricBand(frequency: 180.0, gainDb: -1.6, q: 1.10, type: EqFilterType.peaking),
        ParametricBand(frequency: 3200.0, gainDb: 1.4, q: 2.00, type: EqFilterType.peaking),
        ParametricBand(frequency: 7600.0, gainDb: -2.8, q: 3.20, type: EqFilterType.peaking),
      ],
    ),
    AutoEqProfile(
      id: 'samsung_buds3_pro_harman',
      headphoneModel: 'Galaxy Buds3 Pro',
      brand: 'Samsung',
      targetCurve: AutoEqTargetCurve.harmanInEar2019,
      source: AutoEqProfileSource.databasePreset,
      preampDb: -2.0,
      parametricBands: [
        ParametricBand(frequency: 120.0, gainDb: -2.2, q: 0.90, type: EqFilterType.peaking),
        ParametricBand(frequency: 2500.0, gainDb: 1.8, q: 1.80, type: EqFilterType.peaking),
        ParametricBand(frequency: 7200.0, gainDb: -2.4, q: 2.80, type: EqFilterType.peaking),
      ],
    ),
    AutoEqProfile(
      id: 'samsung_buds2_harman',
      headphoneModel: 'Galaxy Buds2',
      brand: 'Samsung',
      targetCurve: AutoEqTargetCurve.harmanInEar2019,
      source: AutoEqProfileSource.databasePreset,
      preampDb: -2.2,
      parametricBands: [
        ParametricBand(frequency: 50.0, gainDb: 2.0, q: 0.75, type: EqFilterType.lowshelf),
        ParametricBand(frequency: 260.0, gainDb: -1.8, q: 1.20, type: EqFilterType.peaking),
        ParametricBand(frequency: 6500.0, gainDb: -2.5, q: 2.50, type: EqFilterType.peaking),
      ],
    ),
    // Nothing / OnePlus / Realme / boAt / JBL / Bose
    AutoEqProfile(
      id: 'nothing_ear_harman',
      headphoneModel: 'Ear (2) / Ear (a)',
      brand: 'Nothing',
      targetCurve: AutoEqTargetCurve.harmanInEar2019,
      source: AutoEqProfileSource.databasePreset,
      preampDb: -2.4,
      parametricBands: [
        ParametricBand(frequency: 95.0, gainDb: -2.4, q: 0.85, type: EqFilterType.peaking),
        ParametricBand(frequency: 1900.0, gainDb: 2.1, q: 1.70, type: EqFilterType.peaking),
        ParametricBand(frequency: 5800.0, gainDb: -2.9, q: 2.60, type: EqFilterType.peaking),
      ],
    ),
    AutoEqProfile(
      id: 'oneplus_buds_pro_2_harman',
      headphoneModel: 'Buds Pro 2 / Buds 3',
      brand: 'OnePlus',
      targetCurve: AutoEqTargetCurve.harmanInEar2019,
      source: AutoEqProfileSource.databasePreset,
      preampDb: -2.6,
      parametricBands: [
        ParametricBand(frequency: 80.0, gainDb: -3.2, q: 0.80, type: EqFilterType.peaking),
        ParametricBand(frequency: 1200.0, gainDb: 1.8, q: 1.50, type: EqFilterType.peaking),
        ParametricBand(frequency: 3000.0, gainDb: 2.4, q: 1.90, type: EqFilterType.peaking),
        ParametricBand(frequency: 7400.0, gainDb: -2.6, q: 2.80, type: EqFilterType.peaking),
      ],
    ),
    AutoEqProfile(
      id: 'boat_airdopes_harman',
      headphoneModel: 'Airdopes / Rockerz',
      brand: 'boAt',
      targetCurve: AutoEqTargetCurve.harmanInEar2019,
      source: AutoEqProfileSource.databasePreset,
      preampDb: -2.5,
      parametricBands: [
        ParametricBand(frequency: 90.0, gainDb: -4.2, q: 0.75, type: EqFilterType.peaking),
        ParametricBand(frequency: 400.0, gainDb: 1.6, q: 1.20, type: EqFilterType.peaking),
        ParametricBand(frequency: 2600.0, gainDb: 2.8, q: 1.70, type: EqFilterType.peaking),
        ParametricBand(frequency: 8000.0, gainDb: -1.8, q: 2.20, type: EqFilterType.peaking),
      ],
    ),
    AutoEqProfile(
      id: 'realme_buds_air_harman',
      headphoneModel: 'Buds Air / T300',
      brand: 'Realme',
      targetCurve: AutoEqTargetCurve.harmanInEar2019,
      source: AutoEqProfileSource.databasePreset,
      preampDb: -2.2,
      parametricBands: [
        ParametricBand(frequency: 100.0, gainDb: -2.8, q: 0.85, type: EqFilterType.peaking),
        ParametricBand(frequency: 2400.0, gainDb: 2.2, q: 1.80, type: EqFilterType.peaking),
        ParametricBand(frequency: 6500.0, gainDb: -2.2, q: 2.50, type: EqFilterType.peaking),
      ],
    ),
    AutoEqProfile(
      id: 'jbl_tune_live_harman',
      headphoneModel: 'Tune / Live / Tour',
      brand: 'JBL',
      targetCurve: AutoEqTargetCurve.harmanOverEar2019,
      source: AutoEqProfileSource.databasePreset,
      preampDb: -2.4,
      parametricBands: [
        ParametricBand(frequency: 85.0, gainDb: -3.0, q: 0.80, type: EqFilterType.peaking),
        ParametricBand(frequency: 1400.0, gainDb: 1.8, q: 1.60, type: EqFilterType.peaking),
        ParametricBand(frequency: 3400.0, gainDb: 2.2, q: 2.00, type: EqFilterType.peaking),
        ParametricBand(frequency: 7200.0, gainDb: -2.0, q: 2.40, type: EqFilterType.peaking),
      ],
    ),
    AutoEqProfile(
      id: 'bose_qc_harman',
      headphoneModel: 'QuietComfort / QC45 / Ultra',
      brand: 'Bose',
      targetCurve: AutoEqTargetCurve.harmanOverEar2019,
      source: AutoEqProfileSource.databasePreset,
      preampDb: -2.6,
      parametricBands: [
        ParametricBand(frequency: 110.0, gainDb: -2.5, q: 0.90, type: EqFilterType.peaking),
        ParametricBand(frequency: 2100.0, gainDb: 2.4, q: 1.80, type: EqFilterType.peaking),
        ParametricBand(frequency: 5400.0, gainDb: -2.8, q: 2.50, type: EqFilterType.peaking),
      ],
    ),
    AutoEqProfile(
      id: 'beats_studio_pro_harman',
      headphoneModel: 'Studio Pro / Solo',
      brand: 'Beats',
      targetCurve: AutoEqTargetCurve.harmanOverEar2019,
      source: AutoEqProfileSource.databasePreset,
      preampDb: -2.8,
      parametricBands: [
        ParametricBand(frequency: 90.0, gainDb: -3.2, q: 0.80, type: EqFilterType.peaking),
        ParametricBand(frequency: 2500.0, gainDb: 2.6, q: 1.70, type: EqFilterType.peaking),
        ParametricBand(frequency: 6000.0, gainDb: -2.2, q: 2.30, type: EqFilterType.peaking),
      ],
    ),
    AutoEqProfile(
      id: 'senn_momentum4_harman',
      headphoneModel: 'Momentum 4',
      brand: 'Sennheiser',
      targetCurve: AutoEqTargetCurve.harmanOverEar2019,
      source: AutoEqProfileSource.databasePreset,
      preampDb: -2.5,
      parametricBands: [
        ParametricBand(frequency: 70.0, gainDb: -3.0, q: 0.80, type: EqFilterType.peaking),
        ParametricBand(frequency: 2200.0, gainDb: 2.4, q: 1.80, type: EqFilterType.peaking),
        ParametricBand(frequency: 6400.0, gainDb: -2.0, q: 2.60, type: EqFilterType.peaking),
      ],
    ),
    // Studio / Audiophile
    AutoEqProfile(
      id: 'senn_hd600_harman',
      headphoneModel: 'HD 600',
      brand: 'Sennheiser',
      targetCurve: AutoEqTargetCurve.harmanOverEar2019,
      source: AutoEqProfileSource.databasePreset,
      preampDb: -4.5,
      parametricBands: [
        ParametricBand(frequency: 28.0, gainDb: 5.0, q: 0.70, type: EqFilterType.lowshelf),
        ParametricBand(frequency: 185.0, gainDb: -1.6, q: 1.10, type: EqFilterType.peaking),
        ParametricBand(frequency: 1350.0, gainDb: -1.8, q: 2.20, type: EqFilterType.peaking),
        ParametricBand(frequency: 3300.0, gainDb: -2.3, q: 2.50, type: EqFilterType.peaking),
        ParametricBand(frequency: 5600.0, gainDb: 2.5, q: 3.10, type: EqFilterType.peaking),
      ],
    ),
    AutoEqProfile(
      id: 'senn_hd650_harman',
      headphoneModel: 'HD 650',
      brand: 'Sennheiser',
      targetCurve: AutoEqTargetCurve.harmanOverEar2019,
      source: AutoEqProfileSource.databasePreset,
      preampDb: -4.8,
      parametricBands: [
        ParametricBand(frequency: 25.0, gainDb: 5.5, q: 0.65, type: EqFilterType.lowshelf),
        ParametricBand(frequency: 200.0, gainDb: -2.1, q: 0.90, type: EqFilterType.peaking),
        ParametricBand(frequency: 3100.0, gainDb: -1.9, q: 2.20, type: EqFilterType.peaking),
        ParametricBand(frequency: 5800.0, gainDb: 3.0, q: 2.80, type: EqFilterType.peaking),
      ],
    ),
    AutoEqProfile(
      id: 'beyer_dt770_80_harman',
      headphoneModel: 'DT 770 Pro',
      brand: 'Beyerdynamic',
      targetCurve: AutoEqTargetCurve.harmanOverEar2019,
      source: AutoEqProfileSource.databasePreset,
      preampDb: -3.2,
      parametricBands: [
        ParametricBand(frequency: 120.0, gainDb: -2.8, q: 0.90, type: EqFilterType.peaking),
        ParametricBand(frequency: 3200.0, gainDb: 3.2, q: 2.10, type: EqFilterType.peaking),
        ParametricBand(frequency: 5900.0, gainDb: -6.0, q: 3.50, type: EqFilterType.peaking),
        ParametricBand(frequency: 8500.0, gainDb: -3.8, q: 2.50, type: EqFilterType.peaking),
      ],
    ),
    AutoEqProfile(
      id: 'moondrop_blessing2_harman',
      headphoneModel: 'Blessing 2 / Chu II',
      brand: 'Moondrop',
      targetCurve: AutoEqTargetCurve.harmanInEar2019,
      source: AutoEqProfileSource.databasePreset,
      preampDb: -3.5,
      parametricBands: [
        ParametricBand(frequency: 35.0, gainDb: 3.8, q: 0.70, type: EqFilterType.lowshelf),
        ParametricBand(frequency: 6000.0, gainDb: -2.2, q: 3.00, type: EqFilterType.peaking),
      ],
    ),
    AutoEqProfile(
      id: 'ath_m50x_harman',
      headphoneModel: 'ATH-M50x',
      brand: 'Audio-Technica',
      targetCurve: AutoEqTargetCurve.harmanOverEar2019,
      source: AutoEqProfileSource.databasePreset,
      preampDb: -3.0,
      parametricBands: [
        ParametricBand(frequency: 180.0, gainDb: -3.2, q: 1.10, type: EqFilterType.peaking),
        ParametricBand(frequency: 380.0, gainDb: 1.8, q: 1.50, type: EqFilterType.peaking),
        ParametricBand(frequency: 3400.0, gainDb: 2.5, q: 2.00, type: EqFilterType.peaking),
        ParametricBand(frequency: 9200.0, gainDb: -3.8, q: 3.00, type: EqFilterType.peaking),
      ],
    ),
    AutoEqProfile(
      id: 'generic_bluetooth_clarity',
      headphoneModel: 'Bluetooth Headphones (Balanced Harman)',
      brand: 'Auto-Detected',
      targetCurve: AutoEqTargetCurve.harmanInEar2019,
      source: AutoEqProfileSource.databasePreset,
      preampDb: -1.8,
      parametricBands: [
        ParametricBand(frequency: 75.0, gainDb: -1.8, q: 0.85, type: EqFilterType.peaking),
        ParametricBand(frequency: 2500.0, gainDb: 1.8, q: 1.60, type: EqFilterType.peaking),
        ParametricBand(frequency: 6800.0, gainDb: -1.6, q: 2.40, type: EqFilterType.peaking),
        ParametricBand(frequency: 11000.0, gainDb: 1.4, q: 0.80, type: EqFilterType.highshelf),
      ],
    ),
  ];

  List<AutoEqProfile> get database => List.unmodifiable(_database);

  List<AutoEqProfile> search(String query) {
    if (query.trim().isEmpty) return database;
    final q = query.toLowerCase();
    return _database.where((p) {
      return p.headphoneModel.toLowerCase().contains(q) ||
          p.brand.toLowerCase().contains(q);
    }).toList();
  }

  static bool isSpeakerOrNonHeadphone(String deviceName) {
    final l = deviceName.toLowerCase().trim();
    if (l.isEmpty) return true;
    return l.contains('phone speaker') ||
        l.contains('built-in speaker') ||
        l.contains('system default') ||
        l.contains('android audio') ||
        l.contains('speakers (') ||
        l.contains('hdmi') ||
        l.contains('displayport') ||
        l.contains('nvidia') ||
        l.contains('monitor') ||
        l.contains('tv');
  }

  /// Fuzzy-matches a connected OS/Bluetooth audio device name to the closest AutoEQ profile.
  AutoEqProfile? matchDeviceName(String deviceName, {bool allowGenericBluetoothFallback = false}) {
    if (isSpeakerOrNonHeadphone(deviceName)) return null;
    final cleaned = deviceName
        .toLowerCase()
        .replaceAll(RegExp(r"\b\w+'s\b"), ' ')
        .replaceAll(RegExp(r'\b(headphones|headset|earphones|hands-free|stereo|ag audio|bluetooth|audio|wireless)\b'), ' ')
        .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
        .trim();
    if (cleaned.isEmpty) {
      return allowGenericBluetoothFallback
          ? _database.firstWhere((p) => p.id == 'generic_bluetooth_clarity')
          : null;
    }

    final devTokens = cleaned.split(' ').where((t) => t.length >= 2).toSet();
    AutoEqProfile? best;
    int bestScore = 0;

    for (final p in _database) {
      if (p.id == 'generic_bluetooth_clarity') continue;
      final brandLow = p.brand.toLowerCase();
      final modelLow = p.headphoneModel.toLowerCase();
      final combined = '$brandLow $modelLow'.replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();
      final modelTokens = combined.split(' ').where((t) => t.length >= 2).toSet();

      int score = 0;
      if (cleaned.contains(modelLow.replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim())) {
        score += 100;
      }
      if (cleaned.contains(brandLow)) {
        score += 25;
      }
      for (final tok in devTokens) {
        if (modelTokens.contains(tok)) {
          score += tok.length >= 4 ? 30 : 18;
        }
      }
      // Require strong model match (not just brand alone unless brand-specific family)
      if (score > bestScore && score >= 40) {
        bestScore = score;
        best = p;
      }
    }

    if (best != null) return best;
    if (allowGenericBluetoothFallback) {
      return _database.firstWhere((p) => p.id == 'generic_bluetooth_clarity');
    }
    return null;
  }

  /// Auto-detects the connected headphone/earbud device name from active OS devices and applies
  /// its calibrated AutoEQ curve directly into the Rust DSP engine.
  /// Returns the matched profile if applied, or null if speakers/no match.
  AutoEqProfile? autoDetectAndApply({
    String? activeDeviceName,
    List<String> connectedDeviceNames = const [],
    bool allowGenericFallback = false,
  }) {
    final candidates = <String>[
      if (activeDeviceName != null && activeDeviceName.trim().isNotEmpty) activeDeviceName.trim(),
      ...connectedDeviceNames.where((d) => d.trim().isNotEmpty),
    ];

    for (final name in candidates) {
      if (isSpeakerOrNonHeadphone(name)) continue;
      _lastDetectedDeviceName = name;
      final matched = matchDeviceName(name, allowGenericBluetoothFallback: allowGenericFallback);
      if (matched != null) {
        _activeProfile = matched.copyWith(isEnabled: true);
        _isBypassed = false;
        _lastAppliedViaAutoDetect = true;
        pushToRust();
        _savePersistedProfile();
        notifyListeners();
        return _activeProfile;
      }
    }

    // Switched back to phone/PC speaker: automatically bypass auto-detected headphone EQ so speakers sound clean
    if (_lastAppliedViaAutoDetect && activeDeviceName != null && isSpeakerOrNonHeadphone(activeDeviceName)) {
      _lastDetectedDeviceName = activeDeviceName;
      _isBypassed = true;
      pushToRust();
      notifyListeners();
    }
    return null;
  }

  /// Pushes the active AutoEQ 64-bit parametric biquad filters straight to `rust_core`.
  void pushToRust() {
    if (!RustService.isRustReady || Platform.environment.containsKey('FLUTTER_TEST')) return;
    try {
      if (!isEffectivelyActive || _activeProfile == null) {
        rust_player.setAutoEqBands(
          enabled: false,
          preampDb: 0.0,
          freqs: const [],
          gains: const [],
          qs: const [],
          filterTypes: const [],
        );
        return;
      }
      final prof = _activeProfile!;
      final enabledBands = prof.parametricBands.where((b) => b.isEnabled).toList();
      if (enabledBands.isEmpty) {
        rust_player.setAutoEqBands(
          enabled: false,
          preampDb: 0.0,
          freqs: const [],
          gains: const [],
          qs: const [],
          filterTypes: const [],
        );
        return;
      }
      final preamp = _autoPreampEnabled ? prof.effectivePreampDb : 0.0;
      rust_player.setAutoEqBands(
        enabled: true,
        preampDb: preamp,
        freqs: enabledBands.map((b) => b.frequency).toList(),
        gains: enabledBands.map((b) => b.gainDb).toList(),
        qs: enabledBands.map((b) => b.q).toList(),
        filterTypes: enabledBands.map((b) => _mapFilterType(b.type)).toList(),
      );
    } catch (e) {
      debugPrint('[AutoEQ] pushToRust note: $e');
    }
  }

  int _mapFilterType(EqFilterType t) {
    switch (t) {
      case EqFilterType.lowshelf:
        return 1;
      case EqFilterType.highshelf:
        return 2;
      case EqFilterType.notch:
        return 3;
      case EqFilterType.highpass:
        return 4;
      case EqFilterType.lowpass:
        return 5;
      case EqFilterType.peaking:
      case EqFilterType.bandpass:
        return 0;
    }
  }

  void applyProfile(AutoEqProfile profile) {
    _activeProfile = profile.copyWith(isEnabled: true);
    _isBypassed = false;
    _lastAppliedViaAutoDetect = false;
    pushToRust();
    _savePersistedProfile();
    notifyListeners();
  }

  void clearProfile() {
    _activeProfile = null;
    _isBypassed = false;
    _lastAppliedViaAutoDetect = false;
    pushToRust();
    _savePersistedProfile();
    notifyListeners();
  }

  void toggleAbBypass() {
    _isBypassed = !_isBypassed;
    pushToRust();
    notifyListeners();
  }

  void setAutoPreampEnabled(bool enabled) {
    _autoPreampEnabled = enabled;
    pushToRust();
    notifyListeners();
  }

  void setCustomPreampDb(double db) {
    if (_activeProfile != null) {
      _activeProfile = _activeProfile!.copyWith(preampDb: db);
      pushToRust();
      _savePersistedProfile();
      notifyListeners();
    }
  }

  Future<File> _getStorageFile() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/argon_auto_eq.json');
  }

  Future<void> _savePersistedProfile() async {
    if (Platform.environment.containsKey('FLUTTER_TEST')) return;
    try {
      final file = await _getStorageFile();
      if (_activeProfile != null) {
        await file.writeAsString(jsonEncode(_activeProfile!.toJson()));
      } else {
        if (await file.exists()) {
          await file.delete();
        }
      }
    } catch (_) {}
  }

  Future<void> _loadPersistedProfile() async {
    if (Platform.environment.containsKey('FLUTTER_TEST')) return;
    try {
      final file = await _getStorageFile();
      if (await file.exists()) {
        final content = await file.readAsString();
        final map = jsonDecode(content) as Map<String, dynamic>;
        _activeProfile = AutoEqProfile.fromJson(map);
        pushToRust();
        notifyListeners();
      } else if (AppSettings().autoEqAutoDetect) {
        // Defer auto-detect until PlayerController enumerates devices
      }
    } catch (_) {}
  }
}
