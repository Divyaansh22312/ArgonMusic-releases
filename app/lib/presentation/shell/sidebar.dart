import 'package:flutter/material.dart';
import '../../core/database/app_database.dart';
import '../../core/l10n/app_localizations.dart';
import '../../core/settings/app_settings.dart';
import '../../core/theme/argon_motion.dart';
import '../../core/theme/argon_theme.dart';
import '../../core/theme/argon_typography.dart';
import '../../core/widgets/argon_artwork.dart';
import '../../domain/auth/youtube_auth_service.dart';
import '../controllers/player_controller.dart';

enum ShellNavPage {
  home,
  explore,
  library,
  search,
  aiMixes,
  settings,
}

class ArgonSidebar extends StatelessWidget {
  final ShellNavPage currentPage;
  final ValueChanged<ShellNavPage> onPageSelected;
  final ValueChanged<String>? onPlaylistSelected;
  final ValueChanged<LocalPlaylist>? onLocalPlaylistSelected;
  final VoidCallback? onCreatePlaylist;
  final VoidCallback? onToggleCollapse;
  final PlayerController? controller;
  final String? activePlaylistId;
  final bool isRail;

  const ArgonSidebar({
    super.key,
    required this.currentPage,
    required this.onPageSelected,
    this.onPlaylistSelected,
    this.onLocalPlaylistSelected,
    this.onCreatePlaylist,
    this.onToggleCollapse,
    this.controller,
    this.activePlaylistId,
    this.isRail = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = ArgonTheme.of(context);
    final isLight = theme.isLight;
    final edgeTone = isLight
        ? theme.backgroundSecondary.withValues(alpha: 0.72)
        : theme.backgroundSecondary.withValues(alpha: 0.78);
    final midTone = isLight
        ? theme.backgroundSecondary.withValues(alpha: 0.34)
        : theme.backgroundSecondary.withValues(alpha: 0.32);

    // Seamless glide-merged sidebar: soft tonal wash that dissolves smoothly
    // into the main canvas with zero boxy floating card borders.
    return LayoutBuilder(
      builder: (context, constraints) {
        final effectiveRail = isRail || constraints.maxWidth < 170;
        return ClipRect(
          child: Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
                colors: [
                  edgeTone,
                  midTone,
                  theme.background.withValues(alpha: 0.0),
                ],
                stops: const [0.0, 0.74, 1.0],
              ),
            ),
            child: Stack(
              children: [
                // Whisper-thin vertical hairline that fades out at top & bottom
                Positioned(
                  top: 20,
                  bottom: 20,
                  right: 0,
                  width: 1,
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Colors.transparent,
                            theme.borderSubtle.withValues(alpha: isLight ? 0.55 : 0.45),
                            Colors.transparent,
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: EdgeInsets.fromLTRB(effectiveRail ? 8 : 16, 18, effectiveRail ? 8 : 14, 14),
                  child: Column(
                    crossAxisAlignment: effectiveRail ? CrossAxisAlignment.center : CrossAxisAlignment.start,
                    children: [
                      // Logo & Branding + Collapse Glide Handle
                      Padding(
                        padding: EdgeInsets.symmetric(horizontal: effectiveRail ? 0 : 6, vertical: 4),
                        child: Row(
                          mainAxisAlignment: effectiveRail ? MainAxisAlignment.center : MainAxisAlignment.start,
                          children: [
                            InkWell(
                              onTap: effectiveRail && onToggleCollapse != null
                                  ? onToggleCollapse
                                  : () => onPageSelected(ShellNavPage.home),
                              borderRadius: BorderRadius.circular(10),
                              child: Container(
                                width: 32,
                                height: 32,
                                decoration: BoxDecoration(
                                  color: theme.logoBackground,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(10),
                                  child: Image.asset(
                                    'assets/images/logo.png',
                                    width: 32,
                                    height: 32,
                                    fit: BoxFit.cover,
                                    errorBuilder: (context, error, stackTrace) => Icon(
                                      Icons.graphic_eq_rounded,
                                      color: theme.logoForeground,
                                      size: 20,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            if (!effectiveRail) ...[
                              const SizedBox(width: 11),
                              Expanded(
                                child: Text(
                                  "ArgonMusic",
                                  style: TextStyle(
                                    fontFamily: ArgonTypography.fontFamily,
                                    fontSize: 18,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: -0.5,
                                    color: theme.textPrimary,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              if (onToggleCollapse != null)
                                IconButton(
                                  constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                                  padding: EdgeInsets.zero,
                                  icon: Icon(
                                    Icons.chevron_left_rounded,
                                    size: 18,
                                    color: theme.textMuted,
                                  ),
                                  tooltip: 'Collapse sidebar',
                                  onPressed: onToggleCollapse,
                                ),
                            ],
                          ],
                        ),
                      ),

                      if (effectiveRail && onToggleCollapse != null) ...[
                        const SizedBox(height: 6),
                        IconButton(
                          constraints: const BoxConstraints(minWidth: 32, minHeight: 28),
                          padding: EdgeInsets.zero,
                          icon: Icon(Icons.chevron_right_rounded, size: 18, color: theme.textMuted),
                          tooltip: 'Expand sidebar',
                          onPressed: onToggleCollapse,
                        ),
                      ],

                      const SizedBox(height: 16),

                      // Primary Nav Items with smooth sliding active indicator
                      _buildSlidingNavSection(theme, effectiveRail),

                      const SizedBox(height: 14),
                      Container(
                        height: 1,
                        margin: EdgeInsets.symmetric(horizontal: effectiveRail ? 6 : 6),
                        color: theme.borderSubtle.withValues(alpha: 0.45),
                      ),
                      const SizedBox(height: 12),

                      // Quick Library & Created Playlists
                      Expanded(
                        child: ListView(
                          padding: EdgeInsets.zero,
                          physics: const BouncingScrollPhysics(),
                          children: [
                            if (!effectiveRail)
                              Padding(
                                padding: const EdgeInsets.fromLTRB(8, 0, 4, 6),
                                child: Text(
                                  "COLLECTION",
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 1.1,
                                    color: theme.textMuted,
                                  ),
                                ),
                              ),
                            _buildCollectionTile(
                              icon: Icons.favorite_rounded,
                              title: AppL10n.t('liked_songs'),
                              isSelected: activePlaylistId == 'liked_songs',
                              theme: theme,
                              effectiveRail: effectiveRail,
                              onTap: () => onPlaylistSelected?.call("Liked Songs"),
                            ),
                            _buildCollectionTile(
                              icon: Icons.download_done_rounded,
                              title: AppL10n.t('downloads'),
                              isSelected: activePlaylistId == 'downloads',
                              theme: theme,
                              effectiveRail: effectiveRail,
                              onTap: () => onPlaylistSelected?.call("Downloads"),
                            ),
                            _buildCollectionTile(
                              icon: Icons.history_rounded,
                              title: AppL10n.t('history'),
                              isSelected: false,
                              theme: theme,
                              effectiveRail: effectiveRail,
                              onTap: () => onPlaylistSelected?.call("History"),
                            ),
                            if (controller != null) ...[
                              const SizedBox(height: 14),
                              if (!effectiveRail)
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(8, 0, 2, 6),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          AppL10n.t('playlists').toUpperCase(),
                                          style: TextStyle(
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w700,
                                            letterSpacing: 1.1,
                                            color: theme.textMuted,
                                          ),
                                        ),
                                      ),
                                      if (onCreatePlaylist != null)
                                        InkWell(
                                          onTap: onCreatePlaylist,
                                          borderRadius: BorderRadius.circular(6),
                                          child: Padding(
                                            padding: const EdgeInsets.all(4),
                                            child: Icon(
                                              Icons.add_rounded,
                                              size: 16,
                                              color: theme.textSecondary,
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                )
                              else if (onCreatePlaylist != null)
                                _buildCollectionTile(
                                  icon: Icons.add_rounded,
                                  title: "New Playlist",
                                  isSelected: false,
                                  theme: theme,
                                  effectiveRail: effectiveRail,
                                  onTap: onCreatePlaylist!,
                                ),
                              _buildCreatedPlaylistsList(theme, effectiveRail),
                            ],
                          ],
                        ),
                      ),

                      const SizedBox(height: 8),
                      // Grounded Account & Profile Footer Pill
                      _buildAccountFooter(theme, effectiveRail),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildCreatedPlaylistsList(ArgonThemeData theme, bool effectiveRail) {
    return _SidebarPlaylistsSection(
      database: controller!.database,
      theme: theme,
      effectiveRail: effectiveRail,
      activePlaylistId: activePlaylistId,
      onCreatePlaylist: onCreatePlaylist,
      onGoLibrary: () => onPageSelected(ShellNavPage.library),
      onSelectPlaylist: (pl) {
        if (onLocalPlaylistSelected != null) {
          onLocalPlaylistSelected!(pl);
        } else {
          onPlaylistSelected?.call(pl.name);
        }
      },
    );
  }

  Widget _buildAccountFooter(ArgonThemeData theme, bool effectiveRail) {
    return ListenableBuilder(
      listenable: YouTubeAuthService(),
      builder: (context, _) {
        final auth = YouTubeAuthService();
        final isAuth = auth.isAuthenticated;
        final displayName = AppSettings().userDisplayName.trim();
        final label = isAuth
            ? (auth.userEmail?.split('@').first ?? 'Signed In')
            : (displayName.isNotEmpty ? displayName : 'Account & Profile');
        final initial = label.isNotEmpty ? label[0].toUpperCase() : 'A';

        final inner = Padding(
          padding: EdgeInsets.symmetric(horizontal: effectiveRail ? 4 : 8, vertical: 8),
          child: Row(
            mainAxisAlignment: effectiveRail ? MainAxisAlignment.center : MainAxisAlignment.start,
            children: [
              Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: isAuth
                      ? theme.accent.withValues(alpha: 0.22)
                      : theme.textPrimary.withValues(alpha: 0.10),
                  border: Border.all(
                    color: isAuth ? theme.accent.withValues(alpha: 0.55) : theme.borderSubtle,
                  ),
                ),
                child: Center(
                  child: Text(
                    initial,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: isAuth ? theme.accent : theme.textPrimary,
                    ),
                  ),
                ),
              ),
              if (!effectiveRail) ...[
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: theme.textSecondary,
                    ),
                  ),
                ),
                Icon(Icons.more_horiz_rounded, size: 16, color: theme.textMuted),
              ],
            ],
          ),
        );

        return Material(
          color: theme.textPrimary.withValues(alpha: theme.isLight ? 0.04 : 0.05),
          borderRadius: BorderRadius.circular(10),
          child: InkWell(
            onTap: () => onPlaylistSelected?.call("Account"),
            borderRadius: BorderRadius.circular(10),
            child: effectiveRail ? Tooltip(message: label, child: inner) : inner,
          ),
        );
      },
    );
  }

  static const double _navItemSlotHeight = 42.0;
  static const List<({ShellNavPage page, IconData icon, String label})> _navItems = [
    (page: ShellNavPage.home, icon: Icons.home_rounded, label: 'Home'),
    (page: ShellNavPage.explore, icon: Icons.explore_rounded, label: 'Explore'),
    (page: ShellNavPage.library, icon: Icons.library_music_rounded, label: 'Library'),
    (page: ShellNavPage.search, icon: Icons.search_rounded, label: 'Search'),
    (page: ShellNavPage.settings, icon: Icons.settings_rounded, label: 'Settings'),
  ];

  Widget _buildSlidingNavSection(ArgonThemeData theme, bool effectiveRail) {
    final selectedIndex = _navItems.indexWhere((e) => e.page == currentPage).clamp(0, _navItems.length - 1);
    final isAppleFluid = AppSettings().appleFluidUiMode;
    final reduce = AppSettings().reduceMotion;
    final appleTint = ArtworkColorExtractor.latestExtractedColor ?? const Color(0xFFFA2D48);
    final appleSelectedTint = Color.lerp(appleTint, const Color(0xFFFA2D48), 0.55)!;
    final indicatorColor = isAppleFluid ? appleSelectedTint : theme.accent;

    return SizedBox(
      height: _navItemSlotHeight * _navItems.length,
      child: Stack(
        children: [
          // Clean, low-glare sliding active pill (human editorial aesthetic)
          AnimatedPositioned(
            duration: ArgonMotion.getDuration(const Duration(milliseconds: 220), reduce),
            curve: ArgonMotion.outExpo,
            top: selectedIndex * _navItemSlotHeight + 2,
            left: 0,
            right: 0,
            height: _navItemSlotHeight - 4,
            child: IgnorePointer(
              child: Container(
                decoration: BoxDecoration(
                  color: isAppleFluid
                      ? appleSelectedTint.withValues(alpha: theme.isLight ? 0.14 : 0.20)
                      : theme.textPrimary.withValues(alpha: theme.isLight ? 0.08 : 0.09),
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
          ),

          // Crisp left accent indicator bar
          AnimatedPositioned(
            duration: ArgonMotion.getDuration(const Duration(milliseconds: 240), reduce),
            curve: ArgonMotion.outExpo,
            top: selectedIndex * _navItemSlotHeight + 11,
            left: effectiveRail ? 2 : 3,
            width: 3,
            height: _navItemSlotHeight - 22,
            child: IgnorePointer(
              child: Container(
                decoration: BoxDecoration(
                  color: indicatorColor,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
          ),

          // Nav item rows (localized reactively via AppL10n!)
          Column(
            children: _navItems
                .map(
                  (item) => SizedBox(
                    height: _navItemSlotHeight,
                    child: _buildNavItem(
                      icon: item.icon,
                      label: AppL10n.t(item.label.toLowerCase()),
                      page: item.page,
                      theme: theme,
                      effectiveRail: effectiveRail,
                    ),
                  ),
                )
                .toList(),
          ),
        ],
      ),
    );
  }

  Widget _buildNavItem({
    required IconData icon,
    required String label,
    required ShellNavPage page,
    required ArgonThemeData theme,
    required bool effectiveRail,
  }) {
    final isSelected = currentPage == page && activePlaylistId == null;
    final isAppleFluid = AppSettings().appleFluidUiMode;
    final isFestive = theme.themeId == 'argon_festive';

    final content = Container(
      padding: EdgeInsets.symmetric(horizontal: effectiveRail ? 8 : 14, vertical: 9),
      alignment: effectiveRail ? Alignment.center : Alignment.centerLeft,
      child: Row(
        mainAxisAlignment: effectiveRail ? MainAxisAlignment.center : MainAxisAlignment.start,
        children: [
          Stack(
            clipBehavior: Clip.none,
            children: [
              Icon(
                icon,
                size: 19,
                color: isSelected
                    ? (isAppleFluid ? const Color(0xFFFA2D48) : theme.accent)
                    : theme.textSecondary,
              ),
              if (isSelected && isFestive)
                const Positioned(
                  right: -6,
                  top: -4,
                  child: Icon(
                    Icons.ac_unit_rounded,
                    size: 10,
                    color: Colors.white,
                  ),
                ),
            ],
          ),
          if (!effectiveRail) ...[
            const SizedBox(width: 13),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: ArgonTypography.fontFamily,
                  fontSize: 13.5,
                  fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                  color: isSelected ? theme.textPrimary : theme.textSecondary,
                ),
              ),
            ),
          ],
        ],
      ),
    );

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1.5),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () => onPageSelected(page),
          borderRadius: BorderRadius.circular(10),
          child: effectiveRail ? Tooltip(message: label, child: content) : content,
        ),
      ),
    );
  }

  Widget _buildCollectionTile({
    required IconData icon,
    required String title,
    required VoidCallback onTap,
    required ArgonThemeData theme,
    required bool effectiveRail,
    bool isSelected = false,
  }) {
    final tile = Padding(
      padding: EdgeInsets.symmetric(horizontal: effectiveRail ? 4 : 8, vertical: 6.5),
      child: Row(
        mainAxisAlignment: effectiveRail ? MainAxisAlignment.center : MainAxisAlignment.start,
        children: [
          Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(
              color: isSelected
                  ? theme.accent.withValues(alpha: 0.16)
                  : theme.textPrimary.withValues(alpha: theme.isLight ? 0.05 : 0.06),
              borderRadius: BorderRadius.circular(7),
            ),
            child: Icon(
              icon,
              color: isSelected ? theme.accent : theme.textSecondary,
              size: 15,
            ),
          ),
          if (!effectiveRail) ...[
            const SizedBox(width: 11),
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                  color: isSelected ? theme.textPrimary : theme.textSecondary,
                ),
              ),
            ),
          ],
        ],
      ),
    );

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1.5),
      child: Material(
        color: isSelected
            ? theme.textPrimary.withValues(alpha: theme.isLight ? 0.08 : 0.09)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(8),
          child: effectiveRail ? Tooltip(message: title, child: tile) : tile,
        ),
      ),
    );
  }
}

class _SidebarPlaylistMeta {
  final LocalPlaylist playlist;
  final int trackCount;
  final String firstCoverUrl;

