import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import '../../core/settings/app_settings.dart';
import '../../src/rust/api/simple.dart';
import '../models/music_models.dart';

/// Official Discord Rich Presence integration for Windows Desktop and Android.
/// - Windows: local Named Pipe IPC (`\\.\pipe\discord-ipc-0`..9) via native Rust core.
/// - Android: official Discord Social SDK local RPC via JNI/MethodChannel (`com.argonmusic.player/discord_rpc`).
class DiscordRpcService {
  static const String defaultClientId = '1581743299931414630';
  static const MethodChannel _androidChannel = MethodChannel('com.argonmusic.player/discord_rpc');
  static const String websiteUrl = 'https://argonmusic.vercel.app';
  static const String logoAssetUrl = 'https://argonmusic.vercel.app/apple-touch-icon.png';
  static const String fallbackCoverUrl = 'https://argonmusic.vercel.app/og-cover.png';

  static final DiscordRpcService _instance = DiscordRpcService._internal();
  factory DiscordRpcService() => _instance;

  DiscordRpcService._internal();

  bool _isConnected = false;
  String _activeClientId = defaultClientId;
  String? _lastSentPayloadJson;

  bool get isConnected => _isConnected;
  String get activeClientId => _activeClientId;
  String? get lastSentPayloadJson => _lastSentPayloadJson;

  /// Returns the effective client ID from user settings or fallback default.
  String getEffectiveClientId({AppSettings? settings}) {
    final s = settings ?? AppSettings();
    final custom = s.discordCustomClientId.trim();
    return custom.isNotEmpty ? custom : defaultClientId;
  }

  static String _clampDiscordText(String raw, {required String fallback}) {
    var value = raw.trim();
    if (value.isEmpty) value = fallback;
    if (value.length < 2) value = value.padRight(2, ' ');
    if (value.length > 128) value = value.substring(0, 128);
    return value;
  }

  static bool _isValidHttpsImageUrl(String? url) {
    if (url == null) return false;
    final trimmed = url.trim();
    if (!trimmed.startsWith('https://')) return false;
    final uri = Uri.tryParse(trimmed);
    return uri != null && uri.host.isNotEmpty && trimmed.length <= 256;
  }

