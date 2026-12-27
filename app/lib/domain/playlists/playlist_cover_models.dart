import 'package:flutter/material.dart';

/// Motion style presets for Custom Animated Playlist Covers.
enum AnimatedCoverStyle {
  auroraMesh,
  orbitalVinyl,
  prismWaves,
  kineticType,
  dynamicCollage,
}

extension AnimatedCoverStyleMetadata on AnimatedCoverStyle {
  String get displayName {
    switch (this) {
      case AnimatedCoverStyle.auroraMesh:
        return 'Aurora Mesh';
      case AnimatedCoverStyle.orbitalVinyl:
        return 'Orbital Vinyl';
      case AnimatedCoverStyle.prismWaves:
        return 'Prism Waves';
      case AnimatedCoverStyle.kineticType:
        return 'Kinetic Type';
      case AnimatedCoverStyle.dynamicCollage:
        return 'Track Collage';
    }
  }

  String get subtitle {
    switch (this) {
      case AnimatedCoverStyle.auroraMesh:
        return 'Fluid drifting color orbs with luminous depth';
      case AnimatedCoverStyle.orbitalVinyl:
        return 'Hypnotic concentric arcs rotating smoothly';
      case AnimatedCoverStyle.prismWaves:
        return 'Architectural frosted light ribbons';
      case AnimatedCoverStyle.kineticType:
        return 'Editorial drifting typography backdrop';
      case AnimatedCoverStyle.dynamicCollage:
        return 'Gentle Ken-Burns pan across track covers';
    }
  }

  IconData get icon {
    switch (this) {
      case AnimatedCoverStyle.auroraMesh:
        return Icons.blur_on_rounded;
      case AnimatedCoverStyle.orbitalVinyl:
        return Icons.album_rounded;
      case AnimatedCoverStyle.prismWaves:
        return Icons.waves_rounded;
      case AnimatedCoverStyle.kineticType:
        return Icons.text_fields_rounded;
      case AnimatedCoverStyle.dynamicCollage:
        return Icons.grid_view_rounded;
    }
  }
}

/// Curated palette presets for animated playlist covers.
class PlaylistCoverPalette {
  final String id;
  final String name;
  final List<int> colors; // Empty = inherit user's active theme palette

  const PlaylistCoverPalette({
    required this.id,
    required this.name,
    required this.colors,
  });

  static const List<PlaylistCoverPalette> presets = [
    PlaylistCoverPalette(
      id: 'theme_sync',
      name: 'Active Theme',
      colors: [],
    ),
    PlaylistCoverPalette(
      id: 'sunset_coral',
      name: 'Sunset Coral',
      colors: [0xFFFF3366, 0xFFFF7A3D, 0xFF7B2CBF],
    ),
    PlaylistCoverPalette(
      id: 'obsidian_ice',
      name: 'Obsidian Ice',
      colors: [0xFF0EA5E9, 0xFF38BDF8, 0xFF1E293B],
    ),
    PlaylistCoverPalette(
      id: 'emerald_mint',
      name: 'Emerald Studio',
      colors: [0xFF10B981, 0xFF059669, 0xFF0F766E],
    ),
    PlaylistCoverPalette(
      id: 'royal_violet',
      name: 'Royal Violet',
      colors: [0xFF8B5CF6, 0xFFC026D3, 0xFF311042],
    ),
    PlaylistCoverPalette(
      id: 'warm_gold',
      name: 'Warm Champagne',
      colors: [0xFFE2C87A, 0xFFC9A24B, 0xFF4A3712],
    ),
    PlaylistCoverPalette(
      id: 'midnight_indigo',
      name: 'Midnight Pulse',
      colors: [0xFF4F46E5, 0xFF06B6D4, 0xFF090D16],
    ),
    PlaylistCoverPalette(
      id: 'crimson_velvet',
      name: 'Crimson Velvet',
      colors: [0xFFE11D48, 0xFF9F1239, 0xFF2B0914],
    ),
  ];
}

