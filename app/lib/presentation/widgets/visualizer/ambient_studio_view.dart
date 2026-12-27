import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' hide RepeatMode;

import '../../../core/settings/app_settings.dart';
import '../../../core/widgets/argon_artwork.dart';
import '../../../domain/models/music_models.dart';
import '../../controllers/player_controller.dart';

/// Ambient Studio Display (Compact Artwork, Expanded Full-Bleed Artwork, Settings Popover
/// with Circular Rainbow Color Wheel, and Lock-Screen Kinetic Lyrics with Inline Circular Icons
/// + continuous 4-edge glowing perimeter light).
class AmbientStudioView extends StatefulWidget {
  final PlayerController controller;
  final Animation<double> ticker;
  final bool startInLockMode;
  final VoidCallback onExit;
  final VoidCallback onCycleStyle;
  final ValueChanged<bool> onLockModeChanged;

  const AmbientStudioView({
    super.key,
    required this.controller,
    required this.ticker,
    required this.startInLockMode,
    required this.onExit,
    required this.onCycleStyle,
    required this.onLockModeChanged,
  });

  @override
  State<AmbientStudioView> createState() => _AmbientStudioViewState();
}

class _AmbientStudioViewState extends State<AmbientStudioView> {
  bool _expandedArtwork = false;
  bool _lockLyricsMode = false;
  bool _showSettingsPopover = false;
  bool _showControlsHud = true;
  Timer? _clockTimer;
  DateTime _now = DateTime.now();

