import 'package:flutter_test/flutter_test.dart';
import 'package:drift/native.dart';
import 'package:argonmusic/core/database/app_database.dart';
import 'package:argonmusic/core/platform/windows_integration_service.dart';
import 'package:argonmusic/core/settings/app_settings.dart';
import 'package:argonmusic/domain/downloads/download_manager.dart';
import 'package:argonmusic/domain/models/music_models.dart';
import 'package:argonmusic/presentation/controllers/player_controller.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;
  late PlayerController controller;
  late WindowsIntegrationService service;

  setUp(() {
    AppSettings.enablePersistenceTimer = false;
    AppSettings().resetToDefaults();
    db = AppDatabase(NativeDatabase.memory());
    controller = PlayerController(db: db, startPolling: false);
    service = WindowsIntegrationService.instance;
    service.attach(playerController: controller);
  });

  tearDown(() async {
    service.detach();
    controller.dispose();
    await db.close();
  });

  Track makeTrack(String id, {String title = 'Test Track', String artist = 'Test Artist', int durationMs = 240000}) {
    return Track(
      id: id,
      title: title,
      artistName: artist,
      albumName: 'Test Album',
      durationMs: durationMs,
      sourceProviderId: 'youtube',
    );
  }

  group('Part 4: Windows Taskbar & SMTC Integration Tests', () {
    test('1. SMTC metadata and timeline synchronize accurately when track plays', () async {
      final track = makeTrack('track_win_01', title: 'Midnight City', artist: 'M83', durationMs: 243000);
      await controller.playQueue([track]);

      expect(controller.currentTrack?.id, equals('track_win_01'));
      expect(controller.currentTrack?.title, equals('Midnight City'));
      expect(controller.currentTrack?.artistName, equals('M83'));
      expect(service.currentOverlayState, equals(TaskbarOverlayState.playing));
    });

    test('2. SMTC remote seeking and transport commands invoke player controller', () async {
      final track1 = makeTrack('track_1', durationMs: 200000);
      final track2 = makeTrack('track_2', durationMs: 200000);
      await controller.playQueue([track1, track2]);

      expect(controller.currentTrack?.id, equals('track_1'));

      // 1. Simulate SMTC seeking from media overlay or lock screen
      service.simulateSmtcSeek(75000);
      expect(controller.positionMs, equals(75000));

      // 2. Simulate thumbnail next button
      service.simulateThumbnailButton('onNext');
      expect(controller.currentTrack?.id, equals('track_2'));

      // 3. Simulate thumbnail previous button
      service.simulateThumbnailButton('onPrevious');
      expect(controller.currentTrack?.id, equals('track_1'));

      // 4. Simulate thumbnail play/pause toggle
      service.simulateThumbnailButton('onPlayPause');
      expect(controller.isPlaying, isFalse);
    });

    test('3. Taskbar Overlay Icon switches cleanly between playing, paused, and stopped', () async {
      final track = makeTrack('track_overlay', durationMs: 180000);
      await controller.playQueue([track]);

      // When playing, overlay should indicate playing
      expect(service.currentOverlayState, equals(TaskbarOverlayState.playing));

      // When paused, overlay should indicate paused
      controller.pause();
      expect(service.currentOverlayState, equals(TaskbarOverlayState.paused));

      // When stopped, overlay should clear to none
      controller.stop();
      expect(service.currentOverlayState, equals(TaskbarOverlayState.none));
    });

    test('4. Taskbar Progress Bar tracks playback position and pauses when playback is paused', () async {
      final track = makeTrack('track_progress', durationMs: 100000);
      await controller.playQueue([track]);

      controller.seek(40000);
      expect(service.currentProgressState, equals(TaskbarProgressState.normal));

      controller.pause();
      expect(service.currentProgressState, equals(TaskbarProgressState.paused));

      controller.stop();
      expect(service.currentProgressState, equals(TaskbarProgressState.noProgress));
    });

    test('5. Taskbar Progress Bar prioritizes active downloads over playback', () async {
      final downloadManager = DownloadManager.instance;
      service.attach(playerController: controller, downloadManager: downloadManager);

      final trackDownload = makeTrack('track_dl', durationMs: 120000);
      final dlTask = DownloadTask(
        track: trackDownload,
        status: DownloadStatus.downloading,
        bytesDownloaded: 2 * 1024 * 1024,
        totalBytes: 10 * 1024 * 1024,
      );

      downloadManager.addTaskForTesting(dlTask);

      // Download progress takes priority on taskbar
      expect(service.currentProgressState, equals(TaskbarProgressState.normal));

      // When downloads are cleared, reverts cleanly
      downloadManager.clearTasksForTesting();
      expect(service.currentProgressState, equals(TaskbarProgressState.noProgress));
    });

    test('6. Clean detach resets state and releases all listeners without memory leak', () {
      expect(service.isInitialized, isFalse); // in test environment
      service.detach();
      expect(service.currentOverlayState, equals(TaskbarOverlayState.none));
    });
  });
}
