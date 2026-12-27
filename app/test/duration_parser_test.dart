import 'package:flutter_test/flutter_test.dart';
import 'package:argonmusic/domain/models/music_models.dart';

void main() {
  group('DurationParser Tests (PATCH_BUGS Part 2)', () {
    test('parses mm:ss and m:ss strings correctly', () {
      // Required by PATCH_BUGS: "3:25", "0:45"
      expect(DurationParser.parse("3:25"), equals(205000)); // 3*60 + 25 = 205s = 205000ms
      expect(DurationParser.parse("0:45"), equals(45000));  // 45s = 45000ms
      expect(DurationParser.parse("03:25"), equals(205000));
      expect(DurationParser.parse("12:00"), equals(720000));
    });

    test('parses h:mm:ss strings correctly', () {
      // Required by PATCH_BUGS: "1:02:10"
      expect(DurationParser.parse("1:02:10"), equals(3730000)); // (3600 + 120 + 10)*1000 = 3730000ms
      expect(DurationParser.parse("01:02:10"), equals(3730000));
      expect(DurationParser.parse("2:15:30"), equals(8130000));
    });

    test('parses bullet / shelf prefixed strings correctly', () {
      expect(DurationParser.parse("• 3:25"), equals(205000));
      expect(DurationParser.parse("Song • 3:25"), equals(205000));
      expect(DurationParser.parse("Artist • Album • 0:45"), equals(45000));
    });

    test('parses integer milliseconds and seconds (approxDurationMs & lengthSeconds)', () {
      // Stream metadata approxDurationMs: "205000"
      expect(DurationParser.parse("205000"), equals(205000));
      expect(DurationParser.parse(205000), equals(205000));

      // Stream metadata lengthSeconds: "205" or 205
      expect(DurationParser.parse("205"), equals(205000));
      expect(DurationParser.parse(205), equals(205000));
    });

    test('handles missing, null, empty and live stream values', () {
      // Required by PATCH_BUGS: missing and live values
      expect(DurationParser.parse(null), equals(0));
      expect(DurationParser.parse(""), equals(0));
      expect(DurationParser.parse("   "), equals(0));
      expect(DurationParser.parse("LIVE"), equals(0));
      expect(DurationParser.parse("Live"), equals(0));
      expect(DurationParser.parse("live"), equals(0));
      expect(DurationParser.parse("LIVE STREAM"), equals(0));
      expect(DurationParser.parse("3 years ago"), equals(0));
      expect(DurationParser.parse("1.2M views"), equals(0));
    });

    test('formats duration correctly', () {
      expect(DurationParser.format(0), equals("0:00"));
      expect(DurationParser.format(-100), equals("0:00"));
      expect(DurationParser.format(45000), equals("0:45"));
      expect(DurationParser.format(205000), equals("3:25"));
      expect(DurationParser.format(3730000), equals("1:02:10"));
    });

    test('Track model integration', () {
      final t1 = Track(
        id: 'test_1',
        title: 'Song',
        artistName: 'Artist',
        albumName: 'Album',
        durationMs: DurationParser.parse("3:25"),
        sourceProviderId: 'youtube',
      );
      expect(t1.durationMs, equals(205000));
      expect(t1.formattedDuration, equals("3:25"));

      final t2 = t1.copyWith(durationMs: DurationParser.parse("1:02:10"));
      expect(t2.durationMs, equals(3730000));
      expect(t2.formattedDuration, equals("1:02:10"));
    });

    test('PlaybackContext identifies artist separators and context labels', () {
      expect(PlaybackContext.isSeparator("&"), isTrue);
      expect(PlaybackContext.isSeparator(" , "), isTrue);
      expect(PlaybackContext.isSeparator("•"), isTrue);
      expect(PlaybackContext.isSeparator("-"), isTrue);
      expect(PlaybackContext.isSeparator("Streaming"), isTrue);
      expect(PlaybackContext.isSeparator("Discovery"), isFalse);

      const ctxAlbum = PlaybackContext(type: PlaybackContextType.album, title: "Discovery");
      expect(ctxAlbum.typeLabel, equals("PLAYING FROM ALBUM"));

      const ctxRadio = PlaybackContext(type: PlaybackContextType.radio, title: "Coldplay Radio");
      expect(ctxRadio.typeLabel, equals("PLAYING FROM RADIO"));
    });
  });
}
