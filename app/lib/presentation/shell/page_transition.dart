import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../../core/settings/app_settings.dart';
import '../../core/theme/argon_colors.dart';
import '../../core/theme/argon_motion.dart';
import '../../core/theme/argon_theme.dart';

/// Argon silky page transition (GPU-composited slide + micro-scale + fade).
/// Automatically uses crisp, lighter timings on Android and honors Reduce Motion.
class ArgonPageTransition extends StatelessWidget {
  final Widget child;
  final ValueKey<String> pageKey;

  const ArgonPageTransition({
    super.key,
    required this.child,
    required this.pageKey,
  });

  @override
  Widget build(BuildContext context) {
    final reduceMotion = AppSettings().reduceMotion;
    final isAurora = ArgonTheme.of(context).themeId == 'aurora_dark';
    final isAndroid = !kIsWeb && Platform.isAndroid;

    if (reduceMotion) {
      return KeyedSubtree(
        key: pageKey,
        child: child,
      );
    }

    return AnimatedSwitcher(
      duration: ArgonMotion.getDuration(
        isAndroid
            ? const Duration(milliseconds: 210)
            : const Duration(milliseconds: 250),
        reduceMotion,
      ),
      reverseDuration: ArgonMotion.getDuration(
        isAndroid
            ? const Duration(milliseconds: 130)
            : const Duration(milliseconds: 155),
        reduceMotion,
      ),
      switchInCurve: ArgonMotion.outExpo,
      switchOutCurve: ArgonMotion.exitSwift,
      layoutBuilder: (currentChild, previousChildren) {
        return Stack(
          alignment: Alignment.topLeft,
          children: <Widget>[
            ...previousChildren,
            ?currentChild,
          ],
        );
      },
      transitionBuilder: (Widget child, Animation<double> animation) {
        final slideAnimation = Tween<Offset>(
          begin: const Offset(0.0, 0.015),
          end: Offset.zero,
        ).animate(CurvedAnimation(
          parent: animation,
          curve: ArgonMotion.outExpo,
        ));

        final scaleAnimation = Tween<double>(
          begin: 0.992,
          end: 1.0,
        ).animate(CurvedAnimation(
          parent: animation,
          curve: ArgonMotion.outQuint,
        ));

        final fadeAnimation = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOut,
        );

        Widget transitioned = FadeTransition(
          opacity: fadeAnimation,
          child: SlideTransition(
            position: slideAnimation,
            child: ScaleTransition(
              scale: scaleAnimation,
              child: child,
            ),
          ),
        );

        if (isAurora && !isAndroid) {
          transitioned = AnimatedBuilder(
            animation: animation,
            child: transitioned,
            builder: (context, inner) {
              final t = animation.value;
              final sweepActive = t > 0.02 && t < 0.96;
              return Stack(
                fit: StackFit.passthrough,
                children: [
                  inner!,
                  if (sweepActive)
                    Positioned.fill(
                      child: IgnorePointer(
                        child: Opacity(
                          opacity: (1.0 - t) * 0.24,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment(-1.6 + t * 3.0, -0.8),
                                end: Alignment(-0.8 + t * 3.0, 0.8),
                                colors: [
                                  Colors.transparent,
                                  ArgonColors.auroraTeal.withValues(alpha: 0.35),
                                  ArgonColors.auroraViolet.withValues(alpha: 0.25),
                                  Colors.transparent,
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          );
        }

        return transitioned;
      },
      child: KeyedSubtree(
        key: pageKey,
        child: child,
      ),
    );
  }
}

/// Fluid spring-like rise + rounded-corner morph + ambient scrim transition for
/// expanding/collapsing Fullscreen Now Playing from the Mini Player / Bottom Bar.
class ArgonNowPlayingOverlayTransition extends StatefulWidget {
  final bool visible;
  final Widget Function() builder;

  const ArgonNowPlayingOverlayTransition({
    super.key,
    required this.visible,
    required this.builder,
  });

  @override
  State<ArgonNowPlayingOverlayTransition> createState() =>
      _ArgonNowPlayingOverlayTransitionState();
}

class _ArgonNowPlayingOverlayTransitionState
    extends State<ArgonNowPlayingOverlayTransition>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<double> _curved;
  bool _mountedChild = false;
  Widget? _cachedOverlay;

  @override
  void initState() {
    super.initState();
    final isAndroid = !kIsWeb && Platform.isAndroid;
    _ctrl = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: isAndroid ? 380 : 420),
      reverseDuration: Duration(milliseconds: isAndroid ? 270 : 300),
      value: widget.visible ? 1.0 : 0.0,
    );
    _curved = CurvedAnimation(
      parent: _ctrl,
      curve: ArgonMotion.outExpo,
      reverseCurve: Curves.easeInCubic,
    );
    _mountedChild = widget.visible;
    _ctrl.addStatusListener(_onStatus);
  }

  void _onStatus(AnimationStatus status) {
    if (status == AnimationStatus.dismissed && _mountedChild && mounted) {
      setState(() {
        _mountedChild = false;
        _cachedOverlay = null;
      });
    }
  }

  @override
  void didUpdateWidget(covariant ArgonNowPlayingOverlayTransition oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.visible != oldWidget.visible) {
      if (widget.visible) {
        _mountedChild = true;
        _cachedOverlay = null;
        if (AppSettings().reduceMotion) {
          _ctrl.value = 1.0;
        } else {
          _ctrl.forward();
        }
      } else {
        if (AppSettings().reduceMotion) {
          _ctrl.value = 0.0;
          _mountedChild = false;
          _cachedOverlay = null;
        } else {
          _ctrl.reverse();
        }
      }
    }
  }

  @override
  void dispose() {
    _ctrl.removeStatusListener(_onStatus);
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_mountedChild) return const SizedBox.shrink();
    final reduceMotion = AppSettings().reduceMotion;
    final child = widget.visible
        ? (_cachedOverlay = RepaintBoundary(child: widget.builder()))
        : (_cachedOverlay ?? RepaintBoundary(child: widget.builder()));

    if (reduceMotion) {
      return Positioned.fill(child: child);
    }

    return Positioned.fill(
      child: IgnorePointer(
        ignoring: !widget.visible,
        child: AnimatedBuilder(
          animation: _curved,
          builder: (context, builtChild) {
            final t = _curved.value.clamp(0.0, 1.0);
            final size = MediaQuery.sizeOf(context);
            final dy = (1.0 - t) * (size.height * 0.18).clamp(72.0, 210.0);
            final scale = 0.92 + 0.08 * t;
            final cornerRadius = (1.0 - t) * 32.0;
            final scrimAlpha = (t * 0.45).clamp(0.0, 0.45);
            final contentOpacity = (t * 1.45).clamp(0.0, 1.0);

            return Stack(
              fit: StackFit.expand,
              children: [
                // Smooth backdrop scrim fade behind the expanding player
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: scrimAlpha),
                  ),
                ),
                Transform.translate(
                  offset: Offset(0, dy),
                  child: Transform.scale(
                    scale: scale,
                    alignment: Alignment.bottomCenter,
                    child: Opacity(
                      opacity: contentOpacity,
                      child: cornerRadius > 0.5
                          ? ClipRRect(
                              borderRadius: BorderRadius.circular(cornerRadius),
                              child: builtChild,
                            )
                          : builtChild,
                    ),
                  ),
                ),
              ],
            );
          },
          child: child,
        ),
      ),
    );
  }
}

