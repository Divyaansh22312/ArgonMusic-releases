import 'dart:math' as math;
import '../models/music_models.dart';
import 'search_normalizer.dart';

enum SearchTopResultType { artist, album, track }

class SearchTopResult {
  final SearchTopResultType type;
  final Artist? artist;
  final Album? album;
  final Track? track;

  const SearchTopResult.artist(Artist this.artist)
      : type = SearchTopResultType.artist,
        album = null,
        track = null;

  const SearchTopResult.album(Album this.album)
      : type = SearchTopResultType.album,
        artist = null,
        track = null;

  const SearchTopResult.track(Track this.track)
      : type = SearchTopResultType.track,
        artist = null,
        album = null;
}

/// Optional user listening context used as a gentle tie-breaker / personal boost
/// without overriding exactness or canonical popularity.
class SearchUserContext {
  final Map<String, int> artistPlayCounts;
  final Set<String> likedTrackIds;
  final Set<String> playedTrackIds;

  const SearchUserContext({
    this.artistPlayCounts = const {},
    this.likedTrackIds = const {},
    this.playedTrackIds = const {},
  });

  bool get isEmpty =>
      artistPlayCounts.isEmpty && likedTrackIds.isEmpty && playedTrackIds.isEmpty;
}

/// Ranks unified search results across Top Result, Songs, Albums, Artists,
/// Playlists, and Videos tabs using Unicode + stylised-character normalisation,
/// bounded fuzzy matching, popularity signals, release-type weighting, variant
/// filtering, duration sanity, and optional user taste context.
class SearchRelevanceRanker {
  const SearchRelevanceRanker._();

  static const List<String> _variantQueryKeywords = [
    'live',
    'sped up',
    'sped-up',
    'slowed',
    'reverb',
    'remix',
    'version',
    'mix',
    'acoustic',
    'cover',
    'lyric',
    'lyrics',
    'lyrical',
    'instrumental',
    'karaoke',
    'lofi',
    'lo-fi',
    'unplugged',
    'dance',
    'nightcore',
    '8d',
    'tribute',
    'mashup',
    'edit',
  ];

  static const List<String> _hardVariantNoiseKeywords = [
    'karaoke',
    'ringtone',
    'tribute',
    '8d audio',
    'parody',
    'indian version',
    'hindi version',
    'female version',
    'male version',
    'piano version',
    'piano cover',
    'violin cover',
    'guitar cover',
    'dance video',
    'dance choreography',
    'choreography',
    'choreo',
    '8-bit',
    'orchestral',
    'music box',
    'lullaby',
  ];

  static const List<String> _softVariantNoiseKeywords = [
    'slowed',
    'reverb',
    'remix',
    'cover',
    'mashup',
    'jhankar',
    'lofi',
    'lo-fi',
    'sped up',
    'sped-up',
    'nightcore',
    'acoustic',
    'unplugged',
    'instrumental',
    'lyric video',
    'lyrics video',
    'lyrical video',
    'audio edit',
    'live at',
    'live from',
    '(live)',
    '[live]',
    ' - live',
    'podcast',
    'episode',
    '8 hour',
    'full album',
    'reimagined',
    'made famous',
    'originally performed',
    'in the style of',
  ];

  static bool allowsVariants(String query) {
    final folded = SearchNormalizer.foldUnicode(query).toLowerCase();
    return _variantQueryKeywords.any(folded.contains);
  }

  /// Strips generic trailing search noise words like "song" or "full song"
  /// so "tere liye song" matches the canonical title "Tere Liye".
  static String cleanQuery(String query) {
    final trimmed = query.trim();
    if (trimmed.isEmpty || allowsVariants(trimmed)) return trimmed;
    final lower = SearchNormalizer.foldUnicode(trimmed).toLowerCase();
    const suffixes = [
      ' full song',
      ' audio song',
      ' mp3 song',
      ' song',
      ' songs',
      ' audio',
      ' mp3',
    ];
    for (final s in suffixes) {
      if (lower.endsWith(s) && trimmed.length > s.length) {
        final prefix = trimmed.substring(0, trimmed.length - s.length).trim();
        if (prefix.length >= 3) {
          return prefix;
        }
      }
    }
    return trimmed;
  }

  static String normalizeTitle(String title) {
    return SearchNormalizer.normalizeTitlePlain(title);
  }

  static String _normalizePlain(String s) {
    return SearchNormalizer.normalizePlain(s);
  }

  static List<String> _titleForms(String title) {
    final forms = <String>{};
    final plain = SearchNormalizer.normalizeTitlePlain(title);
    if (plain.isNotEmpty) forms.add(plain);
    for (final f in SearchNormalizer.normalizeStylisedForms(title, stripTitleAnnotations: true)) {
      if (f.isNotEmpty) forms.add(f);
    }
    return forms.toList();
  }

