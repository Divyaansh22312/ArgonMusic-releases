import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../core/settings/app_settings.dart';
import '../../../core/theme/argon_theme.dart';
import '../../../domain/models/lyrics_models.dart';
import 'lyrics_style_studio_sheet.dart';

/// True 3D Perspective Lyrics View (Windows & Android — Touch + Mouse Parallax + Auto-Drift).
///
/// Renders synced lyric lines floating along a curved 3D depth arc:
/// the active line pops forward on the focal plane with luminous glow while
/// preceding and upcoming lines recede into Z-depth with true perspective foreshortening,
/// X/Y axis tilt, touch-drag / pointer parallax, and full Lyrics Style Studio integration
/// (custom effects, fonts, colors, and live translated subtitles).
class Lyrics3DView extends StatefulWidget {
  final LyricsData lyrics;
  final ValueNotifier<int> positionNotifier;
  final int offsetMs;
  final ValueChanged<int>? onSeekToMs;
  final Map<int, String>? translatedLines;

  const Lyrics3DView({
    super.key,
    required this.lyrics,
    required this.positionNotifier,
    this.offsetMs = 0,
    this.onSeekToMs,
    this.translatedLines,
  });

  @override
  State<Lyrics3DView> createState() => _Lyrics3DViewState();
}

class _Lyrics3DViewState extends State<Lyrics3DView> with SingleTickerProviderStateMixin {
  Offset _pointerTilt = Offset.zero;
  late final AnimationController _cameraDrift;