/// Smooth horizontal slide-and-expand wrapper for Lyrics/Queue side panels.
class ArgonSlidePanelTransition extends StatelessWidget {
  final bool visible;
  final double width;
  final Widget Function() builder;

  const ArgonSlidePanelTransition({
    super.key,
    required this.visible,
    required this.width,
    required this.builder,
  });

  @override
  Widget build(BuildContext context) {
    final reduceMotion = AppSettings().reduceMotion;
    if (reduceMotion) {
      return visible
          ? SizedBox(width: width, child: builder())
          : const SizedBox.shrink();
    }

    return AnimatedSize(
      duration: const Duration(milliseconds: 260),
      reverseDuration: const Duration(milliseconds: 210),
      curve: Curves.easeOutCubic,
      alignment: Alignment.centerRight,
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 240),
        reverseDuration: const Duration(milliseconds: 180),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        transitionBuilder: (child, animation) {
          final slide = Tween<Offset>(
            begin: const Offset(0.14, 0.0),
            end: Offset.zero,
          ).animate(CurvedAnimation(
            parent: animation,
            curve: Curves.easeOutCubic,
          ));
          return FadeTransition(
            opacity: animation,
            child: SlideTransition(
              position: slide,
              child: child,
            ),
          );
        },
        child: visible
            ? SizedBox(
                key: const ValueKey('argon_right_panel_open'),
                width: width,
                child: RepaintBoundary(child: builder()),
              )
            : const SizedBox.shrink(
                key: ValueKey('argon_right_panel_closed'),
              ),
      ),
    );
  }
}

/// Smooth GPU-composited route for pushed screens across PC, Android, and Android TV.
class ArgonFluidRoute<T> extends PageRouteBuilder<T> {
  ArgonFluidRoute({
    required WidgetBuilder builder,
    super.settings,
  }) : super(
          transitionDuration: AppSettings().reduceMotion
              ? Duration.zero
              : (!kIsWeb && Platform.isAndroid
                  ? const Duration(milliseconds: 220)
                  : const Duration(milliseconds: 270)),
          reverseTransitionDuration: AppSettings().reduceMotion
              ? Duration.zero
              : const Duration(milliseconds: 190),
          pageBuilder: (context, animation, secondaryAnimation) =>
              builder(context),
          transitionsBuilder: (context, animation, secondaryAnimation, child) {
            if (AppSettings().reduceMotion) return child;
            final curved = CurvedAnimation(
              parent: animation,
              curve: Curves.easeOutCubic,
              reverseCurve: Curves.easeInCubic,
            );
            final slide = Tween<Offset>(
              begin: const Offset(0.0, 0.03),
              end: Offset.zero,
            ).animate(curved);
            final scale = Tween<double>(
              begin: 0.982,
              end: 1.0,
            ).animate(curved);
            return FadeTransition(
              opacity: curved,
              child: SlideTransition(
                position: slide,
                child: ScaleTransition(
                  scale: scale,
                  child: child,
                ),
              ),
            );
          },
        );
}

