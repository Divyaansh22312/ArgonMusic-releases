import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:desktop_webview_window/desktop_webview_window.dart';
import '../../core/services/rust_service.dart';
import '../../src/rust/api/ytm.dart';
import '../../presentation/widgets/account/mobile_auth_dialog.dart';

class YouTubeAuthService extends ChangeNotifier {
  static final YouTubeAuthService _instance = YouTubeAuthService._internal();
  factory YouTubeAuthService() => _instance;

  YouTubeAuthService._internal();

  bool _isAuthenticated = false;
  String? _userEmail;
  String? _activeCookies;
  bool _isLoading = false;
  String? _lastSignInError;
  final List<Map<String, String>> _savedAccounts = [];
  final List<VoidCallback> _onAuthenticatedCallbacks = [];

  static const String desktopSignInUrl =
      'https://accounts.google.com/ServiceLogin?ltmpl=music&service=youtube&uilel=3&passive=true&continue=https%3A%2F%2Fwww.youtube.com%2Fsignin%3Faction_handle_signin%3Dtrue%26app%3Ddesktop%26hl%3Den%26next%3Dhttps%253A%252F%252Fmusic.youtube.com%252F';

  static const String mobileSignInUrl =
      'https://accounts.google.com/ServiceLogin?ltmpl=music&service=youtube&uilel=3&passive=true&continue=https%3A%2F%2Fwww.youtube.com%2Fsignin%3Faction_handle_signin%3Dtrue%26app%3Dmobile%26hl%3Den%26next%3Dhttps%253A%252F%252Fmusic.youtube.com%252F';

  static const String alternateSignInUrl =
      'https://accounts.google.com/v3/signin/identifier?service=youtube&continue=https%3A%2F%2Fmusic.youtube.com%2F&flowName=GlifWebSignIn&flowEntry=ServiceLogin';

  static String? _cachedSupportDirPath;

  static void setCachedSupportDir(String path) {
    _cachedSupportDirPath = path;
  }

  static String? get cachedSupportDirPath => _cachedSupportDirPath;

  bool get isAuthenticated => _isAuthenticated;
  String? get userEmail => _userEmail;
  String? get activeCookies => _activeCookies;
  bool get isLoading => _isLoading;
  String? get lastSignInError => _lastSignInError;
  List<Map<String, String>> get savedAccounts => List.unmodifiable(_savedAccounts);

  void addOnAuthenticatedListener(VoidCallback listener) {
    if (!_onAuthenticatedCallbacks.contains(listener)) {
      _onAuthenticatedCallbacks.add(listener);
    }
  }

  void removeOnAuthenticatedListener(VoidCallback listener) {
    _onAuthenticatedCallbacks.remove(listener);
  }

  void _notifyAuthenticatedListeners() {
    for (final cb in List<VoidCallback>.from(_onAuthenticatedCallbacks)) {
      try {
        cb();
      } catch (e) {
        debugPrint('[YouTubeAuthService] onAuthenticated callback error: $e');
      }
    }
  }

  /// Checks whether a normalized cookie string contains YouTube/Google auth tokens.
  static bool hasAuthCookies(String cookies) {
    if (cookies.isEmpty) return false;
    final map = _parseCookieHeaderToMap(cookies);
    return map.containsKey('SAPISID') ||
        map.containsKey('__Secure-3PAPISID') ||
        map.containsKey('__Secure-1PAPISID') ||
        map.containsKey('LOGIN_INFO');
  }