  static List<String> _plainForms(String text) {
    final forms = <String>{};
    final plain = SearchNormalizer.normalizePlain(text);
    if (plain.isNotEmpty) forms.add(plain);
    for (final f in SearchNormalizer.normalizeStylisedForms(text)) {
      if (f.isNotEmpty) forms.add(f);
    }
    return forms.toList();
  }

  static double _bestTitleMatchStrength(
    List<String> queryForms,
    List<String> candidateTitleForms,
  ) {
    double best = 0.0;
    for (final q in queryForms) {
      if (q.isEmpty) continue;
      for (final c in candidateTitleForms) {
        if (c.isEmpty) continue;
        if (c == q) return 1.0;
        if (c.startsWith('$q ') || (q.length >= 4 && c.startsWith(q))) {
          best = math.max(best, 0.85);
        } else if (' $c '.contains(' $q ')) {
          best = math.max(best, 0.68);
        } else if (q.length >= 4 && c.contains(q)) {
          best = math.max(best, 0.52);
        } else {
          final sim = SearchNormalizer.boundedFuzzySimilarity(q, c);
          if (sim > 0.0) {
            best = math.max(best, 0.72 * sim);
          }
        }
      }
    }
    return best;
  }

  static double _logPopularityScore(int? count, {double multiplier = 75.0}) {
    if (count == null || count <= 0) return 0.0;
    return math.log(count + 1) / math.ln10 * multiplier;
  }

  /// Checks whether [query] combines both the track's title and artist name
  /// (either primary artist or extracted featured artists).
  static bool _matchesSongAndArtist(String query, Track track) {
    final cleaned = cleanQuery(query);
    final qForms = _plainForms(SearchNormalizer.stripConnectors(SearchNormalizer.foldUnicode(cleaned)));
    final parts = SearchNormalizer.stripTitleParts(track.title);
    final tForms = _titleForms(track.title);
    final artistCombined = [track.artistName, ...parts.featuredArtists].join(' ');
    final normArtist = _normalizePlain(artistCombined);
    if (qForms.isEmpty || tForms.isEmpty || normArtist.isEmpty) return false;

    final artistTokens = normArtist.split(' ').where((t) => t.isNotEmpty).toSet();
    if (artistTokens.isEmpty) return false;

    for (final q in qForms) {
      if (q == normArtist) continue;
      final qTokens = q.split(' ').where((t) => t.isNotEmpty).toList();
      if (qTokens.length < 2) continue;
      final qSet = qTokens.toSet();

      for (final t in tForms) {
        final titleTokens = t.split(' ').where((tok) => tok.isNotEmpty).toList();
        if (titleTokens.isEmpty) continue;
        final titleInQuery = titleTokens.every((tt) => qSet.contains(tt) || qTokens.any((qt) => SearchNormalizer.boundedFuzzySimilarity(qt, tt) >= 0.86));
        final artistHits = artistTokens.where((at) => qSet.contains(at) || qTokens.any((qt) => SearchNormalizer.boundedFuzzySimilarity(qt, at) >= 0.86)).length;
        final combinedSet = {...titleTokens, ...artistTokens};
        final queryCovered = qTokens.every((qt) => combinedSet.contains(qt) || combinedSet.any((ct) => SearchNormalizer.boundedFuzzySimilarity(qt, ct) >= 0.86));

        if (titleInQuery && artistHits > 0 && queryCovered) {
          return true;
        }
        if (t != normArtist &&
            ' $q '.contains(' $t ') &&
            artistHits > 0 &&
            q.length > t.length) {
          return true;
        }
      }
    }
    return false;
  }

  static bool _hasVariantNoise(String rawTitle, String query) {
    if (allowsVariants(query)) return false;
    final folded = SearchNormalizer.foldUnicode(rawTitle).toLowerCase();
    final qFolded = SearchNormalizer.foldUnicode(query).toLowerCase();
    for (final kw in _hardVariantNoiseKeywords) {
      if (folded.contains(kw) && !qFolded.contains(kw)) return true;
    }
    for (final kw in _softVariantNoiseKeywords) {
      if (folded.contains(kw) && !qFolded.contains(kw)) return true;
    }
    if (RegExp(r'\b(?:remix|cover|karaoke|instrumental|tribute|slowed|reverb|nightcore|sped\s*up|8d)\b').hasMatch(folded) &&
        !RegExp(r'\b(?:remix|cover|karaoke|instrumental|tribute|slowed|reverb|nightcore|sped\s*up|8d)\b').hasMatch(qFolded)) {
      return true;
    }
    if (RegExp(r'^[a-z0-9\s\W]+$').hasMatch(qFolded) &&
        (folded.contains('가사') || folded.contains('해석') || folded.contains('로마자'))) {
      return true;
    }
    return false;
  }

