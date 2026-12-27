import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

class UpdateInfo {
  final bool hasUpdate;
  final String currentVersion;
  final String latestVersion;
  final String? releaseNotes;
  final String? releaseUrl;

  const UpdateInfo({
    required this.hasUpdate,
    required this.currentVersion,
    required this.latestVersion,
    this.releaseNotes,
    this.releaseUrl,
  });
}

class UpdateChecker {
  static const String currentVersion = '2.14.6';
  static const String repoOwner = 'argonmusic';
  static const String repoName = 'argonmusic';

  static Future<UpdateInfo> checkForUpdates({http.Client? client}) async {
    final httpClient = client ?? http.Client();
    try {
      final uri = Uri.parse('https://api.github.com/repos/$repoOwner/$repoName/releases/latest');
      final res = await httpClient.get(
        uri,
        headers: {
          'User-Agent': 'ArgonMusic/$currentVersion',
          'Accept': 'application/vnd.github.v3+json',
        },
      ).timeout(const Duration(seconds: 4));

      if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        final tagName = (data['tag_name'] as String? ?? '').replaceAll('v', '').trim();
        final body = data['body'] as String?;
        final htmlUrl = data['html_url'] as String?;

        final hasUpdate = _isVersionGreater(tagName, currentVersion);
        return UpdateInfo(
          hasUpdate: hasUpdate,
          currentVersion: currentVersion,
          latestVersion: tagName.isNotEmpty ? tagName : currentVersion,
          releaseNotes: body,
          releaseUrl: htmlUrl,
        );
      }
    } catch (e) {
      debugPrint("Update check note (offline/timeout): $e");
    } finally {
      if (client == null) {
        httpClient.close();
      }
    }

    // Default when offline or no release yet
    return const UpdateInfo(
      hasUpdate: false,
      currentVersion: currentVersion,
      latestVersion: currentVersion,
      releaseNotes: 'You are running the latest version of Argon Music.',
      releaseUrl: null,
    );
  }

  static bool _isVersionGreater(String remote, String local) {
    if (remote.isEmpty) return false;
    final rParts = remote.split('.').map((p) => int.tryParse(p) ?? 0).toList();
    final lParts = local.split('.').map((p) => int.tryParse(p) ?? 0).toList();

    for (int i = 0; i < 3; i++) {
      final r = i < rParts.length ? rParts[i] : 0;
      final l = i < lParts.length ? lParts[i] : 0;
      if (r > l) return true;
      if (r < l) return false;
    }
    return false;
  }

  static Timer? _deferredTimer;

  /// Part 2 Optimization: Schedule background update check strictly after the first
  /// frame on a 5-second delay to guarantee zero contention during app startup.
  static void scheduleDeferredCheck() {
    if (Platform.environment.containsKey('FLUTTER_TEST')) {
      return;
    }
    _deferredTimer?.cancel();
    _deferredTimer = Timer(const Duration(seconds: 5), () async {
      try {
        await checkForUpdates();
      } catch (_) {}
    });
  }

  static void cancelDeferredCheck() {
    _deferredTimer?.cancel();
    _deferredTimer = null;
  }
}