  static Map<String, String> _parseCookieHeaderToMap(String raw) {
    final result = <String, String>{};
    var cleaned = raw.trim();
    if (cleaned.isEmpty) return result;

    // Handle Netscape cookies.txt format (tab-separated lines, >= 7 columns)
    if (cleaned.contains('\t')) {
      for (final line in cleaned.split(RegExp(r'\r?\n'))) {
        final trimmed = line.trim();
        if (trimmed.isEmpty || (trimmed.startsWith('#') && !trimmed.startsWith('#HttpOnly_'))) {
          continue;
        }
        final parts = trimmed.split('\t');
        if (parts.length >= 7) {
          final domain = parts[0].replaceFirst('#HttpOnly_', '').toLowerCase();
          if (domain.contains('youtube.com') || domain.contains('google.com')) {
            final name = parts[5].trim();
            final value = parts[6].trim();
            if (name.isNotEmpty) {
              // Prefer youtube.com entries over google.com when colliding
              if (domain.contains('youtube.com') || !result.containsKey(name)) {
                result[name] = value;
              }
            }
          }
        }
      }
      if (result.isNotEmpty) return result;
    }

    // Strip optional "Cookie:" HTTP header prefix
    if (cleaned.toLowerCase().startsWith('cookie:')) {
      cleaned = cleaned.substring(7).trim();
    }
    // Collapse accidental newlines into "; " separators
    cleaned = cleaned.replaceAll(RegExp(r'\r?\n+'), '; ');

    for (final part in cleaned.split(';')) {
      final trimmed = part.trim();
      if (trimmed.isEmpty) continue;
      final eq = trimmed.indexOf('=');
      if (eq <= 0) continue;
      final name = trimmed.substring(0, eq).trim();
      final val = trimmed.substring(eq + 1).trim();
      if (name.isNotEmpty && !name.contains(' ')) {
        result[name] = val;
      }
    }
    return result;
  }

  /// Normalizes a raw cookie string (header, `Cookie: ...`, or Netscape cookies.txt)
  /// into a clean, deduplicated `name=value; ...` HTTP Cookie header.
  static String normalizeCookieString(String raw) {
    final map = _parseCookieHeaderToMap(raw);
    if (map.isEmpty) return raw.trim();
    return map.entries.map((e) => '${e.key}=${e.value}').join('; ');
  }

  /// Merges cookie sources in priority order (earlier entries win on name collisions).
  static String mergeCookieSources(Iterable<Map<String, String>> sourcesByPriority) {
    final merged = <String, String>{};
    for (final src in sourcesByPriority) {
      for (final entry in src.entries) {
        if (entry.key.isNotEmpty && entry.value.isNotEmpty) {
          merged.putIfAbsent(entry.key, () => entry.value);
        }
      }
    }
    return merged.entries.map((e) => '${e.key}=${e.value}').join('; ');
  }

  /// Builds authenticated Cookie & SAPISIDHASH headers for direct Dart InnerTube requests.
  Map<String, String> buildInnerTubeAuthHeaders({String origin = 'https://music.youtube.com'}) {
    final cookies = _activeCookies?.trim() ?? '';
    if (cookies.isEmpty) return const {};

    final headers = <String, String>{
      'Cookie': cookies,
      'X-Origin': origin,
      'X-Goog-AuthUser': '0',
    };

    String? sapisid;
    for (final part in cookies.split(';')) {
      final eq = part.indexOf('=');
      if (eq <= 0) continue;
      final name = part.substring(0, eq).trim();
      final val = part.substring(eq + 1).trim();
      if (name == 'SAPISID' || name == '__Secure-3PAPISID' || name == '__Secure-1PAPISID') {
        sapisid = val;
        if (name == '__Secure-3PAPISID') break;
      }
    }

    if (sapisid != null && sapisid.isNotEmpty) {
      final ts = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      final hash = sha1.convert(utf8.encode('$ts $sapisid $origin')).toString();
      headers['Authorization'] = 'SAPISIDHASH ${ts}_$hash';
    }
    return headers;
  }

  File? resolveAuthFileSync() {
    if (_cachedSupportDirPath != null && _cachedSupportDirPath!.isNotEmpty) {
      return File(p.join(_cachedSupportDirPath!, 'auth_session.json'));
    }
    if (Platform.isAndroid) {
      for (final candidate in [
        '/data/user/0/com.argonmusic.app/files',
        '/data/data/com.argonmusic.app/files',
      ]) {
        if (Directory(candidate).existsSync()) {
          return File(p.join(candidate, 'auth_session.json'));
        }
      }
    }
    return null;
  }

  Future<File?> _resolveAuthFile() async {
    final syncFile = resolveAuthFileSync();
    if (syncFile != null) return syncFile;
    try {
      final dir = await getApplicationSupportDirectory();
      _cachedSupportDirPath = dir.path;
      return File(p.join(dir.path, 'auth_session.json'));
    } catch (_) {
      return null;
    }
  }

