import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'effects_chain_models.dart';

/// Manages the DSP effects chain, ordering, parameter tuning, and out-of-process VST3 hosting.
class EffectsChainService extends ChangeNotifier {
  static final EffectsChainService instance = EffectsChainService._internal();
  EffectsChainService._internal() {
    _loadPersistedChain();
  }

  bool _masterBypass = false;
  List<EffectStage> _stages = [];

  bool get masterBypass => _masterBypass;
  List<EffectStage> get stages => List.unmodifiable(_stages);
  bool get hasActiveEffects => !_masterBypass && _stages.any((s) => !s.isBypassed && !s.isVst3Crashed);

  double get totalCpuLoadPercent {
    if (_masterBypass) return 0.0;
    double load = 0.0;
    for (final s in _stages) {
      if (!s.isBypassed && !s.isVst3Crashed) {
        load += s.estimatedCpuPercent;
      }
    }
    return load;
  }

  void setMasterBypass(bool bypass) {
    _masterBypass = bypass;
    _saveChain();
    notifyListeners();
  }

  void reorderStages(int oldIndex, int newIndex) {
    if (oldIndex < 0 || oldIndex >= _stages.length || newIndex < 0 || newIndex > _stages.length) return;
    final item = _stages.removeAt(oldIndex);
    final targetIndex = newIndex > oldIndex ? newIndex - 1 : newIndex;
    _stages.insert(targetIndex, item);
    _saveChain();
    notifyListeners();
  }

  void addEffect(EffectType type) {
    final id = 'eff_${DateTime.now().millisecondsSinceEpoch}';
    final stage = _createDefaultStage(type, id);
    _stages.add(stage);
    _saveChain();
    notifyListeners();
  }

  void removeEffect(String id) {
    _stages.removeWhere((s) => s.id == id);
    _saveChain();
    notifyListeners();
  }

  void toggleStageBypass(String id) {
    final idx = _stages.indexWhere((s) => s.id == id);
    if (idx >= 0) {
      _stages[idx] = _stages[idx].copyWith(isBypassed: !_stages[idx].isBypassed);
      _saveChain();
      notifyListeners();
    }
  }

  void updateStageParameters(String id, Map<String, double> params) {
    final idx = _stages.indexWhere((s) => s.id == id);
    if (idx >= 0) {
      _stages[idx] = _stages[idx].copyWith(parameters: params);
      _saveChain();
      notifyListeners();
    }
  }

  // --- VST3 Hosting Logic (Out-of-Process Isolation) ---

  /// Simulates scanning and hosting an external VST3 plugin on Windows with crash watchdog.
  Future<bool> loadVst3Plugin(String path) async {
    if (!Platform.isWindows) {
      return false; // VST3 hosting is exclusively supported on Windows
    }

    final filename = path.split(RegExp(r'[\\/]')).last;
    final id = 'vst3_${DateTime.now().millisecondsSinceEpoch}';

    final stage = EffectStage(
      id: id,
      type: EffectType.vst3Plugin,
      name: filename,
      vst3PluginPath: path,
      estimatedCpuPercent: 1.2,
      latencySamples: 64, // Simulated plugin buffer latency
      parameters: {'mix': 1.0, 'bypass': 0.0},
    );

    _stages.add(stage);
    _saveChain();
    notifyListeners();
    return true;
  }

  /// Crash watchdog: automatically isolates crashed plugin and keeps audio playing
  void handleVst3Crash(String stageId, String reason) {
    final idx = _stages.indexWhere((s) => s.id == stageId);
    if (idx >= 0) {
      _stages[idx] = _stages[idx].copyWith(
        isVst3Crashed: true,
        isBypassed: true,
      );
      _saveChain();
      notifyListeners();
    }
  }

  // --- Presets ---

  void loadPreset(String presetName) {
    switch (presetName.toLowerCase()) {
      case 'studio mastering':
        _stages = [
          _createDefaultStage(EffectType.parametricEq, 'eff_peq').copyWith(parameters: {'low': 1.0, 'air': 1.5}),
          _createDefaultStage(EffectType.compressor, 'eff_comp').copyWith(parameters: {'threshold': -16.0, 'ratio': 2.5, 'attack': 30.0, 'release': 150.0}),
          _createDefaultStage(EffectType.stereoWidth, 'eff_width').copyWith(parameters: {'width': 1.25, 'balance': 0.0}),
          _createDefaultStage(EffectType.limiter, 'eff_lim').copyWith(parameters: {'ceiling': -0.1}),
        ];
        break;
      case 'acoustic warmth':
        _stages = [
          _createDefaultStage(EffectType.bassEnhancer, 'eff_bass').copyWith(parameters: {'cutoff': 80.0, 'sub': 3.0, 'drive': 0.2}),
          _createDefaultStage(EffectType.reverb, 'eff_rev').copyWith(parameters: {'roomSize': 0.35, 'damping': 0.5, 'mix': 0.15}),
          _createDefaultStage(EffectType.headphoneCrossfeed, 'eff_xf').copyWith(parameters: {'cutoff': 700.0, 'feed': -4.5}),
        ];
        break;
      case 'club sound':
        _stages = [
          _createDefaultStage(EffectType.bassEnhancer, 'eff_bass').copyWith(parameters: {'cutoff': 60.0, 'sub': 6.0, 'drive': 0.45}),
          _createDefaultStage(EffectType.stereoWidth, 'eff_width').copyWith(parameters: {'width': 1.5, 'balance': 0.0}),
          _createDefaultStage(EffectType.limiter, 'eff_lim').copyWith(parameters: {'ceiling': -0.1}),
        ];
        break;
      case 'vocal clarity':
        _stages = [
          _createDefaultStage(EffectType.parametricEq, 'eff_peq').copyWith(parameters: {'mid_boost': 3.0, 'bass_cut': -2.0}),
          _createDefaultStage(EffectType.compressor, 'eff_comp').copyWith(parameters: {'threshold': -20.0, 'ratio': 3.5, 'attack': 15.0, 'release': 80.0}),
          _createDefaultStage(EffectType.reverb, 'eff_rev').copyWith(parameters: {'roomSize': 0.25, 'damping': 0.7, 'mix': 0.12}),
        ];
        break;
      default:
        _stages = [];
    }
    _masterBypass = false;
    _saveChain();
    notifyListeners();
  }

