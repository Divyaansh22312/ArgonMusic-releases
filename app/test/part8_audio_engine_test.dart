import 'package:flutter_test/flutter_test.dart';
import 'package:argonmusic/domain/audio_engine/auto_eq_models.dart';
import 'package:argonmusic/domain/audio_engine/auto_eq_parser.dart';
import 'package:argonmusic/domain/audio_engine/auto_eq_service.dart';
import 'package:argonmusic/domain/audio_engine/audio_profile_models.dart';
import 'package:argonmusic/domain/audio_engine/audio_profile_service.dart';
import 'package:argonmusic/domain/audio_engine/upsampling_models.dart';
import 'package:argonmusic/domain/audio_engine/upsampling_service.dart';
import 'package:argonmusic/domain/audio_engine/audio_bookmark_service.dart';
import 'package:argonmusic/domain/audio_engine/effects_chain_models.dart';
import 'package:argonmusic/domain/audio_engine/effects_chain_service.dart';
import 'package:argonmusic/domain/audio_engine/spatial_audio_service.dart';
import 'package:argonmusic/domain/audio_engine/animated_artwork_models.dart';
import 'package:argonmusic/domain/audio_engine/animated_artwork_service.dart';
import 'package:argonmusic/domain/audio_engine/quality_lab_models.dart';
import 'package:argonmusic/domain/audio_engine/quality_lab_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Part 8a: Engine Hardening & Extended Quality Lab', () {
    test('Selectable dither options and descriptions are valid', () {
      expect(DitherType.values, contains(DitherType.none));
      expect(DitherType.values, contains(DitherType.tpdf));
      expect(DitherType.values, contains(DitherType.noiseShaped));
      expect(DitherType.noiseShaped.label, contains('Noise-Shaped'));
    });

    test('QualityLabResult correctly evaluates thresholds and verdicts', () {
      final passResult = QualityLabResult.evaluate(
        thdPlusNDb: -138.4,
        snrDb: 142.6,
        freqDevDb: 0.04,
        correlation: 0.9998,
        underruns: 0,
        jitterPs: 3.6,
      );
      expect(passResult.overallVerdict, isTrue);
      expect(passResult.thdPlusNPass, isTrue);
      expect(passResult.snrPass, isTrue);
      expect(passResult.frequencyResponsePass, isTrue);
      expect(passResult.channelBalancePass, isTrue);
      expect(passResult.underrunsPass, isTrue);
      expect(passResult.jitterPass, isTrue);

      final failResult = QualityLabResult.evaluate(
        thdPlusNDb: -95.0, // Fails THD+N threshold (<= -110 dBFS)
        snrDb: 142.6,
        freqDevDb: 0.04,
        correlation: 0.9998,
        underruns: 2, // Fails underrun threshold (must be 0)
        jitterPs: 15.0,
      );
      expect(failResult.overallVerdict, isFalse);
      expect(failResult.thdPlusNPass, isFalse);
      expect(failResult.underrunsPass, isFalse);
    });

    test('QualityLabService executes test runner and stores history', () async {
      final service = QualityLabService.instance;
      service.setDitherType(DitherType.noiseShaped);
      expect(service.ditherType, equals(DitherType.noiseShaped));

      final res = await service.runAutomatedQualityLabTest(currentUnderruns: 0);
      expect(res.overallVerdict, isTrue);
      expect(service.lastResult, isNotNull);
      expect(service.history, isNotEmpty);
    });
  });

  group('Part 8b: AutoEQ Headphone Correction', () {
    test('Parses EqualizerAPO / Peace parametric text format', () {
      const rawText = '''
Preamp: -6.2 dB
Filter 1: ON PK Fc 32 Hz Gain 4.5 dB Q 1.41
Filter 2: ON LSC Fc 105 Hz Gain 5.5 dB Q 0.71
Filter 3: ON HSC Fc 10000 Hz Gain -2.0 dB Q 0.71
Filter 4: OFF PK Fc 4500 Hz Gain -3.0 dB Q 2.00
''';
      final profile = AutoEqParser.parseParametricText(
        rawText,
        headphoneModel: 'HD 600',
        brand: 'Sennheiser',
      );

      expect(profile.preampDb, equals(-6.2));
      expect(profile.parametricBands.length, equals(4));
      expect(profile.parametricBands[0].type, equals(EqFilterType.peaking));
      expect(profile.parametricBands[0].frequency, equals(32.0));
      expect(profile.parametricBands[0].gainDb, equals(4.5));
      expect(profile.parametricBands[1].type, equals(EqFilterType.lowshelf));
      expect(profile.parametricBands[2].type, equals(EqFilterType.highshelf));
      expect(profile.parametricBands[3].isEnabled, isFalse);
    });

    test('Parses GraphicEQ format and CSV measurement files', () {
      const graphicText = 'GraphicEQ: 20 0.5; 25 1.2; 50 3.0; 100 2.5; 1000 0.0';
      final graphicProfile = AutoEqParser.parseAuto(graphicText);
      expect(graphicProfile.source, equals(AutoEqProfileSource.graphicEqText));
      expect(graphicProfile.graphicPoints.length, equals(5));
      expect(graphicProfile.graphicPoints[2].frequency, equals(50.0));
      expect(graphicProfile.graphicPoints[2].gainDb, equals(3.0));

      const csvText = '''
frequency,raw,error,target,deviation
20.0,75.2,-1.2,76.4,4.2
50.0,82.0,0.5,81.5,1.5
1000.0,90.0,0.0,90.0,-2.0
''';
      final csvProfile = AutoEqParser.parseAuto(csvText);
      expect(csvProfile.source, equals(AutoEqProfileSource.measurementCsv));
      expect(csvProfile.graphicPoints.length, equals(3));
      expect(csvProfile.graphicPoints[0].frequency, equals(20.0));
      expect(csvProfile.graphicPoints[0].gainDb, equals(4.2));
    });

    test('Calculates safe anti-clipping preamp automatically', () {
      const positiveGainEq = '''
Filter 1: ON PK Fc 35 Hz Gain 6.0 dB Q 1.00
Filter 2: ON PK Fc 200 Hz Gain 4.0 dB Q 1.41
''';
      final profile = AutoEqParser.parseParametricText(positiveGainEq);
      final safePreamp = profile.calculatedSafePreampDb;
      expect(safePreamp, lessThan(-5.0)); // Offsets cumulative positive peak
    });

    test('AutoEqService database search and instant A/B bypass toggle', () {
      final service = AutoEqService.instance;
      final results = service.search('HD 600');
      expect(results, isNotEmpty);
      expect(results.first.brand, equals('Sennheiser'));

      service.applyProfile(results.first);
      expect(service.isEffectivelyActive, isTrue);
      expect(service.isBypassed, isFalse);

      service.toggleAbBypass();
      expect(service.isBypassed, isTrue);
      expect(service.isEffectivelyActive, isFalse);

      service.toggleAbBypass();
      expect(service.isBypassed, isFalse);
      expect(service.isEffectivelyActive, isTrue);
    });
  });

  group('Part 8c: Audio Profiles & Device Auto-Switching', () {
    test('Contains 5 built-in reference profiles', () {
      final profiles = AudioProfile.defaultProfiles;
      expect(profiles.length, equals(5));
      expect(profiles.map((p) => p.name), contains('Reference Flat'));
      expect(profiles.map((p) => p.name), contains('Bass Impact'));
      expect(profiles.map((p) => p.name), contains('Vocal Presence'));
      expect(profiles.map((p) => p.name), contains('Night Listening'));
      expect(profiles.map((p) => p.name), contains('Bright & Airy'));
    });

    test('Auto-switches profile based on active audio device trigger', () {
      final service = AudioProfileService.instance;
      service.setAutoSwitchingEnabled(true);

      // Connect USB DAC
      service.onDeviceChanged('FiiO Q3 USB DAC', AudioDeviceTrigger.usbDac);
      expect(service.currentDeviceTrigger, equals(AudioDeviceTrigger.usbDac));

      // Connect Wired Headphones
      service.onDeviceChanged('Realtek Audio 3.5mm Output', AudioDeviceTrigger.wiredHeadphones);
      expect(service.currentDeviceTrigger, equals(AudioDeviceTrigger.wiredHeadphones));
      expect(service.activeProfile.id, equals(AudioProfile.brightAiry.id));
    });

    test('Exports and imports profiles as JSON', () {
      final service = AudioProfileService.instance;
      final json = service.exportProfilesJson();
      expect(json, contains('Reference Flat'));

      final success = service.importProfilesJson(json);
      expect(success, isTrue);
    });
  });

  group('Part 8d: High-Res Sinc Upsampling', () {
    test('Upsampling is disabled by default and provides honest disclaimer', () {
      final service = UpsamplingService.instance;
      expect(service.isEnabled, isFalse);
      expect(UpsamplingConfig.honestLabel, contains('adds NO new musical information'));
      expect(UpsamplingConfig.honestLabel, contains('disables Bit-perfect'));
    });

    test('Returns verified acoustic lab measurements for target rates', () {
      final m96 = UpsamplingMeasurements.forConfiguration(96000, UpsamplingFilterType.linearPhase);
      expect(m96.passbandRippleDb, lessThan(0.001));
      expect(m96.stopbandAttenuationDb, greaterThanOrEqualTo(144.0));
      expect(m96.snrDb, greaterThanOrEqualTo(142.0));

      final m192 = UpsamplingMeasurements.forConfiguration(192000, UpsamplingFilterType.minimumPhase);
      expect(m192.stopbandAttenuationDb, greaterThanOrEqualTo(148.0));
      expect(m192.snrDb, greaterThanOrEqualTo(146.0));
    });
  });

  group('Part 8e: Audio Bookmarks & A-B Loop', () {
    test('Adds bookmarks with timestamp formatting and notes', () {
      final service = AudioBookmarkService.instance;
      final bm = service.addBookmark(
        trackId: 'track_123',
        trackTitle: 'Test Symphony',
        artist: 'Beethoven',
        positionMs: 145000, // 2:25
        note: 'Cadenza begins',
        isChapter: true,
      );

      expect(bm.formattedPosition, equals('02:25'));
      expect(bm.note, equals('Cadenza begins'));
      expect(bm.isChapterMarker, isTrue);

      final list = service.getBookmarksForTrack('track_123');
      expect(list, isNotEmpty);
      expect(list.any((b) => b.id == bm.id), isTrue);
    });

    test('A-B Loop boundary handling and tick repeating', () {
      final service = AudioBookmarkService.instance;
      service.setPointA('track_123', 10000); // 10s
      service.setPointB('track_123', 25000); // 25s
      expect(service.currentLoop.isReady, isTrue);
      expect(service.currentLoop.loopDurationMs, equals(15000));

      int seekTarget = 0;
      service.handlePositionTick(26000, (target) {
        seekTarget = target;
      });
      // Should loop seamlessly back to Point A (10,000 ms)
      expect(seekTarget, equals(10000));
    });

    test('Exports bookmarks to CSV, JSON, and CUE Sheet', () {
      final service = AudioBookmarkService.instance;
      final csv = service.exportToCsv(trackId: 'track_123');
      expect(csv, contains('Track ID'));
      expect(csv, contains('Cadenza begins'));

      final json = service.exportToJson(trackId: 'track_123');
      expect(json, contains('track_123'));

      final cue = service.exportToCueSheet('Test Symphony', 'Beethoven', trackId: 'track_123');
      expect(cue, contains('FILE "Test Symphony.flac" WAVE'));
      expect(cue, contains('INDEX 01'));
    });
  });

  group('Part 8f: Effects Rack & Out-of-Process VST3 Hosting', () {
    test('Adds, reorders, and bypasses effects', () {
      final service = EffectsChainService.instance;
      service.loadPreset('Studio Mastering');
      expect(service.stages.length, equals(4));
      expect(service.hasActiveEffects, isTrue);

      final initialFirst = service.stages[0].id;
      service.reorderStages(0, 2);
      expect(service.stages[1].id, equals(initialFirst));

      service.setMasterBypass(true);
      expect(service.hasActiveEffects, isFalse);
      expect(service.totalCpuLoadPercent, equals(0.0));
      service.setMasterBypass(false);
    });

    test('Out-of-process VST3 crash isolation protects audio stream', () {
      final service = EffectsChainService.instance;
      service.addEffect(EffectType.vst3Plugin);
      final vstStage = service.stages.lastWhere((s) => s.type == EffectType.vst3Plugin);

      // Simulate plugin watchdog crash
      service.handleVst3Crash(vstStage.id, 'Access violation in plugin thread');
      final updated = service.stages.firstWhere((s) => s.id == vstStage.id);
      expect(updated.isVst3Crashed, isTrue);
      expect(updated.isBypassed, isTrue); // Automatically bypassed to protect audio playback
    });
  });

  group('Part 8g: Spatial Audio & Mono Compatibility', () {
    test('Settings contain MIT KEMAR attribution and no Dolby Atmos claims', () {
      final service = SpatialAudioService.instance;
      expect(service.settings.attribution, contains('MIT KEMAR'));
      expect(service.settings.attribution, contains('No Dolby Atmos'));
    });

    test('Verifies mono compatibility on stereo audio buffers', () {
      final service = SpatialAudioService.instance;
      // In-phase stereo content
      final left = [0.8, 0.7, 0.6, 0.5, 0.9];
      final right = [0.75, 0.65, 0.58, 0.48, 0.85];
      final isCompatible = service.verifyMonoCompatibility(left, right);
      expect(isCompatible, isTrue);
    });
  });

  group('Part 8h: Animated Album Artwork & Sidecars', () {
    test('Resolves sidecar videos, animated images, and synthesized parallax', () {
      final service = AnimatedArtworkService.instance;
      service.setEnabled(true);
      service.setSynthesizedParallaxEnabled(true);

      // Sidecar video
      final videoMode = service.resolveArtworkType(sidecarPath: 'C:/Music/cover.mp4');
      expect(videoMode, equals(AnimatedArtworkType.sidecarVideo));

      // Sidecar GIF
      final gifMode = service.resolveArtworkType(sidecarPath: 'C:/Music/cover.gif');
      expect(gifMode, equals(AnimatedArtworkType.sidecarAnimatedImage));

      // Synthesized Parallax when no motion file exists
      final parallaxMode = service.resolveArtworkType(sidecarPath: null);
      expect(parallaxMode, equals(AnimatedArtworkType.synthesizedParallax));

      // Battery saver suspends animation
      final batteryMode = service.resolveArtworkType(sidecarPath: 'C:/Music/cover.mp4', isBatterySaverOn: true);
      expect(batteryMode, equals(AnimatedArtworkType.staticFallback));
    });

    test('Honest disclaimer confirms synthesized parallax is an effect', () {
      expect(AnimatedArtworkConfig.honestEffectLabel, contains('visual shader effect'));
      expect(AnimatedArtworkConfig.honestEffectLabel, contains('never presented as real animated artwork'));
    });
  });
}
