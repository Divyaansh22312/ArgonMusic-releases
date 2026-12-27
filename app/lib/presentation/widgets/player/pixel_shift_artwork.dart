import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import '../../../core/settings/app_settings.dart';

/// Pixel Shift ("Pixel Break") transition wrapper for album artwork.
/// On track switch (when enabled and Battery Saver is off), captures the
/// outgoing album cover bitmap and fractures it into an 8x8 grid of digital
/// image tiles that fly apart in randomized vectors while the new cover
/// reconstructs cleanly underneath.
class PixelShiftArtwork extends StatefulWidget {
  final String trackKey;
  final Widget child;
  final double size;
  final BorderRadius borderRadius;

  const PixelShiftArtwork({
    super.key,
    required this.trackKey,
    required this.child,
    this.size = 300,
    this.borderRadius = const BorderRadius.all(Radius.circular(20)),
  });

  @override
  State<PixelShiftArtwork> createState() => _PixelShiftArtworkState();
}

class _PixelShiftArtworkState extends State<PixelShiftArtwork>
    with SingleTickerProviderStateMixin {
  final GlobalKey _boundaryKey = GlobalKey();
  late final AnimationController _controller;

  ui.Image? _settledImage;
  ui.Image? _outgoingImage;
  late String _activeKey;
  double _dirX = 1.0;
  double _dirY = 0.0;
  int _seed = 0;
  bool _animatingTransition = false;
  Timer? _snapshotTimer;

  @override
  void initState() {
    super.initState();
    _activeKey = widget.trackKey;
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 780),
    );
    _scheduleSnapshotCapture();
  }

  void _scheduleSnapshotCapture() {
    _snapshotTimer?.cancel();
    _snapshotTimer = Timer(const Duration(milliseconds: 420), _captureCurrentArtwork);
  }

  Future<void> _captureCurrentArtwork() async {
    if (!mounted) return;
    try {
      final ctx = _boundaryKey.currentContext;
      if (ctx == null) return;
      final boundary = ctx.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null || !boundary.attached || !boundary.hasSize) return;
      if (boundary.debugNeedsPaint) {
        _scheduleSnapshotCapture();
        return;
      }
      final img = await boundary.toImage(pixelRatio: 1.5);
      if (!mounted) {
        img.dispose();
        return;
      }
      if (!_animatingTransition) {
        _settledImage?.dispose();
        _settledImage = img;
      } else {
        img.dispose();
      }
    } catch (_) {
      // Safe fallback to shader/tile geometry if RepaintBoundary isn't painted yet (e.g. headless tests)
    }
  }

  @override
  void didUpdateWidget(PixelShiftArtwork oldWidget) {
    super.didUpdateWidget(oldWidget);
    final settings = AppSettings();
    final shouldAnimate = settings.pixelShiftEnabled &&
        !settings.batterySaverMode &&
        !settings.reduceMotion;

    if (widget.trackKey != _activeKey) {
      _activeKey = widget.trackKey;
      if (shouldAnimate) {
        _outgoingImage?.dispose();
        _outgoingImage = _settledImage;
        _settledImage = null;

        final rng = math.Random(_activeKey.hashCode ^ DateTime.now().microsecondsSinceEpoch);
        final angle = rng.nextDouble() * math.pi * 2;
        _dirX = math.cos(angle);
        _dirY = math.sin(angle);
        _seed = rng.nextInt(100000);
        setState(() => _animatingTransition = true);
        _controller.forward(from: 0.0).then((_) {
          if (mounted) {
            _outgoingImage?.dispose();
            _outgoingImage = null;
            setState(() => _animatingTransition = false);
            _scheduleSnapshotCapture();
          }
        });
      } else {
        _outgoingImage?.dispose();
        _outgoingImage = null;
        _settledImage?.dispose();
        _settledImage = null;
        _animatingTransition = false;
        _scheduleSnapshotCapture();
      }
    }
  }

  @override
  void dispose() {
    _snapshotTimer?.cancel();
    _controller.dispose();
    _settledImage?.dispose();
    _outgoingImage?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final childView = RepaintBoundary(
      key: _boundaryKey,
      child: widget.child,
    );

    return ClipRRect(
      borderRadius: widget.borderRadius,
      child: SizedBox(
        width: widget.size,
        height: widget.size,
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, child) {
            if (!_animatingTransition && !_controller.isAnimating) {
              return child!;
            }
            final t = _controller.value;
            return Stack(
              fit: StackFit.expand,
              children: [
                // Incoming cover reconstructs cleanly underneath
                Opacity(
                  opacity: Curves.easeOutCubic.transform(t.clamp(0.0, 1.0)),
                  child: Transform.scale(
                    scale: 0.90 + 0.10 * Curves.easeOutBack.transform(t.clamp(0.0, 1.0)),
                    child: child,
                  ),
                ),
                // Outgoing cover shatters into 8x8 physical tiles
                IgnorePointer(
                  child: CustomPaint(
                    painter: _PixelBreakTilesPainter(
                      outgoingImage: _outgoingImage,
                      progress: t,
                      dirX: _dirX,
                      dirY: _dirY,
                      seed: _seed,
                      accentColor: Theme.of(context).colorScheme.primary,
                    ),
                  ),
                ),
              ],
            );
          },
          child: childView,
        ),
      ),
    );
  }
}

