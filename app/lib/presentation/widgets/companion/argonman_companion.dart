import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../../core/settings/app_settings.dart';
import '../../../core/theme/argon_theme.dart';

class ArgonManGuideStep {
  final String heading;
  final String body;
  final String? actionHint;

  const ArgonManGuideStep({
    required this.heading,
    required this.body,
    this.actionHint,
  });
}

class ArgonManGuideSpec {
  final String id;
  final String title;
  final String categoryLabel;
  final IconData icon;
  final List<ArgonManGuideStep> steps;

  const ArgonManGuideSpec({
    required this.id,
    required this.title,
    required this.categoryLabel,
    required this.icon,
    required this.steps,
  });
}

/// Complete tour dictionary for ArgonMan across all pages and key Settings sections.
class ArgonManGuides {
  static const List<ArgonManGuideSpec> all = [
    ArgonManGuideSpec(
      id: 'home',
      title: 'Welcome to Home',
      categoryLabel: 'Home',
      icon: Icons.home_rounded,
      steps: [
        ArgonManGuideStep(
          heading: "Hey! I'm ArgonMan",
          body:
              "I'll show you around once per page! Home gathers your personalized mixes, Daily Replay, and recently played albums.",
          actionHint: "Tip: Tap the grid icon at top-right to switch UI styles or backdrops in 1 click.",
        ),
        ArgonManGuideStep(
          heading: "AI DJ & Taste Profile",
          body:
              "Launch AI DJ sessions, inspect your Taste Profile, or share stylized Lyric Story Cards to WhatsApp or Instagram.",
        ),
      ],
    ),
    ArgonManGuideSpec(
      id: 'explore',
      title: 'Explore New Sounds',
      categoryLabel: 'Explore',
      icon: Icons.explore_rounded,
      steps: [
        ArgonManGuideStep(
          heading: "Trending Charts & Moods",
          body:
              "Browse global charts, fresh releases, and genre mood stations tailored to your listening taste.",
        ),
      ],
    ),
    ArgonManGuideSpec(
      id: 'search',
      title: 'Universal Search',
      categoryLabel: 'Search',
      icon: Icons.search_rounded,
      steps: [
        ArgonManGuideStep(
          heading: "Find Anything Instantly",
          body:
              "Search songs, albums, artists, playlists, and your local FLAC/MP3 library from one fast search bar.",
        ),
      ],
    ),
    ArgonManGuideSpec(
      id: 'library',
      title: 'Your Music Library',
      categoryLabel: 'Library',
      icon: Icons.library_music_rounded,
      steps: [
        ArgonManGuideStep(
          heading: "Liked Songs, Downloads & Local Files",
          body:
              "Manage offline downloads, local lossless folders, liked tracks, and custom playlists all in one organized hub.",
        ),
      ],
    ),
    ArgonManGuideSpec(
      id: 'mixes',
      title: 'Personalized Mixes',
      categoryLabel: 'Mixes',
      icon: Icons.auto_awesome_rounded,
      steps: [
        ArgonManGuideStep(
          heading: "Adaptive Stations & Radio",
          body:
              "Pick a vibe or launch custom radio mixes built from your favorite artists, tempos, and energy levels.",
        ),
      ],
    ),
    ArgonManGuideSpec(
      id: 'now_playing',
      title: 'Now Playing Studio',
      categoryLabel: 'Now Playing',
      icon: Icons.play_circle_filled_rounded,
      steps: [
        ArgonManGuideStep(
          heading: "Lyrics, Story Cards & Visualizers",
          body:
              "Open synced lyrics, create custom ArgonMusic Lyric Story Cards for WhatsApp & Instagram Stories, or launch Ambient Kinetic Mode.",
          actionHint: "Tip: Open the 3-dot menu for Lyric Story Studio, Karaoke Mode, Ambient Display, and EQ.",
        ),
      ],
    ),
    ArgonManGuideSpec(
      id: 'settings',
      title: 'Settings Command Center',
      categoryLabel: 'Settings Overview',
      icon: Icons.settings_rounded,
      steps: [
        ArgonManGuideStep(
          heading: "Every Control, Neatly Organized",
          body:
              "Configure Hi-Res Audio & Playback, UI Styles (Glass, Editorial, Minimalist, Blocky), Desktop Widgets & Ambient Stage, Lyrics Auto-Sync, and Downloads.",
        ),
        ArgonManGuideStep(
          heading: "Need Me Again Later?",
          body:
              "Visit the ArgonMan Companion tab right here in Settings anytime to rewind my guide for any specific page or section!",
        ),
      ],
    ),
    ArgonManGuideSpec(
      id: 'settings_appearance',
      title: 'Appearance & UI Modes',
      categoryLabel: 'Settings · Appearance',
      icon: Icons.palette_rounded,
      steps: [
        ArgonManGuideStep(
          heading: "Themes, Blocky Mode & Cover Art Backdrop",
          body:
              "Switch color themes, enable Translucent Cover Art across the whole app, or jump to Interface Styles to try Blocky Modular, Editorial Studio, or Minimalist Focus.",
        ),
      ],
    ),
    ArgonManGuideSpec(
      id: 'settings_desktop_widgets',
      title: 'Widgets & Kinetic Stage',
      categoryLabel: 'Settings · Widgets & Stage',
      icon: Icons.widgets_rounded,
      steps: [
        ArgonManGuideStep(
          heading: "How to Turn On Live Desktop & Ambient Modes",
          body:
              "1) Toggle 'Enable Windows Desktop Widgets' for floating vinyl & lyric cards, OR toggle 'Play Live on Windows Desktop Screen' to project smooth 60fps Constellation, Kinetic Stack, Kinetic Stage, or Echo Wave right behind your windows.",
        ),
        ArgonManGuideStep(
          heading: "Resize & Customize Backdrops",
          body:
              "Use the Display Scale slider (70%–220%) to make words & constellations larger, pick Cover Art or solid colors, or tap Fullscreen / Lock-Screen Mode on PC & Android!",
        ),
      ],
    ),
    ArgonManGuideSpec(
      id: 'settings_lyrics',
      title: 'Lyrics & Smart Auto-Sync',
      categoryLabel: 'Settings · Lyrics',
      icon: Icons.lyrics_rounded,
      steps: [
        ArgonManGuideStep(
          heading: "Automatic Provider Sync Protection",
          body:
              "Enable 'Smart Auto Lyric Provider Switch' so ArgonMusic detects delayed or off-beat lyrics and automatically switches providers until it finds the best sync (or reverts if none is better).",
        ),
      ],
    ),
  ];

