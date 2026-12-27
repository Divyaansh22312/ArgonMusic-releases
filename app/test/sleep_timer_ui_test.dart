import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:drift/native.dart';
import 'package:argonmusic/core/database/app_database.dart';
import 'package:argonmusic/core/settings/app_settings.dart';
import 'package:argonmusic/domain/models/music_models.dart';
import 'package:argonmusic/domain/sleep/sleep_timer_controller.dart';
import 'package:argonmusic/presentation/controllers/player_controller.dart';
import 'package:argonmusic/presentation/screens/fullscreen_now_playing.dart';
import 'package:argonmusic/presentation/shell/bottom_player_bar.dart';
import 'package:argonmusic/presentation/widgets/sleep/sleep_mode_overlay.dart';
import 'package:argonmusic/presentation/widgets/sleep/sleep_timer_modal.dart';

void main() {
  late AppDatabase db;
  late PlayerController controller;

  setUp(() {
    AppSettings().setReduceMotion(true);
    db = AppDatabase(NativeDatabase.memory());
    controller = PlayerController(startPolling: false, db: db);
  });

  tearDown(() async {
    AppSettings().setReduceMotion(false);
    controller.sleepTimer.cancel();
    controller.dispose();
    await db.close();
  });

  const testTrack = Track(
    id: 'sleep_ui_tr_1',
    title: 'Digital Love',
    artistName: 'Daft Punk',
    albumName: 'Discovery',
    durationMs: 298000,
    sourceProviderId: 'local',
    isLossless: true,
  );

  testWidgets('Sleep timer modal sheet allows selecting duration preset and starting timer', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 850);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    controller.addToQueue(testTrack);
    controller.playTrackItem(testTrack);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) {
              return ElevatedButton(
                onPressed: () => showSleepTimerModal(context, controller),
                child: const Text('Open Sleep Modal'),
              );
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Open modal
    await tester.tap(find.text('Open Sleep Modal'));
    await tester.pumpAndSettle();

    expect(find.text('Sleep Timer'), findsOneWidget);
    expect(find.text('QUICK PRESETS'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, '15 min'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, '30 min'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, '45 min'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, '60 min'), findsOneWidget);

    // Select 45 min preset
    await tester.tap(find.widgetWithText(ChoiceChip, '45 min'));
    await tester.pumpAndSettle();

    // Tap Start Sleep Timer button
    await tester.ensureVisible(find.text('Start Sleep Timer'));
    await tester.tap(find.text('Start Sleep Timer'));
    await tester.pumpAndSettle();

    // Verify timer is running with 45 minutes (approx 2700s)
    expect(controller.sleepTimer.isActive, isTrue);
    expect(controller.sleepTimer.state, SleepTimerState.running);
    expect(controller.sleepTimer.remainingSeconds, inInclusiveRange(2695, 2700));

    controller.sleepTimer.cancel();
  });

  testWidgets('Sleep timer modal displays active card with +5m and cancel when running', (WidgetTester tester) async {
    controller.sleepTimer.startDurationTimer(20);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) {
              return ElevatedButton(
                onPressed: () => showSleepTimerModal(context, controller),
                child: const Text('Open Active Modal'),
              );
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Open modal
    await tester.tap(find.text('Open Active Modal'));
    await tester.pumpAndSettle();

    expect(find.text('+5 min'), findsOneWidget);
    expect(find.text('Dimmed UI'), findsOneWidget);

    // Tap +5 min button
    await tester.tap(find.text('+5 min'));
    await tester.pumpAndSettle();

    expect(controller.sleepTimer.remainingSeconds, inInclusiveRange(1495, 1500));

    // Tap stop button
    await tester.tap(find.byTooltip('Cancel Timer'));
    await tester.pumpAndSettle();

    expect(controller.sleepTimer.isActive, isFalse);
  });

  testWidgets('SleepModeOverlay renders circular countdown ring, digits, and control buttons', (WidgetTester tester) async {
    controller.addToQueue(testTrack);
    controller.playTrackItem(testTrack);
    controller.sleepTimer.startDurationTimer(30);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SleepModeOverlay(
            controller: controller,
            onClose: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('SLEEP MODE'), findsOneWidget);
    expect(find.text('Digital Love'), findsOneWidget);
    expect(find.text('+5 Min'), findsOneWidget);
    expect(find.text('Fade Now'), findsOneWidget);
    expect(find.text('Stop Timer'), findsOneWidget);

    // Tap +5 Min
    await tester.tap(find.text('+5 Min'));
    await tester.pumpAndSettle();
    expect(controller.sleepTimer.remainingSeconds, inInclusiveRange(2095, 2100));

    // Tap Fade Now
    await tester.tap(find.text('Fade Now'));
    await tester.pumpAndSettle();
    expect(controller.sleepTimer.isFading, isTrue);

    controller.sleepTimer.cancel();
  });

  testWidgets('BottomPlayerBar and FullscreenNowPlaying include Sleep Timer trigger', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    controller.addToQueue(testTrack);
    controller.playTrackItem(testTrack);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          bottomNavigationBar: ArgonBottomPlayerBar(
            controller: controller,
            onOpenSignalPath: () {},
          ),
          body: FullscreenNowPlaying(
            controller: controller,
            onClose: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Bedtime icons present
    expect(find.byIcon(Icons.bedtime_outlined), findsWidgets);
  });
}
