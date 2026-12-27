import 'dart:io';
import 'dart:math' as math;
import 'dart:ui';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../../../core/settings/app_settings.dart';
import '../../../core/theme/argon_theme.dart';
import '../../../core/widgets/argon_artwork.dart';
import '../../../core/widgets/argon_motion_widgets.dart';
import '../../../domain/models/music_models.dart';
import '../../controllers/player_controller.dart';
import '../lyrics/synced_lyrics_view.dart';
import '../audio_engine/animated_artwork_widget.dart';
import '../player/holodeck_artwork.dart';
import '../player/pixel_shift_artwork.dart';

/// Descriptor for a Better Lyrics / ytm-rs–inspired Cinematic Mode theme.
class CinematicThemePreset {
  final String id;
  final String name;
  final String subtitle;
  final List<Color> previewColors;
  final bool spinningVinyl;
  final bool fullBleedCover;
  final bool monochromeBackdrop;
  final bool glassLyricsPane;
  final bool serifTitle;

  const CinematicThemePreset({
    required this.id,
    required this.name,
    required this.subtitle,
    required this.previewColors,
    this.spinningVinyl = false,
    this.fullBleedCover = false,
    this.monochromeBackdrop = false,
    this.glassLyricsPane = false,
    this.serifTitle = false,
  });

  static const List<CinematicThemePreset> all = [
    CinematicThemePreset(
      id: 'apple_music',
      name: 'Studio Glass',
      subtitle: 'Dynamic album mesh & bold synced lyrics',
      previewColors: [Color(0xFF1D4ED8), Color(0xFF0F2557), Color(0xFF0A1229)],
    ),
    CinematicThemePreset(
      id: 'ytm_rs',
      name: 'Deep Teal',
      subtitle: 'Deep teal atmosphere with crisp glowing lyrics',
      previewColors: [Color(0xFF0F5A73), Color(0xFF0A2E3F), Color(0xFF061520)],
    ),
    CinematicThemePreset(
      id: 'material_3',
      name: 'Material 3',
      subtitle: 'Adaptive warm tonal surface from album cover',
      previewColors: [Color(0xFF4A3B31), Color(0xFF281F1A), Color(0xFF171210)],
    ),
    CinematicThemePreset(
      id: 'spicy',
      name: 'Spicy',
      subtitle: 'High-contrast atmospheric haze & bright karaoke',
      previewColors: [Color(0xFF5A5D66), Color(0xFF26282E), Color(0xFF121317)],
      monochromeBackdrop: true,
    ),
    CinematicThemePreset(
      id: 'spinning_record',
      name: 'Spinning Record',
      subtitle: 'Oversized rotating vinyl disc with live lyrics',
      previewColors: [Color(0xFF2B2318), Color(0xFF181410), Color(0xFF0B0A09)],
      spinningVinyl: true,
    ),
    CinematicThemePreset(
      id: 'recover',
      name: 'reCover',
      subtitle: 'Full-bleed translucent cover art canvas',
      previewColors: [Color(0xFF3E3546), Color(0xFF1E1924), Color(0xFF0C0A10)],
      fullBleedCover: true,
    ),
    CinematicThemePreset(
      id: 'even_better_lyrics',
      name: 'Translucent Stage',
      subtitle: 'Clean karaoke stage with floating art & translucent veil',
      previewColors: [Color(0xFF312E81), Color(0xFF1E1B4B), Color(0xFF0B0A1F)],
      glassLyricsPane: true,
    ),
    CinematicThemePreset(
      id: 'spotlight',
      name: 'Spotlight',
      subtitle: 'Theater obsidian stage with focused radial beam',
      previewColors: [Color(0xFF1F2937), Color(0xFF0F131A), Color(0xFF040507)],
    ),
    CinematicThemePreset(
      id: 'fluent_glass',
      name: 'Fluent Glass',
      subtitle: 'Mica translucent cover art & frosted lyric pane',
      previewColors: [Color(0xFF1E3A5F), Color(0xFF112036), Color(0xFF08101C)],
      glassLyricsPane: true,
    ),
    CinematicThemePreset(
      id: 'aurora_mesh',
      name: 'Aurora Mesh',
      subtitle: 'Vivid multi-orb ambient glow over translucent art',
      previewColors: [Color(0xFF0D9488), Color(0xFF4F46E5), Color(0xFF0F172A)],
    ),
    CinematicThemePreset(
      id: 'noir_cinema',
      name: 'Noir Cinema',
      subtitle: 'Minimal dark cover & editorial serif stage',
      previewColors: [Color(0xFF333338), Color(0xFF18181B), Color(0xFF09090B)],
      monochromeBackdrop: true,
      serifTitle: true,
    ),
    CinematicThemePreset(
      id: 'ambient_focus',
      name: 'Classic Focus',
      subtitle: 'Centered oversized HoloDeck cover art & minimal HUD',
      previewColors: [Color(0xFF2B1C3D), Color(0xFF110C1A), Color(0xFF040407)],
    ),
  ];

