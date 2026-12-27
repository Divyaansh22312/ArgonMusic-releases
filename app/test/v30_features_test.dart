import 'dart:math' as math;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:argonmusic/core/database/app_database.dart';
import 'package:argonmusic/core/settings/app_settings.dart';
import 'package:argonmusic/core/theme/argon_theme.dart';
import 'package:argonmusic/core/utils/qr_matrix.dart';
import 'package:argonmusic/data/lyrics/better_lyrics_client.dart';
import 'package:argonmusic/domain/audio_engine/audio_lab_service.dart';
import 'package:argonmusic/domain/models/lyrics_models.dart';
import 'package:argonmusic/domain/models/music_models.dart';
import 'package:argonmusic/domain/models/quality_tier.dart';
import 'package:argonmusic/domain/search/hum_search_engine.dart';
import 'package:argonmusic/domain/social/argon_social_service.dart';
import 'package:argonmusic/presentation/controllers/player_controller.dart';
import 'package:argonmusic/presentation/screens/argon_hub_screen.dart';
import 'package:argonmusic/presentation/screens/car_mode_screen.dart';
import 'package:argonmusic/presentation/shell/mobile_mini_player.dart';
import 'package:argonmusic/presentation/widgets/onboarding/onboarding_modal.dart';
import 'package:argonmusic/presentation/widgets/player/holodeck_artwork.dart';
import 'package:argonmusic/presentation/widgets/player/pixel_shift_artwork.dart';
import 'package:argonmusic/presentation/widgets/playlists/cover_studio_dialog.dart';
import 'package:argonmusic/presentation/widgets/settings/argon_audio_lab_sheet.dart';
import 'package:argonmusic/presentation/widgets/social/qr_connect_sheet.dart';
import 'package:argonmusic/presentation/widgets/social/story_studio_sheet.dart';

