import 'package:flutter_test/flutter_test.dart';
import 'package:argonmusic/domain/models/music_models.dart';

void main() {
  group('Playing From Label & Fullscreen Header Tests (PATCH_BUGS Part 2 Item 5)', () {
    test('PlaybackContext identifies artist separators and punctuation', () {
      expect(PlaybackContext.isSeparator('&'), isTrue);
      expect(PlaybackContext.isSeparator(' & '), isTrue);
      expect(PlaybackContext.isSeparator(','), isTrue);
      expect(PlaybackContext.isSeparator('•'), isTrue);
      expect(PlaybackContext.isSeparator('·'), isTrue);
      expect(PlaybackContext.isSeparator('|'), isTrue);
      expect(PlaybackContext.isSeparator('/'), isTrue);
      expect(PlaybackContext.isSeparator('-'), isTrue);
      expect(PlaybackContext.isSeparator('–'), isTrue);
      expect(PlaybackContext.isSeparator('—'), isTrue);
      expect(PlaybackContext.isSeparator('+'), isTrue);
      expect(PlaybackContext.isSeparator('Streaming'), isTrue);
      expect(PlaybackContext.isSeparator(''), isTrue);
      expect(PlaybackContext.isSeparator('   '), isTrue);

      expect(PlaybackContext.isSeparator('Aashiqui 2'), isFalse);
      expect(PlaybackContext.isSeparator('Rockstar'), isFalse);
    });

    test('PlaybackContext.typeLabel maps correctly to header strings', () {
      expect(
        const PlaybackContext(type: PlaybackContextType.album, title: 'Rockstar').typeLabel,
        equals('PLAYING FROM ALBUM'),
      );
      expect(
        const PlaybackContext(type: PlaybackContextType.playlist, title: 'Top Hits').typeLabel,
        equals('PLAYING FROM PLAYLIST'),
      );
      expect(
        const PlaybackContext(type: PlaybackContextType.artist, title: 'Arijit Singh').typeLabel,
        equals('PLAYING FROM ARTIST'),
      );
      expect(
        const PlaybackContext(type: PlaybackContextType.search, title: 'Sonu Nigam').typeLabel,
        equals('PLAYING FROM SEARCH'),
      );
      expect(
        const PlaybackContext(type: PlaybackContextType.radio, title: 'Atif Aslam Radio').typeLabel,
        equals('PLAYING FROM RADIO'),
      );
      expect(
        const PlaybackContext(type: PlaybackContextType.downloads, title: 'Downloads').typeLabel,
        equals('PLAYING FROM DOWNLOADS'),
      );
    });

    test('Context resolution never displays separator or "&"', () {
      String resolveContextTitle({
        required PlaybackContext context,
        required Track? currentTrack,
      }) {
        if (context.title.isNotEmpty && !PlaybackContext.isSeparator(context.title)) {
          return context.title;
        }
        if (currentTrack != null) {
          if (currentTrack.albumName.isNotEmpty && !PlaybackContext.isSeparator(currentTrack.albumName)) {
            return currentTrack.albumName;
          }
          if (currentTrack.artistName.isNotEmpty && !PlaybackContext.isSeparator(currentTrack.artistName)) {
            return '${currentTrack.artistName} Radio';
          }
        }
        return 'Argon Studio Player';
      }

      // Case 1: When context title is an artist separator '&'
      final title1 = resolveContextTitle(
        context: const PlaybackContext(type: PlaybackContextType.search, title: '&'),
        currentTrack: Track(
          id: '1',
          title: 'Woh Lamhe',
          artistName: 'Atif Aslam',
          albumName: '&', // Corrupted album
          durationMs: 240000,
          sourceProviderId: 'youtube',
        ),
      );
      expect(title1, equals('Atif Aslam Radio'));
      expect(title1, isNot(equals('&')));

      // Case 2: When track album is valid
      final title2 = resolveContextTitle(
        context: const PlaybackContext(type: PlaybackContextType.album, title: 'Zeher'),
        currentTrack: Track(
          id: '1',
          title: 'Woh Lamhe',
          artistName: 'Atif Aslam',
          albumName: 'Zeher',
          durationMs: 240000,
          sourceProviderId: 'youtube',
        ),
      );
      expect(title2, equals('Zeher'));

      // Case 3: When album is 'Streaming'
      final title3 = resolveContextTitle(
        context: const PlaybackContext(type: PlaybackContextType.radio, title: ''),
        currentTrack: Track(
          id: '1',
          title: 'Woh Lamhe',
          artistName: 'Atif Aslam',
          albumName: 'Streaming',
          durationMs: 240000,
          sourceProviderId: 'youtube',
        ),
      );
      expect(title3, equals('Atif Aslam Radio'));
      expect(title3, isNot(contains('Streaming')));
    });
  });
}
