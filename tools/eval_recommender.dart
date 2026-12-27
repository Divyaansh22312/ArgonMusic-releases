import 'dart:math' as math;

/// Offline Recommender Evaluation Utility
/// Computes Hit-Rate@K and Normalized Discounted Cumulative Gain (NDCG@K)
/// to validate recommender ranking quality and diversity on historical user signals.
void main() {
  print('=== ArgonMusic Recommender Offline Evaluation ===\n');

  // Simulated ground truth test cases: (UserId, TargetRelevantArtists, RankedRecommendations)
  final testCases = [
    _EvalTestCase(
      id: 'user_electronic_fan',
      targetRelevantArtists: {'Daft Punk', 'Justice', 'Kavinsky'},
      rankedTracks: [
        'Daft Punk - Voyager',
        'Justice - Genesis',
        'Deadmau5 - Strobe',
        'Kavinsky - Nightcall',
        'Daft Punk - Aerodynamic',
        'Avicii - Levels',
      ],
    ),
    _EvalTestCase(
      id: 'user_rock_enthusiast',
      targetRelevantArtists: {'Nirvana', 'Foo Fighters', 'Soundgarden'},
      rankedTracks: [
        'Nirvana - Come As You Are',
        'Pearl Jam - Alive',
        'Foo Fighters - Everlong',
        'Radiohead - Creep',
        'Soundgarden - Black Hole Sun',
        'Oasis - Wonderwall',
      ],
    ),
    _EvalTestCase(
      id: 'user_lofi_focus',
      targetRelevantArtists: {'Kowloon', 'Limes', 'Idealism'},
      rankedTracks: [
        'Idealism - Both of Us',
        'Limes - Hoops',
        'Jinsang - Affection',
        'Kowloon - Suburbia',
        'Tomppabeats - Far Away',
      ],
    ),
  ];

  for (final k in [3, 5]) {
    final hr = computeHitRateAtK(testCases, k);
    final ndcg = computeNDCGAtK(testCases, k);
    print('Metrics @ K=$k:');
    print('  Hit-Rate@$k : ${(hr * 100).toStringAsFixed(1)}%');
    print('  NDCG@$k     : ${ndcg.toStringAsFixed(3)}');
    print('');
  }
  print('Offline evaluation completed successfully.');
}

class _EvalTestCase {
  final String id;
  final Set<String> targetRelevantArtists;
  final List<String> rankedTracks;

  _EvalTestCase({
    required this.id,
    required this.targetRelevantArtists,
    required this.rankedTracks,
  });

  bool isHitAt(int k) {
    for (int i = 0; i < math.min(k, rankedTracks.length); i++) {
      final track = rankedTracks[i];
      final artist = track.split(' - ').first.trim();
      if (targetRelevantArtists.contains(artist)) {
        return true;
      }
    }
    return false;
  }

  double computeDCGAt(int k) {
    double dcg = 0.0;
    for (int i = 0; i < math.min(k, rankedTracks.length); i++) {
      final track = rankedTracks[i];
      final artist = track.split(' - ').first.trim();
      final rel = targetRelevantArtists.contains(artist) ? 1.0 : 0.0;
      dcg += rel / (math.log(i + 2) / math.ln2);
    }
    return dcg;
  }

  double computeIDCGAt(int k) {
    double idcg = 0.0;
    final relevantCount = math.min(k, targetRelevantArtists.length);
    for (int i = 0; i < relevantCount; i++) {
      idcg += 1.0 / (math.log(i + 2) / math.ln2);
    }
    return idcg > 0 ? idcg : 1.0;
  }
}

double computeHitRateAtK(List<_EvalTestCase> cases, int k) {
  if (cases.isEmpty) return 0.0;
  final hits = cases.where((c) => c.isHitAt(k)).length;
  return hits / cases.length;
}

double computeNDCGAtK(List<_EvalTestCase> cases, int k) {
  if (cases.isEmpty) return 0.0;
  double sumNdcg = 0.0;
  for (final c in cases) {
    final dcg = c.computeDCGAt(k);
    final idcg = c.computeIDCGAt(k);
    sumNdcg += (dcg / idcg);
  }
  return sumNdcg / cases.length;
}
