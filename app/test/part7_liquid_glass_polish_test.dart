import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:argonmusic/core/database/app_database.dart';
import 'package:argonmusic/core/settings/app_settings.dart';
import 'package:argonmusic/core/theme/argon_colors.dart';
import 'package:argonmusic/core/widgets/argon_liquid_glass.dart';
import 'package:argonmusic/core/widgets/argon_shell_backdrop.dart';
import 'package:argonmusic/core/widgets/glass_container.dart';
import 'package:argonmusic/domain/models/music_models.dart';
import 'package:argonmusic/presentation/controllers/player_controller.dart';
import 'package:argonmusic/presentation/shell/bottom_player_bar.dart';
import 'package:argonmusic/presentation/shell/mobile_bottom_nav.dart';
import 'package:argonmusic/presentation/shell/mobile_mini_player.dart';
import 'package:argonmusic/presentation/shell/sidebar.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;
  late PlayerController controller;

  setUp(() {
    AppSettings().setReduceTransparency(false);
    AppSettings().setHighPerformanceMode(false);
    AppSettings().setLiquidGlass(true);
    AppSettings().setReduceMotion(true); // Fast test execution

    db = AppDatabase(NativeDatabase.memory());
    controller = PlayerController(startPolling: false, db: db);
  });

  tearDown(() async {
    controller.dispose();
    await db.close();
  });

  group('Part 7: ArgonShellBackdrop (Shared Pre-Blurred Ambient Texture)', () {
    testWidgets('Renders ambient bloom canvas when transparency is enabled', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ArgonShellBackdrop(
              controller: controller,
              child: const Center(child: Text("App Content")),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text("App Content"), findsOneWidget);
      expect(find.byType(CustomPaint), findsWidgets);
    });

    testWidgets('Degrades to flat ColoredBox when Reduce Transparency or High Performance is active', (tester) async {
      AppSettings().setReduceTransparency(true);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ArgonShellBackdrop(
              controller: controller,
              child: const Center(child: Text("Flat Content")),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text("Flat Content"), findsOneWidget);
      // Finds the flat background ColoredBox
      final coloredBoxFinder = find.byWidgetPredicate(
        (w) => w is ColoredBox && w.color == ArgonColors.background,
      );
      expect(coloredBoxFinder, findsOneWidget);
    });
  });

  group('Part 7: ArgonLiquidGlassSurface (Specular Non-Blur Glass Surface)', () {
    testWidgets('Renders custom liquid glass painter with specular sheen and gradient border', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: ArgonLiquidGlassSurface(
                width: 200,
                height: 100,
                borderRadius: BorderRadius.circular(16),
                child: const Text("Liquid Glass Card"),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text("Liquid Glass Card"), findsOneWidget);
      final surfacePaintFinder = find.byWidgetPredicate(
        (w) => w is CustomPaint && w.painter.runtimeType.toString().contains('LiquidGlassPainter'),
      );
      expect(surfacePaintFinder, findsOneWidget);
    });

    testWidgets('Falls back to solid container without custom paint when High Performance mode is on', (tester) async {
      AppSettings().setHighPerformanceMode(true);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: ArgonLiquidGlassSurface(
                width: 200,
                height: 100,
                borderRadius: BorderRadius.circular(16),
                child: const Text("Solid Mode"),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text("Solid Mode"), findsOneWidget);
      // In high performance mode, no LiquidGlassPainter is used
      final surfacePaintFinder = find.byWidgetPredicate(
        (w) => w is CustomPaint && w.painter.runtimeType.toString().contains('LiquidGlassPainter'),
      );
      expect(surfacePaintFinder, findsNothing);
    });
  });

  group('Part 7: GlassContainer Budget & BackdropFilter Rules', () {
    testWidgets('Uses non-blur ArgonLiquidGlassSurface when useBackdropFilter is false', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Center(
              child: GlassContainer(
                useBackdropFilter: false,
                child: Text("Zero Blur Card"),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text("Zero Blur Card"), findsOneWidget);
      expect(find.byType(BackdropFilter), findsNothing);
      expect(find.byType(ArgonLiquidGlassSurface), findsOneWidget);
    });

    testWidgets('Uses BackdropFilter only on small bars when requested and liquidGlass is true', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Center(
              child: GlassContainer(
                useBackdropFilter: true,
                blurSigma: 16.0,
                child: Text("Floating Bar"),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text("Floating Bar"), findsOneWidget);
      expect(find.byType(BackdropFilter), findsOneWidget);
    });

    testWidgets('Automatically disables BackdropFilter when Reduce Transparency is toggled on', (tester) async {
      AppSettings().setReduceTransparency(true);

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Center(
              child: GlassContainer(
                useBackdropFilter: true,
                blurSigma: 16.0,
                child: Text("Disabled Blur"),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text("Disabled Blur"), findsOneWidget);
      expect(find.byType(BackdropFilter), findsNothing);
    });
  });

  group('Part 7: MobileBottomNav Morphing Fluid Capsule', () {
    testWidgets('Renders floating nav pill with morphing fluid capsule at 390x844', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      ShellNavPage activePage = ShellNavPage.home;

      await tester.pumpWidget(
        StatefulBuilder(
          builder: (context, setState) {
            return MaterialApp(
              home: Scaffold(
                bottomNavigationBar: MobileBottomNav(
                  currentPage: activePage,
                  onPageSelected: (page) => setState(() => activePage = page),
                ),
              ),
            );
          },
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text("Home"), findsOneWidget);
      expect(find.text("Explore"), findsOneWidget);
      expect(find.text("Library"), findsOneWidget);
      expect(find.text("Search"), findsOneWidget);
      expect(find.text("Settings"), findsOneWidget);

      // Verify active morphing capsule is present
      expect(find.byType(AnimatedPositioned), findsOneWidget);

      // Tap on Library tab (index 2)
      await tester.tap(find.text("Library"));
      await tester.pumpAndSettle();

      expect(activePage, ShellNavPage.library);
    });
  });

  group('Part 7: Player Bars Surface Budget & Real Values', () {
    testWidgets('ArgonBottomPlayerBar renders with controlled BackdropFilter and real text', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              height: 98,
              child: ArgonBottomPlayerBar(
                controller: controller,
                onOpenSignalPath: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text("No Track Playing"), findsOneWidget);
      expect(find.text("Select a track to start"), findsOneWidget);
      expect(find.byType(BackdropFilter), findsOneWidget);
    });

    testWidgets('MobileMiniPlayer renders with controlled BackdropFilter when track is loaded', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      // Seed and play a track
      const testTrack = Track(
        id: 'test_t1',
        title: 'Liquid Glass Anthem',
        artistName: 'Argon Sound',
        albumName: 'Argon Glass EP',
        durationMs: 210000,
        sourceProviderId: 'local',
        isLossless: true,
      );
      await controller.playQueue([testTrack]);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MobileMiniPlayer(
              controller: controller,
              onOpenFullscreen: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text("Liquid Glass Anthem"), findsOneWidget);
      expect(find.text("Argon Sound"), findsOneWidget);
      expect(find.byType(BackdropFilter), findsOneWidget);
    });
  });
}
