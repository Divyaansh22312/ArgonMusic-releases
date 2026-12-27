import '../models/music_models.dart';
import '../providers/unified_music_repository.dart';
import 'recommendation_models.dart';

abstract class CandidateGenerator {
  Future<List<CandidateTrack>> generateCandidates({
    required TasteProfile tasteProfile,
    Track? seedTrack,
    int limit = 20,
  });
}

class RelatedCandidateGenerator implements CandidateGenerator {
  final UnifiedMusicRepository repository;

  const RelatedCandidateGenerator({required this.repository});

  @override
  Future<List<CandidateTrack>> generateCandidates({
    required TasteProfile tasteProfile,
    Track? seedTrack,
    int limit = 20,
  }) async {
    if (seedTrack == null) return [];

    try {
      final related = await repository.resolveRelated(seedTrack);
      return related.take(limit).map((t) {
        return CandidateTrack(
          track: t,
          score: 1.0,
          reason: 'Similar to ${seedTrack.title}',
          engineType: RecommendationEngineType.relatedTracks,
        );
      }).toList();
    } catch (_) {
      return [];
    }
  }
}

class TopArtistsCandidateGenerator implements CandidateGenerator {
  final UnifiedMusicRepository repository;

  const TopArtistsCandidateGenerator({required this.repository});

  @override
  Future<List<CandidateTrack>> generateCandidates({
    required TasteProfile tasteProfile,
    Track? seedTrack,
    int limit = 20,
  }) async {
    if (tasteProfile.topArtists.isEmpty) return [];

    final candidates = <CandidateTrack>[];
    final eligible = tasteProfile.topArtists.keys
        .where((a) => !tasteProfile.isArtistBlacklisted(a))
        .toList();
    if (eligible.isEmpty) return [];

    // Rotate through top & rising artists so recommendations stay dynamic across days
    final offset = eligible.length > 3 ? (DateTime.now().day % eligible.length) : 0;
    final artistsToQuery = <String>[
      eligible.first,
      for (int i = 1; i < eligible.length && i < 5; i++)
        eligible[(i + offset) % eligible.length],
    ].toSet().take(4).toList();

    for (final artist in artistsToQuery) {
      try {
        final searchRes = await repository.unifiedSearch(artist);
        for (final t in searchRes.tracks.take(6)) {
          candidates.add(CandidateTrack(
            track: t,
            score: 0.94,
            reason: 'Because you frequently listen to $artist',
            engineType: RecommendationEngineType.topArtistSeed,
          ));
        }
      } catch (_) {}
    }

    return candidates.take(limit).toList();
  }
}

class TimeOfDayCandidateGenerator implements CandidateGenerator {
  final UnifiedMusicRepository repository;

  const TimeOfDayCandidateGenerator({required this.repository});

  String get timeOfDayContext {
    final hour = DateTime.now().hour;
    if (hour >= 5 && hour < 12) return 'Morning Energy';
    if (hour >= 12 && hour < 17) return 'Afternoon Flow';
    if (hour >= 17 && hour < 22) return 'Evening Chill';
    return 'Late Night Ambient';
  }

  String get defaultSearchQuery {
    final hour = DateTime.now().hour;
    if (hour >= 5 && hour < 12) return 'Acoustic Morning';
    if (hour >= 12 && hour < 17) return 'Focus Electronic';
    if (hour >= 17 && hour < 22) return 'Chill Vibes';
    return 'Lo-Fi Sleep';
  }

  String personalizedQueryFor(TasteProfile tasteProfile) {
    final hour = DateTime.now().hour;
    final mood = hour >= 5 && hour < 12
        ? 'morning'
        : (hour >= 12 && hour < 17 ? 'focus' : (hour >= 17 && hour < 22 ? 'evening chill' : 'late night'));
    if (tasteProfile.seedGenres.isNotEmpty) {
      final genre = tasteProfile.seedGenres[DateTime.now().day % tasteProfile.seedGenres.length];
      return '$genre $mood songs';
    }
    if (tasteProfile.topArtists.isNotEmpty) {
      final artists = tasteProfile.topArtists.keys.toList();
      final artist = artists[DateTime.now().day % artists.length];
      return '$artist $mood mix';
    }
    return defaultSearchQuery;
  }

