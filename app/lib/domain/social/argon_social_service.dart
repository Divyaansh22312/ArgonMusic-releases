import 'dart:math' as math;
import 'package:drift/drift.dart' show Variable;
import '../../core/database/app_database.dart';
import '../models/music_models.dart';

class MusicDiaryEntryData {
  final String id;
  final String trackId;
  final String trackTitle;
  final String artistName;
  final String? coverUrl;
  final String note;
  final String mood;
  final DateTime createdAt;

  const MusicDiaryEntryData({
    required this.id,
    required this.trackId,
    required this.trackTitle,
    required this.artistName,
    this.coverUrl,
    required this.note,
    required this.mood,
    required this.createdAt,
  });
}

class AchievementDefinition {
  final String id;
  final String title;
  final String description;
  final String badgeIconName;
  final int targetCount;

  const AchievementDefinition({
    required this.id,
    required this.title,
    required this.description,
    required this.badgeIconName,
    required this.targetCount,
  });
}

class UserAchievementStatus {
  final AchievementDefinition definition;
  final int progress;
  final DateTime? unlockedAt;

  bool get isUnlocked => unlockedAt != null || progress >= definition.targetCount;
  double get ratio => (progress / definition.targetCount).clamp(0.0, 1.0);

  const UserAchievementStatus({
    required this.definition,
    required this.progress,
    this.unlockedAt,
  });
}

class AlbumRelationshipScore {
  final String albumName;
  final String artistName;
  final String? coverUrl;
  final int score; // 0..100
  final int playCount;
  final int uniqueTracks;
  final double completionPct;

  const AlbumRelationshipScore({
    required this.albumName,
    required this.artistName,
    this.coverUrl,
    required this.score,
    required this.playCount,
    required this.uniqueTracks,
    required this.completionPct,
  });
}

class MonthlyMusicStory {
  final String monthLabel;
  final int totalMinutes;
  final int totalPlays;
  final int uniqueArtists;
  final int uniqueTracks;
  final int currentStreakDays;
  final List<MapEntry<String, int>> topArtists;
  final List<ListeningEvent> topTracks;
  final String vibePersona;

  const MonthlyMusicStory({
    required this.monthLabel,
    required this.totalMinutes,
    required this.totalPlays,
    required this.uniqueArtists,
    required this.uniqueTracks,
    required this.currentStreakDays,
    required this.topArtists,
    required this.topTracks,
    required this.vibePersona,
  });
}

class PersonalMusicProfile {
  final double totalHours;
  final int totalPlays;
  final int streakDays;
  final List<MapEntry<String, int>> topArtists;
  final List<MapEntry<String, int>> topGenres;
  final List<AlbumRelationshipScore> topAlbumRelationships;

  const PersonalMusicProfile({
    required this.totalHours,
    required this.totalPlays,
    required this.streakDays,
    required this.topArtists,
    required this.topGenres,
    required this.topAlbumRelationships,
  });
}

/// Manages Personal Music Profile, Argon Identity stats, Album Relationship Scores,
/// Music Diary entries, Monthly Music Story, Forgotten Gems, and Achievements.
class ArgonSocialService {
  static final ArgonSocialService instance = ArgonSocialService._internal();
  ArgonSocialService._internal();

