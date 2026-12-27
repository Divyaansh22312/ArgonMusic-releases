import '../../core/database/app_database.dart';
import '../models/music_models.dart';
import '../providers/unified_music_repository.dart';
import 'candidate_generator.dart';
import 'mmr_diversifier.dart';
import 'recommendation_models.dart';
import 'recommendation_ranker.dart';

/// Descriptor for a distinct personalized AI mix / Spotify-style playlist.
class PersonalizedMixSpec {
  final String id;
  final String title;
  final String subtitle;
  final String description;
  final String vibe;
  final List<String> seedQueries;
  final String? artistSeed;
  final bool preferLossless;
  final int targetCount;
  final int iconCode;

  const PersonalizedMixSpec({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.description,
    required this.vibe,
    this.seedQueries = const [],
    this.artistSeed,
    this.preferLossless = false,
    this.targetCount = 20,
    this.iconCode = 0xe02d,
  });
}

/// Generates distinct, taste-aware AI mixes so every personalized playlist
/// (Daily Taste Mix, Deep Focus, Energy Surge, Nightfall Chill, Discovery,
/// Time-of-Day, Sleep Wind-Down, Because You Listened to X, etc.) receives
/// cohesive, non-identical tracks.
class PersonalizedMixService {
  final UnifiedMusicRepository repository;
  final UnifiedCandidatePool candidatePool;
  final RecommendationRanker ranker;
  final MmrDiversifier diversifier;

  const PersonalizedMixService({
    required this.repository,
    required this.candidatePool,
    required this.ranker,
    required this.diversifier,
  });

  /// Canonical key for cross-mix track deduplication.
  static String trackKey(Track track) {
    final normTitle = track.title
        .toLowerCase()
        .replaceAll(RegExp(r'[\(\[].*?[\)\]]'), '')
        .trim();
    final normArtist = track.artistName.toLowerCase().trim();
    return '${normTitle.isNotEmpty ? normTitle : track.id}|$normArtist';
  }

  /// Spotify-style presets for the "Personalized AI Playlists" shelf on Home.
  static List<PersonalizedMixSpec> homePresetSpecs() => const [
        PersonalizedMixSpec(
          id: 'ai_daily_mix',
          title: 'Daily Taste Mix',
          subtitle: 'Personalized Mix',
          description: 'Your daily sonic fingerprint with favorites & close matches',
          vibe: 'daily',
          seedQueries: ['top hits mix', 'indie pop favorites', 'popular songs'],
          targetCount: 25,
          iconCode: 0xf05ce,
        ),
        PersonalizedMixSpec(
          id: 'ai_focus_flow',
          title: 'Deep Focus Flow',
          subtitle: 'Lo-Fi & Ambient • Zero Distraction',
          description: 'Instrumental beats, ambient textures, and calm focus grooves',
          vibe: 'focus',
          seedQueries: [
            'lo-fi instrumental focus beats',
            'ambient study music piano',
            'chillhop concentration',
          ],
          targetCount: 20,
          iconCode: 0xe4f5,
        ),
        PersonalizedMixSpec(
          id: 'ai_energy_surge',
          title: 'Energy Surge Mix',
          subtitle: 'Fast BPM & Beats • Pure Energy',
          description: 'High-tempo workout, electronic, and driving anthems',
          vibe: 'energy',
          seedQueries: [
            'upbeat workout dance electronic',
            'high energy pop rock hits',
            'gym cardio hype tracks',
          ],
          targetCount: 20,
          iconCode: 0xe0fb,
        ),
        PersonalizedMixSpec(
          id: 'ai_nightfall_chill',
          title: 'Nightfall Chill',
          subtitle: 'Downtempo & Acoustic • Unwind',
          description: 'Warm nocturnal soul, mellow indie, and acoustic unwind tracks',
          vibe: 'chill',
          seedQueries: [
            'late night chill r&b neo soul',
            'mellow acoustic downtempo evening',
            'midnight indie chill',
          ],
          targetCount: 20,
          iconCode: 0xe430,
        ),
        PersonalizedMixSpec(
          id: 'ai_discovery_radar',
          title: 'Discovery Radar',
          subtitle: 'Fresh Hidden Gems • Acoustic Match',
          description: 'Unexplored artists and fresh releases tailored to your ears',
          vibe: 'discovery',
          seedQueries: [
            'indie alternative hidden gems',
            'new emerging artists synth electronic',
            'fresh acoustic soul discovery',
          ],
          targetCount: 20,
          iconCode: 0xf00db,
        ),
      ];

