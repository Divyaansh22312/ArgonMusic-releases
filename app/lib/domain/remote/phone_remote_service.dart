import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import '../../core/settings/app_settings.dart';
import '../models/music_models.dart';
import '../../presentation/controllers/player_controller.dart';

/// End-to-End Encrypted Phone Remote pairing payload embedded inside the QR code.
/// The 256-bit secret key (`keyB64`) lives ONLY in the QR code / paired device storage
/// and is NEVER transmitted to the relay server.
class PhoneRemotePairingUri {
  final String sessionId;
  final String keyB64;
  final String relayUrl;
  final String? lanAddress;
  final String hostName;

  const PhoneRemotePairingUri({
    required this.sessionId,
    required this.keyB64,
    required this.relayUrl,
    this.lanAddress,
    required this.hostName,
  });

  String toQrString() => Uri(
        scheme: 'argonremote',
        host: 'v1',
        queryParameters: {
          'sid': sessionId,
          'k': keyB64,
          if (relayUrl.isNotEmpty) 'relay': relayUrl,
          if (lanAddress != null && lanAddress!.isNotEmpty) 'lan': lanAddress!,
          'name': hostName,
        },
      ).toString();

  /// Compact manual pairing string: `SID.KEY@IP:PORT` (when LAN is active) or `SID.KEY`.
  String toCompactCode() =>
      (lanAddress != null && lanAddress!.isNotEmpty)
          ? '$sessionId.$keyB64@$lanAddress'
          : '$sessionId.$keyB64';

  static PhoneRemotePairingUri? parse(String raw, {String? defaultRelay}) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    final effectiveDefaultRelay = (defaultRelay != null && defaultRelay.isNotEmpty)
        ? defaultRelay
        : PhoneRemoteService.configuredRelayUrl;

    if (trimmed.startsWith('argonremote://')) {
      final uri = Uri.tryParse(trimmed);
      if (uri == null) return null;
      final sid = uri.queryParameters['sid']?.trim() ?? '';
      final k = uri.queryParameters['k']?.trim() ?? '';
      final relay = uri.queryParameters['relay']?.trim() ?? effectiveDefaultRelay;
      final lan = uri.queryParameters['lan']?.trim();
      final name = uri.queryParameters['name']?.trim() ?? 'ArgonMusic Host';
      if (sid.length < 6 || k.length < 16) return null;
      return PhoneRemotePairingUri(
        sessionId: sid,
        keyB64: k,
        relayUrl: relay,
        lanAddress: (lan != null && lan.isNotEmpty) ? lan : null,
        hostName: name,
      );
    }

    // Compact manual code: `SID.KEY@IP:PORT` or `SID.KEY`
    String codePart = trimmed;
    String? lanPart;
    final atIdx = trimmed.indexOf('@');
    if (atIdx > 0 && atIdx < trimmed.length - 1) {
      codePart = trimmed.substring(0, atIdx).trim();
      lanPart = trimmed.substring(atIdx + 1).trim();
    }
    final parts = codePart.split('.');
    if (parts.length == 2 && parts[0].length >= 6 && parts[1].length >= 16) {
      return PhoneRemotePairingUri(
        sessionId: parts[0].trim(),
        keyB64: parts[1].trim(),
        relayUrl: effectiveDefaultRelay,
        lanAddress: (lanPart != null && lanPart.contains(':')) ? lanPart : null,
        hostName: 'ArgonMusic Host',
      );
    }
    return null;
  }
}

/// Authenticated E2E Encryption (HKDF-HMAC-SHA256 + CTR-HMAC-SHA256 + Encrypt-then-MAC
/// with 16-byte random nonce and monotonic sequence replay protection).
class PhoneRemoteCrypto {
  static String generateMasterKeyB64() {
    final rng = Random.secure();
    final key = Uint8List.fromList(List.generate(32, (_) => rng.nextInt(256)));
    return base64UrlEncode(key);
  }

  static String generateSessionId() {
    const alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final rng = Random.secure();
    return List.generate(8, (_) => alphabet[rng.nextInt(alphabet.length)]).join();
  }

  static ({Uint8List encKey, Uint8List macKey}) deriveSubkeys(
    String keyB64,
    String sessionId,
  ) {
    final master = Uint8List.fromList(
      base64Url.decode(base64Url.normalize(keyB64)),
    );
    final encKey = Uint8List.fromList(
      Hmac(sha256, master).convert(utf8.encode('argon-remote-enc-v1|$sessionId')).bytes,
    );
    final macKey = Uint8List.fromList(
      Hmac(sha256, master).convert(utf8.encode('argon-remote-mac-v1|$sessionId')).bytes,
    );
    return (encKey: encKey, macKey: macKey);
  }

  /// Short 4-digit SAS verification fingerprint shown on both Host & Phone during "Allow Once".
  static String verificationSas(String keyB64, String sessionId) {
    final master = Uint8List.fromList(
      base64Url.decode(base64Url.normalize(keyB64)),
    );
    final digest = Hmac(sha256, master)
        .convert(utf8.encode('argon-remote-sas-v1|$sessionId'))
        .bytes;
    final code = ((digest[0] << 8) | digest[1]) % 10000;
    return code.toString().padLeft(4, '0');
  }

