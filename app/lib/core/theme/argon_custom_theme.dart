import 'dart:convert';
import 'package:flutter/material.dart';
import 'argon_theme.dart';
import 'dynamic_theme_service.dart';

/// Optional procedural or shader atmospheric backdrop pattern for a theme.
enum ArgonThemePattern {
  none,
  aurora,
  snow,
  ember,
  lagoon,
  arcticMoss,
  nebula,
  riso,
  seigaiha,
  chesterfield;

  static ArgonThemePattern fromString(String? raw) {
    final normalized = (raw ?? 'none').trim().toLowerCase();
    for (final value in ArgonThemePattern.values) {
      if (value.name.toLowerCase() == normalized) return value;
    }
    if (normalized == 'arctic_moss' || normalized == 'moss') return ArgonThemePattern.arcticMoss;
    if (normalized == 'christmas' || normalized == 'festive') return ArgonThemePattern.snow;
    return ArgonThemePattern.none;
  }
}

/// Summary of WCAG 2.1 AA contrast checks for a resolved [ArgonThemeData].
class ArgonThemeContrastReport {
  final String themeId;
  final double primaryOnBackground;
  final double primaryOnCard;
  final double secondaryOnBackground;
  final double secondaryOnCard;
  final double mutedOnCard;
  final double playIconOnPlayButton;
  final double accentOnBackground;

  const ArgonThemeContrastReport({
    required this.themeId,
    required this.primaryOnBackground,
    required this.primaryOnCard,
    required this.secondaryOnBackground,
    required this.secondaryOnCard,
    required this.mutedOnCard,
    required this.playIconOnPlayButton,
    required this.accentOnBackground,
  });

  bool get passesWcagAa =>
      primaryOnBackground >= 4.5 &&
      primaryOnCard >= 4.5 &&
      secondaryOnBackground >= 4.5 &&
      secondaryOnCard >= 4.5 &&
      mutedOnCard >= 3.0 &&
      playIconOnPlayButton >= 4.5 &&
      accentOnBackground >= 3.0;
}

/// Inspects and automatically repairs any theme whose text/foreground contrast
/// falls below WCAG 2.1 AA thresholds.
class ArgonThemeContrastChecker {
  static ArgonThemeContrastReport evaluate(ArgonThemeData theme) {
    final playButtonBg = theme.playButtonBackground is LinearGradient
        ? (theme.playButtonBackground as LinearGradient).colors.first
        : theme.accent;

    return ArgonThemeContrastReport(
      themeId: theme.themeId,
      primaryOnBackground: DynamicThemeService.contrastRatio(theme.textPrimary, theme.background),
      primaryOnCard: DynamicThemeService.contrastRatio(theme.textPrimary, theme.surfaceCard),
      secondaryOnBackground:
          DynamicThemeService.contrastRatio(theme.textSecondary, theme.background),
      secondaryOnCard: DynamicThemeService.contrastRatio(theme.textSecondary, theme.surfaceCard),
      mutedOnCard: DynamicThemeService.contrastRatio(theme.textMuted, theme.surfaceCard),
      playIconOnPlayButton:
          DynamicThemeService.contrastRatio(theme.playButtonForeground, playButtonBg),
      accentOnBackground: DynamicThemeService.contrastRatio(theme.accent, theme.background),
    );
  }

