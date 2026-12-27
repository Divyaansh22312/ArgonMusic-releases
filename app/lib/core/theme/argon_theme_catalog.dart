import 'package:flutter/material.dart';
import '../settings/app_settings.dart';
import 'argon_colors.dart';
import 'argon_custom_theme.dart';
import 'argon_theme.dart';

enum ArgonThemeCategory {
  dark('Dark'),
  light('Light'),
  seasonal('Seasonal'),
  artistic('Artistic');

  final String label;
  const ArgonThemeCategory(this.label);
}

class ArgonThemePresetInfo {
  final String id;
  final String settingName;
  final String displayName;
  final String subtitle;
  final ArgonThemeCategory category;
  final bool isLight;
  final String? pairedSettingName;
  final Color previewBackground;
  final Color previewCard;
  final Color previewText;
  final Color previewAccent;
  final Gradient previewGradient;
  final ArgonThemePattern pattern;
  final ArgonThemeData Function() builder;

  const ArgonThemePresetInfo({
    required this.id,
    required this.settingName,
    required this.displayName,
    required this.subtitle,
    required this.category,
    required this.isLight,
    this.pairedSettingName,
    required this.previewBackground,
    required this.previewCard,
    required this.previewText,
    required this.previewAccent,
    required this.previewGradient,
    required this.pattern,
    required this.builder,
  });

  void apply(AppSettings settings) {
    final wasPrism = settings.selectedDarkTheme == 'Prism Glass' ||
        settings.selectedLightTheme == 'Prism Glass Light';
    if (id == 'prism_glass' || id == 'prism_glass_light') {
      settings.setLiquidGlass(true);
      settings.setAppleFluidUiMode(true);
    } else if (wasPrism && settings.appleFluidUiMode) {
      settings.setAppleFluidUiMode(false);
    }
    if (isLight) {
      if (pairedSettingName != null) {
        settings.setSelectedDarkTheme(pairedSettingName!, switchToDarkMode: false);
      }
      settings.setSelectedLightTheme(settingName, switchToLightMode: true);
    } else {
      if (pairedSettingName != null) {
        settings.setSelectedLightTheme(pairedSettingName!, switchToLightMode: false);
      }
      settings.setSelectedDarkTheme(settingName, switchToDarkMode: true);
    }
  }
}

