import 'package:flutter/material.dart';
import 'argon_theme.dart';
import 'dynamic_theme_service.dart';

/// Per-album / per-artist atmospheric color palette inspired by the Apple Music
/// editorial screen while staying cohesive with ArgonMusic's active theme.
///
/// Every distinct album or artist resolves deterministically to a curated mood
/// (Obsidian Black, Light Sky Blue, Ice Cyan, Midnight Cobalt, Crimson Wine,
/// Emerald Forest, Royal Plum, Warm Espresso, Ocean Teal, Dusty Rose, etc.)
/// with WCAG-checked contrast for both Dark and Light app themes.
class CollectionPalette {
  final String name;
  final Color heroTop;
  final Color heroMid;
  final Color background;
  final Color surfaceElevated;
  final Color textPrimary;
  final Color textSecondary;
  final Color textMuted;
  final Color playButtonBg;
  final Color playButtonFg;
  final Color secondaryButtonBg;
  final Color secondaryButtonFg;
  final Color overlayButtonBg;
  final Color overlayButtonFg;
  final Color divider;
  final Color accentHighlight;

  const CollectionPalette({
    required this.name,
    required this.heroTop,
    required this.heroMid,
    required this.background,
    required this.surfaceElevated,
    required this.textPrimary,
    required this.textSecondary,
    required this.textMuted,
    required this.playButtonBg,
    required this.playButtonFg,
    required this.secondaryButtonBg,
    required this.secondaryButtonFg,
    required this.overlayButtonBg,
    required this.overlayButtonFg,
    required this.divider,
    required this.accentHighlight,
  });

  /// Curated dark-mode mood seeds: Obsidian Black, Light Blue, Ice Blue, and more.
  static const List<({String name, Color top, Color mid, Color base, Color accent})> _darkSeeds = [
    (
      name: 'Obsidian Black',
      top: Color(0xFF232226),
      mid: Color(0xFF171619),
      base: Color(0xFF101012),
      accent: Color(0xFFF5ECEC),
    ),
    (
      name: 'Light Sky Blue',
      top: Color(0xFF5D9FD6),
      mid: Color(0xFF2D5F8A),
      base: Color(0xFF16324B),
      accent: Color(0xFF93C5FD),
    ),
    (
      name: 'Ice Cyan Blue',
      top: Color(0xFF53A8C7),
      mid: Color(0xFF255B73),
      base: Color(0xFF122F3D),
      accent: Color(0xFF7DD3FC),
    ),
    (
      name: 'Midnight Cobalt',
      top: Color(0xFF4263A6),
      mid: Color(0xFF213461),
      base: Color(0xFF111C36),
      accent: Color(0xFF93B4F5),
    ),
    (
      name: 'Crimson Wine',
      top: Color(0xFF8C3242),
      mid: Color(0xFF491822),
      base: Color(0xFF230C11),
      accent: Color(0xFFFCA5A5),
    ),
    (
      name: 'Emerald Forest',
      top: Color(0xFF2E7A5E),
      mid: Color(0xFF194435),
      base: Color(0xFF0D241C),
      accent: Color(0xFF6EE7B7),
    ),
    (
      name: 'Royal Plum',
      top: Color(0xFF6E4B9E),
      mid: Color(0xFF392657),
      base: Color(0xFF1D132E),
      accent: Color(0xFFD8B4FE),
    ),
    (
      name: 'Warm Espresso',
      top: Color(0xFF7A563E),
      mid: Color(0xFF3E2B1E),
      base: Color(0xFF1F150F),
      accent: Color(0xFFFCD34D),
    ),
    (
      name: 'Dusty Rose',
      top: Color(0xFF995169),
      mid: Color(0xFF4E2735),
      base: Color(0xFF27131A),
      accent: Color(0xFFF9A8D4),
    ),
    (
      name: 'Ocean Teal',
      top: Color(0xFF2B7C88),
      mid: Color(0xFF17454D),
      base: Color(0xFF0C2429),
      accent: Color(0xFF5EEAD4),
    ),
    (
      name: 'Charcoal Slate',
      top: Color(0xFF444D5E),
      mid: Color(0xFF232833),
      base: Color(0xFF13161C),
      accent: Color(0xFFCBD5E1),
    ),
    (
      name: 'Golden Ochre',
      top: Color(0xFF8F6F2D),
      mid: Color(0xFF4B3A17),
      base: Color(0xFF241B0B),
      accent: Color(0xFFFDE68A),
    ),
    (
      name: 'Indigo Dusk',
      top: Color(0xFF4F468C),
      mid: Color(0xFF29234D),
      base: Color(0xFF141129),
      accent: Color(0xFFA5B4FC),
    ),
    (
      name: 'Sage Olive',
      top: Color(0xFF5A6E48),
      mid: Color(0xFF2E3A24),
      base: Color(0xFF171E12),
      accent: Color(0xFFBEF264),
    ),
  ];

