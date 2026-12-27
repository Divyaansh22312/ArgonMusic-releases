import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'constellation_lyrics_engine.dart';

/// Measures a single line of [text] at [baseStyle] and smoothly shrinks its
/// fontSize whenever it would overflow [maxWidth] (e.g. on narrow Android phones),
/// preventing mid-word wrapping or left/right clipping across all kinetic painters.
double _fitSingleLineFontSize(
  String text,
  TextStyle baseStyle,
  double maxWidth, {
  double minSize = 12.0,
}) {
  final startSize = baseStyle.fontSize ?? 32.0;
  if (text.isEmpty || maxWidth <= 20.0) return startSize;
  final probe = TextPainter(
    text: TextSpan(text: text, style: baseStyle),
    textDirection: TextDirection.ltr,
    maxLines: 1,
  )..layout();
  if (probe.width <= maxWidth || probe.width <= 0) return startSize;
  final ratio = (maxWidth / probe.width).clamp(0.25, 1.0);
  return (startSize * ratio).clamp(minSize, startSize);
}

/// Resolves expressive contextual emoji/symbols next to salient lyric words
/// (inspired by kinetic lock-screen lyric typography).
class KineticSymbolMatcher {
  static const Map<String, String> _exactMap = {
    'karma': '💋',
    'kiss': '💋',
    'lips': '💋',
    'perfume': '🧴',
    'scent': '✨',
    'cologne': '🧴',
    'you': '👤',
    'someone': '👤',
    'nobody': '👤',
    'stranger': '👤',
    'love': '❤️',
    'heart': '❤️',
    'baby': '❤️',
    'darling': '❤️',
    'broken': '💔',
    'heartbreak': '💔',
    'hurt': '💔',
    'fire': '🔥',
    'burn': '🔥',
    'burning': '🔥',
    'flame': '🔥',
    'star': '✨',
    'stars': '✨',
    'starboy': '✨',
    'shine': '✨',
    'glow': '✨',
    'moon': '🌙',
    'midnight': '🌙',
    'night': '🌙',
    'dream': '🌙',
    'dreams': '🌙',
    'rain': '💧',
    'tears': '💧',
    'cry': '💧',
    'crying': '💧',
    'ocean': '🌊',
    'waves': '🌊',
    'time': '⏳',
    'clock': '⏳',
    'forever': '⏳',
    'wait': '⏳',
    'money': '💎',
    'gold': '💎',
    'diamond': '💎',
    'diamonds': '💎',
    'racks': '💎',
    'crown': '👑',
    'king': '👑',
    'queen': '👑',
    'music': '🎵',
    'song': '🎵',
    'melody': '🎵',
    'dance': '🎵',
    'car': '🚗',
    'drive': '🚗',
    'driving': '🚗',
    'road': '🛣️',
    'phone': '📱',
    'call': '📱',
    'eyes': '👁️',
    'look': '👁️',
    'sun': '☀️',
    'light': '☀️',
    'angel': '🕊️',
    'heaven': '🕊️',
    'world': '🌍',
    'rose': '🌹',
    'roses': '🌹',
    'flower': '🌸',
    'thunder': '⚡',
    'lightning': '⚡',
    'electric': '⚡',
  };

  /// Returns an optional contextual symbol for a lyric word, avoiding visual clutter
  /// by only decorating exact semantic matches.
  static String? symbolForWord(String rawWord) {
    final clean = rawWord
        .toLowerCase()
        .replaceAll(RegExp(r"[^\p{L}\p{N}]", unicode: true), '');
    if (clean.length < 3) return null;
    return _exactMap[clean];
  }
}

/// Upgraded Constellation Web painter with 60fps directional motion blur trails,
/// theme-aware light/dark ink support, and custom font family support.
class ConstellationWebPainter extends CustomPainter {
  final ConstellationFrameState frame;
  final Color inkColor;
  final Color accentColor;
  final bool motionBlurEnabled;
  final String fontFamily;
  final double scale;

  const ConstellationWebPainter({
    required this.frame,
    this.inkColor = Colors.white,
    this.accentColor = const Color(0xFFFF6B7A),
    this.motionBlurEnabled = true,
    this.fontFamily = 'Segoe UI',
    this.scale = 1.30,
  });

  Offset _nodePoint(ConstellationWordNode node, Size size) {
    final isNarrow = size.width < 560;
    if (isNarrow) {
      // Keep constellation nodes inside safe portrait phone margins below clock & above bottom badge
      final x = (0.14 + node.xNorm * 0.72) * size.width;
      final y = (0.24 + node.yNorm * 0.60) * size.height;
      return Offset(x, y);
    }
    return Offset(node.xNorm * size.width, node.yNorm * size.height);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final phrase = frame.phrase;
    if (phrase == null || frame.activeNodeIndex < 0) return;

    final activeIdx = frame.activeNodeIndex.clamp(0, phrase.nodes.length - 1);
    final prevIdx = frame.previousNodeIndex.clamp(0, phrase.nodes.length - 1);
    final easedTravel =
        Curves.easeOutCubic.transform(frame.reticleTravelProgress.clamp(0.0, 1.0));
    final isLightInk = inkColor.computeLuminance() > 0.5;
    final shadowInk = isLightInk ? Colors.black : Colors.white;

    // 1. Draw geometric straight connecting edges up to activeIdx
    for (final edge in phrase.edges) {
      if (edge.fromIndex > activeIdx || edge.toIndex > activeIdx) continue;
      final p1 = _nodePoint(phrase.nodes[edge.fromIndex], size);
      var p2 = _nodePoint(phrase.nodes[edge.toIndex], size);
      if (edge.toIndex == activeIdx) {
        p2 = Offset.lerp(p1, p2, easedTravel) ?? p2;
      }

      final linePaint = Paint()
        ..color = inkColor.withValues(
          alpha: edge.isSecondary ? 0.34 : 0.72,
        )
        ..strokeWidth = edge.isSecondary ? 0.75 : 1.15
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(p1, p2, linePaint);
    }

    // 2. Draw revealed word nodes & labels with guaranteed non-overlapping bounding rects
    final placedRects = <Rect>[];
    for (int i = 0; i <= activeIdx; i++) {
      final node = phrase.nodes[i];
      final pos = _nodePoint(node, size);
      final isCurrent = i == activeIdx;
      final isEmph = node.isEmphasized;
      final age = activeIdx - i;

      // Subtle glowing star node
      if (isCurrent) {
        canvas.drawCircle(
          pos,
          7.5,
          Paint()..color = accentColor.withValues(alpha: 0.28),
        );
      }
      canvas.drawCircle(
        pos,
        isCurrent ? 3.8 : 2.3,
        Paint()..color = inkColor.withValues(alpha: isCurrent ? 1.0 : (0.76 - age * 0.06).clamp(0.32, 0.76)),
      );

      final popT = frame.wordPopProgress.clamp(0.0, 1.0);
      final popEase = Curves.easeOutCubic.transform(popT);
      final double fontSize;
      final FontWeight fontWeight;
      final double alpha;

      if (isCurrent && isEmph) {
        final popScale = 0.88 + 0.12 * Curves.easeOutBack.transform(popT);
        fontSize = (size.width >= 900 ? 40.0 : 26.0) * popScale * scale;
        fontWeight = FontWeight.w800;
        alpha = 0.50 + 0.50 * popEase;
      } else if (isEmph) {
        fontSize = (size.width >= 900 ? 28.0 : 20.0) * scale;
        fontWeight = FontWeight.w700;
        alpha = (0.82 - age * 0.07).clamp(0.38, 0.82);
      } else if (isCurrent) {
        fontSize = (size.width >= 900 ? 26.0 : 19.0) * (0.92 + 0.08 * popEase) * scale;
        fontWeight = FontWeight.w800;
        alpha = 0.50 + 0.50 * popEase;
      } else {
        fontSize = (size.width >= 900 ? 14.0 : 12.0) * scale;
        fontWeight = FontWeight.w500;
        alpha = (0.68 - age * 0.06).clamp(0.30, 0.68);
      }

      final entranceDy = isCurrent ? (1.0 - popEase) * 9.0 : 0.0;
      final maxWordW = size.width * (size.width < 560 ? 0.42 : 0.36);
      final rawStyle = TextStyle(
        fontFamily: fontFamily,
        color: inkColor.withValues(alpha: alpha),
        fontSize: fontSize,
        fontWeight: fontWeight,
        letterSpacing: isEmph ? -0.5 : 0.1,
        shadows: [
          Shadow(
            color: shadowInk.withValues(alpha: isCurrent ? 0.62 : 0.34),
            blurRadius: isCurrent ? 14 : 6,
          ),
          if (isCurrent)
            Shadow(
              color: accentColor.withValues(alpha: 0.55),
              blurRadius: 18,
            ),
        ],
      );
      final fittedSize = _fitSingleLineFontSize(node.text, rawStyle, maxWordW, minSize: 11.0);
      final textStyle = rawStyle.copyWith(fontSize: fittedSize);

      final tp = TextPainter(
        text: TextSpan(text: node.text, style: textStyle),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: maxWordW);

      final minY = size.width < 560 ? 155.0 : 145.0;
      final maxY = math.max(minY, size.height - tp.height - 34.0);
      final dyBelow = (isEmph ? 14.0 : 10.0) + entranceDy;
      final dyAbove = -(tp.height + (isEmph ? 14.0 : 10.0)) + entranceDy;

      double candX = (pos.dx - tp.width / 2)
          .clamp(16.0, math.max(16.0, size.width - tp.width - 16.0));
      double candY = (pos.dy + dyBelow).clamp(minY, maxY);

      // Screen-space collision check against already-placed labels: flip above or nudge cleanly
      Rect candidateRect(double x, double y) =>
          Rect.fromLTWH(x - 6, y - 4, tp.width + 12, tp.height + 8);
      bool collides(Rect r) => placedRects.any((p) => p.overlaps(r));

      if (collides(candidateRect(candX, candY))) {
        final altY = (pos.dy + dyAbove).clamp(minY, maxY);
        if (!collides(candidateRect(candX, altY))) {
          candY = altY;
        } else {
          // Try gentle vertical/horizontal nudges until clean
          for (final shift in const [
            Offset(0, 26),
            Offset(0, -26),
            Offset(28, 0),
            Offset(-28, 0),
            Offset(0, 48),
            Offset(0, -48),
          ]) {
            final nx = (candX + shift.dx).clamp(16.0, math.max(16.0, size.width - tp.width - 16.0)).toDouble();
            final ny = (candY + shift.dy).clamp(minY, maxY).toDouble();
            if (!collides(candidateRect(nx, ny))) {
              candX = nx;
              candY = ny;
              break;
            }
          }
        }
      }

      final textOffset = Offset(candX, candY);
      placedRects.add(candidateRect(candX, candY));

      // Velocity motion blur ghost passes during active word entrance
      if (motionBlurEnabled && isCurrent && popT < 0.85) {
        final blurStrength = (1.0 - popT);
        for (int g = 2; g >= 1; g--) {
          final ghostTp = TextPainter(
            text: TextSpan(
              text: node.text,
              style: textStyle.copyWith(
                color: inkColor.withValues(alpha: alpha * 0.22 * blurStrength / g),
                shadows: const [],
              ),
            ),
            textDirection: TextDirection.ltr,
          )..layout(maxWidth: maxWordW);
          ghostTp.paint(
            canvas,
            textOffset + Offset(0, g * 4.5 * blurStrength),
          );
        }
      }

      tp.paint(canvas, textOffset);
    }

    // 3. Gliding crosshair reticle with directional velocity motion blur
    final prevPos = _nodePoint(phrase.nodes[prevIdx], size);
    final currPos = _nodePoint(phrase.nodes[activeIdx], size);
    final reticlePos = Offset.lerp(prevPos, currPos, easedTravel) ?? currPos;

    if (motionBlurEnabled &&
        prevIdx != activeIdx &&
        frame.reticleTravelProgress < 0.96) {
      final delta = currPos - prevPos;
      final speedFactor = (1.0 - easedTravel).clamp(0.0, 1.0);
      if (delta.distance > 6.0 && speedFactor > 0.03) {
        // Luminous streak along velocity path
        final trailTail =
            Offset.lerp(prevPos, currPos, (easedTravel - 0.24).clamp(0.0, 1.0)) ??
                prevPos;
        canvas.drawLine(
          trailTail,
          reticlePos,
          Paint()
            ..shader = ui.Gradient.linear(
              trailTail,
              reticlePos,
              [
                inkColor.withValues(alpha: 0.0),
                inkColor.withValues(alpha: 0.42 * speedFactor),
              ],
            )
            ..strokeWidth = 7.0
            ..strokeCap = StrokeCap.round
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7),
        );

        // 4 trailing ghost reticles along motion vector
        for (int s = 4; s >= 1; s--) {
          final lagT = (easedTravel - s * 0.055 * speedFactor).clamp(0.0, 1.0);
          final ghostPos = Offset.lerp(prevPos, currPos, lagT) ?? reticlePos;
          final ghostAlpha = (0.28 / s) * speedFactor;
          _drawCrosshairReticle(
            canvas,
            ghostPos,
            opacity: ghostAlpha,
            blurSigma: s * 2.2,
          );
        }
      }
    }

