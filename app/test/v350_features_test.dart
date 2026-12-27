import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:argonmusic/core/database/app_database.dart';
import 'package:argonmusic/core/settings/app_settings.dart';
import 'package:argonmusic/core/theme/argon_theme.dart';
import 'package:argonmusic/domain/models/lyrics_models.dart';
import 'package:argonmusic/domain/models/music_models.dart';
import 'package:argonmusic/domain/social/argon_social_service.dart';
import 'package:argonmusic/domain/visualizer/visualizer_preset.dart';
import 'package:argonmusic/presentation/controllers/player_controller.dart';
import 'package:argonmusic/presentation/screens/fullscreen_now_playing.dart';
import 'package:argonmusic/presentation/tv/tv_shell.dart';
import 'package:argonmusic/presentation/widgets/player/music_video_player_widget.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('v3.5.0 Account Insights Accuracy', () {
    late AppDatabase db;

    setUp(() async {
      db = AppDatabase(NativeDatabase.memory());
    });

    tearDown(() async {
      await db.close();
    });

    test('getReplayStatistics excludes skipped/start events and sums 1h+ dwell accurately', () async {
      // Simulate skipping "Skipped Song" 6 times quickly (3s each)
      for (int i = 0; i < 6; i++) {
        await db.logListeningEvent(
          trackId: 'skip_track',
          title: 'Skipped Song',
          artistName: 'Skip Artist',
          albumName: 'Skip Album',
          durationMs: 210000,
          sourceProviderId: 'youtube',
          eventType: 'start',
          playbackFraction: 0.0,
          dwellSeconds: 0,
        );
        await db.logListeningEvent(
          trackId: 'skip_track',
          title: 'Skipped Song',
          artistName: 'Skip Artist',
          albumName: 'Skip Album',
          durationMs: 210000,
          sourceProviderId: 'youtube',
          eventType: 'skip',
          playbackFraction: 0.02,
          dwellSeconds: 3,
        );
      }

      // Simulate completing "Real Favorite" 15 times at 240s each = 3600s (1 hour)
      for (int i = 0; i < 15; i++) {
        await db.logListeningEvent(
          trackId: 'real_track_$i',
          title: 'Real Favorite',
          artistName: 'Real Artist',
          albumName: 'Real Album',
          durationMs: 240000,
          sourceProviderId: 'youtube',
          eventType: 'start',
          playbackFraction: 0.0,
          dwellSeconds: 0,
        );
        await db.logListeningEvent(
          trackId: 'real_track_$i',
          title: 'Real Favorite',
          artistName: 'Real Artist',
          albumName: 'Real Album',
          durationMs: 240000,
          sourceProviderId: 'youtube',
          eventType: 'complete',
          playbackFraction: 1.0,
          dwellSeconds: 240,
        );
      }

      final stats = await db.getReplayStatistics();
      expect(stats['totalPlays'], equals(15));
      expect(stats['totalDwellSec'] as int, greaterThanOrEqualTo(3600));

      final topSongs = stats['topSongs'] as List;
      expect(topSongs, isNotEmpty);
      expect(topSongs.first['title'], equals('Real Favorite'));
      expect(topSongs.first['count'], equals(15));
      expect(topSongs.any((s) => s['title'] == 'Skipped Song'), isFalse);

      final topArtists = stats['topArtists'] as List;
      expect(topArtists.first['name'], equals('Real Artist'));
      expect(topArtists.any((a) => a['name'] == 'Skip Artist'), isFalse);

      final profile = await ArgonSocialService.instance.buildPersonalProfile(db);
      expect(profile.totalPlays, equals(15));
      expect(profile.totalHours, closeTo(1.0, 0.05));
      expect(profile.topArtists.first.key, equals('Real Artist'));
    });
  });

  group('v3.5.0 Obsidian Bloom & Visual Features', () {
    test('Obsidian Bloom theme uses exact specification tokens and green wave preset', () {
      final ob = ArgonThemeData.obsidianBloom();
      expect(ob.themeId, equals('obsidian_bloom'));
      expect(ob.background, equals(const Color(0xFF071A14)));
      expect(ob.surfaceCard, equals(const Color(0xFF10271F)));
      expect(ob.accent, equals(const Color(0xFF36C98A)));
      expect(ob.secondaryAccent, equals(const Color(0xFFA4C7A8)));

      expect(VisualizerPreset.obsidianBloomWave.style, equals(VisualizerStyle.wave));
    });

    testWidgets('Minimalist Now Playing renders animated under-title lyric preview ticker', (tester) async {
      AppSettings.enablePersistenceTimer = false;
      final settings = AppSettings();
      settings.setMinimalistMode(true);
      settings.setCinematicFocusMode(false);
      settings.setSelectedDarkTheme('Obsidian Bloom', switchToDarkMode: true);

      final db = AppDatabase(NativeDatabase.memory());
      final controller = PlayerController(db: db, startPolling: false);
      addTearDown(() async {
        settings.setMinimalistMode(false);
        controller.dispose();
        await db.close();
      });

      const track = Track(
        id: 'lyr_min_test',
        title: 'Emerald Nocturne',
        artistName: 'Test Artist',
        albumName: 'Obsidian EP',
        durationMs: 180000,
        sourceProviderId: 'youtube',
      );
      controller.setLyricsForTesting(
        const LyricsData(
          trackId: 'lyr_min_test',
          source: 'LRCLIB',
          isSynced: true,
          lines: [
            LyricLine(startMs: 0, text: 'First shimmering verse', durationMs: 5000),
            LyricLine(startMs: 5000, text: 'Second floating chorus', durationMs: 5000),
          ],
        ),
        track: track,
        positionMs: 1500,
      );

      tester.view.physicalSize = const Size(420, 880);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        MaterialApp(
          home: ArgonTheme(
            theme: ArgonThemeData.obsidianBloom(),
            child: FullscreenNowPlaying(
              controller: controller,
              onClose: () {},
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byKey(const Key('minimalist_lyric_preview')), findsOneWidget);
      expect(find.text('First shimmering verse'), findsOneWidget);
    });

    test('MusicVideoPlayerWidget exposes fullscreen toggle callback contract', () async {
      final db = AppDatabase(NativeDatabase.memory());
      final ctrl = PlayerController(db: db, startPolling: false);
      final widget = MusicVideoPlayerWidget(
        videoId: 'mv_test',
        title: 'Song',
        artist: 'Artist',
        controller: ctrl,
        isFullscreen: true,
        onToggleFullscreen: () {},
      );
      expect(widget.isFullscreen, isTrue);
      expect(widget.onToggleFullscreen, isNotNull);
      ctrl.dispose();
      await db.close();
    });

    testWidgets('Android TV TvShell renders 10-foot rail, search, stage & settings cleanly', (tester) async {
      final db = AppDatabase(NativeDatabase.memory());
      final controller = PlayerController(db: db, startPolling: false);
      addTearDown(() async {
        controller.dispose();
        await db.close();
      });

      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        MaterialApp(
          home: ArgonTheme(
            theme: ArgonThemeData.obsidianBloom(),
            child: TvShell(controller: controller),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('ARGON TV'), findsOneWidget);
      expect(find.text('Search'), findsOneWidget);
      expect(find.text('Library'), findsOneWidget);
      expect(find.text('Now Playing'), findsAtLeastNWidgets(1));
      expect(find.text('Settings'), findsOneWidget);

      await tester.tap(find.text('Settings'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Obsidian Bloom'), findsOneWidget);
      expect(find.text('Audio Signal Path & HDMI Stats'), findsNothing);
    });
  });
}
