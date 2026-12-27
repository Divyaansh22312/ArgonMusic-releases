import 'dart:io';

import 'package:argonmusic/core/services/update_service.dart';
import 'package:argonmusic/core/settings/app_settings.dart';
import 'package:argonmusic/core/theme/argon_theme.dart';
import 'package:argonmusic/core/theme/theme_effects_layer.dart';
import 'package:argonmusic/domain/models/lyrics_models.dart';
import 'package:argonmusic/domain/models/music_models.dart';
import 'package:argonmusic/domain/services/android_media_session_service.dart';
import 'package:argonmusic/domain/video/video_stream_resolver.dart';
import 'package:argonmusic/presentation/controllers/player_controller.dart';
import 'package:argonmusic/presentation/screens/constellation_ambient_screen.dart';
import 'package:argonmusic/presentation/shell/bottom_player_bar.dart';
import 'package:argonmusic/presentation/shell/mobile_mini_player.dart';
import 'package:argonmusic/presentation/widgets/player/editorial_studio_player.dart';
import 'package:argonmusic/presentation/widgets/player/music_video_player_widget.dart';
import 'package:argonmusic/presentation/widgets/visualizer/constellation_lyrics_engine.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('v3.7.1 Features & Bug Fixes', () {
    setUp(() {
      AppSettings().resetToDefaults();
    });

    test('1. MusicVideoPlayerWidget smooth drift thresholds avoid 5fps seek storms', () {
      // With live smooth thresholds (seekThresholdMs=1100, speedThresholdMs=240, lockedThresholdMs=90):
      // 180ms jitter should NOT trigger a seek or speed change (deadzone).
      final jitter = MusicVideoPlayerWidgetState.computeSyncAction(
        audioPosMs: 12000,
        videoPosMs: 12180,
        avSyncOffsetMs: 0,
        videoDurationMs: 200000,
        seekThresholdMs: 1100,
        speedThresholdMs: 240,
        lockedThresholdMs: 90,
      );
      expect(jitter.seekToMs, isNull);
      expect(jitter.playbackSpeed, isNull);

      // 420ms drift should gently nudge speed without flushing decoder with a seek.
      final gentle = MusicVideoPlayerWidgetState.computeSyncAction(
        audioPosMs: 12000,
        videoPosMs: 12420,
        avSyncOffsetMs: 0,
        videoDurationMs: 200000,
        seekThresholdMs: 1100,
        speedThresholdMs: 240,
        lockedThresholdMs: 90,
      );
      expect(gentle.seekToMs, isNull);
      expect(gentle.playbackSpeed, equals(0.96));

      // 1400ms genuine drift triggers a single clean seek.
      final bigDrift = MusicVideoPlayerWidgetState.computeSyncAction(
        audioPosMs: 12000,
        videoPosMs: 13400,
        avSyncOffsetMs: 0,
        videoDurationMs: 200000,
        seekThresholdMs: 1100,
        speedThresholdMs: 240,
        lockedThresholdMs: 90,
      );
      expect(bigDrift.seekToMs, equals(12000));
      expect(bigDrift.playbackSpeed, equals(1.0));
    });

    test('2. VideoStreamResolver.closeServer cleans up loopback HLS server safely', () async {
      await VideoStreamResolver().closeServer();
      // Calling repeatedly is idempotent and throws nothing.
      await VideoStreamResolver().closeServer();
    });

    test('3. ConstellationLyricsEngine builds deterministic geometric webs for line & word synced lyrics', () {
      const lyrics = LyricsData(
        trackId: 'cw_01',
        source: 'Test',
        isSynced: true,
        isWordSynced: false,
        lines: [
          LyricLine(startMs: 1000, text: 'We could have been so good together'),
          LyricLine(startMs: 5000, text: 'We could have lived this dance forever'),
          LyricLine(startMs: 13000, text: 'But now who is gonna dance with me?'),
        ],
      );

      final phrases = ConstellationLyricsEngine.buildPhrases(
        lyrics,
        trackDurationMs: 240000,
      );
      expect(phrases.length, equals(2)); // First two lines grouped, 3rd split by stanza gap
      expect(phrases.first.nodes.length, equals(14));
      expect(phrases.first.edges, isNotEmpty);

      // Every node stays within safe visual bounds
      for (final p in phrases) {
        for (final node in p.nodes) {
          expect(node.xNorm, inInclusiveRange(0.12, 0.88));
          expect(node.yNorm, inInclusiveRange(0.34, 0.78));
          expect(node.endMs, greaterThanOrEqualTo(node.startMs));
        }
        expect(p.nodes.any((n) => n.isEmphasized), isTrue);
      }

      // Evaluating at 1100ms lands on first word "We"
      final frameStart = ConstellationLyricsEngine.evaluateAt(phrases, 1100);
      expect(frameStart.phrase, isNotNull);
      expect(frameStart.activeNodeIndex, equals(0));
      expect(frameStart.phrase!.nodes[0].text, equals('We'));

      // Evaluating at 13500ms moves cleanly to the second constellation phrase
      final frameSecond = ConstellationLyricsEngine.evaluateAt(phrases, 13500);
      expect(frameSecond.phrase?.phraseIndex, equals(1));
      expect(frameSecond.activeNodeIndex, greaterThanOrEqualTo(0));
    });

    testWidgets('4. ConstellationAmbientScreen renders clock, lock card & constellation lyrics', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final controller = PlayerController();
      addTearDown(controller.dispose);
      AppSettings().setReduceMotion(true);

      const track = Track(
        id: 'cw_track',
        title: 'Careless Whisper',
        artistName: 'George Michael',
        albumName: 'Make It Big',
        durationMs: 300000,
        sourceProviderId: 'ytm',
      );
      const lyrics = LyricsData(
        trackId: 'cw_track',
        source: 'Test',
        isSynced: true,
        lines: [
          LyricLine(startMs: 1000, text: 'We could have been so good together'),
          LyricLine(startMs: 4500, text: 'Please stay'),
        ],
      );
      controller.setLyricsForTesting(lyrics, track: track, positionMs: 2500);
      controller.positionNotifier.value = 2500;

      await tester.pumpWidget(
        ArgonTheme(
          theme: ArgonTheme.resolveTheme(settings: AppSettings()),
          child: MaterialApp(
            home: ConstellationAmbientScreen(controller: controller),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('GEORGE MICHAEL'), findsOneWidget);
      expect(find.text('CARELESS WHISPER'), findsOneWidget);
    });

    test('5. Android Live Lyrics Widget delta-deduplicates MethodChannel updates & manifests exist', () async {
      final calls = <MethodCall>[];
      const channel = MethodChannel('com.argonmusic.player/media_session');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return true;
      });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
        AndroidMediaSessionService.isTestMode = false;
      });

      AndroidMediaSessionService.isTestMode = true;
      final svc = AndroidMediaSessionService();
      svc.resetThrottlingForTesting();

      await svc.updateLiveLyrics(
        prevLine: 'Line 1',
        currentLine: 'Line 2',
        nextLine: 'Line 3',
        isSynced: true,
        isPlaying: true,
        title: 'Careless Whisper',
        artist: 'George Michael',
      );
      // Identical payload must be deduplicated (no duplicate IPC call)
      await svc.updateLiveLyrics(
        prevLine: 'Line 1',
        currentLine: 'Line 2',
        nextLine: 'Line 3',
        isSynced: true,
        isPlaying: true,
        title: 'Careless Whisper',
        artist: 'George Michael',
      );
      // Next lyric line fires immediately
      await svc.updateLiveLyrics(
        prevLine: 'Line 2',
        currentLine: 'Line 3',
        nextLine: 'Line 4',
        isSynced: true,
        isPlaying: true,
        title: 'Careless Whisper',
        artist: 'George Michael',
      );

      final lyricCalls = calls.where((c) => c.method == 'updateLiveLyrics').toList();
      expect(lyricCalls.length, equals(2));
      expect((lyricCalls.first.arguments as Map)['currentLine'], equals('Line 2'));
      expect((lyricCalls.last.arguments as Map)['currentLine'], equals('Line 3'));

      // Verify Android widget XML & manifest registration exist
      expect(
        File('android/app/src/main/res/layout/argon_widget_lyrics.xml').existsSync(),
        isTrue,
      );
      expect(
        File('android/app/src/main/res/xml/argon_widget_lyrics_info.xml').existsSync(),
        isTrue,
      );
      final manifest = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
      expect(manifest.contains('ArgonLyricsWidgetProvider'), isTrue);
    });

    testWidgets('6. Editorial Studio UI style persists and renders across player surfaces', (tester) async {
      tester.view.physicalSize = const Size(1280, 820);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final settings = AppSettings();
      settings.setReduceMotion(true);
      settings.setEditorialStudioMode(true);
      expect(settings.editorialStudioMode, isTrue);
      expect(settings.minimalistMode, isFalse);
      expect(settings.cinematicFocusMode, isFalse);

      final exported = settings.toJson();
      expect(exported['editorialStudioMode'], isTrue);
      expect(exported['constellationPalette'], equals('crimson'));

      final controller = PlayerController();
      addTearDown(controller.dispose);
      const track = Track(
        id: 'ed_01',
        title: 'Midnight Vinyl',
        artistName: 'Studio Collective',
        albumName: 'Analog Sessions',
        durationMs: 210000,
        sourceProviderId: 'ytm',
      );
      controller.setLyricsForTesting(LyricsData.empty, track: track, positionMs: 30000);

      final theme = ArgonTheme.resolveTheme(settings: settings);
      await tester.pumpWidget(
        ArgonTheme(
          theme: theme,
          child: MaterialApp(
            home: Scaffold(
              body: Column(
                children: [
                  Expanded(
                    child: EditorialStudioNowPlaying(
                      controller: controller,
                      track: track,
                      isLive: false,
                      showMusicVideo: false,
                      showLyrics: false,
                      hasMusicVideo: false,
                      onClose: () {},
                      onToggleLyrics: () {},
                      onToggleVideo: () {},
                      onOpenMoreActions: () {},
                      onOpenSignalPath: () {},
                    ),
                  ),
                  SizedBox(
                    height: 86,
                    child: ArgonBottomPlayerBar(
                      controller: controller,
                      onOpenSignalPath: () {},
                    ),
                  ),
                  MobileMiniPlayer(controller: controller),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.byKey(const Key('editorial_studio_now_playing')), findsOneWidget);
      expect(find.byKey(const Key('editorial_studio_bottom_bar')), findsOneWidget);
      expect(find.byKey(const Key('editorial_studio_mobile_mini')), findsOneWidget);
      expect(find.text('ARGON STUDIO'), findsOneWidget);
      expect(find.text('Midnight Vinyl'), findsWidgets);
    });

    testWidgets('7. PC Snowfall stays active on inactive focus loss and drifts smoothly under reduceMotion', (tester) async {
      final snowKey = GlobalKey<FestiveSnowfallLayerState>();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: FestiveSnowfallLayer(
              key: snowKey,
              intensity: 'Medium',
              reduceMotion: true,
            ),
          ),
        ),
      );
      await tester.pump();

      // Desktop focus loss (inactive) must NOT freeze snowfall
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      expect(snowKey.currentState!.isPausedByLifecycle, isFalse);

      // Minimized/paused DOES pause cleanly
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      expect(snowKey.currentState!.isPausedByLifecycle, isTrue);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(snowKey.currentState!.isPausedByLifecycle, isFalse);

      // Gentle 0.35x drift advances flakes monotonically
      final ctrl = PooledSnowfallController();
      final y0 = ctrl.pool.first.y;
      ctrl.step(0.05, speedScale: 0.35);
      expect(ctrl.pool.first.y, isNot(equals(y0)));
    });

    test('8. Constellation Auto Lock-Screen & Windows SMTC Lock-Screen Lyrics settings persist', () {
      final settings = AppSettings();
      settings.setConstellationAutoLockMinutes(5);
      settings.setWindowsLockScreenLyrics(false);
      expect(settings.constellationAutoLockMinutes, equals(5));
      expect(settings.windowsLockScreenLyrics, isFalse);

      final exported = settings.toJson();
      expect(exported['constellationAutoLockMinutes'], equals(5));
      expect(exported['windowsLockScreenLyrics'], isFalse);

      settings.resetToDefaults();
      expect(settings.constellationAutoLockMinutes, equals(0));
      expect(settings.windowsLockScreenLyrics, isTrue);
    });

    test('9. UpdateService.isValidSafeUrl accepts signed GitHub CDN redirects with & query params and rejects insecure HTTP', () {
      const ghSignedRedirect =
          'https://release-assets.githubusercontent.com/github-production-release-asset/1466498131/abc'
          '?sp=r&sv=2018-11-09&sr=b&spr=https&se=2026-12-05T23%3A51%3A55Z'
          '&rscd=attachment%3B+filename%3DArgonMusic-Setup-x64-v3.7.2.exe'
          '&sig=EISk58&jwt=eyJ0eXAiOiJKV1QiLCJhbGciOiJIUzI1NiJ9.payload.sig';
      expect(UpdateService.isValidSafeUrl(ghSignedRedirect), isTrue);
      expect(
        UpdateService.isValidSafeUrl('http://evil.example.com/setup.exe?a=1&b=2'),
        isFalse,
      );
      expect(
        UpdateService.isValidSafeUrl('https://github.com/test\nheader:injected'),
        isFalse,
      );
    });
  });
}
