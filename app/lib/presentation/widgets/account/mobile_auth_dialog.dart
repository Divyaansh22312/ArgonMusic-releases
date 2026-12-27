import 'dart:async';
import 'dart:io' show Platform;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';
import '../../../core/theme/argon_theme.dart';
import '../../../core/theme/argon_typography.dart';
import '../../../domain/auth/youtube_auth_service.dart';
import 'manual_cookie_dialog.dart';

class MobileAuthDialog extends StatefulWidget {
  final bool isAddAccount;

  const MobileAuthDialog({super.key, this.isAddAccount = false});

  /// Returns true if [host] belongs to an official Google or YouTube domain
  /// (including regional ccTLD domains such as `accounts.google.co.in` or `google.de`).
  @visibleForTesting
  static bool isAllowedAuthHost(String host) {
    final h = host.trim().toLowerCase();
    if (h.isEmpty) return false;
    const exactOrSuffix = [
      'google.com',
      'youtube.com',
      'gstatic.com',
      'googleapis.com',
      'googleusercontent.com',
      'ggpht.com',
      'youtu.be',
      'youtube-nocookie.com',
      'ytimg.com',
      '1e100.net',
    ];
    for (final suffix in exactOrSuffix) {
      if (h == suffix || h.endsWith('.$suffix')) return true;
    }
    // Allow official regional Google/YouTube ccTLD redirect domains (e.g. accounts.google.co.uk, accounts.google.de)
    final regionalGoogle = RegExp(r'^(?:[a-z0-9-]+\.)*google\.[a-z]{2,3}(?:\.[a-z]{2})?$');
    final regionalYouTube = RegExp(r'^(?:[a-z0-9-]+\.)*youtube\.[a-z]{2,3}(?:\.[a-z]{2})?$');
    return regionalGoogle.hasMatch(h) || regionalYouTube.hasMatch(h);
  }

  /// Cleans an Android WebView User-Agent by removing `; wv` and `Version/4.0 `
  /// while keeping the real Chromium version intact for compatibility with older
  /// WebView builds (such as DAPs like Fiio JM21).
  @visibleForTesting
  static String cleanAndroidWebViewUserAgent(String rawUa) {
    var ua = rawUa.trim();
    if (ua.isEmpty) {
      return 'Mozilla/5.0 (Linux; Android 13) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36';
    }
    ua = ua.replaceAll('; wv)', ')');
    ua = ua.replaceAll('; wv', '');
    ua = ua.replaceAll(RegExp(r'\s*Version/\d+(?:\.\d+)*'), '');
    ua = ua.replaceAll(RegExp(r'\s{2,}'), ' ').trim();
    return ua;
  }

  static Future<bool> show(BuildContext context, {bool isAddAccount = false}) async {
    final result = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => MobileAuthDialog(isAddAccount: isAddAccount),
      ),
    );
    return result ?? false;
  }

  @override
  State<MobileAuthDialog> createState() => _MobileAuthDialogState();
}

class _MobileAuthDialogState extends State<MobileAuthDialog> {
  late final WebViewController _controller;
  final WebViewCookieManager _cookieManager = WebViewCookieManager();

  bool _isLoading = true;
  double _progress = 0.0;
  bool _completed = false;
  bool _useAlternateUrl = false;
  bool _canGoBack = false;
  String? _bannerMessage;
  bool _isErrorBanner = false;
  bool _ready = false;

  Timer? _cookiePollTimer;
  Timer? _stuckTimer;
  DateTime? _firstAuthCookieSeenAt;
  String? _pendingCookieStr;

  final List<({String key, DateTime at})> _recentNavs = [];

  @override
  void initState() {
    super.initState();
    _initWebView();
  }

