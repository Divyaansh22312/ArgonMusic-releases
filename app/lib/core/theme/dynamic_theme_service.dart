import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../widgets/argon_artwork.dart';
import 'argon_colors.dart';
import 'argon_theme.dart';

/// Service responsible for extracting dominant accent palettes from album artwork,
/// enforcing WCAG AA contrast standards, and providing dynamic themes.
class DynamicThemeService with ChangeNotifier {
  static final DynamicThemeService _instance = DynamicThemeService._internal();
  factory DynamicThemeService() => _instance;
  DynamicThemeService._internal();

  /// In-memory LRU-like cache of extracted accent colors per coverUrl / album key
  final Map<String, Color> _paletteCache = {};

  /// Current active dynamic color extracted from the currently playing track
  Color? _currentDynamicColor;
  Color? get currentDynamicColor => _currentDynamicColor;

  /// Clear cache (e.g. on memory pressure)
  void clearCache() {
    _paletteCache.clear();
    _currentDynamicColor = null;
    notifyListeners();
  }

  /// Calculates the relative luminance of a color per WCAG 2.1 specs
  static double calculateLuminance(Color color) {
    double transform(double c) {
      return (c <= 0.03928) ? c / 12.92 : math.pow((c + 0.055) / 1.055, 2.4).toDouble();
    }

    final r = transform(color.r);
    final g = transform(color.g);
    final b = transform(color.b);
    return 0.2126 * r + 0.7152 * g + 0.0722 * b;
  }

  /// Calculates contrast ratio between two colors per WCAG 2.1 specs (range: 1.0 to 21.0)
  static double contrastRatio(Color fg, Color bg) {
    final l1 = calculateLuminance(fg);
    final l2 = calculateLuminance(bg);
    final lighter = math.max(l1, l2);
    final darker = math.min(l1, l2);
    return (lighter + 0.05) / (darker + 0.05);
  }

  /// Adjusts a color so that it satisfies WCAG AA contrast (>= 3.0:1 for graphical UI / large text,
  /// >= 4.5:1 for standard text) against a given background.
  static Color ensureWcagContrast(Color color, Color background, {double minRatio = 3.0}) {
    double currentRatio = contrastRatio(color, background);
    if (currentRatio >= minRatio) return color;

    final bgLuminance = calculateLuminance(background);
    final isDarkBg = bgLuminance < 0.5;

    final hsl = HSLColor.fromColor(color);
    double lightness = hsl.lightness;

    // Iteratively step lightness until contrast threshold is reached or bounds hit
    for (int step = 0; step < 20; step++) {
      if (isDarkBg) {
        lightness = math.min(1.0, lightness + 0.04);
      } else {
        lightness = math.max(0.0, lightness - 0.04);
      }
      final adjusted = hsl.withLightness(lightness).toColor();
      if (contrastRatio(adjusted, background) >= minRatio) {
        return adjusted;
      }
    }

    return isDarkBg ? Colors.white : Colors.black;
  }

  /// Extracts dominant vibrant color from downsampled RGBA bytes (typically 16x16 = 256 pixels).
  /// This algorithm is pure Dart, deterministic, and executes in sub-millisecond time.
  static Color extractDominantColorFromRgba(Uint8List rgbaBytes) {
    if (rgbaBytes.isEmpty || rgbaBytes.length < 4) {
      return ArgonColors.accentIce;
    }

    double bestScore = -1.0;
    int bestR = 200, bestG = 200, bestB = 200;

    final totalPixels = rgbaBytes.length ~/ 4;
    for (int i = 0; i < totalPixels; i++) {
      final offset = i * 4;
      final r = rgbaBytes[offset];
      final g = rgbaBytes[offset + 1];
      final b = rgbaBytes[offset + 2];
      final a = rgbaBytes[offset + 3];

      if (a < 128) continue; // Skip translucent pixels

      // Calculate saturation and brightness
      final maxC = math.max(r, math.max(g, b));
      final minC = math.min(r, math.min(g, b));
      final delta = maxC - minC;

      if (maxC < 35 || minC > 235) {
        // Skip pure dark / pure light washes
        continue;
      }

      final saturation = delta / maxC;
      // Vibrant colors score higher
      final score = saturation * (maxC / 255.0);

      if (score > bestScore) {
        bestScore = score;
        bestR = r;
        bestG = g;
        bestB = b;
      }
    }

    return Color.fromARGB(255, bestR, bestG, bestB);
  }

  static const int _maxPaletteCacheEntries = 48;

