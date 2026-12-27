import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:argonmusic/core/database/app_database.dart';
import 'package:argonmusic/core/services/file_open_service.dart';
import 'package:argonmusic/core/services/rust_service.dart';
import 'package:argonmusic/core/settings/app_settings.dart';
import 'package:argonmusic/domain/providers/local_library_provider.dart';
import 'package:argonmusic/presentation/controllers/player_controller.dart';
import 'package:drift/native.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;
  late PlayerController controller;
  late Directory tempDir;

  setUp(() async {
    AppSettings.enablePersistenceTimer = false;
    RustService.markReadyForTesting();
    db = AppDatabase(NativeDatabase.memory());
    controller = PlayerController(startPolling: false, db: db);
    tempDir = await Directory.systemTemp.createTemp('argon_file_open_test_');
  });

  tearDown(() async {
    FileOpenService.instance.detach();
    controller.dispose();
    await db.close();
    try {
      await tempDir.delete(recursive: true);
    } catch (_) {}
  });

  group('FileOpenService & Local Audio Parsing', () {
    test('LocalLibraryProvider.parseFile parses title, artist, album, and codec', () {
      final dummyFile = File(p.join(tempDir.path, 'Pink Floyd - Comfortably Numb.flac'));
      dummyFile.writeAsStringSync('dummy audio content');

      final track = LocalLibraryProvider.parseFile(dummyFile);
      expect(track.artistName, equals('Pink Floyd'));
      expect(track.title, equals('Comfortably Numb'));
      expect(track.codec, equals('FLAC'));
      expect(track.isLossless, isTrue);
      expect(track.sourceProviderId, equals('local'));
      expect(track.localPath, equals(dummyFile.path));
    });

    test('LocalLibraryProvider.parseFile handles plain filename without artist separator', () {
      final dummyFile = File(p.join(tempDir.path, 'Bohemian Rhapsody.mp3'));
      dummyFile.writeAsStringSync('dummy audio content');

      final track = LocalLibraryProvider.parseFile(dummyFile);
      expect(track.artistName, equals('Unknown Artist'));
      expect(track.title, equals('Bohemian Rhapsody'));
      expect(track.codec, equals('MP3'));
      expect(track.isLossless, isFalse);
      expect(track.sourceProviderId, equals('local'));
    });

    test('FileOpenService sets initial path from CLI arguments', () async {
      final dummyFile = File(p.join(tempDir.path, 'track.wav'));
      dummyFile.writeAsStringSync('dummy wav');

      final service = FileOpenService();
      service.setInitialPathFromArgs(['--flag', '"${dummyFile.path}"']);
      service.attach(controller);

      // Allow async _playFilePath to complete
      await Future.delayed(const Duration(milliseconds: 100));

      expect(controller.currentTrack?.localPath, equals(dummyFile.path));
    });

    test('FileOpenService handles onFileOpen method channel callback', () async {
      final dummyFile = File(p.join(tempDir.path, 'Stairway to Heaven.opus'));
      dummyFile.writeAsStringSync('dummy opus');

      final service = FileOpenService();
      service.attach(controller);

      // Simulate invocation from Android MainActivity via defaultBinaryMessenger
      final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final byteData = const StandardMethodCodec().encodeMethodCall(
        MethodCall('onFileOpen', {
          'path': dummyFile.path,
          'name': 'Stairway to Heaven.opus',
        }),
      );

      await messenger.handlePlatformMessage(
        'com.argonmusic.app/file_open',
        byteData,
        (data) {},
      );

      // Allow async _playFilePath to complete
      await Future.delayed(const Duration(milliseconds: 100));

      expect(controller.currentTrack?.localPath, equals(dummyFile.path));
    });
  });
}
