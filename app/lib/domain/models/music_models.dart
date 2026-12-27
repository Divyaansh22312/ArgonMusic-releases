class Track {
  final String id;
  final String title;
  final String artistName;
  final String albumName;
  final int durationMs;
  final String? coverUrl;
  final String sourceProviderId; // 'local', 'subsonic', 'youtube'
  final bool isLossless;
  final String? codec;
  final int? sampleRate;
  final int? bitDepth;
  final int? bitrateKbps;
  final String? localPath;
  final int? trackNumber;
  final int? playCount;
  final String? musicVideoType;
  final bool isVerifiedArtist;
  final int? catalogRank;
  final bool isTopResultCard;
  final bool isExplicit;
  final int? cueStartMs;
  final int? cueEndMs;

  const Track({
    required this.id,
    required this.title,
    required this.artistName,
    required this.albumName,
    required this.durationMs,
    this.coverUrl,
    required this.sourceProviderId,
    this.isLossless = false,
    this.codec,
    this.sampleRate,
    this.bitDepth,
    this.bitrateKbps,
    this.localPath,
    this.trackNumber,
    this.playCount,
    this.musicVideoType,
    this.isVerifiedArtist = false,
    this.catalogRank,
    this.isTopResultCard = false,
    this.isExplicit = false,
    this.cueStartMs,
    this.cueEndMs,
  });

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Track && runtimeType == other.runtimeType && id == other.id;

  @override
  int get hashCode => id.hashCode;

  String get formattedDuration => DurationParser.format(durationMs);

  Track copyWith({
    String? id,
    String? title,
    String? artistName,
    String? albumName,
    int? durationMs,
    String? coverUrl,
    String? sourceProviderId,
    bool? isLossless,
    String? codec,
    int? sampleRate,
    int? bitDepth,
    int? bitrateKbps,
    String? localPath,
    int? trackNumber,
    int? playCount,
    String? musicVideoType,
    bool? isVerifiedArtist,
    int? catalogRank,
    bool? isTopResultCard,
    bool? isExplicit,
    int? cueStartMs,
    int? cueEndMs,
  }) {
    return Track(
      id: id ?? this.id,
      title: title ?? this.title,
      artistName: artistName ?? this.artistName,
      albumName: albumName ?? this.albumName,
      durationMs: durationMs ?? this.durationMs,
      coverUrl: coverUrl ?? this.coverUrl,
      sourceProviderId: sourceProviderId ?? this.sourceProviderId,
      isLossless: isLossless ?? this.isLossless,
      codec: codec ?? this.codec,
      sampleRate: sampleRate ?? this.sampleRate,
      bitDepth: bitDepth ?? this.bitDepth,
      bitrateKbps: bitrateKbps ?? this.bitrateKbps,
      localPath: localPath ?? this.localPath,
      trackNumber: trackNumber ?? this.trackNumber,
      playCount: playCount ?? this.playCount,
      musicVideoType: musicVideoType ?? this.musicVideoType,
      isVerifiedArtist: isVerifiedArtist ?? this.isVerifiedArtist,
      catalogRank: catalogRank ?? this.catalogRank,
      isTopResultCard: isTopResultCard ?? this.isTopResultCard,
      isExplicit: isExplicit ?? this.isExplicit,
      cueStartMs: cueStartMs ?? this.cueStartMs,
      cueEndMs: cueEndMs ?? this.cueEndMs,
    );
  }

  Map<String, dynamic> toJson() => {
    'type': 'track',
    'id': id,
    'title': title,
    'artistName': artistName,
    'albumName': albumName,
    'durationMs': durationMs,
    'coverUrl': coverUrl,
    'sourceProviderId': sourceProviderId,
    'isLossless': isLossless,
    'codec': codec,
    'sampleRate': sampleRate,
    'bitDepth': bitDepth,
    'bitrateKbps': bitrateKbps,
    'localPath': localPath,
    'trackNumber': trackNumber,
  };

  factory Track.fromJson(Map<String, dynamic> json) => Track(
    id: json['id'] as String,
    title: json['title'] as String,
    artistName: json['artistName'] as String,
    albumName: json['albumName'] as String,
    durationMs: DurationParser.parse(json['durationMs']),
    coverUrl: json['coverUrl'] as String?,
    sourceProviderId: json['sourceProviderId'] as String,
    isLossless: json['isLossless'] as bool? ?? false,
    codec: json['codec'] as String?,
    sampleRate: json['sampleRate'] as int?,
    bitDepth: json['bitDepth'] as int?,
    bitrateKbps: json['bitrateKbps'] as int?,
    localPath: json['localPath'] as String?,
    trackNumber: json['trackNumber'] as int?,
  );
}

