import 'dart:convert';
import 'dart:io';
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
import 'package:argonmusic/domain/search/innertube_search_service.dart';
import 'package:argonmusic/domain/search/search_normalizer.dart';
import 'package:argonmusic/domain/search/search_relevance_ranker.dart';
import 'package:argonmusic/presentation/controllers/player_controller.dart';
import 'package:argonmusic/presentation/screens/search_screen.dart';

class _AllowLiveHttpOverrides extends HttpOverrides {}

class _StubWidgetYtmProvider extends YouTubeMusicProvider {
  String? lastSearched;

  @override
  Future<List<String>> getSearchSuggestions(String query) async {
    if (query.trim().toLowerCase().startsWith('fe')) {
      return ['fein', 'fein travis scott', 'fein remix'];
    }
    return const [];
  }

  @override
  Future<SearchResults> search(String query) async {
    lastSearched = query;
    if (query.toLowerCase() == 'trvis scott') {
      return const SearchResults(
        didYouMean: 'travis scott',
        artists: [
          Artist(
            id: 'UCf_gP4AMRSgAfyzbkeS9k4g',
            name: 'Travis Scott',
            description: 'Artist • 109M monthly audience',
            monthlyAudience: 109000000,
            isVerified: true,
            sourceProviderId: 'youtube',
          ),
        ],
      );
    }
    return const SearchResults(
      tracks: [
        Track(
          id: '2nR1zrNzgcY',
          title: 'FE!N (feat. Playboi Carti)',
          artistName: 'Travis Scott',
          albumName: 'UTOPIA',
          durationMs: 192000,
          playCount: 757000000,
          musicVideoType: 'MUSIC_VIDEO_TYPE_ATV',
          sourceProviderId: 'youtube',
        ),
      ],
      videos: [
        Track(
          id: 'B9synWjqBn8',
          title: 'FE!N (feat. Playboi Carti)',
          artistName: 'Travis Scott',
          albumName: '',
          durationMs: 210000,
          playCount: 283000000,
          musicVideoType: 'MUSIC_VIDEO_TYPE_OMV',
          sourceProviderId: 'youtube',
        ),
      ],
      artists: [
        Artist(
          id: 'UCf_gP4AMRSgAfyzbkeS9k4g',
          name: 'Travis Scott',
          description: 'Artist • 109M monthly audience',
          monthlyAudience: 109000000,
          isVerified: true,
          sourceProviderId: 'youtube',
        ),
      ],
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Map<String, dynamic> fixtures;
  setUpAll(() {
    final file = File('test/fixtures/search_regression_fixtures.json');
    expect(file.existsSync(), isTrue, reason: 'Missing recorded search regression fixtures');
    fixtures = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
  });

  group('SearchNormalizer unit tests', () {
    test('folds Unicode math fonts, diacritics, feat parts, and stylised characters', () {
      expect(SearchNormalizer.foldUnicode('Señorita'), 'Senorita');
      expect(SearchNormalizer.foldUnicode('ROSÉ'), 'ROSE');
      expect(SearchNormalizer.foldUnicode('𝙎𝙡𝙤𝙬𝙚𝙙'), 'Slowed');

      final feinParts = SearchNormalizer.stripTitleParts('FE!N (feat. Playboi Carti)');
      expect(feinParts.cleanTitle, 'FE!N');
      expect(feinParts.featuredArtists, ['Playboi Carti']);

      expect(SearchNormalizer.normalizeStylisedForms('FE!N', stripTitleAnnotations: true), ['fein']);
      expect(SearchNormalizer.normalizeStylisedForms('s!ck0 m0de'), ['sicko mode']);
      expect(SearchNormalizer.normalizeStylisedForms('st@rboy'), ['starboy']);
      expect(SearchNormalizer.normalizeStylisedForms('ke\$ha'), ['kesha']);
      expect(SearchNormalizer.normalizeStylisedForms('p!nk'), ['pink']);
      expect(SearchNormalizer.normalizeStylisedForms('1ove'), ['iove', 'love']);
      expect(SearchNormalizer.normalizeStylisedForms('295'), ['295']);
      expect(SearchNormalizer.normalizePlain('G.O.A.T.'), 'goat');
    });

    test('bounded fuzzy similarity guards short strings and handles transpositions', () {
      expect(SearchNormalizer.damerauLevenshtein('trvis', 'travis'), 1);
      expect(SearchNormalizer.damerauLevenshtein('shape of yuo', 'shape of you'), 1);
      expect(SearchNormalizer.boundedFuzzySimilarity('trvis', 'travis'), greaterThan(0.8));
      expect(SearchNormalizer.boundedFuzzySimilarity('apt', 'art'), 0.0); // < 4 chars guarded
    });
  });

  group('Recorded fixture regression tests', () {
    SearchResults assembleFor(String query) {
      final b = fixtures[query] as Map<String, dynamic>;
      return InnerTubeSearchService.assembleFromResponses(
        query,
        unfiltered: b['unfiltered'] as Map<String, dynamic>?,
        songs: b['songs'] as Map<String, dynamic>?,
        videos: b['videos'] as Map<String, dynamic>?,
        albums: b['albums'] as Map<String, dynamic>?,
        artists: b['artists'] as Map<String, dynamic>?,
        playlists: b['playlists'] as Map<String, dynamic>?,
        suggestions: b['suggestions'] as Map<String, dynamic>?,
      );
    }

    test('fein, fe!n, and fein travis all return Travis Scott FE!N #1 in Songs & Top Result', () {
      for (final q in ['fein', 'fe!n', 'fein travis']) {
        final res = assembleFor(q);
        expect(res.tracks, isNotEmpty, reason: 'No tracks for $q');
        expect(res.tracks.first.title, contains('FE!N'), reason: 'Failed song #1 for "$q"');
        expect(res.tracks.first.artistName, contains('Travis Scott'), reason: 'Failed artist for "$q"');

        final top = SearchRelevanceRanker.pickTopResult(q, res);
        expect(top?.type, SearchTopResultType.track, reason: 'Failed top result type for "$q"');
        expect(top?.track?.title, contains('FE!N'));
        expect(top?.track?.artistName, contains('Travis Scott'));
      }
    });

    test('Artist and Album tabs return exact canonical artist/album first', () {
      final artistRes = assembleFor('Travis Scott');
      expect(artistRes.artists.first.name, 'Travis Scott');
      expect(SearchRelevanceRanker.pickTopResult('Travis Scott', artistRes)?.type, SearchTopResultType.artist);

      final utopiaRes = assembleFor('UTOPIA');
      expect(utopiaRes.albums.first.title, 'UTOPIA');
      expect(utopiaRes.albums.first.artistName, contains('Travis Scott'));
      expect(SearchRelevanceRanker.pickTopResult('UTOPIA', utopiaRes)?.type, SearchTopResultType.album);

      final aashiquiRes = assembleFor('Aashiqui 2');
      expect(aashiquiRes.albums.first.title, 'Aashiqui 2');
      expect(aashiquiRes.albums.first.artistName, contains('Mithoon'));
    });

    test('Multi-source merge puts 1B-view Pasoori #1 & official Blinding Lights video #1', () {
      final pasooriRes = assembleFor('pasoori');
      expect(pasooriRes.tracks.first.title, contains('Pasoori'));
      expect(pasooriRes.tracks.first.artistName, contains('Ali Sethi'));

      final blRes = assembleFor('blinding lights');
      expect(blRes.videos, isNotEmpty);
      expect(blRes.videos.first.title, contains('Blinding Lights'));
      expect(blRes.videos.first.artistName, contains('The Weeknd'));
    });

    test('Covers and karaoke are suppressed for senorita & unholy', () {
      final sen = assembleFor('senorita shawn mendes');
      expect(sen.tracks.first.title, contains('Señorita'));
      expect(sen.tracks.first.artistName, contains('Shawn Mendes'));
      expect(sen.tracks.first.title.toLowerCase(), isNot(contains('karaoke')));

      final unh = assembleFor('unholy sam smith');
      expect(unh.tracks.first.title, contains('Unholy'));
      expect(unh.tracks.first.artistName, contains('Sam Smith'));
    });

    test('Did you mean and typed-query suggestions parse from InnerTube responses', () {
      final typoRes = assembleFor('trvis scott');
      expect(typoRes.didYouMean?.toLowerCase(), 'travis scott');
      expect(typoRes.artists.first.name, 'Travis Scott');

      final feinRes = assembleFor('fein');
      expect(feinRes.suggestions, isNotEmpty);
      expect(feinRes.suggestions.any((s) => s.contains('travis')), isTrue);
    });

    test('User taste context gently breaks ties without overriding exactness', () {
      const candidates = [
        Track(
          id: 't1',
          title: 'Starlight',
          artistName: 'Artist One',
          albumName: 'A1',
          durationMs: 200000,
          sourceProviderId: 'youtube',
        ),
        Track(
          id: 't2',
          title: 'Starlight',
          artistName: 'Artist Two',
          albumName: 'A2',
          durationMs: 200000,
          sourceProviderId: 'youtube',
        ),
      ];
      final ranked = SearchRelevanceRanker.rankTracks(
        'starlight',
        candidates,
        userContext: const SearchUserContext(
          artistPlayCounts: {'Artist Two': 8},
          likedTrackIds: {'t2'},
        ),
      );
      expect(ranked.first.id, 't2');
    });
  });

  group('SearchScreen UI tests (Videos tab, Did you mean, Suggestions)', () {
    testWidgets('renders Videos tab, Did you mean banner, and live suggestions', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 900));
      AppSettings().setReduceMotion(true);

      final db = AppDatabase(NativeDatabase.memory());
      final controller = PlayerController(startPolling: false, db: db);
      final stubYtm = _StubWidgetYtmProvider();
      controller.repository = UnifiedMusicRepository(
        localProvider: LocalLibraryProvider()..isEnabled = false,
        subsonicProvider: SubsonicProvider()..isEnabled = false,
        youtubeProvider: stubYtm,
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

      // Videos tab pill is present
      expect(find.text('Videos'), findsOneWidget);

      // Focus input and type -> triggers debounced live suggestions
      await tester.tap(find.byType(TextField));
      await tester.enterText(find.byType(TextField), 'fe');
      await tester.pump(const Duration(milliseconds: 220));
      await tester.pumpAndSettle();
      expect(find.text('fein travis scott'), findsOneWidget);

      // Submit typo query -> Did you mean banner appears & tapping runs corrected query
      await tester.enterText(find.byType(TextField), 'trvis scott');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('search_did_you_mean_button')), findsOneWidget);
      await tester.tap(find.byKey(const Key('search_did_you_mean_button')));
      await tester.pumpAndSettle();
      expect(stubYtm.lastSearched, 'travis scott');

      // Switch to Videos tab -> renders video tile
      await tester.tap(find.text('Videos').first);
      await tester.pumpAndSettle();
      expect(find.text('VIDEO'), findsOneWidget);
      expect(find.text('FE!N (feat. Playboi Carti)'), findsWidgets);

      controller.dispose();
      await db.close();
    });
  });

  group('Live InnerTube search verification', () {
    test('live search for "fein" and "fe!n" returns Travis Scott FE!N #1', () async {
      await HttpOverrides.runWithHttpOverrides(() async {
        InnerTubeSearchService.clearCache();
        for (final q in ['fein', 'fe!n']) {
          final res = await InnerTubeSearchService.searchAll(q, useCache: false);
          expect(res.tracks, isNotEmpty, reason: 'Live search returned empty tracks for "$q"');
          expect(res.tracks.first.title, contains('FE!N'), reason: 'Live #1 song for "$q" was ${res.tracks.first.title}');
          expect(res.tracks.first.artistName, contains('Travis Scott'));
        }
      }, _AllowLiveHttpOverrides());
    });
  });
}
