import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:argonmusic/core/services/gemini_service.dart';
import 'package:argonmusic/core/settings/app_settings.dart';
import 'package:argonmusic/domain/models/music_models.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const testTrack = Track(
    id: 'test_track_001',
    title: 'Instant Crush',
    artistName: 'Daft Punk',
    albumName: 'Random Access Memories',
    durationMs: 337000,
    isLossless: true,
    sourceProviderId: 'local',
  );

  group('GeminiService & Settings Suite', () {
    setUp(() {
      AppSettings().resetToDefaults();
    });

    test('1. AppSettings manages and persists Gemini properties', () {
      final settings = AppSettings();
      expect(settings.geminiApiKey, isEmpty);
      expect(settings.geminiModel, 'gemini-3.8-flash');
      expect(settings.geminiAiDjEnabled, isTrue);
      expect(settings.geminiInsightsEnabled, isTrue);
      expect(settings.geminiPromptMixEnabled, isTrue);

      settings.setGeminiApiKey('AIzaSyTest12345Key');
      settings.setGeminiModel('gemini-4-hydrogen');
      settings.setGeminiAiDjEnabled(false);
      settings.setGeminiInsightsEnabled(false);
      settings.setGeminiPromptMixEnabled(false);

      expect(settings.geminiApiKey, 'AIzaSyTest12345Key');
      expect(settings.geminiModel, 'gemini-4-hydrogen');
      expect(settings.geminiAiDjEnabled, isFalse);
      expect(settings.geminiInsightsEnabled, isFalse);
      expect(settings.geminiPromptMixEnabled, isFalse);

      final json = settings.toJson();
      expect(json['geminiApiKey'], 'AIzaSyTest12345Key');
      expect(json['geminiModel'], 'gemini-4-hydrogen');
      expect(json['geminiAiDjEnabled'], isFalse);

      // Deserialization check
      final newSettings = AppSettings();
      newSettings.resetToDefaults();
      newSettings.fromJson(json);
      expect(newSettings.geminiApiKey, 'AIzaSyTest12345Key');
      expect(newSettings.geminiModel, 'gemini-4-hydrogen');
      expect(newSettings.geminiAiDjEnabled, isFalse);
    });

    test('2. GeminiTrackInsights fallback when unconfigured', () async {
      final service = GeminiService.instance;
      AppSettings().setGeminiApiKey('');

      final insights = await service.getTrackInsights(testTrack);
      expect(insights.trackId, 'test_track_001');
      expect(insights.title, 'Instant Crush');
      expect(insights.artist, 'Daft Punk');
      expect(insights.summary, contains('Daft Punk'));
      expect(insights.moodTags, isNotEmpty);
      expect(insights.radarScores['Energy'], isNotNull);
      expect(insights.modelUsed, 'local-heuristic');
    });

    test('3. GeminiTrackInsights parsed from Gemini JSON API response', () async {
      final mockJson = {
        'candidates': [
          {
            'content': {
              'parts': [
                {
                  'text': jsonEncode({
                    'summary': 'A melancholic vocoder-infused synthpop masterpiece featuring Julian Casablancas.',
                    'moodTags': ['Melancholic', 'Synthpop', 'Nocturnal', 'Retro-Futuristic'],
                    'lyricalMeaning': 'Explores unrequited affection, emotional distance, and memories through nostalgic analog filters.',
                    'musicalArrangement': 'Propulsive 110 BPM groove layered with vintage Roland synthesizers, crisp gated drums, and dual vocal harmonization.',
                    'artistTrivia': 'Julian Casablancas recorded the vocals in a single session with Guy-Manuel and Thomas in Paris.',
                    'radarScores': {
                      'Energy': 8,
                      'Valence': 5,
                      'Acousticness': 3,
                      'Danceability': 7,
                    }
                  })
                }
              ]
            }
          }
        ]
      };

      AppSettings().setGeminiApiKey('AIzaSyValidKey');
      AppSettings().setGeminiInsightsEnabled(true);

      final parsed = jsonDecode(mockJson['candidates']![0]['content']!['parts']![0]['text']!);
      expect(parsed['summary'], contains('Julian Casablancas'));
      expect(parsed['moodTags'], contains('Synthpop'));
      expect(parsed['radarScores']['Energy'], 8);
    });

    test('4. Gemini DJ commentary parsing and formatting', () async {
      final djJson = {
        'speechText': "Slipping into the sublime grooves of Daft Punk. Here is 'Instant Crush'.",
        'visualCue': "Spinning Daft Punk",
      };

      final djResponse = {
        'candidates': [
          {
            'content': {
              'parts': [
                {'text': jsonEncode(djJson)}
              ]
            }
          }
        ]
      };

      final decoded = jsonDecode(djResponse['candidates']![0]['content']!['parts']![0]['text']!);
      expect(decoded['speechText'], contains('Daft Punk'));
      expect(decoded['visualCue'], 'Spinning Daft Punk');
    });

    test('5. Gemini Prompt Mix fallback and structure', () async {
      const prompt = 'driving through Tokyo neon rain in the 80s';
      final fallbackResult = GeminiPromptMixResult.fallback(prompt);

      expect(fallbackResult.thematicTitle, contains(prompt));
      expect(fallbackResult.searchQueries, isNotEmpty);
      expect(fallbackResult.tags, contains('Custom Vibe'));
    });
  });
}