  /// Deterministic FNV-1a style hash so the same album/artist consistently
  /// picks the exact same curated palette across sessions and platforms.
  static int _stableHash(String key) {
    var hash = 0x811c9dc5;
    final normalized = key.trim().toLowerCase();
    for (int i = 0; i < normalized.length; i++) {
      hash ^= normalized.codeUnitAt(i);
      hash = (hash * 0x01000193) & 0x7fffffff;
    }
    return hash;
  }

  /// Resolves a curated palette for an album, artist, or playlist.
  /// Harmonizes softly with [theme] (dark vs light mode, plus subtle tinting
  /// toward the active app background at the very bottom so it fits cleanly).
  static CollectionPalette resolve({
    required String key,
    required ArgonThemeData theme,
    Color? artworkTint,
  }) {
    final seed = _darkSeeds[_stableHash(key.isEmpty ? 'argon' : key) % _darkSeeds.length];

    if (theme.isLight) {
      // Soft, airy editorial wash harmonized with Argon's Light Theme + real artwork color
      final tintSeed = artworkTint ?? seed.top;
      final pastelBase = Color.lerp(theme.background, tintSeed, 0.15)!;
      final pastelMid = Color.lerp(theme.background, tintSeed, 0.26)!;
      final pastelTop = Color.lerp(theme.background, tintSeed, 0.40)!;
      final safeAccent = DynamicThemeService.ensureWcagContrast(
        artworkTint != null
            ? HSLColor.fromColor(artworkTint).withLightness(0.32).toColor()
            : seed.mid,
        pastelBase,
        minRatio: 4.5,
      );

      return CollectionPalette(
        name: artworkTint != null ? 'Artwork Dynamic' : seed.name,
        heroTop: pastelTop,
        heroMid: pastelMid,
        background: pastelBase,
        surfaceElevated: Colors.black.withValues(alpha: 0.06),
        textPrimary: const Color(0xFF141418),
        textSecondary: const Color(0xFF42434A),
        textMuted: const Color(0xFF6B6D76),
        playButtonBg: const Color(0xFF18181C),
        playButtonFg: Colors.white,
        secondaryButtonBg: Colors.black.withValues(alpha: 0.08),
        secondaryButtonFg: const Color(0xFF141418),
        overlayButtonBg: Colors.white.withValues(alpha: 0.72),
        overlayButtonFg: const Color(0xFF141418),
        divider: Colors.black.withValues(alpha: 0.09),
        accentHighlight: safeAccent,
      );
    }

    // Dark mode: when real artwork dominant color is available, build an Apple Music / Dial
    // full-bleed atmospheric gradient directly from that cover art hue.
    Color top = seed.top;
    Color mid = seed.mid;
    Color base = Color.lerp(seed.base, theme.background, 0.22)!;
    Color accent = seed.accent;

    if (artworkTint != null) {
      final hsl = HSLColor.fromColor(artworkTint);
      top = hsl.withSaturation((hsl.saturation * 1.05).clamp(0.22, 0.72)).withLightness(0.34).toColor();
      mid = hsl.withSaturation((hsl.saturation * 0.95).clamp(0.18, 0.65)).withLightness(0.19).toColor();
      base = Color.lerp(
        hsl.withSaturation((hsl.saturation * 0.85).clamp(0.14, 0.55)).withLightness(0.10).toColor(),
        theme.background,
        0.18,
      )!;
      accent = hsl.withSaturation((hsl.saturation * 1.15).clamp(0.35, 0.88)).withLightness(0.74).toColor();
    }

    final safeAccent = DynamicThemeService.ensureWcagContrast(
      accent,
      base,
      minRatio: 3.5,
    );

    return CollectionPalette(
      name: seed.name,
      heroTop: top,
      heroMid: mid,
      background: base,
      surfaceElevated: Colors.white.withValues(alpha: 0.11),
      textPrimary: Colors.white,
      textSecondary: Colors.white.withValues(alpha: 0.78),
      textMuted: Colors.white.withValues(alpha: 0.56),
      playButtonBg: const Color(0xFFF6EFEF),
      playButtonFg: const Color(0xFF141416),
      secondaryButtonBg: Colors.white.withValues(alpha: 0.14),
      secondaryButtonFg: Colors.white,
      overlayButtonBg: Colors.black.withValues(alpha: 0.42),
      overlayButtonFg: Colors.white,
      divider: Colors.white.withValues(alpha: 0.10),
      accentHighlight: safeAccent,
    );
  }
}
