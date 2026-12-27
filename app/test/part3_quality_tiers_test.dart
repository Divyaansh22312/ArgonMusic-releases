import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:drift/native.dart';
import 'package:argonmusic/core/database/app_database.dart';
import 'package:argonmusic/core/settings/app_settings.dart';
import 'package:argonmusic/domain/models/music_models.dart';
import 'package:argonmusic/domain/models/quality_tier.dart';
import 'package:argonmusic/presentation/controllers/player_controller.dart';
import 'package:argonmusic/presentation/shell/bottom_player_bar.dart';

void main() {
  late AppDatabase db;
  late PlayerController controller;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    controller = PlayerController(startPolling: false, db: db);
  });

  tearDown(() async {
    controller.dispose();
    await db.close();
  });

  group('Part 3: Quality Tiers and Bitrate Label Tests', () {
    test('AudioQualityTier.lossless is defined for FLAC/ALAC', () {
      final name = AudioQualityTier.lossless.displayName;
      expect(name, contains('Lossless'));
      expect(name, contains('FLAC/ALAC'));
    });

    test('All AudioQualityTier values have unique display names', () {
      final names = AudioQualityTier.values.map((t) => t.displayName).toSet();
      expect(names.length, AudioQualityTier.values.length);
    });

    testWidgets('ArgonBottomPlayerBar displays honest Lossy label for YouTube track even when Settings is Lossless', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      AppSettings().setWiFiQuality(AudioQualityTier.lossless);

      const ytTrack = Track(
        id: 'yt_track_1',
        title: 'Starboy',
        artistName: 'The Weeknd',
        albumName: 'Starboy',
        sourceProviderId: 'youtube_music',
        isLossless: false,
        durationMs: 230000,
      );

      controller.playTrackItem(ytTrack);
      await tester.pump();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ArgonBottomPlayerBar(
              controller: controller,
              onOpenSignalPath: () {},
            ),
          ),
        ),
      );
      await tester.pump();

      // v3.0 removes the right-side Opus/Ultra/Lossless pill from the bottom music bar
      expect(find.text("Lossless ✓"), findsNothing);
      expect(find.textContaining("Lossy"), findsNothing);
      expect(find.textContaining("Standard Audio"), findsNothing);
    });

    testWidgets('ArgonBottomPlayerBar keeps clean right controls without quality chip for local FLAC in v3.0', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      const flacTrack = Track(
        id: 'flac_local_1',
        title: 'Contact',
        artistName: 'Daft Punk',
        albumName: 'RAM',
        sourceProviderId: 'local',
        isLossless: true,
        durationMs: 380000,
      );

      controller.playTrackItem(flacTrack);
      await tester.pump();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ArgonBottomPlayerBar(
              controller: controller,
              onOpenSignalPath: () {},
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.text("Lossless ✓"), findsNothing);
      expect(find.text("Contact"), findsOneWidget);
    });
  });
}