  @override
  Future<List<CandidateTrack>> generateCandidates({
    required TasteProfile tasteProfile,
    Track? seedTrack,
    int limit = 20,
  }) async {
    final query = personalizedQueryFor(tasteProfile);
    final contextName = timeOfDayContext;

    try {
      final res = await repository.unifiedSearch(query);
      return res.tracks.take(limit).map((t) {
        final artistNote = t.artistName.isNotEmpty ? ' from ${t.artistName}' : '';
        return CandidateTrack(
          track: t,
          score: 0.8,
          reason: 'Suggested for $contextName$artistNote',
          engineType: RecommendationEngineType.timeOfDay,
        );
      }).toList();
    } catch (_) {
      return [];
    }
  }
}

class YouTubeHistoryCandidateGenerator implements CandidateGenerator {
  final UnifiedMusicRepository repository;

  const YouTubeHistoryCandidateGenerator({required this.repository});

  @override
  Future<List<CandidateTrack>> generateCandidates({
    required TasteProfile tasteProfile,
    Track? seedTrack,
    int limit = 20,
  }) async {
    // If seed track present, use it; otherwise pick user's top artist
    final targetArtist = seedTrack?.artistName ??
        (tasteProfile.topArtists.isNotEmpty ? tasteProfile.topArtists.keys.first : null);
    if (targetArtist == null || targetArtist.isEmpty) return [];

    try {
      final results = await repository.unifiedSearch(targetArtist);
      return results.tracks.take(limit).map((t) {
        return CandidateTrack(
          track: t,
          score: 0.95,
          reason: 'Because you listened to $targetArtist on Streaming',
          engineType: RecommendationEngineType.youtubeHistory,
        );
      }).toList();
    } catch (_) {
      return [];
    }
  }
}

class LibraryNeighborsCandidateGenerator implements CandidateGenerator {
  final UnifiedMusicRepository repository;

  const LibraryNeighborsCandidateGenerator({required this.repository});

  @override
  Future<List<CandidateTrack>> generateCandidates({
    required TasteProfile tasteProfile,
    Track? seedTrack,
    int limit = 20,
  }) async {
    if (seedTrack == null && tasteProfile.topArtists.isEmpty) return [];
    final query = seedTrack?.artistName ?? tasteProfile.topArtists.keys.first;

    try {
      final res = await repository.unifiedSearch(query);
      return res.tracks.where((t) => t.isLossless || t.sourceProviderId == 'local').take(limit).map((t) {
        return CandidateTrack(
          track: t,
          score: 0.88,
          reason: 'Library lossless neighbor: ${t.artistName}',
          engineType: RecommendationEngineType.localLibraryNeighbor,
        );
      }).toList();
    } catch (_) {
      return [];
    }
  }
}

class ColdStartCandidateGenerator implements CandidateGenerator {
  final UnifiedMusicRepository repository;

  const ColdStartCandidateGenerator({required this.repository});

  @override
  Future<List<CandidateTrack>> generateCandidates({
    required TasteProfile tasteProfile,
    Track? seedTrack,
    int limit = 20,
  }) async {
    // Only emit generic cold-start artists when the listener has no personal taste signals yet.
    if (tasteProfile.topArtists.isNotEmpty ||
        tasteProfile.seedGenres.isNotEmpty ||
        seedTrack != null) {
      return const [];
    }

    // Curated high-relevance diverse genres for initial taste onboarding
    const coldSeeds = ['Daft Punk', 'Hans Zimmer', 'Tycho', 'Nils Frahm', 'CHVRCHES'];
    final candidates = <CandidateTrack>[];

    for (final seed in coldSeeds) {
      try {
        final res = await repository.unifiedSearch(seed);
        if (res.tracks.isNotEmpty) {
          final t = res.tracks.first;
          candidates.add(CandidateTrack(
            track: t,
            score: 0.75,
            reason: 'Trending Discovery • ${t.artistName}',
            engineType: RecommendationEngineType.coldStart,
          ));
        }
      } catch (_) {}
      if (candidates.length >= limit) break;
    }

    return candidates;
  }
}