  /// Spotify-style presets for the "Made for you" shelf on Home.
  static List<PersonalizedMixSpec> madeForYouSpecs() => const [
        PersonalizedMixSpec(
          id: 'ai_discovery_mix',
          title: 'Discovery Mix',
          subtitle: 'Fresh sounds aligned with your taste profile',
          description: 'Acoustic matches and new artists curated around your history',
          vibe: 'discovery',
          seedQueries: ['fresh indie electronic gems', 'new alternative discoveries'],
          targetCount: 20,
        ),
        PersonalizedMixSpec(
          id: 'ai_audiophile_dynamics',
          title: 'Audiophile Dynamics',
          subtitle: 'Acoustic spatial masters & reference recordings',
          description: 'Dynamic studio recordings, jazz, neoclassical & crisp production',
          vibe: 'audiophile',
          seedQueries: ['audiophile reference recording jazz', 'nils frahm max richter studio acoustic'],
          preferLossless: true,
          targetCount: 20,
        ),
        PersonalizedMixSpec(
          id: 'ai_neon_horizon',
          title: 'Neon Horizon',
          subtitle: 'High-octane synthwave & midnight electronic beats',
          description: 'Driving retro synths, cyberpunk pulse, and electronic nights',
          vibe: 'neon',
          seedQueries: ['synthwave midnight electronic kavinsky', 'cyberpunk retrowave outrun'],
          targetCount: 20,
        ),
        PersonalizedMixSpec(
          id: 'ai_late_night_melancholy',
          title: 'Late Night Melancholy',
          subtitle: 'Nocturnal lo-fi, neo-soul & soothing resonance',
          description: 'Introspective midnight tracks with soft vocal & analog warmth',
          vibe: 'chill',
          seedQueries: ['nocturnal neo soul frank ocean vibe', 'melancholic late night indie acoustic'],
          targetCount: 20,
        ),
        PersonalizedMixSpec(
          id: 'ai_acoustic_sanctuary',
          title: 'Acoustic Sanctuary',
          subtitle: 'Unplugged strings, natural room reverb & vocals',
          description: 'Stripped-back folk, intimate guitars, and live unplugged sessions',
          vibe: 'acoustic',
          seedQueries: ['unplugged acoustic folk sessions', 'intimate acoustic guitar vocals'],
          preferLossless: true,
          targetCount: 20,
        ),
      ];

  /// Presets for AIMixesScreen contextual mixes (Daily, Time of Day, Sleep, Artist).
  static PersonalizedMixSpec timeOfDaySpec(int hour) {
    if (hour >= 6 && hour < 10) {
      return const PersonalizedMixSpec(
        id: 'contextual_morning_focus',
        title: 'Morning Focus',
        subtitle: 'Energizing start to your day',
        description: 'Bright acoustic mornings, uplifting indie & crisp instrumentals',
        vibe: 'focus',
        seedQueries: ['acoustic morning coffee indie', 'uplifting morning chill instrumental'],
        targetCount: 20,
      );
    } else if (hour >= 10 && hour < 14) {
      return const PersonalizedMixSpec(
        id: 'contextual_afternoon_flow',
        title: 'Afternoon Flow',
        subtitle: 'Steady rhythm for productivity',
        description: 'Steady electronic grooves and focused mid-day rhythms',
        vibe: 'focus',
        seedQueries: ['tycho chill electronic focus', 'steady productivity instrumental beats'],
        targetCount: 20,
      );
    } else if (hour >= 14 && hour < 18) {
      return const PersonalizedMixSpec(
        id: 'contextual_commute_energy',
        title: 'Commute Energy',
        subtitle: 'Upbeat tracks for the journey',
        description: 'Upbeat driving anthems and high-momentum tracks for the road',
        vibe: 'energy',
        seedQueries: ['upbeat driving synth pop hits', 'feel good road trip indie rock'],
        targetCount: 20,
      );
    } else if (hour >= 18 && hour < 22) {
      return const PersonalizedMixSpec(
        id: 'contextual_evening_unwind',
        title: 'Evening Unwind',
        subtitle: 'Relaxing transition to night',
        description: 'Smooth R&B, sunset downtempo, and warm evening acoustics',
        vibe: 'chill',
        seedQueries: ['evening unwind smooth r&b chill', 'sunset downtempo acoustic soul'],
        targetCount: 20,
      );
    } else {
      return const PersonalizedMixSpec(
        id: 'contextual_late_night_ambient',
        title: 'Late Night Ambient',
        subtitle: 'Calm sounds for late hours',
        description: 'Atmospheric electronics, soft lo-fi, and quiet late-night tones',
        vibe: 'sleep',
        seedQueries: ['late night ambient atmospheric', 'midnight calm lo-fi soundscape'],
        targetCount: 20,
      );
    }
  }

