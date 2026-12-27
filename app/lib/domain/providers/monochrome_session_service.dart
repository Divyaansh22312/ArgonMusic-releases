import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:desktop_webview_window/desktop_webview_window.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:webview_flutter/webview_flutter.dart';

import '../../core/settings/app_settings.dart';
import '../../core/theme/argon_theme.dart';
import '../../core/theme/argon_typography.dart';

/// Manages the user-verified Monochrome v2 Lossless FLAC playback session.
///
/// Monochrome's official streaming backend (`apiv2.monochrome.st`) unlocks
/// direct lossless FLAC streams (`/default/track/{id}?s={session}`) for
/// several hours after the user completes a single interactive verification
/// check at `https://monochrome.st/challenge` inside a visible UI window.
class MonochromeSessionService extends ChangeNotifier {
  static final MonochromeSessionService instance = MonochromeSessionService._();
  MonochromeSessionService._();

  static const String sessionEndpoint = 'https://apiv2.monochrome.st/session';
  static const String challengeUrl = 'https://monochrome.st/challenge';
  static const int _renewMarginSecs = 15 * 60;

  String _session = '';
  int _expiresEpochSec = 0;
  bool _verificationNeeded = false;
  bool _initialized = false;
  http.Client _http = http.Client();

  String get session => _session;
  int get expiresEpochSec => _expiresEpochSec;
  bool get verificationNeeded => _verificationNeeded;

  bool get hasValidSession {
    if (_session.isEmpty) return false;
    final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    if (_expiresEpochSec <= 0) return true;
    return (_expiresEpochSec - _renewMarginSecs) > nowSec;
  }

  String get statusLabel {
    if (hasValidSession) {
      final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      final remainingMins = ((_expiresEpochSec - nowSec) / 60).round();
      if (_expiresEpochSec > 0 && remainingMins > 0) {
        final hrs = remainingMins ~/ 60;
        final mins = remainingMins % 60;
        return hrs > 0
            ? 'Lossless Active (${hrs}h ${mins}m left)'
            : 'Lossless Active (${mins}m left)';
      }
      return 'Lossless Session Active';
    }
    return 'Verification required to unlock FLAC streams';
  }

  @visibleForTesting
  void setHttpClientForTesting(http.Client client) {
    _http = client;
  }

  @visibleForTesting
  void setSessionForTesting(String session, {int? expiresEpochSec}) {
    _session = session;
    _expiresEpochSec = expiresEpochSec ??
        ((DateTime.now().millisecondsSinceEpoch ~/ 1000) + 7200);
    _verificationNeeded = session.isEmpty;
    notifyListeners();
  }

  Future<void> init() async {
    if (_initialized || Platform.environment.containsKey('FLUTTER_TEST')) {
      _initialized = true;
      return;
    }
    _initialized = true;
    try {
      final file = _sessionFile();
      if (file != null && file.existsSync()) {
        final raw = await file.readAsString();
        final map = jsonDecode(raw);
        if (map is Map<String, dynamic>) {
          _session = (map['session'] ?? '').toString();
          _expiresEpochSec = (map['expires'] is num) ? (map['expires'] as num).toInt() : 0;
          if (!hasValidSession) {
            _session = '';
            _expiresEpochSec = 0;
          }
          notifyListeners();
        }
      }
    } catch (e) {
      debugPrint('[MonochromeSession] Load note: $e');
    }
  }

  File? _sessionFile() {
    final dir = AppSettings.cachedSupportDirPath;
    if (dir == null || dir.isEmpty) return null;
    return File(p.join(dir, 'monochrome_session.json'));
  }

  Future<void> _persist() async {
    if (Platform.environment.containsKey('FLUTTER_TEST')) return;
    try {
      final file = _sessionFile();
      if (file == null) return;
      await file.writeAsString(jsonEncode({
        'session': _session,
        'expires': _expiresEpochSec,
      }));
    } catch (e) {
      debugPrint('[MonochromeSession] Persist note: $e');
    }
  }

  void markVerificationNeeded() {
    if (!_verificationNeeded) {
      _verificationNeeded = true;
      notifyListeners();
    }
  }

  void clearSession() {
    _session = '';
    _expiresEpochSec = 0;
    _verificationNeeded = true;
    unawaited(_persist());
    notifyListeners();
  }

  /// Appends `?s=<session>` to Monochrome streaming URLs when a valid session exists.
  String attachSession(String rawUrl) {
    if (!hasValidSession) return rawUrl;
    final uri = Uri.tryParse(rawUrl);
    if (uri == null) return rawUrl;
    final qp = Map<String, String>.from(uri.queryParameters);
    qp['s'] = _session;
    return uri.replace(queryParameters: qp).toString();
  }

