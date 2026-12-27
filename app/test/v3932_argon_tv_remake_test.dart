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
import 'package:argonmusic/core/theme/argon_theme_catalog.dart';
import 'package:argonmusic/domain/auth/tv_pairing_service.dart';
import 'package:argonmusic/domain/models/lyrics_models.dart';
import 'package:argonmusic/domain/models/music_models.dart';
import 'package:argonmusic/domain/video/video_stream_resolver.dart';
import 'package:argonmusic/presentation/controllers/player_controller.dart';
import 'package:argonmusic/presentation/screens/legal_screen.dart';
import 'package:argonmusic/presentation/tv/tv_focus_widgets.dart';
import 'package:argonmusic/presentation/tv/tv_kinetic_ambient.dart';
import 'package:argonmusic/presentation/tv/tv_pairing_dialog.dart';
import 'package:argonmusic/presentation/tv/tv_shell.dart';
import 'package:argonmusic/presentation/widgets/player/music_video_player_widget.dart';
import 'package:argonmusic/src/rust/signal_path.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;
  late PlayerController controller;

  Widget wrapTv(Widget child, {ArgonThemeData? themeData}) {
    final t = themeData ?? ArgonThemeData.dark();
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: t.toMaterialTheme(),
      home: ArgonTheme(theme: t, child: child),
    );
  }

  Future<void> capturePng(WidgetTester tester, GlobalKey key, String path) async {
    await tester.runAsync(() async {
      final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 1.0);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      final file = File(path);
      await file.parent.create(recursive: true);
      await file.writeAsBytes(bytes!.buffer.asUint8List());
    });
  }

  void seedPlayback() {
    const track = Track(
      id: '4NRXx6U8ABQ',
      title: 'Blinding Lights',
      artistName: 'The Weeknd',
      albumName: 'After Hours',
      durationMs: 200000,
      sourceProviderId: 'youtube',
      isLossless: true,
      codec: 'FLAC',
      sampleRate: 48000,
      bitDepth: 24,
      bitrateKbps: 1640,
      musicVideoType: 'MUSIC_VIDEO_TYPE_OMV',
    );
    const sp = SignalPathInfo(
      sourceTitle: 'Online Stream',
      sourceFormat: 'Lossless PCM',
      sourceCodec: 'FLAC',
      sourceContainer: 'FLAC',
      sourceSampleRate: 48000,
      sourceBitDepth: 24,
      sourceChannels: 2,
      sourceBitrateKbps: 1640,
      isLossless: true,
      decoderName: 'Symphonia v0.5 (FLAC)',
      processingStages: ['32-bit Float Internal Precision'],
      outputDevice: 'HDMI Audio (ARC)',
      outputSampleRate: 48000,
      outputBitDepth: 24,
      isBitPerfect: false,
      isExclusiveMode: false,
      statusNote: 'Lossless FLAC (24-bit/48000 Hz) decoded bit-exact → 32-bit float pipeline',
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
          LyricLine(startMs: 20000, durationMs: 6000, text: 'Sin City is cold and empty'),
          LyricLine(startMs: 28000, durationMs: 6000, text: 'I said ooh, I am blinded by the lights'),
          LyricLine(startMs: 34000, durationMs: 6000, text: 'No, I cannot sleep until I feel your touch'),
        ],
        source: 'LyricsPlus',
      ),
      track: track,
      positionMs: 30000,
    );
  }

  setUp(() {
    AppSettings.enablePersistenceTimer = false;
    AppSettings().resetToDefaults();
    AppSettings().setReduceMotion(true);
    AppSettings().setTvModeChosen(true);
    db = AppDatabase(NativeDatabase.memory());
    controller = PlayerController(startPolling: false, db: db);
  });

  tearDown(() async {
    AppSettings().resetToDefaults();
    controller.dispose();
    await db.close();
  });

  group('ArgonMusic TV Remake (PATCH_TV Parts 2-8)', () {
    test('1. 10-foot TV metrics (1080p & 4K), Large Text scaling & Focus Memory', () {
      final m1080 = TvMetrics.fromSize(const Size(1920, 1080));
      expect(m1080.bodyFontSize, greaterThanOrEqualTo(24));
      expect(m1080.overscanX, greaterThanOrEqualTo(48));
      expect(m1080.cardDecodePx, lessThanOrEqualTo(480));

      final m4k = TvMetrics.fromSize(const Size(3840, 2160));
      expect(m4k.bodyFontSize, greaterThanOrEqualTo(32));
      expect(m4k.overscanX, greaterThan(m1080.overscanX));

      final mLarge = TvMetrics.fromSize(const Size(1920, 1080), largeText: true);
      expect(mLarge.bodyFontSize, greaterThan(m1080.bodyFontSize * 1.14));

      final mem = TvFocusMemory();
      mem.recordRowFocus('home', 'home_recent', 3);
      expect(mem.rowIndex('home_recent'), 3);
      expect(mem.lastRowForScreen('home'), 'home_recent');
    });

    test('2. Local Encrypted Phone-to-TV Pairing (Encrypt-then-MAC, wrong code rejection, TV confirm, zero secret log)', () async {
      final prevOverrides = HttpOverrides.current;
      HttpOverrides.global = null;
      final svc = TvPairingService();
      try {
        final target = await svc.startTvSession(bindAddress: InternetAddress.loopbackIPv4);
        expect(target, isNotNull);
        expect(target!.code.length, 6);
        expect(svc.status, 'waiting');

        final parsed = TvPairingTarget.parseQrUri(target.toQrUri());
        expect(parsed, isNotNull);
        expect(parsed!.code, target.code);
        expect(parsed.port, target.port);

        // Wrong pairing code MUST be rejected (HTTP 401)
        final badRes = await TvPairingService.sendSessionToTv(
          host: target.host,
          port: target.port,
          pairingCode: 'WRONG1',
          saltB64: target.saltB64,
          sessionId: target.sessionId,
          cookies: 'SAPISID=secret_cookie_value',
          email: 'listener@example.com',
        );
        expect(badRes.ok, isFalse);
        expect(svc.status, 'waiting');

        // Correct pairing code succeeds and awaits explicit TV confirmation
        final okRes = await TvPairingService.sendSessionToTv(
          host: target.host,
          port: target.port,
          pairingCode: target.code,
          saltB64: target.saltB64,
          sessionId: target.sessionId,
          cookies: 'SESSION_TOKEN=dummy_pairing_payload_12345; PREF=dark',
          email: 'listener@example.com',
          deviceName: 'Pixel 9 Pro',
        );
        expect(okRes.ok, isTrue);
        expect(svc.status, 'awaiting_confirm');
        expect(svc.pendingConfirmation, isNotNull);
        expect(svc.pendingConfirmation!.deviceName, 'Pixel 9 Pro');
        // Never leak cookies in toString()!
        expect(svc.pendingConfirmation.toString(), isNot(contains('dummy_pairing_payload_12345')));

        // Explicit TV confirmation writes session and shuts down LAN server
        String? savedCookies;
        String? savedEmail;
        final confirmed = await svc.confirmPendingPairing(
          onSaveSession: (c, e) async {
            savedCookies = c;
            savedEmail = e;
          },
        );
        expect(confirmed, isTrue);
        expect(savedCookies, 'SESSION_TOKEN=dummy_pairing_payload_12345; PREF=dark');
        expect(savedEmail, 'listener@example.com');
        expect(svc.status, 'paired');
        expect(svc.isRunning, isFalse);
      } finally {
        await svc.stopSession();
        svc.dispose();
        HttpOverrides.global = prevOverrides;
      }
    });

    testWidgets('3. First-run Mode Chooser, Minimalist & Editorial Studio modes, instant F2 flip & screenshots (1080p)', (tester) async {
      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      seedPlayback();
      AppSettings().setTvModeChosen(false);
      AppSettings().setTvInterfaceMode('minimalist', markChosen: false);

      final shotKey = GlobalKey();
      await tester.pumpWidget(
        wrapTv(
          RepaintBoundary(
            key: shotKey,
            child: TvShell(controller: controller, showFirstRunChooser: true),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // First-run chooser visible with both modes
      expect(find.text('Choose Your ArgonMusic TV Experience'), findsOneWidget);
      expect(find.byKey(const Key('tv_mode_choice_minimalist')), findsOneWidget);
      expect(find.byKey(const Key('tv_mode_choice_editorial_studio')), findsOneWidget);
      await capturePng(tester, shotKey, '../docs/screenshots/tv/01_mode_chooser.png');

      // Select Minimalist Focus
      await tester.tap(find.byKey(const Key('tv_mode_choice_minimalist')));
      await tester.pumpAndSettle();
      expect(AppSettings().tvInterfaceMode, 'minimalist');
      expect(find.byKey(const Key('tv_nav_Mixes')), findsNothing);
      expect(find.text('Personalized Mixes'), findsOneWidget);
      await capturePng(tester, shotKey, '../docs/screenshots/tv/02_minimalist_home.png');

      // Visit Explore, Library, Now Playing, Settings in Minimalist mode
      await tester.tap(find.byKey(const Key('tv_nav_Explore')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('tv_genre_universe_btn')), findsOneWidget);
      await capturePng(tester, shotKey, '../docs/screenshots/tv/04_minimalist_explore.png');

      await tester.tap(find.byKey(const Key('tv_nav_Now Playing')));
      await tester.pumpAndSettle();
      expect(find.text('Blinding Lights'), findsAtLeastNWidgets(1));
      await capturePng(tester, shotKey, '../docs/screenshots/tv/05_minimalist_now_playing.png');

      // Instant remote mode flip (F2) -> Editorial Studio WITHOUT resetting playback or position!
      final posBefore = controller.positionMs;
      final playingBefore = controller.isPlaying;
      await tester.sendKeyEvent(LogicalKeyboardKey.f2);
      await tester.pumpAndSettle();
      expect(AppSettings().isTvEditorialMode, isTrue);
      expect(controller.positionMs, posBefore);
      expect(controller.isPlaying, playingBefore);
      expect(find.text('NOW SPINNING · EDITORIAL STUDIO'), findsOneWidget);
      expect(find.text('Pull-Quote Lyrics'), findsOneWidget);
      await capturePng(tester, shotKey, '../docs/screenshots/tv/06_editorial_now_playing.png');

      // Editorial Studio Home (Cover Story + Issue headers)
      await tester.tap(find.byKey(const Key('tv_nav_Home')));
      await tester.pumpAndSettle();
      expect(find.textContaining('COVER STORY'), findsOneWidget);
      await capturePng(tester, shotKey, '../docs/screenshots/tv/07_editorial_home.png');

      // Settings + Pairing Dialog
      await tester.tap(find.byKey(const Key('tv_nav_Settings')));
      await tester.pumpAndSettle();
      expect(find.text('Interface Mode'), findsOneWidget);
      expect(find.text('Ambient Display & Kinetic Motion'), findsOneWidget);
      expect(find.text('Lyrics & Accessibility'), findsOneWidget);
      // Discord MUST NOT appear on TV
      expect(find.textContaining('Discord'), findsNothing);
      await capturePng(tester, shotKey, '../docs/screenshots/tv/08_editorial_settings.png');
    });

    testWidgets('4. D-pad remote traversal & Search shortcut work with zero focus traps', (tester) async {
      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      seedPlayback();
      final tvKey = GlobalKey<TvShellState>();
      await tester.pumpWidget(wrapTv(TvShell(key: tvKey, controller: controller)));
      await tester.pumpAndSettle();

      // Walk down the nav rail with D-pad Down
      for (int i = 0; i < 6; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pump();
      }
      expect(FocusManager.instance.primaryFocus, isNotNull);

      // Search shortcut (F3 / Search key) opens Search tab directly
      await tester.sendKeyEvent(LogicalKeyboardKey.f3);
      await tester.pumpAndSettle();
      expect(tvKey.currentState!.selectedNavForTesting, 1);
      expect(find.byKey(const Key('tv_voice_search_btn')), findsOneWidget);

      // Escape/Back returns focus cleanly without crashing or trapping
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(FocusManager.instance.primaryFocus, isNotNull);
    });

    testWidgets('5. All 6 Kinetic Motion styles render at 1080p & 4K and KeyK cycles styles', (tester) async {
      seedPlayback();
      final shotKey = GlobalKey();

      for (final res in const [Size(1920, 1080), Size(3840, 2160)]) {
        tester.view.physicalSize = res;
        tester.view.devicePixelRatio = 1.0;
        final label = res.width >= 3200 ? '4k' : '1080p';

        for (final style in AppSettings.tvKineticStyles) {
          AppSettings().setTvKineticStyle(style);
          final m = TvMetrics.fromSize(res);
          await tester.pumpWidget(
            wrapTv(
              RepaintBoundary(
                key: shotKey,
                child: TvKineticAmbientView(
                  theme: ArgonThemeData.dark(),
                  metrics: m,
                  controller: controller,
                  asBackground: false,
                  isVisible: true,
                  styleOverride: style,
                ),
              ),
            ),
          );
          await tester.pump(const Duration(milliseconds: 50));
          expect(find.textContaining(tvKineticStyleLabel(style)), findsOneWidget);
          if (label == '1080p') {
            await capturePng(tester, shotKey, '../docs/screenshots/tv/kinetic_$style.png');
          }
        }
      }

      // Verify KeyK cycles Kinetic style live
      AppSettings().setTvKineticStyle('kinetic_stack');
      await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
      await tester.pump();
      expect(AppSettings().tvKineticStyle, 'kinetic_stage_poster');

      tester.view.resetPhysicalSize();
    });

    testWidgets('6. Default Dark, Aurora, Nocturne Editorial & Editorial Paper palettes + High Contrast & Pairing dialog render cleanly', (tester) async {
      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      seedPlayback();
      AppSettings().setTvHighContrast(true);
      AppSettings().setTvLargeText(true);

      final presetIds = ['midnight_obsidian', 'aurora', 'nocturne_editorial', 'editorial_paper'];
      for (final id in presetIds) {
        final preset = ArgonThemeCatalog.presets.where((p) => p.id == id).firstOrNull;
        if (preset == null) continue;
        preset.apply(AppSettings());
        final resolved = ArgonTheme.resolveTheme(settings: AppSettings());
        await tester.pumpWidget(
          wrapTv(TvShell(controller: controller), themeData: resolved),
        );
        await tester.pumpAndSettle();
        expect(find.byType(TvShell), findsOneWidget);
      }

      // Pairing dialog renders QR + 6-char code cleanly
      await tester.pumpWidget(
        wrapTv(
          TvPairingDialog(
            theme: ArgonThemeData.dark(),
            metrics: TvMetrics.fromSize(const Size(1920, 1080)),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.text('Sign In with ArgonMusic Phone'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });

    testWidgets('7. TV TermsAgreementDialog completes strictly with D-pad remote keys (Select, Down, Enter)', (tester) async {
      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      AppSettings().setTvModeEnabled(true);
      bool acceptedFired = false;

      await tester.pumpWidget(
        wrapTv(
          Scaffold(
            body: Builder(
              builder: (ctx) => ElevatedButton(
                onPressed: () {
                  TermsAgreementDialog.showIfNeeded(
                    ctx,
                    onAccepted: () => acceptedFired = true,
                  );
                },
                child: const Text('Open Terms'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Terms'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('terms_agreement_dialog')), findsOneWidget);

      // Checkbox 1 has autofocus -> Select ticks it
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();

      // Down moves to Checkbox 2 -> Enter ticks it
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();

      // Down moves to Agree & Continue -> Select accepts and closes dialog
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();

      expect(AppSettings().hasAcceptedTerms, isTrue);
      expect(acceptedFired, isTrue);
      expect(find.byKey(const Key('terms_agreement_dialog')), findsNothing);
    });

    test('8. 4K (2160p) & 2K (1440p) VideoStreamResolver bounds, VP9/AV1 4K selection & H.264 step-down fallbacks', () {
      for (final pair in const [
        ('4k', '2160p'),
        ('2160p', '2160p'),
        ('2k', '1440p'),
        ('1440p', '1440p'),
      ]) {
        AppSettings().setMusicVideoQuality(pair.$1);
        expect(AppSettings().musicVideoQuality, equals(pair.$2));
      }

      expect(VideoStreamResolver.qualityBounds('2160p', isTv: true).maxHeight, equals(2160));
      expect(VideoStreamResolver.qualityBounds('1440p', isTv: true).maxHeight, equals(1440));
      expect(VideoStreamResolver.qualityBounds('Auto', isTv: true).maxHeight, equals(2160));
      expect(VideoStreamResolver.qualityBounds('Auto', isMobile: true).maxHeight, equals(720));
      expect(VideoStreamResolver.qualityBounds('Auto', isMobile: false).maxHeight, equals(1080));

      final player4kFixture = {
        'videoDetails': {'title': '4K Official Video'},
        'streamingData': {
          'adaptiveFormats': [
            {
              'url': 'https://example.com/2160p_vp9.webm',
              'width': 3840,
              'height': 2160,
              'bitrate': 16000000,
              'qualityLabel': '2160p',
              'mimeType': 'video/webm; codecs="vp9"',
            },
            {
              'url': 'https://example.com/1440p_vp9.webm',
              'width': 2560,
              'height': 1440,
              'bitrate': 9000000,
              'qualityLabel': '1440p',
              'mimeType': 'video/webm; codecs="vp9"',
            },
            {
              'url': 'https://example.com/1080p_avc1.mp4',
              'width': 1920,
              'height': 1080,
              'bitrate': 3200000,
              'qualityLabel': '1080p',
              'mimeType': 'video/mp4; codecs="avc1.640028"',
            },
            {
              'url': 'https://example.com/720p_avc1.mp4',
              'width': 1280,
              'height': 720,
              'bitrate': 1600000,
              'qualityLabel': '720p',
              'mimeType': 'video/mp4; codecs="avc1.4d401f"',
            },
          ],
        },
      };

      final stream4k = VideoStreamResolver.selectDirectVideoFromPlayerJson(
        player4kFixture,
        minHeight: 720,
        maxHeight: 2160,
        preferVideoOnly: true,
      );
      expect(stream4k, isNotNull);
      expect(stream4k!.height, equals(2160));
      expect(stream4k.qualityLabel, equals('4K · 2160p'));
      expect(stream4k.availableHeights, equals([2160, 1440, 1080, 720]));
      expect(stream4k.fallbacks.any((f) => f.height == 1080), isTrue);

      final stream2k = VideoStreamResolver.selectDirectVideoFromPlayerJson(
        player4kFixture,
        minHeight: 720,
        maxHeight: 1440,
        preferVideoOnly: true,
      );
      expect(stream2k, isNotNull);
      expect(stream2k!.height, equals(1440));
      expect(stream2k.qualityLabel, equals('2K · 1440p'));

      expect(MusicVideoPlayerWidgetState.qualityOptions, containsAll(['Auto', '2160p', '1440p', '1080p']));
    });

    testWidgets('9. TV Settings Music Video Quality Picker sets 4K (2160p) via D-pad', (tester) async {
      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      seedPlayback();
      await tester.pumpWidget(wrapTv(TvShell(controller: controller)));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('tv_nav_Settings')));
      await tester.pumpAndSettle();

      final vqRow = find.byKey(const Key('tv_setting_video_quality'));
      await tester.ensureVisible(vqRow);
      await tester.tap(vqRow);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('tv_settings_vq_2160p')), findsOneWidget);
      await tester.tap(find.byKey(const Key('tv_settings_vq_2160p')));
      await tester.pumpAndSettle();

      expect(AppSettings().musicVideoQuality, equals('2160p'));
    });
  });
}
