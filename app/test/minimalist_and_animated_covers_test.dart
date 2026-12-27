import 'dart:io';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:argonmusic/core/database/app_database.dart';
import 'package:argonmusic/core/settings/app_settings.dart';
import 'package:argonmusic/core/theme/argon_theme.dart';
import 'package:argonmusic/domain/models/music_models.dart';
import 'package:argonmusic/domain/playlists/playlist_cover_models.dart';
import 'package:argonmusic/domain/playlists/playlist_cover_service.dart';
import 'package:argonmusic/domain/video/video_stream_resolver.dart';
import 'package:argonmusic/presentation/controllers/player_controller.dart';
import 'package:argonmusic/presentation/screens/detail_screen.dart';
import 'package:argonmusic/presentation/screens/fullscreen_now_playing.dart';
import 'package:argonmusic/presentation/screens/settings_screen.dart';
import 'package:argonmusic/presentation/widgets/playlists/animated_playlist_cover.dart';
import 'package:argonmusic/presentation/widgets/playlists/playlist_cover_customizer_sheet.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Minimalist Mode & Custom Animated Playlist Covers Tests', () {
    late AppSettings settings;
    late Directory tempDir;
    late AppDatabase db;
    late PlayerController controller;

    setUp(() {
      settings = AppSettings();
      settings.resetToDefaults();
      tempDir = Directory.systemTemp.createTempSync('argon_minimalist_test_');
      settings.setCustomSettingsFile(File('${tempDir.path}/settings.json'));
      PlaylistCoverService.instance.setCustomStorageFile(File('${tempDir.path}/covers.json'));
      PlaylistCoverService.instance.clearInMemoryForTesting();

      db = AppDatabase(NativeDatabase.memory());
      controller = PlayerController(startPolling: false, db: db);
    });

    tearDown(() async {
      settings.cancelPendingSave();
      settings.setCustomSettingsFile(null);
      PlaylistCoverService.instance.setCustomStorageFile(null);
      controller.dispose();
      await db.close();
      try {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      } catch (_) {}
    });

    test('1. AppSettings Minimalist Mode defaults and JSON roundtrip persist accurately', () {
      expect(settings.minimalistMode, isFalse);
      expect(settings.isMinimalistFocusPlayer, isFalse);

      settings.setMinimalistMode(true);
      settings.setMinimalistArtworkFocus(true);
      settings.setMinimalistCompactPlayer(false);
      settings.setMinimalistHideBadges(true);
      settings.setMinimalistHairlineSurfaces(true);

      expect(settings.isMinimalistFocusPlayer, isTrue);
      expect(settings.isMinimalistCompactBar, isFalse);
      expect(settings.isMinimalistBadgesHidden, isTrue);
      expect(settings.isMinimalistHairline, isTrue);

      final exported = settings.exportSettingsJson();
      settings.resetToDefaults();
      expect(settings.minimalistMode, isFalse);

      settings.importSettingsJson(exported);
      expect(settings.minimalistMode, isTrue);
      expect(settings.minimalistArtworkFocus, isTrue);
      expect(settings.minimalistCompactPlayer, isFalse);
      expect(settings.minimalistHideBadges, isTrue);
      expect(settings.minimalistHairlineSurfaces, isTrue);
    });

    test('2. CustomPlaylistCoverConfig serialization & PlaylistCoverService persistence roundtrip', () async {
      final service = PlaylistCoverService.instance;
      final defaultLiked = service.resolveConfig(playlistId: 'liked_songs');
      expect(defaultLiked.style, AnimatedCoverStyle.auroraMesh);
      expect(defaultLiked.customLabel, 'FAVORITES');

      final custom = CustomPlaylistCoverConfig(
        playlistId: 'pl_custom_1',
        style: AnimatedCoverStyle.orbitalVinyl,
        paletteId: 'royal_violet',
        customColors: const [0xFF8B5CF6, 0xFFC026D3, 0xFF311042],
        iconCode: Icons.headphones_rounded.codePoint,
        customLabel: 'STUDIO 2026',
        animate: true,
      );

      await service.saveConfig(custom);
      final resolved = service.resolveConfig(playlistId: 'pl_custom_1');
      expect(resolved.style, AnimatedCoverStyle.orbitalVinyl);
      expect(resolved.paletteId, 'royal_violet');
      expect(resolved.customLabel, 'STUDIO 2026');
      expect(File('${tempDir.path}/covers.json').existsSync(), isTrue);

      final roundtrip = CustomPlaylistCoverConfig.fromJson(custom.toJson());
      expect(roundtrip.style, AnimatedCoverStyle.orbitalVinyl);
      expect(roundtrip.customLabel, 'STUDIO 2026');
    });

    testWidgets('3. SettingsScreen exposes dedicated Minimalist Mode section and toggles work', (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        MaterialApp(
          home: ArgonTheme(
            theme: ArgonThemeData.dark(),
            child: Scaffold(
              body: SettingsScreen(controller: controller),
            ),
          ),
        ),
      );
      await tester.pump();

      final minFinder = find.text('Minimalist Mode');
      expect(minFinder, findsOneWidget);
      await tester.ensureVisible(minFinder);
      await tester.tap(minFinder);
      await tester.pump();

      expect(find.text('Enable Minimalist Mode'), findsOneWidget);
      expect(find.text('Audiophile Studio Minimal'), findsOneWidget);
      expect(find.text('Focus Now-Playing Canvas'), findsOneWidget);

      await tester.tap(find.text('Enable Minimalist Mode'));
      await tester.pump();
      expect(settings.minimalistMode, isTrue);
    });

    testWidgets('4. FullscreenNowPlaying renders Minimalist Focus layout honoring user themes', (tester) async {
      tester.view.physicalSize = const Size(430, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      settings.setMinimalistMode(true);
      settings.setMinimalistArtworkFocus(true);

      const testTrack = Track(
        id: 'test_min_track',
        title: 'Nights',
        artistName: 'Frank Ocean',
        albumName: 'Blonde',
        durationMs: 307000,
        sourceProviderId: 'local',
        isLossless: true,
      );
      await controller.playTrackItem(testTrack);

      // Test with Forest Green Light Theme to prove user theme inheritance
      final lightTheme = ArgonThemeData.whiteAndForestGreen();
      await tester.pumpWidget(
        MaterialApp(
          home: ArgonTheme(
            theme: lightTheme,
            child: FullscreenNowPlaying(
              controller: controller,
              onClose: () {},
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));

      final scaffold = tester.widget<Scaffold>(find.byType(Scaffold).last);
      expect(scaffold.backgroundColor, lightTheme.background);
      expect(find.text('Nights'), findsOneWidget);
      expect(find.text('Frank Ocean'), findsOneWidget);
    });

    testWidgets('4b. Minimalist Focus exposes hidden features + Music Video in 3-dot menu and never silently blocks explicit video requests', (tester) async {
      tester.view.physicalSize = const Size(430, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      settings.setMinimalistMode(true);
      settings.setMinimalistArtworkFocus(true);

      const testTrack = Track(
        id: 'test_min_track_audio_first',
        title: 'Pink + White',
        artistName: 'Frank Ocean',
        albumName: 'Blonde',
        durationMs: 184000,
        sourceProviderId: 'youtube',
      );
      VideoStreamResolver.seedProbeCacheForTesting(
        videoId: testTrack.id,
        title: testTrack.title,
        artist: testTrack.artistName,
        resolvedVideoId: testTrack.id,
      );
      await controller.playTrackItem(testTrack);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: FullscreenNowPlaying(
              controller: controller,
              onClose: () {},
              startInMusicVideo: false,
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));

      // Default entry in Minimalist mode stays audio/artwork primary
      expect(find.text('Syncing Official Music Video...'), findsNothing);

      // Tap 3-dot menu to verify Music Video + hidden Minimalist features are available
      final moreBtns = find.byIcon(Icons.more_horiz_rounded);
      expect(moreBtns, findsWidgets);
      await tester.tap(moreBtns.first);
      await tester.pumpAndSettle();

      expect(find.text('Switch to Music Video'), findsOneWidget);
      expect(find.text('Synced Lyrics'), findsOneWidget);
      expect(find.text('Karaoke Mode (Vocal Cut)'), findsOneWidget);
      expect(find.text('Musical Universe 3D'), findsOneWidget);
      expect(find.text('Audio Visualizer'), findsOneWidget);
      expect(find.text('Constellation Ambient Display'), findsOneWidget);
      expect(find.text('Lyric Story Card Studio'), findsOneWidget);
      expect(find.text('Share to Story (9:16 Studio)'), findsOneWidget);
      expect(find.text('Equalizer, Reverb & Sound FX'), findsOneWidget);
      expect(find.text('Audio Signal Path'), findsNothing);
      expect(find.text('Add to Playlist'), findsOneWidget);
      expect(find.text('Download for Offline'), findsOneWidget);
      expect(find.text('Sonic Match'), findsOneWidget);
      expect(find.text('Share Track'), findsOneWidget);

      // Dismiss sheet and verify explicit requestOpenMusicVideo() is NOT silently blocked
      Navigator.of(tester.element(find.text('Switch to Music Video'))).pop();
      await tester.pumpAndSettle();
      AppSettings().setBatterySaverMode(true);
      addTearDown(() => AppSettings().setBatterySaverMode(false));
      controller.requestOpenMusicVideo();
      await tester.pumpAndSettle();
      expect(find.text('Video paused in Battery Saver'), findsOneWidget);
    });

    testWidgets('5. AnimatedPlaylistCover renders all 5 motion styles without overflow', (tester) async {
      for (final style in AnimatedCoverStyle.values) {
        final cfg = CustomPlaylistCoverConfig(
          playlistId: 'pl_${style.name}',
          style: style,
          paletteId: 'theme_sync',
          customLabel: 'MIX',
          animate: false, // static frame pump
        );

        await tester.pumpWidget(
          MaterialApp(
            home: ArgonTheme(
              theme: ArgonThemeData.blackAndPurple(),
              child: Scaffold(
                body: Center(
                  child: SizedBox(
                    width: 160,
                    height: 160,
                    child: AnimatedPlaylistCover(
                      playlistId: 'pl_${style.name}',
                      title: 'Late Night Vibes',
                      configOverride: cfg,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(find.text('Late Night Vibes'), findsOneWidget);
        expect(find.text('MIX'), findsOneWidget);
      }
    });

    testWidgets('6. PlaylistCoverCustomizerSheet allows editing style and label', (tester) async {
      tester.view.physicalSize = const Size(900, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        MaterialApp(
          home: ArgonTheme(
            theme: ArgonThemeData.light(),
            child: const Scaffold(
              body: PlaylistCoverCustomizerSheet(
                playlistId: 'pl_edit_test',
                playlistTitle: 'My Chill Mix',
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Customize Animated Cover'), findsOneWidget);
      expect(find.text('Prism Waves'), findsOneWidget);
      await tester.tap(find.text('Prism Waves'));
      await tester.pump();

      await tester.enterText(find.byType(TextField), 'CHILL 26');
      await tester.pump();

      await tester.tap(find.text('Save Cover'));
      await tester.pump();

      final saved = PlaylistCoverService.instance.resolveConfig(playlistId: 'pl_edit_test');
      expect(saved.style, AnimatedCoverStyle.prismWaves);
      expect(saved.customLabel, 'CHILL 26');
    });

    testWidgets('7. DetailScreen honors preloaded Smart Playlist tracks and active theme background', (tester) async {
      tester.view.physicalSize = const Size(1100, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      const smartPlaylist = Playlist(
        id: 'smart_heavy_rotation',
        title: 'Heavy Rotation',
        description: 'Top tracks',
        ownerName: 'Smart Mix',
        sourceProviderId: 'smart',
        tracks: [
          Track(
            id: 'trk_1',
            title: 'Midnight City',
            artistName: 'M83',
            albumName: 'Hurry Up',
            durationMs: 243000,
            sourceProviderId: 'local',
            isLossless: true,
          ),
        ],
      );

      final lightTheme = ArgonThemeData.light();
      await tester.pumpWidget(
        MaterialApp(
          home: ArgonTheme(
            theme: lightTheme,
            child: DetailScreen(
              item: smartPlaylist,
              onBack: () {},
              controller: controller,
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));

      final scaffold = tester.widget<Scaffold>(find.byType(Scaffold).last);
      // v3.9.34: Playlists always render an atmospheric cover-art / palette-derived background
      expect(scaffold.backgroundColor, isNotNull);
      expect(find.text('Midnight City'), findsOneWidget);
      expect(find.byType(AnimatedPlaylistCover), findsOneWidget);
    });
  });
}
