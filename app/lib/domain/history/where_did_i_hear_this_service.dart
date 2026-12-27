import 'dart:async';
import '../../core/database/app_database.dart';
import '../models/music_models.dart';

/// Represents a contiguous listening session (events within 30 mins).
class ListeningSession {
  final String id;
  final DateTime startTime;
  final DateTime endTime;
  final List<ListeningEvent> events;
  final String? primaryContext;

  ListeningSession({
    required this.id,
    required this.startTime,
    required this.endTime,
    required this.events,
    this.primaryContext,
  });

  int get trackCount => events.length;

  int get totalDwellSeconds =>
      events.fold(0, (sum, e) => sum + (e.dwellSeconds > 0 ? e.dwellSeconds : 180));

  String get timeLabel {
    final now = DateTime.now();
    final diff = now.difference(startTime);
    if (diff.inDays == 0 && now.day == startTime.day) {
      final hour = startTime.hour;
      final period = hour < 12 ? 'Morning' : (hour < 17 ? 'Afternoon' : (hour < 21 ? 'Evening' : 'Night'));
      return 'Today $period • ${_formatHour(startTime)}';
    } else if (diff.inDays <= 1 || (now.day - startTime.day == 1 && diff.inHours < 36)) {
      final hour = startTime.hour;
      final period = hour < 12 ? 'Morning' : (hour < 17 ? 'Afternoon' : (hour < 21 ? 'Evening' : 'Night'));
      return 'Yesterday $period • ${_formatHour(startTime)}';
    } else {
      return '${_weekdayName(startTime.weekday)}, ${startTime.day}/${startTime.month} • ${_formatHour(startTime)}';
    }
  }

  static String _formatHour(DateTime dt) {
    final h = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
    final m = dt.minute.toString().padLeft(2, '0');
    final ampm = dt.hour >= 12 ? 'PM' : 'AM';
    return '$h:$m $ampm';
  }

  static String _weekdayName(int weekday) {
    switch (weekday) {
      case DateTime.monday: return 'Monday';
      case DateTime.tuesday: return 'Tuesday';
      case DateTime.wednesday: return 'Wednesday';
      case DateTime.thursday: return 'Thursday';
      case DateTime.friday: return 'Friday';
      case DateTime.saturday: return 'Saturday';
      case DateTime.sunday: return 'Sunday';
      default: return '';
    }
  }

  List<Track> toTracks() {
    return events.map<Track>((e) => Track(
      id: e.trackId,
      title: e.title,
      artistName: e.artistName,
      albumName: e.albumName ?? 'Single',
      coverUrl: e.coverUrl,
      durationMs: e.durationMs > 0 ? e.durationMs : 180000,
      sourceProviderId: e.sourceProviderId,
      isLossless: true,
    )).toList();
  }
}

/// Snapshot of an old queue for historical recovery.
class HistoricalQueueSnapshot {
  final String id;
  final DateTime timestamp;
  final String contextTitle;
  final List<Track> tracks;

  HistoricalQueueSnapshot({
    required this.id,
    required this.timestamp,
    required this.contextTitle,
    required this.tracks,
  });

  int get trackCount => tracks.length;

  String get timeLabel {
    final now = DateTime.now();
    final diff = now.difference(timestamp);
    if (diff.inDays == 0 && now.day == timestamp.day) {
      return 'Today • ${_formatTime(timestamp)}';
    } else if (diff.inDays <= 1 || (now.day - timestamp.day == 1 && diff.inHours < 36)) {
      return 'Yesterday • ${_formatTime(timestamp)}';
    } else {
      return '${timestamp.day}/${timestamp.month}/${timestamp.year} • ${_formatTime(timestamp)}';
    }
  }

  static String _formatTime(DateTime dt) {
    final h = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
    final m = dt.minute.toString().padLeft(2, '0');
    final ampm = dt.hour >= 12 ? 'PM' : 'AM';
    return '$h:$m $ampm';
  }
}

/// A matched song with frequency information and clue explanations.
class ClueSearchResult {
  final ListeningEvent event;
  final int totalListenCount;
  final DateTime lastListened;
  final String clueMatchReason;

  ClueSearchResult({
    required this.event,
    required this.totalListenCount,
    required this.lastListened,
    required this.clueMatchReason,
  });

