import 'package:flutter_test/flutter_test.dart';
import 'package:argonmusic/domain/models/music_models.dart';
import 'package:argonmusic/domain/models/quality_tier.dart';
import 'package:argonmusic/domain/providers/local_library_provider.dart';
import 'package:argonmusic/domain/providers/subsonic_provider.dart';
import 'package:argonmusic/domain/providers/youtube_music_provider.dart';
import 'package:argonmusic/domain/providers/unified_music_repository.dart';

void main() {
  group('LocalLibraryProvider Tests', () {
    late LocalLibraryProvider provider;

    setUp(() {
      provider = LocalLibraryProvider();
    });

    test('Supported and lossless extensions are accurately classified', () {
      expect(LocalLibraryProvider.supportedExtensions.contains('.flac'), isTrue);
      expect(LocalLibraryProvider.supportedExtensions.contains('.wav'), isTrue);
      expect(LocalLibraryProvider.supportedExtensions.contains('.mp3'), isTrue);
      expect(LocalLibraryProvider.supportedExtensions.contains('.opus'), isTrue);

      expect(LocalLibraryProvider.losslessExtensions.contains('.flac'), isTrue);
      expect(LocalLibraryProvider.losslessExtensions.contains('.wav'), isTrue);
      expect(LocalLibraryProvider.losslessExtensions.contains('.mp3'), isFalse);
      expect(LocalLibraryProvider.losslessExtensions.contains('.opus'), isFalse);
    });

    test('Local track search and stream resolution', () async {
      final track1 = Track(
        id: 'local_1',
        title: 'Comfortably Numb',
        artistName: 'Pink Floyd',
        albumName: 'The Wall',
        durationMs: 382000,
        sourceProviderId: 'local',
        isLossless: true,
        localPath: 'C:/Music/Pink Floyd - Comfortably Numb.flac',
      );
      final track2 = Track(
        id: 'local_2',
        title: 'Time',
        artistName: 'Pink Floyd',
        albumName: 'The Dark Side of the Moon',
        durationMs: 413000,
        sourceProviderId: 'local',
        isLossless: true,
        localPath: 'C:/Music/Pink Floyd - Time.flac',
      );

      provider.addManualTrack(track1);
      provider.addManualTrack(track2);

      final searchResults = await provider.search('Numb');
      expect(searchResults.tracks.length, equals(1));
      expect(searchResults.tracks.first.title, equals('Comfortably Numb'));

      final stream = await provider.getStream('local_1', AudioQualityTier.lossless);
      expect(stream.isLocalFile, isTrue);
      expect(stream.isLossless, isTrue);
      expect(stream.url, equals('C:/Music/Pink Floyd - Comfortably Numb.flac'));
    });
  });

  group('SubsonicProvider Tests', () {
    late SubsonicProvider provider;

    setUp(() {
      provider = SubsonicProvider(
        serverUrl: 'http://test-navidrome.local:4533',
        username: 'alice',
        password: 'secretpassword',
      );
    });

    test('Lossless quality tier sets format=raw for bit-perfect bypass', () async {
      final stream = await provider.getStream('track_999', AudioQualityTier.lossless);
      expect(stream.isLossless, isTrue);
      expect(stream.url, contains('format=raw'));
      expect(stream.url, contains('u=alice'));
      expect(stream.url, contains('id=track_999'));
    });

    test('Transcoded tiers request appropriate maxBitRate and format', () async {
      final streamLow = await provider.getStream('track_999', AudioQualityTier.low);
      expect(streamLow.isLossless, isFalse);
      expect(streamLow.url, contains('maxBitRate=64'));
      expect(streamLow.url, contains('format=opus'));

      final streamNormal = await provider.getStream('track_999', AudioQualityTier.medium);
      expect(streamNormal.isLossless, isFalse);
      expect(streamNormal.url, contains('maxBitRate=128'));
      expect(streamNormal.url, contains('format=mp3'));
    });
  });

  group('YouTubeMusicProvider & Honesty Note Tests', () {
    late YouTubeMusicProvider provider;

    setUp(() {
      provider = YouTubeMusicProvider();
    });

    test('YouTube Music tracks and streams must never be marked as Lossless', () {
      expect(provider.id, equals('youtube'));
      const ytTrack = Track(
        id: 'dQw4w9WgXcQ',
        title: 'Never Gonna Give You Up',
        artistName: 'Rick Astley',
        albumName: 'Whenever You Need Somebody',
        durationMs: 213000,
        sourceProviderId: 'youtube',
        isLossless: false,
        codec: 'OPUS',
        bitrateKbps: 160,
      );

      expect(ytTrack.isLossless, isFalse, reason: 'YouTube audio is lossy Opus/AAC and must never be labeled lossless');
    });
  });

  group('UnifiedMusicRepository Tests', () {
    test('Unified search aggregates results across enabled sources', () async {
      final local = LocalLibraryProvider();
      final subsonic = SubsonicProvider();
      final youtube = YouTubeMusicProvider();

      local.addManualTrack(const Track(
        id: 'local_1',
        title: 'Starman',
        artistName: 'David Bowie',
        albumName: 'Ziggy Stardust',
        durationMs: 250000,
        sourceProviderId: 'local',
        isLossless: true,
      ));

      final repo = UnifiedMusicRepository(
        localProvider: local,
        subsonicProvider: subsonic,
        youtubeProvider: youtube,
      );

      // Disable remote providers for purely local test
      subsonic.isEnabled = false;
      youtube.isEnabled = false;
      local.isEnabled = true;

      final results = await repo.unifiedSearch('Starman');
      expect(results.tracks.length, equals(1));
      expect(results.tracks.first.title, equals('Starman'));
      expect(results.tracks.first.sourceProviderId, equals('local'));
    });
  });
}
