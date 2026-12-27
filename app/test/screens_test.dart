import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:drift/native.dart';
import 'package:argonmusic/core/database/app_database.dart';
import 'package:argonmusic/core/settings/app_settings.dart';
import 'package:argonmusic/domain/models/music_models.dart';
import 'package:argonmusic/presentation/controllers/player_controller.dart';
import 'package:argonmusic/presentation/screens/detail_screen.dart';
import 'package:argonmusic/presentation/screens/home_screen.dart';
import 'package:argonmusic/presentation/screens/library_screen.dart';
import 'package:argonmusic/presentation/shell/desktop_shell.dart';
import 'package:argonmusic/presentation/shell/right_panel.dart';

void main() {
  late AppDatabase inMemoryDb;
  late PlayerController controller;

  setUp(() {
    HomeScreen.devMockDataEnabled = true;
    AppSettings().setReduceMotion(true);
    inMemoryDb = AppDatabase(NativeDatabase.memory());
    controller = PlayerController(startPolling: false, db: inMemoryDb);
  });

  tearDown(() async {
    HomeScreen.devMockDataEnabled = false;
    AppSettings().setReduceMotion(false);
    controller.dispose();
    await inMemoryDb.close();
  });

  testWidgets('DetailScreen displays album header, tracks and triggers playback', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    bool backCalled = false;
    final album = const Album(
      id: 'test_alb',
      title: 'Random Access Memories',
      artistName: 'Daft Punk',
      releaseYear: 2013,
      trackCount: 3,
      sourceProviderId: 'local',
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DetailScreen(
            item: album,
            onBack: () => backCalled = true,
            controller: controller,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Verify Title & Subtitle
    expect(find.text('Random Access Memories'), findsWidgets);
    expect(find.textContaining('Daft Punk'), findsWidgets);
    expect(find.text('ALBUM'), findsNWidgets(2));

    // Verify Play and Shuffle buttons
    expect(find.text('Play'), findsOneWidget);
    expect(find.text('Shuffle'), findsOneWidget);

    // Test Play button
    await tester.tap(find.text('Play'));
    await tester.pumpAndSettle();
    expect(controller.currentTrack, isNotNull);
    expect(controller.queue.isNotEmpty, isTrue);

    // Test Back button
    await tester.tap(find.byIcon(Icons.arrow_back_rounded));
    await tester.pumpAndSettle();
    expect(backCalled, isTrue);

    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });

  testWidgets('Drift SQLite playlist create, rename, delete and track liking in LibraryScreen', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    // Seed sample playlist for testing
    await inMemoryDb.createPlaylist(
      id: 'pl_lossless_master',
      name: 'Lossless FLAC Master Collection',
      description: 'Bit-perfect studio audio files',
      colorValue: 0xFF00F5D4,
      iconCode: Icons.graphic_eq_rounded.codePoint,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LibraryScreen(controller: controller),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Verify Default Seed Playlists (cover + title both display playlist name)
    expect(find.text('Lossless FLAC Master Collection'), findsWidgets);

    // Create a new playlist in SQLite
    await inMemoryDb.createPlaylist(
      id: 'custom_pl_1',
      name: 'Synthwave Odyssey',
      description: 'Analog synth tracks',
      colorValue: 0xFF9D4EDD,
      iconCode: Icons.flash_on_rounded.codePoint,
    );
    await tester.pumpAndSettle();
    expect(find.text('Synthwave Odyssey'), findsWidgets);

    // Rename the playlist in SQLite
    await inMemoryDb.renamePlaylist('custom_pl_1', 'Cyberpunk 2077 Night Mix');
    await tester.pumpAndSettle();
    expect(find.text('Cyberpunk 2077 Night Mix'), findsWidgets);

    // Delete the playlist from SQLite
    await inMemoryDb.deletePlaylist('custom_pl_1');
    await tester.pumpAndSettle();
    expect(find.text('Cyberpunk 2077 Night Mix'), findsNothing);

    // Test Track Liking
    const sampleTrack = Track(
      id: 'liked_track_1',
      title: 'Aerodynamic',
      artistName: 'Daft Punk',
      albumName: 'Discovery',
      durationMs: 212000,
      sourceProviderId: 'local',
      isLossless: true,
    );
    await controller.toggleLikeTrack(sampleTrack);
    await tester.pumpAndSettle();

    // Navigate to Liked Songs tab
    await tester.tap(find.text('Liked Songs').first);
    await tester.pumpAndSettle();
    expect(find.text('Aerodynamic'), findsOneWidget);
    expect(find.text('LOSSLESS'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });

  testWidgets('RightPanel queue reordering, lyrics toggle and like button', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final track1 = const Track(
      id: 'q1',
      title: 'Instant Crush',
      artistName: 'Daft Punk',
      albumName: 'RAM',
      durationMs: 330000,
      sourceProviderId: 'local',
      isLossless: true,
    );
    final track2 = const Track(
      id: 'q2',
      title: 'Get Lucky',
      artistName: 'Daft Punk',
      albumName: 'RAM',
      durationMs: 248000,
      sourceProviderId: 'local',
      isLossless: true,
    );

    controller.addToQueue(track1);
    controller.addToQueue(track2);
    controller.playTrackItem(track1);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 320,
            child: ArgonRightPanel(
              controller: controller,
              onOpenSignalPath: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Verify track 1 is now playing
    expect(find.text('Instant Crush'), findsWidgets);
    expect(find.textContaining('Next in Queue'), findsOneWidget);

    // Toggle Lyrics preview mode
    final lyricsButton = find.byIcon(Icons.lyrics_outlined);
    expect(lyricsButton, findsOneWidget);
    await tester.tap(lyricsButton);
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.lyrics_rounded), findsOneWidget);

    // Toggle back to queue
    await tester.tap(find.byIcon(Icons.lyrics_rounded));
    await tester.pumpAndSettle();

    // Reorder queue: move index 1 before index 0
    controller.reorderQueue(1, 0);
    await tester.pumpAndSettle();
    expect(controller.queue.first.id, 'q2');

    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });

  testWidgets('DesktopShell smoothly opens DetailScreen on card click and returns back', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      MaterialApp(
        home: DesktopShell(controller: controller),
      ),
    );
    await tester.pumpAndSettle();

    // Click on Daft Punk card on Home Screen
    final albumCard = find.text('Daft Punk — Random Access Memories');
    expect(albumCard, findsOneWidget);
    await tester.tap(albumCard);
    await tester.pumpAndSettle();

    // Verify DetailScreen is open
    expect(find.byType(DetailScreen), findsOneWidget);
    expect(find.text('ALBUM'), findsNWidgets(2));

    // Click back button to return to Home
    await tester.tap(find.byIcon(Icons.arrow_back_rounded));
    await tester.pumpAndSettle();
    expect(find.byType(DetailScreen), findsNothing);
    expect(find.byType(HomeScreen), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });
}
