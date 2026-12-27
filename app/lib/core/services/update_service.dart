import 'dart:async';
import 'dart:convert';
import 'dart:ffi' show Abi;
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import '../crypto/ed25519.dart';
import '../settings/app_settings.dart';
import 'system_integration_service.dart';
import '../../presentation/widgets/update/update_prompt_dialog.dart';

/// Exceptions thrown during update verification, download, cancellation, and installation.
class UpdateException implements Exception {
  final String message;
  const UpdateException(this.message);
  @override
  String toString() => 'UpdateException: $message';
}

class UpdateVerificationException extends UpdateException {
  const UpdateVerificationException(super.message);
}

class UpdateCancelledException extends UpdateException {
  const UpdateCancelledException([super.message = 'Download cancelled by user.']);
}

class UpdatePermissionDeniedException extends UpdateException {
  const UpdatePermissionDeniedException(super.message);
}

/// Cancellation token for in-app update downloads; keeps partial `.part` file intact for resume.
class UpdateDownloadCancelToken {
  bool _cancelled = false;
  final List<VoidCallback> _listeners = [];

  bool get isCancelled => _cancelled;

  void addListener(VoidCallback listener) {
    if (_cancelled) {
      listener();
    } else {
      _listeners.add(listener);
    }
  }

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    for (final l in List<VoidCallback>.from(_listeners)) {
      try {
        l();
      } catch (_) {}
    }
    _listeners.clear();
  }
}

/// Information for platform specific update binaries.
class PlatformBinaryInfo {
  final String? url;
  final int? size;
  final String? sha256;
  final String? architectureLabel;

  const PlatformBinaryInfo({this.url, this.size, this.sha256, this.architectureLabel});

  factory PlatformBinaryInfo.fromJson(
    Map<String, dynamic> json, {
    bool preferTvApk = false,
  }) {
    if (Platform.isAndroid || preferTvApk) {
      if (preferTvApk && json['tv_url'] is String && (json['tv_url'] as String).isNotEmpty) {
        return PlatformBinaryInfo(
          url: json['tv_url'] as String?,
          size: (json['tv_size'] as num?)?.toInt(),
          sha256: json['tv_sha256'] as String?,
          architectureLabel: 'Android TV',
        );
      }
      if (Platform.isAndroid) {
        try {
          final currentAbi = Abi.current();
          if (currentAbi == Abi.androidArm64 &&
              json.containsKey('arm64_url') &&
              json['arm64_url'] is String) {
            return PlatformBinaryInfo(
              url: json['arm64_url'] as String?,
              size: (json['arm64_size'] as num?)?.toInt(),
              sha256: json['arm64_sha256'] as String?,
              architectureLabel: 'ARM64 (Optimized)',
            );
          }
        } catch (_) {}
      }
    }
    return PlatformBinaryInfo(
      url: json['url'] as String? ??
          json['installer_url'] as String? ??
          json['universal_url'] as String?,
      size: (json['size'] as num? ?? json['universal_size'] as num?)?.toInt(),
      sha256: json['sha256'] as String? ?? json['universal_sha256'] as String?,
      architectureLabel: Platform.isAndroid ? 'Universal' : 'x64',
    );
  }
}

/// Parsed and verified update manifest.
class UpdateManifest {
  final String latestVersion;
  final int buildNumber;
  final String minSupportedVersion;
  final DateTime publishedAt;
  final Map<String, String> releaseNotes;
  final bool mandatory;
  final Map<String, PlatformBinaryInfo> platforms;
  final String signature;
  final String canonicalPayload;

  const UpdateManifest({
    required this.latestVersion,
    required this.buildNumber,
    required this.minSupportedVersion,
    required this.publishedAt,
    required this.releaseNotes,
    required this.mandatory,
    required this.platforms,
    required this.signature,
    required this.canonicalPayload,
  });

