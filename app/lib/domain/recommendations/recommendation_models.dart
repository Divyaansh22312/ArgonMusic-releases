import '../models/music_models.dart';

enum RecommendationEngineType {
  relatedTracks,
  topArtistSeed,
  tasteSeed,
  timeOfDay,
  localLibraryNeighbor,
  dailyMix,
  smartRadio,
  youtubeHistory,
  coldStart,
}

class CandidateTrack {
  final Track track;
  final double score;
  final String reason;
  final RecommendationEngineType engineType;

  const CandidateTrack({
    required this.track,
    this.score = 1.0,
    required this.reason,
    required this.engineType,
  });

  CandidateTrack copyWith({
    Track? track,
    double? score,
    String? reason,
    RecommendationEngineType? engineType,
  }) {
    return CandidateTrack(
      track: track ?? this.track,
      score: score ?? this.score,
      reason: reason ?? this.reason,
      engineType: engineType ?? this.engineType,
    );
  }

  Map<String, dynamic> toJson() => {
    'track': track.toJson(),
    'score': score,
    'reason': reason,
    'engineType': engineType.name,
  };

  factory CandidateTrack.fromJson(Map<String, dynamic> json) => CandidateTrack(
    track: Track.fromJson(json['track'] as Map<String, dynamic>),
    score: (json['score'] as num?)?.toDouble() ?? 1.0,
    reason: json['reason'] as String? ?? '',
    engineType: RecommendationEngineType.values.firstWhere(
      (e) => e.name == json['engineType'],
      orElse: () => RecommendationEngineType.coldStart,
    ),
  );
}

class RecommendationShelf {
  final String id;
  final String title;
  final String subtitle;
  final int iconCode;
  final List<CandidateTrack> candidates;

  const RecommendationShelf({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.iconCode,
    required this.candidates,
  });

  List<Track> get tracks => candidates.map((c) => c.track).toList();

  Playlist toPlaylist({
    String? overrideId,
    String? overrideTitle,
    String? description,
    String? mixVibe,
  }) {
    final trackList = tracks;
    final artUrls = <String>[];
    final seenArts = <String>{};
    for (final t in trackList) {
      final url = t.coverUrl?.trim() ?? '';
      if (url.isNotEmpty && seenArts.add(url)) {
        artUrls.add(url);
        if (artUrls.length >= 4) break;
      }
    }
    return Playlist(
      id: overrideId ?? id,
      title: overrideTitle ?? title,
      description: description ?? subtitle,
      coverUrls: artUrls,
      trackCount: trackList.length,
      ownerName: 'Made for You • Argon AI',
      sourceProviderId: 'ai_mix',
      tracks: trackList,
      isAiGenerated: true,
      mixVibe: mixVibe,
    );
  }
}

class TasteProfile {
  final Map<String, int> topArtists;
  final Set<String> dislikedTrackIds;
  final Set<String> dislikedArtists;
  final List<String> seedGenres;
  final int totalEventsCount;

  const TasteProfile({
    this.topArtists = const {},
    this.dislikedTrackIds = const {},
    this.dislikedArtists = const {},
    this.seedGenres = const [],
    this.totalEventsCount = 0,
  });

  bool isTrackBlacklisted(String trackId) => dislikedTrackIds.contains(trackId);

  bool isArtistBlacklisted(String artistName) =>
      dislikedArtists.contains(artistName.toLowerCase().trim());
}
