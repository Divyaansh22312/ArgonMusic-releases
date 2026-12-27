import '../models/lyrics_models.dart';

class LrcParser {
  // Matches [mm:ss.xx], [mm:ss:xx], [mm:ss,xx] or [mm:ss.xxx]
  static final RegExp _timestampRegex = RegExp(r'\[(\d{1,3}):(\d{2})(?:[.:,](\d{1,3}))?\]');
  
  // Matches <mm:ss.xx>, <mm:ss:xx>, <mm:ss,xx> or <mm:ss.xxx> inside enhanced LRC
  static final RegExp _wordTimestampRegex = RegExp(r'<(\d{1,3}):(\d{2})(?:[.:,](\d{1,3}))?>');
  
  // Matches [offset:+/-ms]
  static final RegExp _offsetRegex = RegExp(r'\[offset:\s*([+-]?\d+)\s*\]', caseSensitive: false);

  /// Parse an LRC string into a structured [LyricsData].
  static LyricsData parse(
    String lrcContent, {
    required String trackId,
    String source = 'LRC File',
    int? totalTrackDurationMs,
  }) {
    if (lrcContent.trim().isEmpty) {
      return LyricsData(
        trackId: trackId,
        source: source,
        isSynced: false,
        lines: const [],
        plainText: '',
      );
    }

    final rawLines = lrcContent.split(RegExp(r'\r?\n'));
    int globalOffsetMs = 0;
    final List<LyricLine> parsedLines = [];
    bool hasWordTimestamps = false;

    // Check for global [offset:ms] header
    for (final rawLine in rawLines) {
      final offsetMatch = _offsetRegex.firstMatch(rawLine);
      if (offsetMatch != null) {
        globalOffsetMs = int.tryParse(offsetMatch.group(1) ?? '0') ?? 0;
        break;
      }
    }

    for (final rawLine in rawLines) {
      final trimmed = rawLine.trim();
      if (trimmed.isEmpty) continue;

      // Extract all line timestamps: e.g. [00:12.34][00:45.67] Chorus
      final matches = _timestampRegex.allMatches(trimmed).toList();
      if (matches.isEmpty) {
        // Skip header lines like [ti:...], [ar:...]
        continue;
      }

      // The text is whatever is after the last timestamp
      final lastMatch = matches.last;
      final textContent = trimmed.substring(lastMatch.end).trim();

      // Check if text has word-level timestamps <mm:ss.xx>
      List<LyricWord> words = [];
      if (_wordTimestampRegex.hasMatch(textContent)) {
        words = _parseWordTimestamps(textContent, globalOffsetMs);
        if (words.isNotEmpty) {
          hasWordTimestamps = true;
        }
      }

      // Cleaned display text (strip word tags if any and normalize whitespace)
      final cleanText = textContent
          .replaceAll(_wordTimestampRegex, '')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();

      // Create a line for every timestamp (handles repeated chorus)
      for (final m in matches) {
        final startMs = _parseTimestamp(m) + globalOffsetMs;
        parsedLines.add(
          LyricLine(
            startMs: startMs < 0 ? 0 : startMs,
            text: cleanText,
            words: words,
          ),
        );
      }
    }

    if (parsedLines.isEmpty) {
      // Unsynced plain text fallback
      return LyricsData(
        trackId: trackId,
        source: source,
        isSynced: false,
        lines: const [],
        plainText: lrcContent,
      );
    }

    // Sort chronologically
    parsedLines.sort((a, b) => a.startMs.compareTo(b.startMs));

    // Calculate line durations and insert instrumental pauses
    final List<LyricLine> finalLines = [];
    
    // Check if there is a long instrumental intro (> 6 seconds)
    if (parsedLines.first.startMs > 6000) {
      finalLines.add(
        LyricLine(
          startMs: 0,
          text: '♪ ♪ ♪',
          durationMs: parsedLines.first.startMs,
          isInstrumentalBreak: true,
        ),
      );
    }

    for (int i = 0; i < parsedLines.length; i++) {
      final current = parsedLines[i];
      final next = (i + 1 < parsedLines.length) ? parsedLines[i + 1] : null;

      final duration = next != null
          ? (next.startMs - current.startMs)
          : (totalTrackDurationMs != null && totalTrackDurationMs > current.startMs
              ? totalTrackDurationMs - current.startMs
              : 5000);

      // If gap between this line and next line is long (> 10s), add line then add instrumental line
      if (next != null && (next.startMs - current.startMs) > 10000) {
        final lineDuration = current.words.isNotEmpty
            ? (current.words.last.endMs - current.startMs).clamp(3000, 8000)
            : ((next.startMs - current.startMs) > 14000 ? 6000 : (next.startMs - current.startMs - 4000));
        finalLines.add(current.copyWith(durationMs: lineDuration));
        
        final instrumentalStart = current.startMs + lineDuration;
        final instrumentalDuration = next.startMs - instrumentalStart;
        if (instrumentalDuration >= 3500) {
          finalLines.add(
            LyricLine(
              startMs: instrumentalStart,
              text: '♪ ♪ ♪',
              durationMs: instrumentalDuration,
              isInstrumentalBreak: true,
            ),
          );
        }
      } else {
        finalLines.add(current.copyWith(durationMs: duration > 0 ? duration : 3000));
      }
    }

    return LyricsData(
      trackId: trackId,
      source: source,
      isSynced: true,
      isWordSynced: hasWordTimestamps,
      lines: finalLines,
      plainText: lrcContent,
    );
  }

  /// Parses [mm:ss.xx] or [mm:ss.xxx] into milliseconds.
  static int _parseTimestamp(Match match) {
    final minutes = int.parse(match.group(1)!);
    final seconds = int.parse(match.group(2)!);
    final fractionStr = match.group(3);

    int ms = 0;
    if (fractionStr != null) {
      if (fractionStr.length == 2) {
        // Centiseconds (1/100 s)
        ms = int.parse(fractionStr) * 10;
      } else if (fractionStr.length >= 3) {
        // Milliseconds (1/1000 s)
        ms = int.parse(fractionStr.substring(0, 3));
      } else if (fractionStr.length == 1) {
        ms = int.parse(fractionStr) * 100;
      }
    }

    return (minutes * 60 + seconds) * 1000 + ms;
  }

  /// Parses word-level timestamps in Enhanced LRC e.g. `<00:12.50> Word <00:13.00> Another`
  static List<LyricWord> _parseWordTimestamps(String text, int globalOffsetMs) {
    final List<LyricWord> words = [];
    final matches = _wordTimestampRegex.allMatches(text).toList();
    if (matches.isEmpty) return words;

    for (int i = 0; i < matches.length; i++) {
      final currentMatch = matches[i];
      final startMs = _parseTimestamp(currentMatch) + globalOffsetMs;

      // The word text is between the end of this tag and the start of the next tag
      final textStart = currentMatch.end;
      final textEnd = (i + 1 < matches.length) ? matches[i + 1].start : text.length;
      final wordText = text.substring(textStart, textEnd).trim();

      if (wordText.isNotEmpty) {
        final nextStartMs = (i + 1 < matches.length)
            ? _parseTimestamp(matches[i + 1]) + globalOffsetMs
            : startMs + 600;

        final durationMs = nextStartMs > startMs ? nextStartMs - startMs : 500;

        words.add(
          LyricWord(
            text: wordText,
            startMs: startMs < 0 ? 0 : startMs,
            durationMs: durationMs,
          ),
        );
      }
    }

    return words;
  }
}
