import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:drift/native.dart';
import 'package:argonmusic/core/database/app_database.dart';
import 'package:argonmusic/core/settings/app_settings.dart';
import 'package:argonmusic/core/theme/argon_colors.dart';
import 'package:argonmusic/core/theme/argon_typography.dart';
import 'package:argonmusic/domain/models/music_models.dart';
import 'package:argonmusic/presentation/controllers/player_controller.dart';
import 'package:argonmusic/presentation/shell/desktop_shell.dart';
import 'package:argonmusic/presentation/shell/mobile_shell.dart';
import 'package:argonmusic/presentation/screens/fullscreen_now_playing.dart';
import 'package:argonmusic/presentation/screens/home_screen.dart';
import 'package:argonmusic/presentation/widgets/sleep/sleep_mode_overlay.dart';
import 'package:argonmusic/src/rust/signal_path.dart';
import 'package:argonmusic/core/widgets/signal_path_modal.dart';
import 'package:argonmusic/domain/models/lyrics_models.dart';
import 'package:argonmusic/presentation/screens/settings_screen.dart';
import 'package:argonmusic/presentation/widgets/settings/equalizer_sheet.dart';
import 'package:argonmusic/presentation/widgets/settings/replay_stats_modal.dart';
import 'package:argonmusic/presentation/widgets/lyrics/lyric_share_dialog.dart';
import 'package:argonmusic/presentation/widgets/player/mini_player_dialog.dart';
import 'package:argonmusic/presentation/widgets/sleep/sleep_timer_modal.dart';
import 'package:argonmusic/presentation/widgets/onboarding/onboarding_modal.dart';
import 'package:argonmusic/presentation/widgets/player/song_info_dialog.dart';
import 'package:argonmusic/presentation/widgets/player/track_share_dialog.dart';
import 'package:argonmusic/presentation/screens/legal_screen.dart';

