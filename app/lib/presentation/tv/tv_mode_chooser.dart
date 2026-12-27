import 'package:flutter/material.dart';
import '../../core/settings/app_settings.dart';
import '../../core/theme/argon_theme.dart';
import '../../core/theme/argon_typography.dart';
import 'tv_focus_widgets.dart';

/// First-run (and Settings-accessible) TV interface mode chooser with live side-by-side
/// previews of Minimalist and Editorial Studio modes. Fully D-pad navigable.
class TvModeChooserOverlay extends StatefulWidget {
  final ArgonThemeData theme;
  final TvMetrics metrics;
  final ValueChanged<String> onSelected;
  final VoidCallback? onDismiss;

  const TvModeChooserOverlay({
    super.key,
    required this.theme,
    required this.metrics,
    required this.onSelected,
    this.onDismiss,
  });

  @override
  State<TvModeChooserOverlay> createState() => _TvModeChooserOverlayState();
}

class _TvModeChooserOverlayState extends State<TvModeChooserOverlay> {
  String _highlighted = AppSettings().tvInterfaceMode;

  @override
  Widget build(BuildContext context) {
    final t = widget.theme;
    final m = widget.metrics;

    return Material(
      color: t.background.withValues(alpha: 0.96),
      child: SafeArea(
        child: Padding(
          padding: m.stagePadding,
          child: FocusTraversalGroup(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.tv_rounded, color: t.accent, size: 34),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Choose Your ArgonMusic TV Experience',
                            style: TextStyle(
                              color: t.textPrimary,
                              fontSize: m.heroTitleSize * 0.85,
                              fontWeight: FontWeight.w900,
                              letterSpacing: -0.5,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Both modes include every feature. Flip anytime with the remote shortcut (F2 / Info) or Settings → Interface.',
                            style: TextStyle(
                              color: t.textSecondary,
                              fontSize: m.bodyFontSize * 0.8,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 28),
                Expanded(
                  child: Row(
                    children: [
                      Expanded(
                        child: _buildModeOption(
                          modeId: 'minimalist',
                          autofocus: _highlighted == 'minimalist',
                          title: 'Minimalist Focus',
                          tagline: 'Calm, spacious living-room clarity',
                          bullets: const [
                            'Auto-fading rail & generous whitespace',
                            'Edge-to-edge covers with pigment-washed lyrics',
                          ],
                          preview: _buildMinimalistLivePreview(t),
                        ),
                      ),
                      const SizedBox(width: 28),
                      Expanded(
                        child: _buildModeOption(
                          modeId: 'editorial_studio',
                          autofocus: _highlighted == 'editorial_studio',
                          title: 'Editorial Studio',
                          tagline: 'Bold magazine spreads & issue typography',
                          bullets: const [
                            'Cover Story spreads & numbered shelves',
                            'Nocturne & Editorial Paper palettes + pull-quote lyrics',
                          ],
                          preview: _buildEditorialLivePreview(t),
                        ),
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

  Widget _buildModeOption({
    required String modeId,
    required bool autofocus,
    required String title,
    required String tagline,
    required List<String> bullets,
    required Widget preview,
  }) {
    final t = widget.theme;
    final m = widget.metrics;
    final isHighlighted = _highlighted == modeId;

    return TvFocusableTile(
      key: Key('tv_mode_choice_$modeId'),
      autofocus: autofocus,
      selected: isHighlighted,
      tvStyle: modeId,
      accent: t.accent,
      backgroundColor: t.surfaceCard,
      borderRadius: BorderRadius.circular(22),
      semanticLabel: '$title: $tagline',
      onFocusChange: (f) {
        if (f && mounted) setState(() => _highlighted = modeId);
      },
      onPressed: () {
        AppSettings().setTvInterfaceMode(modeId, markChosen: true);
        widget.onSelected(modeId);
      },
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(flex: 5, child: preview),
            const SizedBox(height: 18),
            Text(
              title,
              style: TextStyle(
                fontFamily: modeId == 'editorial_studio'
                    ? ArgonTypography.displayFontFamily
                    : ArgonTypography.fontFamily,
                color: t.textPrimary,
                fontSize: m.shelfTitleSize,
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              tagline,
              style: TextStyle(
                color: t.accent,
                fontSize: m.bodyFontSize * 0.8,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 12),
            ...bullets.map(
              (b) => Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.check_rounded, size: 18, color: t.accent),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        b,
                        style: TextStyle(
                          color: t.textSecondary,
                          fontSize: m.captionFontSize,
                          height: 1.3,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerRight,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
                decoration: BoxDecoration(
                  color: isHighlighted ? t.accent : t.surfaceElevated,
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Text(
                  isHighlighted ? 'Press OK to Start' : 'Select',
                  style: TextStyle(
                    color: isHighlighted ? t.playButtonForeground : t.textPrimary,
                    fontWeight: FontWeight.w800,
                    fontSize: m.captionFontSize,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMinimalistLivePreview(ArgonThemeData t) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            const Color(0xFF0A0C14),
            Color.lerp(const Color(0xFF0A0C14), t.accent, 0.22)!,
          ],
        ),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(width: 28, height: 6, decoration: BoxDecoration(color: t.accent, borderRadius: BorderRadius.circular(3))),
              const SizedBox(width: 10),
              Container(width: 22, height: 6, decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(3))),
              const SizedBox(width: 10),
              Container(width: 22, height: 6, decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(3))),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            'Midnight Horizon',
            style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 2),
          Text(
            'Focused album · Quiet header',
            style: TextStyle(color: Colors.white60, fontSize: 11),
          ),
          const Spacer(),
          Row(
            children: [
              Expanded(
                flex: 3,
                child: Container(
                  height: 62,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    gradient: LinearGradient(colors: [t.accent, t.accent.withValues(alpha: 0.45)]),
                    border: Border.all(color: Colors.white, width: 1.5),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: Container(
                  height: 54,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(10),
                    color: Colors.white.withValues(alpha: 0.12),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: Container(
                  height: 54,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(10),
                    color: Colors.white.withValues(alpha: 0.08),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildEditorialLivePreview(ArgonThemeData t) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF14110F), Color(0xFF231B16)],
        ),
        border: Border.all(color: const Color(0xFFD4A853).withValues(alpha: 0.45)),
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'COVER STORY · NO. 01',
                style: TextStyle(
                  color: Color(0xFFD4A853),
                  fontSize: 10,
                  letterSpacing: 2.0,
                  fontWeight: FontWeight.w800,
                ),
              ),
              Container(width: 36, height: 1, color: const Color(0xFFD4A853)),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'The Nocturne Sessions',
            style: TextStyle(
              fontFamily: ArgonTypography.displayFontFamily,
              color: const Color(0xFFF5EFE6),
              fontSize: 20,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '"Pull-quote lyrics & asymmetric gallery spreads"',
            style: TextStyle(
              fontFamily: ArgonTypography.displayFontFamily,
              fontStyle: FontStyle.italic,
              color: const Color(0xFFF5EFE6).withValues(alpha: 0.72),
              fontSize: 11,
            ),
          ),
          const Spacer(),
          Row(
            children: [
              Container(
                width: 54,
                height: 54,
                decoration: BoxDecoration(
                  color: const Color(0xFFD4A853).withValues(alpha: 0.25),
                  border: Border.all(color: const Color(0xFFD4A853), width: 1.5),
                ),
                alignment: Alignment.center,
                child: const Text('01', style: TextStyle(color: Color(0xFFF5EFE6), fontWeight: FontWeight.w900)),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(height: 7, width: 110, color: const Color(0xFFF5EFE6).withValues(alpha: 0.65)),
                    const SizedBox(height: 6),
                    Container(height: 5, width: 75, color: const Color(0xFFD4A853).withValues(alpha: 0.55)),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