  /// Ensures all primary, secondary, muted, play-button, badge, and nav text tokens
  /// meet WCAG AA contrast across background and card surfaces without altering theme mood.
  static ArgonThemeData enforceWcagAa(ArgonThemeData theme) {
    final fixedPrimary = _fixAgainstPair(
      theme.textPrimary,
      theme.background,
      theme.surfaceCard,
      minRatio: 7.0,
    );
    final fixedSecondary = _fixAgainstPair(
      theme.textSecondary,
      theme.background,
      theme.surfaceCard,
      minRatio: 4.5,
    );
    final fixedMuted = _fixAgainstPair(
      theme.textMuted,
      theme.background,
      theme.surfaceCard,
      minRatio: 3.2,
    );

    final fixedAccent = DynamicThemeService.ensureWcagContrast(
      theme.accent,
      theme.background,
      minRatio: 3.2,
    );
    final fixedSecondaryAccent = DynamicThemeService.ensureWcagContrast(
      theme.secondaryAccent,
      theme.background,
      minRatio: 3.0,
    );

    final playStop = theme.playButtonBackground is LinearGradient
        ? (theme.playButtonBackground as LinearGradient).colors.first
        : fixedAccent;
    final fixedPlayFg = _bestBinaryForeground(playStop, preferred: theme.playButtonForeground);

    final fixedNavText = DynamicThemeService.ensureWcagContrast(
      theme.navSelectedText,
      theme.surfaceCard,
      minRatio: 4.5,
    );
    final fixedBadgeText = DynamicThemeService.ensureWcagContrast(
      theme.badgeText,
      theme.surfaceCard,
      minRatio: 4.5,
    );

    return ArgonThemeData(
      themeId: theme.themeId,
      patternId: theme.patternId,
      isLight: theme.isLight,
      isGoldAccent: theme.isGoldAccent,
      background: theme.background,
      backgroundSecondary: theme.backgroundSecondary,
      surfaceCard: theme.surfaceCard,
      surfaceElevated: theme.surfaceElevated,
      surfaceSolid: theme.surfaceSolid,
      textPrimary: fixedPrimary,
      textSecondary: fixedSecondary,
      textMuted: fixedMuted,
      accent: fixedAccent,
      secondaryAccent: fixedSecondaryAccent,
      accentGradient: theme.accentGradient,
      borderLight: theme.borderLight,
      borderSubtle: theme.borderSubtle,
      specularHighlight: theme.specularHighlight,
      dividerColor: theme.dividerColor,
      warning: theme.warning,
      mintGreen: theme.mintGreen,
      albumGlowColor: theme.albumGlowColor,
      notificationColor: theme.notificationColor,
      glassBaseFill: theme.glassBaseFill,
      glassShadowColor: theme.glassShadowColor,
      playButtonForeground: fixedPlayFg,
      playButtonBackground: theme.playButtonBackground,
      sliderActiveTrack: theme.sliderActiveTrack,
      sliderInactiveTrack: theme.sliderInactiveTrack,
      sliderThumb: theme.sliderThumb,
      navSelectedBackground: theme.navSelectedBackground,
      navSelectedBorder: theme.navSelectedBorder,
      navSelectedIcon: fixedNavText,
      navSelectedText: fixedNavText,
      badgeBackground: theme.badgeBackground,
      badgeBorder: theme.badgeBorder,
      badgeText: fixedBadgeText,
      switchActiveColor: fixedAccent,
      logoBackground: theme.logoBackground,
      logoForeground: _bestBinaryForeground(theme.logoBackground, preferred: theme.logoForeground),
    );
  }

  static Color _fixAgainstPair(
    Color fg,
    Color bgA,
    Color bgB, {
    required double minRatio,
  }) {
    final c1 = DynamicThemeService.ensureWcagContrast(fg, bgA, minRatio: minRatio);
    if (DynamicThemeService.contrastRatio(c1, bgB) >= minRatio) return c1;
    final c2 = DynamicThemeService.ensureWcagContrast(c1, bgB, minRatio: minRatio);
    if (DynamicThemeService.contrastRatio(c2, bgA) >= minRatio) return c2;
    return _bestBinaryForeground(bgB);
  }

  static Color _bestBinaryForeground(Color bg, {Color? preferred}) {
    if (preferred != null && DynamicThemeService.contrastRatio(preferred, bg) >= 4.5) {
      return preferred;
    }
    const nearBlack = Color(0xFF0A0D14);
    const nearWhite = Color(0xFFFDFEFE);
    final blackRatio = DynamicThemeService.contrastRatio(nearBlack, bg);
    final whiteRatio = DynamicThemeService.contrastRatio(nearWhite, bg);
    return blackRatio >= whiteRatio ? nearBlack : nearWhite;
  }
}

/// Original ArgonMusic Custom Theme JSON specification (`schema_version: 1`).
class ArgonCustomThemeDefinition {
  static const int currentSchemaVersion = 1;

  final String id;
  final String name;
  final String author;
  final bool isLight;
  final ArgonThemePattern pattern;
  final Color background;
  final Color backgroundSecondary;
  final Color surfaceCard;
  final Color surfaceElevated;
  final Color textPrimary;
  final Color textSecondary;
  final Color textMuted;
  final Color accent;
  final Color secondaryAccent;

  const ArgonCustomThemeDefinition({
    required this.id,
    required this.name,
    this.author = 'Custom User',
    required this.isLight,
    this.pattern = ArgonThemePattern.none,
    required this.background,
    required this.backgroundSecondary,
    required this.surfaceCard,
    required this.surfaceElevated,
    required this.textPrimary,
    required this.textSecondary,
    required this.textMuted,
    required this.accent,
    required this.secondaryAccent,
  });

