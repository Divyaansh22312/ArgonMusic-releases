import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:argonmusic/core/settings/app_settings.dart';
import 'package:argonmusic/core/theme/argon_theme.dart';
import 'package:argonmusic/domain/lyrics/lyrics_repository.dart';
import 'package:argonmusic/domain/models/lyrics_models.dart';
import 'package:argonmusic/domain/models/music_models.dart';
import 'package:argonmusic/domain/services/jiosaavn_audio_resolver.dart';
import 'package:argonmusic/domain/services/track_matcher.dart';
import 'package:argonmusic/presentation/controllers/player_controller.dart';
import 'package:argonmusic/presentation/screens/constellation_ambient_screen.dart';
import 'package:argonmusic/presentation/widgets/common/quick_style_switcher.dart';
import 'package:argonmusic/presentation/widgets/companion/argonman_companion.dart';
import 'package:argonmusic/presentation/widgets/social/lyric_story_card_dialog.dart';

Widget _wrap(Widget child) {
  final theme = ArgonTheme.resolveTheme(settings: AppSettings());
  return MaterialApp(
    home: ArgonTheme(
      theme: theme,
      child: Scaffold(body: child),
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    AppSettings().resetToDefaults();
  });

  group('v3.8.5 AppSettings & Persistence', () {
    test('blockyUiMode, desktopStageScale, kinetic_echo, smartLyricProviderSwitch, ArgonMan round-trip', () {
      final s = AppSettings();
      expect(s.blockyUiMode, isFalse);
      expect(s.desktopStageScale, closeTo(1.30, 0.001));
      expect(s.smartLyricProviderSwitch, isTrue);
      expect(s.argonManEnabled, isTrue);
      expect(s.hasSeenArgonManGuide('home'), isFalse);

      s.setBlockyUiMode(true);
      s.setDesktopStageScale(1.85);
      s.setConstellationStyle('kinetic_echo');
      s.setSmartLyricProviderSwitch(false);
      s.markArgonManGuideSeen('home');
      s.markArgonManGuideSeen('settings_desktop_widgets');

      expect(s.blockyUiMode, isTrue);
      expect(s.desktopStageScale, closeTo(1.85, 0.001));
      expect(s.constellationStyle, 'kinetic_echo');
      expect(s.smartLyricProviderSwitch, isFalse);
      expect(s.hasSeenArgonManGuide('home'), isTrue);
      expect(s.hasSeenArgonManGuide('settings_desktop_widgets'), isTrue);

      // Clamp guard on scale
      s.setDesktopStageScale(5.0);
      expect(s.desktopStageScale, closeTo(2.20, 0.001));
      s.setDesktopStageScale(0.1);
      expect(s.desktopStageScale, closeTo(0.70, 0.001));

      // Rewind single section vs all
      s.rewindArgonManGuide('settings_desktop_widgets');
      expect(s.hasSeenArgonManGuide('settings_desktop_widgets'), isFalse);
      expect(s.hasSeenArgonManGuide('home'), isTrue);

      final exported = s.toJson();
      s.resetToDefaults();
      expect(s.blockyUiMode, isFalse);
      s.fromJson(exported);
      expect(s.blockyUiMode, isTrue);
      expect(s.constellationStyle, 'kinetic_echo');
      expect(s.hasSeenArgonManGuide('home'), isTrue);
      expect(s.hasSeenArgonManGuide('settings_desktop_widgets'), isFalse);

      s.rewindAllArgonManGuides();
      expect(s.hasSeenArgonManGuide('home'), isFalse);
    });
  });

  group('v3.8.5 Smart Automatic Lyric Provider Switching', () {
    const trackDurationMs = 180000; // 3:00

    final wellSynced = LyricsData(
      trackId: 't1',
      source: 'LRCLIB',
      isSynced: true,
      isWordSynced: true,
      lines: const [
        LyricLine(startMs: 12000, text: 'Because love can burn'),
        LyricLine(startMs: 28000, text: 'Like a cigarette'),
        LyricLine(startMs: 65000, text: 'And leave you with nothing'),
        LyricLine(startMs: 115000, text: 'Midnight neon glow'),
        LyricLine(startMs: 162000, text: 'Fading into morning light'),
      ],
    );

    final delayedOvershooting = LyricsData(
      trackId: 't1',
      source: 'BadProvider',
      isSynced: true,
      lines: const [
        LyricLine(startMs: 72000, text: 'Delayed intro line'),
        LyricLine(startMs: 120000, text: 'Late chorus'),
        LyricLine(startMs: 165000, text: 'Late bridge'),
        LyricLine(startMs: 204000, text: 'Way past song end!'),
      ],
    );

    final equallyBadAlternate = LyricsData(
      trackId: 't1',
      source: 'WorseProvider',
      isSynced: true,
      lines: const [
        LyricLine(startMs: 85000, text: 'Even later'),
        LyricLine(startMs: 150000, text: 'Still delayed'),
        LyricLine(startMs: 215000, text: 'Way past end'),
      ],
    );

    test('scores well-synced lyrics high and delayed lyrics low', () {
      final goodScore = SmartLyricsSyncScorer.score(
        wellSynced,
        trackDurationMs: trackDurationMs,
      );
      final badScore = SmartLyricsSyncScorer.score(
        delayedOvershooting,
        trackDurationMs: trackDurationMs,
      );
      expect(goodScore, greaterThanOrEqualTo(85.0));
      expect(badScore, lessThan(45.0));
    });

    test('auto-switches from delayed provider to well-synced alternate', () {
      final chosen = SmartLyricsSyncScorer.selectBestOrRevert(
        trackDurationMs: trackDurationMs,
        candidates: [delayedOvershooting, wellSynced],
      );
      expect(chosen.source, 'LRCLIB');
    });

    test('reverts back to original provider if no alternate is better', () {
      final chosen = SmartLyricsSyncScorer.selectBestOrRevert(
        trackDurationMs: trackDurationMs,
        candidates: [delayedOvershooting, equallyBadAlternate],
      );
      expect(chosen.source, 'BadProvider');
    });
  });

  group('v3.8.5 ArgonMan Snowman Companion', () {
    testWidgets('guides user through steps, dismisses once seen, and reappears on rewind', (tester) async {
      final s = AppSettings();
      s.setArgonManEnabled(true);
      s.rewindAllArgonManGuides();

      await tester.pumpWidget(_wrap(
        const Stack(
          children: [
            ArgonManGuideOverlay(guideId: 'home', forceShowForTest: true),
          ],
        ),
      ));
      await tester.pump();

      expect(find.byKey(const Key('argonman_guide_card_home')), findsOneWidget);
      expect(find.text("Hey! I'm ArgonMan"), findsOneWidget);

      // Step 1 -> Next -> Step 2 -> Got it!
      await tester.tap(find.byKey(const Key('argonman_primary_btn')));
      await tester.pump();
      expect(find.text("AI DJ & Taste Profile"), findsOneWidget);

      await tester.tap(find.byKey(const Key('argonman_primary_btn')));
      await tester.pump();
      expect(s.hasSeenArgonManGuide('home'), isTrue);
      expect(find.byKey(const Key('argonman_guide_card_home')), findsNothing);

      // Rewind 'home' guide -> reappears immediately
      s.rewindArgonManGuide('home');
      await tester.pump();
      expect(find.byKey(const Key('argonman_guide_card_home')), findsOneWidget);
    });
  });

  group('v3.8.5 Lyric Story Card Studio & Quick Style Switcher', () {
    testWidgets('LyricStoryCardDialog renders ArgonMusic card, lyrics, and share actions', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 860));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final track = Track(
        id: 'lovers_rock',
        title: 'Lovers Rock',
        artistName: 'TV Girl',
        albumName: 'French Exit',
        durationMs: 213000,
        sourceProviderId: 'local',
      );
      final lyrics = LyricsData(
        trackId: 'lovers_rock',
        source: 'LRCLIB',
        isSynced: true,
        lines: const [
          LyricLine(startMs: 1000, text: 'Because love can burn'),
          LyricLine(startMs: 3000, text: 'like a cigarette'),
          LyricLine(startMs: 5000, text: 'And leave you'),
          LyricLine(startMs: 7000, text: 'with nothing'),
        ],
      );

      await tester.pumpWidget(_wrap(
        LyricStoryCardDialog(track: track, lyrics: lyrics),
      ));
      await tester.pump();

      expect(find.text('Argon Lyric Story Studio'), findsOneWidget);
      expect(find.text('Lovers Rock'), findsWidgets);
      expect(find.text('TV Girl'), findsWidgets);
      expect(find.text('ArgonMusic'), findsOneWidget);
      expect(find.text('Insta Story'), findsOneWidget);
      expect(find.text('WhatsApp'), findsOneWidget);
    });

    testWidgets('QuickStyleSwitcherDialog toggles Argon Fluid & Translucent Cover UI', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 860));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final controller = PlayerController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(_wrap(
        QuickStyleSwitcherDialog(controller: controller),
      ));
      await tester.pump();

      expect(find.text('Quick UI & Visuals Hub'), findsOneWidget);
      await tester.tap(find.text('Argon Fluid'));
      await tester.pump();
      expect(AppSettings().fluidUiMode, isTrue);
      expect(AppSettings().blockyUiMode, isTrue);

      await tester.tap(find.text('Translucent Cover UI'));
      await tester.pump();
      expect(AppSettings().translucentCoverArtUiMode, isTrue);
    });

    testWidgets('ConstellationAmbientScreen renders Echo Wave with custom scale cleanly', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final s = AppSettings();
      s.setConstellationStyle('kinetic_echo');
      s.setDesktopStageScale(1.65);

      final controller = PlayerController();
      addTearDown(controller.dispose);
      final track = Track(
        id: 'echo_1',
        title: 'Midnight Echoes',
        artistName: 'Argon Artist',
        albumName: 'Neon Horizons',
        durationMs: 210000,
        sourceProviderId: 'local',
      );
      controller.setLyricsForTesting(
        const LyricsData(
          trackId: 'echo_1',
          source: 'LRCLIB',
          isSynced: true,
          lines: [
            LyricLine(startMs: 1000, text: 'Echoes shimmer across the sky'),
            LyricLine(startMs: 5000, text: 'Dancing in neon soundwaves'),
          ],
        ),
        track: track,
        positionMs: 2500,
      );

      await tester.pumpWidget(_wrap(
        ConstellationAmbientScreen(controller: controller),
      ));
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Echo Wave'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

  });

  group('v3.8.55 Android Kinetic Phone Fit & HD Story Exports', () {
    test('HD story share pixel ratios exceed 1080p on Android phones and cards', () {
      // 300x300 Lyric Story Card 1:1 -> >= 1600x1600 crisp PNG
      final sqRatio = LyricStoryCardDialog.computeSharePixelRatio(const Size(300, 300));
      expect(300 * sqRatio, greaterThanOrEqualTo(1600));

      // 240x426 Lyric Story Card 9:16 -> >= 1400x2500 crisp Story PNG
      final storyRatio = LyricStoryCardDialog.computeSharePixelRatio(const Size(240, 426));
      expect(240 * storyRatio, greaterThanOrEqualTo(1400));
    });

    testWidgets('All 4 Kinetic & Constellation modes + Lock Card fit narrow Android phones without overflow',
        (tester) async {
      final controller = PlayerController();
      addTearDown(controller.dispose);
      const track = Track(
        id: 'mob_kin_1',
        title: 'Lovers Rock (Midnight Extended Version)',
        artistName: 'TV Girl & Friends',
        albumName: 'French Exit',
        durationMs: 213000,
        sourceProviderId: 'local',
      );
      controller.setLyricsForTesting(
        const LyricsData(
          trackId: 'mob_kin_1',
          source: 'LRCLIB',
          isSynced: true,
          lines: [
            LyricLine(startMs: 500, text: 'Because love can burn like a cigarette'),
            LyricLine(startMs: 3500, text: 'And leave you standing with nothing tonight'),
          ],
        ),
        track: track,
        positionMs: 1400,
      );

      for (final phoneSize in const [Size(360, 640), Size(390, 844), Size(412, 915)]) {
        await tester.binding.setSurfaceSize(phoneSize);
        for (final style in AppSettings.allowedConstellationStyles) {
          AppSettings().setConstellationStyle(style);
          AppSettings().setDesktopStageScale(1.60);
          await tester.pumpWidget(_wrap(
            ConstellationAmbientScreen(
              controller: controller,
              autoFullscreenOnDesktop: false,
            ),
          ));
          await tester.pump(const Duration(milliseconds: 60));
          expect(find.byKey(const Key('constellation_hud_bar')), findsOneWidget);
          expect(tester.takeException(), isNull);
        }
      }

      // Also test Lock Card mode on smallest 360x640 phone
      await tester.binding.setSurfaceSize(const Size(360, 640));
      controller.setLyricsForTesting(
        const LyricsData(trackId: 'mob_kin_1', source: 'None', isSynced: false, lines: []),
        track: track,
      );
      await tester.pumpWidget(_wrap(
        ConstellationAmbientScreen(
          controller: controller,
          autoFullscreenOnDesktop: false,
        ),
      ));
      await tester.pump(const Duration(milliseconds: 60));
      expect(find.byKey(const ValueKey('lock_card_view')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.binding.setSurfaceSize(null);
    });
  });

  group('v3.8.56 Cover/Tribute Audio Hijack Prevention (Lovers Rock — TV Girl)', () {
    test('TrackMatcher rejects covers, tributes, lullabies, sped-up & mismatched primary artists', () {
      const target = Track(
        id: 'yt_lovers_rock',
        title: 'Lovers Rock',
        artistName: 'TV Girl',
        albumName: 'French Exit',
        durationMs: 213000,
        sourceProviderId: 'youtube',
      );

      // Cover by eyeroze; Melodyz Town that had TV Girl in songwriter credits
      const coverByOther = Track(
        id: 'utSKa4Ep',
        title: 'Lovers Rock',
        artistName: 'eyeroze, Melodyz Town',
        albumName: 'Lovers Rock',
        durationMs: 204000,
        sourceProviderId: 'jiosaavn_hq',
      );
      expect(TrackMatcher.isMatch(target, coverByOther), isFalse);
      expect(TrackMatcher.matchesPrimaryArtist('TV Girl', ['eyeroze', 'Melodyz Town']), isFalse);
      expect(TrackMatcher.matchesPrimaryArtist('TV Girl', ['TV Girl']), isTrue);

      // String Quartet tribute album ("MSQ Performs TV Girl")
      const msqTribute = Track(
        id: '0iXclIdM',
        title: 'Lovers Rock',
        artistName: 'TV Girl', // Even if mis-tagged with artist name!
        albumName: 'MSQ Performs TV Girl',
        durationMs: 213000,
        sourceProviderId: 'jiosaavn_hq',
      );
      expect(TrackMatcher.isMatch(target, msqTribute), isFalse);

      // Sped up / Nightcore / Electric Guitar / Cover title markers
      const spedUp = Track(
        id: 'sped1',
        title: 'Lovers Rock (Sped Up)',
        artistName: 'TV Girl',
        albumName: 'Lovers Rock',
        durationMs: 213000,
        sourceProviderId: 'jiosaavn_hq',
      );
      const coverTitle = Track(
        id: 'cov1',
        title: 'Lovers Rock (Cover)',
        artistName: 'TV Girl',
        albumName: 'Lovers Rock',
        durationMs: 213000,
        sourceProviderId: 'jiosaavn_hq',
      );
      expect(TrackMatcher.isMatch(target, spedUp), isFalse);
      expect(TrackMatcher.isMatch(target, coverTitle), isFalse);
    });

    test('JioSaavnAudioResolver strictly rejects cover whose only TV Girl match is songwriter credits', () async {
      JioSaavnAudioResolver.clearCache();
      final mockClient = MockClient((req) async {
        final payload = {
          'results': [
            {
              'id': '0iXclIdM',
              'title': 'Lovers Rock',
              'subtitle': 'Midnite String Quartet',
              'more_info': {
                'album': 'MSQ Performs TV Girl',
                'duration': '201',
                '320kbps': 'true',
                'encrypted_media_url': 'fakeEncryptedUrl',
                'artistMap': {
                  'primary_artists': [{'name': 'Midnite String Quartet'}],
                  'featured_artists': [],
                  'artists': [
                    {'name': 'Midnite String Quartet'},
                    {'name': 'TV Girl'},
                  ],
                },
              },
            },
            {
              'id': 'utSKa4Ep',
              'title': 'Lovers Rock',
              'subtitle': 'eyeroze, Melodyz Town',
              'more_info': {
                'album': 'Lovers Rock',
                'duration': '204',
                '320kbps': 'true',
                'encrypted_media_url': 'fakeEncryptedUrl',
                'artistMap': {
                  'primary_artists': [
                    {'name': 'eyeroze'},
                    {'name': 'Melodyz Town'},
                  ],
                  'featured_artists': [],
                  'artists': [
                    {'name': 'TV Girl'},
                    {'name': 'eyeroze'},
                    {'name': 'Melodyz Town'},
                  ],
                },
              },
            },
          ],
        };
        return http.Response(jsonEncode(payload), 200);
      });

      final resolver = JioSaavnAudioResolver(client: mockClient);
      const target = Track(
        id: 'yt_lovers_rock_real',
        title: 'Lovers Rock',
        artistName: 'TV Girl',
        albumName: 'French Exit',
        durationMs: 213000,
        sourceProviderId: 'youtube',
      );

      final result = await resolver.resolveHighQualityStream(target);
      expect(result, isNull); // Must reject covers & fall through to original YouTube Music stream!
    });
  });
}