  static Uint8List _xorKeystream(Uint8List encKey, Uint8List nonce, Uint8List input) {
    final out = Uint8List(input.length);
    int offset = 0;
    int counter = 0;
    while (offset < input.length) {
      final block = Uint8List(nonce.length + 4);
      block.setAll(0, nonce);
      block[nonce.length] = (counter >> 24) & 0xFF;
      block[nonce.length + 1] = (counter >> 16) & 0xFF;
      block[nonce.length + 2] = (counter >> 8) & 0xFF;
      block[nonce.length + 3] = counter & 0xFF;
      final ks = Hmac(sha256, encKey).convert(block).bytes;
      for (int i = 0; i < ks.length && offset < input.length; i++, offset++) {
        out[offset] = input[offset] ^ ks[i];
      }
      counter++;
    }
    return out;
  }

  static Uint8List _computeMac(
    Uint8List macKey,
    Uint8List nonce,
    Uint8List ciphertext,
    String sessionId,
    int seq,
  ) {
    final data = Uint8List.fromList([
      ...nonce,
      ...ciphertext,
      ...utf8.encode('|$sessionId|$seq'),
    ]);
    return Uint8List.fromList(Hmac(sha256, macKey).convert(data).bytes);
  }

  static bool _ctEquals(Uint8List a, Uint8List b) {
    if (a.length != b.length) return false;
    int diff = 0;
    for (int i = 0; i < a.length; i++) {
      diff |= a[i] ^ b[i];
    }
    return diff == 0;
  }

  static Map<String, dynamic> encryptEnvelope({
    required String keyB64,
    required String sessionId,
    required int seq,
    required Map<String, dynamic> payload,
  }) {
    final rng = Random.secure();
    final nonce = Uint8List.fromList(List.generate(16, (_) => rng.nextInt(256)));
    final keys = deriveSubkeys(keyB64, sessionId);
    final plaintext = Uint8List.fromList(utf8.encode(jsonEncode(payload)));
    final ciphertext = _xorKeystream(keys.encKey, nonce, plaintext);
    final mac = _computeMac(keys.macKey, nonce, ciphertext, sessionId, seq);
    return {
      'nonce': base64UrlEncode(nonce),
      'ciphertext': base64UrlEncode(ciphertext),
      'mac': base64UrlEncode(mac),
      'seq': seq,
    };
  }

  static Map<String, dynamic>? decryptEnvelope({
    required String keyB64,
    required String sessionId,
    required String nonceB64,
    required String ciphertextB64,
    required String macB64,
    required int seq,
  }) {
    try {
      final nonce = Uint8List.fromList(base64Url.decode(base64Url.normalize(nonceB64)));
      final ciphertext =
          Uint8List.fromList(base64Url.decode(base64Url.normalize(ciphertextB64)));
      final mac = Uint8List.fromList(base64Url.decode(base64Url.normalize(macB64)));
      final keys = deriveSubkeys(keyB64, sessionId);
      final expected = _computeMac(keys.macKey, nonce, ciphertext, sessionId, seq);
      if (!_ctEquals(mac, expected)) return null;
      final plaintext = _xorKeystream(keys.encKey, nonce, ciphertext);
      final decoded = jsonDecode(utf8.decode(plaintext));
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }
}

class PendingRemoteDevice {
  final String peerId;
  final String deviceName;
  final String sasCode;
  final DateTime requestedAt;

  const PendingRemoteDevice({
    required this.peerId,
    required this.deviceName,
    required this.sasCode,
    required this.requestedAt,
  });
}

class RemotePlaybackSnapshot {
  final String title;
  final String artist;
  final String? coverUrl;
  final bool isPlaying;
  final int positionMs;
  final int durationMs;
  final double volume;
  final bool isShuffle;
  final String repeatMode;
  final List<String> lyricLines;
  final int activeLyricIndex;
  final List<Map<String, String>> queuePreview;
  final int queueIndex;
  final bool isLiked;

  const RemotePlaybackSnapshot({
    this.title = '',
    this.artist = '',
    this.coverUrl,
    this.isPlaying = false,
    this.positionMs = 0,
    this.durationMs = 0,
    this.volume = 1.0,
    this.isShuffle = false,
    this.repeatMode = 'off',
    this.lyricLines = const [],
    this.activeLyricIndex = -1,
    this.queuePreview = const [],
    this.queueIndex = 0,
    this.isLiked = false,
  });

