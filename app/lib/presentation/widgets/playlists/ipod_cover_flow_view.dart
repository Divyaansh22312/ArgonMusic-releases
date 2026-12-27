import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../core/settings/app_settings.dart';
import '../../../core/theme/argon_theme.dart';
import '../../../core/widgets/argon_artwork.dart';
import '../../../domain/models/music_models.dart';

/// Authentic iPod Cover Flow 3D carousel for Playlists & Albums.
///
/// Displays tilted 3D perspective album covers with glossy mirror reflections and
/// track title + artist centered underneath. Swiping slides smoothly with physics;
/// tapping the focused center artwork plays the track and opens the fullscreen player.
class IPodCoverFlowView extends StatefulWidget {
  final List<Track> tracks;
  final String? currentPlayingTrackId;
  final ValueChanged<int> onOpenTrackFullscreen;
  final ValueChanged<int>? onActiveIndexChanged;

  const IPodCoverFlowView({
    super.key,
    required this.tracks,
    required this.onOpenTrackFullscreen,
    this.currentPlayingTrackId,
    this.onActiveIndexChanged,
  });

  @override
  State<IPodCoverFlowView> createState() => _IPodCoverFlowViewState();
}

class _IPodCoverFlowViewState extends State<IPodCoverFlowView> {
  late PageController _pageController;
  double _currentPage = 0.0;
  int _activeIndex = 0;

  @override
  void initState() {
    super.initState();
    final initial = _findInitialIndex();
    _activeIndex = initial;
    _currentPage = initial.toDouble();
    _pageController = PageController(
      initialPage: initial,
      viewportFraction: 0.54,
    )..addListener(_onScroll);
  }

  int _findInitialIndex() {
    if (widget.currentPlayingTrackId == null || widget.tracks.isEmpty) return 0;
    final idx = widget.tracks.indexWhere((t) => t.id == widget.currentPlayingTrackId);
    return idx >= 0 ? idx : 0;
  }

  void _onScroll() {
    if (!mounted || !_pageController.hasClients) return;
    final page = _pageController.page ?? _currentPage;
    final rounded = page.round().clamp(0, math.max(0, widget.tracks.length - 1)).toInt();
    if (rounded != _activeIndex) {
      _activeIndex = rounded;
      if (AppSettings().hapticsEnabled) {
        HapticFeedback.selectionClick();
      }
      widget.onActiveIndexChanged?.call(rounded);
    }
    setState(() => _currentPage = page);
  }

  @override
  void dispose() {
    _pageController.removeListener(_onScroll);
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = ArgonTheme.of(context);
    if (widget.tracks.isEmpty) {
      return Center(
        child: Text(
          'No tracks in this playlist',
          style: TextStyle(color: theme.textSecondary, fontSize: 14),
        ),
      );
    }

    final safeIdx = _activeIndex.clamp(0, widget.tracks.length - 1);
    final activeTrack = widget.tracks[safeIdx];
    final size = MediaQuery.sizeOf(context);
    final coverSize = (size.width * 0.48).clamp(170.0, 270.0);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(height: 12),
        SizedBox(
          height: coverSize + 96,
          child: PageView.builder(
            controller: _pageController,
            physics: const BouncingScrollPhysics(),
            itemCount: widget.tracks.length,
            itemBuilder: (context, index) {
              final track = widget.tracks[index];
              final delta = index - _currentPage;
              final absDelta = delta.abs().clamp(0.0, 2.0);
              final isCenter = absDelta < 0.35;

              // Classic iPod Cover Flow geometry: side covers rotate ~48° inward & recede in Z
              final angleY = (delta.clamp(-1.0, 1.0)) * -0.82;
              final scale = (1.0 - absDelta * 0.18).clamp(0.72, 1.0);
              final translateX = delta.sign * (absDelta > 0.3 ? -12.0 * absDelta : 0.0);
              final opacity = (1.0 - absDelta * 0.28).clamp(0.42, 1.0);

              final transform = Matrix4.identity()
                ..setEntry(3, 2, 0.0018)
                ..translateByDouble(translateX, absDelta * 6.0, 0.0, 1.0)
                ..rotateY(angleY)
                ..scaleByDouble(scale, scale, 1.0, 1.0);

              return RepaintBoundary(
                child: GestureDetector(
                  onTap: () {
                    if (isCenter) {
                      if (AppSettings().hapticsEnabled) {
                        HapticFeedback.mediumImpact();
                      }
                      widget.onOpenTrackFullscreen(index);
                    } else {
                      _pageController.animateToPage(
                        index,
                        duration: const Duration(milliseconds: 320),
                        curve: Curves.easeOutCubic,
                      );
                    }
                  },
                  child: Center(
                    child: Opacity(
                      opacity: opacity,
                      child: Transform(
                        alignment: Alignment.center,
                        transform: transform,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: coverSize,
                              height: coverSize,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: isCenter
                                      ? theme.accent.withValues(alpha: 0.7)
                                      : Colors.white.withValues(alpha: 0.16),
                                  width: isCenter ? 1.8 : 1.0,
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: isCenter ? 0.55 : 0.32),
                                    blurRadius: isCenter ? 28 : 14,
                                    offset: const Offset(0, 14),
                                  ),
                                ],
                              ),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(12.5),
                                child: ArgonArtworkImage(
                                  url: track.coverUrl,
                                  width: coverSize,
                                  height: coverSize,
                                  targetResolution: 480,
                                  showGlassBorder: false,
                                ),
                              ),
                            ),
                            // Subtle classic iPod glossy floor reflection
                            const SizedBox(height: 2),
                            ClipRect(
                              child: Align(
                                alignment: Alignment.topCenter,
                                heightFactor: 0.24,
                                child: ShaderMask(
                                  shaderCallback: (bounds) => LinearGradient(
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                    colors: [
                                      Colors.white.withValues(alpha: 0.26),
                                      Colors.transparent,
                                    ],
                                  ).createShader(bounds),
                                  blendMode: BlendMode.dstIn,
                                  child: Transform(
                                    alignment: Alignment.center,
                                    transform: Matrix4.diagonal3Values(1.0, -1.0, 1.0),
                                    child: ArgonArtworkImage(
                                      url: track.coverUrl,
                                      width: coverSize,
                                      height: coverSize,
                                      targetResolution: 256,
                                      showGlassBorder: false,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 8),
        // Song title & artist centered underneath (classic iPod layout)
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 180),
          child: Padding(
            key: ValueKey('cf_meta_${activeTrack.id}_$safeIdx'),
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Column(
              children: [
                Text(
                  activeTrack.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: theme.textPrimary,
                    letterSpacing: -0.2,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  activeTrack.artistName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    color: theme.textSecondary,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  '${safeIdx + 1} / ${widget.tracks.length}  ·  Tap cover to play fullscreen',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: theme.textMuted,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
      ],
    );
  }
}
