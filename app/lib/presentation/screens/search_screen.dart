import 'dart:async';
import 'package:flutter/material.dart';
import '../../core/services/system_integration_service.dart';
import '../../core/settings/app_settings.dart';
import '../../domain/search/hum_search_engine.dart';
import '../../domain/search/search_relevance_ranker.dart';
import '../../core/theme/argon_colors.dart';
import '../../core/theme/argon_theme.dart';
import '../../core/theme/argon_typography.dart';
import '../../core/widgets/argon_artwork.dart';
import '../../core/widgets/glass_container.dart';
import '../../domain/models/music_models.dart';
import '../../domain/providers/lossless_module_service.dart';
import '../controllers/player_controller.dart';
import '../shell/page_transition.dart';
import '../widgets/common/offline_badge.dart';
import '../widgets/explore/duotone_genre_card.dart';
import '../widgets/player/clickable_artist_text.dart';
import '../widgets/common/swipeable_track_row.dart';
import '../widgets/player/track_context_menu.dart';
import '../widgets/history/where_did_i_hear_this_sheet.dart';
import '../widgets/shazam_recognition_sheet.dart';
import 'genre_browse_screen.dart';
import 'genre_screen.dart';

class SearchScreen extends StatefulWidget {
  final PlayerController controller;
  final ValueChanged<dynamic>? onOpenDetail;

  const SearchScreen({
    super.key,
    required this.controller,
    this.onOpenDetail,
  });

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  ArgonThemeData get theme => ArgonTheme.of(context);
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocus = FocusNode();
  String _activeTab = 'All';
  String _searchSource = 'Streaming'; // 'Streaming', 'Library', 'Addons'
  bool _isLoading = false;
  SearchResults? _results;
  String _lastSearchQuery = '';
  String? _error;
  Timer? _debounceTimer;
  Timer? _suggestionTimer;
  int _searchRequestId = 0;
  int _suggestionRequestId = 0;
  List<String> _liveSuggestions = const [];
  List<String> _personalizedSuggestions = const [];
  bool _showSuggestions = false;
  SearchUserContext? _cachedUserContext;

  final List<String> _tabs = const ['All', 'Songs', 'Lyrics', 'Albums', 'Artists', 'Playlists', 'Videos'];
  final List<String> _sources = const ['Streaming', 'Library', 'Addons'];

  @override
  void initState() {
    super.initState();
    widget.controller.focusSearchRequestNotifier.addListener(_onFocusSearchRequested);
    widget.controller.historyRevisionNotifier.addListener(_loadPersonalizedSuggestions);
    unawaited(_loadPersonalizedSuggestions());
  }

  Future<void> _loadPersonalizedSuggestions() async {
    try {
      final taste = await widget.controller.getTasteProfile();
      final recent = await widget.controller.database.getDeduplicatedListeningHistory(limit: 20);
      final liked = await widget.controller.database.getAllLikedTracks();
      final out = <String>[];
      final seen = <String>{};

      void addSuggestion(String raw) {
        final clean = raw.trim();
        if (clean.length < 2) return;
        if (seen.add(clean.toLowerCase())) {
          out.add(clean);
        }
      }

      // 1. User's top played artists from TasteProfile
      final sortedArtists = taste.topArtists.entries.toList()
        ..sort((a, b) => b.value.compareTo(a.value));
      for (final e in sortedArtists.take(4)) {
        addSuggestion(e.key);
      }

      // 2. Artists from recent listening & likes
      for (final h in recent.take(6)) {
        if (h.artistName.isNotEmpty && h.artistName.toLowerCase() != 'unknown artist') {
          addSuggestion(h.artistName);
        }
        if (out.length >= 6) break;
      }
      for (final l in liked.take(4)) {
        if (l.artistName.isNotEmpty && l.artistName.toLowerCase() != 'unknown artist') {
          addSuggestion(l.artistName);
        }
        if (out.length >= 8) break;
      }

      // 3. Discovery prompts tailored to what the listener would love next
      if (sortedArtists.isNotEmpty) {
        addSuggestion('Similar to ${sortedArtists.first.key}');
      }
      for (final g in taste.seedGenres.take(3)) {
        addSuggestion('$g Mix');
      }
      if (sortedArtists.length >= 2) {
        addSuggestion('${sortedArtists[1].key} Radio');
      }

      if (mounted && out.isNotEmpty) {
        setState(() => _personalizedSuggestions = out.take(10).toList());
      }
    } catch (_) {}
  }

