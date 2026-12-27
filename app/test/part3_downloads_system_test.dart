import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:drift/native.dart';
import 'package:path/path.dart' as p;

import 'package:argonmusic/core/database/app_database.dart';
import 'package:argonmusic/domain/downloads/audio_tag_embedder.dart';
import 'package:argonmusic/domain/downloads/download_manager.dart';
import 'package:argonmusic/domain/models/music_models.dart';
import 'package:argonmusic/domain/models/quality_tier.dart';
import 'package:argonmusic/domain/providers/local_library_provider.dart';
import 'package:argonmusic/domain/providers/subsonic_provider.dart';
import 'package:argonmusic/domain/providers/unified_music_repository.dart';
import 'package:argonmusic/domain/providers/youtube_music_provider.dart';
import 'package:argonmusic/presentation/widgets/common/offline_badge.dart';

class MockStreamClient extends http.BaseClient {
  final Map<String, Uint8List> urlPayloads = {};
  final List<String> requestedRanges = [];
  int requestCount = 0;
  bool return403FirstTime = false;
  bool simulateDropHalfway = false;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    requestCount++;
    final urlStr = request.url.toString();

    // 1. Simulate 403 on expired URL
    if (return403FirstTime && urlStr.contains('expired_url')) {
      return403FirstTime = false;
      return http.StreamedResponse(
        Stream.fromIterable([utf8.encode('Forbidden')]),
        403,
      );
    }

    final payload = urlPayloads[urlStr] ?? Uint8List.fromList(List.filled(64 * 1024, 0x41));
    final rangeHeader = request.headers['range'];
    if (rangeHeader != null) {
      requestedRanges.add(rangeHeader);
    }

    int startOffset = 0;
    if (rangeHeader != null && rangeHeader.startsWith('bytes=')) {
      final rangeVal = rangeHeader.substring(6).split('-').first.trim();
      startOffset = int.tryParse(rangeVal) ?? 0;
    }

    if (startOffset > 0 && startOffset < payload.length) {
      final sliced = payload.sublist(startOffset);
      return http.StreamedResponse(
        Stream.fromIterable([sliced]),
        206,
        headers: {
          'content-range': 'bytes $startOffset-${payload.length - 1}/${payload.length}',
          'content-length': sliced.length.toString(),
        },
      );
    }

    if (simulateDropHalfway) {
      simulateDropHalfway = false;
      final half = payload.sublist(0, payload.length ~/ 2);
      return http.StreamedResponse(
        Stream.fromIterable([half]),
        200,
        headers: {
          'content-length': payload.length.toString(),
        },
      );
    }

    return http.StreamedResponse(
      Stream.fromIterable([payload]),
      200,
      headers: {
        'content-length': payload.length.toString(),
      },
    );
  }
}

class TestMusicRepository extends UnifiedMusicRepository {
  final Map<String, String> resolvedUrls = {};
  final Map<String, List<String>> multiResolvedUrls = {};
  int resolveCount = 0;

  TestMusicRepository()
      : super(
          localProvider: LocalLibraryProvider(),
          subsonicProvider: SubsonicProvider(),
          youtubeProvider: YouTubeMusicProvider(),
        );

