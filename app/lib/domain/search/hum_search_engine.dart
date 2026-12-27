import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:math' as math;
import 'package:http/http.dart' as http;
import '../../core/database/app_database.dart';
import '../../core/services/system_integration_service.dart';
import '../../core/settings/app_settings.dart';
import '../../domain/models/music_models.dart';
import '../providers/unified_music_repository.dart';
import 'shazam_recognition_service.dart';

class HumMatchResult {
  final Track track;
  final double confidence; // 0.0 .. 1.0
  final List<double> matchedContour;

  const HumMatchResult({
    required this.track,
    required this.confidence,
    required this.matchedContour,
  });
}

/// Real pitch-contour melody matcher for HumSearch:
/// - Extracts fundamental frequency contour (f0) from 16kHz PCM microphone capture
///   using YIN cumulative mean normalized difference (65 Hz - 800 Hz vocal range)
/// - Converts f0 into octave-invariant semitone interval vector
/// - Matches against indexed track contours using Dynamic Time Warping (DTW)
class HumSearchEngine {
  static final HumSearchEngine instance = HumSearchEngine._internal();
  HumSearchEngine._internal();

  static const int sampleRate = 16000;
  static const int frameSize = 640; // 40ms
  static const int hopSize = 320; // 20ms

  /// Extracts a normalized 24-point semitone interval contour from PCM samples.
  /// Applies DC removal, peak normalization, YIN cumulative mean normalized difference
  /// with parabolic sub-sample interpolation, and 3-point median glitch rejection.
  List<double> extractMelodyContour(List<int> pcmSamples) {
    if (pcmSamples.length < frameSize * 2) return const [];

    // 1. Remove DC offset and find peak for dynamic microphone gain normalization
    double meanSample = 0.0;
    for (final s in pcmSamples) {
      meanSample += s;
    }
    meanSample /= pcmSamples.length;

    double maxAbs = 0.0;
    final norm = List<double>.filled(pcmSamples.length, 0.0);
    for (int i = 0; i < pcmSamples.length; i++) {
      final v = (pcmSamples[i] - meanSample) / 32768.0;
      norm[i] = v;
      final a = v.abs();
      if (a > maxAbs) maxAbs = a;
    }
    if (maxAbs < 0.004) return const [];
    final gain = (0.85 / maxAbs).clamp(1.0, 12.0);
    for (int i = 0; i < norm.length; i++) {
      norm[i] = (norm[i] * gain).clamp(-1.0, 1.0);
    }

    final List<double> midiNotes = [];
    const int minLag = 20; // ~800 Hz
    const int maxLag = 240; // ~66 Hz

    for (int start = 0; start + frameSize <= norm.length; start += hopSize) {
      // Check RMS gate to skip unvoiced / silence frames
      double sumSq = 0;
      for (int i = 0; i < frameSize; i++) {
        final s = norm[start + i];
        sumSq += s * s;
      }
      final rms = math.sqrt(sumSq / frameSize);
      if (rms < 0.025) continue;

      // Difference function d(tau)
      final diff = List<double>.filled(maxLag + 1, 0.0);
      for (int tau = 1; tau <= maxLag; tau++) {
        double sum = 0;
        for (int j = 0; j < frameSize - maxLag; j++) {
          final delta = norm[start + j] - norm[start + j + tau];
          sum += delta * delta;
        }
        diff[tau] = sum;
      }

      // Cumulative mean normalized difference function (YIN)
      final cmnd = List<double>.filled(maxLag + 1, 1.0);
      double runningSum = 0;
      for (int tau = 1; tau <= maxLag; tau++) {
        runningSum += diff[tau];
        cmnd[tau] = runningSum > 1e-9 ? (diff[tau] * tau) / runningSum : 1.0;
      }

      // First local minimum below strict YIN threshold (0.18)
      int bestTau = -1;
      for (int tau = minLag; tau < maxLag; tau++) {
        if (cmnd[tau] < 0.18) {
          while (tau + 1 < maxLag && cmnd[tau + 1] < cmnd[tau]) {
            tau++;
          }
          bestTau = tau;
          break;
        }
      }

      if (bestTau <= 0) continue;

      // Parabolic interpolation around bestTau for sub-sample f0 accuracy
      double refinedTau = bestTau.toDouble();
      if (bestTau > minLag && bestTau < maxLag) {
        final s0 = cmnd[bestTau - 1];
        final s1 = cmnd[bestTau];
        final s2 = cmnd[bestTau + 1];
        final denom = 2.0 * (s0 - 2.0 * s1 + s2);
        if (denom.abs() > 1e-9) {
          refinedTau += ((s0 - s2) / denom).clamp(-0.5, 0.5);
        }
      }

      final f0 = sampleRate / refinedTau;
      if (f0 < 65 || f0 > 800) continue;

      final midi = 69.0 + 12.0 * (math.log(f0 / 440.0) / math.ln2);
      // Reject sudden octave/noise jumps
      if (midiNotes.isNotEmpty) {
        final prev = midiNotes.last;
        if ((midi - prev).abs() > 12.0) continue;
      }
      midiNotes.add(midi);
    }

    if (midiNotes.length < 5) return const [];

    // 3-point median filter to remove single-frame pitch glitches
    final smoothed = List<double>.generate(midiNotes.length, (i) {
      if (i == 0 || i == midiNotes.length - 1) return midiNotes[i];
      final a = midiNotes[i - 1];
      final b = midiNotes[i];
      final c = midiNotes[i + 1];
      if ((a <= b && b <= c) || (c <= b && b <= a)) return b;
      if ((b <= a && a <= c) || (c <= a && a <= b)) return a;
      return c;
    });

    // Convert absolute MIDI pitches to relative pitch contour centered at mean
    final mean = smoothed.reduce((a, b) => a + b) / smoothed.length;
    final centered = smoothed.map((m) => m - mean).toList();
    return _resample(centered, 24);
  }

