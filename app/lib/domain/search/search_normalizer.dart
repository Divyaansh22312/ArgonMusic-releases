import 'dart:math' as math;

/// Result of stripping featured-artist credits and parenthetical annotations from a title.
class StrippedTitleParts {
  final String cleanTitle;
  final List<String> featuredArtists;
  final List<String> parenNonFeaturedTokens;

  const StrippedTitleParts({
    required this.cleanTitle,
    this.featuredArtists = const [],
    this.parenNonFeaturedTokens = const [],
  });
}

/// Unicode normalization, diacritic folding, stylised-character mapping,
/// featured-artist extraction, and fuzzy string similarity utilities for search.
class SearchNormalizer {
  const SearchNormalizer._();

  static const Map<String, String> _diacriticMap = {
    'á': 'a', 'à': 'a', 'â': 'a', 'ä': 'a', 'ã': 'a', 'å': 'a', 'ā': 'a', 'ă': 'a', 'ą': 'a',
    'é': 'e', 'è': 'e', 'ê': 'e', 'ë': 'e', 'ē': 'e', 'ĕ': 'e', 'ė': 'e', 'ę': 'e', 'ě': 'e',
    'í': 'i', 'ì': 'i', 'î': 'i', 'ï': 'i', 'ĩ': 'i', 'ī': 'i', 'ĭ': 'i', 'į': 'i', 'ı': 'i',
    'ó': 'o', 'ò': 'o', 'ô': 'o', 'ö': 'o', 'õ': 'o', 'ø': 'o', 'ō': 'o', 'ŏ': 'o', 'ő': 'o',
    'ú': 'u', 'ù': 'u', 'û': 'u', 'ü': 'u', 'ũ': 'u', 'ū': 'u', 'ŭ': 'u', 'ů': 'u', 'ű': 'u', 'ų': 'u',
    'ñ': 'n', 'ń': 'n', 'ņ': 'n', 'ň': 'n',
    'ç': 'c', 'ć': 'c', 'ĉ': 'c', 'ċ': 'c', 'č': 'c',
    'ś': 's', 'ŝ': 's', 'ş': 's', 'š': 's',
    'ź': 'z', 'ż': 'z', 'ž': 'z',
    'ý': 'y', 'ÿ': 'y', 'ŷ': 'y',
    'ł': 'l', 'ĺ': 'l', 'ļ': 'l', 'ľ': 'l',
    'ř': 'r', 'ŕ': 'r', 'ŗ': 'r',
    'ď': 'd', 'đ': 'd', 'ð': 'd',
    'ť': 't', 'ţ': 't', 'ŧ': 't',
    'ğ': 'g', 'ĝ': 'g', 'ġ': 'g', 'ģ': 'g',
    'ĥ': 'h', 'ħ': 'h',
    'ĵ': 'j', 'ķ': 'k',
    'æ': 'ae', 'œ': 'oe', 'ß': 'ss', 'þ': 'th',
  };

  static final RegExp _combiningMarksRegex = RegExp(r'[\u0300-\u036f\u1ab0-\u1aff\u1dc0-\u1dff\u20d0-\u20ff\ufe20-\ufe2f]');

