import 'package:argonmusic/core/database/app_database.dart';
import 'package:argonmusic/core/settings/app_settings.dart';
import 'package:argonmusic/domain/models/lyrics_models.dart';
import 'package:argonmusic/domain/models/music_models.dart';
import 'package:argonmusic/domain/providers/local_library_provider.dart';
import 'package:argonmusic/domain/providers/subsonic_provider.dart';
import 'package:argonmusic/domain/providers/unified_music_repository.dart';
import 'package:argonmusic/domain/providers/youtube_music_provider.dart';
import 'package:argonmusic/domain/recommendations/candidate_generator.dart';
import 'package:argonmusic/domain/recommendations/recommendation_models.dart';
import 'package:argonmusic/domain/search/lyric_search_service.dart';
import 'package:argonmusic/presentation/controllers/player_controller.dart';
import 'package:argonmusic/presentation/screens/detail_screen.dart';
import 'package:argonmusic/presentation/screens/library_screen.dart';
import 'package:argonmusic/presentation/screens/search_screen.dart';
import 'package:argonmusic/presentation/shell/desktop_shell.dart';
import 'package:argonmusic/presentation/shell/sidebar.dart';
import 'package:argonmusic/presentation/widgets/visualizer/constellation_lyrics_engine.dart';
import 'package:argonmusic/presentation/widgets/visualizer/kinetic_ambient_painters.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeYtmProvider extends Fake implements YouTubeMusicProvider {
  @override
  String get id => 'youtube';
  @override
  String get displayName => 'Streaming';
  @override
  bool get isEnabled => true;
  @override
  Future<SearchResults> search(String query) async {
    return SearchResults(
      tracks: [
        Track(
          id: 'yt_mock_${query.hashCode}',
          title: 'Track for $query',
          artistName: 'Test Artist',
          albumName: 'Test Album',
          durationMs: 210000,
          sourceProviderId: 'youtube',
        ),
      ],
    );
  }
}

class _FakeLocalProvider extends Fake implements LocalLibraryProvider {
  @override
  String get id => 'local';
  @override
  bool get isEnabled => false;
  @override
  List<Track> get scannedTracks => const [];
  @override
  Future<SearchResults> search(String query) async => const SearchResults();
}