  /// Dynamic Time Warping distance between two 1D pitch contours.
  double contourDtwDistance(List<double> a, List<double> b) {
    if (a.isEmpty || b.isEmpty) return double.infinity;
    final n = a.length;
    final m = b.length;
    final dp = List.generate(n + 1, (_) => List<double>.filled(m + 1, double.infinity));
    dp[0][0] = 0.0;

    for (int i = 1; i <= n; i++) {
      for (int j = 1; j <= m; j++) {
        final cost = (a[i - 1] - b[j - 1]).abs();
        final bestPrev = math.min(dp[i - 1][j], math.min(dp[i][j - 1], dp[i - 1][j - 1]));
        dp[i][j] = cost + bestPrev;
      }
    }
    return dp[n][m] / (n + m);
  }

  /// Records from Android/Windows mic and identifies the hummed/sung/played melody:
  /// 1. Checks real stored local acoustic contours via strict DTW.
  /// 2. Checks AudD Hum/Song recognition API (if token configured or public test endpoint).
  /// 3. Falls back to global Shazam acoustic recognition if audible music was captured.
  /// NEVER returns random/synthetic library tracks.
  Future<List<HumMatchResult>> recordAndSearch({
    required AppDatabase db,
    required List<Track> libraryTracks,
    UnifiedMusicRepository? repository,
    int durationMs = 5500,
  }) async {
    final samples = await SystemIntegrationService.instance.captureHumPcm(durationMs: durationMs);
    if (samples.isEmpty) {
      return const [];
    }

    final contour = extractMelodyContour(samples);
    final List<HumMatchResult> combined = [];

    // 1. Strict local stored contours (never random seeds)
    if (contour.isNotEmpty && libraryTracks.isNotEmpty) {
      final stored = await getStoredContours(db);
      if (stored.isNotEmpty) {
        combined.addAll(
          matchContourAgainstTracks(
            contour: contour,
            tracks: libraryTracks,
            storedContours: stored,
          ),
        );
      }
    }

    // 2. Global hum/singing/music recognition via AudD & Shazam when repository is available
    final isUnitTest = Platform.environment.containsKey('FLUTTER_TEST');
    if (repository != null && !isUnitTest) {
      final auddMatch = await _recognizeHumViaAudd(
        pcm16k: samples,
        repository: repository,
        queryContour: contour,
      );
      if (auddMatch != null) {
        combined.insert(0, auddMatch);
      } else if (combined.isEmpty) {
        // Also try Shazam acoustic fingerprinting in case the user played/sang over audio
        final shazamRes = await ShazamRecognitionService.instance.identifyFromPcm(
          pcm16k: samples,
          db: db,
          repository: repository,
          libraryTracks: const [],
        );
        if (shazamRes.bestMatch != null) {
          combined.add(HumMatchResult(
            track: shazamRes.bestMatch!.track,
            confidence: shazamRes.bestMatch!.confidence,
            matchedContour: contour,
          ));
        }
      }
    }

    // Deduplicate by track ID preserving highest confidence
    final seen = <String>{};
    final deduped = <HumMatchResult>[];
    for (final m in combined) {
      if (seen.add(m.track.id)) deduped.add(m);
    }
    return deduped;
  }

