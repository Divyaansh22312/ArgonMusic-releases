import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:argonmusic/core/settings/app_settings.dart';
import 'package:argonmusic/core/theme/argon_theme.dart';
import 'package:argonmusic/core/theme/collection_palette.dart';
import 'package:argonmusic/core/widgets/argon_artwork.dart';
import 'package:argonmusic/core/widgets/argon_liquid_glass.dart';
import 'package:argonmusic/domain/models/lyrics_models.dart';
import 'package:argonmusic/domain/models/music_models.dart';
import 'package:argonmusic/domain/providers/lossless_module_service.dart';
import 'package:argonmusic/presentation/controllers/player_controller.dart';
import 'package:argonmusic/presentation/tv/tv_focus_widgets.dart';
import 'package:argonmusic/presentation/tv/tv_now_playing_stage.dart';
import 'package:argonmusic/presentation/tv/tv_settings_view.dart';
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
    LosslessModuleService.instance.clearCache();
  });

  group('v3.9.0 Monochrome Lossless Manifest Addon', () {
    test('normalizes /manifest.json URLs and pre-registers Internet Archive Open FLAC', () {
      expect(
        LosslessModuleService.normalizeBaseUrl(
          'https://2vjo4u33in.apps.bot-hosting.cloud/manifest.json',
        ),
        'https://2vjo4u33in.apps.bot-hosting.cloud',
      );
      expect(
        LosslessModuleService.instance.modules
            .any((m) => m.id == 'archive_org_flac'),
        isTrue,
      );
    });

    test('installFromManifestUrl fetches metadata and resolves Monochrome FLAC streamURL', () async {
      final mockClient = MockClient((req) async {
        if (req.url.path.endsWith('/manifest.json')) {
          return http.Response(
            jsonEncode({
              'id': 'org.monochrome.test',
              'version': '1.1.0',
              'name': 'Monochrome Test',
              'description': 'Lossless FLAC addon',
            }),
            200,
          );
        }
        if (req.url.path.endsWith('/search')) {
          return http.Response(
            jsonEncode({
              'tracks': [
                {
                  'id': '154014286732070912',
                  'title': 'Blinding Lights',
                  'artist': 'The Weeknd',
                  'album': 'After Hours',
                  'duration': 200.04,
                  'format': 'flac',
                  'audioQuality': 'LOSSLESS',
                  'streamURL': 'https://tracks.monochrome.st/track/154014286732070912',
                }
              ]
            }),
            200,
          );
        }
        return http.Response('not found', 404);
      });

      final svc = LosslessModuleService.instance;
      svc.setHttpClientForTesting(mockClient);

      final installed = await svc.installFromManifestUrl(
        'https://mono-test.example.cloud/manifest.json',
      );
      expect(installed, isNotNull);
      expect(installed!.baseUrl, 'https://mono-test.example.cloud');
      expect(installed.name, contains('Monochrome Test'));

      const target = Track(
        id: 'yt_blinding',
        title: 'Blinding Lights',
        artistName: 'The Weeknd',
        albumName: 'After Hours',
        durationMs: 200040,
        sourceProviderId: 'youtube',
      );
      final resolved = await svc.resolveLosslessStream(target);
      expect(resolved, isNotNull);
      expect(resolved!.isLossless, isTrue);
      expect(resolved.codec, 'flac');
      expect(resolved.url, 'https://tracks.monochrome.st/track/154014286732070912');

      svc.removeModule(installed.id);
    });
  });

  group('v3.9.0 Argon Fluid UI & Dynamic Cover Artwork', () {
    test('ArtworkUtils produces aspect-safe high-res URLs and YouTube fallback chain', () {
      final bannerUrl = ArtworkUtils.getHighResUrl(
        'https://lh3.googleusercontent.com/abc=w226-h226-l90-rj',
        targetSize: 1200,
        preserveAspect: true,
      );
      expect(bannerUrl, contains('=w1200-l90-rj'));

      final chain = ArtworkUtils.getFallbackUrlChain(
        'https://i.ytimg.com/vi/4NRXx6U8ABQ/maxresdefault.jpg',
      );
      expect(chain.length, 4);
      expect(chain[0], endsWith('maxresdefault.jpg'));
      expect(chain[1], endsWith('sddefault.jpg'));
      expect(chain[2], endsWith('hqdefault.jpg'));
      expect(chain[3], endsWith('mqdefault.jpg'));
    });

    test('CollectionPalette derives dynamic palette directly from real artwork tint', () {
      final theme = ArgonTheme.resolveTheme(settings: AppSettings());
      final pal = CollectionPalette.resolve(
        key: 'Nurture|Porter Robinson',
        theme: theme,
        artworkTint: const Color(0xFF4CAF50),
      );
      expect(pal.heroTop, isNotNull);
      expect(pal.background, isNotNull);
    });

    testWidgets('ArgonLiquidGlassSurface renders Argon Fluid surface when enabled', (tester) async {
      AppSettings().setFluidUiMode(true);
      await tester.pumpWidget(_wrap(
        const ArgonLiquidGlassSurface(
          child: Text('Fluid Card'),
        ),
      ));
      await tester.pump();
      expect(find.byKey(const Key('argon_fluid_surface')), findsOneWidget);
      expect(find.text('Fluid Card'), findsOneWidget);
    });
  });

  group('v3.9.0 Lyric Card PNG Save & Android TV Parity', () {
    testWidgets('LyricStoryCardDialog exposes Save PNG button cleanly', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 860));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      const track = Track(
        id: 't_png',
        title: 'Blinding Lights',
        artistName: 'The Weeknd',
        albumName: 'After Hours',
        durationMs: 200000,
        sourceProviderId: 'local',
      );
      const lyrics = LyricsData(
        trackId: 't_png',
        source: 'LRCLIB',
        isSynced: true,
        lines: [
          LyricLine(startMs: 1000, text: 'I said ooh, I am blinded by the lights'),
        ],
      );
      await tester.pumpWidget(_wrap(
        const LyricStoryCardDialog(track: track, lyrics: lyrics),
      ));
      await tester.pump();
      expect(find.byKey(const Key('share_card_save_png_btn')), findsOneWidget);
    });

    testWidgets('TvSettingsView renders Interface Mode, Lossless Addons, EQ, Audio Lab & Sleep Timer', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1920, 1080));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final controller = PlayerController(startPolling: false);
      addTearDown(controller.dispose);
      final theme = ArgonTheme.resolveTheme(settings: AppSettings());
      final metrics = TvMetrics.fromSize(const Size(1920, 1080));

      await tester.pumpWidget(_wrap(
        TvSettingsView(theme: theme, metrics: metrics, controller: controller),
      ));
      await tester.pump();

      expect(find.text('Pluggable Lossless Addons'), findsOneWidget);
      expect(find.text('Interface Mode'), findsOneWidget);
      expect(find.text('Sleep Timer'), findsOneWidget);
      expect(find.text('Open Audio Lab & Profiles'), findsOneWidget);
      expect(find.text('Year Rewind (Replay)'), findsNothing);
    });

    testWidgets('TvNowPlayingStage exposes Fullscreen Lyrics, Ambient, Smart Radio, Sleep Timer & Video (no Signal Path)', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1920, 1080));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final controller = PlayerController(startPolling: false);
      addTearDown(controller.dispose);
      const track = Track(
        id: 'tv_t1',
        title: 'Nurture',
        artistName: 'Porter Robinson',
        albumName: 'Nurture',
        durationMs: 210000,
        sourceProviderId: 'local',
      );
      controller.setLyricsForTesting(
        const LyricsData(trackId: 'tv_t1', source: 'LRCLIB', isSynced: false, lines: []),
        track: track,
      );
      final theme = ArgonTheme.resolveTheme(settings: AppSettings());
      final metrics = TvMetrics.fromSize(const Size(1920, 1080));

      await tester.pumpWidget(_wrap(
        TvNowPlayingStage(
          theme: theme,
          metrics: metrics,
          controller: controller,
          hasMusicVideo: true,
          onOpenMusicVideo: () {},
          onOpenAmbient: () {},
        ),
      ));
      await tester.pump();

      expect(find.text('Fullscreen Lyrics'), findsOneWidget);
      expect(find.text('Ambient'), findsOneWidget);
      expect(find.text('Smart Radio'), findsOneWidget);
      expect(find.text('Sleep Timer'), findsOneWidget);
      expect(find.text('Signal Path'), findsNothing);
      expect(find.text('Video'), findsOneWidget);
    });
  });
}
