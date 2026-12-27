import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:argonmusic/domain/services/android_media_session_service.dart';
import 'package:argonmusic/core/settings/app_settings.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Part 2: Headset, AirPods & Bluetooth Button Controls Tests', () {
    late AndroidMediaSessionService service;
    late AppSettings settings;

    setUp(() {
      service = AndroidMediaSessionService();
      settings = AppSettings();
      settings.setHeadsetMultiTapEnabled(true);
      settings.setHeadsetPlayPauseEnabled(true);
      settings.setHeadsetNextEnabled(true);
      settings.setHeadsetPrevEnabled(true);
      settings.setHeadsetPauseOnDisconnect(true);
    });

    test('1. Headset settings toggle and persist correctly', () {
      settings.setHeadsetPlayPauseEnabled(false);
      expect(settings.headsetPlayPauseEnabled, isFalse);

      settings.setHeadsetNextEnabled(false);
      expect(settings.headsetNextEnabled, isFalse);

      settings.setHeadsetPrevEnabled(false);
      expect(settings.headsetPrevEnabled, isFalse);

      settings.setHeadsetPauseOnDisconnect(false);
      expect(settings.headsetPauseOnDisconnect, isFalse);

      // Restore
      settings.setHeadsetPlayPauseEnabled(true);
      settings.setHeadsetNextEnabled(true);
      settings.setHeadsetPrevEnabled(true);
      settings.setHeadsetPauseOnDisconnect(true);
    });

    test('2. onMediaButtonEvent receives incoming hardware events and dispatches to listener', () async {
      String? receivedEvent;
      service.onMediaButtonEvent = (evt) {
        receivedEvent = evt;
      };

      await service.handleNativeCallForTesting(const MethodCall('onMediaButtonEvent', {'event': 'HEADSETHOOK_1'}));
      expect(receivedEvent, 'HEADSETHOOK_1');

      await service.handleNativeCallForTesting(const MethodCall('onMediaButtonEvent', {'event': 'KEYCODE_MEDIA_NEXT'}));
      expect(receivedEvent, 'KEYCODE_MEDIA_NEXT');

      await service.handleNativeCallForTesting(const MethodCall('onMediaButtonEvent', {'event': 'AUDIO_BECOMING_NOISY'}));
      expect(receivedEvent, 'AUDIO_BECOMING_NOISY');
    });

    test('3. Audio ducking and unducking triggers volume reduction callbacks', () async {
      double? duckedRatio;
      bool unducked = false;

      service.onDuck = (ratio) => duckedRatio = ratio;
      service.onUnduck = () => unducked = true;

      await service.handleNativeCallForTesting(const MethodCall('onDuck', {'duckRatio': 0.3}));
      expect(duckedRatio, 0.3);

      await service.handleNativeCallForTesting(const MethodCall('onUnduck'));
      expect(unducked, isTrue);
    });
  });
}
