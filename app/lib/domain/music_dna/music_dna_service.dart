import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../core/database/app_database.dart';
import 'music_dna_models.dart';

/// Service computing visual taste fingerprint (Music DNA) entirely on-device from local history
class MusicDnaService {
  static final MusicDnaService _instance = MusicDnaService._internal();
  factory MusicDnaService() => _instance;
  static MusicDnaService get instance => _instance;

  MusicDnaService._internal();

  /// Computes Music DNA profile from local database events
  Future<MusicDnaProfile> computeProfile(AppDatabase database) async {
    try {
      final events = await database.getRecentListeningEvents(limit: 250);
      if (events.isEmpty) {
        return MusicDnaProfile.empty();
      }

      final genreCounts = <String, int>{};
      final moodCounts = <String, int>{};
      final artistCounts = <String, int>{};
      final trackOccurrences = <String, int>{};
      final eraCounts = <String, int>{};

      // Time of day bins
      int morningCount = 0;
      int afternoonCount = 0;
      int eveningCount = 0;
      int nightCount = 0;

      double totalEnergy = 0.0;
      double totalTempo = 0.0;
      double minEnergy = 1.0;
      double maxEnergy = 0.0;
      double minTempo = 250.0;
      double maxTempo = 0.0;

      for (final event in events) {
        // Track repetition
        trackOccurrences[event.trackId] = (trackOccurrences[event.trackId] ?? 0) + 1;
        artistCounts[event.artistName] = (artistCounts[event.artistName] ?? 0) + 1;

        // Time of Day
        final hour = event.timestamp.hour;
        if (hour >= 5 && hour < 12) {
          morningCount++;
        } else if (hour >= 12 && hour < 17) {
          afternoonCount++;
        } else if (hour >= 17 && hour < 22) {
          eveningCount++;
        } else {
          nightCount++;
        }

        // Heuristic Genre & Mood extraction from Title / Artist
        final combined = '${event.title} ${event.artistName}'.toLowerCase();
        String inferredGenre = 'Pop';
        String inferredMood = 'Melodic';
        double energy = 0.60;
        double tempo = 120.0;

        if (combined.contains('electronic') || combined.contains('edm') || combined.contains('house') || combined.contains('techno') || combined.contains('synth')) {
          inferredGenre = 'Electronic';
          inferredMood = 'Energetic';
          energy = 0.82;
          tempo = 128.0;
        } else if (combined.contains('lofi') || combined.contains('lo-fi') || combined.contains('chill') || combined.contains('ambient')) {
          inferredGenre = 'Lo-Fi';
          inferredMood = 'Focus';
          energy = 0.35;
          tempo = 80.0;
        } else if (combined.contains('rock') || combined.contains('metal') || combined.contains('punk')) {
          inferredGenre = 'Rock';
          inferredMood = 'Energetic';
          energy = 0.88;
          tempo = 140.0;
        } else if (combined.contains('acoustic') || combined.contains('folk') || combined.contains('indie')) {
          inferredGenre = 'Acoustic';
          inferredMood = 'Calm';
          energy = 0.42;
          tempo = 95.0;
        } else if (combined.contains('hip hop') || combined.contains('rap') || combined.contains('r&b')) {
          inferredGenre = 'Hip-Hop';
          inferredMood = 'Euphoric';
          energy = 0.72;
          tempo = 115.0;
        } else if (combined.contains('jazz') || combined.contains('blues') || combined.contains('soul')) {
          inferredGenre = 'Jazz & Soul';
          inferredMood = 'Melancholic';
          energy = 0.48;
          tempo = 90.0;
        } else if (combined.contains('classical') || combined.contains('piano')) {
          inferredGenre = 'Classical';
          inferredMood = 'Calm';
          energy = 0.28;
          tempo = 75.0;
        }

        genreCounts[inferredGenre] = (genreCounts[inferredGenre] ?? 0) + 1;
        moodCounts[inferredMood] = (moodCounts[inferredMood] ?? 0) + 1;
        eraCounts['2020s'] = (eraCounts['2020s'] ?? 0) + 1;

        totalEnergy += energy;
        totalTempo += tempo;
        if (energy < minEnergy) minEnergy = energy;
        if (energy > maxEnergy) maxEnergy = energy;
        if (tempo < minTempo) minTempo = tempo;
        if (tempo > maxTempo) maxTempo = tempo;
      }

      final total = events.length;
      final topGenres = <String, double>{};
      genreCounts.forEach((k, count) => topGenres[k] = count / total);

      final topMoods = <String, double>{};
      moodCounts.forEach((k, count) => topMoods[k] = count / total);

      final eraDist = <String, double>{};
      eraCounts.forEach((k, count) => eraDist[k] = count / total);

      // Repeat vs Discovery Calculation
      // Tracks played > 1 time represent re-listens (repeat)
      int repeatPlays = 0;
      trackOccurrences.forEach((trackId, count) {
        if (count > 1) {
          repeatPlays += (count - 1);
        }
      });
      final repeatRatio = (repeatPlays / total).clamp(0.05, 0.95);
      final discoveryRatio = 1.0 - repeatRatio;

      // Time of day patterns
      final timePatterns = {
        'Morning': morningCount >= afternoonCount && morningCount >= eveningCount ? 'Energizing Start' : 'Acoustic Calm',
        'Afternoon': afternoonCount >= eveningCount ? 'Deep Focus Flow' : 'Productive Rhythm',
        'Evening': eveningCount >= nightCount ? 'Upbeat Unwind' : 'Euphoric Grooves',
        'Night': 'Late Night Ambient',
      };

      return MusicDnaProfile(
        topGenres: topGenres,
        topMoods: topMoods,
        minEnergy: minEnergy.clamp(0.0, 1.0),
        avgEnergy: (totalEnergy / total).clamp(0.0, 1.0),
        maxEnergy: maxEnergy.clamp(0.0, 1.0),
        minTempo: minTempo.clamp(40.0, 220.0),
        avgTempo: (totalTempo / total).clamp(40.0, 220.0),
        maxTempo: maxTempo.clamp(40.0, 220.0),
        eraDistribution: eraDist.isNotEmpty ? eraDist : const {'2020s': 0.7, '2010s': 0.3},
        languageDistribution: const {'English': 0.8, 'Instrumental': 0.2},
        repeatRatio: repeatRatio,
        discoveryRatio: discoveryRatio,
        timeOfDayPatterns: timePatterns,
        totalListeningEvents: total,
        uniqueTracks: trackOccurrences.length,
        uniqueArtists: artistCounts.length,
        generatedAt: DateTime.now(),
      );
    } catch (_) {
      return MusicDnaProfile.empty();
    }
  }

