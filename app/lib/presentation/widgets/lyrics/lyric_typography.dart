import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../../core/theme/argon_typography.dart';

enum LyricScript {
  latin,
  devanagari,
  gurmukhi,
  tamil,
  arabic,
}

/// Multi-script font fallback, line-height, RTL direction, and responsive sizing
/// utilities for ArgonMusic's synchronized & fullscreen lyrics views.
class LyricTypographyHelper {
  static const List<String> devanagariFallbacks = [
    'Noto Sans Devanagari',
    'Nirmala UI',
    'Kohinoor Devanagari',
    'Mangal',
    'Noto Sans',
    'Roboto',
  ];

  static const List<String> gurmukhiFallbacks = [
    'Noto Sans Gurmukhi',
    'Raavi',
    'Nirmala UI',
    'Kohinoor Gurmukhi',
    'Noto Sans',
    'Roboto',
  ];

  static const List<String> tamilFallbacks = [
    'Noto Sans Tamil',
    'Latha',
    'Nirmala UI',
    'Tamil Sangam MN',
    'Noto Sans',
    'Roboto',
  ];

  static const List<String> arabicFallbacks = [
    'Noto Naskh Arabic',
    'Noto Sans Arabic',
    'Segoe UI',
    'Tahoma',
    'Arial',
    'Roboto',
  ];

  static const List<String> latinFallbacks = [
    'Noto Sans',
    'Segoe UI',
    'Roboto',
    'Helvetica Neue',
    'Arial',
    'Noto Sans Devanagari',
    'Noto Sans Gurmukhi',
    'Noto Sans Tamil',
    'Noto Naskh Arabic',
  ];

  static LyricScript detectScript(String text) {
    int deva = 0;
    int guru = 0;
    int tamil = 0;
    int arabic = 0;
    for (final rune in text.runes) {
      if ((rune >= 0x0900 && rune <= 0x097F) || (rune >= 0xA8E0 && rune <= 0xA8FF)) {
        deva++;
      } else if (rune >= 0x0A00 && rune <= 0x0A7F) {
        guru++;
      } else if (rune >= 0x0B80 && rune <= 0x0BFF) {
        tamil++;
      } else if ((rune >= 0x0600 && rune <= 0x06FF) ||
          (rune >= 0x0750 && rune <= 0x077F) ||
          (rune >= 0x08A0 && rune <= 0x08FF) ||
          (rune >= 0xFB50 && rune <= 0xFDFF) ||
          (rune >= 0xFE70 && rune <= 0xFEFF)) {
        arabic++;
      }
    }
    if (arabic > 0 && arabic >= deva && arabic >= guru && arabic >= tamil) {
      return LyricScript.arabic;
    }
    if (deva > 0 && deva >= guru && deva >= tamil) {
      return LyricScript.devanagari;
    }
    if (guru > 0 && guru >= tamil) {
      return LyricScript.gurmukhi;
    }
    if (tamil > 0) {
      return LyricScript.tamil;
    }
    return LyricScript.latin;
  }

  static bool isRtl(String text) => detectScript(text) == LyricScript.arabic;

  static TextDirection directionForText(String text) =>
      isRtl(text) ? TextDirection.rtl : TextDirection.ltr;

  static List<String> fontFallbacksForScript(LyricScript script) {
    switch (script) {
      case LyricScript.devanagari:
        return devanagariFallbacks;
      case LyricScript.gurmukhi:
        return gurmukhiFallbacks;
      case LyricScript.tamil:
        return tamilFallbacks;
      case LyricScript.arabic:
        return arabicFallbacks;
      case LyricScript.latin:
        return latinFallbacks;
    }
  }

  static double lineHeightForScript(LyricScript script) {
    switch (script) {
      case LyricScript.devanagari:
        return 1.62;
      case LyricScript.gurmukhi:
        return 1.64;
      case LyricScript.tamil:
        return 1.64;
      case LyricScript.arabic:
        return 1.74;
      case LyricScript.latin:
        return 1.44;
    }
  }

  static double fontScaleForSetting(String setting) {
    switch (setting) {
      case 'Small':
        return 0.86;
      case 'Large':
        return 1.18;
      case 'Extra Large':
        return 1.36;
      case 'Medium':
      default:
        return 1.0;
    }
  }

  /// Responsive base lyric font size derived from viewport width & height and user font-size setting.
  static double responsiveFontSize({
    required double width,
    required double height,
    required bool isCompact,
    required bool isFullscreen,
    required String fontSizeSetting,
  }) {
    final minDim = math.min(width, height);
    final double base;
    if (isCompact) {
      base = (width * 0.044).clamp(14.0, 17.5);
    } else if (isFullscreen) {
      final wScaled = width * 0.032;
      final hScaled = minDim * 0.044;
      base = math.min(wScaled, hScaled).clamp(21.0, 38.0);
    } else {
      base = math.min(width * 0.028, height * 0.036).clamp(16.5, 24.5);
    }
    return (base * fontScaleForSetting(fontSizeSetting)).clamp(13.0, 48.0);
  }

  /// Maximum line column width enforcing comfortable reading length and balanced wrapping.
  static double maxLineWidth({
    required double availableWidth,
    required bool isCompact,
    required bool isFullscreen,
  }) {
    if (isCompact) {
      return (availableWidth - 20).clamp(180.0, 380.0);
    }
    if (isFullscreen) {
      return (availableWidth * 0.84).clamp(260.0, 860.0);
    }
    return (availableWidth * 0.88).clamp(240.0, 680.0);
  }

  /// Builds a script-aware TextStyle with Noto fallbacks and proper line-height so tall Indic
  /// matras and Arabic glyphs never clip or overlap across Windows, Android, and TV.
  static TextStyle buildLyricStyle({
    required String sampleText,
    required double fontSize,
    required FontWeight fontWeight,
    required Color color,
    List<Shadow>? shadows,
  }) {
    final script = detectScript(sampleText);
    return TextStyle(
      fontFamily: ArgonTypography.fontFamily,
      fontFamilyFallback: fontFallbacksForScript(script),
      fontSize: fontSize,
      fontWeight: fontWeight,
      height: lineHeightForScript(script),
      color: color,
      shadows: shadows,
    );
  }
}