  /// Exchanges a user-completed verification token for a Monochrome FLAC playback session.
  Future<bool> exchangeChallengeToken(String token) async {
    final cleanToken = token.trim();
    if (cleanToken.isEmpty) return false;
    try {
      final resp = await _http
          .post(
            Uri.parse(sessionEndpoint),
            headers: const {
              'Content-Type': 'application/json',
              'Accept': 'application/json',
            },
            body: jsonEncode({'token': cleanToken}),
          )
          .timeout(const Duration(seconds: 10));
      if (resp.statusCode >= 200 && resp.statusCode < 300) {
        final decoded = jsonDecode(resp.body);
        if (decoded is Map<String, dynamic>) {
          final sess = (decoded['session'] ?? '').toString().trim();
          final exp = (decoded['expires'] is num)
              ? (decoded['expires'] as num).toInt()
              : ((DateTime.now().millisecondsSinceEpoch ~/ 1000) + 4 * 3600);
          if (sess.isNotEmpty) {
            _session = sess;
            _expiresEpochSec = exp;
            _verificationNeeded = false;
            await _persist();
            notifyListeners();
            return true;
          }
        }
      }
    } catch (e) {
      debugPrint('[MonochromeSession] Token exchange error: $e');
    }
    return false;
  }

  /// Opens a visible interactive verification UI so the user can complete
  /// Monochrome's playback check directly and unlock Lossless FLAC streams.
  Future<bool> openInteractiveVerification(BuildContext context) async {
    if (!kIsWeb && Platform.isWindows) {
      return _openWindowsVerification(context);
    }
    if (!kIsWeb && (Platform.isAndroid || Platform.isIOS)) {
      final result = await showDialog<bool>(
        context: context,
        barrierDismissible: true,
        builder: (_) => const _MobileMonochromeVerifyDialog(),
      );
      return result == true;
    }
    return false;
  }

  Future<bool> _openWindowsVerification(BuildContext context) async {
    final completer = Completer<bool>();
    HttpServer? server;
    Webview? webview;

    try {
      final available = await WebviewWindow.isWebviewAvailable();
      if (!available) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Microsoft Edge WebView2 is required to verify Lossless FLAC on Windows.'),
            ),
          );
        }
        return false;
      }

      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final port = server.port;

      server.listen((HttpRequest req) async {
        try {
          if (req.uri.path == '/' || req.uri.path == '/verify') {
            req.response.headers.contentType = ContentType.html;
            req.response.write(_windowsBridgeHtml(port));
            await req.response.close();
            return;
          }
          if (req.uri.path == '/token' && req.method == 'POST') {
            final body = await utf8.decoder.bind(req).join();
            final json = jsonDecode(body);
            final tok = (json is Map ? json['token'] : null)?.toString() ?? '';
            final ok = await exchangeChallengeToken(tok);
            req.response.headers.contentType = ContentType.json;
            req.response.write(jsonEncode({'ok': ok}));
            await req.response.close();
            if (!completer.isCompleted) {
              completer.complete(ok);
            }
            try {
              webview?.close();
            } catch (_) {}
            return;
          }
          req.response.statusCode = 404;
          await req.response.close();
        } catch (_) {
          try {
            await req.response.close();
          } catch (_) {}
        }
      });

      webview = await WebviewWindow.create(
        configuration: CreateConfiguration(
          windowWidth: 460,
          windowHeight: 360,
          title: 'ArgonMusic — Verify Lossless FLAC Session',
        ),
      );
      webview.onClose.then((_) {
        if (!completer.isCompleted) {
          completer.complete(hasValidSession);
        }
      });
      webview.launch('http://127.0.0.1:$port/verify');

      return await completer.future.timeout(
        const Duration(seconds: 90),
        onTimeout: () => hasValidSession,
      );
    } catch (e) {
      debugPrint('[MonochromeSession] Windows verify error: $e');
      return false;
    } finally {
      try {
        webview?.close();
      } catch (_) {}
      try {
        await server?.close(force: true);
      } catch (_) {}
    }
  }

  static String _windowsBridgeHtml(int port) => '''
<!doctype html>
<html>
<head>
  <meta charset="utf-8" />
  <title>Verify Lossless FLAC</title>
  <style>
    body {
      margin: 0; padding: 24px; background: #0B1210; color: #F1F5F3;
      font-family: "Segoe UI", system-ui, sans-serif;
      display: flex; flex-direction: column; align-items: center; justify-content: center;
      min-height: calc(100vh - 48px); text-align: center;
    }
    h2 { margin: 0 0 8px; font-size: 18px; font-weight: 700; }
    p { margin: 0 0 18px; font-size: 13px; color: #9BB0A6; max-width: 340px; line-height: 1.45; }
    iframe {
      width: 320px; height: 90px; border: 0; border-radius: 12px;
      background: #14211C;
    }
    #status { margin-top: 14px; font-size: 12.5px; color: #36C98A; font-weight: 600; }
  </style>
</head>
<body>
  <h2>Unlock Lossless FLAC</h2>
  <p>Complete this quick check below to unlock direct 16-bit/24-bit Lossless FLAC playback in ArgonMusic.</p>
  <iframe id="cf" src="$challengeUrl" title="Playback verification"></iframe>
  <div id="status">Waiting for verification...</div>
  <script>
    window.addEventListener('message', async (e) => {
      if (e.origin !== 'https://monochrome.st') return;
      const d = e.data;
      if (!d || d.type !== 'monochrome-challenge') return;
      if (d.state === 'done' && typeof d.token === 'string') {
        document.getElementById('status').textContent = 'Activating lossless session...';
        try {
          const r = await fetch('http://127.0.0.1:$port/token', {
            method: 'POST',
            headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify({ token: d.token })
          });
          const res = await r.json();
          document.getElementById('status').textContent = res.ok
            ? 'Lossless FLAC unlocked! Closing...'
            : 'Session exchange failed. Please try again.';
        } catch (err) {
          document.getElementById('status').textContent = 'Connection error. Please retry.';
        }
      } else if (d.state === 'error') {
        document.getElementById('status').textContent = 'Verification error. Please reload.';
      }
    });
  </script>
</body>
</html>
''';
}

