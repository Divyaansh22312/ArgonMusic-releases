import 'package:flutter/foundation.dart';

/// Comprehensive visual taste fingerprint computed exclusively from local history
@immutable
class MusicDnaProfile {
  final Map<String, double> topGenres; // Genre -> fraction (0.0 to 1.0)
  final Map<String, double> topMoods; // Mood -> fraction
  final double minEnergy;
  final double avgEnergy;
  final double maxEnergy;
  final double minTempo;
  final double avgTempo;
  final double maxTempo;
  final Map<String, double> eraDistribution;
  final Map<String, double> languageDistribution;
  final double repeatRatio; // 0.0 to 1.0
  final double discoveryRatio; // 1.0 - repeatRatio
  final Map<String, String> timeOfDayPatterns;
  final int totalListeningEvents;
  final int uniqueTracks;
  final int uniqueArtists;
  final DateTime generatedAt;

  const MusicDnaProfile({
    required this.topGenres,
    required this.topMoods,
    required this.minEnergy,
    required this.avgEnergy,
    required this.maxEnergy,
    required this.minTempo,
    required this.avgTempo,
    required this.maxTempo,
    required this.eraDistribution,
    required this.languageDistribution,
    required this.repeatRatio,
    required this.discoveryRatio,
    required this.timeOfDayPatterns,
    required this.totalListeningEvents,
    required this.uniqueTracks,
    required this.uniqueArtists,
    required this.generatedAt,
  });

  /// Generates a privacy-safe, high-level summary suitable for opt-in Listen Together comparison
  MusicDnaSummary toShareableSummary({String displayName = 'Listener'}) {
    final sortedGenres = topGenres.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    final sortedMoods = topMoods.entries.toList()..sort((a, b) => b.value.compareTo(a.value));

    return MusicDnaSummary(
      displayName: displayName,
      topGenres: sortedGenres.take(3).map((e) => e.key).toList(),
      topMood: sortedMoods.isNotEmpty ? sortedMoods.first.key : 'Melodic',
      avgEnergy: avgEnergy,
      avgTempo: avgTempo,
      repeatVsDiscovery: '${(repeatRatio * 100).round()}% Replay / ${(discoveryRatio * 100).round()}% Discovery',
    );
  }

  factory MusicDnaProfile.empty() {
    return MusicDnaProfile(
      topGenres: const {'Electronic': 0.4, 'Lo-Fi': 0.3, 'Acoustic': 0.3},
      topMoods: const {'Calm': 0.45, 'Focus': 0.35, 'Energetic': 0.20},
      minEnergy: 0.25,
      avgEnergy: 0.62,
      maxEnergy: 0.88,
      minTempo: 75.0,
      avgTempo: 120.0,
      maxTempo: 165.0,
      eraDistribution: const {'2020s': 0.55, '2010s': 0.30, '2000s': 0.15},
      languageDistribution: const {'English': 0.75, 'Instrumental': 0.25},
      repeatRatio: 0.60,
      discoveryRatio: 0.40,
      timeOfDayPatterns: const {
        'Morning': 'Acoustic & Calm',
        'Afternoon': 'Deep Focus',
        'Evening': 'Upbeat Electronic',
        'Night': 'Ambient Lo-Fi',
      },
      totalListeningEvents: 0,
      uniqueTracks: 0,
      uniqueArtists: 0,
      generatedAt: DateTime.now(),
    );
  }
}

/// Compact, shareable, privacy-preserving summary for room comparison
@immutable
class MusicDnaSummary {
  final String displayName;
  final List<String> topGenres;
  final String topMood;
  final double avgEnergy;
  final double avgTempo;
  final String repeatVsDiscovery;

  const MusicDnaSummary({
    required this.displayName,
    required this.topGenres,
    required this.topMood,
    required this.avgEnergy,
    required this.avgTempo,
    required this.repeatVsDiscovery,
  });

  Map<String, dynamic> toJson() => {
    'displayName': displayName,
    'topGenres': topGenres,
    'topMood': topMood,
    'avgEnergy': avgEnergy,
    'avgTempo': avgTempo,
    'repeatVsDiscovery': repeatVsDiscovery,
  };

  factory MusicDnaSummary.fromJson(Map<String, dynamic> json) => MusicDnaSummary(
    displayName: json['displayName'] as String? ?? 'Friend',
    topGenres: (json['topGenres'] as List?)?.map((e) => e.toString()).toList() ?? [],
    topMood: json['topMood'] as String? ?? 'Melodic',
    avgEnergy: (json['avgEnergy'] as num?)?.toDouble() ?? 0.5,
    avgTempo: (json['avgTempo'] as num?)?.toDouble() ?? 120.0,
    repeatVsDiscovery: json['repeatVsDiscovery'] as String? ?? '50% Replay',
  );
}

/// Result of comparing two Music DNA profiles in a Listen Together room
@immutable
class DnaComparisonResult {
  final int alignmentPercentage; // 0 - 100%
  final List<String> sharedGenres;
  final String sharedMood;
  final String summarySentence;

  const DnaComparisonResult({
    required this.alignmentPercentage,
    required this.sharedGenres,
    required this.sharedMood,
    required this.summarySentence,
  });
}