  const _SidebarPlaylistMeta({
    required this.playlist,
    required this.trackCount,
    required this.firstCoverUrl,
  });
}

/// Stateful playlist list driven by [AppDatabase.playlistsRevision] rather than
/// Drift's stream store, preventing redundant queries during sidebar collapse animations
/// and avoiding delayed stream-close timers on dispose.
class _SidebarPlaylistsSection extends StatefulWidget {
  final AppDatabase database;
  final ArgonThemeData theme;
  final bool effectiveRail;
  final String? activePlaylistId;
  final VoidCallback? onCreatePlaylist;
  final VoidCallback onGoLibrary;
  final ValueChanged<LocalPlaylist> onSelectPlaylist;

  const _SidebarPlaylistsSection({
    required this.database,
    required this.theme,
    required this.effectiveRail,
    required this.activePlaylistId,
    required this.onCreatePlaylist,
    required this.onGoLibrary,
    required this.onSelectPlaylist,
  });

  @override
  State<_SidebarPlaylistsSection> createState() => _SidebarPlaylistsSectionState();
}

class _SidebarPlaylistsSectionState extends State<_SidebarPlaylistsSection> {
  List<_SidebarPlaylistMeta> _items = const [];

  @override
  void initState() {
    super.initState();
    widget.database.playlistsRevision.addListener(_refresh);
    _refresh();
  }