  factory UpdateManifest.fromJson(
    Map<String, dynamic> rootJson, {
    bool preferTvApk = false,
  }) {
    final Map<String, dynamic> data = rootJson.containsKey('manifest')
        ? rootJson['manifest'] as Map<String, dynamic>
        : rootJson;

    final sig = rootJson['signature'] as String? ?? data['signature'] as String? ?? '';

    final notesMap = <String, String>{};
    if (data['release_notes'] is Map) {
      (data['release_notes'] as Map).forEach((k, v) {
        notesMap[k.toString()] = v.toString();
      });
    } else if (data['release_notes'] is String) {
      notesMap['en'] = data['release_notes'] as String;
    }

    final platformsMap = <String, PlatformBinaryInfo>{};
    if (data['platforms'] is Map) {
      (data['platforms'] as Map).forEach((k, v) {
        if (v is Map<String, dynamic>) {
          platformsMap[k.toString()] = PlatformBinaryInfo.fromJson(
            v,
            preferTvApk: preferTvApk && k.toString() == 'android',
          );
        }
      });
    }

    final Map<String, dynamic> canonicalMap = Map.from(data)..remove('signature');
    final canonicalString = rootJson.containsKey('manifest')
        ? jsonEncode(rootJson['manifest'])
        : jsonEncode(canonicalMap);

    return UpdateManifest(
      latestVersion: data['latest_version'] as String? ?? '0.0.0',
      buildNumber: (data['build_number'] as num? ?? 1).toInt(),
      minSupportedVersion: data['min_supported_version'] as String? ?? '0.0.0',
      publishedAt: DateTime.tryParse(data['published_at'] as String? ?? '') ?? DateTime.now(),
      releaseNotes: notesMap,
      mandatory: data['mandatory'] as bool? ?? false,
      platforms: platformsMap,
      signature: sig,
      canonicalPayload: canonicalString,
    );
  }
}

/// Result of checking for updates.
class UpdateCheckResult {
  final bool hasUpdate;
  final bool isMandatory;
  final bool isSkipped;
  final String currentVersion;
  final String latestVersion;
  final String releaseNotes;
  final int? downloadSize;
  final String? downloadUrl;
  final String? sha256;
  final UpdateManifest? manifest;
  final String? error;

  const UpdateCheckResult({
    required this.hasUpdate,
    this.isMandatory = false,
    this.isSkipped = false,
    required this.currentVersion,
    required this.latestVersion,
    this.releaseNotes = '',
    this.downloadSize,
    this.downloadUrl,
    this.sha256,
    this.manifest,
    this.error,
  });

  bool get canInstall => hasUpdate && downloadUrl != null && sha256 != null;
}

/// Core in-app update service for ArgonMusic.
/// Never opens a browser automatically; downloads over HTTPS with redirects & Range resume,
/// verifies Ed25519 signature + SHA-256 checksum, and installs in-app on Windows and Android.
class UpdateService {
  UpdateService._();

  static const String currentAppVersion = '3.9.40';
  static const int currentBuildNumber = 107;

  /// Embedded Ed25519 master public key used to verify release manifests.
  static const String embeddedMasterPublicKeyHex =
      '7c91e1fad4cb6660894dd265d705e2b7fc8dd4f77517e702b49598ebc57e319f';

  /// Active public key (overridable for testing).
  static String activePublicKeyHex = embeddedMasterPublicKeyHex;

  static const MethodChannel _updaterChannel = MethodChannel('com.argonmusic.app/updater');

  /// Optional callback hook for testing Windows installer invocation without terminating the test runner.
  @visibleForTesting
  static Future<void> Function(String installerPath, List<String> args)? windowsInstallerRunnerOverride;

  /// Optional platform override for testing Android PackageInstaller channel paths on host OS.
  @visibleForTesting
  static bool? isAndroidOverrideForTest;

  static bool get _isAndroidPlatform => isAndroidOverrideForTest ?? Platform.isAndroid;

  /// Compares two semantic version strings (e.g. "2.13.0" vs "2.12.0").
  static int compareSemVer(String a, String b) {
    final cleanA = a.replaceFirst(RegExp(r'^[vV]'), '').trim();
    final cleanB = b.replaceFirst(RegExp(r'^[vV]'), '').trim();

    final partsA = cleanA
        .split(RegExp(r'[-+]'))[0]
        .split('.')
        .map((p) => int.tryParse(p) ?? 0)
        .toList();
    final partsB = cleanB
        .split(RegExp(r'[-+]'))[0]
        .split('.')
        .map((p) => int.tryParse(p) ?? 0)
        .toList();

    for (int i = 0; i < 3; i++) {
      final numA = i < partsA.length ? partsA[i] : 0;
      final numB = i < partsB.length ? partsB[i] : 0;
      if (numA != numB) {
        return numA.compareTo(numB);
      }
    }
    return 0;
  }

