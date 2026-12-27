import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart' hide RepeatMode;
import '../../../core/settings/app_settings.dart';
import '../../../core/theme/argon_theme.dart';
import '../../../core/widgets/argon_artwork.dart';
import '../../../domain/models/music_models.dart';
import '../../controllers/player_controller.dart';
import '../../screens/constellation_ambient_screen.dart';
import '../lyrics/synced_lyrics_view.dart';
import 'cast_controller_sheet.dart';
import 'track_context_menu.dart';

/// Landscape Mode for Minimalist Phone Mode (matching Image 1):
/// Left half is full-bleed edge-to-edge album artwork smoothly feathered via a horizontal
/// gradient mask into a blurred ambient wash on the right half; right half shows large
/// word-highlighted synced lyrics; minimal translucent icon bar floats along the bottom.
class MinimalistLandscapeStage extends StatefulWidget {
  final PlayerController controller;
  final Track? track;
  final Color ambientColor;
  final VoidCallback onClose;
  final VoidCallback onOpenQueue;

  const MinimalistLandscapeStage({
    super.key,
    required this.controller,
    required this.track,
    required this.ambientColor,
    required this.onClose,
    required this.onOpenQueue,
  });

  @override
  State<MinimalistLandscapeStage> createState() => _MinimalistLandscapeStageState();
}

class _MinimalistLandscapeStageState extends State<MinimalistLandscapeStage> {
  bool _showControlsOverlay = false;

