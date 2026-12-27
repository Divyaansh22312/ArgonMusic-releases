import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:argonmusic/core/services/performance_manager.dart';
import 'package:argonmusic/core/theme/argon_theme.dart';
import 'package:argonmusic/domain/models/music_models.dart';
import 'package:argonmusic/domain/services/track_matcher.dart';
import 'package:argonmusic/presentation/controllers/player_controller.dart';
import 'package:argonmusic/presentation/shell/right_panel.dart';
import 'package:argonmusic/src/rust/signal_path.dart';

void main() {
  group('v3.9.26 PC Fixes, Mashup Guard & Memory Optimization Tests', () {
    test('1. TrackMatcher.isDerivativeOrMashup blocks mashups/remixes/DJ uploads from studio swaps', () {
      const mashup = Track(
        id: 'yt_mash_1',
        title: 'Billie Eilish & Wham! - BIRDS OF A FEATHER x Last Christmas',
        artistName: 'DJ Mashup',
        albumName: '',
        durationMs: 215000,
        sourceProviderId: 'youtube',
      );
      expect(TrackMatcher.isDerivativeOrMashup(mashup), isTrue);

      const studioOriginal = Track(
        id: 'mono_1',
        title: 'BIRDS OF A FEATHER',
        artistName: 'Billie Eilish',
        albumName: 'HIT ME HARD AND SOFT',
        durationMs: 210000,
        sourceProviderId: 'lossless_module',
        isLossless: true,
      );
      expect(TrackMatcher.isDerivativeOrMashup(studioOriginal), isFalse);
      expect(TrackMatcher.isMatch(mashup, studioOriginal), isFalse);

      const slowed = Track(
        id: 'yt_slow_1',
        title: 'Blinding Lights (Slowed + Reverb)',
        artistName: 'NightVibes',
        albumName: '',
        durationMs: 230000,
        sourceProviderId: 'youtube',
      );
      expect(TrackMatcher.isDerivativeOrMashup(slowed), isTrue);
    });

    testWidgets('2. ArgonRightPanel hides Audio Processing Active / Opus Signal Path banner on PC', (tester) async {
      final controller = PlayerController();
      addTearDown(controller.dispose);

      const track = Track(
        id: 'pc_rp_1',
        title: 'Billie Eilish & Wham! - BIRDS OF A FEATHER',
        artistName: 'DJ Mashup',
        albumName: '',
        durationMs: 210000,
        sourceProviderId: 'youtube',
        codec: 'OPUS',
      );
      controller.setPlaybackStateForTesting(
        track: track,
        playbackState: 'playing',
        signalPath: const SignalPathInfo(
          sourceTitle: 'Billie Eilish & Wham! - BIRDS OF A FEATHER',
          sourceFormat: 'Standard Encoded',
          sourceCodec: 'OPUS',
          sourceContainer: 'WebM',
          sourceSampleRate: 48000,
          sourceBitDepth: 16,
          sourceChannels: 2,
          sourceBitrateKbps: 160,
          isLossless: false,
          decoderName: 'Symphonia',
          processingStages: ['32-bit Float Internal Precision'],
          outputDevice: 'Speakers',
          outputSampleRate: 48000,
          outputBitDepth: 32,
          isBitPerfect: false,
          isExclusiveMode: false,
          statusNote: 'Source (Opus) decoded to 32-bit float; stream processed',
        ),
      );

      await tester.binding.setSurfaceSize(const Size(360, 820));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        ArgonTheme(
          theme: ArgonThemeData.dark(),
          child: MaterialApp(
            home: Scaffold(
              body: ArgonRightPanel(
                controller: controller,
                onOpenSignalPath: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Audio Processing Active'), findsNothing);
      expect(find.textContaining('Source (Opus) decoded'), findsNothing);
      expect(find.text('Next in Queue (0)'), findsOneWidget);
    });

    test('3. AppPerformanceManager enforces lean active image cache budget under ceiling', () {
      TestWidgetsFlutterBinding.ensureInitialized();
      AppPerformanceManager.configurePerformanceLimits();
      final cache = PaintingBinding.instance.imageCache;
      expect(cache.maximumSizeBytes, lessThanOrEqualTo(AppPerformanceManager.maxImageCacheBytes));
      expect(cache.maximumSizeBytes, lessThanOrEqualTo(12 * 1024 * 1024));
      expect(cache.maximumSize, lessThanOrEqualTo(AppPerformanceManager.maxImageCount));
      expect(cache.maximumSize, lessThanOrEqualTo(36));
    });
  });
}
