import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:crypto/crypto.dart' as crypto;
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../addons/addons_registry_service.dart';
import '../models/music_models.dart';
import '../services/track_matcher.dart';
import 'monochrome_session_service.dart';

class _AuthProxyEntry {
  final String upstreamUrl;
  final Map<String, String> headers;
  _AuthProxyEntry(this.upstreamUrl, this.headers);
}

/// Descriptor for a lossless audio module endpoint (custom JSON / manifest.json,
/// OpenSubsonic / Navidrome personal FLAC server, or open Archive.org FLAC).
class LosslessModuleSource {
  final String id;
  final String name;
  final String baseUrl;
  final String? manifestUrl;
  final String? description;
  final String? apiKey;
  /// 'json' (default manifest/JSON addon), 'subsonic' (Subsonic/OpenSubsonic/Navidrome), or 'archive'
  final String moduleType;
  final String? username;
  final String? password;
  final bool enabled;
  final bool isOpenArchive;
  final bool isBuiltIn;
  bool? lastHealthy;
  int? lastLatencyMs;
  String? lastStatusMessage;

  LosslessModuleSource({
    required this.id,
    required this.name,
    required this.baseUrl,
    this.manifestUrl,
    this.description,
    this.apiKey,
    this.moduleType = 'json',
    this.username,
    this.password,
    this.enabled = true,
    this.isOpenArchive = false,
    this.isBuiltIn = false,
    this.lastHealthy,
    this.lastLatencyMs,
    this.lastStatusMessage,
  });

  bool get isSubsonic => moduleType == 'subsonic';

  LosslessModuleSource copyWith({
    String? name,
    String? baseUrl,
    String? manifestUrl,
    String? description,
    String? apiKey,
    String? moduleType,
    String? username,
    String? password,
    bool? enabled,
    bool? isOpenArchive,
    bool? isBuiltIn,
  }) =>
      LosslessModuleSource(
        id: id,
        name: name ?? this.name,
        baseUrl: baseUrl ?? this.baseUrl,
        manifestUrl: manifestUrl ?? this.manifestUrl,
        description: description ?? this.description,
        apiKey: apiKey ?? this.apiKey,
        moduleType: moduleType ?? this.moduleType,
        username: username ?? this.username,
        password: password ?? this.password,
        enabled: enabled ?? this.enabled,
        isOpenArchive: isOpenArchive ?? this.isOpenArchive,
        isBuiltIn: isBuiltIn ?? this.isBuiltIn,
        lastHealthy: lastHealthy,
        lastLatencyMs: lastLatencyMs,
        lastStatusMessage: lastStatusMessage,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'baseUrl': baseUrl,
        if (manifestUrl != null) 'manifestUrl': manifestUrl,
        if (description != null) 'description': description,
        if (apiKey != null && apiKey!.isNotEmpty) 'apiKey': apiKey,
        'moduleType': moduleType,
        if (username != null && username!.isNotEmpty) 'username': username,
        if (password != null && password!.isNotEmpty) 'password': password,
        'enabled': enabled,
        'isOpenArchive': isOpenArchive,
        'isBuiltIn': isBuiltIn,
      };

  factory LosslessModuleSource.fromJson(Map<String, dynamic> json) => LosslessModuleSource(
        id: json['id']?.toString() ?? DateTime.now().millisecondsSinceEpoch.toString(),
        name: json['name']?.toString() ?? 'Custom Lossless Module',
        baseUrl: LosslessModuleService.normalizeBaseUrl(json['baseUrl']?.toString() ?? ''),
        manifestUrl: json['manifestUrl']?.toString(),
        description: json['description']?.toString(),
        apiKey: json['apiKey']?.toString(),
        moduleType: json['moduleType']?.toString() ??
            (json['isOpenArchive'] == true ? 'archive' : 'json'),
        username: json['username']?.toString(),
        password: json['password']?.toString(),
        enabled: json['enabled'] != false,
        isOpenArchive: json['isOpenArchive'] == true,
        isBuiltIn: json['isBuiltIn'] == true,
      );
}

/// Pluggable lossless audio module manager supporting Monochrome manifest.json addons,
/// custom lossless JSON modules, and open legal FLAC archives with strict
/// [TrackMatcher] verification and automatic fallback if unavailable.
class LosslessModuleService extends ChangeNotifier {
  static final LosslessModuleService instance = LosslessModuleService._internal();
  LosslessModuleService._internal();

  static const String qobuzAddonBaseUrl = 'https://qbz-api.fly.dev';
  static const String qobuzAddonManifestUrl = 'https://qbz-api.fly.dev/manifest.json';
  static const String monochromeManifestUrl =
      'https://apiv2.monochrome.st/default';
  static const String monochromeBaseUrl =
      'https://apiv2.monochrome.st/default';
  static const String muzoDataBaseUrl = 'https://data.kouzu.in';
  static const String muzoDataHealthUrl = 'https://data.kouzu.in/api/v1/health';

  http.Client _http = http.Client();
  final Map<String, AudioStreamSource?> _streamCache = {};
  final Map<String, String> _resolvedModuleByTrackKey = {};
  HttpServer? _authProxyServer;
  final Map<String, _AuthProxyEntry> _authProxyEntries = {};
  final Random _proxyRng = Random.secure();

  /// Wraps an upstream stream URL in a local loopback proxy when the module has an
  /// API key configured, so `rust_core`'s HTTP stream engine sends `Range` requests
  /// while the proxy injects `X-API-Key` and `Authorization: Bearer` headers without
  /// ever placing secrets into URLs or logs.
  Future<String> _maybeProxyStreamUrl(LosslessModuleSource mod, String upstreamUrl) async {
    final key = mod.apiKey?.trim() ?? '';
    if (key.isEmpty || mod.isSubsonic || mod.isOpenArchive) return upstreamUrl;
    if (!isAllowedEndpointUrl(upstreamUrl)) return upstreamUrl;
    // Never double-proxy already-proxied loopback URLs
    final parsed = Uri.tryParse(upstreamUrl);
    if (parsed != null && parsed.host == '127.0.0.1' && parsed.path.startsWith('/s/')) {
      return upstreamUrl;
    }

    try {
      if (_authProxyServer == null) {
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        _authProxyServer = server;
        server.listen(_handleAuthProxyRequest, onError: (_) {});
      }
      final port = _authProxyServer!.port;
      // Keep map bounded to 64 active stream tokens
      while (_authProxyEntries.length >= 64) {
        _authProxyEntries.remove(_authProxyEntries.keys.first);
      }
      final token = List.generate(
        24,
        (_) => _proxyRng.nextInt(16).toRadixString(16),
      ).join();
      final authHeaders = <String, String>{
        'X-API-Key': key,
        'Authorization': key.startsWith('Bearer ') ? key : 'Bearer $key',
      };
      _authProxyEntries[token] = _AuthProxyEntry(upstreamUrl, authHeaders);
      return 'http://127.0.0.1:$port/s/$token';
    } catch (e) {
      debugPrint('[LosslessModule] Loopback auth proxy start note: $e');
      return upstreamUrl;
    }
  }

  Future<void> _handleAuthProxyRequest(HttpRequest request) async {
    try {
      if (request.method != 'GET' && request.method != 'HEAD') {
        request.response.statusCode = HttpStatus.methodNotAllowed;
        await request.response.close();
        return;
      }
      final segs = request.uri.pathSegments;
      if (segs.length != 2 || segs[0] != 's') {
        request.response.statusCode = HttpStatus.notFound;
        await request.response.close();
        return;
      }
      final entry = _authProxyEntries[segs[1]];
      if (entry == null) {
        request.response.statusCode = HttpStatus.notFound;
        await request.response.close();
        return;
      }

      final upstreamReq = http.Request(request.method, Uri.parse(entry.upstreamUrl));
      upstreamReq.headers.addAll(entry.headers);
      final range = request.headers.value(HttpHeaders.rangeHeader);
      if (range != null && range.isNotEmpty) {
        upstreamReq.headers[HttpHeaders.rangeHeader] = range;
      }
      final ua = request.headers.value(HttpHeaders.userAgentHeader);
      if (ua != null && ua.isNotEmpty) {
        upstreamReq.headers[HttpHeaders.userAgentHeader] = ua;
      }
      upstreamReq.headers[HttpHeaders.acceptEncodingHeader] = 'identity';

      final upstreamResp = await _http.send(upstreamReq).timeout(const Duration(seconds: 20));
      request.response.statusCode = upstreamResp.statusCode;
      for (final h in const [
        'content-type',
        'content-length',
        'content-range',
        'accept-ranges',
      ]) {
        final v = upstreamResp.headers[h];
        if (v != null && v.isNotEmpty) {
          request.response.headers.set(h, v);
        }
      }
      if (request.method == 'HEAD') {
        await upstreamResp.stream.drain<void>();
      } else {
        await upstreamResp.stream.pipe(request.response);
        return;
      }
      await request.response.close();
    } catch (_) {
      try {
        request.response.statusCode = HttpStatus.badGateway;
        await request.response.close();
      } catch (_) {}
    }
  }

  /// Shuts down the local authenticated lossless loopback proxy cleanly on app exit.
  Future<void> closeProxy() async {
    _authProxyEntries.clear();
    final srv = _authProxyServer;
    _authProxyServer = null;
    if (srv != null) {
      try {
        await srv.close(force: true);
      } catch (_) {}
    }
  }

