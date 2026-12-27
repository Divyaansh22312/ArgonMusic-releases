import '../../data/lyrics/lyricsplus_client.dart';
import '../models/lyrics_models.dart';
import '../models/music_models.dart';

/// Resolves the best / catchiest musical hook (Chorus / drop / peak section) timestamp in milliseconds.
/// Uses structured songParts metadata when available, repeated-chorus synced lyrics detection next,
/// peak lyrical density after the intro, and an intelligent duration-scaled heuristic as fallback.
class BestPartService {
  const BestPartService._();

  static ({int timestampMs, String label}) resolveBestPart({
    required Track track,
    required int totalDurationMs,
    LyricsData? lyrics,
  }) {
    final safeTotal = totalDurationMs > 0
        ? totalDurationMs
        : (track.durationMs > 0 ? track.durationMs : 180000);

    // 1. Exact Chorus metadata hint from LyricsPlus V2 songParts
    final chorusHint = LyricsPlusClient.getCachedChorusStartMs(track);
    if (chorusHint != null &&
        chorusHint > 4000 &&
        chorusHint < (safeTotal * 0.85)) {
      return (timestampMs: chorusHint, label: 'Chorus');
    }

    // 2. Synced Lyrics repeated-hook & density analysis
    if (lyrics != null && lyrics.isSynced && lyrics.lines.length >= 6) {
      final detected = _detectHookFromLyrics(lyrics.lines, safeTotal);
      if (detected != null) {
        return detected;
      }
    }

    // 3. Smart duration-scaled structural fallback (skips typical intros proportionally)
    final double ratio;
    if (safeTotal < 135000) {
      ratio = 0.30; // Short tracks enter hook early
    } else if (safeTotal <= 240000) {
      ratio = 0.34; // Standard 2:15 - 4:00 tracks
    } else if (safeTotal <= 360000) {
      ratio = 0.32; // Longer 4-6 min songs (after first verse + build)
    } else {
      ratio = 0.28; // Long acoustic / Sufi / progressive tracks (e.g. Kun Faya Kun 7:50 -> ~2:12)
    }

    final fallbackMs = (safeTotal * ratio).round().clamp(12000, safeTotal - 10000);
    return (timestampMs: fallbackMs, label: 'Highlight');
  }

  static int resolveBestPartMs({
    required Track track,
    required int totalDurationMs,
    LyricsData? lyrics,
  }) {
    return resolveBestPart(
      track: track,
      totalDurationMs: totalDurationMs,
      lyrics: lyrics,
    ).timestampMs;
  }

  static ({int timestampMs, String label})? _detectHookFromLyrics(
    List<LyricLine> lines,
    int totalDurationMs,
  ) {
    final minStartMs = (totalDurationMs * 0.16).round();
    final maxStartMs = (totalDurationMs * 0.68).round();

    String normLine(String raw) => raw
        .toLowerCase()
        .replaceAll(RegExp(r'[^\p{L}\p{N}\s]', unicode: true), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();

    final normalized = lines.map((l) => normLine(l.text)).toList(growable: false);
    final freq = <String, int>{};
    for (final n in normalized) {
      if (n.length < 4) continue;
      freq[n] = (freq[n] ?? 0) + 1;
    }

    // Look for first contiguous chorus cluster (>=2 lines that repeat in song) inside sweet spot
    for (int i = 0; i < lines.length - 1; i++) {
      final line = lines[i];
      if (line.startMs < minStartMs) continue;
      if (line.startMs > maxStartMs) break;
      final curFreq = freq[normalized[i]] ?? 0;
      final nextFreq = freq[normalized[i + 1]] ?? 0;
      if (curFreq >= 2 && nextFreq >= 2) {
        return (timestampMs: line.startMs, label: 'Chorus');
      }
    }

    // Next: single strongly repeated hook line inside sweet spot (>=3 occurrences)
    for (int i = 0; i < lines.length; i++) {
      final line = lines[i];
      if (line.startMs < minStartMs || line.startMs > maxStartMs) continue;
      if ((freq[normalized[i]] ?? 0) >= 3) {
        return (timestampMs: line.startMs, label: 'Hook');
      }
    }

    // Fallback with lyrics: pick highest short-window lyrical cadence inside 22%..60%
    int? peakMs;
    double bestDensity = -1;
    final densityStart = (totalDurationMs * 0.22).round();
    final densityEnd = (totalDurationMs * 0.60).round();
    for (int i = 0; i < lines.length - 2; i++) {
      final start = lines[i].startMs;
      if (start < densityStart || start > densityEnd) continue;
      final spanMs = (lines[i + 2].startMs - start).clamp(1500, 30000);
      final charSum = normalized[i].length +
          normalized[i + 1].length +
          normalized[i + 2].length;
      final density = charSum / (spanMs / 1000.0);
      if (density > bestDensity) {
        bestDensity = density;
        peakMs = start;
      }
    }
    if (peakMs != null) {
      return (timestampMs: peakMs, label: 'Peak');
    }
    return null;
  }
}
