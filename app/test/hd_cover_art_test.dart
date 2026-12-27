import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:argonmusic/core/settings/app_settings.dart';
import 'package:argonmusic/core/widgets/argon_artwork.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Part 3: HD Cover Art Pipeline Tests', () {
    test('3.1 Google User Content URLs are upgraded to master target sizes', () {
      const gUrl1 = 'https://lh3.googleusercontent.com/test_album=w120-h120-l90-rj';
      final upgraded1200 = ArtworkUtils.getHighResUrl(gUrl1, targetSize: 1200);
      expect(upgraded1200, equals('https://lh3.googleusercontent.com/test_album=w1200-h1200-l90-rj'));

      final upgraded600 = ArtworkUtils.getHighResUrl(gUrl1, targetSize: 600);
      expect(upgraded600, equals('https://lh3.googleusercontent.com/test_album=w600-h600-l90-rj'));

      final upgraded300 = ArtworkUtils.getHighResUrl(gUrl1, targetSize: 300);
      expect(upgraded300, equals('https://lh3.googleusercontent.com/test_album=w300-h300-l90-rj'));

      const gAvatar = 'https://yt3.ggpht.com/avatar=s176-c-k-c0x00ffffff-no-rj';
      final upgradedAvatar = ArtworkUtils.getHighResUrl(gAvatar, targetSize: 1200);
      expect(upgradedAvatar, contains('=w1200-h1200-l90-rj'));
    });

    test('3.1 YouTube ytimg URLs upgrade to maxresdefault and hqdefault with fallback chain', () {
      const ytUrl = 'https://i.ytimg.com/vi/dQw4w9WgXcQ/default.jpg';
      final hdResult = ArtworkUtils.getHighResUrl(ytUrl, targetSize: 1200);
      expect(hdResult, equals('https://i.ytimg.com/vi/dQw4w9WgXcQ/maxresdefault.jpg'));

      final rowResult = ArtworkUtils.getHighResUrl(ytUrl, targetSize: 300);
      expect(rowResult, equals('https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg'));

      final fallbackChain = ArtworkUtils.getFallbackUrlChain(hdResult);
      expect(fallbackChain, contains('https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg'));
      expect(fallbackChain, contains('https://i.ytimg.com/vi/dQw4w9WgXcQ/mqdefault.jpg'));
    });

    test('3.1 Dimension tokens on other hosts are upgraded to target resolution', () {
      const scdnUrl = 'https://i.scdn.co/image/300x300/sample_cover';
      final upgraded = ArtworkUtils.getHighResUrl(scdnUrl, targetSize: 1200);
      expect(upgraded, equals('https://i.scdn.co/image/1200x1200/sample_cover'));
    });

    test('3.2 Bucketing logic enforces (256, 512, 768, 1200) based on display size and quality', () {
      expect(ArtworkUtils.decodeBuckets, equals([256, 512, 768, 1200]));

      // HD Quality: Snaps to exact buckets based on display * dpr
      // 100 logical * 2.0 dpr = 200 raw -> 256 bucket
      expect(ArtworkUtils.getBucketedDecodeSize(100, 2.0, coverQuality: 'HD'), equals(256));

      // 200 logical * 2.0 dpr = 400 raw -> 512 bucket
      expect(ArtworkUtils.getBucketedDecodeSize(200, 2.0, coverQuality: 'HD'), equals(512));

      // 360 logical * 2.0 dpr = 720 raw -> 768 bucket
      expect(ArtworkUtils.getBucketedDecodeSize(360, 2.0, coverQuality: 'HD'), equals(768));

      // 500 logical * 2.0 dpr = 1000 raw -> 1200 bucket
      expect(ArtworkUtils.getBucketedDecodeSize(500, 2.0, coverQuality: 'HD'), equals(1200));

      // Standard Quality: Clamped to 512 max
      expect(ArtworkUtils.getBucketedDecodeSize(500, 2.0, coverQuality: 'Standard'), equals(512));
      expect(ArtworkUtils.getBucketedDecodeSize(100, 2.0, coverQuality: 'Standard'), equals(256));

      // Data saver: Clamped to 256 max
      expect(ArtworkUtils.getBucketedDecodeSize(500, 2.0, coverQuality: 'Data saver'), equals(256));
      expect(ArtworkUtils.getBucketedDecodeSize(100, 2.0, coverQuality: 'Data saver'), equals(256));
    });

    test('3.3 AppSettings Cover Quality Setting is configurable and serializable', () {
      AppSettings.enablePersistenceTimer = false;
      final settings = AppSettings();

      settings.setCoverQuality('Standard');
      expect(settings.coverQuality, equals('Standard'));

      settings.setCoverQuality('Data saver');
      expect(settings.coverQuality, equals('Data saver'));

      settings.setCoverQuality('HD');
      expect(settings.coverQuality, equals('HD'));

      final jsonStr = settings.exportSettingsJson();
      final map = jsonDecode(jsonStr) as Map<String, dynamic>;
      expect(map['coverQuality'], equals('HD'));

      map['coverQuality'] = 'Data saver';
      settings.fromJson(map);
      expect(settings.coverQuality, equals('Data saver'));

      // Clean up
      settings.setCoverQuality('HD');
    });

    testWidgets('3.4 ArgonArtworkImage renders with FilterQuality.high and fallback icon on empty url', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: ArgonArtworkImage(
              url: null,
              width: 180,
              height: 180,
              filterQuality: FilterQuality.high,
              fallbackIcon: Icons.album_rounded,
            ),
          ),
        ),
      );

      expect(find.byIcon(Icons.album_rounded), findsOneWidget);

      final imageWidget = tester.widget<ArgonArtworkImage>(find.byType(ArgonArtworkImage));
      expect(imageWidget.filterQuality, equals(FilterQuality.high));
    });
  });
}