  static CinematicThemePreset byId(String id) {
    return all.firstWhere(
      (p) => p.id == id,
      orElse: () => all.first,
    );
  }
}

/// Enhanced Cinematic Focus Mode stage with 12 Better Lyrics / ytm-rs themes,
/// translucent cover art backdrop, spinning vinyl mode, reCover full-bleed mode,
/// live synchronized lyrics, and an instant theme selector sheet.
class CinematicModeStage extends StatefulWidget {
  final PlayerController controller;
  final Track? track;
  final Color ambientColor;
  final ArgonThemeData theme;
  final bool isPlaying;
  final bool controlsVisible;
  final VoidCallback onRevealControls;
  final VoidCallback onToggleControls;
  final VoidCallback onClose;
  final VoidCallback onTogglePlayPause;
  final VoidCallback? onShare;

  const CinematicModeStage({
    super.key,
    required this.controller,
    required this.track,
    required this.ambientColor,
    required this.theme,
    required this.isPlaying,
    required this.controlsVisible,
    required this.onRevealControls,
    required this.onToggleControls,
    required this.onClose,
    required this.onTogglePlayPause,
    this.onShare,
  });

  @override
  State<CinematicModeStage> createState() => _CinematicModeStageState();

  /// Reusable visual theme picker modal accessible from both Cinematic Mode and Settings.
  static void showThemePicker(BuildContext context) {
    final settings = AppSettings();
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return ListenableBuilder(
          listenable: settings,
          builder: (context, _) {
            final t = ArgonTheme.of(context);
            return Container(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * 0.82,
              ),
              decoration: BoxDecoration(
                color: t.backgroundSecondary.withValues(alpha: 0.96),
                borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
                border: Border.all(color: t.borderLight),
              ),
              child: SafeArea(
                top: false,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const SizedBox(height: 10),
                    Container(
                      width: 42,
                      height: 4,
                      decoration: BoxDecoration(
                        color: t.textMuted.withValues(alpha: 0.4),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(22, 16, 16, 10),
                      child: Row(
                        children: [
                          Icon(Icons.auto_awesome_mosaic_rounded,
                              color: t.accent, size: 22),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Cinematic Mode Themes',
                                  style: TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w800,
                                    color: t.textPrimary,
                                  ),
                                ),
                                Text(
                                  '12 studio fullscreen themes with translucent cover art',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: t.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            onPressed: () => Navigator.of(ctx).pop(),
                            icon: Icon(Icons.close_rounded, color: t.textSecondary),
                          ),
                        ],
                      ),
                    ),
                    // Translucent Cover Art + Lyrics Quick Controls
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                        decoration: BoxDecoration(
                          color: t.surfaceCard.withValues(alpha: 0.7),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: t.borderSubtle),
                        ),
                        child: Column(
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    'Translucent Cover Art Backdrop',
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: t.textPrimary,
                                    ),
                                  ),
                                ),
                                Switch(
                                  value: settings.cinematicTranslucentCover,
                                  activeThumbColor: t.accent,
                                  onChanged: settings.setCinematicTranslucentCover,
                                ),
                              ],
                            ),
                            if (settings.cinematicTranslucentCover)
                              Row(
                                children: [
                                  Text(
                                    'Cover Intensity',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: t.textSecondary,
                                    ),
                                  ),
                                  Expanded(
                                    child: Slider(
                                      value: settings.cinematicCoverOpacity,
                                      min: 0.12,
                                      max: 0.78,
                                      activeColor: t.accent,
                                      onChanged: settings.setCinematicCoverOpacity,
                                    ),
                                  ),
                                  Text(
                                    '${(settings.cinematicCoverOpacity * 100).round()}%',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: t.textPrimary,
                                    ),
                                  ),
                                ],
                              ),
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    'Show Synced Lyrics Stage',
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: t.textPrimary,
                                    ),
                                  ),
                                ),
                                Switch(
                                  value: settings.cinematicShowLyrics,
                                  activeThumbColor: t.accent,
                                  onChanged: settings.setCinematicShowLyrics,
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Flexible(
                      child: GridView.builder(
                        padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
                        shrinkWrap: true,
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount:
                              MediaQuery.sizeOf(context).width >= 760 ? 3 : 2,
                          crossAxisSpacing: 12,
                          mainAxisSpacing: 12,
                          childAspectRatio: 1.55,
                        ),
                        itemCount: CinematicThemePreset.all.length,
                        itemBuilder: (context, idx) {
                          final preset = CinematicThemePreset.all[idx];
                          final selected = settings.cinematicThemeId == preset.id;
                          return _CinematicThemeCard(
                            preset: preset,
                            selected: selected,
                            accent: t.accent,
                            onTap: () => settings.setCinematicThemeId(preset.id),
                          );
                        },
                      ),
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
}

