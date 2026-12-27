import 'package:flutter/material.dart';
import '../settings/app_settings.dart';
import 'argon_colors.dart';
import 'argon_custom_theme.dart';
import 'argon_typography.dart';
import 'dynamic_theme_service.dart';

/// Semantic Theme Model for ArgonMusic
/// Supports:
/// 1. Dark Theme with Ice-White accent
/// 2. Dark Theme with Gold accent
/// 3. Light Theme with Warm Ivory & Gold identity
class ArgonThemeData {
  final String themeId;
  final String patternId;
  final bool isLight;
  final bool isGoldAccent;

  // Background & Surfaces
  final Color background;
  final Color backgroundSecondary;
  final Color surfaceCard;
  final Color surfaceElevated;
  final Color surfaceSolid;

  // Typography (WCAG AA Compliant)
  final Color textPrimary;
  final Color textSecondary;
  final Color textMuted;

  // Accents & Gradients
  final Color accent;
  final Color secondaryAccent;
  final LinearGradient accentGradient;
  final Color borderLight;
  final Color borderSubtle;
  final Color specularHighlight;
  final Color dividerColor;
  final Color warning;
  final Color mintGreen;
  final Color albumGlowColor;
  final Color notificationColor;

  // Liquid Glass Tokens
  final Color glassBaseFill;
  final Color glassShadowColor;

  // Interactive Elements
  final Color playButtonForeground;
  final Gradient playButtonBackground;
  final Color sliderActiveTrack;
  final Color sliderInactiveTrack;
  final Color sliderThumb;
  final Color navSelectedBackground;
  final Color navSelectedBorder;
  final Color navSelectedIcon;
  final Color navSelectedText;
  final Color badgeBackground;
  final Color badgeBorder;
  final Color badgeText;
  final Color switchActiveColor;
  final Color logoBackground;
  final Color logoForeground;

  // Typography getters
  TextStyle get heroTitle => ArgonTypography.heroTitle.copyWith(color: textPrimary);
  TextStyle get sectionTitle => ArgonTypography.sectionTitle.copyWith(color: textPrimary);
  TextStyle get cardTitle => ArgonTypography.cardTitle.copyWith(color: textPrimary);
  TextStyle get trackTitle => ArgonTypography.trackTitle.copyWith(color: textPrimary);
  TextStyle get trackArtist => ArgonTypography.trackArtist.copyWith(color: textSecondary);
  TextStyle get body => ArgonTypography.body.copyWith(color: textSecondary);
  TextStyle get caption => ArgonTypography.caption.copyWith(color: textMuted);

  const ArgonThemeData({
    this.themeId = 'dark_ice',
    this.patternId = 'none',
    required this.isLight,
    required this.isGoldAccent,
    required this.background,
    required this.backgroundSecondary,
    required this.surfaceCard,
    required this.surfaceElevated,
    required this.surfaceSolid,
    required this.textPrimary,
    required this.textSecondary,
    required this.textMuted,
    required this.accent,
    this.secondaryAccent = ArgonColors.coolGray,
    required this.accentGradient,
    required this.borderLight,
    required this.borderSubtle,
    required this.specularHighlight,
    required this.dividerColor,
    required this.warning,
    required this.mintGreen,
    this.albumGlowColor = ArgonColors.accentIce,
    this.notificationColor = ArgonColors.surfaceCard,
    required this.glassBaseFill,
    required this.glassShadowColor,
    required this.playButtonForeground,
    required this.playButtonBackground,
    required this.sliderActiveTrack,
    required this.sliderInactiveTrack,
    required this.sliderThumb,
    required this.navSelectedBackground,
    required this.navSelectedBorder,
    required this.navSelectedIcon,
    required this.navSelectedText,
    required this.badgeBackground,
    required this.badgeBorder,
    required this.badgeText,
    required this.switchActiveColor,
    required this.logoBackground,
    required this.logoForeground,
  });

  /// Effective backdrop pattern for procedural painters and shaders.
  /// Guaranteed high-contrast foreground color (text/icons/checkmarks) placed directly
  /// on top of solid [accent] fills (selected chips, pills, badges, primary buttons).
  Color get onAccent =>
      accent.computeLuminance() > 0.36 ? const Color(0xFF140A0D) : Colors.white;

  ArgonThemePattern get resolvedPattern {
    if (patternId != 'none' && patternId.isNotEmpty) {
      return ArgonThemePattern.fromString(patternId);
    }
    switch (themeId) {
      case 'aurora_dark':
      case 'aurora_light':
        return ArgonThemePattern.aurora;
      case 'argon_festive':
        return ArgonThemePattern.snow;
      case 'ember_dark':
      case 'ember_light':
        return ArgonThemePattern.ember;
      case 'lagoon_dark':
      case 'lagoon_light':
        return ArgonThemePattern.lagoon;
      case 'arctic_moss_dark':
      case 'arctic_moss_light':
        return ArgonThemePattern.arcticMoss;
      case 'nebula_dark':
        return ArgonThemePattern.nebula;
      case 'riso_light':
      case 'riso_night':
        return ArgonThemePattern.riso;
      case 'seigaiha_light':
      case 'seigaiha_dark':
        return ArgonThemePattern.seigaiha;
      case 'chesterfield_dark':
        return ArgonThemePattern.chesterfield;
      default:
        return ArgonThemePattern.none;
    }
  }

