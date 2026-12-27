import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:argonmusic/domain/models/genre_models.dart';
import 'package:argonmusic/domain/models/music_models.dart';
import 'package:argonmusic/domain/providers/local_library_provider.dart';
import 'package:argonmusic/domain/providers/subsonic_provider.dart';
import 'package:argonmusic/domain/providers/unified_music_repository.dart';
import 'package:argonmusic/domain/providers/youtube_music_provider.dart';
import 'package:argonmusic/presentation/controllers/player_controller.dart';
import 'package:argonmusic/presentation/screens/explore_screen.dart';
import 'package:argonmusic/presentation/widgets/common/argon_scrollable_shelf.dart';

class MockPlayerController extends Fake implements PlayerController {
  @override
  Future<List<GenreItem>> getMoodsAndGenres() async {
    return [
      const GenreItem(title: 'Hindi', browseId: 'cat_hindi', params: 'p1', category: 'Languages and regions'),
      const GenreItem(title: 'Chill', browseId: 'cat_chill', params: 'p2', category: 'Moods and activities'),
      const GenreItem(title: 'Rock', browseId: 'cat_rock', params: 'p3', category: 'All genres'),
      const GenreItem(title: 'Pop', browseId: 'cat_pop', params: 'p4', category: 'All genres'),
    ];
  }

  @override
  Future<List<String>> getActiveGenreSeeds() async {
    return ['Hindi', 'Rock'];
  }
}

class MockLocalProvider extends Fake implements LocalLibraryProvider {
  @override
  String get id => 'local';
  @override
  String get displayName => 'Local Library';
  @override
  bool get isEnabled => false;
  @override
  Future<HomeFeed> getHomeFeed() async => const HomeFeed();
}

class MockSubsonicProvider extends Fake implements SubsonicProvider {
  @override
  String get id => 'subsonic';
  @override
  String get displayName => 'Subsonic';
  @override
  bool get isEnabled => false;
  @override
  Future<HomeFeed> getHomeFeed() async => const HomeFeed();
}

class MockYouTubeProvider extends Fake implements YouTubeMusicProvider {
  @override
  String get id => 'youtube';
  @override
  String get displayName => 'Streaming';
  @override
  bool get isEnabled => true;

  final List<HomeSection> homeShelves;
  final List<HomeSection> exploreShelves;

  MockYouTubeProvider({
    required this.homeShelves,
    this.exploreShelves = const [],
  });

  @override
  Future<HomeFeed> getHomeFeed() async => HomeFeed(sections: homeShelves);

  @override
  Future<HomeFeed> getExploreFeed() async => HomeFeed(sections: exploreShelves);
}

