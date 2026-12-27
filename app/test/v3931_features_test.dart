import 'dart:convert';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:argonmusic/core/database/app_database.dart';
import 'package:argonmusic/core/settings/app_settings.dart';
import 'package:argonmusic/core/theme/argon_theme.dart';
import 'package:argonmusic/domain/models/music_models.dart';
import 'package:argonmusic/domain/providers/lossless_module_service.dart';
import 'package:argonmusic/presentation/controllers/player_controller.dart';
import 'package:argonmusic/presentation/screens/car_mode_screen.dart';
import 'package:argonmusic/presentation/widgets/common/swipeable_track_row.dart';
import 'package:argonmusic/presentation/widgets/player/editorial_studio_player.dart';
import 'package:argonmusic/presentation/widgets/player/argon_now_playing_styles.dart';
import 'package:argonmusic/presentation/widgets/player/track_share_dialog.dart';
import 'package:argonmusic/presentation/widgets/settings/argon_settings_studio_cards.dart';
import 'package:argonmusic/presentation/widgets/settings/theme_picker_panel.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('v3.9.31 UI Fixes, Working Swipe Gestures & Original Settings Redesign', () {
    late AppDatabase db;
    late PlayerController controller;

    setUp(() {
      AppSettings.enablePersistenceTimer = false;
      AppSettings().resetToDefaults();
      AppSettings().setReduceMotion(true);
      db = AppDatabase(NativeDatabase.memory());
      controller = PlayerController(startPolling: false, db: db);
    });

    tearDown(() async {
      controller.dispose();
      await db.close();
    });

    testWidgets('1. ThemePickerPanel Custom Themes header does not crush on 360px mobile width',
        (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final theme = ArgonThemeData.dark();
      await tester.pumpWidget(
        MaterialApp(
          home: ArgonTheme(
            theme: theme,
            child: Scaffold(
              body: SingleChildScrollView(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: ThemePickerPanel(settings: AppSettings()),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final customThemesFinder = find.text('Custom Themes (0)');
      expect(customThemesFinder, findsOneWidget);
      expect(find.byKey(const Key('custom_theme_import_btn')), findsOneWidget);
      expect(find.byKey(const Key('custom_theme_create_btn')), findsOneWidget);

      // Must sit on a single horizontal line (not crushed into vertical 1-char-per-line stack)
      final titleSize = tester.getSize(customThemesFinder);
      expect(titleSize.height, lessThan(36));
      expect(titleSize.width, greaterThan(80));
    });

    testWidgets('2. EditorialStudioNowPlaying removes ULTRA 320K / OPUS / format caption',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      const track = Track(
        id: 'tr_editorial_clean',
        title: 'Wavy',
        artistName: 'Karan Aujla',
        albumName: 'Wavy Single',
        durationMs: 210000,
        sourceProviderId: 'youtube',
        isLossless: false,
      );
      controller.setPlaybackStateForTesting(
        track: track,
        playbackState: 'playing',
        positionMs: 42000,
        durationMs: 210000,
      );

      final theme = ArgonThemeData.dark();
      await tester.pumpWidget(
        MaterialApp(
          home: ArgonTheme(
            theme: theme,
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
              onOpenQueue: () {},
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Wavy'), findsOneWidget);
      expect(find.textContaining('320'), findsNothing);
      expect(find.textContaining('OPUS'), findsNothing);
      expect(find.textContaining('Opus'), findsNothing);
      expect(find.textContaining('Lossless'), findsNothing);
      expect(find.textContaining('ULTRA'), findsNothing);
    });

    testWidgets('3. SwipeableTrackRow executes configured right & left actions', (tester) async {
      const trackA = Track(
        id: 'tr_swipe_a',
        title: 'Midnight Frequency',
        artistName: 'Argon Test',
        albumName: 'Studio',
        durationMs: 180000,
        sourceProviderId: 'local',
      );
      const trackB = Track(
        id: 'tr_swipe_b',
        title: 'Second Track',
        artistName: 'Argon Test',
        albumName: 'Studio',
        durationMs: 180000,
        sourceProviderId: 'local',
      );

      controller.addToQueue(trackB);
      AppSettings().setSwipeRightAction('Play next');
      AppSettings().setSwipeLeftAction('Add to queue');

      final theme = ArgonThemeData.dark();
      await tester.pumpWidget(
        MaterialApp(
          home: ArgonTheme(
            theme: theme,
            child: Scaffold(
              body: SwipeableTrackRow(
                track: trackA,
                controller: controller,
                child: const SizedBox(
                  height: 64,
                  width: double.infinity,
                  child: Center(child: Text('Midnight Frequency')),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Swipe left -> Add to queue
      await tester.drag(find.text('Midnight Frequency'), const Offset(-320, 0));
      await tester.pumpAndSettle();
      expect(controller.queue.any((t) => t.id == trackA.id), isTrue);

      // Disable both directions -> SwipeableTrackRow mounts no Dismissible
      AppSettings().setSwipeRightAction('Off');
      AppSettings().setSwipeLeftAction('Off');
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(SwipeableTrackRow),
          matching: find.byType(Dismissible),
        ),
        findsNothing,
      );
    });

    testWidgets('4. Redesigned original Settings panels render cleanly on 360px mobile & update state',
        (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final theme = ArgonThemeData.dark();
      await tester.pumpWidget(
        MaterialApp(
          home: ArgonTheme(
            theme: theme,
            child: Scaffold(
              body: SingleChildScrollView(
                padding: const EdgeInsets.all(14),
                child: Column(
                  children: [
                    ArgonSettingsHighlightsCard(controller: controller, onSelectCategory: (_) {}),
                    ArgonAudioSpotlightDeck(controller: controller),
                    const SizedBox(height: 12),
                    const ArgonVisualAnimationDeck(),
                    const SizedBox(height: 12),
                    const ArgonGestureMotionCards(),
                    const SizedBox(height: 12),
                    ArgonLyricsProvidersDeck(controller: controller),
                    const SizedBox(height: 12),
                    const ArgonLyricsAnimationPanel(),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Motion & Spring Pace'), findsOneWidget);
      expect(find.text('Element Blur'), findsOneWidget);
      expect(find.text('Track Swipe Gestures'), findsOneWidget);
      expect(find.text('Pluggable Ordered Lyrics Providers'), findsOneWidget);
      expect(find.text('Lyrics Stage Animation'), findsOneWidget);

      // Select Spring Lift lyrics animation style directly
      await tester.ensureVisible(find.byKey(const Key('lyrics_anim_style_2')));
      await tester.tap(find.byKey(const Key('lyrics_anim_style_2')));
      await tester.pump();
      expect(AppSettings().lyricsAnimationStyle, 2);
    });

    test('5. Custom Lossless module resolves 2-step /search -> /stream/{id} FLAC stream with HMAC signing', () async {
      final svc = LosslessModuleService.instance;
      svc.clearCache();
      String? capturedSig;
      String? capturedTs;
      svc.addModule(
        id: 'org.custom.flac.test',
        name: 'Custom Lossless Test',
        baseUrl: 'https://lossless.example.org',
        apiKey: 'hmac_test_secret',
      );
      addTearDown(() async {
        await svc.closeProxy();
        svc.removeModule('org.custom.flac.test');
        svc.clearCache();
      });

      svc.setHttpClientForTesting(MockClient((req) async {
        if (req.url.host == 'lossless.example.org' && req.url.path == '/search') {
          capturedSig = req.headers['X-Signature'];
          capturedTs = req.headers['X-Timestamp'];
          return http.Response(
            jsonEncode({
              'tracks': [
                {
                  'trackId': '160138432483012608',
                  'title': 'Mere Bina',
                  'artist': "Pritam, Nikhil D'Souza",
                  'album': 'Crook',
                  'duration': 289560,
                },
              ],
            }),
            200,
          );
        }
        if (req.url.host == 'lossless.example.org' && req.url.path == '/stream/160138432483012608') {
          return http.Response.bytes(
            [0x66, 0x4C, 0x61, 0x43, 0x00, 0x00, 0x00, 0x22],
            200,
            headers: {'content-type': 'audio/flac'},
          );
        }
        return http.Response('not found', 404);
      }));

      const target = Track(
        id: 'yt_mere_bina',
        title: 'Mere Bina',
        artistName: "Pritam, Nikhil D'Souza",
        albumName: 'Crook',
        durationMs: 289000,
        sourceProviderId: 'youtube_music',
      );
      final stream = await svc.resolveLosslessStream(target);
      expect(stream, isNotNull);
      expect(stream!.isLossless, isTrue);
      expect(stream.codec.toLowerCase(), 'flac');
      expect(stream.url, startsWith('http://127.0.0.1:'));
      expect(capturedSig, isNotNull);
      expect(capturedTs, isNotNull);
    });

    testWidgets('6. PC Vinyl stage, high-contrast Car Mode, and clean Share Card render without overflow',
        (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      const track = Track(
        id: 'tr_crook',
        title: 'Mere Bina',
        artistName: "Pritam, Nikhil D'Souza",
        albumName: 'Crook',
        durationMs: 289560,
        sourceProviderId: 'lossless_module',
        isLossless: true,
        codec: 'FLAC',
      );
      controller.setPlaybackStateForTesting(
        track: track,
        playbackState: 'playing',
        positionMs: 45000,
        durationMs: 289560,
      );

      final theme = ArgonThemeData.dark();
      // PC Vinyl Stage
      await tester.pumpWidget(
        MaterialApp(
          home: ArgonTheme(
            theme: theme,
            child: ArgonVinylFullscreenStage(
              controller: controller,
              track: track,
              ambientColor: const Color(0xFF282018),
              isPlaying: true,
              onClose: () {},
              onOpenStylePicker: () {},
              onOpenMoreActions: () {},
              isLiked: true,
              onToggleLike: () {},
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Mere Bina'), findsOneWidget);
      expect(find.byType(ArgonVinylDisc), findsOneWidget);
      expect(find.textContaining('LOSSLESS'), findsNothing);
      expect(find.textContaining('OPUS'), findsNothing);
      expect(find.textContaining('AAC'), findsNothing);

      // High-Contrast Car Mode (minimal 2 bottom actions, no Shuffle/Linear distraction)
      await tester.pumpWidget(
        MaterialApp(
          home: ArgonTheme(
            theme: theme,
            child: CarModeScreen(controller: controller, connectedDeviceName: 'Car Audio'),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Car Mode · Car Audio'), findsOneWidget);
      expect(find.text('Linear'), findsNothing);
      expect(find.text('Shuffle'), findsNothing);

      // Share Card minimizes raw query-string URL
      await tester.pumpWidget(
        MaterialApp(
          home: ArgonTheme(
            theme: theme,
            child: const Scaffold(body: TrackShareDialog(track: track)),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.textContaining('?share=track'), findsNothing);
      expect(find.textContaining('Share link ready'), findsOneWidget);
    });
  });
}