  static const List<AchievementDefinition> allAchievements = [
    AchievementDefinition(
      id: 'first_100_songs',
      title: 'Centurion Listener',
      description: 'Play 100 songs across your sessions',
      badgeIconName: 'music_note',
      targetCount: 100,
    ),
    AchievementDefinition(
      id: 'first_complete_album',
      title: 'Album Purist',
      description: 'Listen through 6+ distinct tracks from the same album',
      badgeIconName: 'album',
      targetCount: 6,
    ),
    AchievementDefinition(
      id: 'discover_10_artists',
      title: 'Sonic Nomad',
      description: 'Discover 10 different artists',
      badgeIconName: 'explore',
      targetCount: 10,
    ),
    AchievementDefinition(
      id: 'streak_7_days',
      title: 'Seven Day Rhythm',
      description: 'Maintain a 7-day listening streak',
      badgeIconName: 'flame',
      targetCount: 7,
    ),
    AchievementDefinition(
      id: 'first_playlist',
      title: 'Curator Spark',
      description: 'Create your first personal playlist',
      badgeIconName: 'playlist',
      targetCount: 1,
    ),
    AchievementDefinition(
      id: 'listening_100_hours',
      title: 'Audiophile Marathon',
      description: 'Reach 100 total hours of music listening',
      badgeIconName: 'timer',
      targetCount: 100,
    ),
    AchievementDefinition(
      id: 'genre_explorer',
      title: 'Genre Explorer',
      description: 'Explore multiple genres inside Genre Explorer',
      badgeIconName: 'hub',
      targetCount: 3,
    ),
    AchievementDefinition(
      id: 'album_collector',
      title: 'Album Collector',
      description: 'Build strong affinity across 5 distinct albums',
      badgeIconName: 'collections',
      targetCount: 5,
    ),
  ];

  // ---------------- MUSIC DIARY ----------------
  Future<List<MusicDiaryEntryData>> getDiaryEntries(AppDatabase db, {String? trackId}) async {
    try {
      final rows = trackId != null
          ? await db.customSelect(
              'SELECT * FROM music_diary_entries WHERE track_id = ? ORDER BY created_at DESC',
              variables: [Variable.withString(trackId)],
            ).get()
          : await db.customSelect('SELECT * FROM music_diary_entries ORDER BY created_at DESC').get();

      return rows.map((r) => MusicDiaryEntryData(
            id: r.read<String>('id'),
            trackId: r.read<String>('track_id'),
            trackTitle: r.read<String>('track_title'),
            artistName: r.read<String>('artist_name'),
            coverUrl: r.readNullable<String>('cover_url'),
            note: r.read<String>('note'),
            mood: r.read<String>('mood'),
            createdAt: DateTime.fromMillisecondsSinceEpoch(r.read<int>('created_at')),
          )).toList();
    } catch (_) {
      return const [];
    }
  }

  Future<void> addDiaryEntry(
    AppDatabase db, {
    required Track track,
    required String note,
    required String mood,
  }) async {
    final id = 'diary_${DateTime.now().millisecondsSinceEpoch}_${math.Random().nextInt(999)}';
    await db.customStatement(
      '''
      INSERT INTO music_diary_entries (id, track_id, track_title, artist_name, cover_url, note, mood, created_at)
      VALUES (?, ?, ?, ?, ?, ?, ?, ?)
      ''',
      [
        id,
        track.id,
        track.title,
        track.artistName,
        track.coverUrl,
        note.trim(),
        mood.trim(),
        DateTime.now().millisecondsSinceEpoch,
      ],
    );
  }

  Future<void> deleteDiaryEntry(AppDatabase db, String id) async {
    await db.customStatement('DELETE FROM music_diary_entries WHERE id = ?', [id]);
  }

  // ---------------- PROFILE & STATS ----------------
  int computeStreakDays(List<ListeningEvent> history) {
    if (history.isEmpty) return 0;
    final daySet = <DateTime>{};
    for (final ev in history) {
      final d = DateTime(ev.timestamp.year, ev.timestamp.month, ev.timestamp.day);
      daySet.add(d);
    }
    var cursor = DateTime.now();
    cursor = DateTime(cursor.year, cursor.month, cursor.day);
    if (!daySet.contains(cursor)) {
      cursor = cursor.subtract(const Duration(days: 1));
    }
    int streak = 0;
    while (daySet.contains(cursor)) {
      streak++;
      cursor = cursor.subtract(const Duration(days: 1));
    }
    return streak;
  }

