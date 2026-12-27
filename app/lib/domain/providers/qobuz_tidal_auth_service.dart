import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import '../models/music_models.dart';
import '../services/track_matcher.dart';

/// User-authenticated lossless streaming addon service for **Tidal** and **Qobuz**.
///
/// Strictly uses the user's own authenticated session & subscription entitlement
/// (verified via each service's official subscription/account API). Never embeds
/// third-party credentials, never rips or bypasses DRM, and never logs tokens.
class QobuzTidalAuthService extends ChangeNotifier {
  static final QobuzTidalAuthService instance = QobuzTidalAuthService._internal();
  QobuzTidalAuthService._internal();

  http.Client _http = http.Client();
  bool _initialized = false;

  // Tidal user session state
  String? _tidalAccessToken;
  String? _tidalUserId;
  String _tidalCountryCode = 'US';
  String? _tidalDisplayName;
  String? _tidalSubscriptionTier;
  bool _tidalLosslessEntitled = false;

  // Qobuz user session state
  String? _qobuzAuthToken;
  String? _qobuzAppId;
  String? _qobuzDisplayName;
  String? _qobuzSubscriptionTier;
  bool _qobuzLosslessEntitled = false;

  bool get isTidalSignedIn => _tidalAccessToken != null && _tidalAccessToken!.isNotEmpty;
  bool get isTidalLosslessEntitled => isTidalSignedIn && _tidalLosslessEntitled;
  String? get tidalDisplayName => _tidalDisplayName;
  String? get tidalSubscriptionTier => _tidalSubscriptionTier;

  bool get isQobuzSignedIn => _qobuzAuthToken != null && _qobuzAuthToken!.isNotEmpty;
  bool get isQobuzLosslessEntitled => isQobuzSignedIn && _qobuzLosslessEntitled;
  String? get qobuzDisplayName => _qobuzDisplayName;
  String? get qobuzSubscriptionTier => _qobuzSubscriptionTier;

  bool get hasAnyEntitledSession => isTidalLosslessEntitled || isQobuzLosslessEntitled;

  @visibleForTesting
  void setHttpClientForTesting(http.Client client) {
    _http = client;
  }

