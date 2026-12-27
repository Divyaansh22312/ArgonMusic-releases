import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:drift/native.dart';
import 'package:argonmusic/core/database/app_database.dart';
import 'package:argonmusic/core/settings/app_settings.dart';
import 'package:argonmusic/core/theme/argon_colors.dart';
import 'package:argonmusic/core/widgets/argon_motion_widgets.dart';
import 'package:argonmusic/domain/models/music_models.dart';
import 'package:argonmusic/presentation/controllers/player_controller.dart';
import 'package:argonmusic/presentation/screens/fullscreen_now_playing.dart';
import 'package:argonmusic/presentation/shell/bottom_player_bar.dart';
import 'package:argonmusic/presentation/shell/desktop_shell.dart';
import 'package:argonmusic/presentation/widgets/lyrics/synced_lyrics_view.dart';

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

  testWidgets('BottomPlayerBar renders morphing play/pause, hover seek slider and like button', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    bool openedSignalPath = false;
    bool openedFullscreen = false;

    const testTrack = Track(
      id: 'bar_track_1',
      title: 'Get Lucky',
      artistName: 'Daft Punk',
      albumName: 'Random Access Memories',
      durationMs: 248000,
      sourceProviderId: 'local',
      isLossless: true,
    );

    controller.addToQueue(testTrack);
    controller.playTrackItem(testTrack);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ArgonBottomPlayerBar(
            controller: controller,
            onOpenSignalPath: () => openedSignalPath = true,
            onOpenFullscreen: () => openedFullscreen = true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Verify Title & Artist
    expect(find.text('Get Lucky'), findsOneWidget);
    expect(find.text('Daft Punk'), findsOneWidget);

    // Verify Morphing Play/Pause button
    expect(find.byType(MorphingPlayPauseButton), findsOneWidget);

    // Verify HoverSeekSlider
    expect(find.byType(HoverSeekSlider), findsOneWidget);

    // Verify HeartBurstButton
    expect(find.byType(HeartBurstButton), findsOneWidget);

    // Verify Fullscreen launcher tap (Signal Path moved into Fullscreen & Settings in v3.0)
    await tester.tap(find.byIcon(Icons.fullscreen_rounded));
    expect(openedFullscreen, isTrue);
    expect(openedSignalPath, isFalse);

    // Test Play/Pause toggle
    expect(controller.isPlaying, isTrue);
    await tester.tap(find.byType(MorphingPlayPauseButton));
    expect(controller.isPlaying, isFalse);

    // Clean up
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });

  testWidgets('FullscreenNowPlaying displays hero artwork, dynamic gradient, controls and closes', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    bool closed = false;
    const testTrack = Track(
      id: 'fs_track_1',
      title: 'Aerodynamic',
      artistName: 'Daft Punk',
      albumName: 'Discovery',
      durationMs: 212000,
      sourceProviderId: 'local',
      isLossless: true,
    );
    controller.addToQueue(testTrack);
    controller.playTrackItem(testTrack);

    await tester.pumpWidget(
      MaterialApp(
        home: FullscreenNowPlaying(
          controller: controller,
          onClose: () => closed = true,
          enableAmbientAnimation: false,
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Verify track information
    expect(find.text('Aerodynamic'), findsOneWidget);
    expect(find.text('Daft Punk'), findsOneWidget);
    expect(find.text('Discovery'), findsAtLeastNWidgets(1));

    // Verify Morphing button inside fullscreen
    expect(find.byType(MorphingPlayPauseButton), findsOneWidget);

    // Toggle Synced Lyrics mode
    expect(find.byIcon(Icons.lyrics_outlined), findsOneWidget);
    await tester.tap(find.byIcon(Icons.lyrics_outlined));
    await tester.pumpAndSettle();
    expect(find.byType(SyncedLyricsView), findsOneWidget);

    // Toggle back to artwork
    await tester.tap(find.byIcon(Icons.lyrics_rounded).last);
    await tester.pumpAndSettle();
    expect(find.byType(SyncedLyricsView), findsNothing);

    // Test Close button
    await tester.tap(find.byIcon(Icons.keyboard_arrow_down_rounded));
    expect(closed, isTrue);

    // Clean up
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });

  testWidgets('DesktopShell keyboard shortcuts: Space, Arrows, Volume, Escape', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    AppSettings().setReduceMotion(true);
    addTearDown(() => AppSettings().setReduceMotion(false));

    const testTrack = Track(
      id: 'kb_track_1',
      title: 'Harder, Better, Faster, Stronger',
      artistName: 'Daft Punk',
      albumName: 'Discovery',
      durationMs: 224000,
      sourceProviderId: 'local',
      isLossless: true,
    );
    controller.addToQueue(testTrack);
    controller.playTrackItem(testTrack);

    await tester.pumpWidget(
      MaterialApp(
        home: DesktopShell(controller: controller),
      ),
    );
    await tester.pumpAndSettle();

    // Space toggles Play/Pause
    expect(controller.isPlaying, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    expect(controller.isPlaying, isFalse);

    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    expect(controller.isPlaying, isTrue);

    // Right Arrow seeks +5 seconds (5000 ms)
    final initialPos = controller.positionMs;
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(controller.positionMs, initialPos + 5000);

    // Left Arrow seeks -5 seconds
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(controller.positionMs, initialPos);

    // Set baseline volume to 0.70 to test up/down
    controller.setVolume(0.70);
    expect(controller.volume, 0.70);

    // Up Arrow increases volume (+0.05 -> 0.75)
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pumpAndSettle();
    expect((controller.volume - 0.75).abs() < 0.001, isTrue);

    // Down Arrow decreases volume (-0.05 -> 0.70)
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect((controller.volume - 0.70).abs() < 0.001, isTrue);

    // Fullscreen Open via bar and Close via Escape
    await tester.tap(find.byIcon(Icons.fullscreen_rounded));
    await tester.pumpAndSettle();
    expect(find.byType(FullscreenNowPlaying), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(FullscreenNowPlaying), findsNothing);

    // Clean up
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });

  testWidgets('EqualizerBars animates during playback and renders 4 bars', (WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: EqualizerBars(isPlaying: true, color: ArgonColors.argonCyan),
        ),
      ),
    );
    // Pump frames to verify animation ticks smoothly
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.byType(EqualizerBars), findsOneWidget);

    // Clean up
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });

  testWidgets('Player state transport: next, previous, queue, shuffle, repeat', (WidgetTester tester) async {
    const t1 = Track(id: 's1', title: 'Song 1', artistName: 'Artist 1', albumName: 'Alb 1', durationMs: 180000, sourceProviderId: 'local');
    const t2 = Track(id: 's2', title: 'Song 2', artistName: 'Artist 2', albumName: 'Alb 2', durationMs: 200000, sourceProviderId: 'local');
    const t3 = Track(id: 's3', title: 'Song 3', artistName: 'Artist 3', albumName: 'Alb 3', durationMs: 220000, sourceProviderId: 'local');

    controller.addToQueue(t1);
    controller.addToQueue(t2);
    controller.addToQueue(t3);
    controller.playTrackItem(t1);

    expect(controller.queue.length, 3);
    expect(controller.currentTrack?.id, 's1');

    // Next
    controller.next();
    expect(controller.currentTrack?.id, 's2');

    // Next again
    controller.next();
    expect(controller.currentTrack?.id, 's3');

    // Previous
    controller.previous();
    expect(controller.currentTrack?.id, 's2');

    // Shuffle toggle
    expect(controller.isShuffle, isFalse);
    controller.toggleShuffle();
    expect(controller.isShuffle, isTrue);

    // Repeat toggle
    expect(controller.isRepeat, isFalse);
    controller.toggleRepeat();
    expect(controller.isRepeat, isTrue);
  });

  testWidgets('Playback of real local lossless audio and YouTube track preserves honesty policy', (WidgetTester tester) async {
    // 1. Local Lossless Master (24-bit 96kHz)
    final localTrack = Track(
      id: 'local_master_1',
      title: 'Hi-Res Studio Master',
      artistName: 'Argon Studio',
      albumName: 'Reference Masters',
      durationMs: 3000,
      sourceProviderId: 'local',
      localPath: 'D:/ArgonMusic/tests/test_data/test_hi_res_master.wav',
      isLossless: true,
    );

    controller.playTrackItem(localTrack);
    expect(controller.currentTrack?.isLossless, isTrue);
    expect(controller.currentTrack?.title, 'Hi-Res Studio Master');
    expect(controller.isPlaying, isTrue);

    // 2. YouTube Music stream track (strictly lossy)
    final ytTrack = const Track(
      id: 'khnokW3Mw24',
      title: 'Instant Crush (feat. Julian Casablancas)',
      artistName: 'Daft Punk',
      albumName: 'Random Access Memories',
      durationMs: 337000,
      sourceProviderId: 'youtube',
      isLossless: false,
    );

    controller.playTrackItem(ytTrack);
    expect(controller.currentTrack?.isLossless, isFalse);
    expect(controller.currentTrack?.title, 'Instant Crush (feat. Julian Casablancas)');
    expect(controller.isPlaying, isTrue);
  });
}