class ArgonThemeCatalog {
  static final List<ArgonThemePresetInfo> presets = [
    // --- DARK ---
    ArgonThemePresetInfo(
      id: 'neo_block',
      settingName: 'Neo Block',
      displayName: 'Neo Block',
      subtitle: 'Blocky Pop • Hard Shadows & Bold Borders',
      category: ArgonThemeCategory.artistic,
      isLight: false,
      pairedSettingName: 'White and Gold',
      previewBackground: const Color(0xFF0E0E11),
      previewCard: const Color(0xFF1A1A20),
      previewText: const Color(0xFFFFFFFF),
      previewAccent: const Color(0xFFF6D55C),
      previewGradient: const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF6B85FF), Color(0xFFF6D55C), Color(0xFF6EE7A8)],
      ),
      pattern: ArgonThemePattern.none,
      builder: () => ArgonThemeData.neoBlock(),
    ),
    ArgonThemePresetInfo(
      id: 'prism_glass',
      settingName: 'Prism Glass',
      displayName: 'Prism Glass',
      subtitle: 'Studio Glass • Obsidian & Coral',
      category: ArgonThemeCategory.dark,
      isLight: false,
      pairedSettingName: 'Prism Glass Light',
      previewBackground: const Color(0xFF0A0A0D),
      previewCard: const Color(0xFF1B1B24),
      previewText: const Color(0xFFFBFBFD),
      previewAccent: const Color(0xFFFA2D48),
      previewGradient: const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFFFF5E7E), Color(0xFFFA2D48), Color(0xFFC81E42)],
      ),
      pattern: ArgonThemePattern.none,
      builder: () => ArgonThemeData.prismGlass(),
    ),
    ArgonThemePresetInfo(
      id: 'aurora_dark',
      settingName: 'Aurora',
      displayName: 'Aurora',
      subtitle: 'Dark • Northern Lights & Stars',
      category: ArgonThemeCategory.dark,
      isLight: false,
      pairedSettingName: 'Aurora Light',
      previewBackground: ArgonColors.auroraDarkBgTop,
      previewCard: ArgonColors.auroraDarkSurfaceCard,
      previewText: ArgonColors.auroraDarkTextPrimary,
      previewAccent: ArgonColors.auroraTeal,
      previewGradient: ArgonColors.auroraDarkGradient,
      pattern: ArgonThemePattern.aurora,
      builder: () => ArgonThemeData.auroraDark(),
    ),
    ArgonThemePresetInfo(
      id: 'dark_ice',
      settingName: 'Dark (Ice-White)',
      displayName: 'Default Dark',
      subtitle: 'Dark • Charcoal & Ice-White',
      category: ArgonThemeCategory.dark,
      isLight: false,
      pairedSettingName: 'White and Gold',
      previewBackground: ArgonColors.background,
      previewCard: ArgonColors.surfaceCard,
      previewText: ArgonColors.textPrimary,
      previewAccent: ArgonColors.accentIce,
      previewGradient: ArgonColors.accentGradient,
      pattern: ArgonThemePattern.none,
      builder: () => ArgonThemeData.dark(isGold: false),
    ),
    ArgonThemePresetInfo(
      id: 'dark_gold',
      settingName: 'Dark (Gold)',
      displayName: 'Default Gold',
      subtitle: 'Dark • Rich Champagne Gold',
      category: ArgonThemeCategory.dark,
      isLight: false,
      pairedSettingName: 'White and Gold',
      previewBackground: ArgonColors.background,
      previewCard: ArgonColors.surfaceCard,
      previewText: ArgonColors.textPrimary,
      previewAccent: ArgonColors.gold,
      previewGradient: ArgonColors.goldGradient,
      pattern: ArgonThemePattern.none,
      builder: () => ArgonThemeData.dark(isGold: true),
    ),
    ArgonThemePresetInfo(
      id: 'ember_dark',
      settingName: 'Ember Dark',
      displayName: 'Ember Dark',
      subtitle: 'Dark • Coal & Warm Amber',
      category: ArgonThemeCategory.dark,
      isLight: false,
      pairedSettingName: 'Ember Light',
      previewBackground: ArgonColors.emberDarkBg,
      previewCard: ArgonColors.emberDarkCard,
      previewText: ArgonColors.emberDarkTextPrimary,
      previewAccent: ArgonColors.emberDarkAccent,
      previewGradient: const LinearGradient(
        colors: [ArgonColors.emberDarkAccent, ArgonColors.emberDarkSecondary],
      ),
      pattern: ArgonThemePattern.ember,
      builder: () => ArgonThemeData.emberDark(),
    ),
    ArgonThemePresetInfo(
      id: 'lagoon_dark',
      settingName: 'Lagoon Dark',
      displayName: 'Lagoon Dark',
      subtitle: 'Dark • Abyssal Teal & Aqua',
      category: ArgonThemeCategory.dark,
      isLight: false,
      pairedSettingName: 'Lagoon Light',
      previewBackground: ArgonColors.lagoonDarkBg,
      previewCard: ArgonColors.lagoonDarkCard,
      previewText: ArgonColors.lagoonDarkTextPrimary,
      previewAccent: ArgonColors.lagoonDarkAccent,
      previewGradient: const LinearGradient(
        colors: [ArgonColors.lagoonDarkAccent, ArgonColors.lagoonDarkSecondary],
      ),
      pattern: ArgonThemePattern.lagoon,
      builder: () => ArgonThemeData.lagoonDark(),
    ),
    ArgonThemePresetInfo(
      id: 'arctic_moss_dark',
      settingName: 'Arctic Moss Dark',
      displayName: 'Arctic Moss Dark',
      subtitle: 'Dark • Basalt & Tundra Sage',
      category: ArgonThemeCategory.dark,
      isLight: false,
      pairedSettingName: 'Arctic Moss Light',
      previewBackground: ArgonColors.arcticMossDarkBg,
      previewCard: ArgonColors.arcticMossDarkCard,
      previewText: ArgonColors.arcticMossDarkTextPrimary,
      previewAccent: ArgonColors.arcticMossDarkAccent,
      previewGradient: const LinearGradient(
        colors: [ArgonColors.arcticMossDarkSecondary, ArgonColors.arcticMossDarkAccent],
      ),
      pattern: ArgonThemePattern.arcticMoss,
      builder: () => ArgonThemeData.arcticMossDark(),
    ),
    ArgonThemePresetInfo(
      id: 'black_purple',
      settingName: 'Black and Purple',
      displayName: 'Black & Purple',
      subtitle: 'Dark • Deep Royal Violet',
      category: ArgonThemeCategory.dark,
      isLight: false,
      previewBackground: ArgonColors.purpleDarkBackground,
      previewCard: ArgonColors.purpleDarkSurfaceCard,
      previewText: ArgonColors.purpleDarkTextPrimary,
      previewAccent: ArgonColors.purpleAccent,
      previewGradient: ArgonColors.purpleGradient,
      pattern: ArgonThemePattern.none,
      builder: () => ArgonThemeData.blackAndPurple(),
    ),

    // --- LIGHT ---
    ArgonThemePresetInfo(
      id: 'prism_glass_light',
      settingName: 'Prism Glass Light',
      displayName: 'Prism Glass Light',
      subtitle: 'Studio Glass • Frosted Alabaster',
      category: ArgonThemeCategory.light,
      isLight: true,
      pairedSettingName: 'Prism Glass',
      previewBackground: const Color(0xFFF6F6FA),
      previewCard: const Color(0xFFFFFFFF),
      previewText: const Color(0xFF111116),
      previewAccent: const Color(0xFFE11D48),
      previewGradient: const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFFFB4B68), Color(0xFFE11D48), Color(0xFFBE123C)],
      ),
      pattern: ArgonThemePattern.none,
      builder: () => ArgonThemeData.prismGlassLight(),
    ),
    ArgonThemePresetInfo(
      id: 'aurora_light',
      settingName: 'Aurora Light',
      displayName: 'Aurora Light',
      subtitle: 'Light • Pale Teal & Seafoam',
      category: ArgonThemeCategory.light,
      isLight: true,
      pairedSettingName: 'Aurora',
      previewBackground: ArgonColors.auroraLightBg,
      previewCard: ArgonColors.auroraLightSurfaceCard,
      previewText: ArgonColors.auroraLightTextPrimary,
      previewAccent: ArgonColors.auroraLightAccent,
      previewGradient: ArgonColors.auroraLightGradient,
      pattern: ArgonThemePattern.aurora,
      builder: () => ArgonThemeData.auroraLight(),
    ),
    ArgonThemePresetInfo(
      id: 'ivory_gold',
      settingName: 'White and Gold',
      displayName: 'Default Light (Ivory)',
      subtitle: 'Light • Warm Ivory & Gold',
      category: ArgonThemeCategory.light,
      isLight: true,
      pairedSettingName: 'Dark (Gold)',
      previewBackground: ArgonColors.lightBackground,
      previewCard: ArgonColors.lightSurfaceCard,
      previewText: ArgonColors.lightTextPrimary,
      previewAccent: ArgonColors.goldAccent,
      previewGradient: ArgonColors.goldGradient,
      pattern: ArgonThemePattern.none,
      builder: () => ArgonThemeData.light(),
    ),
    ArgonThemePresetInfo(
      id: 'ember_light',
      settingName: 'Ember Light',
      displayName: 'Ember Light',
      subtitle: 'Light • Parchment & Terracotta',
      category: ArgonThemeCategory.light,
      isLight: true,
      pairedSettingName: 'Ember Dark',
      previewBackground: ArgonColors.emberLightBg,
      previewCard: ArgonColors.emberLightCard,
      previewText: ArgonColors.emberLightTextPrimary,
      previewAccent: ArgonColors.emberLightAccent,
      previewGradient: const LinearGradient(
        colors: [ArgonColors.emberLightAccent, ArgonColors.emberLightSecondary],
      ),
      pattern: ArgonThemePattern.ember,
      builder: () => ArgonThemeData.emberLight(),
    ),
    ArgonThemePresetInfo(
      id: 'lagoon_light',
      settingName: 'Lagoon Light',
      displayName: 'Lagoon Light',
      subtitle: 'Light • Clear Teal Mist',
      category: ArgonThemeCategory.light,
      isLight: true,
      pairedSettingName: 'Lagoon Dark',
      previewBackground: ArgonColors.lagoonLightBg,
      previewCard: ArgonColors.lagoonLightCard,
      previewText: ArgonColors.lagoonLightTextPrimary,
      previewAccent: ArgonColors.lagoonLightAccent,
      previewGradient: const LinearGradient(
        colors: [ArgonColors.lagoonLightAccent, ArgonColors.lagoonLightSecondary],
      ),
      pattern: ArgonThemePattern.lagoon,
      builder: () => ArgonThemeData.lagoonLight(),
    ),
    ArgonThemePresetInfo(
      id: 'arctic_moss_light',
      settingName: 'Arctic Moss Light',
      displayName: 'Arctic Moss Light',
      subtitle: 'Light • Frosted Grey & Moss',
      category: ArgonThemeCategory.light,
      isLight: true,
      pairedSettingName: 'Arctic Moss Dark',
      previewBackground: ArgonColors.arcticMossLightBg,
      previewCard: ArgonColors.arcticMossLightCard,
      previewText: ArgonColors.arcticMossLightTextPrimary,
      previewAccent: ArgonColors.arcticMossLightAccent,
      previewGradient: const LinearGradient(
        colors: [ArgonColors.arcticMossLightAccent, ArgonColors.arcticMossLightSecondary],
      ),
      pattern: ArgonThemePattern.arcticMoss,
      builder: () => ArgonThemeData.arcticMossLight(),
    ),
    ArgonThemePresetInfo(
      id: 'forest_green',
      settingName: 'White and Forest Green',
      displayName: 'Forest Green',
      subtitle: 'Light • Calm Botanical',
      category: ArgonThemeCategory.light,
      isLight: true,
      previewBackground: ArgonColors.forestGreenBackground,
      previewCard: ArgonColors.forestGreenSurfaceCard,
      previewText: ArgonColors.forestGreenTextPrimary,
      previewAccent: ArgonColors.forestGreen,
      previewGradient: ArgonColors.forestGreenGradient,
      pattern: ArgonThemePattern.none,
      builder: () => ArgonThemeData.whiteAndForestGreen(),
    ),
    ArgonThemePresetInfo(
      id: 'pure_minimal',
      settingName: 'Pure Minimal',
      displayName: 'Pure Minimal',
      subtitle: 'Light • Editorial Paper',
      category: ArgonThemeCategory.light,
      isLight: true,
      pairedSettingName: 'Dark (Ice-White)',
      previewBackground: const Color(0xFFFFFFFF),
      previewCard: const Color(0xFFF6F6F6),
      previewText: const Color(0xFF000000),
      previewAccent: const Color(0xFF000000),
      previewGradient: const LinearGradient(colors: [Color(0xFF000000), Color(0xFF262626)]),
      pattern: ArgonThemePattern.none,
      builder: () => ArgonThemeData.pureMinimal(),
    ),

    // --- SEASONAL ---
    ArgonThemePresetInfo(
      id: 'argon_festive',
      settingName: 'Argon Festive',
      displayName: 'Christmas (Argon Festive)',
      subtitle: 'Winter • Crimson, Snowfall & Pine',
      category: ArgonThemeCategory.seasonal,
      isLight: false,
      previewBackground: ArgonColors.festiveBackground,
      previewCard: ArgonColors.festiveSurfaceCard,
      previewText: ArgonColors.festiveTextPrimary,
      previewAccent: ArgonColors.festiveAccent,
      previewGradient: ArgonColors.festiveGradient,
      pattern: ArgonThemePattern.snow,
      builder: () => ArgonThemeData.argonFestive(),
    ),

    // --- ARTISTIC ---
    ArgonThemePresetInfo(
      id: 'nebula_dark',
      settingName: 'Nebula',
      displayName: 'Nebula',
      subtitle: 'Cosmic • Violet & Starfield',
      category: ArgonThemeCategory.artistic,
      isLight: false,
      previewBackground: ArgonColors.nebulaBg,
      previewCard: ArgonColors.nebulaCard,
      previewText: ArgonColors.nebulaTextPrimary,
      previewAccent: ArgonColors.nebulaAccent,
      previewGradient: const LinearGradient(
        colors: [ArgonColors.nebulaAccent, ArgonColors.nebulaSecondary],
      ),
      pattern: ArgonThemePattern.nebula,
      builder: () => ArgonThemeData.nebulaDark(),
    ),
    ArgonThemePresetInfo(
      id: 'riso_light',
      settingName: 'Riso',
      displayName: 'Riso',
      subtitle: 'Print • Halftone & Flat Inks',
      category: ArgonThemeCategory.artistic,
      isLight: true,
      pairedSettingName: 'Riso Night',
      previewBackground: ArgonColors.risoLightBg,
      previewCard: ArgonColors.risoLightCard,
      previewText: ArgonColors.risoLightTextPrimary,
      previewAccent: ArgonColors.risoLightAccent,
      previewGradient: const LinearGradient(
        colors: [ArgonColors.risoLightAccent, ArgonColors.risoLightSecondary],
      ),
      pattern: ArgonThemePattern.riso,
      builder: () => ArgonThemeData.risoLight(),
    ),
    ArgonThemePresetInfo(
      id: 'riso_night',
      settingName: 'Riso Night',
      displayName: 'Riso Night',
      subtitle: 'Print Dark • Neon Flat Inks',
      category: ArgonThemeCategory.artistic,
      isLight: false,
      pairedSettingName: 'Riso',
      previewBackground: ArgonColors.risoNightBg,
      previewCard: ArgonColors.risoNightCard,
      previewText: ArgonColors.risoNightTextPrimary,
      previewAccent: ArgonColors.risoNightAccent,
      previewGradient: const LinearGradient(
        colors: [ArgonColors.risoNightAccent, ArgonColors.risoNightSecondary],
      ),
      pattern: ArgonThemePattern.riso,
      builder: () => ArgonThemeData.risoNight(),
    ),
    ArgonThemePresetInfo(
      id: 'seigaiha_light',
      settingName: 'Seigaiha Light',
      displayName: 'Seigaiha Light',
      subtitle: 'Artistic • Indigo Wave Arcs',
      category: ArgonThemeCategory.artistic,
      isLight: true,
      pairedSettingName: 'Seigaiha Dark',
      previewBackground: ArgonColors.seigaihaLightBg,
      previewCard: ArgonColors.seigaihaLightCard,
      previewText: ArgonColors.seigaihaLightTextPrimary,
      previewAccent: ArgonColors.seigaihaLightAccent,
      previewGradient: const LinearGradient(
        colors: [ArgonColors.seigaihaLightAccent, ArgonColors.seigaihaLightSecondary],
      ),
      pattern: ArgonThemePattern.seigaiha,
      builder: () => ArgonThemeData.seigaihaLight(),
    ),
    ArgonThemePresetInfo(
      id: 'seigaiha_dark',
      settingName: 'Seigaiha Dark',
      displayName: 'Seigaiha Dark',
      subtitle: 'Artistic • Night Sea Waves',
      category: ArgonThemeCategory.artistic,
      isLight: false,
      pairedSettingName: 'Seigaiha Light',
      previewBackground: ArgonColors.seigaihaDarkBg,
      previewCard: ArgonColors.seigaihaDarkCard,
      previewText: ArgonColors.seigaihaDarkTextPrimary,
      previewAccent: ArgonColors.seigaihaDarkAccent,
      previewGradient: const LinearGradient(
        colors: [ArgonColors.seigaihaDarkAccent, ArgonColors.seigaihaDarkSecondary],
      ),
      pattern: ArgonThemePattern.seigaiha,
      builder: () => ArgonThemeData.seigaihaDark(),
    ),
    ArgonThemePresetInfo(
      id: 'chesterfield_dark',
      settingName: 'Chesterfield',
      displayName: 'Chesterfield',
      subtitle: 'Heritage • Tufted Oxblood & Brass',
      category: ArgonThemeCategory.artistic,
      isLight: false,
      previewBackground: ArgonColors.chesterfieldBg,
      previewCard: ArgonColors.chesterfieldCard,
      previewText: ArgonColors.chesterfieldTextPrimary,
      previewAccent: ArgonColors.chesterfieldAccent,
      previewGradient: const LinearGradient(
        colors: [ArgonColors.chesterfieldSecondary, ArgonColors.chesterfieldAccent],
      ),
      pattern: ArgonThemePattern.chesterfield,
      builder: () => ArgonThemeData.chesterfieldDark(),
    ),
    ArgonThemePresetInfo(
      id: 'royal_aurum',
      settingName: 'Royal Aurum',
      displayName: 'Royal Aurum',
      subtitle: 'Artistic • Velvet Wine & Gold',
      category: ArgonThemeCategory.artistic,
      isLight: false,
      previewBackground: ArgonColors.royalAurumBackground,
      previewCard: ArgonColors.royalAurumSurfaceCard,
      previewText: ArgonColors.royalAurumTextPrimary,
      previewAccent: ArgonColors.royalAurumAccent,
      previewGradient: ArgonColors.royalAurumGradient,
      pattern: ArgonThemePattern.none,
      builder: () => ArgonThemeData.royalAurum(),
    ),
    ArgonThemePresetInfo(
      id: 'obsidian_bloom',
      settingName: 'Obsidian Bloom',
      displayName: 'Obsidian Bloom',
      subtitle: 'Artistic • Dark Forest Botanical',
      category: ArgonThemeCategory.artistic,
      isLight: false,
      previewBackground: ArgonColors.obsidianBloomBackground,
      previewCard: ArgonColors.obsidianBloomSurfaceCard,
      previewText: ArgonColors.obsidianBloomTextPrimary,
      previewAccent: ArgonColors.obsidianBloomAccent,
      previewGradient: ArgonColors.obsidianBloomGradient,
      pattern: ArgonThemePattern.none,
      builder: () => ArgonThemeData.obsidianBloom(),
    ),
  ];

  static List<String> get darkDropdownNames =>
      presets.where((p) => !p.isLight).map((p) => p.settingName).toList();

  static List<String> get lightDropdownNames =>
      presets.where((p) => p.isLight).map((p) => p.settingName).toList();

  static List<ArgonCustomThemeDefinition> loadCustomThemes(AppSettings settings) {
    final out = <ArgonCustomThemeDefinition>[];
    for (final raw in settings.customThemesJson) {
      try {
        out.add(ArgonCustomThemeDefinition.fromJsonString(raw));
      } catch (_) {}
    }
    return out;
  }

  static void saveCustomTheme(AppSettings settings, ArgonCustomThemeDefinition def) {
    final existing = loadCustomThemes(settings);
    final idx = existing.indexWhere((e) => e.id == def.id);
    if (idx >= 0) {
      existing[idx] = def;
    } else {
      existing.add(def);
    }
    settings.setCustomThemesJson(existing.map((e) => e.toJsonString()).toList());
  }

  static void deleteCustomTheme(AppSettings settings, String id) {
    final existing = loadCustomThemes(settings)..removeWhere((e) => e.id == id);
    if (settings.activeCustomThemeId == id) {
      settings.setActiveCustomThemeId(null);
    }
    settings.setCustomThemesJson(existing.map((e) => e.toJsonString()).toList());
  }
}
