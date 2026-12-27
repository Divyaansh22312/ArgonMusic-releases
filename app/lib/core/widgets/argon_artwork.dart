import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import '../settings/app_settings.dart';
import '../theme/argon_colors.dart';
import '../theme/argon_theme.dart';
import 'argon_motion_widgets.dart';

/// Lightweight cached dominant-color extractor for album covers and artist portraits.
/// Powers genuine artwork-tinted gradients on Album, Playlist, and Artist pages.
class ArtworkColorExtractor {
  ArtworkColorExtractor._();

  static final Map<String, Color?> _cache = {};
  static final Map<String, Future<Color?>> _inFlight = {};
  static Color? _latestExtractedColor;
  static final ValueNotifier<int> colorVersionNotifier = ValueNotifier<int>(0);

  static Color? get latestExtractedColor => _latestExtractedColor;

  /// Deterministic rich editorial palette fallback when a cover has not yet decoded.
  static Color fallbackTintForSeed(String seed, {Color fallback = const Color(0xFFFA2D48)}) {
    if (seed.trim().isEmpty) return fallback;
    final h = seed.hashCode.abs();
    final hue = (h % 360).toDouble();
    return HSLColor.fromAHSL(1.0, hue, 0.58, 0.42).toColor();
  }

  static Color? peekCached(String? url) {
    if (url == null || url.trim().isEmpty) return null;
    return _cache[url.trim()];
  }

  static void clearCache() {
    _cache.clear();
  }

  static Future<Color?> extract(String? url) async {
    if (url == null || url.trim().isEmpty) return null;
    if (Platform.environment.containsKey('FLUTTER_TEST')) return null;
    final key = url.trim();
    if (_cache.containsKey(key)) {
      final cached = _cache[key];
      if (cached != null) _latestExtractedColor = cached;
      return cached;
    }
    if (_inFlight.containsKey(key)) return _inFlight[key];

    final completer = Completer<Color?>();
    _inFlight[key] = completer.future;

    try {
      final sampleUrl = ArtworkUtils.getHighResUrl(key, targetSize: 120);
      final provider = ResizeImage(NetworkImage(sampleUrl), width: 24, height: 24);
      final stream = provider.resolve(const ImageConfiguration(size: Size(24, 24)));
      late final ImageStreamListener listener;
      Timer? timeoutTimer;

      void finish(Color? color) {
        timeoutTimer?.cancel();
        try {
          stream.removeListener(listener);
        } catch (_) {}
        if (_cache.length >= 60) {
          _cache.remove(_cache.keys.first);
        }
        _cache[key] = color;
        if (color != null) {
          _latestExtractedColor = color;
          colorVersionNotifier.value++;
        }
        _inFlight.remove(key);
        if (!completer.isCompleted) completer.complete(color);
      }

      listener = ImageStreamListener(
        (ImageInfo info, bool _) async {
          try {
            final bd = await info.image.toByteData(format: ui.ImageByteFormat.rawRgba);
            if (bd == null) {
              finish(null);
              return;
            }
            final bytes = bd.buffer.asUint8List();
            double rSum = 0, gSum = 0, bSum = 0, wSum = 0;
            for (int i = 0; i + 3 < bytes.length; i += 4) {
              final a = bytes[i + 3];
              if (a < 180) continue;
              final r = bytes[i].toDouble();
              final g = bytes[i + 1].toDouble();
              final b = bytes[i + 2].toDouble();
              final maxC = r > g ? (r > b ? r : b) : (g > b ? g : b);
              final minC = r < g ? (r < b ? r : b) : (g < b ? g : b);
              final sat = maxC > 0 ? (maxC - minC) / maxC : 0.0;
              final lum = (0.299 * r + 0.587 * g + 0.114 * b) / 255.0;
              // Prefer saturated, mid-luminance pixels over pure black/white borders
              final weight = (0.25 + sat * 2.2) * (lum > 0.08 && lum < 0.92 ? 1.0 : 0.2);
              rSum += r * weight;
              gSum += g * weight;
              bSum += b * weight;
              wSum += weight;
            }
            if (wSum <= 0) {
              finish(null);
              return;
            }
            final raw = Color.fromARGB(
              255,
              (rSum / wSum).round().clamp(0, 255),
              (gSum / wSum).round().clamp(0, 255),
              (bSum / wSum).round().clamp(0, 255),
            );
            final hsl = HSLColor.fromColor(raw);
            final tuned = hsl
                .withSaturation((hsl.saturation * 1.15).clamp(0.18, 0.78))
                .withLightness(hsl.lightness.clamp(0.28, 0.56))
                .toColor();
            finish(tuned);
          } catch (_) {
            finish(null);
          } finally {
            info.dispose();
          }
        },
        onError: (_, __) => finish(null),
      );

      timeoutTimer = Timer(const Duration(seconds: 4), () => finish(null));
      stream.addListener(listener);
    } catch (_) {
      _inFlight.remove(key);
      if (!completer.isCompleted) completer.complete(null);
    }

    return completer.future;
  }
}

