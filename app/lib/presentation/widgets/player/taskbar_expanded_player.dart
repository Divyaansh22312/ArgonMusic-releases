import 'dart:async';
import 'dart:io';
import 'dart:ui';
import 'package:flutter/material.dart' hide RepeatMode;
import '../../../core/theme/argon_theme.dart';
import '../../../core/widgets/argon_artwork.dart';
import '../../../domain/downloads/download_manager.dart';
import '../../../domain/models/music_models.dart';
import '../../controllers/player_controller.dart';
import '../../screens/constellation_ambient_screen.dart';
import 'cast_controller_sheet.dart';
import 'track_context_menu.dart';

/// Sleek Frosted-Glass Desktop Now Playing View opened from the Windows Taskbar Miniplayer.
/// Left pane: crisp square album art, title/artist/album, Heart/Add/Download actions, seekbar,
/// transport controls & volume slider.
/// Right pane: pill-segmented `Lyrics` | `Up Next` switcher with large auto-scrolling synced lyrics.
class TaskbarExpandedPlayerModal extends StatefulWidget {
  final PlayerController controller;

  const TaskbarExpandedPlayerModal({super.key, required this.controller});

  static bool _isOpen = false;
  static bool get isOpen => _isOpen;

  static Future<void> show(BuildContext context, PlayerController controller) async {
    if (_isOpen) return;
    _isOpen = true;
    try {
      await showGeneralDialog<void>(
        context: context,
        barrierDismissible: true,
        barrierLabel: 'Now Playing',
        barrierColor: Colors.black.withValues(alpha: 0.72),
        transitionDuration: const Duration(milliseconds: 240),
        pageBuilder: (ctx, _, __) => TaskbarExpandedPlayerModal(controller: controller),
        transitionBuilder: (ctx, anim, _, child) {
          final curved = CurvedAnimation(parent: anim, curve: Curves.easeOutCubic);
          return FadeTransition(
            opacity: curved,
            child: ScaleTransition(
              scale: Tween<double>(begin: 0.96, end: 1.0).animate(curved),
              child: child,
            ),
          );
        },
      );
    } finally {
      _isOpen = false;
    }
  }

  @override
  State<TaskbarExpandedPlayerModal> createState() => _TaskbarExpandedPlayerModalState();
}

class _TaskbarExpandedPlayerModalState extends State<TaskbarExpandedPlayerModal> {
  bool _showUpNext = false;
  final ScrollController _lyricsScrollCtrl = ScrollController();
  int _lastActiveLyricIdx = -1;
  double? _dragPosMs;

  @override
  void initState() {
    super.initState();
    widget.controller.positionNotifier.addListener(_onPositionTick);
  }

  @override
  void dispose() {
    widget.controller.positionNotifier.removeListener(_onPositionTick);
    _lyricsScrollCtrl.dispose();
    super.dispose();
  }

  void _onPositionTick() {
    if (_showUpNext || !_lyricsScrollCtrl.hasClients) return;
    final idx = widget.controller.activeLyricLineIndex;
    if (idx != _lastActiveLyricIdx && idx >= 0) {
      _lastActiveLyricIdx = idx;
      final target = (idx * 58.0 - 140.0).clamp(
        0.0,
        _lyricsScrollCtrl.position.maxScrollExtent,
      );
      _lyricsScrollCtrl.animateTo(
        target,
        duration: const Duration(milliseconds: 380),
        curve: Curves.easeOutCubic,
      );
    }
  }

