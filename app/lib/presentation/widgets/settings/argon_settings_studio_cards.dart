import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import '../../../core/settings/app_settings.dart';
import '../../../core/theme/argon_motion.dart';
import '../../../core/theme/argon_theme.dart';
import '../../../core/theme/argon_typography.dart';
import '../../../core/widgets/argon_motion_widgets.dart';
import '../../../core/widgets/argon_pill_switch.dart';
import '../../../core/widgets/glass_container.dart';
import '../../../domain/audio_engine/spatial_audio_service.dart';
import '../../../domain/downloads/download_manager.dart';
import '../../controllers/player_controller.dart';
import '../common/swipeable_track_row.dart';
import '../player/audio_device_picker_sheet.dart';
import 'equalizer_sheet.dart';
import '../audio_engine/spatial_audio_sheet.dart';

// ---------------------------------------------------------------------------
// 1. ARGON STUDIO AUDIO QUICK-LAUNCH DECK
// ---------------------------------------------------------------------------

class ArgonAudioSpotlightDeck extends StatelessWidget {
  final PlayerController controller;
  final VoidCallback? onOpenAudioQuality;
  final VoidCallback? onOpenTransition;

  const ArgonAudioSpotlightDeck({
    super.key,
    required this.controller,
    this.onOpenAudioQuality,
    this.onOpenTransition,
  });

