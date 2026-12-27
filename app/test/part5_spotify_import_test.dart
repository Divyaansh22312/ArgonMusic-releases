import 'package:flutter_test/flutter_test.dart';
import 'package:drift/native.dart';
import 'package:drift/drift.dart' as drift;
import 'package:argonmusic/domain/models/music_models.dart';
import 'package:argonmusic/domain/services/spotify_import_service.dart';
import 'package:argonmusic/domain/providers/unified_music_repository.dart';
import 'package:argonmusic/core/database/app_database.dart';
import 'package:argonmusic/presentation/controllers/player_controller.dart';

class MockSpotifySearchRepo implements UnifiedMusicRepository {
  @override
  Future<SearchResults> unifiedSearch(String query) async {
    final lower = query.toLowerCase();

    // Specific known mock results
    if (lower.contains('get lucky')) {
      return SearchResults(tracks: [
        const Track(
          id: 'yt_get_lucky_exact',
          title: 'Get Lucky (feat. Pharrell Williams and Nile Rodgers)',
          artistName: 'Daft Punk',
          albumName: 'Random Access Memories',
          durationMs: 248000,
          sourceProviderId: 'youtube',
        ),
      ]);
    } else if (lower.contains('blinding lights')) {
      return SearchResults(tracks: [
        const Track(
          id: 'yt_blinding_lights',
          title: 'Blinding Lights',
          artistName: 'The Weeknd',
          albumName: 'After Hours',
          durationMs: 200000,
          sourceProviderId: 'youtube',
        ),
      ]);
    } else if (lower.contains('unmatched song')) {
      return const SearchResults(tracks: []);
    } else if (lower.contains('uncertain song')) {
      return SearchResults(tracks: [
        const Track(
          id: 'yt_uncertain',
          title: 'Different Title Remix',
          artistName: 'Different Artist',
          albumName: 'Remixes',
          durationMs: 180000,
          sourceProviderId: 'youtube',
        ),
      ]);
    }

    // Default generator for bulk 100+ tracks test
    return SearchResults(tracks: [
      Track(
        id: 'yt_id_${query.hashCode}',
        title: query.split(' ').sublist(1).join(' '),
        artistName: query.split(' ').first,
        albumName: 'Album',
        durationMs: 210000,
        sourceProviderId: 'youtube',
      ),
    ]);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Part 5: Spotify Import Service Tests', () {
    test('Spotify ID extraction parses multiple URL and URI formats', () {
      expect(
        SpotifyImportService.extractPlaylistId('https://open.spotify.com/playlist/37i9dQZF1DXcBWIGoYBM5M'),
        '37i9dQZF1DXcBWIGoYBM5M',
      );
      expect(
        SpotifyImportService.extractPlaylistId('https://open.spotify.com/playlist/37i9dQZF1DXcBWIGoYBM5M?si=123456'),
        '37i9dQZF1DXcBWIGoYBM5M',
      );
      expect(
        SpotifyImportService.extractPlaylistId('spotify:playlist:37i9dQZF1DXcBWIGoYBM5M'),
        '37i9dQZF1DXcBWIGoYBM5M',
      );
      expect(
        SpotifyImportService.extractPlaylistId('37i9dQZF1DXcBWIGoYBM5M'),
        '37i9dQZF1DXcBWIGoYBM5M',
      );
      expect(SpotifyImportService.extractPlaylistId(''), isNull);
    });

    test('CSV parsing extracts tracks from Exportify and Soundiiz exports', () {
      const sampleCsv = '''
Track Name,Artist Name(s),Album Name,Duration (ms),ISRC
"Starboy","The Weeknd","Starboy",230453,"USUM71607007"
"Get Lucky","Daft Punk","Random Access Memories",248413,"USSM11303868"
"Blinding Lights","The Weeknd","After Hours",200040,"USUG11904206"
''';
      final tracks = SpotifyImportService.parseCsv(sampleCsv);
      expect(tracks.length, 3);
      expect(tracks[0].title, 'Starboy');
      expect(tracks[0].artist, 'The Weeknd');
      expect(tracks[0].durationMs, 230453);
      expect(tracks[0].isrc, 'USUM71607007');

      expect(tracks[1].title, 'Get Lucky');
      expect(tracks[1].artist, 'Daft Punk');
      expect(tracks[2].title, 'Blinding Lights');
    });

    test('JSON parsing extracts tracks cleanly', () {
      const sampleJson = '''
[
  {"title": "Bohemian Rhapsody", "artist": "Queen", "album": "A Night at the Opera", "duration_ms": 354000},
  {"name": "Hotel California", "artists": ["Eagles"], "duration": 390000}
]
''';
      final tracks = SpotifyImportService.parseJson(sampleJson);
      expect(tracks.length, 2);
      expect(tracks[0].title, 'Bohemian Rhapsody');
      expect(tracks[0].artist, 'Queen');
      expect(tracks[0].durationMs, 354000);
      expect(tracks[1].title, 'Hotel California');
      expect(tracks[1].artist, 'Eagles');
    });

    test('Pasted text parsing handles various formats and line numbering', () {
      const pasted = '''
1. Queen - Bohemian Rhapsody
2 - Daft Punk – Get Lucky
The Weeknd by Blinding Lights
Just Title Alone
''';
      final tracks = SpotifyImportService.parsePastedText(pasted);
      expect(tracks.length, 4);
      expect(tracks[0].artist, 'Queen');
      expect(tracks[0].title, 'Bohemian Rhapsody');
      expect(tracks[1].artist, 'Daft Punk');
      expect(tracks[1].title, 'Get Lucky');
      expect(tracks[2].title, 'The Weeknd');
      expect(tracks[2].artist, 'Blinding Lights');
      expect(tracks[3].title, 'Just Title Alone');
    });

    test('Candidate match scoring evaluates Title, Artist, and Duration accurately', () {
      const source = SpotifyRawTrack(
        title: 'Get Lucky',
        artist: 'Daft Punk',
        durationMs: 248000,
      );

      // 1. Confident match
      const candidatePerfect = Track(
        id: 'c1',
        title: 'Get Lucky (feat. Pharrell Williams)',
        artistName: 'Daft Punk',
        albumName: 'Random Access Memories',
        durationMs: 248200, // 200ms delta
        sourceProviderId: 'youtube',
      );
      final scorePerfect = SpotifyImportService.scoreTrackMatch(source, candidatePerfect);
      expect(scorePerfect, greaterThanOrEqualTo(0.85));

      // 2. Large duration delta penalty
      const candidateBadDuration = Track(
        id: 'c2',
        title: 'Get Lucky',
        artistName: 'Daft Punk',
        albumName: '1 Hour Mix',
        durationMs: 3600000, // 1 hour (extreme mismatch)
        sourceProviderId: 'youtube',
      );
      final scoreBadDuration = SpotifyImportService.scoreTrackMatch(source, candidateBadDuration);
      expect(scoreBadDuration, lessThan(scorePerfect));
      expect(scoreBadDuration, lessThan(0.70)); // Duration penalty demotes candidate
    });

    test('Full 100+ track playlist import simulation with counts reporting', () async {
      final mockRepo = MockSpotifySearchRepo();
      final service = SpotifyImportService(repository: mockRepo);
      final db = AppDatabase(NativeDatabase.memory());
      final controller = PlayerController(startPolling: false, db: db);

      // Generate 105 realistic tracks
      final List<SpotifyRawTrack> inputTracks = List.generate(105, (i) {
        if (i == 103) {
          return const SpotifyRawTrack(title: 'Unmatched Song XYZ', artist: 'Unknown Ghost');
        } else if (i == 104) {
          return const SpotifyRawTrack(title: 'Uncertain Song ABC', artist: 'Ambiguous Artist', durationMs: 120000);
        }
        return SpotifyRawTrack(
          title: 'Track_$i',
          artist: 'Artist_$i',
          album: 'Album_$i',
          durationMs: 210000 + (i * 10),
        );
      });

      expect(inputTracks.length, 105);

      final results = <SpotifyMatchResult>[];
      await for (final res in service.matchAllTracks(inputTracks, delayBetweenRequests: Duration.zero)) {
        results.add(res);
      }

      expect(results.length, 105);

      final confident = results.where((r) => r.confidence == MatchConfidence.confident).length;
      final uncertain = results.where((r) => r.confidence == MatchConfidence.uncertain).length;
      final unmatched = results.where((r) => r.confidence == MatchConfidence.unmatched).length;

      expect(confident, greaterThanOrEqualTo(100));
      expect(unmatched, greaterThanOrEqualTo(1));

      final summary = SpotifyImportSummary(
        playlistName: 'Big 105 Playlist',
        totalTracks: results.length,
        confidentCount: confident,
        uncertainCount: uncertain,
        unmatchedCount: unmatched,
        results: results,
      );

      // Verified Spotify Import Result: ${summary.summaryText}
      expect(summary.summaryText, contains('105 imported'));

      // Verify saving to database playlist
      final plId = 'pl_test_spotify';
      await db.createPlaylist(id: plId, name: 'Big 105 Playlist');

      int savedCount = 0;
      for (final res in results) {
        if (res.matchedTrack != null) {
          await db.addTrackToPlaylist(LocalPlaylistTracksCompanion(
            id: drift.Value('entry_${savedCount++}'),
            playlistId: drift.Value(plId),
            trackId: drift.Value(res.matchedTrack!.id),
            trackTitle: drift.Value(res.matchedTrack!.title),
            artistName: drift.Value(res.matchedTrack!.artistName),
            albumName: drift.Value(res.matchedTrack!.albumName),
            durationMs: drift.Value(res.matchedTrack!.durationMs),
            sourceProviderId: drift.Value(res.matchedTrack!.sourceProviderId),
            isLossless: drift.Value(res.matchedTrack!.isLossless),
          ));
        }
      }

      final savedTracks = await db.getTracksForPlaylist(plId);
      expect(savedTracks.length, confident + uncertain);
      expect(savedTracks.length, greaterThanOrEqualTo(100));

      controller.dispose();
      await db.close();
    });
  });
}