  /// Helper to generate a consistent multi-stop gradient for custom accents
  static LinearGradient _buildCustomGradient(Color c) {
    final hsl = HSLColor.fromColor(c);
    final lighter = hsl.withLightness((hsl.lightness + 0.15).clamp(0.0, 1.0)).toColor();
    final deeper = hsl.withLightness((hsl.lightness - 0.15).clamp(0.0, 1.0)).toColor();
    return LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [lighter, c, deeper],
    );
  }

  /// Factory for Dark Theme (with White, Gold, or Custom accent)
  factory ArgonThemeData.dark({bool isGold = false, Color? customAccent}) {
    final baseAccent = isGold ? ArgonColors.gold : ArgonColors.accentIce;
    final accentColor = customAccent ?? baseAccent;
    final accentGrad = customAccent != null
        ? _buildCustomGradient(customAccent)
        : (isGold ? ArgonColors.goldGradient : ArgonColors.accentGradient);

    return ArgonThemeContrastChecker.enforceWcagAa(ArgonThemeData(
      themeId: isGold ? 'dark_gold' : 'dark_ice',
      isLight: false,
      isGoldAccent: isGold,
      background: ArgonColors.background,
      backgroundSecondary: const Color(0xFF09090C),
      surfaceCard: ArgonColors.surfaceCard,
      surfaceElevated: ArgonColors.surfaceElevated,
      surfaceSolid: ArgonColors.surfaceSolid,
      textPrimary: ArgonColors.textPrimary,
      textSecondary: ArgonColors.textSecondary,
      textMuted: ArgonColors.textMuted,
      accent: accentColor,
      secondaryAccent: isGold ? ArgonColors.goldLight : ArgonColors.coolGray,
      accentGradient: accentGrad,
      borderLight: customAccent != null ? customAccent.withValues(alpha: 0.25) : ArgonColors.borderLight,
      borderSubtle: customAccent != null ? customAccent.withValues(alpha: 0.12) : ArgonColors.borderSubtle,
      specularHighlight: ArgonColors.specularHighlight,
      dividerColor: ArgonColors.borderSubtle,
      warning: ArgonColors.warning,
      mintGreen: ArgonColors.mintGreen,
      albumGlowColor: accentColor,
      notificationColor: ArgonColors.surfaceCard,
      glassBaseFill: const Color(0xE2121216),
      glassShadowColor: Colors.black.withValues(alpha: 0.42),
      playButtonForeground: Colors.black,
      playButtonBackground: accentGrad,
      sliderActiveTrack: customAccent ?? (isGold ? ArgonColors.gold : ArgonColors.argonCyan),
      sliderInactiveTrack: Colors.white12,
      sliderThumb: customAccent ?? (isGold ? ArgonColors.goldLight : Colors.white),
      navSelectedBackground: accentColor.withValues(alpha: 0.15),
      navSelectedBorder: accentColor.withValues(alpha: 0.40),
      navSelectedIcon: accentColor,
      navSelectedText: accentColor,
      badgeBackground: accentColor.withValues(alpha: 0.18),
      badgeBorder: accentColor.withValues(alpha: 0.45),
      badgeText: accentColor,
      switchActiveColor: accentColor,
      logoBackground: accentColor,
      logoForeground: Colors.black,
    ));
  }

  /// Factory for Dark Theme (Black & Purple)
  factory ArgonThemeData.blackAndPurple({Color? customAccent}) {
    final accentColor = customAccent ?? ArgonColors.purpleAccent;
    final accentGrad = customAccent != null
        ? _buildCustomGradient(customAccent)
        : ArgonColors.purpleGradient;

    return ArgonThemeContrastChecker.enforceWcagAa(ArgonThemeData(
      themeId: 'black_purple',
      isLight: false,
      isGoldAccent: false,
      background: ArgonColors.purpleDarkBackground,
      backgroundSecondary: ArgonColors.purpleDarkBackgroundSecondary,
      surfaceCard: ArgonColors.purpleDarkSurfaceCard,
      surfaceElevated: ArgonColors.purpleDarkSurfaceElevated,
      surfaceSolid: ArgonColors.purpleDarkSurfaceSolid,
      textPrimary: ArgonColors.purpleDarkTextPrimary,
      textSecondary: ArgonColors.purpleDarkTextSecondary,
      textMuted: ArgonColors.purpleDarkTextMuted,
      accent: accentColor,
      secondaryAccent: ArgonColors.purpleLight,
      accentGradient: accentGrad,
      borderLight: customAccent != null ? customAccent.withValues(alpha: 0.25) : ArgonColors.purpleBorderLight,
      borderSubtle: customAccent != null ? customAccent.withValues(alpha: 0.12) : ArgonColors.purpleBorderSubtle,
      specularHighlight: ArgonColors.purpleSpecularHighlight,
      dividerColor: ArgonColors.purpleBorderSubtle,
      warning: ArgonColors.warning,
      mintGreen: ArgonColors.mintGreen,
      albumGlowColor: accentColor,
      notificationColor: ArgonColors.purpleDarkSurfaceCard,
      glassBaseFill: const Color(0xE8120C1C),
      glassShadowColor: Colors.black.withValues(alpha: 0.55),
      playButtonForeground: Colors.white,
      playButtonBackground: accentGrad,
      sliderActiveTrack: customAccent ?? ArgonColors.purpleAccent,
      sliderInactiveTrack: const Color(0x288B5CF6),
      sliderThumb: customAccent ?? ArgonColors.purpleLight,
      navSelectedBackground: accentColor.withValues(alpha: 0.18),
      navSelectedBorder: accentColor.withValues(alpha: 0.45),
      navSelectedIcon: customAccent ?? ArgonColors.purpleLight,
      navSelectedText: customAccent ?? ArgonColors.purpleLight,
      badgeBackground: accentColor.withValues(alpha: 0.22),
      badgeBorder: accentColor.withValues(alpha: 0.45),
      badgeText: customAccent ?? ArgonColors.purpleLight,
      switchActiveColor: accentColor,
      logoBackground: accentColor,
      logoForeground: Colors.white,
    ));
  }

  /// Factory for Dark Theme: Argon Festive (#160709 background, #E5394F crimson accent, Snow White)
  factory ArgonThemeData.argonFestive({Color? customAccent}) {
    final accentColor = customAccent ?? ArgonColors.festiveAccent;
    final accentGrad = customAccent != null
        ? _buildCustomGradient(customAccent)
        : ArgonColors.festiveGradient;

    return ArgonThemeContrastChecker.enforceWcagAa(ArgonThemeData(
      themeId: 'argon_festive',
      isLight: false,
      isGoldAccent: false,
      background: ArgonColors.festiveBackground,
      backgroundSecondary: ArgonColors.festiveBackgroundSecondary,
      surfaceCard: ArgonColors.festiveSurfaceCard,
      surfaceElevated: ArgonColors.festiveSurfaceElevated,
      surfaceSolid: ArgonColors.festiveSurfaceSolid,
      textPrimary: ArgonColors.festiveTextPrimary,
      textSecondary: ArgonColors.festiveTextSecondary,
      textMuted: ArgonColors.festiveTextMuted,
      accent: accentColor,
      secondaryAccent: ArgonColors.festiveSecondaryAccent,
      accentGradient: accentGrad,
      borderLight: customAccent != null
          ? customAccent.withValues(alpha: 0.42)
          : ArgonColors.festiveBorderLight,
      borderSubtle: customAccent != null
          ? customAccent.withValues(alpha: 0.22)
          : ArgonColors.festiveBorderSubtle,
      specularHighlight: ArgonColors.festiveSpecularHighlight,
      dividerColor: const Color(0x2EE5394F),
      warning: ArgonColors.warning,
      mintGreen: ArgonColors.festiveSnowWhite,
      albumGlowColor: accentColor,
      notificationColor: ArgonColors.festiveSurfaceCard,
      glassBaseFill: ArgonColors.festiveGlass,
      glassShadowColor: const Color(0x55E5394F),
      playButtonForeground: ArgonColors.festiveSnowWhite,
      playButtonBackground: accentGrad,
      sliderActiveTrack: accentColor,
      sliderInactiveTrack: const Color(0x38FF7180),
      sliderThumb: ArgonColors.festiveSnowWhite,
      navSelectedBackground: accentColor.withValues(alpha: 0.18),
      navSelectedBorder: ArgonColors.festiveSnowWhite.withValues(alpha: 0.36),
      navSelectedIcon: ArgonColors.festiveSnowWhite,
      navSelectedText: ArgonColors.festiveTextPrimary,
      badgeBackground: accentColor.withValues(alpha: 0.20),
      badgeBorder: ArgonColors.festiveSecondaryAccent.withValues(alpha: 0.48),
      badgeText: ArgonColors.festiveSnowWhite,
      switchActiveColor: accentColor,
      logoBackground: accentColor,
      logoForeground: ArgonColors.festiveSnowWhite,
    ));
  }

  /// Factory for Dark Theme: Royal Aurum (Deep Wine Burgundy background, Champagne Gold accent)
  factory ArgonThemeData.royalAurum({Color? customAccent}) {
    final accentColor = customAccent ?? ArgonColors.royalAurumAccent;
    final accentGrad = customAccent != null
        ? _buildCustomGradient(customAccent)
        : ArgonColors.royalAurumGradient;

    return ArgonThemeContrastChecker.enforceWcagAa(ArgonThemeData(
      themeId: 'royal_aurum',
      isLight: false,
      isGoldAccent: true,
      background: ArgonColors.royalAurumBackground,
      backgroundSecondary: ArgonColors.royalAurumBackgroundSecondary,
      surfaceCard: ArgonColors.royalAurumSurfaceCard,
      surfaceElevated: ArgonColors.royalAurumSurfaceElevated,
      surfaceSolid: ArgonColors.royalAurumSurfaceSolid,
      textPrimary: ArgonColors.royalAurumTextPrimary,
      textSecondary: ArgonColors.royalAurumTextSecondary,
      textMuted: ArgonColors.royalAurumTextMuted,
      accent: accentColor,
      secondaryAccent: ArgonColors.royalAurumChampagneLight,
      accentGradient: accentGrad,
      borderLight: customAccent != null
          ? customAccent.withValues(alpha: 0.36)
          : ArgonColors.royalAurumBorderLight,
      borderSubtle: customAccent != null
          ? customAccent.withValues(alpha: 0.18)
          : ArgonColors.royalAurumBorderSubtle,
      specularHighlight: ArgonColors.royalAurumSpecularHighlight,
      dividerColor: const Color(0x2AE6C16E),
      warning: ArgonColors.warning,
      mintGreen: ArgonColors.royalAurumChampagneLight,
      albumGlowColor: ArgonColors.royalAurumRubyGlow,
      notificationColor: ArgonColors.royalAurumSurfaceCard,
      glassBaseFill: ArgonColors.royalAurumGlass,
      glassShadowColor: const Color(0x660B0205),
      playButtonForeground: const Color(0xFF1A060B),
      playButtonBackground: accentGrad,
      sliderActiveTrack: accentColor,
      sliderInactiveTrack: const Color(0x38E6C16E),
      sliderThumb: ArgonColors.royalAurumChampagneLight,
      navSelectedBackground: accentColor.withValues(alpha: 0.16),
      navSelectedBorder: accentColor.withValues(alpha: 0.46),
      navSelectedIcon: ArgonColors.royalAurumChampagneLight,
      navSelectedText: ArgonColors.royalAurumTextPrimary,
      badgeBackground: accentColor.withValues(alpha: 0.18),
      badgeBorder: accentColor.withValues(alpha: 0.46),
      badgeText: ArgonColors.royalAurumChampagneLight,
      switchActiveColor: accentColor,
      logoBackground: accentColor,
      logoForeground: ArgonColors.royalAurumBackground,
    ));
  }

  /// Factory for Dark Theme: Obsidian Bloom (#071A14 background, #10271F surface, #36C98A emerald accent, #A4C7A8 sage secondary)
  factory ArgonThemeData.obsidianBloom({Color? customAccent}) {
    final accentColor = customAccent ?? ArgonColors.obsidianBloomAccent;
    final accentGrad = customAccent != null
        ? _buildCustomGradient(customAccent)
        : ArgonColors.obsidianBloomGradient;

    return ArgonThemeContrastChecker.enforceWcagAa(ArgonThemeData(
      themeId: 'obsidian_bloom',
      isLight: false,
      isGoldAccent: false,
      background: ArgonColors.obsidianBloomBackground,
      backgroundSecondary: ArgonColors.obsidianBloomBackgroundSecondary,
      surfaceCard: ArgonColors.obsidianBloomSurfaceCard,
      surfaceElevated: ArgonColors.obsidianBloomSurfaceElevated,
      surfaceSolid: ArgonColors.obsidianBloomSurfaceSolid,
      textPrimary: ArgonColors.obsidianBloomTextPrimary,
      textSecondary: ArgonColors.obsidianBloomTextSecondary,
      textMuted: ArgonColors.obsidianBloomTextMuted,
      accent: accentColor,
      secondaryAccent: ArgonColors.obsidianBloomSecondary,
      accentGradient: accentGrad,
      borderLight: customAccent != null
          ? customAccent.withValues(alpha: 0.34)
          : ArgonColors.obsidianBloomBorderLight,
      borderSubtle: customAccent != null
          ? customAccent.withValues(alpha: 0.18)
          : ArgonColors.obsidianBloomBorderSubtle,
      specularHighlight: ArgonColors.obsidianBloomSpecularHighlight,
      dividerColor: const Color(0x2836C98A),
      warning: ArgonColors.warning,
      mintGreen: accentColor,
      albumGlowColor: accentColor,
      notificationColor: ArgonColors.obsidianBloomSurfaceCard,
      glassBaseFill: const Color(0xBF10271F), // Dark translucent playlist/surface cards
      glassShadowColor: const Color(0x5236C98A),
      playButtonForeground: const Color(0xFF04120D),
      playButtonBackground: accentGrad,
      sliderActiveTrack: accentColor,
      sliderInactiveTrack: const Color(0x3836C98A),
      sliderThumb: const Color(0xFFA4C7A8),
      navSelectedBackground: accentColor.withValues(alpha: 0.18),
      navSelectedBorder: accentColor.withValues(alpha: 0.48),
      navSelectedIcon: accentColor,
      navSelectedText: ArgonColors.obsidianBloomTextPrimary,
      badgeBackground: accentColor.withValues(alpha: 0.18),
      badgeBorder: accentColor.withValues(alpha: 0.45),
      badgeText: ArgonColors.obsidianBloomSecondary,
      switchActiveColor: accentColor,
      logoBackground: accentColor,
      logoForeground: const Color(0xFF04120D),
    ));
  }

  /// Factory for Light Theme: Pure Minimal (#FFFFFF background, #000000 accent)
  factory ArgonThemeData.pureMinimal({Color? customAccent}) {
    final accentColor = customAccent ?? const Color(0xFF000000);
    final accentGrad = customAccent != null
        ? _buildCustomGradient(customAccent)
        : const LinearGradient(
            colors: [Color(0xFF000000), Color(0xFF222222)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          );

    return ArgonThemeContrastChecker.enforceWcagAa(ArgonThemeData(
      themeId: 'pure_minimal',
      isLight: true,
      isGoldAccent: false,
      background: const Color(0xFFFFFFFF),
      backgroundSecondary: const Color(0xFFF9F9F9),
      surfaceCard: const Color(0xFFFFFFFF),
      surfaceElevated: const Color(0xFFF4F4F5),
      surfaceSolid: const Color(0xFFFFFFFF),
      textPrimary: const Color(0xFF000000),
      textSecondary: const Color(0xFF404040),
      textMuted: const Color(0xFF767676),
      accent: accentColor,
      accentGradient: accentGrad,
      borderLight: accentColor.withValues(alpha: 0.16),
      borderSubtle: accentColor.withValues(alpha: 0.08),
      specularHighlight: const Color(0x14000000),
      dividerColor: const Color(0x16000000),
      warning: ArgonColors.warning,
      mintGreen: ArgonColors.mintGreen,
      glassBaseFill: const Color(0xF5FFFFFF),
      glassShadowColor: const Color(0x12000000),
      playButtonForeground: Colors.white,
      playButtonBackground: accentGrad,
      sliderActiveTrack: accentColor,
      sliderInactiveTrack: const Color(0x24000000),
      sliderThumb: accentColor,
      navSelectedBackground: accentColor.withValues(alpha: 0.08),
      navSelectedBorder: accentColor.withValues(alpha: 0.28),
      navSelectedIcon: accentColor,
      navSelectedText: accentColor,
      badgeBackground: accentColor.withValues(alpha: 0.08),
      badgeBorder: accentColor.withValues(alpha: 0.25),
      badgeText: accentColor,
      switchActiveColor: accentColor,
      logoBackground: accentColor,
      logoForeground: Colors.white,
    ));
  }

  /// Factory for Light Theme (Warm Ivory & Gold)
  factory ArgonThemeData.light({Color? customAccent}) {
    final accentColor = customAccent ?? ArgonColors.goldAccent;
    final accentGrad = customAccent != null
        ? _buildCustomGradient(customAccent)
        : ArgonColors.goldGradient;

    return ArgonThemeContrastChecker.enforceWcagAa(ArgonThemeData(
      themeId: 'ivory_gold',
      isLight: true,
      isGoldAccent: customAccent == null,
      background: ArgonColors.lightBackground,
      backgroundSecondary: ArgonColors.lightBackgroundSecondary,
      surfaceCard: ArgonColors.lightSurfaceCard,
      surfaceElevated: ArgonColors.lightSurfaceElevated,
      surfaceSolid: ArgonColors.lightSurfaceSolid,
      textPrimary: ArgonColors.lightTextPrimary,
      textSecondary: ArgonColors.lightTextSecondary,
      textMuted: ArgonColors.lightTextMuted,
      accent: accentColor,
      accentGradient: accentGrad,
      borderLight: customAccent != null ? customAccent.withValues(alpha: 0.25) : ArgonColors.lightBorderLight,
      borderSubtle: customAccent != null ? customAccent.withValues(alpha: 0.12) : ArgonColors.lightBorderSubtle,
      specularHighlight: ArgonColors.lightSpecularHighlight,
      dividerColor: const Color(0x1EC9A24B),
      warning: ArgonColors.warning,
      mintGreen: ArgonColors.mintGreen,
      glassBaseFill: const Color(0xF2FFFFFF),
      glassShadowColor: const Color(0x18281E0A),
      playButtonForeground: Colors.white,
      playButtonBackground: accentGrad,
      sliderActiveTrack: customAccent ?? ArgonColors.goldDeep,
      sliderInactiveTrack: const Color(0x28C9A24B),
      sliderThumb: customAccent ?? ArgonColors.goldDeep,
      navSelectedBackground: accentColor.withValues(alpha: 0.12),
      navSelectedBorder: accentColor.withValues(alpha: 0.35),
      navSelectedIcon: customAccent ?? ArgonColors.goldDeep,
      navSelectedText: customAccent ?? ArgonColors.goldDeep,
      badgeBackground: accentColor.withValues(alpha: 0.15),
      badgeBorder: accentColor.withValues(alpha: 0.35),
      badgeText: customAccent ?? ArgonColors.goldDeep,
      switchActiveColor: customAccent ?? ArgonColors.goldDeep,
      logoBackground: customAccent ?? ArgonColors.goldDeep,
      logoForeground: Colors.white,
    ));
  }

  /// Factory for Light Theme (White & Forest Green)
  factory ArgonThemeData.whiteAndForestGreen({Color? customAccent}) {
    final accentColor = customAccent ?? ArgonColors.forestGreen;
    final accentGrad = customAccent != null
        ? _buildCustomGradient(customAccent)
        : ArgonColors.forestGreenGradient;

    return ArgonThemeContrastChecker.enforceWcagAa(ArgonThemeData(
      themeId: 'forest_green',
      isLight: true,
      isGoldAccent: false,
      background: ArgonColors.forestGreenBackground,
      backgroundSecondary: ArgonColors.forestGreenBackgroundSecondary,
      surfaceCard: ArgonColors.forestGreenSurfaceCard,
      surfaceElevated: ArgonColors.forestGreenSurfaceElevated,
      surfaceSolid: ArgonColors.forestGreenSurfaceSolid,
      textPrimary: ArgonColors.forestGreenTextPrimary,
      textSecondary: ArgonColors.forestGreenTextSecondary,
      textMuted: ArgonColors.forestGreenTextMuted,
      accent: accentColor,
      accentGradient: accentGrad,
      borderLight: customAccent != null ? customAccent.withValues(alpha: 0.25) : ArgonColors.forestGreenBorderLight,
      borderSubtle: customAccent != null ? customAccent.withValues(alpha: 0.12) : ArgonColors.forestGreenBorderSubtle,
      specularHighlight: ArgonColors.forestGreenSpecularHighlight,
      dividerColor: const Color(0x1E2E7D4F),
      warning: ArgonColors.warning,
      mintGreen: ArgonColors.mintGreen,
      glassBaseFill: const Color(0xF2FFFFFF),
      glassShadowColor: const Color(0x180E2416),
      playButtonForeground: Colors.white,
      playButtonBackground: accentGrad,
      sliderActiveTrack: customAccent ?? ArgonColors.forestGreenDeep,
      sliderInactiveTrack: const Color(0x282E7D4F),
      sliderThumb: customAccent ?? ArgonColors.forestGreenDeep,
      navSelectedBackground: accentColor.withValues(alpha: 0.12),
      navSelectedBorder: accentColor.withValues(alpha: 0.35),
      navSelectedIcon: customAccent ?? ArgonColors.forestGreenDeep,
      navSelectedText: customAccent ?? ArgonColors.forestGreenDeep,
      badgeBackground: accentColor.withValues(alpha: 0.15),
      badgeBorder: accentColor.withValues(alpha: 0.35),
      badgeText: customAccent ?? ArgonColors.forestGreenDeep,
      switchActiveColor: accentColor,
      logoBackground: accentColor,
      logoForeground: Colors.white,
    ));
  }

  /// Shared WCAG AA-verified parameterized factory for expanded built-in themes.
  static ArgonThemeData _buildPaletteTheme({
    required String themeId,
    required String patternId,
    required bool isLight,
    required Color background,
    required Color backgroundSecondary,
    required Color surfaceCard,
    required Color surfaceElevated,
    required Color textPrimary,
    required Color textSecondary,
    required Color textMuted,
    required Color defaultAccent,
    required Color secondaryAccent,
    required LinearGradient defaultGradient,
    Color? customAccent,
    Color? sliderActiveOverride,
    Color? playForegroundOverride,
  }) {
    final accentColor = customAccent ?? defaultAccent;
    final accentGrad =
        customAccent != null ? _buildCustomGradient(customAccent) : defaultGradient;
    final fgOnPlay = playForegroundOverride ?? (isLight ? Colors.white : const Color(0xFF060A14));
    final raw = ArgonThemeData(
      themeId: themeId,
      patternId: patternId,
      isLight: isLight,
      isGoldAccent: false,
      background: background,
      backgroundSecondary: backgroundSecondary,
      surfaceCard: surfaceCard,
      surfaceElevated: surfaceElevated,
      surfaceSolid: surfaceCard,
      textPrimary: textPrimary,
      textSecondary: textSecondary,
      textMuted: textMuted,
      accent: accentColor,
      secondaryAccent: secondaryAccent,
      accentGradient: accentGrad,
      borderLight: accentColor.withValues(alpha: isLight ? 0.28 : 0.34),
      borderSubtle: accentColor.withValues(alpha: isLight ? 0.14 : 0.17),
      specularHighlight: isLight ? const Color(0x88FFFFFF) : const Color(0x4EFFFFFF),
      dividerColor: isLight
          ? Colors.black.withValues(alpha: 0.08)
          : Colors.white.withValues(alpha: 0.09),
      warning: ArgonColors.warning,
      mintGreen: accentColor,
      albumGlowColor: accentColor,
      notificationColor: surfaceElevated,
      glassBaseFill: surfaceCard.withValues(alpha: isLight ? 0.92 : 0.82),
      glassShadowColor:
          isLight ? const Color(0x160C1E28) : Colors.black.withValues(alpha: 0.50),
      playButtonForeground: fgOnPlay,
      playButtonBackground: accentGrad,
      sliderActiveTrack: customAccent ?? sliderActiveOverride ?? accentColor,
      sliderInactiveTrack: isLight ? Colors.black12 : Colors.white12,
      sliderThumb: customAccent ?? accentColor,
      navSelectedBackground: accentColor.withValues(alpha: isLight ? 0.13 : 0.16),
      navSelectedBorder: accentColor.withValues(alpha: 0.42),
      navSelectedIcon: accentColor,
      navSelectedText: accentColor,
      badgeBackground: accentColor.withValues(alpha: isLight ? 0.14 : 0.18),
      badgeBorder: accentColor.withValues(alpha: 0.42),
      badgeText: accentColor,
      switchActiveColor: accentColor,
      logoBackground: accentColor,
      logoForeground: fgOnPlay,
    );
    return ArgonThemeContrastChecker.enforceWcagAa(raw);
  }

  factory ArgonThemeData.auroraDark({Color? customAccent}) => _buildPaletteTheme(
        themeId: 'aurora_dark',
        patternId: 'aurora',
        isLight: false,
        background: ArgonColors.auroraDarkBgTop,
        backgroundSecondary: ArgonColors.auroraDarkBgBottom,
        surfaceCard: ArgonColors.auroraDarkSurfaceCard,
        surfaceElevated: ArgonColors.auroraDarkSurfaceElevated,
        textPrimary: ArgonColors.auroraDarkTextPrimary,
        textSecondary: ArgonColors.auroraDarkTextSecondary,
        textMuted: ArgonColors.auroraDarkTextMuted,
        defaultAccent: ArgonColors.auroraTeal,
        secondaryAccent: ArgonColors.auroraViolet,
        defaultGradient: ArgonColors.auroraDarkGradient,
        customAccent: customAccent,
      );

  factory ArgonThemeData.auroraLight({Color? customAccent}) => _buildPaletteTheme(
        themeId: 'aurora_light',
        patternId: 'aurora',
        isLight: true,
        background: ArgonColors.auroraLightBg,
        backgroundSecondary: ArgonColors.auroraLightBgSecondary,
        surfaceCard: ArgonColors.auroraLightSurfaceCard,
        surfaceElevated: ArgonColors.auroraLightSurfaceElevated,
        textPrimary: ArgonColors.auroraLightTextPrimary,
        textSecondary: ArgonColors.auroraLightTextSecondary,
        textMuted: ArgonColors.auroraLightTextMuted,
        defaultAccent: ArgonColors.auroraLightAccent,
        secondaryAccent: ArgonColors.auroraLightSecondary,
        defaultGradient: ArgonColors.auroraLightGradient,
        customAccent: customAccent,
      );

  factory ArgonThemeData.emberDark({Color? customAccent}) => _buildPaletteTheme(
        themeId: 'ember_dark',
        patternId: 'ember',
        isLight: false,
        background: ArgonColors.emberDarkBg,
        backgroundSecondary: ArgonColors.emberDarkBgSecondary,
        surfaceCard: ArgonColors.emberDarkCard,
        surfaceElevated: ArgonColors.emberDarkElevated,
        textPrimary: ArgonColors.emberDarkTextPrimary,
        textSecondary: ArgonColors.emberDarkTextSecondary,
        textMuted: ArgonColors.emberDarkTextMuted,
        defaultAccent: ArgonColors.emberDarkAccent,
        secondaryAccent: ArgonColors.emberDarkSecondary,
        defaultGradient: const LinearGradient(
          colors: [Color(0xFFFDBA74), ArgonColors.emberDarkAccent, ArgonColors.emberDarkSecondary],
        ),
        customAccent: customAccent,
      );

  factory ArgonThemeData.emberLight({Color? customAccent}) => _buildPaletteTheme(
        themeId: 'ember_light',
        patternId: 'ember',
        isLight: true,
        background: ArgonColors.emberLightBg,
        backgroundSecondary: ArgonColors.emberLightBgSecondary,
        surfaceCard: ArgonColors.emberLightCard,
        surfaceElevated: ArgonColors.emberLightElevated,
        textPrimary: ArgonColors.emberLightTextPrimary,
        textSecondary: ArgonColors.emberLightTextSecondary,
        textMuted: ArgonColors.emberLightTextMuted,
        defaultAccent: ArgonColors.emberLightAccent,
        secondaryAccent: ArgonColors.emberLightSecondary,
        defaultGradient: const LinearGradient(
          colors: [ArgonColors.emberLightAccent, ArgonColors.emberLightSecondary],
        ),
        customAccent: customAccent,
      );

  factory ArgonThemeData.lagoonDark({Color? customAccent}) => _buildPaletteTheme(
        themeId: 'lagoon_dark',
        patternId: 'lagoon',
        isLight: false,
        background: ArgonColors.lagoonDarkBg,
        backgroundSecondary: ArgonColors.lagoonDarkBgSecondary,
        surfaceCard: ArgonColors.lagoonDarkCard,
        surfaceElevated: ArgonColors.lagoonDarkElevated,
        textPrimary: ArgonColors.lagoonDarkTextPrimary,
        textSecondary: ArgonColors.lagoonDarkTextSecondary,
        textMuted: ArgonColors.lagoonDarkTextMuted,
        defaultAccent: ArgonColors.lagoonDarkAccent,
        secondaryAccent: ArgonColors.lagoonDarkSecondary,
        defaultGradient: const LinearGradient(
          colors: [ArgonColors.lagoonDarkAccent, ArgonColors.lagoonDarkSecondary],
        ),
        customAccent: customAccent,
      );

  factory ArgonThemeData.lagoonLight({Color? customAccent}) => _buildPaletteTheme(
        themeId: 'lagoon_light',
        patternId: 'lagoon',
        isLight: true,
        background: ArgonColors.lagoonLightBg,
        backgroundSecondary: ArgonColors.lagoonLightBgSecondary,
        surfaceCard: ArgonColors.lagoonLightCard,
        surfaceElevated: ArgonColors.lagoonLightElevated,
        textPrimary: ArgonColors.lagoonLightTextPrimary,
        textSecondary: ArgonColors.lagoonLightTextSecondary,
        textMuted: ArgonColors.lagoonLightTextMuted,
        defaultAccent: ArgonColors.lagoonLightAccent,
        secondaryAccent: ArgonColors.lagoonLightSecondary,
        defaultGradient: const LinearGradient(
          colors: [ArgonColors.lagoonLightAccent, ArgonColors.lagoonLightSecondary],
        ),
        customAccent: customAccent,
      );

  factory ArgonThemeData.arcticMossDark({Color? customAccent}) => _buildPaletteTheme(
        themeId: 'arctic_moss_dark',
        patternId: 'arcticMoss',
        isLight: false,
        background: ArgonColors.arcticMossDarkBg,
        backgroundSecondary: ArgonColors.arcticMossDarkBgSecondary,
        surfaceCard: ArgonColors.arcticMossDarkCard,
        surfaceElevated: ArgonColors.arcticMossDarkElevated,
        textPrimary: ArgonColors.arcticMossDarkTextPrimary,
        textSecondary: ArgonColors.arcticMossDarkTextSecondary,
        textMuted: ArgonColors.arcticMossDarkTextMuted,
        defaultAccent: ArgonColors.arcticMossDarkAccent,
        secondaryAccent: ArgonColors.arcticMossDarkSecondary,
        defaultGradient: const LinearGradient(
          colors: [ArgonColors.arcticMossDarkSecondary, ArgonColors.arcticMossDarkAccent],
        ),
        customAccent: customAccent,
      );

  factory ArgonThemeData.arcticMossLight({Color? customAccent}) => _buildPaletteTheme(
        themeId: 'arctic_moss_light',
        patternId: 'arcticMoss',
        isLight: true,
        background: ArgonColors.arcticMossLightBg,
        backgroundSecondary: ArgonColors.arcticMossLightBgSecondary,
        surfaceCard: ArgonColors.arcticMossLightCard,
        surfaceElevated: ArgonColors.arcticMossLightElevated,
        textPrimary: ArgonColors.arcticMossLightTextPrimary,
        textSecondary: ArgonColors.arcticMossLightTextSecondary,
        textMuted: ArgonColors.arcticMossLightTextMuted,
        defaultAccent: ArgonColors.arcticMossLightAccent,
        secondaryAccent: ArgonColors.arcticMossLightSecondary,
        defaultGradient: const LinearGradient(
          colors: [ArgonColors.arcticMossLightAccent, ArgonColors.arcticMossLightSecondary],
        ),
        customAccent: customAccent,
      );

  factory ArgonThemeData.nebulaDark({Color? customAccent}) => _buildPaletteTheme(
        themeId: 'nebula_dark',
        patternId: 'nebula',
        isLight: false,
        background: ArgonColors.nebulaBg,
        backgroundSecondary: ArgonColors.nebulaBgSecondary,
        surfaceCard: ArgonColors.nebulaCard,
        surfaceElevated: ArgonColors.nebulaElevated,
        textPrimary: ArgonColors.nebulaTextPrimary,
        textSecondary: ArgonColors.nebulaTextSecondary,
        textMuted: ArgonColors.nebulaTextMuted,
        defaultAccent: ArgonColors.nebulaAccent,
        secondaryAccent: ArgonColors.nebulaSecondary,
        defaultGradient: const LinearGradient(
          colors: [ArgonColors.nebulaAccent, ArgonColors.nebulaSecondary],
        ),
        customAccent: customAccent,
      );

  factory ArgonThemeData.risoLight({Color? customAccent}) => _buildPaletteTheme(
        themeId: 'riso_light',
        patternId: 'riso',
        isLight: true,
        background: ArgonColors.risoLightBg,
        backgroundSecondary: ArgonColors.risoLightBgSecondary,
        surfaceCard: ArgonColors.risoLightCard,
        surfaceElevated: ArgonColors.risoLightElevated,
        textPrimary: ArgonColors.risoLightTextPrimary,
        textSecondary: ArgonColors.risoLightTextSecondary,
        textMuted: ArgonColors.risoLightTextMuted,
        defaultAccent: ArgonColors.risoLightAccent,
        secondaryAccent: ArgonColors.risoLightSecondary,
        defaultGradient: const LinearGradient(
          colors: [ArgonColors.risoLightAccent, ArgonColors.risoLightSecondary],
        ),
        customAccent: customAccent,
      );

  factory ArgonThemeData.risoNight({Color? customAccent}) => _buildPaletteTheme(
        themeId: 'riso_night',
        patternId: 'riso',
        isLight: false,
        background: ArgonColors.risoNightBg,
        backgroundSecondary: ArgonColors.risoNightBgSecondary,
        surfaceCard: ArgonColors.risoNightCard,
        surfaceElevated: ArgonColors.risoNightElevated,
        textPrimary: ArgonColors.risoNightTextPrimary,
        textSecondary: ArgonColors.risoNightTextSecondary,
        textMuted: ArgonColors.risoNightTextMuted,
        defaultAccent: ArgonColors.risoNightAccent,
        secondaryAccent: ArgonColors.risoNightSecondary,
        defaultGradient: const LinearGradient(
          colors: [ArgonColors.risoNightAccent, ArgonColors.risoNightSecondary],
        ),
        customAccent: customAccent,
      );

  factory ArgonThemeData.seigaihaLight({Color? customAccent}) => _buildPaletteTheme(
        themeId: 'seigaiha_light',
        patternId: 'seigaiha',
        isLight: true,
        background: ArgonColors.seigaihaLightBg,
        backgroundSecondary: ArgonColors.seigaihaLightBgSecondary,
        surfaceCard: ArgonColors.seigaihaLightCard,
        surfaceElevated: ArgonColors.seigaihaLightElevated,
        textPrimary: ArgonColors.seigaihaLightTextPrimary,
        textSecondary: ArgonColors.seigaihaLightTextSecondary,
        textMuted: ArgonColors.seigaihaLightTextMuted,
        defaultAccent: ArgonColors.seigaihaLightAccent,
        secondaryAccent: ArgonColors.seigaihaLightSecondary,
        defaultGradient: const LinearGradient(
          colors: [ArgonColors.seigaihaLightAccent, ArgonColors.seigaihaLightSecondary],
        ),
        customAccent: customAccent,
      );

  factory ArgonThemeData.seigaihaDark({Color? customAccent}) => _buildPaletteTheme(
        themeId: 'seigaiha_dark',
        patternId: 'seigaiha',
        isLight: false,
        background: ArgonColors.seigaihaDarkBg,
        backgroundSecondary: ArgonColors.seigaihaDarkBgSecondary,
        surfaceCard: ArgonColors.seigaihaDarkCard,
        surfaceElevated: ArgonColors.seigaihaDarkElevated,
        textPrimary: ArgonColors.seigaihaDarkTextPrimary,
        textSecondary: ArgonColors.seigaihaDarkTextSecondary,
        textMuted: ArgonColors.seigaihaDarkTextMuted,
        defaultAccent: ArgonColors.seigaihaDarkAccent,
        secondaryAccent: ArgonColors.seigaihaDarkSecondary,
        defaultGradient: const LinearGradient(
          colors: [ArgonColors.seigaihaDarkAccent, ArgonColors.seigaihaDarkSecondary],
        ),
        customAccent: customAccent,
      );

  factory ArgonThemeData.chesterfieldDark({Color? customAccent}) => _buildPaletteTheme(
        themeId: 'chesterfield_dark',
        patternId: 'chesterfield',
        isLight: false,
        background: ArgonColors.chesterfieldBg,
        backgroundSecondary: ArgonColors.chesterfieldBgSecondary,
        surfaceCard: ArgonColors.chesterfieldCard,
        surfaceElevated: ArgonColors.chesterfieldElevated,
        textPrimary: ArgonColors.chesterfieldTextPrimary,
        textSecondary: ArgonColors.chesterfieldTextSecondary,
        textMuted: ArgonColors.chesterfieldTextMuted,
        defaultAccent: ArgonColors.chesterfieldAccent,
        secondaryAccent: ArgonColors.chesterfieldSecondary,
        defaultGradient: const LinearGradient(
          colors: [ArgonColors.chesterfieldSecondary, ArgonColors.chesterfieldAccent],
        ),
        customAccent: customAccent,
      );

  /// Converts to standard Flutter ThemeData for MaterialApp
  ThemeData toMaterialTheme() {
    final brightness = isLight ? Brightness.light : Brightness.dark;

    return ThemeData(
      brightness: brightness,
      scaffoldBackgroundColor: background,
      canvasColor: surfaceElevated,
      dividerColor: dividerColor,
      fontFamily: ArgonTypography.fontFamily,
      iconTheme: IconThemeData(color: textPrimary),
      listTileTheme: ListTileThemeData(
        textColor: textPrimary,
        iconColor: textSecondary,
        titleTextStyle: TextStyle(
          color: textPrimary,
          fontWeight: FontWeight.w600,
          fontFamily: ArgonTypography.fontFamily,
          fontSize: 14,
        ),
        subtitleTextStyle: TextStyle(
          color: textSecondary,
          fontSize: 12,
          fontFamily: ArgonTypography.fontFamily,
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? playButtonForeground
              : null,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected) ? accent : null,
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: surfaceCard,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: BorderSide(color: borderLight, width: 0.9),
        ),
        titleTextStyle: TextStyle(
          color: textPrimary,
          fontWeight: FontWeight.w700,
          fontSize: 20,
          letterSpacing: -0.3,
          fontFamily: ArgonTypography.displayFontFamily,
          fontFamilyFallback: ArgonTypography.displayFontFallback,
        ),
        contentTextStyle: TextStyle(
          color: textSecondary,
          fontSize: 13.5,
          height: 1.45,
          fontFamily: ArgonTypography.fontFamily,
          fontFamilyFallback: ArgonTypography.globalFontFallback,
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: surfaceCard,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: borderSubtle, width: 0.9),
        ),
        textStyle: TextStyle(
          color: textPrimary,
          fontFamily: ArgonTypography.fontFamily,
          fontFamilyFallback: ArgonTypography.globalFontFallback,
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        hintStyle: TextStyle(color: textMuted),
        labelStyle: TextStyle(color: textSecondary),
      ),
      colorScheme: ColorScheme(
        brightness: brightness,
        primary: accent,
        onPrimary: onAccent,
        secondary: secondaryAccent,
        onSecondary: secondaryAccent.computeLuminance() > 0.36
            ? const Color(0xFF140A0D)
            : Colors.white,
        error: ArgonColors.error,
        onError: Colors.white,
        surface: surfaceCard,
        onSurface: textPrimary,
      ),
      textTheme: TextTheme(
        displayLarge: ArgonTypography.editorialHeadline.copyWith(color: textPrimary),
        displayMedium: ArgonTypography.heroTitle.copyWith(color: textPrimary),
        headlineLarge: ArgonTypography.heroTitle.copyWith(color: textPrimary, fontSize: 30),
        headlineMedium: ArgonTypography.sectionTitle.copyWith(color: textPrimary, fontSize: 25),
        headlineSmall: ArgonTypography.sectionTitle.copyWith(color: textPrimary, fontSize: 21),
        titleLarge: ArgonTypography.sectionTitle.copyWith(color: textPrimary, fontSize: 20),
        titleMedium: ArgonTypography.cardTitle.copyWith(color: textPrimary),
        titleSmall: ArgonTypography.trackTitle.copyWith(color: textPrimary),
        bodyLarge: ArgonTypography.body.copyWith(color: textPrimary, fontSize: 14.5),
        bodyMedium: ArgonTypography.body.copyWith(color: textPrimary),
        bodySmall: ArgonTypography.caption.copyWith(color: textMuted),
        labelLarge: ArgonTypography.trackTitle.copyWith(color: textPrimary, fontSize: 13.5),
        labelMedium: ArgonTypography.caption.copyWith(color: textSecondary, fontWeight: FontWeight.w600),
        labelSmall: ArgonTypography.badge.copyWith(color: textMuted),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: background,
        foregroundColor: textPrimary,
        elevation: 0,
        iconTheme: IconThemeData(color: textPrimary),
        titleTextStyle: TextStyle(
          color: textPrimary,
          fontSize: 20,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.3,
          fontFamily: ArgonTypography.displayFontFamily,
          fontFamilyFallback: ArgonTypography.displayFontFallback,
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: surfaceCard,
        selectedColor: accent.withValues(alpha: 0.18),
        labelStyle: TextStyle(
          color: textPrimary,
          fontSize: 12.5,
          fontWeight: FontWeight.w500,
          fontFamily: ArgonTypography.fontFamily,
          fontFamilyFallback: ArgonTypography.globalFontFallback,
        ),
        secondaryLabelStyle: TextStyle(
          color: textSecondary,
          fontSize: 12.5,
          fontFamily: ArgonTypography.fontFamily,
          fontFamilyFallback: ArgonTypography.globalFontFallback,
        ),
        side: BorderSide(color: borderSubtle),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: isLight
            ? const Color(0xFF1A1B22)
            : (themeId == 'royal_aurum' || themeId == 'argon_festive'
                ? notificationColor
                : surfaceElevated),
        contentTextStyle: TextStyle(
          color: themeId == 'royal_aurum' ? secondaryAccent : Colors.white,
          fontFamily: ArgonTypography.fontFamily,
          fontFamilyFallback: ArgonTypography.globalFontFallback,
          fontWeight: FontWeight.w500,
          fontSize: 13,
        ),
        actionTextColor: isLight ? const Color(0xFFE2C87A) : accent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: borderLight.withValues(alpha: 0.75), width: 0.9),
        ),
        behavior: SnackBarBehavior.floating,
      ),
      dividerTheme: DividerThemeData(color: dividerColor, thickness: 1),
    );
  }
  /// Factory for Prism Glass (Dark) — Studio Liquid Glass aesthetic inspired by Apple Fluid
  /// Deep obsidian glass canvas, vibrant coral-crimson accent, frosted specular edges & ultra-clean contrast.
  factory ArgonThemeData.prismGlass({Color? customAccent}) {
    const primaryRose = Color(0xFFFA2D48);
    const softCoral = Color(0xFFFF6482);
    final accentColor = customAccent ?? primaryRose;
    final accentGrad = customAccent != null
        ? _buildCustomGradient(customAccent)
        : const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFFFF4D6D), primaryRose, Color(0xFFD91E41)],
          );

    return ArgonThemeContrastChecker.enforceWcagAa(ArgonThemeData(
      themeId: 'prism_glass',
      isLight: false,
      isGoldAccent: false,
      background: const Color(0xFF0A0A0D),
      backgroundSecondary: const Color(0xFF111116),
      surfaceCard: const Color(0xFF17171E),
      surfaceElevated: const Color(0xFF21212B),
      surfaceSolid: const Color(0xFF131319),
      textPrimary: const Color(0xFFFBFBFD),
      textSecondary: const Color(0xFFB4B4C2),
      textMuted: const Color(0xFF7B7B8B),
      accent: accentColor,
      secondaryAccent: softCoral,
      accentGradient: accentGrad,
      borderLight: Colors.white.withValues(alpha: 0.14),
      borderSubtle: Colors.white.withValues(alpha: 0.08),
      specularHighlight: Colors.white.withValues(alpha: 0.22),
      dividerColor: Colors.white.withValues(alpha: 0.08),
      warning: ArgonColors.warning,
      mintGreen: const Color(0xFF34D399),
      albumGlowColor: accentColor,
      notificationColor: const Color(0xFF1A1A22),
      glassBaseFill: const Color(0xCC181820),
      glassShadowColor: Colors.black.withValues(alpha: 0.56),
      playButtonForeground: Colors.white,
      playButtonBackground: accentGrad,
      sliderActiveTrack: accentColor,
      sliderInactiveTrack: Colors.white.withValues(alpha: 0.16),
      sliderThumb: Colors.white,
      navSelectedBackground: accentColor.withValues(alpha: 0.20),
      navSelectedBorder: accentColor.withValues(alpha: 0.52),
      navSelectedIcon: accentColor,
      navSelectedText: accentColor,
      badgeBackground: accentColor.withValues(alpha: 0.18),
      badgeBorder: accentColor.withValues(alpha: 0.45),
      badgeText: accentColor,
      switchActiveColor: accentColor,
      logoBackground: accentColor,
      logoForeground: Colors.white,
    ));
  }

  /// Factory for Neo Block — Colorful, high-contrast blocky brutalist pop aesthetic
  /// inspired by bold offset-shadow cards, crisp white borders, and vibrant accent badges.
  factory ArgonThemeData.neoBlock({Color? customAccent}) {
    const cobaltBlue = Color(0xFF6B85FF);
    const popYellow = Color(0xFFF6D55C);
    const mintPop = Color(0xFF6EE7A8);
    final accentColor = customAccent ?? popYellow;
    final accentGrad = LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [accentColor, cobaltBlue],
    );

    return ArgonThemeContrastChecker.enforceWcagAa(ArgonThemeData(
      themeId: 'neo_block',
      isLight: false,
      isGoldAccent: false,
      background: const Color(0xFF0E0E11),
      backgroundSecondary: const Color(0xFF15151A),
      surfaceCard: const Color(0xFF1A1A20),
      surfaceElevated: const Color(0xFF22222A),
      surfaceSolid: const Color(0xFF1A1A20),
      textPrimary: const Color(0xFFFFFFFF),
      textSecondary: const Color(0xFFC8C8D4),
      textMuted: const Color(0xFF8C8C9A),
      accent: accentColor,
      secondaryAccent: cobaltBlue,
      accentGradient: accentGrad,
      borderLight: const Color(0xFFEAEAF2),
      borderSubtle: const Color(0x66EAEAF2),
      specularHighlight: Colors.white,
      dividerColor: const Color(0x33FFFFFF),
      warning: const Color(0xFFFF7A70),
      mintGreen: mintPop,
      albumGlowColor: cobaltBlue,
      notificationColor: const Color(0xFF141418),
      glassBaseFill: const Color(0xFF1A1A20),
      glassShadowColor: cobaltBlue,
      playButtonForeground: const Color(0xFF111114),
      playButtonBackground: LinearGradient(colors: [accentColor, accentColor]),
      sliderActiveTrack: accentColor,
      sliderInactiveTrack: Colors.white24,
      sliderThumb: accentColor,
      navSelectedBackground: cobaltBlue,
      navSelectedBorder: Colors.white,
      navSelectedIcon: const Color(0xFF111114),
      navSelectedText: const Color(0xFF111114),
      badgeBackground: popYellow,
      badgeBorder: Colors.white,
      badgeText: const Color(0xFF111114),
      switchActiveColor: mintPop,
      logoBackground: popYellow,
      logoForeground: const Color(0xFF111114),
    ));
  }

  /// Factory for Prism Glass Light — Frosted Alabaster Studio Glass aesthetic
  factory ArgonThemeData.prismGlassLight({Color? customAccent}) {
    const primaryRose = Color(0xFFE11D48);
    const softCoral = Color(0xFFFB7185);
    final accentColor = customAccent ?? primaryRose;
    final accentGrad = customAccent != null
        ? _buildCustomGradient(customAccent)
        : const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFFFB4B68), primaryRose, Color(0xFFBE123C)],
          );

    return ArgonThemeContrastChecker.enforceWcagAa(ArgonThemeData(
      themeId: 'prism_glass_light',
      isLight: true,
      isGoldAccent: false,
      background: const Color(0xFFF6F6FA),
      backgroundSecondary: const Color(0xFFEEEEF5),
      surfaceCard: const Color(0xFFFFFFFF),
      surfaceElevated: const Color(0xFFFDFDFF),
      surfaceSolid: const Color(0xFFFFFFFF),
      textPrimary: const Color(0xFF111116),
      textSecondary: const Color(0xFF565666),
      textMuted: const Color(0xFF838396),
      accent: accentColor,
      secondaryAccent: softCoral,
      accentGradient: accentGrad,
      borderLight: Colors.black.withValues(alpha: 0.10),
      borderSubtle: Colors.black.withValues(alpha: 0.06),
      specularHighlight: Colors.white.withValues(alpha: 0.85),
      dividerColor: Colors.black.withValues(alpha: 0.07),
      warning: ArgonColors.warning,
      mintGreen: const Color(0xFF059669),
      albumGlowColor: accentColor,
      notificationColor: const Color(0xFFFFFFFF),
      glassBaseFill: const Color(0xDEFFFFFF),
      glassShadowColor: Colors.black.withValues(alpha: 0.10),
      playButtonForeground: Colors.white,
      playButtonBackground: accentGrad,
      sliderActiveTrack: accentColor,
      sliderInactiveTrack: Colors.black.withValues(alpha: 0.12),
      sliderThumb: accentColor,
      navSelectedBackground: accentColor.withValues(alpha: 0.12),
      navSelectedBorder: accentColor.withValues(alpha: 0.42),
      navSelectedIcon: accentColor,
      navSelectedText: accentColor,
      badgeBackground: accentColor.withValues(alpha: 0.12),
      badgeBorder: accentColor.withValues(alpha: 0.35),
      badgeText: accentColor,
      switchActiveColor: accentColor,
      logoBackground: accentColor,
      logoForeground: Colors.white,
    ));
  }
}