  final List<LosslessModuleSource> _modules = [
    LosslessModuleSource(
      id: 'com.igameten10.qobuz',
      name: 'Qobuz',
      baseUrl: qobuzAddonBaseUrl,
      manifestUrl: qobuzAddonManifestUrl,
      description: 'FLAC · Hi-Res · Lossless',
      enabled: true,
      isOpenArchive: false,
      isBuiltIn: true,
    ),
    LosslessModuleSource(
      id: 'org.monochrome.music',
      name: 'Monochrome v2 (Lossless FLAC)',
      baseUrl: monochromeBaseUrl,
      manifestUrl: monochromeManifestUrl,
      description: 'Direct 16-bit/24-bit Lossless FLAC catalog via apiv2.monochrome.st',
      enabled: true,
      isOpenArchive: false,
      isBuiltIn: true,
    ),
    LosslessModuleSource(
      id: 'in.kouzu.data.muzo',
      name: 'Muzo Data (data.kouzu.in)',
      baseUrl: muzoDataBaseUrl,
      manifestUrl: muzoDataHealthUrl,
      description: 'Lossless FLAC streams from video IDs via data.kouzu.in (API key optional)',
      enabled: true,
      isOpenArchive: false,
      isBuiltIn: true,
    ),
    LosslessModuleSource(
      id: 'archive_org_flac',
      name: 'Internet Archive Open FLAC',
      baseUrl: 'https://archive.org',
      description: 'Open public-domain & live concert FLAC recordings on Archive.org',
      enabled: true,
      isOpenArchive: true,
      isBuiltIn: true,
    ),
  ];

  bool get hasEnabledLosslessModule => _modules.any((m) => m.enabled);

  String _attributionKeyFor(Track track) =>
      '${TrackMatcher.cleanTitle(track.title)}|${TrackMatcher.primaryArtist(track.artistName)}';

  void _recordResolvedModule(Track track, String moduleName) {
    _resolvedModuleByTrackKey[track.id] = moduleName;
    _resolvedModuleByTrackKey[_attributionKeyFor(track)] = moduleName;
    _resolvedModuleByTrackKey[_cacheKeyFor(track)] = moduleName;
  }

  String? resolvedModuleNameForTrack(Track? track) {
    if (track == null) return null;
    return _resolvedModuleByTrackKey[track.id] ??
        _resolvedModuleByTrackKey[_attributionKeyFor(track)] ??
        _resolvedModuleByTrackKey[_cacheKeyFor(track)] ??
        (track.sourceProviderId == 'lossless_module' ? 'Lossless Module' : null);
  }

  bool isTrackUsingLosslessModule(Track? track) {
    if (track == null) return false;
    return track.sourceProviderId == 'lossless_module' ||
        _resolvedModuleByTrackKey.containsKey(track.id) ||
        _resolvedModuleByTrackKey.containsKey(_attributionKeyFor(track)) ||
        _resolvedModuleByTrackKey.containsKey(_cacheKeyFor(track));
  }

  List<LosslessModuleSource> get modules => List.unmodifiable(_modules);

  /// Normalizes a module URL by auto-prepending scheme if missing and stripping
  /// trailing `/manifest.json` (or `/*.json`) and slashes.
  static String normalizeBaseUrl(String rawUrl) {
    var clean = AddonsRegistryService.normalizeUserUrl(rawUrl);
    if (clean.isEmpty) return '';
    final lower = clean.toLowerCase();
    if (lower.endsWith('/manifest.json')) {
      clean = clean.substring(0, clean.length - '/manifest.json'.length);
    } else if (lower.endsWith('.json')) {
      final lastSlash = clean.lastIndexOf('/');
      if (lastSlash > 8) {
        clean = clean.substring(0, lastSlash);
      }
    }
    return clean.replaceAll(RegExp(r'/+$'), '');
  }

  static String? extractManifestUrl(String rawUrl) {
    final trimmed = rawUrl.trim();
    if (trimmed.toLowerCase().endsWith('.json')) {
      return trimmed;
    }
    return null;
  }

  @visibleForTesting
  void setHttpClientForTesting(http.Client client) {
    _http = client;
  }

  void loadFromJsonList(List<Map<String, dynamic>> raw) {
    if (raw.isEmpty) return;
    final parsed = raw
        .map(LosslessModuleSource.fromJson)
        .where((m) => m.baseUrl.isNotEmpty)
        .toList();
    if (parsed.isEmpty) return;

    // Preserve built-in defaults (like Monochrome) when upgrading from older settings files
    final byId = <String, LosslessModuleSource>{};
    for (final m in _modules.where((m) => m.isBuiltIn)) {
      byId[m.id] = m;
    }
    for (final incoming in parsed) {
      final existing = byId[incoming.id];
      if (existing != null) {
        byId[incoming.id] = existing.copyWith(
          enabled: incoming.enabled,
          name: incoming.name.isNotEmpty ? incoming.name : existing.name,
          manifestUrl: incoming.manifestUrl ?? existing.manifestUrl,
          description: incoming.description ?? existing.description,
          apiKey: incoming.apiKey ?? existing.apiKey,
          moduleType: incoming.moduleType,
          username: incoming.username ?? existing.username,
          password: incoming.password ?? existing.password,
        );
      } else {
        byId[incoming.id] = incoming;
      }
    }

    _modules
      ..clear()
      ..addAll(byId.values);
    _streamCache.clear();
    notifyListeners();
  }

  List<Map<String, dynamic>> toJsonList() => _modules.map((m) => m.toJson()).toList();

  static bool isAllowedEndpointUrl(String rawUrl) {
    final normalized = AddonsRegistryService.normalizeUserUrl(rawUrl);
    final uri = Uri.tryParse(normalized);
    if (uri == null || uri.host.isEmpty) return false;
    final scheme = uri.scheme.toLowerCase();
    final host = uri.host.toLowerCase();
    // Block cloud metadata & link-local SSRF targets
    if (host == '169.254.169.254' || host.startsWith('169.254.')) return false;
    if (scheme == 'https') return true;
    // Permit HTTP on local loopback and private LAN servers (e.g. Navidrome/Subsonic)
    if (scheme == 'http') {
      return AddonsRegistryService.isPrivateLanHost(host);
    }
    return false;
  }

  static Map<String, String> _authHeadersFor(
    LosslessModuleSource mod, {
    String method = 'GET',
    String path = '/',
  }) {
    final key = mod.apiKey?.trim() ?? '';
    if (key.isEmpty) {
      return const {'Accept': 'application/json, audio/*;q=0.9'};
    }
    final ts = (DateTime.now().millisecondsSinceEpoch ~/ 1000).toString();
    final sig = crypto.Hmac(crypto.sha256, utf8.encode(key))
        .convert(utf8.encode('$ts:${method.toUpperCase()}:$path'))
        .toString();
    return {
      'Accept': 'application/json, audio/*;q=0.9',
      'X-API-Key': key,
      'Authorization': key.startsWith('Bearer ') ? key : 'Bearer $key',
      'X-Timestamp': ts,
      'X-Signature': sig,
    };
  }

  void addModule({
    required String name,
    required String baseUrl,
    String? manifestUrl,
    String? description,
    String? apiKey,
    String moduleType = 'json',
    String? username,
    String? password,
    String? id,
  }) {
    final rawTrimmed = AddonsRegistryService.normalizeUserUrl(baseUrl);
    if (!isAllowedEndpointUrl(rawTrimmed)) return;
    final normalized = normalizeBaseUrl(rawTrimmed);
    if (!isAllowedEndpointUrl(normalized)) return;
    final resolvedManifest = manifestUrl ?? extractManifestUrl(rawTrimmed);
    final cleanKey = apiKey?.trim();

    // Avoid duplicating an existing module pointing at the exact same base URL
    final existingIdx = _modules.indexWhere((m) => m.baseUrl.toLowerCase() == normalized.toLowerCase());
    if (existingIdx != -1) {
      final existing = _modules[existingIdx];
      _modules[existingIdx] = existing.copyWith(
        name: name.trim().isNotEmpty ? name.trim() : existing.name,
        manifestUrl: resolvedManifest ?? existing.manifestUrl,
        description: description ?? existing.description,
        apiKey: (cleanKey != null && cleanKey.isNotEmpty) ? cleanKey : existing.apiKey,
        moduleType: moduleType,
        username: (username != null && username.trim().isNotEmpty) ? username.trim() : existing.username,
        password: (password != null && password.isNotEmpty) ? password : existing.password,
        enabled: true,
      );
      _streamCache.clear();
      notifyListeners();
      return;
    }

    _modules.add(
      LosslessModuleSource(
        id: (id != null && id.trim().isNotEmpty) ? id.trim() : 'mod_${DateTime.now().millisecondsSinceEpoch}',
        name: name.trim().isEmpty ? Uri.tryParse(normalized)?.host ?? 'Lossless Module' : name.trim(),
        baseUrl: normalized,
        manifestUrl: resolvedManifest,
        description: description,
        apiKey: (cleanKey != null && cleanKey.isNotEmpty) ? cleanKey : null,
        moduleType: moduleType,
        username: username?.trim(),
        password: password,
        enabled: true,
        isOpenArchive: normalized.contains('archive.org'),
      ),
    );
    _streamCache.clear();
    notifyListeners();
  }

  /// Registers an OpenSubsonic / Subsonic / Navidrome personal lossless FLAC server.
  LosslessModuleSource? addSubsonicServer({
    required String name,
    required String serverUrl,
    required String username,
    required String password,
  }) {
    final normalizedUrl = normalizeBaseUrl(serverUrl);
    if (!isAllowedEndpointUrl(normalizedUrl)) return null;
    if (username.trim().isEmpty || password.isEmpty) return null;

    addModule(
      name: name.trim().isEmpty ? 'Subsonic (${Uri.tryParse(normalizedUrl)?.host ?? 'FLAC'})' : name.trim(),
      baseUrl: normalizedUrl,
      description: 'Personal OpenSubsonic / Navidrome FLAC server (${username.trim()})',
      moduleType: 'subsonic',
      username: username.trim(),
      password: password,
    );
    return _modules.where((m) => m.baseUrl.toLowerCase() == normalizedUrl.toLowerCase()).firstOrNull;
  }