  @override
  void initState() {
    super.initState();
    _lockLyricsMode = widget.startInLockMode;
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      final n = DateTime.now();
      if (n.minute != _now.minute || n.day != _now.day) {
        if (mounted) setState(() => _now = n);
      }
    });
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    super.dispose();
  }

  String _formatDate(DateTime dt) {
    const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];
    return '${days[dt.weekday - 1]} ${months[dt.month - 1]} ${dt.day}';
  }

  String _formatClock(DateTime dt) {
    final h = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
    final m = dt.minute.toString().padLeft(2, '0');
    return '$h:$m';
  }

  void _toggleLockLyricsMode() {
    setState(() {
      _lockLyricsMode = !_lockLyricsMode;
      if (_lockLyricsMode) {
        _showSettingsPopover = false;
      }
    });
    widget.onLockModeChanged(_lockLyricsMode);
  }

  Color _resolveEdgeColor(AppSettings settings, Track? track) {
    if (settings.ambientEdgeDynamicColor && track?.coverUrl != null) {
      final extracted = ArtworkColorExtractor.peekCached(track!.coverUrl);
      if (extracted != null) {
        final hsl = HSLColor.fromColor(extracted);
        return hsl
            .withSaturation(hsl.saturation.clamp(0.62, 1.0))
            .withLightness(hsl.lightness.clamp(0.48, 0.68))
            .toColor();
      }
    }
    return Color(settings.ambientEdgeGlowColor);
  }

  @override
  Widget build(BuildContext context) {
    final settings = AppSettings();
    final pc = widget.controller;
    final track = pc.currentTrack;
    final size = MediaQuery.sizeOf(context);
    final isCompactScreen = size.width < 640;
    final edgeColor = _resolveEdgeColor(settings, track);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        if (_showSettingsPopover) {
          setState(() => _showSettingsPopover = false);
        } else if (_lockLyricsMode) {
          setState(() => _showControlsHud = !_showControlsHud);
        }
      },
      onHorizontalDragEnd: (details) {
        final v = details.primaryVelocity ?? 0;
        if (v < -240) {
          pc.next();
        } else if (v > 240) {
          pc.previous();
        }
      },
      child: Stack(
        fit: StackFit.expand,
        children: [
          // 1. Base Pure Black Background
          const ColoredBox(color: Color(0xFF000000)),

          // 2. Expanded Full-Bleed Artwork Layer (smooth crossfade when expanded & not in lockscreen black mode)
          Positioned.fill(
            child: AnimatedOpacity(
              duration: const Duration(milliseconds: 420),
              curve: Curves.easeOutCubic,
              opacity: (_expandedArtwork && !_lockLyricsMode && track?.coverUrl != null) ? 1.0 : 0.0,
              child: (track?.coverUrl != null && track!.coverUrl!.isNotEmpty)
                  ? Stack(
                      fit: StackFit.expand,
                      children: [
                        ArgonArtworkImage(
                          url: track.coverUrl,
                          width: size.width,
                          height: size.height,
                          targetResolution: 1024,
                          borderRadius: BorderRadius.zero,
                          showGlassBorder: false,
                          fit: BoxFit.cover,
                        ),
                        DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                Colors.black.withValues(alpha: 0.25),
                                Colors.black.withValues(alpha: 0.12),
                                Colors.black.withValues(alpha: 0.62),
                                Colors.black.withValues(alpha: 0.88),
                              ],
                              stops: const [0.0, 0.35, 0.72, 1.0],
                            ),
                          ),
                        ),
                      ],
                    )
                  : const SizedBox.shrink(),
            ),
          ),

          // 3. Main Content: either Lockscreen Kinetic Lyrics OR Compact/Expanded Player
          Positioned.fill(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 360),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              child: _lockLyricsMode
                  ? _buildLockscreenKineticLyrics(context, pc, track, settings, isCompactScreen)
                  : _buildStudioPlayerStage(context, pc, track, settings, size, isCompactScreen),
            ),
          ),

          // 4. Continuous Glowing 4-Edge Screen Perimeter Light (stays illuminated even in Lockscreen Mode!)
          if (settings.constellationGlowBorder)
            Positioned.fill(
              child: IgnorePointer(
                child: RepaintBoundary(
                  child: AnimatedBuilder(
                    animation: widget.ticker,
                    builder: (context, _) {
                      final breath = 0.88 + 0.12 * math.sin(widget.ticker.value * math.pi * 4);
                      return CustomPaint(
                        key: const ValueKey('ambient_painter_ambient_studio'),
                        painter: _AmbientEdgeLightPainter(
                          color: edgeColor,
                          intensity: (settings.ambientEdgeGlowIntensity * breath).clamp(0.15, 1.0),
                          thickness: settings.ambientEdgeGlowThickness,
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),

          // 5. Dark Translucent Settings Popover Panel (top-right on PC / floating card on mobile)
          if (_showSettingsPopover)
            Positioned(
              top: isCompactScreen ? 44 : 24,
              right: isCompactScreen ? 16 : 24,
              left: isCompactScreen ? 16 : null,
              child: _buildSettingsPopover(context, settings, edgeColor, isCompactScreen),
            ),
        ],
      ),
    );
  }

  Widget _buildStudioPlayerStage(
    BuildContext context,
    PlayerController pc,
    Track? track,
    AppSettings settings,
    Size size,
    bool isCompact,
  ) {
    final artSize = isCompact
        ? (size.width * 0.56).clamp(170.0, 240.0)
        : (size.shortestSide * 0.34).clamp(190.0, 260.0);

    return SafeArea(
      key: ValueKey('studio_stage_$_expandedArtwork'),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
        child: Column(
          children: [
            const Spacer(),
            // Compact Square Artwork (collapses smoothly when Expanded Full-Bleed mode is active)
            AnimatedSize(
              duration: const Duration(milliseconds: 380),
              curve: Curves.easeOutCubic,
              child: _expandedArtwork
                  ? const SizedBox(height: 12)
                  : Padding(
                      padding: const EdgeInsets.only(bottom: 20),
                      child: GestureDetector(
                        onTap: () => setState(() => _expandedArtwork = true),
                        child: Container(
                          width: artSize,
                          height: artSize,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(20),
                            boxShadow: [
                              BoxShadow(
                                color: _resolveEdgeColor(settings, track).withValues(alpha: 0.25),
                                blurRadius: 36,
                                spreadRadius: 2,
                              ),
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.65),
                                blurRadius: 24,
                                offset: const Offset(0, 12),
                              ),
                            ],
                          ),
                          child: ArgonArtworkImage(
                            url: track?.coverUrl,
                            width: artSize,
                            height: artSize,
                            targetResolution: 600,
                            borderRadius: BorderRadius.circular(20),
                          ),
                        ),
                      ),
                    ),
            ),

            // Title & Artist
            Text(
              track?.title ?? 'ArgonMusic Ambient',
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 22,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.3,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              track?.artistName ?? 'Select a song to start',
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.68),
                fontSize: 14,
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(height: 18),

            // Transport Controls Row
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _AmbientIconBtn(
                  icon: Icons.shuffle_rounded,
                  size: 19,
                  active: pc.isShuffle,
                  onTap: pc.toggleShuffle,
                ),
                const SizedBox(width: 14),
                _AmbientIconBtn(
                  icon: Icons.skip_previous_rounded,
                  size: 28,
                  onTap: pc.previous,
                ),
                const SizedBox(width: 14),
                GestureDetector(
                  onTap: pc.togglePlayPause,
                  child: Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.16),
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white.withValues(alpha: 0.25)),
                    ),
                    child: Icon(
                      pc.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                      color: Colors.white,
                      size: 26,
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                _AmbientIconBtn(
                  icon: Icons.skip_next_rounded,
                  size: 28,
                  onTap: pc.next,
                ),
                const SizedBox(width: 14),
                _AmbientIconBtn(
                  icon: pc.repeatMode == RepeatMode.one ? Icons.repeat_one_rounded : Icons.repeat_rounded,
                  size: 19,
                  active: pc.repeatMode != RepeatMode.off,
                  onTap: pc.toggleRepeat,
                ),
              ],
            ),
            const SizedBox(height: 14),

            // "Lyrics" Pill Button (switches smoothly to Kinetic Lock Lyrics view!)
            GestureDetector(
              onTap: _toggleLockLyricsMode,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 7),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: Colors.white.withValues(alpha: 0.20)),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.lyrics_rounded, color: Colors.white, size: 15),
                    SizedBox(width: 6),
                    Text(
                      'Lyrics',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),

            if (!_expandedArtwork) const Spacer(),
            if (_expandedArtwork) const SizedBox(height: 22),

            // Bottom Floating Horizontal Pill Toolbar
            _buildBottomPillDock(settings),
            const SizedBox(height: 6),
          ],
        ),
      ),
    );
  }

  Widget _buildBottomPillDock(AppSettings settings) {
    return ClipRRect(
      key: const Key('constellation_hud_bar'),
      borderRadius: BorderRadius.circular(28),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.54),
            borderRadius: BorderRadius.circular(28),
            border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
          ),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
              _DockCircleBtn(
                icon: _expandedArtwork ? Icons.photo_size_select_large_rounded : Icons.fullscreen_rounded,
                tooltip: _expandedArtwork ? 'Compact Artwork' : 'Expand Artwork',
                active: _expandedArtwork,
                onTap: () => setState(() => _expandedArtwork = !_expandedArtwork),
              ),
              const SizedBox(width: 6),
              _DockCircleBtn(
                icon: Icons.lock_clock_rounded,
                tooltip: 'Kinetic Lock Screen',
                active: _lockLyricsMode,
                onTap: _toggleLockLyricsMode,
              ),
              const SizedBox(width: 6),
              _DockCircleBtn(
                icon: Icons.auto_awesome_motion_rounded,
                tooltip: 'Switch Ambient Visual Style',
                onTap: widget.onCycleStyle,
              ),
              const SizedBox(width: 6),
              GestureDetector(
                onTap: () => setState(() => _showSettingsPopover = !_showSettingsPopover),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                  decoration: BoxDecoration(
                    color: _showSettingsPopover
                        ? Colors.white.withValues(alpha: 0.24)
                        : Colors.white.withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: _showSettingsPopover ? 0.40 : 0.15),
                    ),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.tune_rounded, color: Colors.white, size: 15),
                      SizedBox(width: 6),
                      Text(
                        'Settings',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 6),
              _DockCircleBtn(
                icon: Icons.close_rounded,
                tooltip: 'Exit Ambient Display',
                onTap: widget.onExit,
              ),
            ],
            ),
          ),
        ),
      ),
    );
  }

  /// Lock Screen Kinetic Lyrics View (Video 0 0:05–0:10 & Mobile Lockscreen Mode):
  /// Pure black AMOLED canvas + 4-edge glowing border + Date & Large Clock at top +
  /// Bold animated kinetic lyrics with sleek inline circular icons!
  Widget _buildLockscreenKineticLyrics(
    BuildContext context,
    PlayerController pc,
    Track? track,
    AppSettings settings,
    bool isCompact,
  ) {
    return SafeArea(
      key: const ValueKey('lockscreen_kinetic_lyrics'),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 22),
        child: Column(
          children: [
            // Date + Large Digital Clock Header
            Text(
              _formatDate(_now),
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.78),
                fontSize: isCompact ? 15 : 18,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.4,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              _formatClock(_now),
              style: TextStyle(
                color: Colors.white,
                fontSize: isCompact ? 64 : 84,
                fontWeight: FontWeight.w700,
                height: 1.0,
                letterSpacing: -2.0,
              ),
            ),
            // Centered Bold Kinetic Synced Lyrics with Inline Circular Monochrome Icons
            Expanded(
              child: Center(
                child: ValueListenableBuilder<int>(
                  valueListenable: pc.positionNotifier,
                  builder: (context, _, __) {
                    final lyrics = pc.lyricsData;
                    final idx = pc.activeLyricLineIndex;
                    final String lineText = (lyrics != null &&
                            lyrics.lines.isNotEmpty &&
                            idx >= 0 &&
                            idx < lyrics.lines.length)
                        ? lyrics.lines[idx].text.trim()
                        : (track != null ? '${track.title}\n${track.artistName}' : 'ArgonMusic');

                    return AnimatedSwitcher(
                      duration: const Duration(milliseconds: 340),
                      switchInCurve: Curves.easeOutCubic,
                      switchOutCurve: Curves.easeInCubic,
                      transitionBuilder: (child, anim) {
                        return FadeTransition(
                          opacity: anim,
                          child: SlideTransition(
                            position: Tween<Offset>(
                              begin: const Offset(0, 0.14),
                              end: Offset.zero,
                            ).animate(anim),
                            child: ScaleTransition(
                              scale: Tween<double>(begin: 0.94, end: 1.0).animate(anim),
                              child: child,
                            ),
                          ),
                        );
                      },
                      child: _KineticIconLyricBlock(
                        key: ValueKey('lock_lyric_${idx}_$lineText'),
                        text: lineText,
                        fontSize: isCompact ? 34 : 54,
                        showInlineIcons: settings.ambientInlineLyricIcons,
                      ),
                    );
                  },
                ),
              ),
            ),
            // Minimal subtle lockscreen transport / unlock controls
            AnimatedOpacity(
              opacity: _showControlsHud ? 1.0 : 0.0,
              duration: const Duration(milliseconds: 220),
              child: IgnorePointer(
                ignoring: !_showControlsHud,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        _AmbientIconBtn(
                          icon: Icons.skip_previous_rounded,
                          size: 24,
                          onTap: pc.previous,
                        ),
                        const SizedBox(width: 14),
                        _AmbientIconBtn(
                          icon: pc.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                          size: 28,
                          onTap: pc.togglePlayPause,
                        ),
                        const SizedBox(width: 14),
                        _AmbientIconBtn(
                          icon: Icons.skip_next_rounded,
                          size: 24,
                          onTap: pc.next,
                        ),
                        const SizedBox(width: 16),
                        _DockCircleBtn(
                          icon: Icons.album_rounded,
                          tooltip: 'Back to Artwork View',
                          onTap: _toggleLockLyricsMode,
                        ),
                        const SizedBox(width: 8),
                        _DockCircleBtn(
                          icon: Icons.tune_rounded,
                          tooltip: 'Ambient Settings',
                          onTap: () => setState(() => _showSettingsPopover = !_showSettingsPopover),
                        ),
                        const SizedBox(width: 8),
                        _DockCircleBtn(
                          icon: Icons.close_rounded,
                          tooltip: 'Exit Lockscreen',
                          onTap: widget.onExit,
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                  ],
                ),
              ),
            ),
            Text(
              Platform.isAndroid
                  ? 'Swipe left/right to skip • Tap to toggle controls'
                  : 'Press Esc or F11 to exit Ambient Display',
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.36),
                fontSize: 11.5,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSettingsPopover(
    BuildContext context,
    AppSettings settings,
    Color activeColor,
    bool isCompact,
  ) {
    const presetColors = <Color>[
      Color(0xFF5B7CFF), // Electric Indigo (Video 0 default)
      Color(0xFF38BDF8), // Sky Cyan
      Color(0xFFA855F7), // Ultraviolet
      Color(0xFFFF4D6D), // Neon Rose
      Color(0xFFE6C16E), // Argon Gold
      Color(0xFF34D399), // Emerald
      Color(0xFFFFFFFF), // Pure White
    ];

    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
        child: Container(
          width: isCompact ? null : 300,
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.78,
          ),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: const Color(0xFF14161D).withValues(alpha: 0.88),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.55),
                blurRadius: 32,
                offset: const Offset(0, 12),
              ),
            ],
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Icon(Icons.auto_awesome_rounded, color: Colors.white, size: 17),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        'Ambient Display',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    GestureDetector(
                      onTap: () => setState(() => _showSettingsPopover = false),
                      child: Icon(Icons.close_rounded, color: Colors.white.withValues(alpha: 0.65), size: 18),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                _SettingsSwitchRow(
                  label: 'Edge Glow Border',
                  value: settings.constellationGlowBorder,
                  onChanged: (v) {
                    settings.setConstellationGlowBorder(v);
                    setState(() {});
                  },
                ),
                _SettingsSwitchRow(
                  label: 'Dynamic Album Color',
                  value: settings.ambientEdgeDynamicColor,
                  onChanged: (v) {
                    settings.setAmbientEdgeDynamicColor(v);
                    setState(() {});
                  },
                ),
                _SettingsSwitchRow(
                  label: 'Expanded Artwork',
                  value: _expandedArtwork,
                  onChanged: (v) => setState(() => _expandedArtwork = v),
                ),
                _SettingsSwitchRow(
                  label: 'Lock Screen Lyrics',
                  value: _lockLyricsMode,
                  onChanged: (_) => _toggleLockLyricsMode(),
                ),
                _SettingsSwitchRow(
                  label: 'Inline Lyric Icons',
                  value: settings.ambientInlineLyricIcons,
                  onChanged: (v) {
                    settings.setAmbientInlineLyricIcons(v);
                    setState(() {});
                  },
                ),
                const SizedBox(height: 10),
                Text(
                  'Glow Intensity',
                  style: TextStyle(color: Colors.white.withValues(alpha: 0.72), fontSize: 12),
                ),
                SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 3,
                    thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                    activeTrackColor: activeColor,
                    thumbColor: Colors.white,
                    inactiveTrackColor: Colors.white.withValues(alpha: 0.16),
                  ),
                  child: Slider(
                    value: settings.ambientEdgeGlowIntensity.clamp(0.2, 1.0),
                    min: 0.2,
                    max: 1.0,
                    onChanged: (v) {
                      settings.setAmbientEdgeGlowIntensity(v);
                      setState(() {});
                    },
                  ),
                ),
                Text(
                  'Border Thickness',
                  style: TextStyle(color: Colors.white.withValues(alpha: 0.72), fontSize: 12),
                ),
                SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 3,
                    thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                    activeTrackColor: activeColor,
                    thumbColor: Colors.white,
                    inactiveTrackColor: Colors.white.withValues(alpha: 0.16),
                  ),
                  child: Slider(
                    value: settings.ambientEdgeGlowThickness.clamp(4.0, 26.0),
                    min: 4.0,
                    max: 26.0,
                    onChanged: (v) {
                      settings.setAmbientEdgeGlowThickness(v);
                      setState(() {});
                    },
                  ),
                ),
                const SizedBox(height: 8),
                // Circular Rainbow Color Wheel + Preset Circles (matching Video 0!)
                Row(
                  children: [
                    _RainbowColorWheel(
                      size: 86,
                      selectedColor: activeColor,
                      onColorSelected: (c) {
                        settings.setAmbientEdgeDynamicColor(false);
                        settings.setAmbientEdgeGlowColor(c.toARGB32());
                        setState(() {});
                      },
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: presetColors.map((col) {
                          final selected = !settings.ambientEdgeDynamicColor &&
                              settings.ambientEdgeGlowColor == col.toARGB32();
                          return GestureDetector(
                            onTap: () {
                              settings.setAmbientEdgeDynamicColor(false);
                              settings.setAmbientEdgeGlowColor(col.toARGB32());
                              setState(() {});
                            },
                            child: Container(
                              width: 24,
                              height: 24,
                              decoration: BoxDecoration(
                                color: col,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: selected ? Colors.white : Colors.white.withValues(alpha: 0.28),
                                  width: selected ? 2.5 : 1.0,
                                ),
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Divider(color: Colors.white.withValues(alpha: 0.12), height: 1),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.white,
                          side: BorderSide(color: Colors.white.withValues(alpha: 0.22)),
                          padding: const EdgeInsets.symmetric(vertical: 10),
                        ),
                        onPressed: widget.onCycleStyle,
                        child: const Text('Switch Style', style: TextStyle(fontSize: 12.5)),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: Colors.redAccent.withValues(alpha: 0.82),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 10),
                        ),
                        onPressed: widget.onExit,
                        child: const Text('Exit Ambient', style: TextStyle(fontSize: 12.5)),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Renders bold centered kinetic lyrics with sleek inline circular monochrome icons
/// (e.g. "I can't [⊗] lose / when I'm / with [👤] you").
class _KineticIconLyricBlock extends StatelessWidget {
  final String text;
  final double fontSize;
  final bool showInlineIcons;

  const _KineticIconLyricBlock({
    super.key,
    required this.text,
    required this.fontSize,
    required this.showInlineIcons,
  });

  static IconData? _inlineIconBeforeWord(String rawWord) {
    final w = rawWord.toLowerCase().replaceAll(RegExp(r"[^a-z']"), '');
    switch (w) {
      case 'lose':
      case 'lost':
      case 'never':
      case 'nothing':
      case 'stop':
      case 'wrong':
      case 'die':
        return Icons.close_rounded;
      case 'you':
      case 'someone':
      case 'nobody':
      case 'me':
      case 'stranger':
      case 'myself':
        return Icons.person_rounded;
      case 'love':
      case 'heart':
      case 'baby':
      case 'kiss':
        return Icons.favorite_rounded;
      case 'song':
      case 'music':
      case 'dance':
      case 'sing':
        return Icons.music_note_rounded;
      case 'night':
      case 'moon':
      case 'midnight':
      case 'dream':
      case 'sleep':
      case 'snooze':
        return Icons.nights_stay_rounded;
      case 'fire':
      case 'burn':
      case 'flame':
      case 'hot':
        return Icons.local_fire_department_rounded;
      case 'star':
      case 'stars':
      case 'shine':
      case 'light':
      case 'glow':
        return Icons.auto_awesome_rounded;
      case 'time':
      case 'forever':
      case 'wait':
        return Icons.schedule_rounded;
      default:
        return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final words = text.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    if (words.isEmpty) return const SizedBox.shrink();

    final spans = <InlineSpan>[];
    int iconsUsed = 0;
    final iconDiameter = (fontSize * 0.78).clamp(24.0, 48.0);

    for (int i = 0; i < words.length; i++) {
      final word = words[i];
      final icon = (showInlineIcons && iconsUsed < 2) ? _inlineIconBeforeWord(word) : null;
      if (icon != null) {
        iconsUsed++;
        spans.add(
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Container(
              width: iconDiameter,
              height: iconDiameter,
              margin: const EdgeInsets.symmetric(horizontal: 8),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.16),
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white.withValues(alpha: 0.25), width: 1.2),
              ),
              child: Icon(
                icon,
                color: Colors.white.withValues(alpha: 0.92),
                size: iconDiameter * 0.56,
              ),
            ),
          ),
        );
      }
      spans.add(
        TextSpan(
          text: i < words.length - 1 ? '$word ' : word,
          style: TextStyle(
            color: Colors.white,
            fontSize: fontSize,
            fontWeight: FontWeight.w800,
            height: 1.22,
            letterSpacing: -0.8,
            shadows: [
              Shadow(
                color: Colors.white.withValues(alpha: 0.24),
                blurRadius: 18,
              ),
            ],
          ),
        ),
      );
    }

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 820),
      child: RichText(
        textAlign: TextAlign.center,
        text: TextSpan(children: spans),
      ),
    );
  }
}