  Future<void> _initWebView() async {
    final controller = WebViewController();
    _controller = controller;

    await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
    await controller.setBackgroundColor(Colors.white);

    // Configure Android-specific WebView settings critical for Google Sign-In
    if (!kIsWeb && Platform.isAndroid) {
      try {
        final platformController = controller.platform;
        if (platformController is AndroidWebViewController) {
          await platformController.setMediaPlaybackRequiresUserGesture(false);
          await platformController.setMixedContentMode(MixedContentMode.neverAllow);
          final androidCookieManager = AndroidWebViewCookieManager(
            const PlatformWebViewCookieManagerCreationParams(),
          );
          await androidCookieManager.setAcceptThirdPartyCookies(platformController, true);
        }
      } catch (e) {
        debugPrint('[MobileAuthDialog] Android WebView setup note: $e');
      }

      // Remove "; wv" token from the device's own Chromium UA so it matches
      // the real WebView engine on phones, tablets, and DAPs (e.g. Fiio JM21).
      try {
        final currentUa = await controller.getUserAgent();
        if (currentUa != null && currentUa.isNotEmpty) {
          final cleaned = MobileAuthDialog.cleanAndroidWebViewUserAgent(currentUa);
          await controller.setUserAgent(cleaned);
        }
      } catch (_) {}
    }

    if (widget.isAddAccount) {
      try {
        await _cookieManager.clearCookies();
      } catch (_) {}
    }

    await controller.setNavigationDelegate(
      NavigationDelegate(
        onNavigationRequest: (request) {
          final uri = Uri.tryParse(request.url);
          if (uri == null) return NavigationDecision.prevent;

          final scheme = uri.scheme.toLowerCase();
          // Allow internal helper frames used by Google Sign-In forms
          if (!request.isMainFrame && (scheme == 'about' || scheme == 'data' || scheme == 'blob')) {
            return NavigationDecision.navigate;
          }
          if (scheme == 'about' && request.url == 'about:blank') {
            return NavigationDecision.navigate;
          }
          if (scheme != 'https') {
            return NavigationDecision.prevent;
          }
          if (!MobileAuthDialog.isAllowedAuthHost(uri.host)) {
            return NavigationDecision.prevent;
          }
          return NavigationDecision.navigate;
        },
        onProgress: (p) {
          if (!mounted) return;
          setState(() {
            _progress = p / 100.0;
            if (p >= 95) {
              _isLoading = false;
            }
          });
        },
        onPageStarted: (url) {
          if (!mounted) return;
          _trackNavigation(url);
          setState(() {
            _isLoading = true;
          });
          _armStuckTimer();
        },
        onPageFinished: (url) async {
          _stuckTimer?.cancel();
          if (mounted) {
            final canBack = await _controller.canGoBack();
            if (mounted) {
              setState(() {
                _isLoading = false;
                _canGoBack = canBack;
                if (_isErrorBanner && !url.startsWith('chrome-error://')) {
                  _bannerMessage = null;
                  _isErrorBanner = false;
                }
              });
            }
          }
          await _checkCookies();
        },
        onUrlChange: (change) async {
          final url = change.url;
          if (url == null) return;
          _trackNavigation(url);
          if (url.contains('music.youtube.com') || url.contains('youtube.com/signin')) {
            await _checkCookies();
          }
        },
        onHttpError: (error) {
          final status = error.response?.statusCode ?? 0;
          if (status >= 400 && mounted && !_completed) {
            _stuckTimer?.cancel();
            setState(() {
              _isLoading = false;
              _isErrorBanner = true;
              _bannerMessage = 'Sign-in page returned an error (HTTP $status). Try Alternate Sign-In or Paste Cookie.';
            });
          }
        },
        onWebResourceError: (error) {
          if ((error.isForMainFrame ?? true) && mounted && !_completed) {
            _stuckTimer?.cancel();
            setState(() {
              _isLoading = false;
              _isErrorBanner = true;
              _bannerMessage = 'Could not load sign-in page (${error.description}). Check your connection or try Alternate Sign-In.';
            });
          }
        },
      ),
    );

    if (mounted) {
      setState(() => _ready = true);
    }

    await _loadSignInUrl(alternate: false);

    // Poll cookies in background in case redirect finishes without triggering onPageFinished
    _cookiePollTimer = Timer.periodic(const Duration(milliseconds: 1400), (_) => _checkCookies());
  }

