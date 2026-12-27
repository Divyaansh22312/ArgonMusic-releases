import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../settings/app_settings.dart';
import '../../domain/models/music_models.dart';
import '../../domain/services/ai_dj_service.dart';

/// Structured analysis of a track returned by Gemini
class GeminiTrackInsights {
  final String trackId;
  final String title;
  final String artist;
  final String summary;
  final List<String> moodTags;
  final String lyricalMeaning;
  final String musicalArrangement;
  final String artistTrivia;
  final Map<String, int> radarScores; // Energy, Valence, Acousticness, Danceability (1-10)
  final String modelUsed;
  final DateTime timestamp;

  const GeminiTrackInsights({
    required this.trackId,
    required this.title,
    required this.artist,
    required this.summary,
    required this.moodTags,
    required this.lyricalMeaning,
    required this.musicalArrangement,
    required this.artistTrivia,
    required this.radarScores,
    required this.modelUsed,
    required this.timestamp,
  });

  factory GeminiTrackInsights.fallback({
    required Track track,
    String? reason,
  }) {
    return GeminiTrackInsights(
      trackId: track.id,
      title: track.title,
      artist: track.artistName,
      summary: reason ??
          "\"${track.title}\" is a signature work by ${track.artistName}${track.albumName.isNotEmpty ? ', featured on the album "${track.albumName}"' : ''}. "
          "It delivers exceptional tonal balance and melodic depth tailored for high-fidelity listening.",
      moodTags: [
        if (track.isLossless) 'Hi-Res Lossless',
        'Melodic',
        'Immersive',
        'Audiophile Master',
      ],
      lyricalMeaning:
          "The narrative captures emotional introspection, resonance, and artistic expression through dynamic song progression.",
      musicalArrangement:
          "Engineered with precise stereo separation, rich harmonic transients, and bit-perfect DAC fidelity bypass.",
      artistTrivia:
          "${track.artistName} is renowned for sonic precision and unique genre-blending style.",
      radarScores: const {
        'Energy': 7,
        'Valence': 6,
        'Acousticness': 5,
        'Danceability': 6,
      },
      modelUsed: 'local-heuristic',
      timestamp: DateTime.now(),
    );
  }
}

/// Structured response for natural language playlist mix creation
class GeminiPromptMixResult {
  final String thematicTitle;
  final String thematicSubtitle;
  final List<String> searchQueries;
  final String curationReason;
  final List<String> tags;

  const GeminiPromptMixResult({
    required this.thematicTitle,
    required this.thematicSubtitle,
    required this.searchQueries,
    required this.curationReason,
    required this.tags,
  });

  factory GeminiPromptMixResult.fallback(String prompt) {
    return GeminiPromptMixResult(
      thematicTitle: 'Mix: "$prompt"',
      thematicSubtitle: 'Custom AI Curated Playlist',
      searchQueries: [prompt, '$prompt acoustic', '$prompt hits'],
      curationReason: 'Generated based on your personalized prompt: "$prompt"',
      tags: ['Custom Vibe', 'Personalized'],
    );
  }
}

/// Official Gemini API Service for ArgonMusic
/// Provides intelligent DJ banter, deep track insights, and prompt playlist curation.
class GeminiService {
  static final GeminiService _instance = GeminiService._internal();
  factory GeminiService() => _instance;
  static GeminiService get instance => _instance;