/// Interactive Circular Rainbow HSV Color Wheel for Edge Glow customization.
class _RainbowColorWheel extends StatelessWidget {
  final double size;
  final Color selectedColor;
  final ValueChanged<Color> onColorSelected;

  const _RainbowColorWheel({
    required this.size,
    required this.selectedColor,
    required this.onColorSelected,
  });

  void _pickAt(Offset localPos) {
    final center = Offset(size / 2, size / 2);
    final delta = localPos - center;
    final dist = delta.distance;
    final radius = size / 2;
    if (dist <= 0.1) return;
    double angle = math.atan2(delta.dy, delta.dx) * 180.0 / math.pi;
    if (angle < 0) angle += 360.0;
    final sat = (dist / radius).clamp(0.25, 1.0);
    onColorSelected(HSVColor.fromAHSV(1.0, angle, sat, 1.0).toColor());
  }

  @override
  Widget build(BuildContext context) {
    final hsv = HSVColor.fromColor(selectedColor);
    final rad = hsv.hue * math.pi / 180.0;
    final r = (size / 2 - 7) * hsv.saturation.clamp(0.2, 1.0);
    final dotX = size / 2 + math.cos(rad) * r;
    final dotY = size / 2 + math.sin(rad) * r;

    return GestureDetector(
      onPanDown: (d) => _pickAt(d.localPosition),
      onPanUpdate: (d) => _pickAt(d.localPosition),
      child: SizedBox(
        width: size,
        height: size,
        child: CustomPaint(
          painter: _ColorWheelPainter(selectedColor: selectedColor, thumbPos: Offset(dotX, dotY)),
        ),
      ),
    );
  }
}