class _MobileMonochromeVerifyDialog extends StatefulWidget {
  const _MobileMonochromeVerifyDialog();

  @override
  State<_MobileMonochromeVerifyDialog> createState() =>
      _MobileMonochromeVerifyDialogState();
}

class _MobileMonochromeVerifyDialogState
    extends State<_MobileMonochromeVerifyDialog> {
  late final WebViewController _webCtrl;
  String _status = 'Complete the quick check below to unlock Lossless FLAC.';
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _webCtrl = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0xFF0B1210))
      ..addJavaScriptChannel(
        'ArgonMonoChallenge',
        onMessageReceived: (msg) async {
          if (_busy) return;
          setState(() {
            _busy = true;
            _status = 'Activating Lossless FLAC session...';
          });
          final ok = await MonochromeSessionService.instance
              .exchangeChallengeToken(msg.message);
          if (!mounted) return;
          if (ok) {
            Navigator.of(context).pop(true);
          } else {
            setState(() {
              _busy = false;
              _status = 'Could not activate session. Please try again.';
            });
          }
        },
      )
      ..loadHtmlString(_mobileBridgeHtml(), baseUrl: 'https://monochrome.st/');
  }

  static String _mobileBridgeHtml() => '''
<!doctype html>
<html>
<head>
  <meta name="viewport" content="width=device-width, initial-scale=1.0" />
  <style>
    body {
      margin: 0; padding: 12px; background: #0B1210; color: #F1F5F3;
      display: flex; align-items: center; justify-content: center;
      min-height: 160px; font-family: system-ui, sans-serif;
    }
    iframe { width: 300px; height: 86px; border: 0; background: transparent; }
  </style>
</head>
<body>
  <iframe src="${MonochromeSessionService.challengeUrl}" title="Playback verification"></iframe>
  <script>
    window.addEventListener('message', (e) => {
      if (e.origin !== 'https://monochrome.st') return;
      const d = e.data;
      if (d && d.type === 'monochrome-challenge' && d.state === 'done' && typeof d.token === 'string') {
        ArgonMonoChallenge.postMessage(d.token);
      }
    });
  </script>
</body>
</html>
''';

  @override
  Widget build(BuildContext context) {
    final theme = ArgonTheme.of(context);
    return Dialog(
      backgroundColor: theme.surfaceCard,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: BorderSide(color: theme.borderSubtle),
      ),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.high_quality_rounded, color: theme.accent, size: 22),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Unlock Lossless FLAC',
                    style: TextStyle(
                      fontFamily: ArgonTypography.fontFamily,
                      color: theme.textPrimary,
                      fontSize: 16.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                IconButton(
                  icon: Icon(Icons.close_rounded, color: theme.textSecondary, size: 20),
                  onPressed: () => Navigator.of(context).pop(false),
                ),
              ],
            ),
            Text(
              _status,
              style: TextStyle(
                fontFamily: ArgonTypography.fontFamily,
                color: theme.textSecondary,
                fontSize: 12.5,
              ),
            ),
            const SizedBox(height: 14),
            ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: SizedBox(
                height: 180,
                child: WebViewWidget(controller: _webCtrl),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
