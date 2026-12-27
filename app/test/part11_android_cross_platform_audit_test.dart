import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:drift/native.dart';
import 'package:argonmusic/core/database/app_database.dart';
import 'package:argonmusic/core/settings/app_settings.dart';
import 'package:argonmusic/core/theme/argon_colors.dart';
import 'package:argonmusic/core/theme/argon_typography.dart';
import 'package:argonmusic/presentation/controllers/player_controller.dart';
import 'package:argonmusic/presentation/screens/home_screen.dart';
import 'package:argonmusic/presentation/shell/mobile_shell.dart';
import 'package:argonmusic/presentation/shell/mobile_bottom_nav.dart';

void main() {
  group('Part 11: Android Platform & Dependencies Audit Tests', () {
    test('AndroidManifest.xml declares all mandatory media and playback permissions', () {
      final manifestFile = File('android/app/src/main/AndroidManifest.xml');
      expect(manifestFile.existsSync(), isTrue, reason: 'AndroidManifest.xml must exist');

      final content = manifestFile.readAsStringSync();

      const requiredPermissions = [
        'android.permission.INTERNET',
        'android.permission.ACCESS_NETWORK_STATE',
        'android.permission.WAKE_LOCK',
        'android.permission.FOREGROUND_SERVICE',
        'android.permission.FOREGROUND_SERVICE_MEDIA_PLAYBACK',
        'android.permission.POST_NOTIFICATIONS',
        'android.permission.MODIFY_AUDIO_SETTINGS',
        'android.permission.READ_MEDIA_AUDIO',
        'android.permission.READ_EXTERNAL_STORAGE',
      ];

      for (final perm in requiredPermissions) {
        expect(
          content.contains(perm),
          isTrue,
          reason: 'Missing required Android permission in manifest: $perm',
        );
      }

      expect(content.contains('android:label="ArgonMusic"'), isTrue);
      expect(content.contains('android.intent.category.LAUNCHER'), isTrue);
      // Required since PATCH_FIXES_2 Part 2 for strictly in-app Android APK updates.
      expect(content.contains('android.permission.REQUEST_INSTALL_PACKAGES'), isTrue);
      expect(content.contains('android.permission.MANAGE_EXTERNAL_STORAGE'), isFalse);
      expect(content.contains('android.permission.ACCESS_WIFI_STATE'), isFalse);
      expect(content.contains('android:requestLegacyExternalStorage="true"'), isFalse);
      // Deep link schemes must be strictly scoped to known music hosts (never wildcard host="*" on http/https)
      expect(content.contains('android:host="music.youtube.com"'), isTrue);
      expect(content.contains('android:host="open.spotify.com"'), isTrue);
      if (content.contains('android.intent.category.BROWSABLE')) {
        expect(content.contains('com.discord.socialsdk.AuthenticationActivity'), isTrue);
        expect(content.contains('android:scheme="discord-'), isTrue);
      }
      final appSection = content.split('<queries>').first;
      expect(appSection.contains('android:mimeType="*/*"'), isFalse);
      expect(content.contains('android:allowBackup="false"'), isTrue);
      expect(content.contains('android:usesCleartextTraffic="false"'), isTrue);
    });

    test('build.gradle.kts configures correct applicationId, SDK levels, and R8 minification', () {
      final gradleFile = File('android/app/build.gradle.kts');
      expect(gradleFile.existsSync(), isTrue, reason: 'build.gradle.kts must exist');

      final content = gradleFile.readAsStringSync();

      expect(content.contains('applicationId = "com.argonmusic.app"'), isTrue);
      expect(content.contains('minSdk = 26'), isTrue);
      expect(content.contains('ndkVersion = "28.2.13676358"'), isTrue);
      expect(content.contains('isMinifyEnabled = true'), isTrue);
      expect(content.contains('isShrinkResources = true'), isTrue);
      expect(content.contains('proguardFiles'), isTrue);
      // V1+V2+V3 signatures are required so Android 9-11 TVs accept in-app APK upgrades cleanly.
      expect(content.contains('enableV1Signing = true'), isTrue);
      expect(content.contains('enableV2Signing = true'), isTrue);
      expect(content.contains('enableV3Signing = true'), isTrue);
    });

    test('Android codebase has no AV-flagged token-scraper JS or restricted battery intents', () {
      // Android Discord user-token login & gateway files must be completely removed
      expect(File('lib/presentation/widgets/settings/discord_login_dialog.dart').existsSync(), isFalse);
      expect(File('lib/domain/services/discord_android_gateway.dart').existsSync(), isFalse);

      final libDir = Directory('lib');
      for (final entity in libDir.listSync(recursive: true)) {
        if (entity is File && entity.path.endsWith('.dart')) {
          final content = entity.readAsStringSync();
          expect(content.contains('webpackChunkdiscord_app'), isFalse, reason: 'Found scraper in ${entity.path}');
          expect(content.contains('localStorage.token'), isFalse, reason: 'Found token capture in ${entity.path}');
        }
      }

      final mainActivity = File('android/app/src/main/kotlin/com/argonmusic/argonmusic/MainActivity.kt').readAsStringSync();
      expect(mainActivity.contains('ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS'), isFalse);

      final notifReceiver = File('android/app/src/main/kotlin/com/argonmusic/argonmusic/ArgonNotificationReceiver.kt').readAsStringSync();
      expect(notifReceiver.contains('setAndAllowWhileIdle'), isFalse);
    });

    test('proguard-rules.pro preserves flutter_rust_bridge JNI and native entry points', () {
      final proguardFile = File('android/app/proguard-rules.pro');
      expect(proguardFile.existsSync(), isTrue, reason: 'proguard-rules.pro must exist');

      final content = proguardFile.readAsStringSync();

      expect(content.contains('native <methods>;'), isTrue);
      expect(content.contains('-keep class io.flutter.**'), isTrue);
      expect(content.contains('-keep class com.argonmusic.**'), isTrue);
    });

    test('rust_core/Cargo.toml isolates windows dependencies behind platform target gate', () {
      final cargoToml = File('../rust_core/Cargo.toml');
      expect(cargoToml.existsSync(), isTrue, reason: 'rust_core/Cargo.toml must exist');

      final content = cargoToml.readAsStringSync();

      // windows crate must only be listed under target.'cfg(windows)'.dependencies
      expect(content.contains("[target.'cfg(windows)'.dependencies]"), isTrue);
      
      final lines = content.split('\n');
      var inGeneralDeps = false;
      for (final line in lines) {
        final trimmed = line.trim();
        if (trimmed == '[dependencies]') {
          inGeneralDeps = true;
        } else if (trimmed.startsWith('[')) {
          inGeneralDeps = false;
        }

        if (inGeneralDeps) {
          expect(
            trimmed.startsWith('windows ='),
            isFalse,
            reason: 'windows crate must not be in universal [dependencies]',
          );
        }
      }
    });

    test('All Rust Windows-only system calls are strictly gated by cfg(windows) / cfg(target_os)', () {
      final innertube = File('../rust_core/src/innertube.rs').readAsStringSync();
      expect(innertube.contains('#[cfg(target_os = "windows")]'), isTrue);
      expect(innertube.contains('#[cfg(not(target_os = "windows"))]'), isTrue);

      final audioMetrics = File('../rust_core/src/audio_metrics.rs').readAsStringSync();
      expect(audioMetrics.contains('#[cfg(target_os = "windows")]'), isTrue);

      final crashHandler = File('../rust_core/src/crash_handler.rs').readAsStringSync();
      expect(crashHandler.contains('#[cfg(windows)]'), isTrue);
    });

    test('Dart codebase strictly gates desktop/Windows plugins and commands behind Platform.isWindows checks', () {
      // 1. YouTube Auth Service desktop webview window
      final authFile = File('lib/domain/auth/youtube_auth_service.dart').readAsStringSync();
      expect(
        authFile.contains('Platform.isWindows') || authFile.contains('Platform.isMacOS'),
        isTrue,
        reason: 'desktop_webview_window must be gated behind desktop platform check',
      );

      // 2. SleepTimerController rundll32 sleep call
      final sleepTimerFile = File('lib/domain/sleep/sleep_timer_controller.dart').readAsStringSync();
      expect(
        sleepTimerFile.contains('if (!Platform.isWindows) return;'),
        isTrue,
        reason: 'Windows rundll32 sleep call must be strictly gated on non-Windows',
      );
    });

    test('Signal Path Modal truthfully displays Android AudioTrack/AAudio output and 16-bit vs 32-bit state', () {
      final modalFile = File('lib/core/widgets/signal_path_modal.dart').readAsStringSync();
      expect(modalFile.contains('Android Media AudioTrack'), isTrue);
      expect(modalFile.contains('USB DAC Bit-Perfect AudioTrack'), isTrue);
      expect(modalFile.contains('16-bit PCM'), isTrue);
      expect(modalFile.contains('32-bit Float'), isTrue);
    });

    testWidgets('Mobile UI renders cleanly at 360x800 phone & 800x1280 tablet width with zero layout errors', (WidgetTester tester) async {
      HomeScreen.devMockDataEnabled = true;
      AppSettings().setReduceMotion(true);

      final db = AppDatabase(NativeDatabase.memory());
      final controller = PlayerController(startPolling: false, db: db);

      addTearDown(() async {
        HomeScreen.devMockDataEnabled = false;
        AppSettings().setReduceMotion(false);
        controller.dispose();
        await db.close();
      });

      final boundaryKey = GlobalKey();

      // 1. Phone Layout: 360x800
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ThemeData(
            brightness: Brightness.dark,
            scaffoldBackgroundColor: ArgonColors.background,
            fontFamily: ArgonTypography.fontFamily,
          ),
          builder: (context, child) => RepaintBoundary(
            key: boundaryKey,
            child: child!,
          ),
          home: MobileShell(controller: controller),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(MobileBottomNav), findsOneWidget);
      expect(find.text('Home'), findsOneWidget);
      expect(find.text('Search'), findsOneWidget);
      expect(find.text('Library'), findsOneWidget);
      expect(find.text('Settings'), findsOneWidget);

      final dir = Directory('D:/ArgonMusic/docs/screenshots');
      if (!dir.existsSync()) dir.createSync(recursive: true);

      await tester.runAsync(() async {
        final boundary = boundaryKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await boundary.toImage(pixelRatio: 1.0);
        final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
        File('D:/ArgonMusic/docs/screenshots/stage_11_android_phone_360x800.png')
            .writeAsBytesSync(byteData!.buffer.asUint8List());
      });

      // 2. Tablet Layout: 800x1280
      tester.view.physicalSize = const Size(800, 1280);
      await tester.pumpAndSettle();

      await tester.runAsync(() async {
        final boundary = boundaryKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await boundary.toImage(pixelRatio: 1.0);
        final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
        File('D:/ArgonMusic/docs/screenshots/stage_11_android_tablet_800x1280.png')
            .writeAsBytesSync(byteData!.buffer.asUint8List());
      });
    });
  });
}