class _ColorWheelPainter extends CustomPainter {
  final Color selectedColor;
  final Offset thumbPos;

  const _ColorWheelPainter({required this.selectedColor, required this.thumbPos});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2;
    final rect = Rect.fromCircle(center: center, radius: radius);

    final sweep = Paint()
      ..shader = const SweepGradient(
        colors: [
          Color(0xFFFF0000),
          Color(0xFFFFFF00),
          Color(0xFF00FF00),
          Color(0xFF00FFFF),
          Color(0xFF0000FF),
          Color(0xFFFF00FF),
          Color(0xFFFF0000),
        ],
      ).createShader(rect);
    canvas.drawCircle(center, radius, sweep);

    // Subtle dark center ring
    final centerMask = Paint()
      ..shader = RadialGradient(
        colors: [
          const Color(0xFF14161D),
          const Color(0xFF14161D).withValues(alpha: 0.0),
        ],
        stops: const [0.32, 0.72],
      ).createShader(rect);
    canvas.drawCircle(center, radius, centerMask);

    // Selected thumb indicator
    canvas.drawCircle(thumbPos, 6.5, Paint()..color = Colors.white);
    canvas.drawCircle(thumbPos, 4.5, Paint()..color = selectedColor);
  }

  @override
  bool shouldRepaint(covariant _ColorWheelPainter old) =>
      old.selectedColor != selectedColor || old.thumbPos != thumbPos;
}

