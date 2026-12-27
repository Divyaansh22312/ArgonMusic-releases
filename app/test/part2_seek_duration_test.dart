import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:drift/native.dart';
import 'package:argonmusic/core/database/app_database.dart';
import 'package:argonmusic/core/widgets/argon_motion_widgets.dart';
import 'package:argonmusic/domain/models/music_models.dart';
import 'package:argonmusic/presentation/controllers/player_controller.dart';
import 'package:argonmusic/presentation/shell/bottom_player_bar.dart';
import 'package:argonmusic/presentation/widgets/player/mini_player_dialog.dart';

void main() {
  late AppDatabase db;
  late PlayerController controller;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    controller = PlayerController(startPolling: false, db: db);
  });

  tearDown(() async {
    controller.dispose();
    await db.close();
  });

  group('Part 2: Seek bar & Duration Tests', () {
    testWidgets('HoverSeekSlider displays live indeterminate bar when isLiveOrUnknown is true', (tester) async {
      double? seekedValue;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 300,
                child: HoverSeekSlider(
                  progress: 0.0,
                  durationMs: 0,
                  isLiveOrUnknown: true,
                  isBuffering: false,
                  formatTime: (ms) => "$ms",
                  onSeek: (val) => seekedValue = val,
                ),
              ),
            ),
          ),
        ),
      );

      // Verify Slider is NOT present when duration is unknown/live
      expect(find.byType(Slider), findsNothing);
      expect(seekedValue, isNull);
    });

    testWidgets('HoverSeekSlider renders active Slider and handles drag/seek when durationMs > 0', (tester) async {
      double? seekedValue;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 400,
                child: HoverSeekSlider(
                  progress: 0.25,
                  durationMs: 200000,
                  isBuffering: false,
                  formatTime: (ms) => "${ms ~/ 1000}s",
                  onSeek: (val) => seekedValue = val,
                ),
              ),
            ),
          ),
        ),
      );

      expect(find.byType(Slider), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsNothing);

      // Tap on the slider at roughly 75% width
      final sliderFinder = find.byType(Slider);
      final sliderRect = tester.getRect(sliderFinder);
      final tapTarget = Offset(sliderRect.left + sliderRect.width * 0.75, sliderRect.center.dy);
      await tester.tapAt(tapTarget);
      await tester.pumpAndSettle();

      expect(seekedValue, isNotNull);
      expect(seekedValue!, closeTo(0.75, 0.15));
    });

    testWidgets('HoverSeekSlider renders buffering state cleanly', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 300,
                child: HoverSeekSlider(
                  progress: 0.1,
                  durationMs: 180000,
                  isBuffering: true,
                  formatTime: (ms) => "$ms",
                  onSeek: (_) {},
                ),
              ),
            ),
          ),
        ),
      );

      expect(find.byType(Slider), findsOneWidget);
    });

    testWidgets('ArgonBottomPlayerBar displays LIVE and disables seeking on live track', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      const liveTrack = Track(
        id: 'live_stream_1',
        title: 'Lofi Girl Live Stream',
        artistName: 'Lofi Girl',
        albumName: 'Live Radio',
        sourceProviderId: 'youtube_music',
        durationMs: 0,
      );

      controller.playTrackItem(liveTrack);
      await tester.pump();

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

      expect(find.text("LIVE"), findsOneWidget);
      expect(find.byType(HoverSeekSlider), findsOneWidget);
      expect(find.descendant(of: find.byType(HoverSeekSlider), matching: find.byType(Slider)), findsNothing);
    });

    testWidgets('ArgonBottomPlayerBar displays real formatted duration on standard track', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      const standardTrack = Track(
        id: 'track_std_1',
        title: 'Get Lucky',
        artistName: 'Daft Punk',
        albumName: 'Random Access Memories',
        sourceProviderId: 'youtube_music',
        durationMs: 248000, // 4:08
      );

      controller.playTrackItem(standardTrack);
      await tester.pump();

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

      expect(find.text("4:08"), findsOneWidget);
      expect(find.text("0:00"), findsOneWidget);
      expect(find.byType(HoverSeekSlider), findsOneWidget);
    });

    testWidgets('MiniPlayerDialog handles live vs normal duration correctly', (tester) async {
      const liveTrack = Track(
        id: 'mini_live_1',
        title: 'Live Radio',
        artistName: 'Radio Host',
        albumName: 'Broadcast',
        sourceProviderId: 'youtube_music',
        durationMs: 0,
      );

      controller.playTrackItem(liveTrack);
      await tester.pump();

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => showMiniPlayerDialog(context, controller),
              child: const Text('Open Mini'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open Mini'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text("LIVE"), findsOneWidget);
    });
  });
}