  /// Scores a [Track] for the Songs tab (or Videos tab when [forVideoTab] is true).
  static int scoreTrack(
    String query,
    Track track, {
    SearchUserContext? userContext,
    bool forVideoTab = false,
  }) {
    final cleaned = cleanQuery(query);
    final queryForms = _plainForms(cleaned);
    final strippedQueryForms = queryForms
        .map(SearchNormalizer.stripConnectors)
        .where((s) => s.isNotEmpty)
        .toList();
    if (strippedQueryForms.isEmpty) return 0;

    final parts = SearchNormalizer.stripTitleParts(track.title);
    final titleForms = _titleForms(track.title);
    final artistCombined = [track.artistName, ...parts.featuredArtists].join(' ');
    final artistForms = _plainForms(artistCombined);
    final primaryArtistPlain = _normalizePlain(track.artistName);
    final normAlbum = _normalizePlain(track.albumName);

    double score = 0.0;

    // 1. Title exact / prefix / substring / fuzzy match
    final titleStrength = _bestTitleMatchStrength(strippedQueryForms, titleForms);
    if (titleStrength >= 0.999) {
      score += 1300;
    } else if (titleStrength >= 0.84) {
      score += 920;
    } else if (titleStrength >= 0.67) {
      score += 600;
    } else if (titleStrength >= 0.50) {
      score += 360;
    } else if (titleStrength > 0.0) {
      score += (540 * titleStrength);
    }

    // 2. Song + Artist combination match
    final songPlusArtist = _matchesSongAndArtist(query, track);
    if (songPlusArtist) {
      score += 1150;
    }

    // 3. Token coverage across title and real artists (primary + feat.)
    final primaryQueryTokens = strippedQueryForms.first.split(' ').where((t) => t.isNotEmpty).toList();
    if (primaryQueryTokens.isNotEmpty) {
      final titleWordSet = <String>{
        for (final tf in titleForms) ...tf.split(' ').where((w) => w.isNotEmpty),
      };
      final artistWordSet = <String>{
        for (final af in artistForms) ...af.split(' ').where((w) => w.isNotEmpty),
      };

      int titleHits = 0;
      int artistHits = 0;
      int combinedHits = 0;
      int parenArtistTrapHits = 0;

      for (final qt in primaryQueryTokens) {
        final inTitle = titleWordSet.contains(qt) ||
            (qt.length >= 4 && titleWordSet.any((w) => SearchNormalizer.boundedFuzzySimilarity(qt, w) >= 0.86));
        final inArtist = artistWordSet.contains(qt) ||
            (qt.length >= 4 && artistWordSet.any((w) => SearchNormalizer.boundedFuzzySimilarity(qt, w) >= 0.86));
        if (inTitle) titleHits++;
        if (inArtist) artistHits++;
        if (inTitle || inArtist) combinedHits++;

        if (!inArtist &&
            !inTitle &&
            parts.parenNonFeaturedTokens.contains(qt)) {
          parenArtistTrapHits++;
        }
      }

      if (titleHits == primaryQueryTokens.length) {
        score += 300;
      } else {
        score += titleHits * 65;
      }

      if (combinedHits == primaryQueryTokens.length) {
        score += 260;
      } else {
        score += combinedHits * 40;
      }

      if (artistHits > 0 && titleHits > 0) {
        score += 360 + artistHits * 80;
      } else if (artistHits > 0 && primaryQueryTokens.length >= 2) {
        score += artistHits * 90;
      }

      if (parenArtistTrapHits > 0) {
        score -= 700;
      }
    }

    // 4. Exact artist query fallback
    if (primaryArtistPlain == strippedQueryForms.first && titleStrength < 0.5) {
      score += 420;
    }

    // 5. Release type
    final mvType = track.musicVideoType ?? '';
    if (forVideoTab) {
      if (mvType == 'MUSIC_VIDEO_TYPE_OMV') {
        score += 260;
      } else if (mvType == 'MUSIC_VIDEO_TYPE_OFFICIAL_SOURCE_MUSIC') {
        score += 170;
      } else if (mvType == 'MUSIC_VIDEO_TYPE_UGC') {
        score += 20;
      } else if (mvType == 'MUSIC_VIDEO_TYPE_ATV') {
        score -= 120;
      }
    } else {
      if (mvType == 'MUSIC_VIDEO_TYPE_ATV') {
        score += 340;
      } else if (track.albumName.isNotEmpty) {
        score += 140;
      } else if (mvType == 'MUSIC_VIDEO_TYPE_OMV') {
        score += 40;
      } else if (mvType == 'MUSIC_VIDEO_TYPE_OFFICIAL_SOURCE_MUSIC') {
        score += 60;
      } else if (mvType == 'MUSIC_VIDEO_TYPE_UGC') {
        score -= 120;
      }
    }

    // 6. Popularity signals
    score += _logPopularityScore(track.playCount, multiplier: 75.0);
    if (track.isVerifiedArtist) score += 80;
    if (track.isTopResultCard) score += forVideoTab ? 180 : 80;
    if (track.isExplicit) score += 15;
    if (track.catalogRank != null && track.catalogRank! >= 0) {
      score += math.max(0, 55 - track.catalogRank! * 4);
    }

    // 7. Variant / cover / remix / karaoke / slowed penalties
    if (_hasVariantNoise(track.title, query)) {
      final folded = SearchNormalizer.foldUnicode(track.title).toLowerCase();
      final isHard = _hardVariantNoiseKeywords.any(folded.contains);
      score -= isHard ? 900 : 720;
    } else if (allowsVariants(query)) {
      final qFold = SearchNormalizer.foldUnicode(query).toLowerCase();
      final tFold = SearchNormalizer.foldUnicode(track.title).toLowerCase();
      for (final kw in _variantQueryKeywords) {
        if (qFold.contains(kw) && tFold.contains(kw)) {
          score += 300;
          break;
        }
      }
    }

    if (!allowsVariants(query) && normAlbum.isNotEmpty) {
      if (normAlbum.contains('karaoke') ||
          normAlbum.contains('tribute') ||
          normAlbum.contains('piano cover') ||
          normAlbum.contains('instrumental')) {
        score -= 500;
      }
    }

    // 8. Duration sanity & artwork
    if (track.durationMs > 0) {
      if (track.durationMs < 45000 || track.durationMs > 720000) {
        score -= 420;
      } else if (track.durationMs >= 90000 && track.durationMs <= 480000) {
        score += 35;
      }
    }
    if ((track.coverUrl ?? '').isNotEmpty) score += 10;

    // 9. Small user history & taste profile boost
    if (userContext != null && !userContext.isEmpty) {
      if (userContext.likedTrackIds.contains(track.id)) score += 45;
      if (userContext.playedTrackIds.contains(track.id)) score += 30;
      final artistLower = track.artistName.toLowerCase();
      for (final entry in userContext.artistPlayCounts.entries) {
        if (artistLower.contains(entry.key.toLowerCase())) {
          score += math.min(50, entry.value * 5).toDouble();
          break;
        }
      }
    }

    return score.round();
  }