/// Continuous Soft Glowing 4-Edge Perimeter Border Painter (matches Video 0!).
class _AmbientEdgeLightPainter extends CustomPainter {
  final Color color;
  final double intensity;
  final double thickness;

  const _AmbientEdgeLightPainter({
    required this.color,
    required this.intensity,
    required this.thickness,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(rect.deflate(2.0), const Radius.circular(18));

    // Wide diffused outer ambient bloom along all 4 edges
    canvas.drawRRect(
      rrect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = thickness * 2.2
        ..color = color.withValues(alpha: (0.28 * intensity).clamp(0.0, 0.45))
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, thickness * 1.6),
    );

    // Mid neon halo
    canvas.drawRRect(
      rrect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = thickness * 0.85
        ..color = color.withValues(alpha: (0.62 * intensity).clamp(0.0, 0.85))
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, thickness * 0.55),
    );

    // Crisp luminous inner edge core
    canvas.drawRRect(
      rrect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = (thickness * 0.22).clamp(1.6, 4.0)
        ..color = Color.lerp(color, Colors.white, 0.35)!.withValues(alpha: (0.92 * intensity).clamp(0.0, 1.0)),
    );
  }

  @override
  bool shouldRepaint(covariant _AmbientEdgeLightPainter old) =>
      old.color != color || old.intensity != intensity || old.thickness != thickness;
}

