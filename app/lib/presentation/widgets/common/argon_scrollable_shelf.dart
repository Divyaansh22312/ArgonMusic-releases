import 'dart:io' show Platform;
import 'dart:ui' show PointerDeviceKind;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import '../../../core/settings/app_settings.dart';
import '../../../core/widgets/argon_motion_widgets.dart';

/// A wrapper for horizontal scrollable shelves on desktop/Windows that provides:
/// 1. Smooth animated scroll arrows (left & right) that appear on hover.
/// 2. One-page scroll advance per click with cubic easing.
/// 3. End-of-scroll boundary disabling.
/// 4. Full support for drag-scrolling with mouse, shift+wheel, trackpad gestures, and keyboard.
/// 5. Zero arrow overhead on mobile (Android/iOS) where native touch swipe is used.
class ArgonScrollableShelf extends StatefulWidget {
  final Widget Function(BuildContext context, ScrollController controller)? builder;
  final Widget? child;
  final ScrollController? controller;
  final PageController? pageController;
  final double? height;
  final double scrollStepFraction;
  final EdgeInsetsGeometry? padding;

  const ArgonScrollableShelf({
    super.key,
    this.builder,
    this.child,
    this.controller,
    this.pageController,
    this.height,
    this.scrollStepFraction = 0.85,
    this.padding,
  }) : assert(builder != null || child != null, 'Either builder or child must be provided');

  @override
  State<ArgonScrollableShelf> createState() => _ArgonScrollableShelfState();
}

class _ArgonScrollableShelfState extends State<ArgonScrollableShelf> {
  ScrollController? _internalController;
  bool _isHovered = false;
  bool _canScrollLeft = false;
  bool _canScrollRight = false;

  bool get _isDesktop => kIsWeb || Platform.isWindows || Platform.isLinux || Platform.isMacOS;

  ScrollController get _effectiveController {
    if (widget.pageController != null) return widget.pageController!;
    if (widget.controller != null) return widget.controller!;
    return _internalController ??= ScrollController();
  }

  @override
  void initState() {
    super.initState();
    _effectiveController.addListener(_handleScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) => _updateBounds());
  }

  @override
  void didUpdateWidget(ArgonScrollableShelf oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller || oldWidget.pageController != widget.pageController) {
      oldWidget.controller?.removeListener(_handleScroll);
      oldWidget.pageController?.removeListener(_handleScroll);
      _effectiveController.addListener(_handleScroll);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _updateBounds());
  }

  @override
  void dispose() {
    _effectiveController.removeListener(_handleScroll);
    _internalController?.dispose();
    super.dispose();
  }

  void _handleScroll() {
    _updateBounds();
  }

  void _updateBounds() {
    if (!mounted || !_effectiveController.hasClients) return;
    try {
      final pos = _effectiveController.position;
      final canLeft = pos.pixels > 6.0;
      final canRight = pos.pixels < (pos.maxScrollExtent - 6.0);
      if (canLeft != _canScrollLeft || canRight != _canScrollRight) {
        setState(() {
          _canScrollLeft = canLeft;
          _canScrollRight = canRight;
        });
      }
    } catch (_) {}
  }

  void _scrollLeft() {
    if (!_effectiveController.hasClients) return;
    if (widget.pageController != null) {
      widget.pageController!.previousPage(
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeOutCubic,
      );
      return;
    }
    final pos = _effectiveController.position;
    final fraction = AppSettings().isSnapShelfScroll ? 0.95 : widget.scrollStepFraction;
    final step = pos.viewportDimension * fraction;
    final target = (pos.pixels - step).clamp(0.0, pos.maxScrollExtent);
    _effectiveController.animateTo(
      target,
      duration: Duration(milliseconds: AppSettings().isSnapShelfScroll ? 240 : 320),
      curve: Curves.easeOutCubic,
    );
  }

  void _scrollRight() {
    if (!_effectiveController.hasClients) return;
    if (widget.pageController != null) {
      widget.pageController!.nextPage(
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeOutCubic,
      );
      return;
    }
    final pos = _effectiveController.position;
    final fraction = AppSettings().isSnapShelfScroll ? 0.95 : widget.scrollStepFraction;
    final step = pos.viewportDimension * fraction;
    final target = (pos.pixels + step).clamp(0.0, pos.maxScrollExtent);
    _effectiveController.animateTo(
      target,
      duration: Duration(milliseconds: AppSettings().isSnapShelfScroll ? 240 : 320),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final content = widget.builder != null
        ? widget.builder!(context, _effectiveController)
        : widget.child!;

    // Desktop: drag-scroll behavior support across mouse, trackpad, stylus with metric listening
    final configuredContent = NotificationListener<ScrollMetricsNotification>(
      onNotification: (_) {
        _updateBounds();
        return false;
      },
      child: ScrollConfiguration(
        behavior: const MaterialScrollBehavior().copyWith(
          dragDevices: {
            PointerDeviceKind.touch,
            PointerDeviceKind.mouse,
            PointerDeviceKind.trackpad,
            PointerDeviceKind.stylus,
          },
        ),
        child: content,
      ),
    );

    // On mobile (Android / iOS): standard touch scroll without arrow overlays
    if (!_isDesktop) {
      if (widget.height != null) {
        return SizedBox(
          height: widget.height,
          child: Padding(
            padding: widget.padding ?? EdgeInsets.zero,
            child: configuredContent,
          ),
        );
      }
      return Padding(
        padding: widget.padding ?? EdgeInsets.zero,
        child: configuredContent,
      );
    }

    // On desktop: hover area with animated left and right chevron buttons
    return MouseRegion(
      onEnter: (_) {
        setState(() => _isHovered = true);
        _updateBounds();
      },
      onExit: (_) => setState(() => _isHovered = false),
      child: SizedBox(
        height: widget.height,
        child: Padding(
          padding: widget.padding ?? EdgeInsets.zero,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(child: configuredContent),

              // Left scroll arrow button
              if (_canScrollLeft)
                Positioned(
                  left: 6,
                  top: 0,
                  bottom: 0,
                  child: Center(
                    child: AnimatedOpacity(
                      opacity: _isHovered ? 1.0 : 0.0,
                      duration: const Duration(milliseconds: 180),
                      child: _buildArrowButton(
                        icon: Icons.chevron_left_rounded,
                        tooltip: 'Scroll left',
                        onTap: _scrollLeft,
                      ),
                    ),
                  ),
                ),

              // Right scroll arrow button
              if (_canScrollRight)
                Positioned(
                  right: 6,
                  top: 0,
                  bottom: 0,
                  child: Center(
                    child: AnimatedOpacity(
                      opacity: _isHovered ? 1.0 : 0.0,
                      duration: const Duration(milliseconds: 180),
                      child: _buildArrowButton(
                        icon: Icons.chevron_right_rounded,
                        tooltip: 'Scroll right',
                        onTap: _scrollRight,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildArrowButton({
    required IconData icon,
    required String tooltip,
    required VoidCallback onTap,
  }) {
    return Tooltip(
      message: tooltip,
      waitDuration: const Duration(milliseconds: 600),
      child: PressableScale(
        onPressed: onTap,
        child: Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: const Color(0xE614161F),
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white.withValues(alpha: 0.18), width: 1),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.45),
                blurRadius: 10,
                spreadRadius: 1,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Icon(icon, color: Colors.white, size: 22),
        ),
      ),
    );
  }
}
