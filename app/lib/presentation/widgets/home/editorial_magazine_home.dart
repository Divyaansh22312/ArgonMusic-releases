import 'package:flutter/material.dart' hide RepeatMode;
import '../../../core/theme/argon_motion.dart';
import '../../../core/theme/argon_theme.dart';
import '../../../core/theme/argon_typography.dart';
import '../../../core/widgets/argon_artwork.dart';
import '../../../core/widgets/argon_motion_widgets.dart';
import '../../../domain/auth/youtube_auth_service.dart';
import '../../../domain/models/music_models.dart';
import '../../../domain/recommendations/personalized_mix_service.dart';
import '../../../domain/recommendations/recommendation_models.dart';
import '../../controllers/player_controller.dart';
import '../../screens/ai_dj_screen.dart';
import '../../screens/argon_hub_screen.dart';
import '../../screens/detail_screen.dart';
import '../../screens/genre_browse_screen.dart';
import '../../screens/genre_screen.dart';
import '../../screens/history_screen.dart';
import '../common/argon_scrollable_shelf.dart';
import '../common/quick_style_switcher.dart';
import '../recommendations/taste_profile_modal.dart';
import 'previously_listened_section.dart';

/// Magazine-style Home Screen layout for Editorial Studio Mode.
///
/// Features oversized album artwork, asymmetrical editorial spreads, spacious
/// display serif + clean sans-serif typography, architectural hairlines, and
/// carefully paced content — while strictly honoring the user's active theme.
class EditorialMagazineHome extends StatelessWidget {
  final PlayerController controller;
  final String greeting;
  final HomeFeed? homeFeed;
  final List<CandidateTrack> personalizedCandidates;
  final List<Track> recentLikedTracks;
  final List<String> userGenres;
  final Map<String, Playlist> aiPlaylists;
  final Map<String, String> recommendedYtCovers;
  final ValueChanged<dynamic>? onOpenDetail;
  final VoidCallback? onNavigateToAIMixes;

  const EditorialMagazineHome({
    super.key,
    required this.controller,
    required this.greeting,
    required this.homeFeed,
    required this.personalizedCandidates,
    required this.recentLikedTracks,
    required this.userGenres,
    required this.aiPlaylists,
    required this.recommendedYtCovers,
    this.onOpenDetail,
    this.onNavigateToAIMixes,
  });

  String _formatIssueDate() {
    const months = [
      'JAN', 'FEB', 'MAR', 'APR', 'MAY', 'JUN',
      'JUL', 'AUG', 'SEP', 'OCT', 'NOV', 'DEC',
    ];
    final now = DateTime.now();
    return '${months[now.month - 1]} ${now.day.toString().padLeft(2, '0')}, ${now.year}';
  }

  List<Track> _collectFeaturedTracks() {
    final out = <Track>[];
    final seen = <String>{};
    void addTrack(Track t) {
      if (seen.add(t.id)) out.add(t);
    }

    if (controller.currentTrack != null) {
      addTrack(controller.currentTrack!);
    }
    for (final c in personalizedCandidates) {
      addTrack(c.track);
      if (out.length >= 12) break;
    }
    for (final t in recentLikedTracks) {
      addTrack(t);
      if (out.length >= 12) break;
    }
    if (homeFeed != null) {
      for (final sec in homeFeed!.sections) {
        for (final item in sec.items) {
          if (item is Track) {
            addTrack(item);
            if (out.length >= 12) break;
          }
        }
        if (out.length >= 12) break;
      }
    }
    return out;
  }

  List<Playlist> _collectFeaturedPlaylists() {
    final list = <Playlist>[];
    final specs = [
      PersonalizedMixService.dailyReplayMixSpec(),
      ...PersonalizedMixService.homePresetSpecs(),
    ];
    for (final spec in specs) {
      final p = aiPlaylists[spec.id];
      if (p != null) list.add(p);
    }
    if (homeFeed != null) {
      for (final sec in homeFeed!.sections) {
        for (final item in sec.items) {
          if (item is Playlist && !list.any((e) => e.id == item.id)) {
            list.add(item);
          }
        }
      }
    }
    return list;
  }

