import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:argonmusic/domain/services/android_media_session_service.dart';
import 'package:argonmusic/domain/models/music_models.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Part 1: Android Media Session and Notification Tests', () {
    late AndroidMediaSessionService service;
    final List<MethodCall> nativeCalls = [];

    setUp(() {
      nativeCalls.clear();
      service = AndroidMediaSessionService();
      service.resetThrottlingForTesting();

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('com.argonmusic.player/media_session'),
        (MethodCall call) async {
          nativeCalls.add(call);
          if (call.method == 'startService') return true;
          if (call.method == 'updateMetadata') return true;
          if (call.method == 'updatePlaybackState') return true;
          if (call.method == 'stopService') return true;
          if (call.method == 'requestIgnoreBatteryOptimizations') return true;
          if (call.method == 'isIgnoringBatteryOptimizations') return true;
          return null;
        },
      );
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('com.argonmusic.player/media_session'),
        null,
      );
    });

    test('1. updateMetadata sends full track details including real duration and cover URL', () async {
      const track = Track(
        id: 'test_track_1',
        title: 'Andaaz e Karam',
        artistName: 'Madhur Sharma, Moin, ER',
        albumName: 'Sufi Classics',
        durationMs: 234500, // 3m 54s
        coverUrl: 'https://images.argonmusic.app/covers/andaaz.jpg',
        isLossless: false,
        sourceProviderId: 'youtube',
      );

      await service.updateMetadata(track);

      expect(nativeCalls, isNotEmpty);
      final updateCall = nativeCalls.firstWhere((c) => c.method == 'updateMetadata');
      expect(updateCall.arguments['title'], 'Andaaz e Karam');
      expect(updateCall.arguments['artist'], 'Madhur Sharma, Moin, ER');
      expect(updateCall.arguments['album'], 'Sufi Classics');
      expect(updateCall.arguments['durationMs'], 234500);
      expect(updateCall.arguments['coverUrl'], 'https://images.argonmusic.app/covers/andaaz.jpg');
    });

    test('2. updatePlaybackState sends correct playing state and positionMs', () async {
      await service.updatePlaybackState(isPlaying: true, positionMs: 45200);

      expect(nativeCalls, isNotEmpty);
      final playCall = nativeCalls.firstWhere((c) => c.method == 'updatePlaybackState');
      expect(playCall.arguments['isPlaying'], isTrue);
      expect(playCall.arguments['positionMs'], 45200);
    });

    test('3. Native callbacks invoke corresponding Dart action handlers', () async {
      bool playInvoked = false;
      bool pauseInvoked = false;
      bool nextInvoked = false;
      bool prevInvoked = false;
      int seekPosition = -1;

      service.onPlay = () => playInvoked = true;
      service.onPause = () => pauseInvoked = true;
      service.onNext = () => nextInvoked = true;
      service.onPrevious = () => prevInvoked = true;
      service.onSeekTo = (pos) => seekPosition = pos;

      await service.handleNativeCallForTesting(const MethodCall('onPlay'));
      expect(playInvoked, isTrue);

      await service.handleNativeCallForTesting(const MethodCall('onPause'));
      expect(pauseInvoked, isTrue);

      await service.handleNativeCallForTesting(const MethodCall('onNext'));
      expect(nextInvoked, isTrue);

      await service.handleNativeCallForTesting(const MethodCall('onPrevious'));
      expect(prevInvoked, isTrue);

      await service.handleNativeCallForTesting(const MethodCall('onSeekTo', {'positionMs': 120500}));
      expect(seekPosition, 120500);
    });

    test('4. Battery optimization exemption check returns valid status', () async {
      final isIgnored = await service.isIgnoringBatteryOptimizations();
      expect(isIgnored, isTrue);

      final requested = await service.requestIgnoreBatteryOptimizations();
      expect(requested, isTrue);
    });
  });
}
