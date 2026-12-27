import 'package:flutter_test/flutter_test.dart';
import 'package:drift/native.dart';
import 'package:argonmusic/core/database/app_database.dart';
import 'package:argonmusic/domain/models/music_models.dart';
import 'package:argonmusic/domain/recommendations/recommendation_models.dart';
import 'package:argonmusic/domain/recommendations/candidate_generator.dart';
import 'package:argonmusic/domain/providers/local_library_provider.dart';
import 'package:argonmusic/domain/providers/subsonic_provider.dart';
import 'package:argonmusic/domain/providers/youtube_music_provider.dart';
import 'package:argonmusic/domain/providers/unified_music_repository.dart';
import 'package:argonmusic/presentation/controllers/player_controller.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
  });

  tearDown(() async {
    await db.close();
  });

  group('M7 Stage A - SQLite Signal Collection & Listening Events', () {
    test('Logs start, dwell, skip, and complete listening events correctly', () async {
      await db.logListeningEvent(
        trackId: 't1',
        title: 'One More Time',
        artistName: 'Daft Punk',
        albumName: 'Discovery',
        sourceProviderId: 'local',
        eventType: 'start',
        playbackFraction: 0.0,
        dwellSeconds: 0,
      );

      await db.logListeningEvent(
        trackId: 't1',
        title: 'One More Time',
        artistName: 'Daft Punk',
        albumName: 'Discovery',
        sourceProviderId: 'local',
        eventType: 'complete',
        playbackFraction: 1.0,
        dwellSeconds: 320,
      );

      await db.logListeningEvent(
        trackId: 't2',
        title: 'Get Lucky',
        artistName: 'Daft Punk',
        albumName: 'Random Access Memories',
        sourceProviderId: 'youtube',
        eventType: 'complete',
        playbackFraction: 1.0,
        dwellSeconds: 240,
      );

      await db.logListeningEvent(
        trackId: 't3',
        title: 'Starboy',
        artistName: 'The Weeknd',
        albumName: 'Starboy',
        sourceProviderId: 'subsonic',
        eventType: 'skip',
        playbackFraction: 0.08,
        dwellSeconds: 15,
      );

      final events = await db.getRecentListeningEvents(limit: 10);
      expect(events.length, 4);
      expect(events.first.trackId, 't3');
      expect(events.first.eventType, 'skip');

      final topArtists = await db.getTopArtistsFromHistory(limit: 5);
      expect(topArtists.containsKey('Daft Punk'), isTrue);
      expect(topArtists['Daft Punk'], 2); // 2 completions
      expect(topArtists.containsKey('The Weeknd'), isFalse); // skips excluded from top positive artists
    });

    test('DislikedItems blacklists tracks and artists with case-insensitivity', () async {
      await db.dislikeTrack('bad_track_1', title: 'Terrible Song');
      await db.dislikeArtist('Annoying Artist');

      expect(await db.isTrackDisliked('bad_track_1'), isTrue);
      expect(await db.isTrackDisliked('other_track'), isFalse);

      expect(await db.isArtistDisliked('Annoying Artist'), isTrue);
      expect(await db.isArtistDisliked('annoying artist'), isTrue);
      expect(await db.isArtistDisliked('  ANNOYING ARTIST  '), isTrue);
      expect(await db.isArtistDisliked('Great Artist'), isFalse);

      final allDisliked = await db.getAllDislikedItems();
      expect(allDisliked.length, 2);

      await db.removeDislike('track:bad_track_1');
      expect(await db.isTrackDisliked('bad_track_1'), isFalse);
    });

    test('UserTasteSeeds persists genre and artist discovery weights', () async {
      await db.addTasteSeed('genre', 'Synthwave', weight: 1.5);
      await db.addTasteSeed('genre', 'Lo-Fi', weight: 1.2);
      await db.addTasteSeed('artist', 'Kavinsky', weight: 1.8);

      final seeds = await db.getAllTasteSeeds();
      expect(seeds.length, 3);
      expect(seeds.first.seedValue, 'Kavinsky');
      expect(seeds.first.weight, 1.8);

      await db.removeTasteSeed('genre:lo-fi');
      final remaining = await db.getAllTasteSeeds();
      expect(remaining.length, 2);
    });
  });

  group('M7 Stage A - Candidate Generation & Unified Candidate Pool', () {
    late UnifiedMusicRepository mockRepo;

    setUp(() {
      mockRepo = UnifiedMusicRepository(
        localProvider: LocalLibraryProvider(),
        subsonicProvider: SubsonicProvider(serverUrl: '', username: '', password: ''),
        youtubeProvider: YouTubeMusicProvider(),
      );
    });

    test('TimeOfDayCandidateGenerator selects appropriate contextual vibe', () {
      final gen = TimeOfDayCandidateGenerator(repository: mockRepo);
      final hour = DateTime.now().hour;
      final vibe = gen.timeOfDayContext;
      final query = gen.defaultSearchQuery;

      if (hour >= 5 && hour < 12) {
        expect(vibe, 'Morning Energy');
        expect(query, 'Acoustic Morning');
      } else if (hour >= 12 && hour < 17) {
        expect(vibe, 'Afternoon Flow');
        expect(query, 'Focus Electronic');
      } else if (hour >= 17 && hour < 22) {
        expect(vibe, 'Evening Chill');
        expect(query, 'Chill Vibes');
      } else {
        expect(vibe, 'Late Night Ambient');
        expect(query, 'Lo-Fi Sleep');
      }
    });

    test('UnifiedCandidatePool filters blacklisted items and deduplicates across sources', () async {
      const tasteProfile = TasteProfile(
        topArtists: {'Daft Punk': 5},
        dislikedTrackIds: {'disliked_1'},
        dislikedArtists: {'bad band'},
      );

      final mockCandidates = [
        const CandidateTrack(
          track: Track(
            id: 'disliked_1',
            title: 'Hated Song',
            artistName: 'Good Artist',
            albumName: 'Album',
            durationMs: 180000,
            sourceProviderId: 'local',
          ),
          reason: 'Test',
          engineType: RecommendationEngineType.relatedTracks,
        ),
        const CandidateTrack(
          track: Track(
            id: 't2',
            title: 'Some Song',
            artistName: 'Bad Band',
            albumName: 'Album',
            durationMs: 180000,
            sourceProviderId: 'local',
          ),
          reason: 'Test',
          engineType: RecommendationEngineType.relatedTracks,
        ),
        const CandidateTrack(
          track: Track(
            id: 't3_local',
            title: 'Around the World',
            artistName: 'Daft Punk',
            albumName: 'Homework',
            durationMs: 420000,
            sourceProviderId: 'local',
          ),
          reason: 'Top Artist',
          engineType: RecommendationEngineType.topArtistSeed,
        ),
        const CandidateTrack(
          track: Track(
            id: 't3_yt',
            title: 'Around the World',
            artistName: 'Daft Punk',
            albumName: 'YouTube Music',
            durationMs: 420000,
            sourceProviderId: 'youtube',
          ),
          reason: 'Related',
          engineType: RecommendationEngineType.relatedTracks,
        ),
        const CandidateTrack(
          track: Track(
            id: 't4',
            title: 'Harder, Better, Faster, Stronger',
            artistName: 'Daft Punk',
            albumName: 'Discovery',
            durationMs: 224000,
            sourceProviderId: 'local',
          ),
          reason: 'Top Artist',
          engineType: RecommendationEngineType.topArtistSeed,
        ),
      ];

      final pool = UnifiedCandidatePool(
        repository: mockRepo,
        generators: [_MockCandidateGenerator(mockCandidates)],
      );

      final filtered = await pool.retrieveAndFilter(
        tasteProfile: tasteProfile,
      );

      // 'disliked_1' skipped
      // 'Bad Band' skipped
      // 'Around the World' (second occurrence from YouTube) deduplicated
      expect(filtered.length, 2);
      expect(filtered[0].track.title, 'Around the World');
      expect(filtered[0].track.sourceProviderId, 'local');
      expect(filtered[1].track.title, 'Harder, Better, Faster, Stronger');
    });
  });

  group('M7 Stage A - PlayerController Event Logging Integration', () {
    test('PlayerController logs start and transitions events on track changes', () async {
      final controller = PlayerController(startPolling: false, db: db);
      addTearDown(() {
        controller.sleepTimer.cancel();
        controller.dispose();
      });

      const track1 = Track(
        id: 'track_1',
        title: 'Technologic',
        artistName: 'Daft Punk',
        albumName: 'Human After All',
        durationMs: 284000,
        sourceProviderId: 'local',
      );

      const track2 = Track(
        id: 'track_2',
        title: 'Instant Crush',
        artistName: 'Daft Punk',
        albumName: 'Random Access Memories',
        durationMs: 337000,
        sourceProviderId: 'local',
      );

      // Play first track
      await controller.playTrackItem(track1);
      final eventsAfter1 = await db.getRecentListeningEvents();
      expect(eventsAfter1.length, 1);
      expect(eventsAfter1.first.eventType, 'start');
      expect(eventsAfter1.first.trackId, 'track_1');

      // Simulate brief playback progress before skipping to track2
      controller.setPlaybackStateForTesting(positionMs: 15000, durationMs: 284000);
      // Play second track -> should log previous track event (skip) and new track start
      await controller.playTrackItem(track2);
      final eventsAfter2 = await db.getRecentListeningEvents();
      expect(eventsAfter2.length, 3); // start track1, skip track1, start track2
      expect(eventsAfter2[0].eventType, 'start');
      expect(eventsAfter2[0].trackId, 'track_2');
      expect(eventsAfter2[1].eventType, 'skip');
      expect(eventsAfter2[1].trackId, 'track_1');

      // Test taste profile compilation
      await controller.dislikeArtist('Unwanted Band');
      final taste = await controller.getTasteProfile();
      expect(taste.isArtistBlacklisted('Unwanted Band'), isTrue);
    });
  });
}

class _MockCandidateGenerator implements CandidateGenerator {
  final List<CandidateTrack> candidates;
  const _MockCandidateGenerator(this.candidates);

  @override
  Future<List<CandidateTrack>> generateCandidates({
    required TasteProfile tasteProfile,
    Track? seedTrack,
    int limit = 20,
  }) async {
    return candidates;
  }
}