  static PersonalizedMixSpec sleepWindDownSpec() => const PersonalizedMixSpec(
        id: 'contextual_sleep_wind_down',
        title: 'Sleep Wind-Down',
        subtitle: 'Gentle fade into rest',
        description: 'Soft piano, ambient sleep soundscapes, and hush acoustic lullabies',
        vibe: 'sleep',
        seedQueries: ['soft ambient piano sleep music', 'gentle acoustic meditation night'],
        targetCount: 20,
      );

  static PersonalizedMixSpec becauseYouListenedSpec(String artistName) => PersonalizedMixSpec(
        id: 'contextual_artist_${artistName.toLowerCase().trim()}',
        title: 'Because you listened to $artistName',
        subtitle: 'Tracks by & similar to $artistName',
        description: 'Curated mix inspired by $artistName and sonic neighbors',
        vibe: 'artist',
        artistSeed: artistName,
        seedQueries: [artistName, '$artistName radio mix'],
        targetCount: 20,
      );

  /// Look up a known preset spec by ID (used when refreshing or opening on-demand).
  static PersonalizedMixSpec? findPresetById(String id, {String? title, String? artistSeed}) {
    final all = [...homePresetSpecs(), ...madeForYouSpecs(), sleepWindDownSpec()];
    for (final s in all) {
      if (s.id == id) return s;
    }
    if (id.startsWith('contextual_artist_') && artistSeed != null && artistSeed.isNotEmpty) {
      return becauseYouListenedSpec(artistSeed);
    }
    if (id.startsWith('contextual_morning') ||
        id.startsWith('contextual_afternoon') ||
        id.startsWith('contextual_commute') ||
        id.startsWith('contextual_evening') ||
        id.startsWith('contextual_late_night')) {
      return timeOfDaySpec(DateTime.now().hour);
    }
    if (title != null && title.toLowerCase().startsWith('because you listened to ')) {
      final artist = title.substring('Because you listened to '.length).trim();
      if (artist.isNotEmpty) return becauseYouListenedSpec(artist);
    }
    if (title == 'Daily Mix') {
      return const PersonalizedMixSpec(
        id: 'contextual_daily_mix',
        title: 'Daily Mix',
        subtitle: 'Your personalized daily mix',
        description: 'Top artists, favorite genres, and personalized radio picks',
        vibe: 'daily',
        seedQueries: ['top hits mix', 'indie pop favorites'],
        targetCount: 20,
      );
    }
    if (id == 'contextual_daily_replay_mix' || title == 'Daily Replay Mix') {
      return dailyReplayMixSpec();
    }
    return null;
  }

  /// Dedicated spec for the user's daily Replay Mix built from their most-played songs.
  static PersonalizedMixSpec dailyReplayMixSpec() {
    final now = DateTime.now();
    const weekdays = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
    final dayLabel = weekdays[(now.weekday - 1).clamp(0, 6)];
    return PersonalizedMixSpec(
      id: 'contextual_daily_replay_mix',
      title: 'Daily Replay Mix',
      subtitle: "$dayLabel's most-played tracks & heavy rotation",
      description: 'Refreshed daily from the songs you keep coming back to',
      vibe: 'replay',
      seedQueries: const ['heavy rotation hits', 'most replayed favorites'],
      targetCount: 22,
      iconCode: 0xe53f,
    );
  }

