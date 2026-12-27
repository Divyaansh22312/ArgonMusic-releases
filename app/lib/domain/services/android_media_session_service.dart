import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import '../models/music_models.dart';

typedef MediaActionCallback = void Function();
typedef MediaSeekCallback = void Function(int positionMs);
typedef MediaDuckCallback = void Function(double ratio);
typedef MediaButtonEventCallback = void Function(String eventName);

/// Service managing the Android foreground media service, lock screen controls,
/// persistent playback notifications, and audio focus handling.
class AndroidMediaSessionService {
  static const MethodChannel _channel = MethodChannel('com.argonmusic.player/media_session');

  static bool isTestMode = false;

  static bool get isSupported =>
      !kIsWeb && (Platform.isAndroid || isTestMode || Platform.environment.containsKey('FLUTTER_TEST'));

  static final AndroidMediaSessionService _instance = AndroidMediaSessionService._internal();
  factory AndroidMediaSessionService() => _instance;

  AndroidMediaSessionService._internal() {
    if (!isSupported) return;
    _channel.setMethodCallHandler(_handleNativeCall);
  }

  MediaActionCallback? onPlay;
  MediaActionCallback? onPause;
  MediaActionCallback? onNext;
  MediaActionCallback? onPrevious;
  MediaSeekCallback? onSeekTo;
  MediaDuckCallback? onDuck;
  MediaActionCallback? onUnduck;
  MediaButtonEventCallback? onMediaButtonEvent;

  Future<void> _handleNativeCall(MethodCall call) async {
    switch (call.method) {
      case 'onPlay':
        onPlay?.call();
        break;
      case 'onPause':
        onPause?.call();
        break;
      case 'onNext':
        onNext?.call();
        break;
      case 'onPrevious':
        onPrevious?.call();
        break;
      case 'onSeekTo':
        final pos = call.arguments?['positionMs'];
        if (pos is num) onSeekTo?.call(pos.toInt());
        break;
      case 'onDuck':
        final ratio = call.arguments?['duckRatio'];
        onDuck?.call(ratio is num ? ratio.toDouble() : 0.2);
        break;
      case 'onUnduck':
        onUnduck?.call();
        break;
      case 'onMediaButtonEvent':
        final event = call.arguments?['event'];
        if (event is String) onMediaButtonEvent?.call(event);
        break;
    }
  }

  @visibleForTesting
  Future<void> handleNativeCallForTesting(MethodCall call) => _handleNativeCall(call);

  /// Starts the Android foreground playback service
  Future<void> startService() async {
    if (!isSupported) return;
    try {
      await _channel.invokeMethod('startService');
    } catch (e) {
      debugPrint('[AndroidMediaSessionService] Failed to startService: $e');
    }
  }

  /// Synchronizes current track metadata with Android MediaSession and Notification
  Future<void> updateMetadata(Track track) async {
    if (!isSupported) return;
    try {
      await _channel.invokeMethod('updateMetadata', {
        'title': track.title,
        'artist': track.artistName,
        'album': track.albumName,
        'durationMs': track.durationMs,
        'coverUrl': track.coverUrl,
      });
    } catch (e) {
      debugPrint('[AndroidMediaSessionService] Failed to updateMetadata: $e');
    }
  }

  bool? _lastIsPlaying;
  int? _lastPositionMs;
  int? _lastDurationMs;
  DateTime? _lastStateUpdate;
  String? _lastLyricsSignature;

  @visibleForTesting
  void resetThrottlingForTesting() {
    _lastIsPlaying = null;
    _lastPositionMs = null;
    _lastDurationMs = null;
    _lastStateUpdate = null;
    _lastLyricsSignature = null;
  }

