import 'dart:async';
import 'dart:ui' show FrameTiming;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import '../../core/settings/app_settings.dart';
import '../../core/theme/argon_theme.dart';
import '../../core/theme/argon_typography.dart';

/// Responsive 10-foot sizing metrics for 1080p, 4K, and 2.0x-DPR Android TV surfaces.
/// Ensures >= 24sp body text at 1920x1080 (and scaled proportionally on 4K & 960x540dp)
/// with overscan-safe margins and optional Large Text accessibility scaling.
class TvMetrics {
  final double scale;
  final double overscanX;
  final double overscanY;
  final double bodyFontSize;
  final double titleFontSize;
  final double captionFontSize;
  final double shelfTitleSize;
  final double heroTitleSize;
  final double railWidth;
  final double railCollapsedWidth;
  final double cardWidth;
  final double cardHeight;

  const TvMetrics({
    required this.scale,
    required this.overscanX,
    required this.overscanY,
    required this.bodyFontSize,
    required this.titleFontSize,
    required this.captionFontSize,
    required this.shelfTitleSize,
    required this.heroTitleSize,
    required this.railWidth,
    required this.railCollapsedWidth,
    required this.cardWidth,
    required this.cardHeight,
  });

  factory TvMetrics.fromSize(Size size, {bool largeText = false}) {
    final w = size.width;
    final textBoost = largeText ? 1.16 : 1.0;

    if (w >= 3200) {
      // 4K 10-foot layout (3840x2160 @ 1.0 DPR)
      return TvMetrics(
        scale: 1.4,
        overscanX: 96,
        overscanY: 56,
        bodyFontSize: 32 * textBoost,
        titleFontSize: 28 * textBoost,
        captionFontSize: 22 * textBoost,
        shelfTitleSize: 42 * textBoost,
        heroTitleSize: 60 * textBoost,
        railWidth: 312,
        railCollapsedWidth: 108,
        cardWidth: 288,
        cardHeight: 382,
      );
    }
    if (w >= 1400) {
      // Standard 1080p 10-foot TV layout (1920x1080 @ 1.0 DPR)
      return TvMetrics(
        scale: 1.0,
        overscanX: 52,
        overscanY: 32,
        bodyFontSize: 24 * textBoost,
        titleFontSize: 21 * textBoost,
        captionFontSize: 17 * textBoost,
        shelfTitleSize: 30 * textBoost,
        heroTitleSize: 42 * textBoost,
        railWidth: 248,
        railCollapsedWidth: 86,
        cardWidth: 204,
        cardHeight: 274,
      );
    }
    // 960x540dp (standard 1080p Android TV at 2.0x DPR -> 1dp = 2px)
    return TvMetrics(
      scale: 0.78,
      overscanX: 28,
      overscanY: 16,
      bodyFontSize: 16 * textBoost,
      titleFontSize: 14.5 * textBoost,
      captionFontSize: 12.5 * textBoost,
      shelfTitleSize: 20 * textBoost,
      heroTitleSize: 27 * textBoost,
      railWidth: 214,
      railCollapsedWidth: 74,
      cardWidth: 148,
      cardHeight: 196,
    );
  }

  EdgeInsets get stagePadding =>
      EdgeInsets.symmetric(horizontal: overscanX, vertical: overscanY);

  /// Target artwork decode resolution matched to card pixel size (never 4K for small cards).
  int get cardDecodePx => (cardWidth * 1.5).round().clamp(220, 480);
}

/// Remembers last focused item per horizontal row and per screen so returning via Back
/// or moving vertically across rows restores focus smoothly with zero focus traps.
class TvFocusMemory {
  final Map<String, int> _rowIndex = {};
  final Map<String, String> _screenRow = {};

  int rowIndex(String rowId) => _rowIndex[rowId] ?? 0;

  void recordRowFocus(String screenId, String rowId, int index) {
    _rowIndex[rowId] = index;
    _screenRow[screenId] = rowId;
  }

  String? lastRowForScreen(String screenId) => _screenRow[screenId];

  void clear() {
    _rowIndex.clear();
    _screenRow.clear();
  }
}

/// Adaptive TV effect quality controller that monitors Flutter frame timings and steps
/// down non-essential motion effects (parallax tilt, kinetic internal scale) on weak TV
/// GPUs so frame rate stays steady (>= 30fps minimum, 60fps on capable boxes).
enum TvEffectQuality { high, medium, low }

class TvAdaptiveQualityController extends ChangeNotifier {
  TvEffectQuality _quality = TvEffectQuality.high;
  bool _attached = false;
  bool _paused = false;
  int _slowFrameStreak = 0;
  int _fastFrameStreak = 0;