  /// Fetches a JSON addon manifest (e.g. `https://.../manifest.json`), extracts metadata
  /// (`id`, `name`, `description`, optional `baseUrl`), and registers the lossless addon module.
  Future<LosslessModuleSource?> installFromManifestUrl(
    String rawUrl, {
    String? fallbackName,
    String? apiKey,
  }) async {
    final trimmed = AddonsRegistryService.normalizeUserUrl(rawUrl);
    if (!isAllowedEndpointUrl(trimmed)) return null;

    var normalizedBase = normalizeBaseUrl(trimmed);
    final manifestUriStr = trimmed.toLowerCase().endsWith('.json')
        ? trimmed
        : '$normalizedBase/manifest.json';

    String resolvedName = (fallbackName ?? '').trim();
    String? resolvedDesc;
    String? resolvedId;
    final cleanKey = apiKey?.trim();
    final headers = <String, String>{
      'Accept': 'application/json',
      if (cleanKey != null && cleanKey.isNotEmpty) ...{
        'X-API-Key': cleanKey,
        'Authorization': cleanKey.startsWith('Bearer ') ? cleanKey : 'Bearer $cleanKey',
      },
    };

    try {
      final resp = await _http
          .get(Uri.parse(manifestUriStr), headers: headers)
          .timeout(const Duration(seconds: 6));
      if (resp.statusCode == 200 && resp.body.trim().startsWith('{')) {
        final json = jsonDecode(resp.body);
        if (json is Map<String, dynamic>) {
          final mName = json['name']?.toString().trim() ?? '';
          final mVer = json['version']?.toString().trim() ?? '';
          if (resolvedName.isEmpty && mName.isNotEmpty) {
            resolvedName = mVer.isNotEmpty ? '$mName v$mVer' : mName;
          }
          final mDesc = json['description']?.toString().trim() ?? '';
          if (mDesc.isNotEmpty) resolvedDesc = mDesc;
          final mId = json['id']?.toString().trim() ?? '';
          if (mId.isNotEmpty) resolvedId = mId;
          final mBase = (json['baseUrl'] ?? json['apiUrl'] ?? json['endpoint'])?.toString().trim() ?? '';
          if (mBase.isNotEmpty && isAllowedEndpointUrl(mBase)) {
            normalizedBase = normalizeBaseUrl(mBase);
          }
        }
      }
    } catch (e) {
      debugPrint('[LosslessModule] Manifest probe note for $manifestUriStr: $e');
    }

    addModule(
      id: resolvedId,
      name: resolvedName,
      baseUrl: normalizedBase,
      manifestUrl: manifestUriStr,
      description: resolvedDesc,
      apiKey: cleanKey,
    );
    return _modules.where((m) => m.baseUrl.toLowerCase() == normalizedBase.toLowerCase()).firstOrNull;
  }

  void updateModuleConfig(
    String id, {
    String? name,
    String? baseUrl,
    String? apiKey,
    String? username,
    String? password,
  }) {
    for (int i = 0; i < _modules.length; i++) {
      if (_modules[i].id == id) {
        final cur = _modules[i];
        String? nextBase;
        if (baseUrl != null && baseUrl.trim().isNotEmpty && isAllowedEndpointUrl(baseUrl)) {
          nextBase = normalizeBaseUrl(baseUrl);
        }
        _modules[i] = cur.copyWith(
          name: (name != null && name.trim().isNotEmpty) ? name.trim() : cur.name,
          baseUrl: nextBase ?? cur.baseUrl,
          apiKey: apiKey != null ? apiKey.trim() : cur.apiKey,
          username: username != null ? username.trim() : cur.username,
          password: password != null && password.isNotEmpty ? password : cur.password,
        );
        _streamCache.clear();
        notifyListeners();
        return;
      }
    }
  }

  void removeModule(String id) {
    _modules.removeWhere((m) => m.id == id);
    _streamCache.clear();
    notifyListeners();
  }

  void setModuleEnabled(String id, bool enabled) {
    for (int i = 0; i < _modules.length; i++) {
      if (_modules[i].id == id) {
        _modules[i] = _modules[i].copyWith(enabled: enabled);
        _streamCache.clear();
        notifyListeners();
        return;
      }
    }
  }

  Map<String, String> _subsonicAuthParams(LosslessModuleSource mod) {
    final user = mod.username?.trim() ?? '';
    final pass = mod.password ?? '';
    final rand = Random();
    final salt = List.generate(8, (_) => rand.nextInt(36).toRadixString(36)).join();
    final token = crypto.md5.convert(utf8.encode('$pass$salt')).toString();
    return {
      'u': user,
      't': token,
      's': salt,
      'v': '1.16.1',
      'c': 'ArgonMusic',
      'f': 'json',
    };
  }

  Future<bool> checkModuleHealth(String id) async {
    final mod = _modules.where((m) => m.id == id).firstOrNull;
    if (mod == null) return false;
    final sw = Stopwatch()..start();
    try {
      if (mod.isSubsonic) {
        final pingUri = Uri.parse('${mod.baseUrl}/rest/ping.view').replace(
          queryParameters: _subsonicAuthParams(mod),
        );
        final resp = await _http.get(pingUri).timeout(const Duration(seconds: 6));
        sw.stop();
        bool ok = false;
        String msg = 'HTTP ${resp.statusCode}';
        if (resp.statusCode == 200) {
          final decoded = jsonDecode(resp.body);
          final sub = decoded is Map ? decoded['subsonic-response'] : null;
          if (sub is Map && sub['status'] == 'ok') {
            ok = true;
            msg = 'Online (${sw.elapsedMilliseconds}ms)';
          } else if (sub is Map && sub['error'] is Map) {
            msg = sub['error']['message']?.toString() ?? 'Auth failed';
          }
        }
        mod.lastLatencyMs = sw.elapsedMilliseconds;
        mod.lastHealthy = ok;
        mod.lastStatusMessage = msg;
        notifyListeners();
        return ok;
      }

      final probeUrls = mod.isOpenArchive
          ? ['${mod.baseUrl}/advancedsearch.php?q=format:Flac&rows=1&output=json']
          : (_isMonochromeV2Module(mod)
              ? ['${mod.baseUrl}/search?q=test&limit=1']
              : [
                  if (mod.manifestUrl != null && mod.manifestUrl!.isNotEmpty) mod.manifestUrl!,
                  '${mod.baseUrl}/manifest.json',
                  '${mod.baseUrl}/health',
                  '${mod.baseUrl}/search?q=test&limit=1',
                ]);
      bool ok = false;
      int lastCode = 0;
      final headers = _authHeadersFor(mod);
      for (final probeUrl in probeUrls) {
        try {
          final resp = await _http
              .get(Uri.parse(probeUrl), headers: headers)
              .timeout(const Duration(seconds: 5));
          lastCode = resp.statusCode;
          if (resp.statusCode >= 200 && resp.statusCode < 400) {
            ok = true;
            break;
          }
        } catch (_) {}
      }
      sw.stop();
      mod.lastLatencyMs = sw.elapsedMilliseconds;
      mod.lastHealthy = ok;
      mod.lastStatusMessage = ok
          ? 'Online (${sw.elapsedMilliseconds}ms)'
          : (lastCode > 0 ? 'HTTP $lastCode' : 'Unreachable');
    } catch (_) {
      sw.stop();
      mod.lastHealthy = false;
      mod.lastLatencyMs = sw.elapsedMilliseconds;
      mod.lastStatusMessage = 'Unreachable';
    }
    notifyListeners();
    return mod.lastHealthy ?? false;
  }

  String _cacheKeyFor(Track track) =>
      '${TrackMatcher.cleanTitle(track.title)}|${TrackMatcher.primaryArtist(track.artistName)}|${track.durationMs}';

  void setModuleApiKey(String id, String apiKey) {
    for (int i = 0; i < _modules.length; i++) {
      if (_modules[i].id == id) {
        _modules[i] = _modules[i].copyWith(apiKey: apiKey.trim());
        _streamCache.clear();
        notifyListeners();
        return;
      }
    }
  }

  /// Evicts a track from the lossless stream cache (e.g. if a CDN URL expired or errored).
  void invalidateCacheForTrack(Track track) {
    final key = _cacheKeyFor(track);
    _streamCache.remove(key);
    _resolvedModuleByTrackKey.remove(key);
    _resolvedModuleByTrackKey.remove(track.id);
    _resolvedModuleByTrackKey.remove(_attributionKeyFor(track));
  }

  /// Resolves a single module's lossless stream for [track], caching successful hits.
  Future<AudioStreamSource?> resolveStreamForModule(
    LosslessModuleSource mod,
    Track track,
  ) async {
    if (!mod.enabled) return null;
    final cacheKey = '${_cacheKeyFor(track)}|${mod.id}';
    if (_streamCache.containsKey(cacheKey)) {
      return _streamCache[cacheKey];
    }

    try {
      final stream = mod.isSubsonic
          ? await _querySubsonicModule(mod, track)
          : (mod.isOpenArchive
              ? await _queryArchiveOrg(mod, track)
              : (_isQobuzAddonModule(mod)
                  ? await _queryQobuzAddonModule(mod, track)
                  : (_isMonochromeV2Module(mod)
                      ? await _queryMonochromeV2(mod, track)
                      : (_isMuzoDataModule(mod)
                          ? await _queryMuzoDataModule(mod, track)
                          : await _queryCustomJsonModule(mod, track)))));
      if (stream != null && stream.isLossless && stream.url.isNotEmpty) {
        _streamCache[cacheKey] = stream;
        _recordResolvedModule(track, mod.name);
        notifyListeners();
        return stream;
      }
    } catch (e) {
      debugPrint('[LosslessModule] ${mod.name} lookup note: $e');
    }

    if (!MonochromeSessionService.instance.verificationNeeded) {
      _streamCache[cacheKey] = null;
    }
    return null;
  }