  factory RemotePlaybackSnapshot.fromJson(Map<String, dynamic> json) {
    final rawQueue = (json['queuePreview'] as List<dynamic>?) ?? const [];
    return RemotePlaybackSnapshot(
      title: json['title'] as String? ?? '',
      artist: json['artist'] as String? ?? '',
      coverUrl: json['coverUrl'] as String?,
      isPlaying: json['isPlaying'] as bool? ?? false,
      positionMs: (json['positionMs'] as num?)?.toInt() ?? 0,
      durationMs: (json['durationMs'] as num?)?.toInt() ?? 0,
      volume: (json['volume'] as num?)?.toDouble() ?? 1.0,
      isShuffle: json['isShuffle'] as bool? ?? false,
      repeatMode: json['repeatMode'] as String? ?? 'off',
      lyricLines: (json['lyricLines'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          const [],
      activeLyricIndex: (json['activeLyricIndex'] as num?)?.toInt() ?? -1,
      queuePreview: rawQueue
          .whereType<Map>()
          .map((e) => {
                'title': e['title']?.toString() ?? '',
                'artist': e['artist']?.toString() ?? '',
              })
          .toList(),
      queueIndex: (json['queueIndex'] as num?)?.toInt() ?? 0,
      isLiked: json['isLiked'] as bool? ?? false,
    );
  }
}

/// Anywhere End-to-End Encrypted Phone Remote Service (Host + Phone Controller).
///
/// Scan a QR code, allow the phone once on the host, and play, skip, seek, adjust
/// volume, search the full catalog, and read live synced lyrics over local Wi-Fi (LAN)
/// or across any network via a deployed ArgonMusic WebSocket relay.
class PhoneRemoteService extends ChangeNotifier {
  static final PhoneRemoteService instance = PhoneRemoteService._internal();
  factory PhoneRemoteService() => instance;
  PhoneRemoteService._internal();

  static const String defaultRelayUrl = 'wss://argonmusic-relay.onrender.com/ws';

  static String get configuredRelayUrl {
    final saved = AppSettings().phoneRemoteRelayUrl.trim();
    return saved.isNotEmpty ? saved : defaultRelayUrl;
  }

  PlayerController? _controller;
  WebSocket? _relaySocket;
  HttpServer? _lanServer;
  final Set<WebSocket> _lanClients = {};
  Timer? _stateSyncTimer;
  Timer? _relayReconnectTimer;
  Timer? _pairRetryTimer;

  PhoneRemotePairingUri? _hostPairing;
  PhoneRemotePairingUri? _clientPairing;
  bool _isHostActive = false;
  bool _isClientConnected = false;
  bool _isClientApproved = false;
  bool _isRelayConnected = false;
  String _activeTransport = 'Offline'; // Offline | LAN | Relay
  String? _relayStatusMessage;
  String _status = 'idle'; // idle | hosting | connecting | awaiting_approval | connected | error
  String? _errorMessage;

  final Map<String, PendingRemoteDevice> _pendingDevices = {};
  final Set<String> _approvedPeers = {};
  final Set<String> _trustedDeviceNames = {};
  final Map<String, int> _lastSeqByPeer = {};
  int _outboundSeq = 0;

  // Client-side remote view state
  RemotePlaybackSnapshot _remoteState = const RemotePlaybackSnapshot();
  List<Track> _remoteSearchResults = const [];
  bool _isRemoteSearching = false;

  bool get isHostActive => _isHostActive;
  bool get isClientConnected => _isClientConnected;
  bool get isClientApproved => _isClientApproved;
  bool get isLanActive => _lanServer != null && (_hostPairing?.lanAddress?.isNotEmpty ?? false);
  bool get isRelayConnected => _isRelayConnected;
  String get activeTransport => _activeTransport;
  String? get relayStatusMessage => _relayStatusMessage;
  String get status => _status;
  String? get errorMessage => _errorMessage;
  PhoneRemotePairingUri? get hostPairing => _hostPairing;
  PhoneRemotePairingUri? get clientPairing => _clientPairing;
  List<PendingRemoteDevice> get pendingApprovals =>
      List.unmodifiable(_pendingDevices.values);
  int get approvedDeviceCount => _approvedPeers.length;
  RemotePlaybackSnapshot get remoteState => _remoteState;
  List<Track> get remoteSearchResults => List.unmodifiable(_remoteSearchResults);
  bool get isRemoteSearching => _isRemoteSearching;

  String get hostSasCode => _hostPairing == null
      ? ''
      : PhoneRemoteCrypto.verificationSas(
          _hostPairing!.keyB64,
          _hostPairing!.sessionId,
        );

  String get clientSasCode => _clientPairing == null
      ? ''
      : PhoneRemoteCrypto.verificationSas(
          _clientPairing!.keyB64,
          _clientPairing!.sessionId,
        );

  /// Updates the configured internet relay URL and reconnects if currently hosting.
  Future<void> updateRelayUrl(String newUrl) async {
    final normalized = newUrl.trim();
    AppSettings().setPhoneRemoteRelayUrl(
      normalized.isEmpty ? defaultRelayUrl : normalized,
    );
    if (_isHostActive && _controller != null) {
      await startHost(_controller!, relayUrl: configuredRelayUrl);
    } else {
      notifyListeners();
    }
  }

  /// Starts Host Mode: generates an E2E pairing code/QR, starts LAN WebSocket server,
  /// and registers on the internet relay so a phone on ANY network can connect.
  Future<PhoneRemotePairingUri?> startHost(
    PlayerController controller, {
    String? relayUrl,
    String? hostName,
  }) async {
    await stopAll();
    _controller = controller;
    final sid = PhoneRemoteCrypto.generateSessionId();
    final keyB64 = PhoneRemoteCrypto.generateMasterKeyB64();
    final chosenRelay = (relayUrl != null && relayUrl.trim().isNotEmpty)
        ? relayUrl.trim()
        : configuredRelayUrl;
    final resolvedHostName = hostName ?? Platform.localHostname;

    // Start local LAN WebSocket server (works 100% offline on the same Wi-Fi)
    String? lanAddr;
    try {
      final server = await HttpServer.bind(InternetAddress.anyIPv4, 0);
      _lanServer = server;
      final lanIp = await _discoverLanIp();
      if (lanIp != null) {
        lanAddr = '$lanIp:${server.port}';
      }
      server.listen((req) async {
        if (WebSocketTransformer.isUpgradeRequest(req)) {
          final ws = await WebSocketTransformer.upgrade(req);
          ws.pingInterval = const Duration(seconds: 20);
          _lanClients.add(ws);
          final lanPeerId = 'lan_${ws.hashCode}';
          ws.listen(
            (msg) {
              if (msg is String) {
                _handleHostRawMessage(msg, fallbackPeerId: lanPeerId, lanSocket: ws);
              }
            },
            onDone: () => _lanClients.remove(ws),
            onError: (_) => _lanClients.remove(ws),
          );
        } else {
          req.response
            ..statusCode = HttpStatus.ok
            ..write('ArgonMusic E2E Phone Remote')
            ..close();
        }
      });
    } catch (e) {
      debugPrint('[PhoneRemote] LAN server bind error: $e');
    }

    _hostPairing = PhoneRemotePairingUri(
      sessionId: sid,
      keyB64: keyB64,
      relayUrl: chosenRelay,
      lanAddress: lanAddr,
      hostName: resolvedHostName,
    );
    _isHostActive = true;
    _isRelayConnected = false;
    _relayStatusMessage = 'Connecting relay...';
    _status = 'hosting';
    _errorMessage = null;
    notifyListeners();

    // Connect to internet relay for Any-Network E2E control (non-fatal if offline; LAN still works)
    if (!Platform.environment.containsKey('FLUTTER_TEST') && chosenRelay.isNotEmpty) {
      unawaited(_connectHostToRelay(chosenRelay, sid));
    } else {
      _relayStatusMessage = 'Local Wi-Fi LAN only';
    }

    _controller?.addListener(_broadcastStateToApprovedPeers);
    _stateSyncTimer = Timer.periodic(
      const Duration(seconds: 1),
      (_) => _broadcastStateToApprovedPeers(),
    );
    return _hostPairing;
  }

  Future<void> _connectHostToRelay(String relayUrl, String sid) async {
    if (!_isHostActive || _hostPairing?.sessionId != sid) return;
    _isRelayConnected = false;
    _relayStatusMessage = 'Connecting relay...';
    notifyListeners();
    try {
      final ws = await WebSocket.connect(relayUrl).timeout(const Duration(seconds: 8));
      if (!_isHostActive || _hostPairing?.sessionId != sid) {
        await ws.close();
        return;
      }
      ws.pingInterval = const Duration(seconds: 20);
      _relaySocket = ws;

      final readyCompleter = Completer<bool>();
      ws.listen(
        (msg) {
          if (msg is String) {
            try {
              final decoded = jsonDecode(msg);
              if (decoded is Map<String, dynamic> &&
                  decoded['type'] == 'remote_host_ready') {
                _isRelayConnected = true;
                _relayStatusMessage = 'Internet Relay Online';
                if (!readyCompleter.isCompleted) readyCompleter.complete(true);
                notifyListeners();
                return;
              }
            } catch (_) {}
            _handleHostRawMessage(msg);
          }
        },
        onError: (e) {
          if (!readyCompleter.isCompleted) readyCompleter.complete(false);
          _isRelayConnected = false;
          _relayStatusMessage = 'Relay unreachable (LAN still works)';
          notifyListeners();
        },
        onDone: () {
          if (!readyCompleter.isCompleted) readyCompleter.complete(false);
          if (_relaySocket == ws) {
            _relaySocket = null;
            _isRelayConnected = false;
            _relayStatusMessage = 'Relay offline (same Wi-Fi LAN still works)';
            notifyListeners();
            if (_isHostActive && !Platform.environment.containsKey('FLUTTER_TEST')) {
              _relayReconnectTimer?.cancel();
              _relayReconnectTimer = Timer(const Duration(seconds: 8), () {
                if (_isHostActive && _hostPairing?.sessionId == sid) {
                  unawaited(_connectHostToRelay(relayUrl, sid));
                }
              });
            }
          }
        },
      );

      ws.add(jsonEncode({
        'type': 'remote_host_register',
        'sessionId': sid,
      }));

      final verified = await readyCompleter.future.timeout(
        const Duration(seconds: 5),
        onTimeout: () => false,
      );
      if (!verified && _relaySocket == ws) {
        _isRelayConnected = false;
        _relayStatusMessage = 'Relay did not respond (use same Wi-Fi LAN or deploy relay)';
        notifyListeners();
        try {
          await ws.close();
        } catch (_) {}
      }
    } catch (e) {
      debugPrint('[PhoneRemote] Relay connect note ($relayUrl): $e');
      _isRelayConnected = false;
      _relayStatusMessage = 'Relay offline (same Wi-Fi LAN works)';
      notifyListeners();
    }
  }

  void _handleHostRawMessage(
    String raw, {
    String? fallbackPeerId,
    WebSocket? lanSocket,
  }) {
    final pairing = _hostPairing;
    if (pairing == null) return;
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      if (map['type'] != 'remote_cipher') return;
      final peerId = (map['fromPeerId'] as String?) ?? fallbackPeerId ?? 'remote';
      final nonce = map['nonce'] as String? ?? '';
      final ciphertext = map['ciphertext'] as String? ?? '';
      final mac = map['mac'] as String? ?? '';
      final seq = (map['seq'] as num?)?.toInt() ?? 0;

      final decrypted = PhoneRemoteCrypto.decryptEnvelope(
        keyB64: pairing.keyB64,
        sessionId: pairing.sessionId,
        nonceB64: nonce,
        ciphertextB64: ciphertext,
        macB64: mac,
        seq: seq,
      );
      if (decrypted == null) return;
      final cmd = decrypted['cmd'] as String? ?? '';
      // Replay protection: require strictly increasing seq per peer EXCEPT on fresh
      // pair_request (which resets sequence counters cleanly after a network reconnect).
      final prevSeq = _lastSeqByPeer[peerId] ?? -1;
      if (cmd != 'pair_request' && seq <= prevSeq) return;
      _lastSeqByPeer[peerId] = seq;

      if (cmd == 'pair_request') {
        final devName = (decrypted['deviceName'] as String?)?.trim();
        final safeName = (devName != null && devName.isNotEmpty) ? devName : 'Phone Remote';
        if (_trustedDeviceNames.contains(safeName)) {
          _approvedPeers.add(peerId);
          _sendEncryptedFromHost(
            {'evt': 'pair_approved', 'hostName': pairing.hostName},
            toPeerId: peerId,
            lanSocket: lanSocket,
          );
          _broadcastStateToApprovedPeers();
        } else {
          _pendingDevices[peerId] = PendingRemoteDevice(
            peerId: peerId,
            deviceName: safeName,
            sasCode: hostSasCode,
            requestedAt: DateTime.now(),
          );
        }
        notifyListeners();
        return;
      }

      // Enforce explicit "Allow Once" approval before executing any control command
      if (!_approvedPeers.contains(peerId)) {
        return;
      }

      unawaited(_executeHostCommand(cmd, decrypted, peerId, lanSocket: lanSocket));
    } catch (_) {}
  }

  /// Approve a pending phone remote ("Allow Once" or "Always Trust").
  void approvePendingDevice(String peerId, {bool rememberDevice = false}) {
    final pending = _pendingDevices.remove(peerId);
    if (pending == null) return;
    _approvedPeers.add(peerId);
    if (rememberDevice) {
      _trustedDeviceNames.add(pending.deviceName);
    }
    _sendEncryptedFromHost(
      {'evt': 'pair_approved', 'hostName': _hostPairing?.hostName ?? 'ArgonMusic'},
      toPeerId: peerId,
    );
    _broadcastStateToApprovedPeers();
    notifyListeners();
  }

  void denyPendingDevice(String peerId) {
    _pendingDevices.remove(peerId);
    _sendEncryptedFromHost({'evt': 'pair_denied'}, toPeerId: peerId);
    notifyListeners();
  }

  Future<void> _executeHostCommand(
    String cmd,
    Map<String, dynamic> data,
    String peerId, {
    WebSocket? lanSocket,
  }) async {
    final ctrl = _controller;
    if (ctrl == null) return;
    switch (cmd) {
      case 'play_pause':
        ctrl.togglePlayPause();
        break;
      case 'next':
        await ctrl.next();
        break;
      case 'previous':
        ctrl.previous();
        break;
      case 'seek':
        final pos = (data['positionMs'] as num?)?.toInt() ?? 0;
        ctrl.seek(pos);
        break;
      case 'set_volume':
        final vol = (data['volume'] as num?)?.toDouble() ?? 1.0;
        ctrl.setVolume(vol.clamp(0.0, 1.0));
        break;
      case 'toggle_shuffle':
        ctrl.toggleShuffle();
        break;
      case 'toggle_repeat':
        ctrl.toggleRepeat();
        break;
      case 'toggle_like':
        if (ctrl.currentTrack != null) {
          await ctrl.toggleLikeTrack(ctrl.currentTrack!);
        }
        break;
      case 'jump_queue':
        final idx = (data['index'] as num?)?.toInt() ?? -1;
        if (idx >= 0 && idx < ctrl.queue.length) {
          await ctrl.jumpToQueueIndex(idx);
        }
        break;
      case 'search':
        final query = (data['query'] as String? ?? '').trim();
        if (query.isNotEmpty) {
          try {
            final res = await ctrl.repository.unifiedSearch(query);
            final tracksJson = res.tracks.take(20).map((t) => t.toJson()).toList();
            _sendEncryptedFromHost(
              {'evt': 'search_results', 'query': query, 'tracks': tracksJson},
              toPeerId: peerId,
              lanSocket: lanSocket,
            );
          } catch (_) {
            _sendEncryptedFromHost(
              {'evt': 'search_results', 'query': query, 'tracks': const []},
              toPeerId: peerId,
              lanSocket: lanSocket,
            );
          }
        }
        break;
      case 'play_track':
        if (data['track'] is Map<String, dynamic>) {
          final track = Track.fromJson(data['track'] as Map<String, dynamic>);
          await ctrl.playTrackItem(track);
        }
        break;
      case 'queue_track':
        if (data['track'] is Map<String, dynamic>) {
          final track = Track.fromJson(data['track'] as Map<String, dynamic>);
          ctrl.addToQueue(track);
        }
        break;
    }
    _broadcastStateToApprovedPeers();
  }

  void _broadcastStateToApprovedPeers() {
    if (!_isHostActive || _approvedPeers.isEmpty || _controller == null) return;
    final ctrl = _controller!;
    final track = ctrl.currentTrack;
    final lyrics = ctrl.lyricsData;
    final lines = lyrics?.lines.map((l) => l.text).toList() ?? const <String>[];
    final payload = {
      'evt': 'state_sync',
      'title': track?.title ?? 'Nothing Playing',
      'artist': track?.artistName ?? '',
      'coverUrl': track?.coverUrl,
      'isPlaying': ctrl.isPlaying,
      'positionMs': ctrl.positionMs,
      'durationMs': ctrl.durationMs,
      'volume': ctrl.volume,
      'isShuffle': ctrl.isShuffle,
      'repeatMode': ctrl.repeatMode.name,
      'lyricLines': lines,
      'activeLyricIndex': ctrl.activeLyricLineIndex,
      'queueIndex': ctrl.queueIndex,
      'isLiked': track != null && ctrl.isTrackLikedSync(track.id),
      'queuePreview': ctrl.queue
          .take(25)
          .map((t) => {'title': t.title, 'artist': t.artistName})
          .toList(),
    };
    _sendEncryptedFromHost(payload);
  }

  void _sendEncryptedFromHost(
    Map<String, dynamic> payload, {
    String? toPeerId,
    WebSocket? lanSocket,
  }) {
    final pairing = _hostPairing;
    if (pairing == null) return;
    _outboundSeq++;
    final env = PhoneRemoteCrypto.encryptEnvelope(
      keyB64: pairing.keyB64,
      sessionId: pairing.sessionId,
      seq: _outboundSeq,
      payload: payload,
    );
    final frame = jsonEncode({
      'type': 'remote_cipher',
      'sessionId': pairing.sessionId,
      if (toPeerId != null) 'toPeerId': toPeerId,
      ...env,
    });
    if (_isRelayConnected) {
      try {
        _relaySocket?.add(frame);
      } catch (_) {}
    }
    if (lanSocket != null) {
      try {
        lanSocket.add(frame);
      } catch (_) {}
    } else {
      for (final c in _lanClients.toList()) {
        try {
          c.add(frame);
        } catch (_) {}
      }
    }
  }

  /// Connects this device as a Phone Remote controller to a host using a scanned QR URI
  /// or compact pairing code (`SID.KEY@IP:PORT` or `SID.KEY`).
  /// Prefers direct local Wi-Fi LAN first, then falls back to the configured E2E Relay.
  Future<bool> connectAsRemote(
    String qrOrCode, {
    String? deviceName,
  }) async {
    final parsed = PhoneRemotePairingUri.parse(qrOrCode);
    if (parsed == null) {
      _status = 'error';
      _errorMessage = 'Invalid QR link or pairing code. Copy the full URI or SID.KEY code from your host.';
      notifyListeners();
      return false;
    }

    final resolvedDevName = (deviceName != null && deviceName.trim().isNotEmpty)
        ? deviceName.trim()
        : (Platform.isAndroid ? 'Android Phone' : Platform.localHostname);

    await stopAll();
    _clientPairing = parsed;
    _status = 'connecting';
    _errorMessage = null;
    notifyListeners();

    WebSocket? ws;
    bool viaLan = false;
    String? lanError;
    String? relayError;

    // 1. Prefer direct local Wi-Fi LAN (zero relay needed, lowest latency)
    if (parsed.lanAddress != null && parsed.lanAddress!.isNotEmpty) {
      try {
        ws = await WebSocket.connect('ws://${parsed.lanAddress}')
            .timeout(const Duration(seconds: 3));
        ws.pingInterval = const Duration(seconds: 20);
        viaLan = true;
      } catch (e) {
        lanError = e.toString();
      }
    }

    // 2. Fall back to Any-Network E2E Relay and verify `remote_joined` handshake
    if (ws == null) {
      final relayUrl = parsed.relayUrl.trim().isNotEmpty
          ? parsed.relayUrl.trim()
          : configuredRelayUrl;
      if (relayUrl.isEmpty) {
        _status = 'error';
        _errorMessage =
            'Could not reach host on local Wi-Fi (${parsed.lanAddress ?? 'no LAN address'}) and no relay URL is configured.';
        notifyListeners();
        return false;
      }

      try {
        final candidate =
            await WebSocket.connect(relayUrl).timeout(const Duration(seconds: 8));
        candidate.pingInterval = const Duration(seconds: 20);

        final joinCompleter = Completer<String?>(); // null = ok, non-null = error msg
        _relaySocket = candidate;
        candidate.listen(
          (msg) {
            if (msg is String) {
              try {
                final map = jsonDecode(msg);
                if (map is Map<String, dynamic>) {
                  if (map['type'] == 'remote_joined') {
                    if (!joinCompleter.isCompleted) joinCompleter.complete(null);
                    return;
                  }
                  if (map['type'] == 'remote_error') {
                    final err = map['message']?.toString() ?? 'Host session not found on relay.';
                    if (!joinCompleter.isCompleted) joinCompleter.complete(err);
                    _handleClientRawMessage(msg);
                    return;
                  }
                }
              } catch (_) {}
              _handleClientRawMessage(msg);
            }
          },
          onDone: () {
            if (!joinCompleter.isCompleted) {
              joinCompleter.complete('Relay closed connection before pairing completed.');
            }
            if (_relaySocket == candidate) {
              _relaySocket = null;
              _isClientConnected = false;
              _isClientApproved = false;
              _isRelayConnected = false;
              _activeTransport = 'Offline';
              if (_status != 'error') _status = 'idle';
              notifyListeners();
            }
          },
          onError: (e) {
            if (!joinCompleter.isCompleted) joinCompleter.complete('Relay error: $e');
            if (_relaySocket == candidate) {
              _isClientConnected = false;
              _isRelayConnected = false;
              _activeTransport = 'Offline';
              _status = 'error';
              _errorMessage = 'Connection dropped.';
              notifyListeners();
            }
          },
        );

        candidate.add(jsonEncode({
          'type': 'remote_join',
          'sessionId': parsed.sessionId,
        }));

        final joinErr = await joinCompleter.future.timeout(
          const Duration(seconds: 5),
          onTimeout: () =>
              'Relay server did not respond. Make sure both devices are on the same Wi-Fi (and Windows Firewall allows ArgonMusic), or deploy your ArgonMusic relay server.',
        );
        if (joinErr != null) {
          relayError = joinErr;
          try {
            await candidate.close();
          } catch (_) {}
          _relaySocket = null;
        } else {
          ws = candidate;
          _isRelayConnected = true;
        }
      } catch (e) {
        relayError = e.toString();
      }
    } else {
      // Attach listener for LAN WebSocket
      _relaySocket = ws;
      ws.listen(
        (msg) {
          if (msg is String) _handleClientRawMessage(msg);
        },
        onDone: () {
          if (_relaySocket == ws) {
            _relaySocket = null;
            _isClientConnected = false;
            _isClientApproved = false;
            _activeTransport = 'Offline';
            if (_status != 'error') _status = 'idle';
            notifyListeners();
          }
        },
        onError: (_) {
          if (_relaySocket == ws) {
            _isClientConnected = false;
            _activeTransport = 'Offline';
            _status = 'error';
            _errorMessage = 'LAN connection dropped.';
            notifyListeners();
          }
        },
      );
    }

    if (ws == null) {
      _status = 'error';
      if (lanError != null && relayError != null) {
        _errorMessage =
            'Could not connect via Wi-Fi LAN or Relay.\n• Same Wi-Fi: ensure both devices are on the same network & Windows Firewall allows ArgonMusic.\n• Across networks: deploy the relay in /relay and set its URL.\n($relayError)';
      } else {
        _errorMessage = relayError ?? lanError ?? 'Could not connect to host.';
      }
      notifyListeners();
      return false;
    }

    _isClientConnected = true;
    _activeTransport = viaLan ? 'LAN' : 'Relay';
    _status = 'awaiting_approval';
    notifyListeners();

    sendRemoteCommand({'cmd': 'pair_request', 'deviceName': resolvedDevName});

    // Resend pair_request once after 2.5s if host hasn't responded yet
    _pairRetryTimer?.cancel();
    _pairRetryTimer = Timer(const Duration(milliseconds: 2500), () {
      if (_isClientConnected && !_isClientApproved && _status == 'awaiting_approval') {
        sendRemoteCommand({'cmd': 'pair_request', 'deviceName': resolvedDevName});
      }
    });
    return true;
  }

  void _handleClientRawMessage(String raw) {
    final pairing = _clientPairing;
    if (pairing == null) return;
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      if (map['type'] == 'remote_error' || map['type'] == 'remote_host_offline') {
        _isClientConnected = false;
        _isClientApproved = false;
        _activeTransport = 'Offline';
        _status = 'error';
        _errorMessage = map['message'] as String? ?? 'Host disconnected or session expired.';
        try {
          _relaySocket?.close();
        } catch (_) {}
        _relaySocket = null;
        notifyListeners();
        return;
      }
      if (map['type'] != 'remote_cipher') return;
      final decrypted = PhoneRemoteCrypto.decryptEnvelope(
        keyB64: pairing.keyB64,
        sessionId: pairing.sessionId,
        nonceB64: map['nonce'] as String? ?? '',
        ciphertextB64: map['ciphertext'] as String? ?? '',
        macB64: map['mac'] as String? ?? '',
        seq: (map['seq'] as num?)?.toInt() ?? 0,
      );
      if (decrypted == null) return;

      final evt = decrypted['evt'] as String? ?? '';
      if (evt == 'pair_approved') {
        _pairRetryTimer?.cancel();
        _isClientApproved = true;
        _status = 'connected';
        notifyListeners();
      } else if (evt == 'pair_denied') {
        _pairRetryTimer?.cancel();
        _isClientConnected = false;
        _isClientApproved = false;
        _status = 'error';
        _errorMessage = 'Connection denied by host.';
        notifyListeners();
      } else if (evt == 'state_sync') {
        _remoteState = RemotePlaybackSnapshot.fromJson(decrypted);
        notifyListeners();
      } else if (evt == 'search_results') {
        final rawList = decrypted['tracks'] as List<dynamic>? ?? const [];
        _remoteSearchResults = rawList
            .whereType<Map<String, dynamic>>()
            .map(Track.fromJson)
            .toList();
        _isRemoteSearching = false;
        notifyListeners();
      }
    } catch (_) {}
  }