  TvEffectQuality get quality => _quality;
  bool get allowParallax => _quality == TvEffectQuality.high && !AppSettings().reduceMotion;
  double get kineticResolutionScale => switch (_quality) {
        TvEffectQuality.high => 1.0,
        TvEffectQuality.medium => 0.78,
        TvEffectQuality.low => 0.58,
      };
  int get effectiveFpsCap {
    final userCap = AppSettings().tvKineticFpsCap;
    if (_quality == TvEffectQuality.low) return 24;
    if (_quality == TvEffectQuality.medium) return 30;
    return userCap;
  }

  void attach() {
    if (_attached) return;
    _attached = true;
    SchedulerBinding.instance.addTimingsCallback(_onTimings);
  }

  void setPaused(bool paused) {
    _paused = paused;
  }

  void _onTimings(List<FrameTiming> timings) {
    if (_paused || timings.isEmpty) return;
    double avgMs = 0;
    for (final t in timings) {
      avgMs += t.totalSpan.inMicroseconds / 1000.0;
    }
    avgMs /= timings.length;

    if (avgMs > 28.0) {
      _slowFrameStreak++;
      _fastFrameStreak = 0;
      if (_slowFrameStreak >= 4) {
        _slowFrameStreak = 0;
        if (_quality == TvEffectQuality.high) {
          _quality = TvEffectQuality.medium;
          notifyListeners();
        } else if (_quality == TvEffectQuality.medium) {
          _quality = TvEffectQuality.low;
          notifyListeners();
        }
      }
    } else if (avgMs < 14.0) {
      _fastFrameStreak++;
      _slowFrameStreak = 0;
      if (_fastFrameStreak >= 16 && _quality != TvEffectQuality.high) {
        _fastFrameStreak = 0;
        _quality = _quality == TvEffectQuality.low
            ? TvEffectQuality.medium
            : TvEffectQuality.high;
        notifyListeners();
      }
    }
  }

  @override
  void dispose() {
    if (_attached) {
      SchedulerBinding.instance.removeTimingsCallback(_onTimings);
      _attached = false;
    }
    super.dispose();
  }
}

/// Inherited row focus state so Minimalist rows gently dim unfocused siblings when any
/// card in the row holds D-pad focus.
class TvFocusRowScope extends InheritedWidget {
  final int? focusedIndex;

  const TvFocusRowScope({
    super.key,
    required this.focusedIndex,
    required super.child,
  });

  static TvFocusRowScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<TvFocusRowScope>();

  @override
  bool updateShouldNotify(TvFocusRowScope oldWidget) =>
      focusedIndex != oldWidget.focusedIndex;
}

/// D-pad / Remote-optimized focusable tile supporting:
/// - Minimalist focus style (spring scale, soft shadow, subtle parallax tilt, dimmed neighbours)
/// - Editorial Studio focus style (crisp ink border frame, bottom accent rule, subtle lift)
/// - High-contrast accessibility outline + TalkBack Semantics
/// - OK/Enter/Select activation + long-press / Menu-key context menu
/// - Automatic smooth scroll-into-view without live blur on lists
class TvFocusableTile extends StatefulWidget {
  final Widget child;
  final VoidCallback onPressed;
  final VoidCallback? onLongPress;
  final Color accent;
  final Color backgroundColor;
  final BorderRadius borderRadius;
  final bool selected;
  final bool autofocus;
  final FocusNode? focusNode;
  final ValueChanged<bool>? onFocusChange;
  final String? semanticLabel;
  final String? tvStyle; // 'minimalist' | 'editorial_studio' (defaults to AppSettings)
  final int? rowIndex;
  final bool enableParallax;
  final bool highContrast;

  const TvFocusableTile({
    super.key,
    required this.child,
    required this.onPressed,
    this.onLongPress,
    required this.accent,
    required this.backgroundColor,
    required this.borderRadius,
    this.selected = false,
    this.autofocus = false,
    this.focusNode,
    this.onFocusChange,
    this.semanticLabel,
    this.tvStyle,
    this.rowIndex,
    this.enableParallax = true,
    this.highContrast = false,
  });

  @override
  State<TvFocusableTile> createState() => _TvFocusableTileState();
}

class _TvFocusableTileState extends State<TvFocusableTile> {
  bool _focused = false;
  Timer? _longPressTimer;
  bool _longPressTriggered = false;
  FocusNode? _ownedFocusNode;

  FocusNode get _focusNode =>
      widget.focusNode ?? (_ownedFocusNode ??= FocusNode());

