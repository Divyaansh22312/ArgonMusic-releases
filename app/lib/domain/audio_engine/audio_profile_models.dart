/// Output device classification for automatic profile switching
enum AudioDeviceTrigger {
  any('Any Device'),
  usbDac('USB DAC / High-Res Audio'),
  wiredHeadphones('Wired Headphones (3.5mm)'),
  bluetooth('Bluetooth Device'),
  speakers('Speakers / Line Out');

  final String label;
  const AudioDeviceTrigger(this.label);
}

/// A comprehensive audio preset encompassing EQ, AutoEQ, Spatial, Upsampling, Loudness, and Volume Limits
class AudioProfile {
  final String id;
  final String name;
  final bool isBuiltIn;
  final AudioDeviceTrigger deviceTrigger;
  final String? bluetoothDeviceName;
  final List<double> eqGains; // 7-band standard gains (-12.0 to +12.0 dB)
  final String? autoEqProfileId;
  final bool spatialAudioEnabled;
  final String spatialMode; // 'binaural', 'surround', 'stereo_wide', 'speaker'
  final double spatialWidth; // 1.0 = normal, 1.35 = wide, 2.0 = max
  final bool crossfeedEnabled;
  final bool upsamplingEnabled;
  final int upsamplingTargetRate; // 96000, 176400, 192000
  final bool effectsChainEnabled;
  final String? effectsPreset;
  final bool loudnessEnabled;
  final double targetLufs; // Default -14.0 LUFS
  final double volumeLimitDb; // 0.0 dB (max), -3.0 dB, -6.0 dB protection

  const AudioProfile({
    required this.id,
    required this.name,
    this.isBuiltIn = false,
    this.deviceTrigger = AudioDeviceTrigger.any,
    this.bluetoothDeviceName,
    this.eqGains = const [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0],
    this.autoEqProfileId,
    this.spatialAudioEnabled = false,
    this.spatialMode = 'binaural',
    this.spatialWidth = 1.35,
    this.crossfeedEnabled = false,
    this.upsamplingEnabled = false,
    this.upsamplingTargetRate = 96000,
    this.effectsChainEnabled = false,
    this.effectsPreset,
    this.loudnessEnabled = false,
    this.targetLufs = -14.0,
    this.volumeLimitDb = 0.0,
  });

  /// 5 Built-in Reference Profiles
  static const AudioProfile flat = AudioProfile(
    id: 'built_in_flat',
    name: 'Reference Flat',
    isBuiltIn: true,
    deviceTrigger: AudioDeviceTrigger.any,
    eqGains: [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0],
    spatialAudioEnabled: false,
    upsamplingEnabled: false,
    loudnessEnabled: false,
  );

  static const AudioProfile bassBoost = AudioProfile(
    id: 'built_in_bass_boost',
    name: 'Bass Impact',
    isBuiltIn: true,
    deviceTrigger: AudioDeviceTrigger.any,
    eqGains: [5.0, 3.2, 1.0, 0.0, 0.0, 0.0, 0.5],
    spatialAudioEnabled: false,
    volumeLimitDb: -0.5,
  );

  static const AudioProfile vocalEnhance = AudioProfile(
    id: 'built_in_vocal',
    name: 'Vocal Presence',
    isBuiltIn: true,
    deviceTrigger: AudioDeviceTrigger.any,
    eqGains: [-1.5, -0.5, 1.2, 2.8, 3.2, 1.0, 0.0],
    spatialAudioEnabled: false,
  );

  static const AudioProfile nightListening = AudioProfile(
    id: 'built_in_night',
    name: 'Night Listening',
    isBuiltIn: true,
    deviceTrigger: AudioDeviceTrigger.speakers,
    eqGains: [-2.0, -1.0, 0.0, 0.5, 0.0, -2.5, -4.0],
    spatialAudioEnabled: true,
    spatialMode: 'binaural',
    loudnessEnabled: true,
    targetLufs: -18.0,
    volumeLimitDb: -3.0,
  );

  static const AudioProfile brightAiry = AudioProfile(
    id: 'built_in_bright',
    name: 'Bright & Airy',
    isBuiltIn: true,
    deviceTrigger: AudioDeviceTrigger.wiredHeadphones,
    eqGains: [-0.5, 0.0, 0.0, 0.5, 1.5, 3.5, 4.5],
    spatialAudioEnabled: true,
    spatialMode: 'stereo_wide',
    spatialWidth: 1.45,
  );

  static List<AudioProfile> get defaultProfiles => [
        flat,
        bassBoost,
        vocalEnhance,
        nightListening,
        brightAiry,
      ];