  Track toTrack() {
    return Track(
      id: event.trackId,
      title: event.title,
      artistName: event.artistName,
      albumName: event.albumName ?? 'Single',
      coverUrl: event.coverUrl,
      durationMs: event.durationMs > 0 ? event.durationMs : 180000,
      sourceProviderId: event.sourceProviderId,
      isLossless: true,
    );
  }
}

/// Date range filter enum.
enum ClueDateFilter {
  allTime,
  today,
  yesterday,
  thisWeek,
  lastWeek,
  thisMonth,
}

/// Service that parses natural language listening clues and queries history.
class WhereDidIHearThisService {
  final AppDatabase database;
  static final List<HistoricalQueueSnapshot> _queueSnapshots = [];

  WhereDidIHearThisService({required this.database});

  /// Captures a queue snapshot for historical queue recovery.
  static void recordQueueSnapshot({
    required String contextTitle,
    required List<Track> tracks,
  }) {
    if (tracks.isEmpty) return;
    // Don't duplicate if identical to last snapshot within 5 mins
    if (_queueSnapshots.isNotEmpty) {
      final last = _queueSnapshots.first;
      final diff = DateTime.now().difference(last.timestamp);
      if (diff.inMinutes < 5 && last.tracks.length == tracks.length) {
        return;
      }
    }
    _queueSnapshots.insert(
      0,
      HistoricalQueueSnapshot(
        id: 'q_${DateTime.now().millisecondsSinceEpoch}',
        timestamp: DateTime.now(),
        contextTitle: contextTitle.isNotEmpty ? contextTitle : 'Listening Queue',
        tracks: List.unmodifiable(tracks),
      ),
    );
    // Keep last 30 snapshots
    if (_queueSnapshots.length > 30) {
      _queueSnapshots.removeLast();
    }
  }

  List<HistoricalQueueSnapshot> getSavedQueueSnapshots() {
    return List.unmodifiable(_queueSnapshots);
  }