  static int scoreVideo(
    String query,
    Track video, {
    SearchUserContext? userContext,
  }) {
    return scoreTrack(query, video, userContext: userContext, forVideoTab: true);
  }

  static List<Track> rankTracks(
    String query,
    List<Track> tracks, {
    SearchUserContext? userContext,
  }) {
    if (tracks.isEmpty) return tracks;

    final seenIds = <String>{};
    final deduped = <Track>[];
    for (final t in tracks) {
      if (t.id.isNotEmpty && seenIds.add(t.id)) {
        deduped.add(t);
      }
    }
    if (deduped.length <= 1) return deduped;

    final indexed = <({int index, int score, Track track})>[];
    for (int i = 0; i < deduped.length; i++) {
      final t = deduped[i];
      indexed.add((
        index: i,
        score: scoreTrack(query, t, userContext: userContext),
        track: t,
      ));
    }

    indexed.sort((a, b) {
      final cmp = b.score.compareTo(a.score);
      if (cmp != 0) return cmp;
      return a.index.compareTo(b.index);
    });

    return indexed.map((e) => e.track).toList();
  }

  static List<Track> rankVideos(
    String query,
    List<Track> videos, {
    SearchUserContext? userContext,
  }) {
    if (videos.isEmpty) return videos;
    final seenIds = <String>{};
    final deduped = <Track>[];
    for (final v in videos) {
      if (v.id.isNotEmpty && seenIds.add(v.id)) {
        deduped.add(v);
      }
    }
    if (deduped.length <= 1) return deduped;

    final indexed = <({int index, int score, Track track})>[];
    for (int i = 0; i < deduped.length; i++) {
      indexed.add((
        index: i,
        score: scoreVideo(query, deduped[i], userContext: userContext),
        track: deduped[i],
      ));
    }
    indexed.sort((a, b) {
      final cmp = b.score.compareTo(a.score);
      return cmp != 0 ? cmp : a.index.compareTo(b.index);
    });
    return indexed.map((e) => e.track).toList();
  }

  static bool _wantsSongQuery(String query) {
    final q = ' ${SearchNormalizer.foldUnicode(query).toLowerCase().trim()} ';
    const songHints = [
      ' song ',
      ' songs ',
      ' track ',
      ' tracks ',
      ' audio ',
      ' mp3 ',
      ' lyrics ',
      ' lyric ',
      ' music video ',
      ' official video ',
      ' mv ',
      ' feat ',
      ' ft ',
    ];
    if (songHints.any(q.contains) || allowsVariants(query)) return true;
    if (!_wantsArtistQuery(query) &&
        RegExp(r'\S\s+by\s+\S', caseSensitive: false).hasMatch(query)) {
      return true;
    }
    return false;
  }