  /// Folds Unicode mathematical styled alphabets, compatibility characters,
  /// combining diacritics, and accented Latin letters into plain ASCII-friendly text.
  static String foldUnicode(String input) {
    if (input.isEmpty) return '';
    final sb = StringBuffer();
    for (final rune in input.runes) {
      // Strip zero-width & combining marks
      if ((rune >= 0x0300 && rune <= 0x036F) ||
          rune == 0x200B ||
          rune == 0x200C ||
          rune == 0x200D ||
          rune == 0xFEFF) {
        continue;
      }
      // Mathematical Alphanumeric Symbols (U+1D400..U+1D7FF) -> ASCII
      final mappedMath = _mapMathAlphanumericRune(rune);
      if (mappedMath != null) {
        sb.write(mappedMath);
        continue;
      }
      // Fullwidth ASCII variants (U+FF01..U+FF5E)
      if (rune >= 0xFF01 && rune <= 0xFF5E) {
        sb.writeCharCode(rune - 0xFEE0);
        continue;
      }
      // Curly quotes / dashes
      if (rune == 0x2018 || rune == 0x2019 || rune == 0x02BC) {
        sb.write("'");
        continue;
      }
      if (rune == 0x201C || rune == 0x201D) {
        sb.write('"');
        continue;
      }
      if (rune == 0x2013 || rune == 0x2014 || rune == 0x2212) {
        sb.write('-');
        continue;
      }
      final ch = String.fromCharCode(rune);
      final lower = ch.toLowerCase();
      final folded = _diacriticMap[lower];
      if (folded != null) {
        sb.write(ch == lower ? folded : folded.toUpperCase());
      } else {
        sb.write(ch);
      }
    }
    return sb.toString().replaceAll(_combiningMarksRegex, '');
  }

  static String? _mapMathAlphanumericRune(int r) {
    // 13 sets of 26-letter uppercase/lowercase blocks in U+1D400..U+1D6A3
    const mathLetterStarts = [
      // Bold, Italic, Bold Italic, Script, Bold Script, Fraktur, Double-Struck, Bold Fraktur,
      // Sans, Sans Bold, Sans Italic, Sans Bold Italic, Monospace
      0x1D400, 0x1D434, 0x1D468, 0x1D49C, 0x1D4D0, 0x1D504, 0x1D538, 0x1D56C,
      0x1D5A0, 0x1D5D4, 0x1D608, 0x1D63C, 0x1D670,
    ];
    for (final start in mathLetterStarts) {
      if (r >= start && r < start + 26) {
        return String.fromCharCode(0x41 + (r - start)); // A-Z
      }
      if (r >= start + 26 && r < start + 52) {
        return String.fromCharCode(0x61 + (r - start - 26)); // a-z
      }
    }
    // Math digits (Bold, Double-Struck, Sans, Sans Bold, Monospace)
    const mathDigitStarts = [0x1D7CE, 0x1D7D8, 0x1D7E2, 0x1D7EC, 0x1D7F6];
    for (final start in mathDigitStarts) {
      if (r >= start && r < start + 10) {
        return String.fromCharCode(0x30 + (r - start));
      }
    }
    return null;
  }

  static final RegExp _parenFeatRegex = RegExp(
    r'[\(\[]\s*(?:feat\.?|ft\.?|featuring|with)\s+([^\)\]]+)[\)\]]',
    caseSensitive: false,
  );

  static final RegExp _inlineFeatRegex = RegExp(
    r'\s+(?:feat\.?|ft\.?|featuring)\s+([^-\(\[\|]+)$',
    caseSensitive: false,
  );

  static final RegExp _parenAnnotationRegex = RegExp(
    r'[\(\[]([^\)\]]+)[\)\]]',
  );

  static final RegExp _trailingDashTagRegex = RegExp(
    r'\s+-\s+(?:official\b.*|lyric\s+video.*|audio\b.*|remaster.*|live\b.*|remix\b.*|acoustic\b.*|slowed\b.*|reverb\b.*|sped\s*up\b.*|karaoke\b.*)$',
    caseSensitive: false,
  );

  static const List<String> _annotationHints = [
    'official', 'video', 'audio', 'live', 'sped up', 'sped-up', 'slowed',
    'reverb', 'remix', 'lyric', 'lyrics', 'lyrical', 'visualizer', 'deluxe',
    'bonus', 'remaster', 'karaoke', 'instrumental', 'acoustic', 'unplugged',
    'explicit', 'clean', 'radio edit', 'male key', 'female key', 'original',
    'cover', 'tribute', 'version', 'edit', 'mix', 'mashup', '8d', 'from ',
    'hd', '4k', 'hq',
  ];

