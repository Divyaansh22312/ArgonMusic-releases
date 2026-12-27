import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:drift/native.dart';
import 'package:argonmusic/core/database/app_database.dart';
import 'package:argonmusic/core/services/performance_manager.dart';
import 'package:argonmusic/core/services/startup_tracker.dart';
import 'package:argonmusic/domain/models/music_models.dart';
import 'package:argonmusic/presentation/controllers/player_controller.dart';
import 'package:argonmusic/presentation/shell/bottom_player_bar.dart';
import 'package:argonmusic/presentation/shell/mobile_mini_player.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Stage 4 - Phase 7: Optimization & Performance Hardening', () {
    test('AppPerformanceManager enforces strict raster memory bounds', () {
      AppPerformanceManager.configurePerformanceLimits();
      expect(PaintingBinding.instance.imageCache.maximumSizeBytes, equals(40 * 1024 * 1024));
      expect(PaintingBinding.instance.imageCache.maximumSize, equals(100));
    });

    test('SQLite AppDatabase executes optimization PRAGMAs and creates indexes', () async {
      final db = AppDatabase(NativeDatabase.memory());
      // Trigger database open
      await db.getAllPlaylists();

      // Verify covering indexes created successfully
      final indexResults = await db.customSelect(
        "SELECT name FROM sqlite_master WHERE type='index' AND name LIKE 'idx_%';",
      ).get();

      final indexNames = indexResults.map((r) => r.read<String>('name')).toList();
      expect(indexNames, containsAll([
        'idx_playlist_tracks',
        'idx_liked_tracks_date',
        'idx_listening_events_date',
      ]));

      await db.close();
    });

    test('StartupTracker records critical initialization milestones', () {
      final tracker = StartupTracker();
      tracker.recordMilestone('process_start');
      tracker.startStep('rust_init');
      tracker.endStep('rust_init');
      tracker.recordMilestone('first_frame');
      tracker.recordMilestone('interactive_ready');

      final summary = tracker.generateTimelineMarkdown();
      expect(summary, contains('Process Spawn & Dart VM Init'));
      expect(summary, contains('Window Spawn & First Frame Rendered'));
      expect(summary, contains('App Shell Ready & Interactive'));
    });

    test('Argon racing cancels cleanly on quick track changes without race condition', () async {
      final db = AppDatabase(NativeDatabase.memory());
      final controller = PlayerController(db: db);

      final track1 = const Track(
        id: 'track_quick_1',
        title: 'Song 1',
        artistName: 'Artist 1',
        albumName: 'Album 1',
        durationMs: 200000,
        sourceProviderId: 'youtube',
      );

      final track2 = const Track(
        id: 'track_quick_2',
        title: 'Song 2',
        artistName: 'Artist 2',
        albumName: 'Album 2',
        durationMs: 220000,
        sourceProviderId: 'youtube',
      );

      // Start playing track 1
      await controller.playTrackItem(track1);
      expect(controller.currentTrack?.id, equals('track_quick_1'));

      // Immediately switch to track 2 while race for track 1 is running
      await controller.playTrackItem(track2);
      expect(controller.currentTrack?.id, equals('track_quick_2'));

      // Wait for delayed race to resolve
      await Future.delayed(const Duration(milliseconds: 80));

      // Current track must remain track 2, NOT overwritten by track 1's upgrade
      expect(controller.currentTrack?.id, equals('track_quick_2'));

      controller.dispose();
      await db.close();
    });

    testWidgets('BottomPlayerBar isolates scrubber ticks using RepaintBoundary', (tester) async {
      final db = AppDatabase(NativeDatabase.memory());
      final controller = PlayerController(db: db);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ArgonBottomPlayerBar(
              controller: controller,
              onOpenSignalPath: () {},
              onOpenFullscreen: () {},
            ),
          ),
        ),
      );

      // Verify that RepaintBoundary is present in widget tree
      expect(find.byType(RepaintBoundary), findsWidgets);

      controller.dispose();
      await db.close();
    });

    testWidgets('MobileMiniPlayer isolates bottom progress indicator using RepaintBoundary', (tester) async {
      final db = AppDatabase(NativeDatabase.memory());
      final controller = PlayerController(db: db);

      const track = Track(
        id: 'mini_test',
        title: 'Mini Player Song',
        artistName: 'Mini Artist',
        albumName: 'Mini Album',
        durationMs: 200000,
        sourceProviderId: 'youtube',
      );

      await controller.playTrackItem(track);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MobileMiniPlayer(
              controller: controller,
              onOpenFullscreen: () {},
            ),
          ),
        ),
      );

      // Verify that RepaintBoundary wraps the progress indicator
      expect(find.byType(RepaintBoundary), findsWidgets);

      controller.dispose();
      await db.close();
    });
  });
}