  AudioProfile copyWith({
    String? id,
    String? name,
    bool? isBuiltIn,
    AudioDeviceTrigger? deviceTrigger,
    String? bluetoothDeviceName,
    List<double>? eqGains,
    String? autoEqProfileId,
    bool? spatialAudioEnabled,
    String? spatialMode,
    double? spatialWidth,
    bool? crossfeedEnabled,
    bool? upsamplingEnabled,
    int? upsamplingTargetRate,
    bool? effectsChainEnabled,
    String? effectsPreset,
    bool? loudnessEnabled,
    double? targetLufs,
    double? volumeLimitDb,
  }) {
    return AudioProfile(
      id: id ?? this.id,
      name: name ?? this.name,
      isBuiltIn: isBuiltIn ?? this.isBuiltIn,
      deviceTrigger: deviceTrigger ?? this.deviceTrigger,
      bluetoothDeviceName: bluetoothDeviceName ?? this.bluetoothDeviceName,
      eqGains: eqGains ?? this.eqGains,
      autoEqProfileId: autoEqProfileId ?? this.autoEqProfileId,
      spatialAudioEnabled: spatialAudioEnabled ?? this.spatialAudioEnabled,
      spatialMode: spatialMode ?? this.spatialMode,
      spatialWidth: spatialWidth ?? this.spatialWidth,
      crossfeedEnabled: crossfeedEnabled ?? this.crossfeedEnabled,
      upsamplingEnabled: upsamplingEnabled ?? this.upsamplingEnabled,
      upsamplingTargetRate: upsamplingTargetRate ?? this.upsamplingTargetRate,
      effectsChainEnabled: effectsChainEnabled ?? this.effectsChainEnabled,
      effectsPreset: effectsPreset ?? this.effectsPreset,
      loudnessEnabled: loudnessEnabled ?? this.loudnessEnabled,
      targetLufs: targetLufs ?? this.targetLufs,
      volumeLimitDb: volumeLimitDb ?? this.volumeLimitDb,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'isBuiltIn': isBuiltIn,
        'deviceTrigger': deviceTrigger.name,
        'bluetoothDeviceName': bluetoothDeviceName,
        'eqGains': eqGains,
        'autoEqProfileId': autoEqProfileId,
        'spatialAudioEnabled': spatialAudioEnabled,
        'spatialMode': spatialMode,
        'spatialWidth': spatialWidth,
        'crossfeedEnabled': crossfeedEnabled,
        'upsamplingEnabled': upsamplingEnabled,
        'upsamplingTargetRate': upsamplingTargetRate,
        'effectsChainEnabled': effectsChainEnabled,
        'effectsPreset': effectsPreset,
        'loudnessEnabled': loudnessEnabled,
        'targetLufs': targetLufs,
        'volumeLimitDb': volumeLimitDb,
      };

  factory AudioProfile.fromJson(Map<String, dynamic> json) {
    return AudioProfile(
      id: json['id'] as String,
      name: json['name'] as String,
      isBuiltIn: json['isBuiltIn'] as bool? ?? false,
      deviceTrigger: AudioDeviceTrigger.values.firstWhere(
        (e) => e.name == json['deviceTrigger'],
        orElse: () => AudioDeviceTrigger.any,
      ),
      bluetoothDeviceName: json['bluetoothDeviceName'] as String?,
      eqGains: (json['eqGains'] as List<dynamic>?)
              ?.map((e) => (e as num).toDouble())
              .toList() ??
          const [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0],
      autoEqProfileId: json['autoEqProfileId'] as String?,
      spatialAudioEnabled: json['spatialAudioEnabled'] as bool? ?? false,
      spatialMode: json['spatialMode'] as String? ?? 'binaural',
      spatialWidth: (json['spatialWidth'] as num?)?.toDouble() ?? 1.35,
      crossfeedEnabled: json['crossfeedEnabled'] as bool? ?? false,
      upsamplingEnabled: json['upsamplingEnabled'] as bool? ?? false,
      upsamplingTargetRate: json['upsamplingTargetRate'] as int? ?? 96000,
      effectsChainEnabled: json['effectsChainEnabled'] as bool? ?? false,
      effectsPreset: json['effectsPreset'] as String?,
      loudnessEnabled: json['loudnessEnabled'] as bool? ?? false,
      targetLufs: (json['targetLufs'] as num?)?.toDouble() ?? -14.0,
      volumeLimitDb: (json['volumeLimitDb'] as num?)?.toDouble() ?? 0.0,
    );
  }
}