  static ArgonManGuideSpec? byId(String id) {
    for (final g in all) {
      if (g.id == id) return g;
    }
    return null;
  }
}

/// Animated Snowman companion mascot with scarf & glowing audiophile headphones.
class ArgonManAvatar extends StatefulWidget {
  final double size;
  final Color? accentColor;
  final bool animate;

  const ArgonManAvatar({
    super.key,
    this.size = 56,
    this.accentColor,
    this.animate = true,
  });

  @override
  State<ArgonManAvatar> createState() => _ArgonManAvatarState();
}

class _ArgonManAvatarState extends State<ArgonManAvatar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2400),
    );
    if (widget.animate && !AppSettings().reduceMotion) {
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
    final accent = widget.accentColor ?? ArgonTheme.of(context).accent;
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final t = _controller.value;
        final bob = math.sin(t * math.pi * 2) * 2.2;
        final wave = math.sin(t * math.pi * 4) * 0.25;
        return Transform.translate(
          offset: Offset(0, bob),
          child: SizedBox(
            width: widget.size,
            height: widget.size,
            child: CustomPaint(
              painter: ArgonManSnowmanPainter(
                accent: accent,
                waveAngle: wave,
              ),
            ),
          ),
        );
      },
    );
  }
}

class ArgonManSnowmanPainter extends CustomPainter {
  final Color accent;
  final double waveAngle;