class DurationParser {
  /// Parses durations in formats:
  /// - "m:ss" (e.g. "3:25" -> 205,000ms)
  /// - "mm:ss" (e.g. "0:45" -> 45,000ms)
  /// - "h:mm:ss" (e.g. "1:02:10" -> 3,730,000ms)
  /// - Numeric integer / string milliseconds (e.g. approxDurationMs: "205000" -> 205,000ms)
  /// - Numeric seconds (e.g. lengthSeconds: "205" or 205 -> 205,000ms)
  /// Returns 0 for missing, empty, or live streams ("LIVE", "Live").
  static int parse(dynamic value) {
    if (value == null) return 0;
    if (value is int) {
      if (value <= 0) return 0;
      if (value < 3600) {
        return value * 1000;
      }
      return value;
    }

    final s = value.toString().trim();
    if (s.isEmpty) return 0;

    final lower = s.toLowerCase();
    if (lower == 'live' || lower.startsWith('live ') || lower.endsWith(' live')) {
      return 0;
    }

    // Check for "m:ss" or "h:mm:ss" format, which may appear with bullets e.g. "• 3:25"
    if (s.contains(':')) {
      final match = RegExp(r'(?:(\d{1,2}):)?(\d{1,2}):(\d{2})').firstMatch(s);
      if (match != null) {
        final hoursStr = match.group(1);
        final minsStr = match.group(2);
        final secsStr = match.group(3);

        final mins = int.tryParse(minsStr ?? '') ?? 0;
        final secs = int.tryParse(secsStr ?? '') ?? 0;
        final hours = hoursStr != null ? (int.tryParse(hoursStr) ?? 0) : 0;

        if (secs < 60 && (hours == 0 || mins < 60)) {
          return (hours * 3600 + mins * 60 + secs) * 1000;
        }
      }
    }

    // Pure numeric string
    final numVal = int.tryParse(s);
    if (numVal != null && numVal > 0) {
      if (numVal < 3600) {
        return numVal * 1000;
      }
      return numVal;
    }

    return 0;
  }

  /// Formats milliseconds into standard "m:ss" or "h:mm:ss"
  static String format(int durationMs) {
    if (durationMs <= 0) return "0:00";
    final totalSec = durationMs ~/ 1000;
    final hours = totalSec ~/ 3600;
    final remSec = totalSec % 3600;
    final mins = remSec ~/ 60;
    final secs = remSec % 60;

    if (hours > 0) {
      return "$hours:${mins.toString().padLeft(2, '0')}:${secs.toString().padLeft(2, '0')}";
    }
    return "$mins:${secs.toString().padLeft(2, '0')}";
  }
}

enum PlaybackContextType {
  album,
  playlist,
  artist,
  search,
  radio,
  downloads,
}

class PlaybackContext {
  final PlaybackContextType type;
  final String title;

  const PlaybackContext({
    this.type = PlaybackContextType.search,
    this.title = '',
  });

  String get typeLabel {
    switch (type) {
      case PlaybackContextType.album:
        return 'PLAYING FROM ALBUM';
      case PlaybackContextType.playlist:
        return 'PLAYING FROM PLAYLIST';
      case PlaybackContextType.artist:
        return 'PLAYING FROM ARTIST';
      case PlaybackContextType.search:
        return 'PLAYING FROM SEARCH';
      case PlaybackContextType.radio:
        return 'PLAYING FROM RADIO';
      case PlaybackContextType.downloads:
        return 'PLAYING FROM DOWNLOADS';
    }
  }

  static bool isSeparator(String s) {
    final t = s.trim();
    return t.isEmpty ||
        t == '&' ||
        t == ',' ||
        t == '•' ||
        t == '·' ||
        t == '|' ||
        t == '/' ||
        t == '-' ||
        t == '–' ||
        t == '—' ||
        t == '+' ||
        t.toLowerCase() == 'streaming';
  }
}