  /// Builds a validated Discord SET_ACTIVITY activity payload dictionary.
  /// Pure method suitable for unit testing across all platforms.
  Map<String, dynamic>? buildActivityPayload(
    Track? track, {
    required bool isPlaying,
    required int positionMs,
    AppSettings? settingsOverride,
    int? currentEpochSec,
    String? listenTogetherRoomCode,
    int? listenTogetherPeerCount,
  }) {
    final settings = settingsOverride ?? AppSettings();

    // Not enabled, TV mode active, or no track
    if (!settings.discordRichPresence || settings.tvModeEnabled || track == null) {
      return null;
    }

    // "Hide while paused" option
    if (!isPlaying && settings.discordRpcHideWhilePaused) {
      return null;
    }

    final bool hideDetails = settings.discordRpcHideDetails;
    final nowSec = currentEpochSec ?? (DateTime.now().millisecondsSinceEpoch ~/ 1000);

    // 1. Details (Song title) - 2 to 128 characters
    final String details = _clampDiscordText(
      hideDetails ? 'Listening to music' : track.title,
      fallback: 'Music Track',
    );

    // 2. State (Artist) - 2 to 128 characters (never streaming service name)
    String rawState;
    if (settings.listenTogetherDiscordPresence &&
        listenTogetherRoomCode != null &&
        listenTogetherRoomCode.isNotEmpty) {
      final count = listenTogetherPeerCount ?? 1;
      rawState = count > 1
          ? 'Listening with $count friends ($listenTogetherRoomCode)'
          : 'Listening in $listenTogetherRoomCode';
    } else if (hideDetails) {
      rawState = 'ArgonMusic';
    } else {
      rawState = track.artistName;
    }
    final String state = _clampDiscordText(rawState, fallback: 'ArgonMusic');

    // 3. Album text - 2 to 128 characters (never "Streaming")
    final rawAlbum = track.albumName.trim();
    final String albumText = _clampDiscordText(
      (!hideDetails && rawAlbum.isNotEmpty && rawAlbum.toLowerCase() != 'streaming')
          ? rawAlbum
          : 'ArgonMusic',
      fallback: 'ArgonMusic',
    );

    // 4. Assets: large_image = cover art (https URL or ArgonMusic fallback),
    // small_image = ArgonMusic logo (verified https PNG).
    final String largeImage = (!hideDetails && _isValidHttpsImageUrl(track.coverUrl))
        ? track.coverUrl!.trim()
        : fallbackCoverUrl;

    final Map<String, dynamic> assets = {
      'large_image': largeImage,
      'large_text': albumText,
      'small_image': logoAssetUrl,
      'small_text': isPlaying ? 'Playing • ArgonMusic' : 'Paused • ArgonMusic',
    };

    // 5. Activity base
    // `name: 'ArgonMusic'` + `type: 2` (Listening) + `status_display_type: 0` (NAME)
    // displays "Listening to ArgonMusic" across Discord clients.
    final Map<String, dynamic> activity = {
      'name': 'ArgonMusic',
      'type': 2,
      'status_display_type': 0,
      'details': details,
      'state': state,
      'assets': assets,
    };

    if (settings.listenTogetherDiscordPresence &&
        listenTogetherRoomCode != null &&
        listenTogetherRoomCode.isNotEmpty) {
      activity['party'] = {
        'id': listenTogetherRoomCode,
        'size': [listenTogetherPeerCount ?? 1, 50],
      };
    }

    // 6. Website button (label max 32 chars, https URL)
    if (settings.discordRpcShowWebsiteButton) {
      activity['buttons'] = [
        {
          'label': 'ArgonMusic Website',
          'url': websiteUrl,
        }
      ];
    }

    // 7. Timestamps (Progress bar)
    // While paused: no moving bar (omit timestamps).
    // While playing: start = now - position, end = start + real duration.
    // For live or unknown-length streams (<= 1s): send start only, never a fake end.
    if (isPlaying) {
      final posSec = (positionMs / 1000).round().clamp(0, 86400 * 7);
      final startSec = nowSec - posSec;

      if (track.durationMs > 1000) {
        final durSec = (track.durationMs / 1000).round();
        final endSec = startSec + durSec;
        activity['timestamps'] = {
          'start': startSec,
          'end': endSec,
        };
      } else {
        activity['timestamps'] = {
          'start': startSec,
        };
      }
    }

    return activity;
  }

  bool get _isSupportedPlatform => !kIsWeb && (Platform.isWindows || Platform.isAndroid);

  /// Connects to local Discord client (Windows Named Pipe IPC or Android Discord Social SDK).
  Future<bool> connect({String? clientId}) async {
    if (!_isSupportedPlatform) return false;
    if (AppSettings().tvModeEnabled) return false;

    final targetClientId = (clientId ?? getEffectiveClientId()).trim();
    if (targetClientId.isEmpty) {
      debugPrint('[DiscordRpcService] Connection failed: Missing Application ID');
      _isConnected = false;
      return false;
    }

    if (_isConnected && _activeClientId == targetClientId) return true;
    if (_activeClientId != targetClientId) {
      disconnect();
    }
    _activeClientId = targetClientId;

    if (Platform.isAndroid) {
      try {
        final ok = await _androidChannel.invokeMethod<bool>('connect', {
          'clientId': _activeClientId,
        }) ?? false;
        _isConnected = ok;
        debugPrint('[DiscordRpcService] Android Discord Social SDK connect=$_isConnected (appId=$_activeClientId)');
        return ok;
      } catch (e) {
        debugPrint('[DiscordRpcService] Android Discord Social SDK connect error: $e');
        _isConnected = false;
        return false;
      }
    }

    try {
      final ok = discordRpcConnect(clientId: _activeClientId);
      _isConnected = ok;
      if (ok) {
        debugPrint('[DiscordRpcService] Connected to Discord IPC with client $_activeClientId');
      } else {
        debugPrint('[DiscordRpcService] Could not connect: ${discordRpcGetStatus()}');
      }
      return ok;
    } catch (e) {
      debugPrint('[DiscordRpcService] Connection error: $e');
      _isConnected = false;
      return false;
    }
  }

