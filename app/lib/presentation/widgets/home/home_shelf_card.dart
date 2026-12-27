import 'package:flutter/material.dart';
import '../../../core/settings/app_settings.dart';
import '../../../core/theme/argon_colors.dart';
import '../../../core/theme/argon_motion.dart';
import '../../../core/theme/argon_theme.dart';
import '../../../core/theme/argon_typography.dart';
import '../../../core/widgets/argon_artwork.dart';
import '../../../core/widgets/argon_motion_widgets.dart';
import '../../../core/widgets/glass_container.dart';
import '../../../domain/downloads/download_manager.dart';
import '../../../domain/models/music_models.dart';
import '../player/track_share_dialog.dart';

class ShelfItemData {
  final String title;
  final String subtitle;
  final IconData icon;
  final Gradient gradient;
  final bool isLossless;
  final String? coverUrl;
  final Widget? customArtwork;
  final VoidCallback onPlay;
  final VoidCallback onTap;
  final Track? track;
  final String? explainableReason;
  final VoidCallback? onWhyThisSong;
  final VoidCallback? onStartRadio;
  final VoidCallback? onNotInterested;

  ShelfItemData({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.gradient,
    required this.isLossless,
    this.coverUrl,
    this.customArtwork,
    required this.onPlay,
    required this.onTap,
    this.track,
    this.explainableReason,
    this.onWhyThisSong,
    this.onStartRadio,
    this.onNotInterested,
  });
}

class HoverableAlbumCard extends StatefulWidget {
  final ShelfItemData item;

  const HoverableAlbumCard({super.key, required this.item});

  @override
  State<HoverableAlbumCard> createState() => _HoverableAlbumCardState();
}

class _HoverableAlbumCardState extends State<HoverableAlbumCard> {
  bool _isHovered = false;

