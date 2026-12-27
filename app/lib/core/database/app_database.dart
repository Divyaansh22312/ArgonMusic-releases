import 'dart:io';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import '../../domain/analytics/music_age_calculator.dart';

part 'app_database.g.dart';

class LocalPlaylists extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get description => text().nullable()();
  IntColumn get colorValue => integer().withDefault(const Constant(0xFF00F5D4))();
  IntColumn get iconCode => integer().withDefault(const Constant(0xe415))(); // Icons.music_note
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}

class LocalPlaylistTracks extends Table {
  TextColumn get id => text()();
  TextColumn get playlistId => text()();
  TextColumn get trackId => text()();
  TextColumn get trackTitle => text()();
  TextColumn get artistName => text()();
  TextColumn get albumName => text()();
  IntColumn get durationMs => integer()();
  TextColumn get coverUrl => text().nullable()();
  TextColumn get sourceProviderId => text()();
  BoolColumn get isLossless => boolean().withDefault(const Constant(false))();
  TextColumn get localPath => text().nullable()();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  DateTimeColumn get addedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}

class LocalLikedTracks extends Table {
  TextColumn get trackId => text()();
  TextColumn get title => text()();
  TextColumn get artistName => text()();
  TextColumn get albumName => text()();
  IntColumn get durationMs => integer()();
  TextColumn get coverUrl => text().nullable()();
  TextColumn get sourceProviderId => text()();
  BoolColumn get isLossless => boolean().withDefault(const Constant(false))();
  TextColumn get localPath => text().nullable()();
  DateTimeColumn get likedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {trackId};
}

class ListeningEvents extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get trackId => text()();
  TextColumn get title => text()();
  TextColumn get artistName => text()();
  TextColumn get albumName => text().nullable()();
  TextColumn get coverUrl => text().nullable()();
  IntColumn get durationMs => integer().withDefault(const Constant(0))();
  TextColumn get sourceProviderId => text()();
  TextColumn get eventType => text()(); // 'start', 'complete', 'skip', 'dwell'
  RealColumn get playbackFraction => real().withDefault(const Constant(0.0))();
  IntColumn get dwellSeconds => integer().withDefault(const Constant(0))();
  DateTimeColumn get timestamp => dateTime().withDefault(currentDateAndTime)();
  TextColumn get context => text().nullable()(); // 'home', 'radio', 'search', etc.
}

class DislikedItems extends Table {
  TextColumn get id => text()(); // 'track:$trackId' or 'artist:$artistName'
  TextColumn get itemType => text()(); // 'track' or 'artist'
  TextColumn get targetId => text()();
  TextColumn get title => text().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}

class UserTasteSeeds extends Table {
  TextColumn get id => text()(); // 'genre:electronic' or 'artist:daft_punk'
  TextColumn get seedType => text()(); // 'genre' or 'artist'
  TextColumn get seedValue => text()();
  RealColumn get weight => real().withDefault(const Constant(1.0))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}

class FollowedArtists extends Table {
  TextColumn get artistName => text()();
  TextColumn get artistId => text().nullable()(); // optional provider-specific ID
  TextColumn get avatarUrl => text().nullable()();
  DateTimeColumn get followedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {artistName};
}

@DriftDatabase(tables: [
  LocalPlaylists,
  LocalPlaylistTracks,
  LocalLikedTracks,
  ListeningEvents,
  DislikedItems,
  UserTasteSeeds,
  FollowedArtists,
])
class AppDatabase extends _$AppDatabase {
  static AppDatabase? _sharedInstance;

  /// Global singleton instance ensuring a single connection and statement cache.
  static AppDatabase get instance => _sharedInstance ??= AppDatabase();

  AppDatabase([QueryExecutor? e]) : super(e ?? _openConnection());