class Album {
  final String id;
  final String title;
  final String artistName;
  final String? artistId;
  final String? coverUrl;
  final int? releaseYear;
  final int? trackCount;
  final String? genre;
  final String? description;
  final String? albumType;
  final bool isExplicit;
  final String sourceProviderId;
  final int? catalogRank;
  final bool isTopResultCard;

  const Album({
    required this.id,
    required this.title,
    required this.artistName,
    this.artistId,
    this.coverUrl,
    this.releaseYear,
    this.trackCount,
    this.genre,
    this.description,
    this.albumType,
    this.isExplicit = false,
    required this.sourceProviderId,
    this.catalogRank,
    this.isTopResultCard = false,
  });

  Album copyWith({
    String? id,
    String? title,
    String? artistName,
    String? artistId,
    String? coverUrl,
    int? releaseYear,
    int? trackCount,
    String? genre,
    String? description,
    String? albumType,
    bool? isExplicit,
    String? sourceProviderId,
  }) {
    return Album(
      id: id ?? this.id,
      title: title ?? this.title,
      artistName: artistName ?? this.artistName,
      artistId: artistId ?? this.artistId,
      coverUrl: coverUrl ?? this.coverUrl,
      releaseYear: releaseYear ?? this.releaseYear,
      trackCount: trackCount ?? this.trackCount,
      genre: genre ?? this.genre,
      description: description ?? this.description,
      albumType: albumType ?? this.albumType,
      isExplicit: isExplicit ?? this.isExplicit,
      sourceProviderId: sourceProviderId ?? this.sourceProviderId,
    );
  }

  Map<String, dynamic> toJson() => {
    'type': 'album',
    'id': id,
    'title': title,
    'artistName': artistName,
    if (artistId != null) 'artistId': artistId,
    'coverUrl': coverUrl,
    'releaseYear': releaseYear,
    'trackCount': trackCount,
    if (genre != null) 'genre': genre,
    if (description != null) 'description': description,
    if (albumType != null) 'albumType': albumType,
    if (isExplicit) 'isExplicit': isExplicit,
    'sourceProviderId': sourceProviderId,
  };

  factory Album.fromJson(Map<String, dynamic> json) => Album(
    id: json['id'] as String? ?? '',
    title: json['title'] as String? ?? '',
    artistName: json['artistName'] as String? ?? '',
    artistId: json['artistId'] as String?,
    coverUrl: json['coverUrl'] as String?,
    releaseYear: json['releaseYear'] as int?,
    trackCount: json['trackCount'] as int?,
    genre: json['genre'] as String?,
    description: json['description'] as String?,
    albumType: json['albumType'] as String?,
    isExplicit: json['isExplicit'] as bool? ?? false,
    sourceProviderId: json['sourceProviderId'] as String? ?? 'unknown',
  );
}

class AlbumPageData {
  final Album album;
  final List<Track> tracks;

  const AlbumPageData({
    required this.album,
    this.tracks = const [],
  });
}

class Artist {
  final String id;
  final String name;
  final String? avatarUrl;
  final String? description;
  final String sourceProviderId;
  final int? monthlyAudience;
  final bool isVerified;
  final int? catalogRank;
  final bool isTopResultCard;

  const Artist({
    required this.id,
    required this.name,
    this.avatarUrl,
    this.description,
    this.sourceProviderId = 'ytm',
    this.monthlyAudience,
    this.isVerified = false,
    this.catalogRank,
    this.isTopResultCard = false,
  });

  Map<String, dynamic> toJson() => {
    'type': 'artist',
    'id': id,
    'name': name,
    'avatarUrl': avatarUrl,
    'description': description,
    'sourceProviderId': sourceProviderId,
  };

  factory Artist.fromJson(Map<String, dynamic> json) => Artist(
    id: json['id'] as String? ?? '',
    name: json['name'] as String? ?? '',
    avatarUrl: json['avatarUrl'] as String?,
    description: json['description'] as String?,
    sourceProviderId: json['sourceProviderId'] as String? ?? 'unknown',
  );
}

