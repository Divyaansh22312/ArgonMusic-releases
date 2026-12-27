import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:argonmusic/domain/models/music_models.dart';
import 'package:argonmusic/domain/models/lyrics_models.dart';
import 'package:argonmusic/domain/lyrics/lrc_parser.dart';
import 'package:argonmusic/domain/lyrics/lyrics_repository.dart';
import 'package:argonmusic/data/lyrics/lrclib_client.dart';
import 'package:argonmusic/data/lyrics/local_lyrics_finder.dart';

void main() {
  group('LrcParser Tests', () {
    test('Parses standard line-synchronized LRC with centiseconds & milliseconds', () {
      const sampleLrc = '''
[ti:Get Lucky]
[ar:Daft Punk]
[al:Random Access Memories]
[00:10.50] Like the legend of the phoenix
[00:14.25] All ends with beginnings
[00:18.125] What keeps the planet spinning
''';

      final lyrics = LrcParser.parse(sampleLrc, trackId: 'tr_1', source: 'Test LRC');
      expect(lyrics.isSynced, isTrue);
      expect(lyrics.isWordSynced, isFalse);
      
      // Intro instrumental line inserted because 10.5s > 6s
      expect(lyrics.lines.length, 4);
      expect(lyrics.lines[0].isInstrumentalBreak, isTrue);
      expect(lyrics.lines[0].startMs, 0);

      // Line 1
      expect(lyrics.lines[1].startMs, 10500);
      expect(lyrics.lines[1].text, 'Like the legend of the phoenix');
      expect(lyrics.lines[1].durationMs, 3750);

      // Line 2
      expect(lyrics.lines[2].startMs, 14250);
      expect(lyrics.lines[2].text, 'All ends with beginnings');

      // Line 3 (milliseconds)
      expect(lyrics.lines[3].startMs, 18125);
      expect(lyrics.lines[3].text, 'What keeps the planet spinning');
    });

    test('Parses repeated chorus lines with multiple timestamps and inserts instrumental break', () {
      const repeatedLrc = '''
[00:05.00][00:20.00] We're up all night to get lucky
''';

      final lyrics = LrcParser.parse(repeatedLrc, trackId: 'tr_repeat');
      // 2 chorus lines + 1 instrumental break line in between (15s gap)
      expect(lyrics.lines.length, 3);
      expect(lyrics.lines[0].startMs, 5000);
      expect(lyrics.lines[0].text, "We're up all night to get lucky");
      expect(lyrics.lines[1].isInstrumentalBreak, isTrue);
      expect(lyrics.lines[2].startMs, 20000);
      expect(lyrics.lines[2].text, "We're up all night to get lucky");
    });

    test('Applies global [offset:ms] header correctly', () {
      const offsetLrc = '''
[offset:+500]
[00:05.00] Delayed by 500ms
''';

      final lyrics = LrcParser.parse(offsetLrc, trackId: 'tr_offset');
      expect(lyrics.lines.first.startMs, 5500);
    });

    test('Parses Enhanced LRC with word-level timestamps', () {
      const enhancedLrc = '''
[00:02.00] <00:02.00> One <00:02.50> More <00:03.20> Time
''';

      final lyrics = LrcParser.parse(enhancedLrc, trackId: 'tr_word');
      expect(lyrics.isSynced, isTrue);
      expect(lyrics.isWordSynced, isTrue);
      expect(lyrics.lines.first.text, 'One More Time');
      expect(lyrics.lines.first.words.length, 3);

      expect(lyrics.lines.first.words[0].text, 'One');
      expect(lyrics.lines.first.words[0].startMs, 2000);
      expect(lyrics.lines.first.words[0].durationMs, 500);

      expect(lyrics.lines.first.words[1].text, 'More');
      expect(lyrics.lines.first.words[1].startMs, 2500);
      expect(lyrics.lines.first.words[1].durationMs, 700);

      expect(lyrics.lines.first.words[2].text, 'Time');
      expect(lyrics.lines.first.words[2].startMs, 3200);
    });
  });

  group('LyricsData Binary Search & Sync Finder Tests', () {
    late LyricsData lyrics;

    setUp(() {
      lyrics = const LyricsData(
        trackId: 'sync_test',
        source: 'Unit Test',
        isSynced: true,
        lines: [
          LyricLine(startMs: 2000, text: 'First line', durationMs: 3000),
          LyricLine(startMs: 6000, text: 'Second line', durationMs: 4000),
          LyricLine(startMs: 12000, text: 'Third line', durationMs: 5000),
        ],
      );
    });

    test('Returns -1 when position is before the first line', () {
      expect(lyrics.findActiveLineIndex(500), -1);
    });

    test('Returns exact line index during playback', () {
      expect(lyrics.findActiveLineIndex(2000), 0);
      expect(lyrics.findActiveLineIndex(4500), 0);
      expect(lyrics.findActiveLineIndex(6000), 1);
      expect(lyrics.findActiveLineIndex(10000), 1);
      expect(lyrics.findActiveLineIndex(12000), 2);
      expect(lyrics.findActiveLineIndex(99999), 2);
    });

    test('Applies user offset compensation', () {
      // With +1500ms offset, position 4600ms becomes 6100ms -> jumps to line 1
      expect(lyrics.findActiveLineIndex(4600, offsetMs: 1500), 1);
      // With -1000ms offset, position 6500ms becomes 5500ms -> stays at line 0
      expect(lyrics.findActiveLineIndex(6500, offsetMs: -1000), 0);
    });
  });

  group('LrclibClient Tests', () {
    test('Fetches synced lyrics from LRCLIB exact match', () async {
      final mockClient = MockClient((request) async {
        if (request.url.path.endsWith('/get')) {
          final jsonResp = {
            'id': 101,
            'trackName': 'Instant Crush',
            'artistName': 'Daft Punk',
            'duration': 337,
            'instrumental': false,
            'plainLyrics': 'I didn\'t want to be the one to forget',
            'syncedLyrics': '[00:15.50] I didn\'t want to be the one to forget\n[00:20.00] I thought of something that I never said',
          };
          return http.Response(jsonEncode(jsonResp), 200);
        }
        return http.Response('Not Found', 404);
      });

      final client = LrclibClient(client: mockClient);
      final lyrics = await client.getLyrics(
        trackId: 'tr_lrclib_1',
        trackTitle: 'Instant Crush',
        artistName: 'Daft Punk',
        durationMs: 337000,
      );

      expect(lyrics, isNotNull);
      expect(lyrics!.isSynced, isTrue);
      expect(lyrics.lines.length, 3); // 1 intro + 2 lines
      expect(lyrics.lines[1].text, "I didn't want to be the one to forget");
    });

    test('Falls back to fuzzy search when exact match 404s', () async {
      final mockClient = MockClient((request) async {
        if (request.url.path.endsWith('/get')) {
          return http.Response('{"error":"Not Found"}', 404);
        }
        if (request.url.path.endsWith('/search')) {
          final listResp = [
            {
              'id': 202,
              'trackName': 'Around the World',
              'artistName': 'Daft Punk',
              'duration': 429,
              'syncedLyrics': '[00:04.00] Around the world, around the world',
            }
          ];
          return http.Response(jsonEncode(listResp), 200);
        }
        return http.Response('Not Found', 404);
      });

      final client = LrclibClient(client: mockClient);
      final lyrics = await client.getLyrics(
        trackId: 'tr_search',
        trackTitle: 'Around the World',
        artistName: 'Daft Punk',
      );

      expect(lyrics, isNotNull);
      expect(lyrics!.isSynced, isTrue);
      expect(lyrics.lines.first.text, 'Around the world, around the world');
    });

    test('Handles instrumental track flag', () async {
      final mockClient = MockClient((request) async {
        final jsonResp = {
          'id': 303,
          'trackName': 'Aerodynamic',
          'artistName': 'Daft Punk',
          'instrumental': true,
        };
        return http.Response(jsonEncode(jsonResp), 200);
      });

      final client = LrclibClient(client: mockClient);
      final lyrics = await client.getLyrics(
        trackId: 'tr_inst',
        trackTitle: 'Aerodynamic',
        artistName: 'Daft Punk',
      );

      expect(lyrics, isNotNull);
      expect(lyrics!.isInstrumental, isTrue);
      expect(lyrics.lines.first.text, '♪ Instrumental Track ♪');
    });
  });

  group('LocalLyricsFinder & LyricsRepository Tests', () {
    test('LocalLyricsFinder finds sidecar .lrc file next to audio file', () async {
      final tempDir = Directory.systemTemp.createTempSync('argon_lyrics_test_');
      addTearDown(() => tempDir.deleteSync(recursive: true));

      final audioFile = File('${tempDir.path}${Platform.pathSeparator}test_song.flac');
      audioFile.writeAsStringSync('dummy audio data');

      final lrcFile = File('${tempDir.path}${Platform.pathSeparator}test_song.lrc');
      lrcFile.writeAsStringSync('[00:01.00] Local sidecar line');

      final lyrics = await LocalLyricsFinder.findSidecarLrc(
        trackId: 'tr_local',
        localPath: audioFile.path,
      );

      expect(lyrics, isNotNull);
      expect(lyrics!.isSynced, isTrue);
      expect(lyrics.lines.first.text, 'Local sidecar line');
    });

    test('LyricsRepository checks local sidecar first before external network', () async {
      final tempDir = Directory.systemTemp.createTempSync('argon_repo_test_');
      addTearDown(() => tempDir.deleteSync(recursive: true));

      final audioFile = File('${tempDir.path}${Platform.pathSeparator}track.wav');
      audioFile.writeAsStringSync('dummy audio');

      final lrcFile = File('${tempDir.path}${Platform.pathSeparator}track.lrc');
      lrcFile.writeAsStringSync('[00:02.50] Sidecar priority lyric');

      final repo = LyricsRepository();
      final track = Track(
        id: 'local_1',
        title: 'Priority Song',
        artistName: 'Local Artist',
        albumName: 'Local Album',
        durationMs: 180000,
        sourceProviderId: 'local',
        localPath: audioFile.path,
      );

      final result = await repo.getLyricsForTrack(track);
      expect(result.isSynced, isTrue);
      expect(result.lines.first.text, 'Sidecar priority lyric');
      expect(result.source, contains('Local Sidecar'));
    });
  });
}