  /// Resolves a verified lossless FLAC/ALAC/WAV stream from configured modules.
  /// User-added custom modules & personal Subsonic servers are prioritized first,
  /// followed by built-in modules. Returns null cleanly when no verified lossless
  /// match exists so standard streaming fallback triggers.
  Future<AudioStreamSource?> resolveLosslessStream(
    Track track, {
    List<String>? preferredModuleIds,
  }) async {
    final List<LosslessModuleSource> enabledModules;
    if (preferredModuleIds != null && preferredModuleIds.isNotEmpty) {
      final modById = {for (final m in _modules.where((m) => m.enabled)) m.id: m};
      enabledModules = <LosslessModuleSource>[];
      for (final id in preferredModuleIds) {
        final m = modById.remove(id);
        if (m != null) enabledModules.add(m);
      }
      enabledModules.addAll(modById.values);
    } else {
      enabledModules = [
        ..._modules.where((m) => m.enabled && !m.isBuiltIn),
        ..._modules.where((m) => m.enabled && m.isBuiltIn),
      ];
    }
    if (enabledModules.isEmpty) return null;

    for (final mod in enabledModules) {
      final stream = await resolveStreamForModule(mod, track);
      if (stream != null && stream.isLossless && stream.url.isNotEmpty) {
        return stream;
      }
    }
    return null;
  }

  /// Queries a user-configured Subsonic / OpenSubsonic / Navidrome server via
  /// official `/rest/search3.view` + `/rest/stream.view` endpoints.
  Future<AudioStreamSource?> _querySubsonicModule(LosslessModuleSource mod, Track target) async {
    final cleanTitle = TrackMatcher.cleanTitle(target.title);
    final primaryArtist = TrackMatcher.primaryArtist(target.artistName);
    if (cleanTitle.isEmpty) return null;

    final params = {
      ..._subsonicAuthParams(mod),
      'query': '$cleanTitle $primaryArtist'.trim(),
      'songCount': '8',
      'albumCount': '0',
      'artistCount': '0',
    };
    final searchUri = Uri.parse('${mod.baseUrl}/rest/search3.view').replace(queryParameters: params);
    final resp = await _http.get(searchUri).timeout(const Duration(seconds: 6));
    if (resp.statusCode != 200) return null;

    final decoded = jsonDecode(resp.body);
    final subResp = decoded is Map ? decoded['subsonic-response'] : null;
    if (subResp is! Map || subResp['status'] != 'ok') return null;
    final searchRes = subResp['searchResult3'];
    final rawSongs = searchRes is Map ? (searchRes['song'] as List<dynamic>? ?? const []) : const [];
    if (rawSongs.isEmpty) return null;

    final candidates = <Track>[];
    final metaById = <String, Map<String, dynamic>>{};
    for (final raw in rawSongs.whereType<Map>()) {
      final item = Map<String, dynamic>.from(raw);
      final id = item['id']?.toString() ?? '';
      final title = item['title']?.toString() ?? '';
      if (id.isEmpty || title.isEmpty) continue;
      final suffix = (item['suffix'] ?? '').toString().toLowerCase();
      final contentType = (item['contentType'] ?? '').toString().toLowerCase();
      final isLossless = _isLosslessCodec(suffix) || _isLosslessCodec(contentType);
      if (!isLossless) continue;
      final durSec = item['duration'] is num ? (item['duration'] as num).round() : 0;
      final sr = item['samplingRate'] is num ? (item['samplingRate'] as num).round() : 44100;
      final bd = item['bitDepth'] is num ? (item['bitDepth'] as num).round() : 16;
      final br = item['bitRate'] is num ? (item['bitRate'] as num).round() : 1411;
      candidates.add(Track(
        id: id,
        title: title,
        artistName: item['artist']?.toString() ?? '',
        albumName: item['album']?.toString() ?? '',
        durationMs: durSec * 1000,
        sourceProviderId: 'lossless_module',
        isLossless: true,
        codec: suffix.isEmpty ? 'flac' : suffix,
        sampleRate: sr,
        bitDepth: bd,
        bitrateKbps: br,
      ));
      metaById[id] = item;
    }
    if (candidates.isEmpty) return null;

    final best = TrackMatcher.selectBestMatch(target, candidates, maxDeltaMs: 5000);
    if (best == null) return null;

    final streamParams = {
      ..._subsonicAuthParams(mod),
      'id': best.id,
      'format': 'raw',
    };
    final streamUrl = Uri.parse('${mod.baseUrl}/rest/stream.view')
        .replace(queryParameters: streamParams)
        .toString();
    if (!isAllowedEndpointUrl(streamUrl)) return null;

    return AudioStreamSource(
      url: streamUrl,
      isLocalFile: false,
      codec: best.codec ?? 'flac',
      bitrateKbps: best.bitrateKbps ?? 1411,
      sampleRate: best.sampleRate ?? 44100,
      bitDepth: best.bitDepth ?? 16,
      isLossless: true,
      durationMs: best.durationMs > 0 ? best.durationMs : null,
    );
  }

  static bool _isQobuzAddonModule(LosslessModuleSource mod) {
    final lower = mod.baseUrl.toLowerCase();
    return mod.id == 'com.igameten10.qobuz' ||
        lower.contains('qbz-api.fly.dev') ||
        lower.contains('qobuz');
  }

  DateTime? _qobuzRateLimitUntil;

  /// Declarative HTTP Qobuz FLAC / Hi-Res addon resolver (`GET /search` -> `GET /stream/{id}`).
  /// Fast-failing with strict [TrackMatcher] verification, rate-limit backoff, and zero cookies.
  Future<AudioStreamSource?> _queryQobuzAddonModule(
    LosslessModuleSource mod,
    Track target,
  ) async {
    if (_qobuzRateLimitUntil != null && DateTime.now().isBefore(_qobuzRateLimitUntil!)) {
      return null;
    }
    final cleanTitle = TrackMatcher.cleanTitle(target.title);
    final primaryArtist = TrackMatcher.primaryArtist(target.artistName);
    if (cleanTitle.isEmpty) return null;

    final query = '$cleanTitle $primaryArtist'.trim();
    final base = normalizeBaseUrl(mod.baseUrl);
    if (base.isEmpty || !isAllowedEndpointUrl(base)) return null;

    final searchUri = Uri.parse('$base/search').replace(
      queryParameters: {'q': query, 'type': 'track'},
    );
    final searchResp = await _http.get(
      searchUri,
      headers: const {'Accept': 'application/json', 'User-Agent': 'ArgonMusic/3.9.38'},
    ).timeout(const Duration(seconds: 5));

    if (searchResp.statusCode == 429) {
      _qobuzRateLimitUntil = DateTime.now().add(const Duration(seconds: 20));
      return null;
    }
    if (searchResp.statusCode != 200) return null;

    final decoded = jsonDecode(searchResp.body);
    if (decoded is! Map) return null;
    final rawTracks = decoded['tracks'];
    if (rawTracks is! List || rawTracks.isEmpty) return null;

    final candidates = <Track>[];
    for (final raw in rawTracks.whereType<Map>()) {
      final id = raw['id']?.toString().trim() ?? '';
      final title = raw['title']?.toString().trim() ?? '';
      if (id.isEmpty || title.isEmpty) continue;
      final durNum = raw['duration'];
      final durMs = durNum is num
          ? (durNum > 10000 ? durNum.round() : (durNum * 1000).round())
          : 0;
      candidates.add(Track(
        id: id,
        title: title,
        artistName: (raw['artist'] ?? '').toString().trim(),
        albumName: (raw['album'] ?? '').toString().trim(),
        durationMs: durMs,
        coverUrl: raw['artworkURL']?.toString(),
        sourceProviderId: 'lossless_module',
        isLossless: true,
        codec: 'flac',
      ));
    }
    if (candidates.isEmpty) return null;

    final best = TrackMatcher.selectBestMatch(target, candidates, maxDeltaMs: 4500);
    if (best == null) return null;

    // Try requested quality tier (hi-res-24 / hi-res / lossless), cascading down cleanly to CD lossless.
    final qualitiesToTry = <String>['hi-res', 'lossless'];
    for (final q in qualitiesToTry) {
      try {
        final streamUri = Uri.parse('$base/stream/${Uri.encodeComponent(best.id)}')
            .replace(queryParameters: {'quality': q});
        final streamResp = await _http.get(
          streamUri,
          headers: const {'Accept': 'application/json', 'User-Agent': 'ArgonMusic/3.9.38'},
        ).timeout(const Duration(seconds: 6));

        if (streamResp.statusCode == 429) {
          _qobuzRateLimitUntil = DateTime.now().add(const Duration(seconds: 20));
          return null;
        }
        if (streamResp.statusCode != 200) continue;

        final sJson = jsonDecode(streamResp.body);
        if (sJson is! Map) continue;
        final encrypted = sJson['encrypted'];
        if (encrypted == true || encrypted?.toString().toLowerCase() == 'true') {
          continue;
        }
        final url = (sJson['url'] ?? '').toString().trim();
        if (url.isEmpty || !url.startsWith('https://')) continue;
        // Reject corrupted doubled-origin URLs
        final schemeEnd = url.indexOf('://');
        final originEnd = schemeEnd >= 0 ? url.indexOf('/', schemeEnd + 3) : -1;
        if (originEnd > 0 && url.indexOf(url.substring(0, originEnd), originEnd) >= 0) {
          continue;
        }

        final codec = (sJson['codec'] ?? sJson['format'] ?? 'flac').toString().toLowerCase();
        final isFlacOrLossless = _isLosslessCodec(codec);
        if (!isFlacOrLossless) continue;

        final rawSr = sJson['sampleRate'];
        int sampleRate = 44100;
        if (rawSr is num && rawSr > 0) {
          sampleRate = rawSr < 1000 ? (rawSr * 1000).round() : rawSr.round();
        }
        final rawBd = sJson['bitDepth'];
        final bitDepth = (rawBd is num && rawBd >= 8 && rawBd <= 32) ? rawBd.round() : 16;
        final rawBr = sJson['bitrate'];
        final bitrateKbps = (rawBr is num && rawBr > 0)
            ? (rawBr > 3000 ? (rawBr / 1000).round() : rawBr.round())
            : ((sampleRate * bitDepth * 2 * 0.65) / 1000).round();

        return AudioStreamSource(
          url: url,
          isLocalFile: false,
          codec: codec.isEmpty ? 'flac' : codec,
          bitrateKbps: bitrateKbps,
          sampleRate: sampleRate,
          bitDepth: bitDepth,
          isLossless: true,
          durationMs: best.durationMs > 0 ? best.durationMs : null,
        );
      } catch (_) {}
    }
    return null;
  }

