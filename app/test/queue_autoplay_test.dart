import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:drift/native.dart';
import 'package:argonmusic/core/database/app_database.dart';
import 'package:argonmusic/core/settings/app_settings.dart';
import 'package:argonmusic/domain/models/music_models.dart';
import 'package:argonmusic/domain/models/quality_tier.dart';
import 'package:argonmusic/domain/providers/unified_music_repository.dart';
import 'package:argonmusic/presentation/controllers/player_controller.dart';
import 'package:argonmusic/presentation/shell/right_panel.dart';

import 'package:argonmusic/domain/providers/local_library_provider.dart';
import 'package:argonmusic/domain/providers/subsonic_provider.dart';
import 'package:argonmusic/domain/providers/youtube_music_provider.dart';

class MockUnifiedMusicRepo extends Fake implements UnifiedMusicRepository {
  int relatedCallCount = 0;

  @override
  final LocalLibraryProvider localProvider = LocalLibraryProvider();
  @override
  final SubsonicProvider subsonicProvider = SubsonicProvider(serverUrl: '', username: '', password: '');
  @override
  final YouTubeMusicProvider youtubeProvider = YouTubeMusicProvider();

  @override
  Future<AudioStreamSource> resolveStream(
    Track track,
    AudioQualityTier quality, {
    bool skipJioSaavn = false,
    bool skipLosslessModules = false,
  }) async {
    return AudioStreamSource(
      url: 'test://${track.id}',
      isLocalFile: false,
      codec: 'opus',
      bitrateKbps: 160,
      sampleRate: 48000,
      bitDepth: 16,
      isLossless: false,
      durationMs: 180000,
    );
  }

  @override
  Future<List<Track>> resolveRelated(Track track) async {
    relatedCallCount++;
    return List.generate(10, (i) {
      final trackNum = (relatedCallCount * 10) + i;
      return Track(
        id: 'auto_track_$trackNum',
        title: 'Auto Track $trackNum',
        artistName: 'Artist $trackNum',
        albumName: 'Album $trackNum',
        durationMs: 180000 + (i * 1000), // 3 min real song
        coverUrl: 'https://example.com/cover$trackNum.jpg',
        sourceProviderId: 'youtube',
      );
    });
  }

  @override
  Future<SearchResults> unifiedSearch(String query) async {
    return const SearchResults(tracks: [], albums: [], artists: [], playlists: []);
  }

  @override
  Future<Track?> findLosslessMatch(Track track, {bool includeRemoteModules = true}) async => null;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;
  late PlayerController controller;
  late MockUnifiedMusicRepo mockRepo;

  setUp(() {
    AppSettings().setReduceMotion(true);
    db = AppDatabase(NativeDatabase.memory());
    mockRepo = MockUnifiedMusicRepo();
    controller = PlayerController(startPolling: false, db: db, repo: mockRepo);
    AppSettings().setAutoplay(true);
  });

  tearDown(() async {
    AppSettings().setReduceMotion(false);
    controller.dispose();
    await db.close();
  });

