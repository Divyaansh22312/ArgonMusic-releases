import 'dart:math';
import 'package:flutter/material.dart';
import '../../../domain/listen_together/listen_together_service.dart';

/// Floating reaction bubble overlay that renders live reactions across the player window.
class FloatingReactionsOverlay extends StatefulWidget {
  final Widget child;

  const FloatingReactionsOverlay({super.key, required this.child});

  @override
  State<FloatingReactionsOverlay> createState() => _FloatingReactionsOverlayState();
}

class _FloatingReactionsOverlayState extends State<FloatingReactionsOverlay> {
  final _service = ListenTogetherService();

  @override
  void initState() {
    super.initState();
    _service.addListener(_onServiceUpdate);
  }

  @override
  void dispose() {
    _service.removeListener(_onServiceUpdate);
    super.dispose();
  }

  void _onServiceUpdate() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final reactions = _service.activeReactions;

    return Stack(
      children: [
        widget.child,
        if (reactions.isNotEmpty)
          Positioned.fill(
            child: IgnorePointer(
              child: Stack(
                children: reactions.map((r) {
                  // Deterministic pseudo-random horizontal position from timestamp & peer ID
                  final rand = Random(r.timestampMs ^ r.fromPeerId.hashCode);
                  final leftFactor = 0.15 + (rand.nextDouble() * 0.7);

                  return _AnimatedReactionBubble(
                    key: ValueKey('${r.fromPeerId}_${r.timestampMs}'),
                    emoji: r.emoji,
                    username: r.username,
                    leftFactor: leftFactor,
                  );
                }).toList(),
              ),
            ),
          ),
      ],
    );
  }
}

class _AnimatedReactionBubble extends StatefulWidget {
  final String emoji;
  final String username;
  final double leftFactor;

  const _AnimatedReactionBubble({
    super.key,
    required this.emoji,
    required this.username,
    required this.leftFactor,
  });

  @override
  State<_AnimatedReactionBubble> createState() => _AnimatedReactionBubbleState();
}

class _AnimatedReactionBubbleState extends State<_AnimatedReactionBubble>
    with SingleTickerProviderStateMixin {
  late final AnimationController _anim;
  late final Animation<double> _yAnim;
  late final Animation<double> _scaleAnim;
  late final Animation<double> _opacityAnim;

  @override
  void initState() {
    super.initState();
    _anim = AnimationController(vsync: this, duration: const Duration(milliseconds: 2400));
    _yAnim = Tween<double>(begin: 0.85, end: 0.15).animate(
      CurvedAnimation(parent: _anim, curve: Curves.easeOutCubic),
    );
    _scaleAnim = TweenSequence<double>([
      TweenSequenceItem(tween: Tween(begin: 0.3, end: 1.2).chain(CurveTween(curve: Curves.easeOutBack)), weight: 25),
      TweenSequenceItem(tween: Tween(begin: 1.2, end: 1.0), weight: 15),
      TweenSequenceItem(tween: Tween(begin: 1.0, end: 0.9), weight: 60),
    ]).animate(_anim);

    _opacityAnim = TweenSequence<double>([
      TweenSequenceItem(tween: Tween(begin: 0.0, end: 1.0), weight: 15),
      TweenSequenceItem(tween: Tween(begin: 1.0, end: 1.0), weight: 55),
      TweenSequenceItem(tween: Tween(begin: 1.0, end: 0.0), weight: 30),
    ]).animate(_anim);

    _anim.forward();
  }

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;

    return AnimatedBuilder(
      animation: _anim,
      builder: (context, _) {
        final x = size.width * widget.leftFactor;
        final y = size.height * _yAnim.value;

        return Positioned(
          left: x - 40,
          top: y,
          child: Opacity(
            opacity: _opacityAnim.value.clamp(0.0, 1.0),
            child: Transform.scale(
              scale: _scaleAnim.value,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.75),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: Colors.white.withValues(alpha: 0.2)),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.3),
                      blurRadius: 10,
                      offset: const Offset(0, 4),
                    )
                  ],
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(widget.emoji, style: const TextStyle(fontSize: 22)),
                    const SizedBox(width: 6),
                    Text(
                      widget.username,
                      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.white),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