  void _onFocusSearchRequested() {
    if (!mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _searchFocus.requestFocus();
      }
    });
  }

  @override
  void dispose() {
    widget.controller.focusSearchRequestNotifier.removeListener(_onFocusSearchRequested);
    widget.controller.historyRevisionNotifier.removeListener(_loadPersonalizedSuggestions);
    _debounceTimer?.cancel();
    _suggestionTimer?.cancel();
    _searchController.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  Future<SearchUserContext?> _getUserContext() async {
    if (_cachedUserContext != null) return _cachedUserContext;
    try {
      final taste = await widget.controller.getTasteProfile();
      final liked = await widget.controller.database.getAllLikedTracks();
      final history = await widget.controller.database.getRecentListeningEvents(limit: 40);
      _cachedUserContext = SearchUserContext(
        artistPlayCounts: taste.topArtists,
        likedTrackIds: liked.map((e) => e.trackId).toSet(),
        playedTrackIds: history.map((e) => e.trackId).toSet(),
      );
      return _cachedUserContext;
    } catch (_) {
      return null;
    }
  }

  void _onQueryChanged(String query) {
    _debounceTimer?.cancel();
    _suggestionTimer?.cancel();
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      ++_suggestionRequestId;
      setState(() {
        _liveSuggestions = const [];
        _showSuggestions = false;
      });
      _performSearch('', saveToRecent: false);
      return;
    }

    if (_searchSource == 'Streaming' && trimmed.length >= 2) {
      final sugReqId = ++_suggestionRequestId;
      _suggestionTimer = Timer(const Duration(milliseconds: 160), () async {
        try {
          final sugs = await widget.controller.repository.getSearchSuggestions(trimmed);
          if (mounted && sugReqId == _suggestionRequestId && _searchFocus.hasFocus) {
            setState(() {
              _liveSuggestions = sugs.take(6).toList();
              _showSuggestions = _liveSuggestions.isNotEmpty;
            });
          }
        } catch (_) {}
      });
    } else {
      setState(() {
        _liveSuggestions = const [];
        _showSuggestions = false;
      });
    }

    _debounceTimer = Timer(const Duration(milliseconds: 300), () {
      _performSearch(query, saveToRecent: false);
    });
  }

  Future<void> _performSearch(String query, {bool saveToRecent = true}) async {
    _debounceTimer?.cancel();
    final requestId = ++_searchRequestId;
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      setState(() {
        _results = null;
        _lastSearchQuery = '';
        _isLoading = false;
        _error = null;
        _showSuggestions = false;
      });
      return;
    }

    if (saveToRecent) {
      AppSettings().addRecentSearch(trimmed);
      setState(() => _showSuggestions = false);
    }

    setState(() {
      _isLoading = true;
      _error = null;
    });

    try {
      SearchResults res;
      if (_searchSource == 'Library') {
        final qLow = trimmed.toLowerCase();
        final localMatches = widget.controller.localProvider.scannedTracks
            .where((t) =>
                t.title.toLowerCase().contains(qLow) ||
                t.artistName.toLowerCase().contains(qLow) ||
                t.albumName.toLowerCase().contains(qLow))
            .toList();
        res = SearchResults(tracks: localMatches);
      } else if (_searchSource == 'Addons') {
        final userCtx = await _getUserContext();
        final losslessFuture = AppSettings().losslessModulesEnabled
            ? LosslessModuleService.instance.searchTracks(trimmed, limit: 20)
            : Future.value(const <Track>[]);
        final allFuture = (userCtx != null && !userCtx.isEmpty)
            ? widget.controller.repository.unifiedSearchWithContext(trimmed, userContext: userCtx)
            : widget.controller.repository.unifiedSearch(trimmed);
        final resultsPair = await Future.wait([losslessFuture, allFuture]);
        final addonLosslessTracks = resultsPair[0] as List<Track>;
        final all = resultsPair[1] as SearchResults;
        res = SearchResults(
          tracks: [
            ...addonLosslessTracks,
            ...all.tracks.where((t) => t.sourceProviderId != 'youtube'),
          ],
          artists: all.artists.where((a) => a.sourceProviderId != 'youtube').toList(),
          albums: all.albums.where((a) => a.sourceProviderId != 'youtube').toList(),
          playlists: all.playlists.where((p) => p.sourceProviderId != 'youtube').toList(),
        );
      } else {
        final userCtx = await _getUserContext();
        dynamic lyricsRepo;
        try {
          lyricsRepo = widget.controller.lyricsRepository;
        } catch (_) {}
        res = await widget.controller.repository.unifiedSearchWithContext(
          trimmed,
          userContext: (userCtx != null && !userCtx.isEmpty) ? userCtx : null,
          includeLyricSearch: true,
          forceLyricSearch: _activeTab == 'Lyrics',
          lyricsRepository: lyricsRepo,
        );
      }
      if (mounted && requestId == _searchRequestId) {
        setState(() {
          _results = res;
          _lastSearchQuery = trimmed;
          _isLoading = false;
          if (saveToRecent) {
            _showSuggestions = false;
          }
        });
      }
    } catch (e) {
      if (mounted && requestId == _searchRequestId) {
        setState(() {
          _error = e.toString();
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _openHumSearchDialog() async {
    bool recording = true;
    bool captureStarted = false;
    List<HumMatchResult> matches = [];
    String status = 'Hum or whistle your tune clearly (5s)...';

    final perms = await SystemIntegrationService.instance.requestPermissions(includeMic: true);
    final hasMic = perms['mic'] == true;

    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) {
          if (recording && hasMic && !captureStarted && matches.isEmpty) {
            captureStarted = true;
            // Trigger mic capture strictly once per dialog lifecycle
            Future.microtask(() async {
              final library = widget.controller.queue.isNotEmpty
                  ? widget.controller.queue
                  : <Track>[];
              final liked = await widget.controller.database.getAllLikedTracks();
              final history = await widget.controller.database.getAllListeningHistory();
              final Map<String, Track> deduped = {};
              for (final t in library) {
                deduped[t.id] = t;
              }
              for (final l in liked) {
                deduped.putIfAbsent(
                  l.trackId,
                  () => Track(
                    id: l.trackId,
                    title: l.title,
                    artistName: l.artistName,
                    albumName: l.albumName,
                    coverUrl: l.coverUrl,
                    durationMs: l.durationMs,
                    sourceProviderId: l.sourceProviderId,
                  ),
                );
              }
              for (final h in history) {
                deduped.putIfAbsent(
                  h.trackId,
                  () => Track(
                    id: h.trackId,
                    title: h.title,
                    artistName: h.artistName,
                    albumName: h.albumName ?? '',
                    coverUrl: h.coverUrl,
                    durationMs: h.durationMs,
                    sourceProviderId: 'youtube',
                  ),
                );
              }
              final found = await HumSearchEngine.instance.recordAndSearch(
                db: widget.controller.database,
                libraryTracks: deduped.values.toList(),
                repository: widget.controller.repository,
                durationMs: 5500,
              );
              if (ctx.mounted) {
                setDlgState(() {
                  recording = false;
                  matches = found;
                  status = found.isNotEmpty
                      ? 'Matched ${found.length} melody candidate(s)'
                      : 'No strong melody match found — try humming louder or search by lyrics!';
                });
              }
            });
          } else if (recording && !hasMic) {
            recording = false;
            status = 'Microphone access is unavailable on this platform or permission denied.';
          }

          return Dialog(
            backgroundColor: Colors.transparent,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: GlassContainer(
                borderRadius: BorderRadius.circular(22),
                padding: const EdgeInsets.all(20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.graphic_eq_rounded, color: theme.accent, size: 24),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'HumSearch Melody Finder',
                            style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: theme.textPrimary),
                          ),
                        ),
                        IconButton(
                          icon: Icon(Icons.close_rounded, color: theme.textMuted),
                          onPressed: () {
                            SystemIntegrationService.instance.stopHumCapture();
                            Navigator.of(ctx).pop();
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    if (recording)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 18),
                        child: Column(
                          children: [
                            CircularProgressIndicator(color: theme.accent),
                            const SizedBox(height: 12),
                            Text(status, textAlign: TextAlign.center, style: TextStyle(color: theme.textSecondary, fontSize: 13)),
                          ],
                        ),
                      )
                    else ...[
                      Text(status, style: TextStyle(color: theme.textSecondary, fontSize: 12.5)),
                      const SizedBox(height: 12),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 240),
                        child: matches.isEmpty
                            ? Padding(
                                padding: const EdgeInsets.all(14),
                                child: Text(
                                  'Tip: Play & like tracks in your library so HumSearch indexes their melodic signatures.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(color: theme.textMuted, fontSize: 12),
                                ),
                              )
                            : ListView.builder(
                                shrinkWrap: true,
                                itemCount: matches.length,
                                itemBuilder: (_, i) {
                                  final m = matches[i];
                                  return ListTile(
                                    leading: ArgonArtworkImage(url: m.track.coverUrl, width: 42, height: 42, borderRadius: BorderRadius.circular(8)),
                                    title: Text(m.track.title, style: TextStyle(color: theme.textPrimary, fontWeight: FontWeight.w600)),
                                    subtitle: Text('${m.track.artistName} • ${(m.confidence * 100).round()}% melody fit', style: TextStyle(color: theme.textSecondary, fontSize: 12)),
                                    onTap: () {
                                      Navigator.of(ctx).pop();
                                      widget.controller.playTrackItem(m.track);
                                    },
                                  );
                                },
                              ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: () {
        if (_searchFocus.hasFocus) {
          _searchFocus.unfocus();
        }
      },
      child: SingleChildScrollView(
      physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
      padding: const EdgeInsets.fromLTRB(28, 20, 28, 40),
        child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (AppSettings().appleFluidUiMode) ...[
            const Text(
              'SEARCH',
              key: Key('apple_search_eyebrow'),
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.8,
                color: Color(0xFFFA2D48),
              ),
            ),
            const SizedBox(height: 3),
            Text(
              'Search',
              style: ArgonTypography.heroTitleOf(context).copyWith(
                fontSize: MediaQuery.of(context).size.width < 600 ? 32 : 40,
                fontWeight: FontWeight.w900,
                letterSpacing: -1.4,
              ),
            ),
            const SizedBox(height: 14),
          ],
          // Search Input Bar
          LayoutBuilder(
            builder: (context, constraints) {
              final isCompact = constraints.maxWidth < 520;
              Future<void> triggerVoiceSearch() async {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Listening for your voice... Speak now'),
                    duration: Duration(seconds: 3),
                  ),
                );
                final spoken = await SystemIntegrationService.instance.launchVoiceSearch(
                  prompt: 'Speak song, artist, or lyrics...',
                );
                if (!context.mounted) return;
                if (spoken != null && spoken.trim().isNotEmpty) {
                  _searchController.text = spoken.trim();
                  _performSearch(spoken.trim(), saveToRecent: true);
                } else {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('No speech detected — check microphone permission and try again.'),
                    ),
                  );
                }
              }

              final searchInputBar = GlassContainer(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                borderRadius: ArgonRadii.radiusLg,
                child: Row(
                  children: [
                    Icon(Icons.search_rounded, color: theme.textSecondary, size: 22),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: _searchController,
                        focusNode: _searchFocus,
                        textInputAction: TextInputAction.search,
                        style: TextStyle(fontFamily: ArgonTypography.fontFamily, fontSize: 15, color: theme.textPrimary),
                        decoration: InputDecoration(
                          hintText: isCompact ? "Search songs, artists, lyrics..." : "What do you want to play? (Tracks, artists, albums...)",
                          hintStyle: TextStyle(
                            fontFamily: ArgonTypography.fontFamily,
                            fontSize: 14,
                            color: theme.textMuted),
                          border: InputBorder.none,
                          isDense: true,
                        ),
                        onSubmitted: (q) => _performSearch(q, saveToRecent: true),
                        onChanged: _onQueryChanged,
                      ),
                    ),
                    ValueListenableBuilder<TextEditingValue>(
                      valueListenable: _searchController,
                      builder: (context, val, _) {
                        if (val.text.isEmpty) return const SizedBox.shrink();
                        return IconButton(
                          icon: Icon(Icons.clear_rounded, size: 18, color: theme.textMuted),
                          onPressed: () {
                            _searchController.clear();
                            _onQueryChanged('');
                          },
                        );
                      },
                    ),
                  ],
                ),
              );

              final searchBtn = ElevatedButton(
                onPressed: () => _performSearch(_searchController.text, saveToRecent: true),
                style: ElevatedButton.styleFrom(
                  backgroundColor: theme.accent,
                  foregroundColor: theme.playButtonForeground,
                  padding: EdgeInsets.symmetric(horizontal: isCompact ? 14 : 18, vertical: 15),
                  shape: RoundedRectangleBorder(borderRadius: ArgonRadii.radiusLg),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.search, size: 18),
                    if (!isCompact) ...[
                      const SizedBox(width: 6),
                      const Text("Search", style: TextStyle(fontWeight: FontWeight.w700)),
                    ],
                  ],
                ),
              );

              if (isCompact) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(child: searchInputBar),
                        const SizedBox(width: 8),
                        searchBtn,
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            key: const Key('voice_speech_search_button'),
                            onPressed: triggerVoiceSearch,
                            icon: Icon(Icons.keyboard_voice_rounded, size: 17, color: theme.accent),
                            label: Text('Voice', style: TextStyle(color: theme.textPrimary, fontSize: 12.5, fontWeight: FontWeight.w600)),
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: 9),
                              side: BorderSide(color: theme.borderLight.withValues(alpha: 0.6)),
                              shape: RoundedRectangleBorder(borderRadius: ArgonRadii.radiusLg),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton.icon(
                            key: const Key('shazam_recognize_button'),
                            onPressed: () => ShazamRecognitionSheet.show(context, controller: widget.controller),
                            icon: Icon(Icons.radar_rounded, size: 17, color: theme.accent),
                            label: Text('Identify', style: TextStyle(color: theme.textPrimary, fontSize: 12.5, fontWeight: FontWeight.w600)),
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: 9),
                              side: BorderSide(color: theme.borderLight.withValues(alpha: 0.6)),
                              shape: RoundedRectangleBorder(borderRadius: ArgonRadii.radiusLg),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: _openHumSearchDialog,
                            icon: Icon(Icons.graphic_eq_rounded, size: 17, color: theme.accent),
                            label: Text('Hum', style: TextStyle(color: theme.textPrimary, fontSize: 12.5, fontWeight: FontWeight.w600)),
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: 9),
                              side: BorderSide(color: theme.borderLight.withValues(alpha: 0.6)),
                              shape: RoundedRectangleBorder(borderRadius: ArgonRadii.radiusLg),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                );
              }

              return Row(
                children: [
                  Expanded(child: searchInputBar),
                  const SizedBox(width: 8),
                  Tooltip(
                    message: 'Voice Search: Speak a song, artist, or lyric',
                    child: IconButton.filledTonal(
                      key: const Key('voice_speech_search_button'),
                      onPressed: triggerVoiceSearch,
                      icon: Icon(Icons.keyboard_voice_rounded, size: 20, color: theme.accent),
                      style: IconButton.styleFrom(
                        padding: const EdgeInsets.all(13),
                        shape: RoundedRectangleBorder(borderRadius: ArgonRadii.radiusLg),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Tooltip(
                    message: 'Identify Song Playing Nearby',
                    child: IconButton.filledTonal(
                      key: const Key('shazam_recognize_button'),
                      onPressed: () => ShazamRecognitionSheet.show(context, controller: widget.controller),
                      icon: Icon(Icons.radar_rounded, size: 20, color: theme.accent),
                      style: IconButton.styleFrom(
                        padding: const EdgeInsets.all(13),
                        shape: RoundedRectangleBorder(borderRadius: ArgonRadii.radiusLg),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Tooltip(
                    message: 'HumSearch: Hum a melody to find songs',
                    child: IconButton.filledTonal(
                      onPressed: _openHumSearchDialog,
                      icon: const Icon(Icons.graphic_eq_rounded, size: 20),
                      style: IconButton.styleFrom(
                        padding: const EdgeInsets.all(13),
                        shape: RoundedRectangleBorder(borderRadius: ArgonRadii.radiusLg),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  searchBtn,
                ],
              );
            },
          ),
          const SizedBox(height: 10),

          // Live Typed-Query Autocomplete Suggestions
          if (_showSuggestions && _liveSuggestions.isNotEmpty) ...[
            GlassContainer(
              padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 8),
              borderRadius: ArgonRadii.radiusMd,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: _liveSuggestions.map((sug) {
                  return InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () {
                      _searchController.text = sug;
                      _searchController.selection = TextSelection.collapsed(offset: sug.length);
                      _searchFocus.unfocus();
                      _performSearch(sug, saveToRecent: true);
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      child: Row(
                        children: [
                          Icon(Icons.search_rounded, size: 16, color: theme.textMuted),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              sug,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: ArgonTypography.fontFamily,
                                fontSize: 13.5,
                                color: theme.textPrimary,
                              ),
                            ),
                          ),
                          Icon(Icons.north_west_rounded, size: 14, color: theme.textMuted),
                        ],
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
            const SizedBox(height: 10),
          ],

          // Source Selector Switcher (YouTube / Library / Addons)
          Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: theme.surfaceCard.withValues(alpha: 0.9),
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: theme.borderSubtle),
            ),
            child: Row(
              children: _sources.map((src) {
                final selected = _searchSource == src;
                return Expanded(
                  child: GestureDetector(
                    onTap: () {
                      if (_searchSource == src) return;
                      setState(() => _searchSource = src);
                      if (_searchController.text.trim().isNotEmpty) {
                        _performSearch(_searchController.text, saveToRecent: false);
                      }
                    },
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      decoration: BoxDecoration(
                        color: selected
                            ? theme.textPrimary.withValues(alpha: theme.isLight ? 0.14 : 0.18)
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        src,
                        style: TextStyle(
                          fontFamily: ArgonTypography.fontFamily,
                          fontSize: 12.5,
                          fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                          color: selected ? theme.textPrimary : theme.textSecondary,
                        ),
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
          const SizedBox(height: 10),

          // Non-intrusive laser progress bar
          AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            height: _isLoading ? 3 : 0,
            margin: EdgeInsets.only(bottom: _isLoading ? 12 : 0),
            child: _isLoading
                ? ClipRRect(
                    borderRadius: BorderRadius.circular(2),
                    child: LinearProgressIndicator(
                      backgroundColor: Colors.transparent,
                      valueColor: AlwaysStoppedAnimation<Color>(theme.accent),
                      minHeight: 3,
                    ),
                  )
                : const SizedBox(height: 0),
          ),

          // Filter Tab Pills
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                ..._tabs.map((tab) {
                final isSelected = _activeTab == tab;
                final isAppleUi = AppSettings().appleFluidUiMode;
                final isMinHairline = AppSettings().isMinimalistHairline;
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: InkWell(
                    onTap: () {
                      setState(() => _activeTab = tab);
                      if (tab == 'Lyrics' &&
                          _lastSearchQuery.isNotEmpty &&
                          (_results?.lyricMatches.isEmpty ?? true)) {
                        _performSearch(_lastSearchQuery, saveToRecent: false);
                      }
                    },
                    borderRadius: ArgonRadii.radiusPill,
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      decoration: BoxDecoration(
                        gradient: isAppleUi && isSelected
                            ? const LinearGradient(colors: [Color(0xFFFA2D48), Color(0xFFD61E3A)])
                            : null,
                        color: isAppleUi
                            ? (isSelected ? null : theme.surfaceCard.withValues(alpha: 0.72))
                            : (isMinHairline
                                ? (isSelected ? theme.textPrimary.withValues(alpha: 0.09) : Colors.transparent)
                                : (isSelected ? theme.accent : theme.surfaceCard)),
                        borderRadius: ArgonRadii.radiusPill,
                        border: Border.all(
                          color: isAppleUi
                              ? (isSelected ? const Color(0xFFFA2D48) : Colors.white.withValues(alpha: 0.14))
                              : (isMinHairline
                                  ? theme.textPrimary.withValues(alpha: isSelected ? 0.28 : 0.10)
                                  : (isSelected ? theme.accent : theme.borderSubtle)),
                          width: isMinHairline ? 0.8 : 1,
                        ),
                      ),
                      child: Text(
                        tab,
                        style: TextStyle(
                          fontFamily: ArgonTypography.fontFamily,
                          fontSize: 12,
                          fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                          color: isAppleUi && isSelected
                              ? Colors.white
                              : (isMinHairline
                                  ? (isSelected ? theme.textPrimary : theme.textSecondary)
                                  : (isSelected ? theme.playButtonForeground : theme.textSecondary)),
                        ),
                      ),
                    ),
                  ),
                );
              }),
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: InkWell(
                    onTap: () => WhereDidIHearThisSheet.show(context, controller: widget.controller),
                    borderRadius: ArgonRadii.radiusPill,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                      decoration: BoxDecoration(
                        color: theme.accent.withValues(alpha: 0.15),
                        borderRadius: ArgonRadii.radiusPill,
                        border: Border.all(
                          color: theme.accent.withValues(alpha: 0.4),
                          width: 1,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.saved_search_rounded, size: 14, color: theme.accent),
                          const SizedBox(width: 6),
                          Text(
                            "Where Did I Hear This?",
                            style: TextStyle(
                              fontFamily: ArgonTypography.fontFamily,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: theme.accent,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),

          // Content Area
          if (_error != null)
            GlassContainer(
              padding: const EdgeInsets.all(20),
              child: Row(
                children: [
                  const Icon(Icons.error_outline_rounded, color: ArgonColors.error, size: 28),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Text(
                      "Error performing search: $_error",
                      style: TextStyle(color: theme.textSecondary),
                    ),
                  ),
                ],
              ),
            )
          else if (_results != null)
            _buildResultsSection()
          else if (_isLoading)
            Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 48.0),
                child: CircularProgressIndicator(color: theme.accent, strokeWidth: 2.5),
              ),
            )
          else
            _buildBrowseCategories(),
        ],
      ),
      ),
    );
  }

  Widget _buildResultsSection() {
    final r = _results!;
    final tracks = r.tracks;
    final albums = r.albums;
    final artists = r.artists;
    final playlists = r.playlists;
    final videos = r.videos;
    final lyricMatches = r.lyricMatches;
    final didYouMean = r.didYouMean;
    final showDidYouMean = didYouMean != null &&
        didYouMean.isNotEmpty &&
        didYouMean.toLowerCase() != _lastSearchQuery.toLowerCase();

    Widget buildDidYouMeanBanner() {
      if (!showDidYouMean) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: InkWell(
          key: const Key('search_did_you_mean_button'),
          borderRadius: ArgonRadii.radiusMd,
          onTap: () {
            _searchController.text = didYouMean;
            _searchController.selection = TextSelection.collapsed(offset: didYouMean.length);
            _performSearch(didYouMean, saveToRecent: true);
          },
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: theme.accent.withValues(alpha: 0.12),
              borderRadius: ArgonRadii.radiusMd,
              border: Border.all(color: theme.accent.withValues(alpha: 0.35)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.auto_fix_high_rounded, size: 16, color: theme.accent),
                const SizedBox(width: 8),
                Text(
                  'Did you mean ',
                  style: TextStyle(
                    fontFamily: ArgonTypography.fontFamily,
                    fontSize: 13,
                    color: theme.textSecondary,
                  ),
                ),
                Text(
                  '"$didYouMean"',
                  style: TextStyle(
                    fontFamily: ArgonTypography.fontFamily,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: theme.accent,
                    decoration: TextDecoration.underline,
                  ),
                ),
                Text(
                  '?',
                  style: TextStyle(
                    fontFamily: ArgonTypography.fontFamily,
                    fontSize: 13,
                    color: theme.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    if (tracks.isEmpty &&
        albums.isEmpty &&
        artists.isEmpty &&
        playlists.isEmpty &&
        videos.isEmpty &&
        lyricMatches.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 48),
          child: Column(
            children: [
              Icon(Icons.search_off_rounded, size: 56, color: theme.textMuted),
              const SizedBox(height: 16),
              Text(
                "No results found for \"${_searchController.text}\"",
                style: ArgonTypography.sectionTitleOf(context),
              ),
              const SizedBox(height: 6),
              Text(
                "Try searching for an artist, song title, or album",
                style: ArgonTypography.bodyOf(context),
              ),
            ],
          ),
        ),
      );
    }

    if (_activeTab == 'Albums') {
      if (albums.isEmpty) {
        return Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 48),
            child: Column(
              children: [
                Icon(Icons.album_outlined, size: 52, color: theme.textMuted),
                const SizedBox(height: 12),
                Text("No albums found for \"${_searchController.text}\"", style: ArgonTypography.sectionTitleOf(context)),
                const SizedBox(height: 6),
                Text("Try searching the album title or artist name", style: ArgonTypography.bodyOf(context)),
              ],
            ),
          ),
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text("Albums (${albums.length})", style: ArgonTypography.sectionTitleOf(context)),
          const SizedBox(height: 14),
          LayoutBuilder(
            builder: (context, constraints) {
              final cols = constraints.maxWidth > 950 ? 5 : (constraints.maxWidth > 650 ? 4 : (constraints.maxWidth > 400 ? 3 : 2));
              return GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: cols,
                  crossAxisSpacing: 14,
                  mainAxisSpacing: 14,
                  childAspectRatio: 0.76,
                ),
                itemCount: albums.length,
                itemBuilder: (context, index) => _buildAlbumResultCard(albums[index], isGrid: true),
              );
            },
          ),
        ],
      );
    }

    if (_activeTab == 'Artists') {
      if (artists.isEmpty) {
        return Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 48),
            child: Text("No artists found for \"${_searchController.text}\"", style: ArgonTypography.bodyOf(context)),
          ),
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text("Artists (${artists.length})", style: ArgonTypography.sectionTitleOf(context)),
          const SizedBox(height: 14),
          LayoutBuilder(
            builder: (context, constraints) {
              final cols = constraints.maxWidth > 950 ? 5 : (constraints.maxWidth > 650 ? 4 : (constraints.maxWidth > 400 ? 3 : 2));
              return GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: cols,
                  crossAxisSpacing: 14,
                  mainAxisSpacing: 14,
                  childAspectRatio: 0.82,
                ),
                itemCount: artists.length,
                itemBuilder: (context, index) => _buildArtistResultCard(artists[index], isGrid: true),
              );
            },
          ),
        ],
      );
    }

    if (_activeTab == 'Playlists') {
      if (playlists.isEmpty) {
        return Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 48),
            child: Text("No playlists found for \"${_searchController.text}\"", style: ArgonTypography.bodyOf(context)),
          ),
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text("Playlists (${playlists.length})", style: ArgonTypography.sectionTitleOf(context)),
          const SizedBox(height: 14),
          LayoutBuilder(
            builder: (context, constraints) {
              final cols = constraints.maxWidth > 950 ? 5 : (constraints.maxWidth > 650 ? 4 : (constraints.maxWidth > 400 ? 3 : 2));
              return GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: cols,
                  crossAxisSpacing: 14,
                  mainAxisSpacing: 14,
                  childAspectRatio: 0.76,
                ),
                itemCount: playlists.length,
                itemBuilder: (context, index) => _buildPlaylistResultCard(playlists[index], isGrid: true),
              );
            },
          ),
        ],
      );
    }

    if (_activeTab == 'Lyrics') {
      if (lyricMatches.isEmpty) {
        return Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 48),
            child: Column(
              children: [
                Icon(Icons.lyrics_outlined, size: 52, color: theme.textMuted),
                const SizedBox(height: 12),
                Text(
                  "No lyric matches found for \"${_searchController.text}\"",
                  style: ArgonTypography.sectionTitleOf(context),
                ),
                const SizedBox(height: 6),
                Text(
                  "Try typing 3 or more words from a verse or chorus",
                  style: ArgonTypography.bodyOf(context),
                ),
              ],
            ),
          ),
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          buildDidYouMeanBanner(),
          Text("Matched by Lyrics (${lyricMatches.length})", style: ArgonTypography.sectionTitleOf(context)),
          const SizedBox(height: 12),
          Column(
            children: lyricMatches.map((m) => _buildLyricMatchTile(m)).toList(),
          ),
        ],
      );
    }

    if (_activeTab == 'Videos') {
      if (videos.isEmpty) {
        return Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 48),
            child: Text("No videos found for \"${_searchController.text}\"", style: ArgonTypography.bodyOf(context)),
          ),
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          buildDidYouMeanBanner(),
          Text("Videos (${videos.length})", style: ArgonTypography.sectionTitleOf(context)),
          const SizedBox(height: 12),
          Column(
            children: videos.map((v) => _buildVideoResultTile(v)).toList(),
          ),
        ],
      );
    }

    final topResult = _activeTab == 'All'
        ? SearchRelevanceRanker.pickTopResult(
            _lastSearchQuery.isNotEmpty ? _lastSearchQuery : _searchController.text,
            r,
          )
        : null;
    final topTrack = topResult?.track;
    final songList = _activeTab == 'Songs'
        ? tracks
        : (topTrack != null
            ? tracks.where((t) => t.id != topTrack.id).take(6).toList()
            : tracks.take(6).toList());

    Widget buildSongsSection() {
      if (songList.isEmpty) return const SizedBox.shrink();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text("Songs", style: ArgonTypography.sectionTitleOf(context)),
          const SizedBox(height: 12),
          Column(
            children: songList.map((track) => _buildTrackResultTile(track)).toList(),
          ),
          const SizedBox(height: 28),
        ],
      );
    }

    Widget buildAlbumsSection() {
      if (albums.isEmpty) return const SizedBox.shrink();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text("Albums", style: ArgonTypography.sectionTitleOf(context)),
              const Spacer(),
              if (albums.length > 3)
                TextButton(
                  onPressed: () => setState(() => _activeTab = 'Albums'),
                  child: Text('See all', style: TextStyle(color: theme.accent, fontSize: 12, fontWeight: FontWeight.w600)),
                ),
            ],
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 215,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: albums.length,
              separatorBuilder: (context, _) => const SizedBox(width: 16),
              itemBuilder: (context, index) => _buildAlbumResultCard(albums[index]),
            ),
          ),
          const SizedBox(height: 28),
        ],
      );
    }

    Widget buildArtistsSection() {
      if (artists.isEmpty) return const SizedBox.shrink();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text("Artists", style: ArgonTypography.sectionTitleOf(context)),
              const Spacer(),
              if (artists.length > 3)
                TextButton(
                  onPressed: () => setState(() => _activeTab = 'Artists'),
                  child: Text('See all', style: TextStyle(color: theme.accent, fontSize: 12, fontWeight: FontWeight.w600)),
                ),
            ],
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 185,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: artists.length,
              separatorBuilder: (context, _) => const SizedBox(width: 16),
              itemBuilder: (context, index) => _buildArtistResultCard(artists[index]),
            ),
          ),
          const SizedBox(height: 28),
        ],
      );
    }

    Widget buildPlaylistsSection() {
      if (playlists.isEmpty) return const SizedBox.shrink();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text("Playlists", style: ArgonTypography.sectionTitleOf(context)),
              const Spacer(),
              if (playlists.length > 3)
                TextButton(
                  onPressed: () => setState(() => _activeTab = 'Playlists'),
                  child: Text('See all', style: TextStyle(color: theme.accent, fontSize: 12, fontWeight: FontWeight.w600)),
                ),
            ],
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 215,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: playlists.length,
              separatorBuilder: (context, _) => const SizedBox(width: 16),
              itemBuilder: (context, index) => _buildPlaylistResultCard(playlists[index]),
            ),
          ),
        ],
      );
    }

    Widget buildVideosSection() {
      if (videos.isEmpty) return const SizedBox.shrink();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 28),
          Row(
            children: [
              Text("Videos", style: ArgonTypography.sectionTitleOf(context)),
              const Spacer(),
              if (videos.length > 3)
                TextButton(
                  onPressed: () => setState(() => _activeTab = 'Videos'),
                  child: Text('See all', style: TextStyle(color: theme.accent, fontSize: 12, fontWeight: FontWeight.w600)),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Column(
            children: videos.take(4).map((v) => _buildVideoResultTile(v)).toList(),
          ),
        ],
      );
    }

    if (_activeTab == 'Songs') {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          buildDidYouMeanBanner(),
          buildSongsSection(),
        ],
      );
    }

    // Order All-tab sections so Artist or Album searches prioritize Artists/Albums above Songs
    final orderedSections = <Widget>[];
    if (topResult?.type == SearchTopResultType.artist) {
      orderedSections.addAll([
        buildArtistsSection(),
        buildAlbumsSection(),
        buildSongsSection(),
        buildPlaylistsSection(),
        buildVideosSection(),
      ]);
    } else if (topResult?.type == SearchTopResultType.album) {
      orderedSections.addAll([
        buildAlbumsSection(),
        buildSongsSection(),
        buildArtistsSection(),
        buildPlaylistsSection(),
        buildVideosSection(),
      ]);
    } else {
      orderedSections.addAll([
        buildSongsSection(),
        buildAlbumsSection(),
        buildArtistsSection(),
        buildPlaylistsSection(),
        buildVideosSection(),
      ]);
    }

    Widget buildLyricsSection() {
      if (lyricMatches.isEmpty) return const SizedBox.shrink();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.lyrics_rounded, size: 18, color: theme.accent),
              const SizedBox(width: 8),
              Text("Matched by Lyrics", style: ArgonTypography.sectionTitleOf(context)),
              const Spacer(),
              if (lyricMatches.length > 2)
                TextButton(
                  onPressed: () => setState(() => _activeTab = 'Lyrics'),
                  child: Text('See all', style: TextStyle(color: theme.accent, fontSize: 12, fontWeight: FontWeight.w600)),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Column(
            children: lyricMatches.take(3).map((m) => _buildLyricMatchTile(m)).toList(),
          ),
          const SizedBox(height: 24),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        buildDidYouMeanBanner(),
        if (lyricMatches.isNotEmpty) buildLyricsSection(),
        if (topResult != null) ...[
          Text("Top result", style: ArgonTypography.sectionTitleOf(context)),
          const SizedBox(height: 12),
          _buildTopResultCard(topResult),
          const SizedBox(height: 28),
        ],
        ...orderedSections,
      ],
    );
  }

  Widget _buildLyricMatchTile(LyricMatchResult m) {
    final track = m.track;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: theme.surfaceCard.withValues(alpha: theme.isLight ? 0.85 : 0.65),
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () {
            final query = _searchController.text.trim();
            if (query.isNotEmpty) AppSettings().addRecentSearch(query);
            widget.controller.playTrackItem(track);
          },
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: theme.borderSubtle, width: 0.9),
            ),
            child: Row(
              children: [
                ArgonArtworkImage(
                  url: track.coverUrl,
                  width: 56,
                  height: 56,
                  targetResolution: 256,
                  borderRadius: BorderRadius.circular(10),
                  fallbackIcon: Icons.music_note_rounded,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: theme.accent.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              m.sourceLabel.toUpperCase(),
                              style: TextStyle(
                                fontSize: 9.5,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.6,
                                color: theme.accent,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              track.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 14.5,
                                color: theme.textPrimary,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        track.artistName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12.5, color: theme.textSecondary),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '“${m.matchedSnippet}”',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          fontStyle: FontStyle.italic,
                          color: theme.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Icon(Icons.play_circle_filled_rounded, color: theme.accent, size: 32),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTopResultCard(SearchTopResult topResult) {
    if (topResult.type == SearchTopResultType.artist && topResult.artist != null) {
      final artist = topResult.artist!;
      return GlassContainer(
        padding: const EdgeInsets.all(16),
        borderRadius: ArgonRadii.radiusLg,
        onTap: () {
          final query = _searchController.text.trim();
          if (query.isNotEmpty) AppSettings().addRecentSearch(query);
          widget.onOpenDetail?.call(artist);
        },
        child: Row(
          children: [
            ClipOval(
              child: ArgonArtworkImage(
                url: artist.avatarUrl,
                width: 84,
                height: 84,
                targetResolution: 400,
                borderRadius: BorderRadius.circular(42),
                fallbackIcon: Icons.person_rounded,
                showGlassBorder: true,
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: theme.accent.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      'TOP RESULT • ARTIST',
                      style: TextStyle(
                        fontFamily: ArgonTypography.fontFamily,
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.8,
                        color: theme.accent,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    artist.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: ArgonTypography.fontFamily,
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      color: theme.textPrimary,
                    ),
                  ),
                  if ((artist.description ?? '').isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      artist.description!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: ArgonTypography.fontFamily,
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        color: theme.textSecondary,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 12),
            FloatingActionButton.small(
              heroTag: 'search_top_result_artist_${artist.id}',
              backgroundColor: theme.accent,
              foregroundColor: theme.playButtonForeground,
              onPressed: () {
                final query = _searchController.text.trim();
                if (query.isNotEmpty) AppSettings().addRecentSearch(query);
                widget.onOpenDetail?.call(artist);
              },
              child: const Icon(Icons.arrow_forward_rounded, size: 22),
            ),
          ],
        ),
      );
    }

    if (topResult.type == SearchTopResultType.album && topResult.album != null) {
      final album = topResult.album!;
      return GlassContainer(
        padding: const EdgeInsets.all(16),
        borderRadius: ArgonRadii.radiusLg,
        onTap: () {
          final query = _searchController.text.trim();
          if (query.isNotEmpty) AppSettings().addRecentSearch(query);
          widget.onOpenDetail?.call(album);
        },
        child: Row(
          children: [
            ArgonArtworkImage(
              url: album.coverUrl,
              width: 84,
              height: 84,
              targetResolution: 400,
              borderRadius: BorderRadius.circular(12),
              fallbackIcon: Icons.album_rounded,
              showGlassBorder: true,
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: theme.accent.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      'TOP RESULT • ${(album.albumType ?? 'ALBUM').toUpperCase()}',
                      style: TextStyle(
                        fontFamily: ArgonTypography.fontFamily,
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.8,
                        color: theme.accent,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    album.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: ArgonTypography.fontFamily,
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      color: theme.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    album.releaseYear != null
                        ? '${album.artistName} • ${album.releaseYear}'
                        : album.artistName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: ArgonTypography.fontFamily,
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      color: theme.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            FloatingActionButton.small(
              heroTag: 'search_top_result_album_${album.id}',
              backgroundColor: theme.accent,
              foregroundColor: theme.playButtonForeground,
              onPressed: () {
                final query = _searchController.text.trim();
                if (query.isNotEmpty) AppSettings().addRecentSearch(query);
                widget.onOpenDetail?.call(album);
              },
              child: const Icon(Icons.play_arrow_rounded, size: 24),
            ),
          ],
        ),
      );
    }

    final track = topResult.track!;
    final isCurrent = widget.controller.currentTrack?.id == track.id;
    return GlassContainer(
      padding: const EdgeInsets.all(16),
      borderRadius: ArgonRadii.radiusLg,
      onTap: () {
        final query = _searchController.text.trim();
        if (query.isNotEmpty) {
          AppSettings().addRecentSearch(query);
        }
        if (isCurrent) {
          widget.controller.togglePlayPause();
        } else {
          widget.controller.playTrackItem(track);
        }
      },
      child: Row(
        children: [
          ArgonArtworkImage(
            url: track.coverUrl,
            width: 84,
            height: 84,
            targetResolution: 400,
            borderRadius: BorderRadius.circular(12),
            showGlassBorder: true,
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: theme.accent.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    'TOP RESULT • SONG',
                    style: TextStyle(
                      fontFamily: ArgonTypography.fontFamily,
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.8,
                      color: theme.accent,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  track.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: ArgonTypography.fontFamily,
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    color: theme.textPrimary,
                  ),
                ),
                const SizedBox(height: 4),
                ClickableArtistText(
                  rawArtistString: track.artistName,
                  style: TextStyle(
                    fontFamily: ArgonTypography.fontFamily,
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: theme.textSecondary,
                  ),
                  onArtistTap: (artist) => widget.onOpenDetail?.call(
                    Artist(id: '', name: artist, sourceProviderId: 'youtube'),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          FloatingActionButton.small(
            heroTag: 'search_top_result_play_${track.id}',
            backgroundColor: theme.accent,
            foregroundColor: theme.playButtonForeground,
            onPressed: () {
              if (isCurrent) {
                widget.controller.togglePlayPause();
              } else {
                widget.controller.playTrackItem(track);
              }
            },
            child: Icon(
              (isCurrent && widget.controller.isPlaying)
                  ? Icons.pause_rounded
                  : Icons.play_arrow_rounded,
              size: 24,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildVideoResultTile(Track video) {
    final subtitleParts = <String>[
      video.artistName,
      if (video.durationMs > 0) video.formattedDuration,
    ];
    return GlassContainer(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      borderRadius: ArgonRadii.radiusMd,
      onTap: () {
        AppSettings().addRecentSearchEntry(
          title: video.title,
          subtitle: video.artistName,
          coverUrl: video.coverUrl ?? '',
          kind: 'song',
          id: video.id,
          query: video.title,
        );
        if (widget.controller.currentTrack?.id != video.id) {
          widget.controller.playTrackItem(video);
        } else if (!widget.controller.isPlaying) {
          widget.controller.togglePlayPause();
        }
        widget.controller.requestOpenMusicVideo();
      },
      child: Row(
        children: [
          ArgonArtworkImage(
            url: video.coverUrl,
            width: 72,
            height: 44,
            borderRadius: BorderRadius.circular(8),
            showGlassBorder: true,
            fallbackIcon: Icons.ondemand_video_rounded,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  video.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: ArgonTypography.fontFamily,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: theme.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitleParts.join(' • '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: ArgonTypography.fontFamily,
                    fontSize: 12,
                    color: theme.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: theme.accent.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Text(
              'VIDEO',
              style: TextStyle(
                fontSize: 9,
                fontWeight: FontWeight.w800,
                color: theme.accent,
              ),
            ),
          ),
          const SizedBox(width: 6),
          IconButton(
            icon: Icon(Icons.more_vert_rounded, color: theme.textMuted, size: 20),
            tooltip: "More options",
            onPressed: () => TrackContextMenu.show(context, controller: widget.controller, track: video),
          ),
        ],
      ),
    );
  }

  Widget _buildTrackResultTile(Track track) {
    return SwipeableTrackRow(
      track: track,
      controller: widget.controller,
      borderRadius: ArgonRadii.radiusMd,
      backgroundMargin: const EdgeInsets.only(bottom: 8),
      child: GlassContainer(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      borderRadius: ArgonRadii.radiusMd,
      onTap: () {
        AppSettings().addRecentSearchEntry(
          title: track.title,
          subtitle: track.artistName,
          coverUrl: track.coverUrl ?? '',
          kind: 'song',
          id: track.id,
          query: track.title,
        );
        if (widget.controller.currentTrack?.id == track.id) {
          widget.controller.togglePlayPause();
        } else {
          widget.controller.playTrackItem(track);
        }
      },
      child: Row(
        children: [
          ArgonArtworkImage(
            url: track.coverUrl,
            width: 44,
            height: 44,
            borderRadius: BorderRadius.circular(8),
            showGlassBorder: true,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        track.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontFamily: ArgonTypography.fontFamily, fontSize: 14, fontWeight: FontWeight.w600, color: theme.textPrimary),
                      ),
                    ),
                    OfflineBadge(trackId: track.id),
                  ],
                ),
                const SizedBox(height: 2),
                Row(
                  children: [
                    Flexible(
                      child: ClickableArtistText(
                        rawArtistString: track.artistName,
                        style: TextStyle(fontFamily: ArgonTypography.fontFamily, fontSize: 12, color: theme.textSecondary),
                        onArtistTap: (artist) => widget.onOpenDetail?.call(Artist(id: '', name: artist, sourceProviderId: 'youtube')),
                      ),
                    ),
                    if (track.albumName.isNotEmpty && track.albumName != '-' && !track.albumName.toLowerCase().contains('streaming')) ...[
                      Text(" • ", style: TextStyle(fontFamily: ArgonTypography.fontFamily, fontSize: 12, color: theme.textMuted)),
                      Flexible(
                        child: InkWell(
                          onTap: () => widget.onOpenDetail?.call(Album(
                            id: track.albumName,
                            title: track.albumName,
                            artistName: track.artistName,
                            coverUrl: track.coverUrl,
                            sourceProviderId: track.sourceProviderId,
                          )),
                          child: Text(
                            track.albumName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: ArgonTypography.fontFamily,
                              fontSize: 12,
                              color: theme.textSecondary,
                              decoration: TextDecoration.underline,
                              decorationColor: theme.textMuted,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
          // Lossless Badge
          if (track.isLossless)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: theme.accent.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(4),
                border: Border.all(
                  color: theme.accent.withValues(alpha: 0.4),
                  width: 1,
                ),
              ),
              child: Text(
                "LOSSLESS",
                style: TextStyle(
                  fontSize: 9,
                  fontWeight: FontWeight.w800,
                  color: theme.accent,
                ),
              ),
            ),
          const SizedBox(width: 8),
          IconButton(
            icon: Icon(Icons.more_vert_rounded, color: theme.textMuted, size: 20),
            tooltip: "More options",
            onPressed: () => TrackContextMenu.show(context, controller: widget.controller, track: track),
          ),
          ListenableBuilder(
            listenable: widget.controller,
            builder: (context, _) {
              final isThisTrack = widget.controller.currentTrack?.id == track.id;
              final isTrackPlaying = isThisTrack && widget.controller.isPlaying;
              return IconButton(
                icon: Icon(
                  isTrackPlaying ? Icons.pause_circle_filled_rounded : Icons.play_circle_filled_rounded,
                  color: theme.accent,
                  size: 30,
                ),
                tooltip: isTrackPlaying ? "Pause" : "Play",
                onPressed: () {
                  final query = _searchController.text.trim();
                  if (query.isNotEmpty) {
                    AppSettings().addRecentSearch(query);
                  }
                  if (isThisTrack) {
                    widget.controller.togglePlayPause();
                  } else {
                    widget.controller.playTrackItem(track);
                  }
                },
              );
            },
          ),
        ],
      ),
      ),
    );
  }

  Widget _buildAlbumResultCard(Album album, {bool isGrid = false}) {
    final subtitle = album.releaseYear != null
        ? '${album.artistName} • ${album.releaseYear}'
        : album.artistName;
    return GlassContainer(
      width: isGrid ? null : 144,
      padding: const EdgeInsets.all(12),
      borderRadius: ArgonRadii.radiusLg,
      onTap: () {
        AppSettings().addRecentSearchEntry(
          title: album.title,
          subtitle: 'Album • ${album.artistName}',
          coverUrl: album.coverUrl ?? '',
          kind: 'album',
          id: album.id,
          query: album.title,
        );
        widget.onOpenDetail?.call(album);
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (isGrid)
            Expanded(
              child: ArgonArtworkImage(
                url: album.coverUrl,
                width: double.infinity,
                height: double.infinity,
                targetResolution: 400,
                borderRadius: BorderRadius.circular(12),
                showGlassBorder: true,
                fallbackIcon: Icons.album_rounded,
              ),
            )
          else
            ArgonArtworkImage(
              url: album.coverUrl,
              width: 120,
              height: 120,
              targetResolution: 400,
              borderRadius: BorderRadius.circular(12),
              showGlassBorder: true,
              fallbackIcon: Icons.album_rounded,
            ),
          const SizedBox(height: 10),
          Text(
            album.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13, color: theme.textPrimary),
          ),
          const SizedBox(height: 2),
          Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11, color: theme.textSecondary),
          ),
        ],
      ),
    );
  }

  Widget _buildPlaylistResultCard(Playlist playlist, {bool isGrid = false}) {
    return GlassContainer(
      width: isGrid ? null : 144,
      padding: const EdgeInsets.all(12),
      borderRadius: ArgonRadii.radiusLg,
      onTap: () {
        AppSettings().addRecentSearchEntry(
          title: playlist.title,
          subtitle: playlist.ownerName ?? 'Playlist',
          coverUrl: playlist.coverUrl ?? '',
          kind: 'playlist',
          id: playlist.id,
          query: playlist.title,
        );
        widget.onOpenDetail?.call(playlist);
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (isGrid)
            Expanded(
              child: ArgonArtworkImage(
                url: playlist.coverUrl,
                width: double.infinity,
                height: double.infinity,
                targetResolution: 400,
                borderRadius: BorderRadius.circular(12),
                showGlassBorder: true,
                fallbackIcon: Icons.queue_music_rounded,
              ),
            )
          else
            ArgonArtworkImage(
              url: playlist.coverUrl,
              width: 120,
              height: 120,
              targetResolution: 400,
              borderRadius: BorderRadius.circular(12),
              showGlassBorder: true,
              fallbackIcon: Icons.queue_music_rounded,
            ),
          const SizedBox(height: 10),
          Text(
            playlist.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13, color: theme.textPrimary),
          ),
          const SizedBox(height: 2),
          Text(
            playlist.ownerName ?? 'Playlist',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11, color: theme.textSecondary),
          ),
        ],
      ),
    );
  }

  Widget _buildArtistResultCard(Artist artist, {bool isGrid = false}) {
    return GlassContainer(
      useBackdropFilter: false,
      width: isGrid ? null : 130,
      padding: const EdgeInsets.all(12),
      borderRadius: ArgonRadii.radiusLg,
      onTap: () {
        AppSettings().addRecentSearchEntry(
          title: artist.name,
          subtitle: (artist.description?.isNotEmpty == true)
              ? 'Artist • ${artist.description}'
              : 'Artist',
          coverUrl: artist.avatarUrl ?? '',
          kind: 'artist',
          id: artist.id,
          query: artist.name,
        );
        widget.onOpenDetail?.call(artist);
      },
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          ArgonArtworkImage(
            url: artist.avatarUrl,
            width: 88,
            height: 88,
            borderRadius: BorderRadius.circular(44),
            showGlassBorder: true,
            fallbackIcon: Icons.person_rounded,
          ),
          const SizedBox(height: 10),
          Text(
            artist.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13, color: theme.textPrimary),
          ),
          const SizedBox(height: 2),
          Text("Artist", style: TextStyle(fontSize: 11, color: theme.textMuted)),
        ],
      ),
    );
  }

  Widget _buildBrowseCategories() {
    final recentEntries = AppSettings().recentSearchHistory;
    final legacyRecent = AppSettings().recentSearches;
    final displayEntries = recentEntries.isNotEmpty
        ? recentEntries
        : legacyRecent
            .map((q) => <String, dynamic>{
                  'title': q,
                  'subtitle': 'Search query',
                  'coverUrl': '',
                  'kind': 'query',
                  'id': '',
                  'query': q,
                })
            .toList();
    final suggestions = _personalizedSuggestions.isNotEmpty
        ? _personalizedSuggestions
        : const [
            "Top Hits Today",
            "Late Night Drive",
            "Indie Discovery",
            "Acoustic Sessions",
            "Trending Global",
            "Chill Vibes",
            "Workout Energy",
            "New Releases",
          ];

    final categories = [
      {"name": "Electronic & House", "color": const Color(0xFF2E3440)},
      {"name": "Chill & Lo-Fi", "color": const Color(0xFF3B4252)},
      {"name": "Hip-Hop & Trap", "color": const Color(0xFF434C5E)},
      {"name": "Rock & Alternative", "color": const Color(0xFF4C566A)},
      {"name": "Jazz & Acoustic", "color": const Color(0xFF374151)},
      {"name": "Ambient & Classical", "color": const Color(0xFF1F2937)},
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Recent Searches (rich list matching Search History layout)
        if (displayEntries.isNotEmpty) ...[
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text("Recent searches", style: ArgonTypography.sectionTitleOf(context)),
              TextButton(
                onPressed: () {
                  setState(() {
                    AppSettings().clearRecentSearches();
                  });
                },
                child: Text(
                  "Clear",
                  style: TextStyle(
                    color: theme.textSecondary,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ListView.separated(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: displayEntries.length,
            separatorBuilder: (_, __) => const SizedBox(height: 4),
            itemBuilder: (context, idx) {
              final entry = displayEntries[idx];
              final title = (entry['title'] ?? '').toString();
              final subtitle = (entry['subtitle'] ?? '').toString();
              final coverUrl = (entry['coverUrl'] ?? '').toString();
              final kind = (entry['kind'] ?? 'query').toString();
              final id = (entry['id'] ?? '').toString();
              final query = (entry['query'] ?? title).toString();
              final isArtist = kind == 'artist';

              return InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () {
                  if (isArtist && id.isNotEmpty) {
                    widget.onOpenDetail?.call(Artist(
                      id: id,
                      name: title,
                      avatarUrl: coverUrl.isNotEmpty ? coverUrl : null,
                      description: subtitle,
                      sourceProviderId: 'youtube',
                    ));
                  } else if (kind == 'album' && id.isNotEmpty) {
                    widget.onOpenDetail?.call(Album(
                      id: id,
                      title: title,
                      artistName: subtitle.replaceFirst('Album • ', ''),
                      coverUrl: coverUrl.isNotEmpty ? coverUrl : null,
                      sourceProviderId: 'youtube',
                    ));
                  } else if (kind == 'song' && id.isNotEmpty) {
                    widget.controller.playTrackItem(Track(
                      id: id,
                      title: title,
                      artistName: subtitle.isNotEmpty ? subtitle : 'Unknown Artist',
                      albumName: '',
                      durationMs: 0,
                      coverUrl: coverUrl.isNotEmpty ? coverUrl : null,
                      sourceProviderId: 'youtube',
                    ));
                  } else {
                    _searchController.text = query;
                    _performSearch(query, saveToRecent: false);
                  }
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
                  child: Row(
                    children: [
                      if (coverUrl.isNotEmpty)
                        ClipRRect(
                          borderRadius: BorderRadius.circular(isArtist ? 24 : 8),
                          child: ArgonArtworkImage(
                            url: coverUrl,
                            width: 48,
                            height: 48,
                            targetResolution: 200,
                            borderRadius: BorderRadius.circular(isArtist ? 24 : 8),
                            showDepthShadow: false,
                            showGlassBorder: false,
                            fallbackIcon: isArtist ? Icons.person_rounded : Icons.music_note_rounded,
                          ),
                        )
                      else
                        Container(
                          width: 48,
                          height: 48,
                          decoration: BoxDecoration(
                            color: theme.surfaceCard,
                            borderRadius: BorderRadius.circular(isArtist ? 24 : 8),
                            border: Border.all(color: theme.borderSubtle),
                          ),
                          child: Icon(
                            isArtist ? Icons.person_rounded : Icons.history_rounded,
                            size: 20,
                            color: theme.accent,
                          ),
                        ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: ArgonTypography.fontFamily,
                                fontSize: 14.5,
                                fontWeight: FontWeight.w600,
                                color: theme.textPrimary,
                              ),
                            ),
                            if (subtitle.isNotEmpty) ...[
                              const SizedBox(height: 2),
                              Text(
                                subtitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontFamily: ArgonTypography.fontFamily,
                                  fontSize: 12.5,
                                  color: theme.textSecondary,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      IconButton(
                        icon: Icon(Icons.close_rounded, size: 18, color: theme.textMuted),
                        onPressed: () {
                          setState(() {
                            if (recentEntries.isNotEmpty) {
                              AppSettings().removeRecentSearchEntryAt(idx);
                            } else {
                              AppSettings().removeRecentSearch(title);
                            }
                          });
                        },
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 24),
        ],

        // Trending Suggestions
        Text("Suggested Searches", style: ArgonTypography.sectionTitleOf(context)),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: suggestions.map((sug) {
            return ActionChip(
              backgroundColor: theme.surfaceElevated,
              side: BorderSide(color: theme.borderLight),
              avatar: Icon(Icons.trending_up_rounded, size: 16, color: theme.accent),
              label: Text(sug, style: TextStyle(color: theme.textPrimary, fontSize: 12)),
              onPressed: () {
                _searchController.text = sug;
                _performSearch(sug);
              },
            );
          }).toList(),
        ),
        const SizedBox(height: 28),

        Row(
          children: [
            Expanded(
              child: Text(
                "Explore Genres & Styles",
                style: ArgonTypography.sectionTitleOf(context),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            TextButton(
              key: const Key('search_browse_all_genres_button'),
              onPressed: () {
                Navigator.of(context).push(
                  ArgonFluidRoute(
                    builder: (_) => GenreBrowseScreen(
                      controller: widget.controller,
                      onOpenDetail: widget.onOpenDetail,
                    ),
                  ),
                );
              },
              child: Text(
                "Browse all",
                style: TextStyle(
                  color: theme.accent,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        LayoutBuilder(
          builder: (context, constraints) {
            final crossAxisCount = constraints.maxWidth > 650 ? 3 : 2;
            return GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: crossAxisCount,
                crossAxisSpacing: 12,
                mainAxisSpacing: 12,
                childAspectRatio: crossAxisCount == 3 ? 1.85 : 1.65,
              ),
              itemCount: categories.length,
              itemBuilder: (context, index) {
                final cat = categories[index];
                final genreName = cat["name"] as String;
                final thumbUrl = cat["thumbnailUrl"] as String?;
                return DuotoneGenreCoverCard(
                  title: genreName,
                  thumbnailUrl: thumbUrl,
                  onTap: () {
                    Navigator.of(context).push(
                      ArgonFluidRoute(
                        builder: (_) => GenreScreen(
                          controller: widget.controller,
                          genreTitle: genreName,
                          onOpenDetail: widget.onOpenDetail,
                        ),
                      ),
                    );
                  },
                );
              },
            );
          },
        ),
  ],
    );
  }
}
