import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:argonmusic/core/services/update_service.dart';
import 'package:argonmusic/core/settings/app_settings.dart';
import 'package:argonmusic/core/theme/argon_theme.dart';
import 'package:argonmusic/domain/addons/addons_registry_service.dart';
import 'package:argonmusic/domain/models/genre_models.dart';
import 'package:argonmusic/domain/models/music_models.dart';
import 'package:argonmusic/domain/providers/lossless_module_service.dart';
import 'package:argonmusic/presentation/controllers/player_controller.dart';
import 'package:argonmusic/presentation/screens/car_mode_screen.dart';
import 'package:argonmusic/presentation/screens/explore_screen.dart';

class _FakePlayerController extends ChangeNotifier implements PlayerController {
  @override
  Track? get currentTrack => const Track(
        id: 'trk_1',
        title: 'Midnight Drive',
        artistName: 'Synth Runner',
        albumName: 'Neon Highways',
        durationMs: 210000,
        sourceProviderId: 'local',
        isLossless: true,
      );

  @override
  bool get isPlaying => false;

  @override
  bool get isShuffle => false;

  @override
  int get queueIndex => 0;

  @override
  int get positionMs => 45000;

  @override
  int get durationMs => 210000;

  @override
  final ValueNotifier<int> positionNotifier = ValueNotifier<int>(45000);

  @override
  List<Track> get queue => [currentTrack!];

  @override
  Future<bool> isTrackLiked(String trackId) async => false;

  @override
  Future<List<GenreItem>> getMoodsAndGenres() async {
    return const [
      GenreItem(title: 'Chill', browseId: 'cat_chill', params: 'p1', category: 'Moods and activities'),
      GenreItem(title: 'Focus', browseId: 'cat_focus', params: 'p2', category: 'Moods and activities'),
      GenreItem(title: 'Party', browseId: 'cat_party', params: 'p3', category: 'Moods and activities'),
    ];
  }

  @override
  Future<List<String>> getActiveGenreSeeds() async => ['Chill'];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('v3.2.9 Features, Security, Themes, CarMode & Addons Tests', () {
    test('AppSettings scrollType and built-in addon toggles persist via JSON', () {
      final settings = AppSettings();
      settings.setScrollType('Snap');
      expect(settings.scrollType, 'Snap');
      expect(settings.isSnapShelfScroll, isTrue);

      settings.setScrollType('Clamping');
      expect(settings.scrollType, 'Clamping');
      expect(settings.scrollPhysics, isA<AlwaysScrollableScrollPhysics>());

      settings.setAddonShazamEnabled(false);
      settings.setAddonListenTogetherEnabled(false);
      settings.setAddonGeminiAiEnabled(false);

      final json = settings.toJson();
      expect(json['scrollType'], 'Clamping');
      expect(json['addonShazamEnabled'], isFalse);
      expect(json['addonListenTogetherEnabled'], isFalse);
      expect(json['addonGeminiAiEnabled'], isFalse);

      // Restore defaults
      settings.setScrollType('Bouncing');
      settings.setAddonShazamEnabled(true);
      settings.setAddonListenTogetherEnabled(true);
      settings.setAddonGeminiAiEnabled(true);
    });

    test('Mobile theme selection switches themeMode, clears overrides & resolves preset', () {
      final settings = AppSettings();
      settings.setDynamicArtTheming(true);
      settings.setUseCustomAccent(true);

      settings.setSelectedDarkTheme('Royal Aurum', switchToDarkMode: true);
      expect(settings.themeMode, 'Dark');
      expect(settings.selectedDarkTheme, 'Royal Aurum');
      expect(settings.dynamicArtTheming, isFalse);
      expect(settings.useCustomAccent, isFalse);

      final darkResolved = ArgonTheme.resolveTheme(settings: settings, isLightOverride: false);
      expect(darkResolved.background, const Color(0xFF160509));

      settings.setSelectedLightTheme('Pure Minimal', switchToLightMode: true);
      expect(settings.themeMode, 'Light');
      final lightResolved = ArgonTheme.resolveTheme(settings: settings, isLightOverride: true);
      expect(lightResolved.background, const Color(0xFFFFFFFF));

      // Restore defaults
      settings.setSelectedDarkTheme('Dark (Ice-White)', switchToDarkMode: true);
    });

    test('Security URL validators block shell chars, non-HTTPS, and SSRF metadata IPs', () {
      expect(UpdateService.isValidSafeUrl('https://github.com/Divyaansh22312/ArgonMusic-releases'), isTrue);
      expect(UpdateService.isValidSafeUrl('https://example.com/a&calc.exe'), isFalse);
      expect(UpdateService.isValidSafeUrl('http://evil.example.com/payload.exe'), isFalse);
      expect(UpdateService.isValidSafeUrl('http://127.0.0.1:8080/test.zip', allowLoopbackHttp: true), isTrue);

      expect(LosslessModuleService.isAllowedEndpointUrl('https://archive.org'), isTrue);
      expect(LosslessModuleService.isAllowedEndpointUrl('http://169.254.169.254/latest/meta-data'), isFalse);
      expect(LosslessModuleService.isAllowedEndpointUrl('http://127.0.0.1:4533'), isTrue);
      expect(LosslessModuleService.isAllowedEndpointUrl('javascript:alert(1)'), isFalse);
    });

    test('AddonsRegistryService supports custom catalog addons with zero enabled third-party defaults', () {
      final reg = AddonsRegistryService.instance;
      expect(reg.addons.where((a) => a.isBuiltIn && a.enabled), isEmpty);

      final added = reg.addCustomAddon(
        name: 'Custom FLAC Hub',
        endpointOrTemplate: 'https://music.example.org/search/{query}',
        kind: AddonKind.externalHandoff,
      );
      expect(added, isTrue);
      expect(reg.addons.any((a) => a.name == 'Custom FLAC Hub'), isTrue);
      expect(reg.enabledHandoffAddons.any((a) => a.name == 'Custom FLAC Hub'), isTrue);

      final customId = reg.addons.firstWhere((a) => a.name == 'Custom FLAC Hub').id;
      reg.removeCustomAddon(customId);
      expect(reg.addons.any((a) => a.id == customId), isFalse);
    });

    testWidgets('ExploreScreen renders visual genre/mood cards', (tester) async {
      tester.view.physicalSize = const Size(1080, 1920);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ExploreScreen(controller: _FakePlayerController()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Explore'), findsOneWidget);
      expect(find.text('Chill'), findsWidgets);
      expect(find.text('Focus'), findsWidgets);
      expect(find.text('Party'), findsWidgets);
    });

    testWidgets('CarModeScreen renders cleanly in portrait and landscape without overflow', (tester) async {
      final controller = _FakePlayerController();

      // Portrait
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      await tester.pumpWidget(
        MaterialApp(
          home: CarModeScreen(controller: controller, connectedDeviceName: 'Honda Civic'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Midnight Drive'), findsOneWidget);
      expect(find.text('LOSSLESS'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Landscape (Android Auto wide dash)
      tester.view.physicalSize = const Size(900, 480);
      await tester.pumpAndSettle();
      expect(find.text('Midnight Drive'), findsOneWidget);
      expect(tester.takeException(), isNull);

      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
  });
}