  static bool _wantsArtistQuery(String query) {
    final q = ' ${SearchNormalizer.foldUnicode(query).toLowerCase().trim()} ';
    const artistHints = [
      ' artist ',
      ' singer ',
      ' band ',
      ' discography ',
      ' songs by ',
      ' all songs of ',
      ' music by ',
      ' top songs ',
    ];
    return artistHints.any(q.contains);
  }

  static bool _wantsAlbumQuery(String query) {
    final q = ' ${SearchNormalizer.foldUnicode(query).toLowerCase().trim()} ';
    return q.contains(' album ') ||
        q.contains(' full album ') ||
        q.contains(' lp ') ||
        q.contains(' ep ') ||
        q.contains(' soundtrack ') ||
        q.contains(' ost ');
  }

  static int? parseAudienceCount(String? description) {
    if (description == null || description.isEmpty) return null;
    final m = RegExp(r'(\d+(?:\.\d+)?)\s*([KMB])?\b', caseSensitive: false)
        .firstMatch(description);
    if (m == null) return null;
    final base = double.tryParse(m.group(1) ?? '');
    if (base == null) return null;
    final suffix = (m.group(2) ?? '').toUpperCase();
    final mult = switch (suffix) {
      'B' => 1000000000,
      'M' => 1000000,
      'K' => 1000,
      _ => 1,
    };
    return (base * mult).round();
  }

  static String _cleanAlbumQuery(String query) {
    var trimmed = query.trim();
    final lower = SearchNormalizer.foldUnicode(trimmed).toLowerCase();
    for (final suffix in const [' full album', ' album', ' lp', ' ep']) {
      if (lower.endsWith(suffix) && trimmed.length > suffix.length) {
        final prefix = trimmed.substring(0, trimmed.length - suffix.length).trim();
        if (prefix.length >= 2) return prefix;
      }
    }
    return cleanQuery(trimmed);
  }

  static int scoreAlbum(String query, Album album) {
    final qForms = _plainForms(_cleanAlbumQuery(query));
    if (qForms.isEmpty || qForms.first.isEmpty) return 0;

    final tForms = _plainForms(album.title);
    final arForms = _plainForms(album.artistName);
    final normQuery = qForms.first;
    final t = tForms.isNotEmpty ? tForms.first : '';
    final ar = arForms.isNotEmpty ? arForms.first : '';
    final qTokens = normQuery.split(' ').where((tok) => tok.isNotEmpty).toList();
    double score = 0;

    final titleStrength = _bestTitleMatchStrength(qForms, tForms);
    final exactTitle = titleStrength >= 0.999;
    if (exactTitle) {
      score += 1350;
    } else if (titleStrength >= 0.84) {
      score += 850;
    } else if (titleStrength >= 0.67) {
      score += 560;
    } else if (titleStrength >= 0.50) {
      score += 340;
    } else if (titleStrength > 0.0) {
      score += 480 * titleStrength;
    }

    if (!exactTitle) {
      if (ar == normQuery) {
        score += 320;
      } else if (ar.contains(normQuery)) {
        score += 140;
      }
    }

    if (qTokens.isNotEmpty) {
      final titleSet = t.split(' ').toSet();
      final artistSet = ar.split(' ').toSet();
      final combinedSet = {...titleSet, ...artistSet};
      final titleHits = qTokens.where(titleSet.contains).length;
      final artistHits = qTokens.where(artistSet.contains).length;
      final combinedHits = qTokens.where(combinedSet.contains).length;

      if (titleHits == qTokens.length) {
        score += 260;
      }
      if (!exactTitle && combinedHits == qTokens.length && titleHits > 0 && artistHits > 0) {
        score += 380;
      } else {
        score += combinedHits * 45;
      }
    }

    final typeLower = (album.albumType ?? '').toLowerCase();
    if (typeLower == 'album') {
      score += 220;
    } else if (typeLower == 'ep') {
      score += 110;
    } else if (typeLower == 'single') {
      score += 20;
    } else if (typeLower.contains('compilation')) {
      score -= 120;
    }

    final titleFold = SearchNormalizer.foldUnicode(album.title).toLowerCase();
    final qFold = SearchNormalizer.foldUnicode(query).toLowerCase();
    for (final bad in const ['tribute', 'karaoke', 'instrumental', 'cover', 'remix', 'made famous', 'timetrip']) {
      if (titleFold.contains(bad) && !qFold.contains(bad)) {
        score -= 700;
        break;
      }
    }

    if (album.id.startsWith('MPRE') || album.id.startsWith('OLAK')) {
      score += 60;
    }
    if (album.isTopResultCard) score += 260;
    if (album.catalogRank != null && album.catalogRank! >= 0) {
      score += math.max(0, 70 - album.catalogRank! * 6);
    }
    if ((album.coverUrl ?? '').isNotEmpty) score += 10;
    return score.round();
  }