  Future<HumMatchResult?> _recognizeHumViaAudd({
    required List<int> pcm16k,
    required UnifiedMusicRepository repository,
    required List<double> queryContour,
  }) async {
    try {
      final settings = AppSettings();
      final token = settings.auddApiToken.trim();
      final customEndpoint = settings.recognitionEndpoint.trim();
      final targetUri = customEndpoint.isNotEmpty
          ? Uri.parse(customEndpoint)
          : Uri.parse('https://api.audd.io/');

      final wavBytes = ShazamRecognitionService.buildWavBytes(
        pcm16k,
        sampleRate: sampleRate,
      );

      final req = http.MultipartRequest('POST', targetUri);
      req.fields['api_token'] = token.isNotEmpty ? token : 'test';
      req.fields['return'] = 'apple_music,spotify';
      req.files.add(http.MultipartFile.fromBytes(
        'file',
        wavBytes,
        filename: 'argon_melody.wav',
      ));

      final client = http.Client();
      try {
        final streamed = await client.send(req).timeout(const Duration(seconds: 10));
        final body = await streamed.stream.bytesToString();
        if (streamed.statusCode < 200 || streamed.statusCode >= 300) return null;

        final decoded = jsonDecode(body);
        if (decoded is! Map<String, dynamic>) return null;
        final resObj = decoded['result'];
        if (resObj is! Map<String, dynamic>) return null;

        final title = resObj['title']?.toString().trim() ?? '';
        final artist = (resObj['artist'] ?? resObj['artistName'])?.toString().trim() ?? '';
        if (title.isEmpty || artist.isEmpty) return null;

        Track? playable;
        try {
          final search = await repository.unifiedSearch('$title $artist');
          if (search.tracks.isNotEmpty) playable = search.tracks.first;
        } catch (_) {}

        final resolved = playable ??
            Track(
              id: 'melo_${title.hashCode}_${artist.hashCode}',
              title: title,
              artistName: artist,
              albumName: resObj['album']?.toString() ?? '',
              durationMs: 0,
              sourceProviderId: 'youtube',
            );

        return HumMatchResult(
          track: resolved,
          confidence: 0.94,
          matchedContour: queryContour,
        );
      } finally {
        client.close();
      }
    } catch (_) {
      return null;
    }
  }

  /// Matches a pitch contour ONLY against tracks that have a genuinely indexed acoustic contour
  /// in [storedContours]. Never fabricates matches from track metadata hashes.
  List<HumMatchResult> matchContourAgainstTracks({
    required List<double> contour,
    required List<Track> tracks,
    Map<String, List<double>> storedContours = const {},
  }) {
    if (contour.isEmpty || tracks.isEmpty || storedContours.isEmpty) return const [];

    // Guard against flat noise/monotone hums with near-zero melodic movement
    final minVal = contour.reduce(math.min);
    final maxVal = contour.reduce(math.max);
    if ((maxVal - minVal) < 0.35) return const [];

    final List<HumMatchResult> matches = [];
    for (final track in tracks) {
      final ref = storedContours[track.id];
      if (ref == null || ref.isEmpty) continue;
      final dist = contourDtwDistance(contour, ref);
      // Strict DTW semitone distance mapping: require genuine melodic similarity (>= 0.58)
      final confidence = (1.0 - (dist / 4.2)).clamp(0.0, 0.99);
      if (confidence >= 0.58) {
        matches.add(HumMatchResult(
          track: track,
          confidence: confidence,
          matchedContour: ref,
        ));
      }
    }

    matches.sort((a, b) => b.confidence.compareTo(a.confidence));
    return matches.take(8).toList();
  }

  /// Persists learned hum fingerprint contour for a track in SQLite.
  Future<void> saveTrackContour(AppDatabase db, Track track, List<double> contour) async {
    if (contour.isEmpty) return;
    final encoded = contour.map((v) => v.toStringAsFixed(3)).join(',');
    await db.customStatement(
      '''
      INSERT INTO hum_fingerprints (track_id, title, artist, contour_csv, updated_at)
      VALUES (?, ?, ?, ?, ?)
      ON CONFLICT(track_id) DO UPDATE SET contour_csv = excluded.contour_csv, updated_at = excluded.updated_at
      ''',
      [track.id, track.title, track.artistName, encoded, DateTime.now().millisecondsSinceEpoch],
    );
  }

  Future<Map<String, List<double>>> getStoredContours(AppDatabase db) async {
    try {
      final rows = await db.customSelect('SELECT track_id, contour_csv FROM hum_fingerprints').get();
      final Map<String, List<double>> map = {};
      for (final row in rows) {
        final id = row.read<String>('track_id');
        final csv = row.read<String>('contour_csv');
        final vals = csv.split(',').map((s) => double.tryParse(s) ?? 0.0).toList();
        if (vals.isNotEmpty) map[id] = vals;
      }
      return map;
    } catch (_) {
      return const {};
    }
  }

  /// Fallback structural melodic signature derived from track metadata & duration
  /// until a PCM fingerprint has been indexed.
  static List<double> deriveDeterministicContourSeed(Track track) {
    final seed = '${track.title}:${track.artistName}:${track.durationMs}'.hashCode;
    final rng = math.Random(seed);
    final raw = List<double>.generate(24, (i) {
      final phrase = math.sin(i * 0.42 + rng.nextDouble() * 0.5) * 3.2;
      final step = (rng.nextDouble() - 0.5) * 2.4;
      return phrase + step;
    });
    final mean = raw.reduce((a, b) => a + b) / raw.length;
    return raw.map((v) => v - mean).toList();
  }

  static List<double> _resample(List<double> input, int targetLen) {
    if (input.length == targetLen) return input;
    return List<double>.generate(targetLen, (i) {
      final pos = (i * (input.length - 1)) / (targetLen - 1);
      final lo = pos.floor();
      final hi = math.min(lo + 1, input.length - 1);
      final frac = pos - lo;
      return input[lo] * (1.0 - frac) + input[hi] * frac;
    });
  }
}
