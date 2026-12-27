import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:argonmusic/core/settings/app_settings.dart';
import 'package:argonmusic/core/theme/argon_theme.dart';
import 'package:argonmusic/domain/listen_together/listen_together_models.dart';
import 'package:argonmusic/domain/playlists/playlist_cover_models.dart';
import 'package:argonmusic/domain/remote/phone_remote_service.dart';
import 'package:argonmusic/domain/services/predictive_cache_service.dart';
import 'package:argonmusic/presentation/widgets/common/argon_flow_header.dart';
import 'package:argonmusic/presentation/widgets/onboarding/startup_splash_overlay.dart';
import 'package:argonmusic/presentation/widgets/playlists/collection_customizer_overlay.dart';

void main() {
  group('ArgonMusic v3.9.37 features & fixes', () {
    test('Gold theme is the default theme on reset', () {
      final settings = AppSettings();
      settings.resetToDefaults();
      expect(settings.selectedDarkTheme, equals('Dark (Gold)'));
      expect(settings.accentColor, equals('Gold'));
    });

    test('PhoneRemoteCrypto performs E2E authenticated encryption with tamper detection', () {
      final key = PhoneRemoteCrypto.generateMasterKeyB64();
      final sid = PhoneRemoteCrypto.generateSessionId();
      final sas = PhoneRemoteCrypto.verificationSas(key, sid);
      expect(sas.length, equals(4));

      final env = PhoneRemoteCrypto.encryptEnvelope(
        keyB64: key,
        sessionId: sid,
        seq: 1,
        payload: {'cmd': 'search', 'query': 'Bairan banjaare'},
      );
      expect(env['ciphertext'], isNot(contains('Bairan')));

      final dec = PhoneRemoteCrypto.decryptEnvelope(
        keyB64: key,
        sessionId: sid,
        nonceB64: env['nonce'] as String,
        ciphertextB64: env['ciphertext'] as String,
        macB64: env['mac'] as String,
        seq: 1,
      );
      expect(dec, isNotNull);
      expect(dec!['cmd'], equals('search'));
      expect(dec['query'], equals('Bairan banjaare'));

      // Wrong seq (replay / tampering) must fail MAC verification
      final tampered = PhoneRemoteCrypto.decryptEnvelope(
        keyB64: key,
        sessionId: sid,
        nonceB64: env['nonce'] as String,
        ciphertextB64: env['ciphertext'] as String,
        macB64: env['mac'] as String,
        seq: 2,
      );
      expect(tampered, isNull);
    });

    test('PhoneRemotePairingUri round-trips QR URI and compact manual code', () {
      final uri = PhoneRemotePairingUri(
        sessionId: 'ABCD1234',
        keyB64: PhoneRemoteCrypto.generateMasterKeyB64(),
        relayUrl: 'wss://argonmusic-relay.onrender.com/ws',
        lanAddress: '192.168.1.50:9912',
        hostName: 'StudioPC',
      );
      final parsedQr = PhoneRemotePairingUri.parse(uri.toQrString());
      expect(parsedQr, isNotNull);
      expect(parsedQr!.sessionId, equals('ABCD1234'));
      expect(parsedQr.keyB64, equals(uri.keyB64));
      expect(parsedQr.lanAddress, equals('192.168.1.50:9912'));

      final parsedCompact = PhoneRemotePairingUri.parse(uri.toCompactCode());
      expect(parsedCompact, isNotNull);
      expect(parsedCompact!.sessionId, equals('ABCD1234'));
    });

    test('PredictiveCacheService persists disk LRU audio cache and serves cache hits', () async {
      final tmpDir = await Directory.systemTemp.createTemp('argon_cache_test_');
      try {
        final cache = PredictiveCacheService.instance;
        cache.setCacheDirectoryForTesting(tmpDir);
        final payload = List<int>.filled(8192, 42);
        final stored = await cache.storeBytesInDiskCache('track_v3937', payload);
        expect(stored, isNotNull);
        expect(await stored!.exists(), isTrue);

        final hitPath = await cache.getCachedAudioPath('track_v3937');
        expect(hitPath, equals(stored.path));
        expect(cache.cachedTrackCount, equals(1));
        expect(cache.cacheSizeBytes, equals(8192));

        await cache.clearDiskCache();
        expect(cache.cachedTrackCount, equals(0));
      } finally {
        PredictiveCacheService.instance.setCacheDirectoryForTesting(null);
        if (await tmpDir.exists()) {
          await tmpDir.delete(recursive: true);
        }
      }
    });

    test('ListenTogether RoomState serializes roomName, accentHex, audioQuality & watchVideoMode', () {
      final room = RoomState.fromJson({
        'code': 'ARGN-9999',
        'hostPeerId': 'host1',
        'controlMode': 'djsAndHost',
        'roomName': 'Midnight Vinyl Lounge',
        'accentHex': '#D4AF37',
        'audioQuality': 'lossless',
        'watchVideoMode': true,
        'peers': [],
      });
      expect(room.roomName, equals('Midnight Vinyl Lounge'));
      expect(room.accentHex, equals('#D4AF37'));
      expect(room.audioQuality, equals(RoomAudioQuality.lossless));
      expect(room.watchVideoMode, isTrue);
    });

    test('CustomPlaylistCoverConfig persists customImagePath & accentColorValue', () {
      const cfg = CustomPlaylistCoverConfig(
        playlistId: 'album_test',
        customImagePath: '/tmp/cover.png',
        accentColorValue: 0xFFD4AF37,
      );
      final parsed = CustomPlaylistCoverConfig.fromJson(cfg.toJson());
      expect(parsed.customImagePath, equals('/tmp/cover.png'));
      expect(parsed.accentColorValue, equals(0xFFD4AF37));
    });

    testWidgets('PS5-style StartupLogoOverlay animates and completes cleanly', (tester) async {
      AppSettings().setReduceMotion(false);
      await tester.pumpWidget(
        MaterialApp(
          home: ArgonTheme(
            theme: ArgonThemeData.dark(isGold: true),
            child: const StartupLogoOverlay(
              forceRunInTests: true,
              child: Scaffold(body: Center(child: Text('APP_READY'))),
            ),
          ),
        ),
      );
      expect(find.text('ArgonMusic'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      expect(find.text('APP_READY'), findsOneWidget);
    });

    testWidgets('CollectionCustomizerOverlay renders HSV Color Wheel and collapses into floating circle', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: ArgonTheme(
            theme: ArgonThemeData.dark(isGold: true),
            child: Scaffold(
              body: Stack(
                children: [
                  CollectionCustomizerOverlay(
                    collectionId: 'test_col_1',
                    collectionTitle: 'Bairan Deluxe',
                    initialAccentColor: const Color(0xFFD4AF37),
                    onConfigChanged: (_) {},
                    onClose: () {},
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      expect(find.byKey(const Key('collection_customizer_panel')), findsOneWidget);
      expect(find.byKey(const Key('collection_color_picker_wheel')), findsOneWidget);

      // Tap collapse button -> morphs into floating circle
      await tester.tap(find.byKey(const Key('collection_customizer_collapse_btn')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('collection_customizer_floating_circle')), findsOneWidget);

      // Tap floating circle -> expands back
      await tester.tap(find.byKey(const Key('collection_customizer_floating_circle')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('collection_customizer_panel')), findsOneWidget);
    });

    testWidgets('ArgonFlowBackdrop responds to scroll offset notifier', (tester) async {
      final offset = ValueNotifier<double>(0.0);
      addTearDown(offset.dispose);
      AppSettings().setReduceMotion(false);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ArgonFlowBackdrop(
              scrollOffset: offset,
              accentColor: const Color(0xFFD4AF37),
              baseColor: const Color(0xFF0A0A0D),
              child: const Center(child: Text('ARGON_FLOW_CHILD')),
            ),
          ),
        ),
      );
      expect(find.byKey(const Key('argon_flow_backdrop')), findsOneWidget);
      offset.value = 180.0;
      await tester.pump();
      expect(find.text('ARGON_FLOW_CHILD'), findsOneWidget);
    });
  });
}