  @override
  void dispose() {
    _longPressTimer?.cancel();
    _ownedFocusNode?.dispose();
    super.dispose();
  }

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    final key = event.logicalKey;
    final isSelect = key == LogicalKeyboardKey.select ||
        key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter ||
        key == LogicalKeyboardKey.space ||
        key == LogicalKeyboardKey.gameButtonA;

    if (widget.onLongPress != null &&
        event is KeyDownEvent &&
        (key == LogicalKeyboardKey.contextMenu ||
            key == LogicalKeyboardKey.keyM ||
            key == LogicalKeyboardKey.info)) {
      widget.onLongPress!();
      return KeyEventResult.handled;
    }

    if (isSelect) {
      if (event is KeyDownEvent) {
        _longPressTriggered = false;
        _longPressTimer?.cancel();
        if (widget.onLongPress != null) {
          _longPressTimer = Timer(const Duration(milliseconds: 520), () {
            if (mounted && _focused) {
              _longPressTriggered = true;
              widget.onLongPress!();
            }
          });
        }
        return KeyEventResult.handled;
      }
      if (event is KeyRepeatEvent) {
        return KeyEventResult.handled;
      }
      if (event is KeyUpEvent) {
        _longPressTimer?.cancel();
        if (!_longPressTriggered) {
          widget.onPressed();
        }
        _longPressTriggered = false;
        return KeyEventResult.handled;
      }
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final settings = AppSettings();
    final theme = ArgonTheme.of(context);
    final reduceMotion = settings.reduceMotion;
    final isEditorial = (widget.tvStyle ?? settings.tvInterfaceMode) == 'editorial_studio';
    final isHighContrast = widget.highContrast || settings.tvHighContrast;

    final rowScope = TvFocusRowScope.maybeOf(context);
    final bool dimAsNeighbour = !isEditorial &&
        !_focused &&
        widget.rowIndex != null &&
        rowScope?.focusedIndex != null &&
        rowScope!.focusedIndex != widget.rowIndex;

    final double targetScale = reduceMotion
        ? 1.0
        : (_focused ? (isEditorial ? 1.028 : 1.052) : 1.0);
    final animDur = reduceMotion
        ? Duration.zero
        : Duration(milliseconds: isEditorial ? 130 : 180);
    final animCurve = isEditorial ? Curves.easeOutCubic : Curves.easeOutBack;

    // Subtle 3D parallax lift in Minimalist mode on focused card
    Matrix4 transform = Matrix4.identity();
    if (_focused && !reduceMotion && !isEditorial && widget.enableParallax) {
      transform = Matrix4.identity()
        ..setEntry(3, 2, 0.0007)
        ..rotateX(-0.02)
        ..rotateY(0.012);
    }

    // Crisp, unmistakable focus ring that never blends into colored cards or
    // looks like an unfocused "selected" item.
    final Color highVisRing = isHighContrast
        ? (theme.isLight ? Colors.black : Colors.white)
        : (theme.isLight
            ? (Color.lerp(widget.accent, Colors.black, 0.35) ?? widget.accent)
            : (Color.lerp(widget.accent, Colors.white, 0.65) ?? Colors.white));

    final borderColor = _focused
        ? highVisRing
        : (widget.selected
            ? widget.accent.withValues(alpha: 0.32)
            : (isHighContrast
                ? Colors.white.withValues(alpha: 0.28)
                : Colors.transparent));
    final borderWidth = _focused
        ? (isHighContrast ? 3.8 : (isEditorial ? 2.8 : 3.0))
        : (widget.selected ? 1.0 : 1.0);

    final shadows = _focused && !reduceMotion
        ? [
            BoxShadow(
              color: (isEditorial ? Colors.black : widget.accent)
                  .withValues(alpha: isEditorial ? 0.38 : 0.34),
              blurRadius: isEditorial ? 16 : 24,
              spreadRadius: isEditorial ? 0 : 1.5,
              offset: const Offset(0, 8),
            ),
          ]
        : const <BoxShadow>[];

    final effectiveRadius = isEditorial
        ? BorderRadius.circular(
            (widget.borderRadius.topLeft.x * 0.45).clamp(4.0, 10.0),
          )
        : widget.borderRadius;

    Widget tile = RepaintBoundary(
      child: AnimatedOpacity(
        opacity: dimAsNeighbour ? 0.72 : 1.0,
        duration: reduceMotion ? Duration.zero : const Duration(milliseconds: 160),
        child: AnimatedScale(
          scale: targetScale,
          duration: animDur,
          curve: animCurve,
          child: AnimatedContainer(
            duration: reduceMotion ? Duration.zero : const Duration(milliseconds: 150),
            curve: Curves.easeOutCubic,
            transform: transform,
            transformAlignment: Alignment.center,
            decoration: BoxDecoration(
              color: widget.backgroundColor,
              borderRadius: effectiveRadius,
              border: Border.all(color: borderColor, width: borderWidth),
              boxShadow: shadows,
            ),
            child: ClipRRect(
              borderRadius: effectiveRadius,
              child: Stack(
                children: [
                  Material(
                    color: Colors.transparent,
                    child: InkWell(
                      canRequestFocus: false,
                      excludeFromSemantics: true,
                      borderRadius: effectiveRadius,
                      onTap: widget.onPressed,
                      onLongPress: widget.onLongPress,
                      child: widget.child,
                    ),
                  ),
                  if (_focused && !isEditorial)
                    Positioned.fill(
                      child: IgnorePointer(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            borderRadius: effectiveRadius,
                            color: Colors.white.withValues(alpha: theme.isLight ? 0.04 : 0.05),
                          ),
                        ),
                      ),
                    ),
                  // Editorial Studio crisp bottom accent rule on focus
                  if (isEditorial && _focused)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: Container(
                        height: 3.5,
                        color: isHighContrast ? Colors.white : widget.accent,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    tile = Focus(
      focusNode: _focusNode,
      autofocus: widget.autofocus,
      onKeyEvent: _handleKeyEvent,
      onFocusChange: (focused) {
        if (!mounted) return;
        setState(() => _focused = focused);
        if (!focused) _longPressTimer?.cancel();
        widget.onFocusChange?.call(focused);
        if (focused) {
          Scrollable.ensureVisible(
            context,
            alignment: 0.40,
            duration: reduceMotion
                ? Duration.zero
                : const Duration(milliseconds: 160),
            curve: Curves.easeOutCubic,
          );
        }
      },
      child: tile,
    );

    if (widget.semanticLabel != null && widget.semanticLabel!.isNotEmpty) {
      return Semantics(
        button: true,
        selected: widget.selected,
        focused: _focused,
        label: widget.semanticLabel,
        child: tile,
      );
    }
    return tile;
  }
}

/// Editorial / Minimalist section header for TV shelves.
class TvShelfHeader extends StatelessWidget {
  final String title;
  final String? eyebrow;
  final String? issueNumber;
  final Color color;
  final Color? accentColor;
  final double fontSize;
  final bool editorial;

  const TvShelfHeader({
    super.key,
    required this.title,
    this.eyebrow,
    this.issueNumber,
    required this.color,
    this.accentColor,
    this.fontSize = 26,
    this.editorial = false,
  });

  @override
  Widget build(BuildContext context) {
    if (editorial) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (issueNumber != null && issueNumber!.isNotEmpty) ...[
                Text(
                  issueNumber!,
                  style: TextStyle(
                    fontFamily: ArgonTypography.displayFontFamily,
                    fontSize: (fontSize * 0.65).clamp(15.0, 26.0),
                    fontWeight: FontWeight.w700,
                    fontStyle: FontStyle.italic,
                    color: accentColor ?? color.withValues(alpha: 0.7),
                  ),
                ),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: ArgonTypography.displayFontFamily,
                    fontSize: fontSize * 1.06,
                    fontWeight: FontWeight.w800,
                    color: color,
                    letterSpacing: -0.4,
                  ),
                ),
              ),
              if (eyebrow != null && eyebrow!.isNotEmpty)
                Text(
                  eyebrow!.toUpperCase(),
                  style: TextStyle(
                    fontFamily: ArgonTypography.fontFamily,
                    fontSize: (fontSize * 0.45).clamp(12.0, 18.0),
                    fontWeight: FontWeight.w700,
                    letterSpacing: 2.0,
                    color: (accentColor ?? color).withValues(alpha: 0.75),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Container(
            height: 1.2,
            color: color.withValues(alpha: 0.16),
          ),
        ],
      );
    }

    return Row(
      children: [
        Expanded(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: ArgonTypography.fontFamily,
              fontSize: fontSize,
              fontWeight: FontWeight.w800,
              color: color,
              letterSpacing: -0.4,
            ),
          ),
        ),
        if (eyebrow != null && eyebrow!.isNotEmpty)
          Text(
            eyebrow!,
            style: TextStyle(
              fontFamily: ArgonTypography.fontFamily,
              fontSize: (fontSize * 0.56).clamp(13.0, 22.0),
              fontWeight: FontWeight.w600,
              color: color.withValues(alpha: 0.55),
            ),
          ),
      ],
    );
  }
}

/// Skeleton loading row with zero layout shift while Home / Explore / Library loads.
class TvSkeletonRow extends StatelessWidget {
  final ArgonThemeData theme;
  final TvMetrics metrics;
  final int count;

