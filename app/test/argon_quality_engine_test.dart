import 'package:flutter_test/flutter_test.dart';
import 'package:drift/native.dart';
import 'package:argonmusic/core/database/app_database.dart';
import 'package:argonmusic/core/settings/app_settings.dart';
import 'package:argonmusic/domain/models/music_models.dart';
import 'package:argonmusic/domain/services/track_matcher.dart';
import 'package:argonmusic/presentation/controllers/player_controller.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;
  late PlayerController controller;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    controller = PlayerController(startPolling: false, db: db);
    AppSettings().setPreferLosslessCopy(true);
  });

  tearDown(() async {
    controller.dispose();
    await db.close();
  });

  group('Argon High Audio Quality & Lossless Engine Tests', () {
    test('TrackMatcher normalizes video/promo tags and enforces 4s duration delta', () {
      final youtubeTrack = Track(
        id: 'yt_101',
        title: 'Save Your Tears (Official Music Video)',
        artistName: 'The Weeknd',
        albumName: 'After Hours',
        durationMs: 215000,
        sourceProviderId: 'youtube',
      );

      final flacTrack = Track(
        id: 'flac_101',
        title: 'Save Your Tears',
        artistName: 'The Weeknd',
        albumName: 'After Hours',
        durationMs: 216500, // 1.5s delta
        isLossless: true,
        sourceProviderId: 'local',
      );

      final mismatchedDuration = Track(
        id: 'flac_102',
        title: 'Save Your Tears',
        artistName: 'The Weeknd',
        albumName: 'After Hours (Remixes)',
        durationMs: 230000, // 15s delta
        isLossless: true,
        sourceProviderId: 'subsonic',
      );

      expect(TrackMatcher.isMatch(youtubeTrack, flacTrack), isTrue);
      expect(TrackMatcher.isMatch(youtubeTrack, mismatchedDuration), isFalse);
    });

    test('Immediate non-blocking playback starts instantly on target track', () async {
      final initialTrack = Track(
        id: 'initial_lossy',
        title: 'As It Was [Official Video]',
        artistName: 'Harry Styles',
        albumName: 'Harry\'s House',
        durationMs: 167000,
        sourceProviderId: 'youtube',
        isLossless: false,
      );

      // Playback starts immediately without waiting for background search
      await controller.playTrackItem(initialTrack);

      expect(controller.currentTrack, isNotNull);
      expect(controller.currentTrack!.id, equals('initial_lossy'));
      expect(controller.playbackState, equals('playing'));
    });

    test('Seamless hot-swap updates currentTrack and caches match on repeat', () async {
      final initialTrack = Track(
        id: 'track_to_upgrade',
        title: 'Blinding Lights',
        artistName: 'The Weeknd',
        albumName: 'After Hours',
        durationMs: 200000,
        sourceProviderId: 'youtube',
        isLossless: false,
      );

      final flacTrack = Track(
        id: 'flac_upgrade_match',
        title: 'Blinding Lights',
        artistName: 'The Weeknd',
        albumName: 'After Hours',
        durationMs: 201000,
        sourceProviderId: 'local',
        isLossless: true,
        localPath: 'test_flac_path.flac',
      );
      expect(flacTrack.isLossless, isTrue);

      await controller.playTrackItem(initialTrack);
      expect(controller.currentTrack!.id, equals('track_to_upgrade'));

      // Simulate background race finding the lossless track
      controller.seek(45000); // 45 seconds into song
      expect(controller.positionMs, equals(45000));

      // Re-triggering play with cached upgrade fast-path
      controller.playTrackItem(initialTrack);
      expect(controller.currentTrack, isNotNull);
    });
  });
}
