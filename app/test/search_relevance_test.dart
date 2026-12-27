import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:argonmusic/core/database/app_database.dart';
import 'package:argonmusic/core/settings/app_settings.dart';
import 'package:argonmusic/core/theme/argon_theme.dart';
import 'package:argonmusic/domain/models/music_models.dart';
import 'package:argonmusic/domain/providers/local_library_provider.dart';
import 'package:argonmusic/domain/providers/subsonic_provider.dart';
import 'package:argonmusic/domain/providers/unified_music_repository.dart';
import 'package:argonmusic/domain/providers/youtube_music_provider.dart';
import 'package:argonmusic/domain/search/search_relevance_ranker.dart';
import 'package:argonmusic/presentation/controllers/player_controller.dart';
import 'package:argonmusic/presentation/screens/search_screen.dart';

class _MockYtmProvider extends YouTubeMusicProvider {
  @override
  Future<SearchResults> search(String query) async {
    return const SearchResults(
      tracks: [
        Track(
          id: 'vid_dance',
          title: 'Tere Liye - Atif Aslam | Dance Video Choreography',
          artistName: 'Priya Sihara',
          albumName: '',
          durationMs: 240000,
          sourceProviderId: 'youtube',
        ),
        Track(
          id: 'banda_tl',
          title: 'Banda Tere Liye (From "Happy Patel")',
          artistName: 'Ajay Jayanthi',
          albumName: 'Happy Patel',
          durationMs: 210000,
          sourceProviderId: 'youtube',
        ),
        Track(
          id: 'tumhare_l',
          title: 'Tumhare Liye',
          artistName: 'Wasif Ahmad',
          albumName: 'Awarapan 2',
          durationMs: 230000,
          sourceProviderId: 'youtube',
        ),
        Track(
          id: 'main_tere_liye',
          title: 'Tere Liye',
          artistName: 'Atif Aslam, Shreya Ghoshal & Sachin Gupta',
          albumName: 'Prince',
          durationMs: 280000,
          coverUrl: 'https://example.com/tere_liye.jpg',
          sourceProviderId: 'youtube',
        ),
        Track(
          id: 'veer_zaara_tl',
          title: 'Tere Liye',
          artistName: 'Lata Mangeshkar & Roop Kumar Rathod',
          albumName: 'Veer-Zaara',
          durationMs: 332000,
          coverUrl: 'https://example.com/veer_zaara.jpg',
          sourceProviderId: 'youtube',
        ),
      ],
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('v3.2.6 Search Relevance & Canonical Song Matching', () {
    test('1. SearchRelevanceRanker strips trailing filler words and puts exact song #1', () {
      expect(SearchRelevanceRanker.cleanQuery('tere liye song'), 'tere liye');
      expect(SearchRelevanceRanker.cleanQuery('tere liye full song'), 'tere liye');
      expect(SearchRelevanceRanker.cleanQuery('tere liye remix'), 'tere liye remix');

      const candidates = [
        Track(
          id: 'dance_1',
          title: 'Tere Liye Dance Mix (Remix)',
          artistName: 'Random Channel',
          albumName: '',
          durationMs: 220000,
          sourceProviderId: 'youtube',
        ),
        Track(
          id: 'partial_1',
          title: 'Banda Tere Liye',
          artistName: 'Vir Das',
          albumName: '',
          durationMs: 200000,
          sourceProviderId: 'youtube',
        ),
        Track(
          id: 'main_1',
          title: 'Tere Liye',
          artistName: 'Atif Aslam, Shreya Ghoshal & Sachin Gupta',
          albumName: 'Prince',
          durationMs: 280000,
          coverUrl: 'https://example.com/main.jpg',
          sourceProviderId: 'youtube',
        ),
      ];

      final ranked = SearchRelevanceRanker.rankTracks('tere liye song', candidates);
      expect(ranked.first.id, 'main_1');
      expect(ranked[1].id, 'partial_1');
      expect(ranked.last.id, 'dance_1');
    });

    test('2. UnifiedMusicRepository.unifiedSearch ranks canonical song ahead of noisy results', () async {
      final local = LocalLibraryProvider()..isEnabled = false;
      final subsonic = SubsonicProvider()..isEnabled = false;
      final repo = UnifiedMusicRepository(
        localProvider: local,
        subsonicProvider: subsonic,
        youtubeProvider: _MockYtmProvider(),
      );

      final res = await repo.unifiedSearch('tere liye song');
      expect(res.tracks.length, 5);
      expect(res.tracks[0].id, 'main_tere_liye');
      expect(res.tracks[1].id, 'veer_zaara_tl');
      expect(res.tracks[2].id, 'banda_tl');
    });

    testWidgets('3. SearchScreen renders Top result card with primary matched song', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 900));
      AppSettings().setReduceMotion(true);

      final db = AppDatabase(NativeDatabase.memory());
      final controller = PlayerController(startPolling: false, db: db);
      controller.repository = UnifiedMusicRepository(
        localProvider: LocalLibraryProvider()..isEnabled = false,
        subsonicProvider: SubsonicProvider()..isEnabled = false,
        youtubeProvider: _MockYtmProvider(),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: ArgonTheme(
            theme: ArgonThemeData.dark(),
            child: Scaffold(body: SearchScreen(controller: controller)),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'tere liye song');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();

      expect(find.text('Top result'), findsOneWidget);
      expect(find.text('TOP RESULT • SONG'), findsOneWidget);
      expect(find.text('Tere Liye'), findsWidgets);

      controller.dispose();
      await db.close();
    });

    test('4. Smart song-vs-artist intent detection picks Song for song titles & song+artist queries, Artist for artists', () {
      const blindingLights = Track(
        id: 'trk_bl',
        title: 'Blinding Lights',
        artistName: 'The Weeknd',
        albumName: 'After Hours',
        durationMs: 200000,
        coverUrl: 'https://example.com/bl.jpg',
        sourceProviderId: 'youtube',
      );
      const theWeeknd = Artist(
        id: 'UC_weeknd',
        name: 'The Weeknd',
        avatarUrl: 'https://example.com/weeknd.jpg',
        description: '104M monthly audience',
        sourceProviderId: 'youtube',
      );
      const randomChannelNamedSong = Artist(
        id: 'UC_cover_bl',
        name: 'Blinding Lights',
        avatarUrl: 'https://example.com/cover_bl.jpg',
        description: '420 monthly listeners',
        sourceProviderId: 'youtube',
      );
      const singleRelease = Album(
        id: 'MPREb_single_bl',
        title: 'Blinding Lights',
        artistName: 'The Weeknd',
        albumType: 'Single',
        coverUrl: 'https://example.com/bl.jpg',
        sourceProviderId: 'youtube',
      );

      // Case A: Song title alone when a small channel & Single share the exact name -> Song wins
      const songOnlyResults = SearchResults(
        tracks: [blindingLights],
        artists: [randomChannelNamedSong, theWeeknd],
        albums: [singleRelease],
      );
      expect(
        SearchRelevanceRanker.detectSearchIntent('blinding lights', songOnlyResults),
        equals(SearchTopResultType.track),
      );

      // Case B: "<Song> <Artist>" or "<Artist> <Song>" -> Song wins (never Artist)
      const songPlusArtistResults = SearchResults(
        tracks: [blindingLights],
        artists: [theWeeknd],
        albums: [singleRelease],
      );
      expect(
        SearchRelevanceRanker.detectSearchIntent('blinding lights the weeknd', songPlusArtistResults),
        equals(SearchTopResultType.track),
      );
      expect(
        SearchRelevanceRanker.detectSearchIntent('the weeknd blinding lights', songPlusArtistResults),
        equals(SearchTopResultType.track),
      );
      expect(
        SearchRelevanceRanker.detectSearchIntent('blinding lights by the weeknd', songPlusArtistResults),
        equals(SearchTopResultType.track),
      );

      // Case C: Artist name alone -> Artist wins
      const artistQueryResults = SearchResults(
        tracks: [blindingLights],
        artists: [theWeeknd],
        albums: [
          Album(
            id: 'MPREb_after_hours',
            title: 'After Hours',
            artistName: 'The Weeknd',
            albumType: 'Album',
            sourceProviderId: 'youtube',
          ),
        ],
      );
      expect(
        SearchRelevanceRanker.detectSearchIntent('the weeknd', artistQueryResults),
        equals(SearchTopResultType.artist),
      );

      // Case D: Unfiltered Top Result hint from YouTube Music breaks ties cleanly
      const hintedTrack = SearchResults(
        tracks: [
          Track(
            id: 'trk_drake',
            title: 'Drake',
            artistName: 'Some Artist',
            albumName: '',
            durationMs: 190000,
            sourceProviderId: 'youtube',
          ),
        ],
        artists: [
          Artist(
            id: 'UC_drake',
            name: 'Drake',
            description: '80M monthly audience',
            sourceProviderId: 'youtube',
          ),
        ],
        topResultHint: 'track',
      );
      expect(
        SearchRelevanceRanker.detectSearchIntent('drake', hintedTrack),
        equals(SearchTopResultType.track),
      );
    });

    test('5. YouTubeMusicProvider.parseUnfilteredTopResultHint detects track vs artist card shelves', () {
      final trackCardJson = {
        'contents': {
          'tabbedSearchResultsRenderer': {
            'tabs': [
              {
                'tabRenderer': {
                  'content': {
                    'sectionListRenderer': {
                      'contents': [
                        {
                          'musicCardShelfRenderer': {
                            'title': {
                              'runs': [
                                {
                                  'text': 'Blinding Lights',
                                  'navigationEndpoint': {
                                    'watchEndpoint': {'videoId': 'fHI8X4OXluQ'}
                                  }
                                }
                              ]
                            }
                          }
                        }
                      ]
                    }
                  }
                }
              }
            ]
          }
        }
      };
      final trackHint = YouTubeMusicProvider.parseUnfilteredTopResultHint(trackCardJson);
      expect(trackHint.hint, equals('track'));
      expect(trackHint.id, equals('fHI8X4OXluQ'));

      final artistCardJson = {
        'contents': {
          'tabbedSearchResultsRenderer': {
            'tabs': [
              {
                'tabRenderer': {
                  'content': {
                    'sectionListRenderer': {
                      'contents': [
                        {
                          'musicCardShelfRenderer': {
                            'title': {
                              'runs': [
                                {
                                  'text': 'Taylor Swift',
                                  'navigationEndpoint': {
                                    'browseEndpoint': {'browseId': 'UCqECaJ8Gagnn7YCbPEzWH6g'}
                                  }
                                }
                              ]
                            }
                          }
                        }
                      ]
                    }
                  }
                }
              }
            ]
          }
        }
      };
      final artistHint = YouTubeMusicProvider.parseUnfilteredTopResultHint(artistCardJson);
      expect(artistHint.hint, equals('artist'));
      expect(artistHint.id, equals('UCqECaJ8Gagnn7YCbPEzWH6g'));
    });
  });
}
