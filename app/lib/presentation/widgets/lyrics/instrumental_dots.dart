import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../../core/settings/app_settings.dart';
import '../../../core/theme/argon_colors.dart';

class InstrumentalDots extends StatefulWidget {
  final double size;
  final Color color;

  const InstrumentalDots({
    super.key,
    this.size = 8.0,
    this.color = ArgonColors.argonCyan,
  });

  @override
  State<InstrumentalDots> createState() => _InstrumentalDotsState();
}

class _InstrumentalDotsState extends State<InstrumentalDots> with SingleTickerProviderStateMixin {
  late AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    );
    if (!AppSettings().reduceMotion) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (AppSettings().reduceMotion) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: List.generate(3, (index) {
          return Container(
            margin: const EdgeInsets.symmetric(horizontal: 4),
            width: widget.size,
            height: widget.size,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: widget.color.withValues(alpha: 0.7),
            ),
          );
        }),
      );
    }

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: List.generate(3, (index) {
            // Stagger each dot by 0.2 phase
            final phase = (_controller.value + index * 0.22) % 1.0;
            final scale = 0.6 + 0.6 * math.sin(phase * math.pi);
            final opacity = (0.3 + 0.7 * math.sin(phase * math.pi)).clamp(0.2, 1.0);

            return Transform.scale(
              scale: scale,
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 5),
                width: widget.size,
                height: widget.size,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: widget.color.withValues(alpha: opacity),
                  boxShadow: [
                    BoxShadow(
                      color: widget.color.withValues(alpha: opacity * 0.5),
                      blurRadius: 8,
                      spreadRadius: 1,
                    ),
                  ],
                ),
              ),
            );
          }),
        );
      },
    );
  }
}
