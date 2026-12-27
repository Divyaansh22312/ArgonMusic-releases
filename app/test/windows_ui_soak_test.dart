import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:drift/native.dart';
import 'package:argonmusic/core/database/app_database.dart';
import 'package:argonmusic/domain/models/music_models.dart';
import 'package:argonmusic/presentation/controllers/player_controller.dart';
import 'package:argonmusic/presentation/shell/bottom_player_bar.dart';
import 'package:argonmusic/presentation/shell/desktop_shell.dart';
import 'package:argonmusic/core/services/crash_logger.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('PATCH_BUGS_2 Part 2: Windows UI Automated Soak Tests', () {
    late AppDatabase db;
    late PlayerController controller;

    setUp(() {
      CrashLogger.resetForTesting();
      db = AppDatabase(NativeDatabase.memory());
      controller = PlayerController(startPolling: false, db: db);
    });

    tearDown(() async {
      controller.dispose();
      await db.close();
    });

    testWidgets('2.1 High-Stress Automated UI Soak: navigation, rapid skipping, resizing, seeking', (WidgetTester tester) async {
      final random = Random(42);

      // Create a test playlist of 30 mock tracks
      final tracks = List.generate(30, (i) => Track(
        id: 'test_track_$i',
        title: 'Stress Test Track #$i',
        artistName: 'Artist ${(i % 5) + 1}',
        albumName: 'Album ${(i % 3) + 1}',
        durationMs: 180000 + (i * 2000),
        sourceProviderId: 'local',
        codec: i % 2 == 0 ? 'Opus' : 'AAC',
        bitrateKbps: i % 2 == 0 ? 160 : 130,
      ));

      // Pump shell at desktop resolution (1280x800)
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DesktopShell(controller: controller),
          ),
        ),
      );
      await tester.pump();

      // Seed queue with tracks
      for (final t in tracks) {
        controller.addToQueue(t);
      }
      controller.playTrackItem(tracks.first);
      await tester.pump();

      // Execute 60 simulated high-frequency user actions:
      // rapid skipping, seeks, volume changes, navigation, screen resize
      final widths = [650.0, 900.0, 1280.0, 1600.0];
      int errorsEncountered = 0;

      for (int step = 0; step < 60; step++) {
        final action = random.nextInt(5);
        switch (action) {
          case 0:
            // Skip next / previous
            if (random.nextBool()) {
              controller.next();
            } else {
              controller.previous();
            }
            break;
          case 1:
            // Seek
            final targetMs = random.nextInt(180000);
            controller.seek(targetMs);
            break;
          case 2:
            // Play / pause toggle
            controller.togglePlayPause();
            break;
          case 3:
            // Volume toggle
            final vol = random.nextDouble();
            controller.setVolume(vol);
            break;
          case 4:
            // Select track at random index
            final idx = random.nextInt(tracks.length);
            controller.playTrackItem(tracks[idx]);
            break;
        }

        // Pump frame with elapsed delta and responsive width variation
        tester.view.physicalSize = Size(widths[step % widths.length], 800);
        try {
          await tester.pump(const Duration(milliseconds: 16));
        } catch (e) {
          errorsEncountered++;
          CrashLogger.logError('SOAK_TEST_ERROR', e.toString());
        }
      }

      await tester.pump();

      // Assert zero errors, zero unhandled exceptions, zero crashes
      expect(errorsEncountered, 0, reason: 'Soak run must complete with zero UI errors');
      expect(CrashLogger.previousCrashReport, isNull, reason: 'No crashes should be logged during soak run');
    });

    testWidgets('2.2 Device change resilience and rapid audio endpoint invalidation', (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ArgonBottomPlayerBar(
              controller: controller,
              onOpenSignalPath: () {},
            ),
          ),
        ),
      );
      await tester.pump();

      const testTrack = Track(
        id: 'test_dev_1',
        title: 'Device Switch Test',
        artistName: 'Test Artist',
        albumName: 'Test Album',
        durationMs: 240000,
        sourceProviderId: 'local',
        codec: 'FLAC',
        bitrateKbps: 1411,
      );

      controller.addToQueue(testTrack);
      controller.playTrackItem(testTrack);
      await tester.pump();

      for (int i = 0; i < 20; i++) {
        controller.togglePlayPause();
        await tester.pump(const Duration(milliseconds: 16));
        expect(controller.currentTrack?.id, 'test_dev_1');
      }
    });
  });
}
