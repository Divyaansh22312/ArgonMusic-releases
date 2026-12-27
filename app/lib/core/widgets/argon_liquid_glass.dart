import 'package:flutter/material.dart';
import '../settings/app_settings.dart';
import '../theme/argon_colors.dart';
import '../theme/argon_theme.dart';
import '../theme/argon_typography.dart';
import '../theme/theme_effects_layer.dart';
import 'argon_artwork.dart';
import 'argon_motion_widgets.dart';

/// Specular Liquid Glass Surface (Within Budget)
/// Follows PATCH_QUALITY.md Part 5:
/// - Dark mode: Translucent white-tinted grey-black panels with specular edge
/// - Light mode: White translucent panels, bright white edge with a faint gold tint, soft warm shadows
/// - Inner specular highlight drawn with gradients (zero live blur)
/// - Soft ambient shadows
/// - Degrades cleanly when Reduce Transparency or High Performance mode is ON
class ArgonLiquidGlassSurface extends StatefulWidget {
  final Widget child;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final double? width;
  final double? height;
  final BorderRadius? borderRadius;
  final Color? color;
  final Color? borderColor;
  final VoidCallback? onTap;
  final bool isInteractive;
  final bool showSpecularHighlight;

  const ArgonLiquidGlassSurface({
    super.key,
    required this.child,
    this.padding,
    this.margin,
    this.width,
    this.height,
    this.borderRadius,
    this.color,
    this.borderColor,
    this.onTap,
    this.isInteractive = false,
    this.showSpecularHighlight = true,
  });

  @override
  State<ArgonLiquidGlassSurface> createState() => _ArgonLiquidGlassSurfaceState();
}