  /// Separates featured artists and parenthetical annotations from a track title
  /// while preserving non-annotation parentheticals (e.g. "(Part II)").
  static StrippedTitleParts stripTitleParts(String title) {
    var working = foldUnicode(title);
    final featured = <String>[];
    final parenTokens = <String>[];

    // 1. Extract (feat. X) / [ft. X] / (with X)
    working = working.replaceAllMapped(_parenFeatRegex, (m) {
      final rawFeat = (m.group(1) ?? '').trim();
      if (rawFeat.isNotEmpty) {
        for (final part in rawFeat.split(RegExp(r',|&|\band\b|\bx\b', caseSensitive: false))) {
          final p = part.trim();
          if (p.isNotEmpty) featured.add(p);
        }
      }
      return ' ';
    });

    // 2. Extract inline "feat. X" / "ft. X"
    working = working.replaceAllMapped(_inlineFeatRegex, (m) {
      final rawFeat = (m.group(1) ?? '').trim();
      if (rawFeat.isNotEmpty) {
        for (final part in rawFeat.split(RegExp(r',|&|\band\b|\bx\b', caseSensitive: false))) {
          final p = part.trim();
          if (p.isNotEmpty) featured.add(p);
        }
      }
      return ' ';
    });

    // 3. Strip parenthetical annotations & record non-featured tokens (useful to spot covers!)
    working = working.replaceAllMapped(_parenAnnotationRegex, (m) {
      final inner = (m.group(1) ?? '').trim();
      final innerLower = inner.toLowerCase();
      final isAnnotation = _annotationHints.any(innerLower.contains);
      if (isAnnotation) {
        return ' ';
      }
      // Keep track of non-annotation parenthetical words (like "(Sam Smith)" in a cover title)
      final normInner = normalizePlain(inner);
      if (normInner.isNotEmpty) {
        parenTokens.addAll(normInner.split(' ').where((t) => t.isNotEmpty));
      }
      // Preserve structural subtitle modifiers like (Intro), (Outro), (Interlude), (Part 2)
      if (RegExp(r'\b(?:intro|outro|interlude|skit|prelude|finale|part|pt\.?)\b', caseSensitive: false)
          .hasMatch(innerLower)) {
        return ' $inner ';
      }
      // Still strip short parenthetical artist attributions like "(Alan Walker)" from canonical title match
      if (inner.split(RegExp(r'\s+')).length <= 4) {
        return ' ';
      }
      return ' $inner ';
    });

    working = working.replaceAll(_trailingDashTagRegex, ' ');
    return StrippedTitleParts(
      cleanTitle: working.replaceAll(RegExp(r'\s+'), ' ').trim(),
      featuredArtists: featured,
      parenNonFeaturedTokens: parenTokens,
    );
  }

  /// Collapses dot-separated acronyms like "g.o.a.t." -> "goat" or "a.p.t." -> "apt"
  /// before punctuation stripping.
  static String _collapseDotAcronyms(String s) {
    var out = s.replaceAllMapped(
      RegExp(r'\b([a-z0-9])\.(?=[a-z0-9](?:\.|\b))', caseSensitive: false),
      (m) => m.group(1)!,
    );
    // Trailing dot on single-letter acronym tail e.g. "goat."
    out = out.replaceAll(RegExp(r'(?<=\b[a-z0-9]{2,})\.(?=\s|$)', caseSensitive: false), '');
    return out;
  }