  /// Builds a Daily Replay Mix prioritized around the listener's most-played songs
  /// from SQLite listening history, supplemented by related tracks from top artists.
  Future<RecommendationShelf> generateDailyReplayMix({
    required List<ListeningEvent> mostPlayedEvents,
    required TasteProfile tasteProfile,
    List<Track> likedTracks = const [],
    Set<String>? excludeTrackKeys,
    int targetCount = 22,
  }) async {
    final spec = dailyReplayMixSpec();
    final List<CandidateTrack> candidates = [];
    final Set<String> seen = {};

    // 1. Seed directly from most-played songs in listening history (preserving play frequency rank)
    for (int i = 0; i < mostPlayedEvents.length; i++) {
      final ev = mostPlayedEvents[i];
      if (ev.title.trim().isEmpty || ev.artistName.trim().isEmpty) continue;
      final track = Track(
        id: ev.trackId,
        title: ev.title,
        artistName: ev.artistName,
        albumName: ev.albumName ?? '',
        coverUrl: ev.coverUrl,
        durationMs: ev.durationMs,
        sourceProviderId: 'youtube',
      );
      final k = trackKey(track);
      if (seen.add(k)) {
        candidates.add(CandidateTrack(
          track: track,
          score: 1.8 - (i * 0.03),
          reason: 'Top replay • ${ev.artistName}',
          engineType: RecommendationEngineType.dailyMix,
        ));
      }
    }

    // 2. If user has fewer than targetCount most-played entries, blend in top artists / liked tracks
    if (candidates.length < targetCount) {
      final extraShelf = await generateMix(
        spec: spec,
        tasteProfile: tasteProfile,
        recentHistory: mostPlayedEvents,
        likedTracks: likedTracks,
        excludeTrackKeys: excludeTrackKeys,
        targetCountOverride: targetCount,
      );
      for (final c in extraShelf.candidates) {
        final k = trackKey(c.track);
        if (seen.add(k)) {
          candidates.add(c);
          if (candidates.length >= targetCount) break;
        }
      }
    }

    return RecommendationShelf(
      id: spec.id,
      title: spec.title,
      subtitle: spec.subtitle,
      iconCode: spec.iconCode,
      candidates: candidates.take(targetCount).toList(),
    );
  }

  /// Tunes one cohesive radio mix combining multiple user-chosen artists, seed songs,
  /// and genres (Radio Builder).
  Future<RecommendationShelf> generateCustomRadioMix({
    required List<String> artists,
    required List<Track> seedTracks,
    required List<String> genres,
    required TasteProfile tasteProfile,
    String? stationName,
    int targetCount = 24,
  }) async {
    final cleanArtists = artists.map((a) => a.trim()).where((a) => a.isNotEmpty).toSet().toList();
    final cleanGenres = genres.map((g) => g.trim()).where((g) => g.isNotEmpty).toSet().toList();
    final List<CandidateTrack> pool = [];
    final Set<String> seen = {};

    void addCandidate(Track t, double score, String reason, RecommendationEngineType engine) {
      if (t.title.trim().isEmpty || t.artistName.trim().isEmpty) return;
      if (tasteProfile.isTrackBlacklisted(t.id) || tasteProfile.isArtistBlacklisted(t.artistName)) return;
      final k = trackKey(t);
      if (seen.add(k)) {
        pool.add(CandidateTrack(track: t, score: score, reason: reason, engineType: engine));
      }
    }

    // Include selected seed songs cleanly near the front of the radio rotation
    for (int i = 0; i < seedTracks.length; i++) {
      addCandidate(
        seedTracks[i],
        1.55 - i * 0.02,
        'Radio seed • ${seedTracks[i].artistName}',
        RecommendationEngineType.smartRadio,
      );
    }

    // Build cross-pollinated queries across artists, songs, and genres
    final queries = <({String query, String reason, RecommendationEngineType engine})>[];
    for (final a in cleanArtists.take(4)) {
      queries.add((query: '$a top songs', reason: 'Artist radio • $a', engine: RecommendationEngineType.topArtistSeed));
      queries.add((query: 'similar to $a mix', reason: 'Sonic neighbor to $a', engine: RecommendationEngineType.smartRadio));
    }
    for (final s in seedTracks.take(4)) {
      queries.add((query: '${s.title} ${s.artistName} radio', reason: 'Radio from ${s.title}', engine: RecommendationEngineType.relatedTracks));
    }
    for (final g in cleanGenres.take(4)) {
      queries.add((query: '$g mix playlist', reason: 'Genre • $g', engine: RecommendationEngineType.tasteSeed));
    }
    if (cleanArtists.isNotEmpty && cleanGenres.isNotEmpty) {
      queries.add((
        query: '${cleanArtists.first} ${cleanGenres.first} mix',
        reason: '${cleanArtists.first} x ${cleanGenres.first}',
        engine: RecommendationEngineType.smartRadio,
      ));
    }
    if (queries.isEmpty) {
      queries.add((query: 'personalized radio mix', reason: 'Custom radio station', engine: RecommendationEngineType.smartRadio));
    }

    final limitedQueries = queries.take(8).toList();
    final searchResults = await Future.wait(
      limitedQueries.map((q) async {
        try {
          final res = await repository.unifiedSearch(q.query);
          return (meta: q, tracks: res.tracks);
        } catch (_) {
          return (meta: q, tracks: <Track>[]);
        }
      }),
    );

    for (final block in searchResults) {
      for (int i = 0; i < block.tracks.length && i < 8; i++) {
        addCandidate(
          block.tracks[i],
          1.25 - i * 0.04,
          block.meta.reason,
          block.meta.engine,
        );
      }
    }

    final ranked = ranker.rankCandidates(
      candidates: pool,
      tasteProfile: tasteProfile,
    );
    final diversified = const MmrDiversifier(lambda: 0.65, maxTracksPerArtist: 3).diversify(
      rankedCandidates: ranked,
      targetCount: targetCount,
    );

    final parts = <String>[
      if (cleanArtists.isNotEmpty) '${cleanArtists.length} artist${cleanArtists.length == 1 ? '' : 's'}',
      if (seedTracks.isNotEmpty) '${seedTracks.length} song${seedTracks.length == 1 ? '' : 's'}',
      if (cleanGenres.isNotEmpty) '${cleanGenres.length} genre${cleanGenres.length == 1 ? '' : 's'}',
    ];
    final summary = parts.isEmpty ? 'Custom Radio Blend' : parts.join(' • ');

    return RecommendationShelf(
      id: 'custom_radio_${DateTime.now().millisecondsSinceEpoch}',
      title: (stationName != null && stationName.trim().isNotEmpty) ? stationName.trim() : 'Custom Tuned Radio',
      subtitle: summary,
      iconCode: 0xe52a,
      candidates: diversified.map((d) => d.candidate).toList(),
    );
  }

