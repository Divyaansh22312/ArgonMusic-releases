import '../../core/services/gemini_service.dart';
import '../../core/settings/app_settings.dart';
import '../providers/unified_music_repository.dart';
import 'recommendation_models.dart';

class ParsedPromptIntent {
  final String rawPrompt;
  final String? primaryGenre;
  final String? mood;
  final String? activity;
  final bool preferInstrumental;
  final String? decade;
  final List<String> extractedKeywords;
  final String optimizedSearchQuery;

  const ParsedPromptIntent({
    required this.rawPrompt,
    this.primaryGenre,
    this.mood,
    this.activity,
    this.preferInstrumental = false,
    this.decade,
    this.extractedKeywords = const [],
    required this.optimizedSearchQuery,
  });
}

class PromptMixGenerator {
  final UnifiedMusicRepository repository;

  const PromptMixGenerator({required this.repository});

  static const Map<String, List<String>> _genreKeywords = {
    'Lo-Fi': ['lo-fi', 'lofi', 'chillhop', 'bedroom pop'],
    'Synthwave': ['synthwave', 'retrowave', 'outrun', 'vaporwave', 'cyberpunk', 'synth'],
    'Electronic': ['electronic', 'edm', 'house', 'techno', 'trance', 'dance'],
    'Rock': ['rock', 'grunge', 'metal', 'alternative', 'punk', 'indie rock'],
    'Acoustic': ['acoustic', 'unplugged', 'folk', 'singer-songwriter'],
    'Jazz': ['jazz', 'blues', 'bossa nova', 'smooth jazz'],
    'Ambient': ['ambient', 'drone', 'soundscape', 'meditation', 'sleep'],
    'Classical': ['classical', 'piano', 'orchestral', 'symphony', 'baroque'],
    'Hip-Hop': ['hip-hop', 'hip hop', 'rap', 'trap', 'boom bap'],
    'Pop': ['pop', 'indie pop', 'synthpop', 'chart'],
  };

  static const Map<String, List<String>> _moodKeywords = {
    'Chill': ['chill', 'relax', 'calm', 'peaceful', 'mellow', 'soft', 'cozy'],
    'Energetic': ['energetic', 'workout', 'hype', 'fast', 'intense', 'power', 'gym'],
    'Focus': ['focus', 'study', 'work', 'coding', 'productivity', 'read'],
    'Melancholic': ['sad', 'melancholic', 'heartbreak', 'gloomy', 'rainy', 'dark'],
    'Upbeat': ['happy', 'upbeat', 'party', 'fun', 'sunny', 'feel good', 'dance'],
  };

  static const Map<String, List<String>> _activityKeywords = {
    'Workout': ['gym', 'workout', 'running', 'lifting', 'fitness', 'cardio'],
    'Study': ['study', 'studying', 'reading', 'homework', 'library'],
    'Road Trip': ['road trip', 'drive', 'driving', 'cruising', 'highway'],
    'Sleep': ['sleep', 'sleeping', 'bedtime', 'nighttime', 'insomnia'],
    'Morning Coffee': ['morning', 'coffee', 'breakfast', 'sunrise'],
  };

  static const List<String> _instrumentalKeywords = [
    'no vocals',
    'no singing',
    'instrumental',
    'no voice',
    'ambient',
    'beats to',
    'bgm',
  ];

  ParsedPromptIntent parsePrompt(String prompt) {
    final lower = prompt.toLowerCase().trim();
    final tokens = lower.split(RegExp(r'[\s,]+'));

    String? matchedGenre;
    for (final entry in _genreKeywords.entries) {
      if (entry.value.any((k) => lower.contains(k))) {
        matchedGenre = entry.key;
        break;
      }
    }

    String? matchedMood;
    for (final entry in _moodKeywords.entries) {
      if (entry.value.any((k) => lower.contains(k))) {
        matchedMood = entry.key;
        break;
      }
    }

    String? matchedActivity;
    for (final entry in _activityKeywords.entries) {
      if (entry.value.any((k) => lower.contains(k))) {
        matchedActivity = entry.key;
        break;
      }
    }

    final bool isInstrumental = _instrumentalKeywords.any((k) => lower.contains(k));

    String? matchedDecade;
    if (lower.contains('70s') || lower.contains('seventies')) matchedDecade = '70s';
    if (lower.contains('80s') || lower.contains('eighties')) matchedDecade = '80s';
    if (lower.contains('90s') || lower.contains('nineties')) matchedDecade = '90s';
    if (lower.contains('2000s') || lower.contains('00s')) matchedDecade = '2000s';

    // Construct high-relevance search query
    final queryParts = <String>[];
    if (matchedGenre != null) queryParts.add(matchedGenre);
    if (matchedMood != null && matchedMood != matchedGenre) queryParts.add(matchedMood);
    if (matchedDecade != null) queryParts.add(matchedDecade);
    if (isInstrumental) queryParts.add('Instrumental');
    if (matchedActivity != null) queryParts.add(matchedActivity);

    // If queryParts is empty, fall back to clean user tokens
    final finalQuery = queryParts.isNotEmpty
        ? queryParts.join(' ')
        : tokens.where((t) => t.length > 2).take(4).join(' ');

    return ParsedPromptIntent(
      rawPrompt: prompt,
      primaryGenre: matchedGenre,
      mood: matchedMood,
      activity: matchedActivity,
      preferInstrumental: isInstrumental,
      decade: matchedDecade,
      extractedKeywords: queryParts,
      optimizedSearchQuery: finalQuery.isNotEmpty ? finalQuery : prompt,
    );
  }

