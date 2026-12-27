import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/services/rust_service.dart';
import '../../core/settings/app_settings.dart';
import '../../core/theme/argon_colors.dart';
import '../../core/theme/argon_theme.dart';
import '../../core/theme/argon_typography.dart';
import '../../core/widgets/argon_artwork.dart';
import '../../core/widgets/argon_motion_widgets.dart';
import '../../core/widgets/glass_container.dart';
import '../../domain/services/ai_dj_service.dart';
import '../../domain/sonic_match/audio_feature_extractor.dart';
import '../../domain/transitions/intelligent_transition_engine.dart';
import '../../domain/visualizer/visualizer_service.dart';
import '../../src/rust/api/player.dart' as rust_player;
import '../controllers/player_controller.dart';
import '../widgets/sonic_match/sonic_match_sheet.dart';

/// Massively upgraded live AI DJ Studio with dual-ring beat-reactive turntable orb,
/// real-time BPM & Energy deck telemetry, Automix transition preview, Sonic Boom
/// boost toggle, vibe switching, custom prompt deck, and interactive queue control.
class AiDjScreen extends StatefulWidget {
  final PlayerController controller;

  const AiDjScreen({
    super.key,
    required this.controller,
  });

  @override
  State<AiDjScreen> createState() => _AiDjScreenState();
}

class _AiDjScreenState extends State<AiDjScreen> with SingleTickerProviderStateMixin {
  late final AiDjService _djService;
  late final AnimationController _spinController;
  final TextEditingController _promptInputController = TextEditingController();
  bool _visSubscribed = false;

