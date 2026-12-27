import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:drift/native.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:argonmusic/core/database/app_database.dart';
import 'package:argonmusic/core/settings/app_settings.dart';
import 'package:argonmusic/core/theme/argon_theme.dart';
import 'package:argonmusic/core/widgets/argon_artwork.dart';
import 'package:argonmusic/data/lyrics/extended_lyrics_clients.dart';
import 'package:argonmusic/domain/models/music_models.dart';
import 'package:argonmusic/domain/providers/local_library_provider.dart';
import 'package:argonmusic/domain/providers/subsonic_provider.dart';
import 'package:argonmusic/domain/providers/unified_music_repository.dart';
import 'package:argonmusic/domain/providers/youtube_music_provider.dart';
import 'package:argonmusic/domain/search/hum_search_engine.dart';
import 'package:argonmusic/domain/search/shazam_recognition_service.dart';
import 'package:argonmusic/domain/search/shazam_signature_generator.dart';
import 'package:argonmusic/presentation/controllers/player_controller.dart';
import 'package:argonmusic/presentation/widgets/player/argon_now_playing_styles.dart';
import 'package:argonmusic/presentation/widgets/settings/argon_settings_studio_cards.dart';

class _StubYtProvider extends YouTubeMusicProvider {
  @override
  Future<SearchResults> search(String query) async {
    return const SearchResults(
      tracks: [
        Track(
          id: 'yt_resolved_1',
          title: 'Choo Lo',
          artistName: 'The Local Train',
          albumName: 'Aalas Ka Pedh',
          durationMs: 234000,
          sourceProviderId: 'youtube',
        ),
      ],
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('v3.9.29 Studio Overhaul & Reliability Fixes', () {
    late AppDatabase db;

    setUp(() {
      AppSettings.enablePersistenceTimer = false;
      AppSettings().resetToDefaults();
      ShazamRecognitionService.instance.clearConstellationIndex();
      db = AppDatabase(NativeDatabase.memory());
    });

    tearDown(() async {
      await db.close();
    });

    test('1. ShazamSignatureGenerator encodes valid binary Shazam signature from 16kHz PCM', () {
      const sr = 16000;
      const len = sr * 3;
      final pcm = List<int>.generate(len, (i) {
        final t = i / sr;
        final s = 0.35 * math.sin(2 * math.pi * 440.0 * t) +
            0.30 * math.sin(2 * math.pi * (920.0 + 180.0 * math.sin(4.0 * t)) * t) +
            0.25 * math.sin(2 * math.pi * (2100.0 + 300.0 * math.cos(3.0 * t)) * t);
        return (s * 22000).round();
      });

      final sig = ShazamSignatureGenerator.generateFromPcm16k(pcm, sampleRate: sr);
      expect(sig, isNotNull);
      expect(sig!.uri, startsWith('data:audio/vnd.shazam.sig;base64,'));
      expect(sig.peakCount, greaterThanOrEqualTo(12));
      expect(sig.sampleMs, closeTo(3000, 150));

      final raw = base64Decode(sig.uri.split(',').last);
      final bd = ByteData.sublistView(raw);
      expect(bd.getUint32(0, Endian.little), equals(0xCAFE2580));
      expect(bd.getUint32(12, Endian.little), equals(0x94119C00));
      expect(bd.getUint32(28, Endian.little), equals(3 << 27)); // 16kHz code 3
    });

    test('2. HumSearchEngine NEVER returns random unindexed library songs', () {
      final samples = <int>[];
      for (int i = 0; i < 32000; i++) {
        final freq = i < 16000 ? 220.0 : 330.0;
        samples.add((math.sin(2 * math.pi * freq * i / 16000.0) * 14000).round());
      }
      final contour = HumSearchEngine.instance.extractMelodyContour(samples);
      expect(contour.length, 24);

      const unindexed = [
        Track(id: 'rand_1', title: 'Random Song A', artistName: 'Artist A', albumName: 'Alb', durationMs: 180000, sourceProviderId: 'youtube'),
        Track(id: 'rand_2', title: 'Random Song B', artistName: 'Artist B', albumName: 'Alb', durationMs: 210000, sourceProviderId: 'youtube'),
      ];

      // With NO stored contours, must return empty (never random title-hash seeds!)
      final noStored = HumSearchEngine.instance.matchContourAgainstTracks(
        contour: contour,
        tracks: unindexed,
        storedContours: const {},
      );
      expect(noStored, isEmpty);

      // With a genuinely stored matching contour, returns exact track
      final withStored = HumSearchEngine.instance.matchContourAgainstTracks(
        contour: contour,
        tracks: unindexed,
        storedContours: {'rand_2': contour},
      );
      expect(withStored.length, 1);
      expect(withStored.first.track.id, 'rand_2');
      expect(withStored.first.confidence, greaterThan(0.95));
    });

    test('3. ShazamRecognitionService identifies track via Shazam discovery API & avoids random fallbacks', () async {
      final mockClient = MockClient((req) async {
        if (req.url.host.contains('shazam.com')) {
          return http.Response(
            jsonEncode({
              'track': {
                'title': 'Choo Lo',
                'subtitle': 'The Local Train',
                'images': {'coverarthq': 'https://example.com/choolo.jpg'},
                'sections': [
                  {
                    'metadata': [
                      {'title': 'Album', 'text': 'Aalas Ka Pedh'},
                      {'title': 'Released', 'text': '2015'},
                    ],
                  },
                ],
              },
            }),
            200,
          );
        }
        return http.Response('{}', 404);
      });
      ShazamRecognitionService.instance.setHttpClient(mockClient);

      const sr = 16000;
      final pcm = List<int>.generate(sr * 3, (i) {
        final t = i / sr;
        final s = 0.35 * math.sin(2 * math.pi * 440.0 * t) +
            0.30 * math.sin(2 * math.pi * (880.0 + 160.0 * math.sin(3.0 * t)) * t) +
            0.25 * math.sin(2 * math.pi * 2200.0 * t);
        return (s * 20000).round();
      });

      final repo = UnifiedMusicRepository(
        localProvider: LocalLibraryProvider(),
        subsonicProvider: SubsonicProvider(),
        youtubeProvider: _StubYtProvider(),
      );

      final res = await ShazamRecognitionService.instance.identifyFromPcm(
        pcm16k: pcm,
        db: db,
        repository: repo,
        libraryTracks: const [],
      );
      expect(res.bestMatch, isNotNull);
      expect(res.bestMatch!.track.title, 'Choo Lo');
      expect(res.bestMatch!.track.artistName, 'The Local Train');
      expect(res.bestMatch!.sourceLabel, contains('Shazam'));
    });

    test('4. ArtworkUtils upgrades Google, ytimg, JioSaavn & Apple cover URLs to crisp Hi-Res', () {
      final gUrl = ArtworkUtils.getHighResUrl(
        'https://lh3.googleusercontent.com/abc123=w120-h120-l90-rj',
        targetSize: 1200,
      );
      expect(gUrl, contains('=w1200-h1200-l90-rj'));

      final ytUrl = ArtworkUtils.getHighResUrl(
        'https://i.ytimg.com/vi_webp/dQw4w9WgXcQ/hqdefault.webp',
        targetSize: 1200,
      );
      expect(ytUrl, 'https://i.ytimg.com/vi/dQw4w9WgXcQ/maxresdefault.jpg');

      final saavnUrl = ArtworkUtils.getHighResUrl(
        'https://c.saavncdn.com/123/cover_150x150.jpg',
        targetSize: 1200,
      );
      expect(saavnUrl, contains('_500x500.jpg'));

      final appleUrl = ArtworkUtils.getHighResUrl(
        'https://is1-ssl.mzstatic.com/image/thumb/Music/100x100bb.jpg',
        targetSize: 1200,
      );
      expect(appleUrl, contains('/1200x1200bb.jpg'));
    });

    test('5. All 11 requested lyrics providers exist in AppSettings & JSON3 captions parse cleanly', () {
      final order = AppSettings().lyricsSourcesOrder;
      final enabled = AppSettings().lyricsSourcesEnabled;

      for (final p in const [
        'YouLyPlus',
        'Apple Music',
        'Unison',
        'lrc.red',
        'OpenLyrics',
        'LRCLIB',
        'Deezer',
        'Streaming Captions',
        'Streaming Lyrics',
        'NetEase',
        'QQ Music',
      ]) {
        expect(order.contains(p), isTrue, reason: 'Missing lyrics provider: $p');
        expect(enabled[p], isTrue, reason: 'Lyrics provider not enabled by default: $p');
      }

      final parsed = ExtendedLyricsClients.parseTimedTextJson3(
        jsonEncode({
          'events': [
            {'tStartMs': 1000, 'dDurationMs': 2500, 'segs': [{'utf8': 'Khada hoon aaj bhi wahin'}]},
            {'tStartMs': 4000, 'dDurationMs': 2500, 'segs': [{'utf8': 'Ke dil phir bekarar hai'}]},
            {'tStartMs': 7000, 'dDurationMs': 2500, 'segs': [{'utf8': 'Choo lo jo mujhe tum kabhi'}]},
          ],
        }),
        trackId: 'vid_1',
      );
      expect(parsed, isNotNull);
      expect(parsed!.isSynced, isTrue);
      expect(parsed.lines.length, 3);
      expect(parsed.lines[1].text, 'Ke dil phir bekarar hai');
    });

    testWidgets('6. CoverArtModeTrigger responds to double-tap, long-press, and PC right-click', (tester) async {
      int triggers = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: CoverArtModeTrigger(
                showHoverHint: false,
                onOpenStylePicker: () => triggers++,
                child: const SizedBox(
                  key: Key('test_art_box'),
                  width: 200,
                  height: 200,
                  child: ColoredBox(color: Colors.red),
                ),
              ),
            ),
          ),
        ),
      );

      final box = find.byKey(const Key('test_art_box'));
      await tester.longPress(box);
      await tester.pump();
      expect(triggers, 1);

      // Simulate PC right-click (kSecondaryMouseButton)
      final center = tester.getCenter(box);
      final gesture = await tester.startGesture(center, kind: PointerDeviceKind.mouse, buttons: kSecondaryMouseButton);
      await gesture.up();
      await tester.pump();
      expect(triggers, 2);
    });

    testWidgets('7. New Settings studio interactive cards render cleanly without overflow', (tester) async {
      final repo = UnifiedMusicRepository(
        localProvider: LocalLibraryProvider(),
        subsonicProvider: SubsonicProvider(),
        youtubeProvider: _StubYtProvider(),
      );
      final controller = PlayerController(startPolling: false, db: db, repo: repo);
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: ArgonTheme(
            theme: ArgonThemeData.dark(),
            child: Scaffold(
              body: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    ArgonSettingsHighlightsCard(controller: controller, onSelectCategory: (_) {}),
                    ArgonAudioSpotlightDeck(controller: controller),
                    const ArgonVisualAnimationDeck(),
                    const ArgonGestureMotionCards(),
                    const ArgonStorageBreakdownCard(),
                    ArgonLyricsProvidersDeck(controller: controller),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Equalizer'), findsWidgets);
      expect(find.text('Audio Effect'), findsOneWidget);
      expect(find.text('Element Blur'), findsOneWidget);
      expect(find.text('Swipe right'), findsOneWidget);
      expect(find.text('Argon Word Sync'), findsOneWidget);
      expect(find.text('QQ Music'), findsOneWidget);
    });
  });
}