class _PixelBreakTilesPainter extends CustomPainter {
  final ui.Image? outgoingImage;
  final double progress;
  final double dirX;
  final double dirY;
  final int seed;
  final Color accentColor;

  _PixelBreakTilesPainter({
    required this.outgoingImage,
    required this.progress,
    required this.dirX,
    required this.dirY,
    required this.seed,
    required this.accentColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const int grid = 8;
    final cellW = size.width / grid;
    final cellH = size.height / grid;
    final rng = math.Random(seed);

    final img = outgoingImage;
    final srcCellW = img != null ? img.width / grid : 0.0;
    final srcCellH = img != null ? img.height / grid : 0.0;

    for (int row = 0; row < grid; row++) {
      for (int col = 0; col < grid; col++) {
        final normX = (col / (grid - 1)) - 0.5;
        final normY = (row / (grid - 1)) - 0.5;
        final dot = (normX * dirX + normY * dirY + 0.7) / 1.4;
        final stagger = (dot * 0.38 + rng.nextDouble() * 0.24).clamp(0.0, 0.52);
        final localT = ((progress - stagger) / (1.0 - stagger)).clamp(0.0, 1.0);

        if (localT >= 0.99) continue;

        final disperse = Curves.easeInCubic.transform(localT);
        final randAngle = (rng.nextDouble() - 0.5) * 1.6;
        final blastX = normX * 2.2 + dirX * 1.4 + math.cos(randAngle) * 0.5;
        final blastY = normY * 2.2 + dirY * 1.4 + math.sin(randAngle) * 0.5;

        final dx = blastX * disperse * size.width * 0.28;
        final dy = blastY * disperse * size.height * 0.28;
        final tileScale = (1.0 - disperse * 0.65).clamp(0.2, 1.0);

        final cx = col * cellW + cellW * 0.5 + dx;
        final cy = row * cellH + cellH * 0.5 + dy;
        final w = cellW * tileScale;
        final h = cellH * tileScale;

        final dstRect = Rect.fromCenter(center: Offset(cx, cy), width: w, height: h);
        final alpha = (1.0 - disperse).clamp(0.0, 1.0);

        if (img != null) {
          final srcRect = Rect.fromLTWH(col * srcCellW, row * srcCellH, srcCellW, srcCellH);
          final paint = Paint()..color = Colors.white.withValues(alpha: alpha);
          canvas.drawImageRect(img, srcRect, dstRect, paint);
          canvas.drawRect(
            dstRect,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 0.8
              ..color = accentColor.withValues(alpha: alpha * 0.45),
          );
        } else {
          final tint = Color.lerp(
            Colors.black,
            accentColor,
            ((row + col) % 3) * 0.28 + 0.18,
          )!
              .withValues(alpha: alpha * 0.72);
          canvas.drawRect(dstRect, Paint()..color = tint);
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _PixelBreakTilesPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.seed != seed ||
      oldDelegate.outgoingImage != outgoingImage;
}