  void _trackNavigation(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null || uri.host.isEmpty) return;
    final key = '${uri.host.toLowerCase()}${uri.path}';
    final now = DateTime.now();
    _recentNavs.add((key: key, at: now));
    _recentNavs.removeWhere((e) => now.difference(e.at).inSeconds > 10);

    final sameCount = _recentNavs.where((e) => e.key == key).length;
    if (sameCount >= 4 && mounted && !_completed) {
      _stuckTimer?.cancel();
      setState(() {
        _isLoading = false;
        _isErrorBanner = true;
        _bannerMessage =
            'Sign-in appears stuck in a redirect loop on this device. Try "Reset & Retry", "Alternate Sign-In", or "Paste Cookie".';
      });
    }
  }

  void _armStuckTimer() {
    _stuckTimer?.cancel();
    _stuckTimer = Timer(const Duration(seconds: 12), () {
      if (!mounted || _completed) return;
      setState(() {
        _isLoading = false;
        if (_bannerMessage == null) {
          _isErrorBanner = false;
          _bannerMessage =
              'Taking longer than expected? You can try Alternate Sign-In, Reset Cookies, or Paste Cookie instead.';
        }
      });
    });
  }

  Future<void> _loadSignInUrl({required bool alternate, bool clearCookiesFirst = false}) async {
    if (clearCookiesFirst) {
      try {
        await _cookieManager.clearCookies();
        await _controller.clearCache();
      } catch (_) {}
      _recentNavs.clear();
      _firstAuthCookieSeenAt = null;
      _pendingCookieStr = null;
    }
    final target = alternate
        ? YouTubeAuthService.alternateSignInUrl
        : YouTubeAuthService.mobileSignInUrl;
    if (mounted) {
      setState(() {
        _useAlternateUrl = alternate;
        _isLoading = true;
        _progress = 0.0;
        _bannerMessage = null;
        _isErrorBanner = false;
      });
    }
    _armStuckTimer();
    try {
      await _controller.loadRequest(Uri.parse(target));
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _isErrorBanner = true;
          _bannerMessage = 'Failed to open sign-in page: $e';
        });
      }
    }
  }

  Future<void> _checkCookies() async {
    if (_completed) return;
    try {
      final musicCookies = await _cookieManager.getCookies(domain: Uri.parse('https://music.youtube.com'));
      final ytCookies = await _cookieManager.getCookies(domain: Uri.parse('https://www.youtube.com'));

      final musicMap = <String, String>{for (final c in musicCookies) c.name: c.value};
      final ytMap = <String, String>{for (final c in ytCookies) c.name: c.value};
      final merged = YouTubeAuthService.mergeCookieSources([musicMap, ytMap]);

      final hasSapisid = musicMap.containsKey('SAPISID') ||
          musicMap.containsKey('__Secure-3PAPISID') ||
          musicMap.containsKey('__Secure-1PAPISID') ||
          ytMap.containsKey('SAPISID') ||
          ytMap.containsKey('__Secure-3PAPISID') ||
          ytMap.containsKey('__Secure-1PAPISID');
      final hasLoginInfo = musicMap.containsKey('LOGIN_INFO') || ytMap.containsKey('LOGIN_INFO');

      if (hasSapisid || hasLoginInfo) {
        _firstAuthCookieSeenAt ??= DateTime.now();
        _pendingCookieStr = merged;

        final elapsedMs = DateTime.now().difference(_firstAuthCookieSeenAt!).inMilliseconds;
        final complete = (hasSapisid && hasLoginInfo) || elapsedMs >= 3500;
        if (complete && _pendingCookieStr != null && _pendingCookieStr!.isNotEmpty && !_completed) {
          _completed = true;
          _cookiePollTimer?.cancel();
          _stuckTimer?.cancel();
          final email = widget.isAddAccount ? 'Account (Google)' : 'Google Account User';
          await YouTubeAuthService().setSessionCookies(_pendingCookieStr!, email: email);
          if (mounted) {
            Navigator.of(context).pop(true);
          }
        }
      }
    } catch (_) {}
  }

  Future<void> _openCookieFallback() async {
    _stuckTimer?.cancel();
    final ok = await ManualCookieDialog.show(context, isAddAccount: widget.isAddAccount);
    if (ok && mounted) {
      _completed = true;
      _cookiePollTimer?.cancel();
      Navigator.of(context).pop(true);
    }
  }

  @override
  void dispose() {
    _cookiePollTimer?.cancel();
    _stuckTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = ArgonTheme.of(context);
    return Scaffold(
      backgroundColor: theme.background,
      appBar: AppBar(
        backgroundColor: theme.surfaceCard,
        titleSpacing: 0,
        leading: IconButton(
          icon: Icon(Icons.close_rounded, color: theme.textSecondary),
          tooltip: 'Close',
          onPressed: () => Navigator.of(context).pop(false),
        ),
        title: Text(
          "Sign in with Google",
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontFamily: ArgonTypography.fontFamily,
            fontSize: 15,
            fontWeight: FontWeight.w700,
            color: theme.textPrimary,
          ),
        ),
        actions: [
          if (_canGoBack)
            IconButton(
              icon: Icon(Icons.arrow_back_ios_new_rounded, size: 17, color: theme.textSecondary),
              tooltip: 'Back',
              onPressed: () => _controller.goBack(),
            ),
          IconButton(
            icon: Icon(Icons.refresh_rounded, size: 20, color: theme.textSecondary),
            tooltip: 'Reload',
            onPressed: () => _controller.reload(),
          ),
          IconButton(
            icon: Icon(Icons.vpn_key_outlined, size: 19, color: theme.accent),
            tooltip: 'Paste Cookie Instead',
            onPressed: _openCookieFallback,
          ),
        ],
        bottom: _isLoading
            ? PreferredSize(
                preferredSize: const Size.fromHeight(2),
                child: LinearProgressIndicator(
                  value: _progress > 0 && _progress < 1 ? _progress : null,
                  backgroundColor: Colors.transparent,
                  valueColor: AlwaysStoppedAnimation(theme.accent),
                ),
              )
            : null,
      ),
      body: Column(
        children: [
          if (_bannerMessage != null)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
              color: _isErrorBanner
                  ? const Color(0xFFEF4444).withValues(alpha: 0.14)
                  : theme.accent.withValues(alpha: 0.12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        _isErrorBanner ? Icons.error_outline_rounded : Icons.info_outline_rounded,
                        size: 16,
                        color: _isErrorBanner ? const Color(0xFFEF4444) : theme.accent,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _bannerMessage!,
                          style: TextStyle(
                            fontSize: 12,
                            color: theme.textPrimary,
                            height: 1.3,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: theme.textPrimary,
                          side: BorderSide(color: theme.borderLight),
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        onPressed: () => _loadSignInUrl(alternate: !_useAlternateUrl),
                        child: Text(
                          _useAlternateUrl ? 'Standard Sign-In' : 'Alternate Sign-In',
                          style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
                        ),
                      ),
                      OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: theme.textPrimary,
                          side: BorderSide(color: theme.borderLight),
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        onPressed: () => _loadSignInUrl(alternate: true, clearCookiesFirst: true),
                        child: const Text(
                          'Reset & Retry',
                          style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
                        ),
                      ),
                      ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: theme.accent,
                          foregroundColor: theme.playButtonForeground,
                          elevation: 0,
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        onPressed: _openCookieFallback,
                        child: const Text(
                          'Paste Cookie',
                          style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          Expanded(
            child: _ready
                ? WebViewWidget(controller: _controller)
                : const Center(child: CircularProgressIndicator()),
          ),
        ],
      ),
    );
  }
}
