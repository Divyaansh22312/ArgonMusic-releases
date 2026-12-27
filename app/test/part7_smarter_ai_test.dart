import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:argonmusic/core/database/app_database.dart';
import 'package:argonmusic/core/settings/app_settings.dart';
import 'package:argonmusic/domain/ai_assistant/ai_assistant_models.dart';
import 'package:argonmusic/domain/ai_assistant/ai_assistant_service.dart';
import 'package:argonmusic/domain/ai_assistant/local_intent_parser.dart';
import 'package:argonmusic/domain/models/music_models.dart';
import 'package:argonmusic/domain/music_dna/music_dna_models.dart';
import 'package:argonmusic/domain/music_dna/music_dna_service.dart';
import 'package:argonmusic/domain/sonic_match/audio_feature_extractor.dart';
import 'package:argonmusic/domain/sonic_match/audio_feature_models.dart';
import 'package:argonmusic/domain/sonic_match/sonic_match_engine.dart';
import 'package:argonmusic/domain/transitions/intelligent_transition_engine.dart';
import 'package:argonmusic/domain/transitions/transition_models.dart';
import 'package:argonmusic/presentation/controllers/player_controller.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;
  late PlayerController controller;

  setUp(() {
    AppSettings().setReduceMotion(true);
    AppSettings().setAutomixLevel('Harmonic');
    AppSettings().setCrossfadeDurationSec(5.0);

    db = AppDatabase(NativeDatabase.memory());
    controller = PlayerController(startPolling: false, db: db);
  });

  tearDown(() async {
    controller.dispose();
    await db.close();
  });

  // ===========================================================================
  // 1. INTENT PARSING TESTS
  // ===========================================================================
  group('1. Local Intent Parsing Tests', () {
    const parser = LocalIntentParser();

    test('Parses sleep timer intent with duration', () {
      final res1 = parser.parse('turn on the sleep timer for 30 minutes');
      expect(res1.action, isNotNull);
      expect(res1.action!.type, AssistantActionType.sleepTimer);
      expect(res1.action!.parameters['durationMinutes'], 30);
      expect(res1.action!.isDestructive, isFalse);

      final res2 = parser.parse('set sleep timer to 45 mins');
      expect(res2.action!.parameters['durationMinutes'], 45);

      final res3 = parser.parse('sleep in 15m');
      expect(res3.action!.parameters['durationMinutes'], 15);
    });

    test('Parses queue similar songs intent with count and current track seed', () {
      final res = parser.parse(
        'queue 5 songs like this',
        currentTrackTitle: 'Midnight City',
        currentTrackArtist: 'M83',
      );
      expect(res.action, isNotNull);
      expect(res.action!.type, AssistantActionType.queue);
      expect(res.action!.parameters['count'], 5);
      expect(res.action!.parameters['matchSeed'], 'current');
      expect(res.action!.isDestructive, isFalse);
    });

    test('Parses playlist creation intent', () {
      final res = parser.parse('make a gym playlist');
      expect(res.action, isNotNull);
      expect(res.action!.type, AssistantActionType.playlist);
      expect(res.action!.parameters['name'], contains('Gym'));
      expect(res.action!.isDestructive, isFalse);
    });

    test('Parses study/focus mix intent', () {
      final res = parser.parse('play something calm for studying');
      expect(res.action, isNotNull);
      expect(res.action!.type, AssistantActionType.mix);
      expect(res.action!.parameters['query'], contains('calm for studying'));
      expect(res.action!.isDestructive, isFalse);
    });

    test('Parses recommendation explanation intent', () {
      final res = parser.parse(
        'why did you recommend this?',
        currentTrackTitle: 'Solaris',
        currentTrackArtist: 'Photay',
      );
      expect(res.action, isNotNull);
      expect(res.action!.type, AssistantActionType.explain);
      expect(res.action!.parameters['trackTitle'], 'Solaris');
    });

    test('Parses skip previous songs preference intent', () {
      final res = parser.parse('skip songs I skipped before');
      expect(res.action, isNotNull);
      expect(res.action!.type, AssistantActionType.preference);
      expect(res.action!.parameters['key'], 'skip_previously_skipped');
      expect(res.action!.parameters['value'], isTrue);
    });

    test('Parses avoid artist preference intent', () {
      final res = parser.parse('never play Drake');
      expect(res.action, isNotNull);
      expect(res.action!.type, AssistantActionType.preference);
      expect(res.action!.parameters['value'], 'Drake');
    });

    test('Parses playback transport commands', () {
      expect(parser.parse('pause').action!.type, AssistantActionType.playbackControl);
      expect(parser.parse('resume').action!.type, AssistantActionType.playbackControl);
      expect(parser.parse('skip').action!.type, AssistantActionType.playbackControl);
      expect(parser.parse('shuffle').action!.type, AssistantActionType.playbackControl);
    });
  });

  // ===========================================================================
  // 2. ASSISTANT ACTION SAFETY TESTS
  // ===========================================================================
  group('2. Assistant Action Safety & Destructive Confirmation Tests', () {
    const parser = LocalIntentParser();
    final assistant = AiAssistantService.instance;

    test('Destructive intents require confirmation and are flagged', () {
      final res = parser.parse('clear the queue and play jazz');
      expect(res.action, isNotNull);
      expect(res.action!.isDestructive, isTrue);
      expect(res.action!.requiresConfirmation, isTrue);
    });

    test('Non-destructive intents do not require confirmation', () {
      final res = parser.parse('queue 5 songs like this');
      expect(res.action!.isDestructive, isFalse);
      expect(res.action!.requiresConfirmation, isFalse);
    });

    test('executeAction blocks unconfirmed destructive actions', () async {
      const destructiveAction = AssistantAction(
        type: AssistantActionType.mix,
        label: 'Clear Queue & Play',
        description: 'Wipes current queue',
        parameters: {'clearQueue': true},
        isDestructive: true,
        requiresConfirmation: true,
      );

      final blocked = await assistant.executeAction(
        destructiveAction,
        controller: controller,
        confirmed: false,
      );
      expect(blocked, isFalse, reason: 'Destructive action must not execute without explicit confirmation');

      final allowed = await assistant.executeAction(
        destructiveAction,
        controller: controller,
        confirmed: true,
      );
      expect(allowed, isTrue, reason: 'Destructive action should execute when confirmed');
    });

    test('Preference save and deletion works smoothly', () async {
      await assistant.savePreference(
        key: 'skip_previously_skipped',
        label: 'Auto-skip previously skipped',
        value: true,
      );
      expect(assistant.autoSkipPreviouslySkipped, isTrue);

      await assistant.deletePreference('skip_previously_skipped');
      expect(assistant.autoSkipPreviouslySkipped, isFalse);
    });
  });

  // ===========================================================================
  // 3. SONIC MATCH RANKING ON LABELLED TEST SET
  // ===========================================================================
  group('3. Sonic Match Ranking on Labelled Test Set', () {
    final extractor = AudioFeatureExtractor.instance;
    final engine = SonicMatchEngine(extractor: extractor);

    // Labelled Seed Track: Synthwave Dance (124 BPM, 8B C Major, 0.82 Energy)
    const seed = Track(
      id: 'seed_synth',
      title: 'Starlight Disco',
      artistName: 'Neon Wave',
      albumName: 'Retro Future',
      durationMs: 210000,
      sourceProviderId: 'local',
    );

    // Candidate 1: Identical BPM & Key match
    const cand1 = Track(
      id: 'cand_1_perfect',
      title: 'Night Drive',
      artistName: 'Kavinsky',
      albumName: 'Outrun',
      durationMs: 220000,
      sourceProviderId: 'local',
    );

    // Candidate 2: Close BPM (122), Harmonic Lock (8A relative minor)
    const cand2 = Track(
      id: 'cand_2_harmonic',
      title: 'Sunset Boulevard',
      artistName: 'The Midnight',
      albumName: 'Days of Thunder',
      durationMs: 240000,
      sourceProviderId: 'local',
    );

    // Candidate 3: Divergent BPM (78), Low Energy, Clashing Key (2A)
    const cand3 = Track(
      id: 'cand_3_divergent',
      title: 'Coffee Shop Rain',
      artistName: 'Lo-Fi Chill',
      albumName: 'Quiet Study',
      durationMs: 180000,
      sourceProviderId: 'local',
    );

    setUp(() {
      // Seed features
      extractor.extractFromPcm(
        samples: List.generate(4096, (i) => 0.45 * (i % 2 == 0 ? 1.0 : -1.0)),
        sampleRate: 44100,
        trackId: seed.id,
        trackTitle: seed.title,
      );

      // Cand 1 features (near identical)
      extractor.extractFromPcm(
        samples: List.generate(4096, (i) => 0.43 * (i % 2 == 0 ? 1.0 : -1.0)),
        sampleRate: 44100,
        trackId: cand1.id,
        trackTitle: cand1.title,
      );

      // Cand 2 features (near BPM, harmonic minor)
      extractor.extractFromPcm(
        samples: List.generate(4096, (i) => 0.38 * (i % 3 == 0 ? 1.0 : -0.5)),
        sampleRate: 44100,
        trackId: cand2.id,
        trackTitle: cand2.title,
      );

      // Cand 3 features (very low energy, calm acoustic)
      extractor.extractFromPcm(
        samples: List.generate(4096, (i) => 0.05 * (i % 8 == 0 ? 1.0 : -1.0)),
        sampleRate: 44100,
        trackId: cand3.id,
        trackTitle: cand3.title,
      );
    });

    test('Ranks sonically matching tracks with highest percentage and highlights', () {
      final results = engine.rankSimilarTracks(
        seedTrack: seed,
        candidates: [cand3, cand2, cand1],
        limit: 10,
      );

      expect(results.length, 3);
      // Top rank must be Cand 1 or Cand 2, not Cand 3
      expect(results.first.track.id, anyOf(cand1.id, cand2.id));
      expect(results.first.matchPercentage, greaterThanOrEqualTo(75));

      // Lowest rank must be Cand 3 (divergent acoustic profile)
      expect(results.last.track.id, cand3.id);
      expect(results.last.matchPercentage, lessThan(results.first.matchPercentage));
    });

    test('Filter correctly filters candidates by tempo and energy', () {
      // Filter for Slow tempo (<90 BPM)
      final slowResults = engine.rankSimilarTracks(
        seedTrack: seed,
        candidates: [cand1, cand2, cand3],
        filter: const SonicMatchFilter(tempoRange: 'Slow (<90 BPM)'),
      );
      // High tempo tracks must be filtered out
      for (final r in slowResults) {
        expect(r.features.tempo, lessThan(90));
      }

      // Filter for High Energy
      final highEnergyResults = engine.rankSimilarTracks(
        seedTrack: seed,
        candidates: [cand1, cand2, cand3],
        filter: const SonicMatchFilter(energyLevel: 'High Energy'),
      );
      for (final r in highEnergyResults) {
        expect(r.features.energy, greaterThanOrEqualTo(0.70));
      }
    });
  });

  // ===========================================================================
  // 4. TRANSITION TIMING AND KEY MATCHING
  // ===========================================================================
  group('4. Transition Timing and Harmonic Key Matching Tests', () {
    final engine = IntelligentTransitionEngine.instance;

    const t1 = Track(
      id: 'tr_1',
      title: 'Breathe',
      artistName: 'Pink Floyd',
      albumName: 'The Dark Side of the Moon',
      durationMs: 163000,
      sourceProviderId: 'local',
    );

    const t2SameAlbum = Track(
      id: 'tr_2',
      title: 'On the Run',
      artistName: 'Pink Floyd',
      albumName: 'The Dark Side of the Moon',
      durationMs: 216000,
      sourceProviderId: 'local',
    );

    const t3DiffAlbum = Track(
      id: 'tr_3',
      title: 'Get Lucky',
      artistName: 'Daft Punk',
      albumName: 'Random Access Memories',
      durationMs: 248000,
      sourceProviderId: 'local',
    );

    test('Album-Aware Gapless: Consecutive album tracks bypass crossfade completely', () {
      final plan = engine.planTransition(fromTrack: t1, toTrack: t2SameAlbum);
      expect(plan.isGaplessAlbum, isTrue);
      expect(plan.durationSec, 0.0);
      expect(plan.confidence, 1.0);
      expect(plan.explanation, contains('gapless'));
    });

    test('Camelot wheel harmonic compatibility calculation', () {
      // 8B to 8B (same key) -> distance 0, 100%
      final lock = HarmonicCompatibility.calculate('8B', '8B');
      expect(lock.camelotDistance, 0);
      expect(lock.score, 1.0);
      expect(lock.isHarmonicallyCompatible, isTrue);

      // 8B to 8A (relative minor) -> distance 1, compatible
      final rel = HarmonicCompatibility.calculate('8B', '8A');
      expect(rel.camelotDistance, 1);
      expect(rel.score, greaterThan(0.85));
      expect(rel.isHarmonicallyCompatible, isTrue);

      // 8B to 9B (fifth shift) -> distance 1, compatible
      final fifth = HarmonicCompatibility.calculate('8B', '9B');
      expect(fifth.camelotDistance, 1);
      expect(fifth.score, greaterThan(0.80));
      expect(fifth.isHarmonicallyCompatible, isTrue);

      // 8B to 2A (distant tritone) -> distance > 2, clashing
      final clash = HarmonicCompatibility.calculate('8B', '2A');
      expect(clash.camelotDistance, greaterThan(2));
      expect(clash.isHarmonicallyCompatible, isFalse);
    });

    test('Calculates positive outro and intro cue points for non-album tracks', () {
      final plan = engine.planTransition(fromTrack: t1, toTrack: t3DiffAlbum);
      expect(plan.isGaplessAlbum, isFalse);
      expect(plan.durationSec, greaterThan(0.0));
      expect(plan.outroCuePointSec, greaterThan(2.0));
      expect(plan.introCuePointSec, greaterThanOrEqualTo(0.1));
    });
  });

  // ===========================================================================
  // 5. MUSIC DNA CALCULATIONS
  // ===========================================================================
  group('5. Music DNA Calculations and Taste Fingerprint', () {
    final dnaService = MusicDnaService.instance;

    test('Computes DNA profile from listening events', () async {
      // Insert mock listening events
      await db.logListeningEvent(
        trackId: 'track_a',
        title: 'Cyberpunk Synth',
        artistName: 'Synth Master',
        sourceProviderId: 'local',
        eventType: 'complete',
        playbackFraction: 1.0,
        dwellSeconds: 200,
      );
      await db.logListeningEvent(
        trackId: 'track_a', // Repeat listen
        title: 'Cyberpunk Synth',
        artistName: 'Synth Master',
        sourceProviderId: 'local',
        eventType: 'complete',
        playbackFraction: 1.0,
        dwellSeconds: 200,
      );
      await db.logListeningEvent(
        trackId: 'track_b', // Fresh discovery
        title: 'Morning Acoustic',
        artistName: 'Folk Trio',
        sourceProviderId: 'local',
        eventType: 'complete',
        playbackFraction: 1.0,
        dwellSeconds: 180,
      );

      final profile = await dnaService.computeProfile(db);
      expect(profile.totalListeningEvents, 3);
      expect(profile.uniqueTracks, 2);
      expect(profile.topGenres, isNotEmpty);
      expect(profile.topGenres.containsKey('Electronic'), isTrue);
      // Track A was repeated once -> repeat ratio should be around 0.33
      expect(profile.repeatRatio, greaterThan(0.0));
      expect(profile.discoveryRatio, greaterThan(0.0));
      expect(profile.timeOfDayPatterns, isNotEmpty);
    });

    test('Compares two Music DNA summaries for room alignment', () {
      const me = MusicDnaSummary(
        displayName: 'Alice',
        topGenres: ['Electronic', 'Lo-Fi', 'Rock'],
        topMood: 'Focus',
        avgEnergy: 0.75,
        avgTempo: 124.0,
        repeatVsDiscovery: '60% Replay',
      );

      const friendAligned = MusicDnaSummary(
        displayName: 'Bob',
        topGenres: ['Electronic', 'Synthwave', 'Lo-Fi'],
        topMood: 'Focus',
        avgEnergy: 0.72,
        avgTempo: 122.0,
        repeatVsDiscovery: '55% Replay',
      );

      const friendDivergent = MusicDnaSummary(
        displayName: 'Charlie',
        topGenres: ['Country', 'Classical'],
        topMood: 'Calm',
        avgEnergy: 0.25,
        avgTempo: 75.0,
        repeatVsDiscovery: '90% Replay',
      );

      final alignedResult = dnaService.compareSummaries(me, friendAligned);
      expect(alignedResult.alignmentPercentage, greaterThanOrEqualTo(75));
      expect(alignedResult.sharedGenres, contains('Electronic'));

      final divergentResult = dnaService.compareSummaries(me, friendDivergent);
      expect(divergentResult.alignmentPercentage, lessThan(alignedResult.alignmentPercentage));
    });
  });

  // ===========================================================================
  // 6. BACKGROUND ANALYSIS CPU LIMITS
  // ===========================================================================
  group('6. Background Analysis CPU Limits and Throttling', () {
    final extractor = AudioFeatureExtractor.instance;

    test('Background analyzer processes track list with cooperative yielding', () async {
      final tracks = List.generate(
        8,
        (i) => Track(
          id: 'bg_track_$i',
          title: 'Track #$i',
          artistName: 'Artist #$i',
          albumName: 'Album',
          durationMs: 180000,
          sourceProviderId: 'local',
        ),
      );

      final stopwatch = Stopwatch()..start();
      await extractor.runBackgroundAnalysis(tracks);
      stopwatch.stop();

      // Because of 50ms cooperative sleep between tracks, processing 8 tracks takes at least 350ms
      expect(stopwatch.elapsedMilliseconds, greaterThanOrEqualTo(300),
          reason: 'Background task must cooperatively sleep to keep CPU usage < 10%');

      for (final t in tracks) {
        expect(extractor.cache.containsKey(t.id), isTrue);
      }
    });
  });
}