  Future<PersonalMusicProfile> buildPersonalProfile(AppDatabase db) async {
    final rawHistory = await db.getAllListeningHistory();
    final deduped = AppDatabase.deduplicateSessionEvents(rawHistory);
    final history = deduped.where(AppDatabase.isCountablePlayEvent).toList();
    final artistCounts = <String, int>{};
    final genreHints = <String, int>{};
    int totalMs = 0;

    for (final ev in deduped) {
      totalMs += AppDatabase.effectiveDwellSeconds(ev) * 1000;
    }

    for (final ev in history) {
      if (ev.artistName.trim().isNotEmpty) {
        artistCounts[ev.artistName] = (artistCounts[ev.artistName] ?? 0) + 1;
      }
      final titleLower = ev.title.toLowerCase();
      if (titleLower.contains('remix') || titleLower.contains('edm') || titleLower.contains('bass')) {
        genreHints['Electronic & Bass'] = (genreHints['Electronic & Bass'] ?? 0) + 1;
      } else if (titleLower.contains('acoustic') || titleLower.contains('unplugged')) {
        genreHints['Acoustic & Indie'] = (genreHints['Acoustic & Indie'] ?? 0) + 1;
      } else if (titleLower.contains('live') || titleLower.contains('symphony') || titleLower.contains('piano')) {
        genreHints['Instrumental & Live'] = (genreHints['Instrumental & Live'] ?? 0) + 1;
      } else if (ev.artistName.toLowerCase().contains('lil') || titleLower.contains('feat')) {
        genreHints['Hip-Hop & Pop'] = (genreHints['Hip-Hop & Pop'] ?? 0) + 1;
      } else {
        genreHints['Modern Essentials'] = (genreHints['Modern Essentials'] ?? 0) + 1;
      }
    }

    final topArtists = artistCounts.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    final topGenres = genreHints.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    final albums = await computeAlbumRelationships(db, history: history);

    return PersonalMusicProfile(
      totalHours: totalMs / 3600000.0,
      totalPlays: history.length,
      streakDays: computeStreakDays(history),
      topArtists: topArtists.take(10).toList(),
      topGenres: topGenres.take(6).toList(),
      topAlbumRelationships: albums.take(10).toList(),
    );
  }

  // ---------------- ALBUM RELATIONSHIP SCORE ----------------
  Future<List<AlbumRelationshipScore>> computeAlbumRelationships(
    AppDatabase db, {
    List<ListeningEvent>? history,
  }) async {
    final events = history ?? await db.getAllListeningHistory();
    final Map<String, List<ListeningEvent>> byAlbum = {};
    for (final ev in events) {
      final album = (ev.albumName ?? '').trim();
      if (album.isEmpty || album.toLowerCase() == 'streaming' || album.toLowerCase() == 'singles') {
        continue;
      }
      final key = '${album.toLowerCase()}|${ev.artistName.toLowerCase().trim()}';
      byAlbum.putIfAbsent(key, () => []).add(ev);
    }

    final scores = <AlbumRelationshipScore>[];
    for (final entry in byAlbum.entries) {
      final list = entry.value;
      final uniqueIds = list.map((e) => e.trackId).toSet();
      final completed = list.where((e) => e.eventType == 'complete' || e.playbackFraction >= 0.8).length;
      final completionPct = list.isEmpty ? 0.0 : (completed / list.length) * 100.0;
      final rawScore = (uniqueIds.length * 11 + list.length * 6 + completionPct * 0.35).round().clamp(5, 100);
      scores.add(AlbumRelationshipScore(
        albumName: list.first.albumName ?? 'Album',
        artistName: list.first.artistName,
        coverUrl: list.first.coverUrl,
        score: rawScore,
        playCount: list.length,
        uniqueTracks: uniqueIds.length,
        completionPct: completionPct,
      ));
    }

    scores.sort((a, b) => b.score.compareTo(a.score));
    return scores;
  }

