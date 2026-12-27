import '../models/music_models.dart';

/// Accurate track title parsing and matching service, inspired by Argon's TrackMatcher.
/// Disassembles titles into core words, version markers, and context packaging.
class TrackMatcher {
  /// Packaging tags that should be stripped because they are visual/promotional tags
  /// and not musical differences.
  static final RegExp _packagingRegex = RegExp(
    r'(\[|\()(?:'
    r'official\s+(?:music\s+)?video|'
    r'official\s+audio|'
    r'music\s+video|'
    r'lyric\s+video|'
    r'lyrics|'
    r'visualizer|'
    r'audio|'
    r'(?:4k|hd|hq)(?:\s+video)?|'
    r'remaster(?:ed)?(?:\s+\d{4})?|'
    r'(?:feat\.|ft\.|featuring)\s+[^\]\)]+|'
    r'from\s+[^\]\)]+'
    r')(\]|\))',
    caseSensitive: false,
  );

  /// Version & derivative tags that signify a genuinely different musical take
  /// (covers, tributes, lullabies, sped-up, lofi, live, acoustic, remixes, etc.) and MUST match.
  static final RegExp _versionRegex = RegExp(
    r'\b(live|acoustic|unplugged|remix|extended(?:\s+mix)?|radio\s+edit|instrumental|'
    r'slowed|reverb|orchestral|cover|tribute|karaoke|lullaby|lullabies|lofi|lo[\s-]fi|'
    r'sped\s*up|speed\s*up|nightcore|piano|guitar|electric\s+guitar|violin|'
    r'string\s+quartet|music\s+box|8d|mashup|parody|rendition|performs|'
    r'originally\s+performed|made\s+famous|in\s+the\s+style\s+of|8[\s-]?bit|bootleg|demo)\b',
    caseSensitive: false,
  );

  /// Derivative markers that, even when appearing in an album name (e.g.
  /// "MSQ Performs TV Girl" or "Lullaby Versions of TV Girl"), indicate a cover/tribute.
  static final RegExp _albumDerivativeRegex = RegExp(
    r'\b(cover|covers|tribute|karaoke|lullaby|lullabies|performs|performed\s+by|'
    r'originally\s+performed|made\s+famous|in\s+the\s+style\s+of|string\s+quartet|'
    r'music\s+box|piano\s+version|lofi|lo[\s-]fi|sped\s*up|nightcore|slowed|8[\s-]?bit|mashup)\b',
    caseSensitive: false,
  );

  /// Separators for multiple artist credits.
  static final RegExp _artistSeparators = RegExp(r'[,;&/]|(?:\s+ft\.?\s+|\s+feat\.?\s+|\s+vs\.?\s+|\s+with\s+)', caseSensitive: false);

  /// Strips packaging tags, punctuation, and returns clean words.
  static String cleanTitle(String rawTitle) {
    if (rawTitle.isEmpty) return '';
    // Strip packaging tags first
    String s = rawTitle.replaceAll(_packagingRegex, ' ');
    // Remove standalone feat. / ft. leftovers
    s = s.replaceAll(RegExp(r'\b(feat|ft)\.?\s+.*$', caseSensitive: false), ' ');
    // Remove extra punctuation
    s = s.replaceAll(RegExp(r'[^\w\s]'), ' ');
    // Collapse whitespace
    return s.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();
  }

  /// Derivative markers that, even when appearing in an artist or album name
  /// (e.g. "DJ Mashup", "MSQ Performs TV Girl"), indicate a mashup, remix, cover, or edit.
  static final RegExp _artistDerivativeRegex = RegExp(
    r'\b(mashup|mashups|dj|remix|remixes|bootleg|megamix|cover|covers|tribute|'
    r'karaoke|lullaby|lullabies|performs|performed\s+by|slowed|reverb|nightcore|'
    r'sped\s*up|lofi|lo[\s-]fi|8d|edits?|flip)\b',
    caseSensitive: false,
  );

  /// Multi-song mashup separator inside titles (e.g. "BIRDS OF A FEATHER x Last Christmas" or "A vs B").
  static final RegExp _mashupTitleSeparatorRegex = RegExp(
    r'\s+(?:x|vs\.?|mashup|megamix|blend)\s+',
    caseSensitive: false,
  );

