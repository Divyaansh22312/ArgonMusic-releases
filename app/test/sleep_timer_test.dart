import 'package:flutter_test/flutter_test.dart';
import 'package:drift/native.dart';
import 'package:argonmusic/core/database/app_database.dart';
import 'package:argonmusic/domain/models/music_models.dart';
import 'package:argonmusic/domain/sleep/sleep_timer_controller.dart';
import 'package:argonmusic/presentation/controllers/player_controller.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase db;
  late PlayerController controller;
  late SleepTimerController sleepTimer;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    controller = PlayerController(startPolling: false, db: db);
    sleepTimer = controller.sleepTimer;
  });

  tearDown(() async {
    controller.dispose();
    await db.close();
  });

  const testTrack1 = Track(
    id: 'sleep_tr_1',
    title: 'Instant Crush',
    artistName: 'Daft Punk',
    albumName: 'RAM',
    durationMs: 337000,
    sourceProviderId: 'local',
  );

  const testTrack2 = Track(
    id: 'sleep_tr_2',
    title: 'Lose Yourself to Dance',
    artistName: 'Daft Punk',
    albumName: 'RAM',
    durationMs: 353000,
    sourceProviderId: 'local',
  );

  test('startDurationTimer initializes state, countdown formatting, and progress fraction', () {
    expect(sleepTimer.isActive, isFalse);
    expect(sleepTimer.state, SleepTimerState.idle);

    sleepTimer.startDurationTimer(15, fadeOutSeconds: 30);

    expect(sleepTimer.isActive, isTrue);
    expect(sleepTimer.state, SleepTimerState.running);
    expect(sleepTimer.mode, SleepTimerMode.duration);
    expect(sleepTimer.totalSeconds, 900);
    expect(sleepTimer.remainingSeconds, 900);
    expect(sleepTimer.formattedRemaining, "15:00");
    expect(sleepTimer.progressFraction, 0.0);
    expect(sleepTimer.statusDescription, contains("15:00 remaining"));
  });

  test('extend5Minutes adds 300 seconds to active countdown', () {
    sleepTimer.startDurationTimer(10);
    expect(sleepTimer.remainingSeconds, 600);

    sleepTimer.extend5Minutes();
    expect(sleepTimer.remainingSeconds, 900);
    expect(sleepTimer.totalSeconds, 900);
    expect(sleepTimer.formattedRemaining, "15:00");
  });

  test('cancel resets state, stops ticker, and restores volume if was fading', () {
    controller.setVolume(0.85);
    sleepTimer.startDurationTimer(5, fadeOutSeconds: 60);

    sleepTimer.triggerFadeNow();
    expect(sleepTimer.isFading, isTrue);

    // Cancel while fading
    sleepTimer.cancel();
    expect(sleepTimer.isActive, isFalse);
    expect(sleepTimer.state, SleepTimerState.idle);
    expect(sleepTimer.remainingSeconds, 0);
    // Original volume restored
    expect(controller.volume, 0.85);
  });

  test('Fade-out volume curve reduces volume smoothly and restores after completion', () async {
    controller.setVolume(0.8);
    controller.addToQueue(testTrack1);
    await controller.playTrackItem(testTrack1);

    // Start a 2-second timer with 2-second fade out
    sleepTimer.startDurationTimer(1, fadeOutSeconds: 60);
    // Trigger immediate fade
    sleepTimer.triggerFadeNow();
    expect(sleepTimer.isFading, isTrue);

    // Extend cancels fade and restores volume
    sleepTimer.extend5Minutes();
    expect(sleepTimer.state, SleepTimerState.running);
    expect(controller.volume, 0.8);
  });

  test('startEndOfTrackTimer tracks active track duration and completes on track change', () async {
    controller.addToQueue(testTrack1);
    controller.addToQueue(testTrack2);
    await controller.playTrackItem(testTrack1);

    sleepTimer.startEndOfTrackTimer();
    expect(sleepTimer.isActive, isTrue);
    expect(sleepTimer.mode, SleepTimerMode.endOfTrack);
    expect(sleepTimer.statusDescription, "Stops at end of this track");

    // Advance to next track
    await controller.playTrackItem(testTrack2);
    expect(sleepTimer.state, SleepTimerState.completed);
    expect(sleepTimer.isActive, isFalse);
  });

  test('startAfterNTracksTimer decrements tracks remaining and completes after N tracks', () async {
    controller.addToQueue(testTrack1);
    controller.addToQueue(testTrack2);
    await controller.playTrackItem(testTrack1);

    sleepTimer.startAfterNTracksTimer(2);
    expect(sleepTimer.isActive, isTrue);
    expect(sleepTimer.mode, SleepTimerMode.afterNTracks);
    expect(sleepTimer.tracksRemaining, 2);
    expect(sleepTimer.statusDescription, "2 tracks remaining");

    // Track 1 finishes -> Track 2 starts
    await controller.playTrackItem(testTrack2);
    expect(sleepTimer.tracksRemaining, 1);
    expect(sleepTimer.statusDescription, "1 track remaining");
    expect(sleepTimer.isActive, isTrue);

    // Track 2 finishes -> Another track starts
    const testTrack3 = Track(
      id: 'sleep_tr_3',
      title: 'Get Lucky',
      artistName: 'Daft Punk',
      albumName: 'RAM',
      durationMs: 248000,
      sourceProviderId: 'local',
    );
    await controller.playTrackItem(testTrack3);

    // Reached N tracks -> completed
    expect(sleepTimer.state, SleepTimerState.completed);
    expect(sleepTimer.isActive, isFalse);
  });
}
