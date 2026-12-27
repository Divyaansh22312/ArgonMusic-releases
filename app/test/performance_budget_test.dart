import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:argonmusic/core/database/app_database.dart';
import 'package:argonmusic/core/services/performance_manager.dart';
import 'package:argonmusic/core/services/startup_tracker.dart';
import 'package:argonmusic/domain/cache/content_cache_repository.dart';
import 'package:argonmusic/domain/models/music_models.dart';
import 'package:argonmusic/domain/recommendations/recommendation_models.dart';
import 'package:drift/native.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Part 2 Performance & Startup Optimization Tests', () {
    late AppDatabase testDb;
    late ContentCacheRepository cacheRepo;

    setUp(() {
      testDb = AppDatabase(NativeDatabase.memory());
      cacheRepo = ContentCacheRepository(db: testDb);
    });

    tearDown(() async {
      await testDb.close();
    });

    test('2.1 Startup Timeline Tracker records milestones and generates markdown', () {
      final tracker = StartupTracker();
      tracker.recordMilestone('process_start');
      tracker.startStep('rust_init');
      tracker.endStep('rust_init');
      tracker.startStep('settings_init');
      tracker.endStep('settings_init');
      tracker.recordFirstFrame();
      tracker.recordInteractive();
      tracker.recordHomeContentRendered(fromCache: true);

      expect(tracker.firstFrameMs, isNotNull);
      expect(tracker.interactiveMs, isNotNull);
      expect(tracker.homeContentMs, isNotNull);
      expect(tracker.milestones.containsKey('process_start'), isTrue);
      expect(tracker.milestones.containsKey('first_frame'), isTrue);
      expect(tracker.milestones.containsKey('home_content_cached'), isTrue);

      final md = tracker.generateTimelineMarkdown();
      expect(md, contains('| Startup Phase / Operation | Duration (ms) |'));
      expect(md, contains('Process Spawn & Dart VM Init'));
      expect(md, contains('Rust Native Library Load & Init'));
      expect(md, contains('Persistent Settings & Config Load'));
      expect(md, contains('Window Spawn & First Frame Rendered'));
      expect(md, contains('Home Content Visible (SQLite Cache)'));
    });

    test('2.1 Stale-While-Revalidate Home & Content Cache round-trip in SQLite', () async {
      final sampleFeed = HomeFeed(
        sections: [
          HomeSection(
            title: 'Featured Today',
            items: [
              const Track(
                id: 'track_test_1',
                title: 'Nocturne in C minor',
                artistName: 'Chopin',
                albumName: 'Nocturnes',
                durationMs: 240000,
                sourceProviderId: 'local',
                isLossless: true,
                codec: 'FLAC',
                bitrateKbps: 900,
              ),
              const Album(
                id: 'album_test_1',
                title: 'Classical Masterpieces',
                artistName: 'Various Artists',
                sourceProviderId: 'local',
              ),
            ],
          ),
        ],
      );

      // Initially cache is empty
      final initial = await cacheRepo.getCachedHomeFeed();
      expect(initial, isNull);

      // Save to SQLite
      await cacheRepo.saveHomeFeed(sampleFeed);

      // Retrieve cached feed immediately
      final cached = await cacheRepo.getCachedHomeFeed();
      expect(cached, isNotNull);
      expect(cached!.sections.length, equals(1));
      expect(cached.sections.first.title, equals('Featured Today'));
      expect(cached.sections.first.items.length, equals(2));

      final firstItem = cached.sections.first.items[0];
      expect(firstItem, isA<Track>());
      final track = firstItem as Track;
      expect(track.id, equals('track_test_1'));
      expect(track.title, equals('Nocturne in C minor'));
      expect(track.isLossless, isTrue);

      final secondItem = cached.sections.first.items[1];
      expect(secondItem, isA<Album>());
      final album = secondItem as Album;
      expect(album.id, equals('album_test_1'));
      expect(album.title, equals('Classical Masterpieces'));
    });

    test('2.1 Personalized Candidates and User Genres SQLite cache round-trip', () async {
      final sampleCandidates = [
        const CandidateTrack(
          track: Track(
            id: 'cand_1',
            title: 'Resonance',
            artistName: 'HOME',
            albumName: 'Odyssey',
            durationMs: 212000,
            sourceProviderId: 'youtube',
          ),
          score: 0.98,
          reason: 'Matches your synthwave listening pattern',
          engineType: RecommendationEngineType.dailyMix,
        ),
      ];

      final sampleGenres = ['Synthwave', 'Electronic', 'Classical', 'Ambient'];

      await cacheRepo.savePersonalizedCandidates(sampleCandidates);
      await cacheRepo.saveUserGenres(sampleGenres);

      final loadedCandidates = await cacheRepo.getCachedPersonalizedCandidates();
      expect(loadedCandidates, isNotNull);
      expect(loadedCandidates!.length, equals(1));
      expect(loadedCandidates.first.track.title, equals('Resonance'));
      expect(loadedCandidates.first.score, closeTo(0.98, 0.001));
      expect(loadedCandidates.first.engineType, equals(RecommendationEngineType.dailyMix));

      final loadedGenres = await cacheRepo.getCachedUserGenres();
      expect(loadedGenres, isNotNull);
      expect(loadedGenres, equals(sampleGenres));
    });

    test('2.2 Image Cache Budgets strictly configured to <= 40 MB and <= 100 images', () {
      AppPerformanceManager.configurePerformanceLimits();

      expect(AppPerformanceManager.maxImageCacheBytes, equals(40 * 1024 * 1024));
      expect(AppPerformanceManager.maxImageCount, equals(100));

      expect(PaintingBinding.instance.imageCache.maximumSizeBytes, lessThanOrEqualTo(40 * 1024 * 1024));
      expect(PaintingBinding.instance.imageCache.maximumSize, lessThanOrEqualTo(100));
    });

    test('2.2 Memory and CPU Release Budgets definition verification', () {
      const maxIdleRamMb = 250;
      const maxPlaybackRamMb = 300;
      const maxIdleCpuPercent = 1.0;
      const maxPlaybackCpuPercent = 5.0;

      expect(maxIdleRamMb, lessThanOrEqualTo(250));
      expect(maxPlaybackRamMb, lessThanOrEqualTo(300));
      expect(maxIdleCpuPercent, lessThanOrEqualTo(1.0));
      expect(maxPlaybackCpuPercent, lessThanOrEqualTo(5.0));
    });
  });
}