  @override
  void initState() {
    super.initState();
    _cameraDrift = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 10),
    )..repeat();
  }

  @override
  void dispose() {
    _cameraDrift.dispose();
    super.dispose();
  }

  int _findActiveIndex(int posMs) {
    final effective = posMs + widget.offsetMs;
    final lines = widget.lyrics.lines;
    int active = 0;
    for (int i = 0; i < lines.length; i++) {
      if (lines[i].startMs <= effective) {
        active = i;
      } else {
        break;
      }
    }
    return active;
  }

  @override
  Widget build(BuildContext context) {
    final theme = ArgonTheme.of(context);
    final settings = AppSettings();
    final lines = widget.lyrics.lines;
    if (lines.isEmpty) {
      return Center(
        child: Text(
          'No synced lyrics available',
          style: TextStyle(color: theme.textSecondary, fontSize: 16),
        ),
      );
    }

    final customFont = resolveLyricsFontFamily(settings.lyricsFontFamily);
    final activeTextColor = settings.lyricsCustomColor != null
        ? Color(settings.lyricsCustomColor!)
        : (theme.isLight ? theme.textPrimary : Colors.white);
    final glowAccent = settings.lyricsHighlightColor != null
        ? Color(settings.lyricsHighlightColor!)
        : theme.accent;
    final effect = settings.lyricsEffect;

    return GestureDetector(
      onPanUpdate: (d) {
        setState(() {
          _pointerTilt = Offset(
            (_pointerTilt.dx + d.delta.dx * 0.008).clamp(-1.0, 1.0),
            (_pointerTilt.dy + d.delta.dy * 0.008).clamp(-1.0, 1.0),
          );
        });
      },
      onPanEnd: (_) => setState(() => _pointerTilt = Offset.zero),
      child: MouseRegion(
        onHover: (event) {
          final box = context.findRenderObject() as RenderBox?;
          if (box == null || box.size.isEmpty) return;
          final nx = ((event.localPosition.dx / box.size.width) * 2.0 - 1.0).clamp(-1.0, 1.0);
          final ny = ((event.localPosition.dy / box.size.height) * 2.0 - 1.0).clamp(-1.0, 1.0);
          setState(() => _pointerTilt = Offset(nx, ny));
        },
        onExit: (_) => setState(() => _pointerTilt = Offset.zero),
        child: ValueListenableBuilder<int>(
          valueListenable: widget.positionNotifier,
          builder: (context, posMs, _) {
            final activeIdx = _findActiveIndex(posMs);
            return LayoutBuilder(
              builder: (context, constraints) {
                final h = constraints.maxHeight.isFinite && constraints.maxHeight > 120
                    ? constraints.maxHeight
                    : 480.0;
                // Adapt visible depth window to viewport height so outer 3D lines never
                // pile up on compact phone landscape screens.
                final int maxDelta = h < 310 ? 1 : (h < 500 ? 2 : 3);
                final start = math.max(0, activeIdx - maxDelta);
                final end = math.min(lines.length - 1, activeIdx + maxDelta);
                final visibleIndices = [for (int i = start; i <= end; i++) i];
                final centerY = h * 0.48;
                final lineSpacing = h < 310
                    ? (h * 0.30).clamp(62.0, 86.0)
                    : (h < 500 ? (h * 0.21).clamp(68.0, 92.0) : (h * 0.16).clamp(74.0, 108.0));

                return AnimatedBuilder(
                  animation: _cameraDrift,
                  builder: (context, _) {
                    final driftAngle = _cameraDrift.value * math.pi * 2;
                    final autoTiltY = settings.reduceMotion ? 0.0 : math.sin(driftAngle) * 0.09;
                    final autoTiltX = settings.reduceMotion ? 0.0 : math.cos(driftAngle * 0.7) * 0.04;
                    final neonPulse = 0.72 + 0.28 * math.sin(driftAngle * 3.0);

                    return ClipRect(
                      child: Stack(
                        clipBehavior: Clip.none,
                        alignment: Alignment.center,
                        children: visibleIndices.map((idx) {
                          final delta = idx - activeIdx;
                          final absD = delta.abs().toDouble();
                          final isActive = delta == 0;
                          final line = lines[idx];
                          final translated = (widget.translatedLines?[idx]?.isNotEmpty ?? false)
                              ? widget.translatedLines![idx]
                              : line.translation;

                          // Monotonic curved 3D perspective depth (guaranteed non-overlapping separation!)
                          final yOffset = delta * lineSpacing * (1.0 - absD * 0.045);
                          final zDepth = absD * 95.0;
                          final scale = (1.06 - absD * 0.15).clamp(0.60, 1.08);
                          final opacity = (1.0 - absD * 0.28).clamp(0.18, 1.0);
                          final tiltX = (-delta * 0.22) - (_pointerTilt.dy * 0.18) + autoTiltX;
                          final tiltY = (_pointerTilt.dx * 0.22) + autoTiltY;
                          final waveX = effect == 'Wave' && !settings.reduceMotion
                              ? math.sin(driftAngle * 2.0 + idx * 0.8) * 14.0
                              : 0.0;

                          final matrix = Matrix4.identity()
                            ..setEntry(3, 2, 0.0024) // Strong true 3D perspective projection
                            ..translateByDouble(waveX, 0.0, -zDepth, 1.0)
                            ..rotateX(tiltX)
                            ..rotateY(tiltY)
                            ..scaleByDouble(scale, scale, 1.0, 1.0);

                          final double topPos = centerY + yOffset - (isActive ? 34.0 : 28.0);

                        return AnimatedPositioned(
                          key: ValueKey('l3d_$idx'),
                          duration: settings.reduceMotion
                              ? Duration.zero
                              : const Duration(milliseconds: 380),
                          curve: Curves.easeOutCubic,
                          top: topPos,
                          left: 20,
                          right: 20,
                          child: RepaintBoundary(
                            child: GestureDetector(
                              onTap: () {
                                if (AppSettings().hapticsEnabled) {
                                  HapticFeedback.selectionClick();
                                }
                                widget.onSeekToMs?.call(line.startMs);
                              },
                              child: AnimatedOpacity(
                                duration: const Duration(milliseconds: 280),
                                opacity: opacity,
                                child: Transform(
                                  alignment: Alignment.center,
                                  transform: matrix,
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        line.text,
                                        textAlign: TextAlign.center,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontFamily: customFont,
                                          fontSize: isActive ? 28 : 20,
                                          fontWeight: isActive ? FontWeight.w900 : FontWeight.w600,
                                          letterSpacing: isActive ? -0.4 : 0.0,
                                          color: isActive ? activeTextColor : theme.textSecondary,
                                          shadows: isActive
                                              ? [
                                                  Shadow(
                                                    color: glowAccent.withValues(
                                                      alpha: effect == 'Neon Pulse'
                                                          ? 0.92 * neonPulse
                                                          : 0.72,
                                                    ),
                                                    blurRadius: effect == 'Neon Pulse' ? 28 : 20,
                                                  ),
                                                  if (effect == 'Neon Pulse')
                                                    Shadow(
                                                      color: activeTextColor.withValues(alpha: 0.55),
                                                      blurRadius: 8,
                                                    ),
                                                ]
                                              : null,
                                        ),
                                      ),
                                      if (settings.showLyricsTranslation &&
                                          translated != null &&
                                          translated.isNotEmpty) ...[
                                        const SizedBox(height: 5),
                                        Text(
                                          translated,
                                          textAlign: TextAlign.center,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontFamily: customFont,
                                            fontSize: isActive ? 15 : 12.5,
                                            fontWeight: FontWeight.w500,
                                            color: isActive ? glowAccent : theme.textMuted,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                      ),
                    );
                  },
                );
              },
            );
          },
        ),
      ),
    );
  }
}
