import 'dart:math';
import 'package:flutter/foundation.dart';
import '../../core/database/app_database.dart';
import '../../core/services/gemini_service.dart';
import '../../core/settings/app_settings.dart';
import '../models/music_models.dart';
import '../providers/unified_music_repository.dart';
import '../../presentation/controllers/player_controller.dart';

enum DjVibe {
  favorites('Personal Favorites', 'High-rotation tracks based on your listening history'),
  energetic('High Energy', 'Upbeat tempos to get your pulse moving'),
  chill('Relaxing Chill', 'Mellow vibes, smooth acoustics, and downtempo rhythms'),
  focus('Deep Focus', 'Instrumental lo-fi and ambient soundscapes without vocal distractions'),
  nostalgia('Nostalgia Trip', 'Classic throwbacks, retro synth, and timeless tracks'),
  discover('Fresh Discovery', 'Brand new tracks tailored to your style that you haven\'t heard yet'),
  custom('Custom Vibe', 'Personalized mix based on your natural language instruction');

  final String label;
  final String description;
  const DjVibe(this.label, this.description);
}

class DjCommentary {
  final String speechText;
  final String visualCue;
  final DjVibe vibe;
  final DateTime timestamp;

  const DjCommentary({
    required this.speechText,
    required this.visualCue,
    required this.vibe,
    required this.timestamp,
  });
}

enum DjPromptKind {
  specificSong,
  songAndAlbum,
  songAndArtist,
  songAndSimilar,
  album,
  artist,
  vibe,
}

/// Structured natural-language intent parsed from a user's AI DJ prompt.
class DjPromptIntent {
  final DjPromptKind kind;
  final String seedQuery;
  final String? secondaryQuery;
  final String originalPrompt;

  const DjPromptIntent({
    required this.kind,
    required this.seedQuery,
    this.secondaryQuery,
    required this.originalPrompt,
  });

  bool get isSpecificPlayRequest => kind != DjPromptKind.vibe;

  static final RegExp _leadingPlayPrefix = RegExp(
    r'^(?:hey\s+dj[,\s]+|dj[,\s]+)?(?:can\s+you\s+|could\s+you\s+|please\s+|pls\s+)?(?:play|put\s+on|queue|spin|start|listen\s+to)\s+',
    caseSensitive: false,
  );

  static final RegExp _trailingFillers = RegExp(
    r'\s+(?:right\s+now|please|pls|now|for\s+me)$',
    caseSensitive: false,
  );

  // Matches compound follow-ups requesting more songs from the seed song's album:
  // e.g. "kun faya kun and more from its album", "kun faya kun + rest of the album",
  // "kun faya kun then other songs from that album", "kun faya kun from its album"
  static final RegExp _songAndAlbumSuffix = RegExp(
    r'\s*(?:,?\s*(?:and|&|\+|then|followed\s+by|plus|with)\s+(?:(?:play|queue|spin)\s+)?(?:(?:more|other|the\s+rest\s+of|rest\s+of|all|some)\s+)?(?:(?:songs|tracks|music)\s+)?(?:from|of|in|on)\s+(?:its|the|that|this|same)\s+album|(?:and|&|\+|then|with)\s+(?:its|the|that|this)\s+(?:full\s+)?album|(?:and|&|\+)\s+more\s+from\s+(?:the\s+)?same\s+album)\s*$',
    caseSensitive: false,
  );

  // Matches compound follow-ups requesting more songs by the same artist (or a named artist)
  static final RegExp _songAndArtistSuffix = RegExp(
    r'\s*(?:,?\s*(?:and|&|\+|then|followed\s+by|plus|with)\s+(?:(?:play|queue|spin)\s+)?(?:(?:more|other|some)\s+)?(?:(?:songs|tracks|music)\s+)?(?:by|from)\s+(?:(?:the\s+|this\s+|that\s+)?(?:same\s+)?artist|them|him|her|(.+)))\s*$',
    caseSensitive: false,
  );