  /// Parses natural clues and returns matching songs with listening frequency.
  Future<List<ClueSearchResult>> searchWithClues({
    required String query,
    ClueDateFilter dateFilter = ClueDateFilter.allTime,
    String? artistFilter,
    String? albumFilter,
    String? contextFilter,
  }) async {
    final allEvents = await database.getAllListeningHistory();
    if (allEvents.isEmpty) return [];

    // Calculate frequency statistics per trackId
    final Map<String, int> playCounts = {};
    final Map<String, DateTime> lastPlayedMap = {};
    for (final e in allEvents) {
      playCounts[e.trackId] = (playCounts[e.trackId] ?? 0) + 1;
      if (!lastPlayedMap.containsKey(e.trackId) || e.timestamp.isAfter(lastPlayedMap[e.trackId]!)) {
        lastPlayedMap[e.trackId] = e.timestamp;
      }
    }

    final now = DateTime.now();
    final cleanQuery = query.trim().toLowerCase();

    // 1. Detect Clue Type & Time Boundaries
    DateTime? startTime;
    DateTime? endTime;
    bool requiresFrequentNotRecent = false;
    String clueExplanation = 'Listening history match';

    // Parse natural language temporal keywords
    if (cleanQuery.contains('yesterday evening') || cleanQuery.contains('yesterday night')) {
      final yesterday = now.subtract(const Duration(days: 1));
      startTime = DateTime(yesterday.year, yesterday.month, yesterday.day, 17, 0);
      endTime = DateTime(yesterday.year, yesterday.month, yesterday.day, 23, 59, 59);
      clueExplanation = 'Played yesterday evening (5 PM – 12 AM)';
    } else if (cleanQuery.contains('yesterday morning')) {
      final yesterday = now.subtract(const Duration(days: 1));
      startTime = DateTime(yesterday.year, yesterday.month, yesterday.day, 5, 0);
      endTime = DateTime(yesterday.year, yesterday.month, yesterday.day, 12, 0);
      clueExplanation = 'Played yesterday morning (5 AM – 12 PM)';
    } else if (cleanQuery.contains('yesterday afternoon')) {
      final yesterday = now.subtract(const Duration(days: 1));
      startTime = DateTime(yesterday.year, yesterday.month, yesterday.day, 12, 0);
      endTime = DateTime(yesterday.year, yesterday.month, yesterday.day, 17, 0);
      clueExplanation = 'Played yesterday afternoon (12 PM – 5 PM)';
    } else if (cleanQuery.contains('yesterday')) {
      final yesterday = now.subtract(const Duration(days: 1));
      startTime = DateTime(yesterday.year, yesterday.month, yesterday.day, 0, 0);
      endTime = DateTime(yesterday.year, yesterday.month, yesterday.day, 23, 59, 59);
      clueExplanation = 'Played yesterday';
    } else if (cleanQuery.contains('this morning') || cleanQuery.contains('today morning')) {
      startTime = DateTime(now.year, now.month, now.day, 5, 0);
      endTime = DateTime(now.year, now.month, now.day, 12, 0);
      clueExplanation = 'Played this morning (5 AM – 12 PM)';
    } else if (cleanQuery.contains('last sunday')) {
      final daysToSunday = (now.weekday % 7 == 0) ? 7 : now.weekday;
      final lastSunday = now.subtract(Duration(days: daysToSunday));
      startTime = DateTime(lastSunday.year, lastSunday.month, lastSunday.day, 0, 0);
      endTime = DateTime(lastSunday.year, lastSunday.month, lastSunday.day, 23, 59, 59);
      clueExplanation = 'Played last Sunday';
    } else if (cleanQuery.contains('last weekend')) {
      final daysToSaturday = (now.weekday == DateTime.saturday) ? 7 : (now.weekday + 1) % 7 + 1;
      final lastSat = now.subtract(Duration(days: daysToSaturday));
      startTime = DateTime(lastSat.year, lastSat.month, lastSat.day, 0, 0);
      endTime = DateTime(lastSat.year, lastSat.month, lastSat.day + 1, 23, 59, 59);
      clueExplanation = 'Played last weekend';
    } else if (cleanQuery.contains('around diwali') || cleanQuery.contains('diwali')) {
      // Diwali 2026 / late autumn festival season window (mid-October to mid-November)
      startTime = DateTime(now.year, 10, 20);
      endTime = DateTime(now.year, 11, 20, 23, 59, 59);
      clueExplanation = 'Played around Diwali season';
    } else if (cleanQuery.contains('frequently') && (cleanQuery.contains('not recently') || cleanQuery.contains("haven't played") || cleanQuery.contains('havent played'))) {
      requiresFrequentNotRecent = true;
      clueExplanation = 'Frequently played (>2 times) but inactive past 4 days';
    } else if (cleanQuery.contains('last week')) {
      startTime = now.subtract(const Duration(days: 14));
      endTime = now.subtract(const Duration(days: 7));
      clueExplanation = 'Played last week';
    }

    // Apply explicit DateFilter overrides if set
    switch (dateFilter) {
      case ClueDateFilter.today:
        startTime = DateTime(now.year, now.month, now.day, 0, 0);
        endTime = DateTime(now.year, now.month, now.day, 23, 59, 59);
        break;
      case ClueDateFilter.yesterday:
        final y = now.subtract(const Duration(days: 1));
        startTime = DateTime(y.year, y.month, y.day, 0, 0);
        endTime = DateTime(y.year, y.month, y.day, 23, 59, 59);
        break;
      case ClueDateFilter.thisWeek:
        startTime = now.subtract(Duration(days: now.weekday - 1));
        endTime = now;
        break;
      case ClueDateFilter.lastWeek:
        startTime = now.subtract(const Duration(days: 14));
        endTime = now.subtract(const Duration(days: 7));
        break;
      case ClueDateFilter.thisMonth:
        startTime = DateTime(now.year, now.month, 1);
        endTime = now;
        break;
      case ClueDateFilter.allTime:
        break;
    }

    // Extract search text terms (removing temporal clue phrases)
    String keywordQuery = cleanQuery
        .replaceAll('that song i played', '')
        .replaceAll('songs i listened to', '')
        .replaceAll('that artist i played', '')
        .replaceAll('songs i frequently listened to but haven\'t played recently', '')
        .replaceAll('songs i frequently listened to but havent played recently', '')
        .replaceAll('yesterday evening', '')
        .replaceAll('yesterday morning', '')
        .replaceAll('yesterday afternoon', '')
        .replaceAll('yesterday night', '')
        .replaceAll('yesterday', '')
        .replaceAll('last sunday', '')
        .replaceAll('around diwali', '')
        .replaceAll('last weekend', '')
        .replaceAll('last week', '')
        .trim();

    // Filter events
    final List<ListeningEvent> matchedEvents = [];
    final Set<String> seenTracksInResult = {};

    for (final event in allEvents) {
      // Time boundary check
      if (startTime != null && event.timestamp.isBefore(startTime)) continue;
      if (endTime != null && event.timestamp.isAfter(endTime)) continue;

      // Frequent but not recent check
      if (requiresFrequentNotRecent) {
        final count = playCounts[event.trackId] ?? 0;
        final last = lastPlayedMap[event.trackId] ?? event.timestamp;
        final daysSinceLast = now.difference(last).inDays;
        if (count < 2 || daysSinceLast < 4) continue;
      }

      // Keyword search check (if any search term remains)
      if (keywordQuery.isNotEmpty) {
        final matchesTitle = event.title.toLowerCase().contains(keywordQuery);
        final matchesArtist = event.artistName.toLowerCase().contains(keywordQuery);
        final matchesAlbum = (event.albumName ?? '').toLowerCase().contains(keywordQuery);
        if (!matchesTitle && !matchesArtist && !matchesAlbum) continue;
      }

      // Explicit Filters
      if (artistFilter != null && artistFilter.isNotEmpty &&
          !event.artistName.toLowerCase().contains(artistFilter.toLowerCase())) {
        continue;
      }
      if (albumFilter != null && albumFilter.isNotEmpty &&
          !(event.albumName ?? '').toLowerCase().contains(albumFilter.toLowerCase())) {
        continue;
      }
      if (contextFilter != null && contextFilter.isNotEmpty &&
          !(event.context ?? '').toLowerCase().contains(contextFilter.toLowerCase())) {
        continue;
      }

      if (seenTracksInResult.add(event.trackId)) {
        matchedEvents.add(event);
      }
    }

    // Sort by frequency or recency
    matchedEvents.sort((a, b) {
      if (requiresFrequentNotRecent) {
        final countA = playCounts[a.trackId] ?? 0;
        final countB = playCounts[b.trackId] ?? 0;
        return countB.compareTo(countA);
      }
      return b.timestamp.compareTo(a.timestamp);
    });

    return matchedEvents.map((e) {
      final total = playCounts[e.trackId] ?? 1;
      final last = lastPlayedMap[e.trackId] ?? e.timestamp;
      return ClueSearchResult(
        event: e,
        totalListenCount: total,
        lastListened: last,
        clueMatchReason: clueExplanation,
      );
    }).toList();
  }

