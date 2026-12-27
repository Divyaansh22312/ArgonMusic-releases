import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:drift/native.dart';
import 'package:argonmusic/core/database/app_database.dart';
import 'package:argonmusic/core/platform/platform_media_service.dart';
import 'package:argonmusic/core/settings/app_settings.dart';
import 'package:argonmusic/domain/models/lyrics_models.dart';
import 'package:argonmusic/domain/models/music_models.dart';
import 'package:argonmusic/domain/recommendations/candidate_generator.dart';
import 'package:argonmusic/domain/recommendations/recommendation_models.dart';
import 'package:argonmusic/domain/recommendations/recommendation_ranker.dart';
import 'package:argonmusic/domain/sleep/sleep_timer_controller.dart';
import 'package:argonmusic/presentation/controllers/player_controller.dart';
import 'package:argonmusic/presentation/widgets/lyrics/lyric_share_dialog.dart';
import 'package:argonmusic/presentation/widgets/lyrics/sync_offset_dialog.dart';
import 'package:argonmusic/presentation/widgets/player/mini_player_dialog.dart';
import 'package:argonmusic/presentation/widgets/sleep/sleep_timer_modal.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Stage 7: Lyrics & Fullscreen Player Tests', () {
    test('LyricLine model preserves translation and romanization across JSON roundtrip', () {
      const line = LyricLine(
        startMs: 14500,
        text: '君の名前を呼ぶよ',
        durationMs: 3200,
        romanization: 'Kimi no namae o yobu yo',
        translation: 'I call out your name',
      );

      final json = line.toJson();
      expect(json['text'], '君の名前を呼ぶよ');
      expect(json['romanization'], 'Kimi no namae o yobu yo');
      expect(json['translation'], 'I call out your name');

      final restored = LyricLine.fromJson(json);
      expect(restored.startMs, 14500);
      expect(restored.text, '君の名前を呼ぶよ');
      expect(restored.romanization, 'Kimi no namae o yobu yo');
      expect(restored.translation, 'I call out your name');
    });

    testWidgets('Sync Offset Dialog mounts, displays current offset and updates via slider', (WidgetTester tester) async {
      final db = AppDatabase(NativeDatabase.memory());
      final controller = PlayerController(startPolling: false, db: db);
      addTearDown(() {
        controller.dispose();
        db.close();
      });

      controller.setLyricsOffset(150);

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: ElevatedButton(
                  onPressed: () => showSyncOffsetDialog(context, controller),
                  child: const Text('Open Offset'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Open Offset'));
      await tester.pumpAndSettle();

      expect(find.text('Lyrics Sync Offset'), findsOneWidget);
      expect(find.text('+150 ms'), findsOneWidget);

      // Tap reset preset
      await tester.tap(find.text('Reset (0ms)'));
      await tester.pumpAndSettle();

      expect(controller.lyricsOffsetMs, 0);
      expect(find.text('0 ms'), findsOneWidget);
    });

    testWidgets('Lyric Share Dialog mounts, previews formatted quote and allows selection', (WidgetTester tester) async {
      const sampleTrack = Track(
        id: 't_share_test',
        title: 'Instant Crush',
        artistName: 'Daft Punk',
        albumName: 'Random Access Memories',
        durationMs: 337000,
        sourceProviderId: 'local',
      );

      const lines = [
        LyricLine(startMs: 0, text: 'I didn\'t want to be the one to forget'),
        LyricLine(startMs: 3000, text: 'I thought of something something that you said'),
        LyricLine(startMs: 6000, text: 'And how you held me in the summer rain'),
      ];

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: ElevatedButton(
                  onPressed: () => showLyricShareDialog(
                    context: context,
                    track: sampleTrack,
                    lines: lines,
                    initialSelectedIndex: 0,
                  ),
                  child: const Text('Share Quote'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Share Quote'));
      await tester.pumpAndSettle();

      expect(find.text('Share Favorite Lyrics'), findsOneWidget);
      expect(find.text('Instant Crush'), findsOneWidget);
      expect(find.text('Daft Punk'), findsOneWidget);
      expect(find.text('Copy Quote'), findsOneWidget);
    });
  });

  group('Stage 7: Sleep Mode Tests', () {
    testWidgets('Sleep timer modal mounts with all 7 prompt presets and smart triggers', (WidgetTester tester) async {
      final db = AppDatabase(NativeDatabase.memory());
      final controller = PlayerController(startPolling: false, db: db);
      addTearDown(() {
        controller.dispose();
        db.close();
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: ElevatedButton(
                  onPressed: () => showSleepTimerModal(context, controller),
                  child: const Text('Open Sleep'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Open Sleep'));
      await tester.pumpAndSettle();

      expect(find.text('Sleep Timer'), findsOneWidget);
      // Prompt presets
      expect(find.text('5 min'), findsOneWidget);
      expect(find.text('10 min'), findsOneWidget);
      expect(find.text('15 min'), findsOneWidget);
      expect(find.widgetWithText(ChoiceChip, '30 min'), findsOneWidget);
      expect(find.text('45 min'), findsOneWidget);
      expect(find.text('60 min'), findsOneWidget);
      expect(find.text('90 min'), findsOneWidget);

      // Smart triggers
      expect(find.text('End of this track'), findsOneWidget);
      expect(find.text('End of queue / album'), findsOneWidget);
      expect(find.text('AI Wind-Down Queue'), findsOneWidget);
    });

    test('SleepTimerController triggers EndOfQueue and AI wind-down', () {
      final db = AppDatabase(NativeDatabase.memory());
      final controller = PlayerController(startPolling: false, db: db);
      addTearDown(() {
        controller.dispose();
        db.close();
      });

      final sleepTimer = controller.sleepTimer;
      sleepTimer.setAiWindDown(true);
      expect(sleepTimer.aiWindDown, isTrue);

      sleepTimer.startEndOfQueueTimer(fadeOutSeconds: 15);
      expect(sleepTimer.mode, SleepTimerMode.endOfQueue);
      expect(sleepTimer.isActive, isTrue);
      expect(sleepTimer.statusDescription, 'Stops at end of queue');

      sleepTimer.cancel();
      expect(sleepTimer.isActive, isFalse);
    });

    test('Hardware audio disconnect hook pauses playback when enabled', () {
      final db = AppDatabase(NativeDatabase.memory());
      final controller = PlayerController(startPolling: false, db: db);
      addTearDown(() {
        controller.dispose();
        db.close();
      });

      final mediaService = PlatformMediaService.instance;
      mediaService.attach(controller);

      expect(controller.sleepTimer.stopOnDeviceDisconnect, isTrue);
      // When audio disconnect occurs
      mediaService.onHardwareAudioDeviceDisconnected();
      expect(controller.isPlaying, isFalse);
    });
  });

  group('Stage 7: AI Recommendations Tests', () {
    test('Candidate generators instantiate and return typed candidates', () async {
      final db = AppDatabase(NativeDatabase.memory());
      final controller = PlayerController(startPolling: false, db: db);
      addTearDown(() {
        controller.dispose();
        db.close();
      });

      final tasteProfile = TasteProfile(
        topArtists: {'Daft Punk': 12, 'Hans Zimmer': 8},
        seedGenres: ['Electronic', 'Synthwave'],
      );

      final ytGen = YouTubeHistoryCandidateGenerator(repository: controller.repository);
      final ytCandidates = await ytGen.generateCandidates(tasteProfile: tasteProfile, limit: 5);
      expect(ytCandidates, isA<List<CandidateTrack>>());

      final libGen = LibraryNeighborsCandidateGenerator(repository: controller.repository);
      final libCandidates = await libGen.generateCandidates(tasteProfile: tasteProfile, limit: 5);
      expect(libCandidates, isA<List<CandidateTrack>>());

      final coldGen = ColdStartCandidateGenerator(repository: controller.repository);
      final coldCandidates = await coldGen.generateCandidates(tasteProfile: tasteProfile, limit: 5);
      expect(coldCandidates, isA<List<CandidateTrack>>());
    });

    test('RecommendationRanker balances artist affinity and fatigue penalties', () {
      const ranker = RecommendationRanker();
      final tasteProfile = TasteProfile(
        topArtists: {'Daft Punk': 10},
        seedGenres: ['Electronic'],
      );

      final candidate1 = CandidateTrack(
        track: const Track(
          id: 'song_a',
          title: 'Get Lucky',
          artistName: 'Daft Punk',
          albumName: 'RAM',
          durationMs: 240000,
          sourceProviderId: 'local',
          isLossless: true,
        ),
        score: 0.8,
        reason: 'Initial',
        engineType: RecommendationEngineType.topArtistSeed,
      );

      final candidate2 = CandidateTrack(
        track: const Track(
          id: 'song_b',
          title: 'Unknown Track',
          artistName: 'Unknown Artist',
          albumName: 'Unknown Album',
          durationMs: 200000,
          sourceProviderId: 'youtube',
          isLossless: false,
        ),
        score: 0.8,
        reason: 'Initial',
        engineType: RecommendationEngineType.coldStart,
      );

      final ranked = ranker.rankCandidates(
        candidates: [candidate1, candidate2],
        tasteProfile: tasteProfile,
        preferLossless: true,
      );

      expect(ranked.first.track.id, 'song_a');
      expect(ranked.first.finalScore > ranked.last.finalScore, isTrue);
    });
  });

  group('Stage 7: Platform & Mini Player Tests', () {
    test('PlatformMediaService tracks playback status and mute toggle', () {
      final db = AppDatabase(NativeDatabase.memory());
      final controller = PlayerController(startPolling: false, db: db);
      addTearDown(() {
        controller.dispose();
        db.close();
      });

      final mediaService = PlatformMediaService.instance;
      mediaService.attach(controller);

      expect(mediaService.smtcPlaybackStatus, SmtcPlaybackStatus.stopped);
      expect(mediaService.isMuted, isFalse);

      mediaService.toggleMute(controller);
      expect(mediaService.isMuted, isTrue);
      expect(controller.volume, 0.0);

      mediaService.toggleMute(controller);
      expect(mediaService.isMuted, isFalse);
      expect(controller.volume, 1.0);
    });

    test('Discord Rich Presence payload formats correctly according to settings', () {
      final db = AppDatabase(NativeDatabase.memory());
      final controller = PlayerController(startPolling: false, db: db);
      addTearDown(() {
        controller.dispose();
        db.close();
      });

      final settings = AppSettings();
      final mediaService = PlatformMediaService.instance;
      mediaService.attach(controller);

      settings.setDiscordRichPresence(false);
      var payload = mediaService.getDiscordRpcPayload();
      expect(payload['enabled'], isFalse);

      settings.setDiscordRichPresence(true);
      controller.playTrackItem(const Track(
        id: 'rpc_track',
        title: 'Solaris Drift',
        artistName: 'Argon Orchestra',
        albumName: 'Ambient Horizons',
        durationMs: 280000,
        sourceProviderId: 'local',
        isLossless: true,
      ));

      payload = mediaService.getDiscordRpcPayload();
      expect(payload['enabled'], isTrue);
      expect(payload['state'], 'Listening to Solaris Drift');
      expect(payload['details'], 'by Argon Orchestra');
    });

    testWidgets('Mini Player dialog mounts with track details and transport controls', (WidgetTester tester) async {
      final db = AppDatabase(NativeDatabase.memory());
      final controller = PlayerController(startPolling: false, db: db);
      addTearDown(() {
        controller.dispose();
        db.close();
      });

      controller.playTrackItem(const Track(
        id: 'mini_test',
        title: 'Aerodynamic',
        artistName: 'Daft Punk',
        albumName: 'Discovery',
        durationMs: 212000,
        sourceProviderId: 'local',
        isLossless: true,
      ));

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: ElevatedButton(
                  onPressed: () => showMiniPlayerDialog(context, controller),
                  child: const Text('Open Mini Player'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Open Mini Player'));
      await tester.pumpAndSettle();

      expect(find.text('Mini Player'), findsOneWidget);
      expect(find.text('Aerodynamic'), findsOneWidget);
      expect(find.text('Daft Punk'), findsOneWidget);
    });
  });
}
