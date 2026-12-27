import 'dart:io';
import 'dart:math' as math;

import 'package:argonmusic/core/database/app_database.dart';
import 'package:argonmusic/core/settings/app_settings.dart';
import 'package:argonmusic/core/theme/argon_theme.dart';
import 'package:argonmusic/core/theme/argon_theme_catalog.dart';
import 'package:argonmusic/domain/genres/genre_universe_models.dart';
import 'package:argonmusic/domain/genres/genre_universe_service.dart';
import 'package:argonmusic/domain/models/lyrics_models.dart';
import 'package:argonmusic/domain/models/music_models.dart';
import 'package:argonmusic/domain/providers/youtube_music_provider.dart';
import 'package:argonmusic/presentation/controllers/player_controller.dart';
import 'package:argonmusic/presentation/screens/explore_screen.dart';
import 'package:argonmusic/presentation/screens/fullscreen_now_playing.dart';
import 'package:argonmusic/presentation/screens/home_screen.dart';
import 'package:argonmusic/presentation/screens/settings_screen.dart';
import 'package:argonmusic/presentation/shell/desktop_shell.dart';
import 'package:argonmusic/presentation/tv/tv_shell.dart';
import 'package:argonmusic/presentation/widgets/explore/genre_universe_map.dart';
import 'package:argonmusic/src/rust/signal_path.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

double _relativeLuminance(Color c) {
  double linearize(double ch) =>
      ch <= 0.03928 ? ch / 12.92 : math.pow((ch + 0.055) / 1.055, 2.4).toDouble();
  return 0.2126 * linearize(c.r) + 0.7152 * linearize(c.g) + 0.0722 * linearize(c.b);
}

