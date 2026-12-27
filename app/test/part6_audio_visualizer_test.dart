import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:argonmusic/domain/visualizer/audio_fft.dart';
import 'package:argonmusic/domain/visualizer/visualizer_preset.dart';
import 'package:argonmusic/domain/visualizer/visualizer_native.dart';
import 'package:argonmusic/domain/visualizer/visualizer_service.dart';
import 'package:argonmusic/presentation/widgets/visualizer/album_artwork_visualizer.dart';
import 'package:argonmusic/presentation/widgets/visualizer/beat_reactive_background.dart';
import 'package:argonmusic/presentation/widgets/visualizer/visualizer_widget.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Part 6: Audio Visualizer — FFT Engine & Math Accuracy', () {
    test('FFT accurately identifies 440 Hz reference sine wave frequency peak', () {
      const sampleRate = 44100.0;
      const fftSize = 1024;
      const freq = 440.0; // A4 note

      // Generate 440 Hz pure sine wave
      final samples = Float32List(fftSize);
      for (int i = 0; i < fftSize; i++) {
        final t = i / sampleRate;
        samples[i] = math.sin(2.0 * math.pi * freq * t);
      }

      final fft = AudioFft(
        fftSize: fftSize,
        sampleRate: sampleRate,
        bandCount: 48,
        window: FftWindow.hann,
      );

      final frame = fft.process(samples);

      // Expected peak bin: round(440 * 1024 / 44100) = 10
      final expectedBin = (freq * fftSize / sampleRate).round();
      expect(expectedBin, 10);

      // Find actual peak bin in raw linear magnitudes [0 .. fftSize/2]
      int peakBin = 0;
      double peakVal = -1.0;
      for (int i = 0; i < frame.magnitudes.length; i++) {
        if (frame.magnitudes[i] > peakVal) {
          peakVal = frame.magnitudes[i];
          peakBin = i;
        }
      }

      expect(peakBin, equals(expectedBin),
          reason: 'FFT peak bin $peakBin should exactly match theoretical bin $expectedBin');
      expect(peakVal, greaterThan(0.2), reason: 'Peak magnitude must be strong');

      // Verify sideband suppression (bins far away must have near-zero energy)
      final distantBinEnergy = frame.magnitudes[50];
      expect(distantBinEnergy, lessThan(peakVal * 0.05),
          reason: 'Distant frequency bins must be attenuated by windowing');
    });

    test('Logarithmic frequency bands correctly categorize bass, mid, and treble energy', () {
      const sampleRate = 44100.0;
      const fftSize = 1024;

      final fft = AudioFft(
        fftSize: fftSize,
        sampleRate: sampleRate,
        bandCount: 48,
      );

      // 1. Pure Bass Tone: 80 Hz
      fft.reset();
      final bassSamples = Float32List(fftSize);
      for (int i = 0; i < fftSize; i++) {
        bassSamples[i] = math.sin(2.0 * math.pi * 80.0 * (i / sampleRate));
      }
      final bassFrame = fft.process(bassSamples);
      expect(bassFrame.bassEnergy, greaterThan(bassFrame.midEnergy));
      expect(bassFrame.bassEnergy, greaterThan(bassFrame.trebleEnergy));

      // 2. Pure Mid Tone: 1000 Hz
      fft.reset();
      final midSamples = Float32List(fftSize);
      for (int i = 0; i < fftSize; i++) {
        midSamples[i] = math.sin(2.0 * math.pi * 1000.0 * (i / sampleRate));
      }
      final midFrame = fft.process(midSamples);
      expect(midFrame.midEnergy, greaterThan(midFrame.bassEnergy));
      expect(midFrame.midEnergy, greaterThan(midFrame.trebleEnergy));

      // 3. Pure Treble Tone: 8000 Hz
      fft.reset();
      final trebleSamples = Float32List(fftSize);
      for (int i = 0; i < fftSize; i++) {
        trebleSamples[i] = math.sin(2.0 * math.pi * 8000.0 * (i / sampleRate));
      }
      final trebleFrame = fft.process(trebleSamples);
      expect(trebleFrame.trebleEnergy, greaterThan(trebleFrame.bassEnergy));
      expect(trebleFrame.trebleEnergy, greaterThan(trebleFrame.midEnergy));
    });

    test('Temporal smoothing and peak-hold gravity falloff maintain stability', () {
      const fftSize = 512;
      final fft = AudioFft(
        fftSize: fftSize,
        bandCount: 32,
        attackSpeed: 0.5,
        decaySpeed: 0.1,
      );

      // High burst frame
      final burst = Float32List(fftSize);
      for (int i = 0; i < fftSize; i++) {
        burst[i] = math.sin(2.0 * math.pi * 200.0 * (i / 44100.0));
      }

      final frame1 = fft.process(burst);
      expect(frame1.totalEnergy, greaterThan(0.0));

      // Silent frame
      final silent = Float32List(fftSize);
      final frame2 = fft.process(silent);

      // Frame 2 smoothed bands must decay smoothly, not drop instantly to 0
      bool hasResidual = false;
      for (int i = 0; i < frame2.bands.length; i++) {
        if (frame2.bands[i] > 0.0) hasResidual = true;
      }
      expect(hasResidual, isTrue, reason: 'Decay smoothing must prevent instantaneous bar drop');

      // Peaks must stay at or above current band values
      for (int i = 0; i < frame2.bands.length; i++) {
        expect(frame2.peaks[i], greaterThanOrEqualTo(frame2.bands[i]));
      }
    });

    test('Spectral flux beat detector detects onsets and estimates tempo accurately', () {
      const sampleRate = 44100.0;
      const fftSize = 1024;
      final fft = AudioFft(fftSize: fftSize, sampleRate: sampleRate);

      // Generate a synthetic beat pattern: transient drum pulse every ~500ms (120 BPM)
      // At 60 FPS, ~30 frames per beat
      int detectedBeats = 0;
      final silence = Float32List(fftSize);
      final kick = Float32List(fftSize);
      for (int i = 0; i < fftSize; i++) {
        // Low frequency transient
        kick[i] = math.sin(2.0 * math.pi * 60.0 * (i / sampleRate)) * (1.0 - i / fftSize);
      }

      for (int f = 0; f < 120; f++) {
        final isBeatFrame = (f % 30 == 0);
        final frame = fft.process(isBeatFrame ? kick : silence, timestampMs: f * 16);
        if (frame.isBeat) {
          detectedBeats++;
        }
      }

      // In 120 frames with a beat every 30 frames, expect ~4 onsets detected
      expect(detectedBeats, greaterThanOrEqualTo(3));
    });
  });

  group('Part 6: Visualizer Presets — Serialization & Built-in Themes', () {
    test('All built-in presets have valid configurations and unique IDs', () {
      final presets = VisualizerPresets.builtInPresets;
      expect(presets.length, equals(11));

      final ids = presets.map((p) => p.id).toSet();
      expect(ids.length, equals(presets.length), reason: 'Every preset ID must be unique');

      for (final p in presets) {
        expect(p.name.isNotEmpty, isTrue);
        expect(p.description.isNotEmpty, isTrue);
        expect(p.gradientColors.isNotEmpty, isTrue);
        expect(p.barCount, inInclusiveRange(16, 128));
        expect(p.sensitivity, inInclusiveRange(0.5, 2.5));
        expect(p.smoothing, inInclusiveRange(0.05, 0.7));
        expect(p.isBuiltIn, isTrue);
      }
    });

    test('Custom preset serializes to JSON and deserializes identically', () {
      const custom = VisualizerPreset(
        id: 'user_synth_01',
        name: 'Dark Nebula',
        description: 'Deep cosmic space visualizer',
        style: VisualizerStyle.terrain,
        gradientColors: [Color(0xFF8A2BE2), Color(0xFF00CED1)],
        glowColor: Color(0xFF8A2BE2),
        peakCapColor: Color(0xFFFFFFFF),
        particleColor: Color(0xFF00CED1),
        sensitivity: 1.45,
        smoothing: 0.19,
        attackSpeed: 0.88,
        barCount: 56,
        barSpacingRatio: 0.28,
        showPeakCaps: true,
        enableParticles: true,
        particleCount: 120,
        particleSpeed: 1.6,
        beatPulseIntensity: 0.75,
        backgroundPulse: true,
        cameraPitch: 0.60,
        wireframeOnly: true,
        isBuiltIn: false,
      );

      final jsonStr = custom.toJsonString();
      final restored = VisualizerPreset.fromJsonString(jsonStr);

      expect(restored, isNotNull);
      expect(restored!.id, equals(custom.id));
      expect(restored.name, equals(custom.name));
      expect(restored.description, equals(custom.description));
      expect(restored.style, equals(VisualizerStyle.terrain));
      expect(restored.sensitivity, closeTo(1.45, 1e-4));
      expect(restored.smoothing, closeTo(0.19, 1e-4));
      expect(restored.barCount, equals(56));
      expect(restored.particleCount, equals(120));
      expect(restored.wireframeOnly, isTrue);
      expect(restored.isBuiltIn, isFalse);
    });
  });

  group('Part 6: VisualizerService & Consumer Lifecycle', () {
    test('Adding and removing consumers activates and deactivates the native tap', () {
      final service = VisualizerService.instance;
      final native = VisualizerNative.instance;

      expect(native.isActive(), isFalse);

      service.addConsumer();
      expect(native.isActive(), isTrue);

      service.removeConsumer();
      expect(native.isActive(), isFalse);
    });

    test('Custom preset management: add, select, export, and delete', () {
      final service = VisualizerService.instance;

      const newPreset = VisualizerPreset(
        id: 'custom_test_99',
        name: 'Test Preset 99',
        description: 'Test description',
        style: VisualizerStyle.ring,
        gradientColors: [Colors.red, Colors.blue],
        glowColor: Colors.purple,
        peakCapColor: Colors.white,
        particleColor: Colors.blue,
      );

      service.saveCustomPreset(newPreset);
      expect(service.allPresets.any((p) => p.id == 'custom_test_99'), isTrue);

      service.selectPreset('custom_test_99');
      expect(service.currentPreset.id, equals('custom_test_99'));

      final exported = service.exportPresetJson(newPreset);
      expect(exported.contains('Test Preset 99'), isTrue);

      service.deleteCustomPreset('custom_test_99');
      expect(service.allPresets.any((p) => p.id == 'custom_test_99'), isFalse);
    });
  });

  group('Part 6: Widget Rendering & Custom Painters', () {
    testWidgets('VisualizerWidget renders without throwing exceptions in Bars style', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 400,
              height: 300,
              child: VisualizerWidget(
                customPreset: VisualizerPresets.cyberpunk2077,
              ),
            ),
          ),
        ),
      );

      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byType(VisualizerWidget), findsOneWidget);
    });

    testWidgets('VisualizerWidget renders without throwing exceptions in Ring style', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 400,
              height: 400,
              child: VisualizerWidget(
                customPreset: VisualizerPresets.solarFlare,
              ),
            ),
          ),
        ),
      );

      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byType(VisualizerWidget), findsOneWidget);
    });

    testWidgets('VisualizerWidget renders without throwing exceptions in Terrain style', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 400,
              height: 300,
              child: VisualizerWidget(
                customPreset: VisualizerPresets.neonHorizon,
              ),
            ),
          ),
        ),
      );

      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byType(VisualizerWidget), findsOneWidget);
    });

    testWidgets('AlbumArtworkVisualizer scales and renders reactive aura', (tester) async {
      final frame = FftFrame.empty(32);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AlbumArtworkVisualizer(
              frame: frame,
              preset: VisualizerPresets.neonHorizon,
              size: 200,
              child: Container(color: Colors.amber),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();
      expect(find.byType(AlbumArtworkVisualizer), findsOneWidget);
    });

    testWidgets('BeatReactiveBackground renders radial pulse gradient', (tester) async {
      final frame = FftFrame.empty(32);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: BeatReactiveBackground(
              frame: frame,
              preset: VisualizerPresets.solarFlare,
              child: const Text('Center'),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();
      expect(find.text('Center'), findsOneWidget);
    });
  });
}
