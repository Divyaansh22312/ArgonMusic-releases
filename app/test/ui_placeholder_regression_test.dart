import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:argonmusic/core/database/app_database.dart';
import 'package:argonmusic/core/settings/app_settings.dart';
import 'package:argonmusic/domain/models/music_models.dart';
import 'package:argonmusic/presentation/controllers/player_controller.dart';
import 'package:argonmusic/presentation/screens/home_screen.dart';
import 'package:argonmusic/presentation/screens/library_screen.dart';
import 'package:argonmusic/presentation/screens/fullscreen_now_playing.dart';
import 'package:argonmusic/presentation/shell/bottom_player_bar.dart';
import 'package:argonmusic/presentation/shell/right_panel.dart';
import 'package:argonmusic/presentation/shell/desktop_shell.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase inMemoryDb;
  late PlayerController controller;

  setUp(() {
    HomeScreen.devMockDataEnabled = true;
    AppSettings().setReduceMotion(true);
    inMemoryDb = AppDatabase(NativeDatabase.memory());
    controller = PlayerController(startPolling: false, db: inMemoryDb);
  });

  tearDown(() async {
    HomeScreen.devMockDataEnabled = false;
    AppSettings().setReduceMotion(false);
    controller.dispose();
    await inMemoryDb.close();
  });

  testWidgets('Regression: removed placeholders never appear anywhere across shells and screens', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    AppSettings().setReduceMotion(true);
    addTearDown(() => AppSettings().setReduceMotion(false));

    // 1. Mount DesktopShell in idle state
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DesktopShell(controller: controller),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Verify zero occurrences of removed placeholder banners and pills in idle state
    expect(find.textContaining('DSP Processed Output'), findsNothing,
        reason: 'DSP Processed Output banner was removed in Stage 5.5 and must never appear');
    expect(find.textContaining('Hardware direct DAC link'), findsNothing,
        reason: 'Hardware direct DAC link banner was removed in Stage 5.5 and must never appear');
    expect(find.text('Ready'), findsNothing,
        reason: 'Fake "Ready" pill in BottomPlayerBar was removed in Stage 5.5 and must never render when idle');
    expect(find.textContaining('Lossless Studio Master'), findsNothing,
        reason: 'Fake "Lossless Studio Master" subtitle was removed in Stage 5.5');
    expect(find.textContaining('24-bit / 96 kHz FLAC'), findsNothing,
        reason: 'Fake "24-bit / 96 kHz FLAC" subtitle was removed in Stage 5.5');
    expect(find.text('FLAC 24/96'), findsNothing,
        reason: 'Fake "FLAC 24/96" badge was removed in Stage 5.5');

    // 2. Test HomeScreen specifically with mock mode enabled
    HomeScreen.devMockDataEnabled = true;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HomeScreen(controller: controller),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Lossless Studio Master'), findsNothing);
    expect(find.textContaining('24-bit / 96 kHz FLAC'), findsNothing);
    HomeScreen.devMockDataEnabled = false;

    // 3. Test RightPanel directly without track loaded
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ArgonRightPanel(
            controller: controller,
            onOpenSignalPath: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('DSP Processed Output'), findsNothing);
    expect(find.textContaining('Hardware direct DAC link'), findsNothing);

    // 4. Test BottomPlayerBar directly without track loaded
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
    await tester.pumpAndSettle();
    expect(find.text('Ready'), findsNothing);

    // 5. Test FullscreenNowPlaying directly
    await tester.pumpWidget(
      MaterialApp(
        home: FullscreenNowPlaying(
          controller: controller,
          onClose: () {},
          enableAmbientAnimation: false,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('DSP Processed Output'), findsNothing);
    expect(find.text('Ready'), findsNothing);

    // 6. Test LibraryScreen Liked tab with real track
    const sampleTrack = Track(
      id: 'liked_1',
      title: 'Get Lucky',
      artistName: 'Daft Punk',
      albumName: 'Random Access Memories',
      durationMs: 248000,
      sourceProviderId: 'local',
      isLossless: true,
    );
    await controller.toggleLikeTrack(sampleTrack);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LibraryScreen(controller: controller),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Navigate to Liked Songs tab
    await tester.tap(find.text('Liked Songs').first);
    await tester.pumpAndSettle();
    expect(find.text('FLAC 24/96'), findsNothing);
    expect(find.text('LOSSLESS'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });

  testWidgets('BottomPlayerBar Listen Together button opens real ListenTogetherModal', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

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
    await tester.pumpAndSettle();

    final ltIcon = find.byIcon(Icons.group_work_outlined);
    expect(ltIcon, findsOneWidget);
    await tester.tap(ltIcon);
    await tester.pumpAndSettle();

    expect(find.text('Listen Together'), findsOneWidget);
    expect(find.text('Host Session'), findsOneWidget);
    expect(find.text('Join Friend'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });
}
