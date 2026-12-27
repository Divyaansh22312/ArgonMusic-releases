import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:argonmusic/core/services/file_open_service.dart';
import 'package:argonmusic/core/settings/app_settings.dart';
import 'package:argonmusic/domain/audio_engine/auto_eq_service.dart';
import 'package:argonmusic/domain/models/music_models.dart';
import 'package:argonmusic/domain/musical_universe/musical_universe_service.dart';
import 'package:argonmusic/domain/services/aislist_filter_service.dart';
import 'package:argonmusic/domain/video/video_stream_resolver.dart';
import 'package:argonmusic/presentation/controllers/player_controller.dart';
import 'package:argonmusic/presentation/widgets/player/argon_now_playing_styles.dart';
import 'package:argonmusic/presentation/widgets/universe/musical_universe_widget.dart';

void main() {
  group('v3.9.34 Core Features & Regression Tests', () {
    test('Deep link URL parser handles YouTube Music, YouTube, youtu.be, and Spotify links', () {
      final ytmTrack = FileOpenService.parseMusicUrl(
        'https://music.youtube.com/watch?v=dQw4w9WgXcQ&si=abc',
      );
      expect(ytmTrack.kind, MusicLinkKind.youtubeTrack);
      expect(ytmTrack.trackId, 'dQw4w9WgXcQ');

      final ytShort = FileOpenService.parseMusicUrl('https://youtu.be/abc123XYZ?t=12');
      expect(ytShort.kind, MusicLinkKind.youtubeTrack);
      expect(ytShort.trackId, 'abc123XYZ');

      final ytmPl = FileOpenService.parseMusicUrl(
        'https://music.youtube.com/playlist?list=PL1234567890',
      );
      expect(ytmPl.kind, MusicLinkKind.youtubePlaylist);
      expect(ytmPl.playlistId, 'PL1234567890');

      final spTrack = FileOpenService.parseMusicUrl(
        'https://open.spotify.com/intl-en/track/4cOdK2wGLETKBW3PvgPWqT?si=123',
      );
      expect(spTrack.kind, MusicLinkKind.spotifyTrack);
      expect(spTrack.trackId, '4cOdK2wGLETKBW3PvgPWqT');

      final spPlaylist = FileOpenService.parseMusicUrl(
        'https://open.spotify.com/playlist/37i9dQZF1DXcBWIGoYBM5M',
      );
      expect(spPlaylist.kind, MusicLinkKind.spotifyPlaylist);
      expect(spPlaylist.playlistId, '37i9dQZF1DXcBWIGoYBM5M');

      final spAlbum = FileOpenService.parseMusicUrl(
        'https://open.spotify.com/album/1DFixLWuPkv3KT3TnV35m3',
      );
      expect(spAlbum.kind, MusicLinkKind.spotifyAlbum);
      expect(spAlbum.playlistId, '1DFixLWuPkv3KT3TnV35m3');
    });

    test('Music Video piecewise segmentMap accurately maps audio timestamp to video timestamp', () {
      const alignment = VideoAlignmentInfo(
        autoOffsetMs: 14500,
        segments: [
          VideoSyncSegment(
            primaryStartMs: 0,
            counterpartStartMs: 14500,
            durationMs: 60000,
          ),
          VideoSyncSegment(
            primaryStartMs: 60000,
            counterpartStartMs: 82500,
            durationMs: 120000,
          ),
        ],
        source: 'segmentMap',
      );

      // Inside first segment (+14.5s cinematic intro offset)
      expect(alignment.mapAudioToVideoMs(10000), 24500);
      // Inside second segment after an 8s mid-video dialogue skit (+22.5s offset)
      expect(alignment.mapAudioToVideoMs(75000), 97500);
    });

    test('AutoEQ fuzzy device matching identifies common Bluetooth and studio headphones', () {
      final service = AutoEqService.instance;
      expect(service.matchDeviceName('Apple AirPods Pro (2nd Gen)')?.headphoneModel, contains('AirPods Pro'));
      expect(service.matchDeviceName('WH-1000XM5 Stereo')?.headphoneModel, contains('WH-1000XM5'));
      expect(service.matchDeviceName('Nothing Ear (2)')?.brand, 'Nothing');
      expect(service.matchDeviceName('OnePlus Buds Pro 2')?.brand, 'OnePlus');
      expect(service.matchDeviceName('Galaxy Buds2 Pro')?.headphoneModel, contains('Buds2 Pro'));
    });

    test('AiSList blocklist filters AI-generated tracks when toggle is enabled', () {
      final settings = AppSettings();
      final filter = AiSListFilterService.instance;
      filter.seedEntriesForTesting(const [
        '# AiSList test fixture',
        'UC1234567890ABCDEFGH | Synthetic Slop Radio',
        'Velvet Suno AI',
      ]);

      const aiTrack = Track(
        id: 't_ai',
        title: 'Neon Dreams',
        artistName: 'Velvet Suno AI',
        albumName: 'Single',
        durationMs: 180000,
        sourceProviderId: 'youtube',
      );
      const humanTrack = Track(
        id: 't_human',
        title: 'Apna Bana Le',
        artistName: 'Arijit Singh',
        albumName: 'Bhediya',
        durationMs: 261000,
        sourceProviderId: 'youtube',
      );

      settings.setHideAiGeneratedSongs(true);
      expect(filter.isBlockedTrack(aiTrack), isTrue);
      expect(filter.isBlockedTrack(humanTrack), isFalse);
      expect(filter.filterTracks(const [aiTrack, humanTrack]).length, 1);

      settings.setHideAiGeneratedSongs(false);
      expect(filter.isBlockedTrack(aiTrack), isFalse);
    });

    test('AppSettings persists volume boost, reverb presets, karaoke mode, 16-bit PCM, and username', () {
      final settings = AppSettings();
      settings.setVolumeBoostDb(3.5);
      expect(settings.volumeBoostDb, closeTo(3.5, 0.001));

      settings.applyReverbPreset('Concert Hall');
      expect(settings.reverbEnabled, isTrue);
      expect(settings.reverbPreset, 'Concert Hall');
      expect(settings.reverbRoomSize, greaterThan(0.7));

      settings.applyReverbPreset('Off');
      expect(settings.reverbEnabled, isFalse);

      settings.setKaraokeMode(true, strength: 0.9);
      expect(settings.karaokeModeEnabled, isTrue);
      expect(settings.karaokeVocalCutStrength, closeTo(0.9, 0.001));
      settings.setKaraokeMode(false);

      settings.setOutputPrecision32Bit(false);
      expect(settings.outputPrecision32Bit, isFalse);

      settings.setUserDisplayName('Divyaansh');
      expect(settings.userDisplayName, 'Divyaansh');

      // Verify JSON round-trip
      final map = settings.toJson();
      expect(map['volumeBoostDb'], closeTo(3.5, 0.001));
      expect(map['userDisplayName'], 'Divyaansh');
      expect(map['outputPrecision32Bit'], isFalse);
    });

    testWidgets('Auto Day/Night Theme uses daylight vs night schedule when enabled', (tester) async {
      final settings = AppSettings();
      settings.setThemeMode('Dark');
      settings.setAutoThemeByTimeOfDay(true);

      late bool resolvedLight;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (ctx) {
              resolvedLight = settings.isLightMode(ctx);
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      final hour = DateTime.now().hour;
      final expectedDaylight = hour >= 7 && hour < 19;
      expect(resolvedLight, expectedDaylight);
      settings.setAutoThemeByTimeOfDay(false);
    });

    test('scoreOfficialVideoCandidate handles remastered titles, multi-artist labels, and YTM OMV', () {
      expect(
        VideoStreamResolver.scoreOfficialVideoCandidate(
          videoTitle: 'Queen - Bohemian Rhapsody (Official Video Remastered)',
          channelName: 'Queen Official',
          trackTitle: 'Bohemian Rhapsody - Remastered 2011',
          trackArtist: 'Queen',
          isVerifiedArtistOrOfficial: true,
        ),
        isNotNull,
      );
      expect(
        VideoStreamResolver.scoreOfficialVideoCandidate(
          videoTitle: 'Blinding Lights',
          channelName: 'The Weeknd',
          trackTitle: 'Blinding Lights',
          trackArtist: 'The Weeknd',
          isYtmOfficialMv: true,
        ),
        isNotNull,
      );
      expect(
        VideoStreamResolver.scoreOfficialVideoCandidate(
          videoTitle: 'Kesariya (Official Video) | Brahmastra',
          channelName: 'Sony Music India',
          trackTitle: 'Kesariya (From "Brahmastra")',
          trackArtist: 'Pritam, Arijit Singh',
          isVerifiedArtistOrOfficial: true,
        ),
        isNotNull,
      );
      expect(
        VideoStreamResolver.scoreOfficialVideoCandidate(
          videoTitle: 'Sabrina Carpenter - Espresso',
          channelName: 'Sabrina Carpenter',
          trackTitle: 'Espresso',
          trackArtist: 'Sabrina Carpenter',
          isVerifiedArtistOrOfficial: true,
        ),
        isNotNull,
      );
    });

    test('Playlist creator formatter uses user name instead of legacy Argon Music string', () {
      final settings = AppSettings();
      settings.setUserDisplayName('Divyaansh');
      expect(settings.effectiveCreatorName, 'Divyaansh');
      expect(
        settings.formatPlaylistCreatorDescription('Created via Argon Music'),
        'Created by Divyaansh',
      );
      expect(
        settings.formatPlaylistCreatorDescription('Created in Argon Music Library'),
        'Created by Divyaansh',
      );
      expect(
        settings.formatPlaylistCreatorDescription('Late night chill vibes'),
        'Late night chill vibes',
      );
      settings.setUserDisplayName('');
    });

    testWidgets('ArgonVinylFullscreenStage omits OPUS/AAC codec badge and uses Vinyl Turntable layout', (tester) async {
      final controller = PlayerController();
      addTearDown(controller.dispose);
      const track = Track(
        id: 't_vinyl',
        title: 'Midnight City',
        artistName: 'M83',
        albumName: 'Hurry Up, We\'re Dreaming',
        durationMs: 243000,
        sourceProviderId: 'youtube',
        codec: 'OPUS',
      );
      await tester.pumpWidget(
        MaterialApp(
          home: ArgonVinylFullscreenStage(
            controller: controller,
            track: track,
            ambientColor: const Color(0xFF36C98A),
            isPlaying: false,
            onClose: () {},
            onOpenStylePicker: () {},
            onOpenMoreActions: () {},
            onToggleLike: () {},
            isLiked: false,
          ),
        ),
      );
      expect(find.byType(ArgonVinylDisc), findsOneWidget);
      expect(find.textContaining('OPUS'), findsNothing);
      expect(find.textContaining('AAC'), findsNothing);
      expect(find.textContaining('LOSSLESS'), findsNothing);
    });

    testWidgets('MusicalUniverseWidget provides interactive pan/zoom navigation controls', (tester) async {
      final controller = PlayerController();
      addTearDown(controller.dispose);
      const track = Track(
        id: 't_uni_widget',
        title: 'Starlight',
        artistName: 'Muse',
        albumName: 'Black Holes',
        durationMs: 240000,
        sourceProviderId: 'local',
      );
      await tester.runAsync(
        () => MusicalUniverseService.instance.generateUniverse(track),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 900,
              height: 700,
              child: MusicalUniverseWidget(
                track: track,
                controller: controller,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byIcon(Icons.add_rounded), findsOneWidget);
      expect(find.byIcon(Icons.remove_rounded), findsOneWidget);
      expect(find.byTooltip('Recenter Universe'), findsOneWidget);
      expect(find.byIcon(Icons.keyboard_arrow_up_rounded), findsOneWidget);

      // Verify interactive pan & zoom controls respond cleanly
      await tester.tap(find.byTooltip('Zoom In (+)'));
      await tester.tap(find.byTooltip('Move Right (D / →)'));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(find.byTooltip('Recenter Universe'));
      await tester.pump(const Duration(milliseconds: 50));
    });

    test('scoreOfficialVideoCandidate accepts label Full Song uploads while rejecting Topic tracks', () {
      final tSeriesScore = VideoStreamResolver.scoreOfficialVideoCandidate(
        videoTitle: 'Aashiqui 2: Tum Hi Ho 8K Full Song | Aditya Roy Kapur | Shraddha Kapoor | Arijit Singh | Mithoon',
        channelName: 'T-Series',
        trackTitle: 'Tum Hi Ho',
        trackArtist: 'Arijit Singh',
        videoDurationSec: 300,
        trackDurationMs: 262000,
      );
      expect(tSeriesScore, isNotNull);
      expect(tSeriesScore!, greaterThanOrEqualTo(60));

      final topicScore = VideoStreamResolver.scoreOfficialVideoCandidate(
        videoTitle: 'Tum Hi Ho',
        channelName: 'Arijit Singh - Topic',
        trackTitle: 'Tum Hi Ho',
        trackArtist: 'Arijit Singh',
        videoDurationSec: 262,
        trackDurationMs: 262000,
      );
      expect(topicScore, isNull);
    });

    test('VideoStreamResolver proxies ANDROID streams with bounded Range slices to prevent 403', () async {
      final resolver = VideoStreamResolver();
      resolver.clearCache();
      addTearDown(() async {
        resolver.httpClient = http.Client();
        await resolver.closeServer();
      });

      final payload = List<int>.generate(65536, (i) => i % 251);
      final upstream = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => upstream.close(force: true));

      upstream.listen((req) async {
        final range = req.headers.value(HttpHeaders.rangeHeader);
        final match = range != null ? RegExp(r'^bytes=(\d+)-(\d+)$').firstMatch(range) : null;
        if (match == null) {
          // Simulate YouTube ANDROID CDN rejecting non-Range or open Range: bytes=0- requests with 403
          req.response.statusCode = HttpStatus.forbidden;
          await req.response.close();
          return;
        }
        final start = int.parse(match.group(1)!);
        final end = int.parse(match.group(2)!).clamp(start, payload.length - 1);
        req.response.statusCode = HttpStatus.partialContent;
        req.response.headers.set('Content-Type', 'video/mp4');
        req.response.headers.set('Content-Range', 'bytes $start-$end/${payload.length}');
        req.response.headers.set('Content-Length', (end - start + 1).toString());
        req.response.add(payload.sublist(start, end + 1));
        await req.response.close();
      });

      resolver.httpClient = MockClient((req) async {
        if (req.url.path.contains('visitor_id')) {
          return http.Response(jsonEncode({'responseContext': {'visitorData': 'test_vd'}}), 200);
        }
        if (req.url.path.contains('/player')) {
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          final clientName = body['context']?['client']?['clientName'];
          if (clientName == 'ANDROID') {
            return http.Response(
              jsonEncode({
                'playabilityStatus': {'status': 'OK'},
                'videoDetails': {
                  'title': 'Test Track (Official Video)',
                  'author': 'TestArtistVEVO',
                  'lengthSeconds': '180',
                },
                'streamingData': {
                  'adaptiveFormats': [
                    {
                      'url': 'http://127.0.0.1:${upstream.port}/videoplayback',
                      'mimeType': 'video/mp4; codecs="avc1.640028"',
                      'width': 1920,
                      'height': 1080,
                      'bitrate': 2400000,
                      'contentLength': '${payload.length}',
                    },
                  ],
                },
              }),
              200,
            );
          }
          return http.Response(jsonEncode({'playabilityStatus': {'status': 'LOGIN_REQUIRED'}}), 200);
        }
        return http.Response('{}', 404);
      });

      final prevOverrides = HttpOverrides.current;
      HttpOverrides.global = null;
      addTearDown(() => HttpOverrides.global = prevOverrides);

      final stream = await resolver.resolveVideoStream(
        'dQw4w9WgXcQ',
        strictOfficialMatch: false,
        minHeight: 720,
        preferHls: false,
        preferVideoOnly: true,
      );
      expect(stream, isNotNull);
      expect(stream!.url, contains('/stream?k='));

      // Verify a player (e.g. fvp/mdk) sending Range: bytes=0- or no Range succeeds instead of hitting 403
      final hc = HttpClient();
      final collected = <int>[];
      try {
        final getReq = await hc.openUrl('GET', Uri.parse(stream.url));
        getReq.headers.set('Range', 'bytes=0-');
        final resp = await getReq.close();
        expect(resp.statusCode, HttpStatus.partialContent);
        await for (final chunk in resp) {
          collected.addAll(chunk);
        }
      } finally {
        hc.close(force: true);
      }

      expect(collected, equals(payload));
    });

    test('buildSponsorBlockSyncSegments maps intro and mid-song off-topic skits seamlessly', () {
      // Mirrors real Anti-Hero MV gaps: [0, 3.871s] intro, [156.638s, 252.444s] funeral skit, [296.879s, 309.421s] outro
      final segments = VideoStreamResolver.buildSponsorBlockSyncSegments(
        const [
          (startMs: 0, endMs: 3871),
          (startMs: 156638, endMs: 252444),
          (startMs: 296879, endMs: 309421),
        ],
        mvDurationMs: 309421,
        trackDurationMs: 200690,
      );
      expect(segments.length, 2);
      final info = VideoAlignmentInfo(segments: segments, source: 'sponsorBlock');
      // Audio 0:00 -> Video 0:03.871
      expect(info.mapAudioToVideoMs(0), 3871);
      // Audio 1:40 (100s) -> Video 1:43.871
      expect(info.mapAudioToVideoMs(100000), 103871);
      // After passing first music section (~152.767s), audio jumps cleanly across 95.8s mid-song skit
      expect(info.mapAudioToVideoMs(160000), greaterThan(259000));
    });
  });
}
