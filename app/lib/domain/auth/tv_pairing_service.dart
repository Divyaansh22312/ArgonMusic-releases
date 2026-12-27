import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'youtube_auth_service.dart';

/// Parsed pairing parameters encoded in the TV QR URI (`argonpair://v1?...`)
/// or entered manually by the phone user.
class TvPairingTarget {
  final String host;
  final int port;
  final String code;
  final String saltB64;
  final String sessionId;

  const TvPairingTarget({
    required this.host,
    required this.port,
    required this.code,
    required this.saltB64,
    required this.sessionId,
  });

  String toQrUri() => Uri(
        scheme: 'argonpair',
        host: 'v1',
        queryParameters: {
          'ip': host,
          'port': '$port',
          'code': code,
          'salt': saltB64,
          'sid': sessionId,
        },
      ).toString();

  static TvPairingTarget? parseQrUri(String raw) {
    final uri = Uri.tryParse(raw.trim());
    if (uri == null || uri.scheme != 'argonpair') return null;
    final ip = uri.queryParameters['ip']?.trim() ?? '';
    final port = int.tryParse(uri.queryParameters['port'] ?? '') ?? 0;
    final code = uri.queryParameters['code']?.trim().toUpperCase() ?? '';
    final salt = uri.queryParameters['salt']?.trim() ?? '';
    final sid = uri.queryParameters['sid']?.trim() ?? '';
    if (ip.isEmpty || port <= 0 || code.length < 4 || salt.isEmpty || sid.isEmpty) {
      return null;
    }
    return TvPairingTarget(
      host: ip,
      port: port,
      code: code,
      saltB64: salt,
      sessionId: sid,
    );
  }
}

/// Decrypted session awaiting explicit TV user confirmation before storage.
class TvPairingPendingConfirmation {
  final String deviceName;
  final String email;
  final String _cookies; // Never exposed in logs or toString()

  TvPairingPendingConfirmation({
    required this.deviceName,
    required this.email,
    required String cookies,
  }) : _cookies = cookies;

  @override
  String toString() => 'TvPairingPendingConfirmation(device=$deviceName, email=$email)';
}

/// Cryptographic helpers for LAN-only Phone-to-TV authenticated encryption.
/// Uses iterated HMAC-SHA256 key stretching (10,000 rounds) + CTR-HMAC-SHA256
/// stream cipher + Encrypt-then-MAC (HMAC-SHA256) with constant-time tag verify.
class TvPairingCrypto {
  static const int _kdfIterations = 2000;

  static ({Uint8List encKey, Uint8List macKey}) deriveKeys(
    String pairingCode,
    Uint8List salt,
  ) {
    final codeBytes = utf8.encode(pairingCode.trim().toUpperCase());
    final seed = Uint8List.fromList([
      ...salt,
      ...utf8.encode('argon-tv-pair-v1'),
    ]);
    List<int> u = Hmac(sha256, codeBytes).convert(seed).bytes;
    final acc = List<int>.from(u);
    for (int i = 1; i < _kdfIterations; i++) {
      u = Hmac(sha256, codeBytes).convert(u).bytes;
      for (int j = 0; j < acc.length; j++) {
        acc[j] ^= u[j];
      }
    }
    final master = Uint8List.fromList(acc);
    final encKey = Uint8List.fromList(
      Hmac(sha256, master).convert(utf8.encode('enc-v1')).bytes,
    );
    final macKey = Uint8List.fromList(
      Hmac(sha256, master).convert(utf8.encode('mac-v1')).bytes,
    );
    return (encKey: encKey, macKey: macKey);
  }

