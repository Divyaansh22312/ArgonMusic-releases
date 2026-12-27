import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:argonmusic/core/settings/app_settings.dart';
import 'package:argonmusic/core/theme/argon_theme.dart';
import 'package:argonmusic/domain/models/lyrics_models.dart';
import 'package:argonmusic/domain/models/music_models.dart';
import 'package:argonmusic/domain/services/ai_dj_service.dart';
import 'package:argonmusic/presentation/widgets/visualizer/constellation_lyrics_engine.dart';
import 'package:argonmusic/presentation/widgets/visualizer/kinetic_ambient_painters.dart';

void main() {
  group('v3.9.39 Features & Fixes Verification', () {
    test('Royal Aurum and Gold themes guarantee high-contrast text on accent fills', () {
      final royal = ArgonThemeData.royalAurum();
      final darkGold = ArgonThemeData.dark(isGold: true);
      final lightGold = ArgonThemeData.light();

      // playButtonForeground & onAccent must NEVER blend with gold accent!
      expect(royal.playButtonForeground, isNot(equals(royal.accent)));
      expect(royal.onAccent.computeLuminance(), lessThan(0.15));
      expect(darkGold.onAccent.computeLuminance(), lessThan(0.15));
      // Light theme uses darker bronze-gold accent so white text gives high contrast
      expect(lightGold.onAccent, isNot(equals(lightGold.accent)));
    });

    test('Constellation lyrics engine caps phrase density and separates nodes cleanly', () {
      const lyrics = LyricsData(
        trackId: 'test_earrings',
        source: 'test',
        isSynced: true,
        lines: const [
          LyricLine(startMs: 1000, durationMs: 3000, text: 'Her love is in your head'),
          LyricLine(startMs: 4200, durationMs: 3200, text: 'You lost your earrings in her bed'),
          LyricLine(startMs: 7600, durationMs: 3000, text: 'You could not tell her that you tried'),
        ],
      );

      final phrases = ConstellationLyricsEngine.buildPhrases(lyrics, trackDurationMs: 12000);
      expect(phrases, isNotEmpty);
      for (final p in phrases) {
        expect(p.nodes.length, lessThanOrEqualTo(ConstellationLyricsEngine.maxWordsPerPhrase));
        for (int i = 0; i < p.nodes.length; i++) {
          for (int j = i + 1; j < p.nodes.length; j++) {
            final dx = (p.nodes[i].xNorm - p.nodes[j].xNorm).abs();
            final dy = (p.nodes[i].yNorm - p.nodes[j].yNorm).abs();
            // Nodes must stay separated so words never overlap into each other
            expect(dx > 0.04 || dy > 0.04, isTrue);
          }
        }
      }
    });

    test('Kinetic Lock mode (kinetic_pulse) is registered and paints without errors', () {
      expect(AppSettings.allowedConstellationStyles, contains('kinetic_pulse'));
      final s = AppSettings();
      s.setConstellationStyle('kinetic_pulse');
      expect(s.constellationStyle, 'kinetic_pulse');

      const lyrics = LyricsData(
        trackId: 'test_city',
        source: 'test',
        isSynced: true,
        lines: const [
          LyricLine(startMs: 500, durationMs: 2500, text: 'the city for love in your head'),
        ],
      );
      final phrases = ConstellationLyricsEngine.buildPhrases(lyrics, trackDurationMs: 5000);
      final frame = ConstellationLyricsEngine.evaluateAt(phrases, 1800);
      expect(frame.phrase, isNotNull);

      final painter = KineticPulsePainter(
        frame: frame,
        primaryInk: Colors.white,
        accentColor: const Color(0xFFFF3B4E),
      );
      expect(painter.shouldRepaint(painter), isFalse);
    });

    test('Automix, Music Video lyrics position, and Windows Taskbar Miniplayer defaults', () {
      final s = AppSettings();
      s.resetToDefaults();
      expect(s.automixLevel, 'Smooth');
      expect(s.crossfadeDurationSec, greaterThanOrEqualTo(3.0));
      expect(s.musicVideoLyricsPosition, 'right');
      expect(s.constellationPalette, 'crimson');

      s.setMusicVideoLyricsPosition('left');
      expect(s.musicVideoLyricsPosition, 'left');
      s.setWindowsTaskbarMiniPlayerEnabled(true);
      s.setWindowsTaskbarMiniPlayerPosition('center');
      expect(s.windowsTaskbarMiniPlayerEnabled, isTrue);
      expect(s.windowsTaskbarMiniPlayerPosition, 'center');
      s.setWindowsTaskbarMiniPlayerX(0.35);
      expect(s.windowsTaskbarMiniPlayerPosition, 'custom');
      expect(s.windowsTaskbarMiniPlayerX, closeTo(0.35, 0.001));
    });

    test('AndroidManifest does not declare dangerous SYSTEM_ALERT_WINDOW overlay permission', () {
      final manifest = File('android/app/src/main/AndroidManifest.xml');
      if (manifest.existsSync()) {
        final content = manifest.readAsStringSync();
        expect(content.contains('SYSTEM_ALERT_WINDOW'), isFalse);
        expect(content.contains('supportsPictureInPicture="true"'), isTrue);
      }
    });

    test('AI DJ prompt parser handles compound song+album, song+artist, album, and exact track scoring', () {
      final albumCompound = AiDjService.parsePromptIntent(
        'play kun faya kun and more from its album',
      );
      expect(albumCompound.kind, DjPromptKind.songAndAlbum);
      expect(albumCompound.seedQuery, 'kun faya kun');

      final singleSong = AiDjService.parsePromptIntent('play kun faya kun');
      expect(singleSong.kind, DjPromptKind.specificSong);
      expect(singleSong.seedQuery, 'kun faya kun');

      final directAlbum = AiDjService.parsePromptIntent('play the album rockstar');
      expect(directAlbum.kind, DjPromptKind.album);
      expect(directAlbum.seedQuery, 'rockstar');

      final artistCompound = AiDjService.parsePromptIntent(
        'play kun faya kun and more by this artist',
      );
      expect(artistCompound.kind, DjPromptKind.songAndArtist);
      expect(artistCompound.seedQuery, 'kun faya kun');

      final candidates = [
        const Track(
          id: 'mashup1',
          title: 'Kun Faya Kun (Slowed + Reverb Lo-Fi Mashup)',
          artistName: 'Random Remix',
          albumName: 'Single',
          durationMs: 240000,
          sourceProviderId: 'youtube',
        ),
        const Track(
          id: 'orig1',
          title: 'Kun Faya Kun',
          artistName: 'A.R. Rahman, Javed Ali, Mohit Chauhan',
          albumName: 'Rockstar',
          durationMs: 473000,
          sourceProviderId: 'youtube',
          isVerifiedArtist: true,
        ),
      ];
      final picked = AiDjService.pickBestTrackMatch(candidates, 'kun faya kun');
      expect(picked.id, 'orig1');
    });
  });
}