  /// Initializes authentication state from encrypted local storage or Flutter cache
  Future<void> init() async {
    if (_cachedSupportDirPath == null) {
      try {
        final dir = await getApplicationSupportDirectory();
        _cachedSupportDirPath = dir.path;
      } catch (_) {}
    }

    if (!RustService.isRustReady && !Platform.environment.containsKey('FLUTTER_TEST')) {
      try {
        await RustService.rustReady.timeout(const Duration(seconds: 2));
      } catch (_) {
        // Proceed even if Rust is not fully ready yet
      }
    }

    String? authJson;

    // 1. Try local Flutter persistent storage first (fastest and most reliable across restarts)
    try {
      final syncFile = resolveAuthFileSync();
      if (syncFile != null && syncFile.existsSync()) {
        authJson = syncFile.readAsStringSync();
      } else {
        final f = await _resolveAuthFile();
        if (f != null && await f.exists()) {
          authJson = await f.readAsString();
        }
      }
    } catch (e) {
      debugPrint('[YouTubeAuthService] Flutter auth file read note: $e');
    }

    // 2. Fallback to Rust encrypted storage if Flutter file was not found
    if ((authJson == null || authJson.isEmpty) && RustService.isRustReady) {
      try {
        authJson = ytmLoadEncryptedAuth();
      } catch (e) {
        debugPrint('[YouTubeAuthService] Rust auth load note: $e');
      }
    }

    if (authJson != null && authJson.isNotEmpty) {
      try {
        final data = jsonDecode(authJson) as Map<String, dynamic>;
        final cookies = data['cookies'] as String?;
        _userEmail = data['email'] as String?;

        _savedAccounts.clear();
        if (data['accounts'] is List) {
          for (final acc in data['accounts']) {
            if (acc is Map) {
              _savedAccounts.add({
                'email': acc['email']?.toString() ?? 'Google Account',
                'cookies': acc['cookies']?.toString() ?? '',
              });
            }
          }
        } else if (_userEmail != null && cookies != null && cookies.isNotEmpty) {
          _savedAccounts.add({
            'email': _userEmail!,
            'cookies': cookies,
          });
        }

        if (cookies != null && cookies.isNotEmpty) {
          _applyCookiesToEngine(cookies);
        }
      } catch (e) {
        debugPrint('Auth parsing note: $e');
      }
    }
    notifyListeners();
  }

  void _applyCookiesToEngine(String cookies) {
    _activeCookies = cookies;
    final hasAuthCookie = cookies.contains('SAPISID') ||
        cookies.contains('__Secure-3PAPISID') ||
        cookies.contains('__Secure-1PAPISID') ||
        cookies.contains('LOGIN_INFO');
    if (hasAuthCookie) {
      _isAuthenticated = true;
    }
    if (!RustService.isRustReady) return;
    try {
      ytmSetAuthCookies(cookies: cookies);
      _isAuthenticated = ytmIsAuthenticated() || hasAuthCookie;
    } catch (e) {
      debugPrint('Failed to set auth cookies in Rust core: $e');
    }
  }

  /// Opens Google Sign-In WebView on user's device (Windows/Mac/Linux desktop or Android/iOS mobile)
  Future<bool> signInWithGoogle({BuildContext? context, bool isAddAccount = false}) async {
    _isLoading = true;
    _lastSignInError = null;
    notifyListeners();

    try {
      if (Platform.isWindows || Platform.isMacOS || Platform.isLinux) {
        return await _signInDesktop(isAddAccount: isAddAccount);
      } else if (Platform.isAndroid || Platform.isIOS) {
        if (context != null) {
          return await MobileAuthDialog.show(context, isAddAccount: isAddAccount);
        }
      }
    } catch (e) {
      debugPrint('Sign-in error: $e');
      _lastSignInError = 'Could not open sign-in window: $e';
    } finally {
      _isLoading = false;
      notifyListeners();
    }
    return false;
  }

