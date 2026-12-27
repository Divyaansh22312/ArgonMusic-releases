import 'dart:convert';
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:argonmusic/core/database/app_database.dart';
import 'package:argonmusic/core/l10n/app_localizations.dart';
import 'package:argonmusic/core/settings/app_settings.dart';
import 'package:argonmusic/core/theme/argon_theme.dart';
import 'package:argonmusic/core/theme/argon_theme_catalog.dart';
import 'package:argonmusic/domain/audio_engine/spatial_audio_models.dart';
import 'package:argonmusic/domain/auth/youtube_library_sync_service.dart';
import 'package:argonmusic/domain/downloads/download_manager.dart';
import 'package:argonmusic/domain/local/cue_sheet_parser.dart';
import 'package:argonmusic/domain/models/music_models.dart';
import 'package:argonmusic/domain/providers/lossless_module_service.dart';
import 'package:argonmusic/domain/video/video_stream_resolver.dart';
import 'package:argonmusic/presentation/widgets/library/playlist_folder_tree_view.dart';
import 'package:argonmusic/presentation/widgets/playlists/ipod_cover_flow_view.dart';
import 'package:argonmusic/presentation/widgets/settings/progress_bar_style_picker.dart';

void main() {
  group('v3.9.38 Core Feature & Optimization Verification', () {
    test('Qobuz declarative HTTP addon resolves 24-bit/88.2kHz FLAC stream cleanly', () async {
      final service = LosslessModuleService.instance;
      service.clearCache();
      service.setHttpClientForTesting(MockClient((req) async {
        if (req.url.path.endsWith('/search')) {
          return http.Response(
            jsonEncode({
              'tracks': [
                {
                  'id': '9140031',
                  'title': 'Get Lucky',
                  'artist': 'Daft Punk feat. Pharrell Williams',
                  'album': 'Random Access Memories',
                  'duration': 369,
                },
              ],
            }),
            200,
          );
        }
        if (req.url.path.contains('/stream/9140031')) {
          return http.Response(
            jsonEncode({
              'url': 'https://cdn.example.com/get_lucky.flac',
              'format': 'flac',
              'codec': 'flac',
              'encrypted': false,
              'sampleRate': 88200,
              'bitDepth': 24,
            }),
            200,
          );
        }
        return http.Response('Not found', 404);
      }));

      final qobuzMod = service.modules.firstWhere((m) => m.id == 'com.igameten10.qobuz');
      const target = Track(
        id: 'yt_123',
        title: 'Get Lucky',
        artistName: 'Daft Punk',
        albumName: 'Random Access Memories',
        durationMs: 369000,
        sourceProviderId: 'youtube',
      );
      final resolved = await service.resolveStreamForModule(qobuzMod, target);
      expect(resolved, isNotNull);
      expect(resolved!.isLossless, isTrue);
      expect(resolved.codec, 'flac');
      expect(resolved.sampleRate, 88200);
      expect(resolved.bitDepth, 24);
    });

    test('Sanitized song download filename uses Title - Artist.ext', () {
      const track = Track(
        id: 'dQw4w9WgXcQ',
        title: 'Never Gonna Give You Up: Remastered?',
        artistName: 'Rick Astley / Official',
        albumName: 'Whenever You Need Somebody',
        durationMs: 213000,
        sourceProviderId: 'youtube',
      );
      final name = DownloadManager.buildSanitizedSongFilename(track, 'flac');
      expect(name, 'Never Gonna Give You Up Remastered - Rick Astley Official.flac');
      expect(name.contains(':'), isFalse);
      expect(name.contains('?'), isFalse);
      expect(name.contains('/'), isFalse);
    });

    test('CUE sheet parser handles multi-track timings and legacy CP1251/CP1252 encodings', () {
      const cue = '''
REM GENRE Electronic
REM DATE 2013
PERFORMER "Daft Punk"
TITLE "Random Access Memories"
FILE "ram.flac" WAVE
  TRACK 01 AUDIO
    TITLE "Give Life Back to Music"
    INDEX 01 00:00:00
  TRACK 02 AUDIO
    TITLE "The Game of Love"
    INDEX 00 04:32:00
    INDEX 01 04:34:00
''';
      final sheet = CueSheetParser.parse(cue, baseDir: 'D:/Music');
      expect(sheet.albumTitle, 'Random Access Memories');
      expect(sheet.genre, 'Electronic');
      expect(sheet.date, '2013');
      expect(sheet.tracks.length, 2);
      expect(sheet.tracks[0].startMs, 0);
      expect(sheet.tracks[0].endMs, 272000);
      expect(sheet.tracks[1].startMs, 274000);

      // Legacy CP1252 "Café" (0xE9 = é)
      final cp1252 = Uint8List.fromList([0x43, 0x61, 0x66, 0xE9]);
      expect(LegacyTextDecoder.decodeBytes(cp1252), 'Café');

      // Legacy CP1251 Cyrillic "Привет" (0xCF 0xF0 0xE8 0xE2 0xE5 0xF2)
      final cp1251 = Uint8List.fromList([0xCF, 0xF0, 0xE8, 0xE2, 0xE5, 0xF2]);
      expect(LegacyTextDecoder.decodeBytes(cp1251), 'Привет');
    });

    test('Playlist Folder Tree preserves nested directory hierarchy', () {
      const playlists = [
        Playlist(id: '1', title: 'Chill/Late Night/Lo-Fi', description: '', sourceProviderId: 'local', tracks: []),
        Playlist(id: '2', title: 'Chill/Morning Jazz', description: '', sourceProviderId: 'local', tracks: []),
        Playlist(id: '3', title: 'Workout', description: '', sourceProviderId: 'local', tracks: []),
      ];
      final root = PlaylistTreeNode.buildTree(playlists);
      expect(root.playlists.length, 1);
      expect(root.children['chill']?.totalPlaylistCount, 2);
      expect(root.children['chill']?.children['late night']?.playlists.length, 1);
    });

    test('AppL10n supports English, French, Spanish, Hindi, Bangla & 15+ languages', () {
      expect(AppL10n.supportedLanguages.length, greaterThanOrEqualTo(15));
      expect(AppL10n.t('home', languageOverride: 'English'), 'Home');
      expect(AppL10n.t('home', languageOverride: 'French'), 'Accueil');
      expect(AppL10n.t('home', languageOverride: 'Spanish'), 'Inicio');
      expect(AppL10n.t('home', languageOverride: 'Hindi'), 'होम');
      expect(AppL10n.t('home', languageOverride: 'Bangla'), 'হোম');
      expect(AppL10n.codeForLanguage('Bangla'), 'bn');
      expect(AppL10n.isRtl('Arabic'), isTrue);
    });

    test('RTS 3D spatial profile and Neo Block theme exist and validate', () {
      expect(SpatialMode.values.contains(SpatialMode.rts3d), isTrue);
      expect(SpatialMode.rts3d.title, 'RTS 3D');
      final neoBlock = ArgonThemeData.neoBlock();
      expect(neoBlock.themeId, 'neo_block');
      expect(ArgonThemeCatalog.presets.any((p) => p.id == 'neo_block'), isTrue);
    });

    test('Music video matcher strictly rejects trailers, teasers, jukeboxes & wrong artists', () {
      expect(
        VideoStreamResolver.scoreOfficialVideoCandidate(
          trackTitle: 'Blinding Lights',
          trackArtist: 'The Weeknd',
          videoTitle: 'Blinding Lights (Official Audio Jukebox)',
          channelName: 'Random Channel',
          videoDurationSec: 200,
          trackDurationMs: 200000,
        ),
        isNull,
      );
      expect(
        VideoStreamResolver.scoreOfficialVideoCandidate(
          trackTitle: 'Blinding Lights',
          trackArtist: 'The Weeknd',
          videoTitle: 'The Weeknd - Blinding Lights (Official Video)',
          channelName: 'TheWeekndVEVO',
          videoDurationSec: 263,
          trackDurationMs: 200000,
        ),
        isNotNull,
      );
    });

    test('Gaming Mode and Offline Mode settings persist cleanly', () {
      final s = AppSettings();
      s.setGamingMode(true);
      expect(s.gamingMode, isTrue);
      expect(s.highPerformanceMode, isTrue);
      expect(s.liquidGlass, isFalse);
      s.setGamingMode(false);
      expect(s.gamingMode, isFalse);

      s.setOfflineMode(true);
      expect(s.offlineMode, isTrue);
      s.setOfflineMode(false);
    });

    testWidgets('ProgressBarStylePicker switches between Glow, Wave, Plain and Squiggle', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ArgonTheme(
              theme: ArgonThemeData.dark(isGold: true),
              child: const ProgressBarStylePicker(),
            ),
          ),
        ),
      );
      expect(find.text('Glow'), findsOneWidget);
      expect(find.text('Wave'), findsOneWidget);
      expect(find.text('Plain'), findsOneWidget);
      expect(find.text('Squiggle'), findsOneWidget);

      await tester.tap(find.byKey(const Key('progress_bar_style_squiggle')));
      await tester.pumpAndSettle();
      expect(AppSettings().progressBarStyle, 'squiggle');

      await tester.tap(find.byKey(const Key('progress_bar_style_wave')));
      await tester.pumpAndSettle();
      expect(AppSettings().progressBarStyle, 'wave');
      AppSettings().setProgressBarStyle('glow');
    });

    testWidgets('IPodCoverFlowView renders track title and artist underneath cover', (tester) async {
      const tracks = [
        Track(
          id: 't1',
          title: 'Starboy',
          artistName: 'The Weeknd',
          albumName: 'Starboy',
          durationMs: 230000,
          sourceProviderId: 'youtube',
        ),
      ];
      int? openedIdx;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ArgonTheme(
              theme: ArgonThemeData.dark(isGold: true),
              child: IPodCoverFlowView(
                tracks: tracks,
                onOpenTrackFullscreen: (i) => openedIdx = i,
              ),
            ),
          ),
        ),
      );
      expect(find.text('Starboy'), findsOneWidget);
      expect(find.text('The Weeknd'), findsOneWidget);
      expect(openedIdx, isNull);
    });

    test('Synced playlist hydration preserves remote tracks + local additions (self-heals 1-track bug)', () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);

      const playlistId = 'yt_pl_VLPL_test_songs';
      const desc = 'Synced playlist • Divyaansh Joshi • 3 tracks';
      await db.createPlaylist(id: playlistId, name: 'songs', description: desc);

      // Simulate the bug state: user added 1 song before remote tracks were hydrated
      await db.addTrackToPlaylist(
        LocalPlaylistTracksCompanion.insert(
          id: 'plt_manual_save_your_tears',
          playlistId: playlistId,
          trackId: 'yt_save_your_tears',
          trackTitle: 'Save Your Tears',
          artistName: 'The Weeknd',
          albumName: 'After Hours',
          durationMs: 220000,
          sourceProviderId: 'youtube',
          sortOrder: const Value(0),
        ),
      );

      const fakeRemote = [
        Track(
          id: 'yt_blinding',
          title: 'Blinding Lights',
          artistName: 'The Weeknd',
          albumName: 'After Hours',
          durationMs: 200000,
          sourceProviderId: 'youtube',
        ),
        Track(
          id: 'yt_starboy',
          title: 'Starboy',
          artistName: 'The Weeknd',
          albumName: 'Starboy',
          durationMs: 230000,
          sourceProviderId: 'youtube',
        ),
        Track(
          id: 'yt_after_hours',
          title: 'After Hours',
          artistName: 'The Weeknd',
          albumName: 'After Hours',
          durationMs: 361000,
          sourceProviderId: 'youtube',
        ),
      ];

      final merged = await YouTubeLibrarySyncService.hydrateSyncedPlaylistTracks(
        db,
        playlistId: playlistId,
        description: desc,
        remoteFetcher: (_) async => fakeRemote,
      );

      // All 3 remote songs + the 1 locally added song must be present (4 total)
      expect(merged.length, 4);
      expect(merged.map((t) => t.id), containsAll([
        'yt_blinding',
        'yt_starboy',
        'yt_after_hours',
        'yt_save_your_tears',
      ]));

      // Second call must NOT re-fetch or duplicate tracks
      int fetchCalls = 0;
      final cached = await YouTubeLibrarySyncService.hydrateSyncedPlaylistTracks(
        db,
        playlistId: playlistId,
        description: desc,
        remoteFetcher: (_) async {
          fetchCalls++;
          return fakeRemote;
        },
      );
      expect(fetchCalls, 0);
      expect(cached.length, 4);
    });
  });
}
