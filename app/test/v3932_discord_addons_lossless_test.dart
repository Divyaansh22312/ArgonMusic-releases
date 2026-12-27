import 'dart:convert';
import 'dart:io';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:argonmusic/core/database/app_database.dart';
import 'package:argonmusic/core/settings/app_settings.dart';
import 'package:argonmusic/core/utils/audio_quality_formatter.dart';
import 'package:argonmusic/core/widgets/lossless_badge.dart';
import 'package:argonmusic/core/widgets/signal_path_modal.dart';
import 'package:argonmusic/domain/addons/addons_registry_service.dart';
import 'package:argonmusic/domain/models/music_models.dart';
import 'package:argonmusic/domain/models/quality_tier.dart';
import 'package:argonmusic/domain/providers/lossless_module_service.dart';
import 'package:argonmusic/domain/services/discord_rpc_service.dart';
import 'package:argonmusic/presentation/controllers/player_controller.dart';
import 'package:argonmusic/presentation/screens/settings_screen.dart';
import 'package:argonmusic/presentation/widgets/player/song_info_dialog.dart';
import 'package:argonmusic/src/rust/signal_path.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    AppSettings.enablePersistenceTimer = false;
    AppSettings().resetToDefaults();
    AppSettings().setReduceMotion(true);
    LosslessModuleService.instance.clearCache();
    for (final m in LosslessModuleService.instance.modules.where((m) => !m.isBuiltIn).toList()) {
      LosslessModuleService.instance.removeModule(m.id);
    }
    for (final a in AddonsRegistryService.instance.addons.where((a) => !a.isBuiltIn).toList()) {
      AddonsRegistryService.instance.removeCustomAddon(a.id);
    }
  });

  tearDown(() async {
    await LosslessModuleService.instance.closeProxy();
    LosslessModuleService.instance.clearCache();
    for (final m in LosslessModuleService.instance.modules.where((m) => !m.isBuiltIn).toList()) {
      LosslessModuleService.instance.removeModule(m.id);
    }
    for (final a in AddonsRegistryService.instance.addons.where((a) => !a.isBuiltIn).toList()) {
      AddonsRegistryService.instance.removeCustomAddon(a.id);
    }
  });

  group('v3.9.32 Discord RPC, Year Rewind Removal, Lossless FLAC & Custom Addons', () {
    test('1. URL normalization supports omitted scheme & private LAN IPs while blocking cloud metadata SSRF', () {
      expect(
        AddonsRegistryService.normalizeUserUrl('myflac.example.com/manifest.json'),
        'https://myflac.example.com/manifest.json',
      );
      expect(
        AddonsRegistryService.normalizeUserUrl('192.168.1.42:4533'),
        'http://192.168.1.42:4533',
      );
      expect(
        AddonsRegistryService.normalizeUserUrl('10.0.0.8:8080'),
        'http://10.0.0.8:8080',
      );
      expect(LosslessModuleService.isAllowedEndpointUrl('192.168.1.42:4533'), isTrue);
      expect(LosslessModuleService.isAllowedEndpointUrl('http://172.16.0.10:4533'), isTrue);
      expect(LosslessModuleService.isAllowedEndpointUrl('http://127.0.0.1:4533'), isTrue);
      expect(LosslessModuleService.isAllowedEndpointUrl('https://flac.example.org/manifest.json'), isTrue);
      // Must reject cloud metadata SSRF and unsafe schemes
      expect(LosslessModuleService.isAllowedEndpointUrl('http://169.254.169.254/latest/meta-data'), isFalse);
      expect(LosslessModuleService.isAllowedEndpointUrl('http://example.com/plain'), isFalse);
      expect(LosslessModuleService.isAllowedEndpointUrl('javascript:alert(1)'), isFalse);
    });

    test('2. Custom Lossless JSON/manifest addon installs with API key, takes priority, proxies auth headers, and resolves FLAC', () async {
      final svc = LosslessModuleService.instance;
      String? capturedAuthHeader;
      String? capturedApiKeyHeader;
      String? capturedStreamAuthHeader;
      String? capturedStreamRangeHeader;

      svc.setHttpClientForTesting(MockClient((req) async {
        if (req.url.toString() == 'https://custom-flac.example.org/manifest.json') {
          return http.Response(
            jsonEncode({
              'id': 'org.user.customflac',
              'name': 'User Studio FLAC',
              'version': '2.0',
              'description': 'Personal FLAC JSON catalog',
              'baseUrl': 'https://api.custom-flac.example.org',
            }),
            200,
          );
        }
        if (req.url.host == 'api.custom-flac.example.org' && req.url.path == '/search') {
          capturedAuthHeader = req.headers['Authorization'];
          capturedApiKeyHeader = req.headers['X-API-Key'];
          return http.Response(
            jsonEncode({
              'tracks': [
                {
                  'id': 'trk_flac_1',
                  'title': 'Midnight City',
                  'artist': 'M83',
                  'album': 'Hurry Up, Were Dreaming',
                  'durationMs': 243000,
                  'codec': 'flac',
                  'isLossless': true,
                  'sampleRateHz': 96000,
                  'bitDepth': 24,
                  'bitrateKbps': 2850,
                  'streamURL': 'https://cdn.custom-flac.example.org/trk_flac_1.flac',
                },
              ],
            }),
            200,
          );
        }
        if (req.url.toString() == 'https://cdn.custom-flac.example.org/trk_flac_1.flac') {
          capturedStreamAuthHeader = req.headers['Authorization'];
          capturedStreamRangeHeader = req.headers['range'] ?? req.headers['Range'];
          return http.Response.bytes(
            utf8.encode('fLaC_TEST_BYTES_0123456789'),
            206,
            headers: {
              'content-type': 'audio/flac',
              'content-range': 'bytes 0-25/26',
              'accept-ranges': 'bytes',
            },
          );
        }
        return http.Response('not found', 404);
      }));

      // Omit https:// to prove auto-normalization works
      final installed = await svc.installFromManifestUrl(
        'custom-flac.example.org/manifest.json',
        apiKey: 'secret_user_key_123',
      );
      expect(installed, isNotNull);
      expect(installed!.name, 'User Studio FLAC v2.0');
      expect(installed.baseUrl, 'https://api.custom-flac.example.org');
      expect(installed.apiKey, 'secret_user_key_123');

      const target = Track(
        id: 'yt_m83',
        title: 'Midnight City',
        artistName: 'M83',
        albumName: 'Hurry Up, Were Dreaming',
        durationMs: 243000,
        sourceProviderId: 'youtube_music',
      );
      final stream = await svc.resolveLosslessStream(target);
      expect(stream, isNotNull);
      expect(stream!.isLossless, isTrue);
      expect(stream.codec, 'flac');
      expect(stream.sampleRate, 96000);
      expect(stream.bitDepth, 24);
      // Keyed custom modules route through the local loopback auth proxy without exposing secrets in URLs
      expect(stream.url, startsWith('http://127.0.0.1:'));
      expect(stream.url, isNot(contains('secret_user_key_123')));
      expect(capturedApiKeyHeader, 'secret_user_key_123');
      expect(capturedAuthHeader, 'Bearer secret_user_key_123');

      // Exercise the real loopback proxy with a Range request (bypass Flutter test HttpOverrides)
      final prevOverrides = HttpOverrides.current;
      HttpOverrides.global = null;
      try {
        final ioClient = HttpClient();
        try {
          final proxyReq = await ioClient.getUrl(Uri.parse(stream.url));
          proxyReq.headers.set(HttpHeaders.rangeHeader, 'bytes=0-25');
          final proxyResp = await proxyReq.close();
          final body = await utf8.decodeStream(proxyResp);
          expect(proxyResp.statusCode, 206);
          expect(body, 'fLaC_TEST_BYTES_0123456789');
          expect(capturedStreamAuthHeader, 'Bearer secret_user_key_123');
          expect(capturedStreamRangeHeader, 'bytes=0-25');
        } finally {
          ioClient.close(force: true);
        }
      } finally {
        HttpOverrides.global = prevOverrides;
      }

      // Verify round-trip JSON persistence preserves custom module + API key
      final serialized = svc.toJsonList();
      svc.removeModule(installed.id);
      expect(svc.modules.any((m) => m.id == installed.id), isFalse);
      svc.loadFromJsonList(serialized);
      final restored = svc.modules.where((m) => m.id == installed.id).firstOrNull;
      expect(restored, isNotNull);
      expect(restored!.apiKey, 'secret_user_key_123');
      expect(restored.baseUrl, 'https://api.custom-flac.example.org');
    });

    test('3. Subsonic / OpenSubsonic / Navidrome personal LAN FLAC server pings, searches, and streams raw FLAC', () async {
      final svc = LosslessModuleService.instance;
      svc.setHttpClientForTesting(MockClient((req) async {
        if (req.url.path == '/rest/ping.view') {
          expect(req.url.queryParameters['u'], 'div');
          expect(req.url.queryParameters['t'], isNotEmpty);
          expect(req.url.queryParameters['s'], isNotEmpty);
          return http.Response(
            jsonEncode({'subsonic-response': {'status': 'ok', 'version': '1.16.1'}}),
            200,
          );
        }
        if (req.url.path == '/rest/search3.view') {
          return http.Response(
            jsonEncode({
              'subsonic-response': {
                'status': 'ok',
                'searchResult3': {
                  'song': [
                    {
                      'id': 'nav_song_99',
                      'title': 'Blinding Lights',
                      'artist': 'The Weeknd',
                      'album': 'After Hours',
                      'duration': 200,
                      'suffix': 'flac',
                      'contentType': 'audio/flac',
                      'samplingRate': 44100,
                      'bitDepth': 16,
                      'bitRate': 1024,
                    },
                  ],
                },
              },
            }),
            200,
          );
        }
        return http.Response('not found', 404);
      }));

      final added = svc.addSubsonicServer(
        name: 'Home Navidrome',
        serverUrl: '192.168.1.50:4533',
        username: 'div',
        password: 'my_navidrome_password',
      );
      expect(added, isNotNull);
      expect(added!.isSubsonic, isTrue);
      expect(added.baseUrl, 'http://192.168.1.50:4533');

      final healthy = await svc.checkModuleHealth(added.id);
      expect(healthy, isTrue);

      const target = Track(
        id: 'yt_blinding',
        title: 'Blinding Lights',
        artistName: 'The Weeknd',
        albumName: 'After Hours',
        durationMs: 200000,
        sourceProviderId: 'youtube_music',
      );
      final stream = await svc.resolveLosslessStream(target);
      expect(stream, isNotNull);
      expect(stream!.isLossless, isTrue);
      expect(stream.codec, 'flac');
      expect(stream.url, contains('http://192.168.1.50:4533/rest/stream.view'));
      expect(stream.url, contains('id=nav_song_99'));
      expect(stream.url, contains('format=raw'));
    });

    test('4. Discord RPC payload uses ArgonMusic header, logo PNG, website button & wipes legacy Android token', () async {
      final rpc = DiscordRpcService();
      const track = Track(
        id: 't1',
        title: 'Starboy',
        artistName: 'The Weeknd',
        albumName: 'Starboy',
        durationMs: 230000,
        sourceProviderId: 'youtube',
        coverUrl: 'https://example.com/starboy.jpg',
      );
      final payload = rpc.buildActivityPayload(
        track,
        isPlaying: true,
        positionMs: 12000,
        currentEpochSec: 1800000000,
      )!;
      expect(payload['name'], 'ArgonMusic');
      expect(payload['type'], 2);
      expect(payload['status_display_type'], 0);
      expect((payload['assets'] as Map)['small_image'], DiscordRpcService.logoAssetUrl);
      expect(((payload['buttons'] as List).first as Map)['label'], 'ArgonMusic Website');
      expect(((payload['buttons'] as List).first as Map)['url'], 'https://argonmusic.vercel.app');

      // Disk token wipe migration
      final tmp = await Directory.systemTemp.createTemp('argon_wipe_');
      addTearDown(() => tmp.delete(recursive: true));
      final f = File('${tmp.path}${Platform.pathSeparator}settings.json');
      await f.writeAsString(jsonEncode({'discordAndroidToken': 'legacy_tok', 'theme': 'dark'}));
      expect(await AppSettings.wipeLegacyDiscordTokenFromFile(f), isTrue);
      final cleaned = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
      expect(cleaned.containsKey('discordAndroidToken'), isFalse);
    });

    testWidgets('5. User can add a custom lossless addon in Settings > Built-in Addons and see it immediately', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 860));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final svc = LosslessModuleService.instance;
      svc.setHttpClientForTesting(MockClient((req) async {
        return http.Response(
          jsonEncode({'name': 'My Hi-Res Vault', 'version': '1.0', 'description': 'Custom FLAC'}),
          200,
        );
      }));

      final db = AppDatabase(NativeDatabase.memory());
      final controller = PlayerController(startPolling: false, db: db);
      addTearDown(() async {
        controller.dispose();
        await db.close();
      });

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SettingsScreen(controller: controller),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Open Built-in Addons category
      await tester.scrollUntilVisible(
        find.text('Built-in Addons'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Built-in Addons').first);
      await tester.pumpAndSettle();

      // Tap Add Custom Addon
      await tester.tap(find.byKey(const Key('add_custom_addon_btn')));
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const Key('custom_addon_name_field')), 'My Hi-Res Vault');
      await tester.enterText(find.byKey(const Key('custom_addon_url_field')), 'vault.example.org/manifest.json');
      await tester.enterText(find.byKey(const Key('custom_addon_apikey_field')), 'key_abc');
      await tester.tap(find.byKey(const Key('custom_addon_submit_btn')));
      await tester.pumpAndSettle();

      // Newly added custom addon must immediately appear in the Addons list!
      expect(find.text('My Hi-Res Vault'), findsOneWidget);
      expect(svc.modules.any((m) => m.name == 'My Hi-Res Vault' && m.apiKey == 'key_abc'), isTrue);
    });

    testWidgets('6. Lossless module attribution survives durationMs refinement & displays Lossless in SignalPath + SongInfoDialog', (tester) async {
      final svc = LosslessModuleService.instance;
      svc.setHttpClientForTesting(MockClient((req) async {
        if (req.url.host == 'flac-studio.example.org' && req.url.path == '/search') {
          return http.Response(
            jsonEncode({
              'tracks': [
                {
                  'id': 'fl_77',
                  'title': 'Get Lucky',
                  'artist': 'Daft Punk',
                  'album': 'Random Access Memories',
                  'durationMs': 248000,
                  'codec': 'flac',
                  'isLossless': true,
                  'sampleRateHz': 88200,
                  'bitDepth': 24,
                  'bitrateKbps': 2750,
                  'streamURL': 'https://cdn.flac-studio.example.org/fl_77.flac',
                },
              ],
            }),
            200,
          );
        }
        return http.Response('not found', 404);
      }));

      svc.addModule(name: 'Studio Master FLAC', baseUrl: 'https://flac-studio.example.org');

      const originalTrack = Track(
        id: 'yt_get_lucky',
        title: 'Get Lucky',
        artistName: 'Daft Punk',
        albumName: 'Random Access Memories',
        durationMs: 248000,
        sourceProviderId: 'youtube_music',
      );
      final resolved = await svc.resolveLosslessStream(originalTrack);
      expect(resolved, isNotNull);
      expect(resolved!.isLossless, isTrue);

      // Simulate Rust decoder refining durationMs by +412ms after probe
      final refinedTrack = originalTrack.copyWith(
        durationMs: 248412,
        isLossless: true,
        codec: 'FLAC',
        sampleRate: 88200,
        bitDepth: 24,
        bitrateKbps: 2750,
      );
      expect(svc.isTrackUsingLosslessModule(refinedTrack), isTrue);
      expect(svc.resolvedModuleNameForTrack(refinedTrack), 'Studio Master FLAC');

      const sp = SignalPathInfo(
        sourceTitle: 'Online Stream',
        sourceFormat: 'Lossless PCM',
        sourceCodec: 'FLAC',
        sourceContainer: 'FLAC',
        sourceSampleRate: 88200,
        sourceBitDepth: 24,
        sourceChannels: 2,
        sourceBitrateKbps: 2750,
        isLossless: true,
        decoderName: 'Symphonia v0.5 (FLAC)',
        processingStages: ['32-bit Float Internal Precision'],
        outputDevice: 'Speakers',
        outputSampleRate: 88200,
        outputBitDepth: 32,
        isBitPerfect: false,
        isExclusiveMode: false,
        statusNote: 'Lossless FLAC (24-bit/88200 Hz) decoded bit-exact → 32-bit float pipeline',
      );
      expect(
        AudioQualityFormatter.formatQualityLabel(sp: sp, track: refinedTrack, useBulletSeparator: true),
        'Lossless • FLAC',
      );
      final indicator = LosslessIndicatorState.resolve(track: refinedTrack, signalPath: sp);
      expect(indicator.isLossless, isTrue);
      expect(indicator.moduleName, 'Studio Master FLAC');

      final db = AppDatabase(NativeDatabase.memory());
      final controller = PlayerController(startPolling: false, db: db);
      addTearDown(() async {
        controller.dispose();
        await db.close();
      });
      controller.setPlaybackStateForTesting(
        track: refinedTrack,
        playbackState: 'playing',
        signalPath: sp,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SongInfoDialog(controller: controller, track: originalTrack),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));

      // SongInfoDialog shows clean musical info only — NO technical/internal rows!
      expect(find.text('Track Info'), findsOneWidget);
      expect(find.text('Get Lucky'), findsOneWidget);
      expect(find.text('Daft Punk'), findsOneWidget);
      expect(find.text('Duration'), findsOneWidget);
      expect(find.text('Source Provider'), findsNothing);
      expect(find.text('Audio Quality'), findsNothing);
      expect(find.text('Codec / Format'), findsNothing);
      expect(find.text('Sample Rate'), findsNothing);
      expect(find.text('Bit Depth'), findsNothing);
      expect(find.text('Bitrate'), findsNothing);
      expect(find.text('Output Device'), findsNothing);
      expect(find.text('Output Mode'), findsNothing);
      expect(find.text('Track ID'), findsNothing);
    });

    test('7. Internet Archive Open FLAC supports direct searchTracks and relaxed fallback resolution', () async {
      final svc = LosslessModuleService.instance;
      int searchCalls = 0;
      svc.setHttpClientForTesting(MockClient((req) async {
        if (req.url.host == 'archive.org' && req.url.path == '/advancedsearch.php') {
          searchCalls++;
          final q = req.url.queryParameters['q'] ?? '';
          // Return empty on strict quoted query so relaxed unquoted fallback is verified
          if (q.contains('"')) {
            return http.Response(jsonEncode({'response': {'docs': []}}), 200);
          }
          return http.Response(
            jsonEncode({
              'response': {
                'docs': [
                  {
                    'identifier': 'gd1977-05-08',
                    'title': 'Scarlet Begonias',
                    'creator': 'Grateful Dead',
                  },
                ],
              },
            }),
            200,
          );
        }
        if (req.url.host == 'archive.org' && req.url.path == '/metadata/gd1977-05-08') {
          return http.Response(
            jsonEncode({
              'files': [
                {'name': 'disc1/01 Scarlet Begonias.flac', 'format': 'Flac', 'length': '240.0'},
              ],
            }),
            200,
          );
        }
        return http.Response('not found', 404);
      }));

      // Search -> Addons should find Archive.org FLAC recordings directly
      final searched = await svc.searchTracks('Scarlet Begonias', limit: 5);
      expect(searched, isNotEmpty);
      expect(searched.first.id, 'mod:archive_org_flac:gd1977-05-08');
      expect(searched.first.isLossless, isTrue);

      final directStream = await svc.resolveDirectModuleTrack(searched.first);
      expect(directStream, isNotNull);
      expect(directStream!.isLossless, isTrue);
      expect(directStream.url, 'https://archive.org/download/gd1977-05-08/disc1/01%20Scarlet%20Begonias.flac');

      // Relaxed fallback lookup for a standard Track should also match
      svc.clearCache();
      const target = Track(
        id: 'yt_gd',
        title: 'Scarlet Begonias',
        artistName: 'Grateful Dead',
        albumName: '',
        durationMs: 240000,
        sourceProviderId: 'youtube_music',
      );
      final resolved = await svc.resolveLosslessStream(target);
      expect(resolved, isNotNull);
      expect(resolved!.isLossless, isTrue);
      expect(searchCalls, greaterThanOrEqualTo(3));
    });

    testWidgets('8. SignalPathModal displays LOSSLESS, resolved addon name, and inline Streaming Quality Target switcher', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1000, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final svc = LosslessModuleService.instance;
      svc.setHttpClientForTesting(MockClient((req) async {
        if (req.url.path == '/search') {
          return http.Response(
            jsonEncode({
              'tracks': [
                {
                  'id': 'sp_1',
                  'title': 'Time',
                  'artist': 'Pink Floyd',
                  'durationMs': 413000,
                  'codec': 'flac',
                  'isLossless': true,
                  'streamURL': 'https://cdn.example.org/time.flac',
                },
              ],
            }),
            200,
          );
        }
        return http.Response('not found', 404);
      }));
      svc.addModule(name: 'My FLAC Vault', baseUrl: 'https://vault.example.org');

      const track = Track(
        id: 'yt_time',
        title: 'Time',
        artistName: 'Pink Floyd',
        albumName: 'DSOTM',
        durationMs: 413000,
        sourceProviderId: 'youtube_music',
        isLossless: true,
        codec: 'FLAC',
        sampleRate: 44100,
        bitDepth: 16,
      );
      await svc.resolveLosslessStream(track);

      const sp = SignalPathInfo(
        sourceTitle: 'Online Stream',
        sourceFormat: 'Lossless PCM',
        sourceCodec: 'FLAC',
        sourceContainer: 'FLAC',
        sourceSampleRate: 44100,
        sourceBitDepth: 16,
        sourceChannels: 2,
        sourceBitrateKbps: 1100,
        isLossless: true,
        decoderName: 'Symphonia v0.5 (FLAC)',
        processingStages: ['32-bit Float Internal Precision'],
        outputDevice: 'Speakers',
        outputSampleRate: 44100,
        outputBitDepth: 32,
        isBitPerfect: false,
        isExclusiveMode: false,
        statusNote: 'Lossless FLAC (16-bit/44100 Hz) decoded bit-exact → 32-bit float pipeline',
      );

      final db = AppDatabase(NativeDatabase.memory());
      final controller = PlayerController(startPolling: false, db: db);
      addTearDown(() async {
        controller.dispose();
        await db.close();
      });
      controller.setPlaybackStateForTesting(
        track: track,
        playbackState: 'playing',
        signalPath: sp,
      );

      AppSettings().setWiFiQuality(AudioQualityTier.ultra);
      AppSettings().setCellularQuality(AudioQualityTier.ultra);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (ctx) => ElevatedButton(
                onPressed: () => showSignalPathModal(ctx, sp, controller: controller),
                child: const Text('Open Signal Path'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Signal Path'));
      await tester.pumpAndSettle();

      expect(find.text('LOSSLESS'), findsOneWidget);
      expect(find.text('Lossless Addon · My FLAC Vault'), findsOneWidget);
      expect(find.text('Streaming Quality Target'), findsOneWidget);
      expect(find.text('Lossless FLAC'), findsOneWidget);

      await tester.ensureVisible(find.text('Lossless FLAC'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Lossless FLAC'));
      await tester.pumpAndSettle();
      expect(AppSettings().wiFiQuality, AudioQualityTier.lossless);
      expect(AppSettings().cellularQuality, AudioQualityTier.lossless);
    });

    test('9. startArtistRadio populates a radio queue with PlaybackContextType.radio even from provided popularSongs', () async {
      final db = AppDatabase(NativeDatabase.memory());
      final controller = PlayerController(startPolling: false, db: db);
      addTearDown(() async {
        controller.dispose();
        await db.close();
      });

      const artist = Artist(
        id: 'art_daft',
        name: 'Daft Punk',
        sourceProviderId: 'youtube',
      );
      const popular = [
        Track(
          id: 'dp_1',
          title: 'Get Lucky',
          artistName: 'Daft Punk',
          albumName: 'Random Access Memories',
          durationMs: 248000,
          sourceProviderId: 'youtube',
        ),
        Track(
          id: 'dp_2',
          title: 'Instant Crush',
          artistName: 'Daft Punk',
          albumName: 'Random Access Memories',
          durationMs: 337000,
          sourceProviderId: 'youtube',
        ),
        Track(
          id: 'dp_3',
          title: 'One More Time',
          artistName: 'Daft Punk',
          albumName: 'Discovery',
          durationMs: 320000,
          sourceProviderId: 'youtube',
        ),
      ];

      final queue = await controller.startArtistRadio(
        artist,
        popularSongs: popular,
        limit: 15,
      );
      expect(queue.length, greaterThanOrEqualTo(3));
      expect(queue.first.id, 'dp_1');
      expect(controller.playbackContext.type, PlaybackContextType.radio);
      expect(controller.playbackContext.title, 'Daft Punk Radio');
    });
  });
}