class _FakeSubsonicProvider extends Fake implements SubsonicProvider {
  @override
  String get id => 'subsonic';
  @override
  bool get isEnabled => false;
  @override
  Future<SearchResults> search(String query) async => const SearchResults();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    AppSettings.enablePersistenceTimer = false;
  });

  group('v3.9.35 Major Update Tests', () {
    test('1. TasteProfile & Recommendation Generators personalize from likes, follows, and history', () async {
      final db = AppDatabase(NativeDatabase.memory());
      final controller = PlayerController(startPolling: false, db: db);
      addTearDown(() async {
        controller.sleepTimer.cancel();
        controller.dispose();
      });

      await db.toggleLikeTrack(
        LocalLikedTracksCompanion.insert(
          trackId: 't_liked_1',
          title: 'Tum Hi Ho',
          artistName: 'Arijit Singh',
          albumName: 'Aashiqui 2',
          durationMs: 262000,
          sourceProviderId: 'youtube',
        ),
      );
      await db.followArtist('A.R. Rahman');
      await db.logListeningEvent(
        trackId: 't_hist_1',
        title: 'Kun Faya Kun',
        artistName: 'A.R. Rahman',
        sourceProviderId: 'youtube',
        eventType: 'complete',
        dwellSeconds: 420,
      );
      await db.addTasteSeed('genre', 'Bollywood');

      final taste = await controller.getTasteProfile();
      expect(taste.topArtists.keys, contains('A.R. Rahman'));
      expect(taste.topArtists.keys, contains('Arijit Singh'));
      expect(taste.seedGenres, contains('Bollywood'));

      final repo = UnifiedMusicRepository(
        localProvider: _FakeLocalProvider(),
        subsonicProvider: _FakeSubsonicProvider(),
        youtubeProvider: _FakeYtmProvider(),
      );

      // ColdStartCandidateGenerator must NOT emit hardcoded Daft Punk / Hans Zimmer once taste exists
      final coldGen = ColdStartCandidateGenerator(repository: repo);
      final coldWhenPersonal = await coldGen.generateCandidates(tasteProfile: taste);
      expect(coldWhenPersonal, isEmpty);

      // ColdStart still works on genuinely empty profile
      final coldEmpty = await coldGen.generateCandidates(tasteProfile: const TasteProfile());
      expect(coldEmpty, isNotEmpty);

      // TimeOfDayCandidateGenerator personalizes query from user's taste
      final todGen = TimeOfDayCandidateGenerator(repository: repo);
      final q = todGen.personalizedQueryFor(taste);
      expect(q.toLowerCase(), contains('bollywood'));
    });

    test('2. LyricSearchService extracts metadata, finds snippets, and parses WEB renderers', () {
      expect(
        LyricSearchService.looksLikeLyricQuery('just a small town girl living in a lonely world'),
        isTrue,
      );
      expect(
        LyricSearchService.looksLikeLyricQuery(
          'Blinding Lights',
          existingTracks: const [
            Track(
              id: '1',
              title: 'Blinding Lights',
              artistName: 'The Weeknd',
              albumName: 'After Hours',
              durationMs: 200000,
              sourceProviderId: 'youtube',
            ),
          ],
        ),
        isFalse,
      );

      final parsed1 = LyricSearchService.extractSongMetadata(
        "Journey - Don't Stop Believin' (just a small town girl living in a lonely world) [Lyrics]",
      );
      expect(parsed1.artist, 'Journey');
      expect(parsed1.title, "Don't Stop Believin'");

      final parsed2 = LyricSearchService.extractSongMetadata(
        'Kuch Kuch Hota Hai Lyrics Video - |Shahrukh Khan|Kajol|Alka Yagnik',
        fallbackArtist: 'Alka Yagnik',
      );
      expect(parsed2.title, 'Kuch Kuch Hota Hai');

      const sampleLrc = '''
[00:10.00] Just a small town girl
[00:14.00] Livin' in a lonely world
[00:18.00] She took the midnight train goin' anywhere
''';
      final snippetHit = LyricSearchService.findBestLyricSnippet(
        'small town girl livin in a lonely world',
        sampleLrc,
      );
      expect(snippetHit, isNotNull);
      expect(snippetHit!.score, greaterThan(0.8));

      final webPayload = {
        'contents': {
          'twoColumnSearchResultsRenderer': {
            'primaryContents': {
              'sectionListRenderer': {
                'contents': [
                  {
                    'itemSectionRenderer': {
                      'contents': [
                        {
                          'videoRenderer': {
                            'videoId': '1k8craCGpgs',
                            'title': {
                              'runs': [
                                {'text': "Journey - Don't Stop Believin' (Lyrics)"}
                              ]
                            },
                            'ownerText': {
                              'runs': [
                                {'text': 'Journey'}
                              ]
                            },
                            'lengthText': {'simpleText': '4:11'},
                            'detailedMetadataSnippets': [
                              {
                                'snippetText': {
                                  'runs': [
                                    {'text': 'Just a small town girl, living in a lonely world'}
                                  ]
                                }
                              }
                            ],
                          }
                        }
                      ]
                    }
                  }
                ]
              }
            }
          }
        }
      };
      final parsedWeb = LyricSearchService.parseWebVideoRenderers(webPayload);
      expect(parsedWeb.length, 1);
      expect(parsedWeb.first.videoId, '1k8craCGpgs');
      expect(parsedWeb.first.snippet, contains('small town girl'));
    });

    testWidgets('3. Sidebar glide-merges, shows created playlists, and toggles collapse on PC', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final db = AppDatabase(NativeDatabase.memory());
      await db.createPlaylist(
        id: 'pl_test_chill',
        name: 'Late Night Drive',
        description: 'Cruising tracks',
      );
      final controller = PlayerController(startPolling: false, db: db);
      addTearDown(() async {
        controller.sleepTimer.cancel();
        controller.dispose();
      });

      await tester.pumpWidget(
        MaterialApp(
          home: DesktopShell(controller: controller),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(ArgonSidebar), findsOneWidget);
      expect(find.text('PLAYLISTS'), findsOneWidget);
      expect(find.text('Late Night Drive'), findsOneWidget);

      // Collapse sidebar via glide chevron
      await tester.tap(find.byTooltip('Collapse sidebar'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Expand sidebar'), findsOneWidget);

      // Re-expand sidebar
      await tester.tap(find.byTooltip('Expand sidebar'));
      await tester.pumpAndSettle();
      expect(find.text('Late Night Drive'), findsOneWidget);

      // Clicking playlist in sidebar opens DetailScreen with Add Songs option
      await tester.tap(find.text('Late Night Drive'));
      await tester.pumpAndSettle();
      expect(find.byType(DetailScreen), findsOneWidget);
      expect(find.text('Add Songs'), findsWidgets);

      // Flush background HomeScreen timers and unmount StreamBuilder cleanly before test end
      await tester.pump(const Duration(seconds: 8));
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 50));
      await db.close();
      await tester.pump(const Duration(milliseconds: 50));
    });

    testWidgets('4. LibraryScreen displays PC created playlists cleanly with duration & SearchScreen has Lyrics tab', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final db = AppDatabase(NativeDatabase.memory());
      await db.createPlaylist(
        id: 'pl_pc_mix',
        name: 'PC Studio Mix',
        description: 'Desktop collection',
      );
      await db.addTrackToPlaylist(
        LocalPlaylistTracksCompanion.insert(
          id: 'row_1',
          playlistId: 'pl_pc_mix',
          trackId: 't_1',
          trackTitle: 'Midnight City',
          artistName: 'M83',
          albumName: 'Hurry Up',
          durationMs: 243000,
          sourceProviderId: 'youtube',
          sortOrder: const Value(0),
        ),
      );

      final controller = PlayerController(startPolling: false, db: db);
      addTearDown(() async {
        controller.sleepTimer.cancel();
        controller.dispose();
      });

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: LibraryScreen(controller: controller),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('PC Studio Mix'), findsWidgets);
      expect(find.textContaining('1 track'), findsOneWidget);

      // Pump empty container before switching to SearchScreen to let AnimatedPlaylistCover dispose cleanly
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SearchScreen(controller: controller),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Lyrics'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 50));
      await db.close();
      await tester.pump(const Duration(milliseconds: 50));
    });

    testWidgets('5. Chromatic Drift ambient painter replaces Solar Eclipse cleanly', (tester) async {
      // Ensure any pending delayed timers from previous widget mounts are flushed
      await tester.pump(const Duration(seconds: 2));
      expect(AppSettings.allowedConstellationStyles, contains('kinetic_prism'));
      expect(AppSettings.allowedConstellationStyles, isNot(contains('kinetic_eclipse')));

      const lyrics = LyricsData(
        trackId: 't_prism',
        source: 'lrclib',
        isSynced: true,
        lines: [
          LyricLine(startMs: 1000, durationMs: 3000, text: 'Colors drifting through the quiet room'),
        ],
      );
      final phrases = ConstellationLyricsEngine.buildPhrases(lyrics, trackDurationMs: 12000);
      final frame = ConstellationLyricsEngine.evaluateAt(phrases, 1500);

      await tester.pumpWidget(
        MaterialApp(
          home: SizedBox(
            width: 1280,
            height: 720,
            child: CustomPaint(
              painter: KineticChromaticDriftPainter(
                frame: frame,
                primaryInk: Colors.white,
                accentColor: const Color(0xFF38BDF8),
                secondaryGlow: const Color(0xFFF59E0B),
                beatIntensity: 0.55,
                phase: 0.8,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
    });
  });
}