    _drawCrosshairReticle(canvas, reticlePos, opacity: 1.0, blurSigma: 0.0);
  }

  void _drawCrosshairReticle(
    Canvas canvas,
    Offset center, {
    required double opacity,
    required double blurSigma,
  }) {
    const double radius = 15.0;
    const double armExtend = 6.5;

    final haloPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.5
      ..color = inkColor.withValues(alpha: 0.35 * opacity)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, 6.0 + blurSigma);
    canvas.drawCircle(center, radius + 2, haloPaint);

    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.35
      ..color = inkColor.withValues(alpha: 0.96 * opacity);
    if (blurSigma > 0.5) {
      stroke.maskFilter = MaskFilter.blur(BlurStyle.normal, blurSigma);
    }

    canvas.drawCircle(center, radius, stroke);
    canvas.drawLine(
      Offset(center.dx - radius - armExtend, center.dy),
      Offset(center.dx + radius + armExtend, center.dy),
      stroke,
    );
    canvas.drawLine(
      Offset(center.dx, center.dy - radius - armExtend),
      Offset(center.dx, center.dy + radius + armExtend),
      stroke,
    );
    canvas.drawCircle(
      center,
      2.6,
      Paint()..color = inkColor.withValues(alpha: opacity),
    );
  }

  @override
  bool shouldRepaint(covariant ConstellationWebPainter oldDelegate) {
    return oldDelegate.frame.phrase != frame.phrase ||
        oldDelegate.frame.activeNodeIndex != frame.activeNodeIndex ||
        (oldDelegate.frame.reticleTravelProgress - frame.reticleTravelProgress)
                .abs() >
            0.002 ||
        (oldDelegate.frame.wordPopProgress - frame.wordPopProgress).abs() >
            0.002 ||
        oldDelegate.inkColor != inkColor ||
        oldDelegate.accentColor != accentColor ||
        oldDelegate.motionBlurEnabled != motionBlurEnabled ||
        oldDelegate.fontFamily != fontFamily ||
        (oldDelegate.scale - scale).abs() > 0.01;
  }
}

/// Mode 2 (Video 0 — Charlie Puth "Attention" style):
/// Giant bold stacked kinetic lock-screen typography with alternating primary &
/// vibrant accent-colored words, smart contextual icons/emojis beside keywords,
/// and silky vertical motion-blur entrance smears.
class KineticStackPainter extends CustomPainter {
  final ConstellationFrameState frame;
  final Color primaryInk;
  final Color accentInk;
  final bool motionBlurEnabled;
  final String fontFamily;
  final double scale;