  void _showContextMenu(BuildContext context, ShelfItemData item) {
    final theme = ArgonTheme.of(context);
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => GlassContainer(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(item.title, style: TextStyle(fontWeight: FontWeight.bold, color: theme.textPrimary)),
              subtitle: Text(item.subtitle, style: TextStyle(color: theme.textSecondary, fontSize: 12)),
            ),
            Divider(color: theme.borderSubtle),
            if (item.track != null) ...[
              ListTile(
                leading: Icon(Icons.download_rounded, color: theme.accent),
                title: Text("Download for Offline", style: TextStyle(color: theme.textPrimary)),
                onTap: () {
                  Navigator.of(ctx).pop();
                  DownloadManager.instance.queueDownload(item.track!);
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('Downloading "${item.track!.title}"')),
                  );
                },
              ),
              ListTile(
                leading: Icon(Icons.share_rounded, color: theme.textSecondary),
                title: Text("Share Track", style: TextStyle(color: theme.textPrimary)),
                onTap: () {
                  Navigator.of(ctx).pop();
                  TrackShareDialog.show(context, item.track!);
                },
              ),
            ],
            if (item.onStartRadio != null)
              ListTile(
                leading: Icon(Icons.radio_rounded, color: theme.accent),
                title: Text("Start Smart Radio", style: TextStyle(color: theme.textPrimary)),
                onTap: () {
                  Navigator.of(ctx).pop();
                  item.onStartRadio!();
                },
              ),
            if (item.onWhyThisSong != null)
              ListTile(
                leading: Icon(Icons.psychology_rounded, color: theme.textSecondary),
                title: Text("Why this song was recommended?", style: TextStyle(color: theme.textPrimary)),
                onTap: () {
                  Navigator.of(ctx).pop();
                  item.onWhyThisSong!();
                },
              ),
            if (item.onNotInterested != null)
              ListTile(
                leading: const Icon(Icons.thumb_down_outlined, color: Colors.redAccent),
                title: const Text("Not interested in this song", style: TextStyle(color: Colors.redAccent)),
                onTap: () {
                  Navigator.of(ctx).pop();
                  item.onNotInterested!();
                },
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final theme = ArgonTheme.of(context);
    final hideBadges = AppSettings().isMinimalistBadgesHidden;
    final isFluidUi = AppSettings().fluidUiMode;

    if (isFluidUi) {
      // Apple Fluid frameless editorial artwork card with album-tinted shadow & frosted play pill
      final cardTint = ArtworkColorExtractor.peekCached(item.coverUrl) ??
          ArtworkColorExtractor.fallbackTintForSeed(item.title, fallback: const Color(0xFFFA2D48));
      return RepaintBoundary(
        child: Subtle3DTiltHover(
        hoverScale: 1.025,
        onHoverChanged: (h) {
          if (mounted) setState(() => _isHovered = h);
        },
        child: GestureDetector(
            onTap: item.onTap,
            child: Container(
              key: const Key('apple_editorial_shelf_card'),
              width: 172,
              margin: const EdgeInsets.only(right: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Stack(
                    children: [
                      Container(
                        width: 172,
                        height: 158,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(18),
                          boxShadow: [
                            BoxShadow(
                              color: cardTint.withValues(alpha: theme.isLight ? 0.16 : 0.24),
                              blurRadius: 16,
                              spreadRadius: -3,
                              offset: const Offset(0, 8),
                            ),
                          ],
                        ),
                        child: item.customArtwork ??
                            ArgonArtworkImage(
                              url: item.coverUrl,
                              width: 172,
                              height: 158,
                              targetResolution: 384,
                              borderRadius: BorderRadius.circular(18),
                              showDepthShadow: false,
                              showGlassBorder: true,
                              fallbackIcon: item.icon,
                            ),
                      ),
                      if (item.onWhyThisSong != null || item.onStartRadio != null || item.onNotInterested != null)
                        Positioned(
                          top: 8,
                          right: 8,
                          child: InkWell(
                            onTap: () => _showContextMenu(context, item),
                            borderRadius: BorderRadius.circular(14),
                            child: Container(
                              padding: const EdgeInsets.all(5),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.56),
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(Icons.more_vert_rounded, size: 15, color: Colors.white),
                            ),
                          ),
                        ),
                      if (item.isLossless && !hideBadges)
                        Positioned(
                          top: 8,
                          left: 8,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.72),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(color: ArgonColors.success.withValues(alpha: 0.75), width: 0.8),
                            ),
                            child: const Text(
                              "LOSSLESS",
                              style: TextStyle(
                                fontSize: 8.5,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.6,
                                color: ArgonColors.success,
                              ),
                            ),
                          ),
                        ),
                      Positioned(
                        bottom: 10,
                        right: 10,
                        child: GestureDetector(
                          onTap: item.onPlay,
                          child: Container(
                            width: 34,
                            height: 34,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: cardTint.withValues(alpha: _isHovered ? 0.96 : 0.80),
                              border: Border.all(color: Colors.white.withValues(alpha: 0.30)),
                            ),
                            child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 20),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    item.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ArgonTypography.cardTitleOf(context).copyWith(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.3,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    item.subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ArgonTypography.captionOf(context).copyWith(fontSize: 12),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return RepaintBoundary(
      child: Subtle3DTiltHover(
      hoverScale: 1.02,
      onHoverChanged: (h) {
        if (mounted) setState(() => _isHovered = h);
      },
      child: GestureDetector(
          onTap: item.onTap,
          child: AnimatedContainer(
            duration: ArgonMotion.fast,
            width: 174,
            margin: const EdgeInsets.only(right: 16),
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: _isHovered
                  ? theme.textPrimary.withValues(alpha: theme.isLight ? 0.05 : 0.06)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Artwork Square with Hover Scale Play Button
                Stack(
                  children: [
                    SizedBox(
                      width: double.infinity,
                      height: 152,
                      child: item.customArtwork ??
                          ArgonArtworkImage(
                            url: item.coverUrl,
                            width: double.infinity,
                            height: 152,
                            targetResolution: 384,
                            borderRadius: BorderRadius.circular(12),
                            showDepthShadow: true,
                            showGlassBorder: false,
                            fallbackIcon: item.icon,
                          ),
                    ),

                    // Context Menu Trigger (More Options) — zero AnimatedOpacity saveLayer
                    if (item.onWhyThisSong != null || item.onStartRadio != null || item.onNotInterested != null)
                      Positioned(
                        top: 6,
                        right: 6,
                        child: InkWell(
                          onTap: () => _showContextMenu(context, item),
                          borderRadius: BorderRadius.circular(12),
                          child: Container(
                            padding: const EdgeInsets.all(5),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: _isHovered ? 0.68 : 0.48),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(Icons.more_vert_rounded, size: 15, color: Colors.white),
                          ),
                        ),
                      ),

                    // Lossless badge (hidden in Minimalist Mode)
                    if (item.isLossless && !hideBadges)
                      Positioned(
                        top: 8,
                        left: 8,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.72),
                            borderRadius: BorderRadius.circular(5),
                            border: Border.all(color: ArgonColors.success.withValues(alpha: 0.7), width: 0.8),
                          ),
                          child: const Text(
                            "LOSSLESS",
                            style: TextStyle(
                              fontSize: 8.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.5,
                              color: ArgonColors.success,
                            ),
                          ),
                        ),
                      ),

                    // Play Button that appears on Hover (zero off-hover AnimatedOpacity saveLayer)
                    if (_isHovered)
                      Positioned(
                        bottom: 8,
                        right: 8,
                        child: GestureDetector(
                          onTap: item.onPlay,
                          child: Container(
                            width: 36,
                            height: 36,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: theme.accent,
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.28),
                                  blurRadius: 8,
                                  offset: const Offset(0, 2),
                                ),
                              ],
                            ),
                            child: Icon(Icons.play_arrow_rounded, color: theme.playButtonForeground, size: 22),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 9),

                Text(
                  item.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: ArgonTypography.cardTitleOf(context).copyWith(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),

                Text(
                  item.subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: ArgonTypography.captionOf(context).copyWith(fontSize: 12),
                ),
                if (!hideBadges && item.explainableReason != null && item.explainableReason!.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    item.explainableReason!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: theme.textMuted,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class HomeShelfCard extends StatefulWidget {
  final String title;
  final String subtitle;
  final String? coverUrl;
  final VoidCallback onTap;
  final VoidCallback onPlay;

  const HomeShelfCard({
    super.key,
    required this.title,
    required this.subtitle,
    this.coverUrl,
    required this.onTap,
    required this.onPlay,
  });

  @override
  State<HomeShelfCard> createState() => _HomeShelfCardState();
}

class _HomeShelfCardState extends State<HomeShelfCard> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = ArgonTheme.of(context);
    return MouseRegion(
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      child: AnimatedScale(
        scale: _isHovered ? 1.03 : 1.0,
        duration: ArgonMotion.fast,
        curve: ArgonMotion.snappy,
        child: Container(
          width: 175,
          margin: const EdgeInsets.only(right: 16),
          child: GlassContainer(
            useBackdropFilter: false, // 0 MB GPU texture allocation
            padding: const EdgeInsets.all(12),
            borderRadius: ArgonRadii.radiusLg,
            onTap: widget.onTap,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Stack(
                  children: [
                    SizedBox(
                      width: double.infinity,
                      height: 125,
                      child: ArgonArtworkImage(
                        url: widget.coverUrl,
                        width: double.infinity,
                        height: 125,
                        targetResolution: 300,
                        borderRadius: BorderRadius.circular(10),
                        showGlassBorder: true,
                        fallbackIcon: Icons.music_note_rounded,
                      ),
                    ),
                    if (_isHovered)
                      Positioned(
                        bottom: 8,
                        right: 8,
                        child: GestureDetector(
                          onTap: widget.onPlay,
                          child: Container(
                            width: 36,
                            height: 36,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: theme.accent,
                            ),
                            child: Icon(Icons.play_arrow_rounded, color: theme.playButtonForeground, size: 22),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  widget.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: ArgonTypography.cardTitleOf(context),
                ),
                const SizedBox(height: 2),
                Text(
                  widget.subtitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: ArgonTypography.captionOf(context),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class SkeletonShelfCard extends StatelessWidget {
  final int seedIndex;
  const SkeletonShelfCard({super.key, this.seedIndex = 0});

  @override
  Widget build(BuildContext context) {
    final theme = ArgonTheme.of(context);
    final seedTint = Color.lerp(
      theme.accent,
      ArtworkColorExtractor.fallbackTintForSeed('skeleton_$seedIndex', fallback: theme.accent),
      0.38,
    );
    return Container(
      width: 175,
      margin: const EdgeInsets.only(right: 16),
      child: GlassContainer(
        useBackdropFilter: false,
        padding: const EdgeInsets.all(12),
        borderRadius: ArgonRadii.radiusLg,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AlbumArtSkeletonShimmer(
              width: double.infinity,
              height: 125,
              borderRadius: BorderRadius.circular(10),
              tintColor: seedTint,
              centerIcon: Icons.album_rounded,
            ),
            const SizedBox(height: 12),
            AlbumArtSkeletonShimmer(
              width: 112,
              height: 12,
              borderRadius: BorderRadius.circular(4),
              tintColor: seedTint,
            ),
            const SizedBox(height: 6),
            AlbumArtSkeletonShimmer(
              width: 78,
              height: 10,
              borderRadius: BorderRadius.circular(4),
              tintColor: seedTint,
            ),
          ],
        ),
      ),
    );
  }
}
