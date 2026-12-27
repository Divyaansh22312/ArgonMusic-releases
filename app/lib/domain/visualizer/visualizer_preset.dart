import 'dart:convert';
import 'package:flutter/material.dart';

enum VisualizerStyle {
  bars,
  ring,
  terrain,
  wave,
  particles,
  oscilloscope,
  waterfall,
}

/// Fully customizable Visualizer Theme Preset model with JSON serialization.
class VisualizerPreset {
  final String id;
  final String name;
  final String description;
  final VisualizerStyle style;
  final List<Color> gradientColors;
  final Color glowColor;
  final Color peakCapColor;
  final Color particleColor;
  final double sensitivity; // 0.5 to 2.5
  final double smoothing; // 0.05 to 0.7 (decay rate)
  final double attackSpeed; // 0.5 to 1.0 (attack rate)
  final int barCount; // 16 to 128
  final double barSpacingRatio; // 0.1 to 0.5
  final bool showPeakCaps;
  final bool enableParticles;
  final int particleCount; // 20 to 200
  final double particleSpeed; // 0.5 to 3.0
  final double beatPulseIntensity; // 0.0 to 1.0
  final bool backgroundPulse;
  final double cameraPitch; // 0.1 to 1.0 (perspective tilt)
  final bool wireframeOnly;
  final bool isBuiltIn;

  const VisualizerPreset({
    required this.id,
    required this.name,
    required this.description,
    required this.style,
    required this.gradientColors,
    required this.glowColor,
    required this.peakCapColor,
    required this.particleColor,
    this.sensitivity = 1.0,
    this.smoothing = 0.22,
    this.attackSpeed = 0.85,
    this.barCount = 48,
    this.barSpacingRatio = 0.25,
    this.showPeakCaps = true,
    this.enableParticles = true,
    this.particleCount = 80,
    this.particleSpeed = 1.0,
    this.beatPulseIntensity = 0.6,
    this.backgroundPulse = true,
    this.cameraPitch = 0.45,
    this.wireframeOnly = false,
    this.isBuiltIn = false,
  });

  VisualizerPreset copyWith({
    String? id,
    String? name,
    String? description,
    VisualizerStyle? style,
    List<Color>? gradientColors,
    Color? glowColor,
    Color? peakCapColor,
    Color? particleColor,
    double? sensitivity,
    double? smoothing,
    double? attackSpeed,
    int? barCount,
    double? barSpacingRatio,
    bool? showPeakCaps,
    bool? enableParticles,
    int? particleCount,
    double? particleSpeed,
    double? beatPulseIntensity,
    bool? backgroundPulse,
    double? cameraPitch,
    bool? wireframeOnly,
    bool? isBuiltIn,
  }) {
    return VisualizerPreset(
      id: id ?? this.id,
      name: name ?? this.name,
      description: description ?? this.description,
      style: style ?? this.style,
      gradientColors: gradientColors ?? this.gradientColors,
      glowColor: glowColor ?? this.glowColor,
      peakCapColor: peakCapColor ?? this.peakCapColor,
      particleColor: particleColor ?? this.particleColor,
      sensitivity: sensitivity ?? this.sensitivity,
      smoothing: smoothing ?? this.smoothing,
      attackSpeed: attackSpeed ?? this.attackSpeed,
      barCount: barCount ?? this.barCount,
      barSpacingRatio: barSpacingRatio ?? this.barSpacingRatio,
      showPeakCaps: showPeakCaps ?? this.showPeakCaps,
      enableParticles: enableParticles ?? this.enableParticles,
      particleCount: particleCount ?? this.particleCount,
      particleSpeed: particleSpeed ?? this.particleSpeed,
      beatPulseIntensity: beatPulseIntensity ?? this.beatPulseIntensity,
      backgroundPulse: backgroundPulse ?? this.backgroundPulse,
      cameraPitch: cameraPitch ?? this.cameraPitch,
      wireframeOnly: wireframeOnly ?? this.wireframeOnly,
      isBuiltIn: isBuiltIn ?? this.isBuiltIn,
    );
  }

  static String _colorToHex(Color color) {
    return '#${color.value.toRadixString(16).padLeft(8, '0').toUpperCase()}';
  }