  static bool _isMonochromeV2Module(LosslessModuleSource mod) {
    final lower = mod.baseUrl.toLowerCase();
    return mod.id == 'org.monochrome.music' || lower.contains('apiv2.monochrome.st');
  }

  static bool _isMuzoDataModule(LosslessModuleSource mod) {
    final lower = mod.baseUrl.toLowerCase();
    return mod.id == 'in.kouzu.data.muzo' || lower.contains('data.kouzu.in');
  }

  static String _parseMonochromeArtists(Map<String, dynamic> item) {
    if (item['artistNames'] is List && (item['artistNames'] as List).isNotEmpty) {
      return (item['artistNames'] as List)
          .map((e) => e.toString().trim())
          .where((e) => e.isNotEmpty)
          .join(', ');
    }
    if (item['artists'] is List && (item['artists'] as List).isNotEmpty) {
      return (item['artists'] as List)
          .whereType<Map>()
          .map((a) => (a['name'] ?? a['displayName'] ?? '').toString().trim())
          .where((e) => e.isNotEmpty)
          .join(', ');
    }
    return (item['artist'] ?? item['artistName'] ?? 'Unknown Artist').toString();
  }

  Future<AudioStreamSource?> _queryMonochromeV2(
    LosslessModuleSource mod,
    Track target,
  ) async {
    final sessionSvc = MonochromeSessionService.instance;
    if (!sessionSvc.hasValidSession) {
      sessionSvc.markVerificationNeeded();
      return null;
    }

    final cleanTitle = TrackMatcher.cleanTitle(target.title);
    final primaryArtist = TrackMatcher.primaryArtist(target.artistName);
    if (cleanTitle.isEmpty) return null;

    final query = '$cleanTitle $primaryArtist'.trim();
    final searchUri = Uri.parse('${mod.baseUrl}/search').replace(
      queryParameters: {'q': query, 'limit': '8'},
    );
    final resp = await _http
        .get(searchUri, headers: const {'Accept': 'application/json'})
        .timeout(const Duration(seconds: 4));
    if (resp.statusCode != 200) return null;

    final decoded = jsonDecode(resp.body);
    final rawTracks = decoded is Map<String, dynamic>
        ? (decoded['tracks'] as List<dynamic>? ?? const [])
        : const [];
    if (rawTracks.isEmpty) return null;

    final candidates = <Track>[];
    for (final raw in rawTracks.whereType<Map>()) {
      final item = Map<String, dynamic>.from(raw);
      final rawId = (item['trackId'] ?? item['id'] ?? '').toString().trim();
      final title = (item['title'] ?? '').toString().trim();
      if (rawId.isEmpty || title.isEmpty) continue;
      final rawDur = item['duration'];
      final durMs = rawDur is num
          ? (rawDur > 10000 ? rawDur.round() : (rawDur * 1000).round())
          : 0;
      candidates.add(Track(
        id: rawId,
        title: title,
        artistName: _parseMonochromeArtists(item),
        albumName: (item['albumTitle'] ?? item['releaseTitle'] ?? '').toString(),
        durationMs: durMs,
        coverUrl: (item['artwork'] ?? item['cover'])?.toString(),
        sourceProviderId: 'lossless_module',
        isLossless: true,
        codec: 'FLAC',
        sampleRate: 44100,
        bitDepth: 16,
        bitrateKbps: 1411,
      ));
    }

    if (candidates.isEmpty) return null;
    final best = TrackMatcher.selectBestMatch(target, candidates, maxDeltaMs: 6500);
    if (best == null) return null;

    final streamUrl = sessionSvc.attachSession('${mod.baseUrl}/track/${Uri.encodeComponent(best.id)}');
    if (!isAllowedEndpointUrl(streamUrl)) return null;

    return AudioStreamSource(
      url: streamUrl,
      isLocalFile: false,
      codec: 'flac',
      bitrateKbps: 1411,
      sampleRate: 44100,
      bitDepth: 16,
      isLossless: true,
      durationMs: best.durationMs > 0
          ? best.durationMs
          : (target.durationMs > 0 ? target.durationMs : null),
    );
  }

  static String? _extractYouTubeVideoId(String rawId) {
    var id = rawId.trim();
    if (id.startsWith('yt:')) id = id.substring(3);
    if (id.startsWith('ytm:')) id = id.substring(4);
    if (RegExp(r'^[a-zA-Z0-9_-]{11}$').hasMatch(id)) return id;
    return null;
  }

  Future<AudioStreamSource?> _queryMuzoDataModule(LosslessModuleSource mod, Track target) async {
    // data.kouzu.in requires authentication (returns 401 without an API key).
    // Skip immediately in 0ms when no API key is configured so it never starves
    // Archive.org or user-configured custom lossless modules.
    if (mod.apiKey == null || mod.apiKey!.trim().isEmpty) {
      return null;
    }
    String? videoId = _extractYouTubeVideoId(target.id);
    final headers = <String, String>{
      'Accept': 'application/json',
      if (mod.apiKey != null && mod.apiKey!.trim().isNotEmpty) ...{
        'X-API-Key': mod.apiKey!.trim(),
        'Authorization': 'Bearer ${mod.apiKey!.trim()}',
      },
    };

    if (videoId == null) {
      final cleanTitle = TrackMatcher.cleanTitle(target.title);
      final primaryArtist = TrackMatcher.primaryArtist(target.artistName);
      if (cleanTitle.isEmpty) return null;
      final searchUri = Uri.parse('${mod.baseUrl}/api/v1/ytm/search').replace(
        queryParameters: {
          'q': '$cleanTitle $primaryArtist'.trim(),
          'filter': 'songs',
          'limit': '5',
        },
      );
      final searchResp = await _http.get(searchUri, headers: headers).timeout(const Duration(seconds: 4));
      if (searchResp.statusCode != 200) return null;
      final decoded = jsonDecode(searchResp.body);
      final items = decoded is Map<String, dynamic> ? (decoded['items'] as List<dynamic>? ?? const []) : const [];
      final candidates = <Track>[];
      for (final raw in items.whereType<Map>()) {
        final item = Map<String, dynamic>.from(raw);
        final candId = item['id']?.toString() ?? '';
        if (_extractYouTubeVideoId(candId) == null) continue;
        final artists = (item['artists'] as List<dynamic>? ?? const [])
            .whereType<Map>()
            .map((a) => a['name']?.toString() ?? '')
            .where((n) => n.isNotEmpty)
            .join(', ');
        final durSec = item['durationSeconds'] is num ? (item['durationSeconds'] as num).round() : 0;
        candidates.add(Track(
          id: candId,
          title: item['title']?.toString() ?? '',
          artistName: artists,
          albumName: '',
          durationMs: durSec * 1000,
          sourceProviderId: 'lossless_module',
          isLossless: true,
        ));
      }
      final best = TrackMatcher.selectBestMatch(target, candidates, maxDeltaMs: 4000);
      videoId = best?.id;
    }

    if (videoId == null || videoId.isEmpty) return null;
    final streamUri = Uri.parse('${mod.baseUrl}/api/v1/stream/lossless').replace(
      queryParameters: {'id': videoId},
    );
    final resp = await _http.get(streamUri, headers: headers).timeout(const Duration(seconds: 4));
    if (resp.statusCode != 200) return null;
    final decoded = jsonDecode(resp.body);
    if (decoded is! Map<String, dynamic>) return null;
    String url = decoded['url']?.toString() ?? '';
    if (url.isEmpty && decoded['urls'] is List && (decoded['urls'] as List).isNotEmpty) {
      url = (decoded['urls'] as List).first.toString();
    }
    if (url.isEmpty && decoded['cdnInstances'] is List && (decoded['cdnInstances'] as List).isNotEmpty) {
      final cdnBase = (decoded['cdnInstances'] as List).first.toString().replaceAll(RegExp(r'/+$'), '');
      url = '$cdnBase/muzo/cdn/flac/lossless/$videoId';
    }
    if (!isAllowedEndpointUrl(url)) return null;
    final playbackUrl = await _maybeProxyStreamUrl(mod, url);
    return AudioStreamSource(
      url: playbackUrl,
      isLocalFile: false,
      codec: (decoded['format']?.toString().toLowerCase() ?? 'flac'),
      bitrateKbps: 1411,
      sampleRate: 44100,
      bitDepth: 16,
      isLossless: true,
      durationMs: target.durationMs > 0 ? target.durationMs : null,
    );
  }

  /// Returns a Track tagged with `lossless_module` when a verified lossless match exists.
  Future<Track?> findLosslessTrackMatch(Track track) async {
    final stream = await resolveLosslessStream(track);
    if (stream == null) return null;
    return track.copyWith(
      sourceProviderId: 'lossless_module',
      isLossless: true,
      codec: stream.codec,
      sampleRate: stream.sampleRate,
      bitDepth: stream.bitDepth,
      bitrateKbps: stream.bitrateKbps,
    );
  }

