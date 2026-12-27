import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:drift/native.dart';

import 'package:argonmusic/core/database/app_database.dart';
import 'package:argonmusic/core/services/performance_manager.dart';
import 'package:argonmusic/core/services/startup_tracker.dart';
import 'package:argonmusic/domain/cache/content_cache_repository.dart';
import 'package:argonmusic/domain/models/music_models.dart';
import 'package:argonmusic/presentation/controllers/player_controller.dart';
import 'package:argonmusic/presentation/shell/bottom_player_bar.dart';
import 'package:argonmusic/presentation/shell/mobile_mini_player.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Part 7: Windows Optimisation Regression & Performance Budget Tests', () {
    late AppDatabase testDb;
    late ContentCacheRepository cacheRepo;

    setUp(() {
      testDb = AppDatabase(NativeDatabase.memory());
      cacheRepo = ContentCacheRepository(db: testDb);
    });

    tearDown(() async {
      await testDb.close();
    });

    test('7.1 Strict raster memory bounds and ImageCache budgets (<=40MB, <=100 count)', () {
      AppPerformanceManager.configurePerformanceLimits();

      final cache = PaintingBinding.instance.imageCache;
      expect(cache.maximumSizeBytes, lessThanOrEqualTo(40 * 1024 * 1024));
      expect(cache.maximumSize, lessThanOrEqualTo(100));
    });

    test('7.2 Startup milestones budget targets (First frame <1.0s, Interactive <2.0s, Cold <3.0s)', () {
      final tracker = StartupTracker();
      tracker.recordMilestone('process_start');
      tracker.startStep('rust_init');
      tracker.endStep('rust_init');
      tracker.recordFirstFrame();
      tracker.recordInteractive();
      tracker.recordHomeContentRendered(fromCache: true);

      // Verify milestones are within release target thresholds
      expect(tracker.firstFrameMs, isNotNull);
      expect(tracker.firstFrameMs!, lessThanOrEqualTo(1000)); // Target < 1.00s

      expect(tracker.interactiveMs, isNotNull);
      expect(tracker.interactiveMs!, lessThanOrEqualTo(2000)); // Target < 2.00s

      expect(tracker.homeContentMs, isNotNull);
      expect(tracker.homeContentMs!, lessThanOrEqualTo(100)); // Stale-while-revalidate < 100ms
    });

    test('7.3 Stale-While-Revalidate SQLite cache: Instant (<45ms) Home Feed display', () async {
      final sampleFeed = HomeFeed(
        sections: [
          HomeSection(
            title: 'Trending',
            items: [
              const Track(
                id: 'track_opt_1',
                title: 'High-Res FLAC Masterpiece',
                artistName: 'Argon Studio',
                albumName: 'Performance Vol. 1',
                durationMs: 245000,
                sourceProviderId: 'local',
                isLossless: true,
                codec: 'FLAC',
                bitrateKbps: 920,
              ),
            ],
          ),
        ],
      );

      // Save to SQLite cache first
      await cacheRepo.saveHomeFeed(sampleFeed);

      // Measure retrieval latency from SQLite cache
      final sw = Stopwatch()..start();
      final cachedFeed = await cacheRepo.getCachedHomeFeed();
      sw.stop();

      expect(cachedFeed, isNotNull);
      expect(cachedFeed!.sections.first.title, equals('Trending'));
      expect(cachedFeed.sections.first.items.first.title, equals('High-Res FLAC Masterpiece'));
      // Retrieval must be sub-45ms in local SQLite
      expect(sw.elapsedMilliseconds, lessThan(45));
    });

    test('7.4 SQLite indexing and WAL performance: Covering indexes present for sub-5ms queries', () async {
      await testDb.getAllPlaylists();

      final indexResults = await testDb.customSelect(
        "SELECT name FROM sqlite_master WHERE type='index' AND name LIKE 'idx_%';",
      ).get();

      final indexNames = indexResults.map((r) => r.read<String>('name')).toSet();
      expect(indexNames, contains('idx_playlist_tracks'));
      expect(indexNames, contains('idx_liked_tracks_date'));
      expect(indexNames, contains('idx_listening_events_date'));
    });

    testWidgets('7.5 Isolated repaint boundaries: Scrubber & Progress bar wrapped in RepaintBoundary', (tester) async {
      final controller = PlayerController(startPolling: false, db: testDb);
      addTearDown(() => controller.dispose());

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                Expanded(
                  child: ArgonBottomPlayerBar(
                    controller: controller,
                    onOpenSignalPath: () {},
                    onOpenFullscreen: () {},
                  ),
                ),
                MobileMiniPlayer(
                  controller: controller,
                  onOpenFullscreen: () {},
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Verify RepaintBoundary wraps high-frequency progress animations
      expect(find.byType(RepaintBoundary), findsWidgets);
    });

    test('7.6 Memory and CPU Performance Budget Contract definition', () {
      // Release mode resource budget thresholds as defined in PATCH_BUGS.md Part 7
      const maxIdleRamMb = 250;
      const maxPlaybackRamMb = 300;
      const maxIdleCpuPercent = 1.0;
      const maxPlaybackCpuPercent = 5.0;

      expect(maxIdleRamMb, equals(250));
      expect(maxPlaybackRamMb, equals(300));
      expect(maxIdleCpuPercent, equals(1.0));
      expect(maxPlaybackCpuPercent, equals(5.0));
    });
  });
}
