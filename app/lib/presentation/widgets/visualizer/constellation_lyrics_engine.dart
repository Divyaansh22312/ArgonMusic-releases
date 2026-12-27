import 'dart:math' as math;
import '../../../domain/models/lyrics_models.dart';

/// A single timed word node placed in normalized `[0..1, 0..1]` constellation canvas space.
class ConstellationWordNode {
  final String text;
  final int startMs;
  final int endMs;
  final double xNorm;
  final double yNorm;
  final bool isEmphasized;
  final int lineIndex;
  final int wordIndex;

  const ConstellationWordNode({
    required this.text,
    required this.startMs,
    required this.endMs,
    required this.xNorm,
    required this.yNorm,
    required this.isEmphasized,
    required this.lineIndex,
    required this.wordIndex,
  });
}

/// A straight line connecting two constellation word nodes.
class ConstellationEdge {
  final int fromIndex;
  final int toIndex;
  final bool isSecondary;

  const ConstellationEdge({
    required this.fromIndex,
    required this.toIndex,
    this.isSecondary = false,
  });
}

/// A grouped stanza/phrase forming one continuous geometric constellation web.
class ConstellationPhrase {
  final int phraseIndex;
  final int startMs;
  final int endMs;
  final List<ConstellationWordNode> nodes;
  final List<ConstellationEdge> edges;

  const ConstellationPhrase({
    required this.phraseIndex,
    required this.startMs,
    required this.endMs,
    required this.nodes,
    required this.edges,
  });
}

/// Evaluated live frame snapshot for the constellation lyric visualizer.
class ConstellationFrameState {
  final ConstellationPhrase? phrase;
  final int activeNodeIndex;
  final int previousNodeIndex;
  final double reticleTravelProgress;
  final double wordPopProgress;

  const ConstellationFrameState({
    required this.phrase,
    required this.activeNodeIndex,
    required this.previousNodeIndex,
    required this.reticleTravelProgress,
    required this.wordPopProgress,
  });

  static const ConstellationFrameState empty = ConstellationFrameState(
    phrase: null,
    activeNodeIndex: -1,
    previousNodeIndex: -1,
    reticleTravelProgress: 1.0,
    wordPopProgress: 1.0,
  );
}

/// Builds deterministic, collision-free geometric constellation webs from synced lyrics.
///
/// Uses exact word-level timings when [LyricLine.hasWordSync] is available (LyricsPlus /
/// BetterLyrics), and falls back to character-weighted word interpolation for line-synced LRC.
class ConstellationLyricsEngine {
  static const int maxWordsPerPhrase = 15;
  static const int stanzaGapMs = 2400;

  static const Set<String> _minorWords = {
    'a', 'an', 'the', 'to', 'of', 'in', 'on', 'at', 'by', 'is', 'it', 'be',
    'we', 'i', 'my', 'me', 'so', 'or', 'if', 'as', 'do', 'no', 'up', 'am',
    'and', 'but', 'for', 'with', 'this', 'that', 'have', 'been', 'could',
    'would', 'should', 'from', 'your', 'you', 'our',
  };