  /// Generates a distinct mix tailored to [spec], deprioritizing or excluding
  /// tracks already in [excludeTrackKeys] and adding selected tracks to it.
  Future<RecommendationShelf> generateMix({
    required PersonalizedMixSpec spec,
    required TasteProfile tasteProfile,
    List<ListeningEvent> recentHistory = const [],
    List<Track> likedTracks = const [],
    Set<String>? excludeTrackKeys,
    int? targetCountOverride,
  }) async {
    final targetCount = targetCountOverride ?? spec.targetCount;
    final rawCandidates = <CandidateTrack>[];

    // 1. Retrieve vibe-appropriate candidates
    await _collectCandidatesForSpec(
      spec: spec,
      tasteProfile: tasteProfile,
      recentHistory: recentHistory,
      likedTracks: likedTracks,
      out: rawCandidates,
    );

    // 2. Apply vibe acoustic/keyword scoring & cross-mix deduplication
    final dedupedByKey = <String, CandidateTrack>{};
    for (final cand in rawCandidates) {
      final t = cand.track;
      if (t.title.trim().isEmpty || t.artistName.trim().isEmpty) continue;
      if (tasteProfile.isTrackBlacklisted(t.id) || tasteProfile.isArtistBlacklisted(t.artistName)) {
        continue;
      }
      final key = trackKey(t);
      final vibeAdjusted = _applyVibeScore(cand, spec, tasteProfile);
      final existing = dedupedByKey[key];
      if (existing == null || vibeAdjusted.score > existing.score) {
        dedupedByKey[key] = vibeAdjusted;
      }
    }

    // Separate completely unseen tracks vs tracks already assigned to an earlier mix
    final excluded = excludeTrackKeys ?? <String>{};
    final freshPool = <CandidateTrack>[];
    final overlapPool = <CandidateTrack>[];
    for (final entry in dedupedByKey.entries) {
      if (excluded.contains(entry.key)) {
        overlapPool.add(entry.value);
      } else {
        freshPool.add(entry.value);
      }
    }

    // Rank and diversify the non-overlapping pool first
    final rankedFresh = ranker.rankCandidates(
      candidates: freshPool,
      tasteProfile: tasteProfile,
      recentHistory: recentHistory,
      preferLossless: spec.preferLossless,
    );

    // Slightly lower lambda for discovery so variety shines
    final effectiveDiversifier = spec.vibe == 'discovery'
        ? const MmrDiversifier(lambda: 0.58, maxTracksPerArtist: 2)
        : (spec.vibe == 'artist'
            ? const MmrDiversifier(lambda: 0.78, maxTracksPerArtist: 4)
            : diversifier);

    final chosen = effectiveDiversifier
        .diversify(rankedCandidates: rankedFresh, targetCount: targetCount)
        .map((s) => s.candidate)
        .toList();

    // Backfill with overlap tracks ONLY if strict non-overlapping tracks are nearly empty,
    // so each mix remains genuinely distinct instead of repeating tracks from prior mixes.
    if (chosen.length < 3 && overlapPool.isNotEmpty) {
      final rankedOverlap = ranker.rankCandidates(
        candidates: overlapPool,
        tasteProfile: tasteProfile,
        recentHistory: recentHistory,
        preferLossless: spec.preferLossless,
      );
      final extra = effectiveDiversifier.diversify(
        rankedCandidates: rankedOverlap,
        targetCount: targetCount - chosen.length,
      );
      chosen.addAll(extra.map((s) => s.candidate));
    }

    // Register chosen keys so later mixes stay distinct
    if (excludeTrackKeys != null) {
      for (final c in chosen) {
        excludeTrackKeys.add(trackKey(c.track));
      }
    }

    // Build Spotify-style featuring subtitle
    final artists = <String>[];
    final seenArtists = <String>{};
    for (final c in chosen) {
      final a = c.track.artistName.trim();
      if (a.isNotEmpty && seenArtists.add(a.toLowerCase())) {
        artists.add(a);
        if (artists.length >= 3) break;
      }
    }

    final featuringLine = artists.isNotEmpty
        ? 'With ${artists.join(', ')}${chosen.length > 3 ? ' and more' : ''}'
        : spec.subtitle;

    return RecommendationShelf(
      id: spec.id,
      title: spec.title,
      subtitle: '$featuringLine • ${chosen.length} tracks',
      iconCode: spec.iconCode,
      candidates: chosen,
    );
  }