  void sendRemoteCommand(Map<String, dynamic> payload) {
    final pairing = _clientPairing;
    final ws = _relaySocket;
    if (pairing == null || ws == null) return;
    _outboundSeq++;
    final env = PhoneRemoteCrypto.encryptEnvelope(
      keyB64: pairing.keyB64,
      sessionId: pairing.sessionId,
      seq: _outboundSeq,
      payload: payload,
    );
    ws.add(jsonEncode({
      'type': 'remote_cipher',
      'sessionId': pairing.sessionId,
      ...env,
    }));
  }

  void sendRemoteSearch(String query) {
    if (query.trim().isEmpty) return;
    _isRemoteSearching = true;
    notifyListeners();
    sendRemoteCommand({'cmd': 'search', 'query': query.trim()});
  }

  void toggleLike() => sendRemoteCommand({'cmd': 'toggle_like'});

  void jumpToQueueIndex(int index) =>
      sendRemoteCommand({'cmd': 'jump_queue', 'index': index});

  Future<void> stopAll() async {
    _stateSyncTimer?.cancel();
    _stateSyncTimer = null;
    _relayReconnectTimer?.cancel();
    _relayReconnectTimer = null;
    _pairRetryTimer?.cancel();
    _pairRetryTimer = null;
    _controller?.removeListener(_broadcastStateToApprovedPeers);
    try {
      await _relaySocket?.close();
    } catch (_) {}
    _relaySocket = null;
    for (final c in _lanClients.toList()) {
      try {
        await c.close();
      } catch (_) {}
    }
    _lanClients.clear();
    try {
      await _lanServer?.close(force: true);
    } catch (_) {}
    _lanServer = null;
    _isHostActive = false;
    _isClientConnected = false;
    _isClientApproved = false;
    _isRelayConnected = false;
    _activeTransport = 'Offline';
    _relayStatusMessage = null;
    _pendingDevices.clear();
    _approvedPeers.clear();
    _lastSeqByPeer.clear();
    _status = 'idle';
    notifyListeners();
  }

