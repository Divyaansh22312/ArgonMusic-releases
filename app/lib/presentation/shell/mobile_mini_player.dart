import 'package:flutter/material.dart';
import '../../core/settings/app_settings.dart';
import '../../core/theme/argon_theme.dart';
import '../../core/widgets/argon_artwork.dart';
import '../../core/widgets/argon_motion_widgets.dart';
import '../controllers/player_controller.dart';
import '../widgets/common/quick_style_switcher.dart';

/// Advanced Mobile Miniplayer:
/// - Renders the current song's cover art as a rich scrimmed backdrop
/// - Includes crisp playback controls (Previous, Play/Pause, Next, Like heart)
/// - Live interactive progress bar at bottom & queue tap
class MobileMiniPlayer extends StatelessWidget {
  final PlayerController controller;
  final VoidCallback? onExpandPlayer;
  final VoidCallback? onOpenFullscreen;
  final VoidCallback? onOpenQueue;
  final ValueChanged<dynamic>? onOpenDetail;

  const MobileMiniPlayer({
    super.key,
    required this.controller,
    this.onExpandPlayer,
    this.onOpenFullscreen,
    this.onOpenQueue,
    this.onOpenDetail,
  });

  @override
  Widget build(BuildContext context) {
    final theme = ArgonTheme.of(context);
    final track = controller.currentTrack;
    if (track == null) return const SizedBox.shrink();

    final isEditorial = AppSettings().editorialStudioMode;
    final isFluidUi = AppSettings().fluidUiMode;
    final isMinHairline = AppSettings().isMinimalistHairline;
    final albumTint = ArtworkColorExtractor.peekCached(track.coverUrl) ??
        ArtworkColorExtractor.fallbackTintForSeed(track.title, fallback: const Color(0xFFFA2D48));
    final appleTint = Color.lerp(albumTint, const Color(0xFFFA2D48), 0.35)!;

    if (isEditorial) {
      final paperBg = theme.surfaceCard;
      final ink = theme.textPrimary;
      final muted = theme.textSecondary;
      final rule = theme.borderLight.withValues(alpha: theme.isLight ? 0.34 : 0.24);
      final tint = ArtworkColorExtractor.peekCached(track.coverUrl);
      final tintedSurface = tint != null
          ? Color.lerp(paperBg, tint, theme.isLight ? 0.05 : 0.09) ?? paperBg
          : paperBg;
      return Padding(
        padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
        child: GestureDetector(
          onTap: onExpandPlayer ?? onOpenFullscreen,
          onVerticalDragEnd: (details) {
            if ((details.primaryVelocity ?? 0) < -120) {
              (onExpandPlayer ?? onOpenFullscreen)?.call();
            }
          },
          onHorizontalDragEnd: (details) {
            final v = details.primaryVelocity ?? 0;
            if (v < -300) controller.next();
            if (v > 300) controller.previous();
          },
          child: ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: Container(
              key: const Key('editorial_studio_mobile_mini'),
              height: 66,
              decoration: BoxDecoration(
                color: tintedSurface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: rule, width: 0.9),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: theme.isLight ? 0.08 : 0.28),
                    blurRadius: 16,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: Column(
                children: [
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      child: Row(
                        children: [
                          ArgonArtworkImage(
                            url: track.coverUrl,
                            width: 44,
                            height: 44,
                            targetResolution: 256,
                            borderRadius: BorderRadius.circular(8),
                            showDepthShadow: false,
                            showGlassBorder: false,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  track.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontFamily: 'Georgia',
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: -0.2,
                                    color: ink,
                                  ),
                                ),
                                const SizedBox(height: 1.5),
                                Text(
                                  track.artistName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w500,
                                    color: muted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          PressableScale(
                            onPressed: controller.previous,
                            child: Padding(
                              padding: const EdgeInsets.all(6),
                              child: Icon(Icons.skip_previous_rounded, color: ink.withValues(alpha: 0.8), size: 21),
                            ),
                          ),
                          const SizedBox(width: 2),
                          PressableScale(
                            onPressed: controller.togglePlayPause,
                            scaleDown: 0.90,
                            child: Container(
                              width: 36,
                              height: 36,
                              decoration: BoxDecoration(
                                color: ink,
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                controller.isPlaying
                                    ? Icons.pause_rounded
                                    : Icons.play_arrow_rounded,
                                color: paperBg,
                                size: 20,
                              ),
                            ),
                          ),
                          const SizedBox(width: 2),
                          PressableScale(
                            onPressed: controller.next,
                            child: Padding(
                              padding: const EdgeInsets.all(6),
                              child: Icon(Icons.skip_next_rounded, color: ink.withValues(alpha: 0.8), size: 21),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  // Whisper-thin bottom progress hairline
                  ValueListenableBuilder<int>(
                    valueListenable: controller.positionNotifier,
                    builder: (context, posMs, _) {
                      final dur = controller.durationMs > 0
                          ? controller.durationMs
                          : track.durationMs;
                      final frac = dur > 0 ? (posMs / dur).clamp(0.0, 1.0) : 0.0;
                      return LinearProgressIndicator(
                        value: frac,
                        minHeight: 2.0,
                        backgroundColor: rule.withValues(alpha: 0.5),
                        valueColor: AlwaysStoppedAnimation<Color>(
                          tint != null
                              ? Color.lerp(ink, tint, 0.35) ?? theme.accent
                              : theme.accent,
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 0, 10, 6),
      child: GestureDetector(
        onTap: onExpandPlayer ?? onOpenFullscreen,
        onVerticalDragUpdate: (details) {
          if ((details.primaryDelta ?? 0) < -12) {
            (onExpandPlayer ?? onOpenFullscreen)?.call();
          }
        },
        onVerticalDragEnd: (details) {
          if ((details.primaryVelocity ?? 0) < -120) {
            (onExpandPlayer ?? onOpenFullscreen)?.call();
          }
        },
        onHorizontalDragEnd: (details) {
          final v = details.primaryVelocity ?? 0;
          if (v < -300) controller.next();
          if (v > 300) controller.previous();
        },
        child: ClipRRect(
          borderRadius: BorderRadius.circular(isFluidUi ? 22 : (isMinHairline ? 14 : 18)),
          child: SizedBox(
            height: 70,
            child: Stack(
              fit: StackFit.expand,
              children: [
                // Zero-saveLayer pre-softened micro-decoded cover art wash
                // (28px bilinear upscale = smooth blur with 0 GPU blur passes & 0 offscreen textures)
                if (!isMinHairline && track.coverUrl != null && track.coverUrl!.isNotEmpty)
                  RepaintBoundary(
                    child: ArgonArtworkImage(
                      url: track.coverUrl,
                      width: 400,
                      height: 80,
                      targetResolution: 28,
                      filterQuality: FilterQuality.medium,
                      fit: BoxFit.cover,
                      showDepthShadow: false,
                      showGlassBorder: false,
                    ),
                  )
                else
                  Container(color: theme.surfaceElevated),

                // Frosted high-contrast scrim over pre-blurred artwork
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: isFluidUi
                          ? [
                              Color.lerp(const Color(0xFF14151C), appleTint, 0.36)!.withValues(alpha: 0.80),
                              Color.lerp(const Color(0xFF1B1D28), appleTint, 0.24)!.withValues(alpha: 0.72),
                            ]
                          : (isMinHairline
                              ? [
                                  theme.surfaceCard.withValues(alpha: theme.isLight ? 0.94 : 0.88),
                                  theme.surfaceCard.withValues(alpha: theme.isLight ? 0.90 : 0.84),
                                ]
                              : [
                                  Colors.black.withValues(alpha: 0.72),
                                  Colors.black.withValues(alpha: 0.56),
                                ]),
                    ),
                  ),
                ),

                // Foreground border hairline + controls
                Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(isFluidUi ? 22 : (isMinHairline ? 14 : 18)),
                    border: Border.all(
                      color: isFluidUi
                          ? appleTint.withValues(alpha: 0.42)
                          : (isMinHairline
                              ? theme.textPrimary.withValues(alpha: 0.10)
                              : Colors.white.withValues(alpha: 0.16)),
                      width: isMinHairline ? 0.8 : (isFluidUi ? 1.1 : 0.9),
                    ),
                  ),
                  child: Column(
                    children: [
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          child: Row(
                            children: [
                              ArgonArtworkImage(
                                url: track.coverUrl,
                                width: 46,
                                height: 46,
                                borderRadius: BorderRadius.circular(isFluidUi ? 12 : 10),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Flexible(
                                          child: Text(
                                            track.title,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              color: isMinHairline ? theme.textPrimary : Colors.white,
                                              fontWeight: FontWeight.w700,
                                              fontSize: 13.5,
                                            ),
                                          ),
                                        ),
                                        if (controller.isPlaying) ...[
                                          const SizedBox(width: 6),
                                          MiniLiveSpectrumBars(
                                            isPlaying: controller.isPlaying,
                                            color: theme.accent,
                                          ),
                                        ],
                                      ],
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      track.artistName,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: isMinHairline
                                            ? theme.textSecondary
                                            : Colors.white.withValues(alpha: 0.72),
                                        fontSize: 11.5,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              FutureBuilder<bool>(
                                future: controller.isTrackLiked(track.id),
                                builder: (context, snap) {
                                  final liked = snap.data ?? false;
                                  return IconButton(
                                    visualDensity: VisualDensity.compact,
                                    icon: Icon(
                                      liked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                                      color: liked
                                          ? (isFluidUi
                                              ? const Color(0xFFFA2D48)
                                              : (theme.isLight ? Colors.greenAccent : theme.accent))
                                          : (isMinHairline ? theme.textSecondary : Colors.white70),
                                      size: 20,
                                    ),
                                    onPressed: () => controller.toggleLikeTrack(track),
                                  );
                                },
                              ),
                              IconButton(
                                visualDensity: VisualDensity.compact,
                                icon: Icon(
                                  Icons.skip_previous_rounded,
                                  color: isMinHairline ? theme.textPrimary : Colors.white,
                                  size: 22,
                                ),
                                onPressed: controller.previous,
                              ),
                              MorphingPlayPauseButton(
                                isPlaying: controller.isPlaying,
                                size: 36,
                                iconSize: 20,
                                onTap: controller.togglePlayPause,
                              ),
                              IconButton(
                                visualDensity: VisualDensity.compact,
                                icon: Icon(
                                  Icons.skip_next_rounded,
                                  color: isMinHairline ? theme.textPrimary : Colors.white,
                                  size: 22,
                                ),
                                onPressed: controller.next,
                              ),
                              IconButton(
                                visualDensity: VisualDensity.compact,
                                icon: Icon(
                                  Icons.queue_music_rounded,
                                  color: isMinHairline ? theme.textSecondary : Colors.white70,
                                  size: 19,
                                ),
                                onPressed: onOpenQueue ?? onExpandPlayer ?? onOpenFullscreen,
                              ),
                            ],
                          ),
                        ),
                      ),
                      // Bottom edge premium thin glowing progress indicator
                      ValueListenableBuilder<int>(
                        valueListenable: controller.positionNotifier,
                        builder: (_, posMs, __) {
                          final dur = controller.durationMs > 0
                              ? controller.durationMs
                              : (track.durationMs > 0 ? track.durationMs : 1);
                          final ratio = (posMs / dur).clamp(0.0, 1.0);
                          final barColor = isFluidUi ? const Color(0xFFFA2D48) : theme.sliderActiveTrack;
                          return SizedBox(
                            height: 3.0,
                            width: double.infinity,
                            child: LayoutBuilder(
                              builder: (_, barConstraints) {
                                final fillW = barConstraints.maxWidth * ratio;
                                return Stack(
                                  clipBehavior: Clip.none,
                                  alignment: Alignment.centerLeft,
                                  children: [
                                    Container(
                                      height: 2.2,
                                      width: double.infinity,
                                      color: isMinHairline
                                          ? theme.textPrimary.withValues(alpha: 0.08)
                                          : Colors.white12,
                                    ),
                                    if (fillW > 0.5)
                                      Container(
                                        height: 2.6,
                                        width: fillW,
                                        decoration: BoxDecoration(
                                          borderRadius: BorderRadius.circular(2),
                                          gradient: LinearGradient(
                                            colors: [
                                              barColor.withValues(alpha: 0.85),
                                              Color.lerp(barColor, Colors.white, 0.28)!,
                                            ],
                                          ),
                                          boxShadow: [
                                            BoxShadow(
                                              color: barColor.withValues(alpha: 0.55),
                                              blurRadius: 6,
                                              spreadRadius: 0.5,
                                            ),
                                          ],
                                        ),
                                      ),
                                    if (fillW > 2)
                                      Positioned(
                                        left: (fillW - 3).clamp(0.0, barConstraints.maxWidth - 6),
                                        child: Container(
                                          width: 6,
                                          height: 6,
                                          decoration: BoxDecoration(
                                            shape: BoxShape.circle,
                                            color: Colors.white,
                                            boxShadow: [
                                              BoxShadow(
                                                color: barColor.withValues(alpha: 0.85),
                                                blurRadius: 7,
                                                spreadRadius: 1.5,
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                  ],
                                );
                              },
                            ),
                          );
                        },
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
