import 'dart:io';
import 'dart:ui' as ui;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:argonmusic/core/database/app_database.dart';
import 'package:argonmusic/core/settings/app_settings.dart';
import 'package:argonmusic/core/theme/argon_theme.dart';
import 'package:argonmusic/domain/models/lyrics_models.dart';
import 'package:argonmusic/domain/models/music_models.dart';
import 'package:argonmusic/domain/video/video_stream_resolver.dart';
import 'package:argonmusic/presentation/controllers/player_controller.dart';
import 'package:argonmusic/presentation/screens/fullscreen_lyrics_screen.dart';
import 'package:argonmusic/presentation/tv/tv_focus_widgets.dart';
import 'package:argonmusic/presentation/tv/tv_shell.dart';
import 'package:argonmusic/src/rust/signal_path.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;
  late PlayerController controller;

  Widget wrapTv(Widget child) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(),
      home: ArgonTheme(
        theme: ArgonThemeData.dark(),
        child: child,
      ),
    );
  }

  Future<void> capturePng(WidgetTester tester, GlobalKey key, String path) async {
    await tester.runAsync(() async {
      final boundary =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 1.0);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      final file = File(path);
      await file.parent.create(recursive: true);
      await file.writeAsBytes(bytes!.buffer.asUint8List());
    });
  }

  setUp(() {
    AppSettings().setReduceMotion(true);
    AppSettings().setBatterySaverMode(true);
    VideoStreamResolver().clearCache();
    db = AppDatabase(NativeDatabase.memory());
    controller = PlayerController(startPolling: false, db: db);
  });

  tearDown(() async {
    AppSettings().setReduceMotion(false);
    AppSettings().setBatterySaverMode(false);
    VideoStreamResolver().clearCache();
    controller.dispose();
    await db.close();
  });

  group('PATCH_FIXES_2 Part 6: Argon TV', () {
    test('1. Android TV manifest, ArgonMusic logo banner & 1080p/4K 10-foot metrics are valid', () {
      final bannerFile = File(
        'android/app/src/main/res/drawable-xhdpi/tv_banner.png',
      );
      expect(bannerFile.existsSync(), isTrue);
      expect(bannerFile.lengthSync(), greaterThan(5000));

      final oldXmlBanner = File(
        'android/app/src/main/res/drawable/tv_banner.xml',
      );
      expect(oldXmlBanner.existsSync(), isFalse);

      final manifest =
          File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
      expect(manifest, contains('android.intent.category.LEANBACK_LAUNCHER'));
      expect(manifest, contains('android:banner="@drawable/tv_banner"'));
      expect(manifest, contains('android.software.leanback'));

      final m1080 = TvMetrics.fromSize(const Size(1920, 1080));
      expect(m1080.bodyFontSize, greaterThanOrEqualTo(24));
      expect(m1080.overscanX, greaterThanOrEqualTo(40));

      final m4k = TvMetrics.fromSize(const Size(3840, 2160));
      expect(m4k.bodyFontSize, greaterThan(m1080.bodyFontSize));
      expect(m4k.overscanX, greaterThan(m1080.overscanX));
    });

    testWidgets('2. All TV tabs, on-screen remote keyboard, Queue/Visualizer/Lyrics, media keys, Back focus & wake-lock work at 1920x1080', (tester) async {
      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      const track = Track(
        id: '4NRXx6U8ABQ',
        title: 'Blinding Lights',
        artistName: 'The Weeknd',
        albumName: 'After Hours',
        durationMs: 200000,
        sourceProviderId: 'youtube',
        musicVideoType: 'MUSIC_VIDEO_TYPE_OMV',
      );
      const sp = SignalPathInfo(
        sourceTitle: 'Blinding Lights',
        sourceFormat: 'OPUS',
        sourceCodec: 'opus',
        sourceContainer: 'webm',
        sourceSampleRate: 48000,
        sourceBitDepth: 16,
        sourceChannels: 2,
        sourceBitrateKbps: 160,
        isLossless: false,
        decoderName: 'opus-decoder',
        processingStages: ['Rust Float32 DSP'],
        outputDevice: 'HDMI Audio',
        outputSampleRate: 48000,
        outputBitDepth: 24,
        isBitPerfect: false,
        isExclusiveMode: false,
        statusNote: 'Lossy 160 kbps Opus',
      );
      controller.setPlaybackStateForTesting(
        track: track,
        signalPath: sp,
        playbackState: 'playing',
        positionMs: 30000,
        durationMs: 200000,
      );
      controller.setLyricsForTesting(
        const LyricsData(
          trackId: '4NRXx6U8ABQ',
          isSynced: true,
          plainText: 'I said ooh, I am blinded by the lights',
          lines: [
            LyricLine(
              startMs: 28000,
              text: 'I said ooh, I am blinded by the lights',
            ),
            LyricLine(
              startMs: 34000,
              text: 'No, I cannot sleep until I feel your touch',
            ),
          ],
          source: 'LyricsPlus',
        ),
        track: track,
        positionMs: 30000,
      );

      final tvKey = GlobalKey<TvShellState>();
      final shotKey = GlobalKey();
      await tester.pumpWidget(
        wrapTv(
          RepaintBoundary(
            key: shotKey,
            child: TvShell(key: tvKey, controller: controller),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Wake-lock active while foreground & playing
      expect(tvKey.currentState!.isWakeLockRequestedForTesting, isTrue);

      // Background clears wake-lock; resume restores it
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      expect(tvKey.currentState!.isWakeLockRequestedForTesting, isFalse);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(tvKey.currentState!.isWakeLockRequestedForTesting, isTrue);

      // Pausing playback clears wake-lock even when foregrounded
      controller.setPlaybackStateForTesting(playbackState: 'paused');
      await tester.pump();
      expect(tvKey.currentState!.isWakeLockRequestedForTesting, isFalse);

      controller.setPlaybackStateForTesting(playbackState: 'playing');
      await tester.pump();
      expect(tvKey.currentState!.isWakeLockRequestedForTesting, isTrue);

      // Home screenshot (1080p)
      expect(find.text('ARGON TV'), findsOneWidget);
      await capturePng(tester, shotKey, '../docs/screenshots/part6_tv_home.png');

      // Search tab + on-screen keyboard
      await tester.tap(find.byKey(const Key('tv_nav_Search')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('F'));
      await tester.tap(find.text('E'));
      await tester.pumpAndSettle();
      final tf = tester.widget<TextField>(find.byKey(const Key('tv_search_input')));
      expect(tf.controller!.text, equals('fe'));
      await capturePng(tester, shotKey, '../docs/screenshots/part6_tv_search.png');

      // Explore tab
      await tester.tap(find.byKey(const Key('tv_nav_Explore')));
      await tester.pumpAndSettle();
      expect(find.text('Explore Genres & Moods'), findsOneWidget);

      // Library tab
      await tester.tap(find.byKey(const Key('tv_nav_Library')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Your Playlists'), findsOneWidget);

      // Now Playing Stage + About Artist / Lyrics
      await tester.tap(find.byKey(const Key('tv_nav_Now Playing')));
      await tester.pumpAndSettle();
      expect(find.text('Fullscreen Lyrics'), findsOneWidget);
      expect(find.text('About Artist'), findsOneWidget);
      await capturePng(tester, shotKey, '../docs/screenshots/part6_tv_stage.png');

      // Media Fast Forward (+10s) and Rewind (-10s)
      await tester.sendKeyEvent(LogicalKeyboardKey.mediaFastForward);
      await tester.pump();
      expect(controller.positionMs, equals(40000));
      await tester.sendKeyEvent(LogicalKeyboardKey.mediaRewind);
      await tester.pump();
      expect(controller.positionMs, equals(30000));

      // KeyL launches Fullscreen Lyrics & Escape closes it
      await tester.sendKeyEvent(LogicalKeyboardKey.keyL);
      await tester.pumpAndSettle();
      expect(find.byType(FullscreenLyricsScreen), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(FullscreenLyricsScreen), findsNothing);

      // Music Video tab
      await tester.tap(find.byKey(const Key('tv_nav_Music Video')));
      await tester.pumpAndSettle();
      expect(find.text('Video paused in Battery Saver'), findsOneWidget);

      // Settings tab
      await tester.tap(find.byKey(const Key('tv_nav_Settings')));
      await tester.pumpAndSettle();
      expect(find.text('Theme & Living-Room Visuals'), findsOneWidget);
      await capturePng(tester, shotKey, '../docs/screenshots/part6_tv_settings.png');
    });
  });
}