class ArtistPageData {
  final String name;
  final String? avatarUrl;
  final String? bannerUrl;
  final String? audienceSize;
  final String? bio;
  final List<Track> popularSongs;
  final List<Track> videos;
  final List<Album> albums;
  final List<Album> singlesAndEps;
  final List<Playlist> playlists;
  final List<Artist> relatedArtists;
  final String? albumsBrowseId;
  final String? albumsParams;
  final String? singlesBrowseId;
  final String? singlesParams;

  const ArtistPageData({
    required this.name,
    this.avatarUrl,
    this.bannerUrl,
    this.audienceSize,
    this.bio,
    this.popularSongs = const [],
    this.videos = const [],
    this.albums = const [],
    this.singlesAndEps = const [],
    this.playlists = const [],
    this.relatedArtists = const [],
    this.albumsBrowseId,
    this.albumsParams,
    this.singlesBrowseId,
    this.singlesParams,
  });
}

class Playlist {
  final String id;
  final String title;
  final String? description;
  final String? coverUrl;
  final List<String> coverUrls;
  final int? trackCount;
  final String? ownerName;
  final String sourceProviderId;
  final List<Track>? tracks;
  final bool isAiGenerated;
  final String? mixVibe;

  const Playlist({
    required this.id,
    required this.title,
    this.description,
    this.coverUrl,
    this.coverUrls = const [],
    this.trackCount,
    this.ownerName,
    required this.sourceProviderId,
    this.tracks,
    this.isAiGenerated = false,
    this.mixVibe,
  });

  Playlist copyWith({
    String? id,
    String? title,
    String? description,
    String? coverUrl,
    List<String>? coverUrls,
    int? trackCount,
    String? ownerName,
    String? sourceProviderId,
    List<Track>? tracks,
    bool? isAiGenerated,
    String? mixVibe,
  }) {
    return Playlist(
      id: id ?? this.id,
      title: title ?? this.title,
      description: description ?? this.description,
      coverUrl: coverUrl ?? this.coverUrl,
      coverUrls: coverUrls ?? this.coverUrls,
      trackCount: trackCount ?? this.trackCount,
      ownerName: ownerName ?? this.ownerName,
      sourceProviderId: sourceProviderId ?? this.sourceProviderId,
      tracks: tracks ?? this.tracks,
      isAiGenerated: isAiGenerated ?? this.isAiGenerated,
      mixVibe: mixVibe ?? this.mixVibe,
    );
  }

  Map<String, dynamic> toJson() => {
    'type': 'playlist',
    'id': id,
    'title': title,
    'description': description,
    'coverUrl': coverUrl,
    if (coverUrls.isNotEmpty) 'coverUrls': coverUrls,
    'trackCount': trackCount,
    'ownerName': ownerName,
    'sourceProviderId': sourceProviderId,
    if (tracks != null) 'tracks': tracks!.map((t) => t.toJson()).toList(),
    if (isAiGenerated) 'isAiGenerated': isAiGenerated,
    if (mixVibe != null) 'mixVibe': mixVibe,
  };

  factory Playlist.fromJson(Map<String, dynamic> json) => Playlist(
    id: json['id'] as String? ?? '',
    title: json['title'] as String? ?? '',
    description: json['description'] as String?,
    coverUrl: json['coverUrl'] as String?,
    coverUrls: (json['coverUrls'] as List<dynamic>?)
            ?.map((e) => e.toString())
            .toList() ??
        const [],
    trackCount: json['trackCount'] as int?,
    ownerName: json['ownerName'] as String?,
    sourceProviderId: json['sourceProviderId'] as String? ?? 'unknown',
    tracks: (json['tracks'] as List<dynamic>?)
        ?.map((t) => Track.fromJson(t as Map<String, dynamic>))
        .toList(),
    isAiGenerated: json['isAiGenerated'] as bool? ?? false,
    mixVibe: json['mixVibe'] as String?,
  );
}

class LyricMatchResult {
  final Track track;
  final String matchedSnippet;
  final String sourceLabel;
  final double confidence;

  const LyricMatchResult({
    required this.track,
    required this.matchedSnippet,
    required this.sourceLabel,
    required this.confidence,
  });

  Map<String, dynamic> toJson() => {
        'track': track.toJson(),
        'matchedSnippet': matchedSnippet,
        'sourceLabel': sourceLabel,
        'confidence': confidence,
      };
}