  static int scoreArtist(String query, Artist artist) {
    final qForms = _plainForms(cleanQuery(query));
    if (qForms.isEmpty || qForms.first.isEmpty) return 0;

    final nForms = _plainForms(artist.name);
    if (nForms.isEmpty || nForms.first.isEmpty) return 0;
    final normQuery = qForms.first;
    final n = nForms.first;

    double score = 0;
    final matchStrength = _bestTitleMatchStrength(qForms, nForms);
    if (matchStrength >= 0.999) {
      score += 1500;
    } else if (matchStrength >= 0.84) {
      score += 900;
    } else if (matchStrength >= 0.67) {
      score += 580;
    } else if (matchStrength >= 0.50) {
      score += 320;
    } else if (matchStrength > 0.0) {
      score += 780 * matchStrength;
    } else if (normQuery.contains(n)) {
      score += 180;
    }

    final qTokens = normQuery.split(' ').where((t) => t.isNotEmpty).toList();
    if (qTokens.isNotEmpty) {
      final nameSet = n.split(' ').toSet();
      int hits = 0;
      for (final qt in qTokens) {
        if (nameSet.contains(qt) ||
            (qt.length >= 4 && nameSet.any((nw) => SearchNormalizer.boundedFuzzySimilarity(qt, nw) >= 0.85))) {
          hits++;
        }
      }
      if (hits == qTokens.length) {
        score += 320;
      } else {
        score += hits * 65;
      }
    }

    if (artist.id.startsWith('UC') && !artist.id.startsWith('artist_')) score += 120;
    if (artist.isVerified) score += 140;
    if (artist.isTopResultCard) score += 260;
    if (artist.name.toLowerCase().contains(' - topic')) score -= 240;
    if ((artist.avatarUrl ?? '').isNotEmpty) score += 15;

    final audience = artist.monthlyAudience ?? parseAudienceCount(artist.description);
    score += _logPopularityScore(audience, multiplier: 75.0);

    if (artist.catalogRank != null && artist.catalogRank! >= 0) {
      score += math.max(0, 60 - artist.catalogRank! * 5);
    }
    return score.round();
  }

  static List<Artist> deduplicateCanonicalArtists(String query, List<Artist> artists) {
    if (artists.isEmpty) return artists;

    String canonicalKey(String raw) {
      var clean = raw
          .replaceAll(RegExp(r'\s*-\s*topic$', caseSensitive: false), '')
          .replaceAll(RegExp(r'\s*\b(official|music|vevo|channel)\b$', caseSensitive: false), '')
          .trim();
      final norm = _normalizePlain(clean);
      return norm.isNotEmpty ? norm : _normalizePlain(raw);
    }

    int authorityScore(Artist a) {
      int s = scoreArtist(query, a);
      if (a.id.startsWith('UC') && !a.id.startsWith('artist_')) s += 200;
      if (!a.name.toLowerCase().contains(' - topic')) s += 150;
      final aud = a.monthlyAudience ?? parseAudienceCount(a.description) ?? 0;
      if (aud > 0) {
        s += _logPopularityScore(aud, multiplier: 35.0).round();
      }
      if ((a.avatarUrl ?? '').isNotEmpty) s += 30;
      return s;
    }

    final bestByKey = <String, Artist>{};
    final order = <String>[];
    for (final artist in artists) {
      final key = canonicalKey(artist.name);
      if (key.isEmpty) continue;
      final cleanDisplay = artist.name
          .replaceAll(RegExp(r'\s*-\s*topic$', caseSensitive: false), '')
          .trim();
      final candidate = cleanDisplay != artist.name && cleanDisplay.isNotEmpty
          ? Artist(
              id: artist.id,
              name: cleanDisplay,
              avatarUrl: artist.avatarUrl,
              description: artist.description,
              sourceProviderId: artist.sourceProviderId,
              monthlyAudience: artist.monthlyAudience,
              isVerified: artist.isVerified,
              catalogRank: artist.catalogRank,
              isTopResultCard: artist.isTopResultCard,
            )
          : artist;

      final existing = bestByKey[key];
      if (existing == null) {
        order.add(key);
        bestByKey[key] = candidate;
      } else if (authorityScore(artist) > authorityScore(existing)) {
        bestByKey[key] = Artist(
          id: candidate.id,
          name: candidate.name,
          avatarUrl: candidate.avatarUrl ?? existing.avatarUrl,
          description: candidate.description ?? existing.description,
          sourceProviderId: candidate.sourceProviderId,
          monthlyAudience: candidate.monthlyAudience ?? existing.monthlyAudience,
          isVerified: candidate.isVerified || existing.isVerified,
          catalogRank: candidate.catalogRank ?? existing.catalogRank,
          isTopResultCard: candidate.isTopResultCard || existing.isTopResultCard,
        );
      }
    }

    return order.map((k) => bestByKey[k]!).toList();
  }

