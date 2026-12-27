import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:argonmusic/core/database/app_database.dart';
import 'package:argonmusic/core/settings/app_settings.dart';
import 'package:argonmusic/core/theme/argon_motion.dart';
import 'package:argonmusic/core/theme/argon_theme.dart';
import 'package:argonmusic/core/widgets/argon_motion_widgets.dart';
import 'package:argonmusic/domain/models/lyrics_models.dart';
import 'package:argonmusic/domain/models/music_models.dart';
import 'package:argonmusic/presentation/controllers/player_controller.dart';
import 'package:argonmusic/presentation/screens/fullscreen_now_playing.dart';
import 'package:argonmusic/presentation/screens/legal_screen.dart';
import 'package:argonmusic/presentation/widgets/common/quick_style_switcher.dart';
import 'package:argonmusic/presentation/widgets/home/editorial_magazine_home.dart';
import 'package:argonmusic/presentation/widgets/player/editorial_studio_player.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('v3.9.30 Editorial Studio, Motion Physics, Terms Gate & Audit Fixes', () {
    setUp(() {
      AppSettings.enablePersistenceTimer = false;
      AppSettings().resetToDefaults();
    });

    testWidgets('1. First-run TermsAgreementDialog blocks until both consent boxes are ticked', (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      bool acceptedCallbackFired = false;
      expect(AppSettings().hasAcceptedTerms, isFalse);

      await tester.pumpWidget(
        MaterialApp(
          theme: ArgonTheme.resolveTheme(settings: AppSettings()).toMaterialTheme(),
          home: ArgonTheme(
            theme: ArgonTheme.resolveTheme(settings: AppSettings()),
            child: Scaffold(
              body: Builder(
                builder: (ctx) => ElevatedButton(
                  onPressed: () {
                    TermsAgreementDialog.showIfNeeded(
                      ctx,
                      onAccepted: () => acceptedCallbackFired = true,
                    );
                  },
                  child: const Text('Launch Gate'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Launch Gate'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('terms_agreement_dialog')), findsOneWidget);
      expect(find.textContaining('NOT affiliated with'), findsWidgets);

      // Tapping Agree & Continue with 0 ticks does NOT proceed
      await tester.tap(find.byKey(const Key('terms_accept_continue_btn')));
      await tester.pumpAndSettle();
      expect(AppSettings().hasAcceptedTerms, isFalse);
      expect(acceptedCallbackFired, isFalse);
      expect(find.byKey(const Key('terms_agreement_dialog')), findsOneWidget);

      // Ticking only checkbox 1 still blocks
      await tester.tap(find.byKey(const Key('terms_checkbox_tos')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('terms_accept_continue_btn')));
      await tester.pumpAndSettle();
      expect(AppSettings().hasAcceptedTerms, isFalse);
      expect(acceptedCallbackFired, isFalse);

      // Ticking checkbox 2 unlocks Agree & Continue
      await tester.tap(find.byKey(const Key('terms_checkbox_non_affiliation')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('terms_accept_continue_btn')));
      await tester.pumpAndSettle();

      expect(AppSettings().hasAcceptedTerms, isTrue);
      expect(AppSettings().termsAcceptedVersion, equals('3.9.30'));
      expect(acceptedCallbackFired, isTrue);
      expect(find.byKey(const Key('terms_agreement_dialog')), findsNothing);
    });

    testWidgets('2. Redesigned EditorialStudioNowPlaying renders cleanly across Desktop & Mobile viewports', (tester) async {
      final db = AppDatabase(NativeDatabase.memory());
      final controller = PlayerController(startPolling: false, db: db);
      addTearDown(() async {
        controller.dispose();
        await db.close();
      });

      const track = Track(
        id: 't_v3930_edit',
        title: 'Midnight Reverie',
        artistName: 'Kiasmos',
        albumName: 'Blurred',
        durationMs: 245000,
        sourceProviderId: 'local',
        isLossless: true,
      );
      controller.setLyricsForTesting(
        const LyricsData(
          trackId: 't_v3930_edit',
          source: 'LRCLIB',
          isSynced: true,
          lines: [
            LyricLine(startMs: 0, text: 'Quiet light across the room'),
            LyricLine(startMs: 10000, text: 'Slow pulse through the tape'),
          ],
        ),
        track: track,
      );

      bool queueOpened = false;
      for (final sz in const [Size(360, 640), Size(390, 844), Size(412, 915), Size(1280, 900)]) {
        tester.view.physicalSize = sz;
        tester.view.devicePixelRatio = 1.0;

        await tester.pumpWidget(
          ArgonTheme(
            theme: ArgonTheme.resolveTheme(settings: AppSettings()),
            child: MaterialApp(
              home: EditorialStudioNowPlaying(
                controller: controller,
                track: track,
                isLive: false,
                showMusicVideo: false,
                showLyrics: false,
                hasMusicVideo: true,
                onClose: () {},
                onToggleLyrics: () {},
                onToggleVideo: () {},
                onOpenMoreActions: () {},
                onOpenSignalPath: () {},
                onOpenQueue: () => queueOpened = true,
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 60));

        expect(find.byKey(const Key('editorial_studio_now_playing')), findsOneWidget);
        expect(find.text('Cover'), findsOneWidget);
        expect(find.text('Lyrics'), findsOneWidget);
        expect(find.text('Video'), findsOneWidget);
        expect(find.byType(HeartBurstButton), findsOneWidget);
        expect(tester.takeException(), isNull);
      }

      // Tap Queue button on wide viewport
      await tester.tap(find.textContaining('Queue ('));
      await tester.pumpAndSettle();
      expect(queueOpened, isTrue);

      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    testWidgets('3. EditorialMagazineHome purges AI-slop copy while preserving editorial layout', (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final db = AppDatabase(NativeDatabase.memory());
      final controller = PlayerController(startPolling: false, db: db);
      addTearDown(() async {
        controller.dispose();
        await db.close();
      });

      const sampleTrack = Track(
        id: 'ed_home_1',
        title: 'Nuvole Bianche',
        artistName: 'Ludovico Einaudi',
        albumName: 'Una Mattina',
        durationMs: 357000,
        sourceProviderId: 'local',
      );
      controller.setLyricsForTesting(
        const LyricsData(trackId: 'ed_home_1', source: 'Test', isSynced: false, lines: []),
        track: sampleTrack,
      );

      await tester.pumpWidget(
        ArgonTheme(
          theme: ArgonTheme.resolveTheme(settings: AppSettings()),
          child: MaterialApp(
            home: Scaffold(
              body: EditorialMagazineHome(
                controller: controller,
                greeting: 'Good afternoon',
                homeFeed: null,
                personalizedCandidates: const [],
                recentLikedTracks: const [sampleTrack],
                userGenres: const ['Ambient', 'Classical'],
                aiPlaylists: const {},
                recommendedYtCovers: const {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('editorial_magazine_home_root')), findsOneWidget);
      expect(find.textContaining('ARGON EDITORIAL STUDIO'), findsOneWidget);
      // Verify AI-slop clichés are completely gone
      expect(find.textContaining('COVER STORY'), findsNothing);
      expect(find.textContaining('CURATED EDITIONS'), findsNothing);
      expect(find.textContaining('Sonic Landscapes'), findsNothing);
      expect(find.textContaining('Trending Dispatches'), findsNothing);
      expect(find.textContaining('STUDIO EDITION'), findsNothing);
    });

    test('4. ArgonMotion respects reduceMotion and animationSpeedScale', () {
      AppSettings().setReduceMotion(true);
      expect(ArgonMotion.scaled(const Duration(milliseconds: 300)), equals(Duration.zero));

      AppSettings().setReduceMotion(false);
      AppSettings().setAnimationSpeedScale(2.0);
      expect(ArgonMotion.scaled(const Duration(milliseconds: 300)), equals(const Duration(milliseconds: 150)));

      AppSettings().setAnimationSpeedScale(0.5);
      expect(ArgonMotion.scaled(const Duration(milliseconds: 300)), equals(const Duration(milliseconds: 600)));
    });

    testWidgets('5. ArgonSpringDismissWrapper interactively dismisses on downward drag', (tester) async {
      bool dismissed = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ArgonSpringDismissWrapper(
              onDismiss: () => dismissed = true,
              child: Container(
                color: Colors.black,
                alignment: Alignment.center,
                child: const Text('Drag Stage'),
              ),
            ),
          ),
        ),
      );

      await tester.drag(find.text('Drag Stage'), const Offset(0, 260));
      await tester.pumpAndSettle();
      expect(dismissed, isTrue);
    });

    testWidgets('6. QuickStyleSwitcher toggles cleanly between Argon Glass and Argon Fluid', (tester) async {
      final db = AppDatabase(NativeDatabase.memory());
      final controller = PlayerController(startPolling: false, db: db);
      addTearDown(() async {
        controller.dispose();
        await db.close();
      });

      AppSettings().setFluidUiMode(true);
      expect(AppSettings().fluidUiMode, isTrue);

      await tester.pumpWidget(
        ArgonTheme(
          theme: ArgonTheme.resolveTheme(settings: AppSettings()),
          child: MaterialApp(
            home: Scaffold(
              body: QuickStyleSwitcherDialog(controller: controller),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Argon Glass'));
      await tester.pumpAndSettle();
      expect(AppSettings().fluidUiMode, isFalse);
      expect(AppSettings().blockyUiMode, isFalse);
    });

    testWidgets('7. Minimalist FullscreenNowPlaying renders single More menu button without duplicates', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final db = AppDatabase(NativeDatabase.memory());
      final controller = PlayerController(startPolling: false, db: db);
      addTearDown(() async {
        controller.dispose();
        await db.close();
      });

      const track = Track(
        id: 'min_dup_check',
        title: 'Time',
        artistName: 'Hans Zimmer',
        albumName: 'Inception',
        durationMs: 275000,
        sourceProviderId: 'local',
      );
      controller.setLyricsForTesting(
        const LyricsData(trackId: 'min_dup_check', source: 'Test', isSynced: false, lines: []),
        track: track,
      );
      AppSettings().setMinimalistMode(true);

      await tester.pumpWidget(
        ArgonTheme(
          theme: ArgonTheme.resolveTheme(settings: AppSettings()),
          child: MaterialApp(
            home: FullscreenNowPlaying(
              controller: controller,
              onClose: () {},
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byIcon(Icons.more_horiz_rounded), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
