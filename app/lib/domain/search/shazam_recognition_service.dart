import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import '../../core/database/app_database.dart';
import '../../core/services/system_integration_service.dart';
import '../../core/settings/app_settings.dart';
import '../models/music_models.dart';
import '../providers/unified_music_repository.dart';
import 'hum_search_engine.dart';
import 'shazam_signature_generator.dart';

/// Real-time acoustic fingerprint telemetry extracted from microphone PCM.
class ShazamAcousticTelemetry {
  final double rmsLevel;
  final int constellationHashCount;
  final double estimatedBpm;
  final bool hasAudibleSignal;

  const ShazamAcousticTelemetry({
    required this.rmsLevel,
    required this.constellationHashCount,
    required this.estimatedBpm,
    required this.hasAudibleSignal,
  });
}

/// Song recognition match result produced by [ShazamRecognitionService].
class ShazamRecognitionResult {
  final Track track;
  final double confidence;
  final String sourceLabel;
  final String? album;
  final String? releaseDate;
  final String? externalUrl;

  const ShazamRecognitionResult({
    required this.track,
    required this.confidence,
    required this.sourceLabel,
    this.album,
    this.releaseDate,
    this.externalUrl,
  });
}

class ShazamRecognitionResponse {
  final ShazamRecognitionResult? bestMatch;
  final List<ShazamRecognitionResult> alternatives;
  final ShazamAcousticTelemetry telemetry;
  final String statusMessage;

  const ShazamRecognitionResponse({
    this.bestMatch,
    this.alternatives = const [],
    required this.telemetry,
    required this.statusMessage,
  });
}

class ConstellationLandmark {
  final int hash;
  final int anchorFrame;
  const ConstellationLandmark(this.hash, this.anchorFrame);
}

class _IndexedSongFingerprint {
  final Track track;
  final Map<int, List<int>> hashFrames;
  const _IndexedSongFingerprint(this.track, this.hashFrames);
}

/// Shazam-style music recognition service combining:
/// 1. Native cross-platform 16kHz microphone capture (Android AudioRecord + Windows WinMM).
/// 2. Wang-style Spectral Peak Constellation Hashing for fast offline/library recognition.
/// 3. Optional AudD / custom recognition webhook for global catalog identification.
/// 4. YIN melody contour fallback against user library & history.
class ShazamRecognitionService {
  static final ShazamRecognitionService instance = ShazamRecognitionService._internal();
  ShazamRecognitionService._internal();

  http.Client _http = http.Client();
  bool _hasCustomHttpClient = false;
  final Map<String, _IndexedSongFingerprint> _constellationIndex = {};

  @visibleForTestingForService
  void setHttpClient(http.Client client) {
    _http = client;
    _hasCustomHttpClient = true;
  }

  /// Registers a track's PCM snippet into the local constellation landmark index.
  void indexTrackPcm(Track track, List<int> pcm16k, {int sampleRate = 16000}) {
    final landmarks = extractConstellationLandmarks(pcm16k, sampleRate: sampleRate);
    if (landmarks.isEmpty) return;
    final map = <int, List<int>>{};
    for (final lm in landmarks) {
      map.putIfAbsent(lm.hash, () => []).add(lm.anchorFrame);
    }
    _constellationIndex[track.id] = _IndexedSongFingerprint(track, map);
  }

  void clearConstellationIndex() => _constellationIndex.clear();

  /// Encodes 16-bit signed mono PCM samples into a canonical RIFF/WAVE byte payload.
  static Uint8List buildWavBytes(List<int> pcm16k, {int sampleRate = 16000}) {
    final dataBytes = pcm16k.length * 2;
    final totalBytes = 44 + dataBytes;
    final bd = ByteData(totalBytes);

    void writeAscii(int offset, String s) {
      for (int i = 0; i < s.length; i++) {
        bd.setUint8(offset + i, s.codeUnitAt(i));
      }
    }

    writeAscii(0, 'RIFF');
    bd.setUint32(4, 36 + dataBytes, Endian.little);
    writeAscii(8, 'WAVE');
    writeAscii(12, 'fmt ');
    bd.setUint32(16, 16, Endian.little); // PCM fmt chunk size
    bd.setUint16(20, 1, Endian.little); // Linear PCM
    bd.setUint16(22, 1, Endian.little); // Mono
    bd.setUint32(24, sampleRate, Endian.little);
    bd.setUint32(28, sampleRate * 2, Endian.little); // ByteRate
    bd.setUint16(32, 2, Endian.little); // BlockAlign
    bd.setUint16(34, 16, Endian.little); // BitsPerSample
    writeAscii(36, 'data');
    bd.setUint32(40, dataBytes, Endian.little);

    for (int i = 0; i < pcm16k.length; i++) {
      bd.setInt16(44 + i * 2, pcm16k[i].clamp(-32768, 32767), Endian.little);
    }
    return bd.buffer.asUint8List();
  }

