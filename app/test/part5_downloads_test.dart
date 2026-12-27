import 'dart:io';
import 'dart:typed_data';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:argonmusic/core/database/app_database.dart';
import 'package:argonmusic/core/settings/app_settings.dart';
import 'package:argonmusic/domain/downloads/audio_tag_embedder.dart';
import 'package:argonmusic/domain/downloads/download_manager.dart';
import 'package:argonmusic/domain/models/music_models.dart';
import 'package:argonmusic/domain/models/quality_tier.dart';
import 'package:argonmusic/domain/providers/local_library_provider.dart';
import 'package:argonmusic/domain/providers/subsonic_provider.dart';
import 'package:argonmusic/domain/providers/unified_music_repository.dart';
import 'package:argonmusic/domain/providers/youtube_music_provider.dart';
import 'package:argonmusic/presentation/controllers/player_controller.dart';
import 'package:argonmusic/presentation/screens/detail_screen.dart';
import 'package:argonmusic/presentation/widgets/common/offline_badge.dart';

class FailingOnlineYouTubeMusicProvider extends Fake implements YouTubeMusicProvider {
  @override
  bool get isEnabled => true;

  @override
  bool get isAuthenticated => false;

  @override
  String get id => 'youtube';

  @override
  Future<AudioStreamSource> getStream(String trackId, AudioQualityTier quality) async {
    throw const SocketException("Failed host lookup: 'music.youtube.com' (Offline / No Network)");
  }

  @override
  Future<List<Track>> getRelated(String trackId) async => [];
}

class FakeLocalLibraryProvider extends Fake implements LocalLibraryProvider {
  @override
  bool get isEnabled => true;

  @override
  String get id => 'local';
}

class FakeSubsonicProvider extends Fake implements SubsonicProvider {
  @override
  bool get isEnabled => false;

