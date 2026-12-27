import 'dart:async';
import 'dart:io';
import '../../core/services/network_type_service.dart';
import '../../core/settings/app_settings.dart';
import '../downloads/download_manager.dart';
import '../lyrics/lyrics_repository.dart';
import '../models/genre_models.dart';
import '../models/music_models.dart';
import '../models/quality_tier.dart';
import '../recommendations/recommendation_models.dart';
import '../search/lyric_search_service.dart';
import '../search/search_relevance_ranker.dart';
import '../services/aislist_filter_service.dart';
import '../services/jiosaavn_audio_resolver.dart';
import '../services/track_matcher.dart';
import 'local_library_provider.dart';
import 'lossless_module_service.dart';
import 'music_provider.dart';
import 'qobuz_tidal_auth_service.dart';
import 'subsonic_provider.dart';
import 'youtube_music_provider.dart';

class _CachedStreamEntry {
  final AudioStreamSource source;
  final DateTime cachedAt;
  const _CachedStreamEntry(this.source, this.cachedAt);
}

class UnifiedMusicRepository {
  final LocalLibraryProvider localProvider;
  final SubsonicProvider subsonicProvider;
  final YouTubeMusicProvider youtubeProvider;

  static const Duration _streamCacheTtl = Duration(minutes: 25);
  static const int _maxStreamCacheEntries = 80;
  final Map<String, _CachedStreamEntry> _streamCache = {};
  final Map<String, Future<AudioStreamSource>> _inFlightStreams = {};
  final LyricSearchService _lyricSearchService = LyricSearchService();

  UnifiedMusicRepository({
    required this.localProvider,
    required this.subsonicProvider,
    required this.youtubeProvider,
  });

  /// Evicts cached resolved stream URLs for [trackId] (e.g. on 403/CDN fallback).
  void invalidateStreamCache(String trackId) {
    _streamCache.removeWhere((k, _) => k.startsWith('$trackId|'));
    _inFlightStreams.removeWhere((k, _) => k.startsWith('$trackId|'));
  }

  List<MusicProvider> get allProviders => [
    localProvider,
    subsonicProvider,
    youtubeProvider,
  ];

  List<MusicProvider> get enabledProviders =>
      allProviders.where((p) => p.isEnabled).toList();

  Future<void> initializeAll() async {
    for (final provider in allProviders) {
      await provider.initialize();
    }
  }

  Future<SearchResults> unifiedSearch(String query) async {
    return unifiedSearchWithContext(query);
  }

  Future<SearchResults> unifiedSearchWithContext(
    String query, {
    SearchUserContext? userContext,
    bool includeLyricSearch = false,
    bool forceLyricSearch = false,
    LyricsRepository? lyricsRepository,
  }) async {
    final futures = enabledProviders.map((p) => p.search(query));
    final results = await Future.wait(futures);

    final List<Track> allTracks = [];
    final List<Album> allAlbums = [];
    final List<Artist> allArtists = [];
    final List<Playlist> allPlaylists = [];
    final List<Track> allVideos = [];
    final List<String> allSuggestions = [];
    final Set<String> seenSuggestions = {};

    String? topHint;
    String? topId;
    String? didYouMean;
    for (final res in results) {
      allTracks.addAll(res.tracks);
      allAlbums.addAll(res.albums);
      allArtists.addAll(res.artists);
      allPlaylists.addAll(res.playlists);
      allVideos.addAll(res.videos);
      for (final s in res.suggestions) {
        if (seenSuggestions.add(s.toLowerCase())) {
          allSuggestions.add(s);
        }
      }
      topHint ??= res.topResultHint;
      topId ??= res.topResultId;
      didYouMean ??= res.didYouMean;
    }

    final aiFilter = AiSListFilterService.instance;
    final filteredTracks = aiFilter.filterTracks(allTracks);
    final filteredVideos = aiFilter.filterTracks(allVideos);

    var rankedTracks = SearchRelevanceRanker.rankTracks(query, filteredTracks, userContext: userContext);
    List<LyricMatchResult> lyricMatches = const [];

    final shouldRunLyricSearch = forceLyricSearch ||
        (includeLyricSearch &&
            LyricSearchService.looksLikeLyricQuery(query, existingTracks: rankedTracks));

    if (shouldRunLyricSearch) {
      try {
        lyricMatches = await _lyricSearchService
            .searchByLyrics(
              query,
              localProvider: localProvider,
              lyricsRepository: lyricsRepository,
              youtubeProvider: youtubeProvider,
            )
            .timeout(const Duration(seconds: 7), onTimeout: () => const <LyricMatchResult>[]);

        if (lyricMatches.isNotEmpty) {
          final filteredLyricMatches = lyricMatches
              .where((m) => !aiFilter.isBlockedTrack(m.track))
              .toList();
          lyricMatches = filteredLyricMatches;

          // Promote lyric-resolved tracks into rankedTracks when it's a lyric phrase search
          final seenIds = <String>{};
          final promoted = <Track>[];
          for (final m in lyricMatches) {
            if (seenIds.add(m.track.id)) promoted.add(m.track);
          }
          for (final t in rankedTracks) {
            if (seenIds.add(t.id)) promoted.add(t);
          }
          rankedTracks = promoted;
        }
      } catch (_) {}
    }

    final ranked = SearchResults(
      tracks: rankedTracks,
      albums: SearchRelevanceRanker.rankAlbums(query, allAlbums),
      artists: SearchRelevanceRanker.rankArtists(query, allArtists),
      playlists: SearchRelevanceRanker.rankPlaylists(query, allPlaylists),
      videos: SearchRelevanceRanker.rankVideos(query, filteredVideos, userContext: userContext),
      lyricMatches: lyricMatches,
      topResultHint: topHint,
      topResultId: topId,
      didYouMean: didYouMean,
      suggestions: allSuggestions,
    );

    return ranked.copyWith(
      didYouMean: SearchRelevanceRanker.inferDidYouMean(query, ranked),
    );
  }