  /// Verifies an [UpdateManifest]'s Ed25519 signature against [activePublicKeyHex].
  static void verifyManifestSignature(UpdateManifest manifest) {
    if (manifest.signature.isEmpty) {
      throw const UpdateVerificationException('Manifest signature is missing: rejected.');
    }
    final isSigValid = Ed25519.verifyStringHex(
      publicKeyHex: activePublicKeyHex,
      message: manifest.canonicalPayload,
      signatureHex: manifest.signature,
    );
    if (!isSigValid) {
      throw const UpdateVerificationException(
        'Ed25519 signature verification failed: manifest is untrusted or tampered.',
      );
    }
  }

  /// Checks for available updates by fetching and verifying the signed manifest.
  static Future<UpdateCheckResult> checkForUpdates({
    bool isManual = false,
    http.Client? client,
    String? customManifestUrl,
    String? currentVersionOverride,
    String? forcedPlatform,
  }) async {
    final currentVer = currentVersionOverride ?? currentAppVersion;
    final appSettings = AppSettings();

    if (!isManual) {
      if (!appSettings.checkUpdatesAutomatically) {
        return UpdateCheckResult(
          hasUpdate: false,
          currentVersion: currentVer,
          latestVersion: currentVer,
        );
      }
      final lastCheck = appSettings.lastUpdateCheckTime;
      if (lastCheck != null &&
          DateTime.now().difference(lastCheck) < const Duration(hours: 12)) {
        return UpdateCheckResult(
          hasUpdate: false,
          currentVersion: currentVer,
          latestVersion: currentVer,
        );
      }
    }

    final manifestUrlStr = customManifestUrl ?? appSettings.updateManifestUrl;
    final manifestUri = Uri.tryParse(manifestUrlStr);
    if (manifestUri == null) {
      return UpdateCheckResult(
        hasUpdate: false,
        currentVersion: currentVer,
        latestVersion: currentVer,
        error: 'Invalid update manifest URL: $manifestUrlStr',
      );
    }

    if (!isValidSafeUrl(manifestUrlStr, allowLoopbackHttp: true)) {
      return UpdateCheckResult(
        hasUpdate: false,
        currentVersion: currentVer,
        latestVersion: currentVer,
        error: 'Updates must be fetched over secure HTTPS: rejected $manifestUrlStr',
      );
    }

    final httpClient = client ?? http.Client();
    try {
      appSettings.setLastUpdateCheckTime(DateTime.now());

      final requestUri = manifestUri.replace(
        queryParameters: {
          ...manifestUri.queryParameters,
          '_t': DateTime.now().millisecondsSinceEpoch.toString(),
        },
      );

      http.Response res;
      try {
        res = await httpClient.get(
          requestUri,
          headers: {
            'User-Agent': 'ArgonMusic/$currentVer',
            'Accept': 'application/json',
          },
        ).timeout(const Duration(seconds: 8));
      } catch (e) {
        if (customManifestUrl == null) {
          final fallbackUri = Uri.parse(
            'https://argonmusic.vercel.app/update.json?_t=${DateTime.now().millisecondsSinceEpoch}',
          );
          res = await httpClient.get(
            fallbackUri,
            headers: {
              'User-Agent': 'ArgonMusic/$currentVer',
              'Accept': 'application/json',
            },
          ).timeout(const Duration(seconds: 8));
        } else {
          rethrow;
        }
      }

      String bodyStr = utf8.decode(res.bodyBytes).trim();
      if ((res.statusCode != 200 || bodyStr.startsWith('<')) && customManifestUrl == null) {
        try {
          final fallbackUri = Uri.parse(
            'https://argonmusic.vercel.app/update.json?_t=${DateTime.now().millisecondsSinceEpoch}',
          );
          final fallbackRes = await httpClient.get(
            fallbackUri,
            headers: {
              'User-Agent': 'ArgonMusic/$currentVer',
              'Accept': 'application/json',
            },
          ).timeout(const Duration(seconds: 8));
          if (fallbackRes.statusCode == 200) {
            final fbBody = utf8.decode(fallbackRes.bodyBytes).trim();
            if (!fbBody.startsWith('<')) {
              res = fallbackRes;
              bodyStr = fbBody;
            }
          }
        } catch (_) {}
      }

      if (res.statusCode != 200) {
        return UpdateCheckResult(
          hasUpdate: false,
          currentVersion: currentVer,
          latestVersion: currentVer,
          error: 'Update manifest returned HTTP ${res.statusCode}',
        );
      }

      if (bodyStr.startsWith('<')) {
        return UpdateCheckResult(
          hasUpdate: false,
          currentVersion: currentVer,
          latestVersion: currentVer,
          error: 'Update manifest endpoint returned non-JSON content: rejected.',
        );
      }

      final jsonBody = jsonDecode(bodyStr) as Map<String, dynamic>;
      bool preferTvApk = const bool.fromEnvironment('ARGON_TV') || appSettings.tvModeEnabled;
      if (!preferTvApk && _isAndroidPlatform) {
        try {
          preferTvApk = await SystemIntegrationService.instance.isAndroidTv();
        } catch (_) {}
      }
      final manifest = UpdateManifest.fromJson(jsonBody, preferTvApk: preferTvApk);

      try {
        verifyManifestSignature(manifest);
      } on UpdateVerificationException catch (e) {
        return UpdateCheckResult(
          hasUpdate: false,
          currentVersion: currentVer,
          latestVersion: currentVer,
          error: e.message,
        );
      }

      final hasNewer = compareSemVer(manifest.latestVersion, currentVer) > 0;
      final isBelowMin = compareSemVer(currentVer, manifest.minSupportedVersion) < 0;
      final isMandatory = isBelowMin || (manifest.mandatory && hasNewer);

      if (!hasNewer && !isBelowMin) {
        return UpdateCheckResult(
          hasUpdate: false,
          currentVersion: currentVer,
          latestVersion: manifest.latestVersion,
          manifest: manifest,
        );
      }

      final isSkipped = manifest.latestVersion == appSettings.skippedUpdateVersion &&
          !isMandatory &&
          !isManual;

      final platformKey = forcedPlatform ??
          (Platform.isWindows ? 'windows' : (Platform.isAndroid ? 'android' : 'other'));

      final binInfo = manifest.platforms[platformKey];
      if (binInfo == null || binInfo.url == null || binInfo.url!.isEmpty) {
        return UpdateCheckResult(
          hasUpdate: false,
          currentVersion: currentVer,
          latestVersion: manifest.latestVersion,
          manifest: manifest,
        );
      }

      final userLang = appSettings.appLanguage.toLowerCase();
      final langKey = userLang.startsWith('es')
          ? 'es'
          : (userLang.startsWith('hi') ? 'hi' : 'en');
      final notes = manifest.releaseNotes[langKey] ??
          manifest.releaseNotes['en'] ??
          manifest.releaseNotes.values.firstOrNull ??
          'New version available with improvements and bug fixes.';

      return UpdateCheckResult(
        hasUpdate: true,
        isMandatory: isMandatory,
        isSkipped: isSkipped,
        currentVersion: currentVer,
        latestVersion: manifest.latestVersion,
        releaseNotes: notes,
        downloadSize: binInfo.size,
        downloadUrl: binInfo.url,
        sha256: binInfo.sha256,
        manifest: manifest,
      );
    } on TimeoutException {
      return UpdateCheckResult(
        hasUpdate: false,
        currentVersion: currentVer,
        latestVersion: currentVer,
        error: 'Update check timed out (offline-safe).',
      );
    } catch (e) {
      return UpdateCheckResult(
        hasUpdate: false,
        currentVersion: currentVer,
        latestVersion: currentVer,
        error: 'Update check error: $e',
      );
    } finally {
      if (client == null) {
        httpClient.close();
      }
    }
  }

