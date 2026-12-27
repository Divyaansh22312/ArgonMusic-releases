import 'package:flutter/material.dart';

import '../../core/theme/argon_colors.dart';
import '../../core/theme/argon_theme.dart';
import '../../core/theme/argon_typography.dart';
import '../../core/widgets/argon_artwork.dart';
import '../../core/widgets/argon_motion_widgets.dart';
import '../../domain/models/genre_models.dart';
import '../../domain/providers/youtube_music_provider.dart';
import '../controllers/player_controller.dart';
import 'genre_screen.dart';

/// Full Genre Browse screen reachable from Explore and Search ("Genres / Browse all").
/// Responsive grey-black liquid-glass tiles, small sharp cover thumbnails,
/// hover lift & press animations. Categorized into "Your genres", "Languages and regions",
/// "Moods and activities", and "All genres".
class GenreBrowseScreen extends StatefulWidget {
  final PlayerController controller;
  final ValueChanged<dynamic>? onOpenDetail;

  const GenreBrowseScreen({
    super.key,
    required this.controller,
    this.onOpenDetail,
  });

  @override
  State<GenreBrowseScreen> createState() => _GenreBrowseScreenState();
}

class _GenreBrowseScreenState extends State<GenreBrowseScreen> {
  ArgonThemeData get theme => ArgonTheme.of(context);
  bool _isLoading = true;
  List<GenreItem> _allGenres = [];
  List<String> _userGenres = [];
  String _searchFilter = '';
  String _selectedSectionTab = 'All';

  final List<String> _tabs = const [
    'All',
    'Your genres',
    'Languages and regions',
    'Moods and activities',
    'All genres',
  ];

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    setState(() {
      _isLoading = true;
    });