  const ArgonManSnowmanPainter({
    required this.accent,
    this.waveAngle = 0.0,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final cx = w * 0.5;

    // Soft icy aura behind snowman
    canvas.drawCircle(
      Offset(cx, h * 0.55),
      w * 0.44,
      Paint()
        ..shader = RadialGradient(
          colors: [
            accent.withValues(alpha: 0.28),
            Colors.transparent,
          ],
        ).createShader(Rect.fromCircle(center: Offset(cx, h * 0.55), radius: w * 0.46)),
    );

    // Stick arms (right arm waves!)
    final stickPaint = Paint()
      ..color = const Color(0xFF6B4423)
      ..strokeWidth = (w * 0.045).clamp(1.6, 3.6)
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      Offset(cx - w * 0.24, h * 0.60),
      Offset(cx - w * 0.42, h * 0.50),
      stickPaint,
    );
    final armBase = Offset(cx + w * 0.24, h * 0.58);
    final armLen = w * 0.22;
    final armEnd = Offset(
      armBase.dx + math.cos(-0.65 + waveAngle) * armLen,
      armBase.dy + math.sin(-0.65 + waveAngle) * armLen,
    );
    canvas.drawLine(armBase, armEnd, stickPaint);

    // Snow shading gradient
    Paint snowBallPaint(Offset center, double r) => Paint()
      ..shader = RadialGradient(
        center: const Alignment(-0.35, -0.35),
        colors: const [
          Color(0xFFFFFFFF),
          Color(0xFFEAF4FF),
          Color(0xFFC8DFF7),
        ],
      ).createShader(Rect.fromCircle(center: center, radius: r));

    // Bottom snow body
    final bodyCenter = Offset(cx, h * 0.70);
    final bodyR = w * 0.27;
    canvas.drawCircle(bodyCenter, bodyR, snowBallPaint(bodyCenter, bodyR));
    canvas.drawCircle(
      bodyCenter,
      bodyR,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.55)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0,
    );

    // Coal buttons
    final coal = Paint()..color = const Color(0xFF1F2430);
    canvas.drawCircle(Offset(cx, h * 0.65), w * 0.028, coal);
    canvas.drawCircle(Offset(cx, h * 0.76), w * 0.028, coal);