  Future<AudioStreamSource?> _resolveMonochromeStreamEndpoint(
    LosslessModuleSource mod,
    String trackId,
    int durationMs,
  ) async {
    try {
      final cleanId = trackId.replaceFirst(RegExp(r'^mono:'), '');
      final path = '/stream/$cleanId';
      final uri = Uri.parse('${mod.baseUrl}$path');
      final resp = await _http
          .get(uri, headers: _authHeadersFor(mod, method: 'GET', path: path))
          .timeout(const Duration(seconds: 7));

      // 1. Handle HTTP redirects (301/302/307/308) pointing directly at a FLAC CDN URL
      if (resp.statusCode >= 300 && resp.statusCode < 400) {
        final loc = resp.headers['location']?.trim() ?? '';
        if (loc.isNotEmpty && isAllowedEndpointUrl(loc)) {
          final playbackUrl = await _maybeProxyStreamUrl(mod, loc);
          final codec = _inferCodecFromUrl(loc);
          return AudioStreamSource(
            url: playbackUrl,
            isLocalFile: false,
            codec: _isLosslessCodec(codec) ? codec : 'flac',
            bitrateKbps: 1411,
            sampleRate: 44100,
            bitDepth: 16,
            isLossless: true,
            durationMs: durationMs > 0 ? durationMs : null,
          );
        }
        return null;
      }

      if (resp.statusCode != 200 && resp.statusCode != 206) return null;

      // 2. Handle direct binary audio streaming from /stream/{id} (audio/flac, audio/wav, octet-stream, fLaC magic)
      final ct = (resp.headers['content-type'] ?? '').toLowerCase();
      final bytes = resp.bodyBytes;
      final hasFlacMagic = bytes.length >= 4 &&
          bytes[0] == 0x66 && bytes[1] == 0x4C && bytes[2] == 0x61 && bytes[3] == 0x43;
      final hasWavMagic = bytes.length >= 4 &&
          bytes[0] == 0x52 && bytes[1] == 0x49 && bytes[2] == 0x46 && bytes[3] == 0x46;
      if (ct.startsWith('audio/') ||
          ct.contains('application/octet-stream') ||
          hasFlacMagic ||
          hasWavMagic) {
        final playbackUrl = await _maybeProxyStreamUrl(mod, uri.toString());
        final inferred = hasWavMagic || ct.contains('wav')
            ? 'wav'
            : (ct.contains('alac') ? 'alac' : 'flac');
        return AudioStreamSource(
          url: playbackUrl,
          isLocalFile: false,
          codec: inferred,
          bitrateKbps: 1411,
          sampleRate: 44100,
          bitDepth: 16,
          isLossless: true,
          durationMs: durationMs > 0 ? durationMs : null,
        );
      }

      // 3. Handle JSON responses: {streams:[...]}, {url}, {streamUrl}, {data:{url}}, or base64 {manifest}
      final decoded = jsonDecode(resp.body);
      if (decoded is! Map<String, dynamic>) return null;

      final nestedData = decoded['data'] is Map
          ? Map<String, dynamic>.from(decoded['data'] as Map)
          : decoded;

      // 3a. streams[] array
      final streams = (nestedData['streams'] ?? decoded['streams']) as List<dynamic>? ?? const [];
      for (final s in streams.whereType<Map>()) {
        final map = Map<String, dynamic>.from(s);
        final url = (map['url'] ?? map['streamURL'] ?? map['streamUrl'] ?? map['stream_url'])?.toString() ?? '';
        if (!isAllowedEndpointUrl(url)) continue;
        final codec = (map['codec'] ?? map['format'] ?? _inferCodecFromUrl(url)).toString().toLowerCase();
        final qualityStr = (map['audioQuality'] ?? map['quality'] ?? '').toString().toUpperCase();
        final isHiRes = qualityStr.contains('HI_RES') || qualityStr.contains('MASTER');
        final isLossless = _isLosslessCodec(codec) || qualityStr.contains('LOSSLESS') || map['isLossless'] == true;
        if (!isLossless) continue;
        final playbackUrl = await _maybeProxyStreamUrl(mod, url);
        return AudioStreamSource(
          url: playbackUrl,
          isLocalFile: false,
          codec: codec.isEmpty ? 'flac' : codec,
          bitrateKbps: (map['bitrateKbps'] is num) ? (map['bitrateKbps'] as num).round() : (isHiRes ? 2304 : 1411),
          sampleRate: (map['sampleRateHz'] is num) ? (map['sampleRateHz'] as num).round() : (isHiRes ? 96000 : 44100),
          bitDepth: (map['bitDepth'] is num) ? (map['bitDepth'] as num).round() : (isHiRes ? 24 : 16),
          isLossless: true,
          durationMs: durationMs > 0 ? durationMs : null,
        );
      }

      // 3b. Direct top-level / nested URL fields
      String directUrl = (nestedData['url'] ??
              nestedData['streamURL'] ??
              nestedData['streamUrl'] ??
              nestedData['stream_url'] ??
              nestedData['flacUrl'] ??
              nestedData['downloadUrl'] ??
              decoded['url'] ??
              decoded['streamURL'] ??
              decoded['streamUrl'])
          ?.toString() ??
          '';

      // 3c. Optional base64 JSON manifest field (`manifest` -> `{ urls: [...] }`)
      if (directUrl.isEmpty && nestedData['manifest'] is String) {
        try {
          final mJson = jsonDecode(utf8.decode(base64.decode(nestedData['manifest'] as String)));
          if (mJson is Map && mJson['urls'] is List && (mJson['urls'] as List).isNotEmpty) {
            directUrl = (mJson['urls'] as List).first.toString();
          }
        } catch (_) {}
      }

      if (directUrl.isNotEmpty && isAllowedEndpointUrl(directUrl)) {
        final codec = (nestedData['codec'] ?? nestedData['format'] ?? _inferCodecFromUrl(directUrl)).toString().toLowerCase();
        final qualityStr = (nestedData['audioQuality'] ?? nestedData['quality'] ?? '').toString().toUpperCase();
        final isHiRes = qualityStr.contains('HI_RES') || qualityStr.contains('MASTER');
        final playbackUrl = await _maybeProxyStreamUrl(mod, directUrl);
        return AudioStreamSource(
          url: playbackUrl,
          isLocalFile: false,
          codec: _isLosslessCodec(codec) ? codec : 'flac',
          bitrateKbps: (nestedData['bitrateKbps'] is num)
              ? (nestedData['bitrateKbps'] as num).round()
              : (isHiRes ? 2304 : 1411),
          sampleRate: (nestedData['sampleRateHz'] is num)
              ? (nestedData['sampleRateHz'] as num).round()
              : (isHiRes ? 96000 : 44100),
          bitDepth: (nestedData['bitDepth'] is num)
              ? (nestedData['bitDepth'] as num).round()
              : (isHiRes ? 24 : 16),
          isLossless: true,
          durationMs: durationMs > 0 ? durationMs : null,
        );
      }
    } catch (e) {
      debugPrint('[LosslessModule] Stream endpoint lookup note: $e');
    }
    return null;
  }

  Future<AudioStreamSource?> _queryCustomJsonModule(LosslessModuleSource mod, Track target) async {
    final cleanTitle = TrackMatcher.cleanTitle(target.title);
    final primaryArtist = TrackMatcher.primaryArtist(target.artistName);
    if (cleanTitle.isEmpty) return null;

    final uri = Uri.parse('${mod.baseUrl}/search').replace(queryParameters: {
      'q': '$cleanTitle $primaryArtist'.trim(),
      'title': target.title,
      'artist': target.artistName,
      if (target.durationMs > 0) 'durationMs': '${target.durationMs}',
    });

    final resp = await _http
        .get(uri, headers: _authHeadersFor(mod, method: 'GET', path: '/search'))
        .timeout(const Duration(seconds: 7));
    if (resp.statusCode != 200) return null;

    final decoded = jsonDecode(resp.body);
    dynamic rawItems;
    if (decoded is List) {
      rawItems = decoded;
    } else if (decoded is Map<String, dynamic>) {
      final dataObj = decoded['data'];
      rawItems = decoded['tracks'] ??
          decoded['results'] ??
          decoded['items'] ??
          decoded['songs'] ??
          (dataObj is Map
              ? (dataObj['tracks'] ?? dataObj['items'] ?? dataObj['results'] ?? dataObj['songs'])
              : (dataObj is List ? dataObj : const []));
    } else {
      rawItems = const [];
    }
    if (rawItems is! List || rawItems.isEmpty) return null;

    final candidates = <Track>[];
    final streamsByCandidateId = <String, AudioStreamSource>{};
    final pendingStreamLookupIds = <String, int>{};

    for (int i = 0; i < rawItems.length; i++) {
      final raw = rawItems[i];
      if (raw is! Map) continue;
      final item = Map<String, dynamic>.from(raw);
      final url = (item['streamURL'] ??
              item['streamUrl'] ??
              item['stream_url'] ??
              item['url'] ??
              item['flacUrl'] ??
              item['downloadUrl'])
          ?.toString() ??
          '';
      final candId = (item['trackId'] ?? item['id'])?.toString() ?? '${mod.id}_$i';

      final codec = (item['codec'] ?? item['format'] ?? _inferCodecFromUrl(url)).toString().toLowerCase();
      final qualityTag = (item['audioQuality'] ?? item['quality'] ?? '').toString().toUpperCase();
      final isHiRes = qualityTag.contains('HI_RES') || qualityTag.contains('MASTER');
      final hasDirectUrl = url.isNotEmpty && isAllowedEndpointUrl(url);
      final declaredLossless = item['isLossless'] == true ||
          _isLosslessCodec(codec) ||
          qualityTag.contains('LOSSLESS') ||
          qualityTag.contains('FLAC') ||
          (!hasDirectUrl && candId.isNotEmpty);
      if (!declaredLossless) continue;

      final dynamic durRaw = item['durationMs'] ??
          ((item['durationSec'] is num)
              ? (item['durationSec'] as num) * 1000
              : ((item['duration'] is num)
                  ? ((item['duration'] as num) > 10000
                      ? (item['duration'] as num)
                      : (item['duration'] as num) * 1000)
                  : 0));
      final durMs = (durRaw is num) ? durRaw.round() : 0;
      final sampleRate = (item['sampleRateHz'] is num)
          ? (item['sampleRateHz'] as num).round()
          : (isHiRes ? 96000 : 44100);
      final bitDepth = (item['bitDepth'] is num)
          ? (item['bitDepth'] as num).round()
          : (isHiRes ? 24 : 16);
      final bitrateKbps = (item['bitrateKbps'] is num)
          ? (item['bitrateKbps'] as num).round()
          : (isHiRes ? 2304 : 1411);

      if (!hasDirectUrl && candId.isEmpty) continue;

      final candTrack = Track(
        id: candId,
        title: item['title']?.toString() ?? '',
        artistName: (item['artist'] ?? item['artistName'] ?? '').toString(),
        albumName: (item['album'] ?? item['albumName'] ?? '').toString(),
        durationMs: durMs,
        coverUrl: (item['artworkURL'] ?? item['albumArtworkURL'] ?? item['coverUrl'])?.toString(),
        sourceProviderId: 'lossless_module',
        isLossless: true,
        codec: codec.isEmpty ? 'flac' : codec,
        sampleRate: sampleRate,
        bitDepth: bitDepth,
        bitrateKbps: bitrateKbps,
      );
      candidates.add(candTrack);
      if (hasDirectUrl) {
        streamsByCandidateId[candId] = AudioStreamSource(
          url: url,
          isLocalFile: false,
          codec: codec.isEmpty ? 'flac' : codec,
          bitrateKbps: bitrateKbps,
          sampleRate: sampleRate,
          bitDepth: bitDepth,
          isLossless: true,
          durationMs: durMs > 0 ? durMs : null,
        );
      } else {
        pendingStreamLookupIds[candId] = durMs;
      }
    }

    if (candidates.isEmpty) return null;
    final best = TrackMatcher.selectBestMatch(target, candidates, maxDeltaMs: 4000);
    if (best == null) return null;
    final direct = streamsByCandidateId[best.id];
    if (direct != null) {
      final proxied = await _maybeProxyStreamUrl(mod, direct.url);
      if (proxied == direct.url) return direct;
      return AudioStreamSource(
        url: proxied,
        isLocalFile: direct.isLocalFile,
        codec: direct.codec,
        bitrateKbps: direct.bitrateKbps,
        sampleRate: direct.sampleRate,
        bitDepth: direct.bitDepth,
        isLossless: direct.isLossless,
        durationMs: direct.durationMs,
      );
    }
    if (pendingStreamLookupIds.containsKey(best.id)) {
      return _resolveMonochromeStreamEndpoint(mod, best.id, pendingStreamLookupIds[best.id]!);
    }
    return null;
  }

