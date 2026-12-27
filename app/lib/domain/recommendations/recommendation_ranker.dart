import 'dart:math' as math;
import '../../core/database/app_database.dart';
import '../models/music_models.dart';
import 'recommendation_models.dart';

class ScoredCandidate {
  final CandidateTrack candidate;
  final double finalScore;
  final String explainableReason;

  const ScoredCandidate({
    required this.candidate,
    required this.finalScore,
    required this.explainableReason,
  });

  Track get track => candidate.track;
}

class RecommendationRanker {
  final double artistAffinityWeight;
  final double recencyDecayHalfLifeDays;
  final double losslessBonus;
  final double fatiguePenaltyWeight;

  const RecommendationRanker({
    this.artistAffinityWeight = 0.45,
    this.recencyDecayHalfLifeDays = 14.0,
    this.losslessBonus = 0.15,
    this.fatiguePenaltyWeight = 0.35,
  });

  List<ScoredCandidate> rankCandidates({
    required List<CandidateTrack> candidates,
    required TasteProfile tasteProfile,
    List<ListeningEvent> recentHistory = const [],
    List<Track> activeQueue = const [],
    bool preferLossless = false,
  }) {
    if (candidates.isEmpty) return const [];

    final now = DateTime.now();
    final activeQueueIds = activeQueue.map((t) => t.id).toSet();

    // Map recent history track IDs and artist counts with recency decay
    final artistAffinityScores = <String, double>{};
    final recentTrackPlayTime = <String, DateTime>{};

    final maxTopArtistCount = tasteProfile.topArtists.values.fold(1, math.max);

    for (final event in recentHistory) {
      final artistKey = event.artistName.toLowerCase().trim();
      final ageDays = now.difference(event.timestamp).inMinutes / (24 * 60);
      final decay = math.exp(-0.693 * (ageDays / recencyDecayHalfLifeDays));

      double eventWeight = 0.0;
      switch (event.eventType) {
        case 'complete':
          eventWeight = 3.0;
          break;
        case 'dwell':
          eventWeight = 1.5;
          break;
        case 'skip':
          eventWeight = -2.5;
          break;
        default:
          eventWeight = 0.5;
      }

      artistAffinityScores[artistKey] = (artistAffinityScores[artistKey] ?? 0.0) + (eventWeight * decay);
      if (!recentTrackPlayTime.containsKey(event.trackId) ||
          event.timestamp.isAfter(recentTrackPlayTime[event.trackId]!)) {
        recentTrackPlayTime[event.trackId] = event.timestamp;
      }
    }

    final scored = <ScoredCandidate>[];

    for (final candidate in candidates) {
      final t = candidate.track;

      // Filter out blacklisted items
      if (tasteProfile.isTrackBlacklisted(t.id) ||
          tasteProfile.isArtistBlacklisted(t.artistName)) {
        continue;
      }

      double score = candidate.score;
      String reason = candidate.reason;

      // 1. Artist Affinity + Completion-Rate Signal
      final artistKey = t.artistName.toLowerCase().trim();
      final historyAffinity = artistAffinityScores[artistKey] ?? 0.0;
      final topArtistCount = tasteProfile.topArtists[t.artistName] ?? 0;

      if (topArtistCount > 0) {
        final norm = (topArtistCount / maxTopArtistCount).clamp(0.0, 1.0);
        score += norm * artistAffinityWeight;
        if (reason.isEmpty || reason == 'Test' || reason == 'Related' || reason == 'Explore') {
          reason = 'Because you often listen to ${t.artistName}';
        }
      } else if (historyAffinity > 0) {
        score += math.min(historyAffinity / 8.0, 1.0) * (artistAffinityWeight * 0.78);
      } else if (historyAffinity < -2.0) {
        // Skipped recently
        score -= 0.35;
      }

      // 1b. Fresh Discovery & Time-of-Day Context Bonus
      final isFreshTrack = !recentTrackPlayTime.containsKey(t.id);
      if (isFreshTrack && (topArtistCount > 0 || historyAffinity > 0.5)) {
        // Reward unheard tracks by loved artists for exciting discovery!
        score += 0.14;
      }
      final hour = now.hour;
      final titleLower = t.title.toLowerCase();
      if (hour >= 22 || hour < 5) {
        if (titleLower.contains('night') || titleLower.contains('chill') || titleLower.contains('acoustic') || titleLower.contains('lofi')) {
          score += 0.08;
        }
      } else if (hour >= 6 && hour <= 11) {
        if (titleLower.contains('sun') || titleLower.contains('morning') || titleLower.contains('energy')) {
          score += 0.06;
        }
      }

      // 1c. Quality hygiene: down-rank low-quality karaoke/ringtone/1-hour noise in recommendations
      if (titleLower.contains('karaoke') ||
          titleLower.contains('ringtone') ||
          titleLower.contains('8d audio') ||
          titleLower.contains('1 hour')) {
        score -= 0.55;
      }

      // 2. Lossless Bonus
      if (preferLossless && t.isLossless) {
        score += losslessBonus;
      }

      // 3. Fatigue Penalty (recently played or in active queue)
      if (activeQueueIds.contains(t.id)) {
        score -= fatiguePenaltyWeight;
      }
      if (recentTrackPlayTime.containsKey(t.id)) {
        final hoursAgo = now.difference(recentTrackPlayTime[t.id]!).inMinutes / 60.0;
        if (hoursAgo < 2.0) {
          score -= fatiguePenaltyWeight * 1.5;
        } else if (hoursAgo < 24.0) {
          score -= fatiguePenaltyWeight * 0.5;
        }
      }

      scored.add(ScoredCandidate(
        candidate: candidate,
        finalScore: score,
        explainableReason: reason,
      ));
    }

    // Sort descending by finalScore, then enforce subtle artist diversity (spread consecutive repeats)
    scored.sort((a, b) => b.finalScore.compareTo(a.finalScore));

    final List<ScoredCandidate> diversified = [];
    final List<ScoredCandidate> deferred = [];
    String? prevArtist;
    for (final item in scored) {
      final art = item.candidate.track.artistName.toLowerCase().trim();
      if (art.isNotEmpty && art == prevArtist && deferred.length < 10) {
        deferred.add(item);
      } else {
        diversified.add(item);
        prevArtist = art;
      }
    }
    diversified.addAll(deferred);
    return diversified;
  }
}
