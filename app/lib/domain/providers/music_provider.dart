import '../models/music_models.dart';
import '../models/quality_tier.dart';

abstract class MusicProvider {
  String get id;
  String get displayName;
  bool get isEnabled;

  Future<bool> initialize();
  Future<HomeFeed> getHomeFeed();
  Future<SearchResults> search(String query);
  Future<Track> getTrack(String id);
  Future<AudioStreamSource> getStream(String id, AudioQualityTier quality);
  Future<String?> getLyrics(String id);
  Future<List<Track>> getRelated(String id);
}
