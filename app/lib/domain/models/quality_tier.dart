enum AudioQualityTier {
  low,
  medium,
  high,
  ultra,
  lossless;

  static AudioQualityTier fromString(String? name) {
    if (name == null) return AudioQualityTier.ultra;
    switch (name.toLowerCase()) {
      case 'low':
        return AudioQualityTier.low;
      case 'medium':
      case 'normal':
        return AudioQualityTier.medium;
      case 'high':
      case 'auto':
        return AudioQualityTier.high;
      case 'ultra':
      case '320k':
      case '320':
      case 'bestlossy':
        return AudioQualityTier.ultra;
      case 'lossless':
      case 'sourcenative':
      case 'hi-res':
      case 'hires':
      case 'studio':
      case 'master':
      case 'flac':
        return AudioQualityTier.lossless;
      default:
        return AudioQualityTier.ultra;
    }
  }
}

extension AudioQualityTierExtension on AudioQualityTier {
  String get displayName {
    switch (this) {
      case AudioQualityTier.low:
        return 'Low (48–64 kbps, Data Saver)';
      case AudioQualityTier.medium:
        return 'Medium (~128–160 kbps)';
      case AudioQualityTier.high:
        return 'High (Up to 256 kbps · Fast HQ)';
      case AudioQualityTier.ultra:
        return 'Ultra (Up to 320 kbps Studio AAC / Premium Opus)';
      case AudioQualityTier.lossless:
        return 'Lossless / Hi-Res (Bit-Perfect FLAC/ALAC up to 24-bit/192kHz)';
    }
  }

  String get shortLabel {
    switch (this) {
      case AudioQualityTier.low:
        return 'Low';
      case AudioQualityTier.medium:
        return 'Medium';
      case AudioQualityTier.high:
        return 'High';
      case AudioQualityTier.ultra:
        return 'Ultra 320k';
      case AudioQualityTier.lossless:
        return 'Lossless';
    }
  }

  String get bandwidthEstimate {
    switch (this) {
      case AudioQualityTier.low:
        return '~29 MB/hr';
      case AudioQualityTier.medium:
        return '~72 MB/hr';
      case AudioQualityTier.high:
        return '~115 MB/hr';
      case AudioQualityTier.ultra:
        return '~144 MB/hr';
      case AudioQualityTier.lossless:
        return '300+ MB/hr';
    }
  }

  int get bitrateCeilingKbps {
    switch (this) {
      case AudioQualityTier.low:
        return 64;
      case AudioQualityTier.medium:
        return 160;
      case AudioQualityTier.high:
        return 256;
      case AudioQualityTier.ultra:
        return 320;
      case AudioQualityTier.lossless:
        return 1411;
    }
  }

  bool get prefersHighRate320k =>
      this == AudioQualityTier.high ||
      this == AudioQualityTier.ultra ||
      this == AudioQualityTier.lossless;

  bool get allowsLosslessLookup => this == AudioQualityTier.lossless;

  String get description {
    switch (this) {
      case AudioQualityTier.low:
        return 'Low: ~64 kbps Opus/AAC (smallest download & data saver, ~29 MB/hr).';
      case AudioQualityTier.medium:
        return 'Medium: ~128–160 kbps Opus/AAC (balanced clarity & bandwidth, ~72 MB/hr).';
      case AudioQualityTier.high:
        return 'High: fast high-bitrate stream (up to 256 kbps Opus/AAC, ~115 MB/hr).';
      case AudioQualityTier.ultra:
        return 'Ultra: up to 320 kbps studio AAC / Premium 256 kbps Opus (~144 MB/hr).';
      case AudioQualityTier.lossless:
        return 'Lossless: bit-exact FLAC/ALAC up to 24-bit/192kHz where available (Local/Subsonic/Lossless source), with Ultra 320k fallback (300+ MB/hr).';
    }
  }

  bool get isLossless => this == AudioQualityTier.lossless;
}