  // ---------------- MONTHLY MUSIC STORY ----------------
  Future<MonthlyMusicStory> buildMonthlyStory(AppDatabase db) async {
    final now = DateTime.now();
    final rawHistory = await db.getAllListeningHistory();
    final deduped = AppDatabase.deduplicateSessionEvents(rawHistory);
    final playable = deduped.where(AppDatabase.isCountablePlayEvent).toList();
    final monthDwellSource = deduped
        .where((e) => e.timestamp.year == now.year && e.timestamp.month == now.month)
        .toList();
    final monthEvents = playable
        .where((e) => e.timestamp.year == now.year && e.timestamp.month == now.month)
        .toList();
    final source = monthEvents.isNotEmpty ? monthEvents : playable;
    final dwellSource = monthEvents.isNotEmpty ? monthDwellSource : deduped;

    final artistCounts = <String, int>{};
    final trackCounts = <String, int>{};
    final trackSample = <String, ListeningEvent>{};
    int totalMs = 0;

    for (final ev in dwellSource) {
      totalMs += AppDatabase.effectiveDwellSeconds(ev) * 1000;
    }

    for (final ev in source) {
      if (ev.artistName.trim().isNotEmpty) {
        artistCounts[ev.artistName] = (artistCounts[ev.artistName] ?? 0) + 1;
      }
      trackCounts[ev.trackId] = (trackCounts[ev.trackId] ?? 0) + 1;
      trackSample[ev.trackId] = ev;
    }

    final topArtists = artistCounts.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    final topTrackIds = trackCounts.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    final topTracks = topTrackIds.take(5).map((e) => trackSample[e.key]!).toList();

    final months = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
    final streak = computeStreakDays(playable);
    String persona = 'Sonic Explorer';
    if (streak >= 7) {
      persona = 'Unstoppable Rhythm';
    } else if (artistCounts.length >= 15) {
      persona = 'Curated Audiophile';
    } else if (source.length >= 40) {
      persona = 'Loop Devotee';
    }

    return MonthlyMusicStory(
      monthLabel: '${months[now.month - 1]} ${now.year}',
      totalMinutes: (totalMs / 60000).round(),
      totalPlays: source.length,
      uniqueArtists: artistCounts.length,
      uniqueTracks: trackCounts.length,
      currentStreakDays: streak,
      topArtists: topArtists.take(5).toList(),
      topTracks: topTracks,
      vibePersona: persona,
    );
  }

  // ---------------- FORGOTTEN GEMS ----------------
  Future<List<Track>> getForgottenGems(AppDatabase db) async {
    final history = await db.getAllListeningHistory();
    final liked = await db.getAllLikedTracks();
    final cutoff = DateTime.now().subtract(const Duration(days: 21));

    final Map<String, List<ListeningEvent>> grouped = {};
    for (final ev in history) {
      grouped.putIfAbsent(ev.trackId, () => []).add(ev);
    }

    final List<_GemCandidate> gems = [];
    for (final entry in grouped.entries) {
      final list = entry.value;
      list.sort((a, b) => b.timestamp.compareTo(a.timestamp));
      final mostRecent = list.first;
      final completes = list.where((e) => e.eventType == 'complete' || e.playbackFraction >= 0.8).length;
      final isOld = mostRecent.timestamp.isBefore(cutoff);
      if ((isOld && list.length >= 2) || (isOld && completes >= 1)) {
        gems.add(_GemCandidate(
          track: Track(
            id: mostRecent.trackId,
            title: mostRecent.title,
            artistName: mostRecent.artistName,
            albumName: mostRecent.albumName ?? '',
            coverUrl: mostRecent.coverUrl,
            durationMs: mostRecent.durationMs,
            sourceProviderId: 'youtube',
          ),
          score: list.length * 2 + completes * 3,
        ));
      }
    }

    // Fallback: liked songs or earliest played tracks from > 7 days / bottom of history
    if (gems.isEmpty && liked.isNotEmpty) {
      final oldestLiked = liked.reversed.take(10);
      for (final l in oldestLiked) {
        final evs = grouped[l.trackId];
        final recentPlay = evs != null && evs.isNotEmpty ? evs.first.timestamp : null;
        if (recentPlay == null || DateTime.now().difference(recentPlay).inDays >= 5) {
          gems.add(_GemCandidate(
            track: Track(
              id: l.trackId,
              title: l.title,
              artistName: l.artistName,
              albumName: l.albumName,
              coverUrl: l.coverUrl,
              durationMs: l.durationMs,
              sourceProviderId: l.sourceProviderId,
            ),
            score: 5,
          ));
        }
      }
    }

    gems.sort((a, b) => b.score.compareTo(a.score));
    return gems.take(15).map((g) => g.track).toList();
  }