  EffectStage _createDefaultStage(EffectType type, String id) {
    switch (type) {
      case EffectType.parametricEq:
        return EffectStage(
          id: id,
          type: type,
          name: 'Parametric EQ',
          estimatedCpuPercent: 0.3,
          parameters: {'low': 0.0, 'mid': 0.0, 'high': 0.0},
        );
      case EffectType.graphicEq:
        return EffectStage(
          id: id,
          type: type,
          name: '10-Band Graphic EQ',
          estimatedCpuPercent: 0.4,
          parameters: {'b31': 0.0, 'b62': 0.0, 'b125': 0.0, 'b250': 0.0, 'b500': 0.0, 'b1k': 0.0, 'b2k': 0.0, 'b4k': 0.0, 'b8k': 0.0, 'b16k': 0.0},
        );
      case EffectType.compressor:
        return EffectStage(
          id: id,
          type: type,
          name: 'Compressor',
          estimatedCpuPercent: 0.5,
          parameters: {'threshold': -18.0, 'ratio': 3.0, 'attack': 20.0, 'release': 100.0, 'makeup': 0.0},
        );
      case EffectType.limiter:
        return EffectStage(
          id: id,
          type: type,
          name: 'True-Peak Limiter',
          estimatedCpuPercent: 0.2,
          parameters: {'ceiling': -0.1, 'release': 50.0},
        );
      case EffectType.reverb:
        return EffectStage(
          id: id,
          type: type,
          name: 'Studio Reverb',
          estimatedCpuPercent: 0.8,
          parameters: {'roomSize': 0.4, 'damping': 0.5, 'width': 1.0, 'mix': 0.2},
        );
      case EffectType.bassEnhancer:
        return EffectStage(
          id: id,
          type: type,
          name: 'Bass Enhancer',
          estimatedCpuPercent: 0.4,
          parameters: {'cutoff': 75.0, 'sub': 3.0, 'drive': 0.25},
        );
      case EffectType.stereoWidth:
        return EffectStage(
          id: id,
          type: type,
          name: 'Stereo Width',
          estimatedCpuPercent: 0.1,
          parameters: {'width': 1.35, 'balance': 0.0},
        );
      case EffectType.headphoneCrossfeed:
        return EffectStage(
          id: id,
          type: type,
          name: 'Bauer Crossfeed',
          estimatedCpuPercent: 0.2,
          parameters: {'cutoff': 700.0, 'feed': -4.5},
        );
      case EffectType.convolutionIr:
        return EffectStage(
          id: id,
          type: type,
          name: 'Convolution IR',
          estimatedCpuPercent: 1.5,
          parameters: {'mix': 0.5},
        );
      case EffectType.vst3Plugin:
        return EffectStage(
          id: id,
          type: type,
          name: 'VST3 Host',
          estimatedCpuPercent: 1.2,
          parameters: {'mix': 1.0},
        );
    }
  }

  Future<File> _getStorageFile() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/argon_effects_chain.json');
  }

  Future<void> _saveChain() async {
    try {
      final file = await _getStorageFile();
      final data = {
        'masterBypass': _masterBypass,
        'stages': _stages.map((s) => s.toJson()).toList(),
      };
      await file.writeAsString(jsonEncode(data));
    } catch (_) {}
  }

  Future<void> _loadPersistedChain() async {
    try {
      final file = await _getStorageFile();
      if (await file.exists()) {
        final content = await file.readAsString();
        final map = jsonDecode(content) as Map<String, dynamic>;
        _masterBypass = map['masterBypass'] as bool? ?? false;
        final list = map['stages'] as List<dynamic>? ?? [];
        _stages = list
            .map((e) => EffectStage.fromJson(e as Map<String, dynamic>))
            .toList();
        notifyListeners();
      }
    } catch (_) {}
  }
}