  ArgonCustomThemeDefinition copyWith({
    String? id,
    String? name,
    String? author,
    bool? isLight,
    ArgonThemePattern? pattern,
    Color? background,
    Color? backgroundSecondary,
    Color? surfaceCard,
    Color? surfaceElevated,
    Color? textPrimary,
    Color? textSecondary,
    Color? textMuted,
    Color? accent,
    Color? secondaryAccent,
  }) {
    return ArgonCustomThemeDefinition(
      id: id ?? this.id,
      name: name ?? this.name,
      author: author ?? this.author,
      isLight: isLight ?? this.isLight,
      pattern: pattern ?? this.pattern,
      background: background ?? this.background,
      backgroundSecondary: backgroundSecondary ?? this.backgroundSecondary,
      surfaceCard: surfaceCard ?? this.surfaceCard,
      surfaceElevated: surfaceElevated ?? this.surfaceElevated,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      textMuted: textMuted ?? this.textMuted,
      accent: accent ?? this.accent,
      secondaryAccent: secondaryAccent ?? this.secondaryAccent,
    );
  }

  static String colorToHex(Color color) {
    final argb = color.toARGB32();
    final rgb = argb & 0x00FFFFFF;
    return '#${rgb.toRadixString(16).padLeft(6, '0').toUpperCase()}';
  }

  static Color parseHexColor(String raw) {
    var clean = raw.trim().replaceFirst('#', '');
    if (clean.startsWith('0x') || clean.startsWith('0X')) {
      clean = clean.substring(2);
    }
    if (clean.length == 6) {
      clean = 'FF$clean';
    }
    if (clean.length != 8) {
      throw FormatException('Invalid hex color "$raw". Expected #RRGGBB or #AARRGGBB.');
    }
    final parsed = int.tryParse(clean, radix: 16);
    if (parsed == null) {
      throw FormatException('Invalid hex digits in color "$raw".');
    }
    return Color(parsed);
  }

  Map<String, dynamic> toJson() {
    return {
      'schema_version': currentSchemaVersion,
      'id': id,
      'name': name,
      'author': author,
      'mode': isLight ? 'light' : 'dark',
      'pattern': pattern.name,
      'colors': {
        'background': colorToHex(background),
        'background_secondary': colorToHex(backgroundSecondary),
        'surface_card': colorToHex(surfaceCard),
        'surface_elevated': colorToHex(surfaceElevated),
        'text_primary': colorToHex(textPrimary),
        'text_secondary': colorToHex(textSecondary),
        'text_muted': colorToHex(textMuted),
        'accent': colorToHex(accent),
        'secondary_accent': colorToHex(secondaryAccent),
      },
    };
  }

  String toJsonString() => const JsonEncoder.withIndent('  ').convert(toJson());

  static ArgonCustomThemeDefinition fromJson(Map<String, dynamic> map) {
    final colors = map['colors'];
    if (colors is! Map) {
      throw const FormatException('Custom theme JSON is missing a "colors" object.');
    }

    Color reqColor(String key) {
      final raw = colors[key];
      if (raw is! String || raw.trim().isEmpty) {
        throw FormatException('Custom theme JSON is missing colors.$key.');
      }
      return parseHexColor(raw);
    }

    Color optColor(String key, Color fallback) {
      final raw = colors[key];
      if (raw is! String || raw.trim().isEmpty) return fallback;
      return parseHexColor(raw);
    }

    final rawName = (map['name']?.toString() ?? '').trim();
    if (rawName.isEmpty) {
      throw const FormatException('Custom theme JSON must specify a non-empty "name".');
    }

    final bg = reqColor('background');
    final inferredLight = DynamicThemeService.calculateLuminance(bg) > 0.45;
    final modeStr = map['mode']?.toString().toLowerCase();
    final isLight = modeStr == 'light'
        ? true
        : (modeStr == 'dark' ? false : (map['is_light'] as bool? ?? inferredLight));

    final cardFallback = Color.lerp(bg, isLight ? Colors.white : Colors.white, isLight ? 0.4 : 0.06)!;
    final elevatedFallback = Color.lerp(cardFallback, isLight ? Colors.black : Colors.white, isLight ? 0.04 : 0.06)!;
    final accent = reqColor('accent');
    final secAccent = optColor('secondary_accent', accent);

    final idRaw = (map['id']?.toString() ?? '').trim();
    final slug = rawName.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '_');
    final id = idRaw.isNotEmpty
        ? idRaw
        : 'custom_${slug}_${DateTime.now().millisecondsSinceEpoch}';