  @override
  Widget build(BuildContext context) {
    final pc = widget.controller;
    final track = widget.track;
    final size = MediaQuery.sizeOf(context);
    final ambient = widget.ambientColor;
    final deepBg = Color.lerp(ambient, const Color(0xFF0A0D12), 0.72)!;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => setState(() => _showControlsOverlay = !_showControlsOverlay),
      onDoubleTap: pc.togglePlayPause,
      onHorizontalDragEnd: (d) {
        final v = d.primaryVelocity ?? 0;
        if (v < -220) pc.next();
        if (v > 220) pc.previous();
      },
      child: Stack(
        fit: StackFit.expand,
        children: [
          // 1. Soft Blurred Ambient Background Wash across full landscape viewport
          ColoredBox(color: deepBg),
          if (track?.coverUrl != null && track!.coverUrl!.isNotEmpty)
            Positioned.fill(
              child: Image.network(
                ArtworkUtils.getHighResUrl(track.coverUrl, targetSize: 160),
                fit: BoxFit.cover,
                cacheWidth: 40,
                filterQuality: FilterQuality.medium,
                color: deepBg.withValues(alpha: 0.62),
                colorBlendMode: BlendMode.srcOver,
                errorBuilder: (_, __, ___) => const SizedBox.shrink(),
              ),
            ),

          // 2. Left Half Full-Bleed Artwork with Smooth Right-Edge Feather Mask
          if (track?.coverUrl != null && track!.coverUrl!.isNotEmpty)
            Positioned(
              left: 0,
              top: 0,
              bottom: 0,
              width: size.width * 0.56,
              child: ShaderMask(
                shaderCallback: (bounds) => const LinearGradient(
                  begin: Alignment.centerLeft,
                  end: Alignment.centerRight,
                  colors: [
                    Colors.white,
                    Colors.white,
                    Colors.transparent,
                  ],
                  stops: [0.0, 0.70, 1.0],
                ).createShader(bounds),
                blendMode: BlendMode.dstIn,
                child: ArgonArtworkImage(
                  url: track.coverUrl,
                  width: size.width * 0.56,
                  height: size.height,
                  targetResolution: 800,
                  fit: BoxFit.cover,
                  borderRadius: BorderRadius.zero,
                  showGlassBorder: false,
                ),
              ),
            ),

          // Subtle gradient scrim on right half for effortless lyric contrast
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.centerLeft,
                  end: Alignment.centerRight,
                  colors: [
                    Colors.transparent,
                    deepBg.withValues(alpha: 0.40),
                    deepBg.withValues(alpha: 0.68),
                  ],
                  stops: const [0.35, 0.58, 1.0],
                ),
              ),
            ),
          ),

          // 3. Right Half: Large Word-Synced Lyrics Stream
          Positioned(
            top: 0,
            bottom: 48,
            left: size.width * 0.46,
            right: 20,
            child: SafeArea(
              left: false,
              bottom: false,
              child: SyncedLyricsView(
                controller: pc,
                isCompact: false,
              ),
            ),
          ),

          // 4. Optional Tap-Revealed Floating Transport & Track Pill on Left
          if (_showControlsOverlay && track != null)
            Positioned(
              left: 20,
              top: 16,
              child: SafeArea(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.56),
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.keyboard_arrow_down_rounded, color: Colors.white),
                        onPressed: widget.onClose,
                      ),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 190),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              track.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              track.artistName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: Colors.white.withValues(alpha: 0.72), fontSize: 11),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.skip_previous_rounded, color: Colors.white),
                        onPressed: pc.previous,
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        icon: Icon(
                          pc.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                          color: Colors.white,
                        ),
                        onPressed: pc.togglePlayPause,
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.skip_next_rounded, color: Colors.white),
                        onPressed: pc.next,
                      ),
                    ],
                  ),
                ),
              ),
            ),

          // 5. Minimal Translucent Bottom Icon Bar (matching Image 1!)
          Positioned(
            left: 20,
            right: 20,
            bottom: 10,
            child: SafeArea(
              top: false,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  _MinimalBarIcon(
                    icon: Icons.chat_bubble_rounded,
                    active: true,
                    tooltip: 'Toggle Transport Overlay',
                    onTap: () => setState(() => _showControlsOverlay = !_showControlsOverlay),
                  ),
                  _MinimalBarIcon(
                    icon: Icons.cast_rounded,
                    tooltip: 'Cast to Sound System',
                    onTap: () => CastControllerSheet.show(context, pc),
                  ),
                  _MinimalBarIcon(
                    icon: Icons.format_list_bulleted_rounded,
                    tooltip: 'Up Next Queue',
                    onTap: widget.onOpenQueue,
                  ),
                  _MinimalBarIcon(
                    icon: Icons.translate_rounded,
                    active: AppSettings().showLyricsTranslation,
                    tooltip: 'Toggle Lyrics Translation',
                    onTap: () {
                      AppSettings().setShowLyricsTranslation(!AppSettings().showLyricsTranslation);
                      setState(() {});
                    },
                  ),
                  _MinimalBarIcon(
                    icon: Icons.speed_rounded,
                    active: (pc.speed - 1.0).abs() > 0.01,
                    tooltip: 'Playback Speed (${pc.speed.toStringAsFixed(2)}x)',
                    onTap: () => PlaybackSpeedSheet.show(context, pc),
                  ),
                  _MinimalBarIcon(
                    icon: Icons.auto_awesome_rounded,
                    tooltip: 'Ambient Display Mode',
                    onTap: () => ConstellationAmbientScreen.show(context, pc, autoFullscreenOnDesktop: false),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Distinct Tailored Landscape Layout for Non-Minimalist Modes (Standard / Argon Glass / Fluid / Vinyl):
/// Clean two-pane studio deck: Left pane = framed square artwork + title + scrubber;
/// Right pane = full transport controls + speed chip + customizable quick actions + optional lyrics!
class StudioLandscapeStage extends StatefulWidget {
  final PlayerController controller;
  final Track? track;
  final Color ambientColor;
  final VoidCallback onClose;
  final VoidCallback onOpenQueue;

  const StudioLandscapeStage({
    super.key,
    required this.controller,
    required this.track,
    required this.ambientColor,
    required this.onClose,
    required this.onOpenQueue,
  });

  @override
  State<StudioLandscapeStage> createState() => _StudioLandscapeStageState();
}

class _StudioLandscapeStageState extends State<StudioLandscapeStage> {
  bool _showLyricsPane = false;
  double? _dragPos;

  String _fmt(int ms) {
    final s = (ms / 1000).floor().clamp(0, 359999);
    return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final pc = widget.controller;
    final track = widget.track;
    final theme = ArgonTheme.of(context);
    final size = MediaQuery.sizeOf(context);
    final artSize = (math.min(size.height * 0.62, size.width * 0.34)).clamp(140.0, 260.0);
    final durMs = pc.durationMs > 0 ? pc.durationMs : (track?.durationMs ?? 1);
    final isLiked = track != null && pc.isTrackLikedSync(track.id);

    return Scaffold(
      backgroundColor: theme.background,
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (track?.coverUrl != null && track!.coverUrl!.isNotEmpty)
            Positioned.fill(
              child: Image.network(
                ArtworkUtils.getHighResUrl(track.coverUrl, targetSize: 160),
                fit: BoxFit.cover,
                cacheWidth: 36,
                filterQuality: FilterQuality.medium,
                color: theme.background.withValues(alpha: 0.78),
                colorBlendMode: BlendMode.srcOver,
                errorBuilder: (_, __, ___) => const SizedBox.shrink(),
              ),
            ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
              child: Row(
                children: [
                  // Left Pane: Framed Rounded Artwork + Close
                  Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      SizedBox(
                        width: artSize,
                        height: artSize,
                        child: Container(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(20),
                            boxShadow: [
                              BoxShadow(
                                color: widget.ambientColor.withValues(alpha: 0.32),
                                blurRadius: 28,
                                offset: const Offset(0, 10),
                              ),
                            ],
                          ),
                          child: ArgonArtworkImage(
                            url: track?.coverUrl,
                            width: artSize,
                            height: artSize,
                            targetResolution: 512,
                            borderRadius: BorderRadius.circular(20),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(width: 24),
                  // Right Pane: Studio Controls Deck OR Live Lyrics
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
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
                                    style: TextStyle(
                                      color: theme.textPrimary,
                                      fontSize: 18,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  Text(
                                    track?.artistName ?? '',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(color: theme.textSecondary, fontSize: 13),
                                  ),
                                ],
                              ),
                            ),
                            if (track != null)
                              IconButton(
                                icon: Icon(
                                  isLiked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                                  color: isLiked ? Colors.pinkAccent : theme.textSecondary,
                                ),
                                onPressed: () => pc.toggleLikeTrack(track),
                              ),
                            IconButton(
                              tooltip: 'Playback Speed',
                              icon: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                decoration: BoxDecoration(
                                  color: theme.surfaceElevated,
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(color: theme.borderLight),
                                ),
                                child: Text(
                                  '${pc.speed.toStringAsFixed(pc.speed == pc.speed.roundToDouble() ? 1 : 2)}x',
                                  style: TextStyle(
                                    color: theme.accent,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              onPressed: () => PlaybackSpeedSheet.show(context, pc),
                            ),
                            IconButton(
                              tooltip: 'Close',
                              icon: Icon(Icons.keyboard_arrow_down_rounded, color: theme.textPrimary),
                              onPressed: widget.onClose,
                            ),
                          ],
                        ),
                        if (_showLyricsPane)
                          Expanded(
                            child: SyncedLyricsView(controller: pc, isCompact: true),
                          )
                        else ...[
                          const SizedBox(height: 8),
                          ValueListenableBuilder<int>(
                            valueListenable: pc.positionNotifier,
                            builder: (context, pos, _) {
                              final cur = (_dragPos ?? pos.toDouble()).clamp(0.0, durMs.toDouble());
                              return Column(
                                children: [
                                  Slider(
                                    value: cur,
                                    min: 0,
                                    max: durMs > 0 ? durMs.toDouble() : 1.0,
                                    activeColor: theme.accent,
                                    onChanged: (v) => setState(() => _dragPos = v),
                                    onChangeEnd: (v) {
                                      setState(() => _dragPos = null);
                                      pc.seek(v.round());
                                    },
                                  ),
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text(_fmt(cur.round()), style: TextStyle(color: theme.textMuted, fontSize: 11)),
                                      Text(_fmt(durMs), style: TextStyle(color: theme.textMuted, fontSize: 11)),
                                    ],
                                  ),
                                ],
                              );
                            },
                          ),
                          const SizedBox(height: 4),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              IconButton(
                                icon: Icon(
                                  Icons.shuffle_rounded,
                                  color: pc.isShuffle ? theme.accent : theme.textSecondary,
                                  size: 20,
                                ),
                                onPressed: pc.toggleShuffle,
                              ),
                              IconButton(
                                icon: Icon(Icons.skip_previous_rounded, color: theme.textPrimary, size: 30),
                                onPressed: pc.previous,
                              ),
                              const SizedBox(width: 10),
                              FilledButton(
                                style: FilledButton.styleFrom(
                                  backgroundColor: theme.accent,
                                  shape: const CircleBorder(),
                                  padding: const EdgeInsets.all(14),
                                ),
                                onPressed: pc.togglePlayPause,
                                child: Icon(
                                  pc.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                                  color: theme.onAccent,
                                  size: 28,
                                ),
                              ),
                              const SizedBox(width: 10),
                              IconButton(
                                icon: Icon(Icons.skip_next_rounded, color: theme.textPrimary, size: 30),
                                onPressed: pc.next,
                              ),
                              IconButton(
                                icon: Icon(
                                  pc.repeatMode == RepeatMode.one
                                      ? Icons.repeat_one_rounded
                                      : Icons.repeat_rounded,
                                  color: pc.repeatMode != RepeatMode.off
                                      ? theme.accent
                                      : theme.textSecondary,
                                  size: 20,
                                ),
                                onPressed: pc.toggleRepeat,
                              ),
                            ],
                          ),
                        ],
                        const SizedBox(height: 6),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                          children: [
                            TextButton.icon(
                              onPressed: () => setState(() => _showLyricsPane = !_showLyricsPane),
                              icon: Icon(Icons.lyrics_rounded, size: 17, color: _showLyricsPane ? theme.accent : theme.textSecondary),
                              label: Text('Lyrics', style: TextStyle(color: _showLyricsPane ? theme.accent : theme.textSecondary, fontSize: 12)),
                            ),
                            TextButton.icon(
                              onPressed: () => CastControllerSheet.show(context, pc),
                              icon: Icon(Icons.cast_rounded, size: 17, color: theme.textSecondary),
                              label: Text('Cast', style: TextStyle(color: theme.textSecondary, fontSize: 12)),
                            ),
                            TextButton.icon(
                              onPressed: widget.onOpenQueue,
                              icon: Icon(Icons.queue_music_rounded, size: 17, color: theme.textSecondary),
                              label: Text('Queue', style: TextStyle(color: theme.textSecondary, fontSize: 12)),
                            ),
                            if (track != null)
                              TextButton.icon(
                                onPressed: () => showTrackContextMenu(context, controller: pc, track: track),
                                icon: Icon(Icons.more_horiz_rounded, size: 17, color: theme.textSecondary),
                                label: Text('More', style: TextStyle(color: theme.textSecondary, fontSize: 12)),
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
        ],
      ),
    );
  }
}

/// Playback Speed Selector Bottom Sheet (0.5x to 2.0x pitch-preserved Rust WSOLA engine!).
class PlaybackSpeedSheet extends StatelessWidget {
  final PlayerController controller;

  const PlaybackSpeedSheet({super.key, required this.controller});

  static Future<void> show(BuildContext context, PlayerController controller) {
    return showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (_) => PlaybackSpeedSheet(controller: controller),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = ArgonTheme.of(context);
    const presets = [0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0];

    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final speed = controller.speed.clamp(0.5, 2.0);
        return Container(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
          decoration: BoxDecoration(
            color: theme.surfaceElevated,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
            border: Border.all(color: theme.borderLight.withValues(alpha: 0.45)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 38,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 14),
                  decoration: BoxDecoration(
                    color: theme.textMuted.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
              Row(
                children: [
                  Icon(Icons.speed_rounded, color: theme.accent, size: 22),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Playback Speed',
                      style: TextStyle(
                        color: theme.textPrimary,
                        fontSize: 16.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                    decoration: BoxDecoration(
                      color: theme.accent.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Text(
                      '${speed.toStringAsFixed(2)}x',
                      style: TextStyle(
                        color: theme.accent,
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Slider(
                value: speed,
                min: 0.5,
                max: 2.0,
                divisions: 30,
                activeColor: theme.accent,
                label: '${speed.toStringAsFixed(2)}x',
                onChanged: (v) => controller.setSpeed((v * 20).round() / 20.0),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: presets.map((p) {
                  final selected = (speed - p).abs() < 0.02;
                  return ChoiceChip(
                    label: Text('${p}x'),
                    selected: selected,
                    selectedColor: theme.accent,
                    labelStyle: TextStyle(
                      color: selected ? theme.onAccent : theme.textPrimary,
                      fontWeight: FontWeight.w700,
                    ),
                    onSelected: (_) => controller.setSpeed(p),
                  );
                }).toList(),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Customizable Player Buttons & 1-Tap Quick-Add Playlist Picker Sheet.
class PlayerButtonCustomizerSheet extends StatefulWidget {
  final PlayerController controller;

  const PlayerButtonCustomizerSheet({super.key, required this.controller});

  static Future<void> show(BuildContext context, PlayerController controller) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => PlayerButtonCustomizerSheet(controller: controller),
    );
  }

  @override
  State<PlayerButtonCustomizerSheet> createState() => _PlayerButtonCustomizerSheetState();
}

class _PlayerButtonCustomizerSheetState extends State<PlayerButtonCustomizerSheet> {
  static const Map<String, ({String label, IconData icon})> _allButtons = {
    'like': (label: 'Like / Favorite', icon: Icons.favorite_rounded),
    'quick_add': (label: '1-Tap Quick Add to Playlist', icon: Icons.bolt_rounded),
    'remove_playlist': (label: 'Remove from Current Playlist', icon: Icons.playlist_remove_rounded),
    'lyrics': (label: 'Synced Lyrics', icon: Icons.lyrics_rounded),
    'speed': (label: 'Playback Speed (up to 2x)', icon: Icons.speed_rounded),
    'cast': (label: 'Cast to Sound System', icon: Icons.cast_rounded),
    'ambient': (label: 'Ambient Display Mode', icon: Icons.auto_awesome_rounded),
    'download': (label: 'Download Track', icon: Icons.download_rounded),
    'share': (label: 'Share Track', icon: Icons.share_rounded),
  };

  List<Map<String, dynamic>> _playlists = [];

  @override
  void initState() {
    super.initState();
    unawaited(_loadPlaylists());
  }

  Future<void> _loadPlaylists() async {
    try {
      final rows = await widget.controller.database.getAllPlaylists();
      if (!mounted) return;
      setState(() {
        _playlists = rows.map((p) => {'id': p.id.toString(), 'name': p.name}).toList();
      });
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final theme = ArgonTheme.of(context);
    final settings = AppSettings();
    final active = List<String>.from(settings.customPlayerButtons);

    return Container(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.80),
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 22),
      decoration: BoxDecoration(
        color: theme.surfaceElevated,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
        border: Border.all(color: theme.borderLight.withValues(alpha: 0.45)),
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 38,
                height: 4,
                margin: const EdgeInsets.only(bottom: 14),
                decoration: BoxDecoration(
                  color: theme.textMuted.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
            Text(
              'Customize Player Buttons',
              style: TextStyle(color: theme.textPrimary, fontSize: 17, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 4),
            Text(
              'Choose quick-access buttons on your player and pin a favorite playlist for 1-tap adding.',
              style: TextStyle(color: theme.textSecondary, fontSize: 12.5),
            ),
            const SizedBox(height: 14),
            if (_playlists.isNotEmpty) ...[
              Text(
                '1-Tap Quick-Add Playlist',
                style: TextStyle(color: theme.textPrimary, fontSize: 13.5, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              DropdownButtonFormField<String>(
                initialValue: _playlists.any((p) => p['id'] == settings.quickAddPlaylistId)
                    ? settings.quickAddPlaylistId
                    : null,
                dropdownColor: theme.surfaceElevated,
                decoration: InputDecoration(
                  filled: true,
                  fillColor: theme.surfaceCard,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: theme.borderLight),
                  ),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                ),
                hint: Text('Select a pinned playlist', style: TextStyle(color: theme.textMuted)),
                items: _playlists
                    .map((p) => DropdownMenuItem<String>(
                          value: p['id'] as String,
                          child: Text(p['name'] as String, style: TextStyle(color: theme.textPrimary)),
                        ))
                    .toList(),
                onChanged: (val) {
                  if (val == null) return;
                  final match = _playlists.firstWhere((p) => p['id'] == val);
                  settings.setQuickAddPlaylist(val, match['name'] as String);
                  setState(() {});
                },
              ),
              const SizedBox(height: 14),
            ],
            ..._allButtons.entries.map((e) {
              final enabled = active.contains(e.key);
              return SwitchListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                secondary: Icon(e.value.icon, color: enabled ? theme.accent : theme.textMuted, size: 20),
                title: Text(e.value.label, style: TextStyle(color: theme.textPrimary, fontSize: 13.5)),
                value: enabled,
                activeThumbColor: theme.accent,
                onChanged: (v) {
                  if (v && !active.contains(e.key)) {
                    active.add(e.key);
                  } else if (!v && active.length > 2) {
                    active.remove(e.key);
                  }
                  settings.setCustomPlayerButtons(active);
                  setState(() {});
                },
              );
            }),
          ],
        ),
      ),
    );
  }
}

class _MinimalBarIcon extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final bool active;
  final VoidCallback onTap;

  const _MinimalBarIcon({
    required this.icon,
    required this.tooltip,
    this.active = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: onTap,
          child: Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: active
                  ? Colors.white.withValues(alpha: 0.24)
                  : Colors.white.withValues(alpha: 0.10),
              shape: BoxShape.circle,
            ),
            child: Icon(
              icon,
              color: active ? Colors.white : Colors.white.withValues(alpha: 0.78),
              size: 18,
            ),
          ),
        ),
      ),
    );
  }
}
