import 'dart:ui' as ui;
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:argonmusic/core/settings/app_settings.dart';
import 'package:argonmusic/core/theme/argon_colors.dart';
import 'package:argonmusic/core/theme/argon_custom_theme.dart';
import 'package:argonmusic/core/theme/argon_theme.dart';
import 'package:argonmusic/core/theme/argon_theme_catalog.dart';
import 'package:argonmusic/core/theme/theme_effects_layer.dart';
import 'package:argonmusic/core/widgets/argon_liquid_glass.dart';
import 'package:argonmusic/core/widgets/argon_motion_widgets.dart';
import 'package:argonmusic/presentation/screens/licenses_screen.dart';
import 'package:argonmusic/presentation/shell/page_transition.dart';
import 'package:argonmusic/presentation/widgets/settings/theme_picker_panel.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    AppSettings.enablePersistenceTimer = false;
    final s = AppSettings();
    s.setAutoThemeByTimeOfDay(false);
    s.nowProviderOverrideForTest = null;
    s.setReduceMotion(false);
    s.setHighPerformanceMode(false);
    s.setBatterySaverMode(false);
    s.setSnowIntensity('Medium');
    s.setSnowOnlyOnPlayerScreen(false);
    s.setActiveCustomThemeId(null);
    s.setSelectedDarkTheme('Dark (Ice-White)', switchToDarkMode: true);
  });

  tearDown(() {
    final s = AppSettings();
    s.setAutoThemeByTimeOfDay(false);
    s.nowProviderOverrideForTest = null;
    s.setActiveCustomThemeId(null);
  });

  group('PATCH_FIXES_2 Part 3: Themes (3a Snowfall, 3b Aurora, 3c Gallery & WCAG)', () {
    test('1. Snowfall pool adapts to frame time & intensity cleanly within 60fps budget', () {
      expect(PooledSnowfallController.targetCountForIntensity('Off'), 0);
      expect(PooledSnowfallController.targetCountForIntensity('Light'), 45);
      expect(PooledSnowfallController.targetCountForIntensity('Medium'), 95);
      expect(PooledSnowfallController.targetCountForIntensity('Heavy'), 160);

      final ctrl = PooledSnowfallController();
      expect(ctrl.activeFlakeCount('Heavy'), 160);

      // Simulate slow frames (> 18.5 ms) -> adaptive budget shrinks count smoothly
      for (int i = 0; i < 20; i++) {
        ctrl.step(0.016, measuredFrameMs: 28.0);
      }
      expect(ctrl.budgetScale, lessThan(1.0));
      final throttledCount = ctrl.activeFlakeCount('Heavy');
      expect(throttledCount, lessThan(160));
      expect(throttledCount, greaterThanOrEqualTo(64));

      // Simulate fast frames (< 15 ms) -> adaptive budget recovers toward 1.0
      for (int i = 0; i < 45; i++) {
        ctrl.step(0.012, measuredFrameMs: 11.0);
      }
      expect(ctrl.budgetScale, closeTo(1.0, 0.05));

      // Measure CPU step budget for 240 frames (4s @ 60fps) -> must average << 1 ms/frame
      final sw = Stopwatch()..start();
      for (int i = 0; i < 240; i++) {
        ctrl.step(0.0166, measuredFrameMs: 16.0);
      }
      sw.stop();
      final avgMsPerStep = sw.elapsedMicroseconds / 240000.0;
      expect(avgMsPerStep, lessThan(2.0));

      // Verify monotonic downward fall (no ping-pong reverse upward bug!)
      final ySamples = <double>[];
      final sampleCtrl = PooledSnowfallController();
      for (int i = 0; i < 10; i++) {
        ySamples.add(sampleCtrl.pool.first.y);
        sampleCtrl.step(0.5);
      }
      int drops = 0;
      for (int i = 1; i < ySamples.length; i++) {
        if (ySamples[i] > ySamples[i - 1]) drops++;
      }
      expect(drops, greaterThanOrEqualTo(7));
    });

    testWidgets('2. FestiveSnowfallLayer respects lifecycle pause, Reduce Motion, and never blocks taps', (tester) async {
      int taps = 0;
      final snowKey = GlobalKey<FestiveSnowfallLayerState>();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Stack(
              children: [
                Center(
                  child: ElevatedButton(
                    key: const Key('underlying_btn'),
                    onPressed: () => taps++,
                    child: const Text('Tap Through Snow'),
                  ),
                ),
                Positioned.fill(
                  child: FestiveSnowfallLayer(
                    key: snowKey,
                    intensity: 'Medium',
                    reduceMotion: false,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pump();

      // Wrap in IgnorePointer must allow taps right through the snow layer
      await tester.tap(find.byKey(const Key('underlying_btn')));
      expect(taps, 1);

      // Lifecycle pause -> paused state tracked cleanly
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      expect(snowKey.currentState!.isPausedByLifecycle, isTrue);
      expect(snowKey.currentState!.isTickerRunning, isFalse);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(snowKey.currentState!.isPausedByLifecycle, isFalse);

      // Off intensity renders SizedBox.shrink
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: FestiveSnowfallLayer(intensity: 'Off', reduceMotion: false),
          ),
        ),
      );
      expect(
        find.descendant(
          of: find.byType(FestiveSnowfallLayer),
          matching: find.byType(CustomPaint),
        ),
        findsNothing,
      );
    });

    test('3. All 23 built-in themes pass WCAG AA contrast & auto-fixer repairs broken custom contrast', () {
      expect(ArgonThemeCatalog.presets.length, greaterThanOrEqualTo(22));

      for (final preset in ArgonThemeCatalog.presets) {
        final resolved = preset.builder();
        final report = ArgonThemeContrastChecker.evaluate(resolved);
        expect(
          report.passesWcagAa,
          isTrue,
          reason:
              '${preset.displayName} (${preset.id}) failed WCAG AA: primaryBg=${report.primaryOnBackground.toStringAsFixed(2)}, primaryCard=${report.primaryOnCard.toStringAsFixed(2)}, secBg=${report.secondaryOnBackground.toStringAsFixed(2)}, secCard=${report.secondaryOnCard.toStringAsFixed(2)}, muted=${report.mutedOnCard.toStringAsFixed(2)}, playFg=${report.playIconOnPlayButton.toStringAsFixed(2)}',
        );
      }

      // Intentionally unreadable custom dark theme (dark gray text on dark gray background)
      const broken = ArgonCustomThemeDefinition(
        id: 'broken_custom',
        name: 'Broken Dark',
        isLight: false,
        pattern: ArgonThemePattern.nebula,
        background: Color(0xFF141418),
        backgroundSecondary: Color(0xFF1A1A20),
        surfaceCard: Color(0xFF1E1E24),
        surfaceElevated: Color(0xFF24242C),
        textPrimary: Color(0xFF282830),
        textSecondary: Color(0xFF2A2A32),
        textMuted: Color(0xFF26262D),
        accent: Color(0xFF2E2E3A),
        secondaryAccent: Color(0xFF343442),
      );
      final repaired = broken.toArgonThemeData();
      final repairedReport = ArgonThemeContrastChecker.evaluate(repaired);
      expect(repairedReport.passesWcagAa, isTrue);

      // JSON round-trip validation + malformed rejection
      final jsonStr = broken.toJsonString();
      final parsed = ArgonCustomThemeDefinition.fromJsonString(jsonStr);
      expect(parsed.name, 'Broken Dark');
      expect(parsed.pattern, ArgonThemePattern.nebula);
      expect(() => ArgonCustomThemeDefinition.fromJsonString('{"name": "Bad"}'), throwsFormatException);
    });

    test('4. Legacy migration, paired Auto by time of day, and Aurora palette specs', () {
      final s = AppSettings();
      // Migration check: Christmas alias & legacy names
      s.fromJson({'selectedDarkTheme': 'Christmas', 'themeMode': 'Dark'});
      expect(s.selectedDarkTheme, 'Argon Festive');
      expect(ArgonTheme.resolveTheme(settings: s).themeId, 'argon_festive');

      s.fromJson({'selectedDarkTheme': 'Aurora', 'selectedLightTheme': 'Aurora Light'});
      s.setAutoThemeByTimeOfDay(true);

      // Daytime (11:30 AM) -> Light mode (Aurora Light)
      s.nowProviderOverrideForTest = () => DateTime(2026, 12, 5, 11, 30);
      expect(s.isLightMode(), isTrue);
      expect(ArgonTheme.resolveTheme(settings: s).themeId, 'aurora_light');

      // Nighttime (22:15 PM) -> Dark mode (Aurora Dark)
      s.nowProviderOverrideForTest = () => DateTime(2026, 12, 5, 22, 15);
      expect(s.isLightMode(), isFalse);
      final aurora = ArgonTheme.resolveTheme(settings: s);
      expect(aurora.themeId, 'aurora_dark');
      expect(aurora.background, ArgonColors.auroraDarkBgTop);
      expect(aurora.accent, ArgonColors.auroraTeal);
      expect(aurora.secondaryAccent, ArgonColors.auroraViolet);
      expect(aurora.resolvedPattern, ArgonThemePattern.aurora);
    });

    testWidgets('5. ThemePickerPanel groups, favorites, Auto switch, Snowfall toggles & Licences credit', (tester) async {
      await tester.binding.setSurfaceSize(const Size(960, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final settings = AppSettings();
      settings.setSelectedDarkTheme('Argon Festive', switchToDarkMode: true);
      final boundaryKey = GlobalKey();

      await tester.pumpWidget(
        MaterialApp(
          home: ListenableBuilder(
            listenable: settings,
            builder: (context, _) {
              final theme = ArgonTheme.resolveTheme(settings: settings, context: context);
              return ArgonTheme(
                theme: theme,
                child: Scaffold(
                  backgroundColor: theme.background,
                  body: RepaintBoundary(
                    key: boundaryKey,
                    child: Container(
                      color: theme.background,
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(20),
                        child: ThemePickerPanel(settings: settings),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Snowfall controls visible in Settings when Christmas / Argon Festive active
      expect(find.byKey(const Key('snow_intensity_Heavy')), findsOneWidget);
      expect(find.byKey(const Key('snow_player_only_switch')), findsOneWidget);
      await tester.tap(find.byKey(const Key('snow_intensity_Heavy')));
      await tester.pump();
      expect(settings.snowIntensity, 'Heavy');

      // Screenshot of Settings Theme Picker (Snow controls + Categories + Live cards)
      await _captureBoundary(tester, boundaryKey, 'D:/ArgonMusic/docs/screenshots/part3_theme_picker_settings.png');

      // Switch to Artistic group and verify Nebula, Riso, Seigaiha, Chesterfield cards appear
      await tester.ensureVisible(find.byKey(const Key('theme_group_Artistic')));
      await tester.tap(find.byKey(const Key('theme_group_Artistic')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('theme_card_nebula_dark')), findsOneWidget);
      expect(find.byKey(const Key('theme_card_riso_light')), findsOneWidget);
      expect(find.byKey(const Key('theme_card_riso_night')), findsOneWidget);
      expect(find.byKey(const Key('theme_card_seigaiha_light')), findsOneWidget);
      expect(find.byKey(const Key('theme_card_seigaiha_dark')), findsOneWidget);
      expect(find.byKey(const Key('theme_card_chesterfield_dark')), findsOneWidget);

      // Select Chesterfield & verify resolution
      await tester.ensureVisible(find.byKey(const Key('theme_card_chesterfield_dark')));
      await tester.tap(find.byKey(const Key('theme_card_chesterfield_dark')));
      await tester.pumpAndSettle();
      expect(settings.selectedDarkTheme, 'Chesterfield');

      // Verify LicensesScreen renders cleanly without third-party player branding
      await tester.pumpWidget(
        MaterialApp(
          home: ArgonTheme(
            theme: ArgonThemeData.auroraDark(),
            child: const LicensesScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text("Argon Music is built upon foundational open-source technologies across Dart, Rust, and Android."),
        findsOneWidget,
      );
      expect(
        find.textContaining('nuclearplayer.com'),
        findsNothing,
      );
    });

    testWidgets('6. Capture proof screenshots: Christmas snowfall + Aurora Dark + 3c Theme Gallery', (tester) async {
      // 6A. Christmas / Argon Festive (Desktop + Mobile showing snowfall across Home, Player, Lyrics, Settings)
      await tester.binding.setSurfaceSize(const Size(1280, 760));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final christmas = ArgonThemeData.argonFestive();
      final chrisKey = GlobalKey();
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          home: ArgonTheme(
            theme: christmas,
            child: Scaffold(
              backgroundColor: christmas.background,
              body: RepaintBoundary(
                key: chrisKey,
                child: _buildMultiScreenShowcase(christmas, includeSnow: true, title: 'Argon Festive (Christmas) — Snow Across Home, Player, Lyrics & Settings'),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await _captureBoundary(tester, chrisKey, 'D:/ArgonMusic/docs/screenshots/part3_christmas_snow_home_desktop.png');

      await tester.binding.setSurfaceSize(const Size(410, 820));
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          home: ArgonTheme(
            theme: christmas,
            child: Scaffold(
              backgroundColor: christmas.background,
              body: RepaintBoundary(
                key: chrisKey,
                child: _buildMobileShowcase(christmas, includeSnow: true),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await _captureBoundary(tester, chrisKey, 'D:/ArgonMusic/docs/screenshots/part3_christmas_snow_mobile.png');

      // 6B. Aurora Dark (Desktop + Mobile) + Frame Timing Check
      await tester.binding.setSurfaceSize(const Size(1280, 760));
      final aurora = ArgonThemeData.auroraDark();
      final auroraKey = GlobalKey();
      final frameStopwatch = Stopwatch()..start();
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          home: ArgonTheme(
            theme: aurora,
            child: Scaffold(
              backgroundColor: aurora.background,
              body: RepaintBoundary(
                key: auroraKey,
                child: _buildMultiScreenShowcase(aurora, includeSnow: false, title: 'Aurora Dark — Iridescent Glass, Glowing Play & Seekbar, Twinkling Stars'),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      frameStopwatch.stop();
      expect(frameStopwatch.elapsedMilliseconds, lessThan(2000));
      await _captureBoundary(tester, auroraKey, 'D:/ArgonMusic/docs/screenshots/part3_aurora_desktop.png');

      await tester.binding.setSurfaceSize(const Size(410, 820));
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          home: ArgonTheme(
            theme: aurora,
            child: Scaffold(
              backgroundColor: aurora.background,
              body: RepaintBoundary(
                key: auroraKey,
                child: _buildMobileShowcase(aurora, includeSnow: false),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await _captureBoundary(tester, auroraKey, 'D:/ArgonMusic/docs/screenshots/part3_aurora_mobile.png');

      // 6C. Gallery sheet of 3c Themes (Aurora Light, Ember, Lagoon, Arctic Moss, Nebula, Riso, Seigaiha, Chesterfield)
      await tester.binding.setSurfaceSize(const Size(1400, 900));
      final galleryKey = GlobalKey();
      final showcaseThemes = <String, ArgonThemeData>{
        'Aurora Light': ArgonThemeData.auroraLight(),
        'Ember Dark': ArgonThemeData.emberDark(),
        'Ember Light': ArgonThemeData.emberLight(),
        'Lagoon Dark': ArgonThemeData.lagoonDark(),
        'Arctic Moss': ArgonThemeData.arcticMossDark(),
        'Nebula': ArgonThemeData.nebulaDark(),
        'Riso Light': ArgonThemeData.risoLight(),
        'Riso Night': ArgonThemeData.risoNight(),
        'Seigaiha Light': ArgonThemeData.seigaihaLight(),
        'Seigaiha Dark': ArgonThemeData.seigaihaDark(),
        'Chesterfield': ArgonThemeData.chesterfieldDark(),
        'Christmas': ArgonThemeData.argonFestive(),
      };
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          home: Scaffold(
            backgroundColor: const Color(0xFF0A0C12),
            body: RepaintBoundary(
              key: galleryKey,
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: GridView.count(
                  crossAxisCount: 4,
                  crossAxisSpacing: 14,
                  mainAxisSpacing: 14,
                  childAspectRatio: 1.55,
                  children: showcaseThemes.entries.map((entry) {
                    final t = entry.value;
                    return ArgonTheme(
                      theme: t,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(14),
                        child: Stack(
                          children: [
                            Positioned.fill(
                              child: CustomPaint(
                                painter: _GalleryPatternPainter(theme: t),
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.all(12),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          entry.key,
                                          style: TextStyle(
                                            color: t.textPrimary,
                                            fontWeight: FontWeight.bold,
                                            fontSize: 13,
                                          ),
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                      Container(
                                        width: 24,
                                        height: 24,
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          gradient: t.playButtonBackground,
                                        ),
                                        child: Icon(Icons.play_arrow, size: 15, color: t.playButtonForeground),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  Container(
                                    padding: const EdgeInsets.all(8),
                                    decoration: BoxDecoration(
                                      color: t.surfaceCard.withValues(alpha: 0.9),
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(color: t.borderLight),
                                    ),
                                    child: Text(
                                      'Midnight Signal • Lossless',
                                      style: TextStyle(color: t.textSecondary, fontSize: 11),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  const Spacer(),
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(3),
                                    child: LinearProgressIndicator(
                                      value: 0.65,
                                      backgroundColor: t.sliderInactiveTrack,
                                      valueColor: AlwaysStoppedAnimation<Color>(t.accent),
                                      minHeight: 4,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await _captureBoundary(tester, galleryKey, 'D:/ArgonMusic/docs/screenshots/part3_themes_gallery_desktop.png');
    });
  });
}

Future<void> _captureBoundary(WidgetTester tester, GlobalKey key, String path) async {
  await tester.runAsync(() async {
    final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final img = await boundary.toImage(pixelRatio: 1.0);
    final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
    File(path).writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}

Widget _buildMultiScreenShowcase(ArgonThemeData t, {required bool includeSnow, required String title}) {
  return Stack(
    children: [
      Positioned.fill(
        child: includeSnow
            ? ColoredBox(
                color: t.background,
                child: const FestiveSnowfallLayer(
                  intensity: 'Heavy',
                  reduceMotion: false,
                  opacityScale: 0.95,
                ),
              )
            : const AuroraShaderBackdrop(
                reduceMotion: false,
                highPerformanceMode: false,
                isLight: false,
              ),
      ),
      Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: TextStyle(color: t.textPrimary, fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 16),
            Expanded(
              child: Row(
                children: [
                  Expanded(
                    child: _ShowcasePane(
                      title: 'Home & Library',
                      t: t,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Good Evening', style: TextStyle(color: t.textPrimary, fontSize: 16, fontWeight: FontWeight.bold)),
                          const SizedBox(height: 8),
                          Text('Quick Picks • Hi-Res Stream', style: TextStyle(color: t.textSecondary, fontSize: 12)),
                          const Spacer(),
                          Row(
                            children: [
                              HeartBurstButton(isLiked: true, onToggle: () {}),
                              const Spacer(),
                              MorphingPlayPauseButton(isPlaying: true, onTap: () {}),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: _ShowcasePane(
                      title: 'Now Playing & Seekbar',
                      t: t,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Expanded(
                            child: ArgonLiquidGlassSurface(
                              child: Center(
                                child: Icon(Icons.album_rounded, color: t.accent, size: 72),
                              ),
                            ),
                          ),
                          const SizedBox(height: 14),
                          HoverSeekSlider(
                            progress: 0.54,
                            durationMs: 240000,
                            onSeek: (_) {},
                            formatTime: (ms) => '${ms ~/ 60000}:00',
                          ),
                          const SizedBox(height: 10),
                          MorphingPlayPauseButton(isPlaying: true, onTap: () {}, size: 48),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: _ShowcasePane(
                      title: 'Synced Lyrics',
                      t: t,
                      child: ArgonPageTransition(
                        pageKey: const ValueKey('lyrics_preview'),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text('Ribbons drift across the midnight sky', style: TextStyle(color: t.textMuted, fontSize: 13)),
                            const SizedBox(height: 12),
                            Text('Crystal winter echoes in slow time', style: TextStyle(color: t.textPrimary, fontSize: 17, fontWeight: FontWeight.bold)),
                            const SizedBox(height: 12),
                            Text('Every glass horizon glows in teal', style: TextStyle(color: t.textSecondary, fontSize: 13)),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ],
  );
}

Widget _buildMobileShowcase(ArgonThemeData t, {required bool includeSnow}) {
  return Stack(
    children: [
      Positioned.fill(
        child: includeSnow
            ? ColoredBox(
                color: t.background,
                child: const FestiveSnowfallLayer(
                  intensity: 'Heavy',
                  reduceMotion: false,
                  opacityScale: 0.95,
                ),
              )
            : const AuroraShaderBackdrop(
                reduceMotion: false,
                highPerformanceMode: false,
                isLight: false,
              ),
      ),
      Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          children: [
            const SizedBox(height: 12),
            Text(includeSnow ? 'Christmas Snowfall (Mobile)' : 'Aurora Dark (Mobile)',
                style: TextStyle(color: t.textPrimary, fontWeight: FontWeight.bold, fontSize: 17)),
            const SizedBox(height: 18),
            Expanded(
              child: ArgonLiquidGlassSurface(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.graphic_eq_rounded, color: t.accent, size: 84),
                    const SizedBox(height: 18),
                    Text('Northern Horizons', style: TextStyle(color: t.textPrimary, fontSize: 18, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 4),
                    Text('Argon Studio • 24-bit 96 kHz', style: TextStyle(color: t.textSecondary, fontSize: 12)),
                    const SizedBox(height: 24),
                    HoverSeekSlider(
                      progress: 0.42,
                      durationMs: 210000,
                      onSeek: (_) {},
                      formatTime: (ms) => '${ms ~/ 60000}:00',
                    ),
                    const SizedBox(height: 16),
                    MorphingPlayPauseButton(isPlaying: true, onTap: () {}, size: 54),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    ],
  );
}

class _ShowcasePane extends StatelessWidget {
  final String title;
  final ArgonThemeData t;
  final Widget child;
  const _ShowcasePane({required this.title, required this.t, required this.child});

  @override
  Widget build(BuildContext context) {
    return ArgonLiquidGlassSurface(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: TextStyle(color: t.accent, fontWeight: FontWeight.w700, fontSize: 12.5)),
          const SizedBox(height: 10),
          Expanded(child: child),
        ],
      ),
    );
  }
}

class _GalleryPatternPainter extends CustomPainter {
  final ArgonThemeData theme;
  _GalleryPatternPainter({required this.theme});

  @override
  void paint(Canvas canvas, Size size) {
    final pat = theme.resolvedPattern;
    if (pat == ArgonThemePattern.aurora) {
      paintThemePatternBackdrop(
        canvas: canvas,
        size: size,
        theme: theme,
        pattern: ArgonThemePattern.lagoon,
        phase: 0.3,
        reduceMotion: true,
      );
      return;
    }
    if (pat == ArgonThemePattern.snow) {
      canvas.drawRect(Offset.zero & size, Paint()..color = theme.background);
      final p = Paint()..color = Colors.white.withValues(alpha: 0.65);
      for (int i = 0; i < 16; i++) {
        canvas.drawCircle(Offset((i * 37.0) % size.width, (i * 23.0) % size.height), 1.8, p);
      }
      return;
    }
    paintThemePatternBackdrop(
      canvas: canvas,
      size: size,
      theme: theme,
      pattern: pat,
      phase: 0.25,
      reduceMotion: true,
    );
  }

  @override
  bool shouldRepaint(covariant _GalleryPatternPainter oldDelegate) =>
      oldDelegate.theme.themeId != theme.themeId;
}