  static bool isValidSafeUrl(String? raw, {bool allowLoopbackHttp = false}) {
    if (raw == null || raw.trim().isEmpty) return false;
    final trimmed = raw.trim();
    // Block control chars, whitespace, quotes, and HTML/shell delimiters everywhere.
    if (RegExp(r'[\x00-\x1F\x7F\s|<>^`"\x27]').hasMatch(trimmed)) return false;
    final uri = Uri.tryParse(trimmed);
    if (uri == null || uri.host.isEmpty) return false;
    // Block '&' and ';' in authority/path/fragment (e.g. 'https://example.com/a&calc.exe'),
    // while allowing standard RFC 3986 '&' query separators in signed CDN redirect URLs.
    if (RegExp(r'[&;]').hasMatch(uri.host) ||
        RegExp(r'[&;]').hasMatch(uri.userInfo) ||
        RegExp(r'[&;]').hasMatch(uri.path) ||
        RegExp(r'[&;]').hasMatch(uri.fragment)) {
      return false;
    }
    final scheme = uri.scheme.toLowerCase();
    if (scheme == 'https') return true;
    if (allowLoopbackHttp && scheme == 'http') {
      final host = uri.host.toLowerCase();
      return host == '127.0.0.1' || host == 'localhost' || host == '::1';
    }
    return false;
  }