class _AmbientIconBtn extends StatelessWidget {
  final IconData icon;
  final double size;
  final bool active;
  final VoidCallback onTap;

  const _AmbientIconBtn({
    required this.icon,
    required this.size,
    this.active = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(24),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Icon(
          icon,
          size: size,
          color: active ? const Color(0xFF60A5FA) : Colors.white.withValues(alpha: 0.90),
        ),
      ),
    );
  }
}

class _DockCircleBtn extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final bool active;
  final VoidCallback onTap;

  const _DockCircleBtn({
    required this.icon,
    required this.tooltip,
    this.active = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: active ? Colors.white.withValues(alpha: 0.24) : Colors.white.withValues(alpha: 0.08),
            shape: BoxShape.circle,
          ),
          child: Icon(icon, color: Colors.white, size: 17),
        ),
      ),
    );
  }
}

class _SettingsSwitchRow extends StatelessWidget {
  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;

  const _SettingsSwitchRow({
    required this.label,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.88),
              fontSize: 12.8,
              fontWeight: FontWeight.w500,
            ),
          ),
          Transform.scale(
            scale: 0.80,
            alignment: Alignment.centerRight,
            child: Switch(
              value: value,
              activeThumbColor: Colors.white,
              activeTrackColor: const Color(0xFF5B7CFF),
              onChanged: onChanged,
            ),
          ),
        ],
      ),
    );
  }
}