/// InheritedWidget for fast, reactive theme propagation
class ArgonTheme extends InheritedWidget {
  final ArgonThemeData theme;
  final String uiLayoutSignature;

  const ArgonTheme({
    super.key,
    required this.theme,
    this.uiLayoutSignature = '',
    required super.child,
  });

  static ArgonThemeData of(BuildContext context) {
    final inherited = context.dependOnInheritedWidgetOfExactType<ArgonTheme>();
    if (inherited != null) {
      return inherited.theme;
    }

    // Fallback: resolve from AppSettings and platform brightness
    final settings = AppSettings();
    return resolveTheme(settings: settings, context: context);
  }

  /// Centralized theme resolution respecting themeMode, selected dark/light themes,
  /// custom accent colors, and dynamic artwork theming.
  static ArgonThemeData resolveTheme({
    required AppSettings settings,
    BuildContext? context,
    bool? isLightOverride,
  }) {
    final isLight = isLightOverride ?? settings.isLightMode(context);
    final customAccent = settings.useCustomAccent && settings.customAccentColor != null
        ? Color(settings.customAccentColor!)
        : null;

    final isGold = isLight ||
        settings.selectedDarkTheme == 'Dark (Gold)' ||
        settings.selectedDarkTheme == 'Royal Aurum' ||
        settings.selectedDarkTheme == 'Royal Gold' ||
        settings.accentColor == 'Gold';

    final baseResolved = _resolvePresetTheme(
      settings: settings,
      isLight: isLight,
      customAccent: customAccent,
    );

    if (settings.dynamicArtTheming && DynamicThemeService().currentDynamicColor != null) {
      final dyn = DynamicThemeService().buildDynamicTheme(
        isLight: isLight,
        isGoldAccent: isGold,
        intensity: settings.dynamicArtIntensity,
        baseThemeOverride: baseResolved,
      );
      if (!isLight && settings.amoledBlackMode) {
        return applyAmoledBlack(dyn);
      }
      return dyn;
    }

    if (!isLight && settings.amoledBlackMode) {
      return applyAmoledBlack(baseResolved);
    }

    return baseResolved;
  }