  // Matches compound follow-ups requesting similar songs / radio / vibe
  static final RegExp _songAndSimilarSuffix = RegExp(
    r'\s*(?:,?\s*(?:and|&|\+|then|followed\s+by|plus|with)\s+(?:(?:more|other|similar)\s+)?(?:songs|tracks|music|stuff|vibes?)?\s*(?:like\s+(?:it|this|that|this\s+one)|similar(?:\s+(?:songs|tracks|ones|music))?)|\s+radio)\s*$',
    caseSensitive: false,
  );

  // Matches direct album requests: "play the album rockstar", "play rockstar album"
  static final RegExp _directAlbumPrefix = RegExp(
    r'^(?:the\s+)?album\s+(.+)$',
    caseSensitive: false,
  );
  static final RegExp _directAlbumSuffix = RegExp(
    r'^(.+?)\s+(?:full\s+)?album$',
    caseSensitive: false,
  );

  // Matches direct artist catalog requests: "songs by a.r. rahman", "music from the weeknd"
  static final RegExp _directArtistPrefix = RegExp(
    r'^(?:(?:some|more|best|top)\s+)?(?:songs|tracks|music|hits)\s+(?:by|from|of)\s+(.+)$',
    caseSensitive: false,
  );

  static String _stripQuotesAndFillers(String input) {
    var out = input.trim();
    out = out.replaceAll(RegExp(r'''^["']+|["']+$'''), '').trim();
    while (_trailingFillers.hasMatch(out)) {
      out = out.replaceFirst(_trailingFillers, '').trim();
    }
    return out;
  }

  static DjPromptIntent parse(String rawPrompt) {
    final trimmed = rawPrompt.trim();
    if (trimmed.isEmpty) {
      return DjPromptIntent(
        kind: DjPromptKind.vibe,
        seedQuery: '',
        originalPrompt: rawPrompt,
      );
    }

    final hasPlayPrefix = _leadingPlayPrefix.hasMatch(trimmed);
    var body = hasPlayPrefix
        ? trimmed.replaceFirst(_leadingPlayPrefix, '').trim()
        : trimmed;
    body = _stripQuotesAndFillers(body);

    // 1. Compound "song + more from its album" (works even without leading "play")
    final albumCompound = _songAndAlbumSuffix.firstMatch(body);
    if (albumCompound != null) {
      final seed = _stripQuotesAndFillers(body.substring(0, albumCompound.start));
      if (seed.isNotEmpty) {
        return DjPromptIntent(
          kind: DjPromptKind.songAndAlbum,
          seedQuery: seed,
          originalPrompt: rawPrompt,
        );
      }
    }

    // 2. Compound "song + more by same/named artist"
    final artistCompound = _songAndArtistSuffix.firstMatch(body);
    if (artistCompound != null) {
      final seed = _stripQuotesAndFillers(body.substring(0, artistCompound.start));
      final namedArtist = artistCompound.groupCount >= 1
          ? artistCompound.group(1)?.trim()
          : null;
      if (seed.isNotEmpty) {
        return DjPromptIntent(
          kind: DjPromptKind.songAndArtist,
          seedQuery: seed,
          secondaryQuery: (namedArtist != null && namedArtist.isNotEmpty)
              ? namedArtist
              : null,
          originalPrompt: rawPrompt,
        );
      }
    }

    // 3. Compound "song + similar / radio"
    final similarCompound = _songAndSimilarSuffix.firstMatch(body);
    if (similarCompound != null) {
      final seed = _stripQuotesAndFillers(body.substring(0, similarCompound.start));
      if (seed.isNotEmpty) {
        return DjPromptIntent(
          kind: DjPromptKind.songAndSimilar,
          seedQuery: seed,
          originalPrompt: rawPrompt,
        );
      }
    }

    // 4. Direct album request ("play the album rockstar" / "play rockstar album")
    final albumPre = _directAlbumPrefix.firstMatch(body);
    if (albumPre != null) {
      final albumQuery = _stripQuotesAndFillers(albumPre.group(1)!);
      if (albumQuery.isNotEmpty) {
        return DjPromptIntent(
          kind: DjPromptKind.album,
          seedQuery: albumQuery,
          originalPrompt: rawPrompt,
        );
      }
    }
    if (hasPlayPrefix) {
      final albumPost = _directAlbumSuffix.firstMatch(body);
      if (albumPost != null) {
        final albumQuery = _stripQuotesAndFillers(albumPost.group(1)!);
        if (albumQuery.isNotEmpty) {
          return DjPromptIntent(
            kind: DjPromptKind.album,
            seedQuery: albumQuery,
            originalPrompt: rawPrompt,
          );
        }
      }
    }

    // 5. Direct artist request ("play songs by a.r. rahman")
    final artistPre = _directArtistPrefix.firstMatch(body);
    if (artistPre != null) {
      final artistQuery = _stripQuotesAndFillers(artistPre.group(1)!);
      if (artistQuery.isNotEmpty) {
        return DjPromptIntent(
          kind: DjPromptKind.artist,
          seedQuery: artistQuery,
          originalPrompt: rawPrompt,
        );
      }
    }

    // 6. Specific song request ("play kun faya kun", "kun faya kun by a.r. rahman")
    final lower = trimmed.toLowerCase();
    final isSpecific = hasPlayPrefix ||
        (lower.contains(' by ') &&
            !lower.contains('songs by') &&
            !lower.contains('music by') &&
            !lower.contains('tracks by'));
    if (isSpecific && body.isNotEmpty) {
      return DjPromptIntent(
        kind: DjPromptKind.specificSong,
        seedQuery: body,
        originalPrompt: rawPrompt,
      );
    }

    return DjPromptIntent(
      kind: DjPromptKind.vibe,
      seedQuery: body.isNotEmpty ? body : trimmed,
      originalPrompt: rawPrompt,
    );
  }
}

