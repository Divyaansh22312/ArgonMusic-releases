import 'dart:io';

/// Type and source of animated artwork
enum AnimatedArtworkType {
  sidecarVideo('Sidecar Video File (cover.mp4 / cover.webm)'),
  sidecarAnimatedImage('Sidecar Animated Image (cover.gif / cover.webp)'),
  sourceStream('Source Provided Motion Cover'),
  synthesizedParallax('Motion Cover Effect (Synthesized Parallax from Still Artwork)'),
  staticFallback('Static Album Artwork');

  final String description;
  const AnimatedArtworkType(this.description);
}

/// Settings and power controls for animated artwork
class AnimatedArtworkConfig {
  final bool isEnabled;
  final bool dataSaverEnabled;
  final bool pauseOnBatterySaver;
  final bool allowHardwareDecoding;
  final bool synthesizedParallaxEnabled;
  final double parallaxTiltSensitivity; // 0.1 to 1.0

  const AnimatedArtworkConfig({
    this.isEnabled = true,
    this.dataSaverEnabled = false,
    this.pauseOnBatterySaver = true,
    this.allowHardwareDecoding = true,
    this.synthesizedParallaxEnabled = false,
    this.parallaxTiltSensitivity = 0.5,
  });

  static const String honestEffectLabel =
      'Motion cover effect: Subtle perspective parallax and tilt synthesized from the still album artwork. '
      'This is a visual shader effect, never presented as real animated artwork.';

  AnimatedArtworkConfig copyWith({
    bool? isEnabled,
    bool? dataSaverEnabled,
    bool? pauseOnBatterySaver,
    bool? allowHardwareDecoding,
    bool? synthesizedParallaxEnabled,
    double? parallaxTiltSensitivity,
  }) {
    return AnimatedArtworkConfig(
      isEnabled: isEnabled ?? this.isEnabled,
      dataSaverEnabled: dataSaverEnabled ?? this.dataSaverEnabled,
      pauseOnBatterySaver: pauseOnBatterySaver ?? this.pauseOnBatterySaver,
      allowHardwareDecoding: allowHardwareDecoding ?? this.allowHardwareDecoding,
      synthesizedParallaxEnabled: synthesizedParallaxEnabled ?? this.synthesizedParallaxEnabled,
      parallaxTiltSensitivity: parallaxTiltSensitivity ?? this.parallaxTiltSensitivity,
    );
  }

  Map<String, dynamic> toJson() => {
        'isEnabled': isEnabled,
        'dataSaverEnabled': dataSaverEnabled,
        'pauseOnBatterySaver': pauseOnBatterySaver,
        'allowHardwareDecoding': allowHardwareDecoding,
        'synthesizedParallaxEnabled': synthesizedParallaxEnabled,
        'parallaxTiltSensitivity': parallaxTiltSensitivity,
      };

  factory AnimatedArtworkConfig.fromJson(Map<String, dynamic> json) {
    return AnimatedArtworkConfig(
      isEnabled: json['isEnabled'] as bool? ?? true,
      dataSaverEnabled: json['dataSaverEnabled'] as bool? ?? false,
      pauseOnBatterySaver: json['pauseOnBatterySaver'] as bool? ?? true,
      allowHardwareDecoding: json['allowHardwareDecoding'] as bool? ?? true,
      synthesizedParallaxEnabled: json['synthesizedParallaxEnabled'] as bool? ?? false,
      parallaxTiltSensitivity: (json['parallaxTiltSensitivity'] as num?)?.toDouble() ?? 0.5,
    );
  }
}

/// Helper scanner for local album directory sidecar files
class SidecarArtworkScanner {
  static const List<String> sidecarFilenames = [
    'cover.mp4',
    'cover.webm',
    'cover.gif',
    'cover.webp',
    'folder.gif',
    'folder.webp',
    'motion.mp4',
  ];

  /// Finds local sidecar animation file next to track
  static Future<String?> findSidecarAnimation(String trackFilePath) async {
    try {
      final file = File(trackFilePath);
      final parentDir = file.parent;
      if (!await parentDir.exists()) return null;

      for (final name in sidecarFilenames) {
        final candidate = File('${parentDir.path}${Platform.pathSeparator}$name');
        if (await candidate.exists()) {
          return candidate.path;
        }
      }

      // Check track-specific video: e.g. "SongTitle.mp4"
      final baseName = file.uri.pathSegments.last.split('.').first;
      final trackSpecificMp4 = File('${parentDir.path}${Platform.pathSeparator}$baseName.mp4');
      if (await trackSpecificMp4.exists()) {
        return trackSpecificMp4.path;
      }
    } catch (_) {}
    return null;
  }
}
