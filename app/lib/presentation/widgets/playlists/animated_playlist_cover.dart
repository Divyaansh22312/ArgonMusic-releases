import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../../core/settings/app_settings.dart';
import '../../../core/theme/argon_theme.dart';
import '../../../core/theme/argon_typography.dart';
import '../../../core/widgets/argon_artwork.dart';
import '../../../domain/playlists/playlist_cover_models.dart';
import '../../../domain/playlists/playlist_cover_service.dart';

/// Bespoke animated playlist artwork inspired by curated editorial motion covers.
/// Automatically inherits active ArgonTheme colors when configured with `theme_sync`,
/// pauses animations under Reduce Motion / High Performance mode, and isolates repaints.
class AnimatedPlaylistCover extends StatefulWidget {
  final String playlistId;
  final String title;
  final int? fallbackColorValue;
  final int? fallbackIconCode;
  final CustomPlaylistCoverConfig? configOverride;
  final List<String> trackCoverUrls;
  final BorderRadius borderRadius;
  final double? width;
  final double? height;
  final bool showEditorialTitle;

  const AnimatedPlaylistCover({
    super.key,
    required this.playlistId,
    required this.title,
    this.fallbackColorValue,
    this.fallbackIconCode,
    this.configOverride,
    this.trackCoverUrls = const [],
    this.borderRadius = const BorderRadius.all(Radius.circular(14)),
    this.width,
    this.height,
    this.showEditorialTitle = true,
  });

  @override
  State<AnimatedPlaylistCover> createState() => _AnimatedPlaylistCoverState();
}

