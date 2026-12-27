import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:argonmusic/domain/models/music_models.dart';

void main() {
  group('Part 3 Recorded Fixtures Tests (PATCH_BUGS Part 3)', () {
    test('album_page.json fixture assertions: title, subtitle, year, durations, ids', () async {
      final file = File('test/fixtures/album_page.json');
      expect(file.existsSync(), isTrue, reason: 'album_page.json fixture must exist');

      final jsonStr = await file.readAsString();
      final data = json.decode(jsonStr) as Map<String, dynamic>;

      // 1. Header assertions
      final tc = data['contents']?['twoColumnBrowseResultsRenderer'] as Map<String, dynamic>?;
      final tabs = tc?['tabs'] as List<dynamic>?;
      final secContents = tabs?[0]?['tabRenderer']?['content']?['sectionListRenderer']?['contents'] as List<dynamic>?;
      final header = secContents?[0]?['musicResponsiveHeaderRenderer'] as Map<String, dynamic>?;

      expect(header, isNotNull);
      final title = header!['title']?['runs']?[0]?['text'] as String?;
      expect(title, equals('Arijit Singh (All Time Hits)'));
      expect(PlaybackContext.isSeparator(title ?? ''), isFalse);
      expect((title ?? '').toLowerCase(), isNot(equals('streaming')));

      final strapline = header['straplineTextOne']?['runs']?[0]?['text'] as String?;
      expect(strapline, equals('Arijit Singh'));

      final subtitleRuns = header['subtitle']?['runs'] as List<dynamic>?;
      String? year;
      for (final r in subtitleRuns ?? []) {
        final t = r['text'] as String? ?? '';
        if (RegExp(r'^\d{4}$').hasMatch(t)) {
          year = t;
        }
      }
      expect(year, equals('2023'));

      // 2. Track list assertions
      final secondary = tc?['secondaryContents']?['sectionListRenderer']?['contents'] as List<dynamic>?;
      final shelf = (secondary?[0]?['musicShelfRenderer'] ?? secondary?[0]?['musicPlaylistShelfRenderer']) as Map<String, dynamic>?;
      final items = shelf?['contents'] as List<dynamic>?;
      expect(items, isNotNull);
      expect(items!.length, greaterThanOrEqualTo(10));

      final firstTrack = items[0]?['musicResponsiveListItemRenderer'] as Map<String, dynamic>?;
      expect(firstTrack, isNotNull);

      final trackCols = firstTrack!['flexColumns'] as List<dynamic>?;
      final trackTitle = trackCols?[0]?['musicResponsiveListItemFlexColumnRenderer']?['text']?['runs']?[0]?['text'] as String?;
      expect(trackTitle, contains('Kesariya'));
      expect(trackTitle, isNot(equals('&')));

      final bylineRuns = trackCols?[1]?['musicResponsiveListItemFlexColumnRenderer']?['text']?['runs'] as List<dynamic>?;
      final artistParts = (bylineRuns ?? []).map((r) => r['text'] as String? ?? '').join('').trim();
      expect(artistParts, contains('Pritam'));
      expect(artistParts, contains('Arijit Singh'));
      expect(artistParts, contains('&'));

      // Duration parsing
      final durText = firstTrack['fixedColumns']?[0]?['musicResponsiveListItemFixedColumnRenderer']?['text']?[0]?['text'] ??
          firstTrack['fixedColumns']?[0]?['musicResponsiveListItemFixedColumnRenderer']?['text']?['runs']?[0]?['text'];
      final durMs = DurationParser.parse(durText);
      expect(durMs, equals(269000));
      expect(DurationParser.format(durMs), equals('4:29'));
    });

    test('artist_page.json fixture assertions: real avatar, sections, popular songs, fans also like', () async {
      final file = File('test/fixtures/artist_page.json');
      expect(file.existsSync(), isTrue, reason: 'artist_page.json fixture must exist');

      final jsonStr = await file.readAsString();
      final data = json.decode(jsonStr) as Map<String, dynamic>;

      // 1. Header assertions
      final header = (data['header']?['musicImmersiveHeaderRenderer'] ?? data['header']?['musicVisualHeaderRenderer']) as Map<String, dynamic>?;
      expect(header, isNotNull);

      final artistName = header!['title']?['runs']?[0]?['text'] as String?;
      expect(artistName, equals('Arijit Singh'));
      expect(PlaybackContext.isSeparator(artistName ?? ''), isFalse);

      final thumbs = header['thumbnail']?['musicThumbnailRenderer']?['thumbnail']?['thumbnails'] as List<dynamic>?;
      expect(thumbs, isNotNull);
      final avatarUrl = thumbs!.last['url'] as String?;
      expect(avatarUrl, startsWith('https://'));
      expect(avatarUrl, isNot(contains('vi/'))); // Must not be video thumbnail

      final bio = header['description']?['runs']?[0]?['text'] as String?;
      expect(bio, contains('Arijit Singh is an Indian singer'));

      // 2. Sections
      final singleCol = data['contents']?['singleColumnBrowseResultsRenderer']?['tabs']?[0]?['tabRenderer']?['content']?['sectionListRenderer']?['contents'] as List<dynamic>?;
      expect(singleCol, isNotNull);
      expect(singleCol!.length, greaterThanOrEqualTo(5));

      // Top songs
      final songsShelf = singleCol[0]?['musicShelfRenderer'] as Map<String, dynamic>?;
      expect(songsShelf, isNotNull);
      final songItems = songsShelf!['contents'] as List<dynamic>?;
      expect(songItems!.length, equals(5));

      final firstSong = songItems[0]?['musicResponsiveListItemRenderer'] as Map<String, dynamic>?;
      final songTitle = firstSong!['flexColumns']?[0]?['musicResponsiveListItemFlexColumnRenderer']?['text']?['runs']?[0]?['text'] as String?;
      expect(songTitle, contains('Tu Mil Jaaye'));
      expect(songTitle, isNot(equals('&')));

      final songId = firstSong['playlistItemData']?['videoId'] as String?;
      expect(songId, equals('XPDec1vxj6s'));

      // Albums carousel
      final albumsShelf = singleCol[1]?['musicCarouselShelfRenderer'] as Map<String, dynamic>?;
      expect(albumsShelf, isNotNull);
      final albumItems = albumsShelf!['contents'] as List<dynamic>?;
      expect(albumItems!.length, greaterThanOrEqualTo(5));

      final firstAlbum = albumItems[0]?['musicTwoRowItemRenderer'] as Map<String, dynamic>?;
      final albumTitle = firstAlbum!['title']?['runs']?[0]?['text'] as String?;
      expect(albumTitle, isNot(equals('&')));
      expect(albumTitle, isNotEmpty);
    });

    test('playlist_page.json fixture assertions: title, artists, album, duration, videoId (Part A)', () async {
      final file = File('test/fixtures/playlist_page.json');
      expect(file.existsSync(), isTrue, reason: 'playlist_page.json fixture must exist');

      final jsonStr = await file.readAsString();
      final data = json.decode(jsonStr) as Map<String, dynamic>;

      final tc = data['contents']?['twoColumnBrowseResultsRenderer'] as Map<String, dynamic>?;
      final sec = tc?['secondaryContents']?['sectionListRenderer']?['contents'] as List<dynamic>?;
      final shelf = (sec?[0]?['musicPlaylistShelfRenderer'] ?? sec?[0]?['musicShelfRenderer']) as Map<String, dynamic>?;
      final items = shelf?['contents'] as List<dynamic>?;

      expect(items, isNotNull);
      expect(items!.length, equals(20), reason: 'Playlist fixture contains 20 tracks');

      // Track 0
      final t0 = items[0]?['musicResponsiveListItemRenderer'] as Map<String, dynamic>?;
      expect(t0, isNotNull);

      // Title
      final t0Title = t0!['flexColumns']?[0]?['musicResponsiveListItemFlexColumnRenderer']?['text']?['runs']?[0]?['text'] as String?;
      expect(t0Title, equals('Thumkeshwari'));

      // Artists
      final bylineRuns = t0['flexColumns']?[1]?['musicResponsiveListItemFlexColumnRenderer']?['text']?['runs'] as List<dynamic>?;
      final artistList = (bylineRuns ?? [])
          .map((r) => (r['text'] as String? ?? '').trim())
          .where((t) => t.isNotEmpty && t != ',' && t != '&')
          .toList();
      expect(artistList, contains('Sachin-Jigar'));
      expect(artistList, contains('Rashmeet Kaur'));
      expect(artistList, contains('Ash King'));
      expect(artistList, contains('Divya Kumar'));

      // Album in flexColumns[2]
      final t0Album = t0['flexColumns']?[2]?['musicResponsiveListItemFlexColumnRenderer']?['text']?['runs']?[0]?['text'] as String?;
      expect(t0Album, equals('Bollywood Party Hits Essentials'));
      expect(t0Album, isNot(equals('-')));
      expect(t0Album, isNot(equals('Rashmeet Kaur')));

      final t0AlbumId = t0['flexColumns']?[2]?['musicResponsiveListItemFlexColumnRenderer']?['text']?['runs']?[0]?['navigationEndpoint']?['browseEndpoint']?['browseId'] as String?;
      expect(t0AlbumId, equals('MPREb_CWvsa3LxmeY'));

      // Duration in fixedColumns[0]
      final durText = t0['fixedColumns']?[0]?['musicResponsiveListItemFixedColumnRenderer']?['text']?['runs']?[0]?['text'] as String?;
      expect(durText, equals('2:44'));
      final durMs = DurationParser.parse(durText);
      expect(durMs, equals(164000));
      expect(DurationParser.format(durMs), equals('2:44'));

      // Video ID
      final vid0 = t0['playlistItemData']?['videoId'] as String?;
      expect(vid0, equals('EVO-MnWJt4s'));

      // Track 1
      final t1 = items[1]?['musicResponsiveListItemRenderer'] as Map<String, dynamic>?;
      expect(t1, isNotNull);
      final t1Title = t1!['flexColumns']?[0]?['musicResponsiveListItemFlexColumnRenderer']?['text']?['runs']?[0]?['text'] as String?;
      expect(t1Title, equals('First Class'));
      final t1Album = t1['flexColumns']?[2]?['musicResponsiveListItemFlexColumnRenderer']?['text']?['runs']?[0]?['text'] as String?;
      expect(t1Album, equals('Bollywood Party Hits Essentials'));
      expect(t1Album, isNot(equals('Arijit Singh')));
      final dur1Text = t1['fixedColumns']?[0]?['musicResponsiveListItemFixedColumnRenderer']?['text']?['runs']?[0]?['text'] as String?;
      expect(dur1Text, equals('4:37'));
    });
  });
}