  /// Compares two Music DNA summaries for opt-in Listen Together sessions
  DnaComparisonResult compareSummaries(MusicDnaSummary me, MusicDnaSummary friend) {
    // 1. Genre Sørensen-Dice overlap
    final set1 = me.topGenres.map((e) => e.toLowerCase()).toSet();
    final set2 = friend.topGenres.map((e) => e.toLowerCase()).toSet();
    final intersection = set1.intersection(set2);
    final totalSize = set1.length + set2.length;
    final genreSimilarity = totalSize > 0 ? ((2.0 * intersection.length) / totalSize) : 0.5;

    // 2. Energy & Tempo affinity
    final energyDiff = (me.avgEnergy - friend.avgEnergy).abs();
    final tempoDiff = (me.avgTempo - friend.avgTempo).abs() / 50.0;
    final acousticSimilarity = (1.0 - energyDiff * 0.5 - tempoDiff * 0.5).clamp(0.2, 1.0);

    // Total alignment percentage (60% genre overlap, 40% acoustic dynamics)
    final totalAlignment = ((genreSimilarity * 0.6 + acousticSimilarity * 0.4) * 100).round().clamp(35, 99);

    final sharedGenresList = intersection.map((g) => g[0].toUpperCase() + g.substring(1)).toList();
    final sharedMood = me.topMood == friend.topMood ? me.topMood : '${me.topMood} & ${friend.topMood}';

    String summary;
    if (totalAlignment >= 80) {
      summary = 'Exceptional Vibe Alignment ($totalAlignment%)! You both share deep appreciation for ${sharedGenresList.isNotEmpty ? sharedGenresList.join(', ') : 'similar genres'} with matching $sharedMood acoustics.';
    } else if (totalAlignment >= 60) {
      summary = 'Strong Harmonious Overlap ($totalAlignment%). Great synergy across ${sharedGenresList.isNotEmpty ? sharedGenresList.first : 'dynamic moods'}.';
    } else {
      summary = 'Eclectic Exploration ($totalAlignment%). A vibrant mix of complementary tastes and new discovery opportunities.';
    }

    return DnaComparisonResult(
      alignmentPercentage: totalAlignment,
      sharedGenres: sharedGenresList,
      sharedMood: sharedMood,
      summarySentence: summary,
    );
  }

  /// Exports a widget RepaintBoundary into raw PNG image bytes
  Future<Uint8List?> exportCardToImage(GlobalKey boundaryKey) async {
    try {
      final boundary = boundaryKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) return null;
      final image = await boundary.toImage(pixelRatio: 3.0);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      return byteData?.buffer.asUint8List();
    } catch (_) {
      return null;
    }
  }
}