  /// Updates current playback state (playing vs paused), current timestamp, and optional track duration
  Future<void> updatePlaybackState({
    required bool isPlaying,
    required int positionMs,
    int? durationMs,
    bool force = false,
  }) async {
    if (!isSupported) return;
    final now = DateTime.now();
    final stateChanged = _lastIsPlaying != isPlaying;
    final positionDrift = (_lastPositionMs == null) ? 0 : (positionMs - _lastPositionMs!).abs();
    final timeSinceLast = _lastStateUpdate == null ? 999999 : now.difference(_lastStateUpdate!).inMilliseconds;
    final durationChanged = durationMs != null && durationMs > 0 && durationMs != _lastDurationMs;

    // Send immediately if forced, or state changed, or duration changed, or if it's a seek (> 1500ms jump), or if >= 1000ms has elapsed.
    if (!force && !stateChanged && !durationChanged && positionDrift < 1500 && timeSinceLast < 1000) {
      return;
    }

    _lastIsPlaying = isPlaying;
    _lastPositionMs = positionMs;
    if (durationMs != null && durationMs > 0) {
      _lastDurationMs = durationMs;
    }
    _lastStateUpdate = now;

    try {
      await _channel.invokeMethod('updatePlaybackState', {
        'isPlaying': isPlaying,
        'positionMs': positionMs,
        if (durationMs != null && durationMs > 0) 'durationMs': durationMs,
      });
    } catch (e) {
      debugPrint('[AndroidMediaSessionService] Failed to updatePlaybackState: $e');
    }
  }

  /// Updates Android lock-screen & media notification theme colors
  Future<void> updateThemeColors({
    required int accentColor,
    required int surfaceColor,
  }) async {
    if (!isSupported) return;
    try {
      await _channel.invokeMethod('updateThemeColors', {
        'accentColor': accentColor,
        'surfaceColor': surfaceColor,
      });
    } catch (e) {
      debugPrint('[AndroidMediaSessionService] Failed to updateThemeColors: $e');
    }
  }

  /// Pushes delta-only live synced lyrics to the Android Live Lyrics home screen widget.
  Future<void> updateLiveLyrics({
    required String prevLine,
    required String currentLine,
    required String nextLine,
    required bool isSynced,
    required bool isPlaying,
    required String title,
    required String artist,
    bool force = false,
  }) async {
    if (!isSupported) return;
    final signature =
        '$isPlaying|$isSynced|$title|$artist|$prevLine|$currentLine|$nextLine';
    if (!force && signature == _lastLyricsSignature) return;
    _lastLyricsSignature = signature;
    try {
      await _channel.invokeMethod('updateLiveLyrics', {
        'prevLine': prevLine,
        'currentLine': currentLine,
        'nextLine': nextLine,
        'isSynced': isSynced,
        'isPlaying': isPlaying,
        'title': title,
        'artist': artist,
      });
    } catch (e) {
      debugPrint('[AndroidMediaSessionService] Failed to updateLiveLyrics: $e');
    }
  }

  /// Toggles the opt-in draggable Android Floating Mini-Player with Live Synced Lyrics.
  Future<bool> setFloatingMiniPlayer({
    required bool enabled,
    String title = 'ArgonMusic',
    String artist = '',
    String lyric = '',
    bool isPlaying = false,
  }) async {
    if (!isSupported) return false;
    try {
      final ok = await _channel.invokeMethod<bool>('setFloatingMiniPlayer', {
        'enabled': enabled,
        'title': title,
        'artist': artist,
        'lyric': lyric,
        'isPlaying': isPlaying,
      });
      return ok == true;
    } catch (e) {
      debugPrint('[AndroidMediaSessionService] setFloatingMiniPlayer note: $e');
      return false;
    }
  }

  /// Stops the foreground service and removes notification when playback ceases
  Future<void> stopService() async {
    if (!isSupported) return;
    try {
      await _channel.invokeMethod('stopService');
    } catch (e) {
      debugPrint('[AndroidMediaSessionService] Failed to stopService: $e');
    }
  }

  /// Requests battery optimization exemption for uninterrupted playback
  Future<bool> requestIgnoreBatteryOptimizations() async {
    if (!isSupported) return true;
    try {
      final res = await _channel.invokeMethod('requestIgnoreBatteryOptimizations');
      return res == true;
    } catch (e) {
      debugPrint('[AndroidMediaSessionService] requestIgnoreBatteryOptimizations: $e');
      return false;
    }
  }

  /// Checks if app is currently exempted from system battery optimizations
  Future<bool> isIgnoringBatteryOptimizations() async {
    if (!isSupported) return true;
    try {
      final res = await _channel.invokeMethod('isIgnoringBatteryOptimizations');
      return res == true;
    } catch (e) {
      debugPrint('[AndroidMediaSessionService] isIgnoringBatteryOptimizations: $e');
      return true;
    }
  }
}
