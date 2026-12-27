import 'package:flutter/material.dart';
import 'argon_theme.dart';

/// ArgonMusic Typography System (v3.9.2 Overhaul)
///
/// Pairs a distinctive high-contrast display serif (`displayFontFamily`) for
/// page titles, hero headlines, and section headings with a clean modern
/// sans-serif (`fontFamily`) for track rows, controls, and metadata — with
/// consistent weights, generous line-height breathing room, and tabular figures
/// for timecodes and audio telemetry.
class ArgonTypography {
  /// Clean sans-serif stack for UI content, metadata, buttons, and track lists.
  static const String fontFamily = 'Segoe UI';

  /// Distinctive display serif stack for page headings, hero titles, and editorial spreads.
  static const String displayFontFamily = 'Georgia';

  static const List<String> globalFontFallback = [
    'Inter',
    'Roboto',
    'Noto Sans',
    'Noto Sans Devanagari',
    'Noto Sans Gurmukhi',
    'Noto Sans Tamil',
    'Noto Naskh Arabic',
    'Nirmala UI',
  ];

  static const List<String> displayFontFallback = [
    'Georgia',
    'Noto Serif',
    'Cambria',
    'Times New Roman',
    'serif',
    'Noto Sans Devanagari',
    'Noto Sans Gurmukhi',
    'Noto Sans Tamil',
    'Noto Naskh Arabic',
  ];

  /// Page & Hero headline — distinctive display serif, generous presence.
  static const TextStyle heroTitle = TextStyle(
    fontFamily: displayFontFamily,
    fontFamilyFallback: displayFontFallback,
    fontSize: 34,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.8,
    height: 1.14,
  );

  /// Editorial magazine feature headline (for Editorial Studio hero spreads).
  static const TextStyle editorialHeadline = TextStyle(
    fontFamily: displayFontFamily,
    fontFamilyFallback: displayFontFallback,
    fontSize: 40,
    fontWeight: FontWeight.w700,
    letterSpacing: -1.1,
    height: 1.08,
  );

  /// Section / Shelf heading — distinctive display serif with tight editorial rhythm.
  static const TextStyle sectionTitle = TextStyle(
    fontFamily: displayFontFamily,
    fontFamilyFallback: displayFontFallback,
    fontSize: 23,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.35,
    height: 1.22,
  );

  /// Subtle uppercase kicker / eyebrow label above headings.
  static const TextStyle kicker = TextStyle(
    fontFamily: fontFamily,
    fontFamilyFallback: globalFontFallback,
    fontSize: 10.5,
    fontWeight: FontWeight.w700,
    letterSpacing: 2.1,
    height: 1.3,
  );

  /// Card & dialog titles — crisp medium-semibold sans-serif.
  static const TextStyle cardTitle = TextStyle(
    fontFamily: fontFamily,
    fontFamilyFallback: globalFontFallback,
    fontSize: 15,
    fontWeight: FontWeight.w600,
    letterSpacing: -0.15,
    height: 1.3,
  );

  /// Track title in queues, lists, and players.
  static const TextStyle trackTitle = TextStyle(
    fontFamily: fontFamily,
    fontFamilyFallback: globalFontFallback,
    fontSize: 14.5,
    fontWeight: FontWeight.w600,
    letterSpacing: -0.1,
    height: 1.3,
  );

  /// Artist / secondary track metadata.
  static const TextStyle trackArtist = TextStyle(
    fontFamily: fontFamily,
    fontFamilyFallback: globalFontFallback,
    fontSize: 12.5,
    fontWeight: FontWeight.w400,
    letterSpacing: 0.05,
    height: 1.36,
  );

  /// Body copy with relaxed editorial breathing room.
  static const TextStyle body = TextStyle(
    fontFamily: fontFamily,
    fontFamilyFallback: globalFontFallback,
    fontSize: 13.5,
    fontWeight: FontWeight.w400,
    letterSpacing: 0.05,
    height: 1.48,
  );

  /// Secondary labels, timestamps, and metadata captions.
  static const TextStyle caption = TextStyle(
    fontFamily: fontFamily,
    fontFamilyFallback: globalFontFallback,
    fontSize: 11.5,
    fontWeight: FontWeight.w500,
    letterSpacing: 0.15,
    height: 1.36,
  );

  /// Monospace-aligned tabular figures for playback timecodes & bitrates (prevents jitter).
  static const TextStyle timecode = TextStyle(
    fontFamily: fontFamily,
    fontFamilyFallback: globalFontFallback,
    fontSize: 11.5,
    fontWeight: FontWeight.w600,
    letterSpacing: 0.3,
    height: 1.2,
    fontFeatures: [FontFeature.tabularFigures()],
  );

  /// Micro-badges & quality tags.
  static const TextStyle badge = TextStyle(
    fontFamily: fontFamily,
    fontFamilyFallback: globalFontFallback,
    fontSize: 10.5,
    fontWeight: FontWeight.w700,
    letterSpacing: 0.65,
    height: 1.2,
  );

  // Ergonomic aliases matching Material 3 type hierarchy
  static const TextStyle titleLarge = sectionTitle;
  static const TextStyle titleMedium = cardTitle;
  static const TextStyle bodyMedium = body;
  static const TextStyle bodySmall = caption;

  // Theme-aware helpers
  static TextStyle heroTitleOf(BuildContext context) =>
      heroTitle.copyWith(color: ArgonTheme.of(context).textPrimary);

  static TextStyle editorialHeadlineOf(BuildContext context) =>
      editorialHeadline.copyWith(color: ArgonTheme.of(context).textPrimary);

  static TextStyle sectionTitleOf(BuildContext context) =>
      sectionTitle.copyWith(color: ArgonTheme.of(context).textPrimary);

  static TextStyle kickerOf(BuildContext context) =>
      kicker.copyWith(color: ArgonTheme.of(context).accent);

  static TextStyle cardTitleOf(BuildContext context) =>
      cardTitle.copyWith(color: ArgonTheme.of(context).textPrimary);

  static TextStyle trackTitleOf(BuildContext context) =>
      trackTitle.copyWith(color: ArgonTheme.of(context).textPrimary);

  static TextStyle trackArtistOf(BuildContext context) =>
      trackArtist.copyWith(color: ArgonTheme.of(context).textSecondary);

  static TextStyle bodyOf(BuildContext context) =>
      body.copyWith(color: ArgonTheme.of(context).textSecondary);

  static TextStyle captionOf(BuildContext context) =>
      caption.copyWith(color: ArgonTheme.of(context).textMuted);

  static TextStyle timecodeOf(BuildContext context) =>
      timecode.copyWith(color: ArgonTheme.of(context).textMuted);
}

class ArgonSpacing {
  static const double xxs = 4.0;
  static const double xs = 8.0;
  static const double sm = 12.0;
  static const double md = 16.0;
  static const double lg = 22.0;
  static const double xl = 28.0;
  static const double xxl = 36.0;
  static const double sectionGap = 32.0;
  static const double editorialSectionGap = 42.0;
}

class ArgonRadii {
  static const double sm = 6.0;
  static const double md = 10.0;
  static const double lg = 16.0;
  static const double xl = 22.0;
  static const double pill = 500.0;

  static const BorderRadius radiusSm = BorderRadius.all(Radius.circular(sm));
  static const BorderRadius radiusMd = BorderRadius.all(Radius.circular(md));
  static const BorderRadius radiusLg = BorderRadius.all(Radius.circular(lg));
  static const BorderRadius radiusXl = BorderRadius.all(Radius.circular(xl));
  static const BorderRadius radiusPill = BorderRadius.all(Radius.circular(pill));
}
