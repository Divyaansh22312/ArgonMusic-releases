/// Types of audio effect stages available in the DSP rack
enum EffectType {
  parametricEq('Parametric Equalizer', 'Multi-band surgical biquad filtering'),
  graphicEq('10-Band Graphic EQ', 'Fixed-frequency octave band adjustments'),
  compressor('Dynamic Range Compressor', 'Smooths dynamic peaks and raises soft details'),
  limiter('True-Peak Limiter', 'Guarantees zero digital clipping and inter-sample peaks'),
  reverb('Studio Reverb', 'Algorithmic room and hall acoustic space simulator'),
  bassEnhancer('Bass & Harmonic Enhancer', 'Psychoacoustic sub-harmonic bass generator'),
  stereoWidth('Stereo Width & Balance', 'Mid/Side soundstage expansion and stereo positioning'),
  headphoneCrossfeed('Bauer Headphone Crossfeed', 'Natural loudspeaker cross-ear acoustic blending for headphones'),
  convolutionIr('Impulse Response (IR) Convolution', 'True acoustic space simulation via FIR convolution'),
  vst3Plugin('VST3 Plugin Host (Windows)', 'Out-of-process isolated VST3 plugin container');

  final String title;
  final String description;
  const EffectType(this.title, this.description);
}

/// A single DSP effect module in the processing chain
class EffectStage {
  final String id;
  final EffectType type;
  final String name;
  final bool isBypassed;
  final double estimatedCpuPercent;
  final Map<String, double> parameters;
  final String? irFilePath;
  final String? vst3PluginPath;
  final bool isVst3Crashed;
  final int latencySamples;

  const EffectStage({
    required this.id,
    required this.type,
    required this.name,
    this.isBypassed = false,
    this.estimatedCpuPercent = 0.4,
    this.parameters = const {},
    this.irFilePath,
    this.vst3PluginPath,
    this.isVst3Crashed = false,
    this.latencySamples = 0,
  });

  EffectStage copyWith({
    String? id,
    EffectType? type,
    String? name,
    bool? isBypassed,
    double? estimatedCpuPercent,
    Map<String, double>? parameters,
    String? irFilePath,
    String? vst3PluginPath,
    bool? isVst3Crashed,
    int? latencySamples,
  }) {
    return EffectStage(
      id: id ?? this.id,
      type: type ?? this.type,
      name: name ?? this.name,
      isBypassed: isBypassed ?? this.isBypassed,
      estimatedCpuPercent: estimatedCpuPercent ?? this.estimatedCpuPercent,
      parameters: parameters ?? this.parameters,
      irFilePath: irFilePath ?? this.irFilePath,
      vst3PluginPath: vst3PluginPath ?? this.vst3PluginPath,
      isVst3Crashed: isVst3Crashed ?? this.isVst3Crashed,
      latencySamples: latencySamples ?? this.latencySamples,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'type': type.name,
        'name': name,
        'isBypassed': isBypassed,
        'estimatedCpuPercent': estimatedCpuPercent,
        'parameters': parameters,
        'irFilePath': irFilePath,
        'vst3PluginPath': vst3PluginPath,
        'isVst3Crashed': isVst3Crashed,
        'latencySamples': latencySamples,
      };

  factory EffectStage.fromJson(Map<String, dynamic> json) {
    return EffectStage(
      id: json['id'] as String,
      type: EffectType.values.firstWhere(
        (e) => e.name == json['type'],
        orElse: () => EffectType.parametricEq,
      ),
      name: json['name'] as String,
      isBypassed: json['isBypassed'] as bool? ?? false,
      estimatedCpuPercent: (json['estimatedCpuPercent'] as num?)?.toDouble() ?? 0.4,
      parameters: (json['parameters'] as Map<String, dynamic>?)?.map(
            (k, v) => MapEntry(k, (v as num).toDouble()),
          ) ??
          {},
      irFilePath: json['irFilePath'] as String?,
      vst3PluginPath: json['vst3PluginPath'] as String?,
      isVst3Crashed: json['isVst3Crashed'] as bool? ?? false,
      latencySamples: json['latencySamples'] as int? ?? 0,
    );
  }
}
