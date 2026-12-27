import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:argonmusic/core/settings/app_settings.dart';
import 'package:argonmusic/core/utils/audio_quality_formatter.dart';
import 'package:argonmusic/core/widgets/lossless_badge.dart';
import 'package:argonmusic/domain/models/music_models.dart';
import 'package:argonmusic/domain/providers/lossless_module_service.dart';
import 'package:argonmusic/presentation/tv/tv_focus_widgets.dart';
import 'package:argonmusic/presentation/widgets/player/argon_now_playing_styles.dart';

void main() {
  group('v3.9.28 features', () {
    test('TvMetrics scales comfortably for 960x540, 1080p, and 4K', () {
      final compact = TvMetrics.fromSize(const Size(960, 540));
      expect(compact.bodyFontSize, lessThanOrEqualTo(14));
      expect(compact.cardHeight, lessThanOrEqualTo(180));
      expect(compact.railWidth, lessThanOrEqualTo(170));

      final hd = TvMetrics.fromSize(const Size(1920, 1080));
      expect(hd.bodyFontSize, lessThanOrEqualTo(16));
      expect(hd.cardHeight, lessThanOrEqualTo(210));

      final uhd = TvMetrics.fromSize(const Size(3840, 2160));
      expect(uhd.bodyFontSize, lessThanOrEqualTo(20));
      expect(uhd.scale, greaterThan(1.0));
    });

    test('LosslessModuleService includes data.kouzu.in Muzo Data and resolves FLAC', () async {
      final service = LosslessModuleService.instance;
      expect(
        service.modules.any((m) => m.baseUrl == 'https://data.kouzu.in' && m.enabled),
        isTrue,
      );

      final mockClient = MockClient((req) async {
        if (req.url.host == 'data.kouzu.in' && req.url.path == '/api/v1/stream/lossless') {
          return http.Response(
            jsonEncode({
              'id': 'dQw4w9WgXcQ',
              'format': 'flac',
              'quality': 'lossless_24bit',
              'url': 'https://broken-sunset-356a.veltrix620.workers.dev/muzo/cdn/flac/lossless/dQw4w9WgXcQ',
            }),
            200,
          );
        }
        return http.Response('{}', 404);
      });
      service.setHttpClientForTesting(mockClient);

      const track = Track(
        id: 'dQw4w9WgXcQ',
        title: 'Never Gonna Give You Up',
        artistName: 'Rick Astley',
        albumName: 'Whenever You Need Somebody',
        durationMs: 213000,
        sourceProviderId: 'youtube_music',
      );
      service.invalidateCacheForTrack(track);

      final stream = await service.resolveLosslessStream(track);
      expect(stream, isNotNull);
      expect(stream!.isLossless, isTrue);
      expect(stream.codec, 'flac');
      expect(service.isTrackUsingLosslessModule(track), isTrue);

      final label = AudioQualityFormatter.formatQualityLabel(sp: null, track: track);
      expect(label, contains('Lossless'));

      final state = LosslessIndicatorState.resolve(track: track);
      expect(state.isLossless, isTrue);
      expect(state.isFromLosslessModule, isTrue);
      expect(state.detailedLabel, contains('Muzo Data'));
    });

    test('AppSettings persists Argon nowPlayingStyle', () {
      final settings = AppSettings();
      settings.setNowPlayingStyle('vinyl');
      expect(settings.nowPlayingStyle, 'vinyl');
      settings.setNowPlayingStyle('video_lyrics');
      expect(settings.nowPlayingStyle, 'video_lyrics');
      settings.setNowPlayingStyle('invalid_mode');
      expect(settings.nowPlayingStyle, 'standard');
    });

    testWidgets('ArgonVinylDisc and showArgonStylePicker render cleanly', (tester) async {
      String selected = 'standard';
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => GestureDetector(
                onDoubleTap: () => showArgonStylePicker(
                  context,
                  currentStyleId: selected,
                  onSelect: (s) => selected = s,
                ),
                child: const Center(
                  child: ArgonVinylDisc(
                    coverUrl: null,
                    isPlaying: false,
                    size: 200,
                    accentColor: Colors.amber,
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      expect(find.byType(ArgonVinylDisc), findsOneWidget);
      final center = tester.getCenter(find.byType(ArgonVinylDisc));
      await tester.tapAt(center);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tapAt(center);
      await tester.pumpAndSettle();

      expect(find.text('Now Playing Style'), findsOneWidget);
      expect(find.text('Vinyl Mode'), findsOneWidget);
      expect(find.text('Video + Lyrics'), findsOneWidget);

      await tester.tap(find.text('Video + Lyrics'));
      await tester.pumpAndSettle();
      expect(selected, 'video_lyrics');
    });
  });
}