    // Snow head
    final headCenter = Offset(cx, h * 0.36);
    final headR = w * 0.20;
    canvas.drawCircle(headCenter, headR, snowBallPaint(headCenter, headR));
    canvas.drawCircle(
      headCenter,
      headR,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.65)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0,
    );

    // Scarf around neck + flutter tail
    final scarfPaint = Paint()..color = accent;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(cx, h * 0.52),
          width: w * 0.38,
          height: h * 0.085,
        ),
        Radius.circular(h * 0.04),
      ),
      scarfPaint,
    );
    final scarfTail = Path()
      ..moveTo(cx + w * 0.08, h * 0.54)
      ..lineTo(cx + w * 0.19, h * 0.54)
      ..lineTo(cx + w * 0.23, h * 0.70)
      ..lineTo(cx + w * 0.11, h * 0.68)
      ..close();
    canvas.drawPath(scarfTail, scarfPaint);

    // Audiophile Headphones band + earcups
    final bandPaint = Paint()
      ..color = const Color(0xFF1E2230)
      ..style = PaintingStyle.stroke
      ..strokeWidth = (w * 0.055).clamp(2.0, 4.5)
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(
      Rect.fromCircle(center: headCenter, radius: headR * 1.12),
      math.pi * 1.08,
      math.pi * 0.84,
      false,
      bandPaint,
    );
    final cupPaint = Paint()..color = accent;
    final cupRing = Paint()
      ..color = const Color(0xFF1E2230)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6;
    final leftCup = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset(cx - headR * 1.08, headCenter.dy), width: w * 0.09, height: h * 0.15),
      Radius.circular(w * 0.045),
    );
    final rightCup = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset(cx + headR * 1.08, headCenter.dy), width: w * 0.09, height: h * 0.15),
      Radius.circular(w * 0.045),
    );
    canvas.drawRRect(leftCup, cupPaint);
    canvas.drawRRect(leftCup, cupRing);
    canvas.drawRRect(rightCup, cupPaint);
    canvas.drawRRect(rightCup, cupRing);

    // Eyes with sparkle
    canvas.drawCircle(Offset(cx - headR * 0.36, headCenter.dy - headR * 0.16), w * 0.026, coal);
    canvas.drawCircle(Offset(cx + headR * 0.36, headCenter.dy - headR * 0.16), w * 0.026, coal);
    final glint = Paint()..color = Colors.white;
    canvas.drawCircle(Offset(cx - headR * 0.39, headCenter.dy - headR * 0.21), w * 0.010, glint);
    canvas.drawCircle(Offset(cx + headR * 0.33, headCenter.dy - headR * 0.21), w * 0.010, glint);

    // Carrot nose
    final nose = Path()
      ..moveTo(cx, headCenter.dy - headR * 0.02)
      ..lineTo(cx + headR * 0.56, headCenter.dy + headR * 0.08)
      ..lineTo(cx, headCenter.dy + headR * 0.17)
      ..close();
    canvas.drawPath(nose, Paint()..color = const Color(0xFFFF7A29));

    // Cheerful smile
    final smilePaint = Paint()
      ..color = const Color(0xFF1F2430)
      ..style = PaintingStyle.stroke
      ..strokeWidth = (w * 0.028).clamp(1.2, 2.2)
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(
      Rect.fromCenter(
        center: Offset(cx, headCenter.dy + headR * 0.20),
        width: headR * 0.85,
        height: headR * 0.50,
      ),
      0.15 * math.pi,
      0.70 * math.pi,
      false,
      smilePaint,
    );
  }

  @override
  bool shouldRepaint(covariant ArgonManSnowmanPainter oldDelegate) =>
      oldDelegate.accent != accent || oldDelegate.waveAngle != waveAngle;
}

/// Non-blocking floating ArgonMan guide bubble that appears once per page/section
/// for new installs (or whenever the user rewinds that section's guide in Settings).
class ArgonManGuideOverlay extends StatefulWidget {
  final String guideId;
  final bool forceShowForTest;
  final EdgeInsets padding;

  const ArgonManGuideOverlay({
    super.key,
    required this.guideId,
    this.forceShowForTest = false,
    this.padding = const EdgeInsets.only(right: 20, bottom: 20, left: 20),
  });

  @override
  State<ArgonManGuideOverlay> createState() => _ArgonManGuideOverlayState();
}

class _ArgonManGuideOverlayState extends State<ArgonManGuideOverlay> {
  int _stepIndex = 0;