  // ---------------- ACHIEVEMENTS ----------------
  Future<void> bumpCustomAchievementProgress(AppDatabase db, String id, int newValue) async {
    try {
      final existing = await db.customSelect(
        'SELECT progress, unlocked_at FROM user_achievements WHERE achievement_id = ?',
        variables: [Variable.withString(id)],
      ).get();
      final prev = existing.isNotEmpty ? existing.first.read<int>('progress') : 0;
      final merged = math.max(prev, newValue);
      final target = allAchievements.firstWhere((a) => a.id == id, orElse: () => allAchievements.first).targetCount;
      final now = DateTime.now().millisecondsSinceEpoch;
      final unlocked = existing.isNotEmpty ? existing.first.read<int>('unlocked_at') : 0;
      final unlockedAt = unlocked > 0 ? unlocked : (merged >= target ? now : 0);

      await db.customStatement(
        '''
        INSERT INTO user_achievements (achievement_id, unlocked_at, progress)
        VALUES (?, ?, ?)
        ON CONFLICT(achievement_id) DO UPDATE SET progress = excluded.progress, unlocked_at = excluded.unlocked_at
        ''',
        [id, unlockedAt, merged],
      );
    } catch (_) {}
  }

  Future<List<UserAchievementStatus>> evaluateAchievements(AppDatabase db) async {
    final rawHistory = await db.getAllListeningHistory();
    final deduped = AppDatabase.deduplicateSessionEvents(rawHistory);
    final history = deduped.where(AppDatabase.isCountablePlayEvent).toList();
    final playlists = await db.getAllPlaylists();
    final albums = await computeAlbumRelationships(db, history: history);

    final uniqueArtists = history.map((e) => e.artistName.toLowerCase().trim()).where((s) => s.isNotEmpty).toSet().length;
    final totalHours = deduped.fold<int>(0, (acc, e) => acc + AppDatabase.effectiveDwellSeconds(e) * 1000) ~/ 3600000;
    final streak = computeStreakDays(history);
    final maxAlbumTracks = albums.isEmpty ? 0 : albums.map((a) => a.uniqueTracks).reduce(math.max);
    final strongAlbums = albums.where((a) => a.uniqueTracks >= 3).length;

    await bumpCustomAchievementProgress(db, 'first_100_songs', history.length);
    await bumpCustomAchievementProgress(db, 'first_complete_album', maxAlbumTracks);
    await bumpCustomAchievementProgress(db, 'discover_10_artists', uniqueArtists);
    await bumpCustomAchievementProgress(db, 'streak_7_days', streak);
    await bumpCustomAchievementProgress(db, 'first_playlist', playlists.length);
    await bumpCustomAchievementProgress(db, 'listening_100_hours', totalHours);
    await bumpCustomAchievementProgress(db, 'album_collector', strongAlbums);

    final Map<String, ({int progress, int unlockedAt})> dbMap = {};
    try {
      final rows = await db.customSelect('SELECT * FROM user_achievements').get();
      for (final r in rows) {
        dbMap[r.read<String>('achievement_id')] = (
          progress: r.read<int>('progress'),
          unlockedAt: r.read<int>('unlocked_at'),
        );
      }
    } catch (_) {}

    return allAchievements.map((def) {
      final rec = dbMap[def.id];
      final p = rec?.progress ?? 0;
      final ua = rec?.unlockedAt ?? 0;
      return UserAchievementStatus(
        definition: def,
        progress: p,
        unlockedAt: ua > 0 ? DateTime.fromMillisecondsSinceEpoch(ua) : null,
      );
    }).toList();
  }
}

class _GemCandidate {
  final Track track;
  final int score;
  const _GemCandidate({required this.track, required this.score});
}