void main() {
  test('v3.6 Themes resolve Argon Festive, Royal Aurum, and Pure Minimal accurately', () {
    AppSettings.enablePersistenceTimer = false;
    final settings = AppSettings();

    settings.setThemeMode('Dark');
    settings.setSelectedDarkTheme('Argon Festive');
    final festive = ArgonTheme.resolveTheme(settings: settings);
    expect(festive.background, const Color(0xFF160709));
    expect(festive.accent, const Color(0xFFE5394F));
    expect(festive.isLight, isFalse);

    settings.setSelectedDarkTheme('Royal Aurum');
    final royal = ArgonTheme.resolveTheme(settings: settings);
    expect(royal.accent, const Color(0xFFE6C16E));
    expect(royal.isGoldAccent, isTrue);
    expect(royal.isLight, isFalse);

    settings.setThemeMode('Light');
    settings.setSelectedLightTheme('Pure Minimal');
    final minimal = ArgonTheme.resolveTheme(settings: settings);
    expect(minimal.background, const Color(0xFFFFFFFF));
    expect(minimal.accent, const Color(0xFF000000));
    expect(minimal.isLight, isTrue);
  });

  test('Quality Tiers expose High, Ultra, and Lossless metadata', () {
    expect(AudioQualityTier.high.shortLabel, 'High');
    expect(AudioQualityTier.high.bitrateCeilingKbps, 256);
    expect(AudioQualityTier.ultra.bitrateCeilingKbps, 320);
    expect(AudioQualityTier.lossless.allowsLosslessLookup, isTrue);
  });

  test('QrMatrixGenerator builds scannable finder patterns for argonmusic:// URIs', () {
    final matrix = QrMatrixGenerator.generate('argonmusic://share?type=track&id=abc123');
    expect(matrix.length, greaterThanOrEqualTo(29));
    expect(matrix[0][0], isTrue);
    expect(matrix[0][6], isTrue);
    expect(matrix[6][0], isTrue);
    expect(matrix[6][6], isTrue);
  });

  test('BetterLyricsClient parses word-synced TTML spans cleanly', () {
    const ttml = '''
      <tt><body><div>
        <p begin="00:05.00" end="00:08.50">
          <span begin="00:05.00" end="00:06.10">Hello</span>
          <span begin="00:06.20" end="00:08.00">World</span>
        </p>
      </div></body></tt>
    ''';
    final data = BetterLyricsClient.parseTtml(ttml, trackId: 't1');
    expect(data, isNotNull);
    expect(data!.isSynced, isTrue);
    expect(data.isWordSynced, isTrue);
    expect(data.lines.length, 1);
    expect(data.lines.first.words.length, 2);
    expect(data.lines.first.words.first.text, 'Hello');
  });

  test('HumSearchEngine extracts stable melody contour and matches tracks via DTW', () {
    final samples = <int>[];
    for (int i = 0; i < 24000; i++) {
      final freq = i < 12000 ? 220.0 : 330.0;
      samples.add((math.sin(2 * math.pi * freq * i / 16000.0) * 14000).round());
    }
    final contour = HumSearchEngine.instance.extractMelodyContour(samples);
    expect(contour.length, 24);
    expect(contour.first, lessThan(contour.last));

    const t1 = Track(id: 'track_1', title: 'Test Melody', artistName: 'Argon', albumName: 'Single', durationMs: 180000, sourceProviderId: 'local');
    final results = HumSearchEngine.instance.matchContourAgainstTracks(
      contour: contour,
      tracks: const [t1],
      storedContours: {'track_1': contour},
    );
    expect(results, isNotEmpty);
    expect(results.first.track.id, 'track_1');
    expect(results.first.confidence, greaterThan(0.95));
  });

  test('AudioLabService exports and imports JSON DSP presets cleanly', () {
    final json = AudioLabService.instance.exportPresetJson('Studio Reference');
    expect(json.contains('argon_audio_lab_v3'), isTrue);
    AudioLabService.instance.importPresetJson(json);
    expect(AudioLabService.instance.chain, isNotEmpty);
  });

  test('ArgonSocialService has required v3.0 achievements', () {
    final ids = ArgonSocialService.allAchievements.map((a) => a.id).toSet();
    expect(ids.contains('first_100_songs'), isTrue);
    expect(ids.contains('first_complete_album'), isTrue);
    expect(ids.contains('discover_10_artists'), isTrue);
    expect(ids.contains('streak_7_days'), isTrue);
    expect(ids.contains('first_playlist'), isTrue);
    expect(ids.contains('listening_100_hours'), isTrue);
    expect(ids.contains('genre_explorer'), isTrue);
    expect(ids.contains('album_collector'), isTrue);
  });

  testWidgets('Android 360x780 narrow viewport renders v3.0 screens with zero overflow errors', (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final db = AppDatabase(NativeDatabase.memory());
    final controller = PlayerController(startPolling: false, db: db);
    const sampleTrack = Track(
      id: 'mobile_t1',
      title: 'Very Long Song Title That Tests Ellipsis On Narrow Android Screens',
      artistName: 'Ambient Artist Name Featuring Multiple Contributors',
      albumName: 'Spatial Horizons',
      durationMs: 240000,
      sourceProviderId: 'local',
    );
    await controller.playTrackItem(sampleTrack);

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: MobileMiniPlayer(
          controller: controller,
          onExpandPlayer: () {},
          onOpenQueue: () {},
        ),
      ),
    ));
    await tester.pump();
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(MaterialApp(home: CarModeScreen(controller: controller, connectedDeviceName: 'Honda BT')));
    await tester.pump();
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: CoverStudioDialog(playlistId: 'pl1', initialTitle: 'My Mix'))));
    await tester.pump();
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(MaterialApp(home: Scaffold(body: QrConnectSheet(controller: controller, track: sampleTrack))));
    await tester.pump();
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: ArgonAudioLabSheet())));
    await tester.pump();
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(MaterialApp(home: ArgonHubScreen(controller: controller)));
    await tester.pump(const Duration(milliseconds: 200));
    expect(tester.takeException(), isNull);

    const sampleLyrics = LyricsData(
      trackId: 'mobile_t1',
      source: 'test',
      isSynced: true,
      lines: [
        LyricLine(startMs: 0, text: 'First synced line'),
        LyricLine(startMs: 12000, text: 'Paused right on this line'),
        LyricLine(startMs: 24000, text: 'Next coming verse line'),
      ],
    );

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: StoryStudioSheet(
          track: sampleTrack,
          controller: controller,
          lyrics: sampleLyrics,
        ),
      ),
    ));
    await tester.pump();
    expect(find.text('Custom Quote'), findsOneWidget);
    expect(find.text('Live Lyrics'), findsOneWidget);
    expect(find.text('Preview Live'), findsOneWidget);
    await tester.ensureVisible(find.text('Custom Quote'));
    await tester.tap(find.text('Custom Quote'));
    await tester.pump();
    expect(find.text('Custom Quote Line'), findsOneWidget);
    await tester.ensureVisible(find.text('Live Lyrics'));
    await tester.tap(find.text('Live Lyrics'));
    await tester.pump();
    await tester.ensureVisible(find.text('Preview Live'));
    await tester.tap(find.text('Preview Live'));
    await tester.pump(const Duration(milliseconds: 250));
    await tester.ensureVisible(find.text('Pause Preview'));
    await tester.tap(find.text('Pause Preview'));
    await tester.pump();
    expect(tester.takeException(), isNull);

    // Pixel Break & HoloDeck transition on track change without exceptions
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: HoloDeckArtwork(
          trackKey: 'track_a',
          size: 260,
          child: PixelShiftArtwork(
            trackKey: 'track_a',
            size: 260,
            child: Container(color: Colors.purple),
          ),
        ),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: HoloDeckArtwork(
          trackKey: 'track_b',
          size: 260,
          child: PixelShiftArtwork(
            trackKey: 'track_b',
            size: 260,
            child: Container(color: Colors.amber),
          ),
        ),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(MaterialApp(home: OnboardingModal(controller: controller, onComplete: () {})));
    await tester.pump();
    expect(tester.takeException(), isNull);

    controller.dispose();
    await db.close();
  });
}
