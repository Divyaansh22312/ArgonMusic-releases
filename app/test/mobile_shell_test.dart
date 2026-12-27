import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:drift/native.dart';
import 'package:argonmusic/core/database/app_database.dart';
import 'package:argonmusic/core/settings/app_settings.dart';
import 'package:argonmusic/core/widgets/argon_motion_widgets.dart';
import 'package:argonmusic/domain/models/music_models.dart';
import 'package:argonmusic/presentation/controllers/player_controller.dart';
import 'package:argonmusic/presentation/screens/detail_screen.dart';
import 'package:argonmusic/presentation/screens/explore_screen.dart';
import 'package:argonmusic/presentation/screens/fullscreen_now_playing.dart';
import 'package:argonmusic/presentation/shell/adaptive_shell.dart';
import 'package:argonmusic/presentation/shell/desktop_shell.dart';
import 'package:argonmusic/presentation/shell/mobile_bottom_nav.dart';
import 'package:argonmusic/presentation/shell/mobile_mini_player.dart';
import 'package:argonmusic/presentation/shell/mobile_shell.dart';

void main() {
  late AppDatabase db;
  late PlayerController controller;

  setUp(() {
    AppSettings().setReduceMotion(true);
    db = AppDatabase(NativeDatabase.memory());
    controller = PlayerController(startPolling: false, db: db);
  });

  tearDown(() async {
    AppSettings().setReduceMotion(false);
    controller.dispose();
    await db.close();
  });

  testWidgets('MobileShell renders floating pill nav, switches tabs and has zero overflows at 390x844', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      MaterialApp(
        home: MobileShell(controller: controller),
      ),
    );
    await tester.pumpAndSettle();

    // Verify Floating Glass Pill Bottom Nav (6 tabs: Home, Explore, Library, Search, Mixes, Settings)
    expect(find.byType(MobileBottomNav), findsOneWidget);
    expect(find.text('Home'), findsOneWidget);
    expect(find.text('Explore'), findsOneWidget);
    expect(find.text('Library'), findsOneWidget);
    expect(find.text('Search'), findsOneWidget);
    expect(find.text('Mixes'), findsWidgets);  // nav pill + Home card = 2
    expect(find.text('Settings'), findsOneWidget);

    // Navigate to Explore
    await tester.tap(find.text('Explore').first);
    await tester.pumpAndSettle();
    expect(find.text('Explore'), findsWidgets);
    expect(find.byType(ExploreScreen), findsOneWidget);

    // Navigate to Library
    await tester.tap(find.text('Library').first);
    await tester.pumpAndSettle();
    expect(find.text('Playlists'), findsOneWidget);
    expect(find.text('Liked Songs'), findsWidgets);

    // Navigate to Search
    await tester.tap(find.text('Search').first);
    await tester.pumpAndSettle();
    expect(find.text('Search tracks, artists...'), findsOneWidget);

    // Navigate to AI Mixes (the nav pill item, not the Home "AI Mixes" card)
    await tester.tap(find.byIcon(Icons.auto_awesome_rounded).first);
    await tester.pumpAndSettle();
    expect(find.textContaining('Describe your vibe'), findsWidgets);

    // Navigate to Settings
    await tester.tap(find.text('Settings').first);
    await tester.pumpAndSettle();
    expect(find.text('Performance'), findsOneWidget);

    // Clean up
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });

  testWidgets('MobileMiniPlayer appears when track plays, swipes up to FullscreenNowPlaying and swipes down to dismiss', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    const testTrack = Track(
      id: 'mob_tr_1',
      title: 'Around the World',
      artistName: 'Daft Punk',
      albumName: 'Homework',
      durationMs: 429000,
      sourceProviderId: 'local',
      isLossless: true,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: MobileShell(controller: controller),
      ),
    );
    await tester.pumpAndSettle();

    // Initially no mini-player
    expect(find.byType(MobileMiniPlayer), findsNothing);

    // Play track
    controller.addToQueue(testTrack);
    controller.playTrackItem(testTrack);
    await tester.pumpAndSettle();

    // Mini-player is now visible above nav
    expect(find.byType(MobileMiniPlayer), findsOneWidget);
    expect(find.text('Around the World'), findsOneWidget);
    expect(find.textContaining('Daft Punk'), findsOneWidget);
    expect(find.byType(MorphingPlayPauseButton), findsOneWidget);

    // Swipe up on mini-player to open Fullscreen Now Playing
    await tester.drag(find.byType(MobileMiniPlayer), const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(find.byType(FullscreenNowPlaying), findsOneWidget);

    // Swipe down on Fullscreen Now Playing to dismiss back to mobile shell
    await tester.drag(find.byType(FullscreenNowPlaying), const Offset(0, 300));
    await tester.pumpAndSettle();
    expect(find.byType(FullscreenNowPlaying), findsNothing);
    expect(find.byType(MobileMiniPlayer), findsOneWidget);

    // Clean up
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });

  testWidgets('AdaptiveShell switches between MobileShell and DesktopShell based on width', (WidgetTester tester) async {
    // 1. Phone width (390px) -> MobileShell
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;

    await tester.pumpWidget(
      MaterialApp(
        home: AdaptiveShell(controller: controller),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(MobileShell), findsOneWidget);
    expect(find.byType(DesktopShell), findsNothing);

    // Clean up mobile shell before switching to desktop
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();

    // 2. Desktop width (1280px) -> DesktopShell (new AdaptiveShell instance)
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;

    await tester.pumpWidget(
      MaterialApp(
        home: AdaptiveShell(controller: controller),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(DesktopShell), findsOneWidget);
    expect(find.byType(MobileShell), findsNothing);

    // Clean up
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    addTearDown(tester.view.resetPhysicalSize);
  });

  testWidgets('DetailScreen renders cleanly at 390x844 without overflow', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final album = const Album(
      id: 'mob_alb_1',
      title: 'Discovery',
      artistName: 'Daft Punk',
      releaseYear: 2001,
      trackCount: 4,
      sourceProviderId: 'local',
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DetailScreen(
            item: album,
            onBack: () {},
            controller: controller,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Discovery'), findsWidgets);
    expect(find.textContaining('Daft Punk'), findsWidgets);
    expect(find.text('Play'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });
}
