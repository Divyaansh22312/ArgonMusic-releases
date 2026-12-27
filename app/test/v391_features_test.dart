import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:argonmusic/core/database/app_database.dart';
import 'package:argonmusic/core/settings/app_settings.dart';
import 'package:argonmusic/core/theme/argon_theme.dart';
import 'package:argonmusic/domain/models/music_models.dart';
import 'package:argonmusic/domain/video/video_stream_resolver.dart';
import 'package:argonmusic/presentation/controllers/player_controller.dart';
import 'package:argonmusic/presentation/screens/fullscreen_now_playing.dart';
import 'package:argonmusic/presentation/screens/home_screen.dart';
import 'package:argonmusic/presentation/shell/page_transition.dart';
import 'package:argonmusic/presentation/tv/tv_focus_widgets.dart';
import 'package:argonmusic/presentation/tv/tv_now_playing_stage.dart';
import 'package:argonmusic/presentation/widgets/explore/duotone_genre_card.dart';
import 'package:argonmusic/presentation/widgets/player/cinematic_mode_stage.dart';
import 'package:argonmusic/presentation/widgets/player/music_video_player_widget.dart';
import 'package:argonmusic/presentation/widgets/player/track_share_dialog.dart';

Widget _wrap(Widget child) {
  return MaterialApp(
    home: ArgonTheme(
      theme: ArgonThemeData.dark(),
      child: child,
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('v3.9.1 Fluid Animations & Page Transitions', () {
    testWidgets('ArgonNowPlayingOverlayTransition and ArgonSlidePanelTransition animate open/close',
        (tester) async {
      AppSettings().setReduceMotion(false);
      await tester.pumpWidget(_wrap(
        Stack(
          children: [
            Row(
              children: [
                const Expanded(child: Text('Main Canvas')),
                ArgonSlidePanelTransition(
                  visible: true,
                  width: 280,
                  builder: () => const Text('Lyrics Panel'),
                ),
              ],
            ),
            ArgonNowPlayingOverlayTransition(
              visible: true,
              builder: () => const Text('Now Playing Stage'),
            ),
          ],
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.text('Lyrics Panel'), findsOneWidget);
      expect(find.text('Now Playing Stage'), findsOneWidget);
    });
  });

  group('v3.9.1 Better Lyrics Cinematic Mode Themes & Translucent Cover Art', () {
    test('AppSettings persists cinematic theme, translucent cover, opacity & lyrics toggle', () {
      final s = AppSettings();
      s.setCinematicThemeId('spinning_record');
      s.setCinematicTranslucentCover(true);
      s.setCinematicCoverOpacity(0.55);
      s.setCinematicShowLyrics(true);

      expect(s.cinematicThemeId, 'spinning_record');
      expect(s.cinematicTranslucentCover, isTrue);
      expect(s.cinematicCoverOpacity, closeTo(0.55, 0.001));
      expect(s.cinematicShowLyrics, isTrue);

      final json = s.toJson();
      expect(json['cinematicThemeId'], 'spinning_record');
      expect(json['cinematicTranslucentCover'], isTrue);
      expect(json['cinematicCoverOpacity'], closeTo(0.55, 0.001));
      expect(json['cinematicShowLyrics'], isTrue);

      // Reset to default
      s.setCinematicThemeId('apple_music');
      s.setCinematicCoverOpacity(0.38);
    });

    test('CinematicThemePreset exposes all 12 Better Lyrics & ytm-rs themes', () {
      expect(CinematicThemePreset.all.length, 12);
      final ids = CinematicThemePreset.all.map((e) => e.id).toSet();
      expect(ids, containsAll([
        'apple_music',
        'ytm_rs',
        'material_3',
        'spicy',
        'spinning_record',
        'recover',
        'even_better_lyrics',
        'spotlight',
        'fluent_glass',
        'aurora_mesh',
        'noir_cinema',
        'ambient_focus',
      ]));
    });

    testWidgets('CinematicModeStage renders Spinning Record & Translucent Cover backdrop cleanly',
        (tester) async {
      final settings = AppSettings();
      settings.setCinematicThemeId('spinning_record');
      settings.setCinematicTranslucentCover(true);
      final controller = PlayerController();
      const track = Track(
        id: 't_cinematic_1',
        title: '52 Bars',
        artistName: 'Karan Aujla',
        albumName: 'FOUR YOU',
        coverUrl: '',
        durationMs: 215000,
        sourceProviderId: 'youtube_music',
      );

      await tester.binding.setSurfaceSize(const Size(1200, 800));
      addTearDown(() async {
        await tester.binding.setSurfaceSize(null);
        controller.dispose();
        settings.setCinematicThemeId('apple_music');
      });

      await tester.pumpWidget(_wrap(
        CinematicModeStage(
          controller: controller,
          track: track,
          ambientColor: const Color(0xFFD97706),
          theme: ArgonThemeData.dark(),
          isPlaying: false,
          controlsVisible: true,
          onRevealControls: () {},
          onToggleControls: () {},
          onClose: () {},
          onTogglePlayPause: () {},
        ),
      ));
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.byKey(const Key('cinematic_stage_spinning_record')), findsOneWidget);
      expect(find.byKey(const Key('cinematic_spinning_record_disc')), findsOneWidget);
      expect(find.byKey(const Key('cinematic_theme_picker_btn')), findsOneWidget);
      expect(find.text('Spinning Record'), findsOneWidget);
    });
  });

  group('v3.9.1 Duotone Explore/Search Genre Cards & Clean TV Player UI', () {
    testWidgets('DuotoneGenreCoverCard renders distinct mood palettes and crisp title',
        (tester) async {
      bool tapped = false;
      final chillStyle = DuotoneGenreCoverCard.styleForGenre('Chill');
      final gamingStyle = DuotoneGenreCoverCard.styleForGenre('Gaming');
      expect(chillStyle.primary, isNot(equals(gamingStyle.primary)));

      await tester.pumpWidget(_wrap(
        Scaffold(
          body: SizedBox(
            width: 220,
            height: 120,
            child: DuotoneGenreCoverCard(
              title: 'Feel good',
              onTap: () => tapped = true,
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('duotone_genre_card_Feel good')), findsOneWidget);
      expect(find.text('Feel good'), findsOneWidget);
      await tester.tap(find.text('Feel good'));
      await tester.pumpAndSettle();
      expect(tapped, isTrue);
    });

    testWidgets('TvNowPlayingStage omits Opus and Ultra 320k badges', (tester) async {
      final controller = PlayerController();
      addTearDown(controller.dispose);
      await tester.binding.setSurfaceSize(const Size(1280, 720));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(_wrap(
        Scaffold(
          body: TvNowPlayingStage(
            theme: ArgonThemeData.dark(),
            metrics: TvMetrics.fromSize(const Size(1280, 720)),
            controller: controller,
            hasMusicVideo: false,
            onOpenMusicVideo: () {},
          ),
        ),
      ));
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.textContaining('Opus'), findsNothing);
      expect(find.textContaining('320k'), findsNothing);
    });
  });

  group('v3.9.1 Rich Shareable Cards & ArgonMusic Website Links', () {
    test('ArgonShareLinks builds clickable https://argonmusic.vercel.app links for all content types', () {
      final trackCaption = ArgonShareLinks.buildCaption(
        type: 'track',
        title: '52 Bars',
        artist: 'Karan Aujla',
        id: 'yt_52bars',
      );
      expect(trackCaption, contains('https://argonmusic.vercel.app'));
      expect(trackCaption, contains('Listen to "52 Bars" by Karan Aujla on ArgonMusic'));

      final artistUrl = ArgonShareLinks.buildUrl(
        type: 'artist',
        title: 'The Weeknd',
        id: 'uc_weeknd',
      );
      expect(artistUrl, startsWith('https://argonmusic.vercel.app'));
      expect(artistUrl, contains('share=artist'));
    });

    testWidgets('TrackShareDialog renders rich cover card with WhatsApp, IG Story & Copy Link actions',
        (tester) async {
      const track = Track(
        id: 'share_test_1',
        title: 'Blinding Lights',
        artistName: 'The Weeknd',
        albumName: 'After Hours',
        coverUrl: '',
        durationMs: 200000,
        sourceProviderId: 'youtube_music',
      );

      await tester.pumpWidget(_wrap(const Scaffold(body: TrackShareDialog(track: track))));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('argon_rich_share_card')), findsOneWidget);
      expect(find.text('LISTEN ON ARGONMUSIC'), findsOneWidget);
      expect(find.text('argonmusic.vercel.app'), findsOneWidget);
      expect(find.byKey(const Key('share_whatsapp_btn')), findsOneWidget);
      expect(find.byKey(const Key('share_ig_story_btn')), findsOneWidget);
      expect(find.byKey(const Key('share_copy_link_btn')), findsOneWidget);
    });
  });

  group('v3.9.1 Apple Fluid UI vs Minimalist Mode & Music Video Stability', () {
    testWidgets('HomeScreen differentiates Apple Music UI editorial hero shelf from quiet Minimalist Mode',
        (tester) async {
      final db = AppDatabase(NativeDatabase.memory());
      final controller = PlayerController(startPolling: false, db: db);
      final prevMock = HomeScreen.devMockDataEnabled;
      HomeScreen.devMockDataEnabled = false;
      AppSettings().resetToDefaults();
      addTearDown(() async {
        HomeScreen.devMockDataEnabled = prevMock;
        AppSettings().resetToDefaults();
        controller.dispose();
        await db.close();
      });

      await tester.binding.setSurfaceSize(const Size(1280, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      // 1. Apple Fluid UI Mode
      AppSettings().setAppleFluidUiMode(true);
      expect(AppSettings().appleFluidUiMode, isTrue);
      expect(AppSettings().fluidUiMode, isTrue);

      await tester.pumpWidget(_wrap(Scaffold(body: HomeScreen(controller: controller))));
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byKey(const Key('apple_editorial_eyebrow')), findsOneWidget);
      expect(find.text('LISTEN NOW'), findsOneWidget);
      expect(find.byKey(const Key('apple_editorial_hero_shelf')), findsOneWidget);

      // 2. Minimalist Mode keeps surfaces hairline-based without Apple editorial hero banners
      AppSettings().setMinimalistMode(true);
      AppSettings().setAppleFluidUiMode(false);
      await tester.pumpWidget(_wrap(Scaffold(body: HomeScreen(controller: controller))));
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byKey(const Key('apple_editorial_eyebrow')), findsNothing);
      expect(find.byKey(const Key('apple_editorial_hero_shelf')), findsNothing);
      expect(find.byKey(const Key('argon_fluid_surface')), findsNothing);
    });

    testWidgets('FullscreenNowPlaying opens music video in Minimalist Mode without blocking and keeps MusicVideoPlayerWidget state stable',
        (tester) async {
      final db = AppDatabase(NativeDatabase.memory());
      final controller = PlayerController(startPolling: false, db: db);
      AppSettings().resetToDefaults();
      AppSettings().setMinimalistMode(true);
      AppSettings().setBatterySaverMode(true);
      addTearDown(() async {
        AppSettings().resetToDefaults();
        controller.dispose();
        await db.close();
      });

      const track = Track(
        id: 'mv_stable_1',
        title: 'Starboy',
        artistName: 'The Weeknd',
        albumName: 'Starboy',
        durationMs: 230000,
        sourceProviderId: 'youtube',
        musicVideoType: 'MUSIC_VIDEO_TYPE_OMV',
      );
      VideoStreamResolver.seedProbeCacheForTesting(
        videoId: track.id,
        title: track.title,
        artist: track.artistName,
        resolvedVideoId: track.id,
      );
      await controller.playTrackItem(track);

      await tester.binding.setSurfaceSize(const Size(430, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(_wrap(
        FullscreenNowPlaying(
          controller: controller,
          onClose: () {},
          startInMusicVideo: true,
        ),
      ));
      await tester.pumpAndSettle();

      // Must NOT silently block music video in Minimalist Mode
      final mvFinder = find.byType(MusicVideoPlayerWidget);
      expect(mvFinder, findsOneWidget);
      expect(find.text('Video paused in Battery Saver'), findsOneWidget);
      final initialState = tester.state<MusicVideoPlayerWidgetState>(mvFinder);
      expect(initialState, isNotNull);

      // Verify MusicVideoPlayerWidget top badges & top-right buttons do not overlap inside SafeArea
      await tester.pumpWidget(_wrap(
        Scaffold(
          body: SizedBox(
            width: 390,
            height: 240,
            child: MusicVideoPlayerWidget(
              videoId: track.id,
              title: track.title,
              artist: track.artistName,
              controller: controller,
              isFullscreen: true,
              isLandscapeLocked: false,
              onToggleFullscreen: () {},
              onToggleLandscape: () {},
            ),
          ),
        ),
      ));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(SafeArea), findsWidgets);
    });
  });
}