    return ArgonCustomThemeDefinition(
      id: id,
      name: rawName,
      author: (map['author']?.toString() ?? 'Custom User').trim(),
      isLight: isLight,
      pattern: ArgonThemePattern.fromString(map['pattern']?.toString()),
      background: bg,
      backgroundSecondary: optColor('background_secondary', bg),
      surfaceCard: optColor('surface_card', cardFallback),
      surfaceElevated: optColor('surface_elevated', elevatedFallback),
      textPrimary: optColor('text_primary', isLight ? const Color(0xFF14181F) : const Color(0xFFF6F8FC)),
      textSecondary: optColor('text_secondary', isLight ? const Color(0xFF475060) : const Color(0xFFB4C0D4)),
      textMuted: optColor('text_muted', isLight ? const Color(0xFF5D6778) : const Color(0xFF8392AA)),
      accent: accent,
      secondaryAccent: secAccent,
    );
  }

  static ArgonCustomThemeDefinition fromJsonString(String jsonStr) {
    final decoded = jsonDecode(jsonStr);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Custom theme JSON must be a JSON object.');
    }
    return fromJson(decoded);
  }

  static ArgonCustomThemeDefinition fromExistingTheme({
    required ArgonThemeData theme,
    required String name,
    ArgonThemePattern pattern = ArgonThemePattern.none,
  }) {
    return ArgonCustomThemeDefinition(
      id: 'custom_${name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '_')}_${DateTime.now().millisecondsSinceEpoch}',
      name: name,
      isLight: theme.isLight,
      pattern: pattern,
      background: theme.background,
      backgroundSecondary: theme.backgroundSecondary,
      surfaceCard: theme.surfaceCard,
      surfaceElevated: theme.surfaceElevated,
      textPrimary: theme.textPrimary,
      textSecondary: theme.textSecondary,
      textMuted: theme.textMuted,
      accent: theme.accent,
      secondaryAccent: theme.secondaryAccent,
    );
  }

  /// Converts the custom definition into a WCAG AA-verified [ArgonThemeData].
  ArgonThemeData toArgonThemeData({Color? customAccentOverride}) {
    final effAccent = customAccentOverride ?? accent;
    final grad = LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [effAccent, secondaryAccent],
    );

    final raw = ArgonThemeData(
      themeId: id,
      patternId: pattern.name,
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
      accent: effAccent,
      secondaryAccent: secondaryAccent,
      accentGradient: grad,
      borderLight: effAccent.withValues(alpha: isLight ? 0.30 : 0.34),
      borderSubtle: effAccent.withValues(alpha: isLight ? 0.16 : 0.18),
      specularHighlight: isLight ? const Color(0x70FFFFFF) : const Color(0x45FFFFFF),
      dividerColor: isLight ? Colors.black.withValues(alpha: 0.10) : Colors.white.withValues(alpha: 0.10),
      warning: const Color(0xFFF59E0B),
      mintGreen: effAccent,
      albumGlowColor: effAccent,
      notificationColor: surfaceElevated,
      glassBaseFill: surfaceCard.withValues(alpha: isLight ? 0.90 : 0.84),
      glassShadowColor: isLight ? const Color(0x160F172A) : Colors.black.withValues(alpha: 0.45),
      playButtonForeground: isLight ? Colors.white : const Color(0xFF0A0D14),
      playButtonBackground: grad,
      sliderActiveTrack: effAccent,
      sliderInactiveTrack: isLight ? Colors.black12 : Colors.white12,
      sliderThumb: effAccent,
      navSelectedBackground: effAccent.withValues(alpha: isLight ? 0.14 : 0.16),
      navSelectedBorder: effAccent.withValues(alpha: 0.40),
      navSelectedIcon: effAccent,
      navSelectedText: effAccent,
      badgeBackground: effAccent.withValues(alpha: isLight ? 0.14 : 0.18),
      badgeBorder: effAccent.withValues(alpha: 0.38),
      badgeText: effAccent,
      switchActiveColor: effAccent,
      logoBackground: effAccent,
      logoForeground: isLight ? Colors.white : const Color(0xFF0A0D14),
    );

    return ArgonThemeContrastChecker.enforceWcagAa(raw);
  }
}