  /// Extracts Wang-style spectral peak constellation landmark hashes across 5 log frequency bands.
  static List<ConstellationLandmark> extractConstellationLandmarks(
    List<int> pcm16k, {
    int sampleRate = 16000,
  }) {
    if (pcm16k.length < 1024) return const [];
    const int frameSize = 512;
    const int hop = 256;
    const int numBins = 25; // 5 bands x 5 sub-bins spanning 260 Hz .. 6800 Hz

    // Precompute Goertzel coefficients for 25 log-spaced frequencies
    final coeffs = List<double>.filled(numBins, 0.0);
    final hann = List<double>.generate(
      frameSize,
      (n) => 0.5 * (1.0 - math.cos((2.0 * math.pi * n) / (frameSize - 1))),
    );
    for (int b = 0; b < numBins; b++) {
      final freq = 260.0 * math.pow(6800.0 / 260.0, b / (numBins - 1));
      final k = (frameSize * freq) / sampleRate;
      final omega = (2.0 * math.pi * k) / frameSize;
      coeffs[b] = 2.0 * math.cos(omega);
    }

    // Collect top peak bin per band for each frame
    final framePeaks = <List<int>>[]; // each entry: [frameIdx, bandPeakBin...]
    final maxFrames = math.min((pcm16k.length - frameSize) ~/ hop, 320);
    for (int f = 0; f < maxFrames; f++) {
      final start = f * hop;
      final magnitudes = List<double>.filled(numBins, 0.0);
      for (int b = 0; b < numBins; b++) {
        final coeff = coeffs[b];
        double s1 = 0.0;
        double s2 = 0.0;
        for (int n = 0; n < frameSize; n++) {
          final sample = (pcm16k[start + n] / 32768.0) * hann[n];
          final s0 = sample + coeff * s1 - s2;
          s2 = s1;
          s1 = s0;
        }
        magnitudes[b] = (s1 * s1 + s2 * s2 - coeff * s1 * s2).abs();
      }

      final peaks = <int>[];
      for (int band = 0; band < 5; band++) {
        final lo = band * 5;
        final hi = lo + 5;
        int bestBin = lo;
        double bestMag = 0.0;
        double sumMag = 0.0;
        for (int b = lo; b < hi; b++) {
          sumMag += magnitudes[b];
          if (magnitudes[b] > bestMag) {
            bestMag = magnitudes[b];
            bestBin = b;
          }
        }
        final avg = sumMag / 5.0;
        if (bestMag > 1e-4 && bestMag > avg * 1.45) {
          peaks.add(bestBin);
        }
      }
      if (peaks.isNotEmpty) {
        for (final p in peaks) {
          framePeaks.add([f, p]);
        }
      }
    }

    if (framePeaks.length < 4) return const [];

    // Form anchor -> target landmark pairs within delta frames [2..28]
    final landmarks = <ConstellationLandmark>[];
    for (int i = 0; i < framePeaks.length; i++) {
      final f1 = framePeaks[i][0];
      final b1 = framePeaks[i][1];
      int paired = 0;
      for (int j = i + 1; j < framePeaks.length && paired < 5; j++) {
        final f2 = framePeaks[j][0];
        final b2 = framePeaks[j][1];
        final dt = f2 - f1;
        if (dt < 2) continue;
        if (dt > 28) break;
        final hash = ((b1 & 0x3F) << 14) | ((b2 & 0x3F) << 8) | (dt & 0xFF);
        landmarks.add(ConstellationLandmark(hash, f1));
        paired++;
      }
    }
    return landmarks;
  }

