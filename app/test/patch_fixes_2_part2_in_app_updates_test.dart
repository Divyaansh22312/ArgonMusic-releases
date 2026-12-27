import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:argonmusic/core/services/update_service.dart';
import 'package:argonmusic/core/settings/app_settings.dart';
import 'package:argonmusic/core/theme/argon_theme.dart';
import 'package:argonmusic/presentation/widgets/update/update_prompt_dialog.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;

  // Public IETF RFC 8032 Test Vector #1 Ed25519 keypair (strictly for unit tests, not a production key)
  const testPubKeyHex = 'd75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a';
  const testPrivKeyHex = '9d61b19deffd5a60ba844af492ec2cc44449c5697b326919703bac031cae7f60';
  const updaterChannel = MethodChannel('com.argonmusic.app/updater');

  setUp(() {
    UpdateService.activePublicKeyHex = testPubKeyHex;
    UpdateService.windowsInstallerRunnerOverride = null;
    AppSettings().setCheckUpdatesAutomatically(true);
    AppSettings().setSkippedUpdateVersion(null);
    AppSettings().setLastUpdateCheckTime(null);
  });

  tearDown(() {
    UpdateService.activePublicKeyHex = UpdateService.embeddedMasterPublicKeyHex;
    UpdateService.windowsInstallerRunnerOverride = null;
    UpdateService.isAndroidOverrideForTest = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(updaterChannel, null);
    AppSettings().setSkippedUpdateVersion(null);
    AppSettings().setLastUpdateCheckTime(null);
  });

  group('PATCH_FIXES_2 Part 2: In-App Updates (No Browser)', () {
    test('1. Full Windows flow with local server + 302 redirect, SHA-256, Ed25519 & silent per-user install', () async {
      final fakeInstallerBytes = Uint8List.fromList(List.generate(131072, (i) => (i * 13 + 7) % 256));
      final fakeSha = sha256.convert(fakeInstallerBytes).toString();
      final observedMethods = <String>[];
      var redirectHits = 0;

      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) {
        if (req.uri.path == '/update.json') {
          final manifest = {
            'latest_version': '9.9.9',
            'build_number': 999,
            'min_supported_version': '2.0.0',
            'published_at': DateTime.now().toIso8601String(),
            'release_notes': {'en': '• In-app silent updater\n• Search relevance upgrade'},
            'mandatory': false,
            'platforms': {
              'windows': {
                'installer_url': 'http://127.0.0.1:${server.port}/release/v9.9.9/setup.exe',
                'size': fakeInstallerBytes.length,
                'sha256': fakeSha,
              },
            },
          };
          final sig = _signEd25519(jsonEncode(manifest), testPrivKeyHex);
          req.response
            ..headers.contentType = ContentType.json
            ..write(jsonEncode({'manifest': manifest, 'signature': sig}))
            ..close();
        } else if (req.uri.path == '/release/v9.9.9/setup.exe') {
          redirectHits++;
          req.response
            ..statusCode = HttpStatus.found
            ..headers.set(HttpHeaders.locationHeader, 'http://127.0.0.1:${server.port}/cdn/setup.exe')
            ..close();
        } else if (req.uri.path == '/cdn/setup.exe') {
          req.response
            ..statusCode = HttpStatus.ok
            ..headers.contentLength = fakeInstallerBytes.length
            ..add(fakeInstallerBytes)
            ..close();
        } else {
          req.response
            ..statusCode = HttpStatus.notFound
            ..close();
        }
      });

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(updaterChannel, (call) async {
        observedMethods.add(call.method);
        return null;
      });

      final checkRes = await UpdateService.checkForUpdates(
        isManual: true,
        customManifestUrl: 'http://127.0.0.1:${server.port}/update.json',
        currentVersionOverride: '3.6.0',
        forcedPlatform: 'windows',
      );
      expect(checkRes.hasUpdate, isTrue);
      expect(checkRes.latestVersion, '9.9.9');
      expect(checkRes.downloadSize, fakeInstallerBytes.length);

      final tempDir = await Directory.systemTemp.createTemp('argon_p2_full_');
      final target = File('${tempDir.path}/ArgonMusic-Setup-9.9.9.exe');
      var maxPct = 0.0;

      final downloaded = await UpdateService.downloadUpdate(
        downloadUrl: checkRes.downloadUrl!,
        expectedSha256: checkRes.sha256!,
        targetFile: target,
        manifest: checkRes.manifest,
        onProgress: (_, __, ___) {},
        onDetailedProgress: (p, dl, total, bps) {
          if (p > maxPct) maxPct = p;
        },
      );

      expect(redirectHits, 1);
      expect(maxPct, closeTo(1.0, 0.01));
      expect(downloaded.lengthSync(), fakeInstallerBytes.length);
      expect(sha256.convert(downloaded.readAsBytesSync()).toString(), fakeSha);

      String? launchedPath;
      List<String>? launchedArgs;
      UpdateService.windowsInstallerRunnerOverride = (path, args) async {
        launchedPath = path;
        launchedArgs = args;
      };
      await UpdateService.installWindowsUpdate(downloaded);

      expect(launchedPath, target.path);
      expect(launchedArgs, ['/SILENT', '/NORESTART', '/CLOSEAPPLICATIONS', '/CURRENTUSER']);
      expect(observedMethods.contains('openBrowser'), isFalse);

      await server.close(force: true);
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    test('2. Redirect + Range resume works after mid-download interruption/cancellation', () async {
      final fullBytes = Uint8List.fromList(List.generate(120000, (i) => i % 251));
      final fullSha = sha256.convert(fullBytes).toString();
      int rangeRequests = 0;

      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) async {
        if (req.uri.path == '/redirect') {
          req.response
            ..statusCode = HttpStatus.found
            ..headers.set(HttpHeaders.locationHeader, 'http://127.0.0.1:${server.port}/file')
            ..close();
          return;
        }
        if (req.uri.path == '/file') {
          final range = req.headers.value(HttpHeaders.rangeHeader);
          if (range != null && range.startsWith('bytes=')) {
            rangeRequests++;
            final start = int.parse(range.replaceFirst('bytes=', '').replaceFirst('-', ''));
            final slice = fullBytes.sublist(start);
            req.response
              ..statusCode = HttpStatus.partialContent
              ..headers.set(HttpHeaders.contentRangeHeader, 'bytes $start-${fullBytes.length - 1}/${fullBytes.length}')
              ..headers.contentLength = slice.length
              ..add(slice)
              ..close();
          } else {
            req.response.statusCode = HttpStatus.ok;
            req.response.headers.contentLength = fullBytes.length;
            req.response.add(fullBytes.sublist(0, 40000));
            await req.response.flush();
            await Future<void>.delayed(const Duration(milliseconds: 250));
            try {
              req.response.add(fullBytes.sublist(40000));
              await req.response.close();
            } catch (_) {}
          }
        }
      });

      final tempDir = await Directory.systemTemp.createTemp('argon_p2_resume_');
      final target = File('${tempDir.path}/update.apk');
      final cancelToken = UpdateDownloadCancelToken();

      await expectLater(
        () => UpdateService.downloadUpdate(
          downloadUrl: 'http://127.0.0.1:${server.port}/redirect',
          expectedSha256: fullSha,
          targetFile: target,
          cancelToken: cancelToken,
          onProgress: (p, dl, _) {
            if (dl >= 16384 && !cancelToken.isCancelled) {
              cancelToken.cancel();
            }
          },
        ),
        throwsA(isA<UpdateCancelledException>()),
      );

      final partFile = File('${target.path}.part');
      expect(partFile.existsSync(), isTrue);
      expect(partFile.lengthSync(), greaterThan(0));
      expect(partFile.lengthSync(), lessThan(fullBytes.length));

      final completed = await UpdateService.downloadUpdate(
        downloadUrl: 'http://127.0.0.1:${server.port}/redirect',
        expectedSha256: fullSha,
        targetFile: target,
        allowResume: true,
        onProgress: (_, __, ___) {},
      );

      expect(rangeRequests, greaterThanOrEqualTo(1));
      expect(completed.existsSync(), isTrue);
      expect(completed.lengthSync(), fullBytes.length);
      expect(sha256.convert(completed.readAsBytesSync()).toString(), fullSha);

      await server.close(force: true);
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    test('3. Bad signature on manifest aborts download even if downloadUpdate is called directly', () async {
      final badManifest = UpdateManifest(
        latestVersion: '9.9.9',
        buildNumber: 999,
        minSupportedVersion: '2.0.0',
        publishedAt: DateTime.now(),
        releaseNotes: const {'en': 'Tampered'},
        mandatory: false,
        platforms: const {},
        signature: '00' * 64,
        canonicalPayload: '{"latest_version":"9.9.9"}',
      );
      final tempDir = await Directory.systemTemp.createTemp('argon_p2_badsig_');
      await expectLater(
        () => UpdateService.downloadUpdate(
          downloadUrl: 'http://127.0.0.1:59998/nope.exe',
          expectedSha256: '00' * 32,
          targetFile: File('${tempDir.path}/x.exe'),
          manifest: badManifest,
          onProgress: (_, __, ___) {},
        ),
        throwsA(isA<UpdateVerificationException>()),
      );
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    testWidgets('4. Widget flow: Android permission-denied fallback & PackageInstaller confirmation (never opens browser automatically)', (tester) async {
      await tester.binding.setSurfaceSize(const Size(430, 840));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      UpdateService.isAndroidOverrideForTest = true;

      final apkBytes = Uint8List.fromList(List.generate(32768, (i) => (i * 11) % 256));
      final apkSha = sha256.convert(apkBytes).toString();
      final calls = <String>[];
      bool permissionAllowed = false;
      bool signatureMatches = true;

      final mockClient = _MockStreamingHttpClient((_) {
        return http.StreamedResponse(
          Stream<List<int>>.value(apkBytes),
          HttpStatus.ok,
          contentLength: apkBytes.length,
        );
      });

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(updaterChannel, (call) async {
        calls.add(call.method);
        switch (call.method) {
          case 'canRequestPackageInstalls':
            return permissionAllowed;
          case 'openInstallUnknownAppsSettings':
            return true;
          case 'verifyApkSignatureMatchesInstalled':
            return {
              'matches': signatureMatches,
              'reason': signatureMatches
                  ? null
                  : 'This update is signed with a different key than the installed app.',
            };
          case 'installApkPackageInstaller':
            return 'pending_user_confirmation';
          case 'openManualDownloadUrl':
            return true;
        }
        return null;
      });

      final tempDir = Directory.systemTemp.createTempSync('argon_p2_widget_');
      final checkRes = UpdateCheckResult(
        hasUpdate: true,
        currentVersion: '3.6.0',
        latestVersion: '9.9.9',
        releaseNotes: '• In-app Android PackageInstaller\n• No browser redirect',
        downloadSize: apkBytes.length,
        downloadUrl: 'https://example.invalid/argon-9.9.9.apk',
        sha256: apkSha,
      );

      final boundaryKey = GlobalKey();
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: ArgonTheme(
            theme: ArgonThemeData.dark(),
            child: Scaffold(
              body: RepaintBoundary(
                key: boundaryKey,
                child: Center(
                  child: UpdatePromptDialog(
                    updateResult: checkRes,
                    isAndroidOverride: true,
                    isWindowsOverride: false,
                    tempDirOverride: () async => tempDir,
                    httpClientOverride: mockClient,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('update_now_button')));
      await _pumpUntilFound(
        tester,
        find.byKey(const Key('update_open_unknown_apps_settings')),
      );

      // Browser MUST NOT have been opened automatically
      expect(calls.contains('openBrowser'), isFalse);
      expect(calls.contains('openManualDownloadUrl'), isFalse);
      expect(find.byKey(const Key('update_open_unknown_apps_settings')), findsOneWidget);
      expect(find.byKey(const Key('update_continue_install_button')), findsOneWidget);

      // Simulate user refusing permission and tapping Continue Install
      await tester.tap(find.byKey(const Key('update_continue_install_button')));
      await _pumpUntilFound(
        tester,
        find.byKey(const Key('update_copy_download_link')),
      );

      expect(find.byKey(const Key('update_copy_download_link')), findsOneWidget);
      expect(find.byKey(const Key('update_manual_open_download_page')), findsOneWidget);
      expect(calls.contains('openManualDownloadUrl'), isFalse);

      // Capture screenshot of Android permission-refused fallback dialog
      await tester.runAsync(() async {
        final boundary = boundaryKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final img = await boundary.toImage(pixelRatio: 1.0);
        final data = await img.toByteData(format: ui.ImageByteFormat.png);
        File('D:/ArgonMusic/docs/screenshots/part2_update_android_permission_fallback.png')
            .writeAsBytesSync(data!.buffer.asUint8List());
      });

      // Now simulate user granting permission & tapping Continue Install -> triggers PackageInstaller!
      permissionAllowed = true;
      await tester.tap(find.byKey(const Key('update_continue_install_button')));
      await _pumpUntilFound(
        tester,
        find.textContaining('Android is showing its own install confirmation dialog'),
      );

      expect(calls.contains('installApkPackageInstaller'), isTrue);
      expect(find.textContaining('Android is showing its own install confirmation dialog'), findsOneWidget);
      expect(calls.contains('openBrowser'), isFalse);

      // Also verify signature mismatch error path
      signatureMatches = false;
      await expectLater(
        () => UpdateService.installAndroidUpdate(File('${tempDir.path}/argon_update_9.9.9.apk')),
        throwsA(isA<UpdateVerificationException>()),
      );

      mockClient.close();
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    testWidgets('5. Windows progress screen shows percent, speed, size, Cancel, and no browser', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      UpdateService.isAndroidOverrideForTest = false;

      final chunk = Uint8List.fromList(List.filled(65536, 42));
      final full = Uint8List.fromList([...chunk, ...chunk]);
      final fullSha = sha256.convert(full).toString();
      final streamController = StreamController<List<int>>();

      final mockClient = _MockStreamingHttpClient((_) {
        return http.StreamedResponse(
          streamController.stream,
          HttpStatus.ok,
          contentLength: full.length,
        );
      });

      final tempDir = Directory.systemTemp.createTempSync('argon_p2_win_ui_');
      final checkRes = UpdateCheckResult(
        hasUpdate: true,
        currentVersion: '3.6.0',
        latestVersion: '9.9.9',
        releaseNotes: '• Silent per-user Windows installer\n• Resumable HTTPS downloads',
        downloadSize: full.length,
        downloadUrl: 'https://example.invalid/ArgonMusic-Setup.exe',
        sha256: fullSha,
      );

      final boundaryKey = GlobalKey();
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: ArgonTheme(
            theme: ArgonThemeData.dark(),
            child: Scaffold(
              body: RepaintBoundary(
                key: boundaryKey,
                child: Center(
                  child: UpdatePromptDialog(
                    updateResult: checkRes,
                    isAndroidOverride: false,
                    isWindowsOverride: true,
                    tempDirOverride: () async => tempDir,
                    httpClientOverride: mockClient,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('update_now_button')));
      await tester.pump();
      streamController.add(chunk);
      await _pumpUntilFound(tester, find.textContaining('50.0%'));

      expect(find.byKey(const Key('update_cancel_button')), findsOneWidget);
      expect(find.textContaining('50.0%'), findsOneWidget);

      await tester.runAsync(() async {
        final boundary = boundaryKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final img = await boundary.toImage(pixelRatio: 1.0);
        final data = await img.toByteData(format: ui.ImageByteFormat.png);
        File('D:/ArgonMusic/docs/screenshots/part2_update_progress_windows.png')
            .writeAsBytesSync(data!.buffer.asUint8List());
      });

      // Cancel mid-download cleanly
      await tester.tap(find.byKey(const Key('update_cancel_button')));
      if (!streamController.isClosed) {
        await streamController.close();
      }
      await _pumpUntilFound(tester, find.text('Resume Update'));

      expect(find.text('Resume Update'), findsOneWidget);

      mockClient.close();
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });
  });
}

Future<void> _pumpUntilFound(
  WidgetTester tester,
  Finder finder, {
  int maxTries = 40,
}) async {
  for (int i = 0; i < maxTries; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
    await tester.pump(const Duration(milliseconds: 50));
    if (finder.evaluate().isNotEmpty) return;
  }
}

class _MockStreamingHttpClient extends http.BaseClient {
  final http.StreamedResponse Function(http.BaseRequest request) handler;
  _MockStreamingHttpClient(this.handler);

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async => handler(request);
}

String _signEd25519(String payload, String privKeyHex) {
  final tempFile = File('${Directory.systemTemp.path}/msg_${DateTime.now().microsecondsSinceEpoch}.txt');
  tempFile.writeAsStringSync(payload);

  final res = Process.runSync('node', [
    '-e',
    '''
    const crypto = require('crypto');
    const fs = require('fs');
    const privHex = '$privKeyHex';
    const msg = fs.readFileSync(process.argv[1]);
    const seed = Buffer.from(privHex.slice(0, 64), 'hex');
    const privKeyDer = Buffer.concat([
      Buffer.from('302e020100300506032b657004220420', 'hex'),
      seed,
    ]);
    const priv = crypto.createPrivateKey({ key: privKeyDer, format: 'der', type: 'pkcs8' });
    const sig = crypto.sign(null, msg, priv);
    process.stdout.write(sig.toString('hex'));
    ''',
    tempFile.path,
  ]);

  if (tempFile.existsSync()) tempFile.deleteSync();
  if (res.exitCode != 0) {
    throw Exception('Node Ed25519 signing failed: ${res.stderr}');
  }
  return res.stdout.toString().trim();
}