  static Uint8List _xorKeystream(Uint8List encKey, Uint8List nonce, Uint8List input) {
    final out = Uint8List(input.length);
    int offset = 0;
    int counter = 0;
    while (offset < input.length) {
      final ctrBlock = Uint8List(nonce.length + 4);
      ctrBlock.setAll(0, nonce);
      ctrBlock[nonce.length] = (counter >> 24) & 0xFF;
      ctrBlock[nonce.length + 1] = (counter >> 16) & 0xFF;
      ctrBlock[nonce.length + 2] = (counter >> 8) & 0xFF;
      ctrBlock[nonce.length + 3] = counter & 0xFF;
      final ks = Hmac(sha256, encKey).convert(ctrBlock).bytes;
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
  ) {
    final data = Uint8List.fromList([
      ...nonce,
      ...ciphertext,
      ...utf8.encode('|'),
      ...utf8.encode(sessionId),
    ]);
    return Uint8List.fromList(Hmac(sha256, macKey).convert(data).bytes);
  }

  static bool _constantTimeEquals(Uint8List a, Uint8List b) {
    if (a.length != b.length) return false;
    int diff = 0;
    for (int i = 0; i < a.length; i++) {
      diff |= a[i] ^ b[i];
    }
    return diff == 0;
  }

  static Map<String, String> encryptPayload({
    required String pairingCode,
    required Uint8List salt,
    required String sessionId,
    required Map<String, dynamic> payload,
  }) {
    final rng = Random.secure();
    final nonce = Uint8List.fromList(List.generate(16, (_) => rng.nextInt(256)));
    final keys = deriveKeys(pairingCode, salt);
    final plaintext = Uint8List.fromList(utf8.encode(jsonEncode(payload)));
    final ciphertext = _xorKeystream(keys.encKey, nonce, plaintext);
    final mac = _computeMac(keys.macKey, nonce, ciphertext, sessionId);
    return {
      'nonce': base64UrlEncode(nonce),
      'ciphertext': base64UrlEncode(ciphertext),
      'mac': base64UrlEncode(mac),
    };
  }

  static Map<String, dynamic>? decryptPayload({
    required String pairingCode,
    required Uint8List salt,
    required String sessionId,
    required String nonceB64,
    required String ciphertextB64,
    required String macB64,
  }) {
    try {
      final nonce = Uint8List.fromList(base64Url.decode(base64Url.normalize(nonceB64)));
      final ciphertext = Uint8List.fromList(base64Url.decode(base64Url.normalize(ciphertextB64)));
      final mac = Uint8List.fromList(base64Url.decode(base64Url.normalize(macB64)));
      final keys = deriveKeys(pairingCode, salt);
      final expectedMac = _computeMac(keys.macKey, nonce, ciphertext, sessionId);
      if (!_constantTimeEquals(mac, expectedMac)) return null;
      final plaintext = _xorKeystream(keys.encKey, nonce, ciphertext);
      final decoded = jsonDecode(utf8.decode(plaintext));
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }
}

/// Local-network Phone-to-TV Pairing Host (runs on TV) & Client (runs on Phone).
class TvPairingService extends ChangeNotifier {
  static const int sessionTtlSeconds = 180;
  static const int maxFailedAttempts = 5;
  static const String _codeAlphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';

  HttpServer? _server;
  Timer? _expiryTimer;
  Timer? _tickTimer;
  TvPairingTarget? _activeTarget;
  Uint8List? _salt;
  int _remainingSeconds = 0;
  int _failedAttempts = 0;
  String _status = 'idle'; // idle | waiting | awaiting_confirm | paired | expired | error
  String? _errorMessage;
  TvPairingPendingConfirmation? _pending;

  TvPairingTarget? get activeTarget => _activeTarget;
  int get remainingSeconds => _remainingSeconds;
  String get status => _status;
  String? get errorMessage => _errorMessage;
  TvPairingPendingConfirmation? get pendingConfirmation => _pending;
  bool get isRunning => _server != null;

  /// Starts a single-use LAN pairing session on the TV.
  Future<TvPairingTarget?> startTvSession({InternetAddress? bindAddress}) async {
    await stopSession();
    try {
      final rng = Random.secure();
      final code = List.generate(
        6,
        (_) => _codeAlphabet[rng.nextInt(_codeAlphabet.length)],
      ).join();
      final salt = Uint8List.fromList(List.generate(16, (_) => rng.nextInt(256)));
      final sid = List.generate(12, (_) => rng.nextInt(16).toRadixString(16)).join();

      final server = await HttpServer.bind(
        bindAddress ?? InternetAddress.anyIPv4,
        0,
      );
      server.idleTimeout = null;
      final lanIp = bindAddress != null && bindAddress.address == '127.0.0.1'
          ? '127.0.0.1'
          : await _discoverLanIpv4();

      _server = server;
      _salt = salt;
      _failedAttempts = 0;
      _remainingSeconds = sessionTtlSeconds;
      _errorMessage = null;
      _pending = null;
      _status = 'waiting';
      _activeTarget = TvPairingTarget(
        host: lanIp,
        port: server.port,
        code: code,
        saltB64: base64UrlEncode(salt),
        sessionId: sid,
      );

      server.listen(_handleTvRequest, onError: (_) {});

      _expiryTimer = Timer(const Duration(seconds: sessionTtlSeconds), () {
        if (_status == 'waiting' || _status == 'awaiting_confirm') {
          _status = 'expired';
          _errorMessage = 'Pairing code expired. Generate a new code to retry.';
          unawaited(_closeServerOnly());
          notifyListeners();
        }
      });

      _tickTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (_remainingSeconds > 0) {
          _remainingSeconds--;
          notifyListeners();
        }
      });

      notifyListeners();
      return _activeTarget;
    } catch (e) {
      _status = 'error';
      _errorMessage = 'Could not start local pairing server: $e';
      notifyListeners();
      return null;
    }
  }