  /// Transforms any dark theme into true pitch-black AMOLED (#000000) while preserving
  /// the user's accent color, typography contrast, and interactive states.
  static ArgonThemeData applyAmoledBlack(ArgonThemeData base) {
    return ArgonThemeData(
      themeId: '${base.themeId}_amoled',
      patternId: 'none',
      isLight: false,
      isGoldAccent: base.isGoldAccent,
      background: const Color(0xFF000000),
      backgroundSecondary: const Color(0xFF000000),
      surfaceCard: const Color(0xFF060608),
      surfaceElevated: const Color(0xFF0B0B0F),
      surfaceSolid: const Color(0xFF000000),
      textPrimary: base.textPrimary,
      textSecondary: base.textSecondary,
      textMuted: base.textMuted,
      accent: base.accent,
      secondaryAccent: base.secondaryAccent,
      accentGradient: base.accentGradient,
      borderLight: Colors.white.withValues(alpha: 0.12),
      borderSubtle: Colors.white.withValues(alpha: 0.07),
      specularHighlight: base.specularHighlight,
      dividerColor: Colors.white.withValues(alpha: 0.08),
      warning: base.warning,
      mintGreen: base.mintGreen,
      albumGlowColor: base.albumGlowColor,
      notificationColor: const Color(0xFF000000),
      glassBaseFill: const Color(0xD9000000),
      glassShadowColor: const Color(0xFF000000),
      playButtonForeground: base.playButtonForeground,
      playButtonBackground: base.playButtonBackground,
      sliderActiveTrack: base.sliderActiveTrack,
      sliderInactiveTrack: Colors.white.withValues(alpha: 0.16),
      sliderThumb: base.sliderThumb,
      navSelectedBackground: base.accent.withValues(alpha: 0.14),
      navSelectedBorder: base.accent.withValues(alpha: 0.35),
      navSelectedIcon: base.navSelectedIcon,
      navSelectedText: base.navSelectedText,
      badgeBackground: base.badgeBackground,
      badgeBorder: base.badgeBorder,
      badgeText: base.badgeText,
      switchActiveColor: base.switchActiveColor,
      logoBackground: const Color(0xFF000000),
      logoForeground: base.logoForeground,
    );
  }