class GenreTasteCandidateGenerator implements CandidateGenerator {
  final UnifiedMusicRepository repository;

  const GenreTasteCandidateGenerator({required this.repository});

  @override
  Future<List<CandidateTrack>> generateCandidates({
    required TasteProfile tasteProfile,
    Track? seedTrack,
    int limit = 20,
  }) async {
    if (tasteProfile.seedGenres.isEmpty) return [];

    final candidates = <CandidateTrack>[];
    final targetGenres = tasteProfile.seedGenres.take(3).toList();

    for (final genre in targetGenres) {
      try {
        final query = '$genre songs';
        final searchRes = await repository.unifiedSearch(query);
        for (final t in searchRes.tracks.take(5)) {
          candidates.add(CandidateTrack(
            track: t,
            score: 0.95,
            reason: 'From your genre: $genre',
            engineType: RecommendationEngineType.tasteSeed,
          ));
        }
      } catch (_) {}
      if (candidates.length >= limit) break;
    }

    return candidates;
  }
}

class UnifiedCandidatePool {
  final UnifiedMusicRepository repository;
  final List<CandidateGenerator> generators;

  UnifiedCandidatePool({
    required this.repository,
    List<CandidateGenerator>? generators,
  }) : generators = generators ??
            [
              RelatedCandidateGenerator(repository: repository),
              GenreTasteCandidateGenerator(repository: repository),
              TopArtistsCandidateGenerator(repository: repository),
              TimeOfDayCandidateGenerator(repository: repository),
              YouTubeHistoryCandidateGenerator(repository: repository),
              LibraryNeighborsCandidateGenerator(repository: repository),
              ColdStartCandidateGenerator(repository: repository),
            ];

  bool _isDisallowedTrack(Track t) {
    if (t.artistName.trim().isEmpty) return true;
    final art = t.artistName.trim().toLowerCase();
    if (art == 'song' || art == 'video' || art.endsWith(' views') || art.endsWith(' view') || art.endsWith(' ago')) {
      return true;
    }
    if (t.durationMs > 0 && (t.durationMs < 50000 || t.durationMs > 720000)) {
      return true;
    }
    final title = t.title.toLowerCase();
    if (title.contains('8 hour') ||
        title.contains('8-hour') ||
        title.contains('10 hour') ||
        title.contains('10-hour') ||
        title.contains('12 hour') ||
        title.contains('hours of') ||
        title.contains('full album') ||
        title.contains('podcast') ||
        title.contains('audiobook') ||
        title.contains('relaxing music mix') ||
        title.contains('study music mix') ||
        title.contains('deep focus mix')) {
      return true;
    }
    return false;
  }

  Future<List<CandidateTrack>> retrieveAndFilter({
    required TasteProfile tasteProfile,
    Track? seedTrack,
    int maxCandidates = 50,
  }) async {
    final futures = generators.map(
      (g) => g
          .generateCandidates(
            tasteProfile: tasteProfile,
            seedTrack: seedTrack,
            limit: 25,
          )
          .timeout(
            const Duration(seconds: 6),
            onTimeout: () => <CandidateTrack>[],
          )
          .catchError((_) => <CandidateTrack>[]),
    );

    final results = await Future.wait(futures);
    final allCandidates = <CandidateTrack>[];
    for (final batch in results) {
      allCandidates.addAll(batch);
    }

    // Deduplicate and filter blacklisted items
    final seenKeys = <String>{};
    final filtered = <CandidateTrack>[];

    for (final candidate in allCandidates) {
      final t = candidate.track;

      // Filter out non-song videos, podcasts, bad duration, invalid artist
      if (_isDisallowedTrack(t)) continue;

      // Check blacklist
      if (tasteProfile.isTrackBlacklisted(t.id)) continue;
      if (tasteProfile.isArtistBlacklisted(t.artistName)) continue;

      // Normalize key: title + artist
      final normKey = '${t.title.toLowerCase().trim()}_${t.artistName.toLowerCase().trim()}';
      if (seenKeys.contains(normKey)) continue;
      seenKeys.add(normKey);

      filtered.add(candidate);
      if (filtered.length >= maxCandidates) break;
    }

    return filtered;
  }
}