  /// Ranks local IPv4 interfaces to pick the real physical Wi-Fi / Ethernet LAN IP
  /// instead of WSL2, Hyper-V, VirtualBox, VMware, Docker, or VPN virtual adapters.
  static Future<String?> _discoverLanIp() async {
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      final candidates = <({String ip, int score})>[];
      const virtualHints = [
        'vethernet',
        'wsl',
        'hyper-v',
        'docker',
        'virtualbox',
        'vmware',
        'vbox',
        'tailscale',
        'zerotier',
        'hamachi',
        'wg',
        'tun',
        'tap',
        'nordlynx',
      ];
      for (final iface in interfaces) {
        final nameLower = iface.name.toLowerCase();
        final isVirtual = virtualHints.any(nameLower.contains);
        final isWifiOrEth = nameLower.contains('wi-fi') ||
            nameLower.contains('wifi') ||
            nameLower.contains('wlan') ||
            nameLower.contains('ethernet') ||
            nameLower.startsWith('en') ||
            nameLower.startsWith('eth');
        for (final addr in iface.addresses) {
          final ip = addr.address;
          if (addr.isLoopback || ip.startsWith('169.254.')) continue;
          int score = 0;
          if (!isVirtual) score += 50;
          if (isWifiOrEth) score += 25;
          if (ip.startsWith('192.168.')) {
            score += 30;
          } else if (ip.startsWith('10.')) {
            score += 20;
          } else if (ip.startsWith('172.')) {
            score += 5;
          }
          candidates.add((ip: ip, score: score));
        }
      }
      if (candidates.isEmpty) return null;
      candidates.sort((a, b) => b.score.compareTo(a.score));
      return candidates.first.ip;
    } catch (_) {}
    return null;
  }
}