  const KineticStackPainter({
    required this.frame,
    required this.primaryInk,
    required this.accentInk,
    this.motionBlurEnabled = true,
    this.fontFamily = 'Segoe UI',
    this.scale = 1.30,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final phrase = frame.phrase;
    if (phrase == null || frame.activeNodeIndex < 0) return;

    final activeIdx = frame.activeNodeIndex.clamp(0, phrase.nodes.length - 1);
    final popT = frame.wordPopProgress.clamp(0.0, 1.0);
    final popEase = Curves.easeOutCubic.transform(popT);
    final isLightInk = primaryInk.computeLuminance() > 0.5;
    final shadowColor = isLightInk ? Colors.black : Colors.white;

    // Show a dynamic 3-word rolling stack centered cleanly below the lock clock
    final windowStart = math.max(0, activeIdx - 2);
    final windowEnd = activeIdx;
    final visibleCount = windowEnd - windowStart + 1;

    final baseFontSize = ((size.shortestSide * 0.105) * scale).clamp(40.0, 128.0);
    final stackCenterY = size.height * 0.57;

    // Pre-layout words in the rolling window to center vertically cleanly
    final layouts = <({
      TextPainter tp,
      String? symbol,
      bool symbolOnLeft,
      bool isActive,
      bool useAccent,
      double scale,
      double alpha,
      double offsetY,
      double blurAmt,
    })>[];

    double totalHeight = 0.0;
    const double lineGap = 6.0;

    for (int i = windowStart; i <= windowEnd; i++) {
      final node = phrase.nodes[i];
      final isActive = i == activeIdx;
      final relPos = i - windowStart; // 0 = top, visibleCount-1 = bottom active
      final useAccent = (i % 2 == 1) || node.isEmphasized;
      final wordColor = useAccent ? accentInk : primaryInk;

      double sizeMult = isActive
          ? (node.isEmphasized ? 1.18 : 1.04)
          : (relPos == 0 && visibleCount == 3 ? 0.72 : 0.88);
      if (node.text.length >= 9) sizeMult *= 0.84;

      final popScale = isActive
          ? (0.78 + 0.22 * Curves.easeOutBack.transform(popT))
          : 1.0;
      final alpha = isActive
          ? (0.28 + 0.72 * popEase)
          : (relPos == 0 && visibleCount == 3 ? 0.62 : 0.86);

      final symbol = KineticSymbolMatcher.symbolForWord(node.text);
      final symbolOnLeft = i.isEven;

      final maxWordW = size.width * (symbol != null ? 0.64 : 0.84);
      final rawStyle = TextStyle(
        fontFamily: fontFamily,
        fontSize: baseFontSize * sizeMult,
        height: 0.96,
        fontWeight: FontWeight.w900,
        letterSpacing: size.width < 520 ? -0.8 : -1.6,
        color: wordColor.withValues(alpha: alpha),
        shadows: [
          Shadow(
            color: shadowColor.withValues(alpha: 0.55),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
          if (useAccent)
            Shadow(
              color: accentInk.withValues(alpha: 0.42 * alpha),
              blurRadius: 24,
            ),
        ],
      );
      final fittedFont = _fitSingleLineFontSize(node.text, rawStyle, maxWordW, minSize: 20.0);

      final tp = TextPainter(
        text: TextSpan(
          text: node.text,
          style: rawStyle.copyWith(fontSize: fittedFont),
        ),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: maxWordW + 8.0);

      final slideShift = isActive ? (1.0 - popEase) * 34.0 : (1.0 - popEase) * 14.0;
      layouts.add((
        tp: tp,
        symbol: symbol,
        symbolOnLeft: symbolOnLeft,
        isActive: isActive,
        useAccent: useAccent,
        scale: popScale,
        alpha: alpha,
        offsetY: slideShift,
        blurAmt: isActive ? (1.0 - popT) : (1.0 - popT) * 0.35,
      ));
      totalHeight += tp.height + lineGap;
    }

    double cursorY = stackCenterY - totalHeight / 2;

    for (final item in layouts) {
      final w = item.tp.width;
      final h = item.tp.height;
      final cx = size.width / 2;
      final cy = cursorY + h / 2 + item.offsetY;

      // Motion blur vertical ghost trails during rapid slide-in
      if (motionBlurEnabled && item.blurAmt > 0.08) {
        final ghostColor =
            (item.useAccent ? accentInk : primaryInk);
        for (int g = 3; g >= 1; g--) {
          final gTp = TextPainter(
            text: TextSpan(
              text: (item.tp.text as TextSpan).text,
              style: (item.tp.text as TextSpan).style?.copyWith(
                color: ghostColor.withValues(
                  alpha: (item.alpha * 0.16 * item.blurAmt) / g,
                ),
                shadows: const [],
              ),
            ),
            textDirection: TextDirection.ltr,
          )..layout(maxWidth: size.width * 0.78);

          canvas.save();
          canvas.translate(cx, cy + g * 8.5 * item.blurAmt);
          canvas.scale(item.scale, item.scale * (1.0 + 0.06 * item.blurAmt));
          gTp.paint(canvas, Offset(-w / 2, -h / 2));
          canvas.restore();
        }
      }

      canvas.save();
      canvas.translate(cx, cy);
      canvas.scale(item.scale);
      item.tp.paint(canvas, Offset(-w / 2, -h / 2));

      // Contextual icon/emoji beside keyword (like 💋 / 🧴 / 👤 in Video 0)
      if (item.symbol != null) {
        final symTp = TextPainter(
          text: TextSpan(
            text: item.symbol,
            style: TextStyle(
              fontSize: h * 0.56,
              color: Colors.white.withValues(alpha: item.alpha),
              shadows: [
                Shadow(
                  color: accentInk.withValues(alpha: 0.45 * item.alpha),
                  blurRadius: 16,
                ),
              ],
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        final symX = item.symbolOnLeft
            ? (-w / 2 - symTp.width - 14.0)
            : (w / 2 + 14.0);
        symTp.paint(canvas, Offset(symX, -symTp.height / 2));
      }

      canvas.restore();
      cursorY += h + lineGap;
    }
  }

  @override
  bool shouldRepaint(covariant KineticStackPainter oldDelegate) {
    return oldDelegate.frame.phrase != frame.phrase ||
        oldDelegate.frame.activeNodeIndex != frame.activeNodeIndex ||
        (oldDelegate.frame.wordPopProgress - frame.wordPopProgress).abs() >
            0.002 ||
        oldDelegate.primaryInk != primaryInk ||
        oldDelegate.accentInk != accentInk ||
        oldDelegate.motionBlurEnabled != motionBlurEnabled ||
        oldDelegate.fontFamily != fontFamily ||
        (oldDelegate.scale - scale).abs() > 0.01;
  }
}

/// Mode 3 (Video 1 — The Weeknd "Starboy" / Needle style):
/// Dynamically choreographs 3 high-impact kinetic lyric styles across phrases:
///   0. 3D Depth Float — perspective-angled floating lyrics with depth blur
///   1. Poster Block Collage — bold uppercase stacked typography with vibrant
///      rectangular highlight blocks and rotated vertical accent word
///   2. Glowing Metro Timeline — luminous horizontal neon timeline rail with
///      circular word nodes and a smooth gliding progress cursor
class KineticStagePainter extends CustomPainter {
  final ConstellationFrameState frame;
  final Color primaryInk;
  final Color accentColor;
  final Color secondaryGlow;
  final bool motionBlurEnabled;
  final String fontFamily;
  final double beatIntensity;
  final double scale;

  const KineticStagePainter({
    required this.frame,
    required this.primaryInk,
    required this.accentColor,
    required this.secondaryGlow,
    this.motionBlurEnabled = true,
    this.fontFamily = 'Segoe UI',
    this.beatIntensity = 0.0,
    this.scale = 1.30,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final phrase = frame.phrase;
    if (phrase == null || frame.activeNodeIndex < 0) return;

    final modeIndex = phrase.phraseIndex % 3;
    switch (modeIndex) {
      case 0:
        _paintDepthFloat(canvas, size, phrase);
        break;
      case 1:
        _paintPosterCollage(canvas, size, phrase);
        break;
      case 2:
      default:
        _paintMetroTimeline(canvas, size, phrase);
        break;
    }
  }

  // --- Choreography 0: 3D Perspective Depth Float ---
  void _paintDepthFloat(
    Canvas canvas,
    Size size,
    ConstellationPhrase phrase,
  ) {
    final activeIdx = frame.activeNodeIndex.clamp(0, phrase.nodes.length - 1);
    final popT = frame.wordPopProgress.clamp(0.0, 1.0);
    final ease = Curves.easeOutCubic.transform(popT);
    final isLightInk = primaryInk.computeLuminance() > 0.5;
    final shadowCol = isLightInk ? Colors.black : Colors.white;

    // Group phrase into 2 lines around active word
    final lineA = <int>[];
    final lineB = <int>[];
    final activeLine = phrase.nodes[activeIdx].lineIndex;
    for (int i = 0; i < phrase.nodes.length; i++) {
      if (phrase.nodes[i].lineIndex == activeLine) {
        lineA.add(i);
      } else {
        lineB.add(i);
      }
    }

    final baseSize = (size.width * 0.048).clamp(24.0, 56.0);
    final centerY = size.height * 0.56;

    // Draw background secondary line subtly depth-blurred
    if (lineB.isNotEmpty) {
      final isAfter = phrase.nodes[lineB.first].lineIndex > activeLine;
      final bgText = lineB.map((idx) => phrase.nodes[idx].text).join(' ');
      final bgY = isAfter ? centerY + baseSize * 1.45 : centerY - baseSize * 1.45;
      final bgTp = TextPainter(
        text: TextSpan(
          text: bgText,
          style: TextStyle(
            fontFamily: fontFamily,
            fontSize: baseSize * 0.72,
            fontWeight: FontWeight.w500,
            color: primaryInk.withValues(alpha: 0.24),
            shadows: [
              Shadow(
                color: primaryInk.withValues(alpha: 0.22),
                blurRadius: 12,
              ),
            ],
          ),
        ),
        textDirection: TextDirection.ltr,
        textAlign: TextAlign.center,
      )..layout(maxWidth: size.width * 0.84);

      canvas.save();
      canvas.translate(size.width / 2, bgY);
      canvas.skew(-0.08, 0.0);
      bgTp.paint(canvas, Offset(-bgTp.width / 2, -bgTp.height / 2));
      canvas.restore();
    }

    // Draw active line word-by-word with scale-pop + horizontal motion blur
    final spans = <InlineSpan>[];
    for (final idx in lineA) {
      final node = phrase.nodes[idx];
      final isCurrent = idx == activeIdx;
      final isPast = idx < activeIdx;
      final wordColor = isCurrent
          ? (node.isEmphasized ? accentColor : primaryInk)
          : (isPast
              ? primaryInk.withValues(alpha: 0.86)
              : primaryInk.withValues(alpha: 0.30));

      spans.add(
        TextSpan(
          text: '${node.text} ',
          style: TextStyle(
            fontFamily: fontFamily,
            fontSize: isCurrent
                ? baseSize * (1.06 + 0.14 * ease)
                : baseSize * (isPast ? 0.96 : 0.88),
            fontWeight: isCurrent || node.isEmphasized
                ? FontWeight.w900
                : FontWeight.w600,
            fontStyle: isCurrent ? FontStyle.normal : FontStyle.italic,
            color: wordColor,
            shadows: [
              Shadow(
                color: shadowCol.withValues(alpha: 0.45),
                blurRadius: 14,
              ),
              if (isCurrent)
                Shadow(
                  color: accentColor.withValues(alpha: 0.65),
                  blurRadius: 22,
                ),
            ],
          ),
        ),
      );
    }

    final activeTp = TextPainter(
      text: TextSpan(children: spans),
      textDirection: TextDirection.ltr,
      textAlign: TextAlign.center,
    )..layout(maxWidth: size.width * 0.84);

    final floatDriftX = (1.0 - ease) * 22.0;
    final floatScale = 0.96 + 0.04 * ease + beatIntensity * 0.025;

    if (motionBlurEnabled && popT < 0.82) {
      final blurAmt = 1.0 - popT;
      for (int g = 2; g >= 1; g--) {
        canvas.save();
        canvas.translate(size.width / 2 + floatDriftX + g * 9.0 * blurAmt, centerY);
        canvas.scale(floatScale);
        canvas.saveLayer(
          Rect.fromCenter(
            center: Offset.zero,
            width: activeTp.width + 40,
            height: activeTp.height + 40,
          ),
          Paint()
            ..color = Color.fromRGBO(255, 255, 255, (0.20 * blurAmt) / g),
        );
        activeTp.paint(canvas, Offset(-activeTp.width / 2, -activeTp.height / 2));
        canvas.restore();
        canvas.restore();
      }
    }

    canvas.save();
    canvas.translate(size.width / 2 + floatDriftX, centerY);
    canvas.scale(floatScale);
    activeTp.paint(canvas, Offset(-activeTp.width / 2, -activeTp.height / 2));
    canvas.restore();
  }

  // --- Choreography 1: Bold Poster Block-Highlight Collage (Starboy "CUT THAT IVORY") ---
  void _paintPosterCollage(
    Canvas canvas,
    Size size,
    ConstellationPhrase phrase,
  ) {
    final activeIdx = frame.activeNodeIndex.clamp(0, phrase.nodes.length - 1);
    final popT = frame.wordPopProgress.clamp(0.0, 1.0);
    final ease = Curves.easeOutCubic.transform(popT);
    final isLightInk = primaryInk.computeLuminance() > 0.5;
    final highlightTextCol = accentColor.computeLuminance() > 0.55
        ? const Color(0xFF101014)
        : Colors.white;

    // Collect revealed words up to activeIdx (cap at 9 for punchy poster composition)
    final startIdx = math.max(0, activeIdx - 8);
    final words = phrase.nodes.sublist(startIdx, activeIdx + 1);
    if (words.isEmpty) return;

    // Reserve last emphasized word as vertical side stamp when >= 5 words shown
    ConstellationWordNode? verticalWord;
    List<ConstellationWordNode> gridWords = words;
    if (words.length >= 5) {
      verticalWord = words.last;
      gridWords = words.sublist(0, words.length - 1);
    }

    // Split gridWords into 2-3 bold poster rows (2 words per row on narrow phones so nothing overflows!)
    final rows = <List<ConstellationWordNode>>[];
    final bool isNarrowPhone = size.width < 560;
    final int perRow = isNarrowPhone ? 2 : 3;
    for (int i = 0; i < gridWords.length; i += perRow) {
      rows.add(gridWords.sublist(i, math.min(i + perRow, gridWords.length)));
    }

    final posterFontSize = ((size.shortestSide * (isNarrowPhone ? 0.072 : 0.082)) * scale)
        .clamp(22.0, 96.0);
    final centerY = size.height * 0.56;
    final rowHeight = posterFontSize * 1.14;
    final totalH = rows.length * rowHeight;
    final startY = (centerY - totalH / 2).clamp(size.height * 0.24, size.height * 0.65);

    const minorSet = {
      'into', 'with', 'the', 'a', 'an', 'of', 'to', 'in', 'on', 'and', 'for', 'my',
    };

    double maxRowWidth = 0.0;

    for (int r = 0; r < rows.length; r++) {
      final row = rows[r];
      final y = startY + r * rowHeight;
      final rowPainters = <({
        TextPainter tp,
        bool isHighlighted,
        bool isOutlined,
        bool isActiveWord,
      })>[];

      double rowW = 0.0;
      for (int c = 0; c < row.length; c++) {
        final w = row[c];
        final globalIdx = startIdx + r * perRow + c;
        final isActiveWord = globalIdx == activeIdx;
        final lower = w.text.toLowerCase().replaceAll(RegExp(r'[^a-z]'), '');
        final isMinor = minorSet.contains(lower);
        final isHighlighted = isActiveWord || (w.isEmphasized && r.isEven);
        final isOutlined = !isHighlighted && !isMinor && ((r + c) % 3 == 2);

        final tp = TextPainter(
          text: TextSpan(
            text: isMinor ? w.text.toLowerCase() : w.text.toUpperCase(),
            style: TextStyle(
              fontFamily: isMinor ? 'Georgia' : fontFamily,
              fontSize: isMinor ? posterFontSize * 0.58 : posterFontSize,
              fontWeight: isMinor ? FontWeight.w500 : FontWeight.w900,
              fontStyle: isMinor ? FontStyle.italic : FontStyle.normal,
              letterSpacing: isMinor ? 0.5 : -1.5,
              foreground: isOutlined
                  ? (Paint()
                    ..style = PaintingStyle.stroke
                    ..strokeWidth = 2.0
                    ..color = primaryInk.withValues(alpha: 0.92))
                  : null,
              color: isOutlined
                  ? null
                  : (isHighlighted ? highlightTextCol : primaryInk),
              shadows: isHighlighted || isOutlined
                  ? const []
                  : [
                      Shadow(
                        color: (isLightInk ? Colors.black : Colors.white)
                            .withValues(alpha: 0.45),
                        blurRadius: 12,
                      ),
                    ],
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();

        rowPainters.add((
          tp: tp,
          isHighlighted: isHighlighted,
          isOutlined: isOutlined,
          isActiveWord: isActiveWord,
        ));
        rowW += tp.width + (isHighlighted ? 26.0 : 14.0);
      }

      if (rowW > maxRowWidth) maxRowWidth = rowW;

      final maxAllowedRowW = size.width * (verticalWord != null && !isNarrowPhone ? 0.74 : 0.88);
      final rowFitScale = rowW > maxAllowedRowW ? (maxAllowedRowW / rowW).clamp(0.42, 1.0) : 1.0;
      final scaledRowW = rowW * rowFitScale;
      double curX = (size.width - scaledRowW) / 2 -
          (verticalWord != null && !isNarrowPhone ? 24.0 : 0.0);
      for (final item in rowPainters) {
        final w = item.tp.width;
        final h = item.tp.height;
        final boxPadX = item.isHighlighted ? 10.0 : 0.0;
        final popScale = (item.isActiveWord
                ? (0.86 + 0.14 * Curves.easeOutBack.transform(popT))
                : 1.0) *
            rowFitScale;
        final motionShiftX = item.isActiveWord ? (1.0 - ease) * 20.0 * rowFitScale : 0.0;

        canvas.save();
        canvas.translate(
          curX + (w / 2 + boxPadX) * rowFitScale + motionShiftX,
          y + rowHeight / 2,
        );
        canvas.scale(popScale);

        if (item.isHighlighted) {
          final rect = Rect.fromCenter(
            center: Offset.zero,
            width: w + 18.0,
            height: h * 0.94,
          );
          if (motionBlurEnabled && item.isActiveWord && popT < 0.85) {
            final b = 1.0 - popT;
            canvas.drawRect(
              rect.shift(Offset(14.0 * b, 0)),
              Paint()
                ..color = accentColor.withValues(alpha: 0.32 * b)
                ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12),
            );
          }
          canvas.drawRect(
            rect,
            Paint()
              ..color = accentColor.withValues(alpha: 0.96),
          );
        }

        item.tp.paint(canvas, Offset(-w / 2, -h / 2));
        canvas.restore();

        curX += (w + (item.isHighlighted ? 26.0 : 14.0)) * rowFitScale;
      }
    }

    // Vertical rotated accent stamp on right side (desktop / wide screens)
    if (verticalWord != null && !isNarrowPhone) {
      final vPop = Curves.easeOutBack.transform(popT);
      final vTp = TextPainter(
        text: TextSpan(
          text: verticalWord.text.toUpperCase(),
          style: TextStyle(
            fontFamily: fontFamily,
            fontSize: posterFontSize * 0.72,
            fontWeight: FontWeight.w900,
            letterSpacing: 1.2,
            color: highlightTextCol,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();

      final stampX = (size.width + math.min(maxRowWidth, size.width * 0.68)) / 2 + 12.0;
      canvas.save();
      canvas.translate(
        stampX.clamp(size.width * 0.65, size.width - 52.0),
        centerY + (1.0 - ease) * 24.0,
      );
      canvas.rotate(math.pi / 2);
      canvas.scale(0.84 + 0.16 * vPop);

      final vRect = Rect.fromCenter(
        center: Offset.zero,
        width: vTp.width + 20.0,
        height: vTp.height + 10.0,
      );
      canvas.drawRect(vRect, Paint()..color = accentColor);
      vTp.paint(canvas, Offset(-vTp.width / 2, -vTp.height / 2));
      canvas.restore();
    }
  }

  // --- Choreography 2: Glowing Horizontal Metro Timeline (Video 1 green node rail) ---
  void _paintMetroTimeline(
    Canvas canvas,
    Size size,
    ConstellationPhrase phrase,
  ) {
    final activeIdx = frame.activeNodeIndex.clamp(0, phrase.nodes.length - 1);
    final prevIdx = frame.previousNodeIndex.clamp(0, phrase.nodes.length - 1);
    final easedTravel =
        Curves.easeOutCubic.transform(frame.reticleTravelProgress.clamp(0.0, 1.0));

    // Display up to 4 words in a sliding window on narrow phones, up to 8 on desktop
    final activeLine = phrase.nodes[activeIdx].lineIndex;
    final allLineIndices = <int>[];
    for (int i = 0; i < phrase.nodes.length; i++) {
      if (phrase.nodes[i].lineIndex == activeLine) {
        allLineIndices.add(i);
      }
    }
    if (allLineIndices.isEmpty) {
      for (int i = 0; i < phrase.nodes.length; i++) {
        allLineIndices.add(i);
      }
    }
    final isNarrowMetro = size.width < 560;
    final maxVisibleNodes = isNarrowMetro ? 4 : 8;
    List<int> lineIndices = allLineIndices;
    if (allLineIndices.length > maxVisibleNodes) {
      final posInLine = math.max(0, allLineIndices.indexOf(activeIdx));
      final winStart = (posInLine - (maxVisibleNodes ~/ 2))
          .clamp(0, allLineIndices.length - maxVisibleNodes);
      lineIndices = allLineIndices.sublist(winStart, winStart + maxVisibleNodes);
    }

    final count = lineIndices.length;
    final railY = size.height * 0.56;
    final leftX = size.width * 0.10;
    final rightX = size.width * 0.90;
    final spanX = math.max(120.0, rightX - leftX);

    double nodeX(int slot) {
      if (count <= 1) return size.width * 0.5;
      return leftX + (slot / (count - 1)) * spanX;
    }

    final activeSlot = math.max(0, lineIndices.indexOf(activeIdx));
    final prevSlot = lineIndices.indexOf(prevIdx);
    final fromSlot = prevSlot >= 0 ? prevSlot : activeSlot;
    final cursorX = ui.lerpDouble(nodeX(fromSlot), nodeX(activeSlot), easedTravel) ??
        nodeX(activeSlot);

    // 1. Subtle dimmed full track rail with gentle metro-line end curves
    final railPath = Path()
      ..moveTo(0, railY + 26)
      ..quadraticBezierTo(leftX * 0.55, railY, leftX, railY)
      ..lineTo(rightX, railY)
      ..quadraticBezierTo(
        rightX + (size.width - rightX) * 0.45,
        railY,
        size.width,
        railY - 26,
      );

    canvas.drawPath(
      railPath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.0
        ..color = primaryInk.withValues(alpha: 0.22),
    );

    // 2. Luminous active glowing progress segment up to cursorX
    final neonColor = secondaryGlow;
    final activePath = Path()
      ..moveTo(0, railY + 26)
      ..quadraticBezierTo(leftX * 0.55, railY, leftX, railY)
      ..lineTo(cursorX, railY);

    // Outer neon bloom
    canvas.drawPath(
      activePath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 10.0
        ..strokeCap = StrokeCap.round
        ..color = neonColor.withValues(alpha: 0.30)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12),
    );
    // Crisp glowing core
    canvas.drawPath(
      activePath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.6
        ..strokeCap = StrokeCap.round
        ..shader = ui.Gradient.linear(
          Offset(leftX, railY),
          Offset(math.max(leftX + 1, cursorX), railY),
          [accentColor, neonColor],
        ),
    );

    // 3. Motion-blurred gliding progress orb on the rail
    if (motionBlurEnabled &&
        fromSlot != activeSlot &&
        frame.reticleTravelProgress < 0.95) {
      final speed = 1.0 - easedTravel;
      for (int g = 3; g >= 1; g--) {
        final gx = ui.lerpDouble(
              nodeX(fromSlot),
              nodeX(activeSlot),
              (easedTravel - g * 0.08 * speed).clamp(0.0, 1.0),
            ) ??
            cursorX;
        canvas.drawCircle(
          Offset(gx, railY),
          7.0 + g * 1.5,
          Paint()
            ..color = neonColor.withValues(alpha: (0.28 * speed) / g)
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, 6.0 + g * 2.0),
        );
      }
    }

    // 4. Circular nodes + synced word labels underneath each node
    final wordFontSize =
        (size.width / math.max(18.0, count * 4.5)).clamp(15.0, 28.0);
    for (int s = 0; s < count; s++) {
      final globalIdx = lineIndices[s];
      final node = phrase.nodes[globalIdx];
      final nx = nodeX(s);
      final isPassed = s <= activeSlot;
      final isCurrent = s == activeSlot;

      // Node ring
      if (isCurrent) {
        canvas.drawCircle(
          Offset(nx, railY),
          14.0 + beatIntensity * 4.0,
          Paint()
            ..color = neonColor.withValues(alpha: 0.32)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10),
        );
      }
      canvas.drawCircle(
        Offset(nx, railY),
        isCurrent ? 8.0 : 5.5,
        Paint()
          ..color = isPassed ? neonColor : primaryInk.withValues(alpha: 0.30),
      );
      canvas.drawCircle(
        Offset(nx, railY),
        isCurrent ? 4.0 : 2.6,
        Paint()..color = isCurrent ? Colors.white : const Color(0xFF0A0A0E),
      );

      final maxLabelW = math.max(54.0, (spanX / math.max(1, count)) + 16.0);
      final labelStyle = TextStyle(
        fontFamily: fontFamily,
        fontSize: isCurrent ? wordFontSize * 1.24 : wordFontSize,
        fontWeight: isCurrent ? FontWeight.w900 : FontWeight.w600,
        color: isCurrent
            ? primaryInk
            : (isPassed
                ? primaryInk.withValues(alpha: 0.78)
                : primaryInk.withValues(alpha: 0.32)),
        shadows: [
          if (isCurrent)
            Shadow(
              color: neonColor.withValues(alpha: 0.72),
              blurRadius: 18,
            ),
        ],
      );
      final fittedLabelSize = _fitSingleLineFontSize(node.text, labelStyle, maxLabelW, minSize: 11.0);
      final tp = TextPainter(
        text: TextSpan(
          text: node.text,
          style: labelStyle.copyWith(fontSize: fittedLabelSize),
        ),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: maxLabelW + 6.0);

      final labelY = railY + (isCurrent ? 22.0 : 26.0);
      final clampedX = (nx - tp.width / 2)
          .clamp(12.0, math.max(12.0, size.width - tp.width - 12.0))
          .toDouble();
      tp.paint(canvas, Offset(clampedX, labelY));
    }

    // Active gliding needle head
    canvas.drawCircle(
      Offset(cursorX, railY),
      6.5,
      Paint()
        ..color = Colors.white
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
    );
    canvas.drawCircle(Offset(cursorX, railY), 4.0, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(covariant KineticStagePainter oldDelegate) {
    return oldDelegate.frame.phrase != frame.phrase ||
        oldDelegate.frame.activeNodeIndex != frame.activeNodeIndex ||
        (oldDelegate.frame.reticleTravelProgress - frame.reticleTravelProgress)
                .abs() >
            0.002 ||
        (oldDelegate.frame.wordPopProgress - frame.wordPopProgress).abs() >
            0.002 ||
        (oldDelegate.beatIntensity - beatIntensity).abs() > 0.03 ||
        oldDelegate.primaryInk != primaryInk ||
        oldDelegate.accentColor != accentColor ||
        oldDelegate.motionBlurEnabled != motionBlurEnabled ||
        oldDelegate.fontFamily != fontFamily ||
        (oldDelegate.scale - scale).abs() > 0.01;
  }
}

/// Mode 4 (v3.8.5 — Echo Wave / Liquid Neon):
/// Dramatic centered active lyric with layered chromatic neon echo ghosts
/// expanding on vocal punch + beat-reactive luminous soundwave horizon line.
class KineticEchoWavePainter extends CustomPainter {
  final ConstellationFrameState frame;
  final Color primaryInk;
  final Color accentColor;
  final Color secondaryGlow;
  final bool motionBlurEnabled;
  final String fontFamily;
  final double beatIntensity;
  final double phase;
  final double scale;

  const KineticEchoWavePainter({
    required this.frame,
    required this.primaryInk,
    required this.accentColor,
    required this.secondaryGlow,
    this.motionBlurEnabled = true,
    this.fontFamily = 'Segoe UI',
    this.beatIntensity = 0.0,
    this.phase = 0.0,
    this.scale = 1.30,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final phrase = frame.phrase;
    if (phrase == null || frame.activeNodeIndex < 0) return;

    final activeIdx = frame.activeNodeIndex.clamp(0, phrase.nodes.length - 1);
    final node = phrase.nodes[activeIdx];
    final popT = frame.wordPopProgress.clamp(0.0, 1.0);
    final ease = Curves.easeOutCubic.transform(popT);
    final cx = size.width * 0.5;
    final cy = size.height * 0.53;

    // 1. Beat-reactive luminous horizon soundwave below lyrics
    final waveY = size.height * 0.74;
    final wavePath = Path();
    const int steps = 64;
    final amp = (14.0 + beatIntensity * 34.0) * scale.clamp(0.8, 1.5);
    for (int i = 0; i <= steps; i++) {
      final u = i / steps;
      final x = size.width * (0.08 + u * 0.84);
      final env = math.sin(u * math.pi);
      final y = waveY +
          math.sin(u * math.pi * 6.0 + phase * 3.0) * amp * env +
          math.cos(u * math.pi * 11.0 - phase * 2.2) * (amp * 0.35) * env;
      if (i == 0) {
        wavePath.moveTo(x, y);
      } else {
        wavePath.lineTo(x, y);
      }
    }
    canvas.drawPath(
      wavePath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 9.0
        ..color = accentColor.withValues(alpha: 0.28)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12),
    );
    canvas.drawPath(
      wavePath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6
        ..shader = ui.Gradient.linear(
          Offset(size.width * 0.08, waveY),
          Offset(size.width * 0.92, waveY),
          [secondaryGlow, accentColor, secondaryGlow],
          const [0.0, 0.5, 1.0],
        ),
    );

    // 2. Previous / Next context lines floating softly above & below
    final ctxSize = ((size.shortestSide * 0.036) * scale).clamp(16.0, 38.0);
    if (activeIdx > 0) {
      final prevText = phrase.nodes[activeIdx - 1].text;
      final pTp = TextPainter(
        text: TextSpan(
          text: prevText,
          style: TextStyle(
            fontFamily: fontFamily,
            fontSize: ctxSize,
            fontWeight: FontWeight.w600,
            color: primaryInk.withValues(alpha: 0.34),
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: size.width * 0.8);
      pTp.paint(canvas, Offset(cx - pTp.width / 2, cy - ctxSize * 3.0));
    }
    if (activeIdx + 1 < phrase.nodes.length) {
      final nextText = phrase.nodes[activeIdx + 1].text;
      final nTp = TextPainter(
        text: TextSpan(
          text: nextText,
          style: TextStyle(
            fontFamily: fontFamily,
            fontSize: ctxSize,
            fontWeight: FontWeight.w600,
            color: primaryInk.withValues(alpha: 0.32),
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: size.width * 0.8);
      nTp.paint(canvas, Offset(cx - nTp.width / 2, cy + ctxSize * 2.2));
    }

    // 3. Giant active word with layered chromatic neon echo trails (auto-fits narrow Android phones!)
    final rawMainSize = ((size.shortestSide * 0.11) * scale).clamp(32.0, 134.0);
    final wordText = node.text.toUpperCase();
    final mainMaxW = size.width * 0.82;
    final mainBaseStyle = TextStyle(
      fontFamily: fontFamily,
      fontSize: rawMainSize,
      fontWeight: FontWeight.w900,
      letterSpacing: size.width < 520 ? -0.8 : -1.5,
      color: primaryInk,
      shadows: [
        Shadow(color: accentColor.withValues(alpha: 0.72), blurRadius: 28),
        Shadow(color: secondaryGlow.withValues(alpha: 0.45), blurRadius: 42),
      ],
    );
    final mainSize = _fitSingleLineFontSize(wordText, mainBaseStyle, mainMaxW, minSize: 22.0);
    final mainScale = 0.84 + 0.16 * Curves.easeOutBack.transform(popT) + beatIntensity * 0.04;

    final echoColors = [secondaryGlow, accentColor];
    for (int layer = 3; layer >= 1; layer--) {
      final spread = layer * (8.0 + (1.0 - ease) * 18.0 + beatIntensity * 8.0);
      final echoCol = echoColors[layer % echoColors.length];
      final eAlpha = ((0.30 / layer) * (motionBlurEnabled ? 1.0 : 0.45)).clamp(0.05, 0.35);
      final eTp = TextPainter(
        text: TextSpan(
          text: wordText,
          style: TextStyle(
            fontFamily: fontFamily,
            fontSize: mainSize,
            fontWeight: FontWeight.w900,
            letterSpacing: size.width < 520 ? -0.8 : -1.5,
            foreground: Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2.4
              ..color = echoCol.withValues(alpha: eAlpha),
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: size.width * 0.90);

      canvas.save();
      canvas.translate(cx, cy);
      canvas.scale(mainScale * (1.0 + layer * 0.045));
      eTp.paint(canvas, Offset(-eTp.width / 2, -eTp.height / 2 + spread * 0.35));
      canvas.restore();
    }

    final mainTp = TextPainter(
      text: TextSpan(
        text: wordText,
        style: mainBaseStyle.copyWith(fontSize: mainSize),
      ),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: size.width * 0.90);

    canvas.save();
    canvas.translate(cx, cy + (1.0 - ease) * 16.0);
    canvas.scale(mainScale);
    mainTp.paint(canvas, Offset(-mainTp.width / 2, -mainTp.height / 2));
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant KineticEchoWavePainter oldDelegate) {
    return oldDelegate.frame.phrase != frame.phrase ||
        oldDelegate.frame.activeNodeIndex != frame.activeNodeIndex ||
        (oldDelegate.frame.wordPopProgress - frame.wordPopProgress).abs() > 0.002 ||
        (oldDelegate.phase - phase).abs() > 0.01 ||
        (oldDelegate.scale - scale).abs() > 0.01 ||
        oldDelegate.primaryInk != primaryInk ||
        oldDelegate.accentColor != accentColor;
  }
}

/// Mode 5 (Ambient Display — Chromatic Drift):
/// A colourful yet minimal lyric canvas featuring three soft, slowly drifting
/// prism color blooms (coral, cyan, amber, violet blended with track accents),
/// a whisper-thin chromatic hairline horizon, and ultra-clean central typography.
class KineticChromaticDriftPainter extends CustomPainter {
  final ConstellationFrameState frame;
  final Color primaryInk;
  final Color accentColor;
  final Color secondaryGlow;
  final bool motionBlurEnabled;
  final String fontFamily;
  final double beatIntensity;
  final double phase;
  final double scale;

  const KineticChromaticDriftPainter({
    required this.frame,
    required this.primaryInk,
    required this.accentColor,
    required this.secondaryGlow,
    this.motionBlurEnabled = true,
    this.fontFamily = 'Segoe UI',
    this.beatIntensity = 0.0,
    this.phase = 0.0,
    this.scale = 1.25,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final phrase = frame.phrase;
    if (phrase == null || frame.activeNodeIndex < 0) return;

    final activeIdx = frame.activeNodeIndex.clamp(0, phrase.nodes.length - 1);
    final node = phrase.nodes[activeIdx];
    final popT = frame.wordPopProgress.clamp(0.0, 1.0);
    final ease = Curves.easeOutCubic.transform(popT);

    final cx = size.width * 0.5;
    final cy = size.height * 0.53;
    final shortSide = size.shortestSide;

    // 1. Vibrant yet airy spectral prism palette (coral, cyan, violet, amber, emerald)
    final paletteHues = <Color>[
      Color.lerp(const Color(0xFFFF4D8D), accentColor, 0.22)!,
      const Color(0xFF00E5FF),
      const Color(0xFFA855F7),
      const Color(0xFFFFB020),
      const Color(0xFF10B981),
    ];

    // 4 soft multi-hue drifting silk aura spheres (translucent, never muddy)
    for (int i = 0; i < 4; i++) {
      final angle = phase * (0.42 + i * 0.13) + i * 1.57;
      final orbitR = shortSide * (0.16 + i * 0.04);
      final center = Offset(
        cx + math.cos(angle) * orbitR * 1.38,
        cy + math.sin(angle * 0.88) * orbitR * 0.78,
      );
      final baseCol = paletteHues[(i + phrase.phraseIndex) % paletteHues.length];
      final cloudRadius = (shortSide * (0.44 + beatIntensity * 0.07)).clamp(150.0, 520.0);
      canvas.drawCircle(
        center,
        cloudRadius,
        Paint()
          ..shader = ui.Gradient.radial(
            center,
            cloudRadius,
            [
              baseCol.withValues(alpha: 0.30 + beatIntensity * 0.10),
              baseCol.withValues(alpha: 0.09),
              Colors.transparent,
            ],
            const [0.0, 0.52, 1.0],
          ),
      );
    }

    // 2. Architectural diagonal prism refraction beam (distinct optical signature)
    final beamShift = math.sin(phase * 0.65) * size.width * 0.06;
    final beamStart = Offset(cx - size.width * 0.42 + beamShift, cy - size.height * 0.18);
    final beamEnd = Offset(cx + size.width * 0.42 + beamShift, cy + size.height * 0.16);
    final cA = paletteHues[phrase.phraseIndex % paletteHues.length];
    final cB = paletteHues[(phrase.phraseIndex + 1) % paletteHues.length];
    final cC = paletteHues[(phrase.phraseIndex + 2) % paletteHues.length];

    canvas.drawLine(
      beamStart,
      beamEnd,
      Paint()
        ..shader = ui.Gradient.linear(
          beamStart,
          beamEnd,
          [
            Colors.transparent,
            cA.withValues(alpha: 0.18 + beatIntensity * 0.08),
            cB.withValues(alpha: 0.22 + beatIntensity * 0.08),
            cC.withValues(alpha: 0.16),
            Colors.transparent,
          ],
          const [0.0, 0.25, 0.5, 0.75, 1.0],
        )
        ..strokeWidth = 22.0 + beatIntensity * 10.0
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 18),
    );
    canvas.drawLine(
      beamStart,
      beamEnd,
      Paint()
        ..shader = ui.Gradient.linear(
          beamStart,
          beamEnd,
          [
            Colors.transparent,
            Colors.white.withValues(alpha: 0.24),
            cB.withValues(alpha: 0.36),
            Colors.transparent,
          ],
          const [0.0, 0.38, 0.62, 1.0],
        )
        ..strokeWidth = 1.2
        ..strokeCap = StrokeCap.round,
    );

    // 3. Full-phrase minimal breadcrumb strip above hero word (distinct from centered Stage stacks)
    final ctxFontSize = ((shortSide * 0.028) * scale).clamp(12.5, 24.0);
    final topCtxY = cy - (shortSide * 0.155).clamp(56.0, 118.0);
    final prevStart = math.max(0, activeIdx - 3);
    final nextEnd = math.min(phrase.nodes.length, activeIdx + 4);
    final ctxParts = phrase.nodes.sublist(prevStart, nextEnd).map((n) => n.text).join('  ·  ');
    final ctxStyle = TextStyle(
      fontFamily: fontFamily,
      fontSize: ctxFontSize,
      fontWeight: FontWeight.w500,
      letterSpacing: 1.0,
      color: primaryInk.withValues(alpha: 0.44),
    );
    final fittedCtx = _fitSingleLineFontSize(ctxParts, ctxStyle, size.width * 0.84, minSize: 10.5);
    final ctxTp = TextPainter(
      text: TextSpan(text: ctxParts, style: ctxStyle.copyWith(fontSize: fittedCtx)),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: size.width * 0.88);
    ctxTp.paint(canvas, Offset(cx - ctxTp.width / 2, topCtxY - ctxTp.height / 2));

    // 4. Multi-stop spectrum needle bar below hero word
    final lineWidth = math.min(size.width * 0.46, 360.0) * (0.94 + beatIntensity * 0.08);
    final lineY = cy + (shortSide * 0.13).clamp(50.0, 100.0);
    final lineStart = Offset(cx - lineWidth * 0.5, lineY);
    final lineEnd = Offset(cx + lineWidth * 0.5, lineY);

    canvas.drawLine(
      lineStart,
      lineEnd,
      Paint()
        ..shader = ui.Gradient.linear(
          lineStart,
          lineEnd,
          [
            Colors.transparent,
            paletteHues[0].withValues(alpha: 0.82),
            paletteHues[1].withValues(alpha: 0.88),
            paletteHues[2].withValues(alpha: 0.85),
            paletteHues[3].withValues(alpha: 0.82),
            Colors.transparent,
          ],
          const [0.0, 0.18, 0.4, 0.62, 0.84, 1.0],
        )
        ..strokeWidth = 2.0
        ..strokeCap = StrokeCap.round,
    );

    final phraseProgress = phrase.nodes.length > 1
        ? activeIdx / (phrase.nodes.length - 1)
        : 0.5;
    final beadX = (cx - lineWidth * 0.36) + lineWidth * 0.72 * phraseProgress;
    canvas.drawCircle(
      Offset(beadX, lineY),
      3.6 + beatIntensity * 2.0,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.96)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
    );

    // 5. Optical Chromatic-Aberration Hero Word (Cyan left prism ghost + Magenta right ghost + crisp White ink)
    final rawHeroSize = ((shortSide * 0.102) * scale).clamp(34.0, 122.0);
    final wordText = node.text;
    final heroBase = TextStyle(
      fontFamily: fontFamily,
      fontSize: rawHeroSize,
      fontWeight: FontWeight.w800,
      letterSpacing: size.width < 520 ? -0.4 : -0.9,
      color: primaryInk,
    );
    final heroSize = _fitSingleLineFontSize(wordText, heroBase, size.width * 0.86, minSize: 20.0);
    final heroScale = 0.90 + 0.10 * ease + beatIntensity * 0.035;
    final prismSpread = (2.4 + beatIntensity * 2.8) * (1.0 + (1.0 - ease) * 0.7);

    final cyanTp = TextPainter(
      text: TextSpan(
        text: wordText,
        style: heroBase.copyWith(
          fontSize: heroSize,
          color: const Color(0xFF00E5FF).withValues(alpha: 0.48),
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: size.width * 0.90);

    final magentaTp = TextPainter(
      text: TextSpan(
        text: wordText,
        style: heroBase.copyWith(
          fontSize: heroSize,
          color: const Color(0xFFFF4D8D).withValues(alpha: 0.48),
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: size.width * 0.90);

    final heroTp = TextPainter(
      text: TextSpan(
        text: wordText,
        style: heroBase.copyWith(
          fontSize: heroSize,
          shadows: [
            Shadow(color: cB.withValues(alpha: 0.36), blurRadius: 22),
          ],
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: size.width * 0.90);

    canvas.save();
    canvas.translate(cx, cy + (1.0 - ease) * 10.0);
    canvas.scale(heroScale);
    cyanTp.paint(canvas, Offset(-cyanTp.width / 2 - prismSpread, -cyanTp.height / 2 - 0.6));
    magentaTp.paint(canvas, Offset(-magentaTp.width / 2 + prismSpread, -magentaTp.height / 2 + 0.6));
    heroTp.paint(canvas, Offset(-heroTp.width / 2, -heroTp.height / 2));
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant KineticChromaticDriftPainter oldDelegate) {
    return oldDelegate.frame.phrase != frame.phrase ||
        oldDelegate.frame.activeNodeIndex != frame.activeNodeIndex ||
        (oldDelegate.frame.wordPopProgress - frame.wordPopProgress).abs() > 0.002 ||
        (oldDelegate.phase - phase).abs() > 0.008 ||
        (oldDelegate.beatIntensity - beatIntensity).abs() > 0.025 ||
        (oldDelegate.scale - scale).abs() > 0.01 ||
        oldDelegate.primaryInk != primaryInk ||
        oldDelegate.accentColor != accentColor;
  }
}

/// Kinetic Mode 6: **Neon Verse** — Midnight atmospheric canvas with softly drifting
/// geometric wireframes and fluid full-phrase sequential word-by-word neon spring animation.
class KineticNeonVersePainter extends CustomPainter {
  final ConstellationFrameState frame;
  final Color primaryInk;
  final Color accentColor;
  final Color secondaryGlow;
  final bool motionBlurEnabled;
  final String fontFamily;
  final double beatIntensity;
  final double phase;
  final double scale;

  const KineticNeonVersePainter({
    required this.frame,
    required this.primaryInk,
    required this.accentColor,
    required this.secondaryGlow,
    required this.motionBlurEnabled,
    this.fontFamily = 'Segoe UI',
    this.beatIntensity = 0.0,
    this.phase = 0.0,
    this.scale = 1.0,
  });

  static const List<({double x, double y, double sz, double spd, double spin, int kind})>
      _shapes = [
    (x: 0.14, y: 0.22, sz: 24, spd: 0.55, spin: 0.35, kind: 0), // rounded square
    (x: 0.34, y: 0.16, sz: 20, spd: 0.42, spin: -0.28, kind: 4), // infinity
    (x: 0.58, y: 0.19, sz: 26, spd: 0.62, spin: 0.45, kind: 1), // triangle
    (x: 0.84, y: 0.26, sz: 22, spd: 0.38, spin: 0.20, kind: 2), // circle
    (x: 0.08, y: 0.58, sz: 28, spd: 0.48, spin: -0.32, kind: 0),
    (x: 0.28, y: 0.76, sz: 20, spd: 0.58, spin: 0.40, kind: 3), // plus
    (x: 0.72, y: 0.72, sz: 32, spd: 0.35, spin: -0.45, kind: 2),
    (x: 0.90, y: 0.56, sz: 38, spd: 0.52, spin: 0.30, kind: 3),
    (x: 0.46, y: 0.82, sz: 18, spd: 0.66, spin: -0.22, kind: 1),
    (x: 0.66, y: 0.36, sz: 16, spd: 0.44, spin: 0.50, kind: 4),
    (x: 0.20, y: 0.42, sz: 14, spd: 0.72, spin: 0.18, kind: 2),
    (x: 0.79, y: 0.84, sz: 22, spd: 0.46, spin: -0.36, kind: 0),
  ];

  void _paintDriftingShapes(Canvas canvas, Size size) {
    final fillPaint = Paint()..style = PaintingStyle.fill;
    final strokePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final shortSide = math.min(size.width, size.height);
    final sizeScale = (shortSide / 680.0).clamp(0.65, 1.35);

    for (int i = 0; i < _shapes.length; i++) {
      final s = _shapes[i];
      final driftX = math.sin(phase * s.spd + i * 1.3) * size.width * 0.035;
      final driftY = math.cos(phase * s.spd * 0.85 + i * 0.9) * size.height * 0.04;
      final px = s.x * size.width + driftX;
      final py = s.y * size.height + driftY;
      final r = s.sz * sizeScale * (1.0 + beatIntensity * 0.06);
      final tint = i.isEven ? primaryInk : accentColor;
      final alpha = i % 3 == 0 ? 0.055 : 0.042;

      fillPaint.color = tint.withValues(alpha: alpha);
      strokePaint.color = tint.withValues(alpha: alpha * 1.4);

      canvas.save();
      canvas.translate(px, py);
      canvas.rotate(phase * s.spin + i * 0.6);

      switch (s.kind) {
        case 0: // Soft rounded square
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromCenter(center: Offset.zero, width: r * 1.6, height: r * 1.6),
              Radius.circular(r * 0.28),
            ),
            fillPaint,
          );
          break;
        case 1: // Equilateral triangle
          final tri = Path()
            ..moveTo(0, -r)
            ..lineTo(r * 0.866, r * 0.5)
            ..lineTo(-r * 0.866, r * 0.5)
            ..close();
          canvas.drawPath(tri, fillPaint);
          break;
        case 2: // Soft ring / circle
          canvas.drawCircle(Offset.zero, r * 0.78, strokePaint..strokeWidth = 3.2);
          break;
        case 3: // Rounded plus cross
          final arm = r * 0.88;
          strokePaint.strokeWidth = (r * 0.28).clamp(4.0, 10.0);
          canvas.drawLine(Offset(-arm, 0), Offset(arm, 0), strokePaint);
          canvas.drawLine(Offset(0, -arm), Offset(0, arm), strokePaint);
          break;
        case 4: // Sleek infinity ribbon
        default:
          strokePaint.strokeWidth = 2.0;
          canvas.drawCircle(Offset(-r * 0.42, 0), r * 0.42, strokePaint);
          canvas.drawCircle(Offset(r * 0.42, 0), r * 0.42, strokePaint);
          break;
      }

      canvas.restore();
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    _paintDriftingShapes(canvas, size);

    final phrase = frame.phrase;
    if (phrase == null || phrase.nodes.isEmpty) return;

    final nodes = phrase.nodes;
    final activeIdx = frame.activeNodeIndex.clamp(0, nodes.length - 1);
    final rawPop = frame.wordPopProgress.clamp(0.0, 1.0);
    // Elastic settle without overshooting wildly
    final easeOut = 1.0 - math.pow(1.0 - rawPop, 3).toDouble();
    final springBump = rawPop < 0.45
        ? (rawPop / 0.45) * 0.16
        : (1.0 - (rawPop - 0.45) / 0.55) * 0.16;

    final shortSide = math.min(size.width, size.height);
    final isNarrow = size.width < 580;
    final baseFontSize =
        ((shortSide * (isNarrow ? 0.068 : 0.060)) * scale).clamp(22.0, 56.0);
    final maxLineWidth = size.width * (isNarrow ? 0.88 : 0.78);
    final wordGap = baseFontSize * 0.28;

    // Alternating warm amber-gold / luminous rose-pink / cyan Argon highlight per word
    const neonCycle = [
      Color(0xFFFFD166), // Warm gold
      Color(0xFFFF8FAB), // Pastel neon rose
      Color(0xFF7CE8FF), // Argon ice cyan
    ];
    final activeGlowColor = Color.lerp(
      neonCycle[activeIdx % neonCycle.length],
      accentColor,
      0.28,
    )!;

    // Pre-layout every word to arrange a clean centered multi-line wrap
    final measured = <({TextPainter tp, bool isActive, bool isPast})>[];
    for (int i = 0; i < nodes.length; i++) {
      final isActive = i == activeIdx;
      final isPast = i < activeIdx;
      final fs = isActive
          ? baseFontSize * (1.06 + springBump * 0.45 + beatIntensity * 0.03)
          : baseFontSize;
      final color = isActive
          ? Color.lerp(activeGlowColor, Colors.white, 0.35)!
          : isPast
              ? primaryInk.withValues(alpha: 0.78)
              : primaryInk.withValues(alpha: 0.16);
      final weight = isActive ? FontWeight.w800 : FontWeight.w700;
      final shadows = isActive
          ? [
              Shadow(
                color: activeGlowColor.withValues(alpha: 0.78),
                blurRadius: motionBlurEnabled ? 22.0 : 12.0,
              ),
              Shadow(
                color: Colors.white.withValues(alpha: 0.55),
                blurRadius: 8.0,
              ),
            ]
          : null;

      final tp = TextPainter(
        text: TextSpan(
          text: nodes[i].text,
          style: TextStyle(
            fontFamily: fontFamily,
            fontSize: fs,
            fontWeight: weight,
            letterSpacing: -0.3,
            color: color,
            shadows: shadows,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: maxLineWidth);
      measured.add((tp: tp, isActive: isActive, isPast: isPast));
    }

    // Wrap into centered rows
    final lines = <List<({TextPainter tp, bool isActive, bool isPast})>>[];
    var currentRow = <({TextPainter tp, bool isActive, bool isPast})>[];
    double currentW = 0.0;
    for (final item in measured) {
      final addW = currentRow.isEmpty ? item.tp.width : item.tp.width + wordGap;
      if (currentRow.isNotEmpty && currentW + addW > maxLineWidth) {
        lines.add(currentRow);
        currentRow = [item];
        currentW = item.tp.width;
      } else {
        currentRow.add(item);
        currentW += addW;
      }
    }
    if (currentRow.isNotEmpty) lines.add(currentRow);

    final rowHeight = baseFontSize * 1.48;
    final totalH = lines.length * rowHeight;
    final startY = (size.height * 0.48) - totalH * 0.5;

    for (int r = 0; r < lines.length; r++) {
      final row = lines[r];
      double rowW = 0.0;
      for (int c = 0; c < row.length; c++) {
        rowW += row[c].tp.width + (c > 0 ? wordGap : 0.0);
      }
      double cursorX = (size.width - rowW) * 0.5;
      final rowCenterY = startY + r * rowHeight + rowHeight * 0.5;

      for (final item in row) {
        final dy = item.isActive
            ? -springBump * 16.0 - (1.0 - easeOut) * 6.0
            : (item.isPast ? 0.0 : (1.0 - easeOut) * 2.5);
        final drawOffset = Offset(
          cursorX,
          rowCenterY - item.tp.height * 0.5 + dy,
        );

        if (item.isActive) {
          // Soft ambient bloom behind active word
          final bloomCenter = Offset(
            cursorX + item.tp.width * 0.5,
            rowCenterY + dy,
          );
          canvas.drawCircle(
            bloomCenter,
            math.max(item.tp.width * 0.55, baseFontSize * 0.8),
            Paint()
              ..color = activeGlowColor.withValues(alpha: 0.14 + beatIntensity * 0.08)
              ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 18),
          );
          // Delicate spark ring dot near the leading edge of the active word
          final sparkAlpha = (0.35 + 0.55 * (1.0 - rawPop)).clamp(0.0, 0.9);
          canvas.drawCircle(
            Offset(cursorX + item.tp.width + 6, rowCenterY + dy - item.tp.height * 0.25),
            2.6,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.5
              ..color = activeGlowColor.withValues(alpha: sparkAlpha),
          );
        }

        item.tp.paint(canvas, drawOffset);
        cursorX += item.tp.width + wordGap;
      }
    }
  }

  @override
  bool shouldRepaint(covariant KineticNeonVersePainter oldDelegate) {
    return oldDelegate.frame.phrase != frame.phrase ||
        oldDelegate.frame.activeNodeIndex != frame.activeNodeIndex ||
        (oldDelegate.frame.wordPopProgress - frame.wordPopProgress).abs() > 0.002 ||
        (oldDelegate.phase - phase).abs() > 0.008 ||
        (oldDelegate.beatIntensity - beatIntensity).abs() > 0.025 ||
        (oldDelegate.scale - scale).abs() > 0.01 ||
        oldDelegate.primaryInk != primaryInk ||
        oldDelegate.accentColor != accentColor;
  }
}

/// Kinetic Mode 7: **Timepiece** — Revolving mechanical clockwork / astrolabe dial
/// on the left (paired with circular album art in the viewport) with radial pointer
/// needle and curved orbital lyric perimeter lines fanning around 3 o'clock.
class KineticTimepiecePainter extends CustomPainter {
  final ConstellationFrameState frame;
  final List<ConstellationPhrase> phrases;
  final Color primaryInk;
  final Color accentColor;
  final Color secondaryGlow;
  final bool motionBlurEnabled;
  final String fontFamily;
  final double beatIntensity;
  final double phase;
  final double scale;

  const KineticTimepiecePainter({
    required this.frame,
    this.phrases = const [],
    required this.primaryInk,
    required this.accentColor,
    required this.secondaryGlow,
    required this.motionBlurEnabled,
    this.fontFamily = 'Segoe UI',
    this.beatIntensity = 0.0,
    this.phase = 0.0,
    this.scale = 1.0,
  });

  /// Canonical dial geometry shared with [ConstellationAmbientScreen] so veiled circular
  /// artwork sits dead-center inside the rotating bezel cavity across phone & desktop sizes.
  static ({Offset center, double radius}) computeDialGeometry(Size size) {
    final isNarrow = size.width < 680;
    final shortSide = math.min(size.width, size.height);
    if (isNarrow) {
      final radius = (shortSide * 0.34).clamp(96.0, 170.0);
      return (
        center: Offset(size.width * 0.14, size.height * 0.48),
        radius: radius,
      );
    }
    final radius = (shortSide * 0.40).clamp(150.0, 310.0);
    return (
      center: Offset(size.width * 0.23, size.height * 0.54),
      radius: radius,
    );
  }

  static const List<({double x, double y, double r, double spd})> _stars = [
    (x: 0.52, y: 0.14, r: 1.4, spd: 1.2),
    (x: 0.64, y: 0.22, r: 1.8, spd: 0.8),
    (x: 0.78, y: 0.12, r: 1.1, spd: 1.7),
    (x: 0.89, y: 0.19, r: 1.6, spd: 1.1),
    (x: 0.58, y: 0.38, r: 1.0, spd: 1.9),
    (x: 0.72, y: 0.46, r: 1.3, spd: 0.9),
    (x: 0.86, y: 0.36, r: 1.7, spd: 1.4),
    (x: 0.94, y: 0.48, r: 1.2, spd: 1.5),
    (x: 0.61, y: 0.66, r: 1.5, spd: 1.0),
    (x: 0.75, y: 0.63, r: 1.8, spd: 1.3),
    (x: 0.84, y: 0.74, r: 1.1, spd: 0.7),
    (x: 0.92, y: 0.68, r: 1.5, spd: 1.8),
    (x: 0.54, y: 0.84, r: 1.3, spd: 1.2),
    (x: 0.68, y: 0.88, r: 1.6, spd: 1.6),
    (x: 0.81, y: 0.91, r: 1.2, spd: 0.95),
    (x: 0.43, y: 0.25, r: 1.0, spd: 1.3),
    (x: 0.47, y: 0.74, r: 1.4, spd: 1.1),
    (x: 0.96, y: 0.28, r: 1.0, spd: 1.7),
  ];

  void _drawStarfield(Canvas canvas, Size size) {
    final starPaint = Paint()..style = PaintingStyle.fill;
    for (int i = 0; i < _stars.length; i++) {
      final st = _stars[i];
      final twinkle = 0.26 + 0.54 * (0.5 + 0.5 * math.sin(phase * 2.5 * st.spd + i));
      starPaint.color = primaryInk.withValues(alpha: twinkle);
      canvas.drawCircle(
        Offset(st.x * size.width, st.y * size.height),
        st.r + (twinkle > 0.65 ? 0.35 : 0.0),
        starPaint,
      );
    }
  }

  void _drawGearWheel(
    Canvas canvas,
    Offset center,
    double outerR,
    double innerR,
    int teeth,
    double rotationRad,
    Color strokeColor,
    double strokeWidth, {
    bool drawSpokes = true,
  }) {
    final path = Path();
    final step = (math.pi * 2) / teeth;
    final bodyR = outerR * 0.91;

    for (int i = 0; i < teeth; i++) {
      final a0 = rotationRad + i * step;
      final a1 = a0 + step * 0.22;
      final a2 = a0 + step * 0.48;
      final a3 = a0 + step * 0.70;
      final p0 = Offset(center.dx + math.cos(a0) * bodyR, center.dy + math.sin(a0) * bodyR);
      final p1 = Offset(center.dx + math.cos(a1) * outerR, center.dy + math.sin(a1) * outerR);
      final p2 = Offset(center.dx + math.cos(a2) * outerR, center.dy + math.sin(a2) * outerR);
      final p3 = Offset(center.dx + math.cos(a3) * bodyR, center.dy + math.sin(a3) * bodyR);
      if (i == 0) {
        path.moveTo(p0.dx, p0.dy);
      } else {
        path.lineTo(p0.dx, p0.dy);
      }
      path
        ..lineTo(p1.dx, p1.dy)
        ..lineTo(p2.dx, p2.dy)
        ..lineTo(p3.dx, p3.dy);
    }
    path.close();

    final gearPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..color = strokeColor;
    canvas.drawPath(path, gearPaint);
    canvas.drawCircle(center, innerR, gearPaint);

    if (drawSpokes) {
      final spokePaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth * 0.85
        ..color = strokeColor.withValues(alpha: strokeColor.a * 0.75);
      for (int s = 0; s < 6; s++) {
        final sa = rotationRad + s * (math.pi / 3);
        canvas.drawLine(
          Offset(center.dx + math.cos(sa) * (innerR * 0.35), center.dy + math.sin(sa) * (innerR * 0.35)),
          Offset(center.dx + math.cos(sa) * bodyR, center.dy + math.sin(sa) * bodyR),
          spokePaint,
        );
      }
    }
  }

  void _drawClockworkDial(Canvas canvas, Offset center, double radius) {
    final wireBright = Color.lerp(primaryInk, accentColor, 0.25)!;

    // 1. Faint atmospheric perimeter halos
    canvas.drawCircle(
      center,
      radius * 1.18,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8
        ..color = primaryInk.withValues(alpha: 0.12),
    );
    canvas.drawCircle(
      center,
      radius * 1.05,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0
        ..color = wireBright.withValues(alpha: 0.22),
    );

    // Subtle radial tick marks around outer compass ring
    final tickPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.9
      ..color = wireBright.withValues(alpha: 0.20);
    for (int t = 0; t < 48; t++) {
      final a = phase * 0.25 + t * (math.pi * 2 / 48);
      final inner = radius * (t % 4 == 0 ? 0.98 : 1.01);
      final outer = radius * 1.05;
      canvas.drawLine(
        Offset(center.dx + math.cos(a) * inner, center.dy + math.sin(a) * inner),
        Offset(center.dx + math.cos(a) * outer, center.dy + math.sin(a) * outer),
        tickPaint,
      );
    }

    // 2. Main toothed outer escapement gear rotating smoothly clockwise
    _drawGearWheel(
      canvas,
      center,
      radius * 0.93,
      radius * 0.78,
      48,
      phase,
      wireBright.withValues(alpha: 0.56),
      1.3,
      drawSpokes: false,
    );

    // 3. 6 rotating radial crosshair spokes + inner center hub gear
    final spokePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0
      ..color = wireBright.withValues(alpha: 0.34);
    final hubR = radius * 0.22;
    for (int s = 0; s < 6; s++) {
      final sa = phase * 0.65 + s * (math.pi / 3);
      canvas.drawLine(
        Offset(center.dx + math.cos(sa) * hubR, center.dy + math.sin(sa) * hubR),
        Offset(center.dx + math.cos(sa) * (radius * 0.78), center.dy + math.sin(sa) * (radius * 0.78)),
        spokePaint,
      );
    }
    _drawGearWheel(
      canvas,
      center,
      hubR,
      hubR * 0.74,
      18,
      -phase * 1.6,
      wireBright.withValues(alpha: 0.62),
      1.2,
      drawSpokes: false,
    );

    // 4. Three counter-rotating planetary sub-gears inside/along the rim
    final subGearOffsets = [
      (dist: 0.54, ang: -1.15, size: 0.22, spd: -2.1),
      (dist: 0.60, ang: 1.05, size: 0.25, spd: -1.8),
      (dist: 0.76, ang: 0.76, size: 0.14, spd: 2.6),
    ];
    for (final sg in subGearOffsets) {
      final a = phase * 0.35 + sg.ang;
      final sc = Offset(
        center.dx + math.cos(a) * radius * sg.dist,
        center.dy + math.sin(a) * radius * sg.dist,
      );
      _drawGearWheel(
        canvas,
        sc,
        radius * sg.size,
        radius * sg.size * 0.62,
        16,
        phase * sg.spd,
        wireBright.withValues(alpha: 0.34),
        1.0,
      );
    }

    // 5. Horizontal 3 o'clock focal pointer arrow aimed right into active lyric line
    final pulse = 0.75 + 0.25 * beatIntensity;
    final needleStart = Offset(center.dx + radius * 0.56, center.dy);
    final needleTip = Offset(center.dx + radius * 1.01, center.dy);
    canvas.drawLine(
      needleStart,
      needleTip,
      Paint()
        ..color = Color.lerp(primaryInk, accentColor, 0.35)!.withValues(alpha: 0.72 * pulse)
        ..strokeWidth = 1.35,
    );
    final arrow = Path()
      ..moveTo(needleTip.dx + 6, needleTip.dy)
      ..lineTo(needleTip.dx - 4, needleTip.dy - 3.6)
      ..lineTo(needleTip.dx - 4, needleTip.dy + 3.6)
      ..close();
    canvas.drawPath(
      arrow,
      Paint()..color = accentColor.withValues(alpha: 0.92),
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    _drawStarfield(canvas, size);
    final dial = computeDialGeometry(size);
    _drawClockworkDial(canvas, dial.center, dial.radius);

    final phrase = frame.phrase;
    if (phrase == null || phrase.nodes.isEmpty) return;

    final phraseList = phrases.isNotEmpty ? phrases : [phrase];
    int centerIdx = phraseList.indexWhere((p) => p.phraseIndex == phrase.phraseIndex);
    if (centerIdx < 0) centerIdx = 0;

    final shortSide = math.min(size.width, size.height);
    final isNarrow = size.width < 680;
    final activeFontSize =
        ((shortSide * (isNarrow ? 0.048 : 0.046)) * scale).clamp(17.0, 38.0);
    final orbitFontSize = (activeFontSize * 0.58).clamp(11.5, 22.0);
    final rightStartX = dial.center.dx + dial.radius * 1.12;
    final availW = math.max(110.0, size.width - rightStartX - 24.0);
    final popEase = 1.0 - math.pow(1.0 - frame.wordPopProgress.clamp(0.0, 1.0), 3).toDouble();

    // 1. Orbital perimeter past/upcoming phrases (-2, -1, +1, +2) curving along the dial
    for (final offset in const [-2, -1, 1, 2]) {
      final targetIdx = centerIdx + offset;
      if (targetIdx < 0 || targetIdx >= phraseList.length) continue;
      final lineText = phraseList[targetIdx].nodes.map((n) => n.text).join(' ');
      if (lineText.isEmpty) continue;

      final angleRad = offset * 0.30; // ~±17 deg, ±34 deg around 3 o'clock axis
      final arcR = dial.radius * 1.12;
      final anchor = Offset(
        dial.center.dx + math.cos(angleRad) * arcR,
        dial.center.dy + math.sin(angleRad) * arcR,
      );
      final alpha = offset.abs() == 1 ? 0.44 : 0.20;
      final orbStyle = TextStyle(
        fontFamily: fontFamily,
        fontSize: orbitFontSize,
        fontWeight: FontWeight.w500,
        letterSpacing: 0.4,
        color: primaryInk.withValues(alpha: alpha),
      );
      final fitSize = _fitSingleLineFontSize(lineText, orbStyle, availW * 0.92, minSize: 10.5);
      final tp = TextPainter(
        text: TextSpan(text: lineText, style: orbStyle.copyWith(fontSize: fitSize)),
        textDirection: TextDirection.ltr,
        maxLines: 1,
        ellipsis: '...',
      )..layout(maxWidth: availW);

      canvas.save();
      canvas.translate(anchor.dx, anchor.dy);
      canvas.rotate(angleRad * 0.55);
      tp.paint(canvas, Offset(0, -tp.height * 0.5));
      canvas.restore();
    }

    // 2. Active horizontal line at 3 o'clock focal point with word-by-word kinetic reveal
    final nodes = phrase.nodes;
    final activeWordIdx = frame.activeNodeIndex.clamp(0, nodes.length - 1);
    final wordGap = activeFontSize * 0.26;
    final rowPaint = <({TextPainter tp, bool isActive})>[];

    for (int i = 0; i < nodes.length; i++) {
      final isActive = i == activeWordIdx;
      final isPast = i < activeWordIdx;
      final color = isActive
          ? Color.lerp(primaryInk, accentColor, 0.25)!
          : isPast
              ? primaryInk.withValues(alpha: 0.92)
              : primaryInk.withValues(alpha: 0.34);
      final tp = TextPainter(
        text: TextSpan(
          text: nodes[i].text,
          style: TextStyle(
            fontFamily: fontFamily,
            fontSize: isActive
                ? activeFontSize * (1.04 + 0.06 * (1.0 - popEase) + beatIntensity * 0.03)
                : activeFontSize,
            fontWeight: isActive ? FontWeight.w800 : FontWeight.w600,
            letterSpacing: -0.2,
            color: color,
            shadows: isActive
                ? [
                    Shadow(
                      color: accentColor.withValues(alpha: motionBlurEnabled ? 0.68 : 0.38),
                      blurRadius: motionBlurEnabled ? 16 : 8,
                    ),
                  ]
                : null,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: availW);
      rowPaint.add((tp: tp, isActive: isActive));
    }

    // Wrap horizontally cleanly starting from rightStartX
    final wrappedRows = <List<({TextPainter tp, bool isActive})>>[];
    var cur = <({TextPainter tp, bool isActive})>[];
    double curW = 0.0;
    for (final item in rowPaint) {
      final add = cur.isEmpty ? item.tp.width : item.tp.width + wordGap;
      if (cur.isNotEmpty && curW + add > availW) {
        wrappedRows.add(cur);
        cur = [item];
        curW = item.tp.width;
      } else {
        cur.add(item);
        curW += add;
      }
    }
    if (cur.isNotEmpty) wrappedRows.add(cur);

    final rowH = activeFontSize * 1.32;
    final totalActiveH = wrappedRows.length * rowH;
    final baseStartY = dial.center.dy - totalActiveH * 0.5;

    for (int r = 0; r < wrappedRows.length; r++) {
      double x = rightStartX;
      final rowCy = baseStartY + r * rowH + rowH * 0.5;
      for (final item in wrappedRows[r]) {
        final dy = item.isActive ? -2.5 * popEase : 0.0;
        item.tp.paint(canvas, Offset(x, rowCy - item.tp.height * 0.5 + dy));
        x += item.tp.width + wordGap;
      }
    }
  }

  @override
  bool shouldRepaint(covariant KineticTimepiecePainter oldDelegate) {
    return oldDelegate.frame.phrase != frame.phrase ||
        oldDelegate.frame.activeNodeIndex != frame.activeNodeIndex ||
        (oldDelegate.frame.wordPopProgress - frame.wordPopProgress).abs() > 0.002 ||
        (oldDelegate.phase - phase).abs() > 0.008 ||
        (oldDelegate.beatIntensity - beatIntensity).abs() > 0.025 ||
        (oldDelegate.scale - scale).abs() > 0.01 ||
        oldDelegate.phrases.length != phrases.length ||
        oldDelegate.primaryInk != primaryInk ||
        oldDelegate.accentColor != accentColor;
  }
}

/// Inline vector glyph types for [KineticPulsePainter] ("Kinetic Lock" mode).
enum _KineticVectorIcon {
  heart,
  person,
  brain,
  city,
  diamond,
  starburst,
  flame,
  moon,
  droplet,
  music,
  crown,
  eye,
  lightning,
}

/// Kinetic Mode 8: **Kinetic Lock** (`kinetic_pulse`) — High-contrast lock-screen
/// kinetic typography with custom vector inline icons (`Her [♥] love is`, `[👤] your [🧠] head`,
/// `the [🏢] city / for`), sweeping pointed neon banner ribbons, directional motion-blur
/// focus transitions, and hero zoom scale-ups synced to every sung word.
class KineticPulsePainter extends CustomPainter {
  final ConstellationFrameState frame;
  final Color primaryInk;
  final Color accentColor;
  final Color secondaryGlow;
  final bool motionBlurEnabled;
  final String fontFamily;
  final double beatIntensity;
  final double phase;
  final double scale;

  const KineticPulsePainter({
    required this.frame,
    this.primaryInk = Colors.white,
    this.accentColor = const Color(0xFFFF3B4E),
    this.secondaryGlow = const Color(0xFFE879F9),
    this.motionBlurEnabled = true,
    this.fontFamily = 'Segoe UI',
    this.beatIntensity = 0.0,
    this.phase = 0.0,
    this.scale = 1.25,
  });

  static _KineticVectorIcon? _iconForWord(String rawWord) {
    final w = rawWord
        .toLowerCase()
        .replaceAll(RegExp(r"[^\p{L}\p{N}]", unicode: true), '');
    if (w.isEmpty) return null;
    switch (w) {
      case 'love':
      case 'heart':
      case 'baby':
      case 'darling':
      case 'crush':
      case 'kiss':
        return _KineticVectorIcon.heart;
      case 'you':
      case 'your':
      case 'her':
      case 'him':
      case 'she':
      case 'shes':
      case 'he':
      case 'someone':
      case 'nobody':
      case 'everybody':
      case 'me':
      case 'myself':
        return _KineticVectorIcon.person;
      case 'head':
      case 'mind':
      case 'brain':
      case 'think':
      case 'thinking':
      case 'thoughts':
      case 'crazy':
      case 'insane':
        return _KineticVectorIcon.brain;
      case 'city':
      case 'town':
      case 'street':
      case 'streets':
      case 'downtown':
      case 'home':
      case 'world':
      case 'place':
        return _KineticVectorIcon.city;
      case 'earrings':
      case 'diamond':
      case 'diamonds':
      case 'gold':
      case 'ring':
      case 'rings':
      case 'ice':
      case 'money':
      case 'shine':
      case 'rich':
        return _KineticVectorIcon.diamond;
      case 'lost':
      case 'star':
      case 'stars':
      case 'spark':
      case 'glow':
      case 'bright':
      case 'light':
      case 'lights':
      case 'maybe':
        return _KineticVectorIcon.starburst;
      case 'fire':
      case 'burn':
      case 'burning':
      case 'flame':
      case 'hot':
      case 'heat':
        return _KineticVectorIcon.flame;
      case 'moon':
      case 'night':
      case 'midnight':
      case 'dream':
      case 'dreams':
      case 'sleep':
      case 'bed':
        return _KineticVectorIcon.moon;
      case 'rain':
      case 'tears':
      case 'cry':
      case 'crying':
      case 'ocean':
      case 'water':
        return _KineticVectorIcon.droplet;
      case 'song':
      case 'music':
      case 'sing':
      case 'dance':
      case 'beat':
      case 'melody':
        return _KineticVectorIcon.music;
      case 'king':
      case 'queen':
      case 'crown':
      case 'royal':
        return _KineticVectorIcon.crown;
      case 'eyes':
      case 'eye':
      case 'look':
      case 'see':
      case 'watch':
        return _KineticVectorIcon.eye;
      case 'thunder':
      case 'lightning':
      case 'electric':
      case 'boom':
      case 'flash':
      case 'shock':
        return _KineticVectorIcon.lightning;
      default:
        return null;
    }
  }

  void _drawVectorIcon(
    Canvas canvas,
    _KineticVectorIcon icon,
    Offset center,
    double size,
    Color color, {
    double glowAlpha = 0.45,
  }) {
    final s = size * 0.5;
    if (glowAlpha > 0.05) {
      canvas.drawCircle(
        center,
        s * 1.15,
        Paint()
          ..color = color.withValues(alpha: glowAlpha * 0.28)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10),
      );
    }
    final fill = Paint()
      ..color = color
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = (size * 0.085).clamp(1.6, 4.5)
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true;

    canvas.save();
    canvas.translate(center.dx, center.dy);

    switch (icon) {
      case _KineticVectorIcon.heart:
        final p = Path()
          ..moveTo(0, s * 0.78)
          ..cubicTo(-s * 1.15, s * 0.10, -s * 1.05, -s * 0.85, -s * 0.46, -s * 0.85)
          ..cubicTo(-s * 0.14, -s * 0.85, 0, -s * 0.52, 0, -s * 0.36)
          ..cubicTo(0, -s * 0.52, s * 0.14, -s * 0.85, s * 0.46, -s * 0.85)
          ..cubicTo(s * 1.05, -s * 0.85, s * 1.15, s * 0.10, 0, s * 0.78)
          ..close();
        canvas.drawPath(p, fill);
        break;
      case _KineticVectorIcon.person:
        canvas.drawCircle(Offset(0, -s * 0.42), s * 0.38, fill);
        final body = Path()
          ..moveTo(-s * 0.78, s * 0.82)
          ..quadraticBezierTo(-s * 0.76, s * 0.10, 0, s * 0.10)
          ..quadraticBezierTo(s * 0.76, s * 0.10, s * 0.78, s * 0.82)
          ..close();
        canvas.drawPath(body, fill);
        break;
      case _KineticVectorIcon.brain:
        // Stylized two-lobe cloud/brain silhouette
        canvas.drawCircle(Offset(-s * 0.36, -s * 0.20), s * 0.42, fill);
        canvas.drawCircle(Offset(s * 0.36, -s * 0.20), s * 0.42, fill);
        canvas.drawCircle(Offset(-s * 0.44, s * 0.24), s * 0.36, fill);
        canvas.drawCircle(Offset(s * 0.44, s * 0.24), s * 0.36, fill);
        canvas.drawCircle(Offset(0, -s * 0.38), s * 0.36, fill);
        canvas.drawCircle(Offset(0, s * 0.26), s * 0.36, fill);
        final crease = Paint()
          ..color = Colors.black.withValues(alpha: 0.45)
          ..strokeWidth = (size * 0.06).clamp(1.2, 3.0)
          ..strokeCap = StrokeCap.round;
        canvas.drawLine(Offset(0, -s * 0.55), Offset(0, s * 0.48), crease);
        break;
      case _KineticVectorIcon.city:
        // Two-tower skyscraper building silhouette with windows (matching screenshot 0!)
        final leftTower = RRect.fromRectAndRadius(
          Rect.fromLTWH(-s * 0.82, -s * 0.86, s * 0.96, s * 1.72),
          Radius.circular(s * 0.10),
        );
        final rightTower = RRect.fromRectAndRadius(
          Rect.fromLTWH(s * 0.22, -s * 0.30, s * 0.62, s * 1.16),
          Radius.circular(s * 0.08),
        );
        canvas.drawRRect(leftTower, fill);
        canvas.drawRRect(rightTower, fill);
        final winPaint = Paint()..color = Colors.black.withValues(alpha: 0.65);
        for (int row = 0; row < 4; row++) {
          for (int col = 0; col < 2; col++) {
            canvas.drawRect(
              Rect.fromLTWH(
                -s * 0.64 + col * s * 0.38,
                -s * 0.64 + row * s * 0.34,
                s * 0.22,
                s * 0.20,
              ),
              winPaint,
            );
          }
        }
        for (int row = 0; row < 3; row++) {
          canvas.drawRect(
            Rect.fromLTWH(s * 0.38, -s * 0.10 + row * s * 0.30, s * 0.28, s * 0.16),
            winPaint,
          );
        }
        break;
      case _KineticVectorIcon.diamond:
        final p = Path()
          ..moveTo(0, -s * 0.92)
          ..lineTo(s * 0.88, 0)
          ..lineTo(0, s * 0.92)
          ..lineTo(-s * 0.88, 0)
          ..close();
        canvas.drawPath(p, fill);
        break;
      case _KineticVectorIcon.starburst:
        final p = Path();
        for (int i = 0; i < 8; i++) {
          final r = i.isEven ? s * 0.95 : s * 0.26;
          final ang = i * math.pi / 4 - math.pi / 2;
          final x = math.cos(ang) * r;
          final y = math.sin(ang) * r;
          if (i == 0) {
            p.moveTo(x, y);
          } else {
            p.lineTo(x, y);
          }
        }
        p.close();
        canvas.drawPath(p, fill);
        break;
      case _KineticVectorIcon.flame:
        final p = Path()
          ..moveTo(0, -s * 0.95)
          ..cubicTo(s * 0.85, -s * 0.25, s * 0.88, s * 0.65, 0, s * 0.90)
          ..cubicTo(-s * 0.88, s * 0.65, -s * 0.85, -s * 0.25, 0, -s * 0.95)
          ..close();
        canvas.drawPath(p, fill);
        break;
      case _KineticVectorIcon.moon:
        final p = Path()
          ..addOval(Rect.fromCircle(center: Offset.zero, radius: s * 0.82));
        final cut = Path()
          ..addOval(Rect.fromCircle(center: Offset(s * 0.34, -s * 0.20), radius: s * 0.68));
        final crescent = Path.combine(PathOperation.difference, p, cut);
        canvas.drawPath(crescent, fill);
        break;
      case _KineticVectorIcon.droplet:
        final p = Path()
          ..moveTo(0, -s * 0.92)
          ..cubicTo(s * 0.78, s * 0.05, s * 0.76, s * 0.85, 0, s * 0.88)
          ..cubicTo(-s * 0.76, s * 0.85, -s * 0.78, s * 0.05, 0, -s * 0.92)
          ..close();
        canvas.drawPath(p, fill);
        break;
      case _KineticVectorIcon.music:
        canvas.drawCircle(Offset(-s * 0.38, s * 0.54), s * 0.26, fill);
        canvas.drawCircle(Offset(s * 0.42, s * 0.38), s * 0.26, fill);
        canvas.drawLine(Offset(-s * 0.14, s * 0.50), Offset(-s * 0.14, -s * 0.68), stroke);
        canvas.drawLine(Offset(s * 0.66, s * 0.34), Offset(s * 0.66, -s * 0.82), stroke);
        canvas.drawLine(Offset(-s * 0.14, -s * 0.68), Offset(s * 0.66, -s * 0.82), stroke);
        break;
      case _KineticVectorIcon.crown:
        final p = Path()
          ..moveTo(-s * 0.82, s * 0.56)
          ..lineTo(-s * 0.90, -s * 0.36)
          ..lineTo(-s * 0.32, s * 0.08)
          ..lineTo(0, -s * 0.66)
          ..lineTo(s * 0.32, s * 0.08)
          ..lineTo(s * 0.90, -s * 0.36)
          ..lineTo(s * 0.82, s * 0.56)
          ..close();
        canvas.drawPath(p, fill);
        break;
      case _KineticVectorIcon.eye:
        final p = Path()
          ..moveTo(-s * 0.92, 0)
          ..quadraticBezierTo(0, -s * 0.78, s * 0.92, 0)
          ..quadraticBezierTo(0, s * 0.78, -s * 0.92, 0)
          ..close();
        canvas.drawPath(p, stroke);
        canvas.drawCircle(Offset.zero, s * 0.30, fill);
        break;
      case _KineticVectorIcon.lightning:
        final p = Path()
          ..moveTo(s * 0.16, -s * 0.92)
          ..lineTo(-s * 0.56, s * 0.08)
          ..lineTo(0, s * 0.08)
          ..lineTo(-s * 0.18, s * 0.92)
          ..lineTo(s * 0.58, -s * 0.10)
          ..lineTo(0, -s * 0.10)
          ..close();
        canvas.drawPath(p, fill);
        break;
    }

    canvas.restore();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final phrase = frame.phrase;
    if (phrase == null || frame.activeNodeIndex < 0) return;

    final nodes = phrase.nodes;
    final activeIdx = frame.activeNodeIndex.clamp(0, nodes.length - 1);
    final popT = frame.wordPopProgress.clamp(0.0, 1.0);
    final popEase = Curves.easeOutCubic.transform(popT);
    final isNarrow = size.width < 560;
    final centerY = size.height * (isNarrow ? 0.55 : 0.58);
    final maxRowW = size.width * (isNarrow ? 0.86 : 0.74);

    // Choose vibrant neon kinetic ink: accent-tinted luminous color (red/magenta/cyan/white)
    final bool isHighContrastBlack =
        primaryInk.computeLuminance() > 0.7 && accentColor.computeLuminance() > 0.12;
    final Color kineticColor = isHighContrastBlack
        ? Color.lerp(primaryInk, accentColor, phrase.phraseIndex.isEven ? 0.82 : 0.35)!
        : primaryInk;
    final Color iconColor = accentColor;

    final layoutVariant = phrase.phraseIndex % 4;
    final activeNode = nodes[activeIdx];

    // Variant 2 (when 1-2 short words or climactic focal word): Hero Zoom + Crosshair Reticle
    if (layoutVariant == 2 && (nodes.length <= 3 || activeNode.isEmphasized)) {
      final zoom = 0.82 + 0.24 * Curves.easeOutBack.transform(popT) + beatIntensity * 0.04;
      final baseSize = ((isNarrow ? 54.0 : 88.0) * scale).clamp(32.0, 118.0);
      final rawStyle = TextStyle(
        fontFamily: fontFamily,
        fontSize: baseSize * zoom,
        fontWeight: FontWeight.w900,
        letterSpacing: -1.6,
        color: kineticColor,
        shadows: [
          Shadow(
            color: accentColor.withValues(alpha: 0.65),
            blurRadius: motionBlurEnabled ? 22 : 10,
          ),
        ],
      );
      final fitted = _fitSingleLineFontSize(activeNode.text, rawStyle, maxRowW, minSize: 22.0);
      final style = rawStyle.copyWith(fontSize: fitted);
      final tp = TextPainter(
        text: TextSpan(text: activeNode.text, style: style),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: maxRowW);

      final pos = Offset((size.width - tp.width) * 0.5, centerY - tp.height * 0.5);

      // Subtle glowing crosshair reticle above focal word (matching screenshot 2!)
      final reticleCenter = Offset(size.width * 0.5, pos.dy - 36.0);
      final rPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..color = primaryInk.withValues(alpha: 0.82 * popEase);
      canvas.drawCircle(reticleCenter, 16, rPaint);
      canvas.drawLine(
        Offset(reticleCenter.dx - 24, reticleCenter.dy),
        Offset(reticleCenter.dx + 24, reticleCenter.dy),
        rPaint,
      );
      canvas.drawLine(
        Offset(reticleCenter.dx, reticleCenter.dy - 24),
        Offset(reticleCenter.dx, reticleCenter.dy + 24),
        rPaint,
      );

      // Horizontal velocity motion-blur trails during transition
      if (motionBlurEnabled && popT < 0.78) {
        final blurStr = 1.0 - popT;
        for (int g = 3; g >= 1; g--) {
          final ghost = TextPainter(
            text: TextSpan(
              text: activeNode.text,
              style: style.copyWith(
                color: kineticColor.withValues(alpha: 0.22 * blurStr / g),
                shadows: const [],
              ),
            ),
            textDirection: TextDirection.ltr,
          )..layout(maxWidth: maxRowW);
          ghost.paint(canvas, pos + Offset(-g * 10.0 * blurStr, 0));
          ghost.paint(canvas, pos + Offset(g * 10.0 * blurStr, 0));
        }
      }
      tp.paint(canvas, pos);
      return;
    }

    // Variant 1: Sweeping Pointed Neon Ribbon Banner (matching "◄ earrings in her" in Earrings video!)
    if (layoutVariant == 1 && activeIdx >= 1) {
      final bannerCount = math.min(activeIdx + 1, 3);
      final startI = math.max(0, activeIdx + 1 - bannerCount);
      final phraseStr = nodes.sublist(startI, activeIdx + 1).map((n) => n.text).join(' ');
      final baseSize = ((isNarrow ? 34.0 : 56.0) * scale).clamp(22.0, 74.0);
      final rawStyle = TextStyle(
        fontFamily: fontFamily,
        fontSize: baseSize,
        fontWeight: FontWeight.w900,
        letterSpacing: -1.1,
        color: const Color(0xFF0A0507),
      );
      final fitted = _fitSingleLineFontSize(phraseStr, rawStyle, maxRowW * 0.86, minSize: 18.0);
      final tp = TextPainter(
        text: TextSpan(text: phraseStr, style: rawStyle.copyWith(fontSize: fitted)),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: maxRowW * 0.88);

      final sweep = Curves.easeOutExpo.transform(popT);
      final padH = 26.0;
      final padV = 12.0;
      final fullW = tp.width + padH * 2;
      final curW = fullW * (0.35 + 0.65 * sweep);
      final h = tp.height + padV * 2;
      final left = (size.width - curW) * 0.5;
      final top = centerY - h * 0.5;

      // Sweeping pointed ribbon polygon
      final tip = h * 0.36;
      final ribbon = Path()
        ..moveTo(left - tip, centerY)
        ..lineTo(left, top)
        ..lineTo(left + curW, top)
        ..lineTo(left + curW + tip * 0.5, centerY)
        ..lineTo(left + curW, top + h)
        ..lineTo(left, top + h)
        ..close();

      canvas.drawPath(
        ribbon,
        Paint()
          ..color = accentColor.withValues(alpha: 0.40)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 18),
      );
      canvas.drawPath(
        ribbon,
        Paint()
          ..shader = ui.Gradient.linear(
            Offset(left, top),
            Offset(left + curW, top + h),
            [
              accentColor,
              Color.lerp(accentColor, secondaryGlow, 0.35) ?? accentColor,
            ],
          ),
      );

      tp.paint(canvas, Offset((size.width - tp.width) * 0.5, centerY - tp.height * 0.5));
      return;
    }

    // Default / Variant 0 & 3: Two-line Kinetic Typography with Custom Vector Inline Icons
    // & soft blur-in reveal per sung word (matching Screenshots 0, 1 & Earrings video!)
    final revealed = nodes.sublist(0, activeIdx + 1);
    final int splitAt = revealed.length <= 3 ? revealed.length : ((revealed.length + 1) ~/ 2);
    final rows = <List<({ConstellationWordNode node, int globalIndex})>>[
      [
        for (int i = 0; i < splitAt; i++) (node: revealed[i], globalIndex: i),
      ],
      if (splitAt < revealed.length)
        [
          for (int i = splitAt; i < revealed.length; i++) (node: revealed[i], globalIndex: i),
        ],
    ];

    final baseFontSize = ((isNarrow ? 34.0 : 58.0) * scale).clamp(22.0, 76.0);
    final rowGap = baseFontSize * 0.24;
    final wordGap = baseFontSize * 0.24;

    // Measure each row with inline vector icons
    final measuredRows = <({
      List<({
        TextPainter tp,
        _KineticVectorIcon? icon,
        double iconSize,
        bool isActive,
        double alpha,
      })> tokens,
      double totalWidth,
      double maxHeight,
    })>[];

    for (final row in rows) {
      // Scale font size down cleanly if row would overflow maxRowW
      final plainText = row.map((e) => e.node.text).join(' ');
      final iconCount = row.where((e) => _iconForWord(e.node.text) != null).length;
      final extraIconReserve = iconCount * baseFontSize * 1.15;
      final probeStyle = TextStyle(
        fontFamily: fontFamily,
        fontSize: baseFontSize,
        fontWeight: FontWeight.w800,
        letterSpacing: -1.0,
      );
      final rowFontSize = _fitSingleLineFontSize(
        plainText,
        probeStyle,
        math.max(120.0, maxRowW - extraIconReserve),
        minSize: 18.0,
      );

      final tokens = <({
        TextPainter tp,
        _KineticVectorIcon? icon,
        double iconSize,
        bool isActive,
        double alpha,
      })>[];
      double rowW = 0.0;
      double rowH = 0.0;

      for (int k = 0; k < row.length; k++) {
        final item = row[k];
        final isCur = item.globalIndex == activeIdx;
        final icon = _iconForWord(item.node.text);
        final alpha = isCur ? (0.45 + 0.55 * popEase) : 0.94;
        final wordScale = isCur ? (0.94 + 0.08 * popEase + beatIntensity * 0.025) : 1.0;
        final iconSz = rowFontSize * 0.96;

        final style = TextStyle(
          fontFamily: fontFamily,
          fontSize: rowFontSize * wordScale,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.9,
          color: kineticColor.withValues(alpha: alpha),
          shadows: [
            Shadow(
              color: accentColor.withValues(alpha: isCur ? 0.55 : 0.24),
              blurRadius: isCur ? 16 : 7,
            ),
          ],
        );

        final tp = TextPainter(
          text: TextSpan(text: item.node.text, style: style),
          textDirection: TextDirection.ltr,
        )..layout(maxWidth: maxRowW);

        if (k > 0) rowW += wordGap;
        if (icon != null) rowW += iconSz + wordGap * 0.72;
        rowW += tp.width;
        rowH = math.max(rowH, math.max(tp.height, icon != null ? iconSz : 0.0));

        tokens.add((
          tp: tp,
          icon: icon,
          iconSize: iconSz,
          isActive: isCur,
          alpha: alpha,
        ));
      }
      measuredRows.add((tokens: tokens, totalWidth: rowW, maxHeight: rowH));
    }

    final totalBlockH = measuredRows.fold<double>(0.0, (s, r) => s + r.maxHeight) +
        math.max(0, measuredRows.length - 1) * rowGap;
    double cursorY = centerY - totalBlockH * 0.5;

    for (int rIdx = 0; rIdx < measuredRows.length; rIdx++) {
      final row = measuredRows[rIdx];
      // Slight editorial horizontal stagger in Variant 3 (matching "Oh my / she's" & "the city / for")
      final staggerDx = layoutVariant == 3
          ? (rIdx == 0 ? size.width * 0.035 : -size.width * 0.055)
          : 0.0;
      double cursorX = ((size.width - row.totalWidth) * 0.5 + staggerDx)
          .clamp(16.0, math.max(16.0, size.width - row.totalWidth - 16.0));
      final rowCy = cursorY + row.maxHeight * 0.5;

      for (int k = 0; k < row.tokens.length; k++) {
        final tok = row.tokens[k];
        if (k > 0) cursorX += wordGap;

        final slideDx = tok.isActive ? (1.0 - popEase) * 14.0 : 0.0;
        final slideDy = tok.isActive ? (1.0 - popEase) * 6.0 : 0.0;

        if (tok.icon != null) {
          final iconCenter = Offset(
            cursorX + tok.iconSize * 0.5 + slideDx * 0.6,
            rowCy + slideDy * 0.5,
          );
          _drawVectorIcon(
            canvas,
            tok.icon!,
            iconCenter,
            tok.iconSize * (tok.isActive ? (0.85 + 0.15 * Curves.easeOutBack.transform(popT)) : 1.0),
            iconColor.withValues(alpha: tok.alpha),
            glowAlpha: tok.isActive ? 0.65 : 0.30,
          );
          cursorX += tok.iconSize + wordGap * 0.72;
        }

        final textPos = Offset(cursorX + slideDx, rowCy - tok.tp.height * 0.5 + slideDy);

        // Soft motion-blur focus arrival on newly sung words (like "for" & "she's" in screenshots 0 & 1!)
        if (motionBlurEnabled && tok.isActive && popT < 0.78) {
          final blurStr = (1.0 - popT);
          for (int g = 2; g >= 1; g--) {
            final ghostTp = TextPainter(
              text: TextSpan(
                text: tok.tp.text!.toPlainText(),
                style: (tok.tp.text!.style!).copyWith(
                  color: kineticColor.withValues(alpha: 0.22 * blurStr / g),
                  shadows: const [],
                ),
              ),
              textDirection: TextDirection.ltr,
            )..layout(maxWidth: maxRowW);
            ghostTp.paint(canvas, textPos + Offset(-g * 5.5 * blurStr, g * 2.5 * blurStr));
          }
        }

        tok.tp.paint(canvas, textPos);
        cursorX += tok.tp.width;
      }

      cursorY += row.maxHeight + rowGap;
    }
  }

  @override
  bool shouldRepaint(covariant KineticPulsePainter oldDelegate) {
    return oldDelegate.frame.phrase != frame.phrase ||
        oldDelegate.frame.activeNodeIndex != frame.activeNodeIndex ||
        (oldDelegate.frame.wordPopProgress - frame.wordPopProgress).abs() > 0.002 ||
        (oldDelegate.beatIntensity - beatIntensity).abs() > 0.02 ||
        (oldDelegate.scale - scale).abs() > 0.01 ||
        oldDelegate.primaryInk != primaryInk ||
        oldDelegate.accentColor != accentColor;
  }
}
