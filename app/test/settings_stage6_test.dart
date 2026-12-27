import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:argonmusic/core/database/app_database.dart';
import 'package:argonmusic/core/settings/app_settings.dart';
import 'package:argonmusic/domain/models/quality_tier.dart';
import 'package:argonmusic/presentation/controllers/player_controller.dart';
import 'package:argonmusic/presentation/screens/settings_screen.dart';
import 'package:argonmusic/presentation/widgets/settings/equalizer_sheet.dart';
import 'package:argonmusic/presentation/widgets/settings/listen_together_modal.dart';
import 'package:argonmusic/presentation/widgets/settings/replay_stats_modal.dart';
import 'package:argonmusic/presentation/widgets/settings/spotify_import_dialog.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  group('Stage 6: Settings Core & Persistence Tests', () {
    late AppSettings settings;
    late Directory tempDir;
    late File tempFile;

    setUp(() {
      settings = AppSettings();
      tempDir = Directory.systemTemp.createTempSync('argon_settings_test_');
      tempFile = File('${tempDir.path}/test_settings.json');
      settings.setCustomSettingsFile(tempFile);
    });

    tearDown(() {
      settings.cancelPendingSave();
      settings.setCustomSettingsFile(null);
      try {
        if (tempDir.existsSync()) {
          tempDir.deleteSync(recursive: true);
        }
      } catch (_) {
        // Windows OS file lock fallback
      }
    });

    test('Default values match expected production configuration', () {
      expect(settings.themeMode, 'Dark');
      expect(settings.bitPerfectEnabled, isTrue);
      expect(settings.liquidGlass, isTrue);
      expect(settings.wiFiQuality, AudioQualityTier.ultra);
      expect(settings.cellularQuality, AudioQualityTier.ultra);
      expect(settings.downloadQuality, AudioQualityTier.ultra);
      expect(settings.downloadWifiOnly, isTrue);
      expect(settings.filterNonMusicAudio, isTrue);
      expect(settings.eqPreset, 'Flat');
      expect(settings.eqGains.length, 7);
      expect(settings.lyricsSourcesOrder.contains('LRCLIB'), isTrue);
    });

    test('Equalizer preset sets correct band gains and Custom overrides preset', () {
      settings.setEqPreset('Bass Boost');
      expect(settings.eqPreset, 'Bass Boost');
      expect(settings.eqGains[0], 4.5);
      expect(settings.eqGains[1], 3.2);

      // Modifying single band transitions preset to Custom
      settings.setEqGain(0, 6.0);
      expect(settings.eqPreset, 'Custom');
      expect(settings.eqGains[0], 6.0);

      // Reset to Flat
      settings.setEqPreset('Flat');
      expect(settings.eqPreset, 'Flat');
      for (final g in settings.eqGains) {
        expect(g, 0.0);
      }
    });

    test('Serialization to JSON and deserialization roundtrip preserves all values', () {
      settings.setLastFmEnabled(true);
      settings.setLastFmCredentials(username: 'audiophile_user', sessionKey: 'session_key_123');
      settings.setLastFmScrobblePercent(75);
      settings.setWiFiQuality(AudioQualityTier.high);
      settings.setCrossfadeDurationSec(4.5);
      settings.setAutomixLevel('Harmonic');
      settings.setAppLanguage('German');

      final jsonMap = settings.toJson();
      expect(jsonMap['appLanguage'], 'German');
      final jsonString = settings.exportSettingsJson();
      expect(jsonString.contains('audiophile_user'), isTrue);
      expect(jsonString.contains('Harmonic'), isTrue);

      // Create separate instance state and restore
      settings.resetToDefaults();
      expect(settings.lastFmEnabled, isFalse);
      expect(settings.appLanguage, 'English');

      settings.importSettingsJson(jsonString);
      expect(settings.lastFmEnabled, isTrue);
      expect(settings.lastFmUsername, 'audiophile_user');
      expect(settings.lastFmScrobblePercent, 75);
      expect(settings.wiFiQuality, AudioQualityTier.high);
      expect(settings.crossfadeDurationSec, 4.5);
      expect(settings.automixLevel, 'Harmonic');
      expect(settings.appLanguage, 'German');
    });

    test('Database Replay Statistics queries listening events accurately', () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(() => db.close());

      // Log dummy events
      await db.logListeningEvent(
        trackId: 'song_1',
        title: 'Instant Crush',
        artistName: 'Daft Punk',
        albumName: 'Random Access Memories',
        sourceProviderId: 'local',
        eventType: 'complete',
        playbackFraction: 1.0,
        dwellSeconds: 320,
      );
      await db.logListeningEvent(
        trackId: 'song_2',
        title: 'Get Lucky',
        artistName: 'Daft Punk',
        albumName: 'Random Access Memories',
        sourceProviderId: 'local',
        eventType: 'complete',
        playbackFraction: 1.0,
        dwellSeconds: 245,
      );

      final stats = await db.getReplayStatistics();
      expect(stats['totalPlays'], 2);
      expect(stats['totalDwellSec'], 565);
      final topArtists = stats['topArtists'] as List;
      expect(topArtists.first['name'], 'Daft Punk');
      expect(topArtists.first['count'], 2);
    });

    test('Database Export & Import backup JSON preserves playlists and history', () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(() => db.close());

      await db.createPlaylist(
        id: 'pl_backup_test',
        name: 'Late Night Chill',
        description: 'Atmospheric electronic',
      );

      final backupData = await db.exportAllUserData(settings.toJson());
      expect(backupData['playlists'], isNotEmpty);
      expect((backupData['playlists'] as List).first['name'], 'Late Night Chill');

      // Create new fresh DB and import
      final newDb = AppDatabase(NativeDatabase.memory());
      addTearDown(() => newDb.close());

      final success = await newDb.importUserData(backupData);
      expect(success, isTrue);

      final importedPlaylists = await newDb.getAllPlaylists();
      expect(importedPlaylists.any((p) => p.name == 'Late Night Chill'), isTrue);
    });
  });

  group('Stage 6: SettingsScreen UI & Search Filter Tests', () {
    testWidgets('Search query filters sections live in SettingsScreen', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final db = AppDatabase(NativeDatabase.memory());
      final controller = PlayerController(startPolling: false, db: db);
      AppSettings().setReduceMotion(true);
      addTearDown(() async {
        AppSettings().setReduceMotion(false);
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

      // Initially main categories are present in the Settings hub
      expect(find.text("Downloads"), findsAtLeastNWidgets(1));
      expect(find.text("Playback"), findsOneWidget);
      expect(find.text("Appearance"), findsOneWidget);
      expect(find.text("Account & Integrations"), findsOneWidget);

      // Type "equalizer" into search bar
      await tester.enterText(find.byType(TextField).first, "equalizer");
      await tester.pumpAndSettle();

      // Only matching Audio section is shown
      expect(find.text("Audio & Lossless"), findsOneWidget);
      expect(find.text("Account & Integrations"), findsNothing);
      expect(find.text("Appearance & Themes"), findsNothing);

      // Clear search
      await tester.tap(find.byIcon(Icons.close_rounded));
      await tester.pumpAndSettle();

      expect(find.text("Account & Integrations"), findsOneWidget);
      expect(find.text("Playback"), findsOneWidget);
    });

    testWidgets('Equalizer bottom sheet opens and displays frequency sliders', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final db = AppDatabase(NativeDatabase.memory());
      final controller = PlayerController(startPolling: false, db: db);
      AppSettings().setReduceMotion(true);
      addTearDown(() async {
        AppSettings().setReduceMotion(false);
        controller.dispose();
        await db.close();
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: ElevatedButton(
                  onPressed: () => showEqualizerSheet(context, controller),
                  child: const Text("Open EQ"),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text("Open EQ"));
      await tester.pumpAndSettle();

      expect(find.text("7-Band Parametric Equalizer"), findsOneWidget);
      expect(find.text("60 Hz"), findsOneWidget);
      expect(find.text("1 kHz"), findsOneWidget);
      expect(find.text("15 kHz"), findsOneWidget);
      expect(find.text("Bass Tone"), findsOneWidget);
      expect(find.text("Treble Tone"), findsOneWidget);
    });

    testWidgets('Replay Stats modal opens and displays listening metrics', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final db = AppDatabase(NativeDatabase.memory());
      final controller = PlayerController(startPolling: false, db: db);
      AppSettings().setReduceMotion(true);
      addTearDown(() async {
        AppSettings().setReduceMotion(false);
        controller.dispose();
        await db.close();
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: ElevatedButton(
                  onPressed: () => showReplayStatsModal(context, controller),
                  child: const Text("Open Replay"),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text("Open Replay"));
      await tester.pumpAndSettle();

      expect(find.text("Argon Replay"), findsOneWidget);
      expect(find.text("TOTAL PLAYS"), findsOneWidget);
      expect(find.text("LISTEN TIME"), findsOneWidget);
    });

    testWidgets('Listen Together modal opens with Room Code and Host/Join tabs', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final db = AppDatabase(NativeDatabase.memory());
      final controller = PlayerController(startPolling: false, db: db);
      AppSettings().setReduceMotion(true);
      addTearDown(() async {
        AppSettings().setReduceMotion(false);
        controller.dispose();
        await db.close();
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: ElevatedButton(
                  onPressed: () => showListenTogetherModal(context, controller),
                  child: const Text("Open Listen Together"),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text("Open Listen Together"));
      await tester.pumpAndSettle();

      expect(find.text("Listen Together"), findsOneWidget);
      expect(find.text("Host Session"), findsOneWidget);
      expect(find.text("Join Friend"), findsOneWidget);
      expect(find.text("SHARE THIS ROOM CODE"), findsOneWidget);
    });

    testWidgets('Spotify import dialog opens and accepts playlist link', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final db = AppDatabase(NativeDatabase.memory());
      final controller = PlayerController(startPolling: false, db: db);
      AppSettings().setReduceMotion(true);
      addTearDown(() async {
        AppSettings().setReduceMotion(false);
        controller.dispose();
        await db.close();
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: ElevatedButton(
                  onPressed: () => showSpotifyImportDialog(context, controller),
                  child: const Text("Open Spotify Dialog"),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text("Open Spotify Dialog"));
      await tester.pumpAndSettle();

      expect(find.text("Import Spotify Playlist"), findsOneWidget);
      expect(find.text("Spotify Playlist Link or URI"), findsOneWidget);
      expect(find.text("Import Playlist"), findsOneWidget);
    });
  });
}