  Future<RecommendationShelf> generateMixForPrompt({
    required String prompt,
    required TasteProfile tasteProfile,
    int limit = 15,
    bool instrumentalOnly = false,
    String energyLevel = 'All',
    String era = 'All',
  }) async {
    final effectivePrompt = [
      prompt.trim(),
      if (instrumentalOnly && !prompt.toLowerCase().contains('instrumental')) 'instrumental',
      if (energyLevel != 'All') '$energyLevel energy',
      if (era != 'All') era,
    ].where((p) => p.isNotEmpty).join(' ');

    // 1. Try Gemini-Powered Prompt Mix if available
    if (AppSettings().geminiPromptMixEnabled && GeminiService.instance.isConfigured) {
      try {
        final geminiMix = await GeminiService.instance.parsePromptMix(effectivePrompt);
        final collectedTracks = <CandidateTrack>[];
        final seenKeys = <String>{};

        for (final query in geminiMix.searchQueries.take(3)) {
          final res = await repository.unifiedSearch(query);
          for (final track in res.tracks) {
            final normKey = '${track.title.toLowerCase().trim()}|${track.artistName.toLowerCase().trim()}';
            if (!seenKeys.add(normKey) ||
                tasteProfile.isTrackBlacklisted(track.id) ||
                tasteProfile.isArtistBlacklisted(track.artistName)) {
              continue;
            }
            if (instrumentalOnly) {
              final lowerTitle = track.title.toLowerCase();
              if (lowerTitle.contains('vocal') || lowerTitle.contains('lyric')) {
                continue;
              }
            }
            collectedTracks.add(CandidateTrack(
              track: track,
              score: 1.0,
              reason: geminiMix.curationReason,
              engineType: RecommendationEngineType.smartRadio,
            ));
            if (collectedTracks.length >= limit) break;
          }
          if (collectedTracks.length >= limit) break;
        }

        if (collectedTracks.isNotEmpty) {
          return RecommendationShelf(
            id: 'prompt_mix_${effectivePrompt.hashCode}',
            title: geminiMix.thematicTitle,
            subtitle: '${geminiMix.thematicSubtitle} • ${collectedTracks.length} tracks',
            iconCode: 0xe02d,
            candidates: collectedTracks,
          );
        }
      } catch (e) {
        // Fallback to local heuristic parsing
      }
    }

    // 2. Local heuristic parsing
    final intent = parsePrompt(effectivePrompt);
    final queryTokens = <String>[
      intent.optimizedSearchQuery,
      if (era != 'All' && !intent.optimizedSearchQuery.toLowerCase().contains(era.toLowerCase())) era,
      if (energyLevel != 'All' && !intent.optimizedSearchQuery.toLowerCase().contains(energyLevel.toLowerCase()))
        energyLevel,
    ];
    final finalSearch = queryTokens.where((q) => q.trim().isNotEmpty).join(' ').trim();
    final searchRes = await repository.unifiedSearch(finalSearch.isNotEmpty ? finalSearch : prompt);

    final candidates = <CandidateTrack>[];
    final seenKeys = <String>{};
    for (final track in searchRes.tracks) {
      // Blacklist & duplicate filter
      final normKey = '${track.title.toLowerCase().trim()}|${track.artistName.toLowerCase().trim()}';
      if (seenKeys.contains(normKey) ||
          tasteProfile.isTrackBlacklisted(track.id) ||
          tasteProfile.isArtistBlacklisted(track.artistName)) {
        continue;
      }

      double score = 1.0;
      final titleLower = track.title.toLowerCase();

      if (instrumentalOnly || intent.preferInstrumental) {
        if (titleLower.contains('vocal') || titleLower.contains('lyric')) {
          score -= 0.4;
        }
        if (titleLower.contains('instrumental') ||
            titleLower.contains('beat') ||
            titleLower.contains('piano') ||
            titleLower.contains('acoustic')) {
          score += 0.35;
        }
      }

      seenKeys.add(normKey);
      candidates.add(CandidateTrack(
        track: track,
        score: score,
        reason: 'Matches prompt: "$prompt"',
        engineType: RecommendationEngineType.smartRadio,
      ));

      if (candidates.length >= limit) break;
    }

    candidates.sort((a, b) => b.score.compareTo(a.score));

    final title = intent.mood != null || intent.primaryGenre != null
        ? '${intent.mood ?? ''} ${intent.primaryGenre ?? ''} Mix'.trim()
        : 'Mix: "$prompt"';

    final subtitle = (instrumentalOnly || intent.preferInstrumental)
        ? 'Instrumental • ${candidates.length} tracks'
        : 'Personalized mix • ${candidates.length} tracks';

    return RecommendationShelf(
      id: 'prompt_mix_${effectivePrompt.hashCode}',
      title: title,
      subtitle: subtitle,
      iconCode: 0xe02d, // Icons.auto_awesome
      candidates: candidates,
    );
  }
}