void main() {
  testWidgets('Generate Stage B screens screenshots', (WidgetTester tester) async {
    HomeScreen.devMockDataEnabled = true;
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final db = AppDatabase(NativeDatabase.memory());
    final controller = PlayerController(startPolling: false, db: db);
    AppSettings().setReduceMotion(true);
    addTearDown(() async {
      HomeScreen.devMockDataEnabled = false;
      AppSettings().setReduceMotion(false);
      controller.dispose();
      await db.close();
    });

    final boundaryKey = GlobalKey();

    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          brightness: Brightness.dark,
          scaffoldBackgroundColor: ArgonColors.background,
          fontFamily: ArgonTypography.fontFamily,
          colorScheme: const ColorScheme.dark(
            primary: ArgonColors.argonCyan,
            secondary: ArgonColors.argonViolet,
            surface: ArgonColors.surfaceDark,
          ),
        ),
        builder: (context, child) => RepaintBoundary(
          key: boundaryKey,
          child: child!,
        ),
        home: DesktopShell(controller: controller),
      ),
    );
    await tester.pumpAndSettle();

    final dir = Directory('D:/ArgonMusic/docs/screenshots');
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }

    Future<void> saveScreenshot(String filename) async {
      await tester.runAsync(() async {
        final boundary = boundaryKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await boundary.toImage(pixelRatio: 1.0);
        final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
        File('D:/ArgonMusic/docs/screenshots/$filename')
            .writeAsBytesSync(byteData!.buffer.asUint8List());
      });
    }

    // 1. Capture Home Screen
    await saveScreenshot('stage_b_home.png');

    // 2. Click a quick pick card to open Detail Screen
    await tester.tap(find.text('Daft Punk — Random Access Memories'));
    await tester.pumpAndSettle();
    await saveScreenshot('stage_b_album_detail.png');
    await saveScreenshot('hd_cover_album.png');

    // Return to Search
    await tester.tap(find.text('Search'));
    await tester.pumpAndSettle();
    await saveScreenshot('stage_b_search.png');

    // Navigate to Library Screen
    await tester.tap(find.text('Library').first);
    await tester.pumpAndSettle();
    await saveScreenshot('stage_b_library.png');

    // Navigate to Settings Screen
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    await saveScreenshot('stage_b_settings.png');

    // 3. Play a track and capture bottom bar with real controls & motion widgets
    const sampleTrack = Track(
      id: 'now_playing_shot',
      title: 'Instant Crush (feat. Julian Casablancas)',
      artistName: 'Daft Punk',
      albumName: 'Random Access Memories',
      durationMs: 337000,
      sourceProviderId: 'local',
      isLossless: true,
    );
    controller.addToQueue(sampleTrack);
    controller.playTrackItem(sampleTrack);
    await tester.pumpAndSettle();
    await saveScreenshot('stage_c_player_bar.png');

    // 4. Open Fullscreen Now Playing and capture
    await tester.tap(find.byIcon(Icons.fullscreen_rounded));
    await tester.pumpAndSettle();
    await saveScreenshot('stage_c_fullscreen_now_playing.png');
    await saveScreenshot('hd_cover_fullscreen.png');

    // 5. Open Signal Path Modal from Fullscreen Now Playing (topmost route has FullscreenNowPlaying's More button)
    final moreBtn = find.descendant(
      of: find.byType(FullscreenNowPlaying),
      matching: find.byIcon(Icons.more_horiz_rounded),
    ).first;
    await tester.ensureVisible(moreBtn);
    await tester.pumpAndSettle();
    await tester.tap(moreBtn);
    await tester.pumpAndSettle();
    final spTile = find.text('Audio Signal Path').first;
    await tester.ensureVisible(spTile);
    await tester.pumpAndSettle();
    await tester.tap(spTile);
    await tester.pumpAndSettle();
    await saveScreenshot('stage_c_signal_path.png');

    // Dismiss modal sheet & Close Fullscreen
    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.keyboard_arrow_down_rounded));
    await tester.pumpAndSettle();

    // Unmount widget cleanly before closing db
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });

  testWidgets('Generate Stage D mobile screenshots', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final db = AppDatabase(NativeDatabase.memory());
    final controller = PlayerController(startPolling: false, db: db);
    AppSettings().setReduceMotion(true);
    addTearDown(() async {
      AppSettings().setReduceMotion(false);
      controller.dispose();
      await db.close();
    });

    final boundaryKey = GlobalKey();

    const sampleTrack = Track(
      id: 'mob_shot_1',
      title: 'Get Lucky (feat. Pharrell Williams)',
      artistName: 'Daft Punk',
      albumName: 'Random Access Memories',
      durationMs: 248000,
      sourceProviderId: 'local',
      isLossless: true,
    );

    controller.addToQueue(sampleTrack);
    controller.playTrackItem(sampleTrack);

    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          brightness: Brightness.dark,
          scaffoldBackgroundColor: ArgonColors.background,
          fontFamily: ArgonTypography.fontFamily,
          colorScheme: const ColorScheme.dark(
            primary: ArgonColors.argonCyan,
            secondary: ArgonColors.argonViolet,
            surface: ArgonColors.surfaceDark,
          ),
        ),
        home: RepaintBoundary(
          key: boundaryKey,
          child: MobileShell(controller: controller),
        ),
      ),
    );
    await tester.pumpAndSettle();

    Future<void> saveScreenshot(String filename) async {
      await tester.runAsync(() async {
        final boundary = boundaryKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await boundary.toImage(pixelRatio: 1.0);
        final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
        File('D:/ArgonMusic/docs/screenshots/$filename')
            .writeAsBytesSync(byteData!.buffer.asUint8List());
      });
    }

    // 1. Capture Mobile Home with floating mini-player & glass pill nav
    await saveScreenshot('stage_d_mobile_home.png');

    // 2. Open Fullscreen Now Playing by tapping mini-player
    await tester.tap(find.text('Get Lucky (feat. Pharrell Williams)'));
    await tester.pumpAndSettle();
    expect(find.byType(FullscreenNowPlaying), findsOneWidget);

    await saveScreenshot('stage_d_mobile_fullscreen.png');

    // Clean up
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });

  testWidgets('Generate Stage M5 lyrics screenshots', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final db = AppDatabase(NativeDatabase.memory());
    final controller = PlayerController(startPolling: false, db: db);
    AppSettings().setReduceMotion(true);
    addTearDown(() async {
      AppSettings().setReduceMotion(false);
      controller.dispose();
      await db.close();
    });

    const sampleTrack = Track(
      id: 'lyr_shot_track',
      title: 'Get Lucky (feat. Pharrell Williams)',
      artistName: 'Daft Punk',
      albumName: 'Random Access Memories',
      durationMs: 248000,
      sourceProviderId: 'local',
      isLossless: true,
    );

    // Populate track and mock lyrics
    controller.addToQueue(sampleTrack);
    controller.playTrackItem(sampleTrack);

    final boundaryKey = GlobalKey();

    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          brightness: Brightness.dark,
          scaffoldBackgroundColor: ArgonColors.background,
          fontFamily: ArgonTypography.fontFamily,
          colorScheme: const ColorScheme.dark(
            primary: ArgonColors.argonCyan,
            secondary: ArgonColors.argonViolet,
            surface: ArgonColors.surfaceDark,
          ),
        ),
        builder: (context, child) => RepaintBoundary(
          key: boundaryKey,
          child: child!,
        ),
        home: DesktopShell(controller: controller),
      ),
    );
    await tester.pumpAndSettle();

    Future<void> saveScreenshot(String filename) async {
      await tester.runAsync(() async {
        final boundary = boundaryKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await boundary.toImage(pixelRatio: 1.0);
        final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
        File('D:/ArgonMusic/docs/screenshots/$filename')
            .writeAsBytesSync(byteData!.buffer.asUint8List());
      });
    }

    // 1. Toggle Lyrics in Right Panel and save compact screenshot
    await tester.tap(find.byTooltip('Show Lyrics'));
    await tester.pumpAndSettle();
    await saveScreenshot('stage_m5_compact_lyrics.png');

    // 2. Open Fullscreen Now Playing and toggle lyrics mode
    await tester.tap(find.byIcon(Icons.fullscreen_rounded));
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.lyrics_outlined));
    await tester.pumpAndSettle();
    await saveScreenshot('stage_m5_fullscreen_lyrics.png');

    // Clean up
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });

  testWidgets('Generate Stage M6 sleep mode screenshots', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 850);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final db = AppDatabase(NativeDatabase.memory());
    final controller = PlayerController(startPolling: false, db: db);
    AppSettings().setReduceMotion(true);
    addTearDown(() async {
      controller.sleepTimer.cancel();
      AppSettings().setReduceMotion(false);
      controller.dispose();
      await db.close();
    });

    const sampleTrack = Track(
      id: 'sleep_shot_track',
      title: 'Something About Us',
      artistName: 'Daft Punk',
      albumName: 'Discovery',
      durationMs: 232000,
      sourceProviderId: 'local',
      isLossless: true,
    );

    controller.addToQueue(sampleTrack);
    controller.playTrackItem(sampleTrack);

    final boundaryKey = GlobalKey();

    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          brightness: Brightness.dark,
          scaffoldBackgroundColor: ArgonColors.background,
          fontFamily: ArgonTypography.fontFamily,
          colorScheme: const ColorScheme.dark(
            primary: ArgonColors.argonCyan,
            secondary: ArgonColors.argonViolet,
            surface: ArgonColors.surfaceDark,
          ),
        ),
        builder: (context, child) => RepaintBoundary(
          key: boundaryKey,
          child: child!,
        ),
        home: DesktopShell(controller: controller),
      ),
    );
    await tester.pumpAndSettle();

    Future<void> saveScreenshot(String filename) async {
      await tester.runAsync(() async {
        final boundary = boundaryKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await boundary.toImage(pixelRatio: 1.0);
        final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
        File('D:/ArgonMusic/docs/screenshots/$filename')
            .writeAsBytesSync(byteData!.buffer.asUint8List());
      });
    }

    // 1. Open Sleep Timer Modal Sheet and capture
    await tester.tap(find.byIcon(Icons.bedtime_outlined).first);
    await tester.pumpAndSettle();
    await saveScreenshot('stage_m6_sleep_timer_sheet.png');

    // 2. Select 30 min and start timer
    await tester.tap(find.text('Start Sleep Timer'));
    await tester.pumpAndSettle();

    // 3. Open Dimmed Sleep Mode Overlay and capture
    final overlayKey = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          brightness: Brightness.dark,
          scaffoldBackgroundColor: Colors.black,
          fontFamily: ArgonTypography.fontFamily,
        ),
        home: RepaintBoundary(
          key: overlayKey,
          child: Scaffold(
            backgroundColor: Colors.black,
            body: SleepModeOverlay(
              controller: controller,
              onClose: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.runAsync(() async {
      final boundary = overlayKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 1.0);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      File('D:/ArgonMusic/docs/screenshots/stage_m6_sleep_overlay.png')
          .writeAsBytesSync(byteData!.buffer.asUint8List());
    });

    controller.sleepTimer.cancel();

    // Clean up
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });

  testWidgets('Generate Stage M7 recommendations screenshots', (WidgetTester tester) async {
    HomeScreen.devMockDataEnabled = true;
    tester.view.physicalSize = const Size(1280, 850);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final db = AppDatabase(NativeDatabase.memory());
    final controller = PlayerController(startPolling: false, db: db);
    AppSettings().setReduceMotion(true);
    addTearDown(() async {
      HomeScreen.devMockDataEnabled = false;
      controller.sleepTimer.cancel();
      AppSettings().setReduceMotion(false);
      controller.dispose();
      await db.close();
    });

    // Populate realistic signals
    await db.logListeningEvent(
      trackId: 't1',
      title: 'Get Lucky',
      artistName: 'Daft Punk',
      albumName: 'Random Access Memories',
      sourceProviderId: 'local',
      eventType: 'complete',
    );
    await db.logListeningEvent(
      trackId: 't2',
      title: 'Genesis',
      artistName: 'Justice',
      albumName: 'Cross',
      sourceProviderId: 'local',
      eventType: 'complete',
    );
    await db.addTasteSeed('genre', 'Synthwave', weight: 1.5);

    const activeTrack = Track(
      id: 'active_m7_track',
      title: 'Instant Crush (feat. Julian Casablancas)',
      artistName: 'Daft Punk',
      albumName: 'Random Access Memories',
      durationMs: 337000,
      sourceProviderId: 'local',
      isLossless: true,
    );
    controller.addToQueue(activeTrack);
    controller.playTrackItem(activeTrack);

    final boundaryKey = GlobalKey();

    await tester.pumpWidget(
      RepaintBoundary(
        key: boundaryKey,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ThemeData(
            brightness: Brightness.dark,
            scaffoldBackgroundColor: ArgonColors.background,
            fontFamily: ArgonTypography.fontFamily,
            colorScheme: const ColorScheme.dark(
              primary: ArgonColors.argonCyan,
              secondary: ArgonColors.argonViolet,
              surface: ArgonColors.surfaceDark,
            ),
          ),
          home: DesktopShell(controller: controller),
        ),
      ),
    );
    await tester.pumpAndSettle();

    Future<void> saveScreenshot(String filename) async {
      await tester.runAsync(() async {
        final boundary = boundaryKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await boundary.toImage(pixelRatio: 1.0);
        final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
        File('D:/ArgonMusic/docs/screenshots/$filename')
            .writeAsBytesSync(byteData!.buffer.asUint8List());
      });
    }

    // 1. Capture Home Screen with PromptMixBar and Recommendations
    await saveScreenshot('stage_m7_home_recommendations.png');

    // 2. Open Why This Song Dialog via card context menu
    await tester.tap(find.byIcon(Icons.more_vert_rounded).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text("Why this song was recommended?"));
    await tester.pumpAndSettle();
    await saveScreenshot('stage_m7_why_this_song.png');

    // Close dialog
    await tester.tap(find.byIcon(Icons.close_rounded).last);
    await tester.pumpAndSettle();

    // 3. Open Taste Profile Modal Sheet via top bar
    await tester.tap(find.byTooltip("Your Taste Profile"));
    await tester.pumpAndSettle();
    await saveScreenshot('stage_m7_taste_profile.png');

    // Clean up
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });

  testWidgets('Generate Stage 3 signal path screenshots (Bit-perfect and Processed modes)', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final boundaryKey = GlobalKey();

    Future<void> saveScreenshot(String filename) async {
      await tester.runAsync(() async {
        final boundary = boundaryKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await boundary.toImage(pixelRatio: 1.0);
        final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
        File('D:/ArgonMusic/docs/screenshots/$filename')
            .writeAsBytesSync(byteData!.buffer.asUint8List());
      });
    }

    const bitPerfectInfo = SignalPathInfo(
      sourceTitle: "Giorgio by Moroder - Daft Punk",
      sourceFormat: "FLAC",
      sourceCodec: "FLAC",
      sourceContainer: "FLAC",
      sourceSampleRate: 96000,
      sourceBitDepth: 24,
      sourceChannels: 2,
      sourceBitrateKbps: 2842,
      isLossless: true,
      decoderName: "Symphonia v0.5 (FLAC decoder)",
      processingStages: [
        "Bit-perfect direct stream (all DSP bypassed)",
      ],
      outputDevice: "Topping E30 II DAC (WASAPI Exclusive)",
      outputSampleRate: 96000,
      outputBitDepth: 24,
      isBitPerfect: true,
      isExclusiveMode: true,
      statusNote: "Bit-perfect: direct hardware stream matching track format (96 kHz / 24-bit)",
    );

    const processedInfo = SignalPathInfo(
      sourceTitle: "Starboy (Official Audio) - The Weeknd",
      sourceFormat: "Opus",
      sourceCodec: "Opus",
      sourceContainer: "WebM",
      sourceSampleRate: 48000,
      sourceBitDepth: 16,
      sourceChannels: 2,
      sourceBitrateKbps: 154,
      isLossless: false,
      decoderName: "Symphonia v0.5 (Opus decoder, pre-skip 312 frames trimmed)",
      processingStages: [
        "Volume Attenuation (-3.2 dB)",
        "7-Band Parametric EQ (Bass Boost +2.5 dB, Air +1.0 dB)",
        "Rubato Sinc Resampler (48000 Hz → 44100 Hz)",
        "TPDF Dither (Quantized to 16-bit)",
        "True-Peak Limiter (-0.1 dBFS ceiling, 0.0 dB reduction)",
      ],
      outputDevice: "Realtek High Definition Audio (WASAPI Shared)",
      outputSampleRate: 44100,
      outputBitDepth: 16,
      isBitPerfect: false,
      isExclusiveMode: false,
      statusNote: "Processed: Volume attenuated, 7-band EQ active, resampled to 44.1 kHz, TPDF dither active",
    );

    // 1. Bit-perfect Modal
    await tester.pumpWidget(
      RepaintBoundary(
        key: boundaryKey,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ThemeData(
            brightness: Brightness.dark,
            scaffoldBackgroundColor: ArgonColors.background,
            fontFamily: ArgonTypography.fontFamily,
          ),
          home: Builder(
            builder: (context) => Scaffold(
              backgroundColor: ArgonColors.background,
              body: Center(
                child: ElevatedButton(
                  onPressed: () => showSignalPathModal(context, bitPerfectInfo),
                  child: const Text("Open Bit-perfect Modal"),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text("Open Bit-perfect Modal"));
    await tester.pumpAndSettle();
    await saveScreenshot('stage_3_signal_path_bitperfect.png');

    // Dismiss
    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();

    // 2. Processed Modal
    await tester.pumpWidget(
      RepaintBoundary(
        key: boundaryKey,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ThemeData(
            brightness: Brightness.dark,
            scaffoldBackgroundColor: ArgonColors.background,
            fontFamily: ArgonTypography.fontFamily,
          ),
          home: Builder(
            builder: (context) => Scaffold(
              backgroundColor: ArgonColors.background,
              body: Center(
                child: ElevatedButton(
                  onPressed: () => showSignalPathModal(context, processedInfo),
                  child: const Text("Open Processed Modal"),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text("Open Processed Modal"));
    await tester.pumpAndSettle();
    await saveScreenshot('stage_3_signal_path_processed.png');
    await saveScreenshot('stage_5_5_signal_path_youtube_lossy.png');

    // Dismiss
    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();

    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });

  testWidgets('Generate Stage 4 redesigned screens screenshots', (WidgetTester tester) async {
    HomeScreen.devMockDataEnabled = true;
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final db = AppDatabase(NativeDatabase.memory());
    final controller = PlayerController(startPolling: false, db: db);
    AppSettings().setReduceMotion(true);
    addTearDown(() async {
      HomeScreen.devMockDataEnabled = false;
      AppSettings().setReduceMotion(false);
      controller.dispose();
      await db.close();
    });

    final boundaryKey = GlobalKey();

    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          brightness: Brightness.dark,
          scaffoldBackgroundColor: ArgonColors.background,
          fontFamily: ArgonTypography.fontFamily,
          colorScheme: const ColorScheme.dark(
            primary: ArgonColors.accentIce,
            secondary: ArgonColors.accentSilver,
            surface: ArgonColors.surfaceDark,
          ),
        ),
        builder: (context, child) => RepaintBoundary(
          key: boundaryKey,
          child: child!,
        ),
        home: DesktopShell(controller: controller),
      ),
    );
    await tester.pumpAndSettle();

    final dir = Directory('D:/ArgonMusic/docs/screenshots');
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }

    Future<void> saveScreenshot(String filename) async {
      await tester.runAsync(() async {
        final boundary = boundaryKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await boundary.toImage(pixelRatio: 1.0);
        final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
        File('D:/ArgonMusic/docs/screenshots/$filename')
            .writeAsBytesSync(byteData!.buffer.asUint8List());
      });
    }

    // 1. Stage 4 Home (Calm charcoal gradient, minimal aesthetic)
    await saveScreenshot('stage_4_home.png');

    // 2. Stage 4 Explore
    await tester.tap(find.text('Explore'));
    await tester.pumpAndSettle();
    await saveScreenshot('stage_4_explore.png');

    // 3. Stage 4 Search
    await tester.tap(find.text('Search'));
    await tester.pumpAndSettle();
    await saveScreenshot('stage_4_search.png');

    // 4. Stage 4 Library
    await tester.tap(find.text('Library').first);
    await tester.pumpAndSettle();
    await saveScreenshot('stage_4_library.png');

    // 5. Stage 4 Settings (Liquid glass, high performance toggles)
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    await saveScreenshot('stage_4_settings.png');

    // 6. Play Track and Open Fullscreen Now Playing
    const sampleTrack = Track(
      id: 'stage4_hero_track',
      title: 'Solaris Drift (Bit-Perfect WASAPI)',
      artistName: 'Argon Studio Orchestra',
      albumName: 'Architectures of Silence',
      durationMs: 312000,
      sourceProviderId: 'local',
      isLossless: true,
      codec: 'flac',
      sampleRate: 96000,
      bitDepth: 24,
    );
    controller.addToQueue(sampleTrack);
    controller.playTrackItem(sampleTrack);
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.fullscreen_rounded));
    await tester.pumpAndSettle();
    await saveScreenshot('stage_4_fullscreen_now_playing.png');

    // Close Fullscreen
    await tester.tap(find.byIcon(Icons.keyboard_arrow_down_rounded));
    await tester.pumpAndSettle();

    // 7. Stage 4 Mobile Shell
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;

    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          brightness: Brightness.dark,
          scaffoldBackgroundColor: ArgonColors.background,
          fontFamily: ArgonTypography.fontFamily,
        ),
        builder: (context, child) => RepaintBoundary(
          key: boundaryKey,
          child: child!,
        ),
        home: MobileShell(controller: controller),
      ),
    );
    await tester.pumpAndSettle();

    // Tap Explore tab in mobile bottom nav
    await tester.tap(find.byIcon(Icons.explore_rounded));
    await tester.pumpAndSettle();
    await saveScreenshot('stage_4_mobile_explore.png');

    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });

  testWidgets('Generate Stage 6 settings screenshots', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final db = AppDatabase(NativeDatabase.memory());
    final controller = PlayerController(startPolling: false, db: db);
    AppSettings().setReduceMotion(true);
    addTearDown(() async {
      AppSettings().setReduceMotion(false);
      controller.dispose();
      await db.close();
    });

    // Populate dummy replay stats
    await db.logListeningEvent(
      trackId: 'song_1',
      title: 'Instant Crush',
      artistName: 'Daft Punk',
      albumName: 'Random Access Memories',
      sourceProviderId: 'local',
      eventType: 'complete',
      playbackFraction: 1.0,
      dwellSeconds: 320,
    );
    await db.logListeningEvent(
      trackId: 'song_2',
      title: 'Get Lucky',
      artistName: 'Daft Punk',
      albumName: 'Random Access Memories',
      sourceProviderId: 'local',
      eventType: 'complete',
      playbackFraction: 1.0,
      dwellSeconds: 245,
    );
    await db.logListeningEvent(
      trackId: 'song_3',
      title: 'Time',
      artistName: 'Hans Zimmer',
      albumName: 'Inception (OST)',
      sourceProviderId: 'ytm',
      eventType: 'complete',
      playbackFraction: 1.0,
      dwellSeconds: 275,
    );

    final boundaryKey = GlobalKey();

    Future<void> saveScreenshot(String filename) async {
      await tester.runAsync(() async {
        final boundary = boundaryKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await boundary.toImage(pixelRatio: 1.0);
        final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
        File('D:/ArgonMusic/docs/screenshots/$filename')
            .writeAsBytesSync(byteData!.buffer.asUint8List());
      });
    }

    // 1. Settings Main Screen
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          brightness: Brightness.dark,
          scaffoldBackgroundColor: ArgonColors.background,
          fontFamily: ArgonTypography.fontFamily,
          colorScheme: const ColorScheme.dark(
            primary: ArgonColors.accentIce,
            secondary: ArgonColors.accentSilver,
            surface: ArgonColors.surfaceDark,
          ),
        ),
        builder: (context, child) => RepaintBoundary(
          key: boundaryKey,
          child: child!,
        ),
        home: Scaffold(
          body: SettingsScreen(controller: controller),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await saveScreenshot('stage_6_settings_main.png');

    // 2. Open Equalizer Sheet
    showEqualizerSheet(tester.element(find.byType(SettingsScreen)), controller);
    await tester.pumpAndSettle();
    await saveScreenshot('stage_6_equalizer_sheet.png');

    // Dismiss Equalizer Sheet
    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();

    // 3. Open Replay Stats Modal
    showReplayStatsModal(tester.element(find.byType(SettingsScreen)), controller);
    await tester.pumpAndSettle();
    await saveScreenshot('stage_6_replay_stats.png');

    // Dismiss Replay Modal
    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();

    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });

  testWidgets('Generate Stage 7 player, lyrics, sleep and platform screenshots', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final db = AppDatabase(NativeDatabase.memory());
    final controller = PlayerController(startPolling: false, db: db);
    AppSettings().setReduceMotion(true);
    addTearDown(() async {
      AppSettings().setReduceMotion(false);
      controller.dispose();
      await db.close();
    });

    const sampleTrack = Track(
      id: 'stage7_track',
      title: 'Fragments of Time (feat. Todd Edwards)',
      artistName: 'Daft Punk',
      albumName: 'Random Access Memories',
      durationMs: 279000,
      sourceProviderId: 'local',
      isLossless: true,
      codec: 'flac',
      sampleRate: 96000,
      bitDepth: 24,
    );

    const sampleLyrics = LyricsData(
      trackId: 'stage7_track',
      source: 'LRCLIB Verified',
      isSynced: true,
      isWordSynced: true,
      lines: [
        LyricLine(
          startMs: 0,
          text: 'Driving down the road',
          durationMs: 3200,
          translation: 'Rouler sur la route',
        ),
        LyricLine(
          startMs: 3500,
          text: 'I was thinking of making a song',
          durationMs: 3800,
          translation: 'Je pensais à créer une chanson',
        ),
        LyricLine(
          startMs: 7500,
          text: 'And when you hear this sound',
          durationMs: 3500,
          translation: 'Et quand tu entends ce son',
        ),
        LyricLine(
          startMs: 11200,
          text: 'You will remember where you belong',
          durationMs: 4000,
          translation: 'Tu te souviendras de ta place',
        ),
      ],
    );

    controller.addToQueue(sampleTrack);
    controller.playTrackItem(sampleTrack);
    controller.setLyricsDataForTesting(sampleLyrics);

    final boundaryKey = GlobalKey();

    Future<void> saveScreenshot(String filename) async {
      await tester.runAsync(() async {
        final boundary = boundaryKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await boundary.toImage(pixelRatio: 1.0);
        final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
        File('D:/ArgonMusic/docs/screenshots/$filename')
            .writeAsBytesSync(byteData!.buffer.asUint8List());
      });
    }

    // 1. Fullscreen Now Playing with Lyrics and Distance Blur
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData.dark(),
        builder: (context, child) => RepaintBoundary(
          key: boundaryKey,
          child: child!,
        ),
        home: FullscreenNowPlaying(
          controller: controller,
          onClose: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Toggle to lyrics view
    await tester.tap(find.byIcon(Icons.lyrics_outlined));
    await tester.pumpAndSettle();
    await saveScreenshot('stage_7_lyrics_fullscreen.png');

    // 2. Open Lyric Share Dialog
    showLyricShareDialog(
      context: tester.element(find.byType(FullscreenNowPlaying)),
      track: sampleTrack,
      lines: sampleLyrics.lines,
      initialSelectedIndex: 0,
    );
    await tester.pumpAndSettle();
    await saveScreenshot('stage_7_lyric_share_card.png');

    // Dismiss share dialog
    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();

    // 3. Open Sleep Timer Modal Sheet
    showSleepTimerModal(
      tester.element(find.byType(FullscreenNowPlaying)),
      controller,
    );
    await tester.pumpAndSettle();
    await saveScreenshot('stage_7_sleep_timer_sheet.png');

    // Dismiss sleep modal
    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();

    // 4. Open Mini Player Window
    showMiniPlayerDialog(
      tester.element(find.byType(FullscreenNowPlaying)),
      controller,
    );
    await tester.pumpAndSettle();
    await saveScreenshot('stage_7_mini_player.png');

    // Dismiss mini player
    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();

    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });

  testWidgets('Generate Stage 8 essential extras screenshots', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final db = AppDatabase(NativeDatabase.memory());
    final controller = PlayerController(startPolling: false, db: db);
    AppSettings().setReduceMotion(true);
    addTearDown(() async {
      AppSettings().setReduceMotion(false);
      controller.dispose();
      await db.close();
    });

    final boundaryKey = GlobalKey();

    const sampleTrack = Track(
      id: 'dQw4w9WgXcQ',
      title: 'Never Gonna Give You Up',
      artistName: 'Rick Astley',
      albumName: 'Whenever You Need Somebody',
      durationMs: 213000,
      sourceProviderId: 'youtube',
      isLossless: false,
      codec: 'OPUS',
      bitrateKbps: 160,
    );

    Future<void> saveScreenshot(String filename) async {
      await tester.runAsync(() async {
        final boundary = boundaryKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await boundary.toImage(pixelRatio: 1.0);
        final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
        File('D:/ArgonMusic/docs/screenshots/$filename')
            .writeAsBytesSync(byteData!.buffer.asUint8List());
      });
    }

    // 1. Onboarding Modal Screenshot
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData.dark(),
        builder: (context, child) => RepaintBoundary(key: boundaryKey, child: child!),
        home: Scaffold(
          backgroundColor: ArgonColors.background,
          body: Center(
            child: OnboardingModal(
              controller: controller,
              onComplete: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await saveScreenshot('stage_8_onboarding.png');

    // 2. Song Info Dialog Screenshot
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData.dark(),
        builder: (context, child) => RepaintBoundary(key: boundaryKey, child: child!),
        home: Scaffold(
          backgroundColor: ArgonColors.background,
          body: Center(
            child: SongInfoDialog(track: sampleTrack, controller: controller),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await saveScreenshot('stage_8_song_info.png');

    // 3. Track Share Dialog Screenshot
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData.dark(),
        builder: (context, child) => RepaintBoundary(key: boundaryKey, child: child!),
        home: Scaffold(
          backgroundColor: ArgonColors.background,
          body: const Center(
            child: TrackShareDialog(track: sampleTrack),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await saveScreenshot('stage_8_track_share.png');

    // 4. Legal Screen Screenshot
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData.dark(),
        builder: (context, child) => RepaintBoundary(key: boundaryKey, child: child!),
        home: const LegalScreen(),
      ),
    );
    await tester.pumpAndSettle();
    await saveScreenshot('stage_8_legal_screen.png');

    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });

  testWidgets('Generate Stage 7 AI Mixes screenshots (desktop + mobile)', (WidgetTester tester) async {
    AppSettings().setReduceMotion(true);
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final db = AppDatabase(NativeDatabase.memory());
    final controller = PlayerController(startPolling: false, db: db);
    addTearDown(() async {
      AppSettings().setReduceMotion(false);
      controller.dispose();
      await db.close();
    });

    final boundaryKey = GlobalKey();

    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          brightness: Brightness.dark,
          scaffoldBackgroundColor: ArgonColors.background,
          fontFamily: ArgonTypography.fontFamily,
          colorScheme: const ColorScheme.dark(
            primary: ArgonColors.accentIce,
            secondary: ArgonColors.accentSilver,
            surface: ArgonColors.surfaceDark,
          ),
        ),
        builder: (context, child) => RepaintBoundary(
          key: boundaryKey,
          child: child!,
        ),
        home: DesktopShell(controller: controller),
      ),
    );
    await tester.pumpAndSettle();

    final dir = Directory('D:/ArgonMusic/docs/screenshots');
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }

    Future<void> saveScreenshot(String filename) async {
      await tester.runAsync(() async {
        final boundary = boundaryKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await boundary.toImage(pixelRatio: 1.0);
        final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
        File('D:/ArgonMusic/docs/screenshots/$filename')
            .writeAsBytesSync(byteData!.buffer.asUint8List());
      });
    }

    // 1. AI Mixes desktop: prompt bar, suggestion chips, controls, contextual mix shelves
    await tester.tap(find.text('Mixes').first);
    await tester.pumpAndSettle();
    await saveScreenshot('stage_7_ai_mixes_desktop.png');

    // 2. AI Mixes mobile layout (floating glass nav, no overflow)
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;

    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          brightness: Brightness.dark,
          scaffoldBackgroundColor: ArgonColors.background,
          fontFamily: ArgonTypography.fontFamily,
        ),
        builder: (context, child) => RepaintBoundary(
          key: boundaryKey,
          child: child!,
        ),
        home: MobileShell(controller: controller),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Mixes').first);
    await tester.pumpAndSettle();
    await saveScreenshot('stage_7_ai_mixes_mobile.png');

    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });
}