  static String _sanitizeUriForError(Uri uri) {
    return '${uri.scheme}://${uri.host}${uri.path}';
  }

  /// Downloads an update over HTTPS, following redirects (e.g. GitHub Releases -> CDN)
  /// with HTTP Range resume support, live speed calculation, cancellation, and
  /// cryptographic verification (Ed25519 manifest signature + SHA-256 binary checksum).
  static Future<File> downloadUpdate({
    required String downloadUrl,
    required String expectedSha256,
    required File targetFile,
    required void Function(double progress, int downloaded, int total) onProgress,
    void Function(double progress, int downloaded, int total, double bytesPerSecond)?
        onDetailedProgress,
    UpdateManifest? manifest,
    UpdateDownloadCancelToken? cancelToken,
    http.Client? client,
    bool allowResume = true,
  }) async {
    if (manifest != null) {
      verifyManifestSignature(manifest);
    }

    if (!isValidSafeUrl(downloadUrl, allowLoopbackHttp: true)) {
      throw const UpdateException('Blocked untrusted or non-HTTPS update download URL.');
    }
    if (cancelToken?.isCancelled ?? false) {
      throw const UpdateCancelledException();
    }

    final cleanExpected = expectedSha256.trim().toLowerCase();
    final partFile = File('${targetFile.path}.part');
    if (!targetFile.parent.existsSync()) {
      targetFile.parent.createSync(recursive: true);
    }

    // If a previously completed target file already exists and matches expected SHA-256, reuse it
    if (targetFile.existsSync()) {
      final existingHash = await _computeFileSha256(targetFile);
      if (existingHash.toLowerCase() == cleanExpected) {
        final len = targetFile.lengthSync();
        onProgress(1.0, len, len);
        onDetailedProgress?.call(1.0, len, len, 0);
        return targetFile;
      }
      targetFile.deleteSync();
    }

    int existingBytes = 0;
    if (allowResume && partFile.existsSync()) {
      existingBytes = partFile.lengthSync();
    } else if (partFile.existsSync()) {
      partFile.deleteSync();
    }

    if (client != null) {
      return _downloadWithHttpClient(
        client: client,
        initialUri: Uri.parse(downloadUrl.trim()),
        cleanExpectedSha256: cleanExpected,
        targetFile: targetFile,
        partFile: partFile,
        existingBytes: existingBytes,
        onProgress: onProgress,
        onDetailedProgress: onDetailedProgress,
        cancelToken: cancelToken,
      );
    }

    return _downloadWithDartIoClient(
      initialUri: Uri.parse(downloadUrl.trim()),
      cleanExpectedSha256: cleanExpected,
      targetFile: targetFile,
      partFile: partFile,
      existingBytes: existingBytes,
      onProgress: onProgress,
      onDetailedProgress: onDetailedProgress,
      cancelToken: cancelToken,
    );
  }