  static ArgonThemeData _resolvePresetTheme({
    required AppSettings settings,
    required bool isLight,
    Color? customAccent,
  }) {
    if (settings.activeCustomThemeId != null) {
      for (final raw in settings.customThemesJson) {
        try {
          final def = ArgonCustomThemeDefinition.fromJsonString(raw);
          if (def.id == settings.activeCustomThemeId) {
            return def.toArgonThemeData(customAccentOverride: customAccent);
          }
        } catch (_) {}
      }
    }

    if (isLight) {
      switch (settings.selectedLightTheme) {
        case 'Prism Glass Light':
          return ArgonThemeData.prismGlassLight(customAccent: customAccent);
        case 'Pure Minimal':
          return ArgonThemeData.pureMinimal(customAccent: customAccent);
        case 'White and Forest Green':
          return ArgonThemeData.whiteAndForestGreen(customAccent: customAccent);
        case 'Aurora Light':
          return ArgonThemeData.auroraLight(customAccent: customAccent);
        case 'Ember Light':
          return ArgonThemeData.emberLight(customAccent: customAccent);
        case 'Lagoon Light':
          return ArgonThemeData.lagoonLight(customAccent: customAccent);
        case 'Arctic Moss Light':
          return ArgonThemeData.arcticMossLight(customAccent: customAccent);
        case 'Riso':
          return ArgonThemeData.risoLight(customAccent: customAccent);
        case 'Seigaiha Light':
          return ArgonThemeData.seigaihaLight(customAccent: customAccent);
        default:
          return ArgonThemeData.light(customAccent: customAccent);
      }
    } else {
      switch (settings.selectedDarkTheme) {
        case 'Neo Block':
          return ArgonThemeData.neoBlock(customAccent: customAccent);
        case 'Prism Glass':
          return ArgonThemeData.prismGlass(customAccent: customAccent);
        case 'Obsidian Bloom':
          return ArgonThemeData.obsidianBloom(customAccent: customAccent);
        case 'Argon Festive':
        case 'Christmas':
          return ArgonThemeData.argonFestive(customAccent: customAccent);
        case 'Royal Aurum':
        case 'Royal Gold':
          return ArgonThemeData.royalAurum(customAccent: customAccent);
        case 'Black and Purple':
          return ArgonThemeData.blackAndPurple(customAccent: customAccent);
        case 'Aurora':
        case 'Aurora Dark':
          return ArgonThemeData.auroraDark(customAccent: customAccent);
        case 'Ember Dark':
          return ArgonThemeData.emberDark(customAccent: customAccent);
        case 'Lagoon Dark':
          return ArgonThemeData.lagoonDark(customAccent: customAccent);
        case 'Arctic Moss Dark':
          return ArgonThemeData.arcticMossDark(customAccent: customAccent);
        case 'Nebula':
          return ArgonThemeData.nebulaDark(customAccent: customAccent);
        case 'Riso Night':
          return ArgonThemeData.risoNight(customAccent: customAccent);
        case 'Seigaiha Dark':
          return ArgonThemeData.seigaihaDark(customAccent: customAccent);
        case 'Chesterfield':
          return ArgonThemeData.chesterfieldDark(customAccent: customAccent);
        case 'Dark (Gold)':
          return ArgonThemeData.dark(isGold: true, customAccent: customAccent);
        default:
          if (settings.accentColor == 'Gold') {
            return ArgonThemeData.dark(isGold: true, customAccent: customAccent);
          }
          return ArgonThemeData.dark(isGold: false, customAccent: customAccent);
      }
    }
  }