    try {
      final genres = await widget.controller.getMoodsAndGenres();
      final userSeeds = await widget.controller.getActiveGenreSeeds();

      if (mounted) {
        setState(() {
          _allGenres = genres.isNotEmpty ? genres : YouTubeMusicProvider.staticGenreCatalog;
          _userGenres = userSeeds;
          _isLoading = false;
        });
      }
    } catch (e) {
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
      MaterialPageRoute(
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
    return Scaffold(
      backgroundColor: theme.background,
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _loadData,
          color: theme.accent,
          backgroundColor: theme.surfaceCard,
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
            slivers: [
              // Top Header Bar
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(24, 20, 24, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          PressableScale(
                            onPressed: () => Navigator.of(context).pop(),
                            child: Container(
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: theme.surfaceCard,
                                shape: BoxShape.circle,
                                border: Border.all(color: theme.borderSubtle, width: 1),
                              ),
                              child: Icon(Icons.arrow_back_rounded, color: theme.textPrimary, size: 20),
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  "Genres & Moods",
                                  style: TextStyle(
                                    fontSize: 28,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: -0.8,
                                    color: theme.textPrimary,
                                    fontFamily: ArgonTypography.fontFamily,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  "Browse by musical style, language, or activity",
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: theme.textSecondary,
                                    fontFamily: ArgonTypography.fontFamily,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 18),

                      // Live search input
                      Container(
                        height: 44,
                        decoration: BoxDecoration(
                          color: theme.surfaceCard,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: theme.borderSubtle, width: 1),
                        ),
                        child: TextField(
                          key: const Key('explore_genre_search_field'),
                          onChanged: (val) => setState(() => _searchFilter = val.trim().toLowerCase()),
                          style: TextStyle(color: theme.textPrimary, fontSize: 14),
                          decoration: InputDecoration(
                            hintText: "Filter genres or moods...",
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
                            return PressableScale(
                              onPressed: () => setState(() => _selectedSectionTab = tab),
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                                decoration: BoxDecoration(
                                  color: isSel ? theme.accent : theme.surfaceCard,
                                  borderRadius: BorderRadius.circular(20),
                                  border: Border.all(
                                    color: isSel ? theme.accent : theme.borderSubtle,
                                    width: 1,
                                  ),
                                ),
                                child: Text(
                                  tab,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: isSel ? FontWeight.w700 : FontWeight.w500,
                                    color: isSel ? theme.onAccent : theme.textPrimary,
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
                // 1. "Your genres" Section
                if ((_selectedSectionTab == 'All' || _selectedSectionTab == 'Your genres') && _userGenres.isNotEmpty)
                  ..._buildSectionSlivers(
                    "Your genres",
                    Icons.favorite_rounded,
                    _getUserGenreItems(),
                  ),

                // 2. "Languages and regions" Section
                if (_selectedSectionTab == 'All' || _selectedSectionTab == 'Languages and regions')
                  ..._buildSectionSlivers(
                    "Languages and regions",
                    Icons.language_rounded,
                    _getFilteredItemsForCategory("Languages and regions"),
                  ),

                // 3. "Moods and activities" Section
                if (_selectedSectionTab == 'All' || _selectedSectionTab == 'Moods and activities')
                  ..._buildSectionSlivers(
                    "Moods and activities",
                    Icons.mood_rounded,
                    _getFilteredItemsForCategory("Moods and activities"),
                  ),

                // 4. "All genres" Section
                if (_selectedSectionTab == 'All' || _selectedSectionTab == 'All genres')
                  ..._buildSectionSlivers(
                    "All genres",
                    Icons.music_note_rounded,
                    _getFilteredItemsForCategory("All genres"),
                  ),

                const SliverToBoxAdapter(child: SizedBox(height: 120)),
              ],
            ],
          ),
        ),
      ),
    );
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

  List<Widget> _buildSectionSlivers(String title, IconData icon, List<GenreItem> items) {
    if (items.isEmpty) return [];

    return [
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 12),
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
        padding: const EdgeInsets.symmetric(horizontal: 24),
        sliver: SliverLayoutBuilder(
          builder: (context, constraints) {
            final crossAxisCount = constraints.crossAxisExtent > 950
                ? 4
                : (constraints.crossAxisExtent > 650 ? 3 : 2);
            return SliverGrid(
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: crossAxisCount,
                crossAxisSpacing: 14,
                mainAxisSpacing: 14,
                childAspectRatio: constraints.crossAxisExtent > 650 ? 2.05 : 1.72,
              ),
              delegate: SliverChildBuilderDelegate(
                (context, index) {
                  final genre = items[index];
                  return _GenreTileCard(
                    genre: genre,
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
            color: ArgonColors.surfaceCard.withValues(alpha: 0.5),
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

  static const List<List<Color>> _curatedPalettes = [
    [Color(0xFF7C3AED), Color(0xFF2E1065)], // Royal Violet
    [Color(0xFFE11D48), Color(0xFF4C0519)], // Crimson Rose
    [Color(0xFF0284C7), Color(0xFF082F49)], // Deep Ocean
    [Color(0xFFD97706), Color(0xFF451A03)], // Amber Gold
    [Color(0xFF059669), Color(0xFF022C22)], // Emerald Forest
    [Color(0xFFDB2777), Color(0xFF500724)], // Neon Magenta
    [Color(0xFF4F46E5), Color(0xFF1E1B4B)], // Electric Indigo
    [Color(0xFF0D9488), Color(0xFF042F2E)], // Abyssal Teal
    [Color(0xFFEA580C), Color(0xFF431407)], // Sunset Ember
    [Color(0xFF2563EB), Color(0xFF172554)], // Cobalt Blue
  ];

  static IconData _iconForGenre(String title) {
    final low = title.toLowerCase();
    if (low.contains('chill') || low.contains('sleep') || low.contains('relax')) {
      return Icons.nights_stay_rounded;
    }
    if (low.contains('workout') || low.contains('energy') || low.contains('party')) {
      return Icons.bolt_rounded;
    }
    if (low.contains('focus') || low.contains('study') || low.contains('classical')) {
      return Icons.auto_stories_rounded;
    }
    if (low.contains('hip') || low.contains('rap') || low.contains('trap')) {
      return Icons.mic_external_on_rounded;
    }
    if (low.contains('rock') || low.contains('metal') || low.contains('indie')) {
      return Icons.electric_bolt_rounded;
    }
    if (low.contains('romance') || low.contains('love')) {
      return Icons.favorite_rounded;
    }
    if (low.contains('hindi') || low.contains('bollywood') || low.contains('punjabi') || low.contains('desi')) {
      return Icons.auto_awesome_rounded;
    }
    return Icons.music_note_rounded;
  }

  @override
  Widget build(BuildContext context) {
    final hash = widget.genre.title.codeUnits.fold<int>(0, (a, b) => a * 31 + b).abs();
    final pair = _curatedPalettes[hash % _curatedPalettes.length];
    final hasThumb = widget.genre.thumbnailUrl != null && widget.genre.thumbnailUrl!.isNotEmpty;

    return MouseRegion(
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      child: PressableScale(
        onPressed: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          transform: Matrix4.translationValues(0, _isHovered ? -4.0 : 0.0, 0),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                pair[0].withValues(alpha: _isHovered ? 0.95 : 0.84),
                pair[1].withValues(alpha: 0.96),
              ],
            ),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: Colors.white.withValues(alpha: _isHovered ? 0.36 : 0.14),
              width: 1.0,
            ),
            boxShadow: [
              BoxShadow(
                color: pair[0].withValues(alpha: _isHovered ? 0.38 : 0.16),
                blurRadius: _isHovered ? 20 : 10,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(17),
            child: Stack(
              children: [
                // Subtle decorative radial sheen
                Positioned(
                  top: -28,
                  left: -24,
                  child: Container(
                    width: 110,
                    height: 110,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: RadialGradient(
                        colors: [
                          Colors.white.withValues(alpha: 0.22),
                          Colors.transparent,
                        ],
                      ),
                    ),
                  ),
                ),

                // Tilted floating cover thumbnail or glossy badge in bottom-right
                Positioned(
                  right: -6,
                  bottom: -6,
                  child: Transform.rotate(
                    angle: 0.22,
                    child: Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(12),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.45),
                            blurRadius: 14,
                            offset: const Offset(-2, 4),
                          ),
                        ],
                      ),
                      child: hasThumb
                          ? ArgonArtworkImage(
                              url: widget.genre.thumbnailUrl,
                              width: 58,
                              height: 58,
                              borderRadius: BorderRadius.circular(11),
                              showGlassBorder: false,
                            )
                          : Container(
                              width: 56,
                              height: 56,
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.16),
                                borderRadius: BorderRadius.circular(11),
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.22),
                                ),
                              ),
                              child: Icon(
                                _iconForGenre(widget.genre.title),
                                size: 28,
                                color: Colors.white.withValues(alpha: 0.90),
                              ),
                            ),
                    ),
                  ),
                ),

                // Foreground Genre Typography
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 13, 62, 12),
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
                          fontSize: 15.5,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                          height: 1.15,
                          letterSpacing: -0.3,
                          shadows: [
                            Shadow(color: Colors.black45, blurRadius: 6),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.26),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          widget.genre.category,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                            color: Colors.white.withValues(alpha: 0.85),
                          ),
                        ),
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