  /// Updates Discord activity according to the currently playing track.
  Future<bool> updateActivity(
    Track? track, {
    required bool isPlaying,
    required int positionMs,
    String? listenTogetherRoomCode,
    int? listenTogetherPeerCount,
  }) async {
    if (!_isSupportedPlatform) return false;

    final settings = AppSettings();
    if (!settings.discordRichPresence || settings.tvModeEnabled || track == null) {
      await clearActivity();
      return true;
    }

    if (!isPlaying && settings.discordRpcHideWhilePaused) {
      await clearActivity();
      return true;
    }

    final cid = getEffectiveClientId();
    if (!_isConnected || _activeClientId != cid) {
      _isConnected = false;
      final ok = await connect(clientId: cid);
      if (!ok) return false;
    }

    final activity = buildActivityPayload(
      track,
      isPlaying: isPlaying,
      positionMs: positionMs,
      listenTogetherRoomCode: listenTogetherRoomCode,
      listenTogetherPeerCount: listenTogetherPeerCount,
    );

    if (activity == null) {
      await clearActivity();
      return true;
    }

    final payload = jsonEncode(activity);
    _lastSentPayloadJson = payload;

    if (Platform.isAndroid) {
      try {
        final assets = (activity['assets'] as Map?) ?? const {};
        final timestamps = (activity['timestamps'] as Map?) ?? const {};
        final buttons = (activity['buttons'] as List?) ?? const [];
        final firstBtn = buttons.isNotEmpty && buttons.first is Map ? buttons.first as Map : const {};
        final ok = await _androidChannel.invokeMethod<bool>('updateActivity', {
          'clientId': cid,
          'name': activity['name']?.toString() ?? 'ArgonMusic',
          'type': (activity['type'] as num?)?.toInt() ?? 2,
          'statusDisplayType': (activity['status_display_type'] as num?)?.toInt() ?? 0,
          'details': activity['details']?.toString() ?? '',
          'state': activity['state']?.toString() ?? '',
          'largeImage': assets['large_image']?.toString() ?? '',
          'largeText': assets['large_text']?.toString() ?? '',
          'smallImage': assets['small_image']?.toString() ?? '',
          'smallText': assets['small_text']?.toString() ?? '',
          'startSec': (timestamps['start'] as num?)?.toInt() ?? 0,
          'endSec': (timestamps['end'] as num?)?.toInt() ?? 0,
          'buttonLabel': firstBtn['label']?.toString() ?? '',
          'buttonUrl': firstBtn['url']?.toString() ?? '',
        }) ?? false;
        _isConnected = ok;
        return ok;
      } catch (e) {
        debugPrint('[DiscordRpcService] Android updateActivity failed: $e');
        _isConnected = false;
        return false;
      }
    }

    try {
      debugPrint('[DiscordRpcService] SET_ACTIVITY payload: $payload');

      var ok = discordRpcSetActivity(activityJson: payload);
      if (!ok) {
        // Reconnect once in case the Discord desktop client restarted cleanly.
        disconnect();
        if (await connect(clientId: cid)) {
          ok = discordRpcSetActivity(activityJson: payload);
        }
      }
      _isConnected = ok;
      return ok;
    } catch (e) {
      debugPrint('[DiscordRpcService] Update activity failed: $e');
      disconnect();
      return false;
    }
  }

  /// Clears the active Discord Rich Presence.
  Future<void> clearActivity() async {
    if (!_isSupportedPlatform) return;
    if (Platform.isAndroid) {
      try {
        await _androidChannel.invokeMethod<bool>('clearActivity');
      } catch (_) {}
      return;
    }
    if (!_isConnected) return;
    try {
      discordRpcClearActivity();
    } catch (_) {
      disconnect();
    }
  }

  /// Disconnects from Discord RPC.
  void disconnect() {
    if (!_isSupportedPlatform) {
      _isConnected = false;
      return;
    }
    if (Platform.isAndroid) {
      _androidChannel.invokeMethod<bool>('disconnect').catchError((_) => false);
      _isConnected = false;
      return;
    }
    try {
      discordRpcDisconnect();
    } catch (_) {}
    _isConnected = false;
  }

