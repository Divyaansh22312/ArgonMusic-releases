import 'music_models.dart';

/// Represents a single genre or mood tile in Onboarding or Genre Browse.
class GenreItem {
  final String title;
  final String browseId;
  final String params;
  final String category; // "Your genres", "Languages and regions", "Moods and activities", "All genres"
  final String? thumbnailUrl;

  const GenreItem({
    required this.title,
    required this.browseId,
    required this.params,
    required this.category,
    this.thumbnailUrl,
  });

  Map<String, dynamic> toJson() => {
        'title': title,
        'browseId': browseId,
        'params': params,
        'category': category,
        'thumbnailUrl': thumbnailUrl,
      };

  factory GenreItem.fromJson(Map<String, dynamic> json) => GenreItem(
        title: json['title'] as String,
        browseId: json['browseId'] as String? ?? 'FEmusic_moods_and_genres_category',
        params: json['params'] as String? ?? '',
        category: json['category'] as String? ?? 'All genres',
        thumbnailUrl: json['thumbnailUrl'] as String?,
      );

  GenreItem copyWith({
    String? title,
    String? browseId,
    String? params,
    String? category,
    String? thumbnailUrl,
  }) {
    return GenreItem(
      title: title ?? this.title,
      browseId: browseId ?? this.browseId,
      params: params ?? this.params,
      category: category ?? this.category,
      thumbnailUrl: thumbnailUrl ?? this.thumbnailUrl,
    );
  }
}

/// Rich details for a specific Genre category page.
class GenreCategoryDetails {
  final String headerTitle;
  final String? heroThumbnail;
  final List<Track> popularSongs;
  final List<Album> albums;
  final List<Playlist> playlists;
  final List<Artist> artists;
  final List<String> relatedChips;

  const GenreCategoryDetails({
    required this.headerTitle,
    this.heroThumbnail,
    this.popularSongs = const [],
    this.albums = const [],
    this.playlists = const [],
    this.artists = const [],
    this.relatedChips = const [],
  });

  GenreCategoryDetails copyWith({
    String? headerTitle,
    String? heroThumbnail,
    List<Track>? popularSongs,
    List<Album>? albums,
    List<Playlist>? playlists,
    List<Artist>? artists,
    List<String>? relatedChips,
  }) {
    return GenreCategoryDetails(
      headerTitle: headerTitle ?? this.headerTitle,
      heroThumbnail: heroThumbnail ?? this.heroThumbnail,
      popularSongs: popularSongs ?? this.popularSongs,
      albums: albums ?? this.albums,
      playlists: playlists ?? this.playlists,
      artists: artists ?? this.artists,
      relatedChips: relatedChips ?? this.relatedChips,
    );
  }
}