  @override
  void didUpdateWidget(covariant _SidebarPlaylistsSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.database != widget.database) {
      oldWidget.database.playlistsRevision.removeListener(_refresh);
      widget.database.playlistsRevision.addListener(_refresh);
      _refresh();
    }
  }

  @override
  void dispose() {
    widget.database.playlistsRevision.removeListener(_refresh);
    super.dispose();
  }

  Future<void> _refresh() async {
    try {
      final playlists = await widget.database.getAllPlaylists();
      final loaded = <_SidebarPlaylistMeta>[];
      for (final pl in playlists) {
        final tracks = await widget.database.getTracksForPlaylist(pl.id);
        final firstCover = tracks
            .map((t) => t.coverUrl ?? '')
            .firstWhere((u) => u.isNotEmpty, orElse: () => '');
        loaded.add(
          _SidebarPlaylistMeta(
            playlist: pl,
            trackCount: tracks.length,
            firstCoverUrl: firstCover,
          ),
        );
      }
      if (mounted) {
        setState(() => _items = loaded);
      }
    } catch (_) {
      // Database may already be closing during widget teardown.
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = widget.theme;
    final effectiveRail = widget.effectiveRail;

    if (_items.isEmpty) {
      if (effectiveRail) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: InkWell(
          onTap: widget.onCreatePlaylist ?? widget.onGoLibrary,
          borderRadius: BorderRadius.circular(8),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
            child: Text(
              "+ Create your first playlist",
              style: TextStyle(
                fontSize: 12,
                color: theme.textMuted,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ),
      );
    }

    return Column(
      children: _items.map((item) {
        final pl = item.playlist;
        final isSel = widget.activePlaylistId == pl.id;
        final tint = Color(pl.colorValue);
        final row = Padding(
          padding: EdgeInsets.symmetric(horizontal: effectiveRail ? 4 : 8, vertical: 6),
          child: Row(
            mainAxisAlignment: effectiveRail ? MainAxisAlignment.center : MainAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: item.firstCoverUrl.isNotEmpty
                    ? ArgonArtworkImage(
                        url: item.firstCoverUrl,
                        width: 28,
                        height: 28,
                        targetResolution: 128,
                        borderRadius: BorderRadius.circular(6),
                        showDepthShadow: false,
                        showGlassBorder: false,
                        fallbackIcon: Icons.queue_music_rounded,
                      )
                    : Container(
                        width: 28,
                        height: 28,
                        decoration: BoxDecoration(
                          color: tint.withValues(alpha: theme.isLight ? 0.14 : 0.22),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Icon(
                          Icons.queue_music_rounded,
                          size: 15,
                          color: isSel ? theme.accent : tint,
                        ),
                      ),
              ),
              if (!effectiveRail) ...[
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        pl.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: isSel ? FontWeight.w700 : FontWeight.w500,
                          color: isSel ? theme.textPrimary : theme.textSecondary,
                        ),
                      ),
                      if (item.trackCount > 0)
                        Text(
                          "${item.trackCount} track${item.trackCount == 1 ? '' : 's'}",
                          maxLines: 1,
                          style: TextStyle(
                            fontSize: 10.5,
                            color: theme.textMuted,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        );

        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 1.5),
          child: Material(
            color: isSel
                ? theme.textPrimary.withValues(alpha: theme.isLight ? 0.08 : 0.10)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
            child: InkWell(
              onTap: () => widget.onSelectPlaylist(pl),
              borderRadius: BorderRadius.circular(8),
              child: effectiveRail ? Tooltip(message: pl.name, child: row) : row,
            ),
          ),
        );
      }).toList(),
    );
  }
}