  /// Updates the current active artwork palette for a track or album.
  Future<void> updateForTrackArtwork(String? coverUrl, {String? albumKey}) async {
    final key = coverUrl ?? albumKey;
    if (key == null || key.isEmpty) {
      _currentDynamicColor = null;
      notifyListeners();
      return;
    }

    if (_paletteCache.containsKey(key)) {
      _currentDynamicColor = _paletteCache[key];
      notifyListeners();
      return;
    }

    try {
      // Decode tiny 24x24 thumbnail via ResizeImage (2.3 KB instead of 5-36 MB full bitmap!)
      final thumbUrl = ArtworkUtils.getHighResUrl(key, targetSize: 120);
      final ImageProvider provider = ResizeImage(
        NetworkImage(thumbUrl.isNotEmpty ? thumbUrl : key),
        width: 24,
        height: 24,
      );
      final stream = provider.resolve(const ImageConfiguration(size: Size(24, 24)));
      final completer = Completer<ImageInfo>();

      late ImageStreamListener listener;
      listener = ImageStreamListener(
        (ImageInfo info, bool _) {
          stream.removeListener(listener);
          if (!completer.isCompleted) {
            completer.complete(info);
          } else {
            info.dispose();
          }
        },
        onError: (dynamic error, StackTrace? stack) {
          stream.removeListener(listener);
          if (!completer.isCompleted) {
            completer.completeError(error, stack);
          }
        },
      );

      stream.addListener(listener);
      final info = await completer.future.timeout(const Duration(seconds: 2));
      try {
        final byteData = await info.image.toByteData(format: ui.ImageByteFormat.rawRgba);
        if (byteData != null) {
          final color = extractDominantColorFromRgba(byteData.buffer.asUint8List());
          if (_paletteCache.length >= _maxPaletteCacheEntries) {
            _paletteCache.remove(_paletteCache.keys.first);
          }
          _paletteCache[key] = color;
          _currentDynamicColor = color;
          notifyListeners();
        }
      } finally {
        info.dispose();
      }
    } catch (_) {
      // On network timeout or test environment, fallback gracefully
      _currentDynamicColor = null;
    }
  }

  /// Sets dynamic color directly (e.g. for testing or explicit palette overrides)
  void setDynamicColorOverride(Color? color) {
    _currentDynamicColor = color;
    notifyListeners();
  }

  /// Creates a theme tinted by the current artwork palette, scaled by intensity (0.0 to 1.0)
  ArgonThemeData buildDynamicTheme({
    required bool isLight,
    required bool isGoldAccent,
    double intensity = 0.5,
    ArgonThemeData? baseThemeOverride,
  }) {
    final baseTheme = baseThemeOverride ?? (isLight ? ArgonThemeData.light() : ArgonThemeData.dark(isGold: isGoldAccent));
    final dynamicCol = _currentDynamicColor;

    if (dynamicCol == null || intensity <= 0.0) {
      return baseTheme;
    }

    // Blend base accent with extracted dynamic color
    final clampedIntensity = intensity.clamp(0.0, 1.0);
    final blendedRaw = Color.lerp(baseTheme.accent, dynamicCol, clampedIntensity) ?? baseTheme.accent;

    // Enforce WCAG AA contrast against background
    final safeAccent = ensureWcagContrast(blendedRaw, baseTheme.background, minRatio: isLight ? 4.5 : 3.2);

    final dynamicGradient = LinearGradient(
      colors: [
        safeAccent,
        HSLColor.fromColor(safeAccent)
            .withHue((HSLColor.fromColor(safeAccent).hue + 25) % 360)
            .withLightness(isLight ? 0.35 : 0.65)
            .toColor(),
      ],
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
    );

    return ArgonThemeData(
      themeId: baseTheme.themeId,
      patternId: baseTheme.patternId,
      isLight: baseTheme.isLight,
      isGoldAccent: baseTheme.isGoldAccent,
      background: baseTheme.background,
      backgroundSecondary: baseTheme.backgroundSecondary,
      surfaceCard: baseTheme.surfaceCard,
      surfaceElevated: baseTheme.surfaceElevated,
      surfaceSolid: baseTheme.surfaceSolid,
      textPrimary: baseTheme.textPrimary,
      textSecondary: baseTheme.textSecondary,
      textMuted: baseTheme.textMuted,
      accent: safeAccent,
      accentGradient: dynamicGradient,
      borderLight: safeAccent.withValues(alpha: isLight ? 0.25 : 0.20),
      borderSubtle: baseTheme.borderSubtle,
      specularHighlight: safeAccent.withValues(alpha: isLight ? 0.15 : 0.12),
      dividerColor: baseTheme.dividerColor,
      warning: baseTheme.warning,
      mintGreen: baseTheme.mintGreen,
      glassBaseFill: baseTheme.glassBaseFill,
      glassShadowColor: baseTheme.glassShadowColor,
      playButtonForeground: isLight ? Colors.white : Colors.black,
      playButtonBackground: dynamicGradient,
      sliderActiveTrack: safeAccent,
      sliderInactiveTrack: baseTheme.sliderInactiveTrack,
      sliderThumb: safeAccent,
      navSelectedBackground: safeAccent.withValues(alpha: 0.15),
      navSelectedBorder: safeAccent.withValues(alpha: 0.35),
      navSelectedIcon: safeAccent,
      navSelectedText: safeAccent,
      badgeBackground: safeAccent.withValues(alpha: 0.18),
      badgeBorder: safeAccent.withValues(alpha: 0.40),
      badgeText: safeAccent,
      switchActiveColor: safeAccent,
      logoBackground: safeAccent,
      logoForeground: isLight ? Colors.white : Colors.black,
    );
  }
}