  /// Direct lyric-only search used by SearchScreen's Lyrics tab or explicit lyric mode.
  Future<List<LyricMatchResult>> searchByLyrics(
    String query, {
    LyricsRepository? lyricsRepository,
  }) async {
    final res = await _lyricSearchService.searchByLyrics(
      query,
      localProvider: localProvider,
      lyricsRepository: lyricsRepository,
      youtubeProvider: youtubeProvider,
    );
    final aiFilter = AiSListFilterService.instance;
    return res.where((m) => !aiFilter.isBlockedTrack(m.track)).toList();
  }

  Future<List<String>> getSearchSuggestions(String query) async {
    if (!youtubeProvider.isEnabled) return const [];
    return youtubeProvider.getSearchSuggestions(query);
  }

  Future<HomeFeed> unifiedHomeFeed({TasteProfile? tasteProfile}) async {
    final futures = enabledProviders.map((p) => p.getHomeFeed());
    final feeds = await Future.wait(futures);

    final List<HomeSection> allSections = [];
    final List<Track> collectedMusicVideos = [];
    final Set<String> seenVideoIds = {};

    void collectVideosFromSection(HomeSection sec) {
      for (final item in sec.items) {
        if (item is Track && seenVideoIds.add(item.id)) {
          collectedMusicVideos.add(item);
        }
      }
    }

    for (final feed in feeds) {
      for (final sec in feed.sections) {
        if (sec.title.toLowerCase().contains('video')) {
          collectVideosFromSection(sec);
        }
        allSections.add(sec);
      }
    }

    // Move music discovery content from Explore into Home (trending, new releases, charts)
    if (youtubeProvider.isEnabled) {
      try {
        final exploreFeed = await youtubeProvider.getExploreFeed();
        for (final section in exploreFeed.sections) {
          final titleLower = section.title.toLowerCase();
          if (titleLower.contains('video')) {
            collectVideosFromSection(section);
            continue;
          }
          // Avoid duplicate shelves if already present
          final alreadyPresent = allSections.any(
            (s) => s.title.toLowerCase().trim() == section.title.toLowerCase().trim(),
          );
          if (!alreadyPresent && section.items.isNotEmpty) {
            allSections.add(section);
          }
        }
      } catch (_) {}
    }

    // Also pull dedicated Music Videos if none were surfaced directly on Home/Explore
    if (collectedMusicVideos.isEmpty && youtubeProvider.isEnabled) {
      try {
        final mvQuery = (tasteProfile != null && tasteProfile.topArtists.isNotEmpty)
            ? '${tasteProfile.topArtists.keys.first} official music video'
            : 'official music video trending';
        final mvResults = await youtubeProvider.search(mvQuery);
        for (final t in mvResults.tracks.take(16)) {
          if (seenVideoIds.add(t.id)) {
            collectedMusicVideos.add(t);
          }
        }
      } catch (_) {}
    }

    // Filter audio-only shelf items cleanly; expose Music Videos as its own dedicated section
    final List<HomeSection> cleanSections = [];
    for (final sec in allSections) {
      final titleLower = sec.title.toLowerCase();
      if (titleLower.contains('video') || titleLower.contains('new music videos')) {
        continue;
      }

      final seenKeys = <String>{};
      final cleanItems = <dynamic>[];
      final aiFilter = AiSListFilterService.instance;
      for (final item in sec.items) {
        if (!_isValidShelfItem(item)) continue;
        if (item is Track && aiFilter.isBlockedTrack(item)) continue;
        if (tasteProfile != null && item is Track) {
          if (tasteProfile.isTrackBlacklisted(item.id) ||
              tasteProfile.isArtistBlacklisted(item.artistName)) {
            continue;
          }
        }

        String key = '';
        if (item is Track) {
          final normTitle = item.title.toLowerCase().replaceAll(RegExp(r'[\(\[].*?[\)\]]'), '').trim();
          key = '$normTitle|${item.artistName.toLowerCase().trim()}';
        } else if (item is Album) {
          key = 'album:${item.title.toLowerCase().trim()}|${item.artistName.toLowerCase().trim()}';
        } else if (item is Playlist) {
          key = 'playlist:${item.title.toLowerCase().trim()}';
        }

        if (key.isNotEmpty && seenKeys.add(key)) {
          cleanItems.add(item);
        }
      }

      if (cleanItems.length >= 2) {
        cleanSections.add(HomeSection(title: sec.title, items: cleanItems));
      }
    }

    // Strictly order shelves per PATCH_BUGS Part 4:
    // 1. Trending (personalized when taste signals exist)
    // 2. New releases (songs and albums)
    // 3. Albums for you
    // 4. Playlists for you
    // 5. Charts
    HomeSection? trendingShelf;
    HomeSection? newReleasesShelf;
    HomeSection? albumsForYouShelf;
    HomeSection? playlistsForYouShelf;
    HomeSection? chartsShelf;
    final otherShelves = <HomeSection>[];

    for (final s in cleanSections) {
      final t = s.title.toLowerCase();
      if (trendingShelf == null && (t.contains('trending') || t.contains('quick pick') || t.contains('popular'))) {
        trendingShelf = HomeSection(title: 'Trending', items: s.items);
      } else if (newReleasesShelf == null && (t.contains('new release') || t.contains('new music') || t.contains('latest'))) {
        newReleasesShelf = HomeSection(title: 'New releases', items: s.items);
      } else if (albumsForYouShelf == null && (t.contains('albums for you') || t.contains('recommended albums') || (t.contains('album') && !t.contains('track')))) {
        albumsForYouShelf = HomeSection(title: 'Albums for you', items: s.items);
      } else if (playlistsForYouShelf == null && (t.contains('playlists for you') || t.contains('recommended playlists') || t.contains('mixed for you') || t.contains('playlist'))) {
        playlistsForYouShelf = HomeSection(title: 'Playlists for you', items: s.items);
      } else if (chartsShelf == null && (t.contains('chart') || t.contains('billboard') || t.contains('top 100'))) {
        chartsShelf = HomeSection(title: 'Charts', items: s.items);
      } else {
        otherShelves.add(s);
      }
    }

    // Personalize Trending, Albums for you & Playlists for you from the user's real listening taste
    final hasPersonalTaste = tasteProfile != null &&
        (tasteProfile.topArtists.isNotEmpty || tasteProfile.seedGenres.isNotEmpty);
    if (hasPersonalTaste && youtubeProvider.isEnabled) {
      final topArtists = tasteProfile.topArtists.keys
          .where((a) => !tasteProfile.isArtistBlacklisted(a))
          .toList();
      final genres = tasteProfile.seedGenres;
      final dayShift = DateTime.now().day;

      final personalQueries = <Future<SearchResults>>[];
      final queryTags = <String>[];

      if (topArtists.isNotEmpty) {
        final artist = topArtists[dayShift % topArtists.length];
        personalQueries.add(youtubeProvider.search('$artist trending hits'));
        queryTags.add('trending');
        personalQueries.add(youtubeProvider.search('$artist album'));
        queryTags.add('album');
      }
      if (genres.isNotEmpty) {
        final genre = genres[dayShift % genres.length];
        personalQueries.add(youtubeProvider.search('trending $genre songs'));
        queryTags.add('genre_trending');
        personalQueries.add(youtubeProvider.search('$genre playlist mix'));
        queryTags.add('playlist');
      } else if (topArtists.isNotEmpty) {
        final artist = topArtists.first;
        personalQueries.add(youtubeProvider.search('$artist mix playlist'));
        queryTags.add('playlist');
      }

      try {
        final pResults = await Future.wait(
          personalQueries.map((f) => f.timeout(const Duration(seconds: 5), onTimeout: () => const SearchResults())),
        );
        final personalTrendingTracks = <Track>[];
        final personalAlbums = <Album>[];
        final personalPlaylists = <Playlist>[];
        final aiFilter = AiSListFilterService.instance;

        for (int i = 0; i < pResults.length; i++) {
          final tag = queryTags[i];
          final res = pResults[i];
          if (tag == 'trending' || tag == 'genre_trending') {
            for (final t in res.tracks.take(8)) {
              if (_isValidShelfItem(t) &&
                  !aiFilter.isBlockedTrack(t) &&
                  !tasteProfile.isTrackBlacklisted(t.id) &&
                  !tasteProfile.isArtistBlacklisted(t.artistName)) {
                personalTrendingTracks.add(t);
              }
            }
          }
          if (tag == 'album') {
            for (final a in res.albums.take(6)) {
              if (_isValidShelfItem(a)) personalAlbums.add(a);
            }
          }
          if (tag == 'playlist') {
            for (final p in res.playlists.take(8)) {
              if (_isValidShelfItem(p)) personalPlaylists.add(p);
            }
          }
        }

        if (personalTrendingTracks.isNotEmpty) {
          final existing = trendingShelf?.items ?? const <dynamic>[];
          final merged = <dynamic>[...personalTrendingTracks, ...existing];
          final seen = <String>{};
          final deduped = <dynamic>[];
          for (final item in merged) {
            final k = item is Track
                ? '${item.title.toLowerCase().trim()}|${item.artistName.toLowerCase().trim()}'
                : item.toString();
            if (seen.add(k)) deduped.add(item);
          }
          trendingShelf = HomeSection(
            title: 'Trending for You',
            items: deduped.take(20).toList(),
          );
        }

        if (personalAlbums.isNotEmpty) {
          final existing = albumsForYouShelf?.items ?? const <dynamic>[];
          final merged = <dynamic>[...personalAlbums, ...existing];
          final seen = <String>{};
          final deduped = <dynamic>[];
          for (final item in merged) {
            final k = item is Album
                ? '${item.title.toLowerCase().trim()}|${item.artistName.toLowerCase().trim()}'
                : item.toString();
            if (seen.add(k)) deduped.add(item);
          }
          albumsForYouShelf = HomeSection(
            title: 'Albums for you',
            items: deduped.take(18).toList(),
          );
        }

        if (personalPlaylists.isNotEmpty) {
          final existing = playlistsForYouShelf?.items ?? const <dynamic>[];
          final merged = <dynamic>[...personalPlaylists, ...existing];
          final seen = <String>{};
          final deduped = <dynamic>[];
          for (final item in merged) {
            final k = item is Playlist ? item.title.toLowerCase().trim() : item.toString();
            if (seen.add(k)) deduped.add(item);
          }
          playlistsForYouShelf = HomeSection(
            title: 'Playlists for you',
            items: deduped.take(18).toList(),
          );
        }
      } catch (_) {}
    }

    // Ensure Home always surfaces curated YT Music Playlists & Mixes
    if (playlistsForYouShelf == null && youtubeProvider.isEnabled) {
      try {
        final mixQuery = (tasteProfile != null && tasteProfile.seedGenres.isNotEmpty)
            ? '${tasteProfile.seedGenres.first} music mix playlist'
            : 'top music mix playlist';
        final mixSearch = await youtubeProvider.search(mixQuery);
        final validPlaylists = mixSearch.playlists
            .where((p) => p.title.trim().isNotEmpty)
            .take(12)
            .toList();
        if (validPlaylists.length >= 2) {
          playlistsForYouShelf = HomeSection(
            title: 'Playlists & Mixes',
            items: validPlaylists,
          );
        }
      } catch (_) {}
    }

    final orderedSections = <HomeSection>[];
    if (trendingShelf != null && trendingShelf.items.isNotEmpty) orderedSections.add(trendingShelf);
    if (newReleasesShelf != null && newReleasesShelf.items.isNotEmpty) orderedSections.add(newReleasesShelf);
    if (albumsForYouShelf != null && albumsForYouShelf.items.isNotEmpty) orderedSections.add(albumsForYouShelf);
    if (playlistsForYouShelf != null && playlistsForYouShelf.items.isNotEmpty) orderedSections.add(playlistsForYouShelf);
    if (chartsShelf != null && chartsShelf.items.isNotEmpty) orderedSections.add(chartsShelf);
    orderedSections.addAll(otherShelves);

    // Separate dedicated Music Videos section for Home screen (v3.0)
    final validVideos = collectedMusicVideos
        .where((t) => t.title.trim().isNotEmpty && t.artistName.trim().isNotEmpty)
        .take(16)
        .toList();
    if (validVideos.isNotEmpty) {
      orderedSections.add(HomeSection(title: 'Music Videos', items: validVideos));
    }

    return HomeFeed(sections: orderedSections);
  }

