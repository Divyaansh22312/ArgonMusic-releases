import 'dart:math';
import '../models/music_models.dart';
import 'audio_feature_models.dart';
import 'audio_feature_extractor.dart';

/// Sonic Match Engine
/// Computes psychoacoustic similarity between a seed track and candidate tracks
class SonicMatchEngine {
  final AudioFeatureExtractor extractor;

  SonicMatchEngine({AudioFeatureExtractor? extractor})
      : extractor = extractor ?? AudioFeatureExtractor.instance;

  /// Ranks a candidate pool against the seed track according to sonic similarity
  List<SonicMatchResult> rankSimilarTracks({
    required Track seedTrack,
    required List<Track> candidates,
    SonicMatchFilter filter = const SonicMatchFilter(),
    int limit = 25,
  }) {
    final seedFeatures = extractor.getOrEstimateFeatures(seedTrack);
    final results = <SonicMatchResult>[];

    for (final candidate in candidates) {
      if (candidate.id == seedTrack.id) continue; // Exclude seed itself

      final candFeatures = extractor.getOrEstimateFeatures(candidate);

      // Apply filter
      if (!filter.matches(candFeatures, candidate)) {
        continue;
      }

      // 1. Embedding Cosine Similarity
      final cosineSim = _cosineSimilarity(seedFeatures.spectralEmbedding, candFeatures.spectralEmbedding);

      // 2. Tempo Compatibility
      // Check direct ratio or octave harmonic ratio (e.g. 70 BPM vs 140 BPM)
      final bpmDiff = (seedFeatures.tempo - candFeatures.tempo).abs();
      final halfBpmDiff = ((seedFeatures.tempo * 0.5) - candFeatures.tempo).abs();
      final doubleBpmDiff = ((seedFeatures.tempo * 2.0) - candFeatures.tempo).abs();
      final minBpmDiff = min(bpmDiff, min(halfBpmDiff, doubleBpmDiff));
      final tempoScore = exp(-minBpmDiff / 20.0);

      // 3. Camelot Key Harmonic Compatibility
      final camelotDist = MusicalKey.camelotDistance(seedFeatures.camelotKey, candFeatures.camelotKey);
      double harmonicScore = 0.20;
      if (camelotDist == 0) {
        harmonicScore = 1.0; // Same key
      } else if (camelotDist == 1) {
        harmonicScore = 0.88; // Adjacent fifth or relative minor/major
      } else if (camelotDist == 2) {
        harmonicScore = 0.55;
      }

      // 4. Energy Affinity
      final energyDiff = (seedFeatures.energy - candFeatures.energy).abs();
      final energyScore = 1.0 - energyDiff;

      // Weighted Total Similarity (0.0 to 1.0)
      final totalScore = (cosineSim * 0.40) +
          (tempoScore * 0.25) +
          (harmonicScore * 0.20) +
          (energyScore * 0.15);

      final percentage = (totalScore * 100).round().clamp(10, 99);

      // Build descriptive highlights
      final highlights = <String>[];
      if (minBpmDiff <= 4.0) {
        highlights.add('Tempo match (${candFeatures.tempo.round()} BPM)');
      } else if (minBpmDiff <= 10.0) {
        highlights.add('Near tempo (±${minBpmDiff.round()} BPM)');
      }

      if (camelotDist == 0) {
        highlights.add('Harmonic lock (${candFeatures.camelotKey})');
      } else if (camelotDist == 1) {
        highlights.add('Harmonic blend (${seedFeatures.camelotKey} -> ${candFeatures.camelotKey})');
      }

      if (energyDiff <= 0.15) {
        highlights.add('Matching dynamic energy');
      }

      if (highlights.isEmpty) {
        highlights.add('Sonic vibe affinity');
      }

      results.add(SonicMatchResult(
        track: candidate,
        matchPercentage: percentage,
        similarityScore: totalScore,
        features: candFeatures,
        matchHighlights: highlights,
      ));
    }

    // Sort descending by similarity score
    results.sort((a, b) => b.similarityScore.compareTo(a.similarityScore));
    return results.take(limit).toList();
  }

  double _cosineSimilarity(List<double> v1, List<double> v2) {
    if (v1.isEmpty || v2.isEmpty || v1.length != v2.length) return 0.5;
    double dot = 0.0;
    double norm1 = 0.0;
    double norm2 = 0.0;
    for (int i = 0; i < v1.length; i++) {
      dot += v1[i] * v2[i];
      norm1 += v1[i] * v1[i];
      norm2 += v2[i] * v2[i];
    }
    if (norm1 <= 0 || norm2 <= 0) return 0.5;
    final sim = dot / (sqrt(norm1) * sqrt(norm2));
    return sim.clamp(0.0, 1.0);
  }
}
