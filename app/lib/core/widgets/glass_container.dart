import 'dart:ui';
import 'package:flutter/material.dart';
import '../settings/app_settings.dart';
import '../theme/argon_theme.dart';
import '../theme/argon_typography.dart';
import 'argon_liquid_glass.dart';

/// Reusable Liquid Glass Surface Token
/// Implements subtle translucent glass surfaces with specular highlights, soft shadows,
/// and optional hardware-accelerated BackdropFilter.
/// Respects Liquid Glass, Reduce Transparency, and High Performance toggles.
class GlassContainer extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final double? width;
  final double? height;
  final BorderRadius? borderRadius;
  final double blurSigma;
  final Color? color;
  final Color? borderColor;
  final BoxBorder? customBorder;
  final VoidCallback? onTap;
  final List<BoxShadow>? shadows;
  final bool useBackdropFilter;

  const GlassContainer({
    super.key,
    required this.child,
    this.padding,
    this.margin,
    this.width,
    this.height,
    this.borderRadius,
    this.blurSigma = 16.0,
    this.color,
    this.borderColor,
    this.customBorder,
    this.onTap,
    this.shadows,
    this.useBackdropFilter = false,
  });

  @override
  Widget build(BuildContext context) {
    final settings = AppSettings();
    final effectiveRadius = borderRadius ??
        (settings.fluidUiMode ? BorderRadius.circular(20) : ArgonRadii.radiusLg);
    final theme = ArgonTheme.of(context);
    final shouldBlur = settings.liquidGlass &&
        settings.elementBlurEnabled &&
        useBackdropFilter &&
        !settings.reduceTransparency &&
        !settings.highPerformanceMode &&
        !settings.gamingMode;

    // Specular Non-Blur Liquid Glass Surface (0 MB GPU offscreen textures)
    if (!shouldBlur) {
      return ArgonLiquidGlassSurface(
        width: width,
        height: height,
        margin: margin,
        padding: padding,
        borderRadius: effectiveRadius,
        color: color,
        borderColor: borderColor,
        onTap: onTap,
        child: child,
      );
    }

    // Structural Liquid Glass Container with specular highlight, capped Gaussian blur, and RepaintBoundary
    final cappedSigma = blurSigma.clamp(4.0, 12.0);
    final effectiveBlur = theme.themeId == 'royal_aurum'
        ? (settings.royalGlassIntensity == 'Low'
            ? cappedSigma * 0.55
            : settings.royalGlassIntensity == 'High'
                ? cappedSigma * 1.15
                : cappedSigma)
        : cappedSigma;
    final glassBox = RepaintBoundary(
      child: Container(
        width: width,
        height: height,
        margin: margin,
        child: ClipRRect(
          borderRadius: effectiveRadius,
          child: BackdropFilter(
            filter: ImageFilter.blur(
              sigmaX: effectiveBlur,
              sigmaY: effectiveBlur,
            ),
            child: Container(
              padding: padding ?? const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: color ?? theme.glassBaseFill,
                borderRadius: effectiveRadius,
                border: customBorder ?? Border.all(
                  color: borderColor ?? theme.borderLight,
                  width: 1,
                ),
                boxShadow: shadows ?? [
                  BoxShadow(
                    color: theme.glassShadowColor,
                    blurRadius: 24,
                    offset: const Offset(0, 8),
                  ),
                ],
              ),
              child: Material(
                type: MaterialType.transparency,
                child: child,
              ),
            ),
          ),
        ),
      ),
    );

    if (onTap != null) {
      return InkWell(
        onTap: onTap,
        borderRadius: effectiveRadius,
        child: glassBox,
      );
    }
    return glassBox;
  }
}
