import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import '../../presentation/controllers/player_controller.dart';

enum SleepTimerMode {
  duration,
  endOfTrack,
  endOfQueue,
  afterNTracks,
}

enum SleepTimerState {
  idle,
  running,
  fading,
  completed,
  cancelled,
}

class SleepTimerController extends ChangeNotifier {
  final PlayerController _playerController;

  SleepTimerState _state = SleepTimerState.idle;
  SleepTimerMode _mode = SleepTimerMode.duration;

  int _totalSeconds = 0;
  int _remainingSeconds = 0;
  int _tracksRemaining = 0;
  int _fadeOutSeconds = 30;
  bool _sleepPC = false;
  bool _aiWindDown = false;
  bool _stopOnDeviceDisconnect = true;
  bool _windDownQueued = false;
  double _savedVolume = 1.0;

  Timer? _ticker;
  String? _lastTrackId;

  SleepTimerController(this._playerController) {
    _playerController.addListener(_onPlayerStateChanged);
  }

  // Getters
  SleepTimerState get state => _state;
  SleepTimerMode get mode => _mode;
  bool get isActive => _state == SleepTimerState.running || _state == SleepTimerState.fading;
  bool get isFading => _state == SleepTimerState.fading;
  int get totalSeconds => _totalSeconds;
  int get remainingSeconds => _remainingSeconds;
  int get tracksRemaining => _tracksRemaining;
  int get fadeOutSeconds => _fadeOutSeconds;
  bool get sleepPC => _sleepPC;
  bool get aiWindDown => _aiWindDown;
  bool get stopOnDeviceDisconnect => _stopOnDeviceDisconnect;

  void setAiWindDown(bool val) {
    _aiWindDown = val;
    notifyListeners();
  }

  void setStopOnDeviceDisconnect(bool val) {
    _stopOnDeviceDisconnect = val;
    notifyListeners();
  }

  double get progressFraction {
    if (_totalSeconds <= 0) return 0.0;
    return (1.0 - (_remainingSeconds / _totalSeconds)).clamp(0.0, 1.0);
  }

  String get formattedRemaining {
    if (!isActive) return "--:--";
    final m = _remainingSeconds ~/ 60;
    final s = _remainingSeconds % 60;
    return "${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}";
  }

  String get statusDescription {
    switch (_state) {
      case SleepTimerState.idle:
        return "Timer off";
      case SleepTimerState.fading:
        return "Fading out (${_remainingSeconds}s left)";
      case SleepTimerState.running:
        if (_mode == SleepTimerMode.endOfTrack) {
          return "Stops at end of this track";
        } else if (_mode == SleepTimerMode.afterNTracks) {
          return "$_tracksRemaining ${_tracksRemaining == 1 ? 'track' : 'tracks'} remaining";
        } else if (_mode == SleepTimerMode.endOfQueue) {
          return "Stops at end of queue";
        } else {
          return "$formattedRemaining remaining";
        }
      case SleepTimerState.completed:
        return "Sleep timer completed";
      case SleepTimerState.cancelled:
        return "Timer cancelled";
    }
  }

  /// Starts a countdown timer for a specific duration in minutes.
  void startDurationTimer(
    int minutes, {
    int fadeOutSeconds = 30,
    bool sleepPC = false,
  }) {
    cancel();
    _mode = SleepTimerMode.duration;
    _totalSeconds = minutes * 60;
    _remainingSeconds = _totalSeconds;
    _fadeOutSeconds = fadeOutSeconds;
    _sleepPC = sleepPC;
    _savedVolume = _playerController.volume;
    _state = SleepTimerState.running;

    _startTicker();
    notifyListeners();
  }

  /// Starts a timer that stops when the currently playing track ends.
  void startEndOfTrackTimer({
    int fadeOutSeconds = 15,
    bool sleepPC = false,
  }) {
    cancel();
    _mode = SleepTimerMode.endOfTrack;
    _lastTrackId = _playerController.currentTrack?.id;
    _fadeOutSeconds = fadeOutSeconds;
    _sleepPC = sleepPC;
    _savedVolume = _playerController.volume;

    final dur = _playerController.durationMs;
    final pos = _playerController.positionMs;
    final leftMs = (dur > pos) ? dur - pos : 180000;
    _totalSeconds = (leftMs ~/ 1000).clamp(1, 86400);
    _remainingSeconds = _totalSeconds;
    _state = SleepTimerState.running;

    _startTicker();
    notifyListeners();
  }

  /// Starts a timer that stops after N tracks have finished playing.
  void startAfterNTracksTimer(
    int count, {
    int fadeOutSeconds = 30,
    bool sleepPC = false,
  }) {
    cancel();
    _mode = SleepTimerMode.afterNTracks;
    _tracksRemaining = count;
    _lastTrackId = _playerController.currentTrack?.id;
    _fadeOutSeconds = fadeOutSeconds;
    _sleepPC = sleepPC;
    _savedVolume = _playerController.volume;

    // Approximate total time based on 3.5m per track
    _totalSeconds = count * 210;
    _remainingSeconds = _totalSeconds;
    _state = SleepTimerState.running;

    _startTicker();
    notifyListeners();
  }

