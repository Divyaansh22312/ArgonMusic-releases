import 'dart:io';
import 'package:argonmusic/core/database/app_database.dart';
import 'package:argonmusic/core/settings/app_settings.dart';
import 'package:argonmusic/core/theme/argon_theme.dart';
import 'package:argonmusic/domain/providers/local_library_provider.dart';
import 'package:argonmusic/presentation/controllers/player_controller.dart';
import 'package:argonmusic/presentation/screens/library_screen.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory tempDir;
  late AppDatabase db;
  late PlayerController controller;

  setUp(() async {
    AppSettings().resetToDefaults();
    AppSettings().setReduceMotion(true);
    tempDir = await Directory.systemTemp.createTemp('argon_local_flac_test_');
    db = AppDatabase(NativeDatabase.memory());
    controller = PlayerController(startPolling: false, db: db);
  });

  tearDown(() async {
    controller.dispose();
    await db.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('LocalLibraryProvider & LibraryScreen FLAC visibility', () {
    test('scanLibrary finds nested and uppercase .FLAC files and skips duplicates', () async {
      final albumDir = Directory(p.join(tempDir.path, 'Pink Floyd', 'DSOTM'));
      await albumDir.create(recursive: true);

      final flac1 = File(p.join(albumDir.path, '01 - Pink Floyd - Time.flac'));
      final flac2 = File(p.join(albumDir.path, 'Money.FLAC'));
      final mp3 = File(p.join(albumDir.path, 'Bonus Track.mp3'));
      await flac1.writeAsBytes(const [0x66, 0x4C, 0x61, 0x43]); // fLaC header bytes
      await flac2.writeAsBytes(const [0x66, 0x4C, 0x61, 0x43]);
      await mp3.writeAsBytes(const [0x49, 0x44, 0x33]);

      final provider = LocalLibraryProvider();
      provider.addDirectory(tempDir.path);
      provider.addDirectory(albumDir.path); // Nested duplicate dir should not double-index
      final count = await provider.scanLibrary(includeSettingsFolders: false);

      expect(count, 3);
      final titles = provider.scannedTracks.map((t) => t.title).toSet();
      expect(titles, containsAll(<String>{'Time', 'Money', 'Bonus Track'}));

      final flacs = provider.scannedTracks.where((t) => t.isLossless).toList();
      expect(flacs.length, 2);
      expect(flacs.every((t) => t.codec == 'FLAC'), isTrue);
      expect(provider.tracksForFolder(tempDir.path).length, 3);
    });

    testWidgets('persisted folders & scanned FLAC files remain visible after leaving and re-entering LibraryScreen', (tester) async {
      late Directory musicSubDir;
      await tester.runAsync(() async {
        musicSubDir = Directory(p.join(tempDir.path, 'LosslessVault'));
        await musicSubDir.create(recursive: true);
        final flacFile = File(p.join(musicSubDir.path, 'Daft Punk -Giorgio.flac'));
        await flacFile.writeAsBytes(const [0x66, 0x4C, 0x61, 0x43]);
        final flacFile2 = File(p.join(musicSubDir.path, 'Daft Punk - Instant Crush.flac'));
        await flacFile2.writeAsBytes(const [0x66, 0x4C, 0x61, 0x43]);

        AppSettings().addLibraryFolder(musicSubDir.path);
        controller.localProvider.addDirectory(musicSubDir.path);
        await controller.localProvider.scanLibrary(includeSettingsFolders: true);
      });

      Widget buildApp(Widget child) {
        return MaterialApp(
          theme: ThemeData.dark(),
          home: ArgonTheme(
            theme: ArgonThemeData.dark(),
            child: Scaffold(body: child),
          ),
        );
      }

      // 1. Open Library -> switch to Local Folders
      await tester.pumpWidget(buildApp(LibraryScreen(controller: controller)));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Local Folders'));
      await tester.tap(find.text('Local Folders'));
      await tester.pumpAndSettle();

      expect(find.text(musicSubDir.path), findsOneWidget);
      expect(find.text('Instant Crush'), findsOneWidget);
      expect(find.text('FLAC'), findsWidgets);

      // 2. Navigate away to a completely different section (unmounts LibraryScreen)
      await tester.pumpWidget(buildApp(const Center(child: Text('Other Section'))));
      await tester.pumpAndSettle();
      expect(find.text('Other Section'), findsOneWidget);

      // 3. Navigate back to LibraryScreen — both Local Folders tab & folder + FLAC files stay visible!
      await tester.pumpWidget(buildApp(LibraryScreen(controller: controller)));
      await tester.pumpAndSettle();

      expect(find.text(musicSubDir.path), findsOneWidget);
      expect(find.text('Instant Crush'), findsOneWidget);

      // Clean up no-overflow check on narrow 360x780 viewport too
      await tester.binding.setSurfaceSize(const Size(360, 780));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.binding.setSurfaceSize(null);
    });

    test('addLibraryFolder normalizes & immediately persists across AppSettings reloads', () {
      const sampleAndroidDir = '/storage/emulated/0/Music/SpotiFlac';
      AppSettings().addLibraryFolder(sampleAndroidDir);
      expect(AppSettings().libraryFolders, contains(p.normalize(sampleAndroidDir)));

      // Serialize & reload JSON into cleared settings to verify persistence
      final savedJson = AppSettings().toJson();
      AppSettings().resetToDefaults();
      expect(AppSettings().libraryFolders, isNot(contains(p.normalize(sampleAndroidDir))));

      AppSettings().fromJson(savedJson);
      expect(AppSettings().libraryFolders, contains(p.normalize(sampleAndroidDir)));

      // Remove cleanly
      AppSettings().removeLibraryFolder(sampleAndroidDir);
      expect(AppSettings().libraryFolders, isNot(contains(p.normalize(sampleAndroidDir))));
    });
  });
}
