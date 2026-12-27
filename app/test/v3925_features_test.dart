import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:argonmusic/core/settings/app_settings.dart';
import 'package:argonmusic/core/theme/argon_theme.dart';
import 'package:argonmusic/core/widgets/argon_motion_widgets.dart';
import 'package:argonmusic/domain/audio_engine/spatial_audio_models.dart';
import 'package:argonmusic/domain/audio_engine/spatial_audio_service.dart';
import 'package:argonmusic/domain/models/music_models.dart';
import 'package:argonmusic/domain/video/video_stream_resolver.dart';
import 'package:argonmusic/presentation/controllers/player_controller.dart';
import 'package:argonmusic/presentation/screens/fullscreen_now_playing.dart';
import 'package:argonmusic/presentation/screens/settings_screen.dart';
import 'package:argonmusic/presentation/shell/sidebar.dart';
import 'package:argonmusic/presentation/widgets/audio_engine/spatial_audio_sheet.dart';
import 'package:argonmusic/presentation/widgets/player/music_video_player_widget.dart';
import 'package:argonmusic/presentation/widgets/settings/equalizer_sheet.dart';

void main() {
  group('v3.9.25 Features & Regression Tests', () {
    test('1. Music video stall watchdog and gentle anti-stutter sync thresholds', () {
      // Gentle speed threshold (550ms) avoids constant 0.96/1.04 frame-presenter stutter
      final slightDrift = MusicVideoPlayerWidgetState.computeSyncAction(
        audioPosMs: 30000,
        videoPosMs: 30380,
        avSyncOffsetMs: 0,
        videoDurationMs: 210000,
        seekThresholdMs: 1800,
        speedThresholdMs: 550,
        lockedThresholdMs: 180,
        speedDelta: 0.02,
      );
      expect(slightDrift.seekToMs, isNull);
      expect(slightDrift.playbackSpeed, isNull);

      // Sustained drift > 550ms applies gentle 0.98x nudge instead of abrupt 0.96x
      final moderateDrift = MusicVideoPlayerWidgetState.computeSyncAction(
        audioPosMs: 30000,
        videoPosMs: 30700,
        avSyncOffsetMs: 0,
        videoDurationMs: 210000,
        seekThresholdMs: 1800,
        speedThresholdMs: 550,
        lockedThresholdMs: 180,
        speedDelta: 0.02,
      );
      expect(moderateDrift.seekToMs, isNull);
      expect(moderateDrift.playbackSpeed, closeTo(0.98, 0.001));

      // Stall detector catches player errors, stuck buffering, and frame freezes
      expect(
        MusicVideoPlayerWidgetState.evaluateStallReason(
          audioPlaying: true,
          hasError: true,
          isBuffering: false,
          bufferingDurationMs: 0,
          frozenDurationMs: 0,
          videoPosMs: 15000,
          videoDurationMs: 200000,
        ),
        'player_error',
      );
      expect(
        MusicVideoPlayerWidgetState.evaluateStallReason(
          audioPlaying: true,
          hasError: false,
          isBuffering: true,
          bufferingDurationMs: 12500,
          frozenDurationMs: 12500,
          videoPosMs: 15000,
          videoDurationMs: 200000,
        ),
        'buffering_timeout',
      );
      expect(
        MusicVideoPlayerWidgetState.evaluateStallReason(
          audioPlaying: true,
          hasError: false,
          isBuffering: false,
          bufferingDurationMs: 0,
          frozenDurationMs: 9600,
          videoPosMs: 15000,
          videoDurationMs: 200000,
        ),
        'frame_freeze',
      );
      // Must NOT report stall while paused or near video end
      expect(
        MusicVideoPlayerWidgetState.evaluateStallReason(
          audioPlaying: false,
          hasError: false,
          isBuffering: false,
          bufferingDurationMs: 0,
          frozenDurationMs: 15000,
          videoPosMs: 15000,
          videoDurationMs: 200000,
        ),
        isNull,
      );
      expect(
        MusicVideoPlayerWidgetState.evaluateStallReason(
          audioPlaying: true,
          hasError: false,
          isBuffering: false,
          bufferingDurationMs: 0,
          frozenDurationMs: 15000,
          videoPosMs: 199000,
          videoDurationMs: 200000,
        ),
        isNull,
      );

      // Explicit userSeekNotifier only fires on PlayerController.seek()
      final controller = PlayerController();
      addTearDown(controller.dispose);
      int seekSignals = 0;
      controller.userSeekNotifier.addListener(() => seekSignals++);
      controller.seek(42000);
      expect(seekSignals, 1);
      expect(controller.lastUserSeekTargetMs, 42000);

      // VideoStreamResolver cache invalidation works cleanly without throwing
      VideoStreamResolver().invalidateCache('dQw4w9WgXcQ');
    });

    testWidgets('2. All 6 signature spatial DSP profiles exist and render cleanly', (tester) async {
      final profiles = SpatialMode.signatureProfiles;
      expect(
        profiles.map((m) => m.title).toList(),
        ['Dolby Atmos', 'Dolby Resonance', 'Dirac Live', 'DTS:X', 'Meridian', 'THX'],
      );

      // Each profile has valid mono-compatible acoustic telemetry
      for (final mode in profiles) {
        final m = SpatialMeasurements.forMode(mode);
        expect(m.phaseCorrelation, greaterThan(0.85));
        expect(m.monoSumLossDb, lessThan(0.5));
      }

      final controller = PlayerController();
      addTearDown(controller.dispose);
      await tester.binding.setSurfaceSize(const Size(1280, 860));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        ArgonTheme(
          theme: ArgonThemeData.dark(),
          child: MaterialApp(
            home: Scaffold(
              body: SpatialAudioSheet(controller: controller),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      for (final mode in profiles) {
        expect(find.text(mode.title), findsWidgets);
      }

      // Selecting Dirac Live enables spatial engine with Dirac Live profile
      await tester.tap(find.text('Dirac Live').first);
      await tester.pumpAndSettle();
      expect(SpatialAudioService.instance.isEnabled, isTrue);
      expect(SpatialAudioService.instance.mode, SpatialMode.diracLive);

      SpatialAudioService.instance.setEnabled(false);
    });

    testWidgets('3. Useful equalizer templates and live Bass/Treble tone trims work', (tester) async {
      final settings = AppSettings();
      const expectedPresets = [
        'Flat',
        'More Bass',
        'Less Bass',
        'Deep Sub-Bass',
        'More Treble',
        'Less Treble',
        'More Vocal',
        'Less Vocal',
        'Bass & Treble',
        'Warm & Smooth',
        'Bright & Airy',
        'Late Night',
        'Podcast / Speech',
        'Studio Monitor',
      ];
      for (final name in expectedPresets) {
        expect(AppSettings.eqPresets.containsKey(name), isTrue, reason: 'Missing EQ template: $name');
      }

      settings.setEqEnabled(true);
      settings.setEqPreset('More Bass');
      expect(settings.eqGains[0], greaterThan(0));

      settings.setEqPreset('Less Bass');
      expect(settings.eqGains[0], lessThan(0));

      settings.setEqPreset('More Vocal');
      expect(settings.eqGains[3], greaterThan(2.0));

      settings.setEqPreset('Flat');
      settings.setBassGain(4.0);
      settings.setTrebleGain(-3.0);
      final effective = settings.effectiveEqGains;
      expect(effective[0], closeTo(4.0, 0.01));
      expect(effective[6], closeTo(-3.0, 0.01));
      settings.resetEq();

      final controller = PlayerController();
      addTearDown(controller.dispose);
      await tester.binding.setSurfaceSize(const Size(900, 820));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        ArgonTheme(
          theme: ArgonThemeData.dark(),
          child: MaterialApp(
            home: Scaffold(body: EqualizerSheet(controller: controller)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('More Bass'), findsOneWidget);
      expect(find.text('Less Bass'), findsOneWidget);
    });

    testWidgets('4. Settings categories are sorted strictly alphabetically A to Z', (tester) async {
      final controller = PlayerController();
      addTearDown(controller.dispose);
      await tester.binding.setSurfaceSize(const Size(1280, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        ArgonTheme(
          theme: ArgonThemeData.dark(),
          child: MaterialApp(
            home: Scaffold(body: SettingsScreen(controller: controller)),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Verify vertical positions on screen strictly follow alphabetical order
      final yAccount = tester.getTopLeft(find.text('Account & Integrations').first).dy;
      final yAppearance = tester.getTopLeft(find.text('Appearance').first).dy;
      final yAudio = tester.getTopLeft(find.text('Audio').first).dy;
      final yDownloads = tester.getTopLeft(find.text('Downloads').first).dy;
      final yLanguage = tester.getTopLeft(find.text('Language').first).dy;
      final yPerformance = tester.getTopLeft(find.text('Performance').first).dy;
      final yPlayback = tester.getTopLeft(find.text('Playback').first).dy;
      final yYourData = tester.getTopLeft(find.text('Your data').first).dy;

      expect(yAccount, lessThan(yAppearance));
      expect(yAppearance, lessThan(yAudio));
      expect(yAudio, lessThan(yDownloads));
      expect(yDownloads, lessThan(yLanguage));
      expect(yLanguage, lessThan(yPerformance));
      expect(yPerformance, lessThan(yPlayback));
      expect(yPlayback, lessThan(yYourData));

      // Audio section exposes all 6 signature spatial profile chips directly
      expect(find.byKey(const Key('spatial_profile_dolbyAtmos')), findsOneWidget);
      expect(find.byKey(const Key('spatial_profile_dolbyResonance')), findsOneWidget);
      expect(find.byKey(const Key('spatial_profile_diracLive')), findsOneWidget);
      expect(find.byKey(const Key('spatial_profile_dtsX')), findsOneWidget);
      expect(find.byKey(const Key('spatial_profile_meridian')), findsOneWidget);
      expect(find.byKey(const Key('spatial_profile_thx')), findsOneWidget);
    });

    testWidgets('5. Normal Fullscreen Now Playing hides AAC/Opus codec pill', (tester) async {
      final settings = AppSettings();
      settings.setMinimalistMode(false);
      settings.setEditorialStudioMode(false);
      settings.setAppleFluidUiMode(false);

      final controller = PlayerController();
      addTearDown(controller.dispose);
      const track = Track(
        id: 'test_aac_hide_1',
        title: 'Clean Stage Track',
        artistName: 'Test Artist',
        albumName: 'Test Album',
        durationMs: 210000,
        sourceProviderId: 'youtube',
        codec: 'OPUS',
        bitrateKbps: 160,
      );
      await controller.playQueue([track], startIndex: 0);

      await tester.binding.setSurfaceSize(const Size(1280, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        ArgonTheme(
          theme: ArgonThemeData.dark(),
          child: MaterialApp(
            home: FullscreenNowPlaying(
              controller: controller,
              onClose: () {},
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.textContaining('OPUS •'), findsNothing);
      expect(find.textContaining('AAC •'), findsNothing);
      expect(find.text('Clean Stage Track'), findsWidgets);
    });

    testWidgets('6. All 8 subtle micro-animations render cleanly and interpolate theme', (tester) async {
      final dark = ArgonThemeData.dark();
      final light = ArgonThemeData.light();
      final mid = ArgonTheme.lerpData(dark, light, 0.5);
      expect(mid.background, isNot(equals(dark.background)));
      expect(mid.background, isNot(equals(light.background)));

      bool liked = false;
      bool playing = false;
      ShellNavPage page = ShellNavPage.home;
      double vol = 0.7;

      await tester.binding.setSurfaceSize(const Size(900, 760));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        AnimatedArgonTheme(
          theme: dark,
          child: MaterialApp(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (ctx, setLocalState) => Row(
                  children: [
                    SizedBox(
                      width: 220,
                      child: ArgonSidebar(
                        currentPage: page,
                        onPageSelected: (p) => setLocalState(() => page = p),
                      ),
                    ),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          MorphingPlayPauseButton(
                            isPlaying: playing,
                            onTap: () => setLocalState(() => playing = !playing),
                          ),
                          const SizedBox(height: 12),
                          HeartBurstButton(
                            isLiked: liked,
                            onToggle: () => setLocalState(() => liked = !liked),
                          ),
                          const SizedBox(height: 12),
                          VolumeWaveformIndicator(
                            volume: vol,
                            isPlaying: playing,
                            onTap: () => setLocalState(() => vol = vol > 0 ? 0.0 : 0.8),
                          ),
                          const SizedBox(height: 12),
                          const Subtle3DTiltHover(
                            child: AlbumArtSkeletonShimmer(width: 120, height: 120),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Trigger Play morph, Like fill, Nav slide, Volume mute
      await tester.tap(find.byType(MorphingPlayPauseButton));
      await tester.tap(find.byType(HeartBurstButton));
      await tester.tap(find.text('Explore'));
      await tester.tap(find.byType(VolumeWaveformIndicator));
      await tester.pumpAndSettle();

      expect(playing, isTrue);
      expect(liked, isTrue);
      expect(page, ShellNavPage.explore);
      expect(vol, 0.0);
    });
  });
}