  /// Generates multiple distinct mixes sequentially with shared cross-mix deduplication
  /// while running network searches efficiently.
  Future<Map<String, RecommendationShelf>> generateDistinctMixes({
    required List<PersonalizedMixSpec> specs,
    required TasteProfile tasteProfile,
    List<ListeningEvent> recentHistory = const [],
    List<Track> likedTracks = const [],
  }) async {
    final usedKeys = <String>{};
    final result = <String, RecommendationShelf>{};

    for (final spec in specs) {
      final shelf = await generateMix(
        spec: spec,
        tasteProfile: tasteProfile,
        recentHistory: recentHistory,
        likedTracks: likedTracks,
        excludeTrackKeys: usedKeys,
      );
      result[spec.id] = shelf;
    }

    return result;
  }

  Future<void> _collectCandidatesForSpec({
    required PersonalizedMixSpec spec,
    required TasteProfile tasteProfile,
    required List<ListeningEvent> recentHistory,
    required List<Track> likedTracks,
    required List<CandidateTrack> out,
  }) async {
    switch (spec.vibe) {
      case 'daily':
        // Daily Taste Mix: rotated slice of user's top artists, genres, and related tracks from likes/history
        final topArtistList = tasteProfile.topArtists.keys
            .where((a) => !tasteProfile.isArtistBlacklisted(a))
            .toList();
        final dayShift = DateTime.now().day;
        final dailyArtists = <String>[];
        if (topArtistList.isNotEmpty) {
          dailyArtists.add(topArtistList.first);
          for (int i = 1; i < topArtistList.length && dailyArtists.length < 4; i++) {
            dailyArtists.add(topArtistList[(i + dayShift) % topArtistList.length]);
          }
        }
        final dailyQueries = <String>[
          ...dailyArtists,
          ...tasteProfile.seedGenres.take(2).map((g) => '$g hits'),
        ];
        if (dailyQueries.isEmpty) {
          dailyQueries.addAll(spec.seedQueries.take(2));
        }
        await _searchQueriesInto(
          queries: dailyQueries.toSet().take(5).toList(),
          reasonPrefix: 'Daily Taste Match',
          engineType: RecommendationEngineType.dailyMix,
          baseScore: 1.0,
          out: out,
        );

        final dailySeeds = <Track>[];
        if (likedTracks.isNotEmpty) {
          dailySeeds.add(likedTracks[dayShift % likedTracks.length]);
        }
        if (recentHistory.isNotEmpty) {
          final h = recentHistory[(dayShift * 2) % recentHistory.length];
          dailySeeds.add(Track(
            id: h.trackId,
            title: h.title,
            artistName: h.artistName,
            albumName: h.albumName ?? '',
            durationMs: 0,
            sourceProviderId: h.sourceProviderId,
          ));
        }
        for (final seedTrack in dailySeeds.take(2)) {
          try {
            final related = await repository.resolveRelated(seedTrack);
            for (final t in related.take(10)) {
              out.add(CandidateTrack(
                track: t,
                score: 0.96,
                reason: 'Similar to ${seedTrack.title}',
                engineType: RecommendationEngineType.relatedTracks,
              ));
            }
          } catch (_) {}
        }

        if (out.isEmpty) {
          final poolTracks = await candidatePool.retrieveAndFilter(
            tasteProfile: tasteProfile,
            seedTrack: dailySeeds.isNotEmpty ? dailySeeds.first : null,
            maxCandidates: 40,
          );
          out.addAll(poolTracks);
        }
        break;

      case 'artist':
        final artist = spec.artistSeed?.trim();
        if (artist != null && artist.isNotEmpty) {
          try {
            final searchRes = await repository.unifiedSearch(artist);
            for (final t in searchRes.tracks.take(15)) {
              out.add(CandidateTrack(
                track: t,
                score: t.artistName.toLowerCase().contains(artist.toLowerCase()) ? 1.15 : 0.92,
                reason: 'Because you listened to $artist',
                engineType: RecommendationEngineType.topArtistSeed,
              ));
            }
            if (searchRes.tracks.isNotEmpty) {
              try {
                final related = await repository.resolveRelated(searchRes.tracks.first);
                for (final t in related.take(15)) {
                  out.add(CandidateTrack(
                    track: t,
                    score: 1.05,
                    reason: 'Similar to $artist',
                    engineType: RecommendationEngineType.relatedTracks,
                  ));
                }
              } catch (_) {}
            }
          } catch (_) {}
        }
        break;

      case 'discovery':
        // Expand from varied liked or history tracks via resolveRelated
        final seeds = <Track>[];
        final dayMod = DateTime.now().day;
        if (likedTracks.isNotEmpty) {
          seeds.add(likedTracks[dayMod % likedTracks.length]);
          if (likedTracks.length > 2) {
            seeds.add(likedTracks[(dayMod + likedTracks.length ~/ 2) % likedTracks.length]);
          }
        }
        if (recentHistory.isNotEmpty) {
          final e = recentHistory[dayMod % recentHistory.length];
          seeds.add(Track(
            id: e.trackId,
            title: e.title,
            artistName: e.artistName,
            albumName: e.albumName ?? '',
            durationMs: 0,
            sourceProviderId: e.sourceProviderId,
          ));
        }
        for (final s in seeds.take(2)) {
          try {
            final related = await repository.resolveRelated(s);
            for (final t in related.take(15)) {
              out.add(CandidateTrack(
                track: t,
                score: 1.08,
                reason: 'Discovery from ${s.artistName}',
                engineType: RecommendationEngineType.relatedTracks,
              ));
            }
          } catch (_) {}
        }
        // Plus artist-neighbor & genre-infused discovery queries
        final discoveryQueries = <String>[
          if (tasteProfile.topArtists.isNotEmpty)
            'similar to ${tasteProfile.topArtists.keys.elementAt(dayMod % tasteProfile.topArtists.length)}',
          if (tasteProfile.seedGenres.isNotEmpty)
            'new ${tasteProfile.seedGenres[dayMod % tasteProfile.seedGenres.length]} indie gems',
          if (tasteProfile.topArtists.isEmpty && tasteProfile.seedGenres.isEmpty)
            ...spec.seedQueries.take(2)
          else
            spec.seedQueries.first,
        ];
        await _searchQueriesInto(
          queries: discoveryQueries,
          reasonPrefix: 'Discovery Radar',
          engineType: RecommendationEngineType.tasteSeed,
          baseScore: 0.95,
          out: out,
        );
        break;

      default:
        // Blend user's actual top artists & genres with the vibe query so every mix evolves with their taste
        final queries = <String>[];
        final daySeed = DateTime.now().day;
        final vibeWord = spec.vibe == 'energy'
            ? 'upbeat'
            : (spec.vibe == 'sleep' ? 'calm ambient' : spec.vibe);

        if (tasteProfile.topArtists.isNotEmpty && spec.vibe != 'audiophile') {
          final artists = tasteProfile.topArtists.keys.toList();
          final a = artists[daySeed % artists.length];
          queries.add('$a $vibeWord');
        }
        if (tasteProfile.seedGenres.isNotEmpty && spec.vibe != 'audiophile') {
          final genre = tasteProfile.seedGenres[daySeed % tasteProfile.seedGenres.length];
          queries.add('$genre $vibeWord');
        }
        queries.addAll(spec.seedQueries);

        await _searchQueriesInto(
          queries: queries.toSet().take(3).toList(),
          reasonPrefix: spec.title,
          engineType: spec.vibe == 'focus' || spec.vibe == 'sleep'
              ? RecommendationEngineType.timeOfDay
              : RecommendationEngineType.smartRadio,
          baseScore: 1.0,
          out: out,
        );

        // Only fall back to the generic pool if vibe-specific search returned zero tracks
        if (out.isEmpty) {
          final extra = await candidatePool.retrieveAndFilter(
            tasteProfile: tasteProfile,
            maxCandidates: 25,
          );
          out.addAll(extra.map((c) => c.copyWith(score: c.score * 0.72)));
        }
        break;
    }
  }