class SearchResults {
  final List<Track> tracks;
  final List<Album> albums;
  final List<Artist> artists;
  final List<Playlist> playlists;
  final List<Track> videos;
  final List<LyricMatchResult> lyricMatches;
  final String? topResultHint;
  final String? topResultId;
  final String? didYouMean;
  final List<String> suggestions;

  const SearchResults({
    this.tracks = const [],
    this.albums = const [],
    this.artists = const [],
    this.playlists = const [],
    this.videos = const [],
    this.lyricMatches = const [],
    this.topResultHint,
    this.topResultId,
    this.didYouMean,
    this.suggestions = const [],
  });

  SearchResults copyWith({
    List<Track>? tracks,
    List<Album>? albums,
    List<Artist>? artists,
    List<Playlist>? playlists,
    List<Track>? videos,
    List<LyricMatchResult>? lyricMatches,
    String? topResultHint,
    String? topResultId,
    String? didYouMean,
    List<String>? suggestions,
  }) {
    return SearchResults(
      tracks: tracks ?? this.tracks,
      albums: albums ?? this.albums,
      artists: artists ?? this.artists,
      playlists: playlists ?? this.playlists,
      videos: videos ?? this.videos,
      lyricMatches: lyricMatches ?? this.lyricMatches,
      topResultHint: topResultHint ?? this.topResultHint,
      topResultId: topResultId ?? this.topResultId,
      didYouMean: didYouMean ?? this.didYouMean,
      suggestions: suggestions ?? this.suggestions,
    );
  }
}

class HomeSection {
  final String title;
  final List<dynamic> items; // Tracks, Albums, or Playlists

  const HomeSection({
    required this.title,
    required this.items,
  });

  Map<String, dynamic> toJson() => {
    'title': title,
    'items': items.map((item) {
      if (item is Track) return item.toJson();
      if (item is Album) return item.toJson();
      if (item is Artist) return item.toJson();
      if (item is Playlist) return item.toJson();
      return <String, dynamic>{};
    }).toList(),
  };

  factory HomeSection.fromJson(Map<String, dynamic> json) {
    final rawItems = json['items'] as List<dynamic>? ?? [];
    final items = <dynamic>[];
    for (final raw in rawItems) {
      if (raw is! Map<String, dynamic>) continue;
      final type = raw['type'] as String?;
      if (type == 'album') {
        items.add(Album.fromJson(raw));
      } else if (type == 'artist') {
        items.add(Artist.fromJson(raw));
      } else if (type == 'playlist') {
        items.add(Playlist.fromJson(raw));
      } else {
        items.add(Track.fromJson(raw));
      }
    }
    return HomeSection(
      title: json['title'] as String? ?? '',
      items: items,
    );
  }
}

class HomeFeed {
  final List<HomeSection> sections;

  const HomeFeed({this.sections = const []});

  Map<String, dynamic> toJson() => {
    'sections': sections.map((s) => s.toJson()).toList(),
  };

  factory HomeFeed.fromJson(Map<String, dynamic> json) {
    final rawSections = json['sections'] as List<dynamic>? ?? [];
    return HomeFeed(
      sections: rawSections
          .whereType<Map<String, dynamic>>()
          .map((s) => HomeSection.fromJson(s))
          .toList(),
    );
  }
}

class AudioStreamSource {
  final String url;
  final bool isLocalFile;
  final String codec; // 'flac', 'opus', 'aac', 'alac', 'wav'
  final int bitrateKbps;
  final int sampleRate;
  final int bitDepth;
  final bool isLossless;
  final int? durationMs;
  final Map<String, String>? httpHeaders;

  const AudioStreamSource({
    required this.url,
    required this.isLocalFile,
    required this.codec,
    required this.bitrateKbps,
    required this.sampleRate,
    required this.bitDepth,
    required this.isLossless,
    this.durationMs,
    this.httpHeaders,
  });
}

enum QueueSectionType {
  nowPlaying,
  nextInQueue,
  contextQueue,
  autoplay,
}

class QueueSection {
  final QueueSectionType type;
  final String title;
  final List<Track> tracks;
  final List<int> globalIndices;

  const QueueSection({
    required this.type,
    required this.title,
    required this.tracks,
    required this.globalIndices,
  });

  bool get isAutoplay => type == QueueSectionType.autoplay;
}