  @override
  bool updateShouldNotify(covariant ArgonTheme oldWidget) {
    return oldWidget.uiLayoutSignature != uiLayoutSignature ||
        oldWidget.theme.themeId != theme.themeId ||
        oldWidget.theme.patternId != theme.patternId ||
        oldWidget.theme.isLight != theme.isLight ||
        oldWidget.theme.isGoldAccent != theme.isGoldAccent ||
        oldWidget.theme.background != theme.background ||
        oldWidget.theme.backgroundSecondary != theme.backgroundSecondary ||
        oldWidget.theme.surfaceCard != theme.surfaceCard ||
        oldWidget.theme.surfaceElevated != theme.surfaceElevated ||
        oldWidget.theme.glassBaseFill != theme.glassBaseFill ||
        oldWidget.theme.navSelectedBackground != theme.navSelectedBackground ||
        oldWidget.theme.sliderActiveTrack != theme.sliderActiveTrack ||
        oldWidget.theme.textPrimary != theme.textPrimary ||
        oldWidget.theme.accent != theme.accent;
  }

  /// Smoothly interpolates all semantic colors between two [ArgonThemeData] snapshots.
  static ArgonThemeData lerpData(ArgonThemeData a, ArgonThemeData b, double t) {
    if (t <= 0.0) return a;
    if (t >= 1.0) return b;
    Color lc(Color c1, Color c2) => Color.lerp(c1, c2, t) ?? c2;
    return ArgonThemeData(
      themeId: t < 0.5 ? a.themeId : b.themeId,
      patternId: t < 0.5 ? a.patternId : b.patternId,
      isLight: t < 0.5 ? a.isLight : b.isLight,
      isGoldAccent: t < 0.5 ? a.isGoldAccent : b.isGoldAccent,
      background: lc(a.background, b.background),
      backgroundSecondary: lc(a.backgroundSecondary, b.backgroundSecondary),
      surfaceCard: lc(a.surfaceCard, b.surfaceCard),
      surfaceElevated: lc(a.surfaceElevated, b.surfaceElevated),
      surfaceSolid: lc(a.surfaceSolid, b.surfaceSolid),
      textPrimary: lc(a.textPrimary, b.textPrimary),
      textSecondary: lc(a.textSecondary, b.textSecondary),
      textMuted: lc(a.textMuted, b.textMuted),
      accent: lc(a.accent, b.accent),
      secondaryAccent: lc(a.secondaryAccent, b.secondaryAccent),
      accentGradient: LinearGradient.lerp(a.accentGradient, b.accentGradient, t) ?? b.accentGradient,
      borderLight: lc(a.borderLight, b.borderLight),
      borderSubtle: lc(a.borderSubtle, b.borderSubtle),
      specularHighlight: lc(a.specularHighlight, b.specularHighlight),
      dividerColor: lc(a.dividerColor, b.dividerColor),
      warning: lc(a.warning, b.warning),
      mintGreen: lc(a.mintGreen, b.mintGreen),
      albumGlowColor: lc(a.albumGlowColor, b.albumGlowColor),
      notificationColor: lc(a.notificationColor, b.notificationColor),
      glassBaseFill: lc(a.glassBaseFill, b.glassBaseFill),
      glassShadowColor: lc(a.glassShadowColor, b.glassShadowColor),
      playButtonForeground: lc(a.playButtonForeground, b.playButtonForeground),
      playButtonBackground: Gradient.lerp(a.playButtonBackground, b.playButtonBackground, t) ?? b.playButtonBackground,
      sliderActiveTrack: lc(a.sliderActiveTrack, b.sliderActiveTrack),
      sliderInactiveTrack: lc(a.sliderInactiveTrack, b.sliderInactiveTrack),
      sliderThumb: lc(a.sliderThumb, b.sliderThumb),
      navSelectedBackground: lc(a.navSelectedBackground, b.navSelectedBackground),
      navSelectedBorder: lc(a.navSelectedBorder, b.navSelectedBorder),
      navSelectedIcon: lc(a.navSelectedIcon, b.navSelectedIcon),
      navSelectedText: lc(a.navSelectedText, b.navSelectedText),
      badgeBackground: lc(a.badgeBackground, b.badgeBackground),
      badgeBorder: lc(a.badgeBorder, b.badgeBorder),
      badgeText: lc(a.badgeText, b.badgeText),
      switchActiveColor: lc(a.switchActiveColor, b.switchActiveColor),
      logoBackground: lc(a.logoBackground, b.logoBackground),
      logoForeground: lc(a.logoForeground, b.logoForeground),
    );
  }
}