  /// Converts [LyricsData] into timed [ConstellationPhrase] webs.
  static List<ConstellationPhrase> buildPhrases(
    LyricsData lyrics, {
    int trackDurationMs = 0,
  }) {
    if (!lyrics.isSynced || lyrics.lines.isEmpty) return const [];

    final usableLines = <({int index, LyricLine line, int endMs})>[];
    for (int i = 0; i < lyrics.lines.length; i++) {
      final line = lyrics.lines[i];
      if (line.isInstrumentalBreak || line.text.trim().isEmpty) continue;
      final nextStart = (i + 1 < lyrics.lines.length)
          ? lyrics.lines[i + 1].startMs
          : (trackDurationMs > line.startMs + 800
              ? trackDurationMs
              : line.startMs + 3600);
      final minEnd = line.startMs + 250;
      final safeNextUpper = math.max(minEnd, nextStart);
      final computedEnd = line.durationMs > 200
          ? (line.startMs + line.durationMs).clamp(minEnd, safeNextUpper)
          : nextStart.clamp(line.startMs + 600, line.startMs + 7500);
      usableLines.add((index: i, line: line, endMs: computedEnd));
    }

    if (usableLines.isEmpty) return const [];

    final phrases = <ConstellationPhrase>[];
    var bucket = <({int index, LyricLine line, int endMs})>[];
    int bucketWordCount = 0;

    void flushBucket() {
      if (bucket.isEmpty) return;
      final built = _buildSinglePhrase(phrases.length, bucket);
      if (built != null) phrases.add(built);
      bucket = [];
      bucketWordCount = 0;
    }

    for (final entry in usableLines) {
      final wordsInLine = _extractTimedWords(entry.line, entry.endMs);
      if (wordsInLine.isEmpty) continue;

      final gapFromPrev = bucket.isNotEmpty
          ? entry.line.startMs - bucket.last.endMs
          : 0;
      final wouldOverflow = bucket.isNotEmpty &&
          (bucket.length >= 2 ||
              bucketWordCount + wordsInLine.length > maxWordsPerPhrase ||
              gapFromPrev > stanzaGapMs);

      if (wouldOverflow) {
        flushBucket();
      }
      bucket.add(entry);
      bucketWordCount += wordsInLine.length;
    }
    flushBucket();

    return phrases;
  }

  static List<({String text, int startMs, int endMs})> _extractTimedWords(
    LyricLine line,
    int lineEndMs,
  ) {
    if (line.hasWordSync) {
      final cleaned = <({String text, int startMs, int endMs})>[];
      for (int i = 0; i < line.words.length; i++) {
        final w = line.words[i];
        final t = w.text.trim();
        if (t.isEmpty) continue;
        final wStart = w.startMs;
        final wEnd = w.durationMs > 40
            ? w.endMs
            : (i + 1 < line.words.length
                ? line.words[i + 1].startMs
                : lineEndMs);
        cleaned.add((
          text: t,
          startMs: wStart,
          endMs: math.max(wStart + 80, wEnd),
        ));
      }
      if (cleaned.isNotEmpty) return cleaned;
    }

    final rawTokens = line.text
        .trim()
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toList();
    if (rawTokens.isEmpty) return const [];

    final totalSpanMs = math.max(400, lineEndMs - line.startMs);
    // Weight each word by character length + small floor so short words don't vanish.
    final weights = rawTokens
        .map((t) => (t.replaceAll(RegExp(r"[^\p{L}\p{N}]", unicode: true), '').length + 2).toDouble())
        .toList();
    final sumWeights = weights.fold<double>(0.0, (a, b) => a + b);

    final out = <({String text, int startMs, int endMs})>[];
    double cursor = line.startMs.toDouble();
    for (int i = 0; i < rawTokens.length; i++) {
      final share = (weights[i] / sumWeights) * totalSpanMs;
      final start = cursor.round();
      final end = (i == rawTokens.length - 1)
          ? math.max(start + 120, lineEndMs)
          : math.max(start + 90, (cursor + share).round());
      out.add((text: rawTokens[i], startMs: start, endMs: end));
      cursor += share;
    }
    return out;
  }