  String _fmt(int ms) {
    final s = (ms / 1000).floor().clamp(0, 359999);
    final m = s ~/ 60;
    final rem = s % 60;
    return '$m:${rem.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final dialogW = (size.width * 0.90).clamp(680.0, 1180.0);
    final dialogH = (size.height * 0.86).clamp(480.0, 740.0);

    return Material(
      color: Colors.transparent,
      child: Center(
        child: ListenableBuilder(
          listenable: widget.controller,
          builder: (context, _) {
            final pc = widget.controller;
            final track = pc.currentTrack;
            final theme = ArgonTheme.of(context);
            final accent = ArtworkColorExtractor.peekCached(track?.coverUrl) ?? theme.accent;

            return ClipRRect(
              borderRadius: BorderRadius.circular(22),
              child: Container(
                width: dialogW,
                height: dialogH,
                decoration: BoxDecoration(
                  color: const Color(0xFF14151B),
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.65),
                      blurRadius: 48,
                      spreadRadius: 8,
                    ),
                  ],
                ),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    // Subtle ambient art glow backdrop
                    if (track?.coverUrl != null && track!.coverUrl!.isNotEmpty)
                      Positioned.fill(
                        child: Image.network(
                          ArtworkUtils.getHighResUrl(track.coverUrl, targetSize: 160),
                          fit: BoxFit.cover,
                          cacheWidth: 64,
                          filterQuality: FilterQuality.medium,
                          color: const Color(0xFF12131A).withValues(alpha: 0.82),
                          colorBlendMode: BlendMode.srcOver,
                          errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                        ),
                      ),
                    Positioned.fill(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: RadialGradient(
                            center: const Alignment(-0.45, -0.2),
                            radius: 1.35,
                            colors: [
                              accent.withValues(alpha: 0.22),
                              const Color(0xFF12131A).withValues(alpha: 0.90),
                              const Color(0xFF0D0E13).withValues(alpha: 0.96),
                            ],
                          ),
                        ),
                      ),
                    ),
                    Column(
                      children: [
                        // Top bar: ArgonMusic left | Now Playing center | actions right
                        Padding(
                          padding: const EdgeInsets.fromLTRB(18, 14, 14, 8),
                          child: Row(
                            children: [
                              InkWell(
                                borderRadius: BorderRadius.circular(18),
                                onTap: () => Navigator.of(context).maybePop(),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Container(
                                        width: 24,
                                        height: 24,
                                        decoration: BoxDecoration(
                                          color: Colors.white.withValues(alpha: 0.10),
                                          shape: BoxShape.circle,
                                        ),
                                        child: const Icon(
                                          Icons.keyboard_arrow_down_rounded,
                                          color: Colors.white70,
                                          size: 18,
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      const Text(
                                        'ArgonMusic',
                                        style: TextStyle(
                                          color: Colors.white,
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              const Expanded(
                                child: Text(
                                  'Now Playing',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: Colors.white70,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  _TopActionCircle(
                                    icon: Icons.auto_awesome_rounded,
                                    tooltip: 'Ambient Display (F11)',
                                    onTap: () {
                                      Navigator.of(context).maybePop();
                                      ConstellationAmbientScreen.show(
                                        context,
                                        pc,
                                        autoFullscreenOnDesktop: Platform.isWindows,
                                      );
                                    },
                                  ),
                                  const SizedBox(width: 6),
                                  _TopActionCircle(
                                    icon: Icons.cast_rounded,
                                    tooltip: 'Cast to Sound System',
                                    onTap: () => CastControllerSheet.show(context, pc),
                                  ),
                                  const SizedBox(width: 6),
                                  _TopActionCircle(
                                    icon: Icons.close_rounded,
                                    tooltip: 'Close',
                                    onTap: () => Navigator.of(context).maybePop(),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        // Main split body
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(36, 12, 36, 26),
                            child: Row(
                              children: [
                                // Left Column: Artwork + Metadata + Controls + Volume
                                SizedBox(
                                  width: (dialogW * 0.36).clamp(280.0, 380.0),
                                  child: _buildLeftDeck(context, pc, track, accent),
                                ),
                                const SizedBox(width: 44),
                                // Right Column: Segmented Pill [Lyrics | Up Next] + Smooth Content
                                Expanded(
                                  child: Column(
                                    children: [
                                      _buildRightModeToggle(),
                                      const SizedBox(height: 18),
                                      Expanded(
                                        child: _showUpNext
                                            ? _buildUpNextList(pc, accent)
                                            : _buildSyncedLyricsList(pc),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildLeftDeck(BuildContext context, PlayerController pc, Track? track, Color accent) {
    final isLiked = track != null && pc.isTrackLikedSync(track.id);
    final isDownloaded = track != null && DownloadManager.instance.isDownloaded(track.id);
    final durMs = pc.durationMs > 0 ? pc.durationMs : (track?.durationMs ?? 1);

    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: Center(
            child: AspectRatio(
              aspectRatio: 1.0,
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.45),
                      blurRadius: 28,
                      offset: const Offset(0, 12),
                    ),
                  ],
                ),
                child: ArgonArtworkImage(
                  url: track?.coverUrl,
                  width: 340,
                  height: 340,
                  targetResolution: 600,
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 22),
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    track?.title ?? 'Nothing Playing',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.2,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    track == null
                        ? 'Select a track to begin'
                        : '${track.artistName}${track.albumName.isNotEmpty ? ' • ${track.albumName}' : ''}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.62),
                      fontSize: 12.5,
                    ),
                  ),
                ],
              ),
            ),
            if (track != null) ...[
              const SizedBox(width: 8),
              _SmallDeckIcon(
                icon: isLiked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                color: isLiked ? Colors.pinkAccent : Colors.white70,
                tooltip: isLiked ? 'Unlike' : 'Like',
                onTap: () => pc.toggleLikeTrack(track),
              ),
              const SizedBox(width: 6),
              _SmallDeckIcon(
                icon: Icons.add_rounded,
                tooltip: 'Add to playlist / options',
                onTap: () => showTrackContextMenu(context, track: track, controller: pc),
              ),
              const SizedBox(width: 6),
              _SmallDeckIcon(
                icon: isDownloaded ? Icons.download_done_rounded : Icons.download_rounded,
                color: isDownloaded ? accent : Colors.white70,
                tooltip: isDownloaded ? 'Downloaded' : 'Download',
                onTap: () {
                  if (!isDownloaded) {
                    DownloadManager.instance.queueDownload(track);
                  }
                },
              ),
            ],
          ],
        ),
        const SizedBox(height: 12),
        ValueListenableBuilder<int>(
          valueListenable: pc.positionNotifier,
          builder: (context, posVal, _) {
            final cur = (_dragPosMs ?? posVal.toDouble()).clamp(0.0, durMs.toDouble());
            return Column(
              children: [
                SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 3.2,
                    thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5.5),
                    overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
                    activeTrackColor: Colors.white,
                    inactiveTrackColor: Colors.white.withValues(alpha: 0.22),
                    thumbColor: Colors.white,
                  ),
                  child: Slider(
                    value: cur,
                    min: 0,
                    max: durMs > 0 ? durMs.toDouble() : 1.0,
                    onChanged: (v) => setState(() => _dragPosMs = v),
                    onChangeEnd: (v) {
                      setState(() => _dragPosMs = null);
                      pc.seek(v.round());
                    },
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        _fmt(cur.round()),
                        style: TextStyle(color: Colors.white.withValues(alpha: 0.52), fontSize: 11),
                      ),
                      Text(
                        _fmt(durMs),
                        style: TextStyle(color: Colors.white.withValues(alpha: 0.52), fontSize: 11),
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
        const SizedBox(height: 8),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            IconButton(
              onPressed: pc.toggleShuffle,
              icon: Icon(
                Icons.shuffle_rounded,
                size: 19,
                color: pc.isShuffle ? accent : Colors.white.withValues(alpha: 0.65),
              ),
            ),
            const SizedBox(width: 8),
            IconButton(
              onPressed: pc.previous,
              icon: const Icon(Icons.skip_previous_rounded, size: 28, color: Colors.white),
            ),
            const SizedBox(width: 10),
            InkWell(
              borderRadius: BorderRadius.circular(28),
              onTap: pc.togglePlayPause,
              child: Container(
                width: 48,
                height: 48,
                decoration: const BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  pc.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                  color: const Color(0xFF101218),
                  size: 28,
                ),
              ),
            ),
            const SizedBox(width: 10),
            IconButton(
              onPressed: pc.next,
              icon: const Icon(Icons.skip_next_rounded, size: 28, color: Colors.white),
            ),
            const SizedBox(width: 8),
            IconButton(
              onPressed: pc.toggleRepeat,
              icon: Icon(
                pc.repeatMode == RepeatMode.one ? Icons.repeat_one_rounded : Icons.repeat_rounded,
                size: 19,
                color: pc.repeatMode != RepeatMode.off
                    ? accent
                    : Colors.white.withValues(alpha: 0.65),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Icon(Icons.volume_down_rounded, size: 17, color: Colors.white.withValues(alpha: 0.55)),
            Expanded(
              child: SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: 2.8,
                  thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5),
                  overlayShape: const RoundSliderOverlayShape(overlayRadius: 10),
                  activeTrackColor: Colors.white.withValues(alpha: 0.85),
                  inactiveTrackColor: Colors.white.withValues(alpha: 0.18),
                  thumbColor: Colors.white,
                ),
                child: Slider(
                  value: pc.volume.clamp(0.0, 1.0),
                  onChanged: pc.setVolume,
                ),
              ),
            ),
            Icon(Icons.volume_up_rounded, size: 17, color: Colors.white.withValues(alpha: 0.55)),
          ],
        ),
      ],
    );
  }

  Widget _buildRightModeToggle() {
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _SegTab(
            label: 'Lyrics',
            selected: !_showUpNext,
            onTap: () => setState(() => _showUpNext = false),
          ),
          _SegTab(
            label: 'Up Next',
            selected: _showUpNext,
            onTap: () => setState(() => _showUpNext = true),
          ),
        ],
      ),
    );
  }

  Widget _buildSyncedLyricsList(PlayerController pc) {
    final lyrics = pc.lyricsData;
    if (lyrics == null || lyrics.lines.isEmpty) {
      return Center(
        child: Text(
          pc.currentTrack == null ? 'Play a song to view synced lyrics' : 'No synced lyrics found for this track',
          style: TextStyle(color: Colors.white.withValues(alpha: 0.45), fontSize: 16),
        ),
      );
    }

    return ValueListenableBuilder<int>(
      valueListenable: pc.positionNotifier,
      builder: (context, _, __) {
        final activeIdx = pc.activeLyricLineIndex;
        return ListView.builder(
          controller: _lyricsScrollCtrl,
          padding: const EdgeInsets.symmetric(vertical: 28),
          itemCount: lyrics.lines.length,
          itemBuilder: (context, i) {
            final line = lyrics.lines[i];
            final isActive = i == activeIdx;
            final dist = (i - activeIdx).abs();
            final alpha = isActive ? 1.0 : (dist == 1 ? 0.52 : (dist == 2 ? 0.34 : 0.22));
            return InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () => pc.seek(line.startMs),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 8),
                child: AnimatedDefaultTextStyle(
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: alpha),
                    fontSize: isActive ? 24 : 21,
                    fontWeight: isActive ? FontWeight.w700 : FontWeight.w600,
                    height: 1.32,
                  ),
                  child: Text(line.text),
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildUpNextList(PlayerController pc, Color accent) {
    final q = pc.queue;
    if (q.isEmpty) {
      return Center(
        child: Text(
          'Queue is empty',
          style: TextStyle(color: Colors.white.withValues(alpha: 0.45), fontSize: 15),
        ),
      );
    }
    return ListView.builder(
      itemCount: q.length,
      itemBuilder: (context, i) {
        final t = q[i];
        final isCur = i == pc.queueIndex;
        return ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          tileColor: isCur ? Colors.white.withValues(alpha: 0.09) : null,
          leading: ArgonArtworkImage(
            url: t.coverUrl,
            width: 42,
            height: 42,
            borderRadius: BorderRadius.circular(8),
          ),
          title: Text(
            t.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: isCur ? accent : Colors.white,
              fontWeight: isCur ? FontWeight.w700 : FontWeight.w500,
              fontSize: 14,
            ),
          ),
          subtitle: Text(
            t.artistName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: Colors.white.withValues(alpha: 0.55), fontSize: 12),
          ),
          onTap: () => pc.jumpToQueueIndex(i),
        );
      },
    );
  }
}

class _TopActionCircle extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  const _TopActionCircle({required this.icon, required this.tooltip, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          width: 28,
          height: 28,
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.10),
            shape: BoxShape.circle,
          ),
          child: Icon(icon, color: Colors.white70, size: 15),
        ),
      ),
    );
  }
}

class _SmallDeckIcon extends StatelessWidget {
  final IconData icon;
  final Color? color;
  final String tooltip;
  final VoidCallback onTap;

  const _SmallDeckIcon({
    required this.icon,
    this.color,
    required this.tooltip,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          width: 30,
          height: 30,
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.10),
            shape: BoxShape.circle,
          ),
          child: Icon(icon, color: color ?? Colors.white70, size: 16),
        ),
      ),
    );
  }
}

class _SegTab extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _SegTab({required this.label, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? Colors.white : Colors.transparent,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? const Color(0xFF12141B) : Colors.white70,
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}