  /// Standard plain normalisation: Unicode fold -> lowercase -> strip punctuation -> collapse spaces.
  static String normalizePlain(String input) {
    if (input.isEmpty) return '';
    final folded = _collapseDotAcronyms(foldUnicode(input).toLowerCase());
    return folded
        .replaceAll(RegExp(r"['’`]"), '') // don't split "don't" -> "don t" or "taylor's" -> "taylor s"
        .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  /// Normalises a track title by stripping feat./ft./with and variant parentheticals first.
  static String normalizeTitlePlain(String title) {
    final parts = stripTitleParts(title);
    return normalizePlain(parts.cleanTitle);
  }

  static const Map<String, String> _stylisedCharPrimary = {
    '!': 'i',
    '¡': 'i',
    '|': 'i',
    '0': 'o',
    '3': 'e',
    '€': 'e',
    '1': 'i',
    r'$': 's',
    '5': 's',
    '@': 'a',
    '4': 'a',
    '7': 't',
    '+': 't',
  };

  /// Produces stylised-character normalised forms so "FE!N" -> "fein",
  /// "st@rboy" -> "starboy", "s!ck0 m0de" -> "sicko mode", "ke$ha" -> "kesha",
  /// "p!nk" -> "pink", and "1ove" -> ["iove", "love"].
  /// Pure numeric tokens like "295" or "1989" are preserved untouched.
  static List<String> normalizeStylisedForms(String input, {bool stripTitleAnnotations = false}) {
    if (input.isEmpty) return const [''];
    final base = stripTitleAnnotations ? stripTitleParts(input).cleanTitle : foldUnicode(input);
    final lower = _collapseDotAcronyms(base.toLowerCase());
    final rawTokens = lower.split(RegExp(r'\s+')).where((t) => t.isNotEmpty).toList();

    final primaryTokens = <String>[];
    final altTokens = <String>[];
    bool hasAlt = false;

    for (final tok in rawTokens) {
      // Remove apostrophes inside words
      final cleanTok = tok.replaceAll(RegExp(r"['’`]"), '');
      final isPureDigits = RegExp(r'^[\d\W]+$').hasMatch(cleanTok) &&
          RegExp(r'\d').hasMatch(cleanTok) &&
          !RegExp(r'[!@$€|]').hasMatch(cleanTok);

      if (isPureDigits) {
        final digitsOnly = cleanTok.replaceAll(RegExp(r'[^a-z0-9]'), '');
        if (digitsOnly.isNotEmpty) {
          primaryTokens.add(digitsOnly);
          altTokens.add(digitsOnly);
        }
        continue;
      }

      // Check if token has letters (or stylised symbols between/alongside letters)
      final hasLetterOrStylisedSymbol = RegExp(r'[a-z!@$€|]').hasMatch(cleanTok);
      final sb1 = StringBuffer();
      final sb2 = StringBuffer();

      for (int i = 0; i < cleanTok.length; i++) {
        final ch = cleanTok[i];
        if (RegExp(r'[a-z]').hasMatch(ch)) {
          sb1.write(ch);
          sb2.write(ch);
          continue;
        }
        if (hasLetterOrStylisedSymbol && _stylisedCharPrimary.containsKey(ch)) {
          final mapped = _stylisedCharPrimary[ch]!;
          sb1.write(mapped);
          if (ch == '1' || ch == '|') {
            sb2.write('l');
            hasAlt = true;
          } else {
            sb2.write(mapped);
          }
          continue;
        }
        if (RegExp(r'[0-9]').hasMatch(ch)) {
          sb1.write(ch);
          sb2.write(ch);
        } else {
          // Separator punctuation (hyphens, slashes, etc.) splits subwords
          sb1.write(' ');
          sb2.write(' ');
        }
      }

      final p = sb1.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
      final a = sb2.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
      if (p.isNotEmpty) primaryTokens.add(p);
      if (a.isNotEmpty) altTokens.add(a);
    }

    final primary = primaryTokens.join(' ').replaceAll(RegExp(r'\s+'), ' ').trim();
    if (!hasAlt) return [primary];
    final alt = altTokens.join(' ').replaceAll(RegExp(r'\s+'), ' ').trim();
    if (alt == primary) return [primary];
    return [primary, alt];
  }

  /// Strips connector words like "by", "feat", "ft", "featuring", "with" from normalised text.
  static String stripConnectors(String normalized) {
    return normalized
        .replaceAll(RegExp(r'\b(?:by|feat|ft|featuring|with)\b'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  /// Optimal String Alignment (restricted Damerau-Levenshtein) edit distance.
  static int damerauLevenshtein(String a, String b) {
    if (a == b) return 0;
    if (a.isEmpty) return b.length;
    if (b.isEmpty) return a.length;

    final la = a.length;
    final lb = b.length;
    final d = List.generate(la + 1, (_) => List<int>.filled(lb + 1, 0));
    for (int i = 0; i <= la; i++) {
      d[i][0] = i;
    }
    for (int j = 0; j <= lb; j++) {
      d[0][j] = j;
    }
    for (int i = 1; i <= la; i++) {
      for (int j = 1; j <= lb; j++) {
        final cost = a.codeUnitAt(i - 1) == b.codeUnitAt(j - 1) ? 0 : 1;
        var val = math.min(
          math.min(d[i - 1][j] + 1, d[i][j - 1] + 1),
          d[i - 1][j - 1] + cost,
        );
        if (i > 1 &&
            j > 1 &&
            a.codeUnitAt(i - 1) == b.codeUnitAt(j - 2) &&
            a.codeUnitAt(i - 2) == b.codeUnitAt(j - 1)) {
          val = math.min(val, d[i - 2][j - 2] + 1);
        }
        d[i][j] = val;
      }
    }
    return d[la][lb];
  }

  /// Jaro-Winkler similarity in [0.0, 1.0].
  static double jaroWinkler(String s1, String s2) {
    if (s1 == s2) return 1.0;
    if (s1.isEmpty || s2.isEmpty) return 0.0;

    final maxDist = math.max(0, (math.max(s1.length, s2.length) ~/ 2) - 1);
    final s1Matches = List<bool>.filled(s1.length, false);
    final s2Matches = List<bool>.filled(s2.length, false);

    int matches = 0;
    for (int i = 0; i < s1.length; i++) {
      final start = math.max(0, i - maxDist);
      final end = math.min(i + maxDist + 1, s2.length);
      for (int j = start; j < end; j++) {
        if (s2Matches[j]) continue;
        if (s1.codeUnitAt(i) != s2.codeUnitAt(j)) continue;
        s1Matches[i] = true;
        s2Matches[j] = true;
        matches++;
        break;
      }
    }
    if (matches == 0) return 0.0;

    int k = 0;
    int transpositions = 0;
    for (int i = 0; i < s1.length; i++) {
      if (!s1Matches[i]) continue;
      while (!s2Matches[k]) {
        k++;
      }
      if (s1.codeUnitAt(i) != s2.codeUnitAt(k)) transpositions++;
      k++;
    }

    final m = matches.toDouble();
    final jaro = (m / s1.length + m / s2.length + (m - transpositions / 2.0) / m) / 3.0;

    int prefix = 0;
    final prefixLimit = math.min(4, math.min(s1.length, s2.length));
    for (int i = 0; i < prefixLimit; i++) {
      if (s1.codeUnitAt(i) == s2.codeUnitAt(i)) {
        prefix++;
      } else {
        break;
      }
    }
    return jaro + prefix * 0.1 * (1.0 - jaro);
  }

  /// Bounded fuzzy similarity with strict guards for short strings so unrelated
  /// 2-3 char titles never accidentally score high.
  static double boundedFuzzySimilarity(String a, String b) {
    if (a.isEmpty || b.isEmpty) return 0.0;
    if (a == b) return 1.0;
    final minLen = math.min(a.length, b.length);
    final maxLen = math.max(a.length, b.length);
    if (minLen < 4) return 0.0;
    if (maxLen > minLen * 2 + 2) return 0.0;

    final dist = damerauLevenshtein(a, b);
    final maxAllowedDist = minLen <= 5 ? 1 : (minLen <= 10 ? 2 : 3);
    if (dist <= maxAllowedDist) {
      return 1.0 - (dist / maxLen);
    }
    final jw = jaroWinkler(a, b);
    return jw >= 0.88 ? jw : 0.0;
  }
}