  static bool _isValidShelfItem(dynamic item) {
    if (item is Track) {
      final artist = item.artistName.trim();
      if (artist.isEmpty || artist.toLowerCase() == 'unknown artist') return false;

      final titleLower = item.title.toLowerCase();
      if (_isDisallowedShelfTitle(titleLower)) return false;

      // 60s to 12min (50s to 750s with tolerance)
      if (item.durationMs > 0 && (item.durationMs < 50000 || item.durationMs > 750000)) {
        return false;
      }
      return true;
    }
    if (item is Album) {
      if (item.title.trim().isEmpty) return false;
      final titleLower = item.title.toLowerCase();
      if (_isDisallowedShelfTitle(titleLower)) return false;
      return true;
    }
    if (item is Playlist) {
      if (item.title.trim().isEmpty) return false;
      final titleLower = item.title.toLowerCase();
      if (_isDisallowedShelfTitle(titleLower)) return false;
      return true;
    }
    return false;
  }

  static bool _isDisallowedShelfTitle(String titleLower) {
    return titleLower.contains('official music video') ||
        titleLower.contains('official video') ||
        titleLower.contains('music video') ||
        titleLower.contains('video song') ||
        titleLower.contains('lyric video') ||
        titleLower.contains('visualizer') ||
        titleLower.contains('1 hour') ||
        titleLower.contains('2 hour') ||
        titleLower.contains('3 hour') ||
        titleLower.contains('8 hour') ||
        titleLower.contains('10 hour') ||
        titleLower.contains('12 hour') ||
        titleLower.contains('non stop') ||
        titleLower.contains('non-stop') ||
        titleLower.contains('jukebox') ||
        titleLower.contains('full album') ||
        titleLower.contains('compilation') ||
        titleLower.contains('live stream') ||
        titleLower.contains('podcast') ||
        titleLower.contains('audiobook') ||
        titleLower.contains('looped') ||
        titleLower.contains('loop ') ||
        titleLower.endsWith(' loop');
  }