  /// Returns true when [track] is a mashup, remix, DJ mix, slowed/reverb, cover, live,
  /// acoustic, or fan-edit recording that MUST play from its exact original stream and
  /// NEVER be substituted with a studio catalog version from Monochrome / JioSaavn.
  static bool isDerivativeOrMashup(Track track) {
    final title = track.title.trim();
    final artist = track.artistName.trim();
    final album = track.albumName.trim();
    if (extractVersions(title, albumName: album, artistName: artist).isNotEmpty) {
      return true;
    }
    if (_mashupTitleSeparatorRegex.hasMatch(title)) {
      return true;
    }
    if (artist.isNotEmpty && _artistDerivativeRegex.hasMatch(artist)) {
      return true;
    }
    // Multi-artist "Artist A & Artist B - Song" YouTube mashup pattern
    if (title.contains(' - ') && (title.contains('&') || title.contains('+'))) {
      return true;
    }
    return false;
  }

  /// Extracts version/derivative tags from a title (and optionally album & artist name).
  static Set<String> extractVersions(
    String title, {
    String albumName = '',
    String artistName = '',
  }) {
    final result = <String>{};
    for (final m in _versionRegex.allMatches(title.toLowerCase())) {
      result.add(m.group(1)!.replaceAll(RegExp(r'\s+'), ' '));
    }
    if (albumName.isNotEmpty) {
      for (final m in _albumDerivativeRegex.allMatches(albumName.toLowerCase())) {
        result.add(m.group(1)!.replaceAll(RegExp(r'\s+'), ' '));
      }
    }
    if (artistName.isNotEmpty) {
      for (final m in _artistDerivativeRegex.allMatches(artistName.toLowerCase())) {
        result.add(m.group(1)!.replaceAll(RegExp(r'\s+'), ' '));
      }
    }
    return result;
  }

  /// Cleans artist tokens to remove YouTube channel suffixes (e.g. " - Topic", "VEVO", "Official").
  static String cleanArtist(String s) {
    return s.toLowerCase()
        .replaceAll(RegExp(r'\b(official|topic)\b', caseSensitive: false), '')
        .replaceAll(RegExp(r'vevo\b', caseSensitive: false), '')
        .replaceAll(RegExp(r'[^\w\s]'), '')
        .trim()
        .replaceAll(RegExp(r'\s+'), ' ');
  }

  /// Extracts primary artist name from a credited artist string.
  static String primaryArtist(String artist) {
    if (artist.isEmpty) return '';
    final parts = artist.split(_artistSeparators);
    final cleaned = cleanArtist(parts.first);
    return cleaned.isNotEmpty ? cleaned : parts.first.trim().toLowerCase();
  }

  /// Splits an artist string into a set of individual artists.
  static Set<String> allArtists(String artist) {
    if (artist.isEmpty) return {};
    return artist
        .toLowerCase()
        .split(_artistSeparators)
        .map((a) => a.trim().replaceAll(RegExp(r'[^\w\s]'), ''))
        .where((a) => a.isNotEmpty)
        .toSet();
  }

  /// Checks if both artist strings share at least one genuinely matching credited artist.
  /// Rejects empty artist strings and rejects loose substring collisions (e.g. "TV Girl"
  /// must NOT match "TV Girl Tribute Band" or "MSQ Performs TV Girl").
  static bool sharesArtist(String artist1, String artist2) {
    final set1 = allArtists(artist1).map(cleanArtist).where((a) => a.isNotEmpty).toSet();
    final set2 = allArtists(artist2).map(cleanArtist).where((a) => a.isNotEmpty).toSet();
    if (set1.isEmpty || set2.isEmpty) return false;
    return set1.any((a1) => set2.any((a2) => a1 == a2));
  }