void main() {
  group('Part 4: Home and Explore Restructure & Scrollable Shelves Tests', () {
    testWidgets('4.1 ExploreScreen displays ONLY genres, moods & languages (no video shelves, charts, or trending)', (tester) async {
      tester.view.physicalSize = const Size(1280, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final mockController = MockPlayerController();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ExploreScreen(controller: mockController),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Verify title & subtitle
      expect(find.text('Explore'), findsOneWidget);
      expect(find.text('Genres, moods & languages'), findsOneWidget);

      // Verify search input field exists
      expect(find.byKey(const Key('explore_genre_search_field')), findsOneWidget);

      // Verify category filter tabs and sections
      expect(find.text('All'), findsOneWidget);
      expect(find.text('Your genres'), findsWidgets);
      expect(find.text('Languages and regions'), findsWidgets);
      expect(find.text('Moods and activities'), findsWidgets);
      expect(find.text('All genres'), findsWidgets);

      // Verify genre grid cards are rendered
      expect(find.text('Hindi'), findsWidgets);
      expect(find.text('Chill'), findsWidgets);
      expect(find.text('Rock'), findsWidgets);
      expect(find.text('Pop'), findsWidgets);

      // Verify Trending, New music videos, and charts are NOT present in Explore
      expect(find.text('Trending'), findsNothing);
      expect(find.text('New music videos'), findsNothing);
      expect(find.text('Charts'), findsNothing);
      expect(find.text('Top charts'), findsNothing);
    });

    test('4.2 UnifiedMusicRepository filters out video shelves, looped content, and orders shelves correctly', () async {
      final repo = UnifiedMusicRepository(
        localProvider: MockLocalProvider(),
        subsonicProvider: MockSubsonicProvider(),
        youtubeProvider: MockYouTubeProvider(
          homeShelves: [
            // Charts shelf
            const HomeSection(
              title: 'Global Top Charts',
              items: [
                Track(id: 'c1', title: 'Chart Song 1', artistName: 'Artist A', albumName: 'Album A', durationMs: 200000, sourceProviderId: 'youtube'),
                Track(id: 'c2', title: 'Chart Song 2', artistName: 'Artist B', albumName: 'Album B', durationMs: 210000, sourceProviderId: 'youtube'),
              ],
            ),
            // Trending shelf with some disallowed items to be pruned
            const HomeSection(
              title: 'Trending Songs',
              items: [
                Track(id: 't1', title: 'Valid Song', artistName: 'Artist 1', albumName: 'Album 1', durationMs: 180000, sourceProviderId: 'youtube'),
                Track(id: 't2', title: 'Valid Song (Live Version)', artistName: 'Artist 1', albumName: 'Album 1', durationMs: 190000, sourceProviderId: 'youtube'), // duplicate of t1
                Track(id: 't3', title: '3 Hour Relaxing Looped Bhajan Jukebox', artistName: 'Artist 2', albumName: 'Album 2', durationMs: 10800000, sourceProviderId: 'youtube'), // looped > 12m
                Track(id: 't4', title: 'Valid Song 2', artistName: 'Artist 3', albumName: 'Album 3', durationMs: 220000, sourceProviderId: 'youtube'),
              ],
            ),
            // Playlists for you
            const HomeSection(
              title: 'Playlists for you',
              items: [
                Playlist(id: 'p1', title: 'Chill Vibes', sourceProviderId: 'youtube'),
                Playlist(id: 'p2', title: 'Workout Mix', sourceProviderId: 'youtube'),
              ],
            ),
          ],
          exploreShelves: [
            // Video shelf to be discarded
            const HomeSection(
              title: 'New music videos',
              items: [
                Track(id: 'v1', title: 'Song Official Video', artistName: 'Artist 1', albumName: 'Album', durationMs: 180000, sourceProviderId: 'youtube'),
              ],
            ),
            // New releases shelf
            const HomeSection(
              title: 'New releases',
              items: [
                Track(id: 'nr1', title: 'Release 1', artistName: 'Artist X', albumName: 'Album X', durationMs: 195000, sourceProviderId: 'youtube'),
                Track(id: 'nr2', title: 'Release 2', artistName: 'Artist Y', albumName: 'Album Y', durationMs: 240000, sourceProviderId: 'youtube'),
              ],
            ),
            // Albums for you
            const HomeSection(
              title: 'Albums for you',
              items: [
                Album(id: 'a1', title: 'Album One', artistName: 'Artist A', sourceProviderId: 'youtube'),
                Album(id: 'a2', title: 'Album Two', artistName: 'Artist B', sourceProviderId: 'youtube'),
              ],
            ),
          ],
        ),
      );

      final feed = await repo.unifiedHomeFeed();

      // v3.0 separates video tracks into a dedicated 'Music Videos' shelf while keeping audio shelves clean
      final nonVideoAudioShelves = feed.sections.where((s) => s.title != 'Music Videos').toList();
      expect(nonVideoAudioShelves.any((s) => s.title.toLowerCase().contains('new music videos')), isFalse);

      // Verify strict ordering of core audio shelves + Music Videos at end
      expect(nonVideoAudioShelves.length, 5);
      expect(nonVideoAudioShelves[0].title, 'Trending');
      expect(nonVideoAudioShelves[1].title, 'New releases');
      expect(nonVideoAudioShelves[2].title, 'Albums for you');
      expect(nonVideoAudioShelves[3].title, 'Playlists for you');
      expect(nonVideoAudioShelves[4].title, 'Charts');
      expect(feed.sections.last.title, 'Music Videos');

      // Verify Trending shelf filtered out the 3-hour looped jukebox and deduplicated versions
      final trendingItems = nonVideoAudioShelves[0].items;
      expect(trendingItems.length, 2);
      expect((trendingItems[0] as Track).title, 'Valid Song');
      expect((trendingItems[1] as Track).title, 'Valid Song 2');
    });

    testWidgets('4.3 ArgonScrollableShelf provides horizontal scrollable container', (tester) async {
      final scrollController = ScrollController();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ArgonScrollableShelf(
              height: 200,
              controller: scrollController,
              child: ListView.builder(
                controller: scrollController,
                scrollDirection: Axis.horizontal,
                itemCount: 20,
                itemExtent: 150,
                itemBuilder: (context, index) {
                  return Container(
                    width: 150,
                    margin: const EdgeInsets.all(8),
                    color: Colors.blue,
                    child: Text('Card $index'),
                  );
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Card 0'), findsOneWidget);
      expect(find.text('Card 1'), findsOneWidget);
      expect(find.byType(ArgonScrollableShelf), findsOneWidget);
    });
  });
}
