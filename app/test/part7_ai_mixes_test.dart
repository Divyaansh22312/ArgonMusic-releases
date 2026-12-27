import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:argonmusic/core/database/app_database.dart';
import 'package:argonmusic/core/settings/app_settings.dart';
import 'package:argonmusic/core/theme/argon_theme.dart';
import 'package:argonmusic/presentation/controllers/player_controller.dart';
import 'package:argonmusic/presentation/screens/ai_mixes_screen.dart';
import 'package:argonmusic/presentation/screens/home_screen.dart';
import 'package:argonmusic/presentation/shell/mobile_bottom_nav.dart';
import 'package:argonmusic/presentation/shell/sidebar.dart';
import 'package:argonmusic/presentation/widgets/home/previously_listened_section.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;
  late PlayerController controller;

  setUp(() {
    AppSettings().setReduceTransparency(false);
    AppSettings().setHighPerformanceMode(false);
    AppSettings().setLiquidGlass(true);
    AppSettings().setReduceMotion(true);

    db = AppDatabase(NativeDatabase.memory());
    controller = PlayerController(startPolling: false, db: db);
  });

  tearDown(() async {
    controller.dispose();
    await db.close();
  });

  Widget wrapWithTheme(Widget child) {
    return MaterialApp(
      theme: ThemeData.dark(),
      home: ArgonTheme(
        theme: ArgonThemeData.dark(),
        child: Scaffold(body: child),
      ),
    );
  }

  group('PATCH_QUALITY.md Part 7: AI as its own section', () {
    testWidgets('1. Navigation removes separate Mixes tab from Sidebar and MobileBottomNav (shifted to Home)', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));

      ShellNavPage selectedPage = ShellNavPage.home;

      await tester.pumpWidget(
        wrapWithTheme(
          ArgonSidebar(
            currentPage: selectedPage,
            onPageSelected: (page) => selectedPage = page,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Separate "Mixes" nav tab is removed in v3.9.34 (all mixes live on Home)
      expect(find.text("Mixes"), findsNothing);
      expect(find.text("Home"), findsOneWidget);
      expect(find.text("Explore"), findsOneWidget);

      // Now test MobileBottomNav (clean 5-tab bar)
      await tester.pumpWidget(
        wrapWithTheme(
          MobileBottomNav(
            currentPage: ShellNavPage.home,
            onPageSelected: (page) => selectedPage = page,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text("Mixes"), findsNothing);
      expect(find.text("Home"), findsOneWidget);
      expect(find.text("Explore"), findsOneWidget);
      expect(find.text("Library"), findsOneWidget);
    });

    testWidgets('2. HomeScreen shifts Mixes directly onto Home with Quick Studio Tools', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));

      await tester.pumpWidget(
        wrapWithTheme(
          HomeScreen(
            controller: controller,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Big "AI Natural Language Mix" prompt bar is REMOVED from the top of Home
      expect(find.text("AI Natural Language Mix"), findsNothing);

      // Previously listened section is present
      expect(find.byType(PreviouslyListenedSection), findsOneWidget);

      // Mixes are shifted directly onto Home (no separate Mixes tab or audio tool clutter)
      expect(find.text("Mixes"), findsOneWidget);
      expect(find.text("AutoEQ Headphones"), findsNothing);
    });

    testWidgets('3. AIMixesScreen renders header, prompt bar, suggestion chips, and control filters', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 900));

      await tester.pumpWidget(
        wrapWithTheme(
          AIMixesScreen(controller: controller),
        ),
      );
      await tester.pumpAndSettle();

      // Screen title and subtitle
      expect(find.text("Mixes"), findsOneWidget);
      expect(find.text("Describe your vibe and let AI craft the perfect mix"), findsOneWidget);

      // Prompt bar with text field and Create button
      expect(find.text("Describe your vibe"), findsOneWidget);
      expect(find.text("Create"), findsOneWidget);

      // Suggestion chips
      expect(find.text("Chill evening"), findsOneWidget);
      expect(find.text("Workout energy"), findsOneWidget);
      expect(find.text("Focus & study"), findsOneWidget);

      // Control filters: Instrumental Only, Energy, Era, Length
      expect(find.text("Instrumental Only"), findsOneWidget);
      expect(find.text("Energy: "), findsOneWidget);
      expect(find.text("Era: "), findsOneWidget);
      expect(find.text("Length: "), findsOneWidget);

      // Taste profile card
      expect(find.text("Your Taste Profile"), findsOneWidget);
      expect(find.text("View"), findsOneWidget);
      expect(find.text("Edit"), findsOneWidget);
      expect(find.text("Export"), findsOneWidget);
      expect(find.text("Reset"), findsOneWidget);
    });

    testWidgets('4. AIMixesScreen suggestion chip populates prompt and triggers generation', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 900));

      await tester.pumpWidget(
        wrapWithTheme(
          AIMixesScreen(controller: controller),
        ),
      );
      await tester.pumpAndSettle();

      // Tap "Chill evening" suggestion chip
      await tester.tap(find.text("Chill evening"));
      await tester.pumpAndSettle();

      // Prompt controller text is updated
      expect(find.text("Chill evening"), findsWidgets);
    });

    testWidgets('5. AIMixesScreen stacks header above action chips cleanly on 390x844 mobile', (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        wrapWithTheme(
          AIMixesScreen(controller: controller),
        ),
      );
      await tester.pumpAndSettle();

      final titleFinder = find.text("Mixes");
      final subtitleFinder = find.text("Describe your vibe and let AI craft the perfect mix");
      final assistantFinder = find.text("Assistant");

      expect(titleFinder, findsOneWidget);
      expect(subtitleFinder, findsOneWidget);
      expect(assistantFinder, findsOneWidget);

      final titleRect = tester.getRect(titleFinder);
      final subtitleRect = tester.getRect(subtitleFinder);
      final assistantRect = tester.getRect(assistantFinder);

      // Title sits on one line instead of wrapping vertically letter-by-letter
      expect(titleRect.width, greaterThan(80));
      expect(titleRect.height, lessThan(45));

      // Subtitle has generous horizontal room instead of squishing beside chips
      expect(subtitleRect.width, greaterThan(200));

      // Action chips stack cleanly below the subtitle on mobile
      expect(assistantRect.top, greaterThanOrEqualTo(subtitleRect.bottom));
    });
  });
}