  Future<AudioStreamSource?> _resolveArchiveIdentifier(
    LosslessModuleSource mod,
    String identifier, {
    int targetDurationMs = 0,
  }) async {
    final metaResp = await _http
        .get(Uri.parse('${mod.baseUrl}/metadata/$identifier'))
        .timeout(const Duration(seconds: 5));
    if (metaResp.statusCode != 200) return null;
    final metaJson = jsonDecode(metaResp.body) as Map<String, dynamic>?;
    final files = metaJson?['files'] as List<dynamic>? ?? const [];
    for (final f in files.whereType<Map>()) {
      final name = f['name']?.toString() ?? '';
      final fmt = f['format']?.toString().toUpperCase() ?? '';
      if (!name.toLowerCase().endsWith('.flac') && !fmt.contains('FLAC')) continue;
      final lengthSec = double.tryParse(f['length']?.toString() ?? '') ?? 0.0;
      if (targetDurationMs > 0 && lengthSec > 0 && (lengthSec * 1000 - targetDurationMs).abs() > 8000) {
        continue;
      }
      final encodedPath = name
          .split('/')
          .where((seg) => seg.isNotEmpty)
          .map(Uri.encodeComponent)
          .join('/');
      final url = '${mod.baseUrl}/download/$identifier/$encodedPath';
      final durMs = lengthSec > 0 ? (lengthSec * 1000).round() : null;
      return AudioStreamSource(
        url: url,
        isLocalFile: false,
        codec: 'flac',
        bitrateKbps: 1100,
        sampleRate: 44100,
        bitDepth: 16,
        isLossless: true,
        durationMs: durMs,
      );
    }
    return null;
  }

  Future<AudioStreamSource?> _queryArchiveOrg(LosslessModuleSource mod, Track target) async {
    final cleanTitle = TrackMatcher.cleanTitle(target.title);
    final primaryArtist = TrackMatcher.primaryArtist(target.artistName);
    if (cleanTitle.isEmpty || primaryArtist.isEmpty) return null;

    final queries = [
      'title:("$cleanTitle") AND creator:("$primaryArtist") AND format:(Flac) AND mediatype:(audio)',
      'title:($cleanTitle) AND creator:($primaryArtist) AND format:(Flac) AND mediatype:(audio)',
      '($cleanTitle $primaryArtist) AND format:(Flac) AND mediatype:(audio)',
    ];

    List<dynamic> docs = const [];
    for (final query in queries) {
      final searchUri = Uri.parse('${mod.baseUrl}/advancedsearch.php').replace(queryParameters: {
        'q': query,
        'fl[]': 'identifier,title,creator',
        'rows': '5',
        'output': 'json',
      });
      final resp = await _http.get(searchUri).timeout(const Duration(seconds: 5));
      if (resp.statusCode != 200) continue;
      final decoded = jsonDecode(resp.body) as Map<String, dynamic>?;
      final found = decoded?['response']?['docs'] as List<dynamic>? ?? const [];
      if (found.isNotEmpty) {
        docs = found;
        break;
      }
    }
    if (docs.isEmpty) return null;

    for (final doc in docs.whereType<Map>()) {
      final identifier = doc['identifier']?.toString() ?? '';
      final docTitle = doc['title']?.toString() ?? '';
      final docCreator = (doc['creator'] is List)
          ? (doc['creator'] as List).join(', ')
          : (doc['creator']?.toString() ?? '');
      if (identifier.isEmpty) continue;
      final candidate = Track(
        id: identifier,
        title: docTitle,
        artistName: docCreator,
        albumName: '',
        durationMs: target.durationMs,
        sourceProviderId: 'lossless_module',
        isLossless: true,
      );
      if (!TrackMatcher.isMatch(target, candidate)) continue;

      final resolved = await _resolveArchiveIdentifier(
        mod,
        identifier,
        targetDurationMs: target.durationMs,
      );
      if (resolved != null) return resolved;
    }
    return null;
  }

  static bool _isLosslessCodec(String codec) {
    final c = codec.toUpperCase();
    return c.contains('FLAC') || c.contains('ALAC') || c.contains('WAV') || c.contains('PCM') || c.contains('AIFF');
  }

  static String _inferCodecFromUrl(String url) {
    final lower = url.toLowerCase();
    if (lower.contains('.flac')) return 'flac';
    if (lower.contains('.alac') || lower.contains('alac')) return 'alac';
    if (lower.contains('.wav')) return 'wav';
    return 'opus';
  }

  /// Searches enabled lossless addons directly (custom JSON, Subsonic/Navidrome,
  /// and Internet Archive Open FLAC) so users can browse and play FLAC tracks
  /// directly from Search -> Addons.
  Future<List<Track>> searchTracks(String query, {int limit = 20}) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const [];
    final enabledModules = [
      ..._modules.where((m) => m.enabled && !m.isBuiltIn),
      ..._modules.where((m) => m.enabled && m.isBuiltIn),
    ];
    if (enabledModules.isEmpty) return const [];