class _ArgonThemeDataTween extends Tween<ArgonThemeData> {
  _ArgonThemeDataTween({super.begin});

  @override
  ArgonThemeData lerp(double t) => ArgonTheme.lerpData(begin!, end!, t);
}

/// Implicitly animated wrapper around [ArgonTheme] that smoothly interpolates
/// every surface, accent, border, and text color across the UI on theme switch.
class AnimatedArgonTheme extends ImplicitlyAnimatedWidget {
  final ArgonThemeData theme;
  final String uiLayoutSignature;
  final Widget child;

  const AnimatedArgonTheme({
    super.key,
    required this.theme,
    this.uiLayoutSignature = '',
    required this.child,
    super.duration = const Duration(milliseconds: 320),
    super.curve = Curves.easeInOutCubic,
  });

  @override
  AnimatedWidgetBaseState<AnimatedArgonTheme> createState() => _AnimatedArgonThemeState();
}

class _AnimatedArgonThemeState extends AnimatedWidgetBaseState<AnimatedArgonTheme> {
  _ArgonThemeDataTween? _themeTween;

  @override
  void forEachTween(TweenVisitor<dynamic> visitor) {
    _themeTween = visitor(
      _themeTween,
      widget.theme,
      (dynamic value) => _ArgonThemeDataTween(begin: value as ArgonThemeData),
    ) as _ArgonThemeDataTween?;
  }

  @override
  Widget build(BuildContext context) {
    final activeTheme = _themeTween?.evaluate(animation) ?? widget.theme;
    return ArgonTheme(
      theme: activeTheme,
      uiLayoutSignature: widget.uiLayoutSignature,
      child: widget.child,
    );
  }
}

extension BuildContextThemeExtension on BuildContext {
  ArgonThemeData get argonTheme => ArgonTheme.of(this);
}