class _ArgonLiquidGlassSurfaceState extends State<ArgonLiquidGlassSurface> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    final settings = AppSettings();
    final isFluidUi = settings.fluidUiMode;
    final effectiveRadius = widget.borderRadius ??
        (isFluidUi ? BorderRadius.circular(20) : ArgonRadii.radiusLg);
    final theme = ArgonTheme.of(context);
    final isLight = theme.isLight;

    // -1. Neo Block Theme — crisp white border + hard colorful offset shadow
    if (theme.themeId == 'neo_block') {
      final blockRadius = widget.borderRadius ?? BorderRadius.circular(18);
      final blockCard = Container(
        key: const Key('argon_neo_block_surface'),
        width: widget.width,
        height: widget.height,
        margin: widget.margin,
        decoration: BoxDecoration(
          color: widget.color ?? theme.surfaceCard,
          borderRadius: blockRadius,
          border: Border.all(
            color: widget.borderColor ?? theme.borderLight,
            width: 1.9,
          ),
          boxShadow: [
            BoxShadow(
              color: theme.secondaryAccent,
              blurRadius: 0,
              spreadRadius: 0,
              offset: const Offset(3.5, 4.0),
            ),
          ],
        ),
        padding: widget.padding ?? const EdgeInsets.all(14),
        child: Material(
          type: MaterialType.transparency,
          child: widget.child,
        ),
      );
      if (widget.onTap != null) {
        return PressableScale(
          onPressed: widget.onTap,
          scaleDown: 0.97,
          child: blockCard,
        );
      }
      return blockCard;
    }

    // 0. Apple Fluid Fluid UI Mode — richly album-tinted translucent surfaces
    // (clearly distinct from Minimalist Mode's flat monochrome hairline surfaces)
    if (isFluidUi) {
      final albumTint = ArtworkColorExtractor.latestExtractedColor;
      final appleAccent = albumTint != null
          ? Color.lerp(albumTint, const Color(0xFFFA2D48), 0.42)!
          : (theme.isLight
              ? const Color(0xFFFA2D48)
              : Color.lerp(theme.accent, const Color(0xFFFA2D48), 0.45)!);
      final topTint = isLight
          ? Color.lerp(Colors.white, appleAccent, 0.12)!.withValues(alpha: 0.90)
          : Color.lerp(const Color(0xFF1E202B), appleAccent, 0.24)!.withValues(alpha: 0.84);
      final bottomTint = isLight
          ? Color.lerp(const Color(0xFFF6F2F4), appleAccent, 0.06)!.withValues(alpha: 0.92)
          : Color.lerp(const Color(0xFF12131B), appleAccent, 0.12)!.withValues(alpha: 0.92);
      final fluidCard = Container(
        key: const Key('argon_fluid_surface'),
        width: widget.width,
        height: widget.height,
        margin: widget.margin,
        decoration: BoxDecoration(
          gradient: widget.color == null
              ? LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [topTint, bottomTint],
                )
              : null,
          color: widget.color,
          borderRadius: effectiveRadius,
          border: Border.all(
            color: widget.borderColor ??
                (isLight
                    ? appleAccent.withValues(alpha: 0.24)
                    : Color.lerp(Colors.white, appleAccent, 0.55)!.withValues(alpha: 0.28)),
            width: 1.05,
          ),
          boxShadow: [
            BoxShadow(
              color: isLight
                  ? appleAccent.withValues(alpha: 0.12)
                  : Colors.black.withValues(alpha: 0.46),
              blurRadius: 24,
              spreadRadius: -2,
              offset: const Offset(0, 8),
            ),
            if (!isLight)
              BoxShadow(
                color: appleAccent.withValues(alpha: 0.16),
                blurRadius: 18,
                spreadRadius: -4,
                offset: const Offset(0, 3),
              ),
          ],
        ),
        padding: widget.padding ?? const EdgeInsets.all(14),
        child: Material(
          type: MaterialType.transparency,
          child: widget.child,
        ),
      );
      if (widget.onTap != null) {
        return PressableScale(
          onPressed: widget.onTap,
          scaleDown: 0.98,
          child: fluidCard,
        );
      }
      return fluidCard;
    }

    // 1. Accessibility, High Performance, or Minimalist Hairline Fallback:
    // Renders crisp flat/hairline surfaces using the active theme without heavy specular glare.
    if (!settings.liquidGlass ||
        settings.reduceTransparency ||
        settings.highPerformanceMode ||
        settings.isMinimalistHairline) {
      final isMinimalHairline = settings.isMinimalistHairline;
      final solidCard = Container(
        width: widget.width,
        height: widget.height,
        margin: widget.margin,
        decoration: BoxDecoration(
          borderRadius: effectiveRadius,
          boxShadow: isMinimalHairline
              ? null
              : [
                  BoxShadow(
                    color: isLight ? const Color(0x14281E0A) : Colors.black38,
                    blurRadius: 8,
                    offset: const Offset(0, 3),
                  ),
                ],
        ),
        child: Material(
          color: widget.color ??
              (isMinimalHairline
                  ? theme.surfaceCard.withValues(alpha: isLight ? 0.94 : 0.78)
                  : theme.surfaceSolid),
          borderRadius: effectiveRadius,
          child: Container(
            padding: widget.padding ?? const EdgeInsets.all(12),
            decoration: BoxDecoration(
              borderRadius: effectiveRadius,
              border: Border.all(
                color: widget.borderColor ??
                    (isMinimalHairline
                        ? theme.textPrimary.withValues(alpha: isLight ? 0.08 : 0.10)
                        : theme.borderSubtle),
                width: isMinimalHairline ? 0.8 : 1.0,
              ),
            ),
            child: widget.child,
          ),
        ),
      );

      if (widget.onTap != null) {
        return PressableScale(
          onPressed: widget.onTap,
          child: solidCard,
        );
      }
      return solidCard;
    }

    // 2. Liquid Glass Card with Specular Gradient Edge and Inner Sheen
    final isFestive = theme.themeId == 'argon_festive';
    final isRoyalAurum = theme.themeId == 'royal_aurum';
    final isAurora = theme.themeId == 'aurora_dark';
    Color resolvedBaseColor = widget.color ?? theme.glassBaseFill;
    if (widget.color == null && isFestive) {
      resolvedBaseColor = const Color(0xD84A202A);
    } else if (widget.color == null && isRoyalAurum) {
      final alpha = settings.royalGlassIntensity == 'Low'
          ? 0.56
          : settings.royalGlassIntensity == 'High'
              ? 0.90
              : 0.78;
      resolvedBaseColor = theme.surfaceCard.withValues(alpha: alpha);
    }
    if (settings.translucentCoverArtUiMode && widget.color == null) {
      resolvedBaseColor = resolvedBaseColor.withValues(
        alpha: (resolvedBaseColor.a * 0.68).clamp(0.32, 0.72),
      );
    }

    Widget paintGlass(double hueShift) => RepaintBoundary(
          child: CustomPaint(
            painter: _LiquidGlassPainter(
              borderRadius: effectiveRadius,
              baseColor: resolvedBaseColor,
              customBorderColor: widget.borderColor ??
                  (isFestive
                      ? Colors.white.withValues(alpha: 0.24)
                      : isRoyalAurum
                          ? theme.accent.withValues(alpha: 0.42)
                          : null),
              shadowColor: theme.glassShadowColor,
              specularColor:
                  isFestive ? Colors.white.withValues(alpha: 0.65) : theme.specularHighlight,
              accentColor: theme.accent,
              borderLightColor: theme.borderLight,
              showSpecularHighlight: widget.showSpecularHighlight,
              isLight: isLight,
              iridescentPhase: isAurora ? hueShift : -1.0,
              isHovered: _isHovered,
            ),
            child: Container(
              width: widget.width,
              height: widget.height,
              margin: widget.margin,
              padding: widget.padding ?? const EdgeInsets.all(12),
              child: Material(
                color: Colors.transparent,
                child: widget.child,
              ),
            ),
          ),
        );

    final Widget content = isAurora && !settings.reduceMotion
        ? MouseRegion(
            onEnter: (_) => setState(() => _isHovered = true),
            onExit: (_) => setState(() => _isHovered = false),
            child: ValueListenableBuilder<double>(
              valueListenable: ThemeIridescentController.huePhaseNotifier,
              builder: (_, phase, _) => paintGlass(phase + (_isHovered ? 0.25 : 0.0)),
            ),
          )
        : paintGlass(-1.0);

    if (widget.onTap != null || widget.isInteractive) {
      return PressableScale(
        onPressed: widget.onTap,
        scaleDown: 0.98,
        child: content,
      );
    }

    return content;
  }
}

