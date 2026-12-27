import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:argonmusic/core/settings/app_settings.dart';
import 'package:argonmusic/domain/models/music_models.dart';
import 'package:argonmusic/domain/services/discord_rpc_service.dart';
import 'package:argonmusic/presentation/controllers/player_controller.dart';
import 'package:argonmusic/presentation/screens/settings_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late DiscordRpcService rpcService;
  late AppSettings settings;

  setUp(() {
    AppSettings.enablePersistenceTimer = false;
    rpcService = DiscordRpcService();
    settings = AppSettings();
    settings.setTvModeEnabled(false);
    settings.setDiscordRichPresence(true);
    settings.setDiscordRpcHideDetails(false);
    settings.setDiscordRpcHideWhilePaused(false);
    settings.setDiscordRpcShowWebsiteButton(true);
    settings.setDiscordCustomClientId('');
  });

  tearDown(() {
    settings.setTvModeEnabled(false);
    settings.setDiscordRichPresence(true);
    settings.setDiscordRpcHideDetails(false);
    settings.setDiscordRpcHideWhilePaused(false);
    settings.setDiscordRpcShowWebsiteButton(true);
    settings.setDiscordCustomClientId('');
  });

  group('Part 6 & PATCH_TV Part 1: Discord Rich Presence Tests', () {
    const demoTrack = Track(
      id: 'track_12345',
      title: 'Kesariya',
      artistName: 'Arijit Singh & Pritam',
      albumName: 'Brahmastra',
      durationMs: 268000, // 4m 28s
      coverUrl: 'https://lh3.googleusercontent.com/test_cover.jpg',
      sourceProviderId: 'youtube',
    );

    test('6.1 Activity payload structure, Listening to ArgonMusic header, logo assets, and Discord limits', () {
      const nowSec = 1700000000;
      final payload = rpcService.buildActivityPayload(
        demoTrack,
        isPlaying: true,
        positionMs: 45000, // 45s into track
        settingsOverride: settings,
        currentEpochSec: nowSec,
      );

      expect(payload, isNotNull);
      // Name and status_display_type must render "Listening to ArgonMusic"
      expect(payload!['name'], equals('ArgonMusic'));
      expect(payload['type'], equals(2)); // Type 2 = Listening
      expect(payload['status_display_type'], equals(0));

      // Details: song title
      expect(payload['details'], equals('Kesariya'));
      expect((payload['details'] as String).length, inInclusiveRange(2, 128));

      // State: artist name
      expect(payload['state'], equals('Arijit Singh & Pritam'));
      expect((payload['state'] as String).length, inInclusiveRange(2, 128));

      // Assets: cover art + ArgonMusic logo PNG
      final assets = payload['assets'] as Map<String, dynamic>;
      expect(assets['large_image'], equals('https://lh3.googleusercontent.com/test_cover.jpg'));
      expect(assets['large_text'], equals('Brahmastra'));
      expect(assets['large_text'], isNot(contains('Streaming')));
      expect(assets['small_image'], equals(DiscordRpcService.logoAssetUrl));
      expect(assets['small_text'], equals('Playing • ArgonMusic'));

      // Test extreme string length clamping (2 <= length <= 128)
      final shortTrack = demoTrack.copyWith(title: 'A', artistName: 'B', albumName: 'C');
      final shortPayload = rpcService.buildActivityPayload(
        shortTrack,
        isPlaying: true,
        positionMs: 0,
        settingsOverride: settings,
      );
      expect((shortPayload!['details'] as String).length, greaterThanOrEqualTo(2));
      expect((shortPayload['state'] as String).length, greaterThanOrEqualTo(2));

      final longTitle = 'LongSongTitle_' * 20; // 280 chars
      final longTrack = demoTrack.copyWith(title: longTitle);
      final longPayload = rpcService.buildActivityPayload(
        longTrack,
        isPlaying: true,
        positionMs: 0,
        settingsOverride: settings,
      );
      expect((longPayload!['details'] as String).length, equals(128));
    });

    test('6.2 Accurate timestamps, progress bar end = start + duration, live stream fallback', () {
      const nowSec = 1700000000;
      const posMs = 30000; // 30s
      const durMs = 210000; // 210s = 3m30s
      final testTrack = demoTrack.copyWith(durationMs: durMs);

      // Playing: timestamps must be start = nowSec - 30, end = start + 210
      final playingPayload = rpcService.buildActivityPayload(
        testTrack,
        isPlaying: true,
        positionMs: posMs,
        settingsOverride: settings,
        currentEpochSec: nowSec,
      );

      final timestamps = playingPayload!['timestamps'] as Map<String, dynamic>;
      expect(timestamps['start'], equals(nowSec - 30));
      expect(timestamps['end'], equals((nowSec - 30) + 210));
      expect(timestamps['end'] - timestamps['start'], equals(210));

      // Paused: NO moving bar (no timestamps object), paused indicator in small_text
      final pausedPayload = rpcService.buildActivityPayload(
        testTrack,
        isPlaying: false,
        positionMs: posMs,
        settingsOverride: settings,
        currentEpochSec: nowSec,
      );
      expect(pausedPayload!['timestamps'], isNull);
      final pausedAssets = pausedPayload['assets'] as Map<String, dynamic>;
      expect(pausedAssets['small_image'], equals(DiscordRpcService.logoAssetUrl));
      expect(pausedAssets['small_text'], equals('Paused • ArgonMusic'));

      // Live or unknown-duration stream (<= 1000ms): send start timestamp only, never fake end
      final liveTrack = demoTrack.copyWith(durationMs: 0);
      final livePayload = rpcService.buildActivityPayload(
        liveTrack,
        isPlaying: true,
        positionMs: 15000,
        settingsOverride: settings,
        currentEpochSec: nowSec,
      );
      final liveTimestamps = livePayload!['timestamps'] as Map<String, dynamic>;
      expect(liveTimestamps['start'], equals(nowSec - 15));
      expect(liveTimestamps['end'], isNull);
    });

    test('6.3 Website button (ArgonMusic Website, https://argonmusic.vercel.app), respected by toggle', () {
      settings.setDiscordRpcShowWebsiteButton(true);
      final payloadWithBtn = rpcService.buildActivityPayload(
        demoTrack,
        isPlaying: true,
        positionMs: 0,
        settingsOverride: settings,
      );

      expect(payloadWithBtn!['buttons'], isNotNull);
      final buttons = payloadWithBtn['buttons'] as List;
      expect(buttons.length, equals(1));
      expect(buttons[0]['label'], equals('ArgonMusic Website'));
      expect((buttons[0]['label'] as String).length, lessThanOrEqualTo(32));
      expect(buttons[0]['url'], equals('https://argonmusic.vercel.app'));
      expect(buttons[0]['url'].toString().startsWith('https://'), isTrue);

      settings.setDiscordRpcShowWebsiteButton(false);
      final payloadWithoutBtn = rpcService.buildActivityPayload(
        demoTrack,
        isPlaying: true,
        positionMs: 0,
        settingsOverride: settings,
      );
      expect(payloadWithoutBtn!['buttons'], isNull);
    });

    test('6.4 Pause behavior, Hide While Paused, and TV Mode suppression', () {
      settings.setDiscordRpcHideWhilePaused(false);
      final normalPaused = rpcService.buildActivityPayload(
        demoTrack,
        isPlaying: false,
        positionMs: 10000,
        settingsOverride: settings,
      );
      expect(normalPaused, isNotNull);
      expect(normalPaused!['assets']['small_text'], equals('Paused • ArgonMusic'));

      settings.setDiscordRpcHideWhilePaused(true);
      final hiddenPaused = rpcService.buildActivityPayload(
        demoTrack,
        isPlaying: false,
        positionMs: 10000,
        settingsOverride: settings,
      );
      expect(hiddenPaused, isNull);

      // TV mode suppresses Discord presence completely
      settings.setDiscordRpcHideWhilePaused(false);
      settings.setTvModeEnabled(true);
      final tvPayload = rpcService.buildActivityPayload(
        demoTrack,
        isPlaying: true,
        positionMs: 10000,
        settingsOverride: settings,
      );
      expect(tvPayload, isNull);
    });

    test('6.5 Incognito Mode hides track title, artist and artwork', () {
      settings.setDiscordRpcHideDetails(true);
      final incognitoPayload = rpcService.buildActivityPayload(
        demoTrack,
        isPlaying: true,
        positionMs: 10000,
        settingsOverride: settings,
      );

      expect(incognitoPayload!['details'], equals('Listening to music'));
      expect(incognitoPayload['state'], equals('ArgonMusic'));
      expect(incognitoPayload['assets']['large_image'], equals(DiscordRpcService.fallbackCoverUrl));
      expect(incognitoPayload['assets']['large_text'], equals('ArgonMusic'));
    });

    test('6.6 Client ID resolution & default vs custom', () {
      settings.setDiscordCustomClientId('');
      expect(rpcService.getEffectiveClientId(settings: settings), equals(DiscordRpcService.defaultClientId));

      settings.setDiscordCustomClientId('987654321098765432');
      expect(rpcService.getEffectiveClientId(settings: settings), equals('987654321098765432'));
    });

    test('6.7 Legacy Android Discord user-token wipe migration deletes token from settings.json', () async {
      final tmpDir = await Directory.systemTemp.createTemp('argon_discord_wipe_test_');
      addTearDown(() async {
        if (await tmpDir.exists()) {
          await tmpDir.delete(recursive: true);
        }
      });

      final settingsFile = File('${tmpDir.path}${Platform.pathSeparator}settings.json');
      await settingsFile.writeAsString(jsonEncode({
        'discordRichPresence': true,
        'discordAndroidToken': 'fake_legacy_token_should_be_wiped',
        'discord_android_token': 'fake_legacy_snake_token',
        'theme': 'dark',
      }));

      final wiped = await AppSettings.wipeLegacyDiscordTokenFromFile(settingsFile);
      expect(wiped, isTrue);

      final persisted = jsonDecode(await settingsFile.readAsString()) as Map<String, dynamic>;
      expect(persisted.containsKey('discordAndroidToken'), isFalse);
      expect(persisted.containsKey('discord_android_token'), isFalse);
      expect(persisted['theme'], equals('dark'));
      expect(AppSettings().toJson().containsKey('discordAndroidToken'), isFalse);
    });

    testWidgets('6.8 SettingsScreen displays Discord Rich Presence controls and requirement notice', (tester) async {
      final controller = PlayerController(startPolling: false);
      addTearDown(() => controller.dispose());

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SettingsScreen(controller: controller),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('Account & Integrations'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Account & Integrations').first);
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('Discord Rich Presence'),
        300,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pumpAndSettle();

      expect(find.text('Discord Rich Presence'), findsOneWidget);

      if (Platform.isWindows) {
        expect(find.textContaining('Discord Client Setting Required'), findsOneWidget);
        expect(find.text('Test Presence Now'), findsOneWidget);
        expect(find.text('Show Website Button'), findsOneWidget);
        expect(find.text('Hide While Paused'), findsOneWidget);
        expect(find.text('Incognito Mode (Hide Track Details)'), findsOneWidget);
      } else {
        expect(find.textContaining('Supported on Windows Desktop'), findsOneWidget);
      }
    });
  });
}