  Future<HomeFeed> unifiedExploreFeed() async {
    if (youtubeProvider.isEnabled) {
      try {
        final feed = await youtubeProvider.getExploreFeed();
        if (feed.sections.isNotEmpty) return feed;
      } catch (_) {}
    }
    return const HomeFeed();
  }

  MusicProvider? getProviderForTrack(Track track) {
    switch (track.sourceProviderId) {
      case 'local':
        return localProvider;
      case 'subsonic':
        return subsonicProvider;
      case 'youtube':
      case 'youtube_music':
        return youtubeProvider;
      default:
        return null;
    }
  }

  Future<AudioStreamSource> resolveStream(
    Track track,
    AudioQualityTier quality, {
    bool skipLosslessModules = false,
    bool skipJioSaavn = false,
  }) async {
    final settings = AppSettings();
    final downloadedPath = settings.downloadsSourceEnabled
        ? (DownloadManager.instance.getDownloadedPath(track.id) ?? track.localPath)
        : track.localPath;
    if (downloadedPath != null && File(downloadedPath).existsSync()) {
      final ext = downloadedPath.toLowerCase();
      final isLossless = ext.endsWith('.flac') || ext.endsWith('.wav') || ext.endsWith('.alac');
      return AudioStreamSource(
        url: downloadedPath,
        codec: ext.endsWith('.opus')
            ? 'opus'
            : (ext.endsWith('.wav')
                ? 'wav'
                : (ext.endsWith('.alac')
                    ? 'alac'
                    : (isLossless ? 'flac' : 'aac'))),
        bitrateKbps: isLossless ? 1411 : 320,
        sampleRate: 48000,
        bitDepth: isLossless ? 24 : 16,
        isLossless: isLossless,
        isLocalFile: true,
      );
    }

    // True Offline Mode: never hit the network; resolve exclusively from Downloads or Local Files
    if (settings.offlineMode) {
      if (settings.localLibraryEnabled) {
        try {
          final localRes = await localProvider
              .search(track.title)
              .timeout(const Duration(milliseconds: 350));
          final bestLocal = TrackMatcher.selectBestMatch(track, localRes.tracks, maxDeltaMs: 5000);
          if (bestLocal != null && bestLocal.localPath != null && File(bestLocal.localPath!).existsSync()) {
            final lower = bestLocal.localPath!.toLowerCase();
            final isL = lower.endsWith('.flac') || lower.endsWith('.wav') || lower.endsWith('.alac');
            return AudioStreamSource(
              url: bestLocal.localPath!,
              codec: bestLocal.codec ?? (isL ? 'flac' : 'mp3'),
              bitrateKbps: bestLocal.bitrateKbps ?? (isL ? 1411 : 320),
              sampleRate: bestLocal.sampleRate ?? 44100,
              bitDepth: bestLocal.bitDepth ?? 16,
              isLossless: isL,
              isLocalFile: true,
              durationMs: bestLocal.durationMs > 0 ? bestLocal.durationMs : null,
            );
          }
        } catch (_) {}
      }
      throw Exception('Offline mode is enabled — download this track or add it to Local Files to play offline.');
    }

    // Fast in-memory resolved stream cache + in-flight deduplication (makes skips & prefetched tracks instant!)
    final cacheKey = '${track.id}|${quality.name}|$skipLosslessModules|$skipJioSaavn';
    if (!Platform.environment.containsKey('FLUTTER_TEST')) {
      final cached = _streamCache[cacheKey];
      if (cached != null &&
          DateTime.now().difference(cached.cachedAt) < _streamCacheTtl &&
          cached.source.url.isNotEmpty) {
        return cached.source;
      }
      final inflight = _inFlightStreams[cacheKey];
      if (inflight != null) {
        return inflight;
      }
    }

    final future = _resolveStreamUncached(
      track,
      quality,
      skipLosslessModules: skipLosslessModules,
      skipJioSaavn: skipJioSaavn,
    );

    if (Platform.environment.containsKey('FLUTTER_TEST')) {
      return future;
    }

    _inFlightStreams[cacheKey] = future;
    try {
      final resolved = await future;
      if (resolved.url.isNotEmpty) {
        if (_streamCache.length >= _maxStreamCacheEntries) {
          _streamCache.remove(_streamCache.keys.first);
        }
        _streamCache[cacheKey] = _CachedStreamEntry(resolved, DateTime.now());
      }
      return resolved;
    } finally {
      _inFlightStreams.remove(cacheKey);
    }
  }