/// Custom painter for liquid glass surfaces:
/// - Smooth RRect background with theme-reactive fill
/// - Inner top-to-bottom specular sheen matching theme highlights
/// - 1px continuous gradient border (bright specular crest at top fading into theme accent)
class _LiquidGlassPainter extends CustomPainter {
  final BorderRadius borderRadius;
  final Color baseColor;
  final Color? customBorderColor;
  final Color shadowColor;
  final Color specularColor;
  final Color accentColor;
  final Color borderLightColor;
  final bool showSpecularHighlight;
  final bool isLight;
  final double iridescentPhase;
  final bool isHovered;

  _LiquidGlassPainter({
    required this.borderRadius,
    required this.baseColor,
    this.customBorderColor,
    required this.shadowColor,
    required this.specularColor,
    required this.accentColor,
    required this.borderLightColor,
    required this.showSpecularHighlight,
    required this.isLight,
    this.iridescentPhase = -1.0,
    this.isHovered = false,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;

    final rect = Offset.zero & size;
    final rrect = borderRadius.toRRect(rect);

    // 1. Soft Ambient Drop Shadow (zero MaskFilter.blur: eliminates per-card GPU blur stalls)
    final shadowPaint = Paint()
      ..color = shadowColor.withValues(alpha: (shadowColor.a * 0.45).clamp(0.0, 0.35));
    canvas.drawRRect(rrect.shift(const Offset(0, 3)), shadowPaint);

    // 2. Translucent Glass Base Fill (Theme Reactive)
    final fillPaint = Paint()
      ..style = PaintingStyle.fill
      ..color = baseColor;
    canvas.drawRRect(rrect, fillPaint);

    // 3. Inner Specular Top Reflection (Gradient Sheen)
    if (showSpecularHighlight) {
      canvas.save();
      canvas.clipRRect(rrect);

      final sheenRect = Rect.fromLTWH(0, 0, size.width, (size.height * 0.45).clamp(24.0, 70.0));
      final sheenPaint = Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: isLight
              ? [
                  specularColor.withValues(alpha: 0.65),
                  specularColor.withValues(alpha: 0.20),
                  Colors.transparent,
                ]
              : [
                  specularColor.withValues(alpha: 0.15),
                  specularColor.withValues(alpha: 0.04),
                  Colors.transparent,
                ],
        ).createShader(sheenRect);

      canvas.drawRect(sheenRect, sheenPaint);
      canvas.restore();
    }

    // 4. Bright 1px Specular Gradient Edge (Theme Reactive)
    final borderPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;

    if (customBorderColor != null) {
      borderPaint.color = customBorderColor!;
    } else if (iridescentPhase >= 0.0) {
      // Aurora iridescent border shifting hues smoothly across scroll & hover
      const palette = [
        ArgonColors.auroraTeal,
        ArgonColors.auroraGreen,
        ArgonColors.auroraViolet,
        ArgonColors.auroraMagenta,
        ArgonColors.auroraTeal,
      ];
      final shift = (iridescentPhase % 1.0);
      final idx = (shift * 4).floor() % 4;
      final t = (shift * 4) - idx;
      final cStart = Color.lerp(palette[idx], palette[idx + 1], t)!;
      final cMid = Color.lerp(palette[(idx + 1) % 4], palette[(idx + 2) % 4], t)!;
      final cEnd = Color.lerp(palette[(idx + 2) % 4], palette[(idx + 3) % 4], t)!;
      final boost = isHovered ? 0.72 : 0.44;
      borderPaint.strokeWidth = isHovered ? 1.35 : 1.05;
      borderPaint.shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          cStart.withValues(alpha: boost),
          cMid.withValues(alpha: boost * 0.85),
          cEnd.withValues(alpha: boost * 0.70),
        ],
      ).createShader(rect);
    } else {
      borderPaint.shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          specularColor.withValues(alpha: isLight ? 0.60 : 0.35),
          accentColor.withValues(alpha: isLight ? 0.30 : 0.18),
          borderLightColor.withValues(alpha: 0.10),
        ],
        stops: const [0.0, 0.45, 1.0],
      ).createShader(rect);
    }

    // Deflate by half stroke width so 1px border is crisp and fully within bounds
    final borderRRect = rrect.deflate(0.5);
    canvas.drawRRect(borderRRect, borderPaint);
  }

  @override
  bool shouldRepaint(covariant _LiquidGlassPainter oldDelegate) {
    return oldDelegate.borderRadius != borderRadius ||
        oldDelegate.baseColor != baseColor ||
        oldDelegate.customBorderColor != customBorderColor ||
        oldDelegate.shadowColor != shadowColor ||
        oldDelegate.specularColor != specularColor ||
        oldDelegate.accentColor != accentColor ||
        oldDelegate.borderLightColor != borderLightColor ||
        oldDelegate.showSpecularHighlight != showSpecularHighlight ||
        oldDelegate.isLight != isLight ||
        oldDelegate.isHovered != isHovered ||
        (oldDelegate.iridescentPhase - iridescentPhase).abs() > 0.008;
  }
}