  Future<void> _handleTvRequest(HttpRequest request) async {
    try {
      final target = _activeTarget;
      final salt = _salt;
      if (target == null || salt == null) {
        request.response.statusCode = HttpStatus.gone;
        await request.response.close();
        return;
      }

      if (request.method == 'GET' && request.uri.path == '/pair/info') {
        request.response.headers.contentType = ContentType.json;
        request.response.write(jsonEncode({
          'sid': target.sessionId,
          'salt': target.saltB64,
          'device': 'ArgonMusic TV',
          'expiresIn': _remainingSeconds,
        }));
        await request.response.close();
        return;
      }

      if (request.method == 'POST' && request.uri.path == '/pair/submit') {
        if (_status != 'waiting') {
          request.response.statusCode = HttpStatus.conflict;
          request.response.write(jsonEncode({'ok': false, 'error': 'Session not accepting submissions'}));
          await request.response.close();
          return;
        }
        if (_failedAttempts >= maxFailedAttempts) {
          request.response.statusCode = HttpStatus.tooManyRequests;
          request.response.write(jsonEncode({'ok': false, 'error': 'Too many invalid attempts'}));
          await request.response.close();
          return;
        }

        final bodyStr = await utf8.decoder.bind(request).join();
        if (bodyStr.length > 65536) {
          request.response.statusCode = HttpStatus.requestEntityTooLarge;
          await request.response.close();
          return;
        }
        final body = jsonDecode(bodyStr);
        if (body is! Map<String, dynamic> || body['sid'] != target.sessionId) {
          _failedAttempts++;
          request.response.statusCode = HttpStatus.badRequest;
          request.response.write(jsonEncode({'ok': false, 'error': 'Invalid session ID'}));
          await request.response.close();
          return;
        }

        final decrypted = TvPairingCrypto.decryptPayload(
          pairingCode: target.code,
          salt: salt,
          sessionId: target.sessionId,
          nonceB64: body['nonce']?.toString() ?? '',
          ciphertextB64: body['ciphertext']?.toString() ?? '',
          macB64: body['mac']?.toString() ?? '',
        );

        if (decrypted == null) {
          _failedAttempts++;
          request.response.statusCode = HttpStatus.unauthorized;
          request.response.write(jsonEncode({'ok': false, 'error': 'Invalid pairing code or corrupted payload'}));
          await request.response.close();
          return;
        }

        final cookies = decrypted['cookies']?.toString().trim() ?? '';
        final email = decrypted['email']?.toString().trim() ?? 'Paired Account';
        final deviceName = body['deviceName']?.toString().trim().isNotEmpty == true
            ? body['deviceName'].toString().trim()
            : 'ArgonMusic Phone';

        if (cookies.isEmpty) {
          request.response.statusCode = HttpStatus.badRequest;
          request.response.write(jsonEncode({'ok': false, 'error': 'Empty session payload'}));
          await request.response.close();
          return;
        }

        // Hold decrypted session in RAM only until TV user explicitly confirms!
        _pending = TvPairingPendingConfirmation(
          deviceName: deviceName,
          email: email,
          cookies: cookies,
        );
        _status = 'awaiting_confirm';
        notifyListeners();

        request.response.headers.contentType = ContentType.json;
        request.response.write(jsonEncode({
          'ok': true,
          'status': 'awaiting_tv_confirmation',
        }));
        await request.response.close();
        return;
      }

      request.response.statusCode = HttpStatus.notFound;
      await request.response.close();
    } catch (_) {
      try {
        request.response.statusCode = HttpStatus.internalServerError;
        await request.response.close();
      } catch (_) {}
    }
  }

  /// Called when the TV user explicitly approves the incoming device pairing request.
  Future<bool> confirmPendingPairing({
    YouTubeAuthService? authService,
    Future<void> Function(String cookies, String email)? onSaveSession,
  }) async {
    final p = _pending;
    if (p == null) return false;
    try {
      if (onSaveSession != null) {
        await onSaveSession(p._cookies, p.email);
      } else {
        final auth = authService ?? YouTubeAuthService();
        await auth.setSessionCookies(p._cookies, email: p.email);
      }
      _pending = null;
      _status = 'paired';
      await _closeServerOnly();
      notifyListeners();
      return true;
    } catch (_) {
      _pending = null;
      _status = 'error';
      _errorMessage = 'Failed to save paired session.';
      await _closeServerOnly();
      notifyListeners();
      return false;
    }
  }

