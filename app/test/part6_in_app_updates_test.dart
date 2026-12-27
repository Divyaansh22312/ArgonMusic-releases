import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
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

  setUp(() {
    UpdateService.activePublicKeyHex = testPubKeyHex;
    AppSettings().setCheckUpdatesAutomatically(true);
    AppSettings().setSkippedUpdateVersion(null);
    AppSettings().setLastUpdateCheckTime(null);
  });

  tearDown(() {
    UpdateService.activePublicKeyHex = UpdateService.embeddedMasterPublicKeyHex;
    AppSettings().setSkippedUpdateVersion(null);
    AppSettings().setLastUpdateCheckTime(null);
  });

  group('Part 6: In-App Updates System Tests', () {
    test('1. Semantic version comparison handles major, minor, patch and prefixes', () {
      expect(UpdateService.compareSemVer('2.13.0', '2.12.0'), greaterThan(0));
      expect(UpdateService.compareSemVer('2.12.1', '2.12.0'), greaterThan(0));
      expect(UpdateService.compareSemVer('3.0.0', '2.12.0'), greaterThan(0));
      expect(UpdateService.compareSemVer('2.12.0', '2.12.0'), equals(0));
      expect(UpdateService.compareSemVer('2.11.9', '2.12.0'), lessThan(0));
      expect(UpdateService.compareSemVer('1.9.9', '2.0.0'), lessThan(0));

      // Prefix 'v' / 'V'
      expect(UpdateService.compareSemVer('v2.13.0', '2.12.0'), greaterThan(0));
      expect(UpdateService.compareSemVer('V2.13.0', 'v2.12.0'), greaterThan(0));
    });

    test('2. Skip-this-version suppresses background checks but honors manual checks', () async {
      final Map<String, dynamic> manifestJson = {
        'manifest': {
          'latest_version': '2.13.0',
          'build_number': 2,
          'min_supported_version': '2.0.0',
          'published_at': DateTime.now().toIso8601String(),
          'release_notes': {'en': 'Test notes'},
          'mandatory': false,
          'platforms': {
            'windows': {
              'installer_url': 'https://localhost/installer.exe',
              'size': 12345,
              'sha256': 'abc',
            }
          }
        }
      };

      // Sign manifest
      final canonical = jsonEncode(manifestJson['manifest']);
      // Sign using test tool / helper
      final sig = _signEd25519(canonical, testPrivKeyHex);
      manifestJson['signature'] = sig;

      // Start local server to serve manifest
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) {
        req.response
          ..headers.contentType = ContentType.json
          ..write(jsonEncode(manifestJson))
          ..close();
      });

      final url = 'http://127.0.0.1:${server.port}/update.json';

      // A. Without skip: update detected
      var res = await UpdateService.checkForUpdates(
        isManual: false,
        customManifestUrl: url,
        currentVersionOverride: '2.12.0',
      );
      expect(res.hasUpdate, isTrue);
      expect(res.isSkipped, isFalse);

      // B. User skips version 2.13.0
      AppSettings().setSkippedUpdateVersion('2.13.0');
      AppSettings().setLastUpdateCheckTime(null); // Reset 12h throttle to isolate skip behavior

      // C. Background check is skipped
      res = await UpdateService.checkForUpdates(
        isManual: false,
        customManifestUrl: url,
        currentVersionOverride: '2.12.0',
      );
      expect(res.hasUpdate, isTrue);
      expect(res.isSkipped, isTrue);

      // D. Manual check (from Settings) bypasses skip
      res = await UpdateService.checkForUpdates(
        isManual: true,
        customManifestUrl: url,
        currentVersionOverride: '2.12.0',
      );
      expect(res.hasUpdate, isTrue);
      expect(res.isSkipped, isFalse);

      await server.close();
    });

    test('3. Mandatory update triggers when current version is below min_supported_version', () async {
      final Map<String, dynamic> manifestJson = {
        'manifest': {
          'latest_version': '2.13.0',
          'build_number': 2,
          'min_supported_version': '2.0.0',
          'published_at': DateTime.now().toIso8601String(),
          'release_notes': {'en': 'Mandatory security update'},
          'mandatory': false,
          'platforms': {
            'windows': {
              'installer_url': 'https://localhost/installer.exe',
              'size': 12345,
              'sha256': 'abc',
            }
          }
        }
      };

      final canonical = jsonEncode(manifestJson['manifest']);
      manifestJson['signature'] = _signEd25519(canonical, testPrivKeyHex);

      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) {
        req.response
          ..headers.contentType = ContentType.json
          ..write(jsonEncode(manifestJson))
          ..close();
      });

      final url = 'http://127.0.0.1:${server.port}/update.json';

      // Current version is 1.9.0 (below min_supported_version 2.0.0)
      final res = await UpdateService.checkForUpdates(
        isManual: true,
        customManifestUrl: url,
        currentVersionOverride: '1.9.0',
      );

      expect(res.hasUpdate, isTrue);
      expect(res.isMandatory, isTrue);

      await server.close();
    });

    test('4. Bad Ed25519 signature rejects manifest', () async {
      final manifestJson = {
        'manifest': {
          'latest_version': '2.13.0',
          'build_number': 2,
          'min_supported_version': '2.0.0',
          'published_at': DateTime.now().toIso8601String(),
          'release_notes': {'en': 'Notes'},
          'mandatory': false,
          'platforms': {}
        },
        // Mutated bad signature
        'signature': 'ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff',
      };

      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) {
        req.response
          ..headers.contentType = ContentType.json
          ..write(jsonEncode(manifestJson))
          ..close();
      });

      final url = 'http://127.0.0.1:${server.port}/update.json';

      final res = await UpdateService.checkForUpdates(
        isManual: true,
        customManifestUrl: url,
        currentVersionOverride: '2.12.0',
      );

      expect(res.hasUpdate, isFalse);
      expect(res.error, contains('signature verification failed'));

      await server.close();
    });

    test('5. SHA-256 hash mismatch aborts and deletes corrupted download', () async {
      final fakeBytes = Uint8List.fromList(List.generate(1024, (i) => i % 256));
      const wrongHash = '0000000000000000000000000000000000000000000000000000000000000000';

      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) {
        req.response
          ..add(fakeBytes)
          ..close();
      });

      final tempDir = await Directory.systemTemp.createTemp('argon_update_test_');
      final targetFile = File('${tempDir.path}/installer.exe');

      // Attempt download with wrong expected SHA-256
      await expectLater(
        () => UpdateService.downloadUpdate(
          downloadUrl: 'http://127.0.0.1:${server.port}/download',
          expectedSha256: wrongHash,
          targetFile: targetFile,
          onProgress: (_, __, ___) {},
        ),
        throwsA(isA<UpdateVerificationException>()),
      );

      // Verify files deleted
      expect(targetFile.existsSync(), isFalse);
      expect(File('${targetFile.path}.part').existsSync(), isFalse);

      await server.close();
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    test('6. Offline safety handles network timeout gracefully without throwing', () async {
      // Non-routable IP that immediately fails or times out
      const offlineUrl = 'http://127.0.0.1:59999/update.json';

      final res = await UpdateService.checkForUpdates(
        isManual: true,
        customManifestUrl: offlineUrl,
        currentVersionOverride: '2.12.0',
      );

      expect(res.hasUpdate, isFalse);
      expect(res.error, isNotNull);
    });

    test('7. Interrupted download resumes seamlessly using HTTP Range header', () async {
      final testData = Uint8List.fromList(List.generate(50000, (i) => i % 256));
      final testSha = sha256.convert(testData).toString();

      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) {
        final rangeHeader = req.headers.value('range');
        if (rangeHeader != null && rangeHeader.startsWith('bytes=')) {
          final start = int.parse(rangeHeader.replaceFirst('bytes=', '').replaceFirst('-', ''));
          final subData = testData.sublist(start);
          req.response
            ..statusCode = HttpStatus.partialContent
            ..headers.set(HttpHeaders.contentRangeHeader, 'bytes $start-${testData.length - 1}/${testData.length}')
            ..headers.contentLength = subData.length
            ..add(subData)
            ..close();
        } else {
          req.response
            ..statusCode = HttpStatus.ok
            ..headers.contentLength = testData.length
            ..add(testData)
            ..close();
        }
      });

      final tempDir = await Directory.systemTemp.createTemp('argon_resume_test_');
      final targetFile = File('${tempDir.path}/resumed_installer.exe');
      final partFile = File('${targetFile.path}.part');

      // Simulate partial download: write first 20000 bytes
      partFile.writeAsBytesSync(testData.sublist(0, 20000));
      expect(partFile.lengthSync(), equals(20000));

      // Resume download
      final completed = await UpdateService.downloadUpdate(
        downloadUrl: 'http://127.0.0.1:${server.port}/download',
        expectedSha256: testSha,
        targetFile: targetFile,
        allowResume: true,
        onProgress: (prog, downloaded, total) {},
      );

      expect(completed.existsSync(), isTrue);
      expect(completed.lengthSync(), equals(50000));
      expect(sha256.convert(completed.readAsBytesSync()).toString(), equals(testSha));

      await server.close();
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    test('8. Full end-to-end manifest check, signature verification and binary download from local server', () async {
      final fakeBinary = Uint8List.fromList(List.generate(65536, (i) => (i * 7) % 256));
      final fakeSha = sha256.convert(fakeBinary).toString();

      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) {
        if (req.uri.path == '/update.json') {
          final manifest = {
            'latest_version': '2.13.0',
            'build_number': 2,
            'min_supported_version': '2.0.0',
            'published_at': DateTime.now().toIso8601String(),
            'release_notes': {
              'en': '• Ultra-sharp HD artist discographies\n• Background playback service improvements\n• Bug fixes and stability enhancements',
            },
            'mandatory': false,
            'platforms': {
              'windows': {
                'installer_url': 'http://127.0.0.1:${server.port}/installer.exe',
                'size': fakeBinary.length,
                'sha256': fakeSha,
              }
            }
          };
          final canonical = jsonEncode(manifest);
          final sig = _signEd25519(canonical, testPrivKeyHex);
          final payload = {
            'manifest': manifest,
            'signature': sig,
          };
          req.response
            ..headers.contentType = ContentType.json
            ..write(jsonEncode(payload))
            ..close();
        } else if (req.uri.path == '/installer.exe') {
          req.response
            ..headers.contentLength = fakeBinary.length
            ..add(fakeBinary)
            ..close();
        } else {
          req.response
            ..statusCode = 404
            ..close();
        }
      });

      final manifestUrl = 'http://127.0.0.1:${server.port}/update.json';

      // 1. Check for updates
      final checkRes = await UpdateService.checkForUpdates(
        isManual: true,
        customManifestUrl: manifestUrl,
        currentVersionOverride: '2.12.0',
        forcedPlatform: 'windows',
      );

      expect(checkRes.hasUpdate, isTrue);
      expect(checkRes.latestVersion, equals('2.13.0'));
      expect(checkRes.sha256, equals(fakeSha));

      // 2. Download and verify binary
      final tempDir = await Directory.systemTemp.createTemp('argon_e2e_test_');
      final targetFile = File('${tempDir.path}/downloaded_installer.exe');

      final downloaded = await UpdateService.downloadUpdate(
        downloadUrl: checkRes.downloadUrl!,
        expectedSha256: checkRes.sha256!,
        targetFile: targetFile,
        onProgress: (prog, downloaded, total) {},
      );

      expect(downloaded.existsSync(), isTrue);
      expect(downloaded.lengthSync(), equals(fakeBinary.length));
      expect(sha256.convert(downloaded.readAsBytesSync()).toString(), equals(fakeSha));

      await server.close();
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    testWidgets('9. Prompt dialog rendering, mandatory update view, and screenshot capture', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      const checkRes = UpdateCheckResult(
        hasUpdate: true,
        isMandatory: false,
        currentVersion: '2.12.0',
        latestVersion: '2.13.0',
        releaseNotes: '• Ultra-sharp HD artist discographies\n• Background playback service improvements\n• Bug fixes and stability enhancements',
        downloadSize: 45123456,
        downloadUrl: 'https://argonmusic.vercel.app/ArgonMusic-Setup-x64-v2.13.0.exe',
        sha256: 'abcdef1234567890abcdef1234567890abcdef1234567890abcdef1234567890',
      );

      // 1. Render Optional Update Prompt Dialog
      final boundaryKey = GlobalKey();

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: ArgonTheme(
            theme: ArgonThemeData.dark(),
            child: Scaffold(
              body: RepaintBoundary(
                key: boundaryKey,
                child: const Center(
                  child: UpdatePromptDialog(updateResult: checkRes),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Verify UI elements
      expect(find.text('Update Available'), findsOneWidget);
      expect(find.text('v2.12.0 → v2.13.0'), findsOneWidget);
      expect(find.text("What's New in v2.13.0"), findsOneWidget);
      expect(find.text('Update now'), findsOneWidget);
      expect(find.text('Later'), findsOneWidget);
      expect(find.text('Skip this version'), findsOneWidget);

      // Capture Update Dialog screenshot
      final dir = Directory('D:/ArgonMusic/docs/screenshots');
      if (!dir.existsSync()) dir.createSync(recursive: true);

      await tester.runAsync(() async {
        final boundary = boundaryKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await boundary.toImage(pixelRatio: 1.0);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        File('D:/ArgonMusic/docs/screenshots/part6_update_dialog_desktop.png')
            .writeAsBytesSync(bytes!.buffer.asUint8List());
      });
      expect(File('D:/ArgonMusic/docs/screenshots/part6_update_dialog_desktop.png').existsSync(), isTrue);

      // 2. Render Mandatory Update Dialog
      const mandatoryCheckRes = UpdateCheckResult(
        hasUpdate: true,
        isMandatory: true,
        currentVersion: '1.9.0',
        latestVersion: '2.13.0',
        releaseNotes: 'Critical security and protocol update required.',
        downloadSize: 45123456,
        downloadUrl: 'https://argonmusic.vercel.app/ArgonMusic-Setup-x64-v2.13.0.exe',
        sha256: 'abcdef1234567890abcdef1234567890abcdef1234567890abcdef1234567890',
      );

      final mandatoryBoundaryKey = GlobalKey();

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: ArgonTheme(
            theme: ArgonThemeData.dark(),
            child: Scaffold(
              body: RepaintBoundary(
                key: mandatoryBoundaryKey,
                child: const Center(
                  child: UpdatePromptDialog(updateResult: mandatoryCheckRes),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Verify Mandatory UI elements
      expect(find.text('Mandatory Update Required'), findsOneWidget);
      expect(find.text('Update now'), findsOneWidget);
      // "Later" and "Skip this version" must NOT be present
      expect(find.text('Later'), findsNothing);
      expect(find.text('Skip this version'), findsNothing);

      // Capture Mandatory Dialog screenshot
      await tester.runAsync(() async {
        final boundary = mandatoryBoundaryKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await boundary.toImage(pixelRatio: 1.0);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        File('D:/ArgonMusic/docs/screenshots/part6_update_mandatory_desktop.png')
            .writeAsBytesSync(bytes!.buffer.asUint8List());
      });
      expect(File('D:/ArgonMusic/docs/screenshots/part6_update_mandatory_desktop.png').existsSync(), isTrue);
    });
  });
}

/// Helper to sign a payload using Node.js crypto tool for unit testing.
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