  static Color _hexToColor(String hex, Color fallback) {
    final clean = hex.replaceAll('#', '').trim();
    if (clean.length == 6) {
      final val = int.tryParse('FF$clean', radix: 16);
      return val != null ? Color(val) : fallback;
    } else if (clean.length == 8) {
      final val = int.tryParse(clean, radix: 16);
      return val != null ? Color(val) : fallback;
    }
    return fallback;
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'description': description,
      'style': style.name,
      'gradientColors': gradientColors.map(_colorToHex).toList(),
      'glowColor': _colorToHex(glowColor),
      'peakCapColor': _colorToHex(peakCapColor),
      'particleColor': _colorToHex(particleColor),
      'sensitivity': sensitivity,
      'smoothing': smoothing,
      'attackSpeed': attackSpeed,
      'barCount': barCount,
      'barSpacingRatio': barSpacingRatio,
      'showPeakCaps': showPeakCaps,
      'enableParticles': enableParticles,
      'particleCount': particleCount,
      'particleSpeed': particleSpeed,
      'beatPulseIntensity': beatPulseIntensity,
      'backgroundPulse': backgroundPulse,
      'cameraPitch': cameraPitch,
      'wireframeOnly': wireframeOnly,
      'isBuiltIn': isBuiltIn,
    };
  }

  factory VisualizerPreset.fromJson(Map<String, dynamic> json) {
    VisualizerStyle parsedStyle = VisualizerStyle.bars;
    final styleStr = json['style']?.toString().toLowerCase();
    if (styleStr == 'ring') parsedStyle = VisualizerStyle.ring;
    if (styleStr == 'terrain') parsedStyle = VisualizerStyle.terrain;
    if (styleStr == 'wave') parsedStyle = VisualizerStyle.wave;
    if (styleStr == 'particles') parsedStyle = VisualizerStyle.particles;
    if (styleStr == 'oscilloscope') parsedStyle = VisualizerStyle.oscilloscope;
    if (styleStr == 'waterfall') parsedStyle = VisualizerStyle.waterfall;

    final rawColors = json['gradientColors'] as List<dynamic>?;
    final gradientColors = rawColors != null && rawColors.isNotEmpty
        ? rawColors.map((c) => _hexToColor(c.toString(), const Color(0xFF00F0FF))).toList()
        : [const Color(0xFFFF007F), const Color(0xFF00F0FF)];

    return VisualizerPreset(
      id: json['id'] as String? ?? 'custom_${DateTime.now().millisecondsSinceEpoch}',
      name: json['name'] as String? ?? 'Custom Preset',
      description: json['description'] as String? ?? '',
      style: parsedStyle,
      gradientColors: gradientColors,
      glowColor: _hexToColor(json['glowColor']?.toString() ?? '', gradientColors.first),
      peakCapColor: _hexToColor(json['peakCapColor']?.toString() ?? '', Colors.white),
      particleColor: _hexToColor(json['particleColor']?.toString() ?? '', gradientColors.last),
      sensitivity: (json['sensitivity'] as num?)?.toDouble() ?? 1.0,
      smoothing: (json['smoothing'] as num?)?.toDouble() ?? 0.22,
      attackSpeed: (json['attackSpeed'] as num?)?.toDouble() ?? 0.85,
      barCount: (json['barCount'] as num?)?.toInt() ?? 48,
      barSpacingRatio: (json['barSpacingRatio'] as num?)?.toDouble() ?? 0.25,
      showPeakCaps: json['showPeakCaps'] as bool? ?? true,
      enableParticles: json['enableParticles'] as bool? ?? true,
      particleCount: (json['particleCount'] as num?)?.toInt() ?? 80,
      particleSpeed: (json['particleSpeed'] as num?)?.toDouble() ?? 1.0,
      beatPulseIntensity: (json['beatPulseIntensity'] as num?)?.toDouble() ?? 0.6,
      backgroundPulse: json['backgroundPulse'] as bool? ?? true,
      cameraPitch: (json['cameraPitch'] as num?)?.toDouble() ?? 0.45,
      wireframeOnly: json['wireframeOnly'] as bool? ?? false,
      isBuiltIn: json['isBuiltIn'] as bool? ?? false,
    );
  }

  String encodeJson() => const JsonEncoder.withIndent('  ').convert(toJson());
  String toJsonString() => encodeJson();

  static VisualizerPreset? decodeJson(String jsonStr) {
    try {
      final map = jsonDecode(jsonStr);
      if (map is Map<String, dynamic>) {
        return VisualizerPreset.fromJson(map);
      }
    } catch (_) {}
    return null;
  }
  static VisualizerPreset? fromJsonString(String jsonStr) => decodeJson(jsonStr);

  // Built-in Presets
  static const VisualizerPreset neonHorizon = VisualizerPreset(
    id: 'neon_horizon',
    name: 'Neon Horizon',
    description: 'Retro synthwave sunset wireframe grid with neon magenta and cyan accents',
    style: VisualizerStyle.terrain,
    gradientColors: [
      Color(0xFFFF007F), // Neon Magenta
      Color(0xFF7928CA), // Electric Purple
      Color(0xFF00F0FF), // Cyber Cyan
    ],
    glowColor: Color(0xFFFF007F),
    peakCapColor: Color(0xFF00F0FF),
    particleColor: Color(0xFF00F0FF),
    sensitivity: 1.15,
    smoothing: 0.20,
    attackSpeed: 0.88,
    barCount: 48,
    particleCount: 90,
    cameraPitch: 0.52,
    beatPulseIntensity: 0.7,
    isBuiltIn: true,
  );

  static const VisualizerPreset cyberpunk2077 = VisualizerPreset(
    id: 'cyberpunk_2077',
    name: 'Cyberpunk 2077',
    description: 'High-contrast yellow and cyan pulse columns with sharp peak caps',
    style: VisualizerStyle.bars,
    gradientColors: [
      Color(0xFFFCEE09), // Cyberpunk Yellow
      Color(0xFF00F0FF), // Electric Cyan
      Color(0xFFFF0055), // Crimson Red
    ],
    glowColor: Color(0xFFFCEE09),
    peakCapColor: Color(0xFFFFFFFF),
    particleColor: Color(0xFFFCEE09),
    sensitivity: 1.1,
    smoothing: 0.18,
    attackSpeed: 0.90,
    barCount: 52,
    barSpacingRatio: 0.22,
    particleCount: 70,
    cameraPitch: 0.40,
    beatPulseIntensity: 0.65,
    isBuiltIn: true,
  );

  static const VisualizerPreset solarFlare = VisualizerPreset(
    id: 'solar_flare',
    name: 'Solar Flare',
    description: 'Radiant golden coronal ring bursting with solar heat and explosive beats',
    style: VisualizerStyle.ring,
    gradientColors: [
      Color(0xFFFF3300), // Fiery Red
      Color(0xFFFF9900), // Amber Gold
      Color(0xFFFFDD00), // Bright Corona
      Color(0xFFFFF8E7), // Core White
    ],
    glowColor: Color(0xFFFF9900),
    peakCapColor: Color(0xFFFFF8E7),
    particleColor: Color(0xFFFFDD00),
    sensitivity: 1.2,
    smoothing: 0.24,
    attackSpeed: 0.86,
    barCount: 64,
    particleCount: 110,
    particleSpeed: 1.3,
    beatPulseIntensity: 0.85,
    isBuiltIn: true,
  );

  static const VisualizerPreset midnightAurora = VisualizerPreset(
    id: 'midnight_aurora',
    name: 'Midnight Aurora',
    description: 'Ethereal northern lights flowing over dark midnight terrain',
    style: VisualizerStyle.terrain,
    gradientColors: [
      Color(0xFF00FFA3), // Aurora Green
      Color(0xFF00B4D8), // Oceanic Teal
      Color(0xFF1B263B), // Midnight Blue
    ],
    glowColor: Color(0xFF00FFA3),
    peakCapColor: Color(0xFF00FFA3),
    particleColor: Color(0xFF00FFA3),
    sensitivity: 1.0,
    smoothing: 0.28,
    attackSpeed: 0.82,
    barCount: 44,
    particleCount: 80,
    cameraPitch: 0.48,
    beatPulseIntensity: 0.55,
    isBuiltIn: true,
  );

  static const VisualizerPreset oceanAbyss = VisualizerPreset(
    id: 'ocean_abyss',
    name: 'Ocean Abyss',
    description: 'Deep circular bioluminescent currents with oceanic ripples',
    style: VisualizerStyle.ring,
    gradientColors: [
      Color(0xFF03045E), // Abyssal Navy
      Color(0xFF0077B6), // Deep Azure
      Color(0xFF48CAE4), // Electric Cyan
      Color(0xFF90E0EF), // Bioluminescent Glow
    ],
    glowColor: Color(0xFF48CAE4),
    peakCapColor: Color(0xFF90E0EF),
    particleColor: Color(0xFF48CAE4),
    sensitivity: 1.05,
    smoothing: 0.25,
    attackSpeed: 0.84,
    barCount: 56,
    particleCount: 65,
    beatPulseIntensity: 0.6,
    isBuiltIn: true,
  );

  static const VisualizerPreset monochromeMinimal = VisualizerPreset(
    id: 'monochrome_minimal',
    name: 'Minimalist Ink',
    description: 'Clean architectural grayscale spectrum for distraction-free studio monitoring',
    style: VisualizerStyle.bars,
    gradientColors: [
      Color(0xFFFFFFFF), // Pure White
      Color(0xFFAAAAAA), // Silver
      Color(0xFF444444), // Slate
    ],
    glowColor: Color(0xFFFFFFFF),
    peakCapColor: Color(0xFFFFFFFF),
    particleColor: Color(0xFFCCCCCC),
    sensitivity: 1.0,
    smoothing: 0.20,
    attackSpeed: 0.85,
    barCount: 40,
    barSpacingRatio: 0.30,
    particleCount: 35,
    cameraPitch: 0.35,
    beatPulseIntensity: 0.4,
    isBuiltIn: true,
  );

  static const VisualizerPreset quantumWaves = VisualizerPreset(
    id: 'quantum_waves',
    name: 'Quantum Waves',
    description: 'Silky multi-layered harmonic sine waves dancing to audio frequencies',
    style: VisualizerStyle.wave,
    gradientColors: [
      Color(0xFF00F5D4), // Bright Teal
      Color(0xFF7B2CBF), // Neon Purple
      Color(0xFFFF007F), // Electric Pink
    ],
    glowColor: Color(0xFF00F5D4),
    peakCapColor: Color(0xFF00F5D4),
    particleColor: Color(0xFF00F5D4),
    sensitivity: 1.15,
    smoothing: 0.16,
    attackSpeed: 0.88,
    barCount: 64,
    particleCount: 50,
    beatPulseIntensity: 0.70,
    isBuiltIn: true,
  );

  static const VisualizerPreset cosmicVortex = VisualizerPreset(
    id: 'cosmic_vortex',
    name: 'Cosmic Vortex',
    description: 'Gravitational particle singularity exploding in sync with bass drops',
    style: VisualizerStyle.particles,
    gradientColors: [
      Color(0xFFFF0055), // Hot Magenta
      Color(0xFFFF8800), // Solar Orange
      Color(0xFF00E5FF), // Quantum Cyan
    ],
    glowColor: Color(0xFFFF0055),
    peakCapColor: Color(0xFFFFFFFF),
    particleColor: Color(0xFF00E5FF),
    sensitivity: 1.25,
    smoothing: 0.15,
    attackSpeed: 0.92,
    barCount: 48,
    particleCount: 150,
    particleSpeed: 1.8,
    beatPulseIntensity: 0.90,
    isBuiltIn: true,
  );

  static const VisualizerPreset retroOscilloscope = VisualizerPreset(
    id: 'retro_oscilloscope',
    name: 'Retro CRT Oscilloscope',
    description: 'Analog cathode-ray tube waveform trace with phosphor persistence & graticule grid',
    style: VisualizerStyle.oscilloscope,
    gradientColors: [
      Color(0xFF00FF66), // Classic Phosphor Green
      Color(0xFF55FFAA),
    ],
    glowColor: Color(0xFF00FF88),
    peakCapColor: Color(0xFF88FFCC),
    particleColor: Color(0xFF00FF44),
    sensitivity: 1.20,
    smoothing: 0.16,
    attackSpeed: 0.92,
    barCount: 64,
    showPeakCaps: false,
    enableParticles: false,
    beatPulseIntensity: 0.45,
    backgroundPulse: true,
    cameraPitch: 0.5,
    isBuiltIn: true,
  );

  static const VisualizerPreset fluidWaterfall = VisualizerPreset(
    id: 'fluid_waterfall',
    name: 'Fluid Spectral Waterfall',
    description: 'Cascading concentric radial ripples with liquid chromatic spectral dispersion',
    style: VisualizerStyle.waterfall,
    gradientColors: [
      Color(0xFF00F5D4), // Cyan
      Color(0xFF7B2CBF), // Deep Purple
      Color(0xFFFF007F), // Vivid Magenta
    ],
    glowColor: Color(0xFF00E5FF),
    peakCapColor: Color(0xFFE0AAFF),
    particleColor: Color(0xFF00F5D4),
    sensitivity: 1.15,
    smoothing: 0.20,
    attackSpeed: 0.88,
    barCount: 64,
    showPeakCaps: true,
    enableParticles: true,
    particleCount: 60,
    beatPulseIntensity: 0.75,
    backgroundPulse: true,
    cameraPitch: 0.6,
    isBuiltIn: true,
  );

  static const VisualizerPreset obsidianBloomWave = VisualizerPreset(
    id: 'obsidian_bloom_wave',
    name: 'Obsidian Bloom Waveform',
    description: 'Smooth organic emerald and sage green waveform harmonized with dark forest hues',
    style: VisualizerStyle.wave,
    gradientColors: [
      Color(0xFF36C98A), // Emerald Accent
      Color(0xFFA4C7A8), // Soft Sage Secondary
      Color(0xFF1D8C5E), // Deep Forest Green
    ],
    glowColor: Color(0xFF36C98A),
    peakCapColor: Color(0xFFA4C7A8),
    particleColor: Color(0xFF36C98A),
    sensitivity: 1.05,
    smoothing: 0.28,
    attackSpeed: 0.72,
    barCount: 64,
    showPeakCaps: false,
    enableParticles: true,
    particleCount: 36,
    beatPulseIntensity: 0.55,
    backgroundPulse: true,
    cameraPitch: 0.7,
    isBuiltIn: true,
  );

  static const VisualizerPreset christmasEqualizer = VisualizerPreset(
    id: 'christmas_equalizer',
    name: 'Christmas Equalizer',
    description: 'Crisp crimson and snow-white winter equalizer bars with frost shimmer',
    style: VisualizerStyle.bars,
    gradientColors: [
      Color(0xFFE5394F), // Festive Primary Red
      Color(0xFFFF7180), // Winter Coral Red
      Color(0xFFFFFFFF), // Snow White
    ],
    glowColor: Color(0xFFE5394F),
    peakCapColor: Color(0xFFFFFFFF),
    particleColor: Color(0xFFFFFFFF),
    sensitivity: 1.08,
    smoothing: 0.22,
    attackSpeed: 0.84,
    barCount: 40,
    barSpacingRatio: 0.28,
    showPeakCaps: true,
    enableParticles: true,
    particleCount: 48,
    beatPulseIntensity: 0.55,
    backgroundPulse: true,
    cameraPitch: 0.45,
    isBuiltIn: true,
  );

  static const VisualizerPreset royalEqualizer = VisualizerPreset(
    id: 'royal_equalizer',
    name: 'Royal Equalizer',
    description: 'Gilded champagne-gold and deep ruby waveform for Royal Aurum',
    style: VisualizerStyle.wave,
    gradientColors: [
      Color(0xFFF6E3AC), // Champagne Highlight
      Color(0xFFE6C16E), // Champagne Gold
      Color(0xFF9E1C3F), // Royal Ruby
    ],
    glowColor: Color(0xFFE6C16E),
    peakCapColor: Color(0xFFF6E3AC),
    particleColor: Color(0xFFE6C16E),
    sensitivity: 1.06,
    smoothing: 0.26,
    attackSpeed: 0.76,
    barCount: 56,
    showPeakCaps: true,
    enableParticles: true,
    particleCount: 42,
    beatPulseIntensity: 0.60,
    backgroundPulse: true,
    cameraPitch: 0.65,
    isBuiltIn: true,
  );

  static const List<VisualizerPreset> builtInPresets = [
    neonHorizon,
    christmasEqualizer,
    royalEqualizer,
    obsidianBloomWave,
    cyberpunk2077,
    solarFlare,
    midnightAurora,
    quantumWaves,
    cosmicVortex,
    oceanAbyss,
    monochromeMinimal,
  ];

  static const List<VisualizerPreset> shaderPresets = [
    retroOscilloscope,
    fluidWaterfall,
  ];

  static const List<VisualizerPreset> allBuiltInPresets = [
    ...builtInPresets,
    ...shaderPresets,
  ];

  static VisualizerPreset getById(String id) {
    if (id == retroOscilloscope.id) return retroOscilloscope;
    if (id == fluidWaterfall.id) return fluidWaterfall;
    return builtInPresets.firstWhere(
      (p) => p.id == id,
      orElse: () => neonHorizon,
    );
  }
}

typedef VisualizerPresets = VisualizerPreset;
