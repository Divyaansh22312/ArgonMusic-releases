import 'dart:async';
import 'package:flutter/material.dart';

import '../../core/settings/app_settings.dart';
import '../../core/theme/argon_theme.dart';
import '../../core/theme/argon_typography.dart';
import '../../core/widgets/argon_artwork.dart';
import '../../core/widgets/argon_motion_widgets.dart';
import '../../domain/models/genre_models.dart';
import '../../domain/models/music_models.dart';
import '../../domain/providers/youtube_music_provider.dart';
import '../controllers/player_controller.dart';
import '../shell/page_transition.dart';
import '../widgets/explore/duotone_genre_card.dart';
import '../widgets/explore/guess_the_track_widget.dart';
import 'genre_screen.dart';
import 'genre_universe_screen.dart';

/// Explore screen showing ONLY genres, moods and languages per PATCH_BUGS Part 4.
/// Trending, new music videos, charts, and video shelves are removed from Explore
/// and moved to Home.
class ExploreScreen extends StatefulWidget {
  final PlayerController controller;
  final ValueChanged<dynamic>? onOpenDetail;

  const ExploreScreen({
    super.key,
    required this.controller,
    this.onOpenDetail,
  });

  @override
  State<ExploreScreen> createState() => _ExploreScreenState();
}

class _ExploreScreenState extends State<ExploreScreen> {
  static List<GenreItem>? _cachedGenres;
  static List<String>? _cachedUserGenres;
  static List<String>? _cachedTopArtists;
  static final Map<String, List<Playlist>> _sharedMoodMixCache = {};
  static DateTime? _lastExploreFetch;

  bool _isLoading = true;
  List<GenreItem> _allGenres = [];
  List<String> _userGenres = [];
  List<String> _topArtists = [];
  String _searchFilter = '';
  String _selectedSectionTab = 'All';
  String _selectedMoodMix = 'Chill';
  bool _isLoadingMoodMixes = false;
  Map<String, List<Playlist>> get _moodMixCache => _sharedMoodMixCache;

  static const List<({String label, IconData icon, Color tint, String query})> _moodMixTabs = [
    (label: 'Chill', icon: Icons.spa_rounded, tint: Color(0xFF38BDF8), query: 'chill mix music playlist'),
    (label: 'Energize', icon: Icons.bolt_rounded, tint: Color(0xFFF59E0B), query: 'energize upbeat hits playlist'),
    (label: 'Commute', icon: Icons.directions_car_rounded, tint: Color(0xFF10B981), query: 'commute drive music mix playlist'),
    (label: 'Focus', icon: Icons.center_focus_strong_rounded, tint: Color(0xFF818CF8), query: 'deep focus instrumental study playlist'),
    (label: 'Workout', icon: Icons.fitness_center_rounded, tint: Color(0xFFEF4444), query: 'workout gym high energy playlist'),
    (label: 'Romance', icon: Icons.favorite_rounded, tint: Color(0xFFEC4899), query: 'romantic love songs mix playlist'),
    (label: 'Party', icon: Icons.celebration_rounded, tint: Color(0xFFA855F7), query: 'party dance hits mix playlist'),
    (label: 'Feel Good', icon: Icons.wb_sunny_rounded, tint: Color(0xFFF97316), query: 'feel good happy songs playlist'),
    (label: 'Sad', icon: Icons.water_drop_rounded, tint: Color(0xFF64748B), query: 'sad acoustic mellow songs playlist'),
    (label: 'Sleep', icon: Icons.bedtime_rounded, tint: Color(0xFF6366F1), query: 'sleep ambient relaxing music playlist'),
  ];

  final List<String> _tabs = const [
    'All',
    'Popular genres',
    'Your genres',
    'Moods and activities',
    'Languages and regions',
    'All genres',
  ];

