import 'dart:io';
import 'dart:ui' as ui;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:argonmusic/core/database/app_database.dart';
import 'package:argonmusic/core/settings/app_settings.dart';
import 'package:argonmusic/core/theme/argon_theme.dart';
import 'package:argonmusic/domain/genres/genre_universe_models.dart';
import 'package:argonmusic/domain/genres/genre_universe_service.dart';
import 'package:argonmusic/domain/models/genre_models.dart';
import 'package:argonmusic/domain/providers/youtube_music_provider.dart';
import 'package:argonmusic/presentation/controllers/player_controller.dart';
import 'package:argonmusic/presentation/widgets/explore/genre_universe_map.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;
  late PlayerController controller;

  Widget wrap(Widget child, ArgonThemeData themeData) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: themeData.toMaterialTheme(),
      home: ArgonTheme(
        theme: themeData,
        child: Scaffold(body: child),
      ),
    );
  }

  Future<void> capturePng(
    WidgetTester tester,
    GlobalKey key,
    String path,
  ) async {
    await tester.runAsync(() async {
      final boundary =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 1.0);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      final file = File(path);
      await file.parent.create(recursive: true);
      await file.writeAsBytes(bytes!.buffer.asUint8List());
    });
  }

  setUp(() {
    AppSettings().setReduceMotion(true);
    db = AppDatabase(NativeDatabase.memory());
    controller = PlayerController(startPolling: false, db: db);
  });

  tearDown(() async {
    AppSettings().setReduceMotion(false);
    controller.dispose();
    await db.close();
  });

  group('PATCH_FIXES_2 Part 7: Genre Universe Map', () {
    test('1. Layout determinism, sourced Indian/Global families, shortest path & SQLite persistence', () async {
      final catalog = YouTubeMusicProvider.staticGenreCatalog;
      final seeds = {'Hindi': 4.5, 'Lo-fi': 3.5};

      final g1 = GenreUniverseService.buildSourcedGraph(
        genres: catalog,
        seedGenres: seeds,
      );
      final g2 = GenreUniverseService.buildSourcedGraph(
        genres: catalog,
        seedGenres: seeds,
      );

      expect(g1.nodes.length, greaterThanOrEqualTo(35));
      expect(g1.edges, isNotEmpty);

      // Bit-for-bit identical coordinates across runs
      for (int i = 0; i < g1.nodes.length; i++) {
        expect(g1.nodes[i].id, equals(g2.nodes[i].id));
        expect(g1.nodes[i].x, equals(g2.nodes[i].x));
        expect(g1.nodes[i].y, equals(g2.nodes[i].y));
      }

      // Indian music cluster & listener affinity
      final hindi = g1.nodeMap['hindi'];
      expect(hindi, isNotNull);
      expect(hindi!.family, equals('Indian Music'));
      expect(hindi.userAffinity, greaterThan(0.5));

      // Shortest path between two genres
      final path = GenreUniverseService.findShortestPath(g1, 'hindi', 'chill');
      expect(path.length, greaterThanOrEqualTo(2));
      expect(path.first, equals('hindi'));
      expect(path.last, equals('chill'));

      // Surprise me
      final surprise = GenreUniverseService.pickSurpriseGenre(g1, seed: 42);
      expect(surprise, isNotNull);

      // SQLite cache round-trip
      await db.saveGenreUniverseCache('test_universe', g1.toJsonString());
      final cached = await db.getGenreUniverseCache('test_universe');
      expect(cached, isNotNull);
      final restored = GenreUniverseGraph.fromJsonString(cached!.payloadJson);
      expect(restored.nodes.length, equals(g1.nodes.length));
      expect(restored.nodeMap['hindi']!.x, equals(hindi.x));
    });

    test('2. Hit-testing & 2,000-node 60-frame paint benchmark (< 16.6ms/frame)', () {
      final manyGenres = List.generate(
        2000,
        (i) => GenreItem(
          title: 'Genre Star $i',
          browseId: 'FEmusic_moods_and_genres_category',
          params: 'p_$i',
          category: i % 3 == 0 ? 'Moods and activities' : 'All genres',
        ),
      );

      final swLayout = Stopwatch()..start();
      final largeGraph = GenreUniverseService.buildSourcedGraph(
        genres: manyGenres,
        seedGenres: {'Genre Star 0': 4.0, 'Genre Star 15': 3.0},
      );
      swLayout.stop();
      expect(largeGraph.nodes.length, equals(2000));

      // Verify deterministic hit testing on a visible node
      final target = largeGraph.nodes.first;
      const viewport = Size(1280, 800);
      const zoom = 1.0;
      final pan = Offset(-target.x * zoom, -target.y * zoom);
      final screenCenter = GenreUniversePainter.worldToScreen(
        target.x,
        target.y,
        viewport,
        pan,
        zoom,
      );
      final hit = GenreUniversePainter.hitTestNode(
        largeGraph,
        screenCenter,
        viewport,
        pan,
        zoom,
      );
      expect(hit?.id, equals(target.id));

      // Benchmark 60 full paint passes with spatial culling active
      final painter = GenreUniversePainter(
        graph: largeGraph,
        pan: pan,
        zoom: zoom,
        selectedId: target.id,
        hoveredId: null,
        myUniverseOnly: false,
        highlightedPath: const [],
        theme: ArgonThemeData.dark(),
      );

      final swPaint = Stopwatch()..start();
      for (int frame = 0; frame < 60; frame++) {
        final recorder = ui.PictureRecorder();
        final canvas = Canvas(recorder);
        painter.paint(canvas, viewport);
        recorder.endRecording().dispose();
      }
      swPaint.stop();
      final avgMs = swPaint.elapsedMicroseconds / 1000.0 / 60.0;
      debugPrint(
        '[GenreUniverse Benchmark] 2,000 nodes layout=${swLayout.elapsedMilliseconds}ms, avgPaint=${avgMs.toStringAsFixed(2)}ms/frame',
      );
      expect(avgMs, lessThan(16.6));
    });

    testWidgets('3. Interactive search fly-to, Legend, My Universe, preview card & multi-theme screenshots', (tester) async {
      final graph = GenreUniverseService.buildSourcedGraph(
        genres: YouTubeMusicProvider.staticGenreCatalog,
        seedGenres: {'Hindi': 4.5, 'Electronic': 4.0, 'Lo-fi': 3.5},
      );

      final auroraTheme = ArgonThemeData.auroraDark();
      final lightTheme = ArgonThemeData.light();

      // A. Desktop 1280x800 in Aurora theme
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final mapKey = GlobalKey<GenreUniverseMapState>();
      final shotKey = GlobalKey();
      await tester.pumpWidget(
        wrap(
          RepaintBoundary(
            key: shotKey,
            child: GenreUniverseMap(
              key: mapKey,
              controller: controller,
              graph: graph,
            ),
          ),
          auroraTheme,
        ),
      );
      await tester.pumpAndSettle();

      // Search & fly to "Hindi"
      await tester.enterText(find.byKey(const Key('genre_universe_search')), 'Hindi');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(mapKey.currentState!.selectedIdForTesting, equals('hindi'));
      expect(find.text('Play'), findsOneWidget);
      expect(find.text('Shuffle'), findsOneWidget);
      expect(find.text('Open Genre'), findsOneWidget);

      // Open Legend
      await tester.tap(find.text('Legend'));
      await tester.pumpAndSettle();
      expect(find.text('Universe Legend'), findsOneWidget);

      await capturePng(
        tester,
        shotKey,
        '../docs/screenshots/part7_genre_universe_desktop_aurora.png',
      );

      // B. Mobile 390x844 in Default Light theme
      tester.view.physicalSize = const Size(390, 844);
      await tester.pumpWidget(
        wrap(
          RepaintBoundary(
            key: shotKey,
            child: GenreUniverseMap(
              controller: controller,
              graph: graph,
            ),
          ),
          lightTheme,
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('My universe'));
      await tester.pumpAndSettle();
      await capturePng(
        tester,
        shotKey,
        '../docs/screenshots/part7_genre_universe_mobile_light.png',
      );

      // C. TV 1920x1080 in Aurora theme
      tester.view.physicalSize = const Size(1920, 1080);
      await tester.pumpWidget(
        wrap(
          RepaintBoundary(
            key: shotKey,
            child: GenreUniverseMap(
              controller: controller,
              graph: graph,
            ),
          ),
          auroraTheme,
        ),
      );
      await tester.pumpAndSettle();
      await capturePng(
        tester,
        shotKey,
        '../docs/screenshots/part7_genre_universe_tv_aurora.png',
      );
    });
  });
}