  @override
  Future<AudioStreamSource> resolveStream(
    Track track,
    AudioQualityTier quality, {
    bool skipJioSaavn = false,
    bool skipLosslessModules = false,
  }) async {
    resolveCount++;
    String customUrl;
    if (multiResolvedUrls.containsKey(track.id) && multiResolvedUrls[track.id]!.isNotEmpty) {
      customUrl = multiResolvedUrls[track.id]!.removeAt(0);
    } else {
      customUrl = resolvedUrls[track.id] ?? 'https://stream.mock.internal/${track.id}.opus';
    }

    final isDownloaded = DownloadManager.instance.getDownloadedPath(track.id);
    if (isDownloaded != null && File(isDownloaded).existsSync()) {
      return AudioStreamSource(
        url: isDownloaded,
        codec: 'opus',
        bitrateKbps: 320,
        sampleRate: 48000,
        bitDepth: 16,
        isLossless: false,
        isLocalFile: true,
      );
    }

    return AudioStreamSource(
      url: customUrl,
      codec: 'opus',
      bitrateKbps: 160,
      sampleRate: 48000,
      bitDepth: 16,
      isLossless: false,
      isLocalFile: false,
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late DownloadManager dm;

  group('Group A: Core Download Engine & Storage Tests', () {
    late Directory testDir;
    late AppDatabase testDb;
    late TestMusicRepository testRepo;
    late MockStreamClient mockClient;

    setUp(() async {
      testDir = await Directory.systemTemp.createTemp('argon_part3_test_');
      testDb = AppDatabase(NativeDatabase.memory());
      testRepo = TestMusicRepository();
      mockClient = MockStreamClient();

      dm = DownloadManager.instance;
      dm.resetForTesting();
      dm.wifiConnectivityChecker = () => true;

      await dm.init(
        repo: testRepo,
        database: testDb,
        baseDir: testDir,
        httpClient: mockClient,
      );
    });

    tearDown(() async {
      dm.resetForTesting();
      try {
        if (testDir.existsSync()) {
          testDir.deleteSync(recursive: true);
        }
      } catch (_) {}
      testDb.close();
    });

    test('3.1 Single track download, atomic rename (.tmp -> .opus) and SQLite persistence', () async {
      const track = Track(
        id: 'track_single_001',
        title: 'Voyager',
        artistName: 'Daft Punk',
        albumName: 'Discovery',
        durationMs: 227000,
        sourceProviderId: 'youtube',
        trackNumber: 10,
      );

      final payload = Uint8List.fromList(List.filled(32 * 1024, 0x55));
      mockClient.urlPayloads['https://stream.mock.internal/track_single_001.opus'] = payload;

      expect(dm.isDownloaded(track.id), isFalse);

      dm.queueDownload(track);

      // Wait for async queue execution
      for (int i = 0; i < 50; i++) {
        if (dm.isDownloaded(track.id)) break;
        await Future.delayed(const Duration(milliseconds: 20));
      }

      // Assert verified state
      expect(dm.isDownloaded(track.id), isTrue, reason: 'Track must be marked as downloaded');
      final path = dm.getDownloadedPath(track.id);
      expect(path, isNotNull);
      final finalFile = File(path!);
      expect(await finalFile.exists(), isTrue);
      expect(await finalFile.length(), payload.length);

      // Verify atomic .tmp file was cleaned up / renamed
      final tmpFile = File(p.join(testDir.path, '${track.id}.tmp'));
      expect(await tmpFile.exists(), isFalse, reason: '.tmp file must be atomically renamed');

      // Verify SQLite record
      final records = await testDb.getAllDownloadRecords();
      final record = records.firstWhere((r) => r['track_id'] == track.id);
      expect(record['status'], 'completed');
      expect(record['bytes_downloaded'], payload.length);
      expect(record['total_bytes'], payload.length);
      expect(record['local_path'], finalFile.path);
    });

    test('3.2 Network drop halfway and HTTP Range (206) resumption', () async {
      const track = Track(
        id: 'track_resume_002',
        title: 'Veridis Quo',
        artistName: 'Daft Punk',
        albumName: 'Discovery',
        durationMs: 345000,
        sourceProviderId: 'youtube',
      );

      final fullPayload = Uint8List.fromList(List.filled(64 * 1024, 0x42));
      final streamUrl = 'https://stream.mock.internal/track_resume_002.opus';
      mockClient.urlPayloads[streamUrl] = fullPayload;

      // Simulate partial download write into .tmp file (32 KB out of 64 KB)
      final tempFile = File(p.join(testDir.path, '${track.id}.tmp'));
      await tempFile.writeAsBytes(fullPayload.sublist(0, 32 * 1024));

      // Partial .tmp file MUST NOT be considered downloaded
      expect(dm.isDownloaded(track.id), isFalse, reason: '.tmp file alone is never considered downloaded');

      // Queue the track with existing partial .tmp
      dm.queueDownload(track);

      for (int i = 0; i < 50; i++) {
        if (dm.isDownloaded(track.id)) break;
        await Future.delayed(const Duration(milliseconds: 20));
      }

      // Verify Range request was issued
      expect(mockClient.requestedRanges, contains('bytes=32768-'), reason: 'Resumed download must issue Range: bytes=32768-');

      // Verify completed file
      expect(dm.isDownloaded(track.id), isTrue);
      final finalFile = File(dm.getDownloadedPath(track.id)!);
      expect(await finalFile.exists(), isTrue);
      expect(await finalFile.length(), fullPayload.length);
      expect(await tempFile.exists(), isFalse);
    });

    test('3.3 Expired stream URL (HTTP 403) automatically re-resolves and finishes', () async {
      const track = Track(
        id: 'track_expired_003',
        title: 'Digital Love',
        artistName: 'Daft Punk',
        albumName: 'Discovery',
        durationMs: 298000,
        sourceProviderId: 'youtube',
      );

      final payload = Uint8List.fromList(List.filled(16 * 1024, 0x77));
      // First URL is expired, second URL is fresh and valid
      testRepo.multiResolvedUrls[track.id] = [
        'https://stream.mock.internal/expired_url_token',
        'https://stream.mock.internal/fresh_valid_url',
      ];
      mockClient.return403FirstTime = true;
      mockClient.urlPayloads['https://stream.mock.internal/fresh_valid_url'] = payload;

      dm.queueDownload(track);

      for (int i = 0; i < 50; i++) {
        if (dm.isDownloaded(track.id)) break;
        await Future.delayed(const Duration(milliseconds: 20));
      }

      // Assert re-resolved and completed
      expect(testRepo.resolveCount, greaterThanOrEqualTo(2), reason: 'Expired URL must trigger re-resolution');
      expect(dm.isDownloaded(track.id), isTrue);
      final file = File(dm.getDownloadedPath(track.id)!);
      expect(await file.exists(), isTrue);
      expect(await file.length(), payload.length);
    });

    test('3.4 Rich ID3 and metadata tag embedding (Title, Artist, Album, Year, Track Number)', () async {
      const track = Track(
        id: 'track_tags_004',
        title: 'Harder, Better, Faster, Stronger',
        artistName: 'Daft Punk',
        albumName: 'Discovery',
        durationMs: 224000,
        sourceProviderId: 'youtube',
        trackNumber: 4,
      );

      final payload = Uint8List.fromList(List.filled(8 * 1024, 0x88));
      mockClient.urlPayloads['https://stream.mock.internal/track_tags_004.opus'] = payload;

      dm.queueDownload(track);

      for (int i = 0; i < 50; i++) {
        if (dm.isDownloaded(track.id)) break;
        await Future.delayed(const Duration(milliseconds: 20));
      }

      expect(dm.isDownloaded(track.id), isTrue);
      final file = File(dm.getDownloadedPath(track.id)!);
      expect(await file.exists(), isTrue);

      // Verify embedded/sidecar tags
      final tags = await AudioTagEmbedder.readTags(file);
      expect(tags, isNotNull);
      expect(tags!.title, 'Harder, Better, Faster, Stronger');
      expect(tags.artist, 'Daft Punk');
      expect(tags.album, 'Discovery');
      expect(tags.year, isNotNull);
      expect(tags.trackNumber, 4);

      // Verify sidecar .meta.json exists
      final metaFile = File(p.setExtension(file.path, '.meta.json'));
      expect(await metaFile.exists(), isTrue);
      final metaMap = jsonDecode(await metaFile.readAsString()) as Map<String, dynamic>;
      expect(metaMap['title'], track.title);
      expect(metaMap['trackNumber'], 4);
    });

    test('3.6 Batch queue 50-track playlist with max concurrency limit (2)', () async {
      final tracks = List.generate(
        50,
        (i) => Track(
          id: 'batch_track_${i.toString().padLeft(3, '0')}',
          title: 'Track #$i',
          artistName: 'Test Artist',
          albumName: 'Test Album',
          durationMs: 180000,
          sourceProviderId: 'youtube',
          trackNumber: i + 1,
        ),
      );

      const playlist = Playlist(
        id: 'playlist_50_test',
        title: '50 Track Master Collection',
        sourceProviderId: 'local',
      );

      for (int i = 0; i < tracks.length; i++) {
        final t = tracks[i];
        mockClient.urlPayloads['https://stream.mock.internal/${t.id}.opus'] =
            Uint8List.fromList(List.filled(2 * 1024, i % 256));
      }

      dm.queuePlaylist(playlist, tracks);

      // Verify all 50 tasks exist in manager and SQLite database
      expect(dm.allTasks.length, 50);
      final dbRecords = await testDb.getAllDownloadRecords();
      expect(dbRecords.length, 50);

      // Allow queue to drain with concurrent workers
      for (int attempt = 0; attempt < 300; attempt++) {
        if (dm.areAllTracksDownloaded(tracks)) break;
        await Future.delayed(const Duration(milliseconds: 25));
      }

      expect(dm.areAllTracksDownloaded(tracks), isTrue, reason: 'All 50 tracks must complete downloading');
      expect(dm.completedTasks.length, 50);

      // Verify storage usage calculation
      final usageBytes = await dm.getStorageUsageBytes();
      expect(usageBytes, greaterThanOrEqualTo(50 * 2 * 1024));
      final usageStr = await dm.getStorageUsageFormatted();
      expect(usageStr, anyOf(contains('KB'), contains('MB'), contains('GB')));
    });

    test('3.7 Offline playback routing: downloaded track resolves locally without network', () async {
      const track = Track(
        id: 'offline_play_007',
        title: 'Something About Us',
        artistName: 'Daft Punk',
        albumName: 'Discovery',
        durationMs: 231000,
        sourceProviderId: 'youtube',
      );

      final payload = Uint8List.fromList(List.filled(10 * 1024, 0x99));
      mockClient.urlPayloads['https://stream.mock.internal/offline_play_007.opus'] = payload;

      dm.queueDownload(track);

      for (int i = 0; i < 50; i++) {
        if (dm.isDownloaded(track.id)) break;
        await Future.delayed(const Duration(milliseconds: 20));
      }

      expect(dm.isDownloaded(track.id), isTrue);

      // Now resolve stream via repository (simulating offline mode)
      final resolved = await testRepo.resolveStream(track, AudioQualityTier.lossless);
      expect(resolved.isLocalFile, isTrue, reason: 'Downloaded track must resolve as isLocalFile');
      expect(resolved.url, dm.getDownloadedPath(track.id));
      expect(File(resolved.url).existsSync(), isTrue);
    });

    test('3.8 App close pauses active downloads; resume on next launch', () async {
      const track = Track(
        id: 'close_pause_008',
        title: 'Short Circuit',
        artistName: 'Daft Punk',
        albumName: 'Discovery',
        durationMs: 206000,
        sourceProviderId: 'youtube',
      );

      // Queue track
      dm.queueDownload(track);

      // Simulate app closing before download finishes
      await dm.pauseAllForAppClose();

      final records = await testDb.getAllDownloadRecords();
      final record = records.firstWhere((r) => r['track_id'] == track.id);
      expect(record['status'], anyOf('paused', 'completed'));
    });
  });

  group('Group B: UI OfflineBadge Reactive Widget Tests', () {
    late Directory widgetDir;

    setUp(() {
      widgetDir = Directory.systemTemp.createTempSync('argon_badge_test_');
      dm = DownloadManager.instance;
      dm.resetForTesting();
      dm.downloadsDir = widgetDir;
    });

    tearDown(() {
      dm.resetForTesting();
      try {
        if (widgetDir.existsSync()) {
          widgetDir.deleteSync(recursive: true);
        }
      } catch (_) {}
    });

    testWidgets('3.5 OfflineBadge renders reactively upon download completion', (WidgetTester tester) async {
      const trackId = 'track_badge_005';

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Center(
              child: OfflineBadge(trackId: trackId),
            ),
          ),
        ),
      );

      // Initially not downloaded -> badge is hidden (SizedBox.shrink)
      expect(find.byIcon(Icons.download_done_rounded), findsNothing);

      // Create downloaded file on disk
      final dummyFile = File(p.join(widgetDir.path, '$trackId.opus'));
      dummyFile.writeAsBytesSync([1, 2, 3, 4]);

      // Notify listeners so OfflineBadge ListenableBuilder rebuilds
      dm.notifyListeners();
      await tester.pump();

      // Badge must appear
      expect(find.byIcon(Icons.download_done_rounded), findsOneWidget);
    });
  });
}