/// Utilities for extracting ultra-sharp high-resolution artwork variants
/// and avoiding low-resolution 120-250px thumbnail clumping.
class ArtworkUtils {
  ArtworkUtils._();

  static const List<int> decodeBuckets = [128, 256, 512, 768, 1024];

  /// Computes the optimal raster decode bucket (128, 256, 512, 768, 1024)
  /// based on display size, device pixel ratio, and the user's CoverQuality setting.
  static int getBucketedDecodeSize(double logicalSize, double dpr, {String coverQuality = 'HD'}) {
    final effectiveDpr = (dpr.isFinite && dpr > 0) ? dpr : 2.0;
    final rawTarget = (logicalSize * effectiveDpr).round();

    if (coverQuality == 'Data saver') {
      return rawTarget <= 128 ? 128 : 256;
    }

    if (coverQuality == 'Standard') {
      if (rawTarget <= 128) return 128;
      if (rawTarget <= 256) return 256;
      return 512;
    }

    // HD quality: snap to closest or higher bucket (128, 256, 512, 768, 1024)
    for (final bucket in decodeBuckets) {
      if (rawTarget <= bucket) return bucket;
    }
    return 1024;
  }

  /// Rewrites thumbnail URLs (Google User Content, YouTube ytimg, etc.)
  /// to request full-resolution master artwork variants.
  static String getHighResUrl(String? url, {int targetSize = 800, bool preserveAspect = false}) {
    if (url == null || url.trim().isEmpty) return '';
    final trimmed = url.trim();

    // 1. Google User Content (*.googleusercontent.com / *.ggpht.com)
    if (trimmed.contains('googleusercontent.com') || trimmed.contains('ggpht.com')) {
      final suffix = preserveAspect ? '=w$targetSize-l90-rj' : '=w$targetSize-h$targetSize-l90-rj';
      final sizeParamRegex = RegExp(r'=(?:w\d+-h\d+|w\d+|s\d+)[^?#]*');
      if (sizeParamRegex.hasMatch(trimmed)) {
        return trimmed.replaceFirst(sizeParamRegex, suffix);
      }
      if (trimmed.contains('=')) {
        final lastEq = trimmed.lastIndexOf('=');
        final base = trimmed.substring(0, lastEq);
        return '$base$suffix';
      }
      return '$trimmed$suffix';
    }

    // 2. YouTube Image Host (*.ytimg.com / youtube.com)
    if (trimmed.contains('ytimg.com') || trimmed.contains('youtube.com')) {
      // Normalize vi_webp low-res thumbs to standard jpg for crisp artwork
      var normalized = trimmed;
      if (normalized.contains('/vi_webp/') && normalized.endsWith('.webp')) {
        normalized = normalized
            .replaceFirst('/vi_webp/', '/vi/')
            .replaceFirst(RegExp(r'\.webp$'), '.jpg');
      }
      if (targetSize >= 1200) {
        if (normalized.contains('/default.jpg')) {
          return normalized.replaceFirst('/default.jpg', '/maxresdefault.jpg');
        }
        if (normalized.contains('/mqdefault.jpg')) {
          return normalized.replaceFirst('/mqdefault.jpg', '/maxresdefault.jpg');
        }
        if (normalized.contains('/hqdefault.jpg')) {
          return normalized.replaceFirst('/hqdefault.jpg', '/maxresdefault.jpg');
        }
        if (normalized.contains('/sddefault.jpg')) {
          return normalized.replaceFirst('/sddefault.jpg', '/maxresdefault.jpg');
        }
      } else {
        if (normalized.contains('/default.jpg')) {
          return normalized.replaceFirst('/default.jpg', '/hqdefault.jpg');
        }
        if (normalized.contains('/mqdefault.jpg')) {
          return normalized.replaceFirst('/mqdefault.jpg', '/hqdefault.jpg');
        }
        if (normalized.contains('/sddefault.jpg')) {
          return normalized.replaceFirst('/sddefault.jpg', '/hqdefault.jpg');
        }
      }
      return normalized;
    }

    // 3. JioSaavn / Apple Music (mzstatic) / Spotify / Last.fm high-res sizing tokens
    if (trimmed.contains('saavncdn.com')) {
      return trimmed.replaceFirst(RegExp(r'_(?:50x50|150x150)\.jpg'), '_500x500.jpg');
    }
    if (trimmed.contains('mzstatic.com')) {
      final appleSize = targetSize >= 600 ? 1200 : targetSize;
      return trimmed.replaceFirst(RegExp(r'/\d{2,4}x\d{2,4}bb'), '/${appleSize}x${appleSize}bb');
    }
    if (trimmed.contains('i.scdn.co')) {
      if (targetSize >= 480) {
        return trimmed
            .replaceFirst('ab67616d00004851', 'ab67616d0000b273')
            .replaceFirst('ab67616d00001e02', 'ab67616d0000b273');
      }
    }
    if (trimmed.contains('i.scdn.co') || trimmed.contains('lastfm')) {
      final dimRegex = RegExp(r'/\d{2,4}x\d{2,4}/');
      if (dimRegex.hasMatch(trimmed)) {
        return trimmed.replaceFirst(dimRegex, '/${targetSize}x$targetSize/');
      }
    }

    return trimmed;
  }