  static const List<String> _popularKeywords = [
    'pop', 'hip-hop', 'hip hop', 'rap', 'rock', 'electronic', 'dance', 'edm',
    'indie', 'r&b', 'soul', 'bollywood', 'indian', 'punjabi', 'chill', 'lo-fi',
    'workout', 'focus', 'latin', 'k-pop', 'jazz',
  ];

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadMoodMixPlaylists(String moodLabel) async {
    if (_moodMixCache.containsKey(moodLabel)) {
      if (mounted) {
        setState(() {
          _selectedMoodMix = moodLabel;
          _isLoadingMoodMixes = false;
        });
      }
      return;
    }
    if (mounted) {
      setState(() {
        _selectedMoodMix = moodLabel;
        _isLoadingMoodMixes = true;
      });
    }
    try {
      final ytm = widget.controller.repository.youtubeProvider;
      List<Playlist> playlists = [];
      // First try matching an authentic YouTube Music Mood category if params are available
      final matchingGenre = _allGenres.where(
        (g) => g.title.toLowerCase().trim() == moodLabel.toLowerCase().trim() && g.params.isNotEmpty,
      );
      if (matchingGenre.isNotEmpty) {
        try {
          final details = await ytm.getGenreCategoryPage(
            matchingGenre.first.params,
            genreName: moodLabel,
          );
          playlists = details.playlists;
        } catch (_) {}
      }
      if (playlists.length < 4) {
        final tabDef = _moodMixTabs.firstWhere(
          (m) => m.label == moodLabel,
          orElse: () => _moodMixTabs.first,
        );
        // Personalize mood query with user's active genre or top artist when available
        String personalizedQuery = tabDef.query;
        final dayIdx = DateTime.now().day;
        if (_userGenres.isNotEmpty) {
          final g = _userGenres[dayIdx % _userGenres.length];
          personalizedQuery = '$moodLabel $g mix playlist';
        } else if (_topArtists.isNotEmpty) {
          final a = _topArtists[dayIdx % _topArtists.length];
          personalizedQuery = '$a $moodLabel mix playlist';
        }

        final seen = playlists.map((p) => p.id).toSet();
        if (personalizedQuery != tabDef.query) {
          try {
            final pRes = await ytm.search(personalizedQuery);
            for (final p in pRes.playlists) {
              if (p.title.trim().isNotEmpty && seen.add(p.id)) {
                playlists.add(p);
              }
            }
          } catch (_) {}
        }
        if (playlists.length < 6) {
          final res = await ytm.search(tabDef.query);
          for (final p in res.playlists) {
            if (p.title.trim().isNotEmpty && seen.add(p.id)) {
              playlists.add(p);
            }
          }
        }
      }
      _moodMixCache[moodLabel] = playlists.take(14).toList();
    } catch (_) {
      _moodMixCache[moodLabel] = const [];
    }
    if (mounted && _selectedMoodMix == moodLabel) {
      setState(() => _isLoadingMoodMixes = false);
    }
  }