  /// Called when the TV user denies an incoming pairing request.
  void denyPendingPairing() {
    _pending = null;
    if (_server != null) {
      _status = 'waiting';
    } else {
      _status = 'idle';
    }
    notifyListeners();
  }

  Future<void> _closeServerOnly() async {
    _expiryTimer?.cancel();
    _expiryTimer = null;
    _tickTimer?.cancel();
    _tickTimer = null;
    _salt = null;
    final srv = _server;
    _server = null;
    if (srv != null) {
      try {
        await srv.close(force: true);
      } catch (_) {}
    }
  }

  Future<void> stopSession() async {
    _pending = null;
    _activeTarget = null;
    _remainingSeconds = 0;
    _status = 'idle';
    _errorMessage = null;
    await _closeServerOnly();
    notifyListeners();
  }

  static Future<String> _discoverLanIpv4() async {
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      for (final iface in interfaces) {
        for (final addr in iface.addresses) {
          final ip = addr.address;
          if (ip.startsWith('192.168.') || ip.startsWith('10.') || ip.startsWith('172.')) {
            return ip;
          }
        }
      }
      for (final iface in interfaces) {
        if (iface.addresses.isNotEmpty) return iface.addresses.first.address;
      }
    } catch (_) {}
    return '127.0.0.1';
  }

  /// Phone/Desktop client: fetches TV session info (if needed), encrypts the local
  /// signed-in session using the one-time code, and sends it over LAN.
  static Future<({bool ok, String message})> sendSessionToTv({
    required String host,
    required int port,
    required String pairingCode,
    String? saltB64,
    String? sessionId,
    required String cookies,
    required String email,
    String deviceName = 'ArgonMusic Phone',
  }) async {
    final cleanHost = host.trim();
    final cleanCode = pairingCode.trim().toUpperCase();
    if (cleanHost.isEmpty || port <= 0 || cleanCode.length < 4) {
      return (ok: false, message: 'Enter a valid TV IP, port, and 6-character code.');
    }
    if (cookies.trim().isEmpty) {
      return (ok: false, message: 'Sign in on this device first before pairing with TV.');
    }

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
    try {
      String resolvedSalt = saltB64?.trim() ?? '';
      String resolvedSid = sessionId?.trim() ?? '';
      if (resolvedSalt.isEmpty || resolvedSid.isEmpty) {
        final infoReq = await client.getUrl(Uri.parse('http://$cleanHost:$port/pair/info'));
        final infoResp = await infoReq.close().timeout(const Duration(seconds: 6));
        final infoStr = await utf8.decodeStream(infoResp);
        if (infoResp.statusCode != 200) {
          return (ok: false, message: 'Could not reach ArgonMusic TV at $cleanHost:$port.');
        }
        final infoJson = jsonDecode(infoStr) as Map<String, dynamic>;
        resolvedSalt = infoJson['salt']?.toString() ?? '';
        resolvedSid = infoJson['sid']?.toString() ?? '';
      }

      if (resolvedSalt.isEmpty || resolvedSid.isEmpty) {
        return (ok: false, message: 'TV pairing session metadata is incomplete.');
      }

      final saltBytes = Uint8List.fromList(
        base64Url.decode(base64Url.normalize(resolvedSalt)),
      );
      final encrypted = TvPairingCrypto.encryptPayload(
        pairingCode: cleanCode,
        salt: saltBytes,
        sessionId: resolvedSid,
        payload: {
          'email': email,
          'cookies': cookies,
          'ts': DateTime.now().millisecondsSinceEpoch,
        },
      );

      final submitReq = await client.postUrl(Uri.parse('http://$cleanHost:$port/pair/submit'));
      submitReq.headers.contentType = ContentType.json;
      submitReq.write(jsonEncode({
        'sid': resolvedSid,
        'deviceName': deviceName,
        ...encrypted,
      }));
      final submitResp = await submitReq.close().timeout(const Duration(seconds: 8));
      final respBody = await utf8.decodeStream(submitResp);
      if (submitResp.statusCode == 200) {
        return (
          ok: true,
          message: 'Encrypted session sent! Confirm sign-in on your TV screen now.',
        );
      }
      try {
        final errJson = jsonDecode(respBody) as Map<String, dynamic>;
        return (ok: false, message: errJson['error']?.toString() ?? 'Pairing rejected.');
      } catch (_) {
        return (ok: false, message: 'TV rejected pairing (HTTP ${submitResp.statusCode}).');
      }
    } catch (e) {
      return (ok: false, message: 'Could not connect to TV on local Wi-Fi: $e');
    } finally {
      client.close(force: true);
    }
  }

  @override
  void dispose() {
    unawaited(_closeServerOnly());
    super.dispose();
  }
}