  static List<Album> rankAlbums(String query, List<Album> albums) {
    if (albums.isEmpty) return albums;
    final normQuery = _normalizePlain(_cleanAlbumQuery(query));

    final seenIds = <String>{};
    final deduped = <Album>[];
    for (final a in albums) {
      final key = a.id.isNotEmpty
          ? a.id
          : '${a.title.toLowerCase().trim()}|${a.artistName.toLowerCase().trim()}';
      if (seenIds.add(key)) {
        deduped.add(a);
      }
    }
    if (normQuery.isEmpty || deduped.length <= 1) return deduped;

    final indexed = deduped.asMap().entries.map((e) {
      return (index: e.key, score: scoreAlbum(query, e.value), item: e.value);
    }).toList();

    indexed.sort((a, b) {
      final cmp = b.score.compareTo(a.score);
      return cmp != 0 ? cmp : a.index.compareTo(b.index);
    });
    return indexed.map((e) => e.item).toList();
  }

  static List<Artist> rankArtists(String query, List<Artist> artists) {
    final deduped = deduplicateCanonicalArtists(query, artists);
    if (deduped.length <= 1) return deduped;
    final normQuery = _normalizePlain(cleanQuery(query));
    if (normQuery.isEmpty) return deduped;

    final indexed = deduped.asMap().entries.map((e) {
      return (index: e.key, score: scoreArtist(query, e.value), item: e.value);
    }).toList();

    indexed.sort((a, b) {
      final cmp = b.score.compareTo(a.score);
      return cmp != 0 ? cmp : a.index.compareTo(b.index);
    });
    return indexed.map((e) => e.item).toList();
  }

  static int scorePlaylist(String query, Playlist playlist) {
    final qForms = _plainForms(cleanQuery(query));
    if (qForms.isEmpty || qForms.first.isEmpty) return 0;
    final pForms = _plainForms(playlist.title);
    double score = 0;
    final strength = _bestTitleMatchStrength(qForms, pForms);
    score += 1000 * strength;
    final owner = (playlist.ownerName ?? '').toLowerCase();
    if (owner.contains('youtube music')) score += 200;
    if ((playlist.trackCount ?? 0) >= 10) score += 40;
    if ((playlist.coverUrl ?? '').isNotEmpty) score += 10;
    return score.round();
  }

  static List<Playlist> rankPlaylists(String query, List<Playlist> playlists) {
    if (playlists.length <= 1) return playlists;
    final seen = <String>{};
    final deduped = <Playlist>[];
    for (final p in playlists) {
      if (p.id.isNotEmpty && seen.add(p.id)) deduped.add(p);
    }
    if (deduped.length <= 1) return deduped;
    final indexed = deduped.asMap().entries.map((e) {
      return (index: e.key, score: scorePlaylist(query, e.value), item: e.value);
    }).toList();
    indexed.sort((a, b) {
      final cmp = b.score.compareTo(a.score);
      return cmp != 0 ? cmp : a.index.compareTo(b.index);
    });
    return indexed.map((e) => e.item).toList();
  }

  static T? _bestCandidate<T>(List<T> items, int Function(T) scorer) {
    if (items.isEmpty) return null;
    T best = items.first;
    int bestScore = scorer(best);
    for (int i = 1; i < items.length && i < 8; i++) {
      final s = scorer(items[i]);
      if (s > bestScore) {
        bestScore = s;
        best = items[i];
      }
    }
    return best;
  }

  /// Suggests a "Did you mean" query locally if the catalog didn't already provide one
  /// and the top artist/track/album is a close fuzzy match to the typed query.
  static String? inferDidYouMean(String query, SearchResults results) {
    if (results.didYouMean != null && results.didYouMean!.trim().isNotEmpty) {
      return results.didYouMean!.trim();
    }
    final normQ = _normalizePlain(cleanQuery(query));
    if (normQ.length < 5) return null;

    String? bestSuggestion;
    double bestSim = 0.0;

    void checkCandidate(String raw) {
      final normC = _normalizePlain(raw);
      if (normC.isEmpty || normC == normQ) return;
      final sim = SearchNormalizer.boundedFuzzySimilarity(normQ, normC);
      if (sim >= 0.84 && sim > bestSim) {
        bestSim = sim;
        bestSuggestion = raw;
      }
    }

    for (final a in results.artists.take(3)) {
      checkCandidate(a.name);
    }
    for (final t in results.tracks.take(3)) {
      final cleanT = SearchNormalizer.stripTitleParts(t.title).cleanTitle;
      checkCandidate(cleanT);
    }
    for (final al in results.albums.take(3)) {
      checkCandidate(al.title);
    }
    return bestSuggestion;
  }

  static SearchTopResultType? detectSearchIntent(
    String query,
    SearchResults results, {
    SearchUserContext? userContext,
  }) {
    return pickTopResult(query, results, userContext: userContext)?.type;
  }