  Future<void> _loadData({bool forceRefresh = false}) async {
    // Reuse fresh in-memory cache to eliminate redundant network bursts & jank
    if (!forceRefresh &&
        _cachedGenres != null &&
        _cachedGenres!.isNotEmpty &&
        _lastExploreFetch != null &&
        DateTime.now().difference(_lastExploreFetch!) < const Duration(minutes: 10)) {
      _allGenres = _cachedGenres!;
      _userGenres = _cachedUserGenres ?? const [];
      _topArtists = _cachedTopArtists ?? const [];
      _isLoading = false;
      if (!_moodMixCache.containsKey(_selectedMoodMix)) {
        unawaited(_loadMoodMixPlaylists(_selectedMoodMix));
      }
      return;
    }

    setState(() {
      _isLoading = true;
    });

    try {
      final genres = await widget.controller.getMoodsAndGenres();
      final userSeeds = await widget.controller.getActiveGenreSeeds();
      List<String> topArtists = const [];
      try {
        final taste = await widget.controller.getTasteProfile();
        topArtists = taste.topArtists.keys.take(8).toList();
      } catch (_) {}

      final resolvedGenres = genres.isNotEmpty ? genres : YouTubeMusicProvider.staticGenreCatalog;
      _cachedGenres = resolvedGenres;
      _cachedUserGenres = userSeeds;
      _cachedTopArtists = topArtists;
      _lastExploreFetch = DateTime.now();

      if (mounted) {
        setState(() {
          _allGenres = resolvedGenres;
          _userGenres = userSeeds;
          _topArtists = topArtists;
          _isLoading = false;
        });
        // Load Chill + other core mood mixes directly so all mood shelves appear stacked below Chill Mixes!
        unawaited(_loadAllCoreMoodMixes());
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _allGenres = YouTubeMusicProvider.staticGenreCatalog;
          _isLoading = false;
        });
      }
    }
  }

  void _openGenre(GenreItem genre) {
    Navigator.of(context).push(
      ArgonFluidRoute(
        builder: (_) => GenreScreen(
          controller: widget.controller,
          genreTitle: genre.title,
          params: genre.params.isNotEmpty ? genre.params : null,
          initialCoverUrl: genre.thumbnailUrl,
          onOpenDetail: widget.onOpenDetail,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = ArgonTheme.of(context);
    final isMobile = MediaQuery.of(context).size.width < 600;
    final horizontalPad = isMobile ? 16.0 : 28.0;

    return RefreshIndicator(
      onRefresh: () => _loadData(forceRefresh: true),
      color: theme.accent,
      backgroundColor: theme.surfaceCard,
      child: CustomScrollView(
        physics: AppSettings().scrollPhysics,
        cacheExtent: 600,
        slivers: [
          // Top Header Bar
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(horizontalPad, 20, horizontalPad, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (AppSettings().appleFluidUiMode)
                              const Padding(
                                padding: EdgeInsets.only(bottom: 2),
                                child: Text(
                                  "BROWSE",
                                  key: Key('apple_explore_eyebrow'),
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 1.8,
                                    color: Color(0xFFFA2D48),
                                  ),
                                ),
                              ),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Flexible(
                                  child: Text(
                                    "Explore",
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: AppSettings().appleFluidUiMode
                                          ? (isMobile ? 32 : 40)
                                          : (AppSettings().minimalistMode
                                              ? (isMobile ? 22 : 26)
                                              : (isMobile ? 26 : 32)),
                                      fontWeight: AppSettings().appleFluidUiMode
                                          ? FontWeight.w900
                                          : (AppSettings().minimalistMode ? FontWeight.w600 : FontWeight.w800),
                                      letterSpacing: AppSettings().appleFluidUiMode
                                          ? -1.4
                                          : (AppSettings().minimalistMode ? -0.3 : -0.8),
                                      color: theme.textPrimary,
                                      fontFamily: ArgonTypography.fontFamily,
                                    ),
                                  ),
                                ),
                                if (!AppSettings().minimalistMode) ...[
                                  const SizedBox(width: 8),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                                    decoration: BoxDecoration(
                                      gradient: AppSettings().appleFluidUiMode
                                          ? const LinearGradient(colors: [Color(0xFFFA2D48), Color(0xFFD61E3A)])
                                          : theme.accentGradient,
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: Icon(
                                      Icons.graphic_eq_rounded,
                                      size: 16,
                                      color: AppSettings().appleFluidUiMode
                                          ? Colors.white
                                          : theme.playButtonForeground,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            const SizedBox(height: 3),
                            Text(
                              "Genres, moods & languages",
                              style: TextStyle(
                                fontSize: 13,
                                color: theme.textSecondary,
                                fontFamily: ArgonTypography.fontFamily,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                        decoration: BoxDecoration(
                          color: theme.surfaceCard.withValues(alpha: 0.9),
                          borderRadius: BorderRadius.circular(24),
                          border: Border.all(color: theme.borderLight, width: 1),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            PressableScale(
                              onPressed: () => GenreUniverseScreen.show(
                                context,
                                widget.controller,
                                initialGenres: _allGenres,
                              ),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 10, vertical: 6),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(Icons.auto_awesome_rounded,
                                        size: 17, color: theme.accent),
                                    if (!isMobile) ...[
                                      const SizedBox(width: 6),
                                      Text(
                                        'Universe',
                                        style: TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w700,
                                          color: theme.textPrimary,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                            Container(
                                width: 1, height: 18, color: theme.borderSubtle),
                            PressableScale(
                              onPressed: _loadData,
                              child: Padding(
                                padding: const EdgeInsets.all(6),
                                child: Icon(Icons.refresh_rounded,
                                    size: 19, color: theme.accent),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),

                  // Search & filter input
                  Container(
                    height: 44,
                    decoration: BoxDecoration(
                      color: AppSettings().appleFluidUiMode
                          ? theme.surfaceCard.withValues(alpha: theme.isLight ? 0.88 : 0.72)
                          : theme.surfaceCard,
                      borderRadius: BorderRadius.circular(AppSettings().appleFluidUiMode ? 999 : 12),
                      border: Border.all(
                        color: AppSettings().appleFluidUiMode
                            ? const Color(0xFFFA2D48).withValues(alpha: 0.24)
                            : (AppSettings().isMinimalistHairline
                                ? theme.textPrimary.withValues(alpha: 0.10)
                                : theme.borderSubtle),
                        width: AppSettings().isMinimalistHairline ? 0.8 : 1,
                      ),
                    ),
                    child: TextField(
                      key: const Key('explore_genre_search_field'),
                      onChanged: (val) => setState(() => _searchFilter = val.trim().toLowerCase()),
                      style: TextStyle(color: theme.textPrimary, fontSize: 14),
                      decoration: InputDecoration(
                        hintText: "Filter genres, moods or languages...",
                        hintStyle: TextStyle(color: theme.textMuted, fontSize: 13),
                        prefixIcon: Icon(Icons.search_rounded, color: theme.textMuted, size: 20),
                        border: InputBorder.none,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Category Filter Tabs
                  SizedBox(
                    height: 36,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      physics: const BouncingScrollPhysics(),
                      itemCount: _tabs.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 8),
                      itemBuilder: (context, index) {
                        final tab = _tabs[index];
                        final isSel = _selectedSectionTab == tab;
                        final isAppleUi = AppSettings().appleFluidUiMode;
                        final isMinHairline = AppSettings().isMinimalistHairline;
                        return PressableScale(
                          onPressed: () => setState(() => _selectedSectionTab = tab),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                            decoration: BoxDecoration(
                              gradient: isAppleUi && isSel
                                  ? const LinearGradient(colors: [Color(0xFFFA2D48), Color(0xFFD61E3A)])
                                  : null,
                              color: isAppleUi
                                  ? (isSel ? null : theme.surfaceCard.withValues(alpha: 0.72))
                                  : (isMinHairline
                                      ? (isSel ? theme.textPrimary.withValues(alpha: 0.09) : Colors.transparent)
                                      : (isSel ? theme.accent : theme.surfaceCard)),
                              borderRadius: BorderRadius.circular(isAppleUi ? 999 : 20),
                              border: Border.all(
                                color: isAppleUi
                                    ? (isSel ? const Color(0xFFFA2D48) : Colors.white.withValues(alpha: 0.14))
                                    : (isMinHairline
                                        ? theme.textPrimary.withValues(alpha: isSel ? 0.28 : 0.10)
                                        : (isSel ? theme.accent : theme.borderSubtle)),
                                width: isMinHairline ? 0.8 : 1,
                              ),
                            ),
                            child: Text(
                              tab,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: isSel ? FontWeight.w700 : FontWeight.w500,
                                color: isAppleUi && isSel
                                    ? Colors.white
                                    : (isMinHairline
                                        ? (isSel ? theme.textPrimary : theme.textSecondary)
                                        : (isSel ? theme.playButtonForeground : theme.textPrimary)),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),

          // Content Slivers
          if (_isLoading)
            SliverToBoxAdapter(child: _buildSkeletonLoader())
          else ...[
            // Wider Mood Mixes Showcase: Chill Mixes section first, then other mood sections
            SliverToBoxAdapter(
              child: _buildMoodMixesShowcase(horizontalPad),
            ),

            // 1. Popular genres ALWAYS ON TOP (v3.0)
            if (_selectedSectionTab == 'All' || _selectedSectionTab == 'Popular genres')
              ..._buildSectionSlivers(
                "Popular genres",
                Icons.local_fire_department_rounded,
                _getPopularGenreItems(),
                horizontalPad,
              ),

            // 2. "Your genres"
            if ((_selectedSectionTab == 'All' || _selectedSectionTab == 'Your genres') && _userGenres.isNotEmpty)
              ..._buildSectionSlivers(
                "Your genres",
                Icons.favorite_rounded,
                _getUserGenreItems(),
                horizontalPad,
              ),

            // 3. Remaining Genres, Moods & Languages BELOW (v3.0)
            if (_selectedSectionTab == 'All' || _selectedSectionTab == 'Moods and activities')
              ..._buildSectionSlivers(
                "Moods and activities",
                Icons.mood_rounded,
                _getFilteredItemsForCategory("Moods and activities"),
                horizontalPad,
              ),

            if (_selectedSectionTab == 'All' || _selectedSectionTab == 'Languages and regions')
              ..._buildSectionSlivers(
                "Languages and regions",
                Icons.language_rounded,
                _getFilteredItemsForCategory("Languages and regions"),
                horizontalPad,
              ),

            if (_selectedSectionTab == 'All' || _selectedSectionTab == 'All genres')
              ..._buildSectionSlivers(
                "More genres",
                Icons.music_note_rounded,
                _getRemainingGenreItems(),
                horizontalPad,
              ),

            // 4. Guess The Track audio clip game BELOW Explore (v3.0)
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(horizontalPad, 10, horizontalPad, 24),
                child: GuessTheTrackWidget(controller: widget.controller),
              ),
            ),

            const SliverToBoxAdapter(child: SizedBox(height: 120)),
          ],
        ],
      ),
    );
  }

  List<GenreItem> _getPopularGenreItems() {
    final pop = _allGenres.where((g) {
      final t = g.title.toLowerCase();
      return _popularKeywords.any((kw) => t.contains(kw));
    }).toList();
    if (_searchFilter.isNotEmpty) {
      return pop.where((g) => g.title.toLowerCase().contains(_searchFilter.toLowerCase())).toList();
    }
    return pop.take(14).toList();
  }

  List<GenreItem> _getRemainingGenreItems() {
    final popSet = _getPopularGenreItems().map((g) => g.title).toSet();
    final rest = _getFilteredItemsForCategory("All genres")
        .where((g) => !popSet.contains(g.title))
        .toList();
    return rest;
  }

  List<GenreItem> _getUserGenreItems() {
    final list = <GenreItem>[];
    for (final ug in _userGenres) {
      final match = _allGenres.firstWhere(
        (g) => g.title.toLowerCase().trim() == ug.toLowerCase().trim(),
        orElse: () => GenreItem(
          title: ug,
          browseId: 'FEmusic_moods_and_genres_category',
          params: '',
          category: 'Your genres',
        ),
      );
      if (_searchFilter.isEmpty || match.title.toLowerCase().contains(_searchFilter)) {
        list.add(match);
      }
    }
    return list;
  }

  List<GenreItem> _getFilteredItemsForCategory(String category) {
    return _allGenres
        .where((g) => g.category == category)
        .where((g) => _searchFilter.isEmpty || g.title.toLowerCase().contains(_searchFilter))
        .toList();
  }

  List<Widget> _buildSectionSlivers(String title, IconData icon, List<GenreItem> items, double horizontalPad) {
    if (items.isEmpty) return [];
    final theme = ArgonTheme.of(context);

    return [
      SliverToBoxAdapter(
        child: Padding(
          padding: EdgeInsets.fromLTRB(horizontalPad, 20, horizontalPad, 12),
          child: Row(
            children: [
              Icon(icon, size: 16, color: theme.accent),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: theme.textPrimary,
                    letterSpacing: -0.3,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                "(${items.length})",
                style: TextStyle(fontSize: 12, color: theme.textMuted),
              ),
            ],
          ),
        ),
      ),
      SliverPadding(
        padding: EdgeInsets.symmetric(horizontal: horizontalPad),
        sliver: SliverLayoutBuilder(
          builder: (context, constraints) {
            final crossAxisCount = constraints.crossAxisExtent > 950
                ? 4
                : (constraints.crossAxisExtent > 650 ? 3 : 2);
            return SliverGrid(
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: crossAxisCount,
                crossAxisSpacing: 12,
                mainAxisSpacing: 12,
                childAspectRatio: constraints.crossAxisExtent > 650 ? 1.85 : 1.65,
              ),
              delegate: SliverChildBuilderDelegate(
                (context, index) {
                  final genre = items[index];
                  return DuotoneGenreCoverCard(
                    title: genre.title,
                    thumbnailUrl: genre.thumbnailUrl,
                    category: genre.category,
                    onTap: () => _openGenre(genre),
                  );
                },
                childCount: items.length,
              ),
            );
          },
        ),
      ),
      const SliverToBoxAdapter(child: SizedBox(height: 16)),
    ];
  }

  Widget _buildWideMixRow({
    required String sectionKey,
    required String sectionTitle,
    required String subtitle,
    required IconData icon,
    required Color tint,
    required List<Playlist> playlists,
    required bool isLoading,
  }) {
    final theme = ArgonTheme.of(context);
    final isMobile = MediaQuery.sizeOf(context).width < 600;
    final cardWidth = isMobile ? 236.0 : 284.0;
    final cardHeight = isMobile ? 156.0 : 176.0;

    return Column(
      key: Key(sectionKey),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(
                color: tint.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: tint.withValues(alpha: 0.32)),
              ),
              child: Icon(icon, size: 16, color: tint),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    sectionTitle,
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: theme.textPrimary,
                      letterSpacing: -0.3,
                    ),
                  ),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 11.5,
                      color: theme.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (isLoading && playlists.isEmpty)
          SizedBox(
            height: cardHeight,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: 4,
              separatorBuilder: (_, _) => const SizedBox(width: 14),
              itemBuilder: (_, _) => Container(
                width: cardWidth,
                decoration: BoxDecoration(
                  color: theme.surfaceCard.withValues(alpha: 0.65),
                  borderRadius: BorderRadius.circular(18),
                ),
              ),
            ),
          )
        else if (playlists.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: theme.surfaceCard.withValues(alpha: 0.6),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: theme.borderSubtle),
            ),
            child: Text(
              'Tap a mood filter above to explore curated mixes.',
              style: TextStyle(color: theme.textSecondary, fontSize: 12.5),
            ),
          )
        else
          SizedBox(
            height: cardHeight,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              itemCount: playlists.length,
              separatorBuilder: (_, _) => const SizedBox(width: 16),
              itemBuilder: (context, idx) {
                final pl = playlists[idx];
                return PressableScale(
                  onPressed: () => widget.onOpenDetail?.call(pl),
                  child: Container(
                    width: cardWidth,
                    height: cardHeight,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(
                        color: tint.withValues(alpha: 0.24),
                        width: 1,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.24),
                          blurRadius: 16,
                          offset: const Offset(0, 8),
                        ),
                      ],
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(17),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          ArgonArtworkImage(
                            url: pl.coverUrl,
                            width: cardWidth,
                            height: cardHeight,
                            targetResolution: 600,
                            fit: BoxFit.cover,
                            fallbackIcon: Icons.queue_music_rounded,
                          ),
                          // Wide editorial scrim gradient for crisp typography
                          DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: [
                                  tint.withValues(alpha: 0.22),
                                  Colors.black.withValues(alpha: 0.35),
                                  Colors.black.withValues(alpha: 0.86),
                                ],
                                stops: const [0.0, 0.45, 1.0],
                              ),
                            ),
                          ),
                          Positioned(
                            left: 14,
                            top: 12,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.48),
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(
                                  color: tint.withValues(alpha: 0.45),
                                ),
                              ),
                              child: Text(
                                sectionTitle.toUpperCase(),
                                style: TextStyle(
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 0.9,
                                  color: tint,
                                ),
                              ),
                            ),
                          ),
                          Positioned(
                            left: 14,
                            right: 54,
                            bottom: 14,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  pl.title,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 15.5,
                                    fontWeight: FontWeight.w800,
                                    color: Colors.white,
                                    height: 1.18,
                                    letterSpacing: -0.2,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  pl.ownerName?.isNotEmpty == true
                                      ? pl.ownerName!
                                      : '$sectionTitle · Curated Mix',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: Colors.white.withValues(alpha: 0.78),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Positioned(
                            right: 12,
                            bottom: 12,
                            child: Container(
                              width: 36,
                              height: 36,
                              decoration: BoxDecoration(
                                color: tint,
                                shape: BoxShape.circle,
                                boxShadow: [
                                  BoxShadow(
                                    color: tint.withValues(alpha: 0.42),
                                    blurRadius: 12,
                                  ),
                                ],
                              ),
                              child: const Icon(
                                Icons.play_arrow_rounded,
                                size: 22,
                                color: Color(0xFF0A0A0D),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
      ],
    );
  }

  Future<void> _loadAllCoreMoodMixes() async {
    // Load Chill first, then populate Energize, Focus, Workout, Romance, Party, Feel Good, Commute, Sad, Sleep below it
    await _loadMoodMixPlaylists('Chill');
    const rest = ['Energize', 'Focus', 'Workout', 'Romance', 'Party', 'Feel Good', 'Commute', 'Sad', 'Sleep'];
    for (int i = 0; i < rest.length; i += 3) {
      if (!mounted) return;
      final batch = rest.sublist(i, (i + 3).clamp(0, rest.length));
      await Future.wait(batch.map((m) => _loadMoodMixPlaylists(m)));
    }
  }

  Widget _buildMoodMixesShowcase(double horizontalPad) {
    final chillMood = _moodMixTabs.first;
    final chillPlaylists = _moodMixCache['Chill'] ?? const <Playlist>[];
    final otherMoods = _moodMixTabs.sublist(1);

    return Padding(
      padding: EdgeInsets.fromLTRB(horizontalPad, 4, horizontalPad, 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 1. Dedicated Chill Mixes Section First
          _buildWideMixRow(
            sectionKey: 'explore_chill_mixes_section',
            sectionTitle: 'Chill Mixes',
            subtitle: 'Unwind with warm lo-fi, acoustic, and laid-back mixes',
            icon: chillMood.icon,
            tint: chillMood.tint,
            playlists: chillPlaylists,
            isLoading: _isLoadingMoodMixes && chillPlaylists.isEmpty,
          ),

          // 2. All Other Mood Mixes Directly Stacked Below Chill Mixes (not hidden behind option pills!)
          for (final mood in otherMoods) ...[
            if ((_moodMixCache[mood.label]?.isNotEmpty ?? false) ||
                (mood.label == 'Energize' || mood.label == 'Focus' || mood.label == 'Workout')) ...[
              const SizedBox(height: 24),
              _buildWideMixRow(
                sectionKey: 'explore_mood_section_${mood.label.toLowerCase().replaceAll(' ', '_')}',
                sectionTitle: '${mood.label} Mixes',
                subtitle: 'Curated mixes tailored for ${mood.label.toLowerCase()} moments',
                icon: mood.icon,
                tint: mood.tint,
                playlists: _moodMixCache[mood.label] ?? const <Playlist>[],
                isLoading: (_moodMixCache[mood.label] == null),
              ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _buildSkeletonLoader() {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: 12,
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 3,
          crossAxisSpacing: 14,
          mainAxisSpacing: 14,
          childAspectRatio: 2.3,
        ),
        itemBuilder: (_, _) => Container(
          decoration: BoxDecoration(
            color: ArgonTheme.of(context).surfaceCard.withValues(alpha: 0.7),
            borderRadius: BorderRadius.circular(14),
          ),
        ),
      ),
    );
  }
}

/// Grey-black liquid-glass genre tile with small sharp cover thumbnail,
/// glass edge highlight, hover lift and press animation.
class _GenreTileCard extends StatefulWidget {
  final GenreItem genre;
  final VoidCallback onTap;

  const _GenreTileCard({
    required this.genre,
    required this.onTap,
  });

  @override
  State<_GenreTileCard> createState() => _GenreTileCardState();
}

class _GenreTileCardState extends State<_GenreTileCard> {
  bool _isHovered = false;

  static const List<List<Color>> _moodPalettes = [
    [Color(0xFF475569), Color(0xFF1E293B)],
    [Color(0xFF334155), Color(0xFF0F172A)],
    [Color(0xFF7C3AED), Color(0xFF2E1065)],
    [Color(0xFF0F766E), Color(0xFF134E4A)],
    [Color(0xFFB45309), Color(0xFF451A03)],
    [Color(0xFFBE123C), Color(0xFF4C0519)],
    [Color(0xFF1D4ED8), Color(0xFF1E3A8A)],
    [Color(0xFF4338CA), Color(0xFF1E1B4B)],
  ];

  @override
  Widget build(BuildContext context) {
    final theme = ArgonTheme.of(context);
    final hasThumb = widget.genre.thumbnailUrl != null && widget.genre.thumbnailUrl!.isNotEmpty;
    final palette = _moodPalettes[widget.genre.title.hashCode.abs() % _moodPalettes.length];

    return MouseRegion(
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      child: PressableScale(
        onPressed: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          transform: Matrix4.translationValues(0, _isHovered ? -3.0 : 0.0, 0),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: _isHovered
                  ? theme.accent.withValues(alpha: 0.7)
                  : Colors.white.withValues(alpha: 0.12),
              width: 1.0,
            ),
            boxShadow: [
              BoxShadow(
                color: _isHovered
                    ? theme.accent.withValues(alpha: 0.22)
                    : Colors.black.withValues(alpha: 0.25),
                blurRadius: _isHovered ? 14 : 8,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(13),
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (hasThumb)
                  ArgonArtworkImage(
                    url: widget.genre.thumbnailUrl,
                    fit: BoxFit.cover,
                    borderRadius: BorderRadius.zero,
                  )
                else
                  Container(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: palette,
                      ),
                    ),
                  ),

                // Atmospheric scrim for crisp white typography
                Container(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        Colors.black.withValues(alpha: hasThumb ? 0.58 : 0.22),
                        Colors.black.withValues(alpha: hasThumb ? 0.28 : 0.45),
                      ],
                    ),
                  ),
                ),

                // Subtle decorative glow in bottom-right
                Positioned(
                  right: -12,
                  bottom: -12,
                  child: Icon(
                    Icons.music_note_rounded,
                    size: 64,
                    color: Colors.white.withValues(alpha: hasThumb ? 0.08 : 0.12),
                  ),
                ),

                // Top-left title & bottom-left subtle category pill
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        widget.genre.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: ArgonTypography.fontFamily,
                          fontSize: 14.5,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                          letterSpacing: -0.2,
                          shadows: [
                            Shadow(
                              color: Colors.black54,
                              blurRadius: 6,
                              offset: Offset(0, 1),
                            ),
                          ],
                        ),
                      ),
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.35),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.14),
                                width: 0.5,
                              ),
                            ),
                            child: Text(
                              widget.genre.category,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 9.5,
                                fontWeight: FontWeight.w600,
                                color: Colors.white.withValues(alpha: 0.85),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
