import 'package:flutter/foundation.dart';
import '../models/music_models.dart';

/// Musical key tonality with Camelot wheel notation
@immutable
class MusicalKey {
  final String root; // 'C', 'C#', 'D', etc.
  final String mode; // 'Major' or 'Minor'
  final String camelotCode; // '8B', '8A', etc.

  const MusicalKey({
    required this.root,
    required this.mode,
    required this.camelotCode,
  });

  String get displayName => '$root $mode';

  @override
  String toString() => '$displayName ($camelotCode)';

  static const Map<String, String> keyToCamelot = {
    'C Major': '8B', 'A Minor': '8A',
    'G Major': '9B', 'E Minor': '9A',
    'D Major': '10B', 'B Minor': '10A',
    'A Major': '11B', 'F# Minor': '11A',
    'E Major': '12B', 'C# Minor': '12A',
    'B Major': '1B', 'G# Minor': '1A',
    'F# Major': '2B', 'D# Minor': '2A',
    'Db Major': '3B', 'Bb Minor': '3A',
    'Ab Major': '4B', 'F Minor': '4A',
    'Eb Major': '5B', 'C Minor': '5A',
    'Bb Major': '6B', 'G Minor': '6A',
    'F Major': '7B', 'D Minor': '7A',
  };

  factory MusicalKey.fromName(String name) {
    final clean = name.trim();
    final camelot = keyToCamelot[clean] ?? '8B';
    final parts = clean.split(' ');
    final root = parts.isNotEmpty ? parts[0] : 'C';
    final mode = parts.length > 1 ? parts[1] : 'Major';
    return MusicalKey(root: root, mode: mode, camelotCode: camelot);
  }

  /// Calculates Camelot wheel harmonic distance (0 = identical, 1 = 5th/relative, 6 = opposite/tritone)
  static int camelotDistance(String code1, String code2) {
    if (code1 == code2) return 0;
    final num1 = int.tryParse(code1.replaceAll(RegExp(r'[^0-9]'), '')) ?? 8;
    final num2 = int.tryParse(code2.replaceAll(RegExp(r'[^0-9]'), '')) ?? 8;
    final letter1 = code1.replaceAll(RegExp(r'[^AB]'), '');
    final letter2 = code2.replaceAll(RegExp(r'[^AB]'), '');

    int numberDiff = (num1 - num2).abs();
    if (numberDiff > 6) numberDiff = 12 - numberDiff;

    if (letter1 == letter2) {
      return numberDiff;
    } else {
      // Relative major/minor is 0 number diff with letter flip -> distance 1
      return numberDiff + 1;
    }
  }
}

/// Extracted or estimated psychoacoustic features for a track
@immutable
class AudioFeatures {
  final double tempo; // BPM (e.g. 120.0)
  final String key; // e.g. "C Major"
  final String camelotKey; // e.g. "8B"
  final double energy; // 0.0 - 1.0 (loudness / dynamic intensity)
  final double brightness; // 0.0 - 1.0 (spectral centroid / high freq tilt)
  final double danceability; // 0.0 - 1.0 (rhythmic regularity)
  final double valence; // 0.0 - 1.0 (musical positivity / brightness)
  final List<double> spectralEmbedding; // 16-dimensional compact vector
  final bool isPcmAnalyzed; // true if decoded from actual audio samples
  final String sourceNote; // Honest attribution note
  final DateTime analyzedAt;

  const AudioFeatures({
    required this.tempo,
    required this.key,
    required this.camelotKey,
    required this.energy,
    required this.brightness,
    this.danceability = 0.5,
    this.valence = 0.5,
    required this.spectralEmbedding,
    required this.isPcmAnalyzed,
    required this.sourceNote,
    required this.analyzedAt,
  });

  Map<String, dynamic> toJson() => {
    'tempo': tempo,
    'key': key,
    'camelotKey': camelotKey,
    'energy': energy,
    'brightness': brightness,
    'danceability': danceability,
    'valence': valence,
    'spectralEmbedding': spectralEmbedding,
    'isPcmAnalyzed': isPcmAnalyzed,
    'sourceNote': sourceNote,
    'analyzedAt': analyzedAt.toIso8601String(),
  };

  factory AudioFeatures.fromJson(Map<String, dynamic> json) {
    return AudioFeatures(
      tempo: (json['tempo'] as num?)?.toDouble() ?? 120.0,
      key: json['key'] as String? ?? 'C Major',
      camelotKey: json['camelotKey'] as String? ?? '8B',
      energy: (json['energy'] as num?)?.toDouble() ?? 0.5,
      brightness: (json['brightness'] as num?)?.toDouble() ?? 0.5,
      danceability: (json['danceability'] as num?)?.toDouble() ?? 0.5,
      valence: (json['valence'] as num?)?.toDouble() ?? 0.5,
      spectralEmbedding: (json['spectralEmbedding'] as List?)
              ?.map((e) => (e as num).toDouble())
              .toList() ??
          List.filled(16, 0.1),
      isPcmAnalyzed: json['isPcmAnalyzed'] as bool? ?? false,
      sourceNote: json['sourceNote'] as String? ?? 'Estimated from metadata & genre tags',
      analyzedAt: DateTime.tryParse(json['analyzedAt'] as String? ?? '') ?? DateTime.now(),
    );
  }
}

/// Filter criteria for Sonic Match ranking
class SonicMatchFilter {
  final String tempoRange; // 'All', 'Slow (<90 BPM)', 'Mid (90-130 BPM)', 'Fast (>130 BPM)'
  final String energyLevel; // 'All', 'Calm', 'Moderate', 'High Energy'
  final String era; // 'All', '80s', '90s', '2000s', '2010s', 'Recent'
  final String genre; // 'All' or specific

  const SonicMatchFilter({
    this.tempoRange = 'All',
    this.energyLevel = 'All',
    this.era = 'All',
    this.genre = 'All',
  });

  bool matches(AudioFeatures features, Track track) {
    // 1. Tempo Filter
    if (tempoRange == 'Slow (<90 BPM)' && features.tempo >= 90) return false;
    if (tempoRange == 'Mid (90-130 BPM)' && (features.tempo < 90 || features.tempo > 130)) return false;
    if (tempoRange == 'Fast (>130 BPM)' && features.tempo <= 130) return false;

    // 2. Energy Filter
    if (energyLevel == 'Calm' && features.energy > 0.45) return false;
    if (energyLevel == 'Moderate' && (features.energy <= 0.45 || features.energy >= 0.75)) return false;
    if (energyLevel == 'High Energy' && features.energy < 0.75) return false;

    // 3. Era Filter
    if (era != 'All') {
      final combined = '${track.title} ${track.albumName}'.toLowerCase();
      if (era == '80s' && !combined.contains('80s') && !combined.contains('198')) return false;
      if (era == '90s' && !combined.contains('90s') && !combined.contains('199')) return false;
      if (era == '2000s' && !combined.contains('2000') && !combined.contains('200')) return false;
      if (era == '2010s' && !combined.contains('2010') && !combined.contains('201')) return false;
    }

    return true;
  }
}

/// Ranked match result
class SonicMatchResult {
  final Track track;
  final int matchPercentage; // 0 - 100%
  final double similarityScore; // 0.0 - 1.0
  final AudioFeatures features;
  final List<String> matchHighlights;

  const SonicMatchResult({
    required this.track,
    required this.matchPercentage,
    required this.similarityScore,
    required this.features,
    required this.matchHighlights,
  });
}