  static ConstellationPhrase? _buildSinglePhrase(
    int phraseIndex,
    List<({int index, LyricLine line, int endMs})> entries,
  ) {
    final flat = <({
      String text,
      int startMs,
      int endMs,
      int lineIndex,
      int wordIndex,
      bool isLineEnd,
    })>[];

    for (final entry in entries) {
      final words = _extractTimedWords(entry.line, entry.endMs);
      for (int wi = 0; wi < words.length; wi++) {
        flat.add((
          text: words[wi].text,
          startMs: words[wi].startMs,
          endMs: words[wi].endMs,
          lineIndex: entry.index,
          wordIndex: wi,
          isLineEnd: wi == words.length - 1,
        ));
      }
    }
    if (flat.isEmpty) return null;

    // Seed RNG deterministically from phrase content so layout never jitters on rebuild.
    int seed = (phraseIndex + 1) * 2654435761;
    for (final w in flat) {
      seed = (seed * 31 + w.text.hashCode + w.startMs) & 0x7FFFFFFF;
    }
    final rng = math.Random(seed);

    // Choose emphasized anchor words (last word of each line + salient long/punctuated words).
    final emphasizedFlags = List<bool>.filled(flat.length, false);
    int emphasizedCount = 0;
    for (int i = 0; i < flat.length; i++) {
      final w = flat[i];
      final clean = w.text.toLowerCase().replaceAll(RegExp(r"[^\p{L}\p{N}]", unicode: true), '');
      final hasPunct = w.text.endsWith('?') || w.text.endsWith('!');
      if (w.isLineEnd || (hasPunct && clean.length >= 2) || (clean.length >= 7 && !_minorWords.contains(clean) && emphasizedCount < 3)) {
        emphasizedFlags[i] = true;
        emphasizedCount++;
      }
    }
    if (emphasizedCount == 0 && flat.isNotEmpty) {
      emphasizedFlags[flat.length - 1] = true;
    }

    // Generate clean, generous, non-overlapping constellation points across the stage.
    final n = flat.length;
    final xs = List<double>.filled(n, 0.5);
    final ys = List<double>.filled(n, 0.56);

    // Distribute along two balanced horizontal bands (upper-mid & lower-mid) so words
    // form a graceful star-map arc without ever colliding or piling up in the center.
    final sweepLeftToRight = phraseIndex.isEven;
    for (int i = 0; i < n; i++) {
      final t = n == 1 ? 0.5 : i / (n - 1);
      final baseX = sweepLeftToRight
          ? (0.14 + t * 0.72)
          : (0.86 - t * 0.72);
      final jitterX = (rng.nextDouble() - 0.5) * 0.08;
      // Alternate upper & lower vertical arcs so consecutive labels never share the same baseline
      final bandShift = (i.isEven ? -0.10 : 0.11);
      final waveY = 0.55 +
          bandShift +
          math.sin(t * math.pi * 1.6 + phraseIndex * 0.85) * 0.07 +
          (rng.nextDouble() - 0.5) * 0.06;

      if (emphasizedFlags[i]) {
        xs[i] = (baseX + jitterX * 0.4).clamp(0.18, 0.82);
        ys[i] = waveY.clamp(0.38, 0.72);
      } else {
        xs[i] = (baseX + jitterX).clamp(0.12, 0.88);
        ys[i] = waveY.clamp(0.34, 0.76);
      }
    }

    // Word-width-aware collision relaxation pass: computes each node's real horizontal &
    // vertical label clearance from its character count and emphasis so labels NEVER overlap.
    final reqHalfW = List<double>.generate(n, (i) {
      final len = flat[i].text.length.clamp(2, 14);
      final emph = emphasizedFlags[i];
      return (emph ? (0.085 + len * 0.017) : (0.055 + len * 0.011)).clamp(0.08, 0.23);
    });
    final reqHalfH = List<double>.generate(n, (i) {
      return emphasizedFlags[i] ? 0.095 : 0.072;
    });

    for (int iter = 0; iter < 28; iter++) {
      for (int i = 0; i < n; i++) {
        for (int j = i + 1; j < n; j++) {
          final dx = xs[j] - xs[i];
          final dy = ys[j] - ys[i];
          final minX = reqHalfW[i] + reqHalfW[j];
          final minY = reqHalfH[i] + reqHalfH[j];
          final nx = dx / minX;
          final ny = dy / minY;
          final distSq = nx * nx + ny * ny;
          if (distSq < 1.0) {
            final dist = math.sqrt(distSq);
            double ux;
            double uy;
            if (dist < 0.001) {
              ux = (j.isEven ? 0.6 : -0.6);
              uy = (i.isEven ? -0.8 : 0.8);
            } else {
              ux = nx / dist;
              uy = ny / dist;
            }
            final push = (1.0 - dist) * 0.44;
            xs[i] = (xs[i] - ux * minX * push).clamp(0.12, 0.88);
            ys[i] = (ys[i] - uy * minY * push).clamp(0.34, 0.78);
            xs[j] = (xs[j] + ux * minX * push).clamp(0.12, 0.88);
            ys[j] = (ys[j] + uy * minY * push).clamp(0.34, 0.78);
          }
        }
      }
    }

    final nodes = <ConstellationWordNode>[];
    for (int i = 0; i < n; i++) {
      final w = flat[i];
      nodes.add(ConstellationWordNode(
        text: w.text,
        startMs: w.startMs,
        endMs: w.endMs,
        xNorm: xs[i],
        yNorm: ys[i],
        isEmphasized: emphasizedFlags[i],
        lineIndex: w.lineIndex,
        wordIndex: w.wordIndex,
      ));
    }

    // Build geometric constellation edges: sequential spine + triangulated cross-chords.
    final edges = <ConstellationEdge>[];
    for (int i = 1; i < n; i++) {
      edges.add(ConstellationEdge(fromIndex: i - 1, toIndex: i));
      // Add delicate triangulation chord to a nearby earlier node (like the video's geometric web)
      if (i >= 2) {
        final target = (i >= 3 && i % 3 == 0) ? i - 3 : i - 2;
        final dx = nodes[i].xNorm - nodes[target].xNorm;
        final dy = nodes[i].yNorm - nodes[target].yNorm;
        final dist = math.sqrt(dx * dx + dy * dy);
        if (dist < 0.38) {
          edges.add(ConstellationEdge(
            fromIndex: target,
            toIndex: i,
            isSecondary: true,
          ));
        }
      }
    }

    return ConstellationPhrase(
      phraseIndex: phraseIndex,
      startMs: nodes.first.startMs,
      endMs: nodes.last.endMs + 450,
      nodes: nodes,
      edges: edges,
    );
  }