  Future<bool> _signInDesktop({bool isAddAccount = false}) async {
    bool isAvailable = false;
    try {
      isAvailable = await WebviewWindow.isWebviewAvailable();
    } catch (e) {
      debugPrint('WebView2 availability check failed: $e');
    }
    if (!isAvailable) {
      _lastSignInError =
          'Microsoft Edge WebView2 Runtime is required for built-in sign-in. '
          'Install WebView2 or use "Paste Cookie" under Advanced options.';
      return false;
    }

    final appSupportDir = await getApplicationSupportDirectory();
    final webviewDir = p.join(
      appSupportDir.path,
      isAddAccount ? 'webview_window_WebView2_add_${DateTime.now().millisecondsSinceEpoch}' : 'webview_window_WebView2',
    );
    try {
      Directory(webviewDir).createSync(recursive: true);
    } catch (e) {
      debugPrint('Error creating webviewDir: $e');
    }

    final webview = await WebviewWindow.create(
      configuration: CreateConfiguration(
        title: 'Sign in to YouTube Music — ArgonMusic',
        windowWidth: 540,
        windowHeight: 760,
        windows: WindowsWebviewOptions(
          userDataFolder: webviewDir,
        ),
      ),
    );

    // Do NOT call setApplicationNameForUserAgent with a full UA string:
    // desktop_webview_window appends it to WebView2's default UA, producing a malformed
    // doubled UA that Google Sign-In rejects. WebView2's native UA works cleanly.

    final completer = Completer<String?>();
    DateTime? firstAuthCookieSeenAt;
    String? bestPendingCookieStr;

    webview.onClose.then((_) {
      if (!completer.isCompleted) {
        completer.complete(bestPendingCookieStr);
      }
    });

    // Navigate to official YouTube Music Google Sign-In endpoint
    await webview.launch(desktopSignInUrl);

    // Poll native cookies every 1.2s from WebView2 cookie manager.
    // Wait until .youtube.com itself has auth cookies (LOGIN_INFO + SAPISID/__Secure-3PAPISID),
    // or fall back cleanly after a short grace period so redirect cookie handoff completes.
    Timer.periodic(const Duration(milliseconds: 1200), (timer) async {
      if (completer.isCompleted) {
        timer.cancel();
        return;
      }

      try {
        final allCookies = await webview.getAllCookies();
        final ytCookies = <String, String>{};
        final googleCookies = <String, String>{};
        for (final c in allCookies) {
          final dom = c.domain.toLowerCase();
          if (dom.contains('youtube.com')) {
            ytCookies[c.name] = c.value;
          } else if (dom.contains('google.com')) {
            googleCookies[c.name] = c.value;
          }
        }

        final ytHasSapisid = ytCookies.containsKey('SAPISID') ||
            ytCookies.containsKey('__Secure-3PAPISID') ||
            ytCookies.containsKey('__Secure-1PAPISID');
        final ytHasLoginInfo = ytCookies.containsKey('LOGIN_INFO');
        final googleHasAuth = googleCookies.containsKey('SAPISID') ||
            googleCookies.containsKey('__Secure-3PAPISID') ||
            googleCookies.containsKey('__Secure-1PAPISID');

        if (ytHasSapisid || ytHasLoginInfo || googleHasAuth) {
          firstAuthCookieSeenAt ??= DateTime.now();
          bestPendingCookieStr = mergeCookieSources([ytCookies, googleCookies]);

          final elapsedMs = DateTime.now().difference(firstAuthCookieSeenAt!).inMilliseconds;
          // Complete immediately once YouTube Music has both LOGIN_INFO and SAPISID,
          // or after 4.5s grace period so the redirect chain finishes setting YouTube cookies.
          final ready = (ytHasSapisid && ytHasLoginInfo) || elapsedMs >= 4500;
          if (ready && bestPendingCookieStr != null && bestPendingCookieStr!.isNotEmpty) {
            timer.cancel();
            if (!completer.isCompleted) {
              completer.complete(bestPendingCookieStr);
              try {
                await webview.close();
              } catch (_) {}
            }
          }
        }
      } catch (_) {}
    });

    final cookies = await completer.future;
    if (cookies != null && cookies.isNotEmpty && hasAuthCookies(cookies)) {
      final email = isAddAccount && _savedAccounts.isNotEmpty
          ? 'Account ${_savedAccounts.length + 1} (Google)'
          : 'Google Account User';
      await setSessionCookies(cookies, email: email);
      return true;
    }
    return false;
  }

  /// Switches active account to a previously saved account
  Future<void> switchAccount(String email) async {
    final account = _savedAccounts.firstWhere(
      (a) => a['email'] == email,
      orElse: () => const {},
    );
    final cookies = account['cookies'];
    if (cookies != null && cookies.isNotEmpty) {
      await setSessionCookies(cookies, email: email);
    }
  }