  GeminiService._internal({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;
  static const String _baseUrl = 'https://generativelanguage.googleapis.com/v1beta/models';

  // Cache insights in-memory per session
  final Map<String, GeminiTrackInsights> _insightsCache = {};

  /// Retrieves the active API key from AppSettings or environment
  String get apiKey {
    final keyFromSettings = AppSettings().geminiApiKey.trim();
    if (keyFromSettings.isNotEmpty) return keyFromSettings;
    return Platform.environment['GEMINI_API_KEY']?.trim() ?? '';
  }

  String? _detectedModel;

  /// Active working model name (auto-detected or configured)
  String get model {
    if (_detectedModel != null && _detectedModel!.isNotEmpty) {
      return _detectedModel!;
    }
    final m = AppSettings().geminiModel.trim();
    if (m.isNotEmpty && !m.contains('3.8') && !m.contains('hydrogen') && !m.contains('3.5')) {
      return m;
    }
    return 'gemini-2.5-flash';
  }

  /// Whether a valid key is currently configured
  bool get isConfigured => apiKey.isNotEmpty;

  /// Automatically discovers a working Gemini model for the configured API key.
  /// Queries https://generativelanguage.googleapis.com/v1beta/models?key=$key
  /// and probes candidates to guarantee zero 404 model errors.
  Future<String> detectWorkingModel({bool forceRefresh = false}) async {
    final key = apiKey;
    if (key.isEmpty) {
      throw StateError('Gemini API key is not configured.');
    }

    if (!forceRefresh && _detectedModel != null && _detectedModel!.isNotEmpty) {
      return _detectedModel!;
    }

    // 1. Query the official models endpoint
    try {
      final listUri = Uri.parse('$_baseUrl?key=$key');
      final res = await _client.get(
        listUri,
        headers: {'x-goog-api-key': key},
      ).timeout(const Duration(seconds: 8));

      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        final modelsList = data['models'] as List<dynamic>? ?? [];
        final supported = <String>[];
        for (final item in modelsList) {
          final name = item['name'] as String? ?? '';
          final methods = (item['supportedGenerationMethods'] as List<dynamic>?)
                  ?.map((e) => e.toString())
                  .toList() ??
              [];
          if (methods.contains('generateContent')) {
            final cleanName = name.startsWith('models/') ? name.substring(7) : name;
            supported.add(cleanName);
          }
        }

        // Prioritize modern fast Flash models
        const preferences = [
          'gemini-2.5-flash',
          'gemini-2.0-flash',
          'gemini-1.5-flash',
          'gemini-2.5-pro',
          'gemini-1.5-pro',
        ];

        for (final pref in preferences) {
          if (supported.contains(pref)) {
            _detectedModel = pref;
            AppSettings().setGeminiModel(pref);
            return pref;
          }
        }

        if (supported.isNotEmpty) {
          _detectedModel = supported.first;
          AppSettings().setGeminiModel(supported.first);
          return supported.first;
        }
      }
    } catch (e) {
      debugPrint("Gemini model listing note: $e");
    }

    // 2. Direct probe fallback: test known popular models sequentially
    const candidateProbes = [
      'gemini-2.5-flash',
      'gemini-2.0-flash',
      'gemini-1.5-flash',
      'gemini-1.5-pro',
    ];

    for (final candidate in candidateProbes) {
      try {
        final probeUri = Uri.parse('$_baseUrl/$candidate:generateContent?key=$key');
        final probeRes = await _client.post(
          probeUri,
          headers: {
            'Content-Type': 'application/json',
            'x-goog-api-key': key,
          },
          body: jsonEncode({
            'contents': [
              {
                'role': 'user',
                'parts': [
                  {'text': 'ping'}
                ]
              }
            ],
            'generationConfig': {'maxOutputTokens': 5}
          }),
        ).timeout(const Duration(seconds: 6));

        if (probeRes.statusCode == 200) {
          _detectedModel = candidate;
          AppSettings().setGeminiModel(candidate);
          return candidate;
        }
      } catch (_) {}
    }

    // Default fallback
    const fallback = 'gemini-2.5-flash';
    _detectedModel = fallback;
    AppSettings().setGeminiModel(fallback);
    return fallback;
  }

  /// Tests connectivity and authentication against the Gemini API
  Future<bool> testConnection() async {
    final key = apiKey;
    if (key.isEmpty) {
      throw StateError('Gemini API key is not configured.');
    }

    final targetModel = await detectWorkingModel(forceRefresh: true);
    final uri = Uri.parse('$_baseUrl/$targetModel:generateContent?key=$key');

    final payload = {
      'contents': [
        {
          'role': 'user',
          'parts': [
            {'text': 'Ping! Respond with the single word "Pong" if you are online and ready.'}
          ]
        }
      ],
      'generationConfig': {
        'maxOutputTokens': 10,
        'temperature': 0.1,
      }
    };

    final response = await _client.post(
      uri,
      headers: {
        'Content-Type': 'application/json',
        'x-goog-api-key': key,
      },
      body: jsonEncode(payload),
    );

    if (response.statusCode == 200) {
      return true;
    } else {
      try {
        final err = jsonDecode(response.body);
        final msg = err['error']?['message'] ?? 'Status ${response.statusCode}';
        throw Exception('AI Engine Error: $msg');
      } catch (e) {
        if (e is Exception) rethrow;
        throw Exception('Failed to connect to AI Engine (HTTP ${response.statusCode})');
      }
    }
  }

  /// Generates deep track & lyrical insights powered by Gemini
  Future<GeminiTrackInsights> getTrackInsights(Track track, {String? lyrics, bool forceRefresh = false}) async {
    final cacheKey = '${track.id}::${track.title}::${track.artistName}';
    if (!forceRefresh && _insightsCache.containsKey(cacheKey)) {
      return _insightsCache[cacheKey]!;
    }

    if (!isConfigured || !AppSettings().geminiInsightsEnabled) {
      final fallback = GeminiTrackInsights.fallback(track: track);
      _insightsCache[cacheKey] = fallback;
      return fallback;
    }

    final targetModel = model;
    final key = apiKey;
    final uri = Uri.parse('$_baseUrl/$targetModel:generateContent?key=$key');

    final lyricsSnippet = (lyrics != null && lyrics.trim().isNotEmpty)
        ? "\n\nAvailable Track Lyrics:\n\"\"\"\n${lyrics.length > 1500 ? lyrics.substring(0, 1500) : lyrics}\n\"\"\""
        : "";

    final prompt = """
You are a master musicologist and audiophile curator for ArgonMusic, a bit-perfect high-fidelity music streaming client.
Analyze this track thoroughly and provide insightful, engaging, and accurate musical analysis.

Track: "${track.title}"
Artist: "${track.artistName}"
Album: "${track.albumName.isNotEmpty ? track.albumName : 'Single'}"
Audio Fidelity: ${track.isLossless ? 'Bit-Perfect Lossless FLAC/ALAC' : 'High-Quality Digital Audio'}$lyricsSnippet

Return your response strictly as valid JSON matching this schema:
{
  "summary": "2-3 sentences overview of the track's essence, significance, and sonic vibe.",
  "moodTags": ["3-5 concise vibe tags, e.g. Melancholic, Night Drive, Synth-Driven, Introspective"],
  "lyricalMeaning": "Detailed paragraph exploring the story, symbolism, and emotional message of the lyrics.",
  "musicalArrangement": "Detailed paragraph discussing the instruments, tempo, sonic textures, key production elements, and dynamics.",
  "artistTrivia": "Fascinating behind-the-scenes facts, creation story, or cultural impact about the artist and this specific song.",
  "radarScores": {
    "Energy": 1 to 10 (integer),
    "Valence": 1 to 10 (integer, positive/happy vs dark/somber),
    "Acousticness": 1 to 10 (integer),
    "Danceability": 1 to 10 (integer)
  }
}
Do not include any markdown wrappers or text outside the raw JSON object.
""";

    try {
      final payload = {
        'contents': [
          {
            'role': 'user',
            'parts': [
              {'text': prompt}
            ]
          }
        ],
        'generationConfig': {
          'temperature': 0.7,
          'maxOutputTokens': 1000,
        }
      };

      final response = await _client.post(
        uri,
        headers: {
          'Content-Type': 'application/json',
          'x-goog-api-key': key,
        },
        body: jsonEncode(payload),
      );

      if (response.statusCode == 200) {
        final decoded = jsonDecode(response.body) as Map<String, dynamic>;
        final candidates = decoded['candidates'] as List?;
        if (candidates != null && candidates.isNotEmpty) {
          final content = candidates[0]['content'];
          final parts = content?['parts'] as List?;
          if (parts != null && parts.isNotEmpty) {
            String text = parts[0]['text'] ?? '';
            text = _cleanJsonMarkdown(text);
            final jsonMap = jsonDecode(text) as Map<String, dynamic>;

            final insights = GeminiTrackInsights(
              trackId: track.id,
              title: track.title,
              artist: track.artistName,
              summary: jsonMap['summary'] ?? '',
              moodTags: (jsonMap['moodTags'] as List?)?.map((e) => e.toString()).toList() ?? [],
              lyricalMeaning: jsonMap['lyricalMeaning'] ?? '',
              musicalArrangement: jsonMap['musicalArrangement'] ?? '',
              artistTrivia: jsonMap['artistTrivia'] ?? '',
              radarScores: (jsonMap['radarScores'] as Map<String, dynamic>?)?.map(
                    (k, v) => MapEntry(k, (v is num) ? v.toInt().clamp(1, 10) : 5),
                  ) ??
                  const {'Energy': 7, 'Valence': 6, 'Acousticness': 5, 'Danceability': 6},
              modelUsed: targetModel,
              timestamp: DateTime.now(),
            );

            _insightsCache[cacheKey] = insights;
            return insights;
          }
        }
      }
    } catch (e) {
      debugPrint('[GeminiService] Failed to fetch track insights: $e');
    }

    final fallback = GeminiTrackInsights.fallback(track: track);
    _insightsCache[cacheKey] = fallback;
    return fallback;
  }

  /// Generates dynamic charismatic radio DJ commentary between songs
  Future<DjCommentary?> generateDjCommentary({
    required DjVibe vibe,
    Track? currentTrack,
    Track? nextTrack,
    String? customPrompt,
    String? userContext,
  }) async {
    if (!isConfigured || !AppSettings().geminiAiDjEnabled) {
      return null;
    }

    final targetModel = model;
    final key = apiKey;
    final uri = Uri.parse('$_baseUrl/$targetModel:generateContent?key=$key');

    final prompt = """
You are the charismatic, witty, smooth resident AI Radio Host and Music DJ on "ArgonMusic Radio".
Speak directly to the listener with natural conversational warmth, flair, and passion for music.

Current Session Vibe: "${vibe.label}" (${vibe.description})
${customPrompt != null && customPrompt.isNotEmpty ? 'Listener Custom Command: "$customPrompt"' : ''}
${currentTrack != null ? 'Just Finished Track: "${currentTrack.title}" by ${currentTrack.artistName}' : ''}
${nextTrack != null ? 'Spinning Next: "${nextTrack.title}" by ${nextTrack.artistName} (Album: ${nextTrack.albumName})' : ''}
${userContext != null ? 'Context: $userContext' : ''}

Deliver a short, punchy 2-3 sentence DJ transition or intro. Mention why this track connects with the vibe, share a quick interesting hook about the artist or song if relevant, and set the mood.

Format your response strictly as valid JSON:
{
  "speechText": "Your 2-3 sentence spoken commentary here.",
  "visualCue": "Short 2-4 word status header, e.g. 'Dropping into Daft Punk' or 'Midnight Neon Grooves'"
}
Do not include any extra text or markdown code fences outside the JSON.
""";

    try {
      final payload = {
        'contents': [
          {
            'role': 'user',
            'parts': [
              {'text': prompt}
            ]
          }
        ],
        'generationConfig': {
          'temperature': 0.85,
          'maxOutputTokens': 300,
        }
      };

      final response = await _client.post(
        uri,
        headers: {
          'Content-Type': 'application/json',
          'x-goog-api-key': key,
        },
        body: jsonEncode(payload),
      );

      if (response.statusCode == 200) {
        final decoded = jsonDecode(response.body) as Map<String, dynamic>;
        final candidates = decoded['candidates'] as List?;
        if (candidates != null && candidates.isNotEmpty) {
          final content = candidates[0]['content'];
          final parts = content?['parts'] as List?;
          if (parts != null && parts.isNotEmpty) {
            String text = parts[0]['text'] ?? '';
            text = _cleanJsonMarkdown(text);
            final jsonMap = jsonDecode(text) as Map<String, dynamic>;

            final speech = jsonMap['speechText'] as String?;
            final visual = jsonMap['visualCue'] as String?;

            if (speech != null && speech.isNotEmpty) {
              return DjCommentary(
                speechText: speech,
                visualCue: visual ?? "Spinning ${nextTrack?.artistName ?? vibe.label}",
                vibe: vibe,
                timestamp: DateTime.now(),
              );
            }
          }
        }
      }
    } catch (e) {
      debugPrint('[GeminiService] Failed to generate DJ commentary: $e');
    }
    return null;
  }

  /// Parses natural language music prompt into tailored catalog search queries
  Future<GeminiPromptMixResult> parsePromptMix(String prompt) async {
    if (!isConfigured) {
      return GeminiPromptMixResult.fallback(prompt);
    }

    final targetModel = model;
    final key = apiKey;
    final uri = Uri.parse('$_baseUrl/$targetModel:generateContent?key=$key');

    const systemInstruction = """
You are an expert music curator for ArgonMusic.
The user will provide a creative, conversational, or evocative prompt describing a desired listening experience (e.g. "late night coding session in a rainy Tokyo café", "high-octane cyberpunk gym workout").

Break down this request into optimal music catalog search queries and metadata.
Return strictly valid JSON:
{
  "thematicTitle": "Creative evocative playlist title (3-5 words)",
  "thematicSubtitle": "Short description of the mood and genres",
  "searchQueries": ["3-5 specific targeted search queries for YouTube Music/Subsonic catalog that find tracks fitting this exact mood"],
  "curationReason": "1-2 sentences explaining the acoustic mood and selection philosophy",
  "tags": ["3-5 genre and atmosphere tags"]
}
""";

    try {
      final payload = {
        'contents': [
          {
            'role': 'user',
            'parts': [
              {'text': '$systemInstruction\n\nUser Prompt: "$prompt"'}
            ]
          }
        ],
        'generationConfig': {
          'temperature': 0.7,
          'maxOutputTokens': 400,
        }
      };

      final response = await _client.post(
        uri,
        headers: {
          'Content-Type': 'application/json',
          'x-goog-api-key': key,
        },
        body: jsonEncode(payload),
      );

      if (response.statusCode == 200) {
        final decoded = jsonDecode(response.body) as Map<String, dynamic>;
        final candidates = decoded['candidates'] as List?;
        if (candidates != null && candidates.isNotEmpty) {
          final content = candidates[0]['content'];
          final parts = content?['parts'] as List?;
          if (parts != null && parts.isNotEmpty) {
            String text = parts[0]['text'] ?? '';
            text = _cleanJsonMarkdown(text);
            final jsonMap = jsonDecode(text) as Map<String, dynamic>;

            return GeminiPromptMixResult(
              thematicTitle: jsonMap['thematicTitle'] ?? 'Mix: "$prompt"',
              thematicSubtitle: jsonMap['thematicSubtitle'] ?? 'AI Curated Mix',
              searchQueries: (jsonMap['searchQueries'] as List?)?.map((e) => e.toString()).toList() ?? [prompt],
              curationReason: jsonMap['curationReason'] ?? 'Curated for "$prompt"',
              tags: (jsonMap['tags'] as List?)?.map((e) => e.toString()).toList() ?? ['Mix'],
            );
          }
        }
      }
    } catch (e) {
      debugPrint('[GeminiService] Failed to parse prompt mix: $e');
    }

    return GeminiPromptMixResult.fallback(prompt);
  }

  /// Sends a raw text prompt to Gemini and returns the textual response
  Future<String> promptCustomText(String prompt) async {
    if (!isConfigured) return '';
    final targetModel = model;
    final key = apiKey;
    final uri = Uri.parse('$_baseUrl/$targetModel:generateContent?key=$key');

    try {
      final payload = {
        'contents': [
          {
            'role': 'user',
            'parts': [
              {'text': prompt}
            ]
          }
        ],
        'generationConfig': {
          'temperature': 0.7,
          'maxOutputTokens': 500,
        }
      };

      final response = await _client.post(
        uri,
        headers: {
          'Content-Type': 'application/json',
          'x-goog-api-key': key,
        },
        body: jsonEncode(payload),
      );

      if (response.statusCode == 200) {
        final decoded = jsonDecode(response.body) as Map<String, dynamic>;
        final candidates = decoded['candidates'] as List?;
        if (candidates != null && candidates.isNotEmpty) {
          final content = candidates[0]['content'];
          final parts = content?['parts'] as List?;
          if (parts != null && parts.isNotEmpty) {
            return parts[0]['text'] ?? '';
          }
        }
      }
    } catch (e) {
      debugPrint('[GeminiService] Custom prompt failed: $e');
    }
    return '';
  }

  String _cleanJsonMarkdown(String raw) {
    var cleaned = raw.trim();
    if (cleaned.startsWith('```json')) {
      cleaned = cleaned.substring(7);
    } else if (cleaned.startsWith('```')) {
      cleaned = cleaned.substring(3);
    }
    if (cleaned.endsWith('```')) {
      cleaned = cleaned.substring(0, cleaned.length - 3);
    }
    return cleaned.trim();
  }
}