  static Future<File> _downloadWithDartIoClient({
    required Uri initialUri,
    required String cleanExpectedSha256,
    required File targetFile,
    required File partFile,
    required int existingBytes,
    required void Function(double progress, int downloaded, int total) onProgress,
    void Function(double progress, int downloaded, int total, double bytesPerSecond)?
        onDetailedProgress,
    UpdateDownloadCancelToken? cancelToken,
  }) async {
    final ioClient = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    cancelToken?.addListener(() {
      try {
        ioClient.close(force: true);
      } catch (_) {}
    });

    try {
      var currentUri = initialUri;
      var resumeFrom = existingBytes;
      HttpClientResponse? finalResp;

      for (int hop = 0; hop < 10; hop++) {
        if (cancelToken?.isCancelled ?? false) {
          throw const UpdateCancelledException();
        }
        if (!isValidSafeUrl(currentUri.toString(), allowLoopbackHttp: true)) {
          throw UpdateException(
            'Blocked insecure redirect target: ${_sanitizeUriForError(currentUri)}',
          );
        }

        final req = await ioClient.getUrl(currentUri);
        req.followRedirects = false;
        req.headers.set(HttpHeaders.userAgentHeader, 'ArgonMusic/$currentAppVersion');
        if (resumeFrom > 0) {
          req.headers.set(HttpHeaders.rangeHeader, 'bytes=$resumeFrom-');
        }

        final resp = await req.close();
        if (resp.statusCode == 301 ||
            resp.statusCode == 302 ||
            resp.statusCode == 303 ||
            resp.statusCode == 307 ||
            resp.statusCode == 308) {
          await resp.drain<void>();
          final loc = resp.headers.value(HttpHeaders.locationHeader);
          if (loc == null || loc.isEmpty) {
            throw const UpdateException('Redirect response missing Location header.');
          }
          currentUri = currentUri.resolve(loc);
          continue;
        }

        // Handle 416 Range Not Satisfiable (e.g. .part file already complete or stale)
        if (resp.statusCode == HttpStatus.requestedRangeNotSatisfiable && resumeFrom > 0) {
          await resp.drain<void>();
          final partHash = await _computeFileSha256(partFile);
          if (partHash.toLowerCase() == cleanExpectedSha256) {
            final len = partFile.lengthSync();
            onProgress(1.0, len, len);
            onDetailedProgress?.call(1.0, len, len, 0);
            if (targetFile.existsSync()) targetFile.deleteSync();
            partFile.renameSync(targetFile.path);
            return targetFile;
          }
          resumeFrom = 0;
          if (partFile.existsSync()) partFile.deleteSync();
          continue;
        }

        finalResp = resp;
        break;
      }

      if (finalResp == null) {
        throw const UpdateException('Too many redirects while downloading update.');
      }

      final isPartial = finalResp.statusCode == HttpStatus.partialContent;
      final isFull = finalResp.statusCode == HttpStatus.ok;
      if (!isPartial && !isFull) {
        throw UpdateException('Download failed with HTTP ${finalResp.statusCode}');
      }

      if (isFull && resumeFrom > 0) {
        resumeFrom = 0;
        if (partFile.existsSync()) partFile.deleteSync();
      }

      final totalBytes = _resolveTotalBytes(
        statusCode: finalResp.statusCode,
        existingBytes: resumeFrom,
        contentLength: finalResp.contentLength > 0 ? finalResp.contentLength : 0,
        contentRangeHeader: finalResp.headers.value(HttpHeaders.contentRangeHeader),
      );

      final sink = partFile.openWrite(mode: isPartial ? FileMode.append : FileMode.write);
      int receivedBytes = resumeFrom;
      final sw = Stopwatch()..start();
      int windowBytes = 0;
      int lastSpeedTickMs = 0;
      double currentSpeedBps = 0;

      try {
        await for (final chunk in finalResp) {
          if (cancelToken?.isCancelled ?? false) {
            throw const UpdateCancelledException();
          }
          sink.add(chunk);
          receivedBytes += chunk.length;
          windowBytes += chunk.length;

          final elapsedMs = sw.elapsedMilliseconds;
          if (elapsedMs - lastSpeedTickMs >= 250) {
            final dt = (elapsedMs - lastSpeedTickMs) / 1000.0;
            if (dt > 0) {
              currentSpeedBps = windowBytes / dt;
            }
            windowBytes = 0;
            lastSpeedTickMs = elapsedMs;
          } else if (currentSpeedBps == 0 && elapsedMs > 0) {
            currentSpeedBps = (receivedBytes - resumeFrom) / (elapsedMs / 1000.0);
          }

          final progress =
              totalBytes > 0 ? (receivedBytes / totalBytes).clamp(0.0, 1.0) : 0.0;
          onProgress(progress, receivedBytes, totalBytes);
          onDetailedProgress?.call(progress, receivedBytes, totalBytes, currentSpeedBps);
        }
        await sink.flush();
      } finally {
        await sink.close();
      }

      if (cancelToken?.isCancelled ?? false) {
        throw const UpdateCancelledException();
      }

      return await _finalizeVerifiedDownload(
        partFile: partFile,
        targetFile: targetFile,
        cleanExpectedSha256: cleanExpectedSha256,
      );
    } on SocketException catch (e) {
      if (cancelToken?.isCancelled ?? false) {
        throw const UpdateCancelledException();
      }
      throw UpdateException('Network connection interrupted: ${e.message}');
    } on HttpException catch (e) {
      if (cancelToken?.isCancelled ?? false) {
        throw const UpdateCancelledException();
      }
      throw UpdateException('Download interrupted: ${e.message}');
    } finally {
      ioClient.close();
    }
  }