  Future<File?> _sessionFile() async {
    if (Platform.environment.containsKey('FLUTTER_TEST')) return null;
    try {
      final dir = await getApplicationSupportDirectory();
      return File('${dir.path}${Platform.pathSeparator}argon_hires_sessions.json');
    } catch (_) {
      return null;
    }
  }

  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;
    try {
      final file = await _sessionFile();
      if (file == null || !await file.exists()) return;
      final raw = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      _tidalAccessToken = raw['tidalToken']?.toString();
      _tidalUserId = raw['tidalUserId']?.toString();
      _tidalCountryCode = raw['tidalCountry']?.toString() ?? 'US';
      _tidalDisplayName = raw['tidalName']?.toString();
      _tidalSubscriptionTier = raw['tidalTier']?.toString();
      _tidalLosslessEntitled = raw['tidalEntitled'] == true;

      _qobuzAuthToken = raw['qobuzToken']?.toString();
      _qobuzAppId = raw['qobuzAppId']?.toString();
      _qobuzDisplayName = raw['qobuzName']?.toString();
      _qobuzSubscriptionTier = raw['qobuzTier']?.toString();
      _qobuzLosslessEntitled = raw['qobuzEntitled'] == true;
      notifyListeners();
    } catch (_) {}
  }

  Future<void> _persist() async {
    try {
      final file = await _sessionFile();
      if (file == null) return;
      final payload = {
        if (_tidalAccessToken != null) 'tidalToken': _tidalAccessToken,
        if (_tidalUserId != null) 'tidalUserId': _tidalUserId,
        'tidalCountry': _tidalCountryCode,
        if (_tidalDisplayName != null) 'tidalName': _tidalDisplayName,
        if (_tidalSubscriptionTier != null) 'tidalTier': _tidalSubscriptionTier,
        'tidalEntitled': _tidalLosslessEntitled,
        if (_qobuzAuthToken != null) 'qobuzToken': _qobuzAuthToken,
        if (_qobuzAppId != null) 'qobuzAppId': _qobuzAppId,
        if (_qobuzDisplayName != null) 'qobuzName': _qobuzDisplayName,
        if (_qobuzSubscriptionTier != null) 'qobuzTier': _qobuzSubscriptionTier,
        'qobuzEntitled': _qobuzLosslessEntitled,
      };
      await file.writeAsString(jsonEncode(payload), flush: true);
    } catch (_) {}
  }

  /// Signs in to Tidal using a user-provided OAuth2 Bearer access token and verifies
  /// active Lossless / Hi-Res subscription entitlement directly against Tidal's API.
  Future<({bool ok, String message})> signInTidal({
    required String accessToken,
    String countryCode = 'US',
  }) async {
    final token = accessToken.trim().replaceFirst(RegExp(r'^Bearer\s+', caseSensitive: false), '');
    if (token.isEmpty) {
      return (ok: false, message: 'Please enter a valid Tidal OAuth access token.');
    }
    try {
      final sessionResp = await _http
          .get(
            Uri.parse('https://api.tidal.com/v1/sessions'),
            headers: {'Authorization': 'Bearer $token'},
          )
          .timeout(const Duration(seconds: 10));

      if (sessionResp.statusCode != 200) {
        return (ok: false, message: 'Tidal authentication failed (HTTP ${sessionResp.statusCode}).');
      }

      final sessionData = jsonDecode(sessionResp.body) as Map<String, dynamic>;
      final userId = sessionData['userId']?.toString() ?? '';
      final cc = (sessionData['countryCode']?.toString() ?? countryCode).toUpperCase();

      String tier = 'Standard';
      bool entitled = false;
      String displayName = 'Tidal User';

      if (userId.isNotEmpty) {
        final userResp = await _http
            .get(
              Uri.parse('https://api.tidal.com/v1/users/$userId?countryCode=$cc'),
              headers: {'Authorization': 'Bearer $token'},
            )
            .timeout(const Duration(seconds: 8));
        if (userResp.statusCode == 200) {
          final u = jsonDecode(userResp.body) as Map<String, dynamic>;
          displayName = u['username']?.toString() ?? u['firstName']?.toString() ?? displayName;
        }

        final subResp = await _http
            .get(
              Uri.parse('https://api.tidal.com/v1/users/$userId/subscription?countryCode=$cc'),
              headers: {'Authorization': 'Bearer $token'},
            )
            .timeout(const Duration(seconds: 8));
        if (subResp.statusCode == 200) {
          final sub = jsonDecode(subResp.body) as Map<String, dynamic>;
          final status = sub['status']?.toString().toUpperCase() ?? '';
          final highestQuality = sub['highestSoundQuality']?.toString().toUpperCase() ?? '';
          final subObj = sub['subscription'] as Map<String, dynamic>?;
          final subType = subObj?['type']?.toString().toUpperCase() ?? '';
          tier = highestQuality.isNotEmpty ? highestQuality : (subType.isNotEmpty ? subType : 'Active');
          entitled = (status == 'ACTIVE' || status == 'TRIAL') &&
              (highestQuality.contains('LOSSLESS') ||
                  highestQuality.contains('HI_RES') ||
                  subType.contains('HIFI') ||
                  subType.contains('INDIVIDUAL'));
        }
      }

      _tidalAccessToken = token;
      _tidalUserId = userId;
      _tidalCountryCode = cc;
      _tidalDisplayName = displayName;
      _tidalSubscriptionTier = tier;
      _tidalLosslessEntitled = entitled;
      await _persist();
      notifyListeners();

      return (
        ok: true,
        message: entitled
            ? 'Signed in to Tidal ($displayName · $tier Lossless enabled)'
            : 'Signed in to Tidal ($displayName), but account does not have Lossless entitlement.',
      );
    } catch (e) {
      return (ok: false, message: 'Could not reach Tidal API: $e');
    }
  }

  Future<void> signOutTidal() async {
    _tidalAccessToken = null;
    _tidalUserId = null;
    _tidalDisplayName = null;
    _tidalSubscriptionTier = null;
    _tidalLosslessEntitled = false;
    await _persist();
    notifyListeners();
  }

  /// Signs in to Qobuz using the user's Qobuz credentials (or user_auth_token) and
  /// user-supplied Qobuz App ID, verifying active Lossless / Hi-Res subscription entitlement.
  Future<({bool ok, String message})> signInQobuz({
    required String appId,
    String? userAuthToken,
    String? email,
    String? passwordMd5OrPlain,
  }) async {
    final cleanAppId = appId.trim();
    if (cleanAppId.isEmpty) {
      return (ok: false, message: 'Please provide your Qobuz App ID.');
    }

    try {
      String token = userAuthToken?.trim() ?? '';
      Map<String, dynamic>? userObj;

      if (token.isNotEmpty) {
        final resp = await _http
            .get(
              Uri.parse('https://www.qobuz.com/api.json/0.2/user/get?app_id=${Uri.encodeQueryComponent(cleanAppId)}'),
              headers: {'X-User-Auth-Token': token, 'X-App-Id': cleanAppId},
            )
            .timeout(const Duration(seconds: 10));
        if (resp.statusCode != 200) {
          return (ok: false, message: 'Qobuz token validation failed (HTTP ${resp.statusCode}).');
        }
        userObj = jsonDecode(resp.body) as Map<String, dynamic>;
      } else {
        if ((email ?? '').trim().isEmpty || (passwordMd5OrPlain ?? '').trim().isEmpty) {
          return (ok: false, message: 'Enter either your Qobuz email & password or User Auth Token.');
        }
        final resp = await _http
            .post(
              Uri.parse('https://www.qobuz.com/api.json/0.2/user/login'),
              headers: {'X-App-Id': cleanAppId},
              body: {
                'email': email!.trim(),
                'password': passwordMd5OrPlain!.trim(),
                'app_id': cleanAppId,
              },
            )
            .timeout(const Duration(seconds: 10));
        if (resp.statusCode != 200) {
          return (ok: false, message: 'Qobuz login failed (HTTP ${resp.statusCode}).');
        }
        final map = jsonDecode(resp.body) as Map<String, dynamic>;
        token = map['user_auth_token']?.toString() ?? '';
        userObj = map['user'] as Map<String, dynamic>?;
      }

      if (token.isEmpty) {
        return (ok: false, message: 'Qobuz did not return an authenticated session token.');
      }

      final displayName = userObj?['display_name']?.toString() ??
          userObj?['login']?.toString() ??
          'Qobuz User';
      final cred = userObj?['credential'] as Map<String, dynamic>?;
      final params = cred?['parameters'] as Map<String, dynamic>?;
      final lossless = params?['lossless_streaming'] == true;
      final hires = params?['hires_streaming'] == true;
      final label = cred?['label']?.toString() ?? (hires ? 'Studio Hi-Res' : (lossless ? 'HiFi FLAC' : 'Free'));

      _qobuzAuthToken = token;
      _qobuzAppId = cleanAppId;
      _qobuzDisplayName = displayName;
      _qobuzSubscriptionTier = label;
      _qobuzLosslessEntitled = lossless || hires;
      await _persist();
      notifyListeners();

      return (
        ok: true,
        message: _qobuzLosslessEntitled
            ? 'Signed in to Qobuz ($displayName · $label enabled)'
            : 'Signed in to Qobuz ($displayName), but account does not have Lossless streaming access.',
      );
    } catch (e) {
      return (ok: false, message: 'Could not reach Qobuz API: $e');
    }
  }

  Future<void> signOutQobuz() async {
    _qobuzAuthToken = null;
    _qobuzAppId = null;
    _qobuzDisplayName = null;
    _qobuzSubscriptionTier = null;
    _qobuzLosslessEntitled = false;
    await _persist();
    notifyListeners();
  }

  /// Resolves a lossless FLAC stream from the user's entitled Tidal or Qobuz account.
  Future<AudioStreamSource?> resolveLosslessStream(Track track) async {
    if (!hasAnyEntitledSession) return null;
    if (isTidalLosslessEntitled) {
      final tidal = await _resolveFromTidal(track);
      if (tidal != null) return tidal;
    }
    if (isQobuzLosslessEntitled) {
      final qobuz = await _resolveFromQobuz(track);
      if (qobuz != null) return qobuz;
    }
    return null;
  }

  Future<AudioStreamSource?> _resolveFromTidal(Track track) async {
    final token = _tidalAccessToken;
    if (token == null || token.isEmpty) return null;
    try {
      final q = '${TrackMatcher.cleanTitle(track.title)} ${TrackMatcher.primaryArtist(track.artistName)}'.trim();
      final searchResp = await _http
          .get(
            Uri.parse(
              'https://api.tidal.com/v1/search/tracks?query=${Uri.encodeQueryComponent(q)}&limit=5&countryCode=$_tidalCountryCode',
            ),
            headers: {'Authorization': 'Bearer $token'},
          )
          .timeout(const Duration(seconds: 5));
      if (searchResp.statusCode != 200) return null;
      final data = jsonDecode(searchResp.body) as Map<String, dynamic>;
      final items = (data['items'] as List?)?.cast<Map<String, dynamic>>() ?? const [];
      if (items.isEmpty) return null;

      final candidates = items.map((m) {
        final artist = (m['artist'] as Map<String, dynamic>?)?['name']?.toString() ?? '';
        return Track(
          id: m['id'].toString(),
          title: m['title']?.toString() ?? '',
          artistName: artist,
          albumName: (m['album'] as Map<String, dynamic>?)?['title']?.toString() ?? '',
          durationMs: ((m['duration'] as num?)?.toInt() ?? 0) * 1000,
          sourceProviderId: 'tidal',
          isLossless: true,
        );
      }).toList();

      final best = TrackMatcher.selectBestMatch(track, candidates, maxDeltaMs: 4000);
      if (best == null) return null;

      final quality = (_tidalSubscriptionTier?.contains('HI_RES') ?? false)
          ? 'HI_RES_LOSSLESS'
          : 'LOSSLESS';
      final playResp = await _http
          .get(
            Uri.parse(
              'https://api.tidal.com/v1/tracks/${best.id}/playbackinfopostpaywall?audioquality=$quality&playbackmode=STREAM&assetpresentation=FULL&countryCode=$_tidalCountryCode',
            ),
            headers: {'Authorization': 'Bearer $token'},
          )
          .timeout(const Duration(seconds: 5));
      if (playResp.statusCode != 200) return null;

      final playData = jsonDecode(playResp.body) as Map<String, dynamic>;
      final manifestB64 = playData['manifest']?.toString();
      final mime = playData['manifestMimeType']?.toString() ?? '';
      if (manifestB64 == null || !mime.contains('vnd.tidal.bts')) return null;

      final decoded = jsonDecode(utf8.decode(base64Decode(manifestB64))) as Map<String, dynamic>;
      final urls = (decoded['urls'] as List?)?.map((e) => e.toString()).toList() ?? const [];
      if (urls.isEmpty) return null;

      final bitDepth = (playData['bitDepth'] as num?)?.toInt() ?? 16;
      final sampleRate = (playData['sampleRate'] as num?)?.toInt() ?? 44100;
      return AudioStreamSource(
        url: urls.first,
        codec: 'flac',
        bitrateKbps: bitDepth >= 24 ? 2304 : 1411,
        sampleRate: sampleRate,
        bitDepth: bitDepth,
        isLossless: true,
        isLocalFile: false,
        durationMs: best.durationMs > 0 ? best.durationMs : null,
      );
    } catch (_) {
      return null;
    }
  }

  Future<AudioStreamSource?> _resolveFromQobuz(Track track) async {
    final token = _qobuzAuthToken;
    final appId = _qobuzAppId;
    if (token == null || token.isEmpty || appId == null || appId.isEmpty) return null;
    try {
      final q = '${TrackMatcher.cleanTitle(track.title)} ${TrackMatcher.primaryArtist(track.artistName)}'.trim();
      final searchResp = await _http
          .get(
            Uri.parse(
              'https://www.qobuz.com/api.json/0.2/track/search?query=${Uri.encodeQueryComponent(q)}&limit=5&app_id=${Uri.encodeQueryComponent(appId)}',
            ),
            headers: {'X-User-Auth-Token': token, 'X-App-Id': appId},
          )
          .timeout(const Duration(seconds: 5));
      if (searchResp.statusCode != 200) return null;
      final data = jsonDecode(searchResp.body) as Map<String, dynamic>;
      final items = ((data['tracks'] as Map<String, dynamic>?)?['items'] as List?)
              ?.cast<Map<String, dynamic>>() ??
          const [];
      if (items.isEmpty) return null;

      final candidates = items.map((m) {
        final performer = (m['performer'] as Map<String, dynamic>?)?['name']?.toString() ?? '';
        return Track(
          id: m['id'].toString(),
          title: m['title']?.toString() ?? '',
          artistName: performer,
          albumName: (m['album'] as Map<String, dynamic>?)?['title']?.toString() ?? '',
          durationMs: ((m['duration'] as num?)?.toInt() ?? 0) * 1000,
          sourceProviderId: 'qobuz',
          isLossless: true,
        );
      }).toList();

      final best = TrackMatcher.selectBestMatch(track, candidates, maxDeltaMs: 4000);
      if (best == null) return null;

      // format_id=6 -> 16-bit/44.1kHz FLAC (official Qobuz stream endpoint for user-entitled accounts)
      final fileResp = await _http
          .get(
            Uri.parse(
              'https://www.qobuz.com/api.json/0.2/track/getFileUrl?track_id=${best.id}&format_id=6&intent=stream&app_id=${Uri.encodeQueryComponent(appId)}',
            ),
            headers: {'X-User-Auth-Token': token, 'X-App-Id': appId},
          )
          .timeout(const Duration(seconds: 5));
      if (fileResp.statusCode != 200) return null;

      final fileData = jsonDecode(fileResp.body) as Map<String, dynamic>;
      final url = fileData['url']?.toString();
      if (url == null || url.isEmpty) return null;

      final bitDepth = (fileData['bit_depth'] as num?)?.toInt() ?? 16;
      final sampleRate = ((fileData['sampling_rate'] as num?)?.toDouble() ?? 44.1) * 1000;
      return AudioStreamSource(
        url: url,
        codec: 'flac',
        bitrateKbps: bitDepth >= 24 ? 2304 : 1411,
        sampleRate: sampleRate.round(),
        bitDepth: bitDepth,
        isLossless: true,
        isLocalFile: false,
        durationMs: best.durationMs > 0 ? best.durationMs : null,
      );
    } catch (_) {
      return null;
    }
  }
}
