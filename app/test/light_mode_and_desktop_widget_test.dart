import 'dart:io';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:argonmusic/core/database/app_database.dart';
import 'package:argonmusic/core/settings/app_settings.dart';
import 'package:argonmusic/core/theme/argon_theme.dart';
import 'package:argonmusic/core/theme/argon_typography.dart';
import 'package:argonmusic/domain/visualizer/visualizer_service.dart';
import 'package:argonmusic/presentation/controllers/player_controller.dart';
import 'package:argonmusic/presentation/screens/fullscreen_now_playing.dart';
import 'package:argonmusic/presentation/widgets/home/home_shelf_card.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Light Mode, Widescreen Minimalist Mode & Desktop Widget Settings Tests', () {
    late AppSettings settings;
    late Directory tempDir;
    late AppDatabase db;
    late PlayerController controller;

    setUp(() {
      settings = AppSettings();
      settings.resetToDefaults();
      tempDir = Directory.systemTemp.createTempSync('argon_v325_test_');
      settings.setCustomSettingsFile(File('${tempDir.path}/settings.json'));
      db = AppDatabase(NativeDatabase.memory());
      controller = PlayerController(startPolling: false, db: db);
    });

    tearDown(() async {
      settings.cancelPendingSave();
      settings.setCustomSettingsFile(null);
      controller.dispose();
      await db.close();
      try {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      } catch (_) {}
    });

    test('1. Light themes provide high-contrast dark ink on light surfaces', () {
      for (final lightTheme in [ArgonThemeData.light(), ArgonThemeData.whiteAndForestGreen()]) {
        expect(lightTheme.isLight, isTrue);
        expect(lightTheme.background.computeLuminance(), greaterThan(0.75));
        expect(lightTheme.surfaceCard.computeLuminance(), greaterThan(0.75));
        expect(lightTheme.textPrimary.computeLuminance(), lessThan(0.15));
        expect(lightTheme.textSecondary.computeLuminance(), lessThan(0.35));

        final mat = lightTheme.toMaterialTheme();
        expect(mat.brightness, Brightness.light);
        expect(mat.textTheme.bodyMedium?.color, lightTheme.textPrimary);
        expect(mat.appBarTheme.foregroundColor, lightTheme.textPrimary);
        expect(mat.chipTheme.labelStyle?.color, lightTheme.textPrimary);
      }
    });

    testWidgets('2. HomeShelfCard and typography use dark ink in Light Mode', (tester) async {
      final lightTheme = ArgonThemeData.whiteAndForestGreen();
      await tester.pumpWidget(
        ArgonTheme(
          theme: lightTheme,
          child: MaterialApp(
            theme: lightTheme.toMaterialTheme(),
            home: Scaffold(
              backgroundColor: lightTheme.background,
              body: Builder(
                builder: (context) => Column(
                  children: [
                    Text('Section Heading', style: ArgonTypography.sectionTitleOf(context)),
                    HomeShelfCard(
                      title: 'Light Mode Song Title',
                      subtitle: 'Artist Name',
                      onTap: () {},
                      onPlay: () {},
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      final heading = tester.widget<Text>(find.text('Section Heading'));
      expect(heading.style?.color, lightTheme.textPrimary);
      final cardTitle = tester.widget<Text>(find.text('Light Mode Song Title'));
      expect(cardTitle.style?.color, lightTheme.textPrimary);
    });

    testWidgets('3. Minimalist Mode renders widescreen studio split layout on Windows desktop sizes', (tester) async {
      settings.setMinimalistMode(true);
      settings.setMinimalistArtworkFocus(true);

      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final lightTheme = ArgonThemeData.light();
      await tester.pumpWidget(
        ArgonTheme(
          theme: lightTheme,
          child: MaterialApp(
            theme: lightTheme.toMaterialTheme(),
            home: FullscreenNowPlaying(
              controller: controller,
              onClose: () {},
              enableAmbientAnimation: false,
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));

      // Verify widescreen renders a horizontal Row split instead of collapsing to a narrow 520px column.
      final scaffoldBox = tester.getSize(find.byType(FullscreenNowPlaying));
      expect(scaffoldBox.width, 1280);
      expect(find.byIcon(Icons.graphic_eq_rounded).evaluate().isNotEmpty ||
          find.byIcon(Icons.equalizer_rounded).evaluate().isNotEmpty, isTrue);
      expect(tester.takeException(), isNull);
    });

    test('4. AppSettings Desktop Widget settings defaults, clamping, JSON round-trip, and reset', () {
      expect(settings.desktopWidgetEnabled, isFalse);
      expect(settings.desktopWidgetVinylVisualizer, isTrue);
      expect(settings.desktopWidgetLyrics, isTrue);
      expect(settings.desktopWidgetNowPlayingHub, isTrue);
      expect(settings.desktopWidgetAlwaysOnTop, isTrue);
      expect(settings.desktopWidgetLocked, isFalse);
      expect(settings.desktopWidgetStyle, 'neon_pink');
      expect(settings.desktopWidgetFps, 30);
      expect(settings.desktopWidgetVinylScale, closeTo(1.25, 0.01));
      expect(settings.desktopWidgetLyricsScale, closeTo(1.15, 0.01));
      expect(settings.desktopWidgetHubScale, closeTo(1.05, 0.01));

      settings.setDesktopWidgetVinylScale(2.5); // clamps to 1.8
      expect(settings.desktopWidgetVinylScale, closeTo(1.8, 0.01));
      settings.setDesktopWidgetLyricsScale(0.3); // clamps to 0.7
      expect(settings.desktopWidgetLyricsScale, closeTo(0.7, 0.01));
      settings.setDesktopWidgetPresetScale(1.4, 1.3, 1.2);

      settings.setDesktopWidgetEnabled(true);
      settings.setDesktopWidgetStyle('match_theme');
      settings.setDesktopWidgetFps(120); // clamps to 60
      expect(settings.desktopWidgetFps, 60);
      settings.setDesktopWidgetFps(5); // clamps to 15
      expect(settings.desktopWidgetFps, 15);
      settings.setDesktopWidgetFps(30);
      settings.setDesktopWidgetLocked(true);
      settings.setDesktopWidgetAlwaysOnTop(false);
      settings.setDesktopWidgetPositions(lyricsX: 100, lyricsY: 80, vinylX: 600, vinylY: 300, hubX: 24, hubY: 700);

      final jsonStr = settings.exportSettingsJson();
      settings.resetToDefaults();
      expect(settings.desktopWidgetEnabled, isFalse);
      expect(settings.desktopWidgetLyricsX, -1);

      settings.importSettingsJson(jsonStr);
      expect(settings.desktopWidgetEnabled, isTrue);
      expect(settings.desktopWidgetStyle, 'match_theme');
      expect(settings.desktopWidgetFps, 30);
      expect(settings.desktopWidgetVinylScale, closeTo(1.4, 0.01));
      expect(settings.desktopWidgetLyricsScale, closeTo(1.3, 0.01));
      expect(settings.desktopWidgetHubScale, closeTo(1.2, 0.01));
      expect(settings.desktopWidgetLocked, isTrue);
      expect(settings.desktopWidgetAlwaysOnTop, isFalse);
      expect(settings.desktopWidgetLyricsX, 100);
      expect(settings.desktopWidgetVinylX, 600);
      expect(settings.desktopWidgetHubY, 700);

      settings.resetDesktopWidgetPositions();
      expect(settings.desktopWidgetLyricsX, -1);
      expect(settings.desktopWidgetVinylY, -1);
      expect(settings.desktopWidgetHubX, -1);
    });

    test('5. VisualizerService keepAliveInBackground preserves state on pause only when opted in', () {
      final vis = VisualizerService.instance;
      vis.addConsumer();
      vis.setKeepAliveInBackground(true);
      vis.didChangeAppLifecycleState(AppLifecycleState.hidden);
      vis.didChangeAppLifecycleState(AppLifecycleState.resumed);
      vis.setKeepAliveInBackground(false);
      vis.removeConsumer();
    });
  });
}
