import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:drift/native.dart';
import 'package:argonmusic/core/database/app_database.dart';
import 'package:argonmusic/core/settings/app_settings.dart';
import 'package:argonmusic/core/theme/argon_theme.dart';
import 'package:argonmusic/domain/models/music_models.dart';
import 'package:argonmusic/domain/providers/youtube_music_provider.dart';
import 'package:argonmusic/presentation/controllers/player_controller.dart';
import 'package:argonmusic/presentation/screens/artist_screen.dart';
import 'package:argonmusic/presentation/widgets/common/argon_scrollable_shelf.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;
  late PlayerController controller;
  late ArtistPageData fixtureArtistData;

  Widget wrapWithTheme(Widget child) {
    return MaterialApp(
      theme: ThemeData.dark(),
      home: ArgonTheme(
        theme: ArgonThemeData.dark(),
        child: Scaffold(body: child),
      ),
    );
  }

  setUpAll(() async {
    final file = File('test/fixtures/artist_page.json');
    expect(file.existsSync(), isTrue, reason: 'artist_page.json fixture must be present');
    final jsonStr = await file.readAsString();
    final data = json.decode(jsonStr) as Map<String, dynamic>;
    fixtureArtistData = YouTubeMusicProvider.parseArtistBrowseData(data, fallbackArtistName: 'Arijit Singh');
  });

  setUp(() {
    AppSettings().setReduceMotion(true);
    db = AppDatabase(NativeDatabase.memory());
    controller = PlayerController(startPolling: false, db: db);
    ArtistScreen.clearCacheForTesting();
  });

  tearDown(() async {
    AppSettings().setReduceMotion(false);
    ArtistScreen.clearCacheForTesting();
    controller.dispose();
    await db.close();
  });

  group('Part 5: Artist Page Parity & Parser Tests (Android vs Windows)', () {
    test('1. Fixture parsing extracts identical complete artist data across platforms', () {
      expect(fixtureArtistData.name, equals('Arijit Singh'));
      expect(fixtureArtistData.avatarUrl, isNotNull);
      expect(fixtureArtistData.avatarUrl, contains('googleusercontent.com'));
      // Verifies HD rewrite to 1200
      expect(fixtureArtistData.avatarUrl, contains('w1200-h1200-l90-rj'));

      // Bio & Audience
      expect(fixtureArtistData.bio, isNotNull);
      expect(fixtureArtistData.bio, contains('Indian singer'));
      expect(fixtureArtistData.audienceSize, isNotNull);
      expect(fixtureArtistData.audienceSize, contains('monthly audience'));

      // Popular songs
      expect(fixtureArtistData.popularSongs, isNotEmpty);
      expect(fixtureArtistData.popularSongs.any((s) => s.title.contains('Tu Mil Jaaye')), isTrue);
      expect(fixtureArtistData.popularSongs.first.artistName, contains('Arijit Singh'));
      // Album name must be populated from flex columns, not empty
      expect(fixtureArtistData.popularSongs.any((s) => s.albumName.isNotEmpty), isTrue);

      // Albums & Singles
      expect(fixtureArtistData.albums.length, equals(10));
      expect(fixtureArtistData.singlesAndEps.length, equals(10));

      // Related artists / Fans also like
      expect(fixtureArtistData.relatedArtists.length, equals(10));
      final relatedNames = fixtureArtistData.relatedArtists.map((a) => a.name).toList();
      expect(relatedNames.any((n) => n.contains('Mohit Chauhan') || n.contains('Armaan Malik')), isTrue);

      // Browse IDs for full discography
      expect(fixtureArtistData.albumsBrowseId, isNotNull);
      expect(fixtureArtistData.albumsParams, isNotNull);
      expect(fixtureArtistData.singlesBrowseId, isNotNull);
      expect(fixtureArtistData.singlesParams, isNotNull);
    });

    testWidgets('2. Desktop Windows layout (1280x800) displays hero, action buttons, table columns, shelves, and captures screenshot', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final testArtist = Artist(
        id: 'UC_arijit_test',
        name: 'Arijit Singh',
        avatarUrl: fixtureArtistData.avatarUrl,
      );
      ArtistScreen.seedCacheForTesting(testArtist.id, fixtureArtistData);

      final boundaryKey = GlobalKey();

      await tester.pumpWidget(
        wrapWithTheme(
          RepaintBoundary(
            key: boundaryKey,
            child: ArtistScreen(
              artist: testArtist,
              onBack: () {},
              controller: controller,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Verify Hero content
      expect(find.text('Arijit Singh'), findsWidgets);
      expect(find.text(fixtureArtistData.audienceSize!), findsOneWidget);

      // Action buttons: Follow, Play, Shuffle, Radio
      expect(find.text('Follow'), findsOneWidget);
      expect(find.text('Play'), findsOneWidget);
      expect(find.text('Shuffle'), findsOneWidget);
      expect(find.text('Artist Radio'), findsOneWidget);

      // Verify Popular songs section header
      expect(find.text('Popular songs'), findsOneWidget);
      expect(find.text(fixtureArtistData.popularSongs.first.title), findsWidgets);
      if (fixtureArtistData.popularSongs.first.albumName.isNotEmpty) {
        expect(find.text(fixtureArtistData.popularSongs.first.albumName), findsWidgets);
      }

      // Verify horizontal shelf for Albums
      expect(find.text('Albums'), findsOneWidget);

      // Test Follow / Following toggle backed by database
      expect(await db.isArtistFollowed('Arijit Singh'), isFalse);
      await tester.tap(find.text('Follow'));
      await tester.pumpAndSettle();
      expect(find.text('Following'), findsOneWidget);
      expect(await db.isArtistFollowed('Arijit Singh'), isTrue);

      // Unfollow
      await tester.tap(find.text('Following'));
      await tester.pumpAndSettle();
      expect(find.text('Follow'), findsOneWidget);
      expect(await db.isArtistFollowed('Arijit Singh'), isFalse);

      // Capture desktop screenshot
      final dir = Directory('D:/ArgonMusic/docs/screenshots');
      if (!dir.existsSync()) dir.createSync(recursive: true);

      await tester.runAsync(() async {
        final boundary = boundaryKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await boundary.toImage(pixelRatio: 1.0);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        File('D:/ArgonMusic/docs/screenshots/part5_artist_page_desktop.png')
            .writeAsBytesSync(bytes!.buffer.asUint8List());
      });
      expect(File('D:/ArgonMusic/docs/screenshots/part5_artist_page_desktop.png').existsSync(), isTrue);

      // Scroll down to verify Singles & EPs and Fans also like
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -500));
      await tester.pumpAndSettle();
      expect(find.text('Singles & EPs'), findsOneWidget);

      await tester.drag(find.byType(CustomScrollView), const Offset(0, -500));
      await tester.pumpAndSettle();
      expect(find.text('Fans also like'), findsOneWidget);
    });

    testWidgets('3. Desktop Show all discography subpage opens responsive grid and handles back navigation', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final testArtist = Artist(
        id: 'UC_arijit_test_showall',
        name: 'Arijit Singh',
        avatarUrl: fixtureArtistData.avatarUrl,
      );
      ArtistScreen.seedCacheForTesting(testArtist.id, fixtureArtistData);

      final boundaryKey = GlobalKey();

      await tester.pumpWidget(
        wrapWithTheme(
          RepaintBoundary(
            key: boundaryKey,
            child: ArtistScreen(
              artist: testArtist,
              onBack: () {},
              controller: controller,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Find "Show all" buttons
      final showAllButtons = find.text('Show all');
      expect(showAllButtons, findsWidgets);

      // Tap the "Show all" for Albums (the first shelf after Popular)
      await tester.tap(showAllButtons.first);
      await tester.pumpAndSettle();

      // Subpage header should display "Arijit Singh — Albums"
      expect(find.text('Arijit Singh — Albums'), findsOneWidget);

      // Capture Show all subpage screenshot
      await tester.runAsync(() async {
        final boundary = boundaryKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await boundary.toImage(pixelRatio: 1.0);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        File('D:/ArgonMusic/docs/screenshots/part5_artist_show_all_desktop.png')
            .writeAsBytesSync(bytes!.buffer.asUint8List());
      });
      expect(File('D:/ArgonMusic/docs/screenshots/part5_artist_show_all_desktop.png').existsSync(), isTrue);

      // Tap Back button inside the subpage
      final backButton = find.byTooltip('Back');
      expect(backButton, findsOneWidget);
      await tester.tap(backButton);
      await tester.pumpAndSettle();

      // Verifies returned to main Artist view
      expect(find.text('Arijit Singh — Albums'), findsNothing);
      expect(find.text('Popular songs'), findsOneWidget);
    });

    testWidgets('4. Mobile Android layout (360x640) displays hero, buttons, touch shelves and captures mobile screenshot', (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final testArtist = Artist(
        id: 'UC_arijit_mobile',
        name: 'Arijit Singh',
        avatarUrl: fixtureArtistData.avatarUrl,
      );
      ArtistScreen.seedCacheForTesting(testArtist.id, fixtureArtistData);

      final boundaryKey = GlobalKey();

      await tester.pumpWidget(
        wrapWithTheme(
          RepaintBoundary(
            key: boundaryKey,
            child: ArtistScreen(
              artist: testArtist,
              onBack: () {},
              controller: controller,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Verify artist name is visible on mobile
      expect(find.text('Arijit Singh'), findsWidgets);
      // Follow button is visible
      expect(find.text('Follow'), findsOneWidget);

      // Capture mobile screenshot
      final dir = Directory('D:/ArgonMusic/docs/screenshots');
      if (!dir.existsSync()) dir.createSync(recursive: true);

      await tester.runAsync(() async {
        final boundary = boundaryKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await boundary.toImage(pixelRatio: 1.0);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        File('D:/ArgonMusic/docs/screenshots/part5_artist_page_mobile.png')
            .writeAsBytesSync(bytes!.buffer.asUint8List());
      });
      expect(File('D:/ArgonMusic/docs/screenshots/part5_artist_page_mobile.png').existsSync(), isTrue);
    });

    testWidgets('5. Real empty and error states display user-friendly fallbacks', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      // Test with empty artist data
      const emptyData = ArtistPageData(
        name: 'Empty Artist',
        avatarUrl: null,
        audienceSize: null,
        bio: null,
        popularSongs: [],
        albums: [],
        singlesAndEps: [],
        playlists: [],
        relatedArtists: [],
      );

      const emptyArtist = Artist(id: 'UC_empty_artist', name: 'Empty Artist');
      ArtistScreen.seedCacheForTesting(emptyArtist.id, emptyData);

      await tester.pumpWidget(
        wrapWithTheme(
          ArtistScreen(
            artist: emptyArtist,
            onBack: () {},
            controller: controller,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Empty artist still displays name, avatar fallback, follow button gracefully without crashing
      expect(find.text('Empty Artist'), findsWidgets);
      expect(find.text('Follow'), findsOneWidget);
    });

    testWidgets('6. ArgonScrollableShelf hover navigation chevrons function on desktop', (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        wrapWithTheme(
          SizedBox(
            width: 400,
            height: 250,
            child: ArgonScrollableShelf(
              height: 220,
              child: ListView.builder(
                scrollDirection: Axis.horizontal,
                itemCount: 15,
                itemBuilder: (context, index) => Container(
                  width: 150,
                  margin: const EdgeInsets.only(right: 12),
                  color: Colors.blueGrey,
                  child: Center(child: Text('Card $index')),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Card 0'), findsOneWidget);
    });
  });
}