/// Constant icon registry so --tree-shake-icons or release builds never construct
/// non-constant IconData instances dynamically.
class PlaylistCoverIcons {
  PlaylistCoverIcons._();

  static const List<IconData> options = [
    Icons.music_note_rounded,
    Icons.album_rounded,
    Icons.auto_awesome_rounded,
    Icons.favorite_rounded,
    Icons.graphic_eq_rounded,
    Icons.headphones_rounded,
    Icons.nightlight_round,
    Icons.bolt_rounded,
    Icons.repeat_rounded,
    Icons.high_quality_rounded,
    Icons.waves_rounded,
    Icons.radar_rounded,
  ];

  static IconData resolve(int codePoint) {
    for (final icon in options) {
      if (icon.codePoint == codePoint) return icon;
    }
    return Icons.music_note_rounded;
  }
}

/// Serializable visual configuration for an animated or custom album/playlist cover.
class CustomPlaylistCoverConfig {
  final String playlistId;
  final AnimatedCoverStyle style;
  final String paletteId;
  final List<int> customColors;
  final int iconCode;
  final String? customLabel;
  final bool animate;
  final String? customImagePath;
  final int? accentColorValue;

  const CustomPlaylistCoverConfig({
    required this.playlistId,
    this.style = AnimatedCoverStyle.auroraMesh,
    this.paletteId = 'theme_sync',
    this.customColors = const [],
    this.iconCode = 0xe415,
    this.customLabel,
    this.animate = true,
    this.customImagePath,
    this.accentColorValue,
  });

  CustomPlaylistCoverConfig copyWith({
    String? playlistId,
    AnimatedCoverStyle? style,
    String? paletteId,
    List<int>? customColors,
    int? iconCode,
    String? customLabel,
    bool clearLabel = false,
    bool? animate,
    String? customImagePath,
    bool clearImagePath = false,
    int? accentColorValue,
    bool clearAccentColor = false,
  }) {
    return CustomPlaylistCoverConfig(
      playlistId: playlistId ?? this.playlistId,
      style: style ?? this.style,
      paletteId: paletteId ?? this.paletteId,
      customColors: customColors ?? this.customColors,
      iconCode: iconCode ?? this.iconCode,
      customLabel: clearLabel ? null : (customLabel ?? this.customLabel),
      animate: animate ?? this.animate,
      customImagePath:
          clearImagePath ? null : (customImagePath ?? this.customImagePath),
      accentColorValue:
          clearAccentColor ? null : (accentColorValue ?? this.accentColorValue),
    );
  }

  Map<String, dynamic> toJson() => {
        'playlistId': playlistId,
        'style': style.name,
        'paletteId': paletteId,
        'customColors': customColors,
        'iconCode': iconCode,
        'customLabel': customLabel,
        'animate': animate,
        if (customImagePath != null) 'customImagePath': customImagePath,
        if (accentColorValue != null) 'accentColorValue': accentColorValue,
      };

  factory CustomPlaylistCoverConfig.fromJson(Map<String, dynamic> json) {
    final styleName = json['style'] as String? ?? 'auroraMesh';
    final parsedStyle = AnimatedCoverStyle.values.firstWhere(
      (s) => s.name == styleName,
      orElse: () => AnimatedCoverStyle.auroraMesh,
    );
    return CustomPlaylistCoverConfig(
      playlistId: json['playlistId'] as String? ?? '',
      style: parsedStyle,
      paletteId: json['paletteId'] as String? ?? 'theme_sync',
      customColors: (json['customColors'] as List<dynamic>?)
              ?.map((e) => (e as num).toInt())
              .toList() ??
          const [],
      iconCode: json['iconCode'] as int? ?? Icons.music_note_rounded.codePoint,
      customLabel: json['customLabel'] as String?,
      animate: json['animate'] as bool? ?? true,
      customImagePath: json['customImagePath'] as String?,
      accentColorValue: (json['accentColorValue'] as num?)?.toInt(),
    );
  }
}