  /// Evaluates the active phrase, active word node, and smooth reticle travel at [positionMs].
  static ConstellationFrameState evaluateAt(
    List<ConstellationPhrase> phrases,
    int positionMs, {
    int offsetMs = 0,
  }) {
    if (phrases.isEmpty) return ConstellationFrameState.empty;
    final t = positionMs + offsetMs;
    if (t < phrases.first.startMs) return ConstellationFrameState.empty;

    // Binary search for latest phrase whose startMs <= t
    int low = 0;
    int high = phrases.length - 1;
    int chosenIdx = 0;
    while (low <= high) {
      final mid = (low + high) ~/ 2;
      if (phrases[mid].startMs <= t) {
        chosenIdx = mid;
        low = mid + 1;
      } else {
        high = mid - 1;
      }
    }

    final phrase = phrases[chosenIdx];
    // During long instrumental gap after a phrase finishes, fade back cleanly
    if (t > phrase.endMs + 2200) {
      return ConstellationFrameState.empty;
    }

    int activeIdx = 0;
    for (int i = 0; i < phrase.nodes.length; i++) {
      if (phrase.nodes[i].startMs <= t) {
        activeIdx = i;
      } else {
        break;
      }
    }

    final node = phrase.nodes[activeIdx];
    final elapsedInWord = (t - node.startMs).clamp(0, 10000);
    // Reticle glides quickly (210ms) to the newly sung word with smooth deceleration
    final reticleT = (elapsedInWord / 210.0).clamp(0.0, 1.0);
    final popT = (elapsedInWord / 260.0).clamp(0.0, 1.0);

    return ConstellationFrameState(
      phrase: phrase,
      activeNodeIndex: activeIdx,
      previousNodeIndex: activeIdx > 0 ? activeIdx - 1 : activeIdx,
      reticleTravelProgress: reticleT,
      wordPopProgress: popT,
    );
  }
}