class AiDjService extends ChangeNotifier {
  final PlayerController controller;
  final UnifiedMusicRepository repository;
  final AppDatabase database;

  DjVibe _currentVibe = DjVibe.favorites;
  String _customPrompt = '';
  DjCommentary? _currentCommentary;
  bool _isSessionActive = false;
  bool _isLoading = false;

  final List<Track> _sessionTracks = [];

  AiDjService({
    required this.controller,
    required this.repository,
    required this.database,
  });

  DjVibe get currentVibe => _currentVibe;
  String get customPrompt => _customPrompt;
  DjCommentary? get currentCommentary => _currentCommentary;
  bool get isSessionActive => _isSessionActive;
  bool get isLoading => _isLoading;
  List<Track> get sessionTracks => List.unmodifiable(_sessionTracks);
  List<Track> get queue => _sessionTracks;

  Track? popNextTrack() {
    if (_sessionTracks.isEmpty) return null;
    final next = _sessionTracks.removeAt(0);
    notifyListeners();
    return next;
  }

  void insertNext(Track track) {
    _sessionTracks.insert(0, track);
    notifyListeners();
  }

  @visibleForTesting
  static DjPromptIntent parsePromptIntent(String prompt) =>
      DjPromptIntent.parse(prompt);

  /// Normalizes strings for resilient fuzzy title/album/artist matching.
  static String _norm(String s) {
    return s
        .toLowerCase()
        .replaceAll(RegExp(r'\([^)]*\)|\[[^\]]*\]'), ' ')
        .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  /// Picks the best matching track for [seedQuery], strongly preferring exact/official
  /// title matches over covers, mashups, karaoke, slowed/reverb, or unrelated hits.
  @visibleForTesting
  static Track pickBestTrackMatch(List<Track> candidates, String seedQuery) {
    if (candidates.length <= 1) return candidates.first;
    final qLower = seedQuery.toLowerCase().trim();
    // Split optional "<song> by <artist>"
    String titlePart = qLower;
    String artistHint = '';
    final byIdx = qLower.indexOf(' by ');
    if (byIdx > 0) {
      titlePart = qLower.substring(0, byIdx).trim();
      artistHint = qLower.substring(byIdx + 4).trim();
    }
    final normTitleQuery = _norm(titlePart);
    final queryWords =
        normTitleQuery.split(' ').where((w) => w.length >= 2).toList();
    final wantsRemix = qLower.contains('remix') ||
        qLower.contains('slowed') ||
        qLower.contains('reverb') ||
        qLower.contains('lofi') ||
        qLower.contains('lo-fi') ||
        qLower.contains('mashup') ||
        qLower.contains('karaoke') ||
        qLower.contains('cover') ||
        qLower.contains('8d') ||
        qLower.contains('instrumental');

    double bestScore = -1e9;
    Track best = candidates.first;

    for (int i = 0; i < candidates.length; i++) {
      final t = candidates[i];
      final rawTitle = t.title.toLowerCase();
      final normTitle = _norm(t.title);
      final normArtist = _norm(t.artistName);
      double score = (candidates.length - i) * 1.5; // slight search-rank prior

      if (normTitle == normTitleQuery && normTitleQuery.isNotEmpty) {
        score += 120;
      } else if (normTitle.startsWith(normTitleQuery) && normTitleQuery.isNotEmpty) {
        score += 85;
      } else if (normTitle.contains(normTitleQuery) && normTitleQuery.isNotEmpty) {
        score += 65;
      } else if (queryWords.isNotEmpty) {
        int matched = 0;
        for (final w in queryWords) {
          if (normTitle.contains(w)) matched++;
        }
        score += (matched / queryWords.length) * 55;
      }

      if (artistHint.isNotEmpty) {
        final normHint = _norm(artistHint);
        if (normArtist.contains(normHint) || normHint.contains(normArtist)) {
          score += 50;
        }
      }

      if (t.isTopResultCard) score += 20;
      if (t.isVerifiedArtist) score += 12;
      if (t.albumName.trim().isNotEmpty &&
          t.albumName.toLowerCase() != 'single' &&
          t.albumName.toLowerCase() != 'youtube music') {
        score += 8;
      }

      if (!wantsRemix) {
        for (final bad in const [
          'slowed',
          'reverb',
          'mashup',
          'karaoke',
          '8d',
          'lofi',
          'lo-fi',
          'cover',
          'remix',
          'ringtone',
          'status',
          'sped up',
          'nightcore',
        ]) {
          if (rawTitle.contains(bad)) score -= 45;
        }
      }

      if (score > bestScore) {
        bestScore = score;
        best = t;
      }
    }
    return best;
  }

  /// Deduplicates tracks by both ID and normalized title so the same song never repeats.
  List<Track> _dedupeTracks(Iterable<Track> items, {int limit = 25}) {
    final seenIds = <String>{};
    final seenTitles = <String>{};
    final out = <Track>[];
    for (final t in items) {
      if (t.id.isEmpty) continue;
      final key = '${_norm(t.title)}|${_norm(t.artistName)}';
      if (seenIds.add(t.id) && seenTitles.add(key)) {
        out.add(t);
        if (out.length >= limit) break;
      }
    }
    return out;
  }

  /// Resolves tracks from [seedTrack]'s album using catalog album lookup + fallback search.
  Future<({String? albumTitle, List<Track> tracks})> _resolveAlbumTracksForSeed(
    Track seedTrack,
    SearchResults seedSearchRes,
  ) async {
    final albumName = seedTrack.albumName.trim();
    final hasRealAlbumName = albumName.isNotEmpty &&
        albumName.toLowerCase() != 'single' &&
        albumName.toLowerCase() != 'youtube music' &&
        albumName.toLowerCase() != 'unknown album';

    Album? matchedAlbum;

    // 1. Check albums already returned in the initial seed search
    if (seedSearchRes.albums.isNotEmpty && hasRealAlbumName) {
      final normTarget = _norm(albumName);
      for (final a in seedSearchRes.albums) {
        final na = _norm(a.title);
        if (na == normTarget || na.contains(normTarget) || normTarget.contains(na)) {
          matchedAlbum = a;
          break;
        }
      }
    }

    // 2. Search specifically for the album by name + artist (or song + artist + album)
    SearchResults? albumSearchRes;
    if (matchedAlbum == null) {
      final primaryArtist = seedTrack.artistName.split(RegExp(r'[,&•]')).first.trim();
      final query = hasRealAlbumName
          ? '$albumName $primaryArtist'.trim()
          : '${seedTrack.title} $primaryArtist album'.trim();
      albumSearchRes = await repository.unifiedSearch(query);

      if (albumSearchRes.albums.isNotEmpty) {
        if (hasRealAlbumName) {
          final normTarget = _norm(albumName);
          for (final a in albumSearchRes.albums) {
            final na = _norm(a.title);
            if (na == normTarget || na.contains(normTarget) || normTarget.contains(na)) {
              matchedAlbum = a;
              break;
            }
          }
        }
        matchedAlbum ??= albumSearchRes.albums.first;
      }
    }

    // 3. Fetch full album tracklist if we found an album
    if (matchedAlbum != null) {
      try {
        final albumTracks = await repository.getAlbumTracks(matchedAlbum);
        if (albumTracks.isNotEmpty) {
          return (albumTitle: matchedAlbum.title, tracks: albumTracks);
        }
      } catch (e) {
        debugPrint('[AiDjService] getAlbumTracks fallback for "${matchedAlbum.title}": $e');
      }
    }

    // 4. Fallback: pick tracks from album search that share the exact album name
    if (albumSearchRes != null && hasRealAlbumName) {
      final normTarget = _norm(albumName);
      final sameAlbumTracks = albumSearchRes.tracks.where((t) {
        final nt = _norm(t.albumName);
        return nt.isNotEmpty && (nt == normTarget || nt.contains(normTarget));
      }).toList();
      if (sameAlbumTracks.isNotEmpty) {
        return (albumTitle: albumName, tracks: sameAlbumTracks);
      }
    }

    return (albumTitle: hasRealAlbumName ? albumName : null, tracks: const <Track>[]);
  }

  /// Resolves tracks and dynamic DJ commentary for any vibe or natural-language prompt.
  Future<List<Track>> _resolveSessionTracks({
    required DjVibe vibe,
    required String customPrompt,
  }) async {
    if (vibe != DjVibe.custom || customPrompt.trim().isEmpty) {
      return _fetchVibeTracks(vibe, customPrompt);
    }

    final intent = DjPromptIntent.parse(customPrompt);
    if (!intent.isSpecificPlayRequest) {
      return _fetchVibeTracks(vibe, customPrompt);
    }

    // Direct album request ("play the album rockstar")
    if (intent.kind == DjPromptKind.album) {
      final res = await repository.unifiedSearch(intent.seedQuery);
      if (res.albums.isNotEmpty) {
        final normQ = _norm(intent.seedQuery);
        Album bestAlbum = res.albums.first;
        for (final a in res.albums) {
          if (_norm(a.title) == normQ) {
            bestAlbum = a;
            break;
          }
        }
        final albumTracks = await repository.getAlbumTracks(bestAlbum);
        if (albumTracks.isNotEmpty) {
          _currentCommentary = DjCommentary(
            speechText: "Spinning the album \"${bestAlbum.title}\" by ${bestAlbum.artistName} from track one.",
            visualCue: "Album: ${bestAlbum.title}",
            vibe: vibe,
            timestamp: DateTime.now(),
          );
          notifyListeners();
          return _dedupeTracks(albumTracks, limit: 25);
        }
      }
      if (res.tracks.isNotEmpty) {
        return _dedupeTracks(res.tracks, limit: 20);
      }
      return _fetchVibeTracks(vibe, intent.seedQuery);
    }

    // Direct artist request ("play songs by a.r. rahman")
    if (intent.kind == DjPromptKind.artist) {
      final res = await repository.unifiedSearch(intent.seedQuery);
      if (res.tracks.isNotEmpty) {
        final normArtist = _norm(intent.seedQuery);
        final byArtist = res.tracks
            .where((t) => _norm(t.artistName).contains(normArtist))
            .toList();
        final combined = byArtist.isNotEmpty ? [...byArtist, ...res.tracks] : res.tracks;
        final lead = combined.first;
        _currentCommentary = DjCommentary(
          speechText: "Dialing in a dedicated ${lead.artistName} set — starting with \"${lead.title}\".",
          visualCue: "Artist Mix: ${lead.artistName}",
          vibe: vibe,
          timestamp: DateTime.now(),
        );
        notifyListeners();
        return _dedupeTracks(combined, limit: 20);
      }
      return _fetchVibeTracks(vibe, intent.seedQuery);
    }

    // Seed song request: specificSong / songAndAlbum / songAndArtist / songAndSimilar
    final searchRes = await repository.unifiedSearch(intent.seedQuery);
    if (searchRes.tracks.isEmpty) {
      return _fetchVibeTracks(vibe, intent.seedQuery);
    }

    final exactSong = pickBestTrackMatch(searchRes.tracks, intent.seedQuery);

    if (intent.kind == DjPromptKind.songAndAlbum) {
      final albumResult = await _resolveAlbumTracksForSeed(exactSong, searchRes);
      final albumLabel = albumResult.albumTitle ??
          (exactSong.albumName.isNotEmpty ? exactSong.albumName : 'its album');
      _currentCommentary = DjCommentary(
        speechText: albumResult.tracks.isNotEmpty
            ? "Playing \"${exactSong.title}\" by ${exactSong.artistName}, followed by more tracks from \"$albumLabel\"."
            : "Playing \"${exactSong.title}\" by ${exactSong.artistName} and queuing matching tracks.",
        visualCue: "${exactSong.title} · $albumLabel",
        vibe: vibe,
        timestamp: DateTime.now(),
      );
      notifyListeners();

      final related = await repository.resolveRelated(exactSong);
      return _dedupeTracks(
        [exactSong, ...albumResult.tracks, ...related],
        limit: 25,
      );
    }

    if (intent.kind == DjPromptKind.songAndArtist) {
      final targetArtist = intent.secondaryQuery ??
          exactSong.artistName.split(RegExp(r'[,&•]')).first.trim();
      final artistSearch = targetArtist.isNotEmpty
          ? await repository.unifiedSearch(targetArtist)
          : null;
      final normTarget = _norm(targetArtist);
      final artistTracks = artistSearch == null
          ? const <Track>[]
          : artistSearch.tracks
              .where((t) => _norm(t.artistName).contains(normTarget))
              .toList();

      _currentCommentary = DjCommentary(
        speechText: "Playing \"${exactSong.title}\" and lining up more from $targetArtist.",
        visualCue: "${exactSong.title} + $targetArtist",
        vibe: vibe,
        timestamp: DateTime.now(),
      );
      notifyListeners();

      final related = await repository.resolveRelated(exactSong);
      return _dedupeTracks(
        [exactSong, ...artistTracks, ...related],
        limit: 25,
      );
    }

    // Standard specificSong or songAndSimilar
    _currentCommentary = DjCommentary(
      speechText: "Playing \"${exactSong.title}\" by ${exactSong.artistName} right now.",
      visualCue: "Playing: ${exactSong.title}",
      vibe: vibe,
      timestamp: DateTime.now(),
    );
    notifyListeners();

    final related = await repository.resolveRelated(exactSong);
    return _dedupeTracks([exactSong, ...related], limit: 20);
  }

  /// Starts or restarts an AI DJ session with the given vibe
  Future<void> startSession({DjVibe vibe = DjVibe.favorites, String customPrompt = ''}) async {
    _isLoading = true;
    _currentVibe = vibe;
    _customPrompt = customPrompt;
    _isSessionActive = true;
    notifyListeners();

    final intent = vibe == DjVibe.custom
        ? DjPromptIntent.parse(customPrompt)
        : null;
    final isSpecificRequest = intent?.isSpecificPlayRequest ?? false;

    // If user requests a specific song/album, disable shuffle so it plays in exact order
    if (isSpecificRequest && controller.isShuffle) {
      controller.toggleShuffle();
    }

    _currentCommentary = generateCommentary(vibe: vibe, customPrompt: customPrompt);
    notifyListeners();

    try {
      final tracks = await _resolveSessionTracks(
        vibe: vibe,
        customPrompt: customPrompt,
      );

      _sessionTracks.clear();
      _sessionTracks.addAll(tracks);

      if (tracks.isNotEmpty) {
        // Set queue to all session tracks and start with the first track without unwanted shuffling
        await controller.playQueue(tracks, startIndex: 0);

        // Dynamically enhance with Gemini commentary if configured
        if (AppSettings().geminiAiDjEnabled && GeminiService.instance.isConfigured) {
          try {
            final geminiCommentary = await GeminiService.instance.generateDjCommentary(
              vibe: vibe,
              nextTrack: tracks.first,
              customPrompt: customPrompt,
            );
            if (geminiCommentary != null) {
              _currentCommentary = geminiCommentary;
              notifyListeners();
            }
          } catch (_) {}
        }
      }
    } catch (e) {
      debugPrint('[AiDjService] Failed to start DJ session: $e');
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// Changes the vibe mid-session, generates dynamic DJ commentary, and replaces queue
  Future<void> switchVibe(DjVibe newVibe, {String customPrompt = ''}) async {
    _isLoading = true;
    _currentVibe = newVibe;
    _customPrompt = customPrompt;
    _isSessionActive = true;
    notifyListeners();

    final intent = newVibe == DjVibe.custom
        ? DjPromptIntent.parse(customPrompt)
        : null;
    final isSpecificRequest = intent?.isSpecificPlayRequest ?? false;

    // If user requests a specific song/album, disable shuffle so it plays in exact order
    if (isSpecificRequest && controller.isShuffle) {
      controller.toggleShuffle();
    }

    _currentCommentary = generateCommentary(vibe: newVibe, customPrompt: customPrompt);
    notifyListeners();

    try {
      final newTracks = await _resolveSessionTracks(
        vibe: newVibe,
        customPrompt: customPrompt,
      );

      _sessionTracks.clear();
      _sessionTracks.addAll(newTracks);

      if (newTracks.isNotEmpty) {
        // Smooth transition: immediately play the first track of the new vibe
        await controller.playQueue(newTracks, startIndex: 0);

        // Dynamically enhance with Gemini commentary if configured
        if (AppSettings().geminiAiDjEnabled && GeminiService.instance.isConfigured) {
          try {
            final geminiCommentary = await GeminiService.instance.generateDjCommentary(
              vibe: newVibe,
              currentTrack: controller.currentTrack,
              nextTrack: newTracks.first,
              customPrompt: customPrompt,
            );
            if (geminiCommentary != null) {
              _currentCommentary = geminiCommentary;
              notifyListeners();
            }
          } catch (_) {}
        }
      }
    } catch (e) {
      debugPrint('[AiDjService] Failed to switch vibe: $e');
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// Automatically called when queue is running low to fetch more matching songs
  Future<void> autoRefillQueue() async {
    if (!_isSessionActive || _isLoading) return;
    try {
      final moreTracks = await _fetchVibeTracks(_currentVibe, _customPrompt);
      for (final t in moreTracks) {
        if (!controller.queue.any((q) => q.id == t.id)) {
          controller.addToQueue(t);
        }
      }
    } catch (_) {}
  }

  Future<List<Track>> _fetchVibeTracks(DjVibe vibe, String prompt) async {
    // If custom vibe with Gemini active, use Gemini prompt mix generator
    if (vibe == DjVibe.custom && prompt.isNotEmpty && GeminiService.instance.isConfigured) {
      try {
        final geminiMix = await GeminiService.instance.parsePromptMix(prompt);
        final collected = <Track>[];
        for (final q in geminiMix.searchQueries.take(3)) {
          final res = await repository.unifiedSearch(q);
          collected.addAll(res.tracks);
          if (collected.length >= 20) break;
        }
        if (collected.isNotEmpty) {
          final unique = <String, Track>{};
          for (final t in collected) {
            unique[t.id] = t;
          }
          return unique.values.take(20).toList();
        }
      } catch (e) {
        debugPrint('[AiDjService] Gemini prompt mix fallback: $e');
      }
    }

    final query = _buildQueryForVibe(vibe, prompt);
    final searchRes = await repository.unifiedSearch(query);

    if (searchRes.tracks.isEmpty) {
      // Fallback: search explore feeds or popular songs
      final explore = await repository.youtubeProvider.getExploreFeed();
      final tracks = <Track>[];
      for (final s in explore.sections) {
        tracks.addAll(s.items.whereType<Track>());
      }
      return tracks.take(15).toList();
    }

    // Deduplicate and return up to 20 tracks
    final unique = <String, Track>{};
    for (final t in searchRes.tracks) {
      unique[t.id] = t;
    }
    return unique.values.take(20).toList();
  }

  String _buildQueryForVibe(DjVibe vibe, String customPrompt) {
    if (vibe == DjVibe.custom && customPrompt.isNotEmpty) {
      return customPrompt;
    }

    switch (vibe) {
      case DjVibe.favorites:
        return 'Top Hits 2024 Popular Music';
      case DjVibe.energetic:
        return 'Workout High Energy EDM Pop Dance';
      case DjVibe.chill:
        return 'Chill Acoustic Mellow Indie Sunset';
      case DjVibe.focus:
        return 'Lo-Fi Beats Study Coding Instrumental';
      case DjVibe.nostalgia:
        return '80s 90s Classic Retro Hits Nostalgia';
      case DjVibe.discover:
        return 'New Music Friday Fresh Indie Discovery';
      case DjVibe.custom:
        return customPrompt.isNotEmpty ? customPrompt : 'Great Music Mix';
    }
  }

  DjCommentary generateCommentary({
    required DjVibe vibe,
    String customPrompt = '',
    Track? currentTrack,
    Track? nextTrack,
  }) {
    if (currentTrack != null && nextTrack != null) {
      if (currentTrack.artistName.isNotEmpty &&
          currentTrack.artistName.toLowerCase() == nextTrack.artistName.toLowerCase()) {
        return DjCommentary(
          speechText: "Keeping the roll going with more from ${nextTrack.artistName}. Here's \"${nextTrack.title}\".",
          visualCue: "More from ${nextTrack.artistName}",
          vibe: vibe,
          timestamp: DateTime.now(),
        );
      } else if (nextTrack.artistName.isNotEmpty) {
        return DjCommentary(
          speechText: "Transitioning now into ${nextTrack.artistName} with \"${nextTrack.title}\".",
          visualCue: "Up next: ${nextTrack.artistName}",
          vibe: vibe,
          timestamp: DateTime.now(),
        );
      }
    } else if (nextTrack != null && nextTrack.artistName.isNotEmpty) {
      return DjCommentary(
        speechText: "Welcome! Dropping into ${nextTrack.artistName} to set the stage.",
        visualCue: "Now spinning: ${nextTrack.artistName}",
        vibe: vibe,
        timestamp: DateTime.now(),
      );
    }

    final rand = Random();
    String speech;
    String visual;

    switch (vibe) {
      case DjVibe.favorites:
        final options = [
          "Hey there! Kicking off your personalized session with some heavy favorites from your rotation.",
          "Let's dive right into the songs and artists you've been loving the most recently.",
          "Here's a blend of your top tracks to get the rhythm flowing just right.",
        ];
        speech = options[rand.nextInt(options.length)];
        visual = "Spinning your all-time favorites";
        break;
      case DjVibe.energetic:
        final options = [
          "Pumping up the energy now! Here are some fast, high-tempo beats to keep your momentum going.",
          "Time for some power tracks — bass up, high energy all the way.",
        ];
        speech = options[rand.nextInt(options.length)];
        visual = "Cranking the tempo up";
        break;
      case DjVibe.chill:
        final options = [
          "Slowing things down a notch. Kick back with these relaxing, smooth acoustic and mellow cuts.",
          "Unwinding with peaceful, soft acoustic rhythms to ease into the groove.",
        ];
        speech = options[rand.nextInt(options.length)];
        visual = "Smoothing out the vibe";
        break;
      case DjVibe.focus:
        speech = "Entering deep focus mode. Pure instrumental beats and lo-fi textures with zero vocal distractions.";
        visual = "Dialing into focus mode";
        break;
      case DjVibe.nostalgia:
        speech = "Taking a trip back in time! Here are some retro classics and timeless throwbacks that never get old.";
        visual = "Spinning nostalgic throwbacks";
        break;
      case DjVibe.discover:
        speech = "Time to expand your horizons. Here are fresh discoveries that align with your taste profile.";
        visual = "Discovering new horizons";
        break;
      case DjVibe.custom:
        speech = "Got it! Tuning into: \"$customPrompt\". Handcrafting a custom set just for this mood.";
        visual = "Custom vibe: $customPrompt";
        break;
    }

    return DjCommentary(
      speechText: speech,
      visualCue: visual,
      vibe: vibe,
      timestamp: DateTime.now(),
    );
  }

  void stopSession() {
    _isSessionActive = false;
    _currentCommentary = null;
    notifyListeners();
  }
}
