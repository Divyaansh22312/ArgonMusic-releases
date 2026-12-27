import 'package:flutter/material.dart';
import '../../core/l10n/app_localizations.dart';
import '../../core/settings/app_settings.dart';
import '../../core/theme/argon_motion.dart';
import '../../core/theme/argon_theme.dart';
import '../../core/theme/argon_typography.dart';
import '../../core/widgets/argon_motion_widgets.dart';
import '../../core/widgets/glass_container.dart';
import 'sidebar.dart';

/// Floating Glass Mobile Navigation Pill with Morphing Fluid Capsule
/// Follows PATCH_FIXES.md Part 7:
/// - Restricted live BackdropFilter on floating nav pill
/// - Ice-white glass capsule that smoothly morphs and slides between tabs
/// - Zero overflow at 390x844 mobile resolution
class MobileBottomNav extends StatelessWidget {
  final ShellNavPage currentPage;
  final ValueChanged<ShellNavPage> onPageSelected;

  const MobileBottomNav({
    super.key,
    required this.currentPage,
    required this.onPageSelected,
  });

  static const List<ShellNavPage> _pages = [
    ShellNavPage.home,
    ShellNavPage.explore,
    ShellNavPage.library,
    ShellNavPage.search,
    ShellNavPage.settings,
  ];

  @override
  Widget build(BuildContext context) {
    final settings = AppSettings();
    final theme = ArgonTheme.of(context);
    final selectedIndex = _pages.indexOf(currentPage).clamp(0, _pages.length - 1);

    return GlassContainer(
      // Zero live BackdropFilter during scrolling: eliminates full-viewport framebuffer
      // readback + 2-pass Gaussian blur on every scroll frame at 60/120/165Hz.
      useBackdropFilter: false,
      blurSigma: 0.0,
      // Minimal horizontal margins for 5 tabs on narrow phones.
      margin: const EdgeInsets.fromLTRB(4, 0, 4, 12),
      padding: const EdgeInsets.symmetric(horizontal: 1, vertical: 3),
      borderRadius: BorderRadius.circular(32),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final totalWidth = constraints.maxWidth;
          final tabWidth = totalWidth / _pages.length;

          return SizedBox(
            height: 48,
            child: Stack(
              children: [
                // 1. Morphing Liquid Glass Active Capsule
                AnimatedPositioned(
                  duration: ArgonMotion.getDuration(const Duration(milliseconds: 240), settings.reduceMotion),
                  curve: ArgonMotion.outExpo,
                  left: selectedIndex * tabWidth + 2,
                  top: 2,
                  width: tabWidth - 4,
                  height: 44,
                  child: Container(
                    decoration: BoxDecoration(
                      color: settings.appleFluidUiMode
                          ? const Color(0xFFFA2D48).withValues(alpha: theme.isLight ? 0.18 : 0.26)
                          : (settings.isMinimalistHairline
                              ? theme.textPrimary.withValues(alpha: theme.isLight ? 0.07 : 0.09)
                              : theme.navSelectedBackground),
                      borderRadius: BorderRadius.circular(22),
                      border: Border.all(
                        color: settings.appleFluidUiMode
                            ? const Color(0xFFFA2D48).withValues(alpha: 0.62)
                            : (settings.isMinimalistHairline
                                ? theme.textPrimary.withValues(alpha: 0.14)
                                : theme.navSelectedBorder),
                        width: settings.appleFluidUiMode ? 1.2 : (settings.isMinimalistHairline ? 0.8 : 1.0),
                      ),
                      boxShadow: settings.isMinimalistHairline
                          ? null
                          : [
                              BoxShadow(
                                color: settings.appleFluidUiMode
                                    ? const Color(0xFFFA2D48).withValues(alpha: 0.28)
                                    : theme.glassShadowColor,
                                blurRadius: settings.appleFluidUiMode ? 14 : 8,
                                offset: const Offset(0, 1),
                              ),
                            ],
                    ),
                  ),
                ),

                // 2. Interactive Navigation Items (reactively localized via AppL10n!)
                Row(
                  children: [
                    _buildNavItem(
                      icon: Icons.home_rounded,
                      label: AppL10n.t('home'),
                      page: ShellNavPage.home,
                      theme: theme,
                    ),
                    _buildNavItem(
                      icon: Icons.explore_rounded,
                      label: AppL10n.t('explore'),
                      page: ShellNavPage.explore,
                      theme: theme,
                    ),
                    _buildNavItem(
                      icon: Icons.library_music_rounded,
                      label: AppL10n.t('library'),
                      page: ShellNavPage.library,
                      theme: theme,
                    ),
                    _buildNavItem(
                      icon: Icons.search_rounded,
                      label: AppL10n.t('search'),
                      page: ShellNavPage.search,
                      theme: theme,
                    ),
                    _buildNavItem(
                      icon: Icons.settings_rounded,
                      label: AppL10n.t('settings'),
                      page: ShellNavPage.settings,
                      theme: theme,
                    ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildNavItem({
    required IconData icon,
    required String label,
    required ShellNavPage page,
    required ArgonThemeData theme,
  }) {
    final isSelected = currentPage == page;
    final isFestive = theme.themeId == 'argon_festive';
    final isRoyalAurum = theme.themeId == 'royal_aurum';

    return Expanded(
      child: PressableScale(
        onPressed: () => onPageSelected(page),
        scaleDown: 0.94,
        child: SizedBox(
          height: 48,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedScale(
                scale: isSelected ? 1.08 : 1.0,
                duration: const Duration(milliseconds: 200),
                curve: Curves.easeOutCubic,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Icon(
                      icon,
                      size: 16,
                      color: isSelected
                          ? (AppSettings().appleFluidUiMode
                              ? const Color(0xFFFA2D48)
                              : theme.navSelectedIcon)
                          : theme.textSecondary,
                    ),
                    if (isSelected && isFestive)
                      const Positioned(
                        right: -6,
                        top: -4,
                        child: Icon(
                          Icons.ac_unit_rounded,
                          size: 9,
                          color: Colors.white,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 1),
              AnimatedDefaultTextStyle(
                duration: const Duration(milliseconds: 200),
                curve: Curves.easeOutCubic,
                style: TextStyle(
                  fontFamily: ArgonTypography.fontFamily,
                  fontSize: 9.5,
                  fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                  color: isSelected ? theme.navSelectedText : theme.textSecondary,
                ),
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  softWrap: false,
                ),
              ),
              if (isSelected && isRoyalAurum)
                Container(
                  margin: const EdgeInsets.only(top: 2),
                  width: 18,
                  height: 2,
                  decoration: BoxDecoration(
                    color: theme.accent,
                    borderRadius: BorderRadius.circular(1),
                    boxShadow: [
                      BoxShadow(
                        color: theme.accent.withValues(alpha: 0.7),
                        blurRadius: 6,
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
}
