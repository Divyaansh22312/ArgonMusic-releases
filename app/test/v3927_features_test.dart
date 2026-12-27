import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:argonmusic/core/services/update_service.dart';

void main() {
  group('v3.9.27 Instant Song Switching & Full-Track Stream Reliability', () {
    test('Rust AudioPipeline uses dedicated per-track source_cancel decoupled from decode_thread_stop', () {
      final pipelineSrc = File('../rust_core/src/pipeline.rs').readAsStringSync();
      expect(pipelineSrc, contains('active_source_cancel: Mutex<Option<Arc<AtomicBool>>>'));
      expect(pipelineSrc, contains('pub fn cancel_active_source(&self)'));
      expect(pipelineSrc, contains('let source_cancel = Arc::new(AtomicBool::new(false));'));
      expect(pipelineSrc, contains('AudioDecoder::new_with_cancel(path, Some(source_cancel))'));
      expect(
        pipelineSrc,
        isNot(contains('AudioDecoder::new_with_cancel(path, Some(self.decode_thread_stop.clone()))')),
        reason: 'Sharing decode_thread_stop with HttpMediaSource causes Drop on Track #1 to poison Track #2!',
      );
      expect(pipelineSrc, contains('consecutive_http_track_switches_decode_and_advance_position'));
    });

    test('Rust InnerTube stream resolver prioritizes VISIONOS before PO-token-limited IOS/ANDROID', () {
      final innertubeSrc = File('../rust_core/src/innertube.rs').readAsStringSync();
      final visionIdx = innertubeSrc.indexOf('Step 2: Try Primary client (default VISIONOS client 101) FIRST');
      final iosIdx = innertubeSrc.indexOf('Step 3.8: Try IOS client (client 5)');
      expect(visionIdx, greaterThan(0));
      expect(iosIdx, greaterThan(visionIdx));
      expect(innertubeSrc, contains('let visionos_attempts: &[bool]'));
    });

    test('Rust HTTP stream fast-fails unrecoverable 403/410 and temp download uses 45s timeout', () {
      final httpSrc = File('../rust_core/src/http_stream.rs').readAsStringSync();
      expect(httpSrc, contains('else if attempt >= 2'));

      final decoderSrc = File('../rust_core/src/decoder.rs').readAsStringSync();
      expect(decoderSrc, contains('timeout(std::time::Duration::from_secs(45))'));
      expect(decoderSrc, contains('fn download_to_temp_file(url: &str, cancel_flag: Option<&Arc<AtomicBool>>)'));

      final playerApiSrc = File('../rust_core/src/api/player.rs').readAsStringSync();
      expect(playerApiSrc, contains('ENGINE.pipeline.cancel_active_source();'));
    });

    test('Version metadata bumped cleanly to v3.9.27+86 or newer', () {
      expect(UpdateService.currentAppVersion, isNotEmpty);
      expect(UpdateService.currentBuildNumber, greaterThanOrEqualTo(86));
    });
  });
}
