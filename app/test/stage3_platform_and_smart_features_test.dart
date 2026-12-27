import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:drift/native.dart';
import 'package:argonmusic/core/database/app_database.dart';
import 'package:argonmusic/core/settings/app_settings.dart';
import 'package:argonmusic/domain/models/music_models.dart';
import 'package:argonmusic/domain/providers/unified_music_repository.dart';
import 'package:argonmusic/domain/providers/youtube_music_provider.dart';
import 'package:argonmusic/domain/services/android_media_session_service.dart';
import 'package:argonmusic/domain/services/discord_rpc_service.dart';
import 'package:argonmusic/domain/services/youtube_playlist_import_service.dart';
import 'package:argonmusic/domain/services/ai_dj_service.dart';
import 'package:argonmusic/presentation/controllers/player_controller.dart';

class MockYouTubeProvider implements YouTubeMusicProvider {
  @override
  Future<HomeFeed> getExploreFeed() async {
    return const HomeFeed(
      sections: [
        HomeSection(
          title: 'Trending',
          items: [
            Track(
              id: 'yt_explore_1',
              title: 'Midnight City',
              artistName: 'M83',
              albumName: 'Hurry Up, We\'re Dreaming',
              durationMs: 243000,
              sourceProviderId: 'youtube',
            ),
          ],
        ),
      ],
    );
  }

