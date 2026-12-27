import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../core/settings/app_settings.dart';
import '../../../core/theme/argon_theme.dart';
import '../../../core/theme/argon_typography.dart';
import '../../../domain/models/music_models.dart';
import '../../controllers/player_controller.dart';

/// Metadata describing a configured track-row swipe action.
class TrackSwipeActionSpec {
  final String action;
  final String shortLabel;
  final IconData icon;
  final Color tint;

  const TrackSwipeActionSpec({
    required this.action,
    required this.shortLabel,
    required this.icon,
    required this.tint,
  });

  bool get isOff => action == 'Off' || action.trim().isEmpty;

  static TrackSwipeActionSpec resolve(String action, ArgonThemeData theme) {
    final lower = action.toLowerCase();
    if (lower == 'off' || lower.isEmpty) {
      return TrackSwipeActionSpec(
        action: 'Off',
        shortLabel: 'Off',
        icon: Icons.block_rounded,
        tint: theme.textMuted,
      );
    }
    if (lower.contains('next')) {
      return TrackSwipeActionSpec(
        action: action,
        shortLabel: 'Play Next',
        icon: Icons.playlist_play_rounded,
        tint: theme.accent,
      );
    }
    if (lower.contains('queue')) {
      return TrackSwipeActionSpec(
        action: action,
        shortLabel: 'Add to Queue',
        icon: Icons.queue_music_rounded,
        tint: const Color(0xFF2EA88A),
      );
    }
    if (lower.contains('like')) {
      return TrackSwipeActionSpec(
        action: action,
        shortLabel: 'Like Song',
        icon: Icons.favorite_rounded,
        tint: const Color(0xFFE0526F),
      );
    }
    return TrackSwipeActionSpec(
      action: action,
      shortLabel: 'Library',
      icon: Icons.library_add_rounded,
      tint: theme.accent,
    );
  }
}

/// Wraps any track row with configurable left/right swipe actions driven by
/// `AppSettings().swipeRightAction` and `AppSettings().swipeLeftAction`.
///
/// Uses spring-back confirmation (`confirmDismiss` -> `false`) so the row
/// never disappears unexpectedly while still giving crisp tactile feedback.
class SwipeableTrackRow extends StatelessWidget {
  final Track track;
  final PlayerController controller;
  final Widget child;
  final BorderRadius borderRadius;
  final EdgeInsetsGeometry? backgroundMargin;

  const SwipeableTrackRow({
    super.key,
    required this.track,
    required this.controller,
    required this.child,
    this.borderRadius = const BorderRadius.all(Radius.circular(12)),
    this.backgroundMargin,
  });

  static void executeAction(
    BuildContext context, {
    required String action,
    required Track track,
    required PlayerController controller,
  }) {
    final lower = action.toLowerCase();
    if (lower == 'off' || lower.isEmpty) return;

    HapticFeedback.mediumImpact();
    String toast;

    if (lower.contains('next')) {
      controller.playNext(track);
      toast = 'Playing "${track.title}" next';
    } else if (lower.contains('queue')) {
      controller.addToQueue(track);
      toast = 'Added "${track.title}" to queue';
    } else if (lower.contains('like')) {
      final wasLiked = controller.isTrackLikedSync(track.id);
      controller.toggleLikeTrack(track);
      toast = wasLiked
          ? 'Removed "${track.title}" from Liked Songs'
          : 'Liked "${track.title}"';
    } else {
      final wasLiked = controller.isTrackLikedSync(track.id);
      controller.toggleLikeTrack(track);
      toast = wasLiked
          ? 'Removed "${track.title}" from Library'
          : 'Saved "${track.title}" to Library';
    }

    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger != null) {
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            toast,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontFamily: ArgonTypography.fontFamily,
              fontWeight: FontWeight.w600,
              fontSize: 13,
            ),
          ),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(milliseconds: 1700),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = AppSettings();
    final theme = ArgonTheme.of(context);

    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) {
        final rightSpec = TrackSwipeActionSpec.resolve(settings.swipeRightAction, theme);
        final leftSpec = TrackSwipeActionSpec.resolve(settings.swipeLeftAction, theme);

        if (rightSpec.isOff && leftSpec.isOff) {
          return child;
        }

        final DismissDirection direction;
        if (!rightSpec.isOff && !leftSpec.isOff) {
          direction = DismissDirection.horizontal;
        } else if (!rightSpec.isOff) {
          direction = DismissDirection.startToEnd;
        } else {
          direction = DismissDirection.endToStart;
        }

        return Dismissible(
          key: ValueKey('swipe_track_${track.id}_${key ?? ''}'),
          direction: direction,
          dismissThresholds: const {
            DismissDirection.startToEnd: 0.26,
            DismissDirection.endToStart: 0.26,
          },
          movementDuration: const Duration(milliseconds: 220),
          background: _SwipeRevealBackdrop(
            spec: rightSpec,
            alignment: Alignment.centerLeft,
            borderRadius: borderRadius,
            margin: backgroundMargin,
            theme: theme,
          ),
          secondaryBackground: _SwipeRevealBackdrop(
            spec: leftSpec,
            alignment: Alignment.centerRight,
            borderRadius: borderRadius,
            margin: backgroundMargin,
            theme: theme,
          ),
          confirmDismiss: (dir) async {
            final chosen = dir == DismissDirection.startToEnd
                ? settings.swipeRightAction
                : settings.swipeLeftAction;
            executeAction(
              context,
              action: chosen,
              track: track,
              controller: controller,
            );
            return false;
          },
          child: child,
        );
      },
    );
  }
}

class _SwipeRevealBackdrop extends StatelessWidget {
  final TrackSwipeActionSpec spec;
  final Alignment alignment;
  final BorderRadius borderRadius;
  final EdgeInsetsGeometry? margin;
  final ArgonThemeData theme;

  const _SwipeRevealBackdrop({
    required this.spec,
    required this.alignment,
    required this.borderRadius,
    required this.margin,
    required this.theme,
  });

  @override
  Widget build(BuildContext context) {
    final isLeft = alignment == Alignment.centerLeft;
    return Container(
      margin: margin,
      padding: const EdgeInsets.symmetric(horizontal: 18),
      alignment: alignment,
      decoration: BoxDecoration(
        color: spec.tint.withValues(alpha: theme.isLight ? 0.16 : 0.22),
        borderRadius: borderRadius,
        border: Border.all(
          color: spec.tint.withValues(alpha: 0.36),
          width: 1,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!isLeft) ...[
            Text(
              spec.shortLabel,
              style: TextStyle(
                fontFamily: ArgonTypography.fontFamily,
                color: theme.textPrimary,
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.1,
              ),
            ),
            const SizedBox(width: 8),
          ],
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              color: spec.tint,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(
              spec.icon,
              size: 16,
              color: spec.tint.computeLuminance() > 0.55
                  ? const Color(0xFF0E1014)
                  : Colors.white,
            ),
          ),
          if (isLeft) ...[
            const SizedBox(width: 8),
            Text(
              spec.shortLabel,
              style: TextStyle(
                fontFamily: ArgonTypography.fontFamily,
                color: theme.textPrimary,
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.1,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