  @override
  Widget build(BuildContext context) {
    final settings = AppSettings();
    final theme = ArgonTheme.of(context);
    final eqActive = settings.eqGains.any((g) => g.abs() > 0.05);
    final spatialOn = SpatialAudioService.instance.settings.isEnabled;
    final fxCount = (spatialOn ? 1 : 0) + (settings.eightDAudio ? 1 : 0);
    final qualityLabel = settings.wiFiQuality.name.toUpperCase();
    final crossfadeOn = settings.crossfadeDurationSec > 0.1;
    final transitionLabel = crossfadeOn
        ? 'Crossfade ${settings.crossfadeDurationSec.round()}s'
        : 'Gapless';
    final passLabel = settings.bitPerfectEnabled
        ? 'Direct Bit-Perfect'
        : controller.activeAudioDeviceName;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Top 2-column DSP launch tiles (original Argon glass surface)
        Row(
          children: [
            Expanded(
              child: _ArgonAudioPrimaryTile(
                key: const Key('spotlight_equalizer_card'),
                icon: Icons.equalizer_rounded,
                title: 'Equalizer',
                status: eqActive ? settings.eqPreset : 'Flat',
                isActive: eqActive,
                onTap: () => showEqualizerSheet(context, controller),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _ArgonAudioPrimaryTile(
                key: const Key('spotlight_audio_effect_card'),
                icon: Icons.surround_sound_rounded,
                title: 'Audio Effect',
                status: fxCount > 0 ? '$fxCount Active' : 'Off',
                isActive: fxCount > 0,
                onTap: () => SpatialAudioSheet.show(context, controller: controller),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        // Grouped compact audio chain strip
        GlassContainer(
          useBackdropFilter: false,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          borderRadius: ArgonRadii.radiusLg,
          child: Column(
            children: [
              _ArgonAudioRailRow(
                key: const Key('spotlight_audio_quality_card'),
                icon: Icons.graphic_eq_rounded,
                title: 'Audio Quality',
                value: qualityLabel,
                isHighlighted: true,
                onTap: onOpenAudioQuality ?? () {},
              ),
              Divider(color: theme.dividerColor, height: 1),
              _ArgonAudioRailRow(
                key: const Key('spotlight_transition_card'),
                icon: Icons.compare_arrows_rounded,
                title: 'Transition',
                value: transitionLabel,
                isHighlighted: crossfadeOn,
                onTap: onOpenTransition ?? () {},
              ),
              Divider(color: theme.dividerColor, height: 1),
              _ArgonAudioRailRow(
                key: const Key('spotlight_audio_pass_card'),
                icon: Icons.usb_rounded,
                title: 'Audio Pass',
                value: passLabel,
                isHighlighted: settings.bitPerfectEnabled,
                onTap: () => AudioOutputDeviceSheet.show(context, controller: controller),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ArgonAudioPrimaryTile extends StatefulWidget {
  final IconData icon;
  final String title;
  final String status;
  final bool isActive;
  final VoidCallback onTap;

  const _ArgonAudioPrimaryTile({
    super.key,
    required this.icon,
    required this.title,
    required this.status,
    required this.isActive,
    required this.onTap,
  });

  @override
  State<_ArgonAudioPrimaryTile> createState() => _ArgonAudioPrimaryTileState();
}

class _ArgonAudioPrimaryTileState extends State<_ArgonAudioPrimaryTile> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = ArgonTheme.of(context);
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: PressableScale(
        onPressed: () {
          HapticFeedback.selectionClick();
          widget.onTap();
        },
        child: AnimatedContainer(
          duration: ArgonMotion.getDuration(
            const Duration(milliseconds: 200),
            AppSettings().reduceMotion,
          ),
          curve: ArgonMotion.outExpo,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: _hovered
                ? Color.lerp(theme.surfaceCard, theme.accent, 0.08)
                : theme.surfaceCard,
            borderRadius: ArgonRadii.radiusLg,
            border: Border.all(
              color: _hovered
                  ? theme.accent.withValues(alpha: 0.45)
                  : (widget.isActive
                      ? theme.accent.withValues(alpha: 0.30)
                      : theme.borderSubtle),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: widget.isActive
                          ? theme.accent.withValues(alpha: 0.16)
                          : theme.textPrimary.withValues(alpha: 0.06),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                      widget.icon,
                      size: 18,
                      color: widget.isActive ? theme.accent : theme.textSecondary,
                    ),
                  ),
                  const Spacer(),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: widget.isActive
                          ? theme.accent.withValues(alpha: 0.15)
                          : theme.textPrimary.withValues(alpha: 0.05),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      widget.status,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: ArgonTypography.fontFamily,
                        color: widget.isActive ? theme.accent : theme.textMuted,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Text(
                widget.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: ArgonTypography.fontFamily,
                  color: theme.textPrimary,
                  fontSize: 15.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.2,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ArgonAudioRailRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String value;
  final bool isHighlighted;
  final VoidCallback onTap;

  const _ArgonAudioRailRow({
    super.key,
    required this.icon,
    required this.title,
    required this.value,
    required this.isHighlighted,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = ArgonTheme.of(context);
    return InkWell(
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 12),
        child: Row(
          children: [
            Icon(
              icon,
              size: 18,
              color: isHighlighted ? theme.accent : theme.textSecondary,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                title,
                style: TextStyle(
                  fontFamily: ArgonTypography.fontFamily,
                  color: theme.textPrimary,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Flexible(
              child: Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: ArgonTypography.fontFamily,
                  color: isHighlighted ? theme.accent : theme.textSecondary,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: 4),
            Icon(Icons.chevron_right_rounded, size: 18, color: theme.textMuted),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 2. ORIGINAL ARGON LYRICS PROVIDERS WATERFALL LIST (Reorder + Up/Down + Toggle)
// ---------------------------------------------------------------------------

class ArgonLyricsProvidersDeck extends StatelessWidget {
  final PlayerController controller;

  const ArgonLyricsProvidersDeck({super.key, required this.controller});

  static String _formatTag(String name) {
    switch (name) {
      case 'YouLyPlus':
      case 'LyricsPlus':
      case 'Apple Music':
        return 'Word Synced';
      case 'LRCLIB':
        return 'Line / Word Synced';
      case 'Streaming Captions':
        return 'Timed Subtitles';
      case 'Streaming Lyrics':
        return 'Catalog';
      case 'Embedded/LRC':
        return 'Local LRC';
      case 'Genius':
        return 'Plain Text';
      default:
        return 'Synced';
    }
  }

  static String _displayLabel(String key) {
    switch (key) {
      case 'Apple Music':
        return 'Synced Word Lyrics';
      case 'OpenLyrics':
        return 'Community Lyrics';
      case 'YouLyPlus':
        return 'Argon Word Sync';
      case 'LyricsPlus':
        return 'Argon Lyrics Plus';
      case 'LRCLIB':
        return 'LRCLIB';
      default:
        return key;
    }
  }

  void _moveProvider(AppSettings settings, List<String> order, int from, int to) {
    if (to < 0 || to >= order.length) return;
    HapticFeedback.selectionClick();
    final updated = List<String>.from(order);
    final item = updated.removeAt(from);
    updated.insert(to, item);
    settings.setLyricsSourcesOrder(updated);
    controller.reloadLyrics();
  }

  @override
  Widget build(BuildContext context) {
    final settings = AppSettings();
    final theme = ArgonTheme.of(context);
    final order = List<String>.from(settings.lyricsSourcesOrder);
    final activeCount =
        order.where((s) => settings.lyricsSourcesEnabled[s] ?? true).length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Pluggable Ordered Lyrics Providers',
                    style: TextStyle(
                      fontFamily: ArgonTypography.fontFamily,
                      fontWeight: FontWeight.w700,
                      fontSize: 14.5,
                      color: theme.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    'Waterfall search queries enabled sources top-to-bottom until synced lines match',
                    style: TextStyle(
                      fontFamily: ArgonTypography.fontFamily,
                      fontSize: 12,
                      color: theme.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: theme.accent.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: theme.accent.withValues(alpha: 0.3)),
              ),
              child: Text(
                '$activeCount / ${order.length}',
                style: ArgonTypography.timecode.copyWith(
                  color: theme.accent,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        ReorderableListView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          buildDefaultDragHandles: false,
          itemCount: order.length,
          onReorder: (oldIndex, newIndex) {
            HapticFeedback.selectionClick();
            if (newIndex > oldIndex) newIndex--;
            final moved = order.removeAt(oldIndex);
            order.insert(newIndex, moved);
            settings.setLyricsSourcesOrder(order);
            controller.reloadLyrics();
          },
          itemBuilder: (context, idx) {
            final source = order[idx];
            final isEnabled = settings.lyricsSourcesEnabled[source] ?? true;
            final tag = _formatTag(source);

            return Container(
              key: ValueKey('lyrics_prov_$source'),
              margin: const EdgeInsets.only(bottom: 7),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: isEnabled
                    ? theme.textPrimary.withValues(alpha: 0.035)
                    : theme.textPrimary.withValues(alpha: 0.015),
                borderRadius: BorderRadius.circular(11),
                border: Border.all(
                  color: isEnabled
                      ? theme.borderSubtle
                      : theme.borderSubtle.withValues(alpha: 0.45),
                ),
              ),
              child: Row(
                children: [
                  // Original Argon Up / Down priority buttons
                  IconButton(
                    icon: Icon(
                      Icons.arrow_upward_rounded,
                      size: 15,
                      color: idx > 0
                          ? theme.textSecondary
                          : theme.textMuted.withValues(alpha: 0.35),
                    ),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
                    tooltip: 'Move up',
                    onPressed: idx > 0
                        ? () => _moveProvider(settings, order, idx, idx - 1)
                        : null,
                  ),
                  IconButton(
                    icon: Icon(
                      Icons.arrow_downward_rounded,
                      size: 15,
                      color: idx < order.length - 1
                          ? theme.textSecondary
                          : theme.textMuted.withValues(alpha: 0.35),
                    ),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
                    tooltip: 'Move down',
                    onPressed: idx < order.length - 1
                        ? () => _moveProvider(settings, order, idx, idx + 1)
                        : null,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _displayLabel(source),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: ArgonTypography.fontFamily,
                            color: isEnabled ? theme.textPrimary : theme.textMuted,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 1),
                        Text(
                          tag,
                          style: TextStyle(
                            fontFamily: ArgonTypography.fontFamily,
                            color: isEnabled
                                ? theme.accent.withValues(alpha: 0.85)
                                : theme.textMuted,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                  ArgonPillSwitch(
                    value: isEnabled,
                    onChanged: (val) {
                      HapticFeedback.selectionClick();
                      settings.setLyricsSourceEnabled(source, val);
                      controller.reloadLyrics();
                    },
                  ),
                  const SizedBox(width: 4),
                  ReorderableDragStartListener(
                    index: idx,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                      child: Icon(
                        Icons.drag_indicator_rounded,
                        color: theme.textMuted.withValues(alpha: 0.7),
                        size: 18,
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// 2b. ORIGINAL ARGON LYRICS ANIMATION SELECTOR (Lives in Lyrics Settings)
// ---------------------------------------------------------------------------

class ArgonLyricsAnimationPanel extends StatefulWidget {
  const ArgonLyricsAnimationPanel({super.key});

  @override
  State<ArgonLyricsAnimationPanel> createState() => _ArgonLyricsAnimationPanelState();
}

class _ArgonLyricsAnimationPanelState extends State<ArgonLyricsAnimationPanel>
    with SingleTickerProviderStateMixin {
  late final AnimationController _stageCtrl;

  static const _styles = [
    (id: 1, name: 'Soft Glide', desc: 'Balanced scale & smooth tempo'),
    (id: 2, name: 'Spring Lift', desc: 'Lively spring pop on active line'),
    (id: 3, name: 'Stage Focus', desc: 'High-contrast spotlight depth'),
  ];

  @override
  void initState() {
    super.initState();
    _stageCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 3000),
    );
    if (!AppSettings().reduceMotion) {
      _stageCtrl.repeat();
    }
  }

  @override
  void dispose() {
    _stageCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final settings = AppSettings();
    final theme = ArgonTheme.of(context);
    final selected = settings.lyricsAnimationStyle;
    final blurOthers = settings.blurUnfocusedLyrics && settings.elementBlurEnabled;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Lyrics Stage Animation',
          style: TextStyle(
            fontFamily: ArgonTypography.fontFamily,
            color: theme.textPrimary,
            fontSize: 14,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'Choose how active and surrounding lyric lines move during playback',
          style: TextStyle(
            fontFamily: ArgonTypography.fontFamily,
            color: theme.textSecondary,
            fontSize: 12,
          ),
        ),
        const SizedBox(height: 12),
        // Original Argon full-width live lyrics stage preview
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                theme.accent.withValues(alpha: theme.isLight ? 0.10 : 0.14),
                theme.surfaceElevated.withValues(alpha: 0.75),
              ],
            ),
            border: Border.all(color: theme.borderSubtle),
          ),
          child: AnimatedBuilder(
            animation: _stageCtrl,
            builder: (context, _) {
              final raw = settings.reduceMotion ? 0.5 : _stageCtrl.value;
              final wave = math.sin(raw * math.pi * 2);
              final activeScale = selected == 2
                  ? (1.03 + wave.abs() * 0.04)
                  : (selected == 3 ? 1.04 : 1.02);
              final activeDy = selected == 2 ? (-wave.abs() * 2.5) : 0.0;
              final dimmedAlpha = selected == 3 ? 0.34 : 0.56;
              final blurSigma = blurOthers ? 1.3 : 0.0;

              return Column(
                crossAxisAlignment: settings.lyricsAlignment == 'Left'
                    ? CrossAxisAlignment.start
                    : CrossAxisAlignment.center,
                children: [
                  ImageFiltered(
                    imageFilter: ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
                    child: Text(
                      'Turn down the noise and let the signal breathe',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: ArgonTypography.fontFamily,
                        color: theme.textSecondary.withValues(alpha: dimmedAlpha),
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  const SizedBox(height: 7),
                  Transform.translate(
                    offset: Offset(0, activeDy),
                    child: Transform.scale(
                      scale: activeScale,
                      alignment: settings.lyricsAlignment == 'Left'
                          ? Alignment.centerLeft
                          : Alignment.center,
                      child: Text(
                        'Every chord lands right on the beat',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: ArgonTypography.fontFamily,
                          color: theme.textPrimary,
                          fontSize: 14.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.2,
                          shadows: selected == 3
                              ? [
                                  Shadow(
                                    color: theme.accent.withValues(alpha: 0.5),
                                    blurRadius: 12,
                                  ),
                                ]
                              : null,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 7),
                  ImageFiltered(
                    imageFilter: ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
                    child: Text(
                      'Waiting in the quiet for the chorus to arrive',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: ArgonTypography.fontFamily,
                        color: theme.textSecondary.withValues(alpha: dimmedAlpha),
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
        const SizedBox(height: 10),
        // Direct 3-style selector pills
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: _styles.map((s) {
            final isSelected = selected == s.id;
            return ChoiceChip(
              key: Key('lyrics_anim_style_${s.id}'),
              selected: isSelected,
              showCheckmark: false,
              backgroundColor: theme.surfaceElevated.withValues(alpha: 0.6),
              selectedColor: theme.accent.withValues(alpha: 0.18),
              side: BorderSide(
                color: isSelected
                    ? theme.accent
                    : theme.borderSubtle,
              ),
              label: Text(
                s.name,
                style: TextStyle(
                  fontFamily: ArgonTypography.fontFamily,
                  fontSize: 12,
                  fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                  color: isSelected ? theme.accent : theme.textPrimary,
                ),
              ),
              onSelected: (_) {
                HapticFeedback.selectionClick();
                settings.setLyricsAnimationStyle(s.id);
              },
            );
          }).toList(),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// 3. ORIGINAL ARGON INTERACTIVE TRACK GESTURES SANDBOX (Real Swipe Test)
// ---------------------------------------------------------------------------

class ArgonGestureMotionCards extends StatefulWidget {
  const ArgonGestureMotionCards({super.key});

  @override
  State<ArgonGestureMotionCards> createState() => _ArgonGestureMotionCardsState();
}

class _ArgonGestureMotionCardsState extends State<ArgonGestureMotionCards> {
  String? _lastDemoFeedback;

  static const _actionChoices = [
    (value: 'Add or remove from library', short: 'Library', icon: Icons.library_add_rounded),
    (value: 'Like or unlike song', short: 'Like', icon: Icons.favorite_rounded),
    (value: 'Play next', short: 'Play Next', icon: Icons.playlist_play_rounded),
    (value: 'Add to queue', short: 'Queue', icon: Icons.queue_music_rounded),
    (value: 'Off', short: 'Off', icon: Icons.block_rounded),
  ];

  @override
  Widget build(BuildContext context) {
    final settings = AppSettings();
    final theme = ArgonTheme.of(context);
    final rightSpec = TrackSwipeActionSpec.resolve(settings.swipeRightAction, theme);
    final leftSpec = TrackSwipeActionSpec.resolve(settings.swipeLeftAction, theme);

    final DismissDirection demoDirection;
    if (!rightSpec.isOff && !leftSpec.isOff) {
      demoDirection = DismissDirection.horizontal;
    } else if (!rightSpec.isOff) {
      demoDirection = DismissDirection.startToEnd;
    } else if (!leftSpec.isOff) {
      demoDirection = DismissDirection.endToStart;
    } else {
      demoDirection = DismissDirection.none;
    }

    return GlassContainer(
      useBackdropFilter: false,
      padding: const EdgeInsets.all(20),
      borderRadius: ArgonRadii.radiusLg,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.swipe_rounded, size: 18, color: theme.accent),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Track Swipe Gestures',
                  style: TextStyle(
                    fontFamily: ArgonTypography.fontFamily,
                    color: theme.textPrimary,
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (_lastDemoFeedback != null)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                  decoration: BoxDecoration(
                    color: theme.accent.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    _lastDemoFeedback!,
                    style: TextStyle(
                      fontFamily: ArgonTypography.fontFamily,
                      color: theme.accent,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Swipe any song row in Search, Library, Albums, Artists, or History. Try dragging the sample track below:',
            style: TextStyle(
              fontFamily: ArgonTypography.fontFamily,
              color: theme.textSecondary,
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 14),

          // Live interactive swipe sandbox (actually swipeable!)
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Dismissible(
              key: ValueKey('gesture_sandbox_${settings.swipeRightAction}_${settings.swipeLeftAction}'),
              direction: demoDirection,
              dismissThresholds: const {
                DismissDirection.startToEnd: 0.24,
                DismissDirection.endToStart: 0.24,
              },
              background: _sandboxReveal(rightSpec, Alignment.centerLeft, theme),
              secondaryBackground: _sandboxReveal(leftSpec, Alignment.centerRight, theme),
              confirmDismiss: (dir) async {
                HapticFeedback.mediumImpact();
                final spec = dir == DismissDirection.startToEnd ? rightSpec : leftSpec;
                setState(() => _lastDemoFeedback = 'Triggered: ${spec.shortLabel}');
                return false;
              },
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: theme.surfaceElevated.withValues(alpha: theme.isLight ? 0.85 : 0.72),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: theme.borderSubtle),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            theme.accent.withValues(alpha: 0.85),
                            theme.accent.withValues(alpha: 0.35),
                          ],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        borderRadius: BorderRadius.circular(9),
                      ),
                      child: Icon(
                        Icons.music_note_rounded,
                        color: theme.playButtonForeground,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Midnight Frequency',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: ArgonTypography.fontFamily,
                              color: theme.textPrimary,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            'Swipe right (${rightSpec.shortLabel}) · Swipe left (${leftSpec.shortLabel})',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: ArgonTypography.fontFamily,
                              color: theme.textSecondary,
                              fontSize: 11.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Icon(Icons.swap_horiz_rounded, size: 18, color: theme.textMuted),
                  ],
                ),
              ),
            ),
          ),

          const SizedBox(height: 16),
          _buildDirectionPicker(
            theme: theme,
            label: 'Swipe right',
            arrowIcon: Icons.east_rounded,
            selected: settings.swipeRightAction,
            onSelect: (v) {
              HapticFeedback.selectionClick();
              settings.setSwipeRightAction(v);
              setState(() => _lastDemoFeedback = null);
            },
          ),
          Divider(color: theme.dividerColor, height: 22),
          _buildDirectionPicker(
            theme: theme,
            label: 'Swipe left',
            arrowIcon: Icons.west_rounded,
            selected: settings.swipeLeftAction,
            onSelect: (v) {
              HapticFeedback.selectionClick();
              settings.setSwipeLeftAction(v);
              setState(() => _lastDemoFeedback = null);
            },
          ),
        ],
      ),
    );
  }

  Widget _sandboxReveal(TrackSwipeActionSpec spec, Alignment align, ArgonThemeData theme) {
    final isLeft = align == Alignment.centerLeft;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      alignment: align,
      decoration: BoxDecoration(
        color: spec.tint.withValues(alpha: 0.22),
        borderRadius: BorderRadius.circular(12),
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
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(width: 8),
          ],
          Icon(spec.icon, size: 18, color: spec.tint),
          if (isLeft) ...[
            const SizedBox(width: 8),
            Text(
              spec.shortLabel,
              style: TextStyle(
                fontFamily: ArgonTypography.fontFamily,
                color: theme.textPrimary,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildDirectionPicker({
    required ArgonThemeData theme,
    required String label,
    required IconData arrowIcon,
    required String selected,
    required ValueChanged<String> onSelect,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(arrowIcon, size: 15, color: theme.accent),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontFamily: ArgonTypography.fontFamily,
                color: theme.textPrimary,
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: _actionChoices.map((choice) {
            final isSelected = selected == choice.value;
            return ChoiceChip(
              selected: isSelected,
              showCheckmark: false,
              avatar: Icon(
                choice.icon,
                size: 14,
                color: isSelected ? theme.accent : theme.textSecondary,
              ),
              backgroundColor: theme.surfaceElevated.withValues(alpha: 0.55),
              selectedColor: theme.accent.withValues(alpha: 0.16),
              side: BorderSide(
                color: isSelected ? theme.accent : theme.borderSubtle,
              ),
              label: Text(
                choice.short,
                style: TextStyle(
                  fontFamily: ArgonTypography.fontFamily,
                  fontSize: 12,
                  fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                  color: isSelected ? theme.accent : theme.textPrimary,
                ),
              ),
              onSelected: (_) => onSelect(choice.value),
            );
          }).toList(),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// 4. ORIGINAL ARGON MOTION & SURFACE POLISH PANEL (Appearance Tab)
// ---------------------------------------------------------------------------

class ArgonVisualAnimationDeck extends StatefulWidget {
  const ArgonVisualAnimationDeck({super.key});

  @override
  State<ArgonVisualAnimationDeck> createState() => _ArgonVisualAnimationDeckState();
}

class _ArgonVisualAnimationDeckState extends State<ArgonVisualAnimationDeck>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulseCtrl;

  static const _speedPresets = [
    (label: 'Calm', value: 0.5),
    (label: 'Studio', value: 1.0),
    (label: 'Brisk', value: 1.5),
    (label: 'Fast', value: 2.0),
  ];

  @override
  void initState() {
    super.initState();
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2400),
    );
    if (!AppSettings().reduceMotion) {
      _pulseCtrl.repeat();
    }
  }

  @override
  void dispose() {
    _pulseCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final settings = AppSettings();
    final theme = ArgonTheme.of(context);
    final speed = settings.animationSpeedScale;
    final speedLabel = speed == speed.roundToDouble()
        ? '${speed.round()}x'
        : '${speed.toStringAsFixed(1)}x';

    return GlassContainer(
      useBackdropFilter: false,
      padding: const EdgeInsets.all(20),
      borderRadius: ArgonRadii.radiusLg,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header + Motion Toggle + Live Harmonic Spring Pulse
          Row(
            children: [
              // Original Argon concentric spring-wave visual badge
              AnimatedBuilder(
                animation: _pulseCtrl,
                builder: (context, _) {
                  final phase = settings.reduceMotion
                      ? 0.0
                      : ((_pulseCtrl.value * speed) % 1.0);
                  return SizedBox(
                    width: 44,
                    height: 44,
                    child: CustomPaint(
                      painter: _ArgonSpringPulsePainter(
                        phase: phase,
                        accent: theme.accent,
                        muted: theme.borderSubtle,
                        active: !settings.reduceMotion,
                      ),
                    ),
                  );
                },
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Motion & Spring Pace',
                      style: TextStyle(
                        fontFamily: ArgonTypography.fontFamily,
                        color: theme.textPrimary,
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Controls UI springs, transitions & gesture settle speed',
                      style: TextStyle(
                        fontFamily: ArgonTypography.fontFamily,
                        color: theme.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              ArgonPillSwitch(
                value: !settings.reduceMotion,
                onChanged: (enabled) {
                  HapticFeedback.selectionClick();
                  settings.setReduceMotion(!enabled);
                  if (enabled && !_pulseCtrl.isAnimating) {
                    _pulseCtrl.repeat();
                  } else if (!enabled) {
                    _pulseCtrl.stop();
                  }
                },
              ),
            ],
          ),
          const SizedBox(height: 14),
          // Quick pace preset pills + live readout
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final preset in _speedPresets)
                ChoiceChip(
                  selected: (speed - preset.value).abs() < 0.08,
                  showCheckmark: false,
                  backgroundColor: theme.surfaceElevated.withValues(alpha: 0.55),
                  selectedColor: theme.accent.withValues(alpha: 0.16),
                  side: BorderSide(
                    color: (speed - preset.value).abs() < 0.08
                        ? theme.accent
                        : theme.borderSubtle,
                  ),
                  label: Text(
                    '${preset.label} · ${preset.value == preset.value.roundToDouble() ? '${preset.value.round()}x' : '${preset.value}x'}',
                    style: TextStyle(
                      fontFamily: ArgonTypography.fontFamily,
                      fontSize: 11.5,
                      fontWeight: (speed - preset.value).abs() < 0.08
                          ? FontWeight.w700
                          : FontWeight.w500,
                      color: (speed - preset.value).abs() < 0.08
                          ? theme.accent
                          : theme.textPrimary,
                    ),
                  ),
                  onSelected: (_) {
                    HapticFeedback.selectionClick();
                    settings.setAnimationSpeedScale(preset.value);
                  },
                ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Text(
                'Pace',
                style: TextStyle(
                  fontFamily: ArgonTypography.fontFamily,
                  color: theme.textSecondary,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Expanded(
                child: Slider(
                  value: speed,
                  min: 0.5,
                  max: 2.0,
                  divisions: 6,
                  activeColor: theme.accent,
                  inactiveColor: theme.sliderInactiveTrack,
                  onChanged: (v) => settings.setAnimationSpeedScale(v),
                ),
              ),
              SizedBox(
                width: 36,
                child: Text(
                  speedLabel,
                  textAlign: TextAlign.right,
                  style: ArgonTypography.timecode.copyWith(
                    color: theme.accent,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),

          Divider(color: theme.dividerColor, height: 22),

          // Surface Blur & Glass Depth row (original Argon layered glass preview)
          Row(
            children: [
              // Compact layered frosted glass swatch
              SizedBox(
                width: 44,
                height: 44,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(11),
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Container(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [
                              theme.accent.withValues(alpha: 0.65),
                              theme.surfaceElevated,
                            ],
                          ),
                        ),
                      ),
                      ImageFiltered(
                        imageFilter: ImageFilter.blur(
                          sigmaX: settings.elementBlurEnabled ? 4.0 : 0.0,
                          sigmaY: settings.elementBlurEnabled ? 4.0 : 0.0,
                        ),
                        child: Container(
                          width: 24,
                          height: 16,
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.55),
                            borderRadius: BorderRadius.circular(5),
                          ),
                        ),
                      ),
                      Container(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(11),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.22),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Element Blur',
                      style: TextStyle(
                        fontFamily: ArgonTypography.fontFamily,
                        color: theme.textPrimary,
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Softens frosted glass bars, player sheets & unfocused lyrics',
                      style: TextStyle(
                        fontFamily: ArgonTypography.fontFamily,
                        color: theme.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              ArgonPillSwitch(
                value: settings.elementBlurEnabled,
                onChanged: (v) {
                  HapticFeedback.selectionClick();
                  settings.setElementBlurEnabled(v);
                },
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ArgonSpringPulsePainter extends CustomPainter {
  final double phase;
  final Color accent;
  final Color muted;
  final bool active;

  const _ArgonSpringPulsePainter({
    required this.phase,
    required this.accent,
    required this.muted,
    required this.active,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final maxR = size.width * 0.44;

    final bgPaint = Paint()
      ..color = (active ? accent : muted).withValues(alpha: 0.10)
      ..style = PaintingStyle.fill;
    canvas.drawCircle(center, maxR, bgPaint);

    if (active) {
      for (int i = 0; i < 2; i++) {
        final p = (phase + i * 0.5) % 1.0;
        final eased = Curves.easeOutCubic.transform(p);
        final ringPaint = Paint()
          ..color = accent.withValues(alpha: (1.0 - eased) * 0.55)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6;
        canvas.drawCircle(center, 5.0 + eased * (maxR - 5.0), ringPaint);
      }
    }

    final corePaint = Paint()
      ..color = active ? accent : muted
      ..style = PaintingStyle.fill;
    canvas.drawCircle(center, 5.5, corePaint);
  }

  @override
  bool shouldRepaint(covariant _ArgonSpringPulsePainter old) =>
      old.phase != phase || old.active != active || old.accent != accent;
}

// ---------------------------------------------------------------------------
// 5. INTERACTIVE STORAGE BREAKDOWN ANALYTICS CARD (Real Measured Usage)
// ---------------------------------------------------------------------------

class ArgonStorageBreakdownCard extends StatefulWidget {
  const ArgonStorageBreakdownCard({super.key});

  @override
  State<ArgonStorageBreakdownCard> createState() => _ArgonStorageBreakdownCardState();
}

class _ArgonStorageBreakdownCardState extends State<ArgonStorageBreakdownCard> {
  int _cacheBytes = 0;
  int _downloadBytes = 0;
  int _dbBytes = 0;
  int _coverBytes = 0;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _measureStorage();
  }

  Future<void> _measureStorage() async {
    if (Platform.environment.containsKey('FLUTTER_TEST')) {
      if (mounted) setState(() => _loaded = true);
      return;
    }
    int cache = 0;
    int downloads = 0;
    int db = 0;
    int covers = 0;

    try {
      final tempDir = await getTemporaryDirectory();
      cache = await _dirSize(tempDir);
    } catch (_) {}

    try {
      final docsDir = await getApplicationDocumentsDirectory();
      if (docsDir.existsSync()) {
        await for (final entity in docsDir.list(recursive: false, followLinks: false)) {
          if (entity is File) {
            final name = entity.path.toLowerCase();
            final len = await entity.length().catchError((_) => 0);
            if (name.endsWith('.sqlite') || name.endsWith('.db') || name.contains('argon_music')) {
              db += len;
            }
          } else if (entity is Directory) {
            final lower = entity.path.toLowerCase();
            if (lower.contains('download') || lower.contains('offline')) {
              downloads += await _dirSize(entity);
            } else if (lower.contains('cover') || lower.contains('art')) {
              covers += await _dirSize(entity);
            }
          }
        }
      }
      if (downloads == 0 && DownloadManager.instance.completedTasks.isNotEmpty) {
        for (final t in DownloadManager.instance.completedTasks) {
          final p = t.filePath ?? t.track.localPath;
          if (p != null && p.isNotEmpty) {
            final f = File(p);
            if (f.existsSync()) {
              downloads += f.lengthSync();
            } else {
              downloads += t.bytesDownloaded;
            }
          } else {
            downloads += t.bytesDownloaded;
          }
        }
      }
    } catch (_) {}

    if (mounted) {
      setState(() {
        _cacheBytes = cache;
        _downloadBytes = downloads;
        _dbBytes = db;
        _coverBytes = covers;
        _loaded = true;
      });
    }
  }

  Future<int> _dirSize(Directory dir) async {
    int total = 0;
    try {
      if (!dir.existsSync()) return 0;
      await for (final f in dir.list(recursive: true, followLinks: false)) {
        if (f is File) {
          total += await f.length().catchError((_) => 0);
        }
      }
    } catch (_) {}
    return total;
  }

  String _fmtBytes(int bytes) {
    if (bytes <= 0) return '0 B';
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
    if (bytes < 1024 * 1024 * 1024) return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }

  @override
  Widget build(BuildContext context) {
    final theme = ArgonTheme.of(context);
    final total = _cacheBytes + _downloadBytes + _dbBytes + _coverBytes;
    final denom = math.max(total, 1);

    final segments = [
      (label: 'Cache', bytes: _cacheBytes, color: const Color(0xFFF6A868)),
      (label: 'Downloaded music & local', bytes: _downloadBytes, color: const Color(0xFF36C98A)),
      (label: 'Database', bytes: _dbBytes, color: const Color(0xFFEA7666)),
      (label: 'Local song covers', bytes: _coverBytes, color: const Color(0xFF60A5FA)),
    ];

    return GlassContainer(
      useBackdropFilter: false,
      padding: const EdgeInsets.all(20),
      margin: const EdgeInsets.only(bottom: 14),
      borderRadius: ArgonRadii.radiusLg,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'ArgonMusic storage usage',
                  style: TextStyle(
                    fontFamily: ArgonTypography.fontFamily,
                    color: theme.textPrimary,
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Text(
                _loaded ? _fmtBytes(total) : 'Measuring...',
                style: ArgonTypography.timecode.copyWith(
                  color: theme.accent,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: SizedBox(
              height: 9,
              child: Row(
                children: [
                  for (final seg in segments)
                    if (seg.bytes > 0)
                      Expanded(
                        flex: math.max(1, ((seg.bytes / denom) * 100).round()),
                        child: Container(color: seg.color),
                      ),
                  if (total == 0)
                    Expanded(
                      child: Container(color: theme.accent.withValues(alpha: 0.30)),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          for (final seg in segments)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  Container(
                    width: 12,
                    height: 12,
                    decoration: BoxDecoration(
                      color: seg.color,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      seg.label,
                      style: TextStyle(
                        fontFamily: ArgonTypography.fontFamily,
                        color: theme.textPrimary,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  Text(
                    _fmtBytes(seg.bytes),
                    style: ArgonTypography.timecode.copyWith(
                      color: theme.textSecondary,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Compact interactive quick-launch deck for the Settings home view.
class ArgonSettingsHighlightsCard extends StatelessWidget {
  final PlayerController controller;
  final ValueChanged<String> onSelectCategory;

  const ArgonSettingsHighlightsCard({
    super.key,
    required this.controller,
    required this.onSelectCategory,
  });

  @override
  Widget build(BuildContext context) {
    final theme = ArgonTheme.of(context);
    final settings = AppSettings();
    final eqOn = settings.eqGains.any((g) => g.abs() > 0.05);
    final fxOn = SpatialAudioService.instance.settings.isEnabled || settings.eightDAudio;
    final activeLyricsCount = settings.lyricsSourcesOrder
        .where((s) => settings.lyricsSourcesEnabled[s] ?? true)
        .length;

    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 2, bottom: 10),
            child: Row(
              children: [
                Icon(Icons.tune_rounded, size: 15, color: theme.accent),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'QUICK STUDIO CONTROLS',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: ArgonTypography.fontFamily,
                      color: theme.textMuted,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1.1,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Row(
            children: [
              Expanded(
                child: _HighlightTile(
                  icon: Icons.equalizer_rounded,
                  title: 'Equalizer',
                  status: eqOn ? settings.eqPreset : 'Flat',
                  isActive: eqOn,
                  onTap: () => showEqualizerSheet(context, controller),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _HighlightTile(
                  icon: Icons.surround_sound_rounded,
                  title: 'Audio FX',
                  status: fxOn ? 'Active' : 'All Off',
                  isActive: fxOn,
                  onTap: () => SpatialAudioSheet.show(context, controller: controller),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _HighlightTile(
                  icon: Icons.lyrics_rounded,
                  title: 'Lyrics',
                  status: '$activeLyricsCount providers',
                  isActive: true,
                  onTap: () => onSelectCategory('lyrics'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _HighlightTile(
                  icon: Icons.gesture_rounded,
                  title: 'Motion & Gestures',
                  status: '${settings.animationSpeedScale.toStringAsFixed(1)}x pace',
                  isActive: !settings.reduceMotion,
                  onTap: () => onSelectCategory('appearance'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _HighlightTile extends StatefulWidget {
  final IconData icon;
  final String title;
  final String status;
  final bool isActive;
  final VoidCallback onTap;

  const _HighlightTile({
    required this.icon,
    required this.title,
    required this.status,
    required this.isActive,
    required this.onTap,
  });

  @override
  State<_HighlightTile> createState() => _HighlightTileState();
}

class _HighlightTileState extends State<_HighlightTile> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = ArgonTheme.of(context);
    final bg = theme.surfaceCard;

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: PressableScale(
        onPressed: () {
          HapticFeedback.selectionClick();
          widget.onTap();
        },
        child: AnimatedContainer(
          duration: ArgonMotion.getDuration(
            const Duration(milliseconds: 200),
            AppSettings().reduceMotion,
          ),
          curve: ArgonMotion.outExpo,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: _hovered ? Color.lerp(bg, theme.accent, 0.08) : bg,
            borderRadius: ArgonRadii.radiusMd,
            border: Border.all(
              color: _hovered
                  ? theme.accent.withValues(alpha: 0.45)
                  : (widget.isActive
                      ? theme.accent.withValues(alpha: 0.24)
                      : theme.borderSubtle),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      color: widget.isActive
                          ? theme.accent.withValues(alpha: 0.16)
                          : theme.textPrimary.withValues(alpha: 0.07),
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: Icon(
                      widget.icon,
                      size: 16,
                      color: widget.isActive ? theme.accent : theme.textSecondary,
                    ),
                  ),
                  const Spacer(),
                  Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: widget.isActive
                          ? theme.accent
                          : theme.textMuted.withValues(alpha: 0.35),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                widget.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: ArgonTypography.fontFamily,
                  color: theme.textPrimary,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                widget.status,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: ArgonTypography.fontFamily,
                  color: theme.textMuted,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