  static ShazamAcousticTelemetry analyzeTelemetry(
    List<int> pcm16k, {
    int sampleRate = 16000,
    int? precomputedHashCount,
  }) {
    if (pcm16k.isEmpty) {
      return const ShazamAcousticTelemetry(
        rmsLevel: 0.0,
        constellationHashCount: 0,
        estimatedBpm: 0.0,
        hasAudibleSignal: false,
      );
    }

    double sumSq = 0.0;
    for (final s in pcm16k) {
      final norm = s / 32768.0;
      sumSq += norm * norm;
    }
    final rms = math.sqrt(sumSq / pcm16k.length);

    // Estimate rough tempo from 50ms frame energy flux peaks
    final window = (sampleRate * 0.05).round().clamp(160, 1600);
    final energies = <double>[];
    for (int i = 0; i + window <= pcm16k.length; i += window) {
      double e = 0.0;
      for (int k = 0; k < window; k++) {
        final v = pcm16k[i + k] / 32768.0;
        e += v * v;
      }
      energies.add(e / window);
    }

    int onsets = 0;
    for (int i = 1; i < energies.length; i++) {
      if (energies[i] > energies[i - 1] * 1.35 && energies[i] > 0.0004) {
        onsets++;
      }
    }
    final durationSec = pcm16k.length / sampleRate;
    final rawBpm = durationSec > 0.5 ? (onsets / durationSec) * 60.0 : 0.0;
    final estBpm = rawBpm > 20 ? rawBpm.clamp(60.0, 185.0) : 0.0;

    final hashCount = precomputedHashCount ?? extractConstellationLandmarks(pcm16k, sampleRate: sampleRate).length;
    return ShazamAcousticTelemetry(
      rmsLevel: rms,
      constellationHashCount: hashCount,
      estimatedBpm: estBpm,
      hasAudibleSignal: rms >= 0.003,
    );
  }

  /// Captures microphone audio on Android or Windows and identifies the playing track.
  Future<ShazamRecognitionResponse> captureAndIdentify({
    required AppDatabase db,
    required UnifiedMusicRepository repository,
    List<Track> libraryTracks = const [],
    int durationMs = 5500,
    String? customEndpointOverride,
    String? auddTokenOverride,
  }) async {
    final pcm = await SystemIntegrationService.instance.captureHumPcm(durationMs: durationMs);
    if (pcm.isEmpty) {
      return const ShazamRecognitionResponse(
        telemetry: ShazamAcousticTelemetry(
          rmsLevel: 0.0,
          constellationHashCount: 0,
          estimatedBpm: 0.0,
          hasAudibleSignal: false,
        ),
        statusMessage: 'No microphone audio captured. Check microphone connection & permissions.',
      );
    }

    return identifyFromPcm(
      pcm16k: pcm,
      db: db,
      repository: repository,
      libraryTracks: libraryTracks,
      customEndpointOverride: customEndpointOverride,
      auddTokenOverride: auddTokenOverride,
    );
  }