  void _openItem(BuildContext context, dynamic item) {
    if (item is Track) {
      controller.playTrackItem(item);
    } else if (onOpenDetail != null) {
      onOpenDetail!(item);
    } else {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (navCtx) => DetailScreen(
            item: item,
            controller: controller,
            onBack: () => Navigator.of(navCtx).pop(),
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = ArgonTheme.of(context);
    final width = MediaQuery.of(context).size.width;
    final isWide = width >= 960;
    final isMobile = width < 640;
    final horizontalPad = isWide ? 56.0 : (isMobile ? 18.0 : 32.0);
    final featuredTracks = _collectFeaturedTracks();
    final featuredPlaylists = _collectFeaturedPlaylists();
    final ruleColor = theme.borderLight.withValues(alpha: theme.isLight ? 0.45 : 0.32);

    return KeyedSubtree(
      key: const Key('editorial_magazine_home_root'),
      child: ListView(
        physics: const BouncingScrollPhysics(),
        cacheExtent: 250,
        padding: EdgeInsets.fromLTRB(horizontalPad, isMobile ? 20 : 36, horizontalPad, 108),
        children: [
            // 1. EDITORIAL MASTHEAD
            ArgonStaggeredReveal(
              index: 0,
              child: _buildMagazineMasthead(context, theme, ruleColor, isWide, isMobile),
            ),
            SizedBox(height: isMobile ? 24 : 38),

            // 2. FEATURED SPREAD
            if (featuredTracks.isNotEmpty) ...[
              ArgonStaggeredReveal(
                index: 1,
                child: _buildCoverStorySpread(context, theme, ruleColor, featuredTracks, isWide, isMobile),
              ),
              SizedBox(height: isMobile ? 30 : 44),
            ],

            // 3. CURATED MIXES DIPTYCH
            if (featuredPlaylists.isNotEmpty) ...[
              _buildEditorialSectionHeader(
                context,
                theme,
                ruleColor,
                title: 'Made for you',
                actionLabel: onNavigateToAIMixes != null ? 'See all' : null,
                onAction: onNavigateToAIMixes,
              ),
              const SizedBox(height: 18),
              _buildAsymmetricalMixDiptych(context, theme, ruleColor, featuredPlaylists, isWide, isMobile),
              SizedBox(height: isMobile ? 32 : 46),
            ],

            // 5. PREVIOUSLY LISTENED
            PreviouslyListenedSection(
              key: const Key('previously_listened_section'),
              controller: controller,
              onShowAll: () {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => HistoryScreen(controller: controller),
                  ),
                );
              },
            ),
            SizedBox(height: isMobile ? 30 : 44),

            // 6. DISCOVERY GALLERY
            if (personalizedCandidates.isNotEmpty) ...[
              _buildEditorialSectionHeader(
                context,
                theme,
                ruleColor,
                title: 'Picked for you',
              ),
              const SizedBox(height: 18),
              _buildLargeFormatTrackGallery(context, theme, personalizedCandidates, isWide, isMobile),
              SizedBox(height: isMobile ? 32 : 46),
            ],

            // 7. GENRE INDEX STRIP
            if (userGenres.isNotEmpty) ...[
              _buildEditorialSectionHeader(
                context,
                theme,
                ruleColor,
                title: 'Genres & moods',
                actionLabel: 'Browse all',
                onAction: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => GenreBrowseScreen(
                        controller: controller,
                        onOpenDetail: onOpenDetail,
                      ),
                    ),
                  );
                },
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: userGenres.take(12).map((genre) {
                  return InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => GenreScreen(
                            controller: controller,
                            genreTitle: genre,
                            onOpenDetail: onOpenDetail,
                          ),
                        ),
                      );
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                      decoration: BoxDecoration(
                        color: theme.surfaceCard.withValues(alpha: theme.isLight ? 0.86 : 0.62),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: ruleColor, width: 0.8),
                      ),
                      child: Text(
                        genre,
                        style: ArgonTypography.trackTitleOf(context).copyWith(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
              SizedBox(height: isMobile ? 32 : 46),
            ],

            // 8. CATALOG SHELVES (from real HomeFeed, excluding Trending sections)
            if (homeFeed != null)
              for (int sIdx = 0; sIdx < homeFeed!.sections.length; sIdx++) ...[
                if (homeFeed!.sections[sIdx].items.isNotEmpty &&
                    !homeFeed!.sections[sIdx].title.toLowerCase().contains('trending') &&
                    !homeFeed!.sections[sIdx].title.toLowerCase().contains('top charts')) ...[
                  _buildEditorialSectionHeader(
                    context,
                    theme,
                    ruleColor,
                    title: homeFeed!.sections[sIdx].title,
                  ),
                  const SizedBox(height: 18),
                  _buildLargeCatalogShelf(
                    context,
                    theme,
                    ruleColor,
                    homeFeed!.sections[sIdx].items,
                    isWide: isWide,
                    isMobile: isMobile,
                    alternateAsymmetry: sIdx.isOdd,
                  ),
                  SizedBox(height: isMobile ? 32 : 46),
                ],
              ],
        ],
      ),
    );
  }

  Widget _buildMagazineMasthead(
    BuildContext context,
    ArgonThemeData theme,
    Color ruleColor,
    bool isWide,
    bool isMobile,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Quiet Top Folio Bar (clean, zero AI status dot or fake issue badges)
        Row(
          children: [
            Expanded(
              child: Text(
                'ARGON EDITORIAL STUDIO  ·  ${_formatIssueDate()}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: ArgonTypography.captionOf(context).copyWith(
                  color: theme.textMuted.withValues(alpha: 0.82),
                  fontSize: isMobile ? 10 : 11,
                  letterSpacing: 1.4,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            IconButton(
              key: const Key('home_quick_style_switcher_btn'),
              icon: Icon(Icons.dashboard_customize_outlined, color: theme.textSecondary, size: 19),
              tooltip: 'Quick UI Styles & Visuals',
              onPressed: () => QuickStyleSwitcherDialog.show(context, controller),
            ),
            IconButton(
              icon: Icon(Icons.auto_awesome_outlined, color: theme.textSecondary, size: 19),
              tooltip: 'Argon AI DJ',
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => AiDjScreen(controller: controller)),
                );
              },
            ),
            IconButton(
              icon: Icon(Icons.tune_rounded, color: theme.textSecondary, size: 19),
              tooltip: 'Taste Profile',
              onPressed: () => showTasteProfileModal(context: context, controller: controller),
            ),
            const SizedBox(width: 4),
            ListenableBuilder(
              listenable: YouTubeAuthService(),
              builder: (context, _) {
                final auth = YouTubeAuthService();
                final initial = (auth.userEmail?.isNotEmpty ?? false)
                    ? auth.userEmail![0].toUpperCase()
                    : 'A';
                return PressableScale(
                  onPressed: () => ArgonHubScreen.show(context, controller),
                  child: Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: theme.textPrimary,
                    ),
                    child: Center(
                      child: Text(
                        initial,
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: theme.background,
                          fontSize: 12.5,
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ],
        ),
        const SizedBox(height: 8),
        Container(height: 0.8, color: ruleColor),
        SizedBox(height: isMobile ? 14 : 20),
        // Expressive Display Serif Greeting (honest, uncluttered)
        Text(
          greeting,
          style: ArgonTypography.editorialHeadlineOf(context).copyWith(
            fontSize: isWide ? 44 : (isMobile ? 30 : 38),
          ),
        ),
      ],
    );
  }

  Widget _buildCoverStorySpread(
    BuildContext context,
    ArgonThemeData theme,
    Color ruleColor,
    List<Track> tracks,
    bool isWide,
    bool isMobile,
  ) {
    final lead = tracks.first;
    final sideStories = tracks.skip(1).take(3).toList();

    final leadCard = Container(
      key: const Key('editorial_magazine_hero_spread'),
      padding: EdgeInsets.all(isMobile ? 18 : 24),
      decoration: BoxDecoration(
        color: theme.surfaceCard.withValues(alpha: theme.isLight ? 0.94 : 0.72),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: ruleColor, width: 0.8),
      ),
      child: isWide
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                // Crisp Gallery Album Artwork
                PressableScale(
                  onPressed: () => controller.playTrackItem(lead),
                  child: Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: theme.isLight ? 0.12 : 0.30),
                          blurRadius: 22,
                          offset: const Offset(0, 10),
                        ),
                      ],
                    ),
                    child: ArgonArtworkImage(
                      url: lead.coverUrl,
                      width: 248,
                      height: 248,
                      targetResolution: 480,
                      borderRadius: BorderRadius.circular(12),
                      showGlassBorder: false,
                    ),
                  ),
                ),
                const SizedBox(width: 28),
                Expanded(
                  child: _buildLeadStoryCopy(context, theme, lead, isMobile: false),
                ),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                PressableScale(
                  onPressed: () => controller.playTrackItem(lead),
                  child: AspectRatio(
                    aspectRatio: 1.08,
                    child: ArgonArtworkImage(
                      url: lead.coverUrl,
                      width: double.infinity,
                      height: double.infinity,
                      targetResolution: 480,
                      borderRadius: BorderRadius.circular(12),
                      showGlassBorder: false,
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                _buildLeadStoryCopy(context, theme, lead, isMobile: isMobile),
              ],
            ),
    );

    if (sideStories.isEmpty) return leadCard;

    final indexColumn = Container(
      padding: EdgeInsets.all(isMobile ? 16 : 20),
      decoration: BoxDecoration(
        color: theme.surfaceElevated.withValues(alpha: theme.isLight ? 0.86 : 0.52),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: ruleColor, width: 0.8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Up next',
            style: ArgonTypography.captionOf(context).copyWith(
              fontWeight: FontWeight.w600,
              fontSize: 12,
              color: theme.textMuted,
            ),
          ),
          const SizedBox(height: 12),
          for (int i = 0; i < sideStories.length; i++) ...[
            if (i > 0)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Divider(height: 1, color: ruleColor),
              ),
            _buildSidebarStoryRow(context, theme, sideStories[i], i + 1),
          ],
        ],
      ),
    );

    if (isWide) {
      return IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(flex: 63, child: leadCard),
            const SizedBox(width: 22),
            Expanded(flex: 37, child: indexColumn),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        leadCard,
        const SizedBox(height: 18),
        indexColumn,
      ],
    );
  }

  Widget _buildLeadStoryCopy(
    BuildContext context,
    ArgonThemeData theme,
    Track lead, {
    required bool isMobile,
  }) {
    final isPlayingLead = controller.currentTrack?.id == lead.id && controller.isPlaying;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text(
          controller.currentTrack?.id == lead.id ? 'Now playing' : 'Featured',
          style: ArgonTypography.captionOf(context).copyWith(
            color: theme.accent,
            fontWeight: FontWeight.w600,
            fontSize: 12,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          lead.title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: ArgonTypography.heroTitleOf(context).copyWith(
            fontSize: isMobile ? 25 : 32,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          lead.albumName.isNotEmpty && lead.albumName != lead.title
              ? '${lead.artistName}  ·  ${lead.albumName}'
              : lead.artistName,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: ArgonTypography.bodyOf(context).copyWith(
            fontSize: 14,
            color: theme.textSecondary,
          ),
        ),
        const SizedBox(height: 20),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            PressableScale(
              onPressed: () {
                if (isPlayingLead) {
                  controller.togglePlayPause();
                } else {
                  controller.playTrackItem(lead);
                }
              },
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 11),
                decoration: BoxDecoration(
                  color: theme.textPrimary,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      isPlayingLead ? Icons.pause_rounded : Icons.play_arrow_rounded,
                      color: theme.background,
                      size: 19,
                    ),
                    const SizedBox(width: 7),
                    Text(
                      isPlayingLead ? 'Pause' : 'Play',
                      style: ArgonTypography.trackTitle.copyWith(
                        color: theme.background,
                        fontSize: 13.5,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            PressableScale(
              onPressed: () => controller.startSmartRadio(lead),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 17, vertical: 11),
                decoration: BoxDecoration(
                  color: Colors.transparent,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: theme.borderLight, width: 0.9),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.sensors_rounded, color: theme.textSecondary, size: 16),
                    const SizedBox(width: 7),
                    Text(
                      'Radio',
                      style: ArgonTypography.trackTitleOf(context).copyWith(fontSize: 13),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildSidebarStoryRow(
    BuildContext context,
    ArgonThemeData theme,
    Track track,
    int ordinal,
  ) {
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () => controller.playTrackItem(track),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
        child: Row(
          children: [
            SizedBox(
              width: 28,
              child: Text(
                ordinal.toString().padLeft(2, '0'),
                style: ArgonTypography.sectionTitleOf(context).copyWith(
                  fontSize: 18,
                  color: theme.accent.withValues(alpha: 0.85),
                ),
              ),
            ),
            const SizedBox(width: 8),
            ArgonArtworkImage(
              url: track.coverUrl,
              width: 60,
              height: 60,
              targetResolution: 300,
              borderRadius: BorderRadius.circular(12),
              showGlassBorder: true,
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    track.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ArgonTypography.trackTitleOf(context),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    track.artistName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ArgonTypography.trackArtistOf(context),
                  ),
                ],
              ),
            ),
            Icon(Icons.play_circle_outline_rounded, color: theme.accent, size: 22),
          ],
        ),
      ),
    );
  }

  Widget _buildAsymmetricalMixDiptych(
    BuildContext context,
    ArgonThemeData theme,
    Color ruleColor,
    List<Playlist> playlists,
    bool isWide,
    bool isMobile,
  ) {
    final primary = playlists.first;
    final secondary = playlists.skip(1).take(2).toList();
    final primaryCover = recommendedYtCovers[primary.id] ?? primary.coverUrl;

    final primaryFeature = PressableScale(
      onPressed: () => _openItem(context, primary),
      child: Container(
        padding: EdgeInsets.all(isMobile ? 16 : 22),
        decoration: BoxDecoration(
          color: theme.surfaceCard.withValues(alpha: theme.isLight ? 0.94 : 0.72),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: ruleColor, width: 0.8),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AspectRatio(
              aspectRatio: isWide ? 1.38 : 1.22,
              child: ArgonArtworkImage(
                url: primaryCover,
                width: double.infinity,
                height: double.infinity,
                targetResolution: 480,
                borderRadius: BorderRadius.circular(12),
                showGlassBorder: false,
              ),
            ),
            const SizedBox(height: 14),
            Text(
              primary.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: ArgonTypography.sectionTitleOf(context).copyWith(fontSize: isMobile ? 21 : 24),
            ),
            if (primary.description != null && primary.description!.isNotEmpty) ...[
              const SizedBox(height: 5),
              Text(
                primary.description!,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: ArgonTypography.bodyOf(context),
              ),
            ],
          ],
        ),
      ),
    );

    if (secondary.isEmpty) return primaryFeature;

    final rightStack = Column(
      children: [
        for (int i = 0; i < secondary.length; i++) ...[
          if (i > 0) const SizedBox(height: 16),
          PressableScale(
            onPressed: () => _openItem(context, secondary[i]),
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: theme.surfaceElevated.withValues(alpha: theme.isLight ? 0.90 : 0.58),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: ruleColor, width: 0.8),
              ),
              child: Row(
                children: [
                  ArgonArtworkImage(
                    url: recommendedYtCovers[secondary[i].id] ?? secondary[i].coverUrl,
                    width: isMobile ? 86 : 114,
                    height: isMobile ? 86 : 114,
                    targetResolution: 500,
                    borderRadius: BorderRadius.circular(10),
                    showGlassBorder: false,
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          secondary[i].title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: ArgonTypography.sectionTitleOf(context).copyWith(fontSize: 18.5),
                        ),
                        if (secondary[i].description != null && secondary[i].description!.isNotEmpty) ...[
                          const SizedBox(height: 5),
                          Text(
                            secondary[i].description!,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: ArgonTypography.captionOf(context).copyWith(fontSize: 12),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );

    if (isWide) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(flex: 52, child: primaryFeature),
          const SizedBox(width: 22),
          Expanded(flex: 48, child: rightStack),
        ],
      );
    }

    return Column(
      children: [
        primaryFeature,
        const SizedBox(height: 16),
        rightStack,
      ],
    );
  }

  Widget _buildLargeFormatTrackGallery(
    BuildContext context,
    ArgonThemeData theme,
    List<CandidateTrack> candidates,
    bool isWide,
    bool isMobile,
  ) {
    final cardWidth = isWide ? 228.0 : (isMobile ? 178.0 : 204.0);
    final artSize = cardWidth;
    return ArgonScrollableShelf(
      height: artSize + 78,
      builder: (context, scrollController) {
        return ListView.separated(
          controller: scrollController,
          scrollDirection: Axis.horizontal,
          physics: const BouncingScrollPhysics(),
          itemCount: candidates.length,
          separatorBuilder: (_, __) => SizedBox(width: isMobile ? 16 : 22),
          itemBuilder: (context, idx) {
            final c = candidates[idx];
            final t = c.track;
            return SizedBox(
              width: cardWidth,
              child: Subtle3DTiltHover(
                hoverScale: 1.018,
                child: PressableScale(
                  onPressed: () => controller.playTrackItem(t),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ArgonArtworkImage(
                        url: t.coverUrl,
                        width: artSize,
                        height: artSize,
                        targetResolution: 600,
                        borderRadius: BorderRadius.circular(18),
                        showGlassBorder: true,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        t.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ArgonTypography.cardTitleOf(context).copyWith(fontSize: 15.5),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        t.artistName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ArgonTypography.trackArtistOf(context),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildLargeCatalogShelf(
    BuildContext context,
    ArgonThemeData theme,
    Color ruleColor,
    List<dynamic> items, {
    required bool isWide,
    required bool isMobile,
    required bool alternateAsymmetry,
  }) {
    final baseCardWidth = isWide ? 218.0 : (isMobile ? 172.0 : 196.0);
    return ArgonScrollableShelf(
      height: baseCardWidth + 82,
      builder: (context, scrollController) {
        return ListView.separated(
          controller: scrollController,
          scrollDirection: Axis.horizontal,
          physics: const BouncingScrollPhysics(),
          itemCount: items.length,
          separatorBuilder: (_, __) => SizedBox(width: isMobile ? 16 : 22),
          itemBuilder: (context, idx) {
            final item = items[idx];
            String title = '';
            String subtitle = '';
            String? coverUrl;
            if (item is Track) {
              title = item.title;
              subtitle = item.artistName;
              coverUrl = item.coverUrl;
            } else if (item is Album) {
              title = item.title;
              subtitle = item.artistName;
              coverUrl = item.coverUrl;
            } else if (item is Playlist) {
              title = item.title;
              subtitle = item.description ?? 'Curated Playlist';
              coverUrl = item.coverUrl;
            } else if (item is Artist) {
              title = item.name;
              subtitle = 'Artist';
              coverUrl = item.avatarUrl;
            }
            // Subtle magazine asymmetry: first item in alternating shelves gets a wider editorial plate
            final isHeroPlate = alternateAsymmetry && idx == 0 && !isMobile;
            final w = isHeroPlate ? baseCardWidth * 1.32 : baseCardWidth;
            return SizedBox(
              width: w,
              child: PressableScale(
                onPressed: () => _openItem(context, item),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ArgonArtworkImage(
                      url: coverUrl,
                      width: w,
                      height: baseCardWidth,
                      targetResolution: 600,
                      borderRadius: BorderRadius.circular(item is Artist ? baseCardWidth / 2 : 18),
                      showGlassBorder: true,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: ArgonTypography.cardTitleOf(context).copyWith(
                        fontSize: isHeroPlate ? 16.5 : 15,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: ArgonTypography.trackArtistOf(context),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildEditorialSectionHeader(
    BuildContext context,
    ArgonThemeData theme,
    Color ruleColor, {
    required String title,
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Expanded(
              child: Text(
                title,
                style: ArgonTypography.sectionTitleOf(context).copyWith(fontSize: 24),
              ),
            ),
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(width: 12),
              TextButton(
                onPressed: onAction,
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: Text(
                  actionLabel,
                  style: ArgonTypography.caption.copyWith(
                    color: theme.textSecondary,
                    fontWeight: FontWeight.w600,
                    fontSize: 12.5,
                  ),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 8),
        Container(height: 0.7, color: ruleColor),
      ],
    );
  }
}