    final results = <Track>[];
    final seen = <String>{};
    for (final mod in enabledModules) {
      if (results.length >= limit) break;
      try {
        if (mod.isOpenArchive) {
          final safeQ = trimmed.replaceAll('"', '').trim();
          final archiveUri = Uri.parse('${mod.baseUrl}/advancedsearch.php').replace(queryParameters: {
            'q': '(title:($safeQ) OR creator:($safeQ)) AND format:(Flac) AND mediatype:(audio)',
            'fl[]': 'identifier,title,creator',
            'rows': '${(limit - results.length).clamp(1, 10)}',
            'output': 'json',
          });
          final resp = await _http.get(archiveUri).timeout(const Duration(seconds: 6));
          if (resp.statusCode != 200) continue;
          final decoded = jsonDecode(resp.body) as Map<String, dynamic>?;
          final docs = decoded?['response']?['docs'] as List<dynamic>? ?? const [];
          for (final doc in docs.whereType<Map>()) {
            if (results.length >= limit) break;
            final identifier = doc['identifier']?.toString().trim() ?? '';
            final title = doc['title']?.toString().trim() ?? '';
            if (identifier.isEmpty || title.isEmpty || !seen.add('${mod.id}:$identifier')) continue;
            final creator = (doc['creator'] is List)
                ? (doc['creator'] as List).join(', ')
                : (doc['creator']?.toString() ?? 'Internet Archive');
            final track = Track(
              id: 'mod:${mod.id}:$identifier',
              title: title,
              artistName: creator.isEmpty ? 'Internet Archive' : creator,
              albumName: 'Internet Archive Open FLAC',
              durationMs: 0,
              coverUrl: '${mod.baseUrl}/services/img/$identifier',
              sourceProviderId: 'lossless_module',
              isLossless: true,
              codec: 'FLAC',
              sampleRate: 44100,
              bitDepth: 16,
              bitrateKbps: 1100,
            );
            _recordResolvedModule(track, mod.name);
            results.add(track);
          }
          continue;
        }
        if (_isMuzoDataModule(mod) && (mod.apiKey == null || mod.apiKey!.trim().isEmpty)) {
          continue;
        }
        if (_isMonochromeV2Module(mod) && !MonochromeSessionService.instance.hasValidSession) {
          continue;
        }
        if (mod.isSubsonic) {
          final subUri = Uri.parse('${mod.baseUrl}/rest/search3.view').replace(
            queryParameters: {
              ..._subsonicAuthParams(mod),
              'query': trimmed,
              'songCount': '$limit',
              'albumCount': '0',
              'artistCount': '0',
            },
          );
          final subResp = await _http.get(subUri).timeout(const Duration(seconds: 7));
          if (subResp.statusCode != 200) continue;
          final subDecoded = jsonDecode(subResp.body);
          final inner = subDecoded is Map ? subDecoded['subsonic-response'] : null;
          final rawSongs = inner is Map && inner['searchResult3'] is Map
              ? (inner['searchResult3']['song'] as List<dynamic>? ?? const [])
              : const [];
          for (final raw in rawSongs.whereType<Map>()) {
            if (results.length >= limit) break;
            final item = Map<String, dynamic>.from(raw);
            final id = item['id']?.toString() ?? '';
            final title = item['title']?.toString().trim() ?? '';
            if (id.isEmpty || title.isEmpty || !seen.add('${mod.id}:$id')) continue;
            final suffix = (item['suffix'] ?? 'flac').toString().toLowerCase();
            final durMs = (item['duration'] is num) ? (item['duration'] as num).round() * 1000 : 0;
            final sr = item['samplingRate'] is num ? (item['samplingRate'] as num).round() : 44100;
            final bd = item['bitDepth'] is num ? (item['bitDepth'] as num).round() : 16;
            final br = item['bitRate'] is num ? (item['bitRate'] as num).round() : 1411;
            final track = Track(
              id: 'mod:${mod.id}:$id',
              title: title,
              artistName: item['artist']?.toString() ?? 'Unknown Artist',
              albumName: item['album']?.toString() ?? '',
              durationMs: durMs,
              sourceProviderId: 'lossless_module',
              isLossless: _isLosslessCodec(suffix),
              codec: suffix.toUpperCase(),
              sampleRate: sr,
              bitDepth: bd,
              bitrateKbps: br,
            );
            final streamUrl = Uri.parse('${mod.baseUrl}/rest/stream.view').replace(
              queryParameters: {..._subsonicAuthParams(mod), 'id': id, 'format': 'raw'},
            ).toString();
            if (isAllowedEndpointUrl(streamUrl)) {
              _streamCache[_cacheKeyFor(track)] = AudioStreamSource(
                url: streamUrl,
                isLocalFile: false,
                codec: suffix,
                bitrateKbps: br,
                sampleRate: sr,
                bitDepth: bd,
                isLossless: _isLosslessCodec(suffix),
                durationMs: durMs > 0 ? durMs : null,
              );
              _recordResolvedModule(track, mod.name);
            }
            results.add(track);
          }
          continue;
        }

        final uri = Uri.parse('${mod.baseUrl}/search').replace(queryParameters: {
          'q': trimmed,
          'limit': '$limit',
        });
        final resp = await _http
            .get(uri, headers: _authHeadersFor(mod))
            .timeout(const Duration(seconds: 7));
        if (resp.statusCode != 200) continue;
        final decoded = jsonDecode(resp.body);
        final rawItems = decoded is List
            ? decoded
            : (decoded is Map<String, dynamic>
                ? (decoded['tracks'] ?? decoded['results'] ?? decoded['items'] ?? const [])
                : const []);
        if (rawItems is! List) continue;
        for (int i = 0; i < rawItems.length && results.length < limit; i++) {
          final raw = rawItems[i];
          if (raw is! Map) continue;
          final item = Map<String, dynamic>.from(raw);
          final id = (item['trackId'] ?? item['id'])?.toString() ?? '${mod.id}_$i';
          final title = item['title']?.toString().trim() ?? '';
          if (title.isEmpty || !seen.add('${mod.id}:$id')) continue;
          final isMonoV2 = _isMonochromeV2Module(mod);
          final url = isMonoV2
              ? (MonochromeSessionService.instance.hasValidSession
                  ? MonochromeSessionService.instance
                      .attachSession('${mod.baseUrl}/track/${Uri.encodeComponent(id)}')
                  : '')
              : ((item['streamURL'] ?? item['streamUrl'] ?? item['url'] ?? item['flacUrl'])?.toString() ?? '');
          final codec = isMonoV2
              ? 'flac'
              : (item['codec'] ?? item['format'] ?? _inferCodecFromUrl(url)).toString().toLowerCase();
          final qualityTag = (item['audioQuality'] ?? item['quality'] ?? '').toString().toUpperCase();
          final isHiRes = qualityTag.contains('HI_RES') || qualityTag.contains('MASTER');
          final isLossless = isMonoV2 || item['isLossless'] == true || _isLosslessCodec(codec) || qualityTag.contains('LOSSLESS');
          final dynamic durRaw = item['durationMs'] ??
              ((item['durationSec'] is num)
                  ? (item['durationSec'] as num) * 1000
                  : ((item['duration'] is num)
                      ? ((item['duration'] as num) > 10000
                          ? (item['duration'] as num)
                          : (item['duration'] as num) * 1000)
                      : 0));
          final durMs = (durRaw is num) ? durRaw.round() : 0;
          final sampleRate = (item['sampleRateHz'] is num)
              ? (item['sampleRateHz'] as num).round()
              : (isHiRes ? 96000 : 44100);
          final bitDepth = (item['bitDepth'] is num)
              ? (item['bitDepth'] as num).round()
              : (isHiRes ? 24 : 16);
          final bitrateKbps = (item['bitrateKbps'] is num)
              ? (item['bitrateKbps'] as num).round()
              : (isHiRes ? 2304 : 1411);
          final track = Track(
            id: 'mono:$id',
            title: title,
            artistName: isMonoV2
                ? _parseMonochromeArtists(item)
                : (item['artist'] ?? item['artistName'] ?? 'Unknown Artist').toString(),
            albumName: (item['albumTitle'] ?? item['releaseTitle'] ?? item['album'] ?? item['albumName'] ?? '').toString(),
            durationMs: durMs,
            coverUrl: (item['artwork'] ?? item['cover'] ?? item['artworkURL'] ?? item['albumArtworkURL'] ?? item['coverUrl'])?.toString(),
            sourceProviderId: 'lossless_module',
            isLossless: isLossless,
            codec: codec.isEmpty ? 'FLAC' : codec.toUpperCase(),
            sampleRate: sampleRate,
            bitDepth: bitDepth,
            bitrateKbps: bitrateKbps,
          );
          if (url.isNotEmpty && isAllowedEndpointUrl(url)) {
            final playbackUrl = await _maybeProxyStreamUrl(mod, url);
            _streamCache[_cacheKeyFor(track)] = AudioStreamSource(
              url: playbackUrl,
              isLocalFile: false,
              codec: codec.isEmpty ? 'flac' : codec,
              bitrateKbps: bitrateKbps,
              sampleRate: sampleRate,
              bitDepth: bitDepth,
              isLossless: isLossless,
              durationMs: durMs > 0 ? durMs : null,
            );
            _recordResolvedModule(track, mod.name);
          }
          results.add(track);
        }
      } catch (e) {
        debugPrint('[LosslessModule] searchTracks note for ${mod.name}: $e');
      }
    }
    return results;
  }

  /// Resolves a direct stream for a track already originating from `lossless_module`
  /// (e.g. `mod:<modId>:<rawId>` or `mono:<id>`).
  Future<AudioStreamSource?> resolveDirectModuleTrack(Track track) async {
    final cached = _streamCache[_cacheKeyFor(track)];
    if (cached != null && cached.url.isNotEmpty) return cached;
    if (track.id.startsWith('mod:')) {
      final parts = track.id.split(':');
      if (parts.length >= 3) {
        final modId = parts[1];
        final rawId = parts.sublist(2).join(':');
        final mod = _modules.where((m) => m.id == modId && m.enabled).firstOrNull;
        if (mod != null) {
          if (mod.isOpenArchive) {
            final s = await _resolveArchiveIdentifier(
              mod,
              rawId,
              targetDurationMs: track.durationMs,
            );
            if (s != null) {
              _streamCache[_cacheKeyFor(track)] = s;
              _recordResolvedModule(track, mod.name);
              notifyListeners();
              return s;
            }
          } else if (mod.isSubsonic) {
            final streamUrl = Uri.parse('${mod.baseUrl}/rest/stream.view').replace(
              queryParameters: {..._subsonicAuthParams(mod), 'id': rawId, 'format': 'raw'},
            ).toString();
            if (isAllowedEndpointUrl(streamUrl)) {
              final s = AudioStreamSource(
                url: streamUrl,
                isLocalFile: false,
                codec: (track.codec ?? 'flac').toLowerCase(),
                bitrateKbps: track.bitrateKbps ?? 1411,
                sampleRate: track.sampleRate ?? 44100,
                bitDepth: track.bitDepth ?? 16,
                isLossless: track.isLossless,
                durationMs: track.durationMs > 0 ? track.durationMs : null,
              );
              _streamCache[_cacheKeyFor(track)] = s;
              _recordResolvedModule(track, mod.name);
              notifyListeners();
              return s;
            }
          } else {
            final s = await _resolveMonochromeStreamEndpoint(mod, rawId, track.durationMs);
            if (s != null) {
              _streamCache[_cacheKeyFor(track)] = s;
              _recordResolvedModule(track, mod.name);
              notifyListeners();
              return s;
            }
          }
        }
      }
    }
    if (track.id.startsWith('mono:')) {
      final rawId = track.id.substring(5);
      for (final mod in _modules.where((m) => m.enabled && !m.isOpenArchive)) {
        if (_isMonochromeV2Module(mod)) {
          if (MonochromeSessionService.instance.hasValidSession) {
            final url = MonochromeSessionService.instance
                .attachSession('${mod.baseUrl}/track/${Uri.encodeComponent(rawId)}');
            final s = AudioStreamSource(
              url: url,
              isLocalFile: false,
              codec: 'flac',
              bitrateKbps: 1411,
              sampleRate: 44100,
              bitDepth: 16,
              isLossless: true,
              durationMs: track.durationMs > 0 ? track.durationMs : null,
            );
            _streamCache[_cacheKeyFor(track)] = s;
            _resolvedModuleByTrackKey[_cacheKeyFor(track)] = mod.name;
            notifyListeners();
            return s;
          } else {
            MonochromeSessionService.instance.markVerificationNeeded();
            continue;
          }
        }
        final s = await _resolveMonochromeStreamEndpoint(mod, rawId, track.durationMs);
        if (s != null) {
          _streamCache[_cacheKeyFor(track)] = s;
          return s;
        }
      }
    }
    return resolveLosslessStream(track);
  }

  void clearCache() => _streamCache.clear();
}