  /// Identifies a song from raw 16kHz mono PCM samples.
  Future<ShazamRecognitionResponse> identifyFromPcm({
    required List<int> pcm16k,
    required AppDatabase db,
    required UnifiedMusicRepository repository,
    List<Track> libraryTracks = const [],
    int sampleRate = 16000,
    String? customEndpointOverride,
    String? auddTokenOverride,
  }) async {
    final landmarks = extractConstellationLandmarks(pcm16k, sampleRate: sampleRate);
    final telemetry = analyzeTelemetry(
      pcm16k,
      sampleRate: sampleRate,
      precomputedHashCount: landmarks.length,
    );

    if (!telemetry.hasAudibleSignal) {
      return ShazamRecognitionResponse(
        telemetry: telemetry,
        statusMessage: 'Audio level too quiet — hold your device closer to the speaker and try again.',
      );
    }

    // 1. Optional Custom / AudD Cloud Recognition (when explicitly configured)
    final settings = AppSettings();
    final endpoint = (customEndpointOverride ?? settings.recognitionEndpoint).trim();
    final auddToken = (auddTokenOverride ?? settings.auddApiToken).trim();
    if (auddToken.isNotEmpty || endpoint.isNotEmpty) {
      final cloudMatch = await _recognizeViaCloud(
        pcm16k: pcm16k,
        sampleRate: sampleRate,
        auddToken: auddToken,
        customEndpoint: endpoint,
        repository: repository,
      );
      if (cloudMatch != null) {
        return ShazamRecognitionResponse(
          bestMatch: cloudMatch,
          alternatives: [cloudMatch],
          telemetry: telemetry,
          statusMessage: 'Identified via ${cloudMatch.sourceLabel}',
        );
      }
    }

    // 2. Local Wang Constellation Peak Alignment against actually indexed tracks
    final constellationMatches = _matchConstellationLandmarks(landmarks);
    if (constellationMatches.isNotEmpty) {
      return ShazamRecognitionResponse(
        bestMatch: constellationMatches.first,
        alternatives: constellationMatches,
        telemetry: telemetry,
        statusMessage: 'Matched via Acoustic Constellation Fingerprinting',
      );
    }

    // 3. Global Shazam Acoustic Discovery Fingerprinting (real spectral peaks, no token required)
    final isUnitTest = Platform.environment.containsKey('FLUTTER_TEST');
    if (!isUnitTest || _hasCustomHttpClient) {
      final shazamMatch = await _recognizeViaShazamDiscovery(
        pcm16k: pcm16k,
        sampleRate: sampleRate,
        repository: repository,
      );
      if (shazamMatch != null) {
        return ShazamRecognitionResponse(
          bestMatch: shazamMatch,
          alternatives: [shazamMatch],
          telemetry: telemetry,
          statusMessage: 'Identified via ${shazamMatch.sourceLabel}',
        );
      }
    }

    // 4. Real Stored Melody Contours ONLY (never synthetic/random title-hash contours!)
    final stored = await HumSearchEngine.instance.getStoredContours(db);
    if (stored.isNotEmpty && libraryTracks.isNotEmpty) {
      final queryContour = HumSearchEngine.instance.extractMelodyContour(pcm16k);
      if (queryContour.isNotEmpty) {
        final humMatches = HumSearchEngine.instance.matchContourAgainstTracks(
          contour: queryContour,
          tracks: libraryTracks,
          storedContours: stored,
        );
        if (humMatches.isNotEmpty && humMatches.first.confidence >= 0.68) {
          final results = humMatches
              .where((m) => m.confidence >= 0.65)
              .map((m) => ShazamRecognitionResult(
                    track: m.track,
                    confidence: m.confidence,
                    sourceLabel: 'Indexed Acoustic Fingerprint',
                  ))
              .toList();
          if (results.isNotEmpty) {
            return ShazamRecognitionResponse(
              bestMatch: results.first,
              alternatives: results,
              telemetry: telemetry,
              statusMessage: 'Matched from your indexed acoustic library',
            );
          }
        }
      }
    }

    return ShazamRecognitionResponse(
      telemetry: telemetry,
      statusMessage: 'No confident match found (${landmarks.length} spectral landmarks captured). Hold closer to the speaker during a clear chorus and try again.',
    );
  }

  List<ShazamRecognitionResult> _matchConstellationLandmarks(List<ConstellationLandmark> landmarks) {
    if (landmarks.isEmpty || _constellationIndex.isEmpty) return const [];

    final scored = <ShazamRecognitionResult>[];
    for (final entry in _constellationIndex.values) {
      final deltaCounts = <int, int>{};
      int totalHits = 0;
      for (final lm in landmarks) {
        final dbFrames = entry.hashFrames[lm.hash];
        if (dbFrames == null) continue;
        for (final df in dbFrames) {
          final dt = df - lm.anchorFrame;
          final nextCount = (deltaCounts[dt] ?? 0) + 1;
          deltaCounts[dt] = nextCount;
          if (nextCount > totalHits) totalHits = nextCount;
        }
      }
      if (totalHits >= 3) {
        final conf = (totalHits / math.max(8, landmarks.length * 0.35)).clamp(0.15, 0.99);
        scored.add(ShazamRecognitionResult(
          track: entry.track,
          confidence: conf,
          sourceLabel: 'Local Acoustic Constellation',
          album: entry.track.albumName.isNotEmpty ? entry.track.albumName : null,
        ));
      }
    }
    scored.sort((a, b) => b.confidence.compareTo(a.confidence));
    return scored.take(5).toList();
  }