  @override
  Future<SearchResults> search(String query) async {
    final lower = query.toLowerCase();
    if (lower.contains('blinding lights') || lower.contains('lights')) {
      return SearchResults(tracks: [
        const Track(
          id: 'yt_blinding_lights_exact',
          title: 'Blinding Lights',
          artistName: 'The Weeknd',
          albumName: 'After Hours',
          durationMs: 200000,
          sourceProviderId: 'youtube',
        ),
      ]);
    }
    return const SearchResults(tracks: []);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class MockUnifiedMusicRepo implements UnifiedMusicRepository {
  final YouTubeMusicProvider _ytProvider = MockYouTubeProvider();

  @override
  YouTubeMusicProvider get youtubeProvider => _ytProvider;

  @override
  Future<Track?> findLosslessMatch(Track track, {bool includeRemoteModules = true}) async => null;

  @override
  Future<SearchResults> unifiedSearch(String query) async {
    final lower = query.toLowerCase();

    if (lower.contains('blinding lights') || lower.contains('lights')) {
      return SearchResults(tracks: [
        const Track(
          id: 'yt_blinding_lights_exact',
          title: 'Blinding Lights [Official Music Video]',
          artistName: 'The Weeknd',
          albumName: 'After Hours',
          durationMs: 200000,
          sourceProviderId: 'youtube',
        ),
      ]);
    } else if (lower.contains('starboy')) {
      return SearchResults(tracks: [
        const Track(
          id: 'yt_starboy_exact',
          title: 'Starboy (feat. Daft Punk)',
          artistName: 'The Weeknd',
          albumName: 'Starboy',
          durationMs: 230453,
          sourceProviderId: 'youtube',
        ),
      ]);
    } else if (lower.contains('get lucky')) {
      return SearchResults(tracks: [
        const Track(
          id: 'yt_get_lucky_exact',
          title: 'Get Lucky (Radio Edit)',
          artistName: 'Daft Punk',
          albumName: 'Random Access Memories',
          durationMs: 248000,
          sourceProviderId: 'youtube',
        ),
      ]);
    } else if (lower.contains('unmatched')) {
      return const SearchResults(tracks: []);
    }

    return SearchResults(tracks: [
      Track(
        id: 'mock_track_${query.hashCode.abs()}',
        title: 'Track for $query',
        artistName: 'AI DJ Artist',
        albumName: 'Vibe Collection',
        durationMs: 215000,
        sourceProviderId: 'youtube',
      ),
      Track(
        id: 'mock_track_2_${query.hashCode.abs()}',
        title: 'Second Track for $query',
        artistName: 'AI DJ Artist 2',
        albumName: 'Vibe Collection Vol 2',
        durationMs: 198000,
        sourceProviderId: 'youtube',
      ),
    ]);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Stage 3 - Phase 5: Android Media Session Platform Integration', () {
    late AndroidMediaSessionService service;

    setUp(() {
      service = AndroidMediaSessionService();
    });

    test('Routes incoming native playback callbacks correctly', () async {
      bool playCalled = false;
      bool pauseCalled = false;
      bool nextCalled = false;
      bool prevCalled = false;
      int seekPosition = 0;
      double duckRatio = 0.0;
      bool unduckCalled = false;

      service.onPlay = () => playCalled = true;
      service.onPause = () => pauseCalled = true;
      service.onNext = () => nextCalled = true;
      service.onPrevious = () => prevCalled = true;
      service.onSeekTo = (pos) => seekPosition = pos;
      service.onDuck = (ratio) => duckRatio = ratio;
      service.onUnduck = () => unduckCalled = true;

      await service.handleNativeCallForTesting(const MethodCall('onPlay'));
      expect(playCalled, isTrue);

      await service.handleNativeCallForTesting(const MethodCall('onPause'));
      expect(pauseCalled, isTrue);

      await service.handleNativeCallForTesting(const MethodCall('onNext'));
      expect(nextCalled, isTrue);

      await service.handleNativeCallForTesting(const MethodCall('onPrevious'));
      expect(prevCalled, isTrue);

      await service.handleNativeCallForTesting(const MethodCall('onSeekTo', {'positionMs': 42000}));
      expect(seekPosition, equals(42000));

      await service.handleNativeCallForTesting(const MethodCall('onDuck', {'duckRatio': 0.35}));
      expect(duckRatio, equals(0.35));

      await service.handleNativeCallForTesting(const MethodCall('onUnduck'));
      expect(unduckCalled, isTrue);
    });
  });

  group('Stage 3 - Phase 5: Windows Discord Rich Presence', () {
    test('DiscordRpcService constants and default client ID are configured', () {
      expect(DiscordRpcService.defaultClientId, equals('1474703271959465994'));
      expect(DiscordRpcService.websiteUrl, equals('https://argonmusic.vercel.app'));
    });

    test('AppSettings handles discord rich presence and privacy flags', () {
      final settings = AppSettings();
      settings.setDiscordRichPresence(true);
      expect(settings.discordRichPresence, isTrue);

      settings.setDiscordRpcHideDetails(true);
      expect(settings.discordRpcHideDetails, isTrue);

      final map = settings.toJson();
      expect(map['discordRichPresence'], isTrue);
      expect(map['discordRpcHideDetails'], isTrue);

      settings.setDiscordRichPresence(false);
      settings.setDiscordRpcHideDetails(false);
      expect(settings.discordRichPresence, isFalse);
      expect(settings.discordRpcHideDetails, isFalse);
    });
  });

  group('Stage 3 - Phase 6: YouTube Music Playlist Import Service', () {
    late YouTubePlaylistImportService importService;
    late MockUnifiedMusicRepo mockRepo;

    setUp(() {
      mockRepo = MockUnifiedMusicRepo();
      importService = YouTubePlaylistImportService(repository: mockRepo);
    });

    test('Playlist ID extraction parses music.youtube.com, youtube.com, and raw IDs', () {
      expect(
        YouTubePlaylistImportService.extractPlaylistId('https://music.youtube.com/playlist?list=PL4fGSIF78u5Xj-09y4XGzL_f_c0c_y_Z_'),
        equals('PL4fGSIF78u5Xj-09y4XGzL_f_c0c_y_Z_'),
      );
      expect(
        YouTubePlaylistImportService.extractPlaylistId('https://www.youtube.com/playlist?list=RDCLAK5uy_kmPRjHDECIcuVwnKUSph26qN54jAX5kV8'),
        equals('RDCLAK5uy_kmPRjHDECIcuVwnKUSph26qN54jAX5kV8'),
      );
      expect(
        YouTubePlaylistImportService.extractPlaylistId('https://youtube.com/watch?v=dQw4w9WgXcQ&list=PL1234567890abcdef'),
        equals('PL1234567890abcdef'),
      );
      expect(
        YouTubePlaylistImportService.extractPlaylistId('PL4fGSIF78u5Xj-09y4XGzL'),
        equals('PL4fGSIF78u5Xj-09y4XGzL'),
      );
      expect(YouTubePlaylistImportService.extractPlaylistId(''), isNull);
      expect(YouTubePlaylistImportService.extractPlaylistId('https://google.com'), isNull);
    });

    test('CSV parsing handles quoted strings, headers, and duration formats', () {
      const csvData = '''
Title,Artist,Album,Duration
"Blinding Lights","The Weeknd","After Hours","3:20"
"Starboy","The Weeknd","Starboy","3:50"
"Get Lucky","Daft Punk","Random Access Memories","248000"
''';

      final tracks = YouTubePlaylistImportService.parseCsvText(csvData);
      expect(tracks.length, equals(3));

      expect(tracks[0].title, equals('Blinding Lights'));
      expect(tracks[0].artist, equals('The Weeknd'));
      expect(tracks[0].album, equals('After Hours'));
      expect(tracks[0].durationMs, equals(200000));

      expect(tracks[1].title, equals('Starboy'));
      expect(tracks[1].artist, equals('The Weeknd'));
      expect(tracks[1].durationMs, equals(230000));

      expect(tracks[2].title, equals('Get Lucky'));
      expect(tracks[2].artist, equals('Daft Punk'));
      expect(tracks[2].durationMs, equals(248000));
    });

    test('JSON parsing handles direct track arrays and wrapped objects', () {
      final jsonDirect = jsonEncode([
        {'title': 'Blinding Lights', 'artist': 'The Weeknd', 'durationMs': 200000},
        {'title': 'Get Lucky', 'artist': 'Daft Punk', 'durationMs': 248000},
      ]);

      final tracks1 = YouTubePlaylistImportService.parseJsonText(jsonDirect);
      expect(tracks1.length, equals(2));
      expect(tracks1[0].title, equals('Blinding Lights'));

      final jsonWrapped = jsonEncode({
        'name': 'My Top Hits',
        'tracks': [
          {'title': 'Starboy', 'artist': 'The Weeknd', 'duration': '3:50'},
        ],
      });

      final tracks2 = YouTubePlaylistImportService.parseJsonText(jsonWrapped);
      expect(tracks2.length, equals(1));
      expect(tracks2[0].title, equals('Starboy'));
      expect(tracks2[0].durationMs, equals(230000));
    });

    test('matchTracks resolves catalog tracks and computes confidence levels', () async {
      final rawTracks = [
        const YouTubeRawTrack(
          title: 'Blinding Lights',
          artist: 'The Weeknd',
          durationMs: 200000,
        ),
        const YouTubeRawTrack(
          title: 'Unmatched Song That Does Not Exist 9999',
          artist: 'Ghost Artist',
        ),
      ];

      final summary = await importService.matchTracks(
        'Test Import',
        rawTracks,
      );

      expect(summary.totalTracks, equals(2));
      expect(summary.confidentCount, equals(1));
      expect(summary.unmatchedCount, equals(1));

      final confidentMatch = summary.results.firstWhere((r) => r.confidence == YouTubeMatchConfidence.confident);
      expect(confidentMatch.matchedTrack, isNotNull);
      expect(confidentMatch.matchedTrack!.artistName, equals('The Weeknd'));
    });

    test('saveToDatabase saves tracks into SQLite AppDatabase user playlist', () async {
      final db = AppDatabase(NativeDatabase.memory());

      final tracksToSave = [
        const Track(
          id: 'import_1',
          title: 'Blinding Lights',
          artistName: 'The Weeknd',
          albumName: 'After Hours',
          durationMs: 200000,
          sourceProviderId: 'youtube',
        ),
        const Track(
          id: 'import_2',
          title: 'Starboy',
          artistName: 'The Weeknd',
          albumName: 'Starboy',
          durationMs: 230453,
          sourceProviderId: 'youtube',
        ),
      ];

      final count = await importService.saveToDatabase(
        'V2 Imported Favorites',
        tracksToSave,
        db,
      );

      expect(count, equals(2));

      final playlists = await db.getAllPlaylists();
      expect(playlists.any((p) => p.name == 'V2 Imported Favorites'), isTrue);

      final playlist = playlists.firstWhere((p) => p.name == 'V2 Imported Favorites');
      final playlistTracks = await db.getTracksForPlaylist(playlist.id);
      expect(playlistTracks.length, equals(2));
      expect(playlistTracks.map((t) => t.trackTitle), containsAll(['Blinding Lights', 'Starboy']));

      await db.close();
    });
  });

  group('Stage 3 - Phase 6: Interactive AI DJ Engine', () {
    late AppDatabase db;
    late MockUnifiedMusicRepo mockRepo;
    late PlayerController controller;
    late AiDjService djService;

    setUp(() {
      db = AppDatabase(NativeDatabase.memory());
      mockRepo = MockUnifiedMusicRepo();
      controller = PlayerController(db: db);
      djService = AiDjService(
        controller: controller,
        repository: mockRepo,
        database: db,
      );
    });

    tearDown(() async {
      controller.dispose();
      await db.close();
    });

    test('AiDjService supports all 7 distinct DJ vibes', () {
      expect(DjVibe.values.length, equals(7));
      expect(DjVibe.values, containsAll([
        DjVibe.favorites,
        DjVibe.energetic,
        DjVibe.chill,
        DjVibe.focus,
        DjVibe.nostalgia,
        DjVibe.discover,
        DjVibe.custom,
      ]));
    });

    test('Generates intelligent natural DJ commentary for track transitions', () {
      final track1 = const Track(
        id: 'track_1',
        title: 'Save Your Tears',
        artistName: 'The Weeknd',
        albumName: 'After Hours',
        durationMs: 215000,
        sourceProviderId: 'youtube',
      );

      final track2 = const Track(
        id: 'track_2',
        title: 'Blinding Lights',
        artistName: 'The Weeknd',
        albumName: 'After Hours',
        durationMs: 200000,
        sourceProviderId: 'youtube',
      );

      final track3 = const Track(
        id: 'track_3',
        title: 'Get Lucky',
        artistName: 'Daft Punk',
        albumName: 'Random Access Memories',
        durationMs: 248000,
        sourceProviderId: 'youtube',
      );

      // Opening track commentary
      final introCommentary = djService.generateCommentary(
        nextTrack: track1,
        vibe: DjVibe.energetic,
      );
      expect(introCommentary.speechText, isNotEmpty);
      expect(introCommentary.visualCue, isNotEmpty);
      expect(introCommentary.speechText.toLowerCase(), contains('the weeknd'));

      // Same artist transition commentary
      final sameArtistCommentary = djService.generateCommentary(
        currentTrack: track1,
        nextTrack: track2,
        vibe: DjVibe.energetic,
      );
      expect(sameArtistCommentary.speechText, isNotEmpty);
      expect(sameArtistCommentary.speechText.toLowerCase(), contains('the weeknd'));

      // Tempo / energy shift transition commentary
      final artistShiftCommentary = djService.generateCommentary(
        currentTrack: track2,
        nextTrack: track3,
        vibe: DjVibe.chill,
      );
      expect(artistShiftCommentary.speechText, isNotEmpty);
      expect(artistShiftCommentary.speechText.toLowerCase(), contains('daft punk'));
    });

    test('Dynamic vibe switching starts session and fetches queue', () async {
      await djService.startSession(vibe: DjVibe.chill);
      expect(djService.isSessionActive, isTrue);
      expect(djService.currentVibe, equals(DjVibe.chill));
      expect(djService.sessionTracks.length, greaterThan(0));

      await djService.switchVibe(DjVibe.custom, customPrompt: 'synthwave cyberpunk neon');
      expect(djService.currentVibe, equals(DjVibe.custom));
      expect(djService.customPrompt, equals('synthwave cyberpunk neon'));
    });

    test('Queue pop and insert helpers work correctly', () async {
      await djService.startSession(vibe: DjVibe.focus);
      expect(djService.queue.length, greaterThan(0));

      final firstTrack = djService.popNextTrack();
      expect(firstTrack, isNotNull);

      // Insert immediate track
      final urgentTrack = const Track(
        id: 'urgent_1',
        title: 'Instant Mix Track',
        artistName: 'Fast Artist',
        albumName: 'Quick Hits',
        durationMs: 180000,
        sourceProviderId: 'youtube',
      );
      djService.insertNext(urgentTrack);
      expect(djService.queue.first.id, equals('urgent_1'));

      djService.stopSession();
      expect(djService.isSessionActive, isFalse);
    });
  });
}
