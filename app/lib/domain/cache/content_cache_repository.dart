import 'dart:convert';
import 'package:flutter/foundation.dart';
import '../../core/database/app_database.dart';
import '../models/music_models.dart';
import '../recommendations/recommendation_models.dart';

/// Top-level parser functions suitable for Flutter's `compute()` isolate execution.
HomeFeed _parseHomeFeedIsolate(String jsonStr) {
  final Map<String, dynamic> map = jsonDecode(jsonStr);
  return HomeFeed.fromJson(map);
}

String _encodeHomeFeedIsolate(HomeFeed feed) {
  return jsonEncode(feed.toJson());
}

List<CandidateTrack> _parseCandidatesIsolate(String jsonStr) {
  final List<dynamic> list = jsonDecode(jsonStr);
  return list
      .whereType<Map<String, dynamic>>()
      .map((item) => CandidateTrack.fromJson(item))
      .toList();
}

String _encodeCandidatesIsolate(List<CandidateTrack> candidates) {
  return jsonEncode(candidates.map((c) => c.toJson()).toList());
}

/// ContentCacheRepository: Manages high-performance SQLite caching for Home,
/// Shelves, Recommendations, and Genres to enable instant sub-second stale-while-revalidate startup.
class ContentCacheRepository {
  final AppDatabase database;

  ContentCacheRepository({AppDatabase? db}) : database = db ?? AppDatabase.instance;

  static const String keyHomeFeed = 'home_feed';
  static const String keyPersonalizedCandidates = 'personalized_candidates';
  static const String keyUserGenres = 'user_genres';
  static const Duration defaultTtl = Duration(days: 3);

  /// Instantly retrieves cached HomeFeed from SQLite.
  /// Runs JSON parsing in background isolate if payload is non-trivial.
  Future<HomeFeed?> getCachedHomeFeed() async {
    try {
      final jsonStr = await database.getCachedContent(keyHomeFeed);
      if (jsonStr == null || jsonStr.isEmpty) return null;

      if (jsonStr.length > 5000) {
        return await compute(_parseHomeFeedIsolate, jsonStr);
      } else {
        return _parseHomeFeedIsolate(jsonStr);
      }
    } catch (e) {
      debugPrint('[ContentCacheRepository] getCachedHomeFeed error: $e');
      return null;
    }
  }

  /// Persists fresh HomeFeed to SQLite in the background.
  Future<void> saveHomeFeed(HomeFeed feed) async {
    try {
      String jsonStr;
      if (feed.sections.isNotEmpty && feed.sections.length > 3) {
        jsonStr = await compute(_encodeHomeFeedIsolate, feed);
      } else {
        jsonStr = _encodeHomeFeedIsolate(feed);
      }
      await database.saveCachedContent(keyHomeFeed, jsonStr, ttl: defaultTtl);
    } catch (e) {
      debugPrint('[ContentCacheRepository] saveHomeFeed error: $e');
    }
  }

  /// Instantly retrieves cached personalized candidate tracks.
  Future<List<CandidateTrack>?> getCachedPersonalizedCandidates() async {
    try {
      final jsonStr = await database.getCachedContent(keyPersonalizedCandidates);
      if (jsonStr == null || jsonStr.isEmpty) return null;

      if (jsonStr.length > 5000) {
        return await compute(_parseCandidatesIsolate, jsonStr);
      } else {
        return _parseCandidatesIsolate(jsonStr);
      }
    } catch (e) {
      debugPrint('[ContentCacheRepository] getCachedPersonalizedCandidates error: $e');
      return null;
    }
  }

  /// Persists recommended candidates to SQLite cache.
  Future<void> savePersonalizedCandidates(List<CandidateTrack> candidates) async {
    try {
      final jsonStr = _encodeCandidatesIsolate(candidates);
      await database.saveCachedContent(keyPersonalizedCandidates, jsonStr, ttl: defaultTtl);
    } catch (e) {
      debugPrint('[ContentCacheRepository] savePersonalizedCandidates error: $e');
    }
  }

  /// Instantly retrieves cached user genres.
  Future<List<String>?> getCachedUserGenres() async {
    try {
      final jsonStr = await database.getCachedContent(keyUserGenres);
      if (jsonStr == null || jsonStr.isEmpty) return null;
      final decoded = jsonDecode(jsonStr);
      if (decoded is List) {
        return decoded.map((e) => e.toString()).toList();
      }
    } catch (e) {
      debugPrint('[ContentCacheRepository] getCachedUserGenres error: $e');
    }
    return null;
  }

  /// Persists user genres to SQLite cache.
  Future<void> saveUserGenres(List<String> genres) async {
    try {
      final jsonStr = jsonEncode(genres);
      await database.saveCachedContent(keyUserGenres, jsonStr, ttl: defaultTtl);
    } catch (e) {
      debugPrint('[ContentCacheRepository] saveUserGenres error: $e');
    }
  }
}