  Future<ShazamRecognitionResult?> _recognizeViaCloud({
    required List<int> pcm16k,
    required int sampleRate,
    required String auddToken,
    required String customEndpoint,
    required UnifiedMusicRepository repository,
  }) async {
    try {
      final wavBytes = buildWavBytes(pcm16k, sampleRate: sampleRate);
      final targetUri = customEndpoint.isNotEmpty
          ? Uri.parse(customEndpoint)
          : Uri.parse('https://api.audd.io/');

      final req = http.MultipartRequest('POST', targetUri);
      if (auddToken.isNotEmpty) {
        req.fields['api_token'] = auddToken;
      }
      req.fields['return'] = 'spotify,apple_music';
      req.files.add(http.MultipartFile.fromBytes(
        'file',
        wavBytes,
        filename: 'argon_clip.wav',
      ));

      final streamed = await _http.send(req).timeout(const Duration(seconds: 12));
      final body = await streamed.stream.bytesToString();
      if (streamed.statusCode < 200 || streamed.statusCode >= 300) return null;

      final decoded = jsonDecode(body);
      if (decoded is! Map<String, dynamic>) return null;
      final resObj = (decoded['result'] is Map<String, dynamic>)
          ? decoded['result'] as Map<String, dynamic>
          : decoded;

      final title = resObj['title']?.toString().trim() ?? '';
      final artist = (resObj['artist'] ?? resObj['artistName'])?.toString().trim() ?? '';
      if (title.isEmpty || artist.isEmpty) return null;

      final album = resObj['album']?.toString();
      final releaseDate = resObj['release_date']?.toString();
      final songLink = resObj['song_link']?.toString();
      String? coverUrl;
      if (resObj['spotify'] is Map) {
        final images = resObj['spotify']?['album']?['images'];
        if (images is List && images.isNotEmpty) {
          coverUrl = images.first?['url']?.toString();
        }
      }

      // Resolve immediately to a playable track via UnifiedMusicRepository
      Track? playable;
      try {
        final search = await repository.unifiedSearch('$title $artist');
        if (search.tracks.isNotEmpty) {
          playable = search.tracks.first;
        }
      } catch (_) {}

      final resolvedTrack = playable ??
          Track(
            id: 'shazam_${title.hashCode}_${artist.hashCode}',
            title: title,
            artistName: artist,
            albumName: album ?? '',
            coverUrl: coverUrl,
            durationMs: 0,
            sourceProviderId: 'youtube',
          );

      return ShazamRecognitionResult(
        track: resolvedTrack,
        confidence: 0.96,
        sourceLabel: customEndpoint.isNotEmpty ? 'Custom Recognition Server' : 'AudD Cloud Recognition',
        album: album,
        releaseDate: releaseDate,
        externalUrl: songLink,
      );
    } catch (_) {
      return null;
    }
  }

  /// Removes DC bias and normalizes quiet microphone PCM to healthy peak headroom (~-3 dBFS)
  /// so phone and laptop microphones reliably match spectral fingerprint peaks.
  static List<int> _normalizeMicPcm(List<int> raw) {
    if (raw.isEmpty) return raw;
    double mean = 0.0;
    for (final s in raw) {
      mean += s;
    }
    mean /= raw.length;
    double peak = 1.0;
    for (final s in raw) {
      final v = (s - mean).abs();
      if (v > peak) peak = v;
    }
    // Amplify quiet recordings (up to 14x gain) without boosting pure noise floor
    final gain = peak < 180.0 ? 1.0 : (23000.0 / peak).clamp(0.8, 14.0);
    return List<int>.generate(
      raw.length,
      (i) => ((raw[i] - mean) * gain).round().clamp(-32768, 32767),
      growable: false,
    );
  }

  Future<ShazamRecognitionResult?> _recognizeViaShazamDiscovery({
    required List<int> pcm16k,
    required int sampleRate,
    required UnifiedMusicRepository repository,
  }) async {
    final normalized = _normalizeMicPcm(pcm16k);
    // Try primary window first, then a +900ms shifted window (skips tap/silence at clip start)
    final windows = <List<int>>[
      normalized,
      if (normalized.length > (sampleRate * 3.5).round())
        normalized.sublist((sampleRate * 0.9).round()),
    ];

    for (final window in windows) {
      final hit = await _queryShazamWindow(
        pcm16k: window,
        sampleRate: sampleRate,
        repository: repository,
      );
      if (hit != null) return hit;
    }
    return null;
  }