  /// Starts a timer that stops when the active playback queue ends.
  void startEndOfQueueTimer({
    int fadeOutSeconds = 30,
    bool sleepPC = false,
  }) {
    cancel();
    _mode = SleepTimerMode.endOfQueue;
    _lastTrackId = _playerController.currentTrack?.id;
    _fadeOutSeconds = fadeOutSeconds;
    _sleepPC = sleepPC;
    _savedVolume = _playerController.volume;

    final dur = _playerController.durationMs;
    final pos = _playerController.positionMs;
    final leftMs = (dur > pos) ? dur - pos : 180000;
    _totalSeconds = (leftMs ~/ 1000).clamp(1, 86400);
    _remainingSeconds = _totalSeconds;
    _state = SleepTimerState.running;

    _startTicker();
    notifyListeners();
  }

  /// Hook invoked when audio hardware/DAC/headphones are disconnected.
  void onDeviceDisconnected() {
    if (_stopOnDeviceDisconnect && _playerController.isPlaying) {
      _playerController.pause();
    }
  }

  /// Adds 5 minutes (300s) to the active sleep timer.
  void extend5Minutes() {
    if (!isActive) {
      startDurationTimer(5, fadeOutSeconds: _fadeOutSeconds, sleepPC: _sleepPC);
      return;
    }
    _remainingSeconds += 300;
    _totalSeconds += 300;
    if (_state == SleepTimerState.fading) {
      // Revert fading state back to running
      _state = SleepTimerState.running;
      _playerController.setVolume(_savedVolume);
    }
    notifyListeners();
  }

  /// Cancels the sleep timer and restores original volume.
  void cancel() {
    _ticker?.cancel();
    _ticker = null;
    if (_state == SleepTimerState.fading) {
      _playerController.setVolume(_savedVolume);
    }
    _state = SleepTimerState.idle;
    _remainingSeconds = 0;
    _totalSeconds = 0;
    notifyListeners();
  }

  /// Triggers the volume fade immediately.
  void triggerFadeNow() {
    if (!isActive) return;
    _remainingSeconds = math.min(_remainingSeconds, _fadeOutSeconds > 0 ? _fadeOutSeconds : 5);
    _state = SleepTimerState.fading;
    notifyListeners();
  }

  void _startTicker() {
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!isActive) {
        timer.cancel();
        return;
      }

      if (_remainingSeconds > 0) {
        _remainingSeconds--;

        // Check if we entered the fade-out window
        if (_remainingSeconds <= _fadeOutSeconds && _fadeOutSeconds > 0) {
          if (_state != SleepTimerState.fading) {
            _state = SleepTimerState.fading;
            _savedVolume = _playerController.volume;
          }
          _applyFadeVolume();
        }

        notifyListeners();
      }

      if (_remainingSeconds <= 0) {
        _completeSleepTimer();
      }
    });
  }

  void _applyFadeVolume() {
    if (_fadeOutSeconds <= 0) return;
    final progress = (_remainingSeconds / _fadeOutSeconds).clamp(0.0, 1.0);
    // Perceptual exponential volume curve
    final targetVol = _savedVolume * math.pow(progress, 1.4);
    _playerController.setVolume(targetVol);
  }

  void _completeSleepTimer() {
    _ticker?.cancel();
    _ticker = null;
    _state = SleepTimerState.completed;

    // Pause audio playback
    _playerController.pause();

    // Restore volume back to saved user setting so next session is at regular level
    _playerController.setVolume(_savedVolume);

    notifyListeners();

    // Optional PC Sleep on Windows
    if (_sleepPC && Platform.isWindows) {
      _triggerWindowsSleep();
    }
  }

  void _onPlayerStateChanged() {
    if (!isActive) return;

    final currentId = _playerController.currentTrack?.id;
    if (_lastTrackId != null && currentId != null && currentId != _lastTrackId) {
      // Track has changed
      _lastTrackId = currentId;

      if (_mode == SleepTimerMode.endOfTrack) {
        _completeSleepTimer();
      } else if (_mode == SleepTimerMode.endOfQueue) {
        if (_playerController.queue.isEmpty || _playerController.currentTrack == null) {
          _completeSleepTimer();
        }
      } else if (_mode == SleepTimerMode.afterNTracks) {
        _tracksRemaining--;
        if (_tracksRemaining <= 0) {
          _completeSleepTimer();
        } else {
          notifyListeners();
        }
      }

      // Check for AI wind-down
      if (_aiWindDown && !_windDownQueued && (_tracksRemaining <= 2 || _remainingSeconds <= 600)) {
        _windDownQueued = true;
        _playerController.windDownQueue();
      }
    }
  }

  void _triggerWindowsSleep() {
    if (!Platform.isWindows) return;
    try {
      // Triggers Windows Standby via rundll32 powrprof.dll
      Process.run('rundll32.exe', ['powrprof.dll,SetSuspendState', '0,1,0']);
    } catch (_) {}
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _playerController.removeListener(_onPlayerStateChanged);
    super.dispose();
  }
}
