import 'package:flutter/material.dart';
import '../../../core/theme/argon_theme.dart';
import '../../../core/theme/argon_typography.dart';
import '../../../core/widgets/argon_artwork.dart';
import '../../../core/widgets/argon_motion_widgets.dart';

/// Editorial duotone cover-art genre/mood card modeled after modern streaming
/// genre browse grids: color-washed photography or editorial cover backdrop,
/// subtle atmospheric typography watermark, bottom-left bold white label, and
/// tactile hover/press micro-animation.
class DuotoneGenreCoverCard extends StatefulWidget {
  final String title;
  final String? thumbnailUrl;
  final String? category;
  final VoidCallback onTap;

  const DuotoneGenreCoverCard({
    super.key,
    required this.title,
    this.thumbnailUrl,
    this.category,
    required this.onTap,
  });

  /// Returns curated (topColor, bottomColor, editorialTagline, icon) for any mood or genre.
  static ({
    Color primary,
    Color deep,
    String editorialLabel,
    IconData icon,
  }) styleForGenre(String title) {
    final key = title.trim().toLowerCase();
    if (key.contains('chill') || key.contains('relax')) {
      return (
        primary: const Color(0xFF475B78),
        deep: const Color(0xFF151E2E),
        editorialLabel: 'Hits Cafe',
        icon: Icons.headphones_rounded,
      );
    }
    if (key.contains('commute') || key.contains('drive') || key.contains('road')) {
      return (
        primary: const Color(0xFFC28E14),
        deep: const Color(0xFF3A2703),
        editorialLabel: 'Night Drive',
        icon: Icons.directions_car_rounded,
      );
    }
    if (key.contains('energ') || key.contains('hype')) {
      return (
        primary: const Color(0xFFB39B3B),
        deep: const Color(0xFF332D0F),
        editorialLabel: 'Jump Up',
        icon: Icons.bolt_rounded,
      );
    }
    if (key.contains('feel good') || key.contains('happy') || key.contains('sunshine')) {
      return (
        primary: const Color(0xFF2E8B57),
        deep: const Color(0xFF0D2E1B),
        editorialLabel: 'Sunshine Indie',
        icon: Icons.wb_sunny_rounded,
      );
    }
    if (key.contains('focus') || key.contains('study') || key.contains('lo-fi') || key.contains('lofi')) {
      return (
        primary: const Color(0xFFA83E26),
        deep: const Color(0xFF361009),
        editorialLabel: 'Lofi Loft',
        icon: Icons.auto_stories_rounded,
      );
    }
    if (key.contains('gam')) {
      return (
        primary: const Color(0xFF16A34A),
        deep: const Color(0xFF052E16),
        editorialLabel: 'GAMING HITS',
        icon: Icons.sports_esports_rounded,
      );
    }
    if (key.contains('party') || key.contains('dance') || key.contains('edm') || key.contains('club')) {
      return (
        primary: const Color(0xFF7C3AED),
        deep: const Color(0xFF230B4D),
        editorialLabel: 'After Dark',
        icon: Icons.nightlife_rounded,
      );
    }
    if (key.contains('romanc') || key.contains('love')) {
      return (
        primary: const Color(0xFFB91C1C),
        deep: const Color(0xFF3B0606),
        editorialLabel: 'Velvet Hearts',
        icon: Icons.favorite_rounded,
      );
    }
    if (key.contains('sad') || key.contains('melanch') || key.contains('heartbreak')) {
      return (
        primary: const Color(0xFF0F766E),
        deep: const Color(0xFF062927),
        editorialLabel: 'Burn the Photos',
        icon: Icons.water_drop_rounded,
      );
    }
    if (key.contains('sleep') || key.contains('ambient') || key.contains('classical')) {
      return (
        primary: const Color(0xFF5B21B6),
        deep: const Color(0xFF190A38),
        editorialLabel: 'Classical Sleep',
        icon: Icons.bedtime_rounded,
      );
    }
    if (key.contains('work') || key.contains('gym') || key.contains('fitness')) {
      return (
        primary: const Color(0xFFEA580C),
        deep: const Color(0xFF431407),
        editorialLabel: 'Beast Mode',
        icon: Icons.fitness_center_rounded,
      );
    }
    if (key.contains('hip') || key.contains('rap') || key.contains('trap')) {
      return (
        primary: const Color(0xFFD97706),
        deep: const Color(0xFF422006),
        editorialLabel: '808 Culture',
        icon: Icons.mic_external_on_rounded,
      );
    }
    if (key.contains('pop') || key.contains('k-pop')) {
      return (
        primary: const Color(0xFFDB2777),
        deep: const Color(0xFF4A0826),
        editorialLabel: 'Pop Pulse',
        icon: Icons.star_rounded,
      );
    }
    if (key.contains('rock') || key.contains('metal') || key.contains('punk')) {
      return (
        primary: const Color(0xFF991B1B),
        deep: const Color(0xFF280707),
        editorialLabel: 'Amped Up',
        icon: Icons.electric_bolt_rounded,
      );
    }
    if (key.contains('indie') || key.contains('alt')) {
      return (
        primary: const Color(0xFF0284C7),
        deep: const Color(0xFF082F49),
        editorialLabel: 'Indie Tape',
        icon: Icons.album_rounded,
      );
    }
    if (key.contains('r&b') || key.contains('soul') || key.contains('jazz')) {
      return (
        primary: const Color(0xFF9333EA),
        deep: const Color(0xFF2E1065),
        editorialLabel: 'Midnight Soul',
        icon: Icons.piano_rounded,
      );
    }
    if (key.contains('bollywood') || key.contains('hindi') || key.contains('indian')) {
      return (
        primary: const Color(0xFFE11D48),
        deep: const Color(0xFF4C0519),
        editorialLabel: 'Desi Gold',
        icon: Icons.music_note_rounded,
      );
    }
    if (key.contains('punjabi')) {
      return (
        primary: const Color(0xFFCA8A04),
        deep: const Color(0xFF3F2802),
        editorialLabel: 'Punjabi Fire',
        icon: Icons.local_fire_department_rounded,
      );
    }

    const fallbackPalettes = [
      (Color(0xFF3B82F6), Color(0xFF172554)),
      (Color(0xFF0D9488), Color(0xFF042F2E)),
      (Color(0xFF8B5CF6), Color(0xFF2E1065)),
      (Color(0xFFD97706), Color(0xFF451A03)),
      (Color(0xFFE11D48), Color(0xFF4C0519)),
      (Color(0xFF16A34A), Color(0xFF052E16)),
      (Color(0xFF6366F1), Color(0xFF1E1B4B)),
      (Color(0xFF0284C7), Color(0xFF0C4A6E)),
    ];
    final p = fallbackPalettes[title.hashCode.abs() % fallbackPalettes.length];
    return (
      primary: p.$1,
      deep: p.$2,
      editorialLabel: title,
      icon: Icons.graphic_eq_rounded,
    );
  }