  @override
  void initState() {
    super.initState();
    _djService = AiDjService(
      controller: widget.controller,
      repository: widget.controller.repository,
      database: widget.controller.db,
    );

    _spinController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 12),
    )..repeat();

    if (!_djService.isSessionActive) {
      _djService.startSession(vibe: DjVibe.favorites);
    }
    VisualizerService.instance.addConsumer();
    _visSubscribed = true;
  }

  @override
  void dispose() {
    if (_visSubscribed) {
      VisualizerService.instance.removeConsumer();
      _visSubscribed = false;
    }
    _spinController.dispose();
    _promptInputController.dispose();
    super.dispose();
  }

  void _submitCustomPrompt() {
    final query = _promptInputController.text.trim();
    if (query.isEmpty) return;
    _promptInputController.clear();
    FocusScope.of(context).unfocus();
    _djService.switchVibe(DjVibe.custom, customPrompt: query);
  }

  void _toggleSonicBoom() {
    final settings = AppSettings();
    final next = !settings.sonicBoomEnabled;
    settings.setSonicBoomEnabled(next);
    if (RustService.isRustReady) {
      try {
        if (next) {
          rust_player.setEqGains(gains: const [5.5, 4.0, 1.5, 0.0, 1.5, 3.0, 4.0]);
          rust_player.setSpatialAudio(enabled: true);
        } else {
          rust_player.setEqGains(gains: settings.eqGains);
          rust_player.setSpatialAudio(enabled: settings.spatialAudio);
        }
      } catch (_) {}
    }
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final theme = ArgonTheme.of(context);
    final size = MediaQuery.sizeOf(context);
    final isMobile = size.width < 700;
    final settings = AppSettings();

    return Scaffold(
      backgroundColor: theme.background,
      body: SafeArea(
        child: AnimatedBuilder(
          animation: Listenable.merge([_djService, widget.controller, settings]),
          builder: (context, _) {
            final commentary = _djService.currentCommentary;
            final currentTrack = widget.controller.currentTrack;
            final queue = widget.controller.queue;
            final curIdx = widget.controller.queueIndex;
            final upcoming = (curIdx >= 0 && curIdx + 1 < queue.length)
                ? queue.sublist(curIdx + 1)
                : _djService.sessionTracks;
            final nextTrack = upcoming.isNotEmpty ? upcoming.first : null;
            final curFeatures = currentTrack != null
                ? AudioFeatureExtractor.instance.getOrEstimateFeatures(currentTrack)
                : null;
            final plannedTransition = (currentTrack != null && nextTrack != null)
                ? IntelligentTransitionEngine.instance.planTransition(
                    fromTrack: currentTrack,
                    toTrack: nextTrack,
                  )
                : null;

            return Stack(
              children: [
                // Live Ambient Deck Backdrop
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: RadialGradient(
                        center: const Alignment(0, -0.55),
                        radius: 1.1,
                        colors: [
                          theme.accent.withValues(alpha: 0.22),
                          ArgonColors.argonViolet.withValues(alpha: 0.12),
                          theme.background,
                        ],
                      ),
                    ),
                  ),
                ),

                CustomScrollView(
                  physics: const BouncingScrollPhysics(),
                  slivers: [
                    // Top Bar
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                        child: Row(
                          children: [
                            PressableScale(
                              onPressed: () => Navigator.of(context).maybePop(),
                              child: Container(
                                padding: const EdgeInsets.all(9),
                                decoration: BoxDecoration(
                                  color: theme.surfaceCard,
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(color: theme.borderSubtle),
                                ),
                                child: Icon(Icons.arrow_back_rounded, color: theme.textPrimary, size: 20),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                              decoration: BoxDecoration(
                                gradient: theme.accentGradient,
                                borderRadius: BorderRadius.circular(20),
                                boxShadow: [
                                  BoxShadow(
                                    color: theme.accent.withValues(alpha: 0.35),
                                    blurRadius: 14,
                                  ),
                                ],
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.radio_rounded, color: theme.onAccent, size: 15),
                                  const SizedBox(width: 6),
                                  Text(
                                    'ARGON AI DJ STUDIO',
                                    style: TextStyle(
                                      color: theme.onAccent,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w900,
                                      letterSpacing: 0.7,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const Spacer(),
                            // Sonic Boom quick button right in DJ Studio header
                            PressableScale(
                              onPressed: _toggleSonicBoom,
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
                                decoration: BoxDecoration(
                                  color: settings.sonicBoomEnabled
                                      ? const Color(0xFFFF4D6D)
                                      : theme.surfaceCard,
                                  borderRadius: BorderRadius.circular(18),
                                  border: Border.all(
                                    color: settings.sonicBoomEnabled
                                        ? const Color(0xFFFF8FA3)
                                        : theme.borderSubtle,
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.bolt_rounded,
                                      size: 16,
                                      color: settings.sonicBoomEnabled ? Colors.white : theme.accent,
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      'Sonic Boom',
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w800,
                                        color: settings.sonicBoomEnabled ? Colors.white : theme.textPrimary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),

                    // Live Beat-Reactive DJ Turntable Deck & Telemetry
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                        child: Column(
                          children: [
                            RepaintBoundary(
                              child: ValueListenableBuilder(
                                valueListenable: VisualizerService.instance.frameNotifier,
                                builder: (context, frame, _) {
                                  final beat = widget.controller.isPlaying ? frame.beatIntensity : 0.0;
                                  final bass = widget.controller.isPlaying ? frame.bassEnergy : 0.0;
                                  final orbSize = isMobile ? 148.0 : 176.0;
                                  return AnimatedBuilder(
                                    animation: _spinController,
                                    builder: (context, _) {
                                      return SizedBox(
                                        width: orbSize + 44,
                                        height: orbSize + 44,
                                        child: Stack(
                                          alignment: Alignment.center,
                                          children: [
                                            // Outer beat-reactive shockwave ring
                                            Transform.scale(
                                              scale: 1.0 + beat * 0.16 + bass * 0.08,
                                              child: Container(
                                                width: orbSize + 24,
                                                height: orbSize + 24,
                                                decoration: BoxDecoration(
                                                  shape: BoxShape.circle,
                                                  border: Border.all(
                                                    color: (settings.sonicBoomEnabled
                                                            ? const Color(0xFFFF4D6D)
                                                            : theme.accent)
                                                        .withValues(alpha: 0.35 + beat * 0.45),
                                                    width: 2.2,
                                                  ),
                                                  boxShadow: [
                                                    BoxShadow(
                                                      color: theme.accent.withValues(alpha: 0.25 + bass * 0.35),
                                                      blurRadius: 34,
                                                      spreadRadius: 6,
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            ),
                                            // Spinning Vinyl / Cover Art Deck
                                            Transform.rotate(
                                              angle: widget.controller.isPlaying
                                                  ? _spinController.value * math.pi * 2
                                                  : 0.0,
                                              child: Container(
                                                width: orbSize,
                                                height: orbSize,
                                                padding: const EdgeInsets.all(10),
                                                decoration: BoxDecoration(
                                                  shape: BoxShape.circle,
                                                  gradient: RadialGradient(
                                                    colors: [
                                                      const Color(0xFF1A1A22),
                                                      const Color(0xFF0A0A0E),
                                                      theme.accent.withValues(alpha: 0.45),
                                                    ],
                                                    stops: const [0.0, 0.86, 1.0],
                                                  ),
                                                  border: Border.all(
                                                    color: theme.accent.withValues(alpha: 0.7),
                                                    width: 1.8,
                                                  ),
                                                ),
                                                child: ClipOval(
                                                  child: currentTrack?.coverUrl != null
                                                      ? ArgonArtworkImage(
                                                          url: currentTrack!.coverUrl,
                                                          width: orbSize - 20,
                                                          height: orbSize - 20,
                                                          borderRadius: BorderRadius.zero,
                                                        )
                                                      : Icon(
                                                          Icons.auto_awesome_rounded,
                                                          color: theme.accent,
                                                          size: 54,
                                                        ),
                                                ),
                                              ),
                                            ),
                                            // Center Spindle Play/Pause
                                            PressableScale(
                                              onPressed: widget.controller.togglePlayPause,
                                              child: Container(
                                                width: 48,
                                                height: 48,
                                                decoration: BoxDecoration(
                                                  shape: BoxShape.circle,
                                                  color: theme.accent,
                                                  boxShadow: [
                                                    BoxShadow(
                                                      color: Colors.black.withValues(alpha: 0.55),
                                                      blurRadius: 12,
                                                    ),
                                                  ],
                                                ),
                                                child: Icon(
                                                  widget.controller.isPlaying
                                                      ? Icons.pause_rounded
                                                      : Icons.play_arrow_rounded,
                                                  color: theme.onAccent,
                                                  size: 28,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      );
                                    },
                                  );
                                },
                              ),
                            ),
                            const SizedBox(height: 12),

                            // Deck Telemetry Chips (BPM, Key, Energy, Automix Status)
                            if (curFeatures != null)
                              Wrap(
                                alignment: WrapAlignment.center,
                                spacing: 8,
                                runSpacing: 6,
                                children: [
                                  _deckStatChip(theme, Icons.speed_rounded, '${curFeatures.tempo.round()} BPM'),
                                  _deckStatChip(theme, Icons.music_note_rounded, 'Key ${curFeatures.camelotKey}'),
                                  _deckStatChip(theme, Icons.bolt_rounded, '${(curFeatures.energy * 100).round()}% Energy'),
                                  _deckStatChip(
                                    theme,
                                    Icons.waves_rounded,
                                    'Automix: ${settings.automixLevel}',
                                  ),
                                ],
                              ),

                            const SizedBox(height: 16),

                            // Live DJ Commentary + Quick Deck Actions
                            GlassContainer(
                              borderRadius: BorderRadius.circular(18),
                              padding: const EdgeInsets.all(16),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Icon(Icons.graphic_eq_rounded, color: theme.accent, size: 18),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          commentary?.visualCue ?? 'Tuning to your vibe...',
                                          style: TextStyle(
                                            color: theme.accent,
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w800,
                                            letterSpacing: 0.3,
                                          ),
                                        ),
                                      ),
                                      if (_djService.isLoading)
                                        SizedBox(
                                          width: 14,
                                          height: 14,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                            color: theme.accent,
                                          ),
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    commentary?.speechText ??
                                        'Spinning a live mix tuned to your exact taste profile.',
                                    style: TextStyle(
                                      color: theme.textPrimary,
                                      fontSize: 14.5,
                                      height: 1.45,
                                      fontWeight: FontWeight.w500,
                                      fontFamily: ArgonTypography.fontFamily,
                                    ),
                                  ),
                                  if (plannedTransition != null && nextTrack != null) ...[
                                    const SizedBox(height: 10),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                                      decoration: BoxDecoration(
                                        color: theme.accent.withValues(alpha: 0.12),
                                        borderRadius: BorderRadius.circular(10),
                                        border: Border.all(color: theme.accent.withValues(alpha: 0.32)),
                                      ),
                                      child: Row(
                                        children: [
                                          Icon(Icons.merge_type_rounded, color: theme.accent, size: 15),
                                          const SizedBox(width: 7),
                                          Expanded(
                                            child: Text(
                                              'Next blend → "${nextTrack.title}" (${plannedTransition.durationSec.toStringAsFixed(1)}s · ${plannedTransition.harmonic.description})',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                color: theme.textPrimary,
                                                fontSize: 11.5,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                  const SizedBox(height: 12),
                                  // Quick Live DJ Deck Steering Controls
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 8,
                                    children: [
                                      _deckActionPill(
                                        theme,
                                        icon: Icons.skip_next_rounded,
                                        label: 'Drop Next',
                                        onTap: widget.controller.next,
                                      ),
                                      _deckActionPill(
                                        theme,
                                        icon: Icons.local_fire_department_rounded,
                                        label: 'Boost Energy',
                                        onTap: () => _djService.switchVibe(DjVibe.energetic),
                                      ),
                                      _deckActionPill(
                                        theme,
                                        icon: Icons.nightlight_round,
                                        label: 'Chill Down',
                                        onTap: () => _djService.switchVibe(DjVibe.chill),
                                      ),
                                      if (currentTrack != null)
                                        _deckActionPill(
                                          theme,
                                          icon: Icons.radar_rounded,
                                          label: 'Sonic Match',
                                          onTap: () => SonicMatchSheet.show(
                                            context,
                                            controller: widget.controller,
                                            track: currentTrack,
                                          ),
                                        ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),

                    // Vibe Selector Chips
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(20, 8, 20, 14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Switch DJ Set Vibe',
                              style: TextStyle(
                                color: theme.textSecondary,
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.3,
                              ),
                            ),
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: DjVibe.values.where((v) => v != DjVibe.custom).map((vibe) {
                                final isSelected = _djService.currentVibe == vibe;
                                return PressableScale(
                                  onPressed: () => _djService.switchVibe(vibe),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                                    decoration: BoxDecoration(
                                      color: isSelected
                                          ? theme.accent
                                          : theme.surfaceCard.withValues(alpha: 0.72),
                                      borderRadius: BorderRadius.circular(20),
                                      border: Border.all(
                                        color: isSelected ? theme.accent : theme.borderSubtle,
                                      ),
                                    ),
                                    child: Text(
                                      vibe.label,
                                      style: TextStyle(
                                        color: isSelected ? theme.onAccent : theme.textPrimary,
                                        fontSize: 12.5,
                                        fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                );
                              }).toList(),
                            ),
                          ],
                        ),
                      ),
                    ),

                    // Custom Prompt Deck
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(20, 0, 20, 18),
                        child: GlassContainer(
                          borderRadius: BorderRadius.circular(16),
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                          child: Row(
                            children: [
                              Icon(Icons.auto_awesome_rounded, color: theme.accent, size: 20),
                              const SizedBox(width: 10),
                              Expanded(
                                child: TextField(
                                  controller: _promptInputController,
                                  style: TextStyle(color: theme.textPrimary, fontSize: 13.5),
                                  decoration: InputDecoration(
                                    hintText: "Ask DJ: 'late night drive', 'gym bass', 'play Blinding Lights'...",
                                    hintStyle: TextStyle(color: theme.textSecondary, fontSize: 12.5),
                                    border: InputBorder.none,
                                  ),
                                  onSubmitted: (_) => _submitCustomPrompt(),
                                ),
                              ),
                              IconButton(
                                icon: Icon(Icons.send_rounded, color: theme.accent, size: 20),
                                onPressed: _submitCustomPrompt,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),

                    // Upcoming DJ Queue
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(20, 4, 20, 10),
                        child: Text(
                          'Upcoming in DJ Set (${upcoming.length})',
                          style: TextStyle(
                            color: theme.textSecondary,
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                    if (upcoming.isEmpty)
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
                          child: Text(
                            'DJ is lining up your next tracks...',
                            style: TextStyle(color: theme.textMuted, fontSize: 13),
                          ),
                        ),
                      )
                    else
                      SliverPadding(
                        padding: const EdgeInsets.fromLTRB(20, 0, 20, 40),
                        sliver: SliverList(
                          delegate: SliverChildBuilderDelegate(
                            (context, index) {
                              final t = upcoming[index];
                              return Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: Material(
                                  color: theme.surfaceCard.withValues(alpha: 0.72),
                                  borderRadius: BorderRadius.circular(14),
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(14),
                                    onTap: () => widget.controller.playTrackItem(t),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                      child: Row(
                                        children: [
                                          ArgonArtworkImage(
                                            url: t.coverUrl,
                                            width: 46,
                                            height: 46,
                                            borderRadius: BorderRadius.circular(9),
                                          ),
                                          const SizedBox(width: 12),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  t.title,
                                                  maxLines: 1,
                                                  overflow: TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                    color: theme.textPrimary,
                                                    fontSize: 13.5,
                                                    fontWeight: FontWeight.w700,
                                                  ),
                                                ),
                                                const SizedBox(height: 2),
                                                Text(
                                                  t.artistName,
                                                  maxLines: 1,
                                                  overflow: TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                    color: theme.textSecondary,
                                                    fontSize: 12,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                          Icon(Icons.play_arrow_rounded, color: theme.accent, size: 22),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            },
                            childCount: math.min(upcoming.length, 20),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _deckStatChip(ArgonThemeData theme, IconData icon, String label) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: theme.surfaceCard.withValues(alpha: 0.78),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: theme.borderSubtle),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: theme.accent),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              color: theme.textPrimary,
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  Widget _deckActionPill(
    ArgonThemeData theme, {
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    return PressableScale(
      onPressed: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: theme.surfaceElevated,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: theme.borderSubtle),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: theme.accent),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                color: theme.textPrimary,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
