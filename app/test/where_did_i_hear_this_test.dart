import 'package:flutter_test/flutter_test.dart';
import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:argonmusic/core/database/app_database.dart';
import 'package:argonmusic/domain/history/where_did_i_hear_this_service.dart';
import 'package:argonmusic/domain/models/music_models.dart';

void main() {
  late AppDatabase db;
  late WhereDidIHearThisService service;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    service = WhereDidIHearThisService(database: db);
  });

  tearDown(() async {
    await db.close();
  });

  group('Where Did I Hear This? Clue History Engine Tests', () {
    test('1. Parses yesterday evening clue and matches correct time window', () async {
      final now = DateTime.now();
      final yesterday = now.subtract(const Duration(days: 1));

      // Insert event yesterday evening (7:30 PM)
      final yesterdayEvening = DateTime(yesterday.year, yesterday.month, yesterday.day, 19, 30);
      await db.into(db.listeningEvents).insert(
        ListeningEventsCompanion(
          trackId: const drift.Value('track_eve'),
          title: const drift.Value('Evening Serenade'),
          artistName: const drift.Value('Sunset Quartet'),
          albumName: const drift.Value('Dusk'),
          sourceProviderId: const drift.Value('saavn'),
          eventType: const drift.Value('complete'),
          dwellSeconds: const drift.Value(210),
          timestamp: drift.Value(yesterdayEvening),
        ),
      );

      // Insert event yesterday morning (8:00 AM)
      final yesterdayMorning = DateTime(yesterday.year, yesterday.month, yesterday.day, 8, 0);
      await db.into(db.listeningEvents).insert(
        ListeningEventsCompanion(
          trackId: const drift.Value('track_morn'),
          title: const drift.Value('Morning Coffee'),
          artistName: const drift.Value('Acoustic Sun'),
          albumName: const drift.Value('Dawn'),
          sourceProviderId: const drift.Value('saavn'),
          eventType: const drift.Value('complete'),
          dwellSeconds: const drift.Value(180),
          timestamp: drift.Value(yesterdayMorning),
        ),
      );

      final results = await service.searchWithClues(query: "That song I played yesterday evening");

      expect(results.length, equals(1));
      expect(results.first.event.trackId, equals('track_eve'));
      expect(results.first.clueMatchReason, contains('yesterday evening'));
    });

    test('2. Parses frequently listened to but not recently clue', () async {
      final now = DateTime.now();
      final twoWeeksAgo = now.subtract(const Duration(days: 14));

      // Insert frequent track (3 events, all 2 weeks ago)
      for (int i = 0; i < 3; i++) {
        await db.into(db.listeningEvents).insert(
          ListeningEventsCompanion(
            trackId: const drift.Value('track_old_fave'),
            title: const drift.Value('Past Obsession'),
            artistName: const drift.Value('Retro Band'),
            sourceProviderId: const drift.Value('saavn'),
            eventType: const drift.Value('complete'),
            dwellSeconds: const drift.Value(200),
            timestamp: drift.Value(twoWeeksAgo.add(Duration(hours: i))),
          ),
        );
      }

      // Insert recent track (1 event, 1 hour ago)
      await db.into(db.listeningEvents).insert(
        ListeningEventsCompanion(
          trackId: const drift.Value('track_fresh'),
          title: const drift.Value('Brand New Track'),
          artistName: const drift.Value('Modern Band'),
          sourceProviderId: const drift.Value('saavn'),
          eventType: const drift.Value('complete'),
          dwellSeconds: const drift.Value(180),
          timestamp: drift.Value(now.subtract(const Duration(hours: 1))),
        ),
      );

      final results = await service.searchWithClues(
        query: "Songs I frequently listened to but haven't played recently",
      );

      expect(results.length, equals(1));
      expect(results.first.event.trackId, equals('track_old_fave'));
      expect(results.first.totalListenCount, equals(3));
    });

    test('3. Clusters contiguous listening events into distinct ListeningSessions', () async {
      final base = DateTime(2026, 11, 23, 14, 0);

      // Session 1: 3 tracks at 2:00 PM, 2:04 PM, 2:08 PM
      for (int i = 0; i < 3; i++) {
        await db.into(db.listeningEvents).insert(
          ListeningEventsCompanion(
            trackId: drift.Value('sess1_track_$i'),
            title: drift.Value('Track $i'),
            artistName: const drift.Value('Artist A'),
            sourceProviderId: const drift.Value('saavn'),
            eventType: const drift.Value('complete'),
            timestamp: drift.Value(base.add(Duration(minutes: i * 4))),
          ),
        );
      }

      // Session 2: 2 tracks at 8:00 PM, 8:05 PM (6 hours later)
      for (int i = 0; i < 2; i++) {
        await db.into(db.listeningEvents).insert(
          ListeningEventsCompanion(
            trackId: drift.Value('sess2_track_$i'),
            title: drift.Value('Night Track $i'),
            artistName: const drift.Value('Artist B'),
            sourceProviderId: const drift.Value('saavn'),
            eventType: const drift.Value('complete'),
            timestamp: drift.Value(base.add(Duration(hours: 6, minutes: i * 5))),
          ),
        );
      }

      final sessions = await service.getListeningSessions();

      expect(sessions.length, equals(2));
      expect(sessions[0].trackCount, equals(2)); // Most recent session first
      expect(sessions[1].trackCount, equals(3));
      expect(sessions[0].toTracks().first.title, equals('Night Track 0'));
    });

    test('4. Records and restores historical queue snapshots', () {
      final sampleTracks = [
        const Track(
          id: 'q1',
          title: 'Queue Song 1',
          artistName: 'Singer 1',
          albumName: 'Album 1',
          durationMs: 180000,
          sourceProviderId: 'saavn',
        ),
        const Track(
          id: 'q2',
          title: 'Queue Song 2',
          artistName: 'Singer 2',
          albumName: 'Album 2',
          durationMs: 200000,
          sourceProviderId: 'saavn',
        ),
      ];

      WhereDidIHearThisService.recordQueueSnapshot(
        contextTitle: 'Afternoon Playlist',
        tracks: sampleTracks,
      );

      final snapshots = service.getSavedQueueSnapshots();
      expect(snapshots.isNotEmpty, isTrue);
      expect(snapshots.first.contextTitle, equals('Afternoon Playlist'));
      expect(snapshots.first.trackCount, equals(2));
      expect(snapshots.first.tracks.first.title, equals('Queue Song 1'));
    });
  });
}