  const TvSkeletonRow({
    super.key,
    required this.theme,
    required this.metrics,
    this.count = 5,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: metrics.cardHeight,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: count,
        separatorBuilder: (_, _) => const SizedBox(width: 20),
        itemBuilder: (_, _) => Container(
          width: metrics.cardWidth,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: theme.surfaceCard.withValues(alpha: 0.6),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: theme.borderSubtle),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Container(
                  decoration: BoxDecoration(
                    color: theme.textPrimary.withValues(alpha: 0.06),
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Container(
                height: 14,
                width: metrics.cardWidth * 0.72,
                decoration: BoxDecoration(
                  color: theme.textPrimary.withValues(alpha: 0.09),
                  borderRadius: BorderRadius.circular(6),
                ),
              ),
              const SizedBox(height: 6),
              Container(
                height: 11,
                width: metrics.cardWidth * 0.48,
                decoration: BoxDecoration(
                  color: theme.textPrimary.withValues(alpha: 0.05),
                  borderRadius: BorderRadius.circular(6),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Real empty / error state with a large focus-friendly Retry button.
class TvEmptyErrorState extends StatelessWidget {
  final ArgonThemeData theme;
  final TvMetrics metrics;
  final IconData icon;
  final String title;
  final String message;
  final String retryLabel;
  final VoidCallback? onRetry;

  const TvEmptyErrorState({
    super.key,
    required this.theme,
    required this.metrics,
    required this.icon,
    required this.title,
    required this.message,
    this.retryLabel = 'Retry',
    this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        constraints: const BoxConstraints(maxWidth: 620),
        padding: const EdgeInsets.all(32),
        decoration: BoxDecoration(
          color: theme.surfaceCard,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: theme.borderLight),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 52, color: theme.accent),
            const SizedBox(height: 16),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: theme.textPrimary,
                fontSize: metrics.shelfTitleSize,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: theme.textSecondary,
                fontSize: metrics.bodyFontSize * 0.85,
                height: 1.4,
              ),
            ),
            if (onRetry != null) ...[
              const SizedBox(height: 22),
              TvFocusableTile(
                autofocus: true,
                accent: theme.accent,
                backgroundColor: theme.accent,
                borderRadius: BorderRadius.circular(24),
                onPressed: onRetry!,
                semanticLabel: retryLabel,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 14),
                  child: Text(
                    retryLabel,
                    style: TextStyle(
                      color: theme.playButtonForeground,
                      fontSize: metrics.titleFontSize,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Descriptor for an action in a D-pad-navigable TV context menu (long-press OK or Menu key).
class TvContextAction {
  final IconData icon;
  final String label;
  final VoidCallback onSelected;

  const TvContextAction({
    required this.icon,
    required this.label,
    required this.onSelected,
  });
}

/// D-pad-navigable context menu modal triggered by long-pressing OK/Enter or pressing Menu.
Future<void> showTvContextMenu(
  BuildContext context, {
  required ArgonThemeData theme,
  required TvMetrics metrics,
  required String title,
  String? subtitle,
  required List<TvContextAction> actions,
}) {
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.72),
    builder: (ctx) => Center(
      child: Material(
        color: Colors.transparent,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 540),
          padding: const EdgeInsets.all(28),
          decoration: BoxDecoration(
            color: theme.backgroundSecondary,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: theme.borderLight, width: 1.5),
          ),
          child: FocusTraversalGroup(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: theme.textPrimary,
                    fontSize: metrics.shelfTitleSize,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                if (subtitle != null && subtitle.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: theme.textSecondary,
                      fontSize: metrics.bodyFontSize * 0.8,
                    ),
                  ),
                ],
                const SizedBox(height: 18),
                ...actions.asMap().entries.map((entry) {
                  final idx = entry.key;
                  final action = entry.value;
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: TvFocusableTile(
                      autofocus: idx == 0,
                      accent: theme.accent,
                      backgroundColor: theme.surfaceCard,
                      borderRadius: BorderRadius.circular(14),
                      semanticLabel: action.label,
                      onPressed: () {
                        Navigator.of(ctx).pop();
                        action.onSelected();
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 14,
                        ),
                        child: Row(
                          children: [
                            Icon(action.icon, color: theme.accent, size: 24),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Text(
                                action.label,
                                style: TextStyle(
                                  color: theme.textPrimary,
                                  fontSize: metrics.bodyFontSize * 0.86,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                }),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