  @override
  State<DuotoneGenreCoverCard> createState() => _DuotoneGenreCoverCardState();
}

class _DuotoneGenreCoverCardState extends State<DuotoneGenreCoverCard> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = ArgonTheme.of(context);
    final style = DuotoneGenreCoverCard.styleForGenre(widget.title);
    final hasThumb =
        widget.thumbnailUrl != null && widget.thumbnailUrl!.trim().isNotEmpty;

    return MouseRegion(
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      child: PressableScale(
        onPressed: widget.onTap,
        scaleDown: 0.96,
        child: AnimatedContainer(
          key: Key('duotone_genre_card_${widget.title}'),
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          transform: Matrix4.translationValues(0, _isHovered ? -3.0 : 0.0, 0),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: _isHovered
                  ? theme.accent.withValues(alpha: 0.78)
                  : Colors.white.withValues(alpha: 0.14),
              width: _isHovered ? 1.4 : 0.9,
            ),
            boxShadow: [
              BoxShadow(
                color: _isHovered
                    ? style.primary.withValues(alpha: 0.36)
                    : Colors.black.withValues(alpha: 0.28),
                blurRadius: _isHovered ? 18 : 10,
                offset: const Offset(0, 5),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(15),
            child: Stack(
              fit: StackFit.expand,
              children: [
                // 1. Base Duotone Mood Gradient
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [style.primary, style.deep],
                    ),
                  ),
                ),

                // 2. Real Cover Photography with Duotone Color Wash (if thumbnail exists)
                if (hasThumb)
                  ColorFiltered(
                    colorFilter: ColorFilter.mode(
                      style.primary.withValues(alpha: 0.52),
                      BlendMode.color,
                    ),
                    child: Opacity(
                      opacity: 0.88,
                      child: ArgonArtworkImage(
                        url: widget.thumbnailUrl,
                        fit: BoxFit.cover,
                        targetResolution: 480,
                        borderRadius: BorderRadius.zero,
                        showDepthShadow: false,
                        showGlassBorder: false,
                      ),
                    ),
                  )
                else ...[
                  // Editorial soft spotlight + stylized concentric rings for static catalog genres
                  Positioned(
                    right: -24,
                    top: -24,
                    child: Container(
                      width: 112,
                      height: 112,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: RadialGradient(
                          colors: [
                            Colors.white.withValues(alpha: 0.26),
                            Colors.transparent,
                          ],
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    right: 10,
                    top: 10,
                    child: Icon(
                      style.icon,
                      size: 56,
                      color: Colors.white.withValues(alpha: 0.16),
                    ),
                  ),
                  // Editorial magazine-cover background title (matching Screenshot 2)
                  Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Text(
                        style.editorialLabel,
                        maxLines: 2,
                        textAlign: TextAlign.center,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: ArgonTypography.fontFamily,
                          fontSize: 20,
                          height: 1.05,
                          fontWeight: FontWeight.w900,
                          letterSpacing: -0.6,
                          color: Colors.white.withValues(alpha: 0.28),
                        ),
                      ),
                    ),
                  ),
                ],

                // 3. Soft Duotone Multiply Overlay + Bottom Vignette for Crisp White Title
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        style.primary.withValues(alpha: hasThumb ? 0.16 : 0.05),
                        Colors.black.withValues(alpha: hasThumb ? 0.26 : 0.14),
                        Colors.black.withValues(alpha: 0.72),
                      ],
                      stops: const [0.0, 0.52, 1.0],
                    ),
                  ),
                ),

                // 4. Bottom-Left Bold Crisp Label (Clean Screenshot 2 Layout)
                Positioned(
                  left: 14,
                  right: 12,
                  bottom: 11,
                  child: Text(
                    widget.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontFamily: ArgonTypography.fontFamily,
                      fontSize: 16,
                      height: 1.15,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                      letterSpacing: -0.3,
                      shadows: [
                        Shadow(
                          color: Color(0xB3000000),
                          blurRadius: 8,
                          offset: Offset(0, 1.5),
                        ),
                      ],
                    ),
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
