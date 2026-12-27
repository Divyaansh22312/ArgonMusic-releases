import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../core/settings/app_settings.dart';
import '../../../core/theme/argon_theme.dart';
import '../../controllers/player_controller.dart';
import '../../screens/ai_dj_screen.dart';
import '../../screens/constellation_ambient_screen.dart';
import '../social/lyric_story_card_dialog.dart';
import '../sonic_match/sonic_match_sheet.dart';

/// Live animated 4-bar equalizer pulse indicator for active playback surfaces.
/// Throttled to ~12 FPS inside an isolated RepaintBoundary so playback never
/// drives 60/120/165Hz full-bar GPU repaints while idle.
class MiniLiveSpectrumBars extends StatefulWidget {
  final bool isPlaying;
  final Color color;

  const MiniLiveSpectrumBars({
    super.key,
    required this.isPlaying,
    required this.color,
  });

  @override
  State<MiniLiveSpectrumBars> createState() => _MiniLiveSpectrumBarsState();
}

class _MiniLiveSpectrumBarsState extends State<MiniLiveSpectrumBars> {
  final ValueNotifier<int> _tick = ValueNotifier<int>(0);
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(covariant MiniLiveSpectrumBars oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  void _sync() {
    final s = AppSettings();
    final allow = widget.isPlaying &&
        !s.reduceMotion &&
        !s.gamingMode &&
        !s.highPerformanceMode &&
        !Platform.environment.containsKey('FLUTTER_TEST');
    if (allow && _timer == null) {
      _timer = Timer.periodic(const Duration(milliseconds: 85), (_) {
        _tick.value = (_tick.value + 1) & 0x3FFFFFFF;
      });
    } else if (!allow && _timer != null) {
      _timer?.cancel();
      _timer = null;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _timer = null;
    _tick.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: SizedBox(
        width: 18,
        height: 14,
        child: CustomPaint(
          painter: _MiniSpectrumPainter(
            tick: _tick,
            isPlaying: widget.isPlaying,
            color: widget.color,
          ),
        ),
      ),
    );
  }
}

class _MiniSpectrumPainter extends CustomPainter {
  final ValueNotifier<int> tick;
  final bool isPlaying;
  final Color color;

  _MiniSpectrumPainter({
    required this.tick,
    required this.isPlaying,
    required this.color,
  }) : super(repaint: tick);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    final p = (tick.value * 0.55);
    const barW = 2.4;
    const gap = 2.0;
    for (int i = 0; i < 4; i++) {
      final h = isPlaying
          ? 3.5 + 9.5 * (0.5 + 0.5 * math.sin(p + i * 1.45))
          : 3.5;
      final x = i * (barW + gap);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x, size.height - h, barW, h),
          const Radius.circular(1.2),
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _MiniSpectrumPainter old) =>
      old.isPlaying != isPlaying || old.color != color;
}

/// 1-click Floating Quick Mode & Visuals Hub accessible from the Home header.
class QuickStyleSwitcherDialog extends StatelessWidget {
  final PlayerController controller;

  const QuickStyleSwitcherDialog({super.key, required this.controller});