class _AnimatedPlaylistCoverState extends State<AnimatedPlaylistCover>
    with SingleTickerProviderStateMixin {
  late final AnimationController _animController;

  @override
  void initState() {
    super.initState();
    _animController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 9),
    );
    _syncAnimationState();
    PlaylistCoverService.instance.addListener(_onServiceChanged);
    AppSettings().addListener(_onServiceChanged);
  }

  @override
  void didUpdateWidget(covariant AnimatedPlaylistCover oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncAnimationState();
  }

  void _onServiceChanged() {
    if (!mounted) return;
    _syncAnimationState();
    setState(() {});
  }

  CustomPlaylistCoverConfig _activeConfig() {
    return widget.configOverride ??
        PlaylistCoverService.instance.resolveConfig(
          playlistId: widget.playlistId,
          title: widget.title,
          fallbackColorValue: widget.fallbackColorValue,
          fallbackIconCode: widget.fallbackIconCode,
        );
  }

  void _syncAnimationState() {
    final settings = AppSettings();
    final cfg = _activeConfig();
    final validUrls = widget.trackCoverUrls.where((u) => u.trim().isNotEmpty).take(1);
    final hasExplicitCustomStyle =
        PlaylistCoverService.instance.getSavedConfig(widget.playlistId) != null;
    final willShowCollage = validUrls.isNotEmpty &&
        (cfg.style == AnimatedCoverStyle.dynamicCollage || !hasExplicitCustomStyle);
    final hasCustomStaticCover = AppSettings().getCustomPlaylistCover(widget.playlistId) != null;
    final shouldAnimate = !willShowCollage &&
        !hasCustomStaticCover &&
        cfg.animate &&
        settings.animatedCoverArt &&
        !settings.reduceMotion &&
        !settings.highPerformanceMode &&
        !settings.gamingMode &&
        !Platform.environment.containsKey('FLUTTER_TEST');
    if (shouldAnimate) {
      if (!_animController.isAnimating) {
        _animController.repeat();
      }
    } else {
      if (_animController.isAnimating) {
        _animController.stop();
      }
    }
  }

  @override
  void dispose() {
    PlaylistCoverService.instance.removeListener(_onServiceChanged);
    AppSettings().removeListener(_onServiceChanged);
    _animController.dispose();
    super.dispose();
  }

  List<Color> _resolveColors(CustomPlaylistCoverConfig cfg, ArgonThemeData theme) {
    if (cfg.paletteId == 'theme_sync' || cfg.customColors.isEmpty) {
      final accent = theme.accent;
      final hsl = HSLColor.fromColor(accent);
      final c1 = hsl.withLightness((hsl.lightness + 0.08).clamp(0.15, 0.85)).toColor();
      final c2 = hsl
          .withHue((hsl.hue + 42) % 360)
          .withSaturation((hsl.saturation * 0.9 + 0.1).clamp(0.25, 0.95))
          .toColor();
      final c3 = theme.isLight
          ? hsl.withLightness(0.88).toColor()
          : hsl.withLightness(0.14).toColor();
      return [c1, c2, c3];
    }
    final colors = cfg.customColors.map((v) => Color(v)).toList();
    while (colors.length < 3) {
      colors.add(colors.last.withValues(alpha: 0.6));
    }
    return colors;
  }

  @override
  Widget build(BuildContext context) {
    final customCover = AppSettings().getCustomPlaylistCover(widget.playlistId);
    if (customCover != null) {
      final gradA = Color(customCover['gradientA'] as int? ?? 0xFF7C3AED);
      final gradB = Color(customCover['gradientB'] as int? ?? 0xFF06B6D4);
      final titleText = (customCover['customTitle'] as String?)?.trim();
      final imgPath = customCover['imagePath'] as String?;
      final fontStyle = customCover['fontStyle'] as String? ?? 'Bold';

      TextStyle titleTs() {
        switch (fontStyle) {
          case 'Editorial':
            return const TextStyle(color: Colors.white, fontSize: 16, fontStyle: FontStyle.italic, fontWeight: FontWeight.w600);
          case 'Minimal':
            return const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w300, letterSpacing: 1.8);
          case 'Mono':
            return const TextStyle(color: Colors.white, fontSize: 14, fontFamily: 'monospace', fontWeight: FontWeight.w700);
          default:
            return const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w900);
        }
      }

      return ClipRRect(
        borderRadius: widget.borderRadius,
        child: Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [gradA, gradB],
            ),
          ),
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (imgPath != null && imgPath.isNotEmpty && File(imgPath).existsSync())
                Image.file(File(imgPath), fit: BoxFit.cover),
              Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Colors.transparent, Colors.black.withValues(alpha: 0.65)],
                  ),
                ),
              ),
              Align(
                alignment: Alignment.bottomLeft,
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: Text(
                    (titleText != null && titleText.isNotEmpty) ? titleText : widget.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: titleTs(),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }
    final theme = ArgonTheme.of(context);
    final cfg = _activeConfig();
    final colors = _resolveColors(cfg, theme);
    final emblem = PlaylistCoverIcons.resolve(cfg.iconCode);
    final validUrls = widget.trackCoverUrls.where((u) => u.trim().isNotEmpty).toSet().take(4).toList();
    final hasExplicitCustomStyle =
        PlaylistCoverService.instance.getSavedConfig(widget.playlistId) != null;
    final showSongCollage = validUrls.isNotEmpty &&
        (cfg.style == AnimatedCoverStyle.dynamicCollage || !hasExplicitCustomStyle);

    return RepaintBoundary(
      child: Container(
        width: widget.width,
        height: widget.height,
        decoration: BoxDecoration(
          borderRadius: widget.borderRadius,
          border: Border.all(
            color: theme.isLight
                ? Colors.black.withValues(alpha: 0.08)
                : Colors.white.withValues(alpha: 0.14),
            width: 1,
          ),
        ),
        child: ClipRRect(
          borderRadius: widget.borderRadius,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final w = constraints.maxWidth.isFinite ? constraints.maxWidth : 160.0;
              final h = constraints.maxHeight.isFinite ? constraints.maxHeight : 160.0;
              final minDim = math.min(w, h);
              final isMini = minDim < 110;

              return Stack(
                fit: StackFit.expand,
                children: [
                  if (showSongCollage)
                    _buildDynamicCollage(validUrls, colors)
                  else
                    AnimatedBuilder(
                      animation: _animController,
                      builder: (context, _) {
                        return CustomPaint(
                          painter: _PlaylistCoverMotionPainter(
                            progress: _animController.value,
                            style: cfg.style == AnimatedCoverStyle.dynamicCollage
                                ? AnimatedCoverStyle.auroraMesh
                                : cfg.style,
                            colors: colors,
                            title: widget.title,
                            editorialLabel: cfg.customLabel,
                            isLightTheme: theme.isLight && cfg.paletteId == 'theme_sync',
                          ),
                          size: Size(w, h),
                        );
                      },
                    ),

                  // Crisp editorial top pill / year / mood tag & subtle foreground contrast vignette
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.black.withValues(alpha: 0.12),
                          Colors.transparent,
                          Colors.black.withValues(alpha: 0.42),
                        ],
                        stops: const [0.0, 0.45, 1.0],
                      ),
                    ),
                  ),

                  // Foreground emblem + editorial label
                  Padding(
                    padding: EdgeInsets.all((minDim * 0.085).clamp(6.0, 16.0)),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            if (cfg.customLabel != null && cfg.customLabel!.isNotEmpty && !isMini)
                              Flexible(
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2.5),
                                  decoration: BoxDecoration(
                                    color: Colors.black.withValues(alpha: 0.35),
                                    borderRadius: BorderRadius.circular(5),
                                    border: Border.all(
                                      color: Colors.white.withValues(alpha: 0.24),
                                      width: 0.7,
                                    ),
                                  ),
                                  child: Text(
                                    cfg.customLabel!.toUpperCase(),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontFamily: ArgonTypography.fontFamily,
                                      fontSize: (minDim * 0.062).clamp(8.0, 10.5),
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: 1.0,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                              )
                            else
                              const SizedBox.shrink(),
                            Icon(
                              emblem,
                              color: Colors.white.withValues(alpha: 0.88),
                              size: (minDim * 0.14).clamp(14.0, 24.0),
                              shadows: const [
                                Shadow(color: Colors.black45, blurRadius: 8),
                              ],
                            ),
                          ],
                        ),
                        const Spacer(),
                        if (widget.showEditorialTitle && !isMini)
                          Text(
                            widget.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: ArgonTypography.fontFamily,
                              fontSize: (minDim * 0.115).clamp(12.0, 20.0),
                              fontWeight: FontWeight.w800,
                              height: 1.08,
                              letterSpacing: -0.4,
                              color: Colors.white,
                              shadows: const [
                                Shadow(color: Colors.black54, blurRadius: 10, offset: Offset(0, 2)),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildDynamicCollage(List<String> urls, List<Color> colors) {
    return AnimatedBuilder(
      animation: _animController,
      builder: (context, child) {
        final t = _animController.value * 2 * math.pi;
        final scale = 1.05 + 0.04 * math.sin(t);
        final dx = 4.0 * math.cos(t);
        final dy = 4.0 * math.sin(t);
        return Transform.translate(
          offset: Offset(dx, dy),
          child: Transform.scale(
            scale: scale,
            child: child,
          ),
        );
      },
      child: urls.length == 1
          ? ArgonArtworkImage(
              url: urls.first,
              fit: BoxFit.cover,
              showGlassBorder: false,
            )
          : Column(
              children: [
                Expanded(
                  child: Row(
                    children: [
                      Expanded(
                        child: ArgonArtworkImage(
                          url: urls[0],
                          fit: BoxFit.cover,
                          borderRadius: BorderRadius.zero,
                          showGlassBorder: false,
                        ),
                      ),
                      Expanded(
                        child: ArgonArtworkImage(
                          url: urls.length > 1 ? urls[1] : urls[0],
                          fit: BoxFit.cover,
                          borderRadius: BorderRadius.zero,
                          showGlassBorder: false,
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: Row(
                    children: [
                      Expanded(
                        child: ArgonArtworkImage(
                          url: urls.length > 2 ? urls[2] : urls.last,
                          fit: BoxFit.cover,
                          borderRadius: BorderRadius.zero,
                          showGlassBorder: false,
                        ),
                      ),
                      Expanded(
                        child: ArgonArtworkImage(
                          url: urls.length > 3 ? urls[3] : urls.first,
                          fit: BoxFit.cover,
                          borderRadius: BorderRadius.zero,
                          showGlassBorder: false,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}

class _PlaylistCoverMotionPainter extends CustomPainter {
  final double progress;
  final AnimatedCoverStyle style;
  final List<Color> colors;
  final String title;
  final String? editorialLabel;
  final bool isLightTheme;

  _PlaylistCoverMotionPainter({
    required this.progress,
    required this.style,
    required this.colors,
    required this.title,
    this.editorialLabel,
    required this.isLightTheme,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rect = Offset.zero & size;
    final theta = progress * 2 * math.pi;

    final primary = colors[0];
    final secondary = colors[1];
    final baseDeep = colors[2];

    // Base rich gradient canvas
    final bgPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment(-0.8 + 0.25 * math.cos(theta), -1.0),
        end: Alignment(0.8 - 0.25 * math.sin(theta), 1.0),
        colors: [
          Color.lerp(baseDeep, Colors.black, isLightTheme ? 0.18 : 0.45)!,
          Color.lerp(primary, baseDeep, 0.55)!,
          Color.lerp(secondary, baseDeep, 0.65)!,
        ],
      ).createShader(rect);
    canvas.drawRect(rect, bgPaint);

    switch (style) {
      case AnimatedCoverStyle.auroraMesh:
        _paintAuroraMesh(canvas, size, theta, primary, secondary);
        break;
      case AnimatedCoverStyle.orbitalVinyl:
        _paintOrbitalVinyl(canvas, size, theta, primary, secondary);
        break;
      case AnimatedCoverStyle.prismWaves:
        _paintPrismWaves(canvas, size, theta, primary, secondary);
        break;
      case AnimatedCoverStyle.kineticType:
        _paintKineticType(canvas, size, theta, primary, secondary);
        break;
      case AnimatedCoverStyle.dynamicCollage:
        _paintAuroraMesh(canvas, size, theta, primary, secondary);
        break;
    }
  }

  void _paintAuroraMesh(Canvas canvas, Size size, double theta, Color c1, Color c2) {
    final orb1Center = Offset(
      size.width * (0.32 + 0.24 * math.sin(theta)),
      size.height * (0.35 + 0.18 * math.cos(theta)),
    );
    final orb1Radius = size.shortestSide * 0.72;
    canvas.drawCircle(
      orb1Center,
      orb1Radius,
      Paint()
        ..shader = RadialGradient(
          colors: [
            c1.withValues(alpha: 0.85),
            c1.withValues(alpha: 0.25),
            Colors.transparent,
          ],
          stops: const [0.0, 0.55, 1.0],
        ).createShader(Rect.fromCircle(center: orb1Center, radius: orb1Radius)),
    );

    final orb2Center = Offset(
      size.width * (0.72 - 0.22 * math.cos(theta * 1.0)),
      size.height * (0.68 - 0.20 * math.sin(theta * 1.0)),
    );
    final orb2Radius = size.shortestSide * 0.65;
    canvas.drawCircle(
      orb2Center,
      orb2Radius,
      Paint()
        ..shader = RadialGradient(
          colors: [
            c2.withValues(alpha: 0.78),
            c2.withValues(alpha: 0.22),
            Colors.transparent,
          ],
          stops: const [0.0, 0.52, 1.0],
        ).createShader(Rect.fromCircle(center: orb2Center, radius: orb2Radius)),
    );

    // Specular subtle top highlight
    final highlightCenter = Offset(
      size.width * (0.5 + 0.15 * math.sin(theta * 2)),
      size.height * 0.18,
    );
    final highlightRadius = size.shortestSide * 0.45;
    canvas.drawCircle(
      highlightCenter,
      highlightRadius,
      Paint()
        ..shader = RadialGradient(
          colors: [
            Colors.white.withValues(alpha: 0.22),
            Colors.transparent,
          ],
        ).createShader(Rect.fromCircle(center: highlightCenter, radius: highlightRadius)),
    );
  }

  void _paintOrbitalVinyl(Canvas canvas, Size size, double theta, Color c1, Color c2) {
    final center = Offset(size.width * 0.52, size.height * 0.48);
    final maxR = size.shortestSide * 0.48;

    // Ambient glow behind vinyl rings
    canvas.drawCircle(
      center,
      maxR * 1.35,
      Paint()
        ..shader = RadialGradient(
          colors: [c1.withValues(alpha: 0.55), Colors.transparent],
        ).createShader(Rect.fromCircle(center: center, radius: maxR * 1.35)),
    );

    for (int i = 0; i < 4; i++) {
      final r = maxR * (0.35 + i * 0.20);
      final sweepStart = theta + i * 1.1;
      final ringPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = (size.shortestSide * 0.025).clamp(1.5, 4.0)
        ..shader = SweepGradient(
          center: Alignment.center,
          startAngle: 0,
          endAngle: math.pi * 2,
          transform: GradientRotation(sweepStart),
          colors: [
            Colors.white.withValues(alpha: 0.04),
            c2.withValues(alpha: 0.65),
            Colors.white.withValues(alpha: 0.85),
            c1.withValues(alpha: 0.35),
            Colors.white.withValues(alpha: 0.04),
          ],
        ).createShader(Rect.fromCircle(center: center, radius: r));
      canvas.drawCircle(center, r, ringPaint);
    }
  }

  void _paintPrismWaves(Canvas canvas, Size size, double theta, Color c1, Color c2) {
    for (int i = 0; i < 4; i++) {
      final phase = theta + i * 1.25;
      final path = Path();
      final baseY = size.height * (0.20 + i * 0.20);
      path.moveTo(0, baseY);
      path.cubicTo(
        size.width * 0.33,
        baseY + math.sin(phase) * size.height * 0.14,
        size.width * 0.66,
        baseY - math.cos(phase) * size.height * 0.14,
        size.width,
        baseY + math.sin(phase + 0.8) * size.height * 0.08,
      );
      path.lineTo(size.width, size.height);
      path.lineTo(0, size.height);
      path.close();

      final paint = Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            (i.isEven ? c1 : c2).withValues(alpha: 0.34),
            Colors.white.withValues(alpha: 0.10),
            Colors.transparent,
          ],
        ).createShader(Offset.zero & size);
      canvas.drawPath(path, paint);
    }
  }

  void _paintKineticType(Canvas canvas, Size size, double theta, Color c1, Color c2) {
    _paintAuroraMesh(canvas, size, theta, c1, c2);

    final displayWord = (editorialLabel != null && editorialLabel!.trim().isNotEmpty
            ? editorialLabel!
            : (title.trim().isNotEmpty ? title : 'ARGON'))
        .toUpperCase();

    canvas.save();
    canvas.translate(size.width * 0.5, size.height * 0.5);
    canvas.rotate(-0.18);

    final fontSize = (size.shortestSide * 0.22).clamp(16.0, 42.0);
    final tp = TextPainter(
      text: TextSpan(
        text: '$displayWord  •  $displayWord  •  $displayWord',
        style: TextStyle(
          fontFamily: ArgonTypography.fontFamily,
          fontSize: fontSize,
          fontWeight: FontWeight.w900,
          letterSpacing: 1.5,
          color: Colors.white.withValues(alpha: 0.14),
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();

    for (int row = -2; row <= 2; row++) {
      final direction = row.isEven ? 1.0 : -1.0;
      final shift = direction * math.sin(theta) * 18.0;
      tp.paint(
        canvas,
        Offset(-tp.width * 0.5 + shift, row * fontSize * 1.18 - fontSize * 0.5),
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _PlaylistCoverMotionPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.style != style ||
        oldDelegate.title != title ||
        oldDelegate.editorialLabel != editorialLabel ||
        oldDelegate.isLightTheme != isLightTheme ||
        oldDelegate.colors[0] != colors[0] ||
        oldDelegate.colors[1] != colors[1];
  }
}
