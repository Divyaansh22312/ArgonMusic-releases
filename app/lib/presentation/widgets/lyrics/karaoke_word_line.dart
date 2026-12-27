import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import '../../../core/settings/app_settings.dart';
import '../../../domain/models/lyrics_models.dart';

class KaraokeWordLine extends StatefulWidget {
  final List<LyricWord> words;
  final int currentPositionMs;
  final TextStyle baseStyle;
  final TextStyle activeStyle;
  final TextAlign textAlign;
  final bool isPlaying;
  final bool expressiveLift;
  final bool karaokePopOut;
  final TextDirection textDirection;

  const KaraokeWordLine({
    super.key,
    required this.words,
    required this.currentPositionMs,
    required this.baseStyle,
    required this.activeStyle,
    this.textAlign = TextAlign.center,
    this.isPlaying = false,
    this.expressiveLift = false,
    this.karaokePopOut = false,
    this.textDirection = TextDirection.ltr,
  });

  @override
  State<KaraokeWordLine> createState() => _KaraokeWordLineState();
}

class _KaraokeWordLineState extends State<KaraokeWordLine>
    with SingleTickerProviderStateMixin {
  Ticker? _ticker;
  int _lastAnchorPosMs = 0;
  DateTime _lastAnchorTime = DateTime.now();
  int _interpolatedPosMs = 0;

  @override
  void initState() {
    super.initState();
    _syncAnchor(resetClock: true);
    _updateTickerState();
  }

  @override
  void didUpdateWidget(KaraokeWordLine oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.currentPositionMs != widget.currentPositionMs ||
        oldWidget.isPlaying != widget.isPlaying ||
        oldWidget.words != widget.words) {
      _syncAnchor(resetClock: true);
      _updateTickerState();
    }
  }

  void _syncAnchor({required bool resetClock}) {
    _lastAnchorPosMs = widget.currentPositionMs;
    _interpolatedPosMs = widget.currentPositionMs;
    if (resetClock) {
      _lastAnchorTime = DateTime.now();
    }
  }

  bool get _hasActiveWord {
    if (widget.words.isEmpty) return false;
    final firstStart = widget.words.first.startMs;
    final lastEnd = widget.words.last.endMs;
    return widget.currentPositionMs >= firstStart &&
        widget.currentPositionMs <= lastEnd;
  }

  void _updateTickerState() {
    final shouldTick = widget.isPlaying &&
        _hasActiveWord &&
        !AppSettings().reduceMotion;

    if (shouldTick) {
      _ticker ??= createTicker(_onTick);
      if (!_ticker!.isActive) {
        _ticker!.start();
      }
    } else {
      _ticker?.stop();
    }
  }

  void _onTick(Duration _) {
    if (!mounted || !widget.isPlaying) {
      _ticker?.stop();
      return;
    }
    final elapsedMs = DateTime.now().difference(_lastAnchorTime).inMilliseconds;
    // Cap forward extrapolation to 95ms between 50ms Rust polls so lyrics never overshoot pauses/seeks.
    final nextPos = _lastAnchorPosMs + elapsedMs.clamp(0, 95);
    if (nextPos != _interpolatedPosMs) {
      setState(() {
        _interpolatedPosMs = nextPos;
      });
    }
  }

  @override
  void dispose() {
    _ticker?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final effectivePosMs = widget.isPlaying && !AppSettings().reduceMotion
        ? _interpolatedPosMs
        : widget.currentPositionMs;

    return Wrap(
      textDirection: widget.textDirection,
      alignment: widget.textAlign == TextAlign.center
          ? WrapAlignment.center
          : (widget.textAlign == TextAlign.left
              ? WrapAlignment.start
              : WrapAlignment.end),
      spacing: 6.0,
      runSpacing: 6.0,
      children: widget.words.map((word) {
        return _buildWord(word, effectivePosMs);
      }).toList(),
    );
  }

  Widget _buildWord(LyricWord word, int posMs) {
    final start = word.startMs;
    final end = word.endMs;

    if (posMs < start) {
      return Text(
        word.text,
        textDirection: widget.textDirection,
        style: widget.baseStyle,
      );
    }

    if (posMs >= end) {
      return Text(
        word.text,
        textDirection: widget.textDirection,
        style: widget.activeStyle,
      );
    }

    if (AppSettings().reduceMotion) {
      return Text(
        word.text,
        textDirection: widget.textDirection,
        style: widget.activeStyle,
      );
    }

    final duration = word.durationMs > 0 ? word.durationMs : 300;
    final progress = ((posMs - start) / duration).clamp(0.001, 0.999);
    final popOut = widget.karaokePopOut;
    final activeColor = popOut
        ? const Color(0xFFFFD166)
        : (widget.activeStyle.color ?? Colors.white);
    final inactiveColor =
        widget.baseStyle.color ?? activeColor.withValues(alpha: 0.35);
    final isRtl = widget.textDirection == TextDirection.rtl;

    // Smooth 60fps karaoke sweep (LTR or RTL) with vertical breathing room so tall glyphs never clip.
    Widget wordWidget = Padding(
      padding: EdgeInsets.symmetric(vertical: popOut ? 4 : 2, horizontal: popOut ? 2 : 0),
      child: ShaderMask(
        shaderCallback: (bounds) {
          return LinearGradient(
            begin: isRtl ? Alignment.centerRight : Alignment.centerLeft,
            end: isRtl ? Alignment.centerLeft : Alignment.centerRight,
            stops: [0.0, progress, progress, 1.0],
            colors: [
              activeColor,
              activeColor,
              inactiveColor,
              inactiveColor,
            ],
          ).createShader(bounds);
        },
        blendMode: BlendMode.srcIn,
        child: Text(
          word.text,
          textDirection: widget.textDirection,
          style: widget.activeStyle.copyWith(
            color: Colors.white,
            fontWeight: popOut ? FontWeight.w900 : widget.activeStyle.fontWeight,
            shadows: (widget.expressiveLift || popOut)
                ? [
                    Shadow(
                      color: activeColor.withValues(
                        alpha: (popOut ? 0.80 : 0.45) * math.sin(progress * math.pi),
                      ),
                      blurRadius: popOut ? 18 : 12,
                    ),
                  ]
                : widget.activeStyle.shadows,
          ),
        ),
      ),
    );

    if (widget.expressiveLift || popOut) {
      final arc = math.sin(progress * math.pi);
      wordWidget = Transform.translate(
        offset: Offset(0, (popOut ? -4.5 : -1.5) * arc),
        child: Transform.scale(
          scale: 1.0 + (popOut ? 0.14 : 0.035) * arc,
          child: wordWidget,
        ),
      );
    }

    return wordWidget;
  }
}
