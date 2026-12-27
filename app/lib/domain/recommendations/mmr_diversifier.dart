import 'dart:math' as math;
import 'recommendation_ranker.dart';

class MmrDiversifier {
  final double lambda;
  final int maxTracksPerArtist;

  const MmrDiversifier({
    this.lambda = 0.7,
    this.maxTracksPerArtist = 2,
  });

  List<ScoredCandidate> diversify({
    required List<ScoredCandidate> rankedCandidates,
    int targetCount = 15,
  }) {
    if (rankedCandidates.isEmpty) return const [];
    if (rankedCandidates.length <= targetCount && maxTracksPerArtist <= 0) {
      return rankedCandidates;
    }

    final pool = List<ScoredCandidate>.from(rankedCandidates);
    final selected = <ScoredCandidate>[];
    final artistCounts = <String, int>{};

    // Normalize scores in the pool to [0.0, 1.0] for fair MMR balance
    final maxScore = pool.map((c) => c.finalScore).fold(-1000.0, math.max);
    final minScore = pool.map((c) => c.finalScore).fold(1000.0, math.min);
    final scoreRange = (maxScore - minScore) > 0.0001 ? (maxScore - minScore) : 1.0;

    double normScore(ScoredCandidate c) => ((c.finalScore - minScore) / scoreRange).clamp(0.0, 1.0);

    while (selected.length < targetCount && pool.isNotEmpty) {
      int bestIndex = -1;
      double bestMmrScore = -double.infinity;

      for (int i = 0; i < pool.length; i++) {
        final candidate = pool[i];
        final artistKey = candidate.track.artistName.toLowerCase().trim();

        // Enforce hard artist limit constraint
        if (maxTracksPerArtist > 0 &&
            (artistCounts[artistKey] ?? 0) >= maxTracksPerArtist) {
          continue;
        }

        final relevance = normScore(candidate);

        // Compute maximum similarity to already selected candidates
        double maxSim = 0.0;
        if (selected.isNotEmpty) {
          for (final s in selected) {
            final sim = _computeSimilarity(candidate, s);
            if (sim > maxSim) {
              maxSim = sim;
            }
          }
        }

        final mmrScore = (lambda * relevance) - ((1.0 - lambda) * maxSim);

        if (mmrScore > bestMmrScore) {
          bestMmrScore = mmrScore;
          bestIndex = i;
        }
      }

      // If hard constraint eliminated all remaining items, relax constraint or break
      if (bestIndex == -1) {
        if (pool.isNotEmpty && selected.length < targetCount) {
          // Fall back to best remaining candidate by raw score
          bestIndex = 0;
        } else {
          break;
        }
      }

      final chosen = pool.removeAt(bestIndex);
      selected.add(chosen);

      final chosenArtist = chosen.track.artistName.toLowerCase().trim();
      artistCounts[chosenArtist] = (artistCounts[chosenArtist] ?? 0) + 1;
    }

    return selected;
  }

  double _computeSimilarity(ScoredCandidate a, ScoredCandidate b) {
    final aArtist = a.track.artistName.toLowerCase().trim();
    final bArtist = b.track.artistName.toLowerCase().trim();

    if (aArtist == bArtist) {
      return 1.0;
    }

    final aAlbum = a.track.albumName.toLowerCase().trim();
    final bAlbum = b.track.albumName.toLowerCase().trim();
    if (aAlbum.isNotEmpty && aAlbum == bAlbum) {
      return 0.6;
    }

    if (a.track.sourceProviderId == b.track.sourceProviderId) {
      return 0.15;
    }

    return 0.0;
  }
}
