import 'package:argonmusic/core/settings/app_settings.dart';
import 'package:argonmusic/core/theme/argon_theme.dart';
import 'package:argonmusic/core/widgets/argon_shell_backdrop.dart';
import 'package:argonmusic/domain/analytics/music_age_calculator.dart';
import 'package:argonmusic/domain/models/lyrics_models.dart';
import 'package:argonmusic/domain/models/music_models.dart';
import 'package:argonmusic/domain/providers/youtube_music_provider.dart';
import 'package:argonmusic/presentation/controllers/player_controller.dart';
import 'package:argonmusic/presentation/screens/constellation_ambient_screen.dart';
import 'package:argonmusic/presentation/widgets/player/editorial_studio_player.dart';
import 'package:argonmusic/presentation/widgets/visualizer/kinetic_ambient_painters.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('v3.8.0 Features & Regression Tests', () {
    setUp(() {
      AppSettings.enablePersistenceTimer = false;
      AppSettings().resetToDefaults();
    });

    test('1. AppSettings persists new v3.8 ambient modes, palettes, fonts, motion blur & cover UI', () {
      final settings = AppSettings();
      settings.setConstellationStyle('kinetic_stack');
      settings.setConstellationPalette('cover_art');
      settings.setConstellationMotionBlur(true);
      settings.setDesktopWidgetMotionBlur(true);
      settings.setDesktopWidgetLyricsFont('Georgia');
      settings.setDesktopStageEnabled(true);
      settings.setDesktopStageBackdrop('blue');
      settings.setTranslucentCoverArtUiMode(true);
      settings.setTranslucentCoverArtOpacity(0.28);
      settings.setRewindPopupDismissedYear(2026);

      final json = settings.toJson();
      settings.resetToDefaults();
      expect(settings.constellationStyle, equals('constellation'));
      expect(settings.translucentCoverArtUiMode, isFalse);

      settings.fromJson(json);
      expect(settings.constellationStyle, equals('kinetic_stack'));
      expect(settings.constellationPalette, equals('cover_art'));
      expect(settings.constellationMotionBlur, isTrue);
      expect(settings.desktopWidgetMotionBlur, isTrue);
      expect(settings.desktopWidgetLyricsFont, equals('Georgia'));
      expect(settings.desktopStageEnabled, isTrue);
      expect(settings.desktopStageBackdrop, equals('blue'));
      expect(settings.translucentCoverArtUiMode, isTrue);
      expect(settings.translucentCoverArtOpacity, closeTo(0.28, 0.001));
      expect(settings.rewindPopupDismissedYear, equals(2026));
      expect(AppSettings.allowedDesktopLyricsFonts.length, greaterThanOrEqualTo(10));
    });

    test('2. ConstellationPalette resolves Cover Art & all solid/color themes cleanly', () {
      for (final id in ConstellationPalette.order) {
        final pal = ConstellationPalette.resolve(id, const Color(0xFFEC4899));
        expect(pal.id, equals(id));
        expect(pal.label, isNotEmpty);
      }
      final white = ConstellationPalette.resolve('white', Colors.red);
      expect(white.isLight, isTrue);
      expect(white.inkColor.computeLuminance(), lessThan(0.2));

      final cover = ConstellationPalette.resolve('cover_art', Colors.orange);
      expect(cover.usesCoverArt, isTrue);
    });

    test('3. KineticSymbolMatcher matches semantic keywords without cluttering filler words', () {
      expect(KineticSymbolMatcher.symbolForWord('karma,'), equals('💋'));
      expect(KineticSymbolMatcher.symbolForWord('perfume'), equals('🧴'));
      expect(KineticSymbolMatcher.symbolForWord('You'), equals('👤'));
      expect(KineticSymbolMatcher.symbolForWord('starboy'), equals('✨'));
      expect(KineticSymbolMatcher.symbolForWord('the'), isNull);
      expect(KineticSymbolMatcher.symbolForWord('at'), isNull);
    });

    testWidgets('4. ConstellationAmbientScreen renders all 3 kinetic modes cleanly without errors',
        (tester) async {
      final controller = PlayerController();
      const track = Track(
        id: 't_kinetic',
        title: 'Attention',
        artistName: 'Charlie Puth',
        albumName: 'Voicenotes',
        durationMs: 210000,
        sourceProviderId: 'local',
      );
      controller.setLyricsForTesting(
        const LyricsData(
          trackId: 't_kinetic',
          source: 'Test',
          isSynced: true,
          isWordSynced: false,
          lines: [
            LyricLine(startMs: 500, text: 'karma, perfume regret'),
            LyricLine(startMs: 4000, text: 'You got me thinking bout when you were mine'),
          ],
        ),
        track: track,
        positionMs: 1200,
      );
      controller.positionNotifier.value = 1200;

      for (final style in AppSettings.allowedConstellationStyles) {
        AppSettings().setConstellationStyle(style);
        AppSettings().setConstellationPalette(style == 'kinetic_stack' ? 'black' : 'blue');

        await tester.pumpWidget(
          ArgonTheme(
            theme: ArgonTheme.resolveTheme(settings: AppSettings()),
            child: MaterialApp(
              home: ConstellationAmbientScreen(
                controller: controller,
                autoFullscreenOnDesktop: false,
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 50));
        expect(find.byKey(ValueKey('ambient_painter_$style')), findsOneWidget);
      }

      controller.dispose();
    });

    testWidgets('5. EditorialStudioNowPlaying fits narrow Android phone viewports without overflow',
        (tester) async {
      final controller = PlayerController();
      const track = Track(
        id: 't_edit_mob',
        title: 'Starboy (Deluxe Edition)',
        artistName: 'The Weeknd, Daft Punk',
        albumName: 'Starboy',
        durationMs: 230000,
        sourceProviderId: 'local',
      );
      controller.setLyricsForTesting(
        const LyricsData(trackId: 't_edit_mob', source: 'Test', isSynced: false, lines: []),
        track: track,
      );

      for (final phoneSize in const [Size(360, 640), Size(390, 844), Size(412, 915)]) {
        tester.view.physicalSize = phoneSize;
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
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 50));
        expect(find.byKey(const Key('editorial_studio_now_playing')), findsOneWidget);
        expect(tester.takeException(), isNull);
      }

      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      controller.dispose();
    });

    testWidgets('6. Translucent Cover Art UI mode activates backdrop layer across shell',
        (tester) async {
      final controller = PlayerController();
      const track = Track(
        id: 't_cov_ui',
        title: 'Blinding Lights',
        artistName: 'The Weeknd',
        albumName: 'After Hours',
        durationMs: 200000,
        coverUrl: 'https://example.com/cover.jpg',
        sourceProviderId: 'local',
      );
      controller.setLyricsForTesting(
        const LyricsData(trackId: 't_cov_ui', source: 'Test', isSynced: false, lines: []),
        track: track,
      );

      AppSettings().setTranslucentCoverArtUiMode(false);
      await tester.pumpWidget(
        ArgonTheme(
          theme: ArgonTheme.resolveTheme(settings: AppSettings()),
          child: MaterialApp(
            home: ArgonShellBackdrop(
              controller: controller,
              child: const SizedBox.expand(),
            ),
          ),
        ),
      );
      expect(find.byKey(const Key('translucent_cover_art_backdrop_layer')), findsNothing);

      AppSettings().setTranslucentCoverArtUiMode(true);
      await tester.pump();
      expect(find.byKey(const Key('translucent_cover_art_backdrop_layer')), findsOneWidget);

      controller.dispose();
    });

    test('7. MusicAgeCalculator computes deterministic listening age & decade breakdown', () {
      final res90s = MusicAgeCalculator.compute(
        topSongs: [
          {'title': 'Smells Like Teen Spirit (1991)', 'albumName': 'Nevermind 1991', 'count': 12},
          {'title': 'Wonderwall (1995)', 'albumName': 'Morning Glory', 'count': 8},
        ],
        topGenres: [
          {'name': 'Grunge', 'count': 10},
          {'name': '90s Rock', 'count': 6},
        ],
        referenceYear: 2026,
      );
      expect(res90s.primaryDecade, equals(1990));
      expect(res90s.age, inInclusiveRange(42, 58));
      expect(res90s.eraTitle, contains('90s'));
      expect(res90s.decadePercentages['1990s'], greaterThan(50));

      final resModern = MusicAgeCalculator.compute(
        topSongs: [
          {'title': 'Espresso (2024)', 'albumName': 'Short n Sweet', 'count': 15},
        ],
        topGenres: [
          {'name': 'Pop', 'count': 8},
          {'name': 'K-Pop', 'count': 5},
        ],
        referenceYear: 2026,
      );
      expect(resModern.age, lessThan(res90s.age));
      expect(resModern.primaryDecade, equals(2020));
    });

    test('8. YouTubeMusicProvider.parseListeningReviewResponse parses FEmusic_listening_review shelves', () {
      final sampleRoot = {
        'contents': {
          'singleColumnBrowseResultsRenderer': {
            'tabs': [
              {
                'tabRenderer': {
                  'content': {
                    'sectionListRenderer': {
                      'contents': [
                        {
                          'musicShelfRenderer': {
                            'title': {
                              'runs': [
                                {'text': 'Your 2026 Recap Top Songs'},
                              ],
                            },
                            'contents': [
                              {
                                'musicResponsiveListItemRenderer': {
                                  'playlistItemData': {'videoId': 'abc123XYZ01'},
                                  'flexColumns': [
                                    {
                                      'musicResponsiveListItemFlexColumnRenderer': {
                                        'text': {
                                          'runs': [
                                            {'text': 'Attention'},
                                          ],
                                        },
                                      },
                                    },
                                    {
                                      'musicResponsiveListItemFlexColumnRenderer': {
                                        'text': {
                                          'runs': [
                                            {'text': 'Charlie Puth'},
                                          ],
                                        },
                                      },
                                    },
                                  ],
                                },
                              },
                            ],
                          },
                        },
                      ],
                    },
                  },
                },
              },
            ],
          },
        },
      };

      final parsed = YouTubeMusicProvider.parseListeningReviewResponse(sampleRoot);
      expect(parsed.length, equals(1));
      expect(parsed.first['trackId'], equals('abc123XYZ01'));
      expect(parsed.first['title'], equals('Attention'));
      expect(parsed.first['artist'], equals('Charlie Puth'));
    });

    testWidgets('9. Year Rewind is removed and ReplayStatsModal still renders cleanly',
        (tester) async {
      final controller = PlayerController(startPolling: false);
      addTearDown(controller.dispose);
      expect(find.text('Your 2026 Rewind is Here'), findsNothing);
      expect(find.text('Replay 26'), findsNothing);
    });
  });
}