  group('Part C: Autoplay and Modern Queue Tests', () {
    test('1. Queue extension triggers when 3 to 5 tracks remain', () async {
      final initialTracks = List.generate(6, (i) => Track(
        id: 'track_$i',
        title: 'Track $i',
        artistName: 'Artist $i',
        albumName: 'Album',
        durationMs: 200000,
        sourceProviderId: 'youtube',
      ));

      await controller.playQueue(initialTracks, startIndex: 0);
      expect(controller.queue.length, 6);

      // Remaining tracks = 6 - 1 - 0 = 5.
      // Next to track 1 -> remaining = 4.
      // Next to track 2 -> remaining = 3 tracks remain -> triggers extendQueueWithAutoplay()
      await controller.next();
      await controller.next();

      await Future.delayed(const Duration(milliseconds: 50));

      expect(controller.queue.length, greaterThan(6),
        reason: 'Queue must extend automatically when 3 tracks remain');
    });

    test('2. Autoplay deduplication and filters (duration, artist, disliked, queue dupes)', () async {
      await db.dislikeTrack('auto_track_12', title: 'Disliked Track');

      final seed = const Track(
        id: 'seed_1',
        title: 'Seed Track',
        artistName: 'Seed Artist',
        albumName: 'Seed Album',
        durationMs: 210000,
        sourceProviderId: 'youtube',
      );

      await controller.playTrackItem(seed);
      final success = await controller.extendQueueWithAutoplay();
      expect(success, isTrue);

      for (final t in controller.queue) {
        if (t.id != seed.id) {
          expect(t.durationMs, greaterThanOrEqualTo(60000));
          expect(t.durationMs, lessThanOrEqualTo(720000));
          expect(t.artistName.trim().isNotEmpty, isTrue);
          expect(t.title.trim().isNotEmpty, isTrue);
          expect(t.id, isNot('auto_track_12'));
        }
      }

      final ids = controller.queue.map((t) => t.id).toList();
      expect(ids.toSet().length, ids.length, reason: 'Queue must never contain duplicate tracks');
    });

    test('3. Endless queue behaviour over 100+ tracks', () async {
      final startTrack = const Track(
        id: 'track_start',
        title: 'Start Song',
        artistName: 'Artist Start',
        albumName: 'Album Start',
        durationMs: 180000,
        sourceProviderId: 'youtube',
      );

      await controller.playTrackItem(startTrack);
      await controller.extendQueueWithAutoplay();
      expect(controller.queue.length, greaterThan(1));

      int tracksPlayed = 0;
      while (tracksPlayed < 105) {
        if (controller.queueIndex < controller.queue.length - 1) {
          await controller.next();
          tracksPlayed++;
          final remaining = controller.queue.length - 1 - controller.queueIndex;
          if (remaining <= 4 && AppSettings().autoplay) {
            await controller.extendQueueWithAutoplay();
          }
        } else {
          final extended = await controller.extendQueueWithAutoplay();
          expect(extended, isTrue, reason: 'Queue should never run dry when autoplay is on');
          await controller.next();
          tracksPlayed++;
        }
      }

      expect(tracksPlayed, greaterThanOrEqualTo(100));
      expect(controller.queue.length, greaterThan(100));
    });

    test('4. Album context then autoplay (Next from Album, then Autoplay)', () async {
      final albumTracks = List.generate(5, (i) => Track(
        id: 'album_t_$i',
        title: 'Album Song $i',
        artistName: 'Album Artist',
        albumName: 'Masterpiece Album',
        durationMs: 200000,
        sourceProviderId: 'youtube',
      ));

      await controller.playQueue(
        albumTracks,
        startIndex: 0,
        context: const PlaybackContext(title: 'Masterpiece Album', type: PlaybackContextType.album),
      );

      var sections = controller.getQueueSections();
      expect(sections.any((s) => s.title == 'Now playing'), isTrue);
      expect(sections.any((s) => s.title == 'Next from Masterpiece Album'), isTrue);

      // Advance to near end so autoplay kicks in
      await controller.playQueue(controller.queue, startIndex: 3, context: controller.playbackContext);
      await controller.extendQueueWithAutoplay();

      sections = controller.getQueueSections();
      expect(sections.any((s) => s.title == 'Autoplay'), isTrue);
      final autoplaySection = sections.firstWhere((s) => s.title == 'Autoplay');
      expect(autoplaySection.tracks.isNotEmpty, isTrue);
    });

    test('5. Autoplay off: queue finishes without extending and stops', () async {
      AppSettings().setAutoplay(false);

      final shortQueue = List.generate(2, (i) => Track(
        id: 'short_$i',
        title: 'Short $i',
        artistName: 'Artist',
        albumName: 'Album',
        durationMs: 150000,
        sourceProviderId: 'youtube',
      ));

      await controller.playQueue(shortQueue, startIndex: 0);
      expect(controller.queue.length, 2);

      await controller.next(); // to index 1 (end of queue)
      expect(controller.queueIndex, 1);

      await controller.next(); // past end with autoplay off -> must stop
      expect(controller.queue.length, 2, reason: 'Queue must not extend when autoplay is off');
      expect(controller.playbackState, 'stopped');
    });

    test('6. Play next and Add to queue ordering', () async {
      final baseTracks = List.generate(4, (i) => Track(
        id: 'base_$i',
        title: 'Base $i',
        artistName: 'Artist',
        albumName: 'Base Album',
        durationMs: 200000,
        sourceProviderId: 'youtube',
      ));

      await controller.playQueue(baseTracks, startIndex: 0);
      await controller.extendQueueWithAutoplay();
      expect(controller.isAutoplay(controller.queue.last.id), isTrue);

      final nextTrack = const Track(
        id: 'play_next_track',
        title: 'Urgent Play Next',
        artistName: 'Guest Artist',
        albumName: 'Single',
        durationMs: 190000,
        sourceProviderId: 'youtube',
      );

      controller.playNext(nextTrack);

      expect(controller.queue[1].id, 'play_next_track');
      expect(controller.isUserQueued('play_next_track'), isTrue);

      final sections = controller.getQueueSections();
      final userSection = sections.firstWhere((s) => s.title == 'Next in queue');
      expect(userSection.tracks.first.id, 'play_next_track');
    });

    testWidgets('7. Widget test: queue sections and drag handle no-overlap layout', (tester) async {
      tester.view.physicalSize = const Size(1280, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final albumTracks = List.generate(3, (i) => Track(
        id: 'w_album_$i',
        title: 'Widget Song $i',
        artistName: 'Great Band',
        albumName: 'Rock Album',
        durationMs: 215000,
        sourceProviderId: 'youtube',
      ));

      await controller.playQueue(
        albumTracks,
        startIndex: 0,
        context: const PlaybackContext(title: 'Rock Album', type: PlaybackContextType.album),
      );

      controller.playNext(const Track(
        id: 'w_user_next',
        title: 'User Added Song',
        artistName: 'Solo Artist',
        albumName: 'Single',
        durationMs: 190000,
        sourceProviderId: 'youtube',
      ));

      await controller.extendQueueWithAutoplay();

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: Scaffold(
            body: SizedBox(
              width: 320,
              height: 1200,
              child: ArgonRightPanel(
                controller: controller,
                onOpenSignalPath: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('NOW PLAYING'), findsOneWidget);
      expect(find.text('NEXT IN QUEUE'), findsOneWidget);
      expect(find.text('NEXT FROM ROCK ALBUM'), findsOneWidget);
      expect(find.text('AUTOPLAY'), findsOneWidget);

      final dragHandles = find.byIcon(Icons.drag_handle_rounded);
      expect(dragHandles, findsWidgets);

      for (int i = 0; i < dragHandles.evaluate().length; i++) {
        final handleRect = tester.getRect(dragHandles.at(i));
        final rowFinder = find.ancestor(of: dragHandles.at(i), matching: find.byType(Row)).first;
        final durationFinder = find.descendant(
          of: rowFinder,
          matching: find.byWidgetPredicate((w) => w is Text && RegExp(r'^\d+:\d{2}$').hasMatch(w.data ?? '')),
        );

        if (durationFinder.evaluate().isNotEmpty) {
          final durationRect = tester.getRect(durationFinder.first);
          expect(handleRect.left, greaterThanOrEqualTo(durationRect.right),
            reason: 'Drag handle must not overlap duration text (handle.left >= duration.right)');
        }
      }
    });
  });
}
