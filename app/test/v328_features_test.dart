import 'dart:convert';
import 'dart:math' as math;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:argonmusic/core/database/app_database.dart';
import 'package:argonmusic/core/settings/app_settings.dart';
import 'package:argonmusic/core/widgets/argon_motion_widgets.dart';
import 'package:argonmusic/core/widgets/glass_container.dart';
import 'package:argonmusic/presentation/widgets/audio_engine/animated_artwork_widget.dart';
import 'package:argonmusic/domain/audio_engine/canvas_providers.dart';
import 'package:argonmusic/domain/models/lyrics_models.dart';
import 'package:argonmusic/domain/models/music_models.dart';
import 'package:argonmusic/domain/models/quality_tier.dart';
import 'package:argonmusic/domain/providers/local_library_provider.dart';
import 'package:argonmusic/domain/providers/lossless_module_service.dart';
import 'package:argonmusic/domain/providers/subsonic_provider.dart';
import 'package:argonmusic/domain/providers/unified_music_repository.dart';
import 'package:argonmusic/domain/providers/youtube_music_provider.dart';
import 'package:argonmusic/domain/recommendations/candidate_generator.dart';
import 'package:argonmusic/domain/recommendations/mmr_diversifier.dart';
import 'package:argonmusic/domain/recommendations/personalized_mix_service.dart';
import 'package:argonmusic/domain/recommendations/recommendation_models.dart';
import 'package:argonmusic/domain/recommendations/recommendation_ranker.dart';
import 'package:argonmusic/domain/search/shazam_recognition_service.dart';
import 'package:argonmusic/presentation/controllers/player_controller.dart';
import 'package:argonmusic/presentation/screens/fullscreen_now_playing.dart';
import 'package:argonmusic/presentation/widgets/lyrics/karaoke_word_line.dart';
import 'package:argonmusic/presentation/widgets/lyrics/synced_lyrics_view.dart';

class _FakeYtProvider extends YouTubeMusicProvider {
  bool searchCalled = false;

  @override
  bool get isEnabled => true;

  @override
  Future<SearchResults> search(String query) async {
    searchCalled = true;
    return SearchResults(tracks: [
      Track(
        id: 'yt_fb_${query.hashCode}',
        title: '$query Radio Track',
        artistName: query.split(' ').first,
        albumName: 'Radio Mix',
        durationMs: 210000,
        sourceProviderId: 'youtube',
      ),
    ]);
  }

  @override
  Future<AudioStreamSource> getStream(String trackId, AudioQualityTier quality) async {
    return AudioStreamSource(
      url: 'https://yt-fallback.example/$trackId.webm',
      isLocalFile: false,
      codec: 'opus',
      bitrateKbps: 160,
      sampleRate: 48000,
      bitDepth: 32,
      isLossless: false,
    );
  }
}

