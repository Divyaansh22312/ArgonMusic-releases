import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:argonmusic/core/settings/app_settings.dart';
import 'package:argonmusic/core/theme/argon_theme.dart';
import 'package:argonmusic/core/theme/dynamic_theme_service.dart';
import 'package:argonmusic/presentation/screens/licenses_screen.dart';
import 'package:argonmusic/presentation/widgets/settings/equalizer_sheet.dart';
import 'package:argonmusic/presentation/controllers/player_controller.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('PATCH_FEATURES.md Part 5: Dynamic Artwork Theming Tests', () {
    late DynamicThemeService dynamicService;

    setUp(() {
      dynamicService = DynamicThemeService();
      dynamicService.clearCache();
    });

    test('5.1 WCAG 2.1 Relative Luminance and Contrast Ratio calculations', () {
      // Pure black vs pure white contrast ratio is 21.0
      final contrastBlackWhite = DynamicThemeService.contrastRatio(Colors.black, Colors.white);
      expect(contrastBlackWhite, closeTo(21.0, 0.1));

      // Same color has contrast ratio of 1.0
      final contrastSame = DynamicThemeService.contrastRatio(Colors.red, Colors.red);
      expect(contrastSame, closeTo(1.0, 0.05));

      // White on dark background has > 10.0 contrast
      final contrastWhiteDark = DynamicThemeService.contrastRatio(Colors.white, const Color(0xFF0D0E15));
      expect(contrastWhiteDark, greaterThan(12.0));
    });

    test('5.2 ensureWcagContrast guarantees minRatio contrast against dark and light surfaces', () {
      const darkBg = Color(0xFF0D0E15);
      const darkBlue = Color(0xFF0A1535); // Very dark blue, fails contrast on darkBg

      final safeOnDark = DynamicThemeService.ensureWcagContrast(darkBlue, darkBg, minRatio: 3.0);
      final ratioOnDark = DynamicThemeService.contrastRatio(safeOnDark, darkBg);
      expect(ratioOnDark, greaterThanOrEqualTo(3.0));

      const lightBg = Color(0xFFFFFFFF);
      const paleYellow = Color(0xFFFFFF80); // Very light yellow, fails contrast on lightBg

      final safeOnLight = DynamicThemeService.ensureWcagContrast(paleYellow, lightBg, minRatio: 3.0);
      final ratioOnLight = DynamicThemeService.contrastRatio(safeOnLight, lightBg);
      expect(ratioOnLight, greaterThanOrEqualTo(3.0));
    });

    test('5.3 extractDominantColorFromRgba extracts vibrant hues and ignores washed-out pixels', () {
      // 4 pixels: pixel 0 is near-black, pixel 1 is near-white, pixel 2 is vibrant cyan, pixel 3 is translucent
      final rgba = Uint8List.fromList([
        10, 10, 10, 255,      // near-black
        250, 250, 250, 255,   // near-white
        0, 220, 255, 255,     // vibrant cyan
        255, 0, 0, 50,        // translucent red (alpha < 128)
      ]);

      final extracted = DynamicThemeService.extractDominantColorFromRgba(rgba);
      expect(extracted.r, closeTo(0, 5));
      expect(extracted.g, closeTo(220 / 255.0, 0.05));
      expect(extracted.b, closeTo(255 / 255.0, 0.05));
    });

    test('5.4 buildDynamicTheme blends accent based on intensity slider', () {
      const vibrantPurple = Color(0xFF9D4EDD);
      dynamicService.setDynamicColorOverride(vibrantPurple);

      // Intensity 0.0 returns base theme
      final themeAt0 = dynamicService.buildDynamicTheme(isLight: false, isGoldAccent: false, intensity: 0.0);
      expect(themeAt0.accent, equals(ArgonThemeData.dark(isGold: false).accent));

      // Intensity 0.5 blends toward vibrant purple
      final themeAt50 = dynamicService.buildDynamicTheme(isLight: false, isGoldAccent: false, intensity: 0.5);
      expect(themeAt50.accent, isNot(equals(themeAt0.accent)));
      expect(DynamicThemeService.contrastRatio(themeAt50.accent, themeAt50.background), greaterThanOrEqualTo(3.0));

      // Light theme also preserves WCAG contrast
      final themeLight = dynamicService.buildDynamicTheme(isLight: true, isGoldAccent: true, intensity: 0.8);
      expect(themeLight.isLight, isTrue);
      expect(DynamicThemeService.contrastRatio(themeLight.accent, themeLight.background), greaterThanOrEqualTo(3.0));
    });

    test('5.5 AppSettings stores and notifies dynamic art theming and cellular flags', () {
      final settings = AppSettings();

      settings.setDynamicArtTheming(true);
      expect(settings.dynamicArtTheming, isTrue);

      settings.setDynamicArtIntensity(0.75);
      expect(settings.dynamicArtIntensity, closeTo(0.75, 0.01));

      settings.setAnimatedCoverArt(true);
      expect(settings.animatedCoverArt, isTrue);

      settings.setAnimatedArtCellular(true);
      expect(settings.animatedArtCellular, isTrue);

      settings.setStatsForNerds(true);
      expect(settings.statsForNerds, isTrue);

      // Verify serialization / deserialization roundtrip
      final json = settings.toJson();
      expect(json['dynamicArtTheming'], isTrue);
      expect(json['dynamicArtIntensity'], closeTo(0.75, 0.01));
      expect(json['statsForNerds'], isTrue);
    });
  });

  group('PATCH_FEATURES.md Part 6 & 8: Controls, Equalizer & Licences Screen', () {
    testWidgets('6.1 EqualizerSheet displays Active EQ status, 32-bit DSP badge, and system controls', (tester) async {
      final controller = PlayerController(startPolling: false);

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: Scaffold(
            body: EqualizerSheet(controller: controller),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('7-Band Parametric Equalizer'), findsOneWidget);
      expect(find.textContaining('ACTIVE EQ: ARGON 7-BAND DSP'), findsOneWidget);
      expect(find.textContaining('32-bit floating point precision'), findsOneWidget);

      addTearDown(() => controller.dispose());
    });

    testWidgets('8.1 LicensesScreen lists Rust, Dart/Flutter, and Android open-source dependencies', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: const LicensesScreen(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('Open Source Licences & Credits'), findsOneWidget);
      expect(find.text('symphonia'), findsOneWidget);
      expect(find.text('cpal'), findsOneWidget);
      expect(find.text('rubato'), findsOneWidget);
      expect(find.text('drift'), findsOneWidget);
      expect(find.text('flutter'), findsOneWidget);

      // Test ecosystem filter chip
      await tester.tap(find.text('Rust'));
      await tester.pumpAndSettle();

      expect(find.text('symphonia'), findsOneWidget);
      expect(find.text('cpal'), findsOneWidget);
      expect(find.text('flutter'), findsNothing); // filtered out
    });
  });
}