/// Smooth GPU-composited push/pop transition when opening Mixes, Albums,
/// Playlists, or Artists from Home, Explore, Library, or Search.
class ArgonDetailOverlayTransition extends StatefulWidget {
  final Widget? detailChild;
  final Object? detailIdentity;
  final Widget backgroundChild;

  const ArgonDetailOverlayTransition({
    super.key,
    required this.detailChild,
    required this.detailIdentity,
    required this.backgroundChild,
  });

  @override
  State<ArgonDetailOverlayTransition> createState() =>
      _ArgonDetailOverlayTransitionState();
}

class _ArgonDetailOverlayTransitionState
    extends State<ArgonDetailOverlayTransition>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<double> _curved;
  Widget? _lastDetailWidget;
  bool _showingOverlay = false;

  @override
  void initState() {
    super.initState();
    final isAndroid = !kIsWeb && Platform.isAndroid;
    _ctrl = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: isAndroid ? 260 : 280),
      reverseDuration: Duration(milliseconds: isAndroid ? 190 : 210),
      value: widget.detailChild != null ? 1.0 : 0.0,
    );
    _curved = CurvedAnimation(
      parent: _ctrl,
      curve: ArgonMotion.outExpo,
      reverseCurve: Curves.easeInCubic,
    );
    if (widget.detailChild != null) {
      _lastDetailWidget = widget.detailChild;
      _showingOverlay = true;
    }
    _ctrl.addStatusListener(_onStatus);
  }

  void _onStatus(AnimationStatus status) {
    if (status == AnimationStatus.dismissed && _showingOverlay && mounted) {
      setState(() {
        _showingOverlay = false;
        _lastDetailWidget = null;
      });
    }
  }

  @override
  void didUpdateWidget(covariant ArgonDetailOverlayTransition oldWidget) {
    super.didUpdateWidget(oldWidget);
    final hasDetail = widget.detailChild != null;
    final hadDetail = oldWidget.detailChild != null;
    if (hasDetail) {
      _lastDetailWidget = widget.detailChild;
      if (!hadDetail || widget.detailIdentity != oldWidget.detailIdentity) {
        _showingOverlay = true;
        if (AppSettings().reduceMotion) {
          _ctrl.value = 1.0;
        } else {
          _ctrl.forward(from: hadDetail ? 0.25 : 0.0);
        }
      }
    } else if (hadDetail) {
      if (AppSettings().reduceMotion) {
        _ctrl.value = 0.0;
        _showingOverlay = false;
        _lastDetailWidget = null;
      } else {
        _ctrl.reverse();
      }
    }
  }

  @override
  void dispose() {
    _ctrl.removeStatusListener(_onStatus);
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final activeDetail = widget.detailChild ?? _lastDetailWidget;
    final reduceMotion = AppSettings().reduceMotion;

    return Stack(
      fit: StackFit.expand,
      children: [
        AnimatedBuilder(
          animation: _curved,
          child: widget.backgroundChild,
          builder: (context, bg) {
            final t = _curved.value.clamp(0.0, 1.0);
            if (_showingOverlay && t >= 0.995) {
              return Offstage(offstage: true, child: bg);
            }
            if (!_showingOverlay || t <= 0.005 || reduceMotion) {
              return bg!;
            }
            return Transform.scale(
              scale: 1.0 - t * 0.025,
              child: Opacity(
                opacity: (1.0 - t * 0.35).clamp(0.65, 1.0),
                child: bg,
              ),
            );
          },
        ),
        if (_showingOverlay && activeDetail != null)
          Positioned.fill(
            child: IgnorePointer(
              ignoring: widget.detailChild == null,
              child: reduceMotion
                  ? RepaintBoundary(child: activeDetail)
                  : AnimatedBuilder(
                      animation: _curved,
                      child: RepaintBoundary(child: activeDetail),
                      builder: (context, child) {
                        final t = _curved.value.clamp(0.0, 1.0);
                        final dy = (1.0 - t) * 28.0;
                        final scale = 0.965 + 0.035 * t;
                        final opacity = (t * 1.35).clamp(0.0, 1.0);
                        return Transform.translate(
                          offset: Offset(0, dy),
                          child: Transform.scale(
                            scale: scale,
                            alignment: Alignment.topCenter,
                            child: Opacity(
                              opacity: opacity,
                              child: child,
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ),
      ],
    );
  }
}