double _wcagContrast(Color fg, Color bg) {
  final l1 = _relativeLuminance(fg);
  final l2 = _relativeLuminance(bg);
  final hi = math.max(l1, l2);
  final lo = math.min(l1, l2);
  return (hi + 0.05) / (lo + 0.05);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('PATCH_FIXES_2 Part 9: Comprehensive QA Audit', () {
    late Directory tempDir;
    late AppDatabase db;
    late PlayerController controller;

    const sampleTrack = Track(
      id: 'qa_track_01',
      title: 'Digital Love (Hi-Res Master)',
      artistName: 'Daft Punk',
      albumName: 'Discovery',
      durationMs: 298000,
      sourceProviderId: 'local',
      isLossless: true,
      codec: 'flac',
      sampleRate: 96000,
      bitDepth: 24,
    );

    const samplePath = SignalPathInfo(
      sourceTitle: 'Digital Love (Hi-Res Master)',
      sourceFormat: 'FLAC 96kHz/24-bit',
      sourceCodec: 'flac',
      sourceContainer: 'FLAC',
      sourceSampleRate: 96000,
      sourceBitDepth: 24,
      sourceChannels: 2,
      sourceBitrateKbps: 2850,
      isLossless: true,
      decoderName: 'Symphonia FLAC',
      processingStages: ['Bit-Perfect Bypass'],
      outputDevice: 'WASAPI Exclusive DAC',
      outputSampleRate: 96000,
      outputBitDepth: 24,
      isBitPerfect: true,
      isExclusiveMode: true,
      statusNote: 'Bit-Perfect Direct Path Active',
    );

    setUp(() async {
      tempDir = Directory.systemTemp.createTempSync('argon_part9_qa_');
      AppSettings().resetToDefaults();
      AppSettings().setCustomSettingsFile(File('${tempDir.path}/settings.json'));
      db = AppDatabase(NativeDatabase.memory());
      controller = PlayerController(startPolling: false, db: db);
      controller.setPlaybackStateForTesting(
        track: sampleTrack,
        signalPath: samplePath,
        playbackState: 'playing',
        positionMs: 42000,
        durationMs: 298000,
      );
      controller.setLyricsForTesting(
        LyricsData(
          trackId: sampleTrack.id,
          isSynced: true,
          source: 'lrclib',
          lines: const [
            LyricLine(startMs: 38000, text: 'Why don\'t you play the game?'),
            LyricLine(startMs: 44000, text: 'Last night I had a dream about you'),
          ],
        ),
      );
    });

    tearDown(() async {
      controller.dispose();
      await db.close();
      if (tempDir.existsSync()) {
        try {
          tempDir.deleteSync(recursive: true);
        } catch (_) {}
      }
    });

    test('1. All built-in themes pass WCAG contrast thresholds without exceptions', () {
      final presets = ArgonThemeCatalog.presets;
      expect(presets.length, greaterThanOrEqualTo(20));

      final failures = <String>[];
      for (final preset in presets) {
        final t = preset.builder();
        final primaryOnBg = _wcagContrast(t.textPrimary, t.background);
        final primaryOnCard = _wcagContrast(t.textPrimary, t.surfaceCard);
        final secondaryOnBg = _wcagContrast(t.textSecondary, t.background);
        final playBg = t.playButtonBackground.colors.first;
        final playBtnContrast = _wcagContrast(t.playButtonForeground, playBg);

        if (primaryOnBg < 4.5) {
          failures.add('${preset.id}: textPrimary/background contrast ${primaryOnBg.toStringAsFixed(2)} < 4.5');
        }
        if (primaryOnCard < 4.5) {
          failures.add('${preset.id}: textPrimary/surfaceCard contrast ${primaryOnCard.toStringAsFixed(2)} < 4.5');
        }
        if (secondaryOnBg < 3.0) {
          failures.add('${preset.id}: textSecondary/background contrast ${secondaryOnBg.toStringAsFixed(2)} < 3.0');
        }
        if (playBtnContrast < 3.0) {
          failures.add('${preset.id}: playButton contrast ${playBtnContrast.toStringAsFixed(2)} < 3.0');
        }
      }

      expect(
        failures,
        isEmpty,
        reason: 'Theme WCAG contrast violations:\n${failures.join('\n')}',
      );
    });

    testWidgets('2. Narrow 360x640 mobile viewport with 1.4x text scaling renders cleanly without overflow', (tester) async {
      final capturedErrors = <String>[];
      String currentScreen = '';
      final prevOnError = FlutterError.onError;
      FlutterError.onError = (details) {
        capturedErrors.add('[$currentScreen] ${details.exceptionAsString()}\n${details.context}');
      };
      addTearDown(() => FlutterError.onError = prevOnError);

      await tester.binding.setSurfaceSize(const Size(360, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      Widget wrapMobile(ArgonThemeData theme, Widget child) {
        return MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(360, 640),
              textScaler: TextScaler.linear(1.4),
            ),
            child: ArgonTheme(
              theme: theme,
              child: Scaffold(backgroundColor: theme.background, body: child),
            ),
          ),
        );
      }

      final themesToTest = [
        ArgonThemeData.dark(isGold: false),
        ArgonThemeData.light(),
      ];

      for (final theme in themesToTest) {
        for (final screen in [
          HomeScreen(controller: controller),
          ExploreScreen(controller: controller),
          SettingsScreen(controller: controller),
          FullscreenNowPlaying(controller: controller, onClose: () {}),
        ]) {
          currentScreen = '${theme.themeId}:${screen.runtimeType}';
          await tester.pumpWidget(wrapMobile(theme, screen));
          await tester.pump(const Duration(milliseconds: 120));
          await tester.pump(const Duration(milliseconds: 120));
        }
      }

      FlutterError.onError = prevOnError;
      expect(
        capturedErrors,
        isEmpty,
        reason: '360x640 @ 1.4x textScale threw FlutterErrors',
      );
    });

    testWidgets('3. Desktop resize (1280x800 -> 900x600) and 1920x1080 TV render cleanly', (tester) async {
      final capturedErrors = <FlutterErrorDetails>[];
      final prevOnError = FlutterError.onError;
      FlutterError.onError = (details) {
        capturedErrors.add(details);
      };
      addTearDown(() => FlutterError.onError = prevOnError);

      // Desktop 1280x800 -> 900x600 resize
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          home: ArgonTheme(
            theme: ArgonThemeData.obsidianBloom(),
            child: DesktopShell(controller: controller),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 150));

      await tester.binding.setSurfaceSize(const Size(900, 600));
      await tester.pump(const Duration(milliseconds: 150));

      // TV 1920x1080
      await tester.binding.setSurfaceSize(const Size(1920, 1080));
      await tester.pumpWidget(
        MaterialApp(
          home: ArgonTheme(
            theme: ArgonThemeData.dark(isGold: true),
            child: TvShell(controller: controller),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 150));

      FlutterError.onError = prevOnError;
      expect(
        capturedErrors.map((e) => e.exceptionAsString()).toList(),
        isEmpty,
        reason: 'Desktop resize / TV 1080p threw FlutterErrors',
      );
    });

    test('4. Audio quality settings & signal path remain invariant (Priority 0)', () {
      final s = AppSettings();
      s.setBitPerfect(true);
      s.setOutputPrecision32Bit(true);
      s.setLoudnessNormalization(true);
      expect(s.bitPerfectEnabled, isTrue);
      expect(s.outputPrecision32Bit, isTrue);
      expect(s.loudnessNormalization, isTrue);
      expect(controller.currentSignalPath?.isBitPerfect, isTrue);
      expect(controller.currentSignalPath?.sourceSampleRate, 96000);
      expect(controller.currentSignalPath?.sourceBitDepth, 24);
    });

    testWidgets('5. Accelerated theme-switch and Genre Universe soak stability', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final graph = GenreUniverseService.buildSourcedGraph(
        genres: YouTubeMusicProvider.staticGenreCatalog,
        seedGenres: const {'Hindi': 4.5, 'Lo-fi': 3.5},
      );
      final themes = ArgonThemeCatalog.presets.take(8).toList();

      for (final preset in themes) {
        final t = preset.builder();
        await tester.pumpWidget(
          MaterialApp(
            home: ArgonTheme(
              theme: t,
              child: Scaffold(
                backgroundColor: t.background,
                body: GenreUniverseMap(
                  controller: controller,
                  graph: graph,
                ),
              ),
            ),
          ),
        );
        for (int f = 0; f < 5; f++) {
          await tester.pump(const Duration(milliseconds: 16));
        }
      }
      expect(find.byType(GenreUniverseMap), findsOneWidget);
      expect(graph, isA<GenreUniverseGraph>());
    });
  });
}
