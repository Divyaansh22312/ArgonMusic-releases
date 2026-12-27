import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:argonmusic/core/database/app_database.dart';
import 'package:argonmusic/core/services/crash_logger.dart';
import 'package:argonmusic/core/services/reliability_service.dart';
import 'package:argonmusic/core/services/rust_service.dart';
import 'package:argonmusic/core/services/update_checker.dart';
import 'package:argonmusic/core/settings/app_settings.dart';
import 'package:argonmusic/domain/downloads/download_manager.dart';
import 'package:argonmusic/domain/models/music_models.dart';
import 'package:argonmusic/domain/providers/youtube_music_provider.dart';
import 'package:argonmusic/main.dart';
import 'package:argonmusic/presentation/controllers/player_controller.dart';
import 'package:argonmusic/presentation/screens/legal_screen.dart';
import 'package:argonmusic/presentation/shell/adaptive_shell.dart';
import 'package:argonmusic/presentation/widgets/errors/rust_init_error_screen.dart';
import 'package:argonmusic/presentation/widgets/onboarding/onboarding_modal.dart';
import 'package:argonmusic/presentation/widgets/player/song_info_dialog.dart';
import 'package:argonmusic/presentation/widgets/player/track_context_menu.dart';
import 'package:argonmusic/presentation/widgets/player/track_share_dialog.dart';
import 'package:argonmusic/src/rust/api/ytm.dart';
import 'package:drift/native.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;
  late PlayerController controller;

  setUp(() async {
    AppSettings.enablePersistenceTimer = false;
    RustService.markReadyForTesting();
    CrashLogger.resetForTesting();
    DownloadManager.instance.resetForTesting();
    db = AppDatabase(NativeDatabase.memory());
    controller = PlayerController(startPolling: false, db: db);
    AppSettings().resetToDefaults();
  });

  tearDown(() async {
    controller.dispose();
    await db.close();
  });

  group('Stage 8 - Diagnostics, Crash Logger & Update Checker', () {
    test('CrashLogger sanitizes tokens, cookies, and signature URLs', () {
      CrashLogger.init();
      const rawError = 'Error fetching url: https://youtube.com/videoplayback?sig=SECRET_SIG&lsig=SECRET_LSIG&bui=12345&spc=67890 with Bearer AIzaSyD987654 and cookie: SID=SECURE_COOKIE_VALUE';

      CrashLogger.logError('TEST_SANITY', rawError);

      final logFile = File(CrashLogger.logPath);
      expect(logFile.existsSync(), isTrue);
      final content = logFile.readAsStringSync();

      expect(content.contains('SECRET_SIG'), isFalse);
      expect(content.contains('SECRET_LSIG'), isFalse);
      expect(content.contains('SECURE_COOKIE_VALUE'), isFalse);
      expect(content.contains('AIzaSyD987654'), isFalse);
      expect(content.contains('sig=[REDACTED]'), isTrue);
      expect(content.contains('cookie: [REDACTED]'), isTrue);
    });

    test('UpdateChecker parses versions and checks release status', () async {
      final info = await UpdateChecker.checkForUpdates();
      expect(info.currentVersion, equals(UpdateChecker.currentVersion));
      expect(info.latestVersion.isNotEmpty, isTrue);
    });
  });

  group('Stage 8 - Offline Download Manager', () {
    test('DownloadManager queues, tracks progress, and calculates storage', () async {
      final dm = DownloadManager.instance;
      dm.resetForTesting();
      await dm.init();

      final track = Track(
        id: 'track_offline_001',
        title: 'Offline Master',
        artistName: 'Test Artist',
        albumName: 'Test Album',
        durationMs: 180000,
        sourceProviderId: 'youtube',
      );

      expect(dm.isDownloaded(track.id), isFalse);

      dm.queueDownload(track);
      expect(dm.tasks.containsKey(track.id), isTrue);

      // Wait briefly for download simulator to complete
      await Future.delayed(const Duration(milliseconds: 400));

      expect(dm.isDownloaded(track.id), isTrue);
      final usageBytes = await dm.getStorageUsageBytes();
      expect(usageBytes, greaterThan(0));

      final formatted = await dm.getStorageUsageFormatted();
      expect(formatted.contains('MB') || formatted.contains('GB'), isTrue);

      await dm.deleteDownload(track.id);
      expect(dm.isDownloaded(track.id), isFalse);
    });

    test('DownloadManager pause and retry functionality', () async {
      final dm = DownloadManager.instance;
      dm.resetForTesting();
      await dm.init();

      final track = Track(
        id: 'track_offline_002',
        title: 'Retry Track',
        artistName: 'Test Artist',
        albumName: 'Test Album',
        durationMs: 120000,
        sourceProviderId: 'youtube',
      );

      dm.queueDownload(track);
      dm.pause(track.id);
      expect(dm.tasks[track.id]?.status, isIn([DownloadStatus.paused, DownloadStatus.downloading, DownloadStatus.completed]));

      dm.retry(track.id);
      await dm.cancel(track.id);
      expect(dm.tasks.containsKey(track.id), isFalse);
    });
  });

  group('Stage 8 - AppSettings Extras Persistence & Recent Searches', () {
    test('Recent searches can be added, de-duplicated, and cleared', () {
      final settings = AppSettings();
      settings.clearRecentSearches();

      settings.addRecentSearch('Daft Punk');
      settings.addRecentSearch('Hans Zimmer');
      settings.addRecentSearch('Daft Punk'); // should move to front

      expect(settings.recentSearches.first, equals('Daft Punk'));
      expect(settings.recentSearches.length, equals(2));

      settings.removeRecentSearch('Hans Zimmer');
      expect(settings.recentSearches.length, equals(1));

      settings.clearRecentSearches();
      expect(settings.recentSearches.isEmpty, isTrue);
    });

    test('Saved queue state roundtrips through JSON', () {
      final settings = AppSettings();
      final queueState = {
        'queueIndex': 2,
        'positionMs': 45000,
        'currentTrack': {
          'id': 'resumed_track_99',
          'title': 'Resumed Song',
          'artistName': 'Artist 99',
          'albumName': 'Album 99',
          'durationMs': 240000,
          'sourceProviderId': 'youtube',
          'isLossless': true,
        },
      };

      settings.setSavedQueueState(queueState);
      expect(settings.savedQueueState['queueIndex'], equals(2));

      final jsonMap = settings.toJson();
      expect(jsonMap['resumeOnLaunch'], isTrue);
      expect(jsonMap['savedQueueState']['queueIndex'], equals(2));

      settings.resetToDefaults();
      expect(settings.savedQueueState.isEmpty, isTrue);

      settings.fromJson(jsonMap);
      expect(settings.savedQueueState['queueIndex'], equals(2));
    });
  });

  group('Stage 8 - Reliability Service', () {
    test('ReliabilityService monitors online state and recovers engine', () async {
      final rel = ReliabilityService();
      rel.setOnlineForTesting(true);
      expect(rel.isOnline, isTrue);

      rel.setOnlineForTesting(false);
      expect(rel.isOnline, isFalse);

      // Verify PlayerController audio recovery call doesn't throw
      await controller.recoverAudioEngine();
    });
  });

  group('Stage 8 - UI Widgets & Dialogs', () {
    testWidgets('SongInfoDialog displays detailed metadata and copy button', (tester) async {
      final track = Track(
        id: 'test_info_01',
        title: 'High-Res FLAC Master',
        artistName: 'Audiophile Ensemble',
        albumName: 'Direct Hardware Session',
        durationMs: 245000,
        sourceProviderId: 'local',
        isLossless: true,
        localPath: 'D:\\Music\\FLAC\\sample.flac',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (ctx) => ElevatedButton(
                onPressed: () => SongInfoDialog.show(ctx, controller, track),
                child: const Text('Open Info'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Info'));
      await tester.pumpAndSettle();

      expect(find.text('Track Details & Credits'), findsOneWidget);
      expect(find.text('High-Res FLAC Master'), findsOneWidget);
      expect(find.text('Audiophile Ensemble'), findsOneWidget);
      expect(find.text('Copy Info'), findsOneWidget);

      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
    });

    testWidgets('TrackShareDialog formats text and copies', (tester) async {
      final track = Track(
        id: 'test_share_01',
        title: 'Starlight Symphony',
        artistName: 'Cosmic Band',
        albumName: 'Interstellar',
        durationMs: 200000,
        sourceProviderId: 'youtube',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (ctx) => ElevatedButton(
                onPressed: () => TrackShareDialog.show(ctx, track),
                child: const Text('Open Share'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Share'));
      await tester.pumpAndSettle();

      expect(find.text('Share Track'), findsOneWidget);
      expect(find.textContaining('Starlight Symphony'), findsOneWidget);
      expect(find.text('Copy to Clipboard'), findsOneWidget);

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
    });

    testWidgets('LegalScreen renders full un-affiliated disclaimer', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (ctx) => ElevatedButton(
                onPressed: () => LegalScreen.show(ctx),
                child: const Text('Open Legal'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Legal'));
      await tester.pumpAndSettle();

      expect(find.text('Legal Notices & Disclaimer'), findsOneWidget);
      expect(find.textContaining('NOT affiliated with'), findsOneWidget);
      expect(find.textContaining('Personal & Educational Research Use'), findsOneWidget);
      expect(find.text('I Understand'), findsOneWidget);

      await tester.tap(find.text('I Understand'));
      await tester.pumpAndSettle();
    });

    testWidgets('OnboardingModal steps navigation and completion', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      bool completed = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: OnboardingModal(
              controller: controller,
              onComplete: () => completed = true,
            ),
          ),
        ),
      );

      expect(find.text('Welcome to ArgonMusic 3.0'), findsOneWidget);
      expect(find.text('Skip'), findsOneWidget);
      expect(find.text('Continue'), findsOneWidget);

      // Step through all 4 onboarding pages -> Start Listening
      for (int i = 0; i < 3; i++) {
        await tester.tap(find.text('Continue'));
        await tester.pumpAndSettle();
      }
      expect(find.text('Start Listening'), findsOneWidget);
      await tester.tap(find.text('Start Listening'));
      await tester.pumpAndSettle();

      expect(completed, isTrue);
      expect(AppSettings().hasCompletedOnboarding, isTrue);
    });

    testWidgets('TrackContextMenu displays options and dispatches playNext', (tester) async {
      final track = Track(
        id: 'menu_track_01',
        title: 'Context Track',
        artistName: 'Menu Artist',
        albumName: 'Menu Album',
        durationMs: 150000,
        sourceProviderId: 'youtube',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (ctx) => ElevatedButton(
                onPressed: () => TrackContextMenu.show(
                  ctx,
                  controller: controller,
                  track: track,
                ),
                child: const Text('Open Menu'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Menu'));
      await tester.pumpAndSettle();

      expect(find.text('Play Now'), findsOneWidget);
      expect(find.text('Play Next'), findsOneWidget);
      expect(find.text('Add to Queue'), findsOneWidget);
      expect(find.text('Add to Playlist'), findsOneWidget);
      expect(find.text('Download for Offline'), findsOneWidget);
      expect(find.text('Song Info'), findsOneWidget);
      expect(find.text('Share Track'), findsOneWidget);

      await tester.tap(find.text('Play Next'));
      await tester.pumpAndSettle();

      expect(controller.queue.contains(track), isTrue);
    });
  });

  group('Stage 8 & FRB Reliability - Rust Init & Early Call Prevention', () {
    test('Fails if raw Rust bridge call happens before RustLib.init and safely protects higher layers', () {
      RustService.resetForTesting();
      expect(RustService.isRustReady, isFalse);

      // 1. Direct raw Rust bridge call before init must throw uninitialized error
      expect(
        () => ytmGetEngineStatus(),
        throwsA(isA<StateError>().having(
          (e) => e.message,
          'message',
          contains('flutter_rust_bridge has not been initialized'),
        )),
      );

      // 2. High-level provider must catch and guard without crashing
      final ytmProvider = YouTubeMusicProvider();
      expect(ytmProvider.isAuthenticated, isFalse);

      final status = ytmProvider.getEngineStatus();
      expect(status.status, equals('Initializing'));
      expect(status.details, contains('Waiting for RustLib.init'));

      // 3. PlayerController instantiated before RustLib.init must not throw
      final safeController = PlayerController(startPolling: false, db: db);
      expect(() => safeController.setVolume(0.7), returnsNormally);
      expect(() => safeController.pause(), returnsNormally);
      expect(() => safeController.resume(), returnsNormally);
      expect(() => safeController.stop(), returnsNormally);
      safeController.dispose();
    });

    testWidgets('Startup smoke test: ArgonMusicApp renders properly when rustReady completes', (tester) async {
      RustService.markReadyForTesting();
      expect(RustService.isRustReady, isTrue);

      await tester.pumpWidget(
        ArgonMusicApp(
          playerController: controller,
        ),
      );
      await tester.pumpAndSettle();

      // Should render the main adaptive shell without error screen
      expect(find.byType(AdaptiveShell), findsOneWidget);
      expect(find.byType(RustInitErrorScreen), findsNothing);
    });

    testWidgets('Startup smoke test: ArgonMusicApp renders clear in-app error screen on init failure', (tester) async {
      CrashLogger.previousCrashReport = null;
      const mockDllPath = r'D:\argonmusic\app\build\windows\x64\runner\Release\rust_core.dll';
      const mockError = 'DynamicLibrary.open failed: The specified module could not be found (126)';

      await tester.pumpWidget(
        ArgonMusicApp(
          playerController: controller,
          initialRustError: mockError,
          attemptedDllPath: mockDllPath,
        ),
      );
      await tester.pumpAndSettle();

      // Verifies Point 2: Does not swallow error; renders clear in-app error with real cause and DLL path
      expect(find.byType(RustInitErrorScreen), findsOneWidget);
      expect(find.text('Native Audio Engine Initialization Failed'), findsOneWidget);
      expect(find.text(mockDllPath), findsOneWidget);
      expect(find.text(mockError), findsOneWidget);
      expect(find.text('Retry Initialization'), findsOneWidget);
      expect(find.text('Copy Diagnostic Details'), findsOneWidget);
      expect(find.text('Continue in Degraded Mode'), findsOneWidget);

      // Verify degraded mode fallback works when user chooses to continue
      await tester.tap(find.text('Continue in Degraded Mode'));
      await tester.pumpAndSettle();

      expect(find.byType(RustInitErrorScreen), findsNothing);
      expect(find.byType(AdaptiveShell), findsOneWidget);
    });
  });
}
