import 'package:flutter_test/flutter_test.dart';
import 'package:argonmusic/core/services/network_type_service.dart';
import 'package:argonmusic/core/settings/app_settings.dart';
import 'package:argonmusic/core/utils/audio_quality_formatter.dart';
import 'package:argonmusic/domain/models/music_models.dart';
import 'package:argonmusic/domain/models/quality_tier.dart';
import 'package:argonmusic/src/rust/signal_path.dart';

void main() {
  group('PATCH_BUGS_2 Part 1: Network Type & Tier Selection Logic Tests', () {
    late NetworkTypeService networkService;

    setUp(() {
      networkService = NetworkTypeService();
      networkService.mockNetworkTypeChecker = null;
    });

    test('1.1 Wi-Fi interface detection maps to NetworkType.wifi and unmetered broadband', () async {
      networkService.mockNetworkTypeChecker = () => NetworkType.wifi;
      final type = await networkService.detectNetworkType();

      expect(type, equals(NetworkType.wifi));
      expect(networkService.isWifiOrBroadband, isTrue);
    });

    test('1.2 Mobile data interface detection maps to NetworkType.cellular', () async {
      networkService.mockNetworkTypeChecker = () => NetworkType.cellular;
      final type = await networkService.detectNetworkType();

      expect(type, equals(NetworkType.cellular));
      expect(networkService.isWifiOrBroadband, isFalse);
    });

    test('1.3 Effective streaming quality: High/Lossless on Wi-Fi, user setting respected', () async {
      final settings = AppSettings();
      settings.setWiFiQuality(AudioQualityTier.high);
      settings.setCellularQuality(AudioQualityTier.medium);

      networkService.mockNetworkTypeChecker = () => NetworkType.wifi;
      final wifiTier = await networkService.getEffectiveStreamingQuality(settings: settings);
      expect(wifiTier, equals(AudioQualityTier.high));

      networkService.mockNetworkTypeChecker = () => NetworkType.cellular;
      final cellTier = await networkService.getEffectiveStreamingQuality(settings: settings);
      expect(cellTier, equals(AudioQualityTier.medium));
    });

    test('1.4 User setting always wins: Wi-Fi custom Ultra, Cellular custom High', () async {
      final settings = AppSettings();
      settings.setWiFiQuality(AudioQualityTier.ultra);
      settings.setCellularQuality(AudioQualityTier.high);

      networkService.mockNetworkTypeChecker = () => NetworkType.wifi;
      expect(await networkService.getEffectiveStreamingQuality(settings: settings), equals(AudioQualityTier.ultra));

      networkService.mockNetworkTypeChecker = () => NetworkType.cellular;
      expect(await networkService.getEffectiveStreamingQuality(settings: settings), equals(AudioQualityTier.high));
    });
  });

  group('PATCH_BUGS_2 Part 1: Quality Chip Honesty & Display Tests', () {
    test('1.5 Quality chip shows "-" before any track is loaded', () {
      final labelBottomBar = AudioQualityFormatter.formatQualityLabel(
        sp: null,
        track: null,
      );
      expect(labelBottomBar, equals("-"));

      final labelFullscreen = AudioQualityFormatter.formatQualityLabel(
        sp: null,
        track: null,
        useBulletSeparator: true,
      );
      expect(labelFullscreen, equals("-"));
    });

    test('1.6 Quality chip shows real Opus codec and bitrate while playing', () {
      const sp = SignalPathInfo(
        sourceTitle: "Online Stream",
        sourceFormat: "Standard Encoded",
        sourceCodec: "Opus",
        sourceContainer: "WebM",
        sourceSampleRate: 48000,
        sourceBitDepth: 16,
        sourceChannels: 2,
        sourceBitrateKbps: 160,
        isLossless: false,
        decoderName: "Symphonia v0.5 (Opus)",
        processingStages: ["32-bit Float Internal Precision"],
        outputDevice: "Default Audio Device",
        outputSampleRate: 48000,
        outputBitDepth: 32,
        isBitPerfect: false,
        isExclusiveMode: false,
        statusNote: "Lossy stream decoded to 32-bit float",
      );

      const track = Track(
        id: 'track_opus_1',
        title: 'Song',
        artistName: 'Artist',
        albumName: 'Album',
        durationMs: 240000,
        sourceProviderId: 'youtube',
        isLossless: false,
        codec: 'OPUS',
        bitrateKbps: 160,
      );

      final label = AudioQualityFormatter.formatQualityLabel(
        sp: sp,
        track: track,
      );
      expect(label, equals("OPUS 160k"));

      final fullscreenLabel = AudioQualityFormatter.formatQualityLabel(
        sp: sp,
        track: track,
        useBulletSeparator: true,
      );
      expect(fullscreenLabel, equals("OPUS • 160k"));
    });

    test('1.7 Quality chip shows real AAC codec and bitrate for AAC stream', () {
      const sp = SignalPathInfo(
        sourceTitle: "Online Stream",
        sourceFormat: "Standard Encoded",
        sourceCodec: "AAC",
        sourceContainer: "M4A",
        sourceSampleRate: 44100,
        sourceBitDepth: 16,
        sourceChannels: 2,
        sourceBitrateKbps: 130,
        isLossless: false,
        decoderName: "Symphonia v0.5 (AAC)",
        processingStages: ["Rubato High-Quality Resampler (44100 Hz → 48000 Hz)"],
        outputDevice: "Default Audio Device",
        outputSampleRate: 48000,
        outputBitDepth: 32,
        isBitPerfect: false,
        isExclusiveMode: false,
        statusNote: "Lossy stream decoded to 32-bit float",
      );

      const track = Track(
        id: 'track_aac_1',
        title: 'Song AAC',
        artistName: 'Artist',
        albumName: 'Album',
        durationMs: 240000,
        sourceProviderId: 'youtube',
        isLossless: false,
        codec: 'AAC',
        bitrateKbps: 130,
      );

      final label = AudioQualityFormatter.formatQualityLabel(
        sp: sp,
        track: track,
      );
      expect(label, equals("AAC 130k"));

      final fullscreenLabel = AudioQualityFormatter.formatQualityLabel(
        sp: sp,
        track: track,
        useBulletSeparator: true,
      );
      expect(fullscreenLabel, equals("AAC • 130k"));
    });

    test('1.8 Quality chip falls back to track metadata if SignalPath is still default/empty', () {
      const defaultSp = SignalPathInfo(
        sourceTitle: "No Media Loaded",
        sourceFormat: "-",
        sourceCodec: "",
        sourceContainer: "",
        sourceSampleRate: 0,
        sourceBitDepth: 0,
        sourceChannels: 0,
        sourceBitrateKbps: 0,
        isLossless: false,
        decoderName: "Inactive",
        processingStages: ["Idle"],
        outputDevice: "Default Output Device",
        outputSampleRate: 0,
        outputBitDepth: 0,
        isBitPerfect: false,
        isExclusiveMode: false,
        statusNote: "No media loaded",
      );

      const track = Track(
        id: 'track_resolving_1',
        title: 'Resolving Track',
        artistName: 'Artist',
        albumName: 'Album',
        durationMs: 240000,
        sourceProviderId: 'youtube',
        isLossless: false,
        codec: 'OPUS',
        bitrateKbps: 160,
      );

      final label = AudioQualityFormatter.formatQualityLabel(
        sp: defaultSp,
        track: track,
      );
      expect(label, equals("OPUS 160k"));
    });

    test('1.9 STRICT NEGATIVE ASSERTION: Quality chip NEVER shows NONE or 0 while track is playing', () {
      final testCases = <Map<String, dynamic>>[
        {'codec': 'Opus', 'bitrate': 160, 'isLossless': false},
        {'codec': 'AAC', 'bitrate': 130, 'isLossless': false},
        {'codec': 'None', 'bitrate': 0, 'isLossless': false},
        {'codec': '', 'bitrate': 0, 'isLossless': false},
        {'codec': 'FLAC', 'bitrate': 1411, 'isLossless': true},
        {'codec': 'MP3', 'bitrate': 320, 'isLossless': false},
      ];

      for (final tc in testCases) {
        final sp = SignalPathInfo(
          sourceTitle: "Test",
          sourceFormat: tc['isLossless'] ? "Lossless PCM" : "Standard Encoded",
          sourceCodec: tc['codec'] as String,
          sourceContainer: "Audio",
          sourceSampleRate: 48000,
          sourceBitDepth: 16,
          sourceChannels: 2,
          sourceBitrateKbps: tc['bitrate'] as int,
          isLossless: tc['isLossless'] as bool,
          decoderName: "Symphonia",
          processingStages: const ["DSP"],
          outputDevice: "Speaker",
          outputSampleRate: 48000,
          outputBitDepth: 32,
          isBitPerfect: false,
          isExclusiveMode: false,
          statusNote: "Active",
        );

        final track = Track(
          id: 'test_track',
          title: 'Track Title',
          artistName: 'Artist Name',
          albumName: 'Album',
          durationMs: 240000,
          sourceProviderId: 'youtube',
          isLossless: tc['isLossless'] as bool,
          codec: tc['codec'] == 'None' || tc['codec'] == '' ? 'OPUS' : tc['codec'] as String,
          bitrateKbps: tc['bitrate'] == 0 ? 160 : tc['bitrate'] as int,
        );

        final labelBottom = AudioQualityFormatter.formatQualityLabel(sp: sp, track: track);
        final labelFullscreen = AudioQualityFormatter.formatQualityLabel(sp: sp, track: track, useBulletSeparator: true);

        // Strict assertion: neither output may contain "NONE", "None", or "0k" / "0K"
        expect(labelBottom.toUpperCase().contains("NONE"), isFalse,
            reason: 'Bottom bar displayed NONE for test case: $tc');
        expect(labelBottom.contains(" 0k") || labelBottom.contains("• 0k"), isFalse,
            reason: 'Bottom bar displayed 0k for test case: $tc');

        expect(labelFullscreen.toUpperCase().contains("NONE"), isFalse,
            reason: 'Fullscreen displayed NONE for test case: $tc');
        expect(labelFullscreen.contains(" 0k") || labelFullscreen.contains("• 0k"), isFalse,
            reason: 'Fullscreen displayed 0k for test case: $tc');
      }
    });
  });
}
