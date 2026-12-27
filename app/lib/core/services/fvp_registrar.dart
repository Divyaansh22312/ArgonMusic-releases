import 'dart:io';
import 'package:fvp/fvp.dart' as fvp;

/// Lazily registers the Windows `fvp` (libmdk + FFmpeg) video player plugin ONLY
/// when a user actually opens Music Video or Animated Cover Art playback.
///
/// Keeping libmdk/FFmpeg unregistered during normal audio-only listening avoids
/// loading video decoder DLLs and thread pools at startup, cutting idle RAM.
class FvpLazyRegistrar {
  FvpLazyRegistrar._();

  static bool _registered = false;

  static void ensureRegistered() {
    if (_registered) return;
    if (!Platform.isWindows || Platform.environment.containsKey('FLUTTER_TEST')) {
      return;
    }
    _registered = true;
    fvp.registerWith(options: {
      'platforms': ['windows'],
      // Use FFmpeg/dav1d software decoding on Windows to avoid Intel Arc / Iris Xe
      // D3D11VA/DXVA driver access violations (0xC0000005 in igd10umt64xe.DLL).
      'video.decoders': [
        'FFmpeg',
        'dav1d',
      ],
      'maxWidth': 1920,
      'maxHeight': 1080,
      'global': {
        'd3d11.sync.cpu': 1,
      },
      'fastSeek': false,
      'lowLatency': 0,
      'player': {
        'buffer': '1000+6000',
        'demux.buffer.ranges': '2',
        'avio.reconnect': '1',
        'avio.reconnect_streamed': '1',
        'avio.reconnect_delay_max': '3',
        'avio.rw_timeout': '10000000',
      },
    });
  }
}