  static Future<File> _downloadWithHttpClient({
    required http.Client client,
    required Uri initialUri,
    required String cleanExpectedSha256,
    required File targetFile,
    required File partFile,
    required int existingBytes,
    required void Function(double progress, int downloaded, int total) onProgress,
    void Function(double progress, int downloaded, int total, double bytesPerSecond)?
        onDetailedProgress,
    UpdateDownloadCancelToken? cancelToken,
  }) async {
    int resumeFrom = existingBytes;
    final req = http.Request('GET', initialUri);
    if (resumeFrom > 0) {
      req.headers['Range'] = 'bytes=$resumeFrom-';
    }
    final streamedResponse = await client.send(req);
    final isPartial = streamedResponse.statusCode == 206;
    final isFull = streamedResponse.statusCode == 200;
    if (!isPartial && !isFull) {
      throw UpdateException('Download failed with HTTP ${streamedResponse.statusCode}');
    }

    if (isFull && resumeFrom > 0) {
      resumeFrom = 0;
      if (partFile.existsSync()) partFile.deleteSync();
    }

    final totalBytes = _resolveTotalBytes(
      statusCode: streamedResponse.statusCode,
      existingBytes: resumeFrom,
      contentLength: streamedResponse.contentLength ?? 0,
      contentRangeHeader: streamedResponse.headers['content-range'],
    );

    final sink = partFile.openWrite(mode: isPartial ? FileMode.append : FileMode.write);
    int receivedBytes = resumeFrom;
    final sw = Stopwatch()..start();

    try {
      await for (final chunk in streamedResponse.stream) {
        if (cancelToken?.isCancelled ?? false) {
          throw const UpdateCancelledException();
        }
        sink.add(chunk);
        receivedBytes += chunk.length;
        final sec = sw.elapsedMilliseconds / 1000.0;
        final speed = sec > 0 ? (receivedBytes - resumeFrom) / sec : 0.0;
        final progress = totalBytes > 0 ? (receivedBytes / totalBytes).clamp(0.0, 1.0) : 0.0;
        onProgress(progress, receivedBytes, totalBytes);
        onDetailedProgress?.call(progress, receivedBytes, totalBytes, speed);
      }
      await sink.flush();
    } finally {
      await sink.close();
    }

    if (cancelToken?.isCancelled ?? false) {
      throw const UpdateCancelledException();
    }

    return _finalizeVerifiedDownload(
      partFile: partFile,
      targetFile: targetFile,
      cleanExpectedSha256: cleanExpectedSha256,
    );
  }

  static int _resolveTotalBytes({
    required int statusCode,
    required int existingBytes,
    required int contentLength,
    String? contentRangeHeader,
  }) {
    if (statusCode == HttpStatus.partialContent && contentRangeHeader != null) {
      final match = RegExp(r'bytes\s+\d+-\d+/(\d+)').firstMatch(contentRangeHeader);
      if (match != null) {
        final parsed = int.tryParse(match.group(1) ?? '');
        if (parsed != null && parsed > 0) return parsed;
      }
    }
    if (statusCode == HttpStatus.partialContent) {
      return existingBytes + contentLength;
    }
    return contentLength;
  }

  static Future<File> _finalizeVerifiedDownload({
    required File partFile,
    required File targetFile,
    required String cleanExpectedSha256,
  }) async {
    final computedHash = await _computeFileSha256(partFile);
    if (computedHash.toLowerCase() != cleanExpectedSha256) {
      if (partFile.existsSync()) partFile.deleteSync();
      throw UpdateVerificationException(
        'SHA-256 hash mismatch! Computed: $computedHash vs Expected: $cleanExpectedSha256. File deleted.',
      );
    }
    if (targetFile.existsSync()) targetFile.deleteSync();
    partFile.renameSync(targetFile.path);
    return targetFile;
  }

  static Future<String> _computeFileSha256(File file) async {
    final digest = await sha256.bind(file.openRead()).first;
    return digest.toString();
  }

  /// Launches the verified per-user Inno Setup installer silently with a small progress
  /// window (no UAC prompt, user data kept, relaunches the new version), then exits cleanly.
  static Future<void> installWindowsUpdate(
    File installerFile, {
    bool exitAfterLaunch = true,
  }) async {
    if (!installerFile.existsSync()) {
      throw const UpdateException('Installer executable does not exist');
    }

    const args = ['/SILENT', '/NORESTART', '/CLOSEAPPLICATIONS', '/CURRENTUSER'];
    if (windowsInstallerRunnerOverride != null) {
      await windowsInstallerRunnerOverride!(installerFile.path, args);
      return;
    }

    await Process.start(
      installerFile.path,
      args,
      mode: ProcessStartMode.detached,
    );

    if (exitAfterLaunch) {
      exit(0);
    }
  }

