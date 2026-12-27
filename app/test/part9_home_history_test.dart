import 'dart:io';
import 'dart:ui' as ui;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:argonmusic/core/database/app_database.dart';
import 'package:argonmusic/core/settings/app_settings.dart';
import 'package:argonmusic/presentation/controllers/player_controller.dart';
import 'package:argonmusic/presentation/screens/history_screen.dart';
import 'package:argonmusic/presentation/screens/home_screen.dart';
import 'package:argonmusic/presentation/shell/desktop_shell.dart';
import 'package:argonmusic/presentation/shell/mobile_shell.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;
  late PlayerController controller;

  setUp(() {
    AppSettings().setReduceTransparency(false);
    AppSettings().setHighPerformanceMode(false);
    AppSettings().setLiquidGlass(true);
    AppSettings().setReduceMotion(true);

    db = AppDatabase(NativeDatabase.memory());
    controller = PlayerController(startPolling: false, db: db);
  });

  tearDown(() async {
    controller.dispose();
    await db.close();
  });

  group('PATCH_FIXES.md Part 9: Home Screen Order & Previously Listened', () {
    testWidgets('1. With no history, shows the empty state ("Play something and it will show up here")', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: HomeScreen(controller: controller),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Section header is displayed
      expect(find.text("Previously listened"), findsOneWidget);

      // Empty state text is explicitly shown
      expect(find.text("Play something and it will show up here"), findsOneWidget);
      expect(find.byKey(const Key('previously_listened_empty_state')), findsOneWidget);

      // No "Show all" button when empty
      expect(find.byKey(const Key('previously_listened_show_all')), findsNothing);
    });

    testWidgets('2. With history, Previously listened shows first in order (before Made for you and other shelves)', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));

      // Seed real history listens
      await db.logListeningEvent(
        trackId: 't1',
        title: 'Instant Crush',
        artistName: 'Daft Punk',
        albumName: 'Random Access Memories',
        coverUrl: 'https://images.unsplash.com/photo-1511671782779-c97d3d27a1d4?w=600',
        durationMs: 337000,
        sourceProviderId: 'local',
        eventType: 'complete',
        playbackFraction: 1.0,
        dwellSeconds: 337,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: HomeScreen(controller: controller),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // "Previously listened" is rendered
      expect(find.text("Previously listened"), findsOneWidget);
      expect(find.byKey(const Key('previously_listened_section')), findsOneWidget);

      // "Show all" button is visible
      expect(find.byKey(const Key('previously_listened_show_all')), findsOneWidget);

      // PATCH_QUALITY.md Part 7: Previously listened is first in order, AI Mixes card is below
      final previouslyListenedPos = tester.getTopLeft(find.byKey(const Key('previously_listened_section'))).dy;
      final aiMixesCardPos = tester.getTopLeft(find.text("Mixes")).dy;

      expect(aiMixesCardPos, greaterThan(previouslyListenedPos));

      // Real track title is visible in compact rows
      expect(find.text("Instant Crush"), findsOneWidget);
      expect(find.text("Daft Punk"), findsWidgets);
    });

    test('3. De-duplication: A track played twice appears once at the very top', () async {
      // Play Track A at T1
      await db.logListeningEvent(
        trackId: 'track_a',
        title: 'Song Alpha',
        artistName: 'Artist One',
        albumName: 'Album A',
        durationMs: 200000,
        sourceProviderId: 'local',
        eventType: 'complete',
        playbackFraction: 1.0,
        dwellSeconds: 200,
      );
      // Play Track B at T2
      await db.logListeningEvent(
        trackId: 'track_b',
        title: 'Song Beta',
        artistName: 'Artist Two',
        albumName: 'Album B',
        durationMs: 180000,
        sourceProviderId: 'local',
        eventType: 'dwell',
        playbackFraction: 0.7,
        dwellSeconds: 120,
      );
      // Play Track A AGAIN at T3 (newest listen)
      await db.logListeningEvent(
        trackId: 'track_a',
        title: 'Song Alpha',
        artistName: 'Artist One',
        albumName: 'Album A',
        durationMs: 200000,
        sourceProviderId: 'local',
        eventType: 'complete',
        playbackFraction: 1.0,
        dwellSeconds: 200,
      );

      final tracks = await controller.getPreviouslyListenedTracks(limit: 20);

      // Must be deduplicated to exactly 2 items
      expect(tracks.length, equals(2));

      // Track A must appear at the very top (index 0) because its latest play was at T3
      expect(tracks[0].title, equals('Song Alpha'));
      expect(tracks[1].title, equals('Song Beta'));
    });

    test('4. Real listens filter: Ignores plays under 30s unless track is shorter', () async {
      // 1. Skipped in 10s on a 200s track -> IGNORED
      await db.logListeningEvent(
        trackId: 't_skip',
        title: 'Skip Me Fast',
        artistName: 'Fast Artist',
        durationMs: 200000,
        sourceProviderId: 'local',
        eventType: 'skip',
        dwellSeconds: 10,
      );

      // 2. Real listen: dwelt 45s (>30s) -> INCLUDED
      await db.logListeningEvent(
        trackId: 't_dwell',
        title: 'Long Dwell Track',
        artistName: 'Patient Artist',
        durationMs: 240000,
        sourceProviderId: 'local',
        eventType: 'dwell',
        dwellSeconds: 45,
      );

      // 3. Short intro track: duration 15s (<30s) played completely -> INCLUDED
      await db.logListeningEvent(
        trackId: 't_short',
        title: 'Short Intro',
        artistName: 'Intro Artist',
        durationMs: 15000,
        sourceProviderId: 'local',
        eventType: 'complete',
        dwellSeconds: 15,
      );

      final tracks = await controller.getPreviouslyListenedTracks(limit: 20);

      expect(tracks.any((t) => t.title == 'Skip Me Fast'), isFalse);
      expect(tracks.any((t) => t.title == 'Long Dwell Track'), isTrue);
      expect(tracks.any((t) => t.title == 'Short Intro'), isTrue);
      expect(tracks.length, equals(2));
    });

    testWidgets('5. Horizontally paged columns with snap scrolling layout', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));

      // Seed 8 tracks for desktop (2 columns of 4 rows)
      for (int i = 1; i <= 8; i++) {
        await db.logListeningEvent(
          trackId: 'track_$i',
          title: 'History Song #$i',
          artistName: 'Artist $i',
          albumName: 'Album $i',
          durationMs: 180000,
          sourceProviderId: 'local',
          eventType: 'complete',
          dwellSeconds: 180,
        );
      }

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: HomeScreen(controller: controller),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // PageView is present with horizontal snap scroll physics
      expect(find.byKey(const Key('previously_listened_paged_view')), findsOneWidget);
      final pageView = tester.widget<PageView>(find.byKey(const Key('previously_listened_paged_view')));
      expect(pageView.scrollDirection, equals(Axis.horizontal));

      // Compact rows are displayed
      expect(find.text("History Song #8"), findsOneWidget); // newest first
      expect(find.text("History Song #7"), findsOneWidget);
    });

    testWidgets('6. Full History screen: Live search, remove track, and clear history', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));

      await db.logListeningEvent(
        trackId: 'track_1',
        title: 'Midnight City',
        artistName: 'M83',
        sourceProviderId: 'local',
        eventType: 'complete',
        dwellSeconds: 240,
      );
      await db.logListeningEvent(
        trackId: 'track_2',
        title: 'Starboy',
        artistName: 'The Weeknd',
        sourceProviderId: 'local',
        eventType: 'complete',
        dwellSeconds: 230,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: HistoryScreen(controller: controller),
        ),
      );
      await tester.pumpAndSettle();

      // Both tracks rendered
      expect(find.text("Midnight City"), findsOneWidget);
      expect(find.text("Starboy"), findsOneWidget);

      // Search filtering
      await tester.enterText(find.byKey(const Key('history_search_input')), 'M83');
      await tester.pumpAndSettle();

      expect(find.text("Midnight City"), findsOneWidget);
      expect(find.text("Starboy"), findsNothing);

      // Clear search
      await tester.enterText(find.byKey(const Key('history_search_input')), '');
      await tester.pumpAndSettle();
      expect(find.text("Starboy"), findsOneWidget);

      // Remove single track
      await tester.tap(find.byTooltip("Remove from history").first);
      await tester.pumpAndSettle();

      expect(find.text("Starboy"), findsNothing);
      expect(find.text("Midnight City"), findsOneWidget);

      // Clear all history
      await tester.tap(find.byKey(const Key('clear_history_button')));
      await tester.pumpAndSettle();

      expect(find.text("Clear Listening History?"), findsOneWidget);
      await tester.tap(find.text("Clear All"));
      await tester.pumpAndSettle();

      expect(find.text("Play something and it will show up here"), findsOneWidget);
    });

    testWidgets('7. Screenshots generation on Windows (1280x800) and Mobile (390x844)', (tester) async {
      final dir = Directory('D:/ArgonMusic/docs/screenshots');
      if (!dir.existsSync()) {
        dir.createSync(recursive: true);
      }

      // Seed realistic listening history
      final sampleTracks = [
        ('Get Lucky', 'Daft Punk', 'Random Access Memories', 248000),
        ('Starboy', 'The Weeknd', 'Starboy', 230000),
        ('Midnight City', 'M83', 'Hurry Up, We\'re Dreaming', 243000),
        ('Blinding Lights', 'The Weeknd', 'After Hours', 200000),
        ('Instant Crush', 'Daft Punk', 'Random Access Memories', 337000),
        ('Harder, Better, Faster, Stronger', 'Daft Punk', 'Discovery', 224000),
        ('Save Your Tears', 'The Weeknd', 'After Hours', 215000),
      ];

      for (final t in sampleTracks) {
        await db.logListeningEvent(
          trackId: 'trk_${t.$1.hashCode}',
          title: t.$1,
          artistName: t.$2,
          albumName: t.$3,
          durationMs: t.$4,
          sourceProviderId: 'local',
          eventType: 'complete',
          dwellSeconds: (t.$4 / 1000).round(),
        );
      }

      // 1. Windows Layout Screenshot (1280x800)
      final desktopKey = GlobalKey();
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: RepaintBoundary(
            key: desktopKey,
            child: DesktopShell(controller: controller),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.runAsync(() async {
        final boundary = desktopKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await boundary.toImage(pixelRatio: 1.0);
        final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
        File('D:/ArgonMusic/docs/screenshots/stage_9_previously_listened_desktop.png')
            .writeAsBytesSync(byteData!.buffer.asUint8List());
      });

      // 2. Mobile Layout Screenshot (390x844)
      final mobileKey = GlobalKey();
      await tester.binding.setSurfaceSize(const Size(390, 844));
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: RepaintBoundary(
            key: mobileKey,
            child: MobileShell(controller: controller),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.runAsync(() async {
        final boundary = mobileKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await boundary.toImage(pixelRatio: 1.0);
        final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
        File('D:/ArgonMusic/docs/screenshots/stage_9_previously_listened_mobile.png')
            .writeAsBytesSync(byteData!.buffer.asUint8List());
      });

      expect(File('D:/ArgonMusic/docs/screenshots/stage_9_previously_listened_desktop.png').existsSync(), isTrue);
      expect(File('D:/ArgonMusic/docs/screenshots/stage_9_previously_listened_mobile.png').existsSync(), isTrue);
    });
  });
}
