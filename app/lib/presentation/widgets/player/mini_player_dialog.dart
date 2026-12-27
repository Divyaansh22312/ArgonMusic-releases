import 'dart:ui';
import 'package:flutter/material.dart';
import '../../../core/settings/app_settings.dart';
import '../../../core/theme/argon_colors.dart';
import '../../../core/widgets/argon_artwork.dart';
import '../../../core/widgets/argon_motion_widgets.dart';
import '../../controllers/player_controller.dart';
import '../../screens/fullscreen_now_playing.dart';

Future<void> showMiniPlayerDialog(BuildContext context, PlayerController controller) {
  return showDialog(
    context: context,
    barrierColor: Colors.black38,
    builder: (context) => _MiniPlayerDialogContent(controller: controller),
  );
}

class _MiniPlayerDialogContent extends StatelessWidget {
  final PlayerController controller;

  const _MiniPlayerDialogContent({required this.controller});

  String _formatTime(int ms) {
    final totalSec = ms ~/ 1000;
    final min = totalSec ~/ 60;
    final sec = totalSec % 60;
    return "$min:${sec.toString().padLeft(2, '0')}";
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final track = controller.currentTrack;
        final isLive = controller.isLiveOrUnknownDuration;

        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 380),
            child: Dialog(
              backgroundColor: Colors.transparent,
              insetPadding: const EdgeInsets.all(16),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(20),
                child: Stack(
                  children: [
                    // Full-bleed song cover art backdrop
                    if (track?.coverUrl != null && track!.coverUrl!.isNotEmpty)
                      Positioned.fill(
                        child: ArgonArtworkImage(
                          url: track.coverUrl,
                          width: 380,
                          height: 260,
                          fit: BoxFit.cover,
                          showDepthShadow: false,
                        ),
                      ),
                    if (!AppSettings().batterySaverMode)
                      Positioned.fill(
                        child: BackdropFilter(
                          filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                          child: Container(color: Colors.black.withValues(alpha: 0.68)),
                        ),
                      )
                    else
                      Positioned.fill(
                        child: Container(color: Colors.black.withValues(alpha: 0.78)),
                      ),
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                    // Top Bar: Mini Player Title + Fullscreen + Close
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.picture_in_picture_alt_rounded, size: 16, color: ArgonColors.accentIce),
                            const SizedBox(width: 8),
                            const Text(
                              "Mini Player",
                              style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: ArgonColors.textSecondary),
                            ),
                          ],
                        ),
                        Row(
                          children: [
                            IconButton(
                              icon: const Icon(Icons.fullscreen_rounded, size: 20, color: ArgonColors.textSecondary),
                              tooltip: "Open Fullscreen",
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(),
                              onPressed: () {
                                Navigator.of(context).pop();
                                Navigator.of(context).push(
                                  PageRouteBuilder(
                                    pageBuilder: (ctx, anim1, anim2) => FullscreenNowPlaying(
                                      controller: controller,
                                      onClose: () => Navigator.of(ctx).pop(),
                                    ),
                                  ),
                                );
                              },
                            ),
                            const SizedBox(width: 12),
                            IconButton(
                              icon: const Icon(Icons.close_rounded, size: 18, color: ArgonColors.textSecondary),
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(),
                              onPressed: () => Navigator.of(context).pop(),
                            ),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),

                    // Artwork + Title + Artist
                    Row(
                      children: [
                        ArgonArtworkImage(
                          url: track?.coverUrl,
                          width: 54,
                          height: 54,
                          borderRadius: BorderRadius.circular(10),
                          showGlassBorder: true,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                track?.title ?? "No Track Playing",
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: Colors.white),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                track?.artistName ?? "ArgonMusic",
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 12, color: ArgonColors.textSecondary),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),

                    // Live Scrubber Bar
                    ValueListenableBuilder<int>(
                      valueListenable: controller.positionNotifier,
                      builder: (context, pos, _) {
                        final hasKnownDuration = controller.durationMs > 10000;
                        final effectiveLive = isLive || !hasKnownDuration;
                        final progress = effectiveLive ? 0.0 : (pos / controller.durationMs).clamp(0.0, 1.0);
                        return Column(
                          children: [
                            if (effectiveLive)
                              Container(
                                height: 4,
                                margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                                width: double.infinity,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(2),
                                  gradient: LinearGradient(
                                    colors: [
                                      ArgonColors.argonCyan.withValues(alpha: 0.2),
                                      ArgonColors.argonCyan,
                                      ArgonColors.argonCyan.withValues(alpha: 0.2),
                                    ],
                                  ),
                                ),
                              )
                            else
                              SliderTheme(
                                data: SliderTheme.of(context).copyWith(
                                  trackHeight: 3,
                                  thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5),
                                  overlayShape: const RoundSliderOverlayShape(overlayRadius: 10),
                                  activeTrackColor: ArgonColors.accentIce,
                                  inactiveTrackColor: Colors.white12,
                                  thumbColor: Colors.white,
                                ),
                                child: Slider(
                                  value: progress,
                                  onChanged: (val) {
                                    if (hasKnownDuration) {
                                      controller.seek((val * controller.durationMs).toInt());
                                    }
                                  },
                                ),
                              ),
                            Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 6),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(_formatTime(pos), style: const TextStyle(fontSize: 10, color: ArgonColors.textMuted)),
                                  Text(isLive ? "LIVE" : (hasKnownDuration ? _formatTime(controller.durationMs) : "--:--"), style: const TextStyle(fontSize: 10, color: ArgonColors.textMuted)),
                                ],
                              ),
                            ),
                          ],
                        );
                      },
                    ),

                    // Controls Row (Shuffle, Prev, Play/Pause, Next, Like)
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        IconButton(
                          icon: Icon(
                            Icons.shuffle_rounded,
                            size: 19,
                            color: controller.isShuffle ? ArgonColors.argonCyan : Colors.white54,
                          ),
                          tooltip: 'Shuffle',
                          onPressed: controller.toggleShuffle,
                        ),
                        IconButton(
                          icon: const Icon(Icons.skip_previous_rounded, size: 24, color: Colors.white70),
                          onPressed: controller.previous,
                        ),
                        const SizedBox(width: 8),
                        MorphingPlayPauseButton(
                          isPlaying: controller.isPlaying,
                          size: 44,
                          iconSize: 22,
                          onTap: controller.togglePlayPause,
                        ),
                        const SizedBox(width: 8),
                        IconButton(
                          icon: const Icon(Icons.skip_next_rounded, size: 24, color: Colors.white70),
                          onPressed: controller.next,
                        ),
                        if (track != null)
                          FutureBuilder<bool>(
                            future: controller.isTrackLiked(track.id),
                            builder: (ctx, snap) {
                              final liked = snap.data ?? false;
                              return IconButton(
                                icon: Icon(
                                  liked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                                  size: 19,
                                  color: liked ? ArgonColors.argonCyan : Colors.white54,
                                ),
                                tooltip: liked ? 'Unlike' : 'Like',
                                onPressed: () => controller.toggleLikeTrack(track),
                              );
                            },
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
      },
    );
  }
}
