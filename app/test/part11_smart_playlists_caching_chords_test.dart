import 'package:flutter_test/flutter_test.dart';
import 'package:argonmusic/core/settings/app_settings.dart';
import 'package:argonmusic/domain/models/music_models.dart';
import 'package:argonmusic/domain/services/predictive_cache_service.dart';
import 'package:argonmusic/domain/smart_playlists/smart_playlist_models.dart';
import 'package:argonmusic/domain/visualizer/visualizer_preset.dart';
import 'package:argonmusic/presentation/widgets/lyrics/lyric_chords_helper.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Smart Playlists Domain Engine Tests', () {
    const track1 = Track(
      id: 'trk_lossless_1',
      title: 'Echoes of the Night',
      artistName: 'Pink Floyd',
      albumName: 'Meddle',
      durationMs: 360000, // 6 minutes
      sourceProviderId: 'local',
      isLossless: true,
    );

    const track2 = Track(
      id: 'trk_short_2',
      title: 'Blitzkrieg Bop',
      artistName: 'Ramones',
      albumName: 'Ramones',
      durationMs: 132000, // 2:12 minutes
      sourceProviderId: 'youtube',
      isLossless: false,
    );

    const track3 = Track(
      id: 'trk_mid_3',
      title: 'Get Lucky',
      artistName: 'Daft Punk',
      albumName: 'Random Access Memories',
      durationMs: 248000, // ~4 minutes
      sourceProviderId: 'local',
      isLossless: true,
    );

    test('SmartRule evaluates numeric fields (playCount, durationMs)', () {
      const rulePlayCount = SmartRule(
        field: SmartRuleField.playCount,
        operator: SmartRuleOperator.greaterThan,
        value: 5,
      );
      expect(rulePlayCount.evaluate(track1, playCount: 10), isTrue);
      expect(rulePlayCount.evaluate(track1, playCount: 3), isFalse);

      const ruleDuration = SmartRule(
        field: SmartRuleField.durationMs,
        operator: SmartRuleOperator.lessThan,
        value: 180000,
      );
      expect(ruleDuration.evaluate(track2), isTrue); // 132000 < 180000
      expect(ruleDuration.evaluate(track1), isFalse); // 360000 > 180000
    });

    test('SmartRule evaluates boolean fields (isLossless)', () {
      const ruleLossless = SmartRule(
        field: SmartRuleField.isLossless,
        operator: SmartRuleOperator.equals,
        value: true,
      );
      expect(ruleLossless.evaluate(track1), isTrue);
      expect(ruleLossless.evaluate(track2), isFalse);

      const ruleNotLossless = SmartRule(
        field: SmartRuleField.isLossless,
        operator: SmartRuleOperator.notEquals,
        value: true,
      );
      expect(ruleNotLossless.evaluate(track2), isTrue);
      expect(ruleNotLossless.evaluate(track1), isFalse);
    });

    test('SmartRule evaluates string fields (artist, title) with contains and equals', () {
      const ruleArtist = SmartRule(
        field: SmartRuleField.artist,
        operator: SmartRuleOperator.contains,
        value: 'floyd',
      );
      expect(ruleArtist.evaluate(track1), isTrue);
      expect(ruleArtist.evaluate(track2), isFalse);

      const ruleTitle = SmartRule(
        field: SmartRuleField.title,
        operator: SmartRuleOperator.contains,
        value: 'lucky',
      );
      expect(ruleTitle.evaluate(track3), isTrue);
      expect(ruleTitle.evaluate(track1), isFalse);
    });

    test('SmartPlaylistDefinition serialization and built-in presets', () {
      expect(SmartPlaylistDefinition.builtInDefinitions.length, 4);

      final heavy = SmartPlaylistDefinition.heavyRotation;
      expect(heavy.id, 'heavy_rotation');
      expect(heavy.limit, 25);
      final pl = heavy.toPlaylist(trackCount: 15);
      expect(pl.id, 'smart_heavy_rotation');
      expect(pl.trackCount, 15);
      expect(pl.sourceProviderId, 'smart');

      final json = heavy.toJson();
      final revived = SmartPlaylistDefinition.fromJson(json);
      expect(revived.id, heavy.id);
      expect(revived.title, heavy.title);
      expect(revived.rules.length, heavy.rules.length);
    });

    test('SmartPlaylistEngine filters and sorts correctly', () {
      final tracks = [track1, track2, track3];
      final playCounts = {
        'trk_lossless_1': 20,
        'trk_short_2': 50,
        'trk_mid_3': 5,
      };

      // 1. Lossless Sanctuary
      final losslessResults = SmartPlaylistEngine.evaluate(
        tracks: tracks,
        definition: SmartPlaylistDefinition.losslessSanctuary,
        playCounts: playCounts,
      );
      expect(losslessResults.length, 2);
      expect(losslessResults.map((t) => t.id), containsAll(['trk_lossless_1', 'trk_mid_3']));
      expect(losslessResults.first.id, 'trk_lossless_1'); // Sorted by playCount desc: 20 > 5

      // 2. Quick Bangers (< 3 min)
      final quickResults = SmartPlaylistEngine.evaluate(
        tracks: tracks,
        definition: SmartPlaylistDefinition.quickBangers,
        playCounts: playCounts,
      );
      expect(quickResults.length, 1);
      expect(quickResults.first.id, 'trk_short_2');

      // 3. Long Jams (> 5 min)
      final longResults = SmartPlaylistEngine.evaluate(
        tracks: tracks,
        definition: SmartPlaylistDefinition.longJams,
        playCounts: playCounts,
      );
      expect(longResults.length, 1);
      expect(longResults.first.id, 'trk_lossless_1');
    });
  });

  group('Predictive Next-Track Caching Service Tests', () {
    setUp(() {
      PredictiveCacheService.instance.clear();
    });

    test('Tracks prefetched track IDs and hits', () {
      final service = PredictiveCacheService.instance;
      expect(service.prefetchedCount, 0);
      expect(service.cacheHits, 0);

      service.markPrefetched('trk_next_1');
      expect(service.isPrefetched('trk_next_1'), isTrue);
      expect(service.prefetchedCount, 1);

      service.markCacheHit('trk_next_1');
      expect(service.cacheHits, 1);

      service.clear();
      expect(service.prefetchedCount, 0);
      expect(service.cacheHits, 0);
    });

    test('AppSettings predictiveCaching flag persists and resets', () {
      final settings = AppSettings();
      settings.setPredictiveCaching(false);
      expect(settings.predictiveCaching, isFalse);

      final json = settings.toJson();
      expect(json['predictiveCaching'], isFalse);

      settings.setPredictiveCaching(true);
      expect(settings.predictiveCaching, isTrue);
    });
  });

  group('Visualizer Shader Presets Tests', () {
    test('VisualizerStyle includes oscilloscope and waterfall', () {
      expect(VisualizerStyle.values, contains(VisualizerStyle.oscilloscope));
      expect(VisualizerStyle.values, contains(VisualizerStyle.waterfall));
    });

    test('Built-in presets include retroOscilloscope and fluidWaterfall', () {
      final osc = VisualizerPreset.getById('retro_oscilloscope');
      expect(osc.id, 'retro_oscilloscope');
      expect(osc.style, VisualizerStyle.oscilloscope);

      final waterfall = VisualizerPreset.getById('fluid_waterfall');
      expect(waterfall.id, 'fluid_waterfall');
      expect(waterfall.style, VisualizerStyle.waterfall);
    });

    test('Deserializes oscilloscope and waterfall from json', () {
      final oscJson = {
        'id': 'test_osc',
        'name': 'Test CRT Scope',
        'style': 'oscilloscope',
        'gradientColors': ['#00FF66'],
      };
      final parsedOsc = VisualizerPreset.fromJson(oscJson);
      expect(parsedOsc.style, VisualizerStyle.oscilloscope);

      final wfJson = {
        'id': 'test_wf',
        'name': 'Test Waterfall',
        'style': 'waterfall',
        'gradientColors': ['#00F5D4', '#FF007F'],
      };
      final parsedWf = VisualizerPreset.fromJson(wfJson);
      expect(parsedWf.style, VisualizerStyle.waterfall);
    });
  });

  group('Lyric Chords & Guitar Tab Mode Tests', () {
    test('Transposes standard chords accurately across chromatic scale', () {
      // C + 2 semitones = D
      expect(LyricChordsHelper.transpose('C', 2), 'D');
      // Am + 3 semitones = Cm
      expect(LyricChordsHelper.transpose('Am', 3), 'Cm');
      // G - 2 semitones = F
      expect(LyricChordsHelper.transpose('G', -2), 'F');
      // F#m + 1 semitone = Gm
      expect(LyricChordsHelper.transpose('F#m', 1), 'Gm');
      // F#m + 2 semitones = G#m
      expect(LyricChordsHelper.transpose('F#m', 2), 'G#m');
      // C7 + 2 semitones = D7
      expect(LyricChordsHelper.transpose('C7', 2), 'D7');
      // Transpose 0 leaves chord identical
      expect(LyricChordsHelper.transpose('Em7', 0), 'Em7');
    });

    test('Retrieves guitar chord fingering definitions from dictionary', () {
      final cChord = LyricChordsHelper.getChord('C');
      expect(cChord.name, 'C');
      expect(cChord.frets.length, 6);
      expect(cChord.frets, [-1, 3, 2, 0, 1, 0]);

      final gChord = LyricChordsHelper.getChord('G');
      expect(gChord.name, 'G');
      expect(gChord.frets, [3, 2, 0, 0, 0, 3]);

      final amChord = LyricChordsHelper.getChord('Am');
      expect(amChord.name, 'Am');
      expect(amChord.frets, [-1, 0, 2, 2, 1, 0]);
    });

    test('Extracts bracketed chords from lyric lines or generates harmonic cycle', () {
      // Bracketed line
      const bracketedLine = "[Am] All the leaves are brown [C] and the sky is gray";
      final extracted = LyricChordsHelper.getChordsForLine(bracketedLine, 0);
      expect(extracted, ['Am', 'C']);

      // Bracketed line with transposition
      final transposed = LyricChordsHelper.getChordsForLine(bracketedLine, 0, transposeDelta: 2);
      expect(transposed, ['Bm', 'D']);

      // Plain line without chords generates deterministic progression
      const plainLine = "Yesterday, all my troubles seemed so far away";
      final generated = LyricChordsHelper.getChordsForLine(plainLine, 0);
      expect(generated.isNotEmpty, isTrue);
    });
  });
}