  /// Removes an account from saved accounts
  Future<void> removeSavedAccount(String email) async {
    _savedAccounts.removeWhere((a) => a['email'] == email);
    if (_userEmail == email) {
      if (_savedAccounts.isNotEmpty) {
        await switchAccount(_savedAccounts.first['email']!);
      } else {
        await signOut();
      }
    } else {
      _persistAccounts();
    }
    notifyListeners();
  }

  void persistAccountsSync() {
    try {
      final currentCookies = _savedAccounts.firstWhere(
        (a) => a['email'] == _userEmail,
        orElse: () => const {},
      )['cookies'] ?? '';

      final payload = jsonEncode({
        'cookies': currentCookies,
        'email': _userEmail ?? 'Google Account User',
        'accounts': _savedAccounts,
      });

      if (RustService.isRustReady) {
        try {
          ytmSaveEncryptedAuth(authJson: payload);
        } catch (e) {
          debugPrint('[YouTubeAuthService] Rust auth save note: $e');
        }
      }

      final syncFile = resolveAuthFileSync();
      if (syncFile != null) {
        if (!syncFile.parent.existsSync()) {
          syncFile.parent.createSync(recursive: true);
        }
        syncFile.writeAsStringSync(payload, flush: true);
      }
    } catch (e) {
      debugPrint('[YouTubeAuthService] Failed to persist accounts sync: $e');
    }
  }

  void _persistAccounts() {
    persistAccountsSync();
    if (resolveAuthFileSync() == null) {
      _resolveAuthFile().then((f) {
        if (f != null) {
          final currentCookies = _savedAccounts.firstWhere(
            (a) => a['email'] == _userEmail,
            orElse: () => const {},
          )['cookies'] ?? '';
          final payload = jsonEncode({
            'cookies': currentCookies,
            'email': _userEmail ?? 'Google Account User',
            'accounts': _savedAccounts,
          });
          f.parent.create(recursive: true).then((_) => f.writeAsString(payload, flush: true));
        }
      });
    }
  }

  /// Stores session cookies securely and activates authenticated mode
  Future<void> setSessionCookies(String cookies, {String? email}) async {
    if (!RustService.isRustReady && !Platform.environment.containsKey('FLUTTER_TEST')) {
      try {
        await RustService.rustReady.timeout(const Duration(seconds: 2));
      } catch (_) {}
    }
    final normalizedCookies = normalizeCookieString(cookies);
    final effectiveEmail = email ?? _userEmail ?? 'Google Account User';
    _userEmail = effectiveEmail;

    // Update or append to saved accounts
    final existingIdx = _savedAccounts.indexWhere((a) => a['email'] == effectiveEmail);
    if (existingIdx >= 0) {
      _savedAccounts[existingIdx] = {'email': effectiveEmail, 'cookies': normalizedCookies};
    } else {
      _savedAccounts.add({'email': effectiveEmail, 'cookies': normalizedCookies});
    }

    persistAccountsSync();
    _applyCookiesToEngine(normalizedCookies);
    notifyListeners();
    if (_isAuthenticated) {
      _notifyAuthenticatedListeners();
    }
  }

  /// Wipes active session data and resets to anonymous mode
  Future<void> signOut({bool clearAllSaved = false}) async {
    _isLoading = true;
    notifyListeners();

    if (RustService.isRustReady) {
      try {
        if (clearAllSaved) {
          ytmDeleteEncryptedAuth();
          _savedAccounts.clear();
        } else if (_userEmail != null) {
          _savedAccounts.removeWhere((a) => a['email'] == _userEmail);
          _persistAccounts();
        }
        ytmClearAuth();
      } catch (_) {}
    }

    if (clearAllSaved) {
      try {
        final syncFile = resolveAuthFileSync();
        if (syncFile != null && syncFile.existsSync()) {
          syncFile.deleteSync();
        }
        final f = await _resolveAuthFile();
        if (f != null && await f.exists()) {
          await f.delete();
        }
      } catch (_) {}
    }

    _isAuthenticated = false;
    _userEmail = null;
    if (clearAllSaved || _userEmail == null) {
      _activeCookies = null;
    }
    _isLoading = false;
    notifyListeners();
  }
}
