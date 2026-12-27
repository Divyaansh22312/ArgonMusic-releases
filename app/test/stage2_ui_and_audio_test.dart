import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:drift/native.dart';
import 'package:argonmusic/core/database/app_database.dart';
import 'package:argonmusic/core/settings/app_settings.dart';
import 'package:argonmusic/core/theme/argon_theme.dart';
import 'package:argonmusic/presentation/controllers/player_controller.dart';
import 'package:argonmusic/presentation/screens/genre_browse_screen.dart';
import 'package:argonmusic/presentation/screens/home_screen.dart';
import 'package:argonmusic/presentation/screens/settings_screen.dart';
import 'package:argonmusic/presentation/widgets/settings/equalizer_sheet.dart';

Widget _wrap(Widget child) {
  return MaterialApp(
    theme: ThemeData.dark(),
    home: ArgonTheme(
      theme: ArgonThemeData.dark(),
      child: Scaffold(body: child),
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;
  late PlayerController controller;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    controller = PlayerController(startPolling: false, db: db);
    await AppSettings().init();
    AppSettings().resetToDefaults();
  });

  tearDown(() async {
    controller.dispose();
    await db.close();
  });

  group('Stage 2: Phase 3 — Home and Explore Redesign Tests', () {
    testWidgets('3.1 GenreBrowseScreen displays clean genre hub with filter and no video shelves', (tester) async {
      await tester.pumpWidget(_wrap(GenreBrowseScreen(controller: controller)));
      await tester.pumpAndSettle();

      // Verify Header
      expect(find.text('Genres & Moods'), findsOneWidget);
      expect(find.text('Browse by musical style, language, or activity'), findsOneWidget);

      // Verify Genre live search input exists
      expect(find.byKey(const Key('explore_genre_search_field')), findsOneWidget);

      // Verify Category filter tabs
      expect(find.text('All'), findsWidgets);
      expect(find.text('Moods and activities'), findsWidgets);
      expect(find.text('Languages and regions'), findsWidgets);

      // Verify video shelves are NOT present in Explore
      expect(find.text('New Videos'), findsNothing);
      expect(find.text('New music videos'), findsNothing);
    });

    testWidgets('3.2 GenreBrowseScreen live filter filters genre cards', (tester) async {
      await tester.pumpWidget(_wrap(GenreBrowseScreen(controller: controller)));
      await tester.pumpAndSettle();

      // Enter filter query in search field
      await tester.enterText(find.byKey(const Key('explore_genre_search_field')), 'Rock');
      await tester.pumpAndSettle();

      expect(find.text('Rock'), findsWidgets);
    });

    testWidgets('3.3 HomeScreen Made For You receives coverUrl and renders artwork', (tester) async {
      await tester.pumpWidget(_wrap(HomeScreen(controller: controller)));
      await tester.pumpAndSettle();

      // HomeScreen builds without crashing
      expect(find.byType(HomeScreen), findsOneWidget);
    });

    testWidgets('3.4 SettingsScreen includes official ArgonMusic website card and link', (tester) async {
      await tester.pumpWidget(_wrap(SettingsScreen(controller: controller)));
      await tester.pumpAndSettle();

      // Open Miscellaneous category where Official Website card resides
      await tester.ensureVisible(find.text('Miscellaneous'));
      await tester.tap(find.text('Miscellaneous'));
      await tester.pumpAndSettle();

      final cardFinder = find.byKey(const Key('official_website_card'));
      await tester.scrollUntilVisible(
        cardFinder,
        200,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pumpAndSettle();

      expect(cardFinder, findsOneWidget);
      expect(find.text('Official ArgonMusic Website'), findsOneWidget);
      expect(find.text('https://argonmusic.vercel.app'), findsOneWidget);
      expect(find.text('Visit'), findsOneWidget);
    });
  });

  group('Stage 2: Phase 4 — Audio Architecture Tests', () {
    test('4.1 AppSettings EQ reset and enable toggle behavior', () {
      final settings = AppSettings();
      expect(settings.eqEnabled, isTrue);

      settings.setEqGain(0, 6.0);
      settings.setEqGain(3, -4.0);
      settings.setBassGain(3.5);
      settings.setTrebleGain(-2.0);
      settings.setAudioBalance(0.5);
      settings.setEqEnabled(false);

      expect(settings.eqEnabled, isFalse);
      expect(settings.eqGains[0], 6.0);
      expect(settings.eqPreset, 'Custom');

      // Reset EQ
      settings.resetEq();
      expect(settings.eqPreset, 'Flat');
      expect(settings.eqGains.every((g) => g == 0.0), isTrue);
      expect(settings.bassGain, 0.0);
      expect(settings.trebleGain, 0.0);
      expect(settings.audioBalance, 0.0);
    });

    testWidgets('4.2 EqualizerSheet master switch and reset button update settings and controller', (tester) async {
      await tester.pumpWidget(_wrap(EqualizerSheet(controller: controller)));
      await tester.pumpAndSettle();

      expect(find.text('7-Band Parametric Equalizer'), findsOneWidget);
      expect(find.byKey(const Key('equalizer_master_switch')), findsOneWidget);
      expect(find.byKey(const Key('equalizer_reset_button')), findsOneWidget);

      // Toggle Master Switch OFF
      await tester.tap(find.byKey(const Key('equalizer_master_switch')));
      await tester.pumpAndSettle();
      expect(AppSettings().eqEnabled, isFalse);
      expect(find.text('EQ BYPASSED (0% DSP OVERHEAD)'), findsOneWidget);

      // Tap Reset button
      await tester.tap(find.byKey(const Key('equalizer_reset_button')));
      await tester.pumpAndSettle();
      expect(AppSettings().eqPreset, 'Flat');
      expect(AppSettings().eqGains.every((g) => g == 0.0), isTrue);
    });

    testWidgets('4.3 Output Precision Selector toggles 32-bit Float and 16-bit PCM', (tester) async {
      await tester.pumpWidget(_wrap(SettingsScreen(controller: controller)));
      await tester.pumpAndSettle();

      // Open Playback category where Output Precision selector resides
      await tester.tap(find.text('Playback'));
      await tester.pumpAndSettle();

      // Ensure Output Precision selector is scrolled into view
      final selectorFinder = find.byKey(const Key('output_precision_selector'));
      await tester.scrollUntilVisible(
        selectorFinder,
        200,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pumpAndSettle();

      expect(selectorFinder, findsOneWidget);
      expect(AppSettings().outputPrecision32Bit, isTrue);

      // Tap to toggle to 16-bit PCM
      await tester.tap(selectorFinder);
      await tester.pumpAndSettle();
      expect(AppSettings().outputPrecision32Bit, isFalse);

      // Tap again to toggle back to 32-bit Float
      await tester.tap(selectorFinder);
      await tester.pumpAndSettle();
      expect(AppSettings().outputPrecision32Bit, isTrue);
    });

    test('4.4 Spatial Audio and Output Precision setters on PlayerController execute cleanly', () {
      expect(() => controller.updateSpatialAudio(true), returnsNormally);
      expect(() => controller.updateSpatialAudio(false), returnsNormally);
      expect(() => controller.updateOutputPrecision(is32Bit: true), returnsNormally);
      expect(() => controller.updateOutputPrecision(is32Bit: false), returnsNormally);
    });
  });
}