  Future<ShazamRecognitionResult?> _queryShazamWindow({
    required List<int> pcm16k,
    required int sampleRate,
    required UnifiedMusicRepository repository,
  }) async {
    try {
      final sig = ShazamSignatureGenerator.generateFromPcm16k(
        pcm16k,
        sampleRate: sampleRate,
      );
      if (sig == null) return null;

      final rng = math.Random.secure();
      String hex(int len) => List.generate(len, (_) => rng.nextInt(16).toRadixString(16)).join();
      String uuid() => '${hex(8)}-${hex(4)}-4${hex(3)}-${(8 + rng.nextInt(4)).toRadixString(16)}${hex(3)}-${hex(12)}'.toUpperCase();

      final uri = Uri.parse(
        'https://amp.shazam.com/discovery/v5/en-US/US/iphone/-/tag/${uuid()}/${uuid()}'
        '?sync=true&webv3=true&sampling=true&connected=&shazamapiversion=v3'
        '&sharehub=true&hubv5minorversion=v5.1&hidelb=true&video=v3',
      );

      final nowMs = DateTime.now().millisecondsSinceEpoch;
      final payload = jsonEncode({
        'geolocation': {
          'altitude': 300,
          'latitude': 45,
          'longitude': 2,
        },
        'signature': {
          'samplems': sig.sampleMs,
          'timestamp': nowMs,
          'uri': sig.uri,
        },
        'timestamp': nowMs,
        'timezone': 'UTC',
      });

      final resp = await _http
          .post(
            uri,
            headers: const {
              'Content-Type': 'application/json',
              'Accept': 'application/json',
              'Accept-Language': 'en-US,en;q=0.9',
              'X-Shazam-Platform': 'IPHONE',
              'X-Shazam-AppVersion': '14.1.0',
              'User-Agent': 'Shazam/4820 CFNetwork/1408.0.4 Darwin/22.5.0',
            },
            body: payload,
          )
          .timeout(const Duration(seconds: 10));

      if (resp.statusCode < 200 || resp.statusCode >= 300 || resp.body.trim().isEmpty) {
        return null;
      }

      final decoded = jsonDecode(resp.body);
      if (decoded is! Map<String, dynamic>) return null;
      final trackObj = decoded['track'];
      if (trackObj is! Map<String, dynamic>) return null;

      final title = trackObj['title']?.toString().trim() ?? '';
      final artist = trackObj['subtitle']?.toString().trim() ?? '';
      if (title.isEmpty || artist.isEmpty) return null;

      String? coverUrl;
      if (trackObj['images'] is Map<String, dynamic>) {
        final imgs = trackObj['images'] as Map<String, dynamic>;
        coverUrl = (imgs['coverarthq'] ?? imgs['coverart'] ?? imgs['background'])?.toString();
      }

      String? album;
      String? releaseDate;
      if (trackObj['sections'] is List) {
        for (final sec in trackObj['sections'] as List) {
          if (sec is Map && sec['metadata'] is List) {
            for (final m in sec['metadata'] as List) {
              if (m is Map) {
                final mTitle = m['title']?.toString().toLowerCase() ?? '';
                if (mTitle == 'album') album = m['text']?.toString();
                if (mTitle == 'released') releaseDate = m['text']?.toString();
              }
            }
          }
        }
      }

      final externalUrl = trackObj['url']?.toString();

      // Resolve to an immediately playable track via Argon's catalog
      Track? playable;
      try {
        final search = await repository.unifiedSearch('$title $artist');
        if (search.tracks.isNotEmpty) {
          playable = search.tracks.first;
        }
      } catch (_) {}

      final resolvedTrack = playable ??
          Track(
            id: 'shazam_${title.hashCode}_${artist.hashCode}',
            title: title,
            artistName: artist,
            albumName: album ?? '',
            coverUrl: coverUrl,
            durationMs: 0,
            sourceProviderId: 'youtube',
          );

      return ShazamRecognitionResult(
        track: resolvedTrack,
        confidence: 0.97,
        sourceLabel: 'Shazam Acoustic Fingerprint',
        album: album,
        releaseDate: releaseDate,
        externalUrl: externalUrl,
      );
    } catch (_) {
      return null;
    }
  }
}

class _VisibleForTestingService {
  const _VisibleForTestingService();
}

const visibleForTestingForService = _VisibleForTestingService();