  static Future<void> show(BuildContext context, PlayerController controller) {
    return showDialog<void>(
      context: context,
      builder: (_) => QuickStyleSwitcherDialog(controller: controller),
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = AppSettings();
    final theme = ArgonTheme.of(context);

    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) {
        final track = controller.currentTrack;
        return Dialog(
          key: const Key('quick_style_switcher_dialog'),
          backgroundColor: theme.surfaceSolid,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(22),
            side: BorderSide(color: theme.borderLight, width: 1.0),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.tune_rounded, color: theme.accent, size: 20),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Quick UI & Visuals Hub',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: theme.textPrimary,
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      IconButton(
                        icon: Icon(Icons.close_rounded, color: theme.textSecondary, size: 20),
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      _ModeChip(
                        label: 'Argon Glass',
                        icon: Icons.layers_outlined,
                        active: !settings.fluidUiMode &&
                            !settings.blockyUiMode &&
                            !settings.editorialStudioMode &&
                            !settings.minimalistMode &&
                            !settings.cinematicFocusMode,
                        onTap: () {
                          settings.setFluidUiMode(false);
                          settings.setBlockyUiMode(false);
                          settings.setEditorialStudioMode(false);
                          settings.setMinimalistMode(false);
                          settings.setCinematicFocusMode(false);
                        },
                      ),
                      _ModeChip(
                        label: 'Argon Fluid',
                        icon: Icons.music_note_rounded,
                        active: settings.fluidUiMode,
                        onTap: () => settings.setFluidUiMode(true),
                      ),
                      _ModeChip(
                        label: 'Editorial Studio',
                        icon: Icons.album_outlined,
                        active: settings.editorialStudioMode,
                        onTap: () => settings.setEditorialStudioMode(true),
                      ),
                      _ModeChip(
                        label: 'Minimalist Focus',
                        icon: Icons.spa_rounded,
                        active: settings.minimalistMode,
                        onTap: () {
                          settings.setBlockyUiMode(false);
                          settings.setEditorialStudioMode(false);
                          settings.setCinematicFocusMode(false);
                          settings.setMinimalistMode(true);
                        },
                      ),
                      _ModeChip(
                        label: 'Translucent Cover UI',
                        icon: Icons.layers_rounded,
                        active: settings.translucentCoverArtUiMode,
                        onTap: () => settings.setTranslucentCoverArtUiMode(
                          !settings.translucentCoverArtUiMode,
                        ),
                      ),
                      if (!kIsWeb && Platform.isWindows)
                        _ModeChip(
                          label: 'Live Desktop Stage',
                          icon: Icons.desktop_windows_rounded,
                          active: settings.desktopStageEnabled,
                          onTap: () => settings.setDesktopStageEnabled(
                            !settings.desktopStageEnabled,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Divider(color: theme.dividerColor, height: 1),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: theme.accent,
                          foregroundColor: theme.onAccent,
                        ),
                        icon: const Icon(Icons.track_changes_rounded, size: 17),
                        label: const Text('Ambient Constellation'),
                        onPressed: () {
                          settings.setConstellationStyle('constellation');
                          Navigator.of(context).pop();
                          ConstellationAmbientScreen.show(
                            context,
                            controller,
                            autoFullscreenOnDesktop: true,
                          );
                        },
                      ),
                      FilledButton.tonalIcon(
                        icon: const Icon(Icons.bolt_rounded, size: 17),
                        label: const Text('Kinetic Lock Mode'),
                        onPressed: () {
                          settings.setConstellationStyle('kinetic_pulse');
                          Navigator.of(context).pop();
                          ConstellationAmbientScreen.show(
                            context,
                            controller,
                            startInLockMode: true,
                            autoFullscreenOnDesktop: true,
                          );
                        },
                      ),
                      OutlinedButton.icon(
                        icon: const Icon(Icons.radio_rounded, size: 17),
                        label: const Text('AI DJ Studio'),
                        onPressed: () {
                          Navigator.of(context).pop();
                          Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => AiDjScreen(controller: controller),
                            ),
                          );
                        },
                      ),
                      if (track != null)
                        OutlinedButton.icon(
                          icon: const Icon(Icons.graphic_eq_rounded, size: 17),
                          label: const Text('Sonic Boom'),
                          onPressed: () {
                            Navigator.of(context).pop();
                            SonicMatchSheet.show(
                              context,
                              controller: controller,
                              track: track,
                            );
                          },
                        ),
                      if (track != null)
                        OutlinedButton.icon(
                          icon: const Icon(Icons.auto_stories_rounded, size: 17),
                          label: const Text('Lyric Story Card'),
                          onPressed: () {
                            Navigator.of(context).pop();
                            LyricStoryCardDialog.show(
                              context,
                              track: track,
                              lyrics: controller.lyricsData,
                            );
                          },
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _ModeChip extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool active;
  final VoidCallback onTap;

  const _ModeChip({
    required this.label,
    required this.icon,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = ArgonTheme.of(context);
    final activeFg = theme.onAccent;
    return ChoiceChip(
      avatar: Icon(
        icon,
        size: 16,
        color: active ? activeFg : theme.textSecondary,
      ),
      label: Text(
        label,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: active ? activeFg : theme.textPrimary,
        ),
      ),
      selected: active,
      showCheckmark: false,
      selectedColor: theme.accent,
      backgroundColor: theme.surfaceElevated,
      checkmarkColor: activeFg,
      side: BorderSide(
        color: active ? theme.accent : theme.borderSubtle,
        width: 1.0,
      ),
      labelStyle: TextStyle(
        color: active ? activeFg : theme.textPrimary,
        fontSize: 12,
        fontWeight: FontWeight.w700,
      ),
      onSelected: (_) => onTap(),
    );
  }
}