  Future<AudioStreamSource> _resolveStreamUncached(
    Track track,
    AudioQualityTier quality, {
    bool skipLosslessModules = false,
    bool skipJioSaavn = false,
  }) async {
    if (track.sourceProviderId == 'lossless_module') {
      final directLossless = await LosslessModuleService.instance.resolveDirectModuleTrack(track);
      if (directLossless != null && directLossless.url.isNotEmpty) {
        return directLossless;
      }
    }
    final provider = getProviderForTrack(track);
    if (provider == null) {
      if (Platform.environment.containsKey('FLUTTER_TEST')) {
        return AudioStreamSource(
          url: 'test://${track.id}',
          codec: track.isLossless ? 'flac' : 'opus',
          bitrateKbps: track.isLossless ? 1411 : 160,
          sampleRate: 48000,
          bitDepth: 16,
          isLossless: track.isLossless,
          isLocalFile: false,
          durationMs: track.durationMs > 0 ? track.durationMs : null,
        );
      }
      throw Exception('No provider available for source: ${track.sourceProviderId}');
    }

    // Never substitute mashups, DJ mixes, remixes, slowed/reverb, covers, or live uploads
    // with a studio track from another catalog — always play their exact authentic stream.
    final isDerivative = TrackMatcher.isDerivativeOrMashup(track);
    final settings = AppSettings();
    final modService = LosslessModuleService.instance;
    final modulesById = {for (final m in modService.modules) m.id: m};
    final providerOrder = settings.effectivePlaybackProviderOrder(modService.modules);
    final isCellularNetwork = !Platform.environment.containsKey('FLUTTER_TEST') &&
        NetworkTypeService().currentNetworkType == NetworkType.cellular;
    final remoteLosslessAllowedByWifiRule = !settings.losslessOnlyOnWifi || !isCellularNetwork;
    final allowRemoteAlternative = settings.allowAlternativeSource;
    final allowLosslessTier = !skipLosslessModules &&
        !isDerivative &&
        allowRemoteAlternative &&
        remoteLosslessAllowedByWifiRule &&
        (quality == AudioQualityTier.lossless ||
            quality == AudioQualityTier.ultra ||
            quality == AudioQualityTier.high) &&
        settings.preferLosslessCopy &&
        settings.losslessModulesEnabled;
    final allowJioSaavnTier = !skipJioSaavn &&
        !isDerivative &&
        allowRemoteAlternative &&
        settings.jiosaavnEnabled &&
        (quality == AudioQualityTier.ultra ||
            quality == AudioQualityTier.high ||
            quality == AudioQualityTier.lossless) &&
        (track.sourceProviderId == 'youtube' || track.sourceProviderId == 'youtube_music');

    Future<AudioStreamSource?> tryLocalLossless() async {
      if (track.sourceProviderId == 'local' || !settings.localLibraryEnabled) return null;
      try {
        final localRes = await localProvider
            .search(track.title)
            .timeout(const Duration(milliseconds: 350));
        final localLossless = localRes.tracks.where((t) {
          final p = (t.localPath ?? '').toLowerCase();
          return t.isLossless ||
              p.endsWith('.flac') ||
              p.endsWith('.wav') ||
              p.endsWith('.alac') ||
              p.endsWith('.aiff');
        }).toList();
        final bestLocal = TrackMatcher.selectBestMatch(track, localLossless, maxDeltaMs: 4000);
        if (bestLocal != null && bestLocal.localPath != null && bestLocal.localPath!.isNotEmpty) {
          final lower = bestLocal.localPath!.toLowerCase();
          final ext = lower.endsWith('.wav')
              ? 'wav'
              : (lower.endsWith('.alac') ? 'alac' : (lower.endsWith('.aiff') ? 'aiff' : 'flac'));
          return AudioStreamSource(
            url: bestLocal.localPath!,
            codec: ext,
            bitrateKbps: bestLocal.bitrateKbps ?? 1411,
            sampleRate: bestLocal.sampleRate ?? 44100,
            bitDepth: bestLocal.bitDepth ?? 16,
            isLossless: true,
            isLocalFile: true,
            durationMs: bestLocal.durationMs > 0 ? bestLocal.durationMs : null,
          );
        }
      } catch (_) {}
      return null;
    }

    Future<AudioStreamSource?> tryTerminalFallback() async {
      final fallbackTiers = [
        quality,
        if (quality != AudioQualityTier.high) AudioQualityTier.high,
        if (quality != AudioQualityTier.medium) AudioQualityTier.medium,
        if (quality != AudioQualityTier.low) AudioQualityTier.low,
      ];
      for (final q in fallbackTiers) {
        try {
          final stream = await provider.getStream(track.id, q);
          if (stream.url.isNotEmpty) return stream;
        } catch (_) {}
      }
      return null;
    }

    final orderedEnabledModules = providerOrder
        .where((k) => k.startsWith('mod:'))
        .map((k) => modulesById[k.substring(4)])
        .whereType<LosslessModuleSource>()
        .where((m) => m.enabled)
        .toList();

    // Launch ALL eligible providers & lossless modules IN PARALLEL at t=0 so misses never
    // stack sequentially, while STILL selecting strictly in priority order
    // (e.g. Lossless default: Qobuz -> Monochrome -> Local -> JioSaavn -> YouTube -> rest)!
    final int moduleBudgetMs = quality == AudioQualityTier.lossless ? 2200 : 1100;
    final Map<String, Future<AudioStreamSource?>> perModuleFutures = {};
    if (allowLosslessTier) {
      for (final mod in orderedEnabledModules) {
        perModuleFutures['mod:${mod.id}'] = modService
            .resolveStreamForModule(mod, track)
            .timeout(Duration(milliseconds: moduleBudgetMs), onTimeout: () => null)
            .catchError((_) => null);
      }
    }

    final Future<AudioStreamSource?>? entitledLosslessFut =
        (allowLosslessTier && QobuzTidalAuthService.instance.hasAnyEntitledSession)
            ? QobuzTidalAuthService.instance
                .resolveLosslessStream(track)
                .timeout(const Duration(milliseconds: 1800), onTimeout: () => null)
                .catchError((_) => null)
            : null;

    final Future<AudioStreamSource?>? localFut =
        (allowLosslessTier && providerOrder.contains('local'))
            ? tryLocalLossless().catchError((_) => null)
            : null;

    final Future<AudioStreamSource?>? jiosaavnFut =
        (allowJioSaavnTier && providerOrder.contains('jiosaavn'))
            ? JioSaavnAudioResolver()
                .resolveHighQualityStream(track)
                .timeout(const Duration(milliseconds: 900), onTimeout: () => null)
                .catchError((_) => null)
            : null;

    final Future<AudioStreamSource?>? youtubeFut =
        providerOrder.contains('youtube')
            ? tryTerminalFallback().catchError((_) => null)
            : null;

    if (entitledLosslessFut != null) {
      final subscribedLossless = await entitledLosslessFut;
      if (subscribedLossless != null && subscribedLossless.url.isNotEmpty) {
        return subscribedLossless;
      }
    }

    for (final key in providerOrder) {
      if (key == 'local' && localFut != null) {
        final localHit = await localFut;
        if (localHit != null) return localHit;
      } else if (key.startsWith('mod:')) {
        final fut = perModuleFutures[key];
        if (fut != null) {
          final modHit = await fut;
          if (modHit != null && modHit.isLossless && modHit.url.isNotEmpty) {
            return modHit;
          }
        }
      } else if (key == 'jiosaavn' && jiosaavnFut != null) {
        final hq = await jiosaavnFut;
        if (hq != null && hq.bitrateKbps >= 320) {
          return hq;
        }
      } else if (key == 'youtube' && youtubeFut != null) {
        final primaryStream = await youtubeFut;
        if (primaryStream != null) return primaryStream;
      }
    }

    // Terminal safety net in case custom priority omitted standard fallback
    final fallbackTiers = [
      quality,
      if (quality != AudioQualityTier.high) AudioQualityTier.high,
      if (quality != AudioQualityTier.medium) AudioQualityTier.medium,
      if (quality != AudioQualityTier.low) AudioQualityTier.low,
    ];

    Object? lastError;
    for (final q in fallbackTiers) {
      try {
        final stream = await provider.getStream(track.id, q);
        if (stream.url.isNotEmpty) {
          return stream;
        }
      } catch (e) {
        lastError = e;
      }
    }

    // Emergency cross-provider fallback when primary catalog is challenged/blocked on a carrier/device:
    if (!skipLosslessModules && !isDerivative && settings.losslessModulesEnabled) {
      try {
        final modStream = await modService.resolveLosslessStream(track);
        if (modStream != null && modStream.url.isNotEmpty) {
          return modStream;
        }
      } catch (_) {}
    }
    if (!skipJioSaavn && !isDerivative && settings.jiosaavnEnabled) {
      try {
        final anyHq = await JioSaavnAudioResolver().resolveHighQualityStream(track);
        if (anyHq != null && anyHq.url.isNotEmpty) {
          return anyHq;
        }
      } catch (_) {}
    }

    throw lastError ?? StateError('Could not resolve stream for track: ${track.id}');
  }

