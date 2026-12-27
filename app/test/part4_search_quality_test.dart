import 'package:flutter_test/flutter_test.dart';
import 'package:drift/native.dart';
import 'package:argonmusic/domain/models/music_models.dart';
import 'package:argonmusic/domain/recommendations/candidate_generator.dart';
import 'package:argonmusic/domain/recommendations/recommendation_models.dart';
import 'package:argonmusic/domain/providers/unified_music_repository.dart';
import 'package:argonmusic/presentation/controllers/player_controller.dart';
import 'package:argonmusic/core/database/app_database.dart';

class MockCandidateRepo implements UnifiedMusicRepository {
  String lastSearchQuery = '';

  @override
  Future<SearchResults> unifiedSearch(String query) async {
    lastSearchQuery = query;
    return SearchResults(tracks: [
      const Track(
        id: 'valid_1',
        title: 'Starboy',
        artistName: 'The Weeknd',
        albumName: 'Starboy',
        durationMs: 230000, // 3m 50s (valid)
        sourceProviderId: 'youtube',
      ),
      const Track(
        id: 'too_long_1',
        title: '8 Hour Deep Sleep Rain Sounds',
        artistName: 'Rainy Day',
        albumName: 'Sleep',
        durationMs: 28800000, // 8 hours (invalid)
        sourceProviderId: 'youtube',
      ),
      const Track(
        id: 'too_short_1',
        title: 'Intro Meme Clip',
        artistName: 'Meme Central',
        albumName: 'Memes',
        durationMs: 15000, // 15 seconds (invalid)
        sourceProviderId: 'youtube',
      ),
      const Track(
        id: 'bad_artist_1',
        title: 'Some Track',
        artistName: '2 years ago', // Date as artist (invalid)
        albumName: '',
        durationMs: 200000,
        sourceProviderId: 'youtube',
      ),
      const Track(
        id: 'podcast_1',
        title: 'Tech Talk Podcast Episode 42',
        artistName: 'Tech Host',
        albumName: 'Podcast',
        durationMs: 3600000, // 1 hour (invalid)
        sourceProviderId: 'youtube',
      ),
    ]);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Part 4: Search and Suggestion Quality Tests', () {
    test('UnifiedCandidatePool filters out 8-hour, podcasts, bad durations, date artists', () async {
      final mockRepo = MockCandidateRepo();
      final pool = UnifiedCandidatePool(
        repository: mockRepo,
        generators: [
          TopArtistsCandidateGenerator(repository: mockRepo),
        ],
      );

      final tasteProfile = TasteProfile(
        topArtists: {'The Weeknd': 10},
      );

      final candidates = await pool.retrieveAndFilter(
        tasteProfile: tasteProfile,
        maxCandidates: 10,
      );

      // Only valid_1 ('Starboy' by 'The Weeknd') should survive
      expect(candidates.length, 1);
      expect(candidates.first.track.id, 'valid_1');
      expect(candidates.first.track.title, 'Starboy');
      expect(candidates.first.track.artistName, 'The Weeknd');
    });

    test('YouTubeHistoryCandidateGenerator does not append "live mix"', () async {
      final mockRepo = MockCandidateRepo();
      final gen = YouTubeHistoryCandidateGenerator(repository: mockRepo);

      final tasteProfile = TasteProfile(
        topArtists: {'Daft Punk': 5},
      );

      await gen.generateCandidates(tasteProfile: tasteProfile);

      expect(mockRepo.lastSearchQuery, 'Daft Punk');
      expect(mockRepo.lastSearchQuery.contains('live mix'), isFalse);
    });

    testWidgets('PlayerController dislikeTrack persists and blocks track in taste profile', (tester) async {
      final db = AppDatabase(NativeDatabase.memory());
      final controller = PlayerController(startPolling: false, db: db);

      final testTrack = const Track(
        id: 'track_rec_1',
        title: 'Get Lucky',
        artistName: 'Daft Punk',
        albumName: 'Random Access Memories',
        durationMs: 248000,
        sourceProviderId: 'youtube',
      );

      // Dislike the track
      await controller.dislikeTrack(testTrack);
      final isDisliked = await controller.isTrackDisliked('track_rec_1');
      expect(isDisliked, isTrue);

      // Taste profile must blacklist the disliked track
      final tasteProfile = await controller.getTasteProfile();
      expect(tasteProfile.isTrackBlacklisted('track_rec_1'), isTrue);

      controller.dispose();
      await db.close();
    });
  });
}