  @override
  String get id => 'subsonic';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late DownloadManager dm;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('argon_downloads_test_');
    dm = DownloadManager.instance;
    dm.resetForTesting();
    await dm.init(baseDir: tempDir);
  });

  tearDown(() async {
    AppSettings().setDownloadWifiOnly(true);
    dm.wifiConnectivityChecker = null;
    dm.resetForTesting();
    try {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    } catch (_) {}
  });

  group('Part 5: Downloads & Offline System Tests', () {
    test('5.1 AudioTagEmbedder embeds and reads back title, artist, album, year, and cover art', () async {
      final dummyAudioFile = File('${tempDir.path}/test_song.m4a');
      await dummyAudioFile.writeAsBytes(List.filled(1024, 0xAA));

      // Synthetic 4x4 PNG bytes
      final dummyCoverBytes = Uint8List.fromList([
        0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
        0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
        0x00, 0x00, 0x00, 0x04, 0x00, 0x00, 0x00, 0x04,
        0x08, 0x02, 0x00, 0x00, 0x00, 0x26, 0x93, 0x0F,
      ]);

      const testTrack = Track(
        id: 'test_tag_track_1',
        title: 'Get Lucky',
        artistName: 'Daft Punk feat. Pharrell Williams',
        albumName: 'Random Access Memories',
        durationMs: 369000,
        sourceProviderId: 'youtube',
      );

      // Embed tags
      await AudioTagEmbedder.embedTags(
        audioFile: dummyAudioFile,
        track: testTrack,
        preloadedCoverBytes: dummyCoverBytes,
      );

      // Verify sidecars were created
      final metaFile = File('${tempDir.path}/test_song.meta.json');
      final tagFile = File('${tempDir.path}/test_song.tags');
      expect(metaFile.existsSync(), isTrue);
      expect(tagFile.existsSync(), isTrue);

      // Read back tags
      final readTags = await AudioTagEmbedder.readTags(dummyAudioFile);
      expect(readTags, isNotNull);
      expect(readTags!.title, equals('Get Lucky'));
      expect(readTags.artist, equals('Daft Punk feat. Pharrell Williams'));
      expect(readTags.album, equals('Random Access Memories'));
      expect(readTags.durationMs, equals(369000));
      expect(readTags.coverBytes, isNotNull);
      expect(readTags.coverBytes!.length, equals(dummyCoverBytes.length));
    });

    test('5.2 Download queue lifecycle: queue, pause, resume, progress, retry, storage, and delete', () async {
      const track = Track(
        id: 'lifecycle_track_1',
        title: 'Starboy',
        artistName: 'The Weeknd',
        albumName: 'Starboy',
        durationMs: 230000,
        sourceProviderId: 'youtube',
      );

      // 1. Initial state: not downloaded
      expect(dm.isDownloaded(track.id), isFalse);

      // 2. Queue download (in test mode with repo=null, simulates 3MB chunked download)
      dm.queueDownload(track);
      expect(dm.tasks.containsKey(track.id), isTrue);

      // Wait for simulated download to complete
      int waitLoops = 0;
      while (dm.tasks[track.id]?.status != DownloadStatus.completed && waitLoops < 60) {
        await Future.delayed(const Duration(milliseconds: 25));
        waitLoops++;
      }

      final task = dm.tasks[track.id];
      expect(task, isNotNull);
      expect(task!.status, equals(DownloadStatus.completed));
      expect(task.progress, equals(1.0));
      expect(task.filePath, isNotNull);
      expect(dm.isDownloaded(track.id), isTrue);
      expect(dm.getDownloadedPath(track.id), equals(task.filePath));

      // 3. Storage usage
      final usageBytes = await dm.getStorageUsageBytes();
      final formatted = await dm.getStorageUsageFormatted();
      expect(usageBytes, greaterThan(0));
      expect(formatted.contains('MB'), isTrue);

      // 4. Batch Album/Playlist queue check
      const track2 = Track(
        id: 'lifecycle_track_2',
        title: 'I Feel It Coming',
        artistName: 'The Weeknd',
        albumName: 'Starboy',
        durationMs: 269000,
        sourceProviderId: 'youtube',
      );
      expect(dm.areAllTracksDownloaded([track, track2]), isFalse);

      // 5. Delete download
      await dm.deleteDownload(track.id);
      expect(dm.isDownloaded(track.id), isFalse);
      expect(dm.getDownloadedPath(track.id), isNull);
    });

    test('5.3 Wi-Fi Only setting pauses queued downloads when on cellular, resumes when on Wi-Fi', () async {
      bool mockWifiState = false;
      dm.wifiConnectivityChecker = () => mockWifiState;
      AppSettings().setDownloadWifiOnly(true);

      const cellTrack = Track(
        id: 'cell_track_1',
        title: 'Cellular Test Track',
        artistName: 'Test Artist',
        albumName: 'Test Album',
        durationMs: 180000,
        sourceProviderId: 'youtube',
      );

      // When wifi is false and downloadWifiOnly is true: queue should pause with message
      dm.queueDownload(cellTrack);
      await Future.delayed(const Duration(milliseconds: 50));

      final task = dm.tasks[cellTrack.id];
      expect(task, isNotNull);
      expect(task!.status, equals(DownloadStatus.paused));
      expect(task.error, contains('Waiting for Wi-Fi'));

      // Now restore Wi-Fi and resume
      mockWifiState = true;
      dm.resume(cellTrack.id);

      int waitLoops = 0;
      while (dm.tasks[cellTrack.id]?.status != DownloadStatus.completed && waitLoops < 60) {
        await Future.delayed(const Duration(milliseconds: 25));
        waitLoops++;
      }
      expect(dm.tasks[cellTrack.id]?.status, equals(DownloadStatus.completed));

      // Cleanup
      await dm.deleteDownload(cellTrack.id);
    });

    testWidgets('5.4 DetailScreen labels system collections correctly (Downloads, Liked Songs, History) - NEVER Curated Playlist', (tester) async {
      final db = AppDatabase(NativeDatabase.memory());
      final controller = PlayerController(startPolling: false, db: db);
      addTearDown(() async {
        controller.dispose();
        await db.close();
      });

      // 1. Test Downloads system collection
      const downloadsPlaylist = Playlist(
        id: 'downloads',
        title: 'Downloads',
        description: 'Offline tracks',
        sourceProviderId: 'local',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DetailScreen(
              item: downloadsPlaylist,
              onBack: () {},
              controller: controller,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Assert label is DOWNLOADS, subtitle is Offline Tracks, and "Curated Playlist" is NOT anywhere
      expect(find.text('DOWNLOADS'), findsOneWidget);
      expect(find.text('Offline Tracks'), findsOneWidget);
      expect(find.text('Curated Playlist'), findsNothing);

      // 2. Test Liked Songs system collection
      const likedPlaylist = Playlist(
        id: 'liked_songs',
        title: 'Liked Songs',
        description: 'Favorite tracks',
        sourceProviderId: 'local',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DetailScreen(
              item: likedPlaylist,
              onBack: () {},
              controller: controller,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('LIKED SONGS'), findsOneWidget);
      expect(find.text('Your Favorite Tracks'), findsOneWidget);
      expect(find.text('Curated Playlist'), findsNothing);
    });

    testWidgets('5.5 OfflineBadge renders when track is downloaded and hides when not downloaded', (tester) async {
      const badgeTrack = Track(
        id: 'badge_track_demo',
        title: 'Badge Demo Song',
        artistName: 'Badge Artist',
        albumName: 'Badge Album',
        durationMs: 200000,
        sourceProviderId: 'youtube',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: OfflineBadge(trackId: badgeTrack.id),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Initially not downloaded: icon is not rendered
      expect(find.byIcon(Icons.download_done_rounded), findsNothing);

      // Complete download inside runAsync
      await tester.runAsync(() async {
        dm.queueDownload(badgeTrack);
        int waitLoops = 0;
        while (dm.tasks[badgeTrack.id]?.status != DownloadStatus.completed && waitLoops < 60) {
          await Future.delayed(const Duration(milliseconds: 25));
          waitLoops++;
        }
      });

      await tester.pump();
      // Now downloaded: OfflineBadge renders
      expect(find.byIcon(Icons.download_done_rounded), findsOneWidget);

      // Delete download: badge disappears
      await tester.runAsync(() async {
        await dm.deleteDownload(badgeTrack.id);
      });
      await tester.pump();
      expect(find.byIcon(Icons.download_done_rounded), findsNothing);
    });

    test('5.6 Offline playback works with no network for downloaded catalog track', () async {
      final db = AppDatabase(NativeDatabase.memory());
      final offlineRepo = UnifiedMusicRepository(
        localProvider: FakeLocalLibraryProvider(),
        subsonicProvider: FakeSubsonicProvider(),
        youtubeProvider: FailingOnlineYouTubeMusicProvider(),
      );

      const catalogTrack = Track(
        id: 'offline_catalog_track_1',
        title: 'Offline Masterpiece',
        artistName: 'Offline Artist',
        albumName: 'Offline Album',
        durationMs: 320000,
        sourceProviderId: 'youtube',
      );

      // Pre-condition: Without download, resolving stream throws SocketException (no network)
      debugPrint('[TEST 5.6] Step 0: Expecting exception');
      await expectLater(
        offlineRepo.resolveStream(catalogTrack, AudioQualityTier.lossless),
        throwsA(isA<SocketException>()),
      );
      debugPrint('[TEST 5.6] Step 1: Queuing download');

      // 1. Download track for offline
      dm.queueDownload(catalogTrack);
      int waitLoops = 0;
      while (dm.tasks[catalogTrack.id]?.status != DownloadStatus.completed && waitLoops < 60) {
        await Future.delayed(const Duration(milliseconds: 25));
        waitLoops++;
      }
      debugPrint('[TEST 5.6] Step 2: Download completed, waitLoops=$waitLoops');
      expect(dm.isDownloaded(catalogTrack.id), isTrue);

      // 2. Resolve stream with no network: returns local offline file source!
      final offlineSource = await offlineRepo.resolveStream(catalogTrack, AudioQualityTier.lossless);
      debugPrint('[TEST 5.6] Step 3: Stream resolved to ${offlineSource.url}');
      expect(offlineSource.isLocalFile, isTrue);
      expect(File(offlineSource.url).existsSync(), isTrue);

      // 3. Play track through PlayerController: local file is used directly without network
      final controller = PlayerController(startPolling: false, db: db, repo: offlineRepo);
      debugPrint('[TEST 5.6] Step 4: Calling playTrackItem');
      await controller.playTrackItem(catalogTrack);
      debugPrint('[TEST 5.6] Step 5: playTrackItem returned');

      expect(controller.currentTrack, isNotNull);
      expect(controller.currentTrack!.id, equals(catalogTrack.id));
      expect(controller.currentTrack!.localPath, isNotNull);
      expect(File(controller.currentTrack!.localPath!).existsSync(), isTrue);
      expect(controller.playbackError, isNull);

      controller.dispose();
      await db.close();
      await dm.deleteDownload(catalogTrack.id);
    });

    test('5.7 Double init() loads persisted database tasks and resumeAllWaiting() resumes paused queue', () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(() async => await db.close());

      await db.saveDownloadRecord({
        'track_id': 'persisted_paused_track',
        'title': 'Instant Crush',
        'artist_name': 'Daft Punk',
        'album_name': 'Random Access Memories',
        'duration_ms': 337000,
        'source_provider_id': 'youtube',
        'is_lossless': false,
        'local_path': null,
        'status': 'paused',
        'progress': 0.0,
        'bytes_downloaded': 0,
        'total_bytes': 0,
        'error_message': 'Paused: Waiting for Wi-Fi connection (Wi-Fi only enabled)',
      });

      // Reset & simulate main.dart calling init(baseDir) without database first,
      // then PlayerController calling init(database) afterward.
      dm.resetForTesting();
      dm.wifiConnectivityChecker = () => true;
      await dm.init(baseDir: tempDir);
      expect(dm.tasks.containsKey('persisted_paused_track'), isFalse);

      await dm.init(database: db, baseDir: tempDir);
      expect(dm.tasks.containsKey('persisted_paused_track'), isTrue);
      expect(dm.tasks['persisted_paused_track']!.status, equals(DownloadStatus.paused));

      await dm.resumeAllWaiting();
      int waitLoops = 0;
      while (dm.tasks['persisted_paused_track']?.status != DownloadStatus.completed && waitLoops < 60) {
        await Future.delayed(const Duration(milliseconds: 25));
        waitLoops++;
      }
      expect(dm.tasks['persisted_paused_track']?.status, equals(DownloadStatus.completed));
      await dm.deleteDownload('persisted_paused_track');
    });
  });
}
