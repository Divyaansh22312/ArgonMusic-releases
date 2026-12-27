import 'package:flutter_test/flutter_test.dart';
import 'package:drift/native.dart';
import 'package:argonmusic/core/database/app_database.dart';
import 'package:argonmusic/domain/models/music_models.dart';
import 'package:argonmusic/domain/recommendations/recommendation_models.dart';
import 'package:argonmusic/domain/recommendations/recommendation_ranker.dart';
import 'package:argonmusic/domain/recommendations/mmr_diversifier.dart';
import 'package:argonmusic/domain/recommendations/prompt_mix_generator.dart';
import 'package:argonmusic/domain/providers/local_library_provider.dart';
import 'package:argonmusic/domain/providers/subsonic_provider.dart';
import 'package:argonmusic/domain/providers/youtube_music_provider.dart';
import 'package:argonmusic/domain/providers/unified_music_repository.dart';
import 'package:argonmusic/presentation/controllers/player_controller.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('M7 Stage B - RecommendationRanker Scoring Tests', () {
    const ranker = RecommendationRanker(
      artistAffinityWeight: 0.5,
      losslessBonus: 0.2,
      fatiguePenaltyWeight: 0.4,
    );

    const tasteProfile = TasteProfile(
      topArtists: {'Daft Punk': 10, 'Justice': 4},
      dislikedTrackIds: {'disliked_track'},
      dislikedArtists: {'bad artist'},
    );

    final trackFavorite = const CandidateTrack(
      track: Track(
        id: 't_fav',
        title: 'Voyager',
        artistName: 'Daft Punk',
        albumName: 'Discovery',
        durationMs: 227000,
        sourceProviderId: 'local',
        isLossless: true,
      ),
      score: 1.0,
      reason: 'Related',
      engineType: RecommendationEngineType.relatedTracks,
    );

    final trackLossless = const CandidateTrack(
      track: Track(
        id: 't_lossless',
        title: 'Genesis',
        artistName: 'Justice',
        albumName: 'Cross',
        durationMs: 234000,
        sourceProviderId: 'local',
        isLossless: true,
      ),
      score: 0.8,
      reason: 'Top Artist',
      engineType: RecommendationEngineType.topArtistSeed,
    );

    final trackUnknown = const CandidateTrack(
      track: Track(
        id: 't_unknown',
        title: 'New Horizons',
        artistName: 'Unknown Artist',
        albumName: 'Discovery',
        durationMs: 180000,
        sourceProviderId: 'youtube',
        isLossless: false,
      ),
      score: 0.8,
      reason: 'Explore',
      engineType: RecommendationEngineType.relatedTracks,
    );

    final trackDisliked = const CandidateTrack(
      track: Track(
        id: 'disliked_track',
        title: 'Spam Track',
        artistName: 'Spam Artist',
        albumName: 'Spam',
        durationMs: 120000,
        sourceProviderId: 'youtube',
      ),
      score: 1.0,
      reason: 'Explore',
      engineType: RecommendationEngineType.relatedTracks,
    );

    test('Ranks favorite artist higher and filters out blacklisted tracks', () {
      final ranked = ranker.rankCandidates(
        candidates: [trackUnknown, trackFavorite, trackDisliked, trackLossless],
        tasteProfile: tasteProfile,
        preferLossless: true,
      );

      // Blacklisted track must be completely filtered out
      expect(ranked.any((c) => c.track.id == 'disliked_track'), isFalse);
      expect(ranked.length, 3);

      // Favorite artist + lossless bonus should rank first
      expect(ranked[0].track.artistName, 'Daft Punk');
      expect(ranked[0].finalScore, greaterThan(1.5)); // 1.0 base + 0.5 affinity + 0.2 lossless
      expect(ranked[0].explainableReason, contains('Daft Punk'));

      // Justice should rank second (4/10 * 0.5 + 0.2 lossless)
      expect(ranked[1].track.artistName, 'Justice');
      expect(ranked[2].track.artistName, 'Unknown Artist');
    });

    test('Applies fatigue penalty to tracks in active queue or recently played', () {
      final ranked = ranker.rankCandidates(
        candidates: [trackFavorite, trackUnknown],
        tasteProfile: tasteProfile,
        activeQueue: [trackFavorite.track], // Track is already in active queue
      );

      final favoriteWithFatigue = ranked.firstWhere((c) => c.track.id == 't_fav');
      // Score penalized by fatiguePenaltyWeight (0.4)
      expect(favoriteWithFatigue.finalScore, lessThan(1.5));
    });
  });

  group('M7 Stage B - MMR Diversifier Tests', () {
    const diversifier = MmrDiversifier(
      lambda: 0.7,
      maxTracksPerArtist: 2,
    );

    // 5 Daft Punk tracks, 2 Justice tracks, 2 Kavinsky tracks
    final daftPunkTracks = List.generate(
      5,
      (i) => ScoredCandidate(
        candidate: CandidateTrack(
          track: Track(
            id: 'dp_$i',
            title: 'Daft Punk Song $i',
            artistName: 'Daft Punk',
            albumName: 'Discovery',
            durationMs: 200000,
            sourceProviderId: 'local',
          ),
          score: 1.0 - (i * 0.05),
          reason: 'Top Artist',
          engineType: RecommendationEngineType.topArtistSeed,
        ),
        finalScore: 2.0 - (i * 0.05), // High scores
        explainableReason: 'Top Artist',
      ),
    );

    final justiceTracks = List.generate(
      2,
      (i) => ScoredCandidate(
        candidate: CandidateTrack(
          track: Track(
            id: 'just_$i',
            title: 'Justice Song $i',
            artistName: 'Justice',
            albumName: 'Cross',
            durationMs: 210000,
            sourceProviderId: 'local',
          ),
          score: 0.8,
          reason: 'Related',
          engineType: RecommendationEngineType.relatedTracks,
        ),
        finalScore: 1.4 - (i * 0.05),
        explainableReason: 'Related',
      ),
    );

    final kavinskyTracks = List.generate(
      2,
      (i) => ScoredCandidate(
        candidate: CandidateTrack(
          track: Track(
            id: 'kav_$i',
            title: 'Kavinsky Song $i',
            artistName: 'Kavinsky',
            albumName: 'OutRun',
            durationMs: 190000,
            sourceProviderId: 'local',
          ),
          score: 0.75,
          reason: 'Related',
          engineType: RecommendationEngineType.relatedTracks,
        ),
        finalScore: 1.2 - (i * 0.05),
        explainableReason: 'Related',
      ),
    );

    test('Enforces hard artist cap (max 2 tracks per artist) and introduces diversity', () {
      final allCandidates = [...daftPunkTracks, ...justiceTracks, ...kavinskyTracks];

      final diversified = diversifier.diversify(
        rankedCandidates: allCandidates,
        targetCount: 6,
      );

      expect(diversified.length, 6);

      // Verify artist distribution
      final counts = <String, int>{};
      for (final c in diversified) {
        counts[c.track.artistName] = (counts[c.track.artistName] ?? 0) + 1;
      }

      // Even though all 5 Daft Punk tracks had higher scores than Justice and Kavinsky,
      // MMR capped Daft Punk at 2 tracks and included the other artists!
      expect(counts['Daft Punk'], 2);
      expect(counts['Justice'], 2);
      expect(counts['Kavinsky'], 2);
    });
  });

  group('M7 Stage B - PromptMixGenerator Semantic Parsing Tests', () {
    late UnifiedMusicRepository mockRepo;
    late PromptMixGenerator generator;

    setUp(() {
      mockRepo = UnifiedMusicRepository(
        localProvider: LocalLibraryProvider(),
        subsonicProvider: SubsonicProvider(serverUrl: '', username: '', password: ''),
        youtubeProvider: YouTubeMusicProvider(),
      );
      generator = PromptMixGenerator(repository: mockRepo);
    });

    test('Parses "chill lo-fi no vocals" correctly', () {
      final intent = generator.parsePrompt('chill lo-fi no vocals');
      expect(intent.primaryGenre, 'Lo-Fi');
      expect(intent.mood, 'Chill');
      expect(intent.preferInstrumental, isTrue);
      expect(intent.optimizedSearchQuery, contains('Lo-Fi'));
      expect(intent.optimizedSearchQuery, contains('Instrumental'));
    });

    test('Parses "energetic synthwave gym workout" correctly', () {
      final intent = generator.parsePrompt('energetic synthwave gym workout');
      expect(intent.primaryGenre, 'Synthwave');
      expect(intent.mood, 'Energetic');
      expect(intent.activity, 'Workout');
      expect(intent.optimizedSearchQuery, contains('Synthwave'));
      expect(intent.optimizedSearchQuery, contains('Workout'));
    });

    test('Parses "90s grunge rock road trip" correctly', () {
      final intent = generator.parsePrompt('90s grunge rock road trip');
      expect(intent.primaryGenre, 'Rock');
      expect(intent.decade, '90s');
      expect(intent.activity, 'Road Trip');
      expect(intent.optimizedSearchQuery, contains('Rock'));
      expect(intent.optimizedSearchQuery, contains('90s'));
    });
  });

  group('M7 Stage B - PlayerController Smart Radio & Prompt Mix End-to-End', () {
    late AppDatabase db;
    late PlayerController controller;

    setUp(() {
      db = AppDatabase(NativeDatabase.memory());
      controller = PlayerController(startPolling: false, db: db);
    });

    tearDown(() async {
      controller.sleepTimer.cancel();
      controller.dispose();
    });

    test('generatePromptMix returns personalized shelf with explainable reason', () async {
      final shelf = await controller.generatePromptMix('chill lo-fi beats');
      expect(shelf.id, contains('prompt_mix'));
      expect(shelf.title, contains('Lo-Fi'));
      expect(shelf.subtitle, contains('Personalized mix'));
    });

    test('startSmartRadio seeds playback queue with seed track and diverse tracks', () async {
      const seed = Track(
        id: 'seed_1',
        title: 'Get Lucky',
        artistName: 'Daft Punk',
        albumName: 'Random Access Memories',
        durationMs: 248000,
        sourceProviderId: 'local',
      );

      final radioTracks = await controller.startSmartRadio(seed, limit: 10);
      expect(radioTracks.isNotEmpty, isTrue);
      expect(radioTracks.first.id, 'seed_1');
      expect(controller.currentTrack?.id, 'seed_1');
      expect(controller.queue.first.id, 'seed_1');
    });
  });
}