  /// Checks whether Android allows this app to install APK updates via PackageInstaller.
  static Future<bool> canInstallAndroidPackages() async {
    if (!_isAndroidPlatform) return true;
    try {
      final ok = await _updaterChannel.invokeMethod<bool>('canRequestPackageInstalls');
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Opens the exact Android system settings page ("Install unknown apps" for this app).
  static Future<void> openAndroidInstallPermissionSettings() async {
    if (!_isAndroidPlatform) return;
    await _updaterChannel.invokeMethod('openInstallUnknownAppsSettings');
  }

  /// Verifies that the downloaded APK's signing certificate matches the installed app.
  static Future<({bool matches, String? reason})> verifyAndroidApkSignature(File apkFile) async {
    if (!_isAndroidPlatform) return (matches: true, reason: null);
    if (!apkFile.existsSync()) {
      return (matches: false, reason: 'Downloaded APK file does not exist.');
    }
    try {
      final res = await _updaterChannel.invokeMapMethod<String, dynamic>(
        'verifyApkSignatureMatchesInstalled',
        {'apkPath': apkFile.path},
      );
      final matches = res?['matches'] as bool? ?? false;
      final reason = res?['reason'] as String?;
      return (matches: matches, reason: reason);
    } catch (e) {
      return (matches: false, reason: 'Could not verify APK signing certificate: $e');
    }
  }

  /// Installs a verified local APK file entirely inside the app via Android's
  /// `PackageInstaller.Session` API (never opens a browser or file manager).
  static Future<String> installAndroidUpdate(File apkFile) async {
    if (!_isAndroidPlatform) return 'not_android';
    if (!apkFile.existsSync()) {
      throw const UpdateException('Downloaded APK file does not exist.');
    }

    final hasPermission = await canInstallAndroidPackages();
    if (!hasPermission) {
      throw const UpdatePermissionDeniedException(
        'Install permission ("Install unknown apps") is required to install updates inside the app.',
      );
    }

    final sigCheck = await verifyAndroidApkSignature(apkFile);
    if (!sigCheck.matches) {
      throw UpdateVerificationException(
        sigCheck.reason ??
            'Update APK is signed with a different key than the installed app and cannot be installed.',
      );
    }

    try {
      final status = await _updaterChannel.invokeMethod<String>(
        'installApkPackageInstaller',
        {'apkPath': apkFile.path},
      );
      return status ?? 'pending_user_confirmation';
    } on PlatformException catch (e) {
      if (e.code == 'PERMISSION_DENIED') {
        throw UpdatePermissionDeniedException(
          e.message ?? 'Permission denied for PackageInstaller.',
        );
      }
      if (e.code == 'SIGNATURE_MISMATCH') {
        throw UpdateVerificationException(
          e.message ?? 'Update APK signing certificate does not match the installed app.',
        );
      }
      throw UpdateException(e.message ?? 'Android PackageInstaller failed (${e.code}).');
    }
  }

  /// Opens the release download URL ONLY when the user explicitly taps the manual
  /// fallback button ("Open download page") after refusing in-app install permission.
  static Future<void> openManualDownloadPage(String downloadUrl) async {
    if (!isValidSafeUrl(downloadUrl)) {
      throw const UpdateException('A valid HTTPS release URL is required.');
    }
    final cleanUrl = downloadUrl.trim();
    if (Platform.isWindows) {
      await Process.run('explorer.exe', [cleanUrl]);
      return;
    }
    if (Platform.isAndroid) {
      await _updaterChannel.invokeMethod('openManualDownloadUrl', {'url': cleanUrl});
      return;
    }
  }

  static Timer? _deferredTimer;

  /// Schedules deferred background update check strictly after the first frame.
  static void scheduleDeferredCheck(BuildContext context) {
    if (Platform.environment.containsKey('FLUTTER_TEST')) return;

    _deferredTimer?.cancel();
    _deferredTimer = Timer(const Duration(seconds: 5), () async {
      try {
        final result = await checkForUpdates(isManual: false);
        if (result.hasUpdate && !result.isSkipped && context.mounted) {
          showUpdatePromptDialog(context, result);
        }
      } catch (e) {
        debugPrint('[UpdateService] Deferred check note: $e');
      }
    });
  }

  /// Shows the user-consent update prompt dialog.
  static Future<void> showUpdatePromptDialog(BuildContext context, UpdateCheckResult result) {
    return showDialog<void>(
      context: context,
      barrierDismissible: !result.isMandatory,
      builder: (ctx) => UpdatePromptDialog(updateResult: result),
    );
  }
}
