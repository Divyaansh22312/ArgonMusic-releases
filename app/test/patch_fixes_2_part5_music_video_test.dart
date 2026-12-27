import 'dart:io';
import 'dart:ui' as ui;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:argonmusic/core/database/app_database.dart';
import 'package:argonmusic/core/settings/app_settings.dart';
import 'package:argonmusic/core/theme/argon_theme.dart';
import 'package:argonmusic/domain/models/music_models.dart';
import 'package:argonmusic/domain/providers/youtube_music_provider.dart';
import 'package:argonmusic/domain/video/video_stream_resolver.dart';
import 'package:argonmusic/presentation/controllers/player_controller.dart';
import 'package:argonmusic/presentation/screens/artist_screen.dart';
import 'package:argonmusic/presentation/screens/fullscreen_now_playing.dart';
import 'package:argonmusic/presentation/widgets/player/music_video_player_widget.dart';
import 'package:argonmusic/src/rust/signal_path.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;
  late PlayerController controller;

  Widget wrapWithTheme(Widget child) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(),
      home: ArgonTheme(
        theme: ArgonThemeData.dark(),
        child: Scaffold(body: child),
      ),
    );
  }

  Future<void> capturePng(WidgetTester tester, GlobalKey key, String path) async {
    await tester.runAsync(() async {
      final boundary =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 1.5);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      final file = File(path);
      await file.parent.create(recursive: true);
      await file.writeAsBytes(bytes!.buffer.asUint8List());
    });
  }

  setUp(() {
    AppSettings().setReduceMotion(true);
    AppSettings().setBatterySaverMode(false);
    AppSettings().setMusicVideoQuality('Auto');
    AppSettings().setVideoAvSyncOffsetMs(0);
    VideoStreamResolver().clearCache();
    ArtistScreen.clearCacheForTesting();
    db = AppDatabase(NativeDatabase.memory());
    controller = PlayerController(startPolling: false, db: db);
  });

  tearDown(() async {
    AppSettings().setReduceMotion(false);
    AppSettings().setBatterySaverMode(false);
    AppSettings().setMusicVideoQuality('Auto');
    AppSettings().setVideoAvSyncOffsetMs(0);
    VideoStreamResolver().clearCache();
    ArtistScreen.clearCacheForTesting();
    controller.dispose();
    await db.close();
  });

  group('PATCH_FIXES_2 Part 5: Music Video', () {
    test('1. AppSettings supports all 6 video quality modes and A/V sync offset clamping', () {
      for (final mode in const ['Auto', '360p', '480p', '720p', '1080p', 'Data Saver']) {
        AppSettings().setMusicVideoQuality(mode);
        expect(AppSettings().musicVideoQuality, equals(mode));
      }
      AppSettings().setMusicVideoQuality('auto');
      expect(AppSettings().musicVideoQuality, equals('Auto'));
      AppSettings().setMusicVideoQuality('data_saver');
      expect(AppSettings().musicVideoQuality, equals('Data Saver'));

      AppSettings().setVideoAvSyncOffsetMs(250);
      expect(AppSettings().videoAvSyncOffsetMs, equals(250));
      AppSettings().setVideoAvSyncOffsetMs(900);
      expect(AppSettings().videoAvSyncOffsetMs, equals(500));
      AppSettings().setVideoAvSyncOffsetMs(-900);
      expect(AppSettings().videoAvSyncOffsetMs, equals(-500));

      expect(VideoStreamResolver.qualityBounds('Data Saver').maxHeight, equals(360));
      expect(VideoStreamResolver.qualityBounds('360p').maxHeight, equals(360));
      expect(VideoStreamResolver.qualityBounds('480p').maxHeight, equals(480));
      expect(VideoStreamResolver.qualityBounds('720p').maxHeight, equals(720));
      expect(VideoStreamResolver.qualityBounds('1080p').maxHeight, equals(1080));
      expect(VideoStreamResolver.qualityBounds('Auto', isMobile: true).maxHeight, equals(720));
      expect(VideoStreamResolver.qualityBounds('Auto', isMobile: false).maxHeight, equals(1080));
    });

    test('2. Counterpart /next JSON parser extracts OMV videoId & adaptive video-only selector respects quality bounds', () {
      final nextFixture = {
        'contents': {
          'singleColumnMusicWatchNextResultsRenderer': {
            'tabbedRenderer': {
              'watchNextTabbedResultsRenderer': {
                'tabs': [
                  {
                    'tabRenderer': {
                      'content': {
                        'musicQueueRenderer': {
                          'content': {
                            'playlistPanelRenderer': {
                              'contents': [
                                {
                                  'playlistPanelVideoWrapperRenderer': {
                                    'primaryRenderer': {
                                      'playlistPanelVideoRenderer': {
                                        'videoId': 'atvid123456',
                                      },
                                    },
                                    'counterpart': [
                                      {
                                        'counterpartRenderer': {
                                          'playlistPanelVideoRenderer': {
                                            'videoId': 'omvVid98765',
                                            'navigationEndpoint': {
                                              'watchEndpoint': {
                                                'videoId': 'omvVid98765',
                                                'watchEndpointMusicSupportedConfigs': {
                                                  'watchEndpointMusicConfig': {
                                                    'musicVideoType': 'MUSIC_VIDEO_TYPE_OMV',
                                                  },
                                                },
                                              },
                                            },
                                          },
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
                    },
                  },
                ],
              },
            },
          },
        },
      };
      expect(
        VideoStreamResolver.extractCounterpartVideoId(nextFixture),
        equals('omvVid98765'),
      );

      final playerFixture = {
        'videoDetails': {'title': 'Sample MV'},
        'streamingData': {
          'adaptiveFormats': [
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
            {
              'url': 'https://example.com/360p_avc1.mp4',
              'width': 640,
              'height': 360,
              'bitrate': 500000,
              'qualityLabel': '360p',
              'mimeType': 'video/mp4; codecs="avc1.4d401e"',
            },
          ],
          'formats': [
            {
              'url': 'https://example.com/360p_muxed.mp4',
              'width': 640,
              'height': 360,
              'bitrate': 600000,
              'qualityLabel': '360p',
              'mimeType': 'video/mp4; codecs="avc1.42001E, mp4a.40.2"',
            },
          ],
        },
      };

      final hdVideoOnly = VideoStreamResolver.selectDirectVideoFromPlayerJson(
        playerFixture,
        minHeight: 480,
        maxHeight: 1080,
        preferVideoOnly: true,
      );
      expect(hdVideoOnly, isNotNull);
      expect(hdVideoOnly!.height, equals(1080));
      expect(hdVideoOnly.hasAudio, isFalse);

      final dataSaver = VideoStreamResolver.selectDirectVideoFromPlayerJson(
        playerFixture,
        minHeight: 240,
        maxHeight: 360,
        preferVideoOnly: true,
      );
      expect(dataSaver, isNotNull);
      expect(dataSaver!.height, equals(360));
      expect(dataSaver.hasAudio, isFalse);
    });

    test('3. Master-clock drift correction computes exact seek and gentle speed adjustments', () {
      // Large positive drift (> 350ms ahead) -> hard seek back + reset speed 1.0
      final seekBack = MusicVideoPlayerWidgetState.computeSyncAction(
        audioPosMs: 10000,
        videoPosMs: 10600,
        avSyncOffsetMs: 0,
        videoDurationMs: 200000,
      );
      expect(seekBack.seekToMs, equals(10000));
      expect(seekBack.playbackSpeed, equals(1.0));

      // Respects user A/V sync offset (+200ms)
      final withOffset = MusicVideoPlayerWidgetState.computeSyncAction(
        audioPosMs: 10000,
        videoPosMs: 10900,
        avSyncOffsetMs: 200,
        videoDurationMs: 200000,
      );
      expect(withOffset.seekToMs, equals(10200));

      // Gentle drift ahead (+200ms) -> slow down 0.96x without seeking
      final slowDown = MusicVideoPlayerWidgetState.computeSyncAction(
        audioPosMs: 10000,
        videoPosMs: 10200,
        avSyncOffsetMs: 0,
        videoDurationMs: 200000,
      );
      expect(slowDown.seekToMs, isNull);
      expect(slowDown.playbackSpeed, equals(0.96));

      // Gentle drift behind (-200ms) -> speed up 1.04x without seeking
      final speedUp = MusicVideoPlayerWidgetState.computeSyncAction(
        audioPosMs: 10000,
        videoPosMs: 9800,
        avSyncOffsetMs: 0,
        videoDurationMs: 200000,
      );
      expect(speedUp.seekToMs, isNull);
      expect(speedUp.playbackSpeed, equals(1.04));

      // Tightly synced (<= 60ms) -> restore 1.0x
      final locked = MusicVideoPlayerWidgetState.computeSyncAction(
        audioPosMs: 10000,
        videoPosMs: 10030,
        avSyncOffsetMs: 0,
        videoDurationMs: 200000,
      );
      expect(locked.seekToMs, isNull);
      expect(locked.playbackSpeed, equals(1.0));
    });

    testWidgets('4. FullscreenNowPlaying hides Video switch when no video exists and preserves SignalPath/PCM state when toggled', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      const signalPath = SignalPathInfo(
        sourceTitle: 'Blinding Lights',
        sourceFormat: 'OPUS',
        sourceCodec: 'opus',
        sourceContainer: 'webm',
        sourceSampleRate: 48000,
        sourceBitDepth: 16,
        sourceChannels: 2,
        sourceBitrateKbps: 160,
        isLossless: false,
        decoderName: 'opus-decoder',
        processingStages: ['Rust Float32 DSP'],
        outputDevice: 'WASAPI Exclusive',
        outputSampleRate: 48000,
        outputBitDepth: 24,
        isBitPerfect: false,
        isExclusiveMode: true,
        statusNote: 'Lossy 160 kbps Opus',
      );

      final noVideoTrack = const Track(
        id: 'local_only_no_mv_1',
        title: 'Local Acoustic Sketch',
        artistName: 'Studio Session',
        albumName: 'Demos',
        durationMs: 185000,
        sourceProviderId: 'local',
        isLossless: true,
        codec: 'FLAC',
      );
      VideoStreamResolver.seedProbeCacheForTesting(
        videoId: noVideoTrack.id,
        title: noVideoTrack.title,
        artist: noVideoTrack.artistName,
        resolvedVideoId: null,
      );

      controller.setPlaybackStateForTesting(
        track: noVideoTrack,
        signalPath: signalPath,
        playbackState: 'playing',
        positionMs: 42000,
        durationMs: 185000,
      );

      await tester.pumpWidget(
        wrapWithTheme(
          FullscreenNowPlaying(
            controller: controller,
            onClose: () {},
            enableAmbientAnimation: false,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // No dead Video switch when track has no music video
      expect(find.text('Video'), findsNothing);

      // Switch to track with OMV video available + Battery Saver to inspect UI cleanly
      AppSettings().setBatterySaverMode(true);
      final videoTrack = const Track(
        id: '4NRXx6U8ABQ',
        title: 'Blinding Lights',
        artistName: 'The Weeknd',
        albumName: 'After Hours',
        durationMs: 200000,
        sourceProviderId: 'youtube',
        musicVideoType: 'MUSIC_VIDEO_TYPE_OMV',
      );
      controller.setPlaybackStateForTesting(
        track: videoTrack,
        signalPath: signalPath,
        playbackState: 'playing',
        positionMs: 65000,
        durationMs: 200000,
      );
      await tester.pumpAndSettle();

      expect(find.text('Video'), findsOneWidget);

      final shotKey = GlobalKey();
      await tester.pumpWidget(
        wrapWithTheme(
          RepaintBoundary(
            key: shotKey,
            child: FullscreenNowPlaying(
              controller: controller,
              onClose: () {},
              enableAmbientAnimation: false,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Tap Video switch -> audio remains playing, position & SignalPath completely untouched!
      await tester.tap(find.text('Video'));
      await tester.pumpAndSettle();

      expect(controller.isPlaying, isTrue);
      expect(controller.positionMs, equals(65000));
      expect(controller.currentSignalPath, equals(signalPath));
      expect(find.text('Video paused in Battery Saver'), findsOneWidget);

      await capturePng(
        tester,
        shotKey,
        '../docs/screenshots/part5_music_video_player.png',
      );

      // Lifecycle background pause keeps Rust audio running
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      expect(controller.isPlaying, isTrue);
      expect(controller.currentSignalPath, equals(signalPath));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
    });

    testWidgets('5. Artist browse parser extracts Videos shelf and ArtistScreen renders it', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final artistJson = {
        'header': {
          'musicImmersiveHeaderRenderer': {
            'title': {
              'runs': [
                {'text': 'The Weeknd'},
              ],
            },
          },
        },
        'contents': {
          'singleColumnBrowseResultsRenderer': {
            'tabs': [
              {
                'tabRenderer': {
                  'content': {
                    'sectionListRenderer': {
                      'contents': [
                        {
                          'musicCarouselShelfRenderer': {
                            'header': {
                              'musicCarouselShelfBasicHeaderRenderer': {
                                'title': {
                                  'runs': [
                                    {'text': 'Videos'},
                                  ],
                                },
                              },
                            },
                            'contents': [
                              {
                                'musicTwoRowItemRenderer': {
                                  'title': {
                                    'runs': [
                                      {'text': 'Blinding Lights (Official Video)'},
                                    ],
                                  },
                                  'subtitle': {
                                    'runs': [
                                      {'text': 'The Weeknd'},
                                    ],
                                  },
                                  'navigationEndpoint': {
                                    'watchEndpoint': {'videoId': '4NRXx6U8ABQ'},
                                  },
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

      final parsed = YouTubeMusicProvider.parseArtistBrowseData(
        artistJson,
        fallbackArtistName: 'The Weeknd',
        artistId: 'UC0WP5P-ufpRfjbNrmOWwLBQ',
      );
      expect(parsed.videos, hasLength(1));
      expect(parsed.videos.first.id, equals('4NRXx6U8ABQ'));
      expect(parsed.videos.first.musicVideoType, equals('MUSIC_VIDEO_TYPE_OMV'));

      ArtistScreen.seedCacheForTesting('UC0WP5P-ufpRfjbNrmOWwLBQ', parsed);

      final shotKey = GlobalKey();
      await tester.pumpWidget(
        wrapWithTheme(
          RepaintBoundary(
            key: shotKey,
            child: ArtistScreen(
              artist: const Artist(
                id: 'UC0WP5P-ufpRfjbNrmOWwLBQ',
                name: 'The Weeknd',
                sourceProviderId: 'youtube',
              ),
              controller: controller,
              onBack: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Videos'), findsOneWidget);
      expect(find.text('Blinding Lights (Official Video)'), findsOneWidget);

      await capturePng(
        tester,
        shotKey,
        '../docs/screenshots/part5_artist_videos_shelf.png',
      );
    });
  });
}