  /// Strict primary performing artist verification for cross-provider audio substitution
  /// (e.g. JioSaavn / lossless modules): ensures the target's primary artist is actually
  /// a primary performing artist on the candidate (not merely a songwriter/composer credit
  /// on a cover version like "eyeroze; Melodyz Town" covering "TV Girl").
  static bool matchesPrimaryArtist(
    String targetArtist,
    List<String> candidatePrimaryArtists,
  ) {
    final targetPrimary = primaryArtist(targetArtist);
    if (targetPrimary.isEmpty || candidatePrimaryArtists.isEmpty) return false;
    final targetAll = allArtists(targetArtist)
        .map(cleanArtist)
        .where((a) => a.isNotEmpty)
        .toSet();
    final candClean = candidatePrimaryArtists
        .expand((raw) => allArtists(raw))
        .map(cleanArtist)
        .where((a) => a.isNotEmpty)
        .toSet();
    if (candClean.isEmpty) return false;
    if (candClean.contains(targetPrimary)) return true;
    // Also allow exact match against any primary/credited artist when target has multiple
    return targetAll.any(candClean.contains);
  }

  /// Decides whether a candidate track is genuinely the same recording as [target].
  ///
  /// Criteria:
  /// 1. Cleaned core title must match or contain each other.
  /// 2. Version tags (e.g. remix, live) must agree: an acoustic/live take must not replace a studio recording.
  /// 3. Shared artist credit.
  /// 4. Strict duration delta: candidate duration must be within maxDeltaMs (default 4000ms / 4 seconds).
  static bool isMatch(Track target, Track candidate, {int maxDeltaMs = 4000}) {
    // 1. Duration check (only if both durations are known)
    if (target.durationMs > 0 && candidate.durationMs > 0) {
      final delta = (target.durationMs - candidate.durationMs).abs();
      if (delta > maxDeltaMs) {
        return false;
      }
    }

    // 2. Version & cover/tribute/mashup agreement (checks title, album, AND artist!)
    final targetVersions = extractVersions(
      target.title,
      albumName: target.albumName,
      artistName: target.artistName,
    );
    final candidateVersions = extractVersions(
      candidate.title,
      albumName: candidate.albumName,
      artistName: candidate.artistName,
    );
    if (targetVersions.length != candidateVersions.length ||
        !targetVersions.containsAll(candidateVersions)) {
      return false;
    }

    // 3. Artist agreement (strict exact normalized artist match)
    if (!sharesArtist(target.artistName, candidate.artistName)) {
      return false;
    }

    // 4. Clean core title comparison
    final cleanTarget = cleanTitle(target.title);
    final cleanCand = cleanTitle(candidate.title);

    if (cleanTarget.isEmpty || cleanCand.isEmpty) return false;
    if (cleanTarget == cleanCand) return true;

    // Strict word set overlap: disallow mashups / covers / extra version words
    final targetWords = cleanTarget.split(' ').where((w) => w.isNotEmpty).toSet();
    final candWords = cleanCand.split(' ').where((w) => w.isNotEmpty).toSet();

    if (targetWords.isEmpty || candWords.isEmpty) return false;

    final extraWords = candWords.length >= targetWords.length
        ? candWords.difference(targetWords)
        : targetWords.difference(candWords);
    const forbiddenExtra = {'x', 'vs', 'mix', 'version', 'edit', 'cover', 'remix', 'flip', 'part', 'pt'};
    if (extraWords.any(forbiddenExtra.contains) || extraWords.length > 2) {
      return false;
    }

    // Check intersection: all words of shorter title present in longer title
    if (targetWords.containsAll(candWords) || candWords.containsAll(targetWords)) {
      return true;
    }

    return false;
  }

  /// Selects the best candidate among a list of candidate tracks for [target].
  static Track? selectBestMatch(Track target, List<Track> candidates, {int maxDeltaMs = 4000}) {
    Track? best;
    int bestScore = -1;

    for (final candidate in candidates) {
      if (!isMatch(target, candidate, maxDeltaMs: maxDeltaMs)) continue;

      int score = 0;
      final cleanTarget = cleanTitle(target.title);
      final cleanCand = cleanTitle(candidate.title);

      if (cleanTarget == cleanCand) score += 50;

      // Prefer closer duration
      if (target.durationMs > 0 && candidate.durationMs > 0) {
        final delta = (target.durationMs - candidate.durationMs).abs();
        score += (maxDeltaMs - delta).clamp(0, maxDeltaMs) ~/ 100;
      }

      // Prefer lossless formats (FLAC/ALAC)
      if (candidate.isLossless) score += 40;

      if (score > bestScore) {
        bestScore = score;
        best = candidate;
      }
    }

    return best;
  }
}