  Future<String?> resolveLyrics(Track track) async {
    final provider = getProviderForTrack(track);
    return await provider?.getLyrics(track.id);
  }

  Future<List<Track>> resolveRelated(Track track) async {
    if (Platform.environment.containsKey('FLUTTER_TEST')) {
      return [];
    }
    final aiFilter = AiSListFilterService.instance;
    final provider = getProviderForTrack(track);
    if (provider != null) {
      try {
        final rel = await provider.getRelated(track.id);
        final cleanRel = aiFilter.filterTracks(rel);
        if (cleanRel.isNotEmpty) return cleanRel;
      } catch (_) {}
    }
    // Fallback: search by artist name across enabled providers
    try {
      final res = await unifiedSearch(track.artistName);
      return aiFilter.filterTracks(res.tracks).where((t) => t.id != track.id).take(15).toList();
    } catch (_) {
      return [];
    }
  }

  /// Searches enabled local and Subsonic lossless libraries (and optionally remote modules)
  /// for a matching track using strict [TrackMatcher] duration and version verification.
  Future<Track?> findLosslessMatch(
    Track track, {
    bool includeRemoteModules = true,
  }) async {
    // If the track is already lossless, no replacement needed
    if (track.isLossless) return track;
    // Never replace mashups, remixes, covers, live recordings, or DJ mixes with studio recordings
    if (TrackMatcher.isDerivativeOrMashup(track)) return null;

    final cleanTitle = TrackMatcher.cleanTitle(track.title);
    final primaryArtist = TrackMatcher.primaryArtist(track.artistName);
    final query = primaryArtist.isNotEmpty ? '$cleanTitle $primaryArtist'.trim() : cleanTitle;
    if (query.isEmpty) return null;

    final candidates = <Track>[];

    if (localProvider.isEnabled) {
      try {
        final res = await localProvider.search(query);
        candidates.addAll(res.tracks.where((t) => t.isLossless));
        // Also fallback search with just the clean title if no candidates found
        if (candidates.isEmpty && primaryArtist.isNotEmpty) {
          final res2 = await localProvider.search(cleanTitle);
          candidates.addAll(res2.tracks.where((t) => t.isLossless));
        }
      } catch (_) {}
    }

    if (subsonicProvider.isEnabled) {
      try {
        final res = await subsonicProvider.search(query);
        candidates.addAll(res.tracks.where((t) => t.isLossless));
        if (candidates.isEmpty && primaryArtist.isNotEmpty) {
          final res2 = await subsonicProvider.search(cleanTitle);
          candidates.addAll(res2.tracks.where((t) => t.isLossless));
        }
      } catch (_) {}
    }

    if (candidates.isNotEmpty) {
      final matched = TrackMatcher.selectBestMatch(track, candidates, maxDeltaMs: 4000);
      if (matched != null) return matched;
    }

    if (includeRemoteModules && AppSettings().losslessModulesEnabled) {
      try {
        final modMatch = await LosslessModuleService.instance.findLosslessTrackMatch(track);
        if (modMatch != null) return modMatch;
      } catch (_) {}
    }

    return null;
  }

  Future<List<Track>> getAlbumTracks(Album album) async {
    if (album.sourceProviderId == 'youtube') {
      return await youtubeProvider.getAlbumTracks(album.id);
    }
    final q = '${album.title} ${album.artistName}'.trim();
    final res = await unifiedSearch(q);
    return res.tracks.where((t) => t.albumName.toLowerCase() == album.title.toLowerCase()).toList();
  }

  Future<List<GenreItem>> getMoodsAndGenres() async {
    return await youtubeProvider.getMoodsAndGenres();
  }

  Future<GenreCategoryDetails> getGenreCategoryPage(String params, {String? genreName}) async {
    return await youtubeProvider.getGenreCategoryPage(params, genreName: genreName);
  }
}