  /// Groups listening history into contiguous sessions (events within 30 mins).
  Future<List<ListeningSession>> getListeningSessions({int limit = 15}) async {
    final allEvents = await database.getAllListeningHistory();
    if (allEvents.isEmpty) return [];

    // Sort chronological ascending to cluster into sessions
    final sorted = List<ListeningEvent>.from(allEvents)
      ..sort((a, b) => a.timestamp.compareTo(b.timestamp));

    final List<ListeningSession> sessions = [];
    List<ListeningEvent> currentCluster = [];

    for (final event in sorted) {
      if (currentCluster.isEmpty) {
        currentCluster.add(event);
      } else {
        final prev = currentCluster.last;
        final gap = event.timestamp.difference(prev.timestamp).inMinutes.abs();
        if (gap <= 35) {
          currentCluster.add(event);
        } else {
          // Finalize previous session
          sessions.add(ListeningSession(
            id: 'sess_${currentCluster.first.timestamp.millisecondsSinceEpoch}',
            startTime: currentCluster.first.timestamp,
            endTime: currentCluster.last.timestamp,
            events: List.unmodifiable(currentCluster),
            primaryContext: currentCluster.first.context,
          ));
          currentCluster = [event];
        }
      }
    }

    if (currentCluster.isNotEmpty) {
      sessions.add(ListeningSession(
        id: 'sess_${currentCluster.first.timestamp.millisecondsSinceEpoch}',
        startTime: currentCluster.first.timestamp,
        endTime: currentCluster.last.timestamp,
        events: List.unmodifiable(currentCluster),
        primaryContext: currentCluster.first.context,
      ));
    }

    // Return most recent sessions first
    sessions.sort((a, b) => b.startTime.compareTo(a.startTime));
    return sessions.take(limit).toList();
  }
}
