import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:argonmusic/core/settings/app_settings.dart';
import 'package:argonmusic/core/theme/argon_colors.dart';
import 'package:argonmusic/core/theme/argon_theme.dart';
import 'package:argonmusic/data/lyrics/lyricsplus_client.dart';
import 'package:argonmusic/domain/audio_engine/best_part_service.dart';
import 'package:argonmusic/domain/models/lyrics_models.dart';
import 'package:argonmusic/domain/models/music_models.dart';
import 'package:argonmusic/domain/providers/youtube_music_provider.dart';
import 'package:argonmusic/domain/search/search_relevance_ranker.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    AppSettings.enablePersistenceTimer = false;
  });

  group('v3.6.0 Features', () {
    test('Argon Festive & Royal Aurum themes, toggles, and Neon removal migration', () {
      final settings = AppSettings();
      settings.setThemeMode('Dark');

      // Argon Festive exact color palette verification
      settings.setSelectedDarkTheme('Argon Festive');
      final festive = ArgonTheme.resolveTheme(settings: settings, isLightOverride: false);
      expect(festive.themeId, 'argon_festive');
      expect(festive.background, const Color(0xFF160709));
      expect(festive.backgroundSecondary, const Color(0xFF260C12));
      expect(festive.accent, const Color(0xFFE5394F));
      expect(festive.secondaryAccent, const Color(0xFFFF7180));
      expect(festive.textPrimary, const Color(0xFFFFF8F6));
      expect(festive.textSecondary, const Color(0xFFC9AEB2));
      expect(festive.surfaceCard, const Color(0xFF32151C));

      // Royal Aurum colors & 5 configurable properties
      settings.setSelectedDarkTheme('Royal Aurum');
      settings.setVelvetBackgroundAnimation(false);
      settings.setGoldParticleEffects(false);
      settings.setRoyalDynamicAlbumGlow(false);
      settings.setRoyalGlassIntensity('High');
      settings.setRoyalAnimationIntensity('Subtle');
      final royal = ArgonTheme.resolveTheme(settings: settings, isLightOverride: false);
      expect(royal.themeId, 'royal_aurum');
      expect(royal.accent, ArgonColors.royalAurumAccent);
      expect(settings.velvetBackgroundAnimation, isFalse);
      expect(settings.goldParticleEffects, isFalse);
      expect(settings.royalDynamicAlbumGlow, isFalse);
      expect(settings.royalGlassIntensity, 'High');
      expect(settings.royalAnimationIntensity, 'Subtle');

      // Persisted Neon Pulse migrates away to Argon Festive cleanly
      settings.fromJson({'selectedDarkTheme': 'Neon Pulse'});
      expect(settings.selectedDarkTheme, 'Argon Festive');
      settings.fromJson({'selectedDarkTheme': 'Neon Synth'});
      expect(settings.selectedDarkTheme, 'Argon Festive');
      settings.fromJson({'selectedDarkTheme': 'Royal Gold'});
      expect(settings.selectedDarkTheme, 'Royal Aurum');
    });

    test('LyricsPlusClient parses WORD syllabus, LINE mode, Chorus songParts, and songWriters', () {
      final wordPayload = jsonEncode({
        'type': 'Word',
        'metadata': {
          'songWriters': ['Irshad Kamil', 'A.R. Rahman'],
          'songParts': [
            {'name': 'Verse', 'time': 12000, 'duration': 20000},
            {'name': 'Chorus', 'time': 74500, 'duration': 28000},
          ],
        },
        'lyrics': [
          {
            'time': 74500,
            'duration': 3200,
            'text': 'Kun faya kun',
            'syllabus': [
              {'time': 74500, 'duration': 800, 'text': 'Kun '},
              {'time': 75300, 'duration': 1100, 'text': 'faya '},
              {'time': 76400, 'duration': 1300, 'text': 'kun'},
            ],
          },
        ],
      });

      final parsed = LyricsPlusClient.parseResponseJson(
        wordPayload,
        trackId: 'kfk_yt_1',
        title: 'Kun Faya Kun',
        artist: 'A.R. Rahman',
        totalDurationMs: 471000,
      );

      expect(parsed, isNotNull);
      expect(parsed!.isSynced, isTrue);
      expect(parsed.isWordSynced, isTrue);
      expect(parsed.source, 'LyricsPlus (Word-Synced)');
      expect(parsed.lines.first.words.length, 3);
      expect(
        LyricsPlusClient.getCachedChorusStartMs(
          const Track(id: 'kfk_yt_1', title: 'Kun Faya Kun', artistName: 'A.R. Rahman', albumName: 'Rockstar', durationMs: 471000, sourceProviderId: 'youtube'),
        ),
        74500,
      );
      expect(
        LyricsPlusClient.getCachedSongWriters(
          const Track(id: 'kfk_yt_1', title: 'Kun Faya Kun', artistName: 'A.R. Rahman', albumName: 'Rockstar', durationMs: 471000, sourceProviderId: 'youtube'),
        ),
        containsAll(['Irshad Kamil', 'A.R. Rahman']),
      );
    });

    test('BestPartService detects Chorus hints and repeated lyric hooks smarter than fixed 0.38', () {
      const hintTrack = Track(
        id: 'kfk_yt_1',
        title: 'Kun Faya Kun',
        artistName: 'A.R. Rahman',
        albumName: 'Rockstar',
        durationMs: 471000,
        sourceProviderId: 'youtube',
      );
      final fromHint = BestPartService.resolveBestPart(
        track: hintTrack,
        totalDurationMs: 471000,
      );
      expect(fromHint.timestampMs, 74500);
      expect(fromHint.label, 'Chorus');

      const lyrTrack = Track(
        id: 'hook_test_2',
        title: 'Starlight',
        artistName: 'Tester',
        albumName: 'Test Album',
        durationMs: 200000,
        sourceProviderId: 'youtube',
      );
      final lyrics = LyricsData(
        trackId: 'hook_test_2',
        source: 'LRCLIB',
        isSynced: true,
        lines: const [
          LyricLine(startMs: 10000, text: 'Walking through the quiet street tonight'),
          LyricLine(startMs: 16000, text: 'City shadows fading out of sight'),
          LyricLine(startMs: 52000, text: 'Hold me close beneath the golden light'),
          LyricLine(startMs: 56000, text: 'We are burning through the endless night'),
          LyricLine(startMs: 90000, text: 'Another verse goes drifting by'),
          LyricLine(startMs: 112000, text: 'Hold me close beneath the golden light'),
          LyricLine(startMs: 116000, text: 'We are burning through the endless night'),
        ],
      );
      final detected = BestPartService.resolveBestPart(
        track: lyrTrack,
        totalDurationMs: 200000,
        lyrics: lyrics,
      );
      expect(detected.timestampMs, 52000);
      expect(detected.label, 'Chorus');
    });

    test('SearchRelevanceRanker deduplicates Topic & unofficial duplicate artists cleanly', () {
      final raw = [
        const Artist(
          id: 'artist_arijit_topic',
          name: 'Arijit Singh - Topic',
          description: '12K monthly audience',
          sourceProviderId: 'youtube',
        ),
        const Artist(
          id: 'UC_arijit_verified',
          name: 'Arijit Singh',
          avatarUrl: 'https://img.example.com/arijit.jpg',
          description: '245M monthly audience',
          sourceProviderId: 'youtube',
        ),
        const Artist(
          id: 'artist_arijit_official',
          name: 'Arijit Singh Official',
          description: '4K monthly audience',
          sourceProviderId: 'youtube',
        ),
      ];

      final ranked = SearchRelevanceRanker.rankArtists('Arijit Singh', raw);
      expect(ranked.length, 1);
      expect(ranked.first.id, 'UC_arijit_verified');
      expect(ranked.first.name, 'Arijit Singh');
    });

    test('Structured RecentSearchHistory supports add, per-row delete, clear, and JSON round-trip', () {
      final settings = AppSettings();
      settings.clearRecentSearches();
      settings.addRecentSearchEntry(
        title: 'Tame Impala',
        subtitle: 'Artist • 245M monthly audience',
        coverUrl: 'https://img.example.com/ti.jpg',
        kind: 'artist',
        id: 'UC_ti',
      );
      settings.addRecentSearchEntry(
        title: 'Loser',
        subtitle: 'Tame Impala',
        coverUrl: 'https://img.example.com/loser.jpg',
        kind: 'song',
        id: 'vid_loser',
      );
      expect(settings.recentSearchHistory.length, 2);
      expect(settings.recentSearchHistory.first['title'], 'Loser');

      final exported = settings.toJson();
      settings.clearRecentSearches();
      expect(settings.recentSearchHistory, isEmpty);

      settings.fromJson(exported);
      expect(settings.recentSearchHistory.length, 2);
      settings.removeRecentSearchEntryAt(0);
      expect(settings.recentSearchHistory.length, 1);
      expect(settings.recentSearchHistory.first['kind'], 'artist');
    });

    test('Track credits & YouTube Music history Replay parsing work end-to-end', () {
      final credits = YouTubeMusicProvider.parseCreditsFromPlayerResponse({
        'microformat': {
          'microformatDataRenderer': {'publishDate': '2011-09-30T00:00:00Z'}
        },
        'videoDetails': {
          'shortDescription':
              'Provided to YouTube by T-Series\n\nKun Faya Kun · A.R. Rahman\n\nRockstar\n\n℗ 2011 Super Cassettes\n\nReleased on: 2011-09-30\nProducer: A.R. Rahman\nAssociated Performer: Javed Ali, Mohit Chauhan\nLyricist: Irshad Kamil',
        },
      });
      expect(credits.album, 'Rockstar');
      expect(credits.releaseDate, '2011-09-30');
      expect(credits.producedBy, 'A.R. Rahman');
      expect(credits.performedBy, 'Javed Ali, Mohit Chauhan');
      expect(credits.writtenBy, 'Irshad Kamil');
      expect(credits.label, 'T-Series');

      final replay = YouTubeMusicProvider.buildReplayStatsFromYtHistory([
        {
          'trackId': 'v1',
          'title': 'Kun Faya Kun',
          'artist': 'A.R. Rahman',
          'albumName': 'Rockstar',
          'coverUrl': 'https://img.example.com/rockstar.jpg',
          'durationMs': 471000,
          'section': 'October',
        },
        {
          'trackId': 'v1',
          'title': 'Kun Faya Kun',
          'artist': 'A.R. Rahman',
          'albumName': 'Rockstar',
          'coverUrl': 'https://img.example.com/rockstar.jpg',
          'durationMs': 471000,
          'section': 'October',
        },
      ], year: 2026);
      expect(replay['dataSource'], 'YouTube Music');
      expect(replay['totalPlays'], 2);
      expect((replay['topSongs'] as List).first['title'], 'Kun Faya Kun');
    });
  });
}