  Future<void> _searchQueriesInto({
    required List<String> queries,
    required String reasonPrefix,
    required RecommendationEngineType engineType,
    required double baseScore,
    required List<CandidateTrack> out,
  }) async {
    final results = await Future.wait(
      queries.map((q) async {
        try {
          return await repository.unifiedSearch(q);
        } catch (_) {
          return const SearchResults();
        }
      }),
    );

    for (final res in results) {
      for (int i = 0; i < res.tracks.length && i < 15; i++) {
        final t = res.tracks[i];
        out.add(CandidateTrack(
          track: t,
          score: baseScore - (i * 0.015),
          reason: '$reasonPrefix • ${t.artistName}',
          engineType: engineType,
        ));
      }
    }
  }

  CandidateTrack _applyVibeScore(
    CandidateTrack cand,
    PersonalizedMixSpec spec,
    TasteProfile tasteProfile,
  ) {
    final text = '${cand.track.title} ${cand.track.artistName} ${cand.track.albumName} ${cand.reason}'
        .toLowerCase();
    double delta = 0.0;

    switch (spec.vibe) {
      case 'focus':
        if (_containsAny(text, ['focus', 'ambient', 'instrumental', 'lo-fi', 'lofi', 'piano', 'study', 'chillhop'])) {
          delta += 0.38;
        }
        if (_containsAny(text, ['workout', 'gym', 'party', 'club', 'hype'])) {
          delta -= 0.35;
        }
        break;
      case 'energy':
        if (_containsAny(text, ['energy', 'workout', 'upbeat', 'dance', 'electronic', 'rock', 'gym', 'hype', 'fast', 'power', 'remix'])) {
          delta += 0.38;
        }
        if (_containsAny(text, ['sleep', 'meditation', 'lullaby', 'calm', 'ambient'])) {
          delta -= 0.4;
        }
        break;
      case 'chill':
        if (_containsAny(text, ['chill', 'acoustic', 'unwind', 'night', 'soul', 'mellow', 'midnight', 'sunset', 'warm'])) {
          delta += 0.36;
        }
        if (_containsAny(text, ['workout', 'gym', 'cardio', 'hardcore'])) {
          delta -= 0.35;
        }
        break;
      case 'sleep':
        if (_containsAny(text, ['sleep', 'ambient', 'piano', 'meditation', 'gentle', 'calm', 'hush', 'quiet', 'rain'])) {
          delta += 0.45;
        }
        if (_containsAny(text, ['workout', 'dance', 'gym', 'party', 'hype', 'rock'])) {
          delta -= 0.55;
        }
        break;
      case 'discovery':
        // Reward fresh artists that aren't already overplayed in topArtists
        final isFamiliar = tasteProfile.topArtists.keys
            .any((a) => a.toLowerCase() == cand.track.artistName.toLowerCase());
        delta += isFamiliar ? -0.18 : 0.25;
        break;
      case 'audiophile':
      case 'acoustic':
        if (cand.track.isLossless || cand.track.sourceProviderId == 'local') delta += 0.32;
        if (_containsAny(text, ['acoustic', 'unplugged', 'session', 'jazz', 'orchestral', 'piano', 'live'])) {
          delta += 0.25;
        }
        break;
      case 'neon':
        if (_containsAny(text, ['synth', 'neon', 'electronic', 'midnight', 'cyberpunk', 'outrun', 'retro'])) {
          delta += 0.38;
        }
        break;
      case 'artist':
        final seed = spec.artistSeed?.toLowerCase().trim() ?? '';
        if (seed.isNotEmpty && cand.track.artistName.toLowerCase().contains(seed)) {
          delta += 0.35;
        }
        break;
      default:
        break;
    }

    return cand.copyWith(score: cand.score + delta);
  }

  bool _containsAny(String haystack, List<String> needles) {
    for (final n in needles) {
      if (haystack.contains(n)) return true;
    }
    return false;
  }
}