class _CinematicModeStageState extends State<CinematicModeStage>
    with SingleTickerProviderStateMixin {
  late final AnimationController _vinylController;
  Color _extractedColor = const Color(0xFF1D4ED8);
  String? _lastCoverUrl;

  @override
  void initState() {
    super.initState();
    _vinylController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 22),
    );
    _syncVinylSpin();
    _extractColorIfNeeded();
  }

  @override
  void didUpdateWidget(covariant CinematicModeStage oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncVinylSpin();
    if (widget.track?.coverUrl != _lastCoverUrl) {
      _extractColorIfNeeded();
    }
  }

  void _syncVinylSpin() {
    final shouldSpin = widget.isPlaying &&
        !AppSettings().reduceMotion &&
        !Platform.environment.containsKey('FLUTTER_TEST');
    if (shouldSpin) {
      if (!_vinylController.isAnimating) _vinylController.repeat();
    } else {
      if (_vinylController.isAnimating) _vinylController.stop();
    }
  }

  Future<void> _extractColorIfNeeded() async {
    final url = widget.track?.coverUrl;
    _lastCoverUrl = url;
    if (url == null || url.isEmpty) {
      _extractedColor = widget.ambientColor;
      return;
    }
    final c = await ArtworkColorExtractor.extract(url);
    if (mounted && c != null) {
      setState(() => _extractedColor = c);
    }
  }

  @override
  void dispose() {
    _vinylController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final settings = AppSettings();
    final preset = CinematicThemePreset.byId(settings.cinematicThemeId);
    final size = MediaQuery.sizeOf(context);
    final isWide = size.width >= 760;
    final showLyrics =
        settings.cinematicShowLyrics && preset.id != 'ambient_focus';
    final effectiveColor = Color.lerp(_extractedColor, widget.ambientColor, 0.25) ??
        widget.ambientColor;
    final isAndroid = !kIsWeb && Platform.isAndroid;

    return Scaffold(
      key: Key('cinematic_stage_${preset.id}'),
      backgroundColor: const Color(0xFF040508),
      body: MouseRegion(
        onHover: (_) => widget.onRevealControls(),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onToggleControls,
          onVerticalDragEnd: (details) {
            if ((details.primaryVelocity ?? 0) > 150) {
              widget.onClose();
            }
          },
          onHorizontalDragEnd: (details) {
            final v = details.primaryVelocity ?? 0;
            if (v < -220) widget.controller.next();
            if (v > 220) widget.controller.previous();
          },
          child: Stack(
            fit: StackFit.expand,
            children: [
              // 1. Dynamic Theme Base Gradient
              _buildThemeBackdrop(preset, effectiveColor),

              // 2. Translucent Cover Art Layer (Enhanced for all themes & full-bleed for reCover)
              if ((settings.cinematicTranslucentCover || preset.fullBleedCover) &&
                  (widget.track?.coverUrl ?? '').isNotEmpty)
                _buildTranslucentCoverLayer(
                  preset: preset,
                  opacity: preset.fullBleedCover
                      ? (settings.cinematicCoverOpacity + 0.24).clamp(0.42, 0.82)
                      : settings.cinematicCoverOpacity,
                  isAndroid: isAndroid,
                ),

              // 3. Soft Readability Vignette Scrim
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.black.withValues(alpha: preset.fullBleedCover ? 0.36 : 0.42),
                      Colors.black.withValues(alpha: preset.fullBleedCover ? 0.28 : 0.32),
                      Colors.black.withValues(alpha: 0.72),
                    ],
                  ),
                ),
              ),

              // 4. Main Theme Stage Content
              SafeArea(
                child: Column(
                  children: [
                    // Subtle Top Bar (always accessible on hover/tap + theme switcher pill)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(18, 10, 18, 4),
                      child: Row(
                        children: [
                          IconButton(
                            icon: const Icon(Icons.keyboard_arrow_down_rounded,
                                color: Colors.white70, size: 28),
                            onPressed: widget.onClose,
                            tooltip: 'Minimize',
                          ),
                          const Spacer(),
                          PressableScale(
                            onPressed: () {
                              widget.onRevealControls();
                              CinematicModeStage.showThemePicker(context);
                            },
                            child: Container(
                              key: const Key('cinematic_theme_picker_btn'),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 13, vertical: 7),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.42),
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.18),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(Icons.auto_awesome_mosaic_rounded,
                                      size: 14, color: Colors.white),
                                  const SizedBox(width: 6),
                                  Text(
                                    preset.name,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  const Icon(Icons.expand_more_rounded,
                                      size: 15, color: Colors.white70),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          IconButton(
                            icon: const Icon(Icons.visibility_off_outlined,
                                color: Colors.white70, size: 20),
                            tooltip: 'Exit Cinematic Mode',
                            onPressed: () =>
                                AppSettings().setCinematicFocusMode(false),
                          ),
                        ],
                      ),
                    ),

                    // Center Stage: Wide Split (Art/Vinyl + Synced Lyrics) or Compact Vertical
                    Expanded(
                      child: AnimatedSwitcher(
                        duration: settings.reduceMotion
                            ? Duration.zero
                            : const Duration(milliseconds: 300),
                        switchInCurve: Curves.easeOutCubic,
                        child: KeyedSubtree(
                          key: ValueKey('cinematic_layout_${preset.id}_$showLyrics'),
                          child: isWide && showLyrics
                              ? _buildWideSplitStage(preset, effectiveColor, size)
                              : _buildCompactStage(
                                  preset, effectiveColor, size, showLyrics),
                        ),
                      ),
                    ),

                    // Interactive Floating Controls HUD
                    AnimatedOpacity(
                      opacity: widget.controlsVisible ? 1.0 : 0.82,
                      duration: const Duration(milliseconds: 240),
                      child: _buildBottomHud(preset, effectiveColor),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildThemeBackdrop(CinematicThemePreset preset, Color coverColor) {
    final hsl = HSLColor.fromColor(coverColor);
    final deep = hsl
        .withLightness((hsl.lightness * 0.28).clamp(0.06, 0.22))
        .withSaturation((hsl.saturation * 0.85).clamp(0.18, 0.72))
        .toColor();
    final mid = hsl
        .withLightness((hsl.lightness * 0.45).clamp(0.12, 0.34))
        .withSaturation((hsl.saturation * 0.92).clamp(0.24, 0.82))
        .toColor();

    if (preset.id == 'ytm_rs') {
      return AnimatedContainer(
        duration: const Duration(milliseconds: 650),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Color.lerp(const Color(0xFF0E4B64), mid, 0.45)!,
              Color.lerp(const Color(0xFF092234), deep, 0.45)!,
              const Color(0xFF040D16),
            ],
          ),
        ),
      );
    }

    if (preset.id == 'material_3') {
      final tonal = hsl.withSaturation(0.26).withLightness(0.18).toColor();
      return AnimatedContainer(
        duration: const Duration(milliseconds: 650),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [tonal, const Color(0xFF141110)],
          ),
        ),
      );
    }

    if (preset.id == 'aurora_mesh') {
      final shifted = hsl.withHue((hsl.hue + 55) % 360).withLightness(0.32).toColor();
      return AnimatedContainer(
        duration: const Duration(milliseconds: 650),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [mid, shifted, const Color(0xFF060913)],
          ),
        ),
      );
    }

    if (preset.monochromeBackdrop) {
      return const DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF282A30), Color(0xFF121317), Color(0xFF060608)],
          ),
        ),
      );
    }

    if (preset.id == 'spotlight') {
      return AnimatedContainer(
        duration: const Duration(milliseconds: 650),
        decoration: BoxDecoration(
          gradient: RadialGradient(
            center: const Alignment(0, -0.35),
            radius: 1.05,
            colors: [mid.withValues(alpha: 0.65), const Color(0xFF040507)],
          ),
        ),
      );
    }

    // Apple Music, Spinning Record, reCover, Even Better Lyrics, Fluent Glass, Classic Focus
    return AnimatedContainer(
      duration: const Duration(milliseconds: 650),
      decoration: BoxDecoration(
        gradient: RadialGradient(
          center: const Alignment(-0.25, -0.2),
          radius: 1.25,
          colors: [mid, deep, const Color(0xFF050609)],
        ),
      ),
    );
  }

  Widget _buildTranslucentCoverLayer({
    required CinematicThemePreset preset,
    required double opacity,
    required bool isAndroid,
  }) {
    final blurSigma = preset.fullBleedCover
        ? (isAndroid ? 4.0 : 6.0)
        : (isAndroid ? 16.0 : 26.0);
    Widget art = ArgonArtworkImage(
      url: widget.track?.coverUrl,
      width: double.infinity,
      height: double.infinity,
      targetResolution: preset.fullBleedCover ? 720 : (isAndroid ? 256 : 480),
      fit: BoxFit.cover,
      borderRadius: BorderRadius.zero,
      showDepthShadow: false,
    );

    if (preset.monochromeBackdrop) {
      art = ColorFiltered(
        colorFilter: const ColorFilter.matrix([
          0.2126, 0.7152, 0.0722, 0, 0,
          0.2126, 0.7152, 0.0722, 0, 0,
          0.2126, 0.7152, 0.0722, 0, 0,
          0, 0, 0, 1, 0,
        ]),
        child: art,
      );
    }

    return Positioned.fill(
      key: const Key('cinematic_translucent_cover_layer'),
      child: IgnorePointer(
        child: RepaintBoundary(
          child: Opacity(
            opacity: opacity,
            child: Transform.scale(
              scale: preset.fullBleedCover ? 1.04 : 1.18,
              child: ImageFiltered(
                imageFilter: ImageFilter.blur(
                  sigmaX: blurSigma,
                  sigmaY: blurSigma,
                  tileMode: TileMode.clamp,
                ),
                child: art,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildArtworkVisual(
    CinematicThemePreset preset,
    Color coverColor,
    double artSize,
  ) {
    if (preset.spinningVinyl) {
      return RepaintBoundary(
        child: AnimatedBuilder(
          animation: _vinylController,
          builder: (context, child) => Transform.rotate(
            angle: _vinylController.value * 2 * math.pi,
            child: child,
          ),
          child: Container(
            key: const Key('cinematic_spinning_record_disc'),
            width: artSize,
            height: artSize,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: const Color(0xFF101013),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.65),
                  blurRadius: 36,
                  offset: const Offset(0, 16),
                ),
                BoxShadow(
                  color: coverColor.withValues(alpha: 0.30),
                  blurRadius: 28,
                ),
              ],
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.14),
                width: 2,
              ),
            ),
            child: Stack(
              alignment: Alignment.center,
              children: [
                ClipOval(
                  child: ArgonArtworkImage(
                    url: widget.track?.coverUrl,
                    width: artSize - 10,
                    height: artSize - 10,
                    targetResolution: 800,
                    borderRadius: BorderRadius.circular(artSize),
                    showDepthShadow: false,
                  ),
                ),
                // Subtle vinyl groove sheen
                Container(
                  width: artSize - 10,
                  height: artSize - 10,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: SweepGradient(
                      colors: [
                        Colors.white.withValues(alpha: 0.14),
                        Colors.transparent,
                        Colors.white.withValues(alpha: 0.10),
                        Colors.transparent,
                      ],
                    ),
                  ),
                ),
                // Center vinyl spindle hole
                Container(
                  width: artSize * 0.14,
                  height: artSize * 0.14,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: const Color(0xFF0E0E12),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.35),
                      width: 2,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final radius = preset.id == 'material_3' ? 32.0 : 22.0;
    return HoloDeckArtwork(
      trackKey: widget.track?.id ?? widget.track?.title ?? 'none',
      size: artSize,
      accentColor: coverColor,
      borderRadius: BorderRadius.circular(radius),
      child: PixelShiftArtwork(
        trackKey: widget.track?.id ?? widget.track?.title ?? 'none',
        size: artSize,
        borderRadius: BorderRadius.circular(radius),
        child: AnimatedArtworkWidget(
          track: widget.track,
          size: artSize,
          borderRadius: BorderRadius.circular(radius),
          staticChild: ArgonArtworkImage(
            url: widget.track?.coverUrl,
            width: artSize,
            height: artSize,
            targetResolution: 800,
            borderRadius: BorderRadius.circular(radius),
            showDepthShadow: true,
            depthShadowColor: coverColor,
          ),
        ),
      ),
    );
  }

  Widget _buildWideSplitStage(
    CinematicThemePreset preset,
    Color coverColor,
    Size size,
  ) {
    final artSize = (size.height * 0.44).clamp(220.0, 360.0);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 42, vertical: 12),
      child: Row(
        children: [
          // Left: Artwork / Spinning Record + Track Title
          Expanded(
            flex: 5,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (!preset.fullBleedCover)
                  _buildArtworkVisual(preset, coverColor, artSize)
                else
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.38),
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
                    ),
                    child: ArgonArtworkImage(
                      url: widget.track?.coverUrl,
                      width: (artSize * 0.68).clamp(160.0, 240.0),
                      height: (artSize * 0.68).clamp(160.0, 240.0),
                      targetResolution: 600,
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                const SizedBox(height: 22),
                Text(
                  widget.track?.title ?? 'Nothing Playing',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: preset.serifTitle ? 'Georgia' : null,
                    fontSize: 24,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.4,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  widget.track?.artistName ?? '',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w500,
                    color: Colors.white.withValues(alpha: 0.72),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 32),
          // Right: Live Synced Lyrics Stage
          Expanded(
            flex: 6,
            child: Container(
              decoration: preset.glassLyricsPane
                  ? BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.28),
                      borderRadius: BorderRadius.circular(26),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.14),
                      ),
                    )
                  : null,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(26),
                child: SyncedLyricsView(
                  controller: widget.controller,
                  isCompact: false,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCompactStage(
    CinematicThemePreset preset,
    Color coverColor,
    Size size,
    bool showLyrics,
  ) {
    final artSize = showLyrics
        ? (size.shortestSide * 0.36).clamp(130.0, 210.0)
        : (size.shortestSide * 0.62).clamp(230.0, 420.0);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 8),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (!showLyrics) const Spacer(),
          _buildArtworkVisual(preset, coverColor, artSize),
          const SizedBox(height: 16),
          Text(
            widget.track?.title ?? 'Nothing Playing',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: preset.serifTitle ? 'Georgia' : null,
              fontSize: showLyrics ? 19 : 22,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.3,
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            widget.track?.artistName ?? '',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w500,
              color: Colors.white.withValues(alpha: 0.7),
            ),
          ),
          if (showLyrics) ...[
            const SizedBox(height: 12),
            Expanded(
              child: Container(
                decoration: preset.glassLyricsPane
                    ? BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.26),
                        borderRadius: BorderRadius.circular(22),
                        border: Border.all(
                            color: Colors.white.withValues(alpha: 0.14)),
                      )
                    : null,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(22),
                  child: SyncedLyricsView(
                    controller: widget.controller,
                    isCompact: true,
                  ),
                ),
              ),
            ),
          ] else
            const Spacer(),
        ],
      ),
    );
  }

  Widget _buildBottomHud(CinematicThemePreset preset, Color coverColor) {
    return Container(
      margin: const EdgeInsets.fromLTRB(20, 6, 20, 14),
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.50),
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Slim live scrubber
          ValueListenableBuilder<int>(
            valueListenable: widget.controller.positionNotifier,
            builder: (context, posMs, _) {
              final durMs = widget.controller.durationMs;
              final frac = durMs > 0 ? (posMs / durMs).clamp(0.0, 1.0) : 0.0;
              return ClipRRect(
                borderRadius: BorderRadius.circular(3),
                child: LinearProgressIndicator(
                  value: frac,
                  minHeight: 3.5,
                  backgroundColor: Colors.white.withValues(alpha: 0.18),
                  valueColor: AlwaysStoppedAnimation<Color>(
                    Color.lerp(Colors.white, coverColor, 0.25) ?? Colors.white,
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                icon: Icon(
                  AppSettings().cinematicShowLyrics
                      ? Icons.lyrics_rounded
                      : Icons.lyrics_outlined,
                  color: AppSettings().cinematicShowLyrics
                      ? Colors.white
                      : Colors.white60,
                  size: 21,
                ),
                tooltip: 'Toggle Lyrics',
                onPressed: () => AppSettings()
                    .setCinematicShowLyrics(!AppSettings().cinematicShowLyrics),
              ),
              IconButton(
                icon: const Icon(Icons.skip_previous_rounded,
                    color: Colors.white, size: 30),
                onPressed: () {
                  widget.onRevealControls();
                  widget.controller.previous();
                },
              ),
              const SizedBox(width: 8),
              MorphingPlayPauseButton(
                isPlaying: widget.isPlaying,
                size: 48,
                iconSize: 24,
                onTap: () {
                  widget.onRevealControls();
                  widget.onTogglePlayPause();
                },
              ),
              const SizedBox(width: 8),
              IconButton(
                icon: const Icon(Icons.skip_next_rounded,
                    color: Colors.white, size: 30),
                onPressed: () {
                  widget.onRevealControls();
                  widget.controller.next();
                },
              ),
              if (widget.onShare != null)
                IconButton(
                  icon: const Icon(Icons.share_rounded,
                      color: Colors.white70, size: 20),
                  tooltip: 'Share Track',
                  onPressed: widget.onShare,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _CinematicThemeCard extends StatelessWidget {
  final CinematicThemePreset preset;
  final bool selected;
  final Color accent;
  final VoidCallback onTap;

  const _CinematicThemeCard({
    required this.preset,
    required this.selected,
    required this.accent,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return PressableScale(
      onPressed: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: preset.previewColors,
          ),
          border: Border.all(
            color: selected ? accent : Colors.white.withValues(alpha: 0.16),
            width: selected ? 2.2 : 1.0,
          ),
          boxShadow: selected
              ? [
                  BoxShadow(
                    color: accent.withValues(alpha: 0.35),
                    blurRadius: 14,
                  ),
                ]
              : null,
        ),
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Miniature layout preview (left art/vinyl + right lyric lines)
            Expanded(
              child: Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      shape: preset.spinningVinyl
                          ? BoxShape.circle
                          : BoxShape.rectangle,
                      borderRadius: preset.spinningVinyl
                          ? null
                          : BorderRadius.circular(preset.id == 'material_3' ? 10 : 6),
                      color: Colors.white.withValues(alpha: 0.22),
                      border: Border.all(
                          color: Colors.white.withValues(alpha: 0.35)),
                    ),
                    child: Icon(
                      preset.spinningVinyl
                          ? Icons.album_rounded
                          : (preset.fullBleedCover
                              ? Icons.photo_size_select_actual_rounded
                              : Icons.music_note_rounded),
                      size: 16,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          height: 5,
                          width: double.infinity,
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.9),
                            borderRadius: BorderRadius.circular(3),
                          ),
                        ),
                        const SizedBox(height: 5),
                        Container(
                          height: 4,
                          width: 68,
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.45),
                            borderRadius: BorderRadius.circular(3),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (selected)
                    Icon(Icons.check_circle_rounded, color: accent, size: 18),
                ],
              ),
            ),
            const SizedBox(height: 6),
            Text(
              preset.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 13,
                fontWeight: FontWeight.w800,
              ),
            ),
            Text(
              preset.subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.68),
                fontSize: 10,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
