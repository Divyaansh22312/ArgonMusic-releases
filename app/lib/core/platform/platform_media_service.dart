import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import '../settings/app_settings.dart';
import '../../presentation/controllers/player_controller.dart';

enum SmtcPlaybackStatus {
  stopped,
  playing,
  paused,
}

class PlatformMediaService extends ChangeNotifier {
  static final PlatformMediaService instance = PlatformMediaService._internal();

  PlatformMediaService._internal();

  PlayerController? _controller;
  SmtcPlaybackStatus _status = SmtcPlaybackStatus.stopped;
  double _savedVolumeBeforeMute = 1.0;
  bool _isMuted = false;

  SmtcPlaybackStatus get smtcPlaybackStatus => _status;
  bool get isMuted => _isMuted;

  void syncSettings(AppSettings settings) {
    if (!kIsWeb && Platform.isAndroid) {
      try {
        _lifecycleChannel.invokeMethod('syncSettings', {
          'stopMusicOnAppClose': settings.stopMusicOnAppClose,
        });
      } catch (_) {}
    }
  }

  void attach(PlayerController controller) {
    if (_controller == controller) return;
    _controller?.removeListener(_onControllerChanged);
    _controller = controller;
    _controller?.addListener(_onControllerChanged);
    syncSettings(AppSettings());
    _syncMediaState();
  }

  void detach() {
    _controller?.removeListener(_onControllerChanged);
    _controller = null;
  }

  static const MethodChannel _lifecycleChannel = MethodChannel('com.argonmusic.app/lifecycle');

  void _onControllerChanged() {
    _syncMediaState();
  }

  void _syncMediaState() {
    if (_controller == null) {
      _status = SmtcPlaybackStatus.stopped;
      _notifyAndroidPlaybackState('', '', false);
      notifyListeners();
      return;
    }

    final newStatus = _controller!.isPlaying
        ? SmtcPlaybackStatus.playing
        : (_controller!.currentTrack != null
            ? SmtcPlaybackStatus.paused
            : SmtcPlaybackStatus.stopped);

    if (_status != newStatus) {
      _status = newStatus;
      final track = _controller!.currentTrack;
      _notifyAndroidPlaybackState(
        track?.title ?? '',
        track?.artistName ?? '',
        _controller!.isPlaying,
      );
      notifyListeners();
    }
  }

  void _notifyAndroidPlaybackState(String title, String artist, bool isPlaying) {
    // NO-OP: On Android, AndroidMediaSessionService is the exclusive, high-fidelity media manager
  }

  void stopAndroidService() {
    if (!kIsWeb && Platform.isAndroid) {
      try {
        _lifecycleChannel.invokeMethod('stopPlaybackService');
      } catch (_) {}
    }
  }

  /// Global keyboard shortcut handler for Desktop and Web.
  KeyEventResult handleGlobalKeyEvent(KeyEvent event, PlayerController controller) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;

    final isCtrl = HardwareKeyboard.instance.isControlPressed || HardwareKeyboard.instance.isMetaPressed;

    // Space: Play / Pause toggle (when not typing in an input)
    if (event.logicalKey == LogicalKeyboardKey.space && !isCtrl) {
      controller.togglePlayPause();
      return KeyEventResult.handled;
    }

    // Media keys
    if (event.logicalKey == LogicalKeyboardKey.mediaPlayPause) {
      controller.togglePlayPause();
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.mediaTrackNext) {
      controller.next();
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.mediaTrackPrevious) {
      controller.previous();
      return KeyEventResult.handled;
    }

    // Ctrl + Right: Next track
    if (isCtrl && event.logicalKey == LogicalKeyboardKey.arrowRight) {
      controller.next();
      return KeyEventResult.handled;
    }

    // Ctrl + Left: Previous track
    if (isCtrl && event.logicalKey == LogicalKeyboardKey.arrowLeft) {
      controller.previous();
      return KeyEventResult.handled;
    }

    // Key M: Mute / Unmute
    if (event.logicalKey == LogicalKeyboardKey.keyM && !isCtrl) {
      toggleMute(controller);
      return KeyEventResult.handled;
    }

    return KeyEventResult.ignored;
  }

  void toggleMute(PlayerController controller) {
    if (_isMuted) {
      _isMuted = false;
      controller.setVolume(_savedVolumeBeforeMute > 0 ? _savedVolumeBeforeMute : 1.0);
    } else {
      _savedVolumeBeforeMute = controller.volume;
      _isMuted = true;
      controller.setVolume(0.0);
    }
    notifyListeners();
  }

  /// Hook for headphone or USB DAC disconnection.
  void onHardwareAudioDeviceDisconnected() {
    if (_controller != null && _controller!.isPlaying) {
      _controller!.sleepTimer.onDeviceDisconnected();
      if (_controller!.isPlaying) {
        _controller!.pause();
      }
    }
  }

  /// Formats Discord Rich Presence JSON payload according to user privacy preference.
  Map<String, dynamic> getDiscordRpcPayload() {
    final track = _controller?.currentTrack;
    final isPlaying = _controller?.isPlaying ?? false;
    final enabled = AppSettings().discordRichPresence;

    if (!enabled || track == null) {
      return {
        'enabled': false,
        'state': 'Idle',
        'details': 'ArgonMusic Hi-Res Audio Player',
      };
    }

    return {
      'enabled': true,
      'state': 'Listening to ${track.title}',
      'details': 'by ${track.artistName}',
      'largeImageKey': 'argon_logo',
      'largeImageText': 'ArgonMusic • ${track.albumName.isNotEmpty ? track.albumName : "Studio Player"}',
      'isPlaying': isPlaying,
      'isLossless': track.isLossless,
    };
  }
}