  @override
  int get schemaVersion => 3;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) async {
          await m.createAll();
        },
        onUpgrade: (m, from, to) async {
          if (from < 2) {
            await m.createTable(listeningEvents);
            await m.createTable(dislikedItems);
            await m.createTable(userTasteSeeds);
          }
          if (from < 3) {
            try {
              await m.addColumn(listeningEvents, listeningEvents.coverUrl);
              await m.addColumn(listeningEvents, listeningEvents.durationMs);
            } catch (_) {}
          }
        },
        beforeOpen: (details) async {
          try {
            await customStatement('PRAGMA journal_mode=WAL;');
            await customStatement('PRAGMA synchronous=NORMAL;');
            await customStatement('PRAGMA cache_size=-64000;');
            await customStatement('PRAGMA temp_store=MEMORY;');
            await customStatement('CREATE INDEX IF NOT EXISTS idx_playlist_tracks ON local_playlist_tracks(playlist_id, sort_order);');
            await customStatement('CREATE INDEX IF NOT EXISTS idx_liked_tracks_date ON local_liked_tracks(liked_at DESC);');
            await customStatement('CREATE INDEX IF NOT EXISTS idx_listening_events_date ON listening_events(timestamp DESC);');
            await customStatement('''
              CREATE TABLE IF NOT EXISTS music_diary_entries (
                id TEXT PRIMARY KEY,
                track_id TEXT NOT NULL,
                track_title TEXT NOT NULL,
                artist_name TEXT NOT NULL,
                cover_url TEXT,
                note TEXT NOT NULL,
                mood TEXT NOT NULL,
                created_at INTEGER NOT NULL
              );
            ''');
            await customStatement('''
              CREATE TABLE IF NOT EXISTS user_achievements (
                achievement_id TEXT PRIMARY KEY,
                unlocked_at INTEGER NOT NULL,
                progress INTEGER NOT NULL DEFAULT 0
              );
            ''');
            await customStatement('''
              CREATE TABLE IF NOT EXISTS hum_fingerprints (
                track_id TEXT PRIMARY KEY,
                title TEXT NOT NULL,
                artist TEXT NOT NULL,
                contour_csv TEXT NOT NULL,
                updated_at INTEGER NOT NULL
              );
            ''');
            await customStatement('''
              CREATE TABLE IF NOT EXISTS genre_universe_cache (
                id TEXT PRIMARY KEY,
                payload_json TEXT NOT NULL,
                updated_at INTEGER NOT NULL
              );
            ''');
          } catch (e) {
            debugPrint('[AppDatabase] Note on database pragmas/indexes: $e');
          }
        },
      );

  static String? cachedDocumentsDirPath;

  /// Incremented whenever local playlists or their track memberships change so
  /// lightweight listeners (e.g., sidebar) refresh without holding a Drift stream timer.
  final ValueNotifier<int> playlistsRevision = ValueNotifier<int>(0);

  void _bumpPlaylistsRevision() {
    playlistsRevision.value++;
  }

  static LazyDatabase _openConnection() {
    return LazyDatabase(() async {
      String? dirPath = cachedDocumentsDirPath;
      if (dirPath == null || dirPath.isEmpty) {
        try {
          final dbFolder = await getApplicationDocumentsDirectory();
          dirPath = dbFolder.path;
          cachedDocumentsDirPath = dirPath;
        } catch (e) {
          debugPrint('[AppDatabase] getApplicationDocumentsDirectory note: $e');
          if (Platform.isAndroid) {
            for (final candidate in [
              '/data/user/0/com.argonmusic.app/app_flutter',
              '/data/data/com.argonmusic.app/app_flutter',
              '/data/user/0/com.argonmusic.app/files',
              '/data/data/com.argonmusic.app/files',
            ]) {
              if (Directory(candidate).existsSync()) {
                dirPath = candidate;
                break;
              }
            }
          }
        }
      }
      dirPath ??= '.';
      final file = File(p.join(dirPath, 'argonmusic', 'argon_library.sqlite'));
      if (!file.parent.existsSync()) {
        file.parent.createSync(recursive: true);
      }
      return NativeDatabase.createInBackground(file);
    });
  }

  // Playlist operations
  Future<List<LocalPlaylist>> getAllPlaylists() => select(localPlaylists).get();
  Stream<List<LocalPlaylist>> watchAllPlaylists() => select(localPlaylists).watch();

  Future<int> createPlaylist({
    required String id,
    required String name,
    String? description,
    int? colorValue,
    int? iconCode,
  }) async {
    final rows = await into(localPlaylists).insert(
      LocalPlaylistsCompanion(
        id: Value(id),
        name: Value(name),
        description: Value(description),
        colorValue: colorValue != null ? Value(colorValue) : const Value.absent(),
        iconCode: iconCode != null ? Value(iconCode) : const Value.absent(),
      ),
      mode: InsertMode.insertOrReplace,
    );
    _bumpPlaylistsRevision();
    return rows;
  }

  Future<bool> renamePlaylist(String id, String newName) async {
    final count = await (update(localPlaylists)..where((tbl) => tbl.id.equals(id)))
        .write(LocalPlaylistsCompanion(name: Value(newName)));
    if (count > 0) _bumpPlaylistsRevision();
    return count > 0;
  }

  Future<int> deletePlaylist(String id) async {
    await (delete(localPlaylistTracks)..where((tbl) => tbl.playlistId.equals(id))).go();
    final rows = await (delete(localPlaylists)..where((tbl) => tbl.id.equals(id))).go();
    _bumpPlaylistsRevision();
    return rows;
  }

  // Playlist Tracks operations
  Future<List<LocalPlaylistTrack>> getTracksForPlaylist(String playlistId) {
    return (select(localPlaylistTracks)
          ..where((tbl) => tbl.playlistId.equals(playlistId))
          ..orderBy([(tbl) => OrderingTerm.asc(tbl.sortOrder)]))
        .get();
  }

  Future<int> addTrackToPlaylist(LocalPlaylistTracksCompanion track) async {
    final rows = await into(localPlaylistTracks).insert(track, mode: InsertMode.insertOrReplace);
    _bumpPlaylistsRevision();
    return rows;
  }

  Future<int> removeTrackFromPlaylist(String trackEntryId) async {
    final rows = await (delete(localPlaylistTracks)..where((tbl) => tbl.id.equals(trackEntryId))).go();
    _bumpPlaylistsRevision();
    return rows;
  }

  // Liked tracks operations
  Future<List<LocalLikedTrack>> getAllLikedTracks() =>
      (select(localLikedTracks)..orderBy([(tbl) => OrderingTerm.desc(tbl.likedAt)])).get();

  Stream<List<LocalLikedTrack>> watchAllLikedTracks() =>
      (select(localLikedTracks)..orderBy([(tbl) => OrderingTerm.desc(tbl.likedAt)])).watch();

  Future<bool> isTrackLiked(String trackId) async {
    final item = await (select(localLikedTracks)..where((tbl) => tbl.trackId.equals(trackId))).getSingleOrNull();
    return item != null;
  }

  Future<int> toggleLikeTrack(LocalLikedTracksCompanion track) async {
    final existing = await isTrackLiked(track.trackId.value);
    if (existing) {
      return (delete(localLikedTracks)..where((tbl) => tbl.trackId.equals(track.trackId.value))).go();
    } else {
      return into(localLikedTracks).insert(track, mode: InsertMode.insertOrReplace);
    }
  }

  // Listening Events & Signal operations
  Future<int> logListeningEvent({
    required String trackId,
    required String title,
    required String artistName,
    String? albumName,
    String? coverUrl,
    int durationMs = 0,
    required String sourceProviderId,
    required String eventType,
    double playbackFraction = 0.0,
    int dwellSeconds = 0,
    String? context,
  }) {
    return into(listeningEvents).insert(
      ListeningEventsCompanion(
        trackId: Value(trackId),
        title: Value(title),
        artistName: Value(artistName),
        albumName: Value(albumName),
        coverUrl: Value(coverUrl),
        durationMs: Value(durationMs),
        sourceProviderId: Value(sourceProviderId),
        eventType: Value(eventType),
        playbackFraction: Value(playbackFraction),
        dwellSeconds: Value(dwellSeconds),
        timestamp: Value(DateTime.now()),
        context: Value(context),
      ),
    );
  }

  Future<List<ListeningEvent>> getRecentListeningEvents({int limit = 50, bool deduplicate = false}) {
    if (deduplicate) {
      return getDeduplicatedListeningHistory(limit: limit);
    }
    return (select(listeningEvents)
          ..orderBy([
            (tbl) => OrderingTerm.desc(tbl.timestamp),
            (tbl) => OrderingTerm.desc(tbl.id),
          ])
          ..limit(limit))
        .get();
  }

  Future<List<ListeningEvent>> getAllListeningHistory() {
    return (select(listeningEvents)
          ..orderBy([
            (tbl) => OrderingTerm.desc(tbl.timestamp),
            (tbl) => OrderingTerm.desc(tbl.id),
          ]))
        .get();
  }

  /// Returns deduplicated listening history for user-facing UI screens
  /// (HistoryScreen, LibraryScreen, DetailScreen).
  /// Tracks played by the user appear once, newest first.
  Future<List<ListeningEvent>> getDeduplicatedListeningHistory({int limit = 100}) async {
    final allEvents = await (select(listeningEvents)
          ..orderBy([
            (tbl) => OrderingTerm.desc(tbl.timestamp),
            (tbl) => OrderingTerm.desc(tbl.id),
          ])
          ..limit(limit * 5))
        .get();

    final seenTrackKeys = <String>{};
    final List<ListeningEvent> results = [];

    for (final e in allEvents) {
      final key = e.trackId.isNotEmpty
          ? e.trackId
          : '${e.title.toLowerCase().trim()}|${e.artistName.toLowerCase().trim()}';
      if (seenTrackKeys.add(key)) {
        results.add(e);
        if (results.length >= limit) break;
      }
    }
    return results;
  }

  /// Forces a complete SQLite WAL checkpoint to flush all uncommitted pages to disk
  Future<void> checkpoint() async {
    try {
      await customStatement('PRAGMA wal_checkpoint(FULL);');
    } catch (e) {
      debugPrint('[AppDatabase] Checkpoint error: $e');
    }
  }

  /// Returns real listening events as deduplicated ListeningEvent items for "Previously listened".
  /// Real listens: any track played by the user (complete, dwell, start, or dwell >= 2s).
  /// Newest first; tracks played multiple times appear once at the top.
  Future<List<ListeningEvent>> getPreviouslyListenedEvents({int limit = 20}) async {
    final allEvents = await (select(listeningEvents)
          ..orderBy([
            (tbl) => OrderingTerm.desc(tbl.timestamp),
            (tbl) => OrderingTerm.desc(tbl.id),
          ])
          ..limit(100))
        .get();

    final seenTrackKeys = <String>{};
    final List<ListeningEvent> results = [];

    for (final e in allEvents) {
      final isShortTrack = e.durationMs > 0 && e.durationMs < 30000;
      final isRealListen = e.eventType == 'complete' ||
          e.dwellSeconds >= 30 ||
          (isShortTrack && (e.eventType == 'complete' || (e.durationMs > 0 && e.dwellSeconds >= (e.durationMs / 1000) * 0.5)));

      if (!isRealListen) continue;

      final key = '${e.title.toLowerCase().trim()}|${e.artistName.toLowerCase().trim()}';
      if (seenTrackKeys.add(key)) {
        results.add(e);
        if (results.length >= limit) break;
      }
    }
    return results;
  }

  /// Returns tracks ranked by how frequently and deeply the user plays them (for Daily Replay Mix).
  Future<List<ListeningEvent>> getMostPlayedTracks({int limit = 25}) async {
    final allEvents = await (select(listeningEvents)
          ..orderBy([
            (tbl) => OrderingTerm.desc(tbl.timestamp),
            (tbl) => OrderingTerm.desc(tbl.id),
          ])
          ..limit(800))
        .get();

    final Map<String, ({ListeningEvent latest, double score})> counts = {};
    for (final e in allEvents) {
      if (e.eventType == 'skip' && e.dwellSeconds < 12) continue;
      if (e.dwellSeconds < 5 && e.eventType != 'complete') continue;
      final key = '${e.title.toLowerCase().trim()}|${e.artistName.toLowerCase().trim()}';
      final weight = e.eventType == 'complete' ? 2.0 : 1.0 + (e.dwellSeconds / 180.0).clamp(0.0, 1.5);
      final prev = counts[key];
      if (prev == null) {
        counts[key] = (latest: e, score: weight);
      } else {
        counts[key] = (
          latest: prev.latest,
          score: prev.score + weight,
        );
      }
    }

    final ranked = counts.values.toList()
      ..sort((a, b) => b.score.compareTo(a.score));
    return ranked.take(limit).map((r) => r.latest).toList();
  }

  /// Removes all listening events for a specific trackId.
  Future<int> removeTrackFromHistory(String trackId) {
    return (delete(listeningEvents)..where((tbl) => tbl.trackId.equals(trackId))).go();
  }

  /// Clears all listening history events from SQLite.
  Future<int> clearListeningHistory() {
    return (delete(listeningEvents)).go();
  }

  /// Searches listening history by track title or artist name, deduplicated by track.
  Future<List<ListeningEvent>> searchListeningHistory(String query) async {
    final lower = '%${query.toLowerCase().trim()}%';
    final allEvents = await (select(listeningEvents)
          ..where((tbl) =>
              tbl.title.lower().like(lower) | tbl.artistName.lower().like(lower))
          ..orderBy([
            (tbl) => OrderingTerm.desc(tbl.timestamp),
            (tbl) => OrderingTerm.desc(tbl.id),
          ]))
        .get();

    final seenTrackKeys = <String>{};
    final List<ListeningEvent> results = [];
    for (final e in allEvents) {
      final key = e.trackId.isNotEmpty
          ? e.trackId
          : '${e.title.toLowerCase().trim()}|${e.artistName.toLowerCase().trim()}';
      if (seenTrackKeys.add(key)) {
        results.add(e);
      }
    }
    return results;
  }

  Future<Map<String, int>> getTopArtistsFromHistory({int limit = 10}) async {
    final events = await (select(listeningEvents)
          ..where((tbl) => tbl.eventType.isIn(const ['complete', 'dwell']))
          ..orderBy([
            (tbl) => OrderingTerm.desc(tbl.timestamp),
            (tbl) => OrderingTerm.desc(tbl.id),
          ])
          ..limit(200))
        .get();

    final counts = <String, int>{};
    for (final e in events) {
      counts[e.artistName] = (counts[e.artistName] ?? 0) + 1;
    }
    final sorted = counts.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    return Map.fromEntries(sorted.take(limit));
  }

  // Disliked / Blacklist operations ("Not Interested")
  Future<int> dislikeTrack(String trackId, {String? title}) {
    return into(dislikedItems).insert(
      DislikedItemsCompanion(
        id: Value('track:$trackId'),
        itemType: const Value('track'),
        targetId: Value(trackId),
        title: Value(title),
        createdAt: Value(DateTime.now()),
      ),
      mode: InsertMode.insertOrReplace,
    );
  }

  Future<int> dislikeArtist(String artistName) {
    return into(dislikedItems).insert(
      DislikedItemsCompanion(
        id: Value('artist:${artistName.toLowerCase().trim()}'),
        itemType: const Value('artist'),
        targetId: Value(artistName.toLowerCase().trim()),
        title: Value(artistName),
        createdAt: Value(DateTime.now()),
      ),
      mode: InsertMode.insertOrReplace,
    );
  }

  Future<int> removeDislike(String id) {
    return (delete(dislikedItems)..where((tbl) => tbl.id.equals(id))).go();
  }

  Future<bool> isTrackDisliked(String trackId) async {
    final item = await (select(dislikedItems)..where((tbl) => tbl.id.equals('track:$trackId'))).getSingleOrNull();
    return item != null;
  }

  Future<bool> isArtistDisliked(String artistName) async {
    final key = 'artist:${artistName.toLowerCase().trim()}';
    final item = await (select(dislikedItems)..where((tbl) => tbl.id.equals(key))).getSingleOrNull();
    return item != null;
  }

  Future<List<DislikedItem>> getAllDislikedItems() {
    return (select(dislikedItems)..orderBy([(tbl) => OrderingTerm.desc(tbl.createdAt)])).get();
  }

  // User Taste Seeds operations
  Future<int> addTasteSeed(String seedType, String seedValue, {double weight = 1.0}) {
    final id = '$seedType:${seedValue.toLowerCase().trim()}';
    return into(userTasteSeeds).insert(
      UserTasteSeedsCompanion(
        id: Value(id),
        seedType: Value(seedType),
        seedValue: Value(seedValue),
        weight: Value(weight),
        createdAt: Value(DateTime.now()),
      ),
      mode: InsertMode.insertOrReplace,
    );
  }

  Future<int> removeTasteSeed(String id) {
    return (delete(userTasteSeeds)..where((tbl) => tbl.id.equals(id))).go();
  }

  Future<List<UserTasteSeed>> getAllTasteSeeds() {
    return (select(userTasteSeeds)..orderBy([(tbl) => OrderingTerm.desc(tbl.weight)])).get();
  }

  // Followed Artists operations
  Future<List<FollowedArtist>> getAllFollowedArtists() {
    return (select(followedArtists)..orderBy([(tbl) => OrderingTerm.desc(tbl.followedAt)])).get();
  }

  Future<bool> isArtistFollowed(String artistName) async {
    final item = await (select(followedArtists)..where((tbl) => tbl.artistName.equals(artistName))).getSingleOrNull();
    return item != null;
  }

  Future<int> followArtist(String artistName, {String? artistId, String? avatarUrl}) {
    return into(followedArtists).insert(
      FollowedArtistsCompanion(
        artistName: Value(artistName),
        artistId: Value(artistId),
        avatarUrl: Value(avatarUrl),
        followedAt: Value(DateTime.now()),
      ),
      mode: InsertMode.insertOrReplace,
    );
  }

  Future<int> unfollowArtist(String artistName) {
    return (delete(followedArtists)..where((tbl) => tbl.artistName.equals(artistName))).go();
  }

  Future<int> toggleFollowArtist(String artistName, {String? artistId, String? avatarUrl}) async {
    final existing = await isArtistFollowed(artistName);
    if (existing) {
      return unfollowArtist(artistName);
    } else {
      return followArtist(artistName, artistId: artistId, avatarUrl: avatarUrl);
    }
  }

  /// True when an event represents an actual listen (never a 'start' marker or quick skip).
  static bool isCountablePlayEvent(ListeningEvent e) {
    if (e.eventType == 'start' || e.eventType == 'skip') return false;
    if (e.eventType == 'complete') return true;
    final minDwell = (e.durationMs > 0 && e.durationMs < 30000)
        ? ((e.durationMs / 1000) * 0.5).round().clamp(3, 15)
        : 15;
    return e.dwellSeconds >= minDwell || e.playbackFraction >= 0.50;
  }

  /// Actual active listening time in seconds for a logged event.
  static int effectiveDwellSeconds(ListeningEvent e) {
    if (e.eventType == 'start') return 0;
    if (e.dwellSeconds > 0) {
      if (e.durationMs > 0) {
        final maxReasonable = (e.durationMs / 1000).ceil() + 30;
        return e.dwellSeconds.clamp(0, maxReasonable);
      }
      return e.dwellSeconds;
    }
    if (e.eventType == 'complete' && e.durationMs > 0) {
      return (e.durationMs / 1000).round();
    }
    return 0;
  }

  /// Deduplicates back-to-back duplicate flush/complete logs emitted within seconds for one play.
  static List<ListeningEvent> deduplicateSessionEvents(List<ListeningEvent> eventsDesc) {
    final result = <ListeningEvent>[];
    final lastTimestampByKey = <String, DateTime>{};
    for (final e in eventsDesc) {
      if (e.eventType == 'start') continue;
      final key = e.trackId.isNotEmpty
          ? '${e.trackId}|${e.eventType == 'skip' ? 'skip' : 'play'}'
          : '${e.title.toLowerCase().trim()}|${e.artistName.toLowerCase().trim()}|${e.eventType == 'skip' ? 'skip' : 'play'}';
      final prevTs = lastTimestampByKey[key];
      if (prevTs != null && prevTs.difference(e.timestamp).abs().inSeconds <= 8) {
        continue;
      }
      lastTimestampByKey[key] = e.timestamp;
      result.add(e);
    }
    return result;
  }

  // Stage 6: Replay Statistics (enriched for Replay 26 & Library cards)
  Future<Map<String, dynamic>> getReplayStatistics({int? year}) async {
    final targetYear = year ?? DateTime.now().year;
    final rawEvents = await (select(listeningEvents)
          ..orderBy([
            (tbl) => OrderingTerm.desc(tbl.timestamp),
            (tbl) => OrderingTerm.desc(tbl.id),
          ]))
        .get();

    final events = deduplicateSessionEvents(rawEvents);
    final songStats = <String, Map<String, dynamic>>{};
    final artistStats = <String, Map<String, dynamic>>{};
    final albumStats = <String, Map<String, dynamic>>{};
    final dailySeconds = <String, int>{};
    final hourlyPlays = List<int>.filled(24, 0);
    final monthlySongStats = <int, Map<String, Map<String, dynamic>>>{};
    final genreWeights = <String, int>{};
    final collageCovers = <String>[];
    final seenCovers = <String>{};

    int totalPlays = 0;
    int totalDwellSec = 0;
    DateTime? earliestTs;

    for (final e in events) {
      if (year != null && e.timestamp.year != year) continue;
      final dwell = effectiveDwellSeconds(e);
      totalDwellSec += dwell;

      if (earliestTs == null || e.timestamp.isBefore(earliestTs)) {
        earliestTs = e.timestamp;
      }

      final dayKey =
          '${e.timestamp.month.toString().padLeft(2, '0')}-${e.timestamp.day.toString().padLeft(2, '0')}';
      dailySeconds[dayKey] = (dailySeconds[dayKey] ?? 0) + dwell;

      if (!isCountablePlayEvent(e)) {
        continue;
      }

      totalPlays++;
      final hour = e.timestamp.hour.clamp(0, 23);
      hourlyPlays[hour] = hourlyPlays[hour] + 1;

      final title = e.title.trim();
      final artist = e.artistName.trim();
      final album = (e.albumName ?? '').trim();
      final cover = (e.coverUrl ?? '').trim();
      if (cover.isNotEmpty && seenCovers.add(cover) && collageCovers.length < 16) {
        collageCovers.add(cover);
      }

      final songKey = '${title.toLowerCase()}|${artist.toLowerCase()}';
      final prevSong = songStats[songKey];
      songStats[songKey] = {
        'trackId': (prevSong?['trackId'] as String?)?.isNotEmpty == true
            ? prevSong!['trackId']
            : e.trackId,
        'title': title,
        'artist': artist,
        'albumName': album.isNotEmpty ? album : (prevSong?['albumName'] ?? ''),
        'coverUrl': cover.isNotEmpty ? cover : (prevSong?['coverUrl'] ?? ''),
        'durationMs': e.durationMs > 0 ? e.durationMs : (prevSong?['durationMs'] ?? 0),
        'count': ((prevSong?['count'] as int?) ?? 0) + 1,
        'dwellSec': ((prevSong?['dwellSec'] as int?) ?? 0) + dwell,
      };

      final monthMap = monthlySongStats.putIfAbsent(e.timestamp.month, () => {});
      final prevMSong = monthMap[songKey];
      monthMap[songKey] = {
        'trackId': (prevMSong?['trackId'] as String?)?.isNotEmpty == true
            ? prevMSong!['trackId']
            : e.trackId,
        'title': title,
        'artist': artist,
        'albumName': album.isNotEmpty ? album : (prevMSong?['albumName'] ?? ''),
        'coverUrl': cover.isNotEmpty ? cover : (prevMSong?['coverUrl'] ?? ''),
        'durationMs': e.durationMs > 0 ? e.durationMs : (prevMSong?['durationMs'] ?? 0),
        'count': ((prevMSong?['count'] as int?) ?? 0) + 1,
        'dwellSec': ((prevMSong?['dwellSec'] as int?) ?? 0) + dwell,
      };

      if (artist.isNotEmpty) {
        final primaryArtist = artist.split(RegExp(r',|&|\bfeat\.?\b|\bft\.?\b', caseSensitive: false)).first.trim();
        final canonicalArtist = primaryArtist.isNotEmpty ? primaryArtist : artist;
        final prevA = artistStats[canonicalArtist];
        artistStats[canonicalArtist] = {
          'name': canonicalArtist,
          'count': ((prevA?['count'] as int?) ?? 0) + 1,
          'dwellSec': ((prevA?['dwellSec'] as int?) ?? 0) + dwell,
          'coverUrl': ((prevA?['coverUrl'] as String?)?.isNotEmpty == true)
              ? prevA!['coverUrl']
              : cover,
          'topTrackId': ((prevA?['topTrackId'] as String?)?.isNotEmpty == true)
              ? prevA!['topTrackId']
              : e.trackId,
          'topTrackTitle': ((prevA?['topTrackTitle'] as String?)?.isNotEmpty == true)
              ? prevA!['topTrackTitle']
              : title,
        };
      }

      if (album.isNotEmpty && album.toLowerCase() != 'streaming') {
        final prevAlb = albumStats[album];
        albumStats[album] = {
          'name': album,
          'artist': ((prevAlb?['artist'] as String?)?.isNotEmpty == true)
              ? prevAlb!['artist']
              : artist,
          'coverUrl': ((prevAlb?['coverUrl'] as String?)?.isNotEmpty == true)
              ? prevAlb!['coverUrl']
              : cover,
          'count': ((prevAlb?['count'] as int?) ?? 0) + 1,
          'dwellSec': ((prevAlb?['dwellSec'] as int?) ?? 0) + dwell,
          'topTrackId': ((prevAlb?['topTrackId'] as String?)?.isNotEmpty == true)
              ? prevAlb!['topTrackId']
              : e.trackId,
          'topTrackTitle': ((prevAlb?['topTrackTitle'] as String?)?.isNotEmpty == true)
              ? prevAlb!['topTrackTitle']
              : title,
        };
      }

      for (final g in _inferGenresForEvent(title: title, artist: artist, album: album)) {
        genreWeights[g] = (genreWeights[g] ?? 0) + 1;
      }
    }

    int cmpDesc(Map<String, dynamic> a, Map<String, dynamic> b) {
      final cmp = (b['count'] as int).compareTo(a['count'] as int);
      if (cmp != 0) return cmp;
      return (b['dwellSec'] as int).compareTo(a['dwellSec'] as int);
    }

    final sortedSongs = songStats.values.toList()..sort(cmpDesc);
    final sortedArtists = artistStats.values.toList()..sort(cmpDesc);
    final sortedAlbums = albumStats.values.toList()..sort(cmpDesc);

    // Daily heatmap & peak day
    final dailyMinutes = <String, int>{};
    String peakDayKey = '${DateTime.now().month.toString().padLeft(2, '0')}-${DateTime.now().day.toString().padLeft(2, '0')}';
    int peakDayMinutes = 0;
    dailySeconds.forEach((key, sec) {
      final mins = sec > 0 ? (sec / 60).ceil() : 0;
      dailyMinutes[key] = mins;
      if (mins >= peakDayMinutes) {
        peakDayMinutes = mins;
        peakDayKey = key;
      }
    });
    final peakParts = peakDayKey.split('-');
    final peakMonth = int.tryParse(peakParts.first) ?? DateTime.now().month;
    final peakDay = int.tryParse(peakParts.last) ?? DateTime.now().day;

    // Peak hour & listening rhythm persona
    int peakHour = 21;
    int maxHourCount = -1;
    for (int h = 0; h < 24; h++) {
      if (hourlyPlays[h] > maxHourCount) {
        maxHourCount = hourlyPlays[h];
        peakHour = h;
      }
    }
    final lateNightCount = hourlyPlays[22] + hourlyPlays[23] + hourlyPlays[0] + hourlyPlays[1] + hourlyPlays[2] + hourlyPlays[3];
    final morningCount = hourlyPlays[5] + hourlyPlays[6] + hourlyPlays[7] + hourlyPlays[8] + hourlyPlays[9] + hourlyPlays[10];
    final afternoonCount = hourlyPlays[11] + hourlyPlays[12] + hourlyPlays[13] + hourlyPlays[14] + hourlyPlays[15] + hourlyPlays[16];
    final eveningCount = hourlyPlays[17] + hourlyPlays[18] + hourlyPlays[19] + hourlyPlays[20] + hourlyPlays[21];

    String personaTitle = 'Night Owl';
    String personaSubtitle = 'So much of your listening happened after 10 pm.';
    if (maxHourCount <= 0) {
      personaTitle = 'Music Explorer';
      personaSubtitle = 'Start listening to unlock your rhythm signature.';
    } else if (lateNightCount >= morningCount && lateNightCount >= afternoonCount && (peakHour >= 21 || peakHour <= 3)) {
      personaTitle = 'Night Owl';
      personaSubtitle = 'So much of your listening happened after 10 pm.';
    } else if (morningCount >= afternoonCount && morningCount >= eveningCount) {
      personaTitle = 'Early Bird';
      personaSubtitle = 'You loved setting the tone early in the day.';
    } else if (afternoonCount >= eveningCount) {
      personaTitle = 'Daytime Flow';
      personaSubtitle = 'Your peak soundtracks powered the afternoon hours.';
    } else {
      personaTitle = 'Evening Voyager';
      personaSubtitle = 'Your evenings came alive with nonstop playback.';
    }

    // Monthly top tracks
    const monthShorts = ['JAN', 'FEB', 'MAR', 'APR', 'MAY', 'JUN', 'JUL', 'AUG', 'SEPT', 'OCT', 'NOV', 'DEC'];
    const monthNames = [
      'January', 'February', 'March', 'April', 'May', 'June',
      'July', 'August', 'September', 'October', 'November', 'December',
    ];
    final monthlyTopSongs = <Map<String, dynamic>>[];
    for (int m = 1; m <= 12; m++) {
      final map = monthlySongStats[m];
      if (map == null || map.isEmpty) continue;
      final list = map.values.toList()..sort(cmpDesc);
      final best = Map<String, dynamic>.from(list.first);
      best['month'] = m;
      best['monthShort'] = monthShorts[m - 1];
      monthlyTopSongs.add(best);
    }

    final sortedGenres = genreWeights.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final topGenres = sortedGenres.take(5).map((e) => e.key).toList();
    if (topGenres.isEmpty && sortedSongs.isNotEmpty) {
      topGenres.addAll(['Pop', 'Soundtrack', 'Indie', 'Electronic', 'Acoustic']);
    }

    final since = earliestTs ?? DateTime.now();
    final memberSince =
        '${since.month.toString().padLeft(2, '0')}/${(since.year % 100).toString().padLeft(2, '0')}';

    final genreMapList = sortedGenres
        .take(5)
        .map((e) => <String, dynamic>{'name': e.key, 'count': e.value})
        .toList();
    final musicAge = MusicAgeCalculator.compute(
      topSongs: sortedSongs.take(15).toList(),
      topGenres: genreMapList.isNotEmpty
          ? genreMapList
          : topGenres.map((g) => <String, dynamic>{'name': g, 'count': 2}).toList(),
      topAlbums: sortedAlbums.take(8).toList(),
      referenceYear: targetYear,
    );

    return {
      'year': targetYear,
      'dataSource': 'ArgonMusic',
      'totalPlays': totalPlays,
      'totalDwellSec': totalDwellSec,
      'totalMinutes': totalDwellSec ~/ 60,
      'totalHours': totalDwellSec ~/ 3600,
      'memberSince': memberSince,
      'musicAge': musicAge.toMap(),
      'topSongs': sortedSongs.take(5).toList(),
      'topArtists': sortedArtists.take(5).toList(),
      'topAlbums': sortedAlbums.take(5).toList(),
      'biggestDay': {
        'month': peakMonth,
        'day': peakDay,
        'minutes': peakDayMinutes,
        'label': '$peakDay ${monthNames[(peakMonth - 1).clamp(0, 11)]}',
      },
      'dailyMinutes': dailyMinutes,
      'hourlyPlays': hourlyPlays,
      'peakHour': peakHour,
      'persona': {
        'title': personaTitle,
        'subtitle': personaSubtitle,
      },
      'topGenres': topGenres,
      'explored': {
        'songs': songStats.length,
        'artists': artistStats.length,
        'albums': albumStats.length,
      },
      'monthlyTopSongs': monthlyTopSongs,
      'collageCovers': collageCovers,
    };
  }

  static List<String> _inferGenresForEvent({
    required String title,
    required String artist,
    required String album,
  }) {
    final hay = '$title $artist $album'.toLowerCase();
    final matches = <String>[];
    if (RegExp(r'rahman|arijit|pritam|kumar sanu|alka|sonu|shreya|jubin|rockstar|qurbani|hum hain|vishal|hindi|bollywood|mohabbat|dil|ishq|tere|lagte|faya').hasMatch(hay)) {
      matches.addAll(['Hindi', 'Bollywood', 'Desi', 'Soundtrack']);
    }
    if (RegExp(r'aujla|diljit|sidhu|ap dhillon|punjabi|gabhru|ikky|p-pop|bhangra').hasMatch(hay)) {
      matches.addAll(['Punjabi', 'Bhangra', 'Desi']);
    }
    if (RegExp(r'weeknd|tame impala|daft punk|justice|synth|neon|electronic|edm|house|techno').hasMatch(hay)) {
      matches.add('Electronic');
    }
    if (RegExp(r'drake|kendrick|future|metro|hip hop|rap|travis|kanye').hasMatch(hay)) {
      matches.add('Hip-Hop');
    }
    if (RegExp(r'rock|metal|guitar|nirvana|linkin|coldplay|radiohead|queen').hasMatch(hay)) {
      matches.add('Rock');
    }
    if (RegExp(r'pop|taylor|dua|ariana|billie|olivia|bruno').hasMatch(hay)) {
      matches.add('Pop');
    }
    if (matches.isEmpty) {
      matches.add('Pop');
    }
    return matches;
  }

  // Stage 6: Export / Import User Data
  Future<Map<String, dynamic>> exportAllUserData(Map<String, dynamic> settingsMap) async {
    final playlists = await select(localPlaylists).get();
    final playlistTracks = await select(localPlaylistTracks).get();
    final liked = await select(localLikedTracks).get();
    final events = await select(listeningEvents).get();
    final seeds = await select(userTasteSeeds).get();
    final dislikes = await select(dislikedItems).get();

    return {
      'version': 1,
      'exportedAt': DateTime.now().toIso8601String(),
      'settings': settingsMap,
      'playlists': playlists.map((p) => {
        'id': p.id,
        'name': p.name,
        'description': p.description,
        'colorValue': p.colorValue,
        'iconCode': p.iconCode,
      }).toList(),
      'playlistTracks': playlistTracks.map((t) => {
        'id': t.id,
        'playlistId': t.playlistId,
        'trackId': t.trackId,
        'trackTitle': t.trackTitle,
        'artistName': t.artistName,
        'albumName': t.albumName,
        'durationMs': t.durationMs,
        'coverUrl': t.coverUrl,
        'sourceProviderId': t.sourceProviderId,
        'isLossless': t.isLossless,
        'localPath': t.localPath,
        'sortOrder': t.sortOrder,
      }).toList(),
      'likedTracks': liked.map((l) => {
        'trackId': l.trackId,
        'title': l.title,
        'artistName': l.artistName,
        'albumName': l.albumName,
        'durationMs': l.durationMs,
        'coverUrl': l.coverUrl,
        'sourceProviderId': l.sourceProviderId,
        'isLossless': l.isLossless,
        'localPath': l.localPath,
      }).toList(),
      'listeningEventsCount': events.length,
      'tasteSeeds': seeds.map((s) => {
        'id': s.id,
        'seedType': s.seedType,
        'seedValue': s.seedValue,
        'weight': s.weight,
      }).toList(),
      'dislikedItems': dislikes.map((d) => {
        'id': d.id,
        'itemType': d.itemType,
        'targetId': d.targetId,
        'title': d.title,
      }).toList(),
    };
  }

  Future<bool> importUserData(Map<String, dynamic> data) async {
    try {
      if (data['playlists'] is List) {
        for (final p in data['playlists']) {
          await into(localPlaylists).insert(
            LocalPlaylistsCompanion(
              id: Value(p['id']),
              name: Value(p['name']),
              description: Value(p['description']),
              colorValue: Value(p['colorValue'] ?? 0xFF00F5D4),
              iconCode: Value(p['iconCode'] ?? 0xe415),
            ),
            mode: InsertMode.insertOrReplace,
          );
        }
      }
      if (data['playlistTracks'] is List) {
        for (final t in data['playlistTracks']) {
          await into(localPlaylistTracks).insert(
            LocalPlaylistTracksCompanion(
              id: Value(t['id']),
              playlistId: Value(t['playlistId']),
              trackId: Value(t['trackId']),
              trackTitle: Value(t['trackTitle']),
              artistName: Value(t['artistName']),
              albumName: Value(t['albumName'] ?? ''),
              durationMs: Value(t['durationMs'] ?? 0),
              coverUrl: Value(t['coverUrl']),
              sourceProviderId: Value(t['sourceProviderId'] ?? 'local'),
              isLossless: Value(t['isLossless'] ?? false),
              localPath: Value(t['localPath']),
              sortOrder: Value(t['sortOrder'] ?? 0),
            ),
            mode: InsertMode.insertOrReplace,
          );
        }
      }
      if (data['likedTracks'] is List) {
        for (final l in data['likedTracks']) {
          await into(localLikedTracks).insert(
            LocalLikedTracksCompanion(
              trackId: Value(l['trackId']),
              title: Value(l['title']),
              artistName: Value(l['artistName']),
              albumName: Value(l['albumName'] ?? ''),
              durationMs: Value(l['durationMs'] ?? 0),
              coverUrl: Value(l['coverUrl']),
              sourceProviderId: Value(l['sourceProviderId'] ?? 'local'),
              isLossless: Value(l['isLossless'] ?? false),
              localPath: Value(l['localPath']),
            ),
            mode: InsertMode.insertOrReplace,
          );
        }
      }
      return true;
    } catch (e) {
      debugPrint("importUserData error: $e");
      return false;
    }
  }

  // Part 2: Stale-While-Revalidate SQLite Content Cache
  bool _cacheTableInitialized = false;

  Future<void> initCacheTable() async {
    if (_cacheTableInitialized) return;
    try {
      await customStatement('''
        CREATE TABLE IF NOT EXISTS cached_content (
          cache_key TEXT PRIMARY KEY,
          json_data TEXT NOT NULL,
          updated_at INTEGER NOT NULL,
          expires_at INTEGER
        );
      ''');
      _cacheTableInitialized = true;
    } catch (e) {
      debugPrint('[AppDatabase] initCacheTable error: $e');
    }
  }

  Future<void> saveCachedContent(String key, String jsonData, {Duration? ttl}) async {
    try {
      await initCacheTable();
      final now = DateTime.now().millisecondsSinceEpoch;
      final expires = ttl != null ? now + ttl.inMilliseconds : null;
      await customStatement(
        'INSERT OR REPLACE INTO cached_content (cache_key, json_data, updated_at, expires_at) VALUES (?, ?, ?, ?)',
        [key, jsonData, now, expires],
      );
    } catch (e) {
      debugPrint('[AppDatabase] saveCachedContent error: $e');
    }
  }

  Future<String?> getCachedContent(String key) async {
    try {
      await initCacheTable();
      final now = DateTime.now().millisecondsSinceEpoch;
      final rows = await customSelect(
        'SELECT json_data FROM cached_content WHERE cache_key = ? AND (expires_at IS NULL OR expires_at > ?)',
        variables: [Variable.withString(key), Variable.withInt(now)],
      ).get();
      if (rows.isNotEmpty) {
        return rows.first.read<String>('json_data');
      }
    } catch (e) {
      debugPrint('[AppDatabase] getCachedContent error: $e');
    }
    return null;
  }

  Future<void> clearCachedContent([String? key]) async {
    try {
      await initCacheTable();
      if (key != null) {
        await customStatement('DELETE FROM cached_content WHERE cache_key = ?', [key]);
      } else {
        await customStatement('DELETE FROM cached_content');
      }
    } catch (_) {}
  }

  // Part 3: Persistent Download Queue
  bool _downloadsTableInitialized = false;
  bool _isClosed = false;
  bool get isClosed => _isClosed;

  @override
  Future<void> close() {
    _isClosed = true;
    return super.close();
  }

  Future<void> initDownloadsTable() async {
    if (_isClosed || _downloadsTableInitialized) return;
    try {
      await customStatement('''
        CREATE TABLE IF NOT EXISTS download_tasks (
          track_id TEXT PRIMARY KEY,
          title TEXT NOT NULL,
          artist_name TEXT NOT NULL,
          album_name TEXT NOT NULL,
          duration_ms INTEGER NOT NULL,
          cover_url TEXT,
          source_provider_id TEXT NOT NULL,
          is_lossless INTEGER NOT NULL DEFAULT 0,
          local_path TEXT,
          status TEXT NOT NULL,
          progress REAL NOT NULL DEFAULT 0.0,
          bytes_downloaded INTEGER NOT NULL DEFAULT 0,
          total_bytes INTEGER NOT NULL DEFAULT 0,
          error_message TEXT,
          track_number INTEGER,
          created_at INTEGER NOT NULL,
          updated_at INTEGER NOT NULL
        );
      ''');
      await customStatement('CREATE INDEX IF NOT EXISTS idx_download_tasks_status ON download_tasks(status);');
      _downloadsTableInitialized = true;
    } catch (e) {
      debugPrint('[AppDatabase] initDownloadsTable error: $e');
    }
  }

  Future<void> saveDownloadRecord(Map<String, dynamic> record) async {
    if (_isClosed) return;
    try {
      await initDownloadsTable();
      final now = DateTime.now().millisecondsSinceEpoch;
      await customStatement('''
        INSERT OR REPLACE INTO download_tasks (
          track_id, title, artist_name, album_name, duration_ms,
          cover_url, source_provider_id, is_lossless, local_path,
          status, progress, bytes_downloaded, total_bytes,
          error_message, track_number, created_at, updated_at
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
      ''', [
        record['track_id'],
        record['title'],
        record['artist_name'],
        record['album_name'] ?? '',
        record['duration_ms'] ?? 0,
        record['cover_url'],
        record['source_provider_id'] ?? 'youtube',
        (record['is_lossless'] == true || record['is_lossless'] == 1) ? 1 : 0,
        record['local_path'],
        record['status'] ?? 'queued',
        (record['progress'] is num) ? (record['progress'] as num).toDouble() : 0.0,
        record['bytes_downloaded'] ?? 0,
        record['total_bytes'] ?? 0,
        record['error_message'],
        record['track_number'],
        record['created_at'] ?? now,
        now,
      ]);
    } catch (e) {
      debugPrint('[AppDatabase] saveDownloadRecord error: $e');
    }
  }

  Future<void> updateDownloadProgress(
    String trackId, {
    required double progress,
    required int bytesDownloaded,
    required int totalBytes,
  }) async {
    if (_isClosed) return;
    try {
      await initDownloadsTable();
      final now = DateTime.now().millisecondsSinceEpoch;
      await customStatement('''
        UPDATE download_tasks
        SET progress = ?, bytes_downloaded = ?, total_bytes = ?, updated_at = ?
        WHERE track_id = ?
      ''', [progress, bytesDownloaded, totalBytes, now, trackId]);
    } catch (e) {
      debugPrint('[AppDatabase] updateDownloadProgress error: $e');
    }
  }

  Future<void> updateDownloadStatus(
    String trackId,
    String status, {
    String? localPath,
    String? error,
    double? progress,
    int? bytesDownloaded,
    int? totalBytes,
  }) async {
    if (_isClosed) return;
    try {
      await initDownloadsTable();
      final now = DateTime.now().millisecondsSinceEpoch;
      final updates = <String>['status = ?', 'updated_at = ?'];
      final params = <dynamic>[status, now];

      if (localPath != null) {
        updates.add('local_path = ?');
        params.add(localPath);
      }
      if (error != null) {
        updates.add('error_message = ?');
        params.add(error);
      } else if (status == 'completed' || status == 'queued') {
        updates.add('error_message = NULL');
      }
      if (progress != null) {
        updates.add('progress = ?');
        params.add(progress);
      }
      if (bytesDownloaded != null) {
        updates.add('bytes_downloaded = ?');
        params.add(bytesDownloaded);
      }
      if (totalBytes != null) {
        updates.add('total_bytes = ?');
        params.add(totalBytes);
      }

      params.add(trackId);
      await customStatement(
        'UPDATE download_tasks SET ${updates.join(', ')} WHERE track_id = ?',
        params,
      );
    } catch (e) {
      debugPrint('[AppDatabase] updateDownloadStatus error: $e');
    }
  }

  Future<List<Map<String, dynamic>>> getAllDownloadRecords() async {
    if (_isClosed) return [];
    try {
      await initDownloadsTable();
      final rows = await customSelect(
        'SELECT * FROM download_tasks ORDER BY created_at ASC',
      ).get();
      return rows.map((r) => r.data).toList();
    } catch (e) {
      debugPrint('[AppDatabase] getAllDownloadRecords error: $e');
      return [];
    }
  }

  Future<void> deleteDownloadRecord(String trackId) async {
    if (_isClosed) return;
    try {
      await initDownloadsTable();
      await customStatement(
        'DELETE FROM download_tasks WHERE track_id = ?',
        [trackId],
      );
    } catch (e) {
      debugPrint('[AppDatabase] deleteDownloadRecord error: $e');
    }
  }

  Future<void> pauseActiveDownloads() async {
    if (_isClosed) return;
    try {
      await initDownloadsTable();
      final now = DateTime.now().millisecondsSinceEpoch;
      await customStatement(
        "UPDATE download_tasks SET status = 'paused', updated_at = ? WHERE status = 'downloading' OR status = 'queued'",
        [now],
      );
    } catch (e) {
      debugPrint('[AppDatabase] pauseActiveDownloads error: $e');
    }
  }

  // Saved Albums persistence (SQLite table initialized safely on demand)
  bool _savedAlbumsTableInitialized = false;

  Future<void> initSavedAlbumsTable() async {
    if (_savedAlbumsTableInitialized || _isClosed) return;
    try {
      await customStatement('''
        CREATE TABLE IF NOT EXISTS saved_albums (
          album_id TEXT PRIMARY KEY,
          title TEXT NOT NULL,
          artist_name TEXT NOT NULL,
          artist_id TEXT,
          cover_url TEXT,
          release_year INTEGER,
          track_count INTEGER,
          genre TEXT,
          description TEXT,
          source_provider_id TEXT NOT NULL,
          saved_at INTEGER NOT NULL
        );
      ''');
      _savedAlbumsTableInitialized = true;
    } catch (e) {
      debugPrint('[AppDatabase] initSavedAlbumsTable error: $e');
    }
  }

  Future<void> saveAlbum({
    required String albumId,
    required String title,
    required String artistName,
    String? artistId,
    String? coverUrl,
    int? releaseYear,
    int? trackCount,
    String? genre,
    String? description,
    String sourceProviderId = 'youtube',
  }) async {
    if (_isClosed) return;
    try {
      await initSavedAlbumsTable();
      final now = DateTime.now().millisecondsSinceEpoch;
      await customStatement('''
        INSERT OR REPLACE INTO saved_albums (
          album_id, title, artist_name, artist_id, cover_url,
          release_year, track_count, genre, description,
          source_provider_id, saved_at
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
      ''', [
        albumId,
        title,
        artistName,
        artistId,
        coverUrl,
        releaseYear,
        trackCount,
        genre,
        description,
        sourceProviderId,
        now,
      ]);
    } catch (e) {
      debugPrint('[AppDatabase] saveAlbum error: $e');
    }
  }

  Future<void> unsaveAlbum(String albumId) async {
    if (_isClosed) return;
    try {
      await initSavedAlbumsTable();
      await customStatement(
        'DELETE FROM saved_albums WHERE album_id = ?',
        [albumId],
      );
    } catch (e) {
      debugPrint('[AppDatabase] unsaveAlbum error: $e');
    }
  }

  Future<bool> isAlbumSaved(String albumId, {String? title, String? artistName}) async {
    if (_isClosed) return false;
    try {
      await initSavedAlbumsTable();
      final rows = await customSelect(
        'SELECT album_id FROM saved_albums WHERE album_id = ? LIMIT 1',
        variables: [Variable<String>(albumId)],
      ).get();
      if (rows.isNotEmpty) return true;
      if (title != null && title.trim().isNotEmpty) {
        final byTitle = await customSelect(
          'SELECT album_id FROM saved_albums WHERE LOWER(title) = ? AND LOWER(artist_name) = ? LIMIT 1',
          variables: [
            Variable<String>(title.trim().toLowerCase()),
            Variable<String>((artistName ?? '').trim().toLowerCase()),
          ],
        ).get();
        return byTitle.isNotEmpty;
      }
      return false;
    } catch (e) {
      debugPrint('[AppDatabase] isAlbumSaved error: $e');
      return false;
    }
  }

  Future<List<Map<String, dynamic>>> getSavedAlbums() async {
    if (_isClosed) return [];
    try {
      await initSavedAlbumsTable();
      final rows = await customSelect(
        'SELECT * FROM saved_albums ORDER BY saved_at DESC',
      ).get();
      return rows.map((r) => r.data).toList();
    } catch (e) {
      debugPrint('[AppDatabase] getSavedAlbums error: $e');
      return [];
    }
  }

  Future<void> initGenreUniverseCacheTable() async {
    if (_isClosed) return;
    await customStatement('''
      CREATE TABLE IF NOT EXISTS genre_universe_cache (
        id TEXT PRIMARY KEY,
        payload_json TEXT NOT NULL,
        updated_at INTEGER NOT NULL
      );
    ''');
  }

  Future<({String payloadJson, int updatedAt})?> getGenreUniverseCache(String id) async {
    if (_isClosed) return null;
    try {
      await initGenreUniverseCacheTable();
      final rows = await customSelect(
        'SELECT payload_json, updated_at FROM genre_universe_cache WHERE id = ? LIMIT 1',
        variables: [Variable<String>(id)],
      ).get();
      if (rows.isEmpty) return null;
      final d = rows.first.data;
      final json = d['payload_json']?.toString();
      final updatedAt = (d['updated_at'] as num?)?.toInt() ?? 0;
      if (json == null || json.isEmpty) return null;
      return (payloadJson: json, updatedAt: updatedAt);
    } catch (e) {
      debugPrint('[AppDatabase] getGenreUniverseCache error: $e');
      return null;
    }
  }

  Future<void> saveGenreUniverseCache(String id, String payloadJson) async {
    if (_isClosed) return;
    try {
      await initGenreUniverseCacheTable();
      final now = DateTime.now().millisecondsSinceEpoch;
      await customStatement(
        'INSERT OR REPLACE INTO genre_universe_cache (id, payload_json, updated_at) VALUES (?, ?, ?)',
        [id, payloadJson, now],
      );
    } catch (e) {
      debugPrint('[AppDatabase] saveGenreUniverseCache error: $e');
    }
  }
}