  /// Builds a fallback candidate chain for high-res requests that may 404
  static List<String> getFallbackUrlChain(String? url) {
    if (url == null || url.trim().isEmpty) return const [];
    final trimmed = url.trim();
    final chain = <String>[trimmed];

    if (trimmed.contains('maxresdefault.jpg')) {
      chain.add(trimmed.replaceFirst('maxresdefault.jpg', 'sddefault.jpg'));
      chain.add(trimmed.replaceFirst('maxresdefault.jpg', 'hqdefault.jpg'));
      chain.add(trimmed.replaceFirst('maxresdefault.jpg', 'mqdefault.jpg'));
    } else if (trimmed.contains('sddefault.jpg')) {
      chain.add(trimmed.replaceFirst('sddefault.jpg', 'hqdefault.jpg'));
      chain.add(trimmed.replaceFirst('sddefault.jpg', 'mqdefault.jpg'));
    } else if (trimmed.contains('hqdefault.jpg')) {
      chain.add(trimmed.replaceFirst('hqdefault.jpg', 'mqdefault.jpg'));
    }
    return chain;
  }
}

/// A high-definition artwork container widget with high-DPI rasterization,
/// aspect-ratio-safe decoding, automatic URL fallback chain (maxres -> sd -> hq -> mq),
/// hardware-accelerated filter quality, liquid glass edge, and depth shadow.
class ArgonArtworkImage extends StatefulWidget {
  final String? url;
  final double? width;
  final double? height;
  final BorderRadius? borderRadius;
  final BoxFit fit;
  final FilterQuality filterQuality;
  final bool showDepthShadow;
  final bool showGlassBorder;
  final Color? depthShadowColor;
  final Widget? placeholder;
  final Widget? errorWidget;
  final IconData fallbackIcon;
  final int? targetResolution;
  final bool preserveAspect;