void main() {
  late AppDatabase db;
  late PlayerController controller;

  setUp(() {
    AppSettings().resetToDefaults();
    AppSettings().setReduceMotion(true);
    AppSettings().setAnimatedCoverArt(false);
    db = AppDatabase(NativeDatabase.memory());
    controller = PlayerController(startPolling: false, db: db);
  });

  tearDown(() async {
    AppSettings().resetToDefaults();
    MotionArtworkResolver.setCommunityItemsForTesting(null);
    MotionArtworkResolver.instance.clearCache();
    ShazamRecognitionService.instance.clearConstellationIndex();
    controller.dispose();
    await db.close();
  });

  testWidgets('FullscreenNowPlaying portrait standard layout renders edge-to-edge without overflow at 360x780',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    const track = Track(
      id: 'std_1',
      title: 'Espresso',
      artistName: 'Sabrina Carpenter',
      albumName: "Short n' Sweet",
      durationMs: 175000,
      sourceProviderId: 'local',
      isLossless: true,
    );
    controller.setLyricsForTesting(
      const LyricsData(
        trackId: 'std_1',
        source: 'LRCLIB',
        isSynced: true,
        lines: [
          LyricLine(text: "Now he's thinkin' 'bout me every night, oh", startMs: 1000, durationMs: 4000),
        ],
      ),
      track: track,
      positionMs: 2000,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: FullscreenNowPlaying(controller: controller, onClose: () {}),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('PLAYING FROM SEARCH'), findsOneWidget);
    expect(find.text('Espresso'), findsOneWidget);
    expect(find.byType(AnimatedArtworkWidget), findsOneWidget);
    expect(tester.getSize(find.byType(AnimatedArtworkWidget)).width, 360.0);
    expect(find.byType(GlassContainer), findsOneWidget);
    expect(find.byType(HoverSeekSlider), findsOneWidget);
    expect(find.byType(MorphingPlayPauseButton), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Toggle to lyrics and back to song cleanly
    await tester.tap(find.text('Lyrics').first);
    await tester.pumpAndSettle();
    expect(find.byType(SyncedLyricsView), findsOneWidget);
    await tester.tap(find.text('Song').first);
    await tester.pumpAndSettle();
    expect(find.byType(AnimatedArtworkWidget), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Minimalist portrait layout renders live lyric preview & am-lyrics SyncedLyricsView cleanly',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    AppSettings().setMinimalistMode(true);
    AppSettings().setMinimalistArtworkFocus(true);

    const track = Track(
      id: 'min_1',
      title: 'Blinding Lights',
      artistName: 'The Weeknd',
      albumName: 'After Hours',
      durationMs: 200000,
      sourceProviderId: 'youtube',
    );
    const lyr = LyricsData(
      trackId: 'min_1',
      source: 'LRCLIB',
      isSynced: true,
      lines: [
        LyricLine(
          text: "I've been on my own for long enough",
          startMs: 500,
          durationMs: 4000,
          words: [
            LyricWord(text: "I've", startMs: 500, durationMs: 500),
            LyricWord(text: 'been', startMs: 1000, durationMs: 500),
          ],
        ),
      ],
    );
    controller.setLyricsForTesting(lyr, track: track, positionMs: 1100);

    await tester.pumpWidget(
      MaterialApp(
        home: FullscreenNowPlaying(controller: controller, onClose: () {}),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text("I've been on my own for long enough"), findsOneWidget);
    expect(find.byKey(const Key('minimalist_lyric_preview')), findsOneWidget);

    await tester.tap(find.byKey(const Key('minimalist_lyric_preview')));
    await tester.pumpAndSettle();
    expect(find.byType(SyncedLyricsView), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('KaraokeWordLine renders expressiveLift mode smoothly', (WidgetTester tester) async {
    AppSettings().setReduceMotion(false);
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: KaraokeWordLine(
            words: [
              LyricWord(text: 'Hello', startMs: 1000, durationMs: 500),
              LyricWord(text: 'World', startMs: 1500, durationMs: 500),
            ],
            currentPositionMs: 1250,
            baseStyle: TextStyle(fontSize: 22, color: Colors.white54),
            activeStyle: TextStyle(fontSize: 22, color: Colors.white),
            expressiveLift: true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Hello'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('MotionArtworkResolver resolves vertical Spotify Canvas loops', () async {
    MotionArtworkResolver.setCommunityItemsForTesting([
      {
        'song': 'Blinding Lights',
        'artist': 'The Weeknd',
        'canvasUrl': 'https://canvaz.scdn.co/upload/artist/sample/video/abc.mp4',
      },
    ]);

    final res = await MotionArtworkResolver.instance.resolve(
      title: 'Blinding Lights (Official Audio)',
      artist: 'The Weeknd',
    );
    expect(res, isNotNull);
    expect(res!.providerName, 'Motion Artwork');
    expect(res.isVertical, isTrue);
    expect(res.videoUrl, contains('canvaz.scdn.co'));
  });

  test('AppSettings persists 8D Audio state and clamps orbit speed', () {
    final s = AppSettings();
    s.setEightDAudio(true);
    s.setEightDAudioSpeedHz(0.25);
    expect(s.eightDAudio, isTrue);
    expect(s.eightDAudioSpeedHz, closeTo(0.25, 0.001));

    s.setEightDAudioSpeedHz(5.0);
    expect(s.eightDAudioSpeedHz, closeTo(1.0, 0.001));

    final json = s.toJson();
    expect(json['eightDAudio'], isTrue);
    expect(json['eightDAudioSpeedHz'], closeTo(1.0, 0.001));
  });

  test('LosslessModuleService resolves matching FLAC module and falls back to YouTube on miss', () async {
    final svc = LosslessModuleService.instance;
    svc.clearCache();
    svc.setHttpClientForTesting(
      MockClient((req) async {
        if (req.url.host == 'lossless.test' && req.url.path == '/search') {
          return http.Response(
            jsonEncode([
              {
                'id': 'mod_flac_1',
                'title': 'Midnight City',
                'artist': 'M83',
                'durationMs': 243000,
                'codec': 'flac',
                'sampleRateHz': 96000,
                'bitDepth': 24,
                'bitrateKbps': 2800,
                'isLossless': true,
                'streamUrl': 'https://cdn.lossless.test/midnight.flac',
              }
            ]),
            200,
          );
        }
        return http.Response('[]', 200);
      }),
    );

    // Replace modules list with clean test custom module
    svc.loadFromJsonList([
      {
        'id': 'custom_test',
        'name': 'Argon Test Node',
        'baseUrl': 'https://lossless.test',
        'enabled': true,
        'isOpenArchive': false,
      }
    ]);

    final fakeYt = _FakeYtProvider();
    final repo = UnifiedMusicRepository(
      localProvider: LocalLibraryProvider(),
      subsonicProvider: SubsonicProvider(),
      youtubeProvider: fakeYt,
    );

    const hitTrack = Track(
      id: 'yt_1',
      title: 'Midnight City',
      artistName: 'M83',
      albumName: "Hurry Up, We're Dreaming",
      durationMs: 243500,
      sourceProviderId: 'youtube',
    );
    final losslessStream = await repo.resolveStream(hitTrack, AudioQualityTier.lossless);
    expect(losslessStream, isNotNull);
    expect(losslessStream.isLossless, isTrue);
    expect(losslessStream.codec, 'flac');
    expect(losslessStream.url, 'https://cdn.lossless.test/midnight.flac');

    const missTrack = Track(
      id: 'yt_miss_99',
      title: 'Unmatched Obscure Track',
      artistName: 'Unknown Band',
      albumName: 'Live',
      durationMs: 180000,
      sourceProviderId: 'youtube',
    );
    final ytFallback = await repo.resolveStream(missTrack, AudioQualityTier.lossless);
    expect(ytFallback, isNotNull);
    expect(ytFallback.isLossless, isFalse);
    expect(ytFallback.url, contains('yt-fallback.example'));
  });

  test('ShazamRecognitionService constellation matching identifies indexed PCM clip & builds valid WAV', () async {
    const sampleRate = 16000;
    const totalSamples = sampleRate * 2;
    // Generate rich polyphonic audio tone burst across multiple bands
    final pcm = List<int>.generate(totalSamples, (i) {
      final t = i / sampleRate;
      final val = 0.35 * math.sin(2 * math.pi * 440.0 * t) +
          0.30 * math.sin(2 * math.pi * (880.0 + 120.0 * math.sin(3.0 * t)) * t) +
          0.25 * math.sin(2 * math.pi * 1760.0 * t);
      return (val * 16000).round();
    });

    final wav = ShazamRecognitionService.buildWavBytes(pcm, sampleRate: sampleRate);
    expect(wav.length, 44 + pcm.length * 2);
    expect(String.fromCharCodes(wav.sublist(0, 4)), 'RIFF');
    expect(String.fromCharCodes(wav.sublist(8, 12)), 'WAVE');

    const song = Track(
      id: 'shazam_idx_1',
      title: 'Starlight Synth',
      artistName: 'Neon Collective',
      albumName: 'Constellation',
      durationMs: 195000,
      sourceProviderId: 'local',
    );
    ShazamRecognitionService.instance.indexTrackPcm(song, pcm, sampleRate: sampleRate);

    final fakeRepo = UnifiedMusicRepository(
      localProvider: LocalLibraryProvider(),
      subsonicProvider: SubsonicProvider(),
      youtubeProvider: _FakeYtProvider(),
    );

    final res = await ShazamRecognitionService.instance.identifyFromPcm(
      pcm16k: pcm.sublist(1024),
      db: db,
      repository: fakeRepo,
      libraryTracks: const [song],
    );
    expect(res.bestMatch, isNotNull);
    expect(res.bestMatch!.track.id, 'shazam_idx_1');
    expect(res.telemetry.hasAudibleSignal, isTrue);
    expect(res.telemetry.constellationHashCount, greaterThan(0));
  });

  test('AppDatabase.getMostPlayedTracks, Daily Replay Mix, and Custom Radio Builder work end-to-end', () async {
    // Log multiple completions for Song A and one for Song B
    for (int i = 0; i < 4; i++) {
      await db.logListeningEvent(
        trackId: 'tr_a',
        title: 'Heavy Rotation Track',
        artistName: 'Daft Punk',
        sourceProviderId: 'youtube',
        dwellSeconds: 180,
        eventType: 'complete',
      );
    }
    await db.logListeningEvent(
      trackId: 'tr_b',
      title: 'Occasional Listen',
      artistName: 'Phoenix',
      sourceProviderId: 'youtube',
      dwellSeconds: 60,
      eventType: 'dwell',
    );

    final mostPlayed = await db.getMostPlayedTracks(limit: 10);
    expect(mostPlayed.isNotEmpty, isTrue);
    expect(mostPlayed.first.trackId, 'tr_a');

    final fakeRepo = UnifiedMusicRepository(
      localProvider: LocalLibraryProvider(),
      subsonicProvider: SubsonicProvider(),
      youtubeProvider: _FakeYtProvider(),
    );
    final mixService = PersonalizedMixService(
      repository: fakeRepo,
      candidatePool: UnifiedCandidatePool(repository: fakeRepo),
      ranker: RecommendationRanker(),
      diversifier: MmrDiversifier(),
    );

    final replayShelf = await mixService.generateDailyReplayMix(
      mostPlayedEvents: mostPlayed,
      tasteProfile: const TasteProfile(),
    );
    expect(replayShelf.title, 'Daily Replay Mix');
    expect(replayShelf.candidates.first.track.id, 'tr_a');

    const seedSong = Track(
      id: 'seed_song_1',
      title: 'Digital Love',
      artistName: 'Daft Punk',
      albumName: 'Discovery',
      durationMs: 298000,
      sourceProviderId: 'youtube',
    );
    final radio = await mixService.generateCustomRadioMix(
      artists: const ['Kavinsky', 'Justice'],
      seedTracks: const [seedSong],
      genres: const ['Synthwave', 'French House'],
      tasteProfile: const TasteProfile(),
      stationName: 'Midnight French Touch FM',
    );
    expect(radio.title, 'Midnight French Touch FM');
    expect(radio.candidates, isNotEmpty);
    expect(radio.candidates.any((c) => c.track.id == 'seed_song_1'), isTrue);
  });
}
