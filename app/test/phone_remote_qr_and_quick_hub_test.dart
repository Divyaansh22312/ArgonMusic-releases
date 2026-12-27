import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:argonmusic/core/settings/app_settings.dart';
import 'package:argonmusic/core/theme/argon_theme.dart';
import 'package:argonmusic/core/utils/qr_matrix.dart';
import 'package:argonmusic/core/widgets/argon_qr_code.dart' as qr_widget;
import 'package:argonmusic/domain/remote/phone_remote_service.dart';
import 'package:argonmusic/presentation/controllers/player_controller.dart';
import 'package:argonmusic/presentation/screens/home_screen.dart';
import 'package:argonmusic/presentation/widgets/common/quick_style_switcher.dart';

int _gfMul(int x, int y) {
  int z = 0;
  for (int i = 7; i >= 0; i--) {
    z = (z << 1) ^ (((z >> 7) & 1) * 0x11D);
    z ^= ((y >> i) & 1) * x;
  }
  return z;
}

/// Independent ISO/IEC 18004 verifier for ECC Level L, Mask 0 QR matrices.
/// Extracts format bits from BOTH copies, unmasks the zigzag bitstream,
/// verifies the byte-mode payload matches [expectedText], and verifies the
/// Reed-Solomon ECC syndromes evaluate to zero.
void verifyIsoQrMatrix(List<List<bool>> m, String expectedText) {
  final size = m.length;
  expect(size >= 21 && (size - 17) % 4 == 0, isTrue, reason: 'Valid QR size');
  final version = (size - 17) ~/ 4;

  // 1. Dark module at (size - 8, 8)
  expect(m[size - 8][8], isTrue, reason: 'Dark module must be black');

  // 2. Verify BOTH ISO 18004 copies of Format Information equal 0x77C4 (Level L, Mask 0)
  int fmtCopy1 = 0;
  for (int i = 0; i <= 5; i++) {
    if (m[i][8]) fmtCopy1 |= (1 << i);
  }
  if (m[7][8]) fmtCopy1 |= (1 << 6);
  if (m[8][8]) fmtCopy1 |= (1 << 7);
  if (m[8][7]) fmtCopy1 |= (1 << 8);
  for (int i = 9; i < 15; i++) {
    if (m[8][14 - i]) fmtCopy1 |= (1 << i);
  }
  expect(fmtCopy1, equals(0x77C4), reason: 'Format copy 1 must match ISO 18004 (0x77C4)');

  int fmtCopy2 = 0;
  for (int i = 0; i < 8; i++) {
    if (m[8][size - 1 - i]) fmtCopy2 |= (1 << i);
  }
  for (int i = 8; i < 15; i++) {
    if (m[size - 15 + i][8]) fmtCopy2 |= (1 << i);
  }
  expect(fmtCopy2, equals(0x77C4), reason: 'Format copy 2 must match ISO 18004 (0x77C4)');

  // 3. Reconstruct function mask to read back data+ECC codewords in ISO zigzag order
  final isFunc = List.generate(size, (_) => List<bool>.filled(size, false));
  void markFinder(int r0, int c0) {
    for (int r = -1; r <= 7; r++) {
      for (int c = -1; c <= 7; c++) {
        final rr = r0 + r;
        final cc = c0 + c;
        if (rr >= 0 && rr < size && cc >= 0 && cc < size) isFunc[rr][cc] = true;
      }
    }
  }
  markFinder(0, 0);
  markFinder(0, size - 7);
  markFinder(size - 7, 0);
  const alignTable = {
    1: <int>[],
    2: [6, 18],
    3: [6, 22],
    4: [6, 26],
    5: [6, 30],
    6: [6, 34],
    7: [6, 22, 38],
    8: [6, 24, 42],
    9: [6, 26, 46],
    10: [6, 28, 50],
    11: [6, 30, 54],
    12: [6, 32, 58],
    13: [6, 34, 62],
    14: [6, 26, 46, 66],
  };
  for (final ar in alignTable[version]!) {
    for (final ac in alignTable[version]!) {
      if (isFunc[ar][ac]) continue;
      for (int r = -2; r <= 2; r++) {
        for (int c = -2; c <= 2; c++) {
          isFunc[ar + r][ac + c] = true;
        }
      }
    }
  }
  for (int i = 8; i < size - 8; i++) {
    isFunc[6][i] = true;
    isFunc[i][6] = true;
  }
  isFunc[size - 8][8] = true;
  for (int i = 0; i < 9; i++) {
    if (i != 6) {
      isFunc[8][i] = true;
      isFunc[i][8] = true;
    }
  }
  for (int i = 0; i < 8; i++) {
    isFunc[8][size - 1 - i] = true;
    isFunc[size - 1 - i][8] = true;
  }
  if (version >= 7) {
    for (int i = 0; i < 6; i++) {
      for (int j = 0; j < 3; j++) {
        isFunc[i][size - 11 + j] = true;
        isFunc[size - 11 + j][i] = true;
      }
    }
  }

  final bits = <int>[];
  bool upward = true;
  for (int right = size - 1; right >= 1; right -= 2) {
    if (right == 6) right = 5;
    for (int vert = 0; vert < size; vert++) {
      final r = upward ? (size - 1 - vert) : vert;
      for (int dx = 0; dx < 2; dx++) {
        final c = right - dx;
        if (!isFunc[r][c]) {
          bool b = m[r][c];
          if ((r + c) % 2 == 0) b = !b; // Unmask Mask 0
          bits.add(b ? 1 : 0);
        }
      }
    }
    upward = !upward;
  }

  final codewords = <int>[];
  for (int i = 0; i + 8 <= bits.length; i += 8) {
    int cw = 0;
    for (int b = 0; b < 8; b++) {
      cw = (cw << 1) | bits[i + b];
    }
    codewords.add(cw);
  }

  const blockSpecs = {
    1: (19, 7, [19]),
    2: (34, 10, [34]),
    3: (55, 15, [55]),
    4: (80, 20, [80]),
    5: (108, 26, [108]),
    6: (136, 18, [68, 68]),
    7: (156, 20, [78, 78]),
    8: (194, 24, [97, 97]),
    9: (232, 30, [116, 116]),
    10: (274, 18, [68, 68, 69, 69]),
  };
  final spec = blockSpecs[version]!;
  final blockSizes = spec.$3;
  final ecLen = spec.$2;
  final blocksData = List.generate(blockSizes.length, (_) => <int>[]);
  int idx = 0;
  final maxLen = blockSizes.reduce((a, b) => a > b ? a : b);
  for (int i = 0; i < maxLen; i++) {
    for (int b = 0; b < blockSizes.length; b++) {
      if (i < blockSizes[b]) {
        blocksData[b].add(codewords[idx++]);
      }
    }
  }
  final blocksEcc = List.generate(blockSizes.length, (_) => <int>[]);
  for (int i = 0; i < ecLen; i++) {
    for (int b = 0; b < blockSizes.length; b++) {
      blocksEcc[b].add(codewords[idx++]);
    }
  }

  // 4. Verify RS syndromes = 0 for every root alpha^0 .. alpha^(ecLen-1) in every block
  for (int b = 0; b < blockSizes.length; b++) {
    final full = [...blocksData[b], ...blocksEcc[b]];
    int alphaPow = 1;
    for (int s = 0; s < ecLen; s++) {
      int eval = 0;
      for (final coeff in full) {
        eval = _gfMul(eval, alphaPow) ^ coeff;
      }
      expect(eval, equals(0), reason: 'RS syndrome $s of block $b must be 0');
      alphaPow = _gfMul(alphaPow, 0x02);
    }
  }

  // 5. Decode byte-mode payload and assert exact match
  final dataBits = <int>[];
  for (final blk in blocksData) {
    for (final cw in blk) {
      for (int bit = 7; bit >= 0; bit--) {
        dataBits.add((cw >> bit) & 1);
      }
    }
  }
  int readBits(int start, int count) {
    int v = 0;
    for (int i = 0; i < count; i++) {
      v = (v << 1) | dataBits[start + i];
    }
    return v;
  }

  expect(readBits(0, 4), equals(4), reason: 'Byte mode indicator (0100)');
  final lenBits = version >= 10 ? 16 : 8;
  final byteLen = readBits(4, lenBits);
  final outBytes = <int>[];
  for (int i = 0; i < byteLen; i++) {
    outBytes.add(readBits(4 + lenBits + i * 8, 8));
  }
  expect(utf8.decode(outBytes), equals(expectedText));
}

