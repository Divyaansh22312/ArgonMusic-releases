import 'package:flutter_test/flutter_test.dart';
import 'package:argonmusic/domain/models/music_models.dart';
import 'package:argonmusic/domain/services/track_matcher.dart';

void main() {
  group('TrackMatcher Tests (Argon Engine Parity)', () {
    test('Cleans packaging tags without affecting core title', () {
      expect(
        TrackMatcher.cleanTitle('Starboy (Official Music Video) ft. Daft Punk'),
        equals('starboy'),
      );
      expect(
        TrackMatcher.cleanTitle('Blinding Lights [Official Audio]'),
        equals('blinding lights'),
      );
      expect(
        TrackMatcher.cleanTitle('Hotel California (Remastered 2013)'),
        equals('hotel california'),
      );
      expect(
        TrackMatcher.cleanTitle('Paniyon Sa (From "Satyamev Jayate")'),
        equals('paniyon sa'),
      );
      expect(
        TrackMatcher.cleanTitle('Kesariya [4K Video] (Lyrics)'),
        equals('kesariya'),
      );
    });

    test('Preserves version markers such as Live and Acoustic', () {
      expect(TrackMatcher.extractVersions('Hotel California (Live)'), contains('live'));
      expect(TrackMatcher.extractVersions('Layla (Acoustic)'), contains('acoustic'));
      expect(TrackMatcher.extractVersions('Levitating (Remix)'), contains('remix'));
      expect(TrackMatcher.extractVersions('Starboy'), isEmpty);
    });

    test('Rejects version mismatch (e.g. Live track replacing Studio track)', () {
      final studio = Track(
        id: '1',
        title: 'Hotel California',
        artistName: 'Eagles',
        albumName: 'Hotel California',
        durationMs: 390000,
        sourceProviderId: 'youtube',
      );
      final live = Track(
        id: '2',
        title: 'Hotel California (Live at The Forum)',
        artistName: 'Eagles',
        albumName: 'Eagles Live',
        durationMs: 392000,
        isLossless: true,
        sourceProviderId: 'local',
      );

      expect(TrackMatcher.isMatch(studio, live), isFalse);
    });

    test('Rejects tracks outside duration threshold (4 seconds delta)', () {
      final target = Track(
        id: '1',
        title: 'Midnight City',
        artistName: 'M83',
        albumName: 'Hurry Up, We\'re Dreaming',
        durationMs: 243000,
        sourceProviderId: 'youtube',
      );
      final extended = Track(
        id: '2',
        title: 'Midnight City',
        artistName: 'M83',
        albumName: 'Midnight City (Remixes)',
        durationMs: 250000, // 7s delta (> 4s)
        isLossless: true,
        sourceProviderId: 'subsonic',
      );

      expect(TrackMatcher.isMatch(target, extended), isFalse);
    });

    test('Accepts genuine lossless match with slight duration difference (<= 4s)', () {
      final target = Track(
        id: '1',
        title: 'Blinding Lights [Official Video]',
        artistName: 'The Weeknd',
        albumName: 'After Hours',
        durationMs: 200000,
        sourceProviderId: 'youtube',
      );
      final flac = Track(
        id: '2',
        title: 'Blinding Lights',
        artistName: 'The Weeknd',
        albumName: 'After Hours',
        durationMs: 202000, // 2s delta (<= 4s)
        isLossless: true,
        sourceProviderId: 'subsonic',
      );

      expect(TrackMatcher.isMatch(target, flac), isTrue);
    });

    test('Selects best match prioritizing lossless format and closest duration', () {
      final target = Track(
        id: '1',
        title: 'Get Lucky (Official Audio) ft. Pharrell Williams',
        artistName: 'Daft Punk',
        albumName: 'Random Access Memories',
        durationMs: 248000,
        sourceProviderId: 'youtube',
      );

      final cand1 = Track(
        id: '2',
        title: 'Get Lucky',
        artistName: 'Daft Punk feat. Pharrell Williams',
        albumName: 'Random Access Memories',
        durationMs: 247000,
        isLossless: false,
        sourceProviderId: 'youtube',
      );

      final cand2 = Track(
        id: '3',
        title: 'Get Lucky',
        artistName: 'Daft Punk',
        albumName: 'Random Access Memories',
        durationMs: 248500,
        isLossless: true,
        sourceProviderId: 'local',
      );

      final best = TrackMatcher.selectBestMatch(target, [cand1, cand2]);
      expect(best, isNotNull);
      expect(best!.id, equals('3'));
      expect(best.isLossless, isTrue);
    });
  });
}
