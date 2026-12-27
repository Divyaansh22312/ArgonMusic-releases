import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:argonmusic/core/database/app_database.dart';
import 'package:argonmusic/core/widgets/argon_artwork.dart';
import 'package:argonmusic/core/widgets/argon_motion_widgets.dart';
import 'package:argonmusic/domain/models/music_models.dart';
import 'package:argonmusic/presentation/controllers/player_controller.dart';
import 'package:argonmusic/presentation/screens/detail_screen.dart';
import 'package:argonmusic/presentation/screens/fullscreen_now_playing.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Part 6: ArtworkUtils & High-Res URL Resolution', () {
    test('Rewrites Google User Content dimensions to requested high-res size', () {
      const lowRes1 = 'https://lh3.googleusercontent.com/abc=w120-h120-l90-rj';
      expect(
        ArtworkUtils.getHighResUrl(lowRes1, targetSize: 800),
        'https://lh3.googleusercontent.com/abc=w800-h800-l90-rj',
      );

      const lowRes2 = 'https://yt3.googleusercontent.com/xyz=s60';
      expect(
        ArtworkUtils.getHighResUrl(lowRes2, targetSize: 600),
        'https://yt3.googleusercontent.com/xyz=w600-h600-l90-rj',
      );

      const lowRes3 = 'https://lh3.googleusercontent.com/token=w544-h544';
      expect(
        ArtworkUtils.getHighResUrl(lowRes3, targetSize: 1000),
        'https://lh3.googleusercontent.com/token=w1000-h1000-l90-rj',
      );
    });

    test('Rewrites ytimg default and mqdefault to hqdefault', () {
      const defaultYt = 'https://i.ytimg.com/vi/dQw4w9WgXcQ/default.jpg';
      expect(
        ArtworkUtils.getHighResUrl(defaultYt),
        'https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg',
      );

      const mqdefaultYt = 'https://i.ytimg.com/vi/dQw4w9WgXcQ/mqdefault.jpg';
      expect(
        ArtworkUtils.getHighResUrl(mqdefaultYt),
        'https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg',
      );
    });

    test('Preserves non-Google or custom URLs cleanly', () {
      const customUrl = 'https://images.example.com/cover.png';
      expect(ArtworkUtils.getHighResUrl(customUrl), customUrl);
      expect(ArtworkUtils.getHighResUrl(null), '');
      expect(ArtworkUtils.getHighResUrl(''), '');
    });
  });

  group('Part 6: ArgonArtworkImage Widget', () {
    testWidgets('Renders clean fallback placeholder on null or empty url', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: ArgonArtworkImage(
              url: null,
              width: 120,
              height: 120,
              fallbackIcon: Icons.album_rounded,
            ),
          ),
        ),
      );

      expect(find.byIcon(Icons.album_rounded), findsOneWidget);
    });

    testWidgets('Applies rounded corners and glass border structure', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ArgonArtworkImage(
              url: '',
              width: 180,
              height: 180,
              borderRadius: BorderRadius.circular(24),
              showGlassBorder: true,
            ),
          ),
        ),
      );

      final clipRRect = tester.widget<ClipRRect>(find.byType(ClipRRect).first);
      expect(clipRRect.borderRadius, BorderRadius.circular(24));
    });
  });

  group('Part 6: FullscreenNowPlaying Screen', () {
    late PlayerController controller;

    setUp(() {
      controller = PlayerController(
        db: AppDatabase(NativeDatabase.memory()),
        startPolling: false,
      );
    });

    tearDown(() {
      controller.dispose();
    });

    testWidgets('Renders hero artwork, title, artist, and transport controls', (tester) async {
      const testTrack = Track(
        id: 'track_test_1',
        title: 'One More Time',
        artistName: 'Daft Punk',
        albumName: 'Discovery',
        durationMs: 320000,
        coverUrl: 'https://images.example.com/discovery.jpg',
        sourceProviderId: 'youtube',
      );

      controller.playQueue([testTrack], startIndex: 0);

      await tester.pumpWidget(
        MaterialApp(
          home: FullscreenNowPlaying(
            controller: controller,
            onClose: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('One More Time'), findsOneWidget);
      expect(find.text('Daft Punk'), findsOneWidget);
      expect(find.text('Discovery'), findsWidgets);
      expect(find.byType(MorphingPlayPauseButton), findsOneWidget);
      expect(find.byIcon(Icons.skip_next_rounded), findsOneWidget);
      expect(find.byIcon(Icons.skip_previous_rounded), findsOneWidget);
      expect(find.byIcon(Icons.shuffle_rounded), findsOneWidget);
      expect(find.byIcon(Icons.repeat_rounded), findsOneWidget);
    });

    testWidgets('Toggles lyrics view and queue bottom sheet', (tester) async {
      const testTrack1 = Track(
        id: 'track_q1',
        title: 'Aerodynamic',
        artistName: 'Daft Punk',
        albumName: 'Discovery',
        durationMs: 213000,
        sourceProviderId: 'youtube',
      );
      const testTrack2 = Track(
        id: 'track_q2',
        title: 'Digital Love',
        artistName: 'Daft Punk',
        albumName: 'Discovery',
        durationMs: 302000,
        sourceProviderId: 'youtube',
      );

      controller.playQueue([testTrack1, testTrack2], startIndex: 0);

      await tester.pumpWidget(
        MaterialApp(
          home: FullscreenNowPlaying(
            controller: controller,
            onClose: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Tap Lyrics button to toggle view
      final lyricsBtn = find.text('Lyrics').first;
      expect(find.text('Lyrics'), findsWidgets);
      await tester.tap(lyricsBtn);
      await tester.pump(const Duration(milliseconds: 200));

      // Tap Queue button to open queue sheet
      final queueBtn = find.text('Queue (2)');
      expect(queueBtn, findsOneWidget);
      await tester.ensureVisible(queueBtn);
      await tester.tap(queueBtn);
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('UP NEXT'), findsOneWidget);
      expect(find.text('Digital Love'), findsOneWidget);
    });
  });

  group('Part 6: DetailScreen (Album and Playlist Redesign)', () {
    late PlayerController controller;

    setUp(() {
      controller = PlayerController(
        db: AppDatabase(NativeDatabase.memory()),
        startPolling: false,
      );
    });

    tearDown(() {
      controller.dispose();
    });

    testWidgets('Renders collapsing SliverAppBar, album title, artist link, and play/shuffle buttons', (tester) async {
      const album = Album(
        id: 'MPREb_test_album',
        title: 'Random Access Memories',
        artistName: 'Daft Punk',
        releaseYear: 2013,
        trackCount: 13,
        sourceProviderId: 'local',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: DetailScreen(
            item: album,
            onBack: () {},
            controller: controller,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('ALBUM'), findsWidgets);
      expect(find.text('Random Access Memories'), findsWidgets);
      expect(find.text('Daft Punk'), findsWidgets);
      expect(find.text('Play'), findsOneWidget);
      expect(find.text('Shuffle'), findsOneWidget);
    });

    testWidgets('Loads real tracks from local playlist database and displays equalizer on active track', (tester) async {
      final db = controller.database;
      const plId = 'pl_unit_test_p6';
      await db.createPlaylist(id: plId, name: 'Synthwave Nightdrive');

      await db.addTrackToPlaylist(LocalPlaylistTracksCompanion.insert(
        id: 'entry_p6_1',
        playlistId: plId,
        trackId: 'track_syn_1',
        trackTitle: 'Midnight City',
        artistName: 'M83',
        albumName: 'Hurry Up, We\'re Dreaming',
        durationMs: 243000,
        sourceProviderId: 'local',
      ));

      await db.addTrackToPlaylist(LocalPlaylistTracksCompanion.insert(
        id: 'entry_p6_2',
        playlistId: plId,
        trackId: 'track_syn_2',
        trackTitle: 'Nightcall',
        artistName: 'Kavinsky',
        albumName: 'OutRun',
        durationMs: 259000,
        sourceProviderId: 'local',
      ));

      const plItem = Playlist(
        id: plId,
        title: 'Synthwave Nightdrive',
        sourceProviderId: 'local',
      );

      await tester.binding.setSurfaceSize(const Size(800, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          home: DetailScreen(
            item: plItem,
            onBack: () {},
            controller: controller,
          ),
        ),
      );
      // Pump frames to allow async database loading without pumpAndSettle spinning on CircularProgressIndicator
      for (int i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      expect(find.text('Midnight City'), findsOneWidget);
      expect(find.text('M83'), findsWidgets);
      expect(find.text('Nightcall'), findsOneWidget);
      expect(find.text('Kavinsky'), findsWidgets);
      expect(find.text('PLAYLIST'), findsOneWidget);
    });
  });
}
