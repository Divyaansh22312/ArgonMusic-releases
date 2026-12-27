import 'package:argonmusic/core/settings/app_settings.dart';
import 'package:argonmusic/core/theme/argon_custom_theme.dart';
import 'package:argonmusic/core/theme/argon_theme.dart';
import 'package:argonmusic/core/theme/argon_theme_catalog.dart';
import 'package:argonmusic/domain/models/lyrics_models.dart';
import 'package:argonmusic/presentation/widgets/settings/theme_picker_panel.dart';
import 'package:argonmusic/presentation/widgets/visualizer/constellation_lyrics_engine.dart';
import 'package:argonmusic/presentation/widgets/visualizer/kinetic_ambient_painters.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUp(() {
    AppSettings.enablePersistenceTimer = false;
  });

  group('Prism Glass Theme & Sorted Device Mockup Theme Picker', () {
    test('Prism Glass & Prism Glass Light pass WCAG AA contrast and register in catalog', () {
      final dark = ArgonThemeData.prismGlass();
      final light = ArgonThemeData.prismGlassLight();

      expect(dark.themeId, 'prism_glass');
      expect(dark.isLight, isFalse);
      expect(ArgonThemeContrastChecker.evaluate(dark).passesWcagAa, isTrue);

      expect(light.themeId, 'prism_glass_light');
      expect(light.isLight, isTrue);
      expect(ArgonThemeContrastChecker.evaluate(light).passesWcagAa, isTrue);

      final ids = ArgonThemeCatalog.presets.map((p) => p.id).toSet();
      expect(ids.contains('prism_glass'), isTrue);
      expect(ids.contains('prism_glass_light'), isTrue);

      final s = AppSettings();
      final darkPreset = ArgonThemeCatalog.presets.firstWhere((p) => p.id == 'prism_glass');
      darkPreset.apply(s);
      expect(s.selectedDarkTheme, 'Prism Glass');
      expect(s.liquidGlass, isTrue);
      expect(s.appleFluidUiMode, isTrue);
      expect(ArgonTheme.resolveTheme(settings: s, isLightOverride: false).themeId, 'prism_glass');
    });

    testWidgets('ThemePickerPanel renders sorted categories and device mockups cleanly on mobile & desktop', (tester) async {
      final settings = AppSettings();
      settings.setThemeMode('Dark');
      settings.setSelectedDarkTheme('Prism Glass', switchToDarkMode: true);

      // Mobile narrow viewport (390x844) -> mini phone frames
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          home: ArgonTheme(
            theme: ArgonThemeData.prismGlass(),
            child: Scaffold(
              body: SingleChildScrollView(
                child: ThemePickerPanel(settings: settings),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Style & Themes'), findsOneWidget);
      expect(find.byKey(const Key('theme_card_prism_glass')), findsOneWidget);
      expect(find.byKey(const Key('theme_group_Dark')), findsOneWidget);
      expect(find.byKey(const Key('theme_group_Light')), findsOneWidget);

      // Switch to wide PC viewport (1280x800) -> mini desktop PC window frames
      tester.view.physicalSize = const Size(1280, 800);
      await tester.pumpWidget(
        MaterialApp(
          home: ArgonTheme(
            theme: ArgonThemeData.prismGlass(),
            child: Scaffold(
              body: SingleChildScrollView(
                child: ThemePickerPanel(settings: settings),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('theme_card_prism_glass')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('Chromatic Drift Ambient Display Mode', () {
    test('AppSettings allows kinetic_prism style and migrates legacy kinetic_eclipse', () {
      expect(AppSettings.allowedConstellationStyles, contains('kinetic_prism'));
      expect(AppSettings.allowedConstellationStyles, isNot(contains('kinetic_eclipse')));
      final s = AppSettings();
      s.setConstellationStyle('kinetic_prism');
      expect(s.constellationStyle, 'kinetic_prism');
      s.setConstellationStyle('kinetic_eclipse');
      expect(s.constellationStyle, 'kinetic_prism');
    });

    testWidgets('KineticChromaticDriftPainter renders without errors on desktop & narrow viewports', (tester) async {
      const lyrics = LyricsData(
        trackId: 't1',
        source: 'lrclib',
        isSynced: true,
        lines: [
          LyricLine(
            startMs: 1000,
            durationMs: 3000,
            text: 'Blinding lights across the sky',
          ),
        ],
      );
      final phrases = ConstellationLyricsEngine.buildPhrases(lyrics, trackDurationMs: 12000);
      final frame = ConstellationLyricsEngine.evaluateAt(phrases, 1800);

      for (final sz in const [Size(1280, 720), Size(390, 844)]) {
        await tester.pumpWidget(
          MaterialApp(
            home: SizedBox(
              width: sz.width,
              height: sz.height,
              child: CustomPaint(
                painter: KineticChromaticDriftPainter(
                  frame: frame,
                  primaryInk: Colors.white,
                  accentColor: const Color(0xFFFA2D48),
                  secondaryGlow: const Color(0xFF34D399),
                  beatIntensity: 0.72,
                  phase: 1.4,
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);
      }
    });

    test('ConstellationLyricsEngine handles overlapping & duplicate lyric timestamps without throwing', () {
      const duetLyrics = LyricsData(
        trackId: 'pray_for_me',
        source: 'lrclib',
        isSynced: true,
        lines: [
          LyricLine(startMs: 186900, durationMs: 2200, text: 'Who gon pray for me'),
          LyricLine(startMs: 186943, durationMs: 1900, text: 'Take my pain for me'),
          LyricLine(startMs: 186943, durationMs: 1400, text: 'Save my soul for me'),
          LyricLine(startMs: 185000, durationMs: 800, text: 'Out of order duet line'),
        ],
      );
      final phrases = ConstellationLyricsEngine.buildPhrases(
        duetLyrics,
        trackDurationMs: 211000,
      );
      expect(phrases, isNotEmpty);
      final frame = ConstellationLyricsEngine.evaluateAt(phrases, 187100);
      expect(frame.phrase, isNotNull);
    });

    test('Switching away from Prism Glass resets appleFluidUiMode and switchTheme has crisp thumb contrast', () {
      final settings = AppSettings();
      final prism = ArgonThemeCatalog.presets.firstWhere((p) => p.id == 'prism_glass');
      final ember = ArgonThemeCatalog.presets.firstWhere((p) => p.id == 'ember_dark');

      prism.apply(settings);
      expect(settings.appleFluidUiMode, isTrue);

      ember.apply(settings);
      expect(settings.selectedDarkTheme, 'Ember Dark');
      expect(settings.appleFluidUiMode, isFalse);

      final prismTheme = ArgonThemeData.prismGlass();
      final mat = prismTheme.toMaterialTheme();
      final selectedThumb = mat.switchTheme.thumbColor?.resolve({WidgetState.selected});
      expect(selectedThumb, isNot(prismTheme.accent));
      expect(selectedThumb, equals(prismTheme.playButtonForeground));
    });

    testWidgets('Neon Verse & Timepiece ambient painters render cleanly across viewports', (tester) async {
      expect(AppSettings.allowedConstellationStyles, containsAll(['kinetic_neon', 'kinetic_timepiece']));

      const lyrics = LyricsData(
        trackId: 't_neon_tp',
        source: 'lrclib',
        isSynced: true,
        lines: [
          LyricLine(startMs: 1000, durationMs: 2500, text: 'Stardust spinning around the dial'),
          LyricLine(startMs: 3600, durationMs: 2600, text: 'Neon light across the midnight sky'),
          LyricLine(startMs: 6300, durationMs: 2400, text: 'Every beat aligns in time'),
        ],
      );
      final phrases = ConstellationLyricsEngine.buildPhrases(lyrics, trackDurationMs: 12000);
      final frame = ConstellationLyricsEngine.evaluateAt(phrases, 4200);

      for (final sz in const [Size(1280, 720), Size(390, 844)]) {
        await tester.pumpWidget(
          MaterialApp(
            home: SizedBox(
              width: sz.width,
              height: sz.height,
              child: CustomPaint(
                painter: KineticNeonVersePainter(
                  frame: frame,
                  primaryInk: Colors.white,
                  accentColor: const Color(0xFF38BDF8),
                  secondaryGlow: const Color(0xFFFFD166),
                  motionBlurEnabled: true,
                  beatIntensity: 0.65,
                  phase: 1.2,
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(
          MaterialApp(
            home: SizedBox(
              width: sz.width,
              height: sz.height,
              child: CustomPaint(
                painter: KineticTimepiecePainter(
                  frame: frame,
                  phrases: phrases,
                  primaryInk: Colors.white,
                  accentColor: const Color(0xFF38BDF8),
                  secondaryGlow: const Color(0xFF818CF8),
                  motionBlurEnabled: true,
                  beatIntensity: 0.55,
                  phase: 2.1,
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);
      }
    });
  });
}
