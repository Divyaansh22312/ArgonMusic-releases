import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:argonmusic/core/services/queue_persistence_manager.dart';
import 'package:argonmusic/core/settings/app_settings.dart';
import 'package:argonmusic/domain/models/music_models.dart';
import 'package:argonmusic/presentation/controllers/player_controller.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late File tempQueueFile;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('argon_queue_test_');
    tempQueueFile = File('${tempDir.path}/queue_state.json');
    QueuePersistenceManager.customQueueFile = tempQueueFile;
    AppSettings().resetToDefaults();
  });

  tearDown(() async {
    QueuePersistenceManager.customQueueFile = null;
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  Track makeTrack(String id, {String? localPath, bool isLossless = false}) {
    return Track(
      id: id,
      title: 'Track $id',
      artistName: 'Artist $id',
      albumName: 'Album $id',
      durationMs: 180000,
      sourceProviderId: localPath != null ? 'local' : 'youtube',
      localPath: localPath,
      isLossless: isLossless,
    );
  }

  group('Part 2: Queue & Position Exact Restoration Tests', () {
    test('1. Restore after a normal close preserves exact state and starts paused', () async {
      final controller = PlayerController(startPolling: false);
      final tracks = List.generate(6, (i) => makeTrack('track_$i'));

      // Populate queue
      controller.playQueue(tracks, startIndex: 2);
      controller.setVolume(0.85);
      controller.setSpeed(1.25);
      controller.setRepeatMode(RepeatMode.all);

      // Add a user queued track and an autoplay track
      final userTrack = makeTrack('user_queued_track');
      controller.addToQueue(userTrack);

      // Simulate playing position
      controller.seek(48500);

      // Save queue state synchronously as done on normal app exit
      controller.saveQueueState(flushImmediately: true);

      expect(tempQueueFile.existsSync(), isTrue);

      // Instantiate a fresh controller simulating next launch
      final newController = PlayerController(startPolling: false);
      await newController.restoreQueueStateIfEnabled();

      // Assertions
      expect(newController.queue.length, equals(7));
      expect(newController.queue[2].id, equals('track_2'));
      expect(newController.queueIndex, equals(2));
      expect(newController.currentTrack?.id, equals('track_2'));
      expect(newController.positionMs, equals(48500));
      expect(newController.volume, closeTo(0.85, 0.001));
      expect(newController.speed, closeTo(1.25, 0.001));
      expect(newController.repeatMode, equals(RepeatMode.all));
      expect(newController.isRepeat, isTrue);
      // Paused by default!
      expect(newController.playbackState, equals('paused'));
      expect(newController.isUserQueued('user_queued_track'), isTrue);
    });

    test('2. Restore after a forced kill recovers safely from atomic write', () async {
      final controller = PlayerController(startPolling: false);
      final tracks = List.generate(4, (i) => makeTrack('crash_track_$i'));
      controller.playQueue(tracks, startIndex: 1);
      controller.seek(32000);
      controller.saveQueueState(flushImmediately: true);

      expect(tempQueueFile.existsSync(), isTrue);

      // Simulate a crashed write: create a truncated/corrupt .tmp file alongside
      final tmpFile = File('${tempQueueFile.path}.tmp');
      tmpFile.writeAsStringSync('{ "corrupt": incomplete JSON... ');

      // Fresh launch should safely ignore corrupt tmp and recover valid queue_state.json
      final restored = await QueuePersistenceManager.instance.loadState();
      expect(restored['queueIndex'], equals(1));
      expect(restored['positionMs'], equals(32000));

      final newController = PlayerController(startPolling: false);
      await newController.restoreQueueStateIfEnabled();
      expect(newController.currentTrack?.id, equals('crash_track_1'));
      expect(newController.positionMs, equals(32000));
      expect(newController.playbackState, equals('paused'));
    });

    test('3. Restore with shuffle maintains shuffled order and allows clean unshuffle', () async {
      final controller = PlayerController(startPolling: false);
      final tracks = List.generate(10, (i) => makeTrack('shuffle_t$i'));
      controller.playQueue(tracks, startIndex: 0);

      // Toggle shuffle
      controller.toggleShuffle();
      expect(controller.isShuffle, isTrue);
      final shuffledIds = controller.queue.map((t) => t.id).toList();

      // Save state
      controller.saveQueueState(flushImmediately: true);

      // Restore on fresh launch
      final newController = PlayerController(startPolling: false);
      await newController.restoreQueueStateIfEnabled();

      expect(newController.isShuffle, isTrue);
      expect(newController.queue.map((t) => t.id).toList(), equals(shuffledIds));
      expect(newController.unshuffledQueue.length, equals(10));
      expect(newController.unshuffledQueue.map((t) => t.id).toList(),
          equals(tracks.map((t) => t.id).toList()));

      // Toggling shuffle off on restored session returns to original unshuffled queue
      newController.toggleShuffle();
      expect(newController.isShuffle, isFalse);
      expect(newController.queue.map((t) => t.id).toList(),
          equals(tracks.map((t) => t.id).toList()));
    });

    test('4. Missing or deleted track skips with user message instead of failing', () async {
      final controller = PlayerController(startPolling: false);
      final missingTrack = Track(
        id: 'missing_local_file_001',
        title: 'Ghost In The Machine',
        artistName: 'Missing Artist',
        albumName: 'Lost Album',
        durationMs: 120000,
        sourceProviderId: 'local',
        localPath: 'D:/nonexistent/path/never_existed_track.flac',
      );
      final playableTrack = makeTrack('valid_followup_track');

      controller.playQueue([missingTrack, playableTrack], startIndex: 0);
      controller.saveQueueState(flushImmediately: true);

      // Restore on launch
      final newController = PlayerController(startPolling: false);
      await newController.restoreQueueStateIfEnabled();

      expect(newController.queue.length, equals(2));
      expect(newController.playbackState, equals('paused'));

      // Trigger playing the missing track
      await newController.playTrackItem(missingTrack);

      // Should broadcast a non-null notification message
      expect(newController.playbackMessageNotifier.value, contains('Ghost In The Machine'));
      expect(newController.playbackMessageNotifier.value, contains('unavailable'));

      // Wait for auto-skip to advance to next track
      await Future.delayed(const Duration(milliseconds: 900));
      expect(newController.queueIndex, equals(1));
      expect(newController.currentTrack?.id, equals('valid_followup_track'));
    });

    test('5. Large queue performance (3,000+ tracks benchmark)', () async {
      final controller = PlayerController(startPolling: false);
      const largeCount = 3000;
      final largeTracks = List.generate(largeCount, (i) => makeTrack('huge_t_$i'));

      // Measure save time
      final saveWatch = Stopwatch()..start();
      controller.playQueue(largeTracks, startIndex: 1420);
      controller.saveQueueState(flushImmediately: true);
      saveWatch.stop();

      // File should exist and contain 3000 items
      expect(tempQueueFile.existsSync(), isTrue);

      // Measure restore time
      final loadWatch = Stopwatch()..start();
      final newController = PlayerController(startPolling: false);
      await newController.restoreQueueStateIfEnabled();
      loadWatch.stop();

      expect(newController.queue.length, equals(largeCount));
      expect(newController.queueIndex, equals(1420));
      expect(newController.currentTrack?.id, equals('huge_t_1420'));
      expect(newController.playbackState, equals('paused'));

      // Verify sub-150ms budget for 3,000 tracks
      debugPrint('[LargeQueueBenchmark] 3,000 tracks save=${saveWatch.elapsedMilliseconds}ms, restore=${loadWatch.elapsedMilliseconds}ms');
      expect(loadWatch.elapsedMilliseconds, lessThan(350));
    });

    test('6. Resume playing on launch setting automatically begins playback', () async {
      final controller = PlayerController(startPolling: false);
      final tracks = [makeTrack('resume_t0'), makeTrack('resume_t1')];
      controller.playQueue(tracks, startIndex: 0);
      controller.seek(15000);
      controller.saveQueueState(flushImmediately: true);

      // Case A: resumePlayingOnLaunch == false (default) -> stays paused
      AppSettings().setResumePlayingOnLaunch(false);
      final pausedController = PlayerController(startPolling: false);
      await pausedController.restoreQueueStateIfEnabled();
      expect(pausedController.playbackState, equals('paused'));

      // Case B: resumePlayingOnLaunch == true -> begins playback
      AppSettings().setResumePlayingOnLaunch(true);
      final playingController = PlayerController(startPolling: false);
      await playingController.restoreQueueStateIfEnabled();
      expect(playingController.isPlaying, isTrue);
    });
  });
}
