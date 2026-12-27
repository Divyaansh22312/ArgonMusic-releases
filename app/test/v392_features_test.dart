import 'package:drift/native.dart';
import 'package:flutter/material.dart' hide RepeatMode;
import 'package:flutter_test/flutter_test.dart';
import 'package:argonmusic/core/database/app_database.dart';
import 'package:argonmusic/core/settings/app_settings.dart';
import 'package:argonmusic/core/theme/argon_theme.dart';
import 'package:argonmusic/core/theme/argon_typography.dart';
import 'package:argonmusic/core/widgets/argon_motion_widgets.dart';
import 'package:argonmusic/domain/models/music_models.dart';
import 'package:argonmusic/presentation/controllers/player_controller.dart';
import 'package:argonmusic/presentation/screens/home_screen.dart';
import 'package:argonmusic/presentation/screens/settings_screen.dart';
import 'package:argonmusic/presentation/widgets/player/audio_device_picker_sheet.dart';

void main() {
  group('v3.9.2 Fixes & Features', () {
    setUp(() {
      AppSettings().setReduceMotion(true);
      AppSettings().setEditorialStudioMode(false);
      AppSettings().setGlowingProgressBar(true);
    });

    tearDown(() {
      AppSettings().setEditorialStudioMode(false);
      AppSettings().setReduceMotion(false);
    });

    test('1. Playlist looping wraps cleanly and strips/blocks Autoplay tracks', () async {
      final db = AppDatabase(NativeDatabase.memory());
      final controller = PlayerController(startPolling: false, db: db);
      addTearDown(() async {
        controller.dispose();
        await db.close();
      });

      AppSettings().setAutoplay(true);
      final tracks = [
        const Track(
          id: 'pl_1',
          title: 'Track One',
          artistName: 'Artist A',
          albumName: 'Playlist Album',
          durationMs: 180000,
          sourceProviderId: 'youtube',
        ),
        const Track(
          id: 'pl_2',
          title: 'Track Two',
          artistName: 'Artist B',
          albumName: 'Playlist Album',
          durationMs: 190000,
          sourceProviderId: 'youtube',
        ),
        const Track(
          id: 'pl_3',
          title: 'Track Three',
          artistName: 'Artist C',
          albumName: 'Playlist Album',
          durationMs: 200000,
          sourceProviderId: 'youtube',
        ),
      ];

      await controller.playQueue(tracks, startIndex: 0);
      controller.setRepeatMode(RepeatMode.all);

      expect(controller.repeatMode, RepeatMode.all);
      expect(controller.queue.length, 3);

      // Advance from 0 -> 1 -> 2 -> wraps cleanly to 0
      await controller.next();
      expect(controller.queueIndex, 1);
      expect(controller.currentTrack?.id, 'pl_2');

      await controller.next();
      expect(controller.queueIndex, 2);
      expect(controller.currentTrack?.id, 'pl_3');

      await controller.next();
      expect(controller.queueIndex, 0);
      expect(controller.currentTrack?.id, 'pl_1');

      // Calling extendQueueWithAutoplay while RepeatMode.all is active must return false
      final extended = await controller.extendQueueWithAutoplay();
      expect(extended, isFalse);
      expect(controller.queue.length, 3);
    });

    test('2. Audio output device switching supports live and between-songs modes', () async {
      final db = AppDatabase(NativeDatabase.memory());
      final controller = PlayerController(startPolling: false, db: db);
      addTearDown(() async {
        controller.dispose();
        await db.close();
      });

      await controller.selectAudioOutputDevice('Sony WH-1000XM5', onNextSong: true);
      expect(controller.pendingAudioDeviceId, 'Sony WH-1000XM5');

      await controller.selectAudioOutputDevice('Speakers (Realtek)', onNextSong: false);
      expect(controller.selectedAudioDeviceId, 'Speakers (Realtek)');
      expect(controller.pendingAudioDeviceId, isEmpty);
    });

    test('3. Typography overhaul pairs distinctive display font for headings with clean sans-serif for content', () {
      expect(ArgonTypography.heroTitle.fontFamily, ArgonTypography.displayFontFamily);
      expect(ArgonTypography.sectionTitle.fontFamily, ArgonTypography.displayFontFamily);
      expect(ArgonTypography.editorialHeadline.fontFamily, ArgonTypography.displayFontFamily);
      expect(ArgonTypography.body.fontFamily, ArgonTypography.fontFamily);
      expect(ArgonTypography.trackTitle.fontFamily, ArgonTypography.fontFamily);
      expect(ArgonTypography.timecode.fontFeatures, isNotEmpty);

      // Theme polish: ColorScheme.secondary matches the theme's actual secondaryAccent
      final aurora = ArgonThemeData.auroraDark();
      final mat = aurora.toMaterialTheme();
      expect(mat.colorScheme.secondary, aurora.secondaryAccent);
      expect(mat.textTheme.displayLarge?.fontFamily, ArgonTypography.displayFontFamily);
    });

    testWidgets('4. Editorial Studio mode renders magazine home screen respecting user theme', (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final db = AppDatabase(NativeDatabase.memory());
      final controller = PlayerController(startPolling: false, db: db);
      addTearDown(() async {
        controller.dispose();
        await db.close();
      });

      AppSettings().setEditorialStudioMode(true);
      final royalTheme = ArgonThemeData.royalAurum();

      await tester.pumpWidget(
        MaterialApp(
          theme: royalTheme.toMaterialTheme(),
          home: ArgonTheme(
            theme: royalTheme,
            child: Scaffold(
              backgroundColor: royalTheme.background,
              body: HomeScreen(controller: controller),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 250));

      expect(find.byKey(const Key('editorial_magazine_home_root')), findsOneWidget);
      expect(find.textContaining('ARGON EDITORIAL STUDIO'), findsOneWidget);
    });

    testWidgets('5. Premium glowing progress bar & AudioOutputDeviceSheet render cleanly', (tester) async {
      final db = AppDatabase(NativeDatabase.memory());
      final controller = PlayerController(startPolling: false, db: db);
      addTearDown(() async {
        controller.dispose();
        await db.close();
      });

      final darkTheme = ArgonThemeData.auroraDark();
      await tester.pumpWidget(
        MaterialApp(
          theme: darkTheme.toMaterialTheme(),
          home: ArgonTheme(
            theme: darkTheme,
            child: Scaffold(
              body: Column(
                children: [
                  SizedBox(
                    width: 320,
                    child: HoverSeekSlider(
                      progress: 0.45,
                      durationMs: 240000,
                      formatTime: (ms) => '${ms ~/ 60000}:${((ms ~/ 1000) % 60).toString().padLeft(2, '0')}',
                      onSeek: (_) {},
                    ),
                  ),
                  Expanded(
                    child: AudioOutputDeviceSheet(controller: controller),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(HoverSeekSlider), findsOneWidget);
      expect(find.text('Audio Output Device'), findsOneWidget);
      expect(find.text('Switch Live Now'), findsOneWidget);
      expect(find.text('Switch Next Song'), findsOneWidget);
    });

    testWidgets('6. SettingsScreen organizes Audio/Lossless, Performance, and Language into proper categories', (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final db = AppDatabase(NativeDatabase.memory());
      final controller = PlayerController(startPolling: false, db: db);
      addTearDown(() async {
        controller.dispose();
        await db.close();
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: Scaffold(
            body: SettingsScreen(controller: controller),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Default desktop category is Audio with Lossless & Audio options together
      expect(find.text('Audio & Lossless'), findsOneWidget);
      expect(find.text('Pluggable Lossless Modules (Streaming Fallback)'), findsOneWidget);
      expect(find.byKey(const Key('settings_switch_audio_device_btn')), findsOneWidget);

      // Tap Performance -> must show Performance & Battery, NOT Appearance!
      final perfFinder = find.text('Performance');
      await tester.ensureVisible(perfFinder);
      await tester.tap(perfFinder);
      await tester.pumpAndSettle();
      expect(find.text('Performance & Battery'), findsOneWidget);
      expect(find.text('High Performance Mode'), findsOneWidget);
      expect(find.text('Battery Saver Mode'), findsOneWidget);

      // Tap Language -> must show Language & Translation, NOT Miscellaneous!
      final langFinder = find.text('Language');
      await tester.ensureVisible(langFinder);
      await tester.tap(langFinder);
      await tester.pumpAndSettle();
      expect(find.text('Language & Translation'), findsOneWidget);
      expect(find.text('Application Language'), findsOneWidget);
    });
  });
}