  const ArgonArtworkImage({
    super.key,
    required this.url,
    this.width,
    this.height,
    this.borderRadius,
    this.fit = BoxFit.cover,
    this.filterQuality = FilterQuality.medium,
    this.showDepthShadow = false,
    this.showGlassBorder = true,
    this.depthShadowColor,
    this.placeholder,
    this.errorWidget,
    this.fallbackIcon = Icons.music_note_rounded,
    this.targetResolution,
    this.preserveAspect = false,
  });

  @override
  State<ArgonArtworkImage> createState() => _ArgonArtworkImageState();
}

class _ArgonArtworkImageState extends State<ArgonArtworkImage> {
  int _fallbackIndex = 0;

  @override
  void didUpdateWidget(covariant ArgonArtworkImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url || oldWidget.targetResolution != widget.targetResolution) {
      _fallbackIndex = 0;
    }
  }

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 2.0;
    final radius = widget.borderRadius ?? BorderRadius.circular(16);

    final logicalW = (widget.width != null && widget.width!.isFinite) ? widget.width! : 200.0;
    final effectiveDpr = (dpr.isFinite && dpr > 0) ? dpr : 2.0;
    final coverQuality = AppSettings().coverQuality;
    final targetDecodeSize = ArtworkUtils.getBucketedDecodeSize(
      logicalW,
      effectiveDpr,
      coverQuality: coverQuality,
    );

    final requestSize = widget.targetResolution ?? targetDecodeSize;
    final highResUrl = ArtworkUtils.getHighResUrl(
      widget.url,
      targetSize: requestSize,
      preserveAspect: widget.preserveAspect,
    );
    final candidates = ArtworkUtils.getFallbackUrlChain(highResUrl);
    final activeUrl = (candidates.isNotEmpty && _fallbackIndex < candidates.length)
        ? candidates[_fallbackIndex]
        : '';

    Widget imageContent;

    if (activeUrl.isEmpty) {
      imageContent = _buildFallback(radius);
    } else {
      // Only constrain cacheWidth (not both cacheWidth and cacheHeight) so non-square
      // thumbnails & artist banners NEVER stretch/distort before BoxFit.cover crops them.
      // Lean decode caps keep Windows & Android RAM low while maintaining crisp artwork.
      final isGaming = AppSettings().gamingMode || AppSettings().highPerformanceMode;
      final isTinyListThumb = logicalW <= 72 && (widget.targetResolution == null || widget.targetResolution! <= 200);
      final isSmallThumb = logicalW <= 130 && (widget.targetResolution == null || widget.targetResolution! <= 300);
      final maxDecodeCap = coverQuality == 'Data saver' || isGaming
          ? ((widget.targetResolution ?? 0) >= 600 ? 512 : 256)
          : (isTinyListThumb
              ? 160
              : (isSmallThumb
                  ? 256
                  : ((widget.targetResolution ?? 0) >= 800 ? 768 : 384)));
      final effectiveCacheWidth = (widget.targetResolution != null && widget.targetResolution! < targetDecodeSize)
          ? widget.targetResolution!.clamp(24, maxDecodeCap)
          : (widget.targetResolution != null && widget.targetResolution! > targetDecodeSize)
              ? widget.targetResolution!.clamp(96, maxDecodeCap)
              : targetDecodeSize.clamp(96, maxDecodeCap);
      imageContent = Image.network(
        activeUrl,
        width: widget.width,
        height: widget.height,
        fit: widget.fit,
        gaplessPlayback: true,
        filterQuality: (isGaming || isSmallThumb) ? FilterQuality.low : widget.filterQuality,
        cacheWidth: effectiveCacheWidth,
        frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
          // Zero AnimatedOpacity saveLayer on newly scrolled-in artwork: keeps 120/165Hz scroll locked.
          if (wasSynchronouslyLoaded || frame != null) {
            return child;
          }
          return widget.placeholder ?? _buildPlaceholder(radius);
        },
        loadingBuilder: (context, child, loadingProgress) {
          if (loadingProgress == null) return child;
          return widget.placeholder ?? _buildPlaceholder(radius);
        },
        errorBuilder: (context, error, stackTrace) {
          if (_fallbackIndex + 1 < candidates.length) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) {
                setState(() => _fallbackIndex++);
              }
            });
            return widget.placeholder ?? _buildPlaceholder(radius);
          }
          return widget.errorWidget ?? _buildFallback(radius);
        },
      );
    }

    final theme = ArgonTheme.of(context);
    final isObsidianBloom = theme.themeId == 'obsidian_bloom';
    final isFestive = theme.themeId == 'argon_festive';
    final isRoyalAurum = theme.themeId == 'royal_aurum';
    final royalGlowEnabled = !isRoyalAurum || AppSettings().royalDynamicAlbumGlow;
    final effectiveGlowColor = isRoyalAurum
        ? (royalGlowEnabled
            ? (Color.lerp(const Color(0xFF9E1C3F), widget.depthShadowColor ?? theme.albumGlowColor, 0.45) ??
                const Color(0xFF9E1C3F))
            : Colors.black)
        : (widget.depthShadowColor ??
            (isObsidianBloom || isFestive ? theme.albumGlowColor : Colors.black));

    final bool renderShadow = widget.showDepthShadow &&
        logicalW > 68 &&
        !AppSettings().gamingMode &&
        !AppSettings().highPerformanceMode;
    return Container(
      width: widget.width,
      height: widget.height,
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: renderShadow
            ? [
                BoxShadow(
                  color: effectiveGlowColor.withValues(
                    alpha: isObsidianBloom || isFestive || (isRoyalAurum && royalGlowEnabled)
                        ? 0.36
                        : 0.32,
                  ),
                  blurRadius: 16,
                  spreadRadius: 0,
                  offset: const Offset(0, 8),
                ),
              ]
            : null,
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: Stack(
          fit: StackFit.passthrough,
          children: [
            imageContent,
            if (widget.showGlassBorder)
              Positioned.fill(
                child: IgnorePointer(
                  child: Container(
                    decoration: BoxDecoration(
                      borderRadius: radius,
                      border: Border.all(
                        color: isRoyalAurum
                            ? const Color(0xFFE6C16E).withValues(alpha: 0.85)
                            : isFestive
                                ? Colors.white.withValues(alpha: 0.34)
                                : isObsidianBloom
                                    ? theme.accent.withValues(alpha: 0.24)
                                    : Colors.white.withValues(alpha: 0.14),
                        width: isRoyalAurum ? 1.25 : 0.9,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildPlaceholder(BorderRadius radius) {
    final seedTint = ArtworkColorExtractor.peekCached(widget.url) ??
        ArtworkColorExtractor.fallbackTintForSeed(
          widget.url ?? 'argon',
          fallback: ArgonColors.accentIce,
        );
    return AlbumArtSkeletonShimmer(
      width: widget.width,
      height: widget.height,
      borderRadius: radius,
      tintColor: seedTint,
      centerIcon: widget.fallbackIcon,
    );
  }

  Widget _buildFallback(BorderRadius radius) {
    return Container(
      width: widget.width,
      height: widget.height,
      decoration: BoxDecoration(
        color: ArgonColors.surfaceElevated,
        borderRadius: radius,
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color(0xFF18181D),
            Color(0xFF0F0F12),
          ],
        ),
      ),
      child: Center(
        child: Icon(
          widget.fallbackIcon,
          size: (widget.width != null ? (widget.width! * 0.38).clamp(24.0, 80.0) : 44.0),
          color: ArgonColors.accentIce.withValues(alpha: 0.4),
        ),
      ),
    );
  }
}
