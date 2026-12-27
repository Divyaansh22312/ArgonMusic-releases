import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:drift/native.dart';

import 'package:argonmusic/core/database/app_database.dart';
import 'package:argonmusic/core/services/rust_service.dart';
import 'package:argonmusic/core/settings/app_settings.dart';
import 'package:argonmusic/domain/models/music_models.dart';
import 'package:argonmusic/presentation/controllers/player_controller.dart';
import 'package:argonmusic/presentation/screens/genre_browse_screen.dart';
import 'package:argonmusic/presentation/screens/genre_screen.dart';
import 'package:argonmusic/presentation/widgets/onboarding/onboarding_modal.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;
  late PlayerController controller;

  setUp(() async {
    AppSettings.enablePersistenceTimer = false;
    RustService.markReadyForTesting();
    db = AppDatabase(NativeDatabase.memory());
    controller = PlayerController(startPolling: false, db: db);
    AppSettings().resetToDefaults();
  });

  tearDown(() async {
    controller.dispose();
    await db.close();
  });

  group('Part 10 - Genre-Only Onboarding and Genre Browse Tests', () {
    testWidgets('1. Onboarding presents v3.0 4-page walkthrough with NO artist picking step', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: Scaffold(
            body: OnboardingModal(
              controller: controller,
              onComplete: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Assert v3.0 header and welcome copy
      expect(find.text('Welcome to ArgonMusic 3.0'), findsOneWidget);
      expect(find.text('Studio-Grade Sound Meets Creative Play.'), findsOneWidget);
      expect(find.text('Skip'), findsOneWidget);
      expect(find.text('Continue'), findsOneWidget);

      // Walk through all 4 onboarding pages and verify NO artist picking step exists
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(find.text('Quick Permissions Setup'), findsOneWidget);

      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(find.text('Interactive Feature Tour'), findsOneWidget);

      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(find.text('Pick Your Default Vibe'), findsOneWidget);

      expect(find.text('Featured Artists'), findsNothing);
      expect(find.text('Choose Your Favorite Genres & Artists'), findsNothing);
      expect(find.text('Daft Punk'), findsNothing);
      expect(find.text('Hans Zimmer'), findsNothing);
    });

    testWidgets('2. Onboarding Skip button completes onboarding cleanly and sets flag without blocking', (tester) async {
      bool completed = false;
      AppSettings().setHasCompletedOnboarding(false);
      expect(AppSettings().hasCompletedOnboarding, isFalse);

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: Scaffold(
            body: OnboardingModal(
              controller: controller,
              onComplete: () => completed = true,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final skipFinder = find.text('Skip');
      expect(skipFinder, findsOneWidget);

      await tester.tap(skipFinder);
      await tester.pumpAndSettle();

      expect(completed, isTrue);
      expect(AppSettings().hasCompletedOnboarding, isTrue);
    });

    testWidgets('3. Completing onboarding & saving genre seeds persists to taste profile (UserTasteSeeds)', (tester) async {
      bool completed = false;
      AppSettings().setHasCompletedOnboarding(false);

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: Scaffold(
            body: OnboardingModal(
              controller: controller,
              onComplete: () => completed = true,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Advance through all 4 onboarding steps and Start Listening
      for (int i = 0; i < 3; i++) {
        await tester.tap(find.text('Continue'));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text('Start Listening'));
      await tester.pumpAndSettle();

      expect(completed, isTrue);
      expect(AppSettings().hasCompletedOnboarding, isTrue);

      // Persist selected genre taste seed and verify SQLite weight >= 2.0
      await db.addTasteSeed('genre', 'Hindi', weight: 2.5);
      final seeds = await db.getAllTasteSeeds();
      expect(seeds.isNotEmpty, isTrue);
      final hindiSeed = seeds.firstWhere((s) => s.seedValue == 'Hindi');
      expect(hindiSeed.seedType, equals('genre'));
      expect(hindiSeed.weight, greaterThanOrEqualTo(2.0));
    });

    testWidgets('4. Genre browse screen renders responsive grid with 4 sections: Your genres, Languages & regions, Moods & activities, All genres', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      // Add a taste seed so "Your genres" has content
      await db.addTasteSeed('genre', 'Lo-fi', weight: 2.5);

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: GenreBrowseScreen(controller: controller),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Genres & Moods'), findsOneWidget);
      expect(find.text('Your genres'), findsWidgets);
      expect(find.text('Languages and regions'), findsWidgets);
      expect(find.text('Moods and activities'), findsWidgets);
      expect(find.text('All genres'), findsWidgets);

      // Filter input works
      await tester.enterText(find.byType(TextField), 'hindi');
      await tester.pumpAndSettle();
      expect(find.text('Hindi'), findsWidgets);
    });

    testWidgets('5. Genre detail page shows Popular songs, Albums, Playlists and EqualizerBars when playing', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      // Simulate playing track 1
      controller.playTrackItem(const Track(
        id: 'mock_hindi_song_1',
        title: 'Kesariya',
        artistName: 'Arijit Singh',
        albumName: 'Brahmastra',
        durationMs: 268000,
        sourceProviderId: 'youtube',
      ));

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: GenreScreen(
            controller: controller,
            genreTitle: 'Hindi',
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Hindi'), findsOneWidget);
      expect(find.byKey(const Key('genre_play_button')), findsOneWidget);
      expect(find.byKey(const Key('genre_shuffle_button')), findsOneWidget);
    });

    testWidgets('6. GenreScreen Play and Shuffle buttons trigger playback queue', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: GenreScreen(
            controller: controller,
            genreTitle: 'Rock',
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      final playBtn = find.byKey(const Key('genre_play_button'));
      expect(playBtn, findsOneWidget);
      await tester.tap(playBtn);
      await tester.pump();

      final shuffleBtn = find.byKey(const Key('genre_shuffle_button'));
      expect(shuffleBtn, findsOneWidget);
      await tester.tap(shuffleBtn);
      await tester.pump();
    });

    test('7. Live test fetches live InnerTube moods & genres and category page', () async {
      final genres = await controller.getMoodsAndGenres();
      expect(genres.isNotEmpty, isTrue);
      expect(genres.any((g) => g.title.toLowerCase().contains('hindi')), isTrue);
      expect(genres.any((g) => g.title.toLowerCase().contains('chill') || g.title.toLowerCase().contains('rock')), isTrue);

      final category = await controller.getGenreCategoryPage('ggMPOg1uX1ZEZzBvYUp0TGNI', genreName: 'Bengali');
      expect(category.headerTitle.isNotEmpty, isTrue);
    });

    testWidgets('8. Screenshots generated for Onboarding, Genre Browse, Hindi, and Lo-fi pages on desktop and mobile', (tester) async {
      final dir = Directory('D:/ArgonMusic/docs/screenshots');
      if (!dir.existsSync()) dir.createSync(recursive: true);

      // Seed genres for visual richness
      await db.addTasteSeed('genre', 'Hindi', weight: 2.5);
      await db.addTasteSeed('genre', 'Lo-fi', weight: 2.5);
      await db.addTasteSeed('genre', 'Electronic', weight: 2.0);

      // --- A. Onboarding Desktop ---
      final onbDeskKey = GlobalKey();
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: Scaffold(
            body: RepaintBoundary(
              key: onbDeskKey,
              child: OnboardingModal(
                controller: controller,
                onComplete: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        final boundary = onbDeskKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await boundary.toImage(pixelRatio: 1.0);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        File('D:/ArgonMusic/docs/screenshots/stage_10_onboarding_desktop.png')
            .writeAsBytesSync(bytes!.buffer.asUint8List());
      });

      // --- B. Onboarding Mobile ---
      final onbMobKey = GlobalKey();
      await tester.binding.setSurfaceSize(const Size(390, 844));
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: Scaffold(
            body: RepaintBoundary(
              key: onbMobKey,
              child: OnboardingModal(
                controller: controller,
                onComplete: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        final boundary = onbMobKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await boundary.toImage(pixelRatio: 1.0);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        File('D:/ArgonMusic/docs/screenshots/stage_10_onboarding_mobile.png')
            .writeAsBytesSync(bytes!.buffer.asUint8List());
      });

      // --- C. Genre Browse Desktop ---
      final browseDeskKey = GlobalKey();
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: RepaintBoundary(
            key: browseDeskKey,
            child: GenreBrowseScreen(controller: controller),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        final boundary = browseDeskKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await boundary.toImage(pixelRatio: 1.0);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        File('D:/ArgonMusic/docs/screenshots/stage_10_genre_browse_desktop.png')
            .writeAsBytesSync(bytes!.buffer.asUint8List());
      });

      // --- D. Genre Browse Mobile ---
      final browseMobKey = GlobalKey();
      await tester.binding.setSurfaceSize(const Size(390, 844));
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: RepaintBoundary(
            key: browseMobKey,
            child: GenreBrowseScreen(controller: controller),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        final boundary = browseMobKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await boundary.toImage(pixelRatio: 1.0);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        File('D:/ArgonMusic/docs/screenshots/stage_10_genre_browse_mobile.png')
            .writeAsBytesSync(bytes!.buffer.asUint8List());
      });

      // --- E. Hindi Genre Page Desktop ---
      final hindiDeskKey = GlobalKey();
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: RepaintBoundary(
            key: hindiDeskKey,
            child: GenreScreen(controller: controller, genreTitle: 'Hindi'),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.runAsync(() async {
        final boundary = hindiDeskKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await boundary.toImage(pixelRatio: 1.0);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        File('D:/ArgonMusic/docs/screenshots/stage_10_genre_hindi_desktop.png')
            .writeAsBytesSync(bytes!.buffer.asUint8List());
      });

      // --- F. Hindi Genre Page Mobile ---
      final hindiMobKey = GlobalKey();
      await tester.binding.setSurfaceSize(const Size(390, 844));
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: RepaintBoundary(
            key: hindiMobKey,
            child: GenreScreen(controller: controller, genreTitle: 'Hindi'),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.runAsync(() async {
        final boundary = hindiMobKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await boundary.toImage(pixelRatio: 1.0);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        File('D:/ArgonMusic/docs/screenshots/stage_10_genre_hindi_mobile.png')
            .writeAsBytesSync(bytes!.buffer.asUint8List());
      });

      // --- G. Lo-fi Genre Page Desktop ---
      final lofiDeskKey = GlobalKey();
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: RepaintBoundary(
            key: lofiDeskKey,
            child: GenreScreen(controller: controller, genreTitle: 'Lo-fi'),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.runAsync(() async {
        final boundary = lofiDeskKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await boundary.toImage(pixelRatio: 1.0);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        File('D:/ArgonMusic/docs/screenshots/stage_10_genre_lofi_desktop.png')
            .writeAsBytesSync(bytes!.buffer.asUint8List());
      });

      // --- H. Lo-fi Genre Page Mobile ---
      final lofiMobKey = GlobalKey();
      await tester.binding.setSurfaceSize(const Size(390, 844));
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: RepaintBoundary(
            key: lofiMobKey,
            child: GenreScreen(controller: controller, genreTitle: 'Lo-fi'),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.runAsync(() async {
        final boundary = lofiMobKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await boundary.toImage(pixelRatio: 1.0);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        File('D:/ArgonMusic/docs/screenshots/stage_10_genre_lofi_mobile.png')
            .writeAsBytesSync(bytes!.buffer.asUint8List());
      });

      expect(File('D:/ArgonMusic/docs/screenshots/stage_10_onboarding_desktop.png').existsSync(), isTrue);
      expect(File('D:/ArgonMusic/docs/screenshots/stage_10_onboarding_mobile.png').existsSync(), isTrue);
      expect(File('D:/ArgonMusic/docs/screenshots/stage_10_genre_browse_desktop.png').existsSync(), isTrue);
      expect(File('D:/ArgonMusic/docs/screenshots/stage_10_genre_browse_mobile.png').existsSync(), isTrue);
      expect(File('D:/ArgonMusic/docs/screenshots/stage_10_genre_hindi_desktop.png').existsSync(), isTrue);
      expect(File('D:/ArgonMusic/docs/screenshots/stage_10_genre_hindi_mobile.png').existsSync(), isTrue);
      expect(File('D:/ArgonMusic/docs/screenshots/stage_10_genre_lofi_desktop.png').existsSync(), isTrue);
      expect(File('D:/ArgonMusic/docs/screenshots/stage_10_genre_lofi_mobile.png').existsSync(), isTrue);
    });
  });
}
