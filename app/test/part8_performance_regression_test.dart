import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:argonmusic/core/database/app_database.dart';
import 'package:argonmusic/core/services/performance_manager.dart';
import 'package:argonmusic/core/settings/app_settings.dart';
import 'package:argonmusic/core/widgets/argon_artwork.dart';
import 'package:argonmusic/domain/models/music_models.dart';
import 'package:argonmusic/domain/providers/local_library_provider.dart';
import 'package:argonmusic/domain/providers/subsonic_provider.dart';
import 'package:argonmusic/domain/providers/unified_music_repository.dart';
import 'package:argonmusic/domain/providers/youtube_music_provider.dart';
import 'package:argonmusic/presentation/controllers/player_controller.dart';
import 'package:argonmusic/presentation/screens/home_screen.dart';
import 'package:argonmusic/presentation/shell/desktop_shell.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;
  late PlayerController controller;

  setUp(() {
    AppPerformanceManager.configurePerformanceLimits();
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

  group('Part 8: Performance Budget & Regression Guards', () {
    test('ImageCache bounds strictly obey the 40 MB memory budget', () {
      final cache = PaintingBinding.instance.imageCache;
      // Budget: max 40 MB image cache to prevent UMA/RAM ballooning
      expect(cache.maximumSizeBytes, lessThanOrEqualTo(AppPerformanceManager.maxImageCacheBytes));
      expect(cache.maximumSize, lessThanOrEqualTo(AppPerformanceManager.maxImageCount));
    });

    testWidgets('ArgonArtworkImage always bounds raster decode width & height to display constraints', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: ArgonArtworkImage(
              url: 'https://lh3.googleusercontent.com/test_cover=w60-h60',
              width: 120,
              height: 120,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final resizeImageFinder = find.byWidgetPredicate(
        (w) => w is Image && w.image is ResizeImage,
      );
      expect(resizeImageFinder, findsOneWidget);

      final imageWidget = tester.widget<Image>(resizeImageFinder);
      final resizeImage = imageWidget.image as ResizeImage;
      // Display 120 with DPR clamps between 256 and 1200 px (bucketed, never unbound 2000x2000)
      expect(resizeImage.width, isNotNull);
      expect(resizeImage.width, inInclusiveRange(256, 1200));
      expect(resizeImage.height, isNotNull);
      expect(resizeImage.height, inInclusiveRange(256, 1200));
    });

    testWidgets('Position ticks update positionNotifier without cascading full shell rebuilds', (tester) async {
      int shellBuildCount = 0;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) {
                shellBuildCount++;
                return DesktopShell(controller: controller);
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final initialBuilds = shellBuildCount;

      // Simulate 10 high-frequency position sample ticks
      for (int i = 1; i <= 10; i++) {
        controller.positionNotifier.value = i * 250;
        await tester.pump();
      }

      // Assert that ticking positionNotifier isolated the updates and did NOT rebuild the parent shell tree
      expect(shellBuildCount, equals(initialBuilds));
    });

    test('Engine & Repository cold initialization finishes well within 2.0s cold start budget', () async {
      final sw = Stopwatch()..start();

      final local = LocalLibraryProvider();
      final subsonic = SubsonicProvider();
      final ytm = YouTubeMusicProvider();
      final repo = UnifiedMusicRepository(
        localProvider: local,
        subsonicProvider: subsonic,
        youtubeProvider: ytm,
      );

      await repo.initializeAll();
      sw.stop();

      // Cold start budget is < 2.0s; repository initialization should take < 300ms
      expect(sw.elapsedMilliseconds, lessThan(300));
    });

    testWidgets('HomeScreen employs lazy sliver virtualization (CustomScrollView)', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: HomeScreen(controller: controller),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // CustomScrollView ensures offscreen cards and dynamic shelves are virtualized
      final customScrollFinder = find.descendant(
        of: find.byType(HomeScreen),
        matching: find.byType(CustomScrollView),
      );
      expect(customScrollFinder, findsOneWidget);
    });

    test('Async FFI contract verification: heavy I/O operations return Future types', () {
      final provider = YouTubeMusicProvider();

      // Verify all heavy network operations return Futures (not blocking synchronous calls)
      expect(provider.search('test query'), isA<Future<SearchResults>>());
      expect(provider.getHomeFeed(), isA<Future<HomeFeed>>());
      expect(provider.getExploreFeed(), isA<Future<HomeFeed>>());
      expect(provider.getAlbumTracks('test_album'), isA<Future<List<Track>>>());
      expect(provider.getPlaylistTracks('test_playlist'), isA<Future<List<Track>>>());
      expect(provider.getRelated('test_id'), isA<Future<List<Track>>>());
    });
  });
}