  /// Returns whether Android Discord Social SDK OAuth2 account linking is active.
  Future<bool> isAndroidDiscordLinked() async {
    if (kIsWeb || !Platform.isAndroid) return false;
    try {
      return await _androidChannel.invokeMethod<bool>('isLinked') ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Launches the official Discord Social SDK OAuth2 PKCE flow on Android.
  Future<({bool ok, String message})> linkDiscordAccount({String? clientId}) async {
    if (kIsWeb || !Platform.isAndroid) {
      return (ok: false, message: 'Only supported on Android');
    }
    final cid = (clientId ?? getEffectiveClientId()).trim();
    if (cid.isEmpty) {
      return (ok: false, message: 'Missing application ID');
    }
    try {
      final res = await _androidChannel.invokeMapMethod<String, dynamic>('authorize', {
        'clientId': cid,
      });
      final ok = res?['ok'] == true;
      final msg = res?['message']?.toString() ?? (ok ? 'Connected' : 'Authorization failed');
      _isConnected = ok;
      return (ok: ok, message: msg);
    } catch (e) {
      return (ok: false, message: e.toString());
    }
  }

  /// Unlinks the official Discord Social SDK OAuth2 session on Android.
  Future<void> unlinkDiscordAccount({String? clientId}) async {
    if (kIsWeb || !Platform.isAndroid) return;
    final cid = (clientId ?? getEffectiveClientId()).trim();
    try {
      await _androidChannel.invokeMethod<bool>('unlinkAccount', {'clientId': cid});
      _isConnected = false;
    } catch (_) {}
  }

  /// Returns user-friendly status of Discord Rich Presence.
  Future<String> getStatus() async {
    final settings = AppSettings();
    if (settings.tvModeEnabled) {
      return 'Disabled on TV';
    }
    if (!_isSupportedPlatform) {
      return 'Not supported on this platform';
    }
    if (!settings.discordRichPresence) {
      return 'Disabled in Settings';
    }

    final cid = getEffectiveClientId();
    if (cid.isEmpty) {
      return 'Missing application ID';
    }

    if (Platform.isAndroid) {
      try {
        final raw = await _androidChannel.invokeMethod<String>('getStatus') ?? 'DISCONNECTED';
        switch (raw) {
          case 'CONNECTED_OAUTH':
            return 'Connected (Discord Account)';
          case 'CONNECTED':
            return 'Connected (Discord App)';
          case 'CONNECTING':
            return 'Connecting to Discord...';
          case 'READY':
            return 'Ready (Play a song to sync)';
          case 'RPC_SERVICE_UNAVAILABLE':
            return 'Link Discord Account or update Discord app';
          case 'OAUTH_CANCELLED':
            return 'Discord link cancelled';
          case 'OAUTH_EXPIRED':
            return 'Discord link expired — relink';
          case 'OAUTH_TOKEN_INVALID':
            return 'Discord token invalid — relink';
          case 'DISCORD_NOT_INSTALLED':
            return 'Discord app not installed';
          case 'DISCORD_NOT_RUNNING':
            return 'Discord not running';
          case 'MISSING_APP_ID':
            return 'Missing application ID';
          case 'SDK_UNAVAILABLE':
            return 'Discord SDK unavailable';
          default:
            if (raw.startsWith('ERROR:')) return raw;
            return _isConnected ? 'Connected (Discord App)' : 'Ready';
        }
      } catch (e) {
        return 'Error: $e';
      }
    }

    try {
      final status = discordRpcGetStatus();
      switch (status) {
        case 'CONNECTED':
          return 'Connected';
        case 'DISCORD_NOT_RUNNING':
          return 'Discord not running';
        case 'MISSING_APP_ID':
          return 'Missing application ID';
        case 'DISCONNECTED':
          return _isConnected ? 'Connected' : 'Discord not running';
        default:
          if (status.startsWith('ERROR:')) {
            return status;
          }
          return _isConnected ? 'Connected' : 'Discord not running';
      }
    } catch (e) {
      return 'Error: $e';
    }
  }

  /// Sends a rich test presence broadcast for manual verification.
  Future<bool> sendTestActivity() async {
    const testTrack = Track(
      id: 'test_track_discord_rpc',
      title: 'ArgonMusic Hi-Res Audio',
      artistName: 'ArgonMusic Team',
      albumName: 'Argon Audio Engine',
      durationMs: 180000,
      sourceProviderId: 'local',
      isLossless: true,
      coverUrl: fallbackCoverUrl,
    );
    return updateActivity(testTrack, isPlaying: true, positionMs: 30000);
  }
}