void main() {
  group('ISO/IEC 18004 QR Matrix verification', () {
    test('generates mathematically valid scannable QR codes for short, medium, and full Phone Remote URIs', () {
      final shortUrl = 'https://argonmusic.vercel.app';
      verifyIsoQrMatrix(QrMatrixGenerator.generate(shortUrl), shortUrl);

      final pairingUri = PhoneRemotePairingUri(
        sessionId: 'ABCD1234',
        keyB64: PhoneRemoteCrypto.generateMasterKeyB64(),
        relayUrl: 'wss://argonmusic-relay.onrender.com/ws',
        lanAddress: '192.168.1.42:54321',
        hostName: 'WindowsStudioPC',
      ).toQrString();
      expect(pairingUri.length, greaterThan(140));
      verifyIsoQrMatrix(QrMatrixGenerator.generate(pairingUri), pairingUri);
      verifyIsoQrMatrix(qr_widget.QrMatrixGenerator.generate(pairingUri), pairingUri);
    });
  });

  group('PhoneRemoteService LAN & Relay E2E flow', () {
    test('PhoneRemotePairingUri parses full URI, compact LAN code (SID.KEY@IP:PORT), and compact relay code', () {
      final key = PhoneRemoteCrypto.generateMasterKeyB64();
      final uri = PhoneRemotePairingUri(
        sessionId: 'WXYZ5678',
        keyB64: key,
        relayUrl: 'wss://argonmusic-relay.onrender.com/ws',
        lanAddress: '192.168.1.10:49152',
        hostName: 'PC',
      );
      final compact = uri.toCompactCode();
      expect(compact, equals('WXYZ5678.$key@192.168.1.10:49152'));
      final parsedCompact = PhoneRemotePairingUri.parse(compact);
      expect(parsedCompact, isNotNull);
      expect(parsedCompact!.sessionId, equals('WXYZ5678'));
      expect(parsedCompact.keyB64, equals(key));
      expect(parsedCompact.lanAddress, equals('192.168.1.10:49152'));

      final parsedNoLan = PhoneRemotePairingUri.parse('WXYZ5678.$key');
      expect(parsedNoLan, isNotNull);
      expect(parsedNoLan!.lanAddress, isNull);
    });

    test('connectAsRemote completes full E2E pairing over a real local LAN WebSocket host', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final key = PhoneRemoteCrypto.generateMasterKeyB64();
      const sid = 'TEST9999';
      String? receivedDeviceName;

      server.listen((req) async {
        if (WebSocketTransformer.isUpgradeRequest(req)) {
          final ws = await WebSocketTransformer.upgrade(req);
          ws.listen((msg) {
            if (msg is! String) return;
            final map = jsonDecode(msg) as Map<String, dynamic>;
            if (map['type'] != 'remote_cipher') return;
            final dec = PhoneRemoteCrypto.decryptEnvelope(
              keyB64: key,
              sessionId: sid,
              nonceB64: map['nonce'] as String,
              ciphertextB64: map['ciphertext'] as String,
              macB64: map['mac'] as String,
              seq: (map['seq'] as num).toInt(),
            );
            if (dec != null && dec['cmd'] == 'pair_request') {
              receivedDeviceName = dec['deviceName'] as String?;
              final env = PhoneRemoteCrypto.encryptEnvelope(
                keyB64: key,
                sessionId: sid,
                seq: 1,
                payload: {'evt': 'pair_approved', 'hostName': 'TestHost'},
              );
              ws.add(jsonEncode({'type': 'remote_cipher', 'sessionId': sid, ...env}));
            }
          });
        }
      });

      try {
        final service = PhoneRemoteService.instance;
        final pairing = PhoneRemotePairingUri(
          sessionId: sid,
          keyB64: key,
          relayUrl: '',
          lanAddress: '127.0.0.1:${server.port}',
          hostName: 'TestHost',
        );

        final ok = await service.connectAsRemote(
          pairing.toQrString(),
          deviceName: 'Pixel Phone',
        );
        expect(ok, isTrue);
        expect(service.activeTransport, equals('LAN'));

        // Wait briefly for encrypted pair_request -> pair_approved roundtrip
        await Future<void>.delayed(const Duration(milliseconds: 250));
        expect(receivedDeviceName, equals('Pixel Phone'));
        expect(service.isClientApproved, isTrue);
        expect(service.status, equals('connected'));

        await service.stopAll();
      } finally {
        await server.close(force: true);
      }
    });
  });

  group('Quick UI & Visuals Hub switching fix', () {
    test('AppSettings UI layout modes are mutually exclusive and update uiLayoutSignature', () {
      final s = AppSettings();
      s.resetToDefaults();

      s.setEditorialStudioMode(true);
      expect(s.editorialStudioMode, isTrue);
      expect(s.minimalistMode, isFalse);
      final sigEditorial = s.uiLayoutSignature;

      s.setMinimalistMode(true);
      expect(s.minimalistMode, isTrue);
      expect(s.editorialStudioMode, isFalse);
      expect(s.blockyUiMode, isFalse);
      expect(s.uiLayoutSignature, isNot(equals(sigEditorial)));

      s.setTranslucentCoverArtUiMode(true);
      expect(s.translucentCoverArtUiMode, isTrue);
      expect(s.uiLayoutSignature, isNot(equals(sigEditorial)));

      s.setMinimalistMode(false);
      s.setEditorialStudioMode(false);
      s.setBlockyUiMode(false);
      expect(s.minimalistMode, isFalse);
      expect(s.editorialStudioMode, isFalse);
    });

    testWidgets('HomeScreen immediately switches off Editorial Studio when Minimalist Focus or Argon Glass is selected', (tester) async {
      final settings = AppSettings();
      settings.resetToDefaults();
      settings.setEditorialStudioMode(true);

      final controller = PlayerController(startPolling: false);
      addTearDown(() async {
        controller.dispose();
        settings.resetToDefaults();
      });

      final cachedHome = HomeScreen(controller: controller);

      await tester.pumpWidget(
        MaterialApp(
          home: ArgonTheme(
            theme: ArgonThemeData.dark(isGold: true),
            uiLayoutSignature: settings.uiLayoutSignature,
            child: Scaffold(body: cachedHome),
          ),
        ),
      );
      await tester.pump();

      expect(find.byKey(const Key('editorial_magazine_home_root')), findsOneWidget);

      // Simulate switching from Quick UI Hub while HomeScreen stays cached
      settings.setMinimalistMode(true);
      await tester.pump();
      expect(find.byKey(const Key('editorial_magazine_home_root')), findsNothing);

      // Switch back to Editorial Studio
      settings.setEditorialStudioMode(true);
      await tester.pump();
      expect(find.byKey(const Key('editorial_magazine_home_root')), findsOneWidget);

      // Switch to Argon Glass
      settings.setFluidUiMode(false);
      settings.setBlockyUiMode(false);
      settings.setEditorialStudioMode(false);
      settings.setMinimalistMode(false);
      settings.setCinematicFocusMode(false);
      await tester.pump();
      expect(find.byKey(const Key('editorial_magazine_home_root')), findsNothing);

      // Verify QuickStyleSwitcherDialog opens and toggles cleanly
      await tester.pumpWidget(
        MaterialApp(
          home: ArgonTheme(
            theme: ArgonThemeData.dark(isGold: true),
            child: Scaffold(
              body: QuickStyleSwitcherDialog(controller: controller),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('Quick UI & Visuals Hub'), findsOneWidget);
      await tester.tap(find.text('Editorial Studio'));
      await tester.pump();
      expect(settings.editorialStudioMode, isTrue);
      await tester.tap(find.text('Minimalist Focus'));
      await tester.pump();
      expect(settings.minimalistMode, isTrue);
      expect(settings.editorialStudioMode, isFalse);
    });
  });
}