  @override
  void didUpdateWidget(covariant ArgonManGuideOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.guideId != widget.guideId) {
      _stepIndex = 0;
    }
  }

  @override
  Widget build(BuildContext context) {
    final spec = ArgonManGuides.byId(widget.guideId);
    if (spec == null || spec.steps.isEmpty) return const SizedBox.shrink();

    final settings = AppSettings();
    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) {
        final inTest = Platform.environment.containsKey('FLUTTER_TEST');
        final shouldShow = widget.forceShowForTest
            ? (settings.argonManEnabled && !settings.hasSeenArgonManGuide(widget.guideId))
            : (!inTest && settings.argonManEnabled && !settings.hasSeenArgonManGuide(widget.guideId));
        if (!shouldShow) return const SizedBox.shrink();

        final theme = ArgonTheme.of(context);
        final isBlocky = settings.blockyUiMode;
        final safeIdx = _stepIndex.clamp(0, spec.steps.length - 1);
        final step = spec.steps[safeIdx];
        final isLast = safeIdx >= spec.steps.length - 1;

        return SafeArea(
          child: Align(
            alignment: Alignment.bottomRight,
            child: Padding(
              padding: widget.padding,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 360),
                child: Material(
                  color: Colors.transparent,
                  child: Container(
                    key: Key('argonman_guide_card_${widget.guideId}'),
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: theme.isLight
                          ? Colors.white.withValues(alpha: 0.96)
                          : const Color(0xFF141824).withValues(alpha: 0.96),
                      borderRadius: BorderRadius.circular(isBlocky ? 2 : 20),
                      border: Border.all(
                        color: theme.accent.withValues(alpha: isBlocky ? 0.90 : 0.60),
                        width: isBlocky ? 1.8 : 1.3,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: isBlocky ? 0.55 : 0.42),
                          blurRadius: isBlocky ? 0 : 24,
                          offset: isBlocky ? const Offset(4, 4) : const Offset(0, 10),
                        ),
                      ],
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            ArgonManAvatar(
                              size: 54,
                              accentColor: theme.accent,
                              animate: !inTest,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Flexible(
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                          decoration: BoxDecoration(
                                            color: theme.accent.withValues(alpha: 0.16),
                                            borderRadius: BorderRadius.circular(isBlocky ? 2 : 8),
                                          ),
                                          child: Text(
                                            "ARGONMAN · ${spec.categoryLabel.toUpperCase()}",
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 9.5,
                                              fontWeight: FontWeight.w800,
                                              letterSpacing: 0.8,
                                              color: theme.accent,
                                            ),
                                          ),
                                        ),
                                      ),
                                      if (spec.steps.length > 1) ...[
                                        const SizedBox(width: 6),
                                        Text(
                                          "${safeIdx + 1}/${spec.steps.length}",
                                          style: TextStyle(
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w700,
                                            color: theme.textMuted,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                  const SizedBox(height: 5),
                                  Text(
                                    step.heading,
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w800,
                                      color: theme.textPrimary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          step.body,
                          style: TextStyle(
                            fontSize: 12.2,
                            height: 1.4,
                            color: theme.textSecondary,
                          ),
                        ),
                        if (step.actionHint != null) ...[
                          const SizedBox(height: 7),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                            decoration: BoxDecoration(
                              color: theme.accent.withValues(alpha: 0.10),
                              borderRadius: BorderRadius.circular(isBlocky ? 2 : 10),
                            ),
                            child: Text(
                              step.actionHint!,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: theme.accent,
                              ),
                            ),
                          ),
                        ],
                        const SizedBox(height: 10),
                        SizedBox(
                          width: double.infinity,
                          child: Wrap(
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              TextButton(
                                key: const Key('argonman_mute_btn'),
                                onPressed: () {
                                  settings.setArgonManEnabled(false);
                                },
                                style: TextButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                  minimumSize: Size.zero,
                                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                ),
                                child: Text(
                                  "Turn off",
                                  style: TextStyle(fontSize: 11, color: theme.textMuted),
                                ),
                              ),
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (!isLast)
                                    TextButton(
                                      key: const Key('argonman_skip_btn'),
                                      onPressed: () => settings.markArgonManGuideSeen(widget.guideId),
                                      child: Text(
                                        "Skip",
                                        style: TextStyle(fontSize: 12, color: theme.textSecondary),
                                      ),
                                    ),
                                  const SizedBox(width: 6),
                                  ElevatedButton(
                                    key: const Key('argonman_primary_btn'),
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: theme.accent,
                                      foregroundColor: theme.playButtonForeground,
                                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                                      minimumSize: Size.zero,
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(isBlocky ? 2 : 10),
                                      ),
                                    ),
                                    onPressed: () {
                                      if (!isLast) {
                                        setState(() => _stepIndex = safeIdx + 1);
                                      } else {
                                        settings.markArgonManGuideSeen(widget.guideId);
                                      }
                                    },
                                    child: Text(
                                      isLast ? "Got it!" : "Next",
                                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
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
              ),
            ),
          ),
        );
      },
    );
  }
}
