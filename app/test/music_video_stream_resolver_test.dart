import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:argonmusic/domain/video/video_stream_resolver.dart';

class _AllowAllHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    return super.createHttpClient(context)
      ..badCertificateCallback = (cert, host, port) => true;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = _AllowAllHttpOverrides();

  group('Music Video Stream Resolver Tests', () {
    final resolver = VideoStreamResolver();

    test('1. Resolves direct YouTube video stream to valid H.264 MP4 or HLS', () async {
      final res = await resolver.resolveVideoStream(
        'dQw4w9WgXcQ',
        strictOfficialMatch: false,
        minHeight: 360,
        preferHls: false,
      );
      expect(res, isNotNull);
      expect(res!.url, isNotEmpty);
      expect(res.width, greaterThan(0));
      expect(res.height, greaterThan(0));
    });

    test('2. Caches stream resolution by videoId and quality preference', () async {
      final res1 = await resolver.resolveVideoStream(
        'dQw4w9WgXcQ',
        qualityPreference: '720p',
        strictOfficialMatch: false,
        minHeight: 360,
        preferHls: false,
      );
      final res2 = await resolver.resolveVideoStream(
        'dQw4w9WgXcQ',
        qualityPreference: '720p',
        strictOfficialMatch: false,
        minHeight: 360,
        preferHls: false,
      );
      expect(identical(res1, res2), isTrue);
    });

    test('3. Searches and resolves video when non-standard track ID is provided', () async {
      final res = await resolver.resolveVideoStream(
        'local_custom_track_123',
        title: 'Never Gonna Give You Up',
        artist: 'Rick Astley',
        strictOfficialMatch: false,
        minHeight: 360,
        preferHls: false,
      );
      expect(res, isNotNull);
      expect(res!.url, isNotEmpty);
    });

    test('4. scoreOfficialVideoCandidate rejects covers, reactions, fan edits', () {
      // Cover video — should be rejected (returns null)
      expect(
        VideoStreamResolver.scoreOfficialVideoCandidate(
          videoTitle: 'Never Gonna Give You Up COVER by Fan',
          channelName: 'SomeFanChannel',
          trackTitle: 'Never Gonna Give You Up',
          trackArtist: 'Rick Astley',
          isVerifiedArtistOrOfficial: false,
        ),
        isNull,
      );

      // Reaction video — should be rejected (returns null)
      expect(
        VideoStreamResolver.scoreOfficialVideoCandidate(
          videoTitle: 'REACTING TO Rick Astley Never Gonna Give You Up',
          channelName: 'ReactionsTV',
          trackTitle: 'Never Gonna Give You Up',
          trackArtist: 'Rick Astley',
          isVerifiedArtistOrOfficial: false,
        ),
        isNull,
      );
    });

    test('5. scoreOfficialVideoCandidate accepts official music video on verified channel', () {
      final score = VideoStreamResolver.scoreOfficialVideoCandidate(
        videoTitle: 'Rick Astley - Never Gonna Give You Up (Official Music Video)',
        channelName: 'Rick Astley',
        trackTitle: 'Never Gonna Give You Up',
        trackArtist: 'Rick Astley',
        isVerifiedArtistOrOfficial: true,
      );
      expect(score, isNotNull);
      expect(score!, greaterThanOrEqualTo(90));
    });

    test('6. scoreOfficialVideoCandidate accepts official lyric video', () {
      final score = VideoStreamResolver.scoreOfficialVideoCandidate(
        videoTitle: 'Rick Astley - Never Gonna Give You Up (Official Lyric Video)',
        channelName: 'Rick Astley',
        trackTitle: 'Never Gonna Give You Up',
        trackArtist: 'Rick Astley',
        isVerifiedArtistOrOfficial: true,
      );
      expect(score, isNotNull);
      expect(score!, greaterThanOrEqualTo(60));
    });

    test('7. Official match search returns null for obscure song with no MV', () async {
      final res = await resolver.resolveVideoStream(
        'nonexistent_id_xyz',
        title: 'Zxywqpqrst Nonexistent Song Title XYZ',
        artist: 'Completely Unknown Artist ABCDE',
        strictOfficialMatch: true,
        preferHls: true,
        trackDurationMs: 200000,
      );
      // Should be null because no official MV can match
      expect(res, isNull);
    });

    test('8. Official HD HLS match resolves >=720p stream for Blinding Lights', () async {
      final res = await resolver.resolveVideoStream(
        '4NRXx6U8ABQ',
        title: 'Blinding Lights',
        artist: 'The Weeknd',
        trackDurationMs: 200000,
        strictOfficialMatch: true,
        minHeight: 720,
        preferHls: true,
      );
      expect(res, isNotNull);
      expect(res!.height, greaterThanOrEqualTo(720));
      expect(res.hasAudio, isTrue);
    });

    test('9. scoreOfficialVideoCandidate accepts label Full Video and rejects official audio', () {
      expect(
        VideoStreamResolver.scoreOfficialVideoCandidate(
          videoTitle: 'Kesariya (Full Video) | Arijit Singh',
          channelName: 'Sony Music India',
          trackTitle: 'Kesariya',
          trackArtist: 'Arijit Singh',
          isVerifiedArtistOrOfficial: true,
        ),
        isNotNull,
      );
      expect(
        VideoStreamResolver.scoreOfficialVideoCandidate(
          videoTitle: 'The Weeknd - Blinding Lights (Official Audio)',
          channelName: 'The Weeknd',
          trackTitle: 'Blinding Lights',
          trackArtist: 'The Weeknd',
          isVerifiedArtistOrOfficial: true,
        ),
        isNull,
      );
    });
  });
}