  static SearchTopResult? pickTopResult(
    String query,
    SearchResults results, {
    SearchUserContext? userContext,
  }) {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return null;

    final wantsSong = _wantsSongQuery(trimmed);
    final wantsArtist = _wantsArtistQuery(trimmed);
    final wantsAlbum = _wantsAlbumQuery(trimmed);
    final normQueryForms = _plainForms(cleanQuery(trimmed));
    final normQuery = normQueryForms.first;
    final normSongQuery = SearchNormalizer.stripConnectors(normQuery);
    final normAlbumQuery = _normalizePlain(_cleanAlbumQuery(trimmed));

    final bestArtist = _bestCandidate(results.artists, (a) => scoreArtist(trimmed, a));
    final bestAlbum = _bestCandidate(results.albums, (a) => scoreAlbum(trimmed, a));
    final bestTrack = _bestCandidate(
      results.tracks,
      (t) => scoreTrack(trimmed, t, userContext: userContext),
    );

    if (bestArtist == null && bestAlbum == null && bestTrack == null) return null;

    var artistScore = bestArtist != null ? scoreArtist(trimmed, bestArtist) : -9999;
    var albumScore = bestAlbum != null ? scoreAlbum(trimmed, bestAlbum) : -9999;
    var trackScore = bestTrack != null
        ? scoreTrack(trimmed, bestTrack, userContext: userContext)
        : -9999;

    final isSongPlusArtist = bestTrack != null && _matchesSongAndArtist(trimmed, bestTrack);
    final exactTrack = bestTrack != null &&
        normSongQuery.isNotEmpty &&
        _bestTitleMatchStrength([normSongQuery], _titleForms(bestTrack.title)) >= 0.99;
    final exactArtist = bestArtist != null &&
        normQuery.isNotEmpty &&
        (_bestTitleMatchStrength(normQueryForms, _plainForms(bestArtist.name)) >= 0.99 ||
            (bestArtist.isTopResultCard &&
                (bestArtist.monthlyAudience ?? 0) >= 50000000 &&
                normQuery.split(' ').first == _normalizePlain(bestArtist.name).split(' ').first));

    if (!wantsSong && !wantsAlbum && !wantsArtist && !isSongPlusArtist) {
      switch (results.topResultHint) {
        case 'track':
          if (bestTrack != null) trackScore += 900;
        case 'artist':
          if (bestArtist != null) artistScore += 900;
        case 'album':
          if (bestAlbum != null) albumScore += 1400;
      }
    }

    if (wantsSong || isSongPlusArtist) {
      if (bestTrack != null) {
        trackScore += isSongPlusArtist ? 950 : 600;
      }
      if (bestArtist != null) artistScore -= 800;
      if (bestAlbum != null) albumScore -= 700;
    } else if (wantsArtist) {
      if (bestArtist != null) artistScore += 750;
      if (bestTrack != null) trackScore -= 500;
    } else if (wantsAlbum) {
      if (bestAlbum != null) albumScore += 750;
      if (bestTrack != null) trackScore -= 400;
    } else {
      if (exactTrack) {
        trackScore += 550;
      }
      if (exactArtist) {
        final audience = bestArtist.monthlyAudience ?? parseAudienceCount(bestArtist.description) ?? 0;
        if (!exactTrack && (bestArtist.isVerified || audience >= 50000 || bestArtist.isTopResultCard)) {
          artistScore += 450;
        } else if (exactTrack) {
          artistScore += (audience >= 500000 && results.topResultHint != 'track') ? 350 : 50;
        }
      }
      if (bestAlbum != null) {
        final normAlbTitle = _normalizePlain(bestAlbum.title);
        final normAlbArtist = _normalizePlain(bestAlbum.artistName);
        final exactAlbum = normAlbTitle == normAlbumQuery;
        final isSingle = (bestAlbum.albumType ?? '').toLowerCase() == 'single';
        if (exactAlbum && !isSingle && !exactTrack) {
          albumScore += 420;
        } else if (!isSingle &&
            !exactTrack &&
            normAlbTitle.isNotEmpty &&
            normAlbArtist.isNotEmpty &&
            normQuery.contains(normAlbTitle) &&
            normQuery.contains(normAlbArtist)) {
          albumScore += 400;
        } else if (isSingle && exactTrack) {
          albumScore -= 300;
        }
      }
    }

    if (trackScore >= artistScore && trackScore >= albumScore && bestTrack != null) {
      return SearchTopResult.track(bestTrack);
    }
    if (artistScore >= albumScore && artistScore >= trackScore && bestArtist != null) {
      return SearchTopResult.artist(bestArtist);
    }
    if (bestAlbum != null) {
      return SearchTopResult.album(bestAlbum);
    }
    if (bestTrack != null) return SearchTopResult.track(bestTrack);
    if (bestArtist != null) return SearchTopResult.artist(bestArtist);
    return null;
  }
}
