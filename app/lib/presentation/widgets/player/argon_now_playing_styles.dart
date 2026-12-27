import 'dart:async';
import 'dart:io' show Platform;
import 'dart:math' as math;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart' hide RepeatMode;
import 'package:flutter/services.dart';
import '../../../core/settings/app_settings.dart';
import '../../../core/theme/argon_theme.dart';
import '../../../core/widgets/argon_artwork.dart';
import '../../../core/widgets/argon_motion_widgets.dart';
import '../../../domain/models/music_models.dart';
import '../../controllers/player_controller.dart';
import '../../screens/fullscreen_lyrics_screen.dart';
import 'music_video_player_widget.dart';

enum ArgonNowPlayingStyle {
  standard(
    id: 'standard',
    label: 'Classic Cover',
    subtitle: 'High-resolution artwork & clean studio controls',
    icon: Icons.album_outlined,
  ),
  vinyl(
    id: 'vinyl',
    label: 'Vinyl Mode',
    subtitle: 'Oversized spinning LP turntable with tonearm & vertical controls',
    icon: Icons.album_rounded,
  ),
  videoLyrics(
    id: 'video_lyrics',
    label: 'MV Mode',
    subtitle: 'Full-bleed cinematic music video with live subtitle lyrics',
    icon: Icons.ondemand_video_rounded,
  ),
  lyricsFocus(
    id: 'lyrics_focus',
    label: 'Lyric Stage',
    subtitle: 'Immersive synced lyrics with compact header',
    icon: Icons.lyrics_rounded,
  );

  final String id;
  final String label;
  final String subtitle;
  final IconData icon;

  const ArgonNowPlayingStyle({
    required this.id,
    required this.label,
    required this.subtitle,
    required this.icon,
  });

  static ArgonNowPlayingStyle fromId(String id) {
    return ArgonNowPlayingStyle.values.firstWhere(
      (s) => s.id == id,
      orElse: () => ArgonNowPlayingStyle.standard,
    );
  }
}

bool get _isDesktopPlatform =>
    !kIsWeb && (Platform.isWindows || Platform.isLinux || Platform.isMacOS);

/// Wraps any fullscreen cover art / stage so:
/// - Touch/Mobile: Long press OR Double tap opens the Now Playing Style & Options sheet.
/// - PC/Desktop: Right-click (secondary tap), Double click, OR clicking the sleek hover pill opens it.
class CoverArtModeTrigger extends StatefulWidget {
  final Widget child;
  final VoidCallback onOpenStylePicker;
  final VoidCallback? onOpenMoreActions;
  final bool showHoverHint;

  const CoverArtModeTrigger({
    super.key,
    required this.child,
    required this.onOpenStylePicker,
    this.onOpenMoreActions,
    this.showHoverHint = true,
  });

  @override
  State<CoverArtModeTrigger> createState() => _CoverArtModeTriggerState();
}

class _CoverArtModeTriggerState extends State<CoverArtModeTrigger> {
  bool _hovered = false;

  void _triggerWithHaptic() {
    HapticFeedback.selectionClick();
    widget.onOpenStylePicker();
  }

  @override
  Widget build(BuildContext context) {
    final triggerChild = GestureDetector(
      behavior: HitTestBehavior.translucent,
      onDoubleTap: _triggerWithHaptic,
      onLongPress: _triggerWithHaptic,
      onSecondaryTapUp: (_) => _triggerWithHaptic(),
      child: widget.child,
    );

    if (!_isDesktopPlatform || !widget.showHoverHint) {
      return triggerChild;
    }

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Stack(
        alignment: Alignment.center,
        children: [
          triggerChild,
          Positioned(
            top: 12,
            right: 12,
            child: IgnorePointer(
              ignoring: !_hovered,
              child: AnimatedOpacity(
                opacity: _hovered ? 1.0 : 0.0,
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOutCubic,
                child: AnimatedScale(
                  scale: _hovered ? 1.0 : 0.92,
                  duration: const Duration(milliseconds: 180),
                  curve: Curves.easeOutCubic,
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(999),
                      onTap: widget.onOpenStylePicker,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.74),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.24),
                          ),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.layers_outlined, color: Colors.white, size: 13.5),
                            SizedBox(width: 6),
                            Text(
                              'Switch view',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

Future<void> showArgonStylePicker(
  BuildContext context, {
  required String currentStyleId,
  required ValueChanged<String> onSelect,
}) async {
  final theme = ArgonTheme.of(context);
  final hintText = _isDesktopPlatform
      ? 'Right-click or double-click art'
      : 'Long-press or double-tap art';

  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (ctx) {
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Container(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
            decoration: BoxDecoration(
              color: theme.surfaceCard.withValues(alpha: 0.96),
              borderRadius: BorderRadius.circular(26),
              border: Border.all(color: theme.borderSubtle),
            ),
            child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 38,
                        height: 4,
                        decoration: BoxDecoration(
                          color: theme.textMuted.withValues(alpha: 0.4),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Icon(Icons.layers_outlined, color: theme.accent, size: 19),
                        const SizedBox(width: 8),
                        Text(
                          'Now Playing Mode',
                          style: TextStyle(
                            color: theme.textPrimary,
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            hintText,
                            textAlign: TextAlign.right,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: theme.textMuted,
                              fontSize: 11,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    ...ArgonNowPlayingStyle.values.map((style) {
                      final selected = style.id == currentStyleId;
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Material(
                          color: selected
                              ? theme.accent.withValues(alpha: 0.16)
                              : theme.surfaceElevated.withValues(alpha: 0.55),
                          borderRadius: BorderRadius.circular(16),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(16),
                            onTap: () {
                              HapticFeedback.selectionClick();
                              onSelect(style.id);
                              Navigator.of(ctx).pop();
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                  color: selected
                                      ? theme.accent
                                      : theme.borderSubtle.withValues(alpha: 0.5),
                                  width: selected ? 1.5 : 1,
                                ),
                              ),
                              child: Row(
                                children: [
                                  Container(
                                    width: 42,
                                    height: 42,
                                    decoration: BoxDecoration(
                                      color: selected
                                          ? theme.accent
                                          : theme.backgroundSecondary,
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    child: Icon(
                                      style.icon,
                                      color: selected
                                          ? theme.playButtonForeground
                                          : theme.textPrimary,
                                      size: 21,
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          style.label,
                                          style: TextStyle(
                                            color: theme.textPrimary,
                                            fontSize: 14.5,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          style.subtitle,
                                          style: TextStyle(
                                            color: theme.textSecondary,
                                            fontSize: 12,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (selected)
                                    Icon(Icons.check_circle_rounded, color: theme.accent, size: 20),
                                ],
                              ),
                            ),
                          ),
                        ),
                      );
                    }),
                  ],
                ),
              ),
            ),
          );
        },
      );
}

/// CustomPainter for hyper-realistic LP vinyl grooves and anisotropic studio lighting sheen.
class _VinylGroovesPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final outerR = size.width / 2;

    // Deep studio matte black base disc
    final basePaint = Paint()
      ..shader = const RadialGradient(
        colors: [
          Color(0xFF0A0A0D),
          Color(0xFF141418),
          Color(0xFF0C0C0F),
          Color(0xFF16161B),
          Color(0xFF08080A),
        ],
        stops: [0.0, 0.48, 0.72, 0.90, 1.0],
      ).createShader(Rect.fromCircle(center: center, radius: outerR));
    canvas.drawCircle(center, outerR, basePaint);

    // Anisotropic diagonal specular sheen across the grooves
    final sheenPaint = Paint()
      ..shader = const SweepGradient(
        startAngle: -0.6,
        colors: [
          Color(0x00FFFFFF),
          Color(0x18FFFFFF),
          Color(0x04FFFFFF),
          Color(0x00FFFFFF),
          Color(0x16FFFFFF),
          Color(0x03FFFFFF),
          Color(0x00FFFFFF),
        ],
        stops: [0.0, 0.14, 0.28, 0.50, 0.64, 0.78, 1.0],
      ).createShader(Rect.fromCircle(center: center, radius: outerR));
    canvas.drawCircle(center, outerR, sheenPaint);

    // Fine concentric micro-grooves between center label (0.50 R) and rim (0.97 R)
    final groovePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.75;

    for (double frac = 0.53; frac <= 0.96; frac += 0.018) {
      final isTrackGap = ((frac * 100).round() % 11 == 0);
      groovePaint.color = Colors.white.withValues(alpha: isTrackGap ? 0.095 : 0.036);
      canvas.drawCircle(center, outerR * frac, groovePaint);
    }

    // Crisp outer beveled edge highlight
    final rimPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..color = Colors.white.withValues(alpha: 0.12);
    canvas.drawCircle(center, outerR - 1, rimPaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Realistic metallic tonearm + plinth + angled cartridge headshell with stylus needle.
class _TurntableTonearm extends StatelessWidget {
  final bool isPlaying;
  final double armLength;

  const _TurntableTonearm({
    required this.isPlaying,
    required this.armLength,
  });

  @override
  Widget build(BuildContext context) {
    final reduceMotion = AppSettings().reduceMotion;
    // Pivots gracefully onto the outer vinyl groove when playing, lifts away when paused
    final targetAngle = isPlaying ? 0.22 : -0.06;

    return SizedBox(
      width: 96,
      height: armLength + 68,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.topCenter,
        children: [
          // Matte dark pill-shaped turntable plinth base
          Positioned(
            top: 0,
            child: Container(
              width: 68,
              height: 118,
              decoration: BoxDecoration(
                color: const Color(0xFF0A0A0D),
                borderRadius: BorderRadius.circular(34),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.65),
                    blurRadius: 18,
                    offset: const Offset(0, 8),
                  ),
                ],
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.07),
                  width: 1,
                ),
              ),
            ),
          ),
          // Pivoting gimbal + metallic rod + cartridge headshell
          Positioned(
            top: 26,
            child: TweenAnimationBuilder<double>(
              tween: Tween<double>(end: targetAngle),
              duration: reduceMotion
                  ? Duration.zero
                  : const Duration(milliseconds: 520),
              curve: Curves.easeOutCubic,
              builder: (context, angle, child) {
                return Transform.rotate(
                  alignment: const Alignment(0, -0.84),
                  angle: angle,
                  child: child,
                );
              },
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Gimbal counterweight housing
                  Container(
                    width: 48,
                    height: 36,
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [Color(0xFF28282E), Color(0xFF141418)],
                      ),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.55),
                          blurRadius: 10,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Center(
                      child: Container(
                        width: 24,
                        height: 14,
                        decoration: BoxDecoration(
                          color: const Color(0xFF1C1C22),
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
                        ),
                      ),
                    ),
                  ),
                  // Brushed aluminum tonearm tube
                  Container(
                    width: 9,
                    height: armLength * 0.78,
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        begin: Alignment.centerLeft,
                        end: Alignment.centerRight,
                        colors: [
                          Color(0xFF8C9099),
                          Color(0xFFE7E9EE),
                          Color(0xFF6B6F78),
                        ],
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.55),
                          blurRadius: 10,
                          offset: const Offset(-4, 6),
                        ),
                      ],
                    ),
                  ),
                  // Angled matte black cartridge headshell + silver stylus pin
                  Transform.translate(
                    offset: const Offset(-5, -4),
                    child: Transform.rotate(
                      angle: 0.42,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 26,
                            height: 46,
                            decoration: BoxDecoration(
                              gradient: const LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: [Color(0xFF25252C), Color(0xFF111115)],
                              ),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.14),
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.65),
                                  blurRadius: 12,
                                  offset: const Offset(-3, 6),
                                ),
                              ],
                            ),
                          ),
                          // Stylus needle finger-lift accent
                          Transform.translate(
                            offset: const Offset(8, -10),
                            child: Transform.rotate(
                              angle: -0.75,
                              child: Container(
                                width: 3.2,
                                height: 15,
                                decoration: BoxDecoration(
                                  color: const Color(0xFFDDE0E6),
                                  borderRadius: BorderRadius.circular(2),
                                ),
                              ),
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
        ],
      ),
    );
  }
}

/// Reusable spinning LP vinyl disc (used both in compact slots and in full-screen turntable mode).
class ArgonVinylDisc extends StatefulWidget {
  final String? coverUrl;
  final bool isPlaying;
  final double size;
  final Color accentColor;
  final bool showTonearm;

  const ArgonVinylDisc({
    super.key,
    required this.coverUrl,
    required this.isPlaying,
    required this.size,
    required this.accentColor,
    this.showTonearm = true,
  });

  @override
  State<ArgonVinylDisc> createState() => _ArgonVinylDiscState();
}

class _ArgonVinylDiscState extends State<ArgonVinylDisc>
    with SingleTickerProviderStateMixin {
  late final AnimationController _spinController;

  @override
  void initState() {
    super.initState();
    _spinController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 14),
    );
    if (widget.isPlaying && !AppSettings().reduceMotion) {
      _spinController.repeat();
    }
  }

  @override
  void didUpdateWidget(covariant ArgonVinylDisc oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isPlaying != oldWidget.isPlaying) {
      if (widget.isPlaying && !AppSettings().reduceMotion) {
        _spinController.repeat();
      } else {
        _spinController.stop();
      }
    }
  }

  @override
  void dispose() {
    _spinController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final discSize = widget.size;
    final labelSize = discSize * 0.50;

    return SizedBox(
      width: discSize,
      height: discSize,
      child: Stack(
        alignment: Alignment.center,
        clipBehavior: Clip.none,
        children: [
          RepaintBoundary(
            child: AnimatedBuilder(
              animation: _spinController,
              builder: (context, child) {
                return Transform.rotate(
                  angle: _spinController.value * 2 * math.pi,
                  child: child,
                );
              },
            child: Container(
              width: discSize,
              height: discSize,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.54),
                    blurRadius: 20,
                    spreadRadius: 0,
                    offset: const Offset(0, 10),
                  ),
                ],
              ),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  CustomPaint(
                    size: Size(discSize, discSize),
                    painter: _VinylGroovesPainter(),
                  ),
                  // Crisp center artwork label (384px cap keeps Vinyl GPU texture memory lean)
                  ClipOval(
                    child: ArgonArtworkImage(
                      url: widget.coverUrl,
                      width: labelSize,
                      height: labelSize,
                      targetResolution: 384,
                      borderRadius: BorderRadius.circular(labelSize / 2),
                      showGlassBorder: false,
                    ),
                  ),
                  // Inner label rim shadow
                  Container(
                    width: labelSize,
                    height: labelSize,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: Colors.black.withValues(alpha: 0.45),
                        width: 2.5,
                      ),
                    ),
                  ),
                  // Subtle center spindle dot
                  Container(
                    width: (discSize * 0.032).clamp(10.0, 18.0),
                    height: (discSize * 0.032).clamp(10.0, 18.0),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: const Color(0xFF0A0A0D),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.24),
                        width: 1.5,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          ),
          if (widget.showTonearm)
            Positioned(
              top: 4,
              right: 4,
              child: _TurntableTonearm(
                isPlaying: widget.isPlaying,
                armLength: discSize * 0.56,
              ),
            ),
        ],
      ),
    );
  }
}

/// Full-bleed Studio Turntable Vinyl Mode matching the reference screenshot:
/// Warm blurred album-art backdrop, floating black LP vinyl with concentric grooves &
/// center cover label, sleek silver pivoting tonearm, right-hand synchronized scrolling
/// lyrics with three-dot instrumental pulse, centered serif title/artist, and floating
/// frosted bottom dock (progress scrubber, left repeat/autoplay/shuffle pill, center
/// transport, right volume pill with larger slider, and corner exit fullscreen toggle).
class ArgonVinylFullscreenStage extends StatefulWidget {
  final PlayerController controller;
  final Track track;
  final Color ambientColor;
  final bool isPlaying;
  final VoidCallback onClose;
  final VoidCallback onOpenStylePicker;
  final VoidCallback onOpenMoreActions;
  final VoidCallback onToggleLike;
  final bool isLiked;

  const ArgonVinylFullscreenStage({
    super.key,
    required this.controller,
    required this.track,
    required this.ambientColor,
    required this.isPlaying,
    required this.onClose,
    required this.onOpenStylePicker,
    required this.onOpenMoreActions,
    required this.onToggleLike,
    required this.isLiked,
  });

  @override
  State<ArgonVinylFullscreenStage> createState() => _ArgonVinylFullscreenStageState();
}

class _ArgonVinylFullscreenStageState extends State<ArgonVinylFullscreenStage> {
  bool _showLyricsPanel = true;
  bool _showQueuePanel = false;
  final ScrollController _lyricsScrollCtrl = ScrollController();
  int _lastScrolledLyricIdx = -1;

  @override
  void dispose() {
    _lyricsScrollCtrl.dispose();
    super.dispose();
  }

  String _formatTime(int ms) {
    if (ms <= 0) return '0:00';
    final totalSec = ms ~/ 1000;
    return '${totalSec ~/ 60}:${(totalSec % 60).toString().padLeft(2, '0')}';
  }

  void _scrollToLyricIndex(int idx) {
    if (idx < 0 || idx == _lastScrolledLyricIdx || !_lyricsScrollCtrl.hasClients) {
      return;
    }
    _lastScrolledLyricIdx = idx;
    final targetOffset = (idx * 56.0 - 90.0)
        .clamp(0.0, _lyricsScrollCtrl.position.maxScrollExtent);
    _lyricsScrollCtrl.animateTo(
      targetOffset,
      duration: const Duration(milliseconds: 380),
      curve: Curves.easeOutCubic,
    );
  }

  Widget _buildSleekTonearm(double discSize) {
    final reduceMotion = AppSettings().reduceMotion;
    final targetAngle = widget.isPlaying ? 0.34 : 0.04;
    final armLength = discSize * 0.70;

    return SizedBox(
      width: 96,
      height: armLength + 54,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.topCenter,
        children: [
          // Top pivot mount stem
          Positioned(
            top: 0,
            child: Container(
              width: 14,
              height: 44,
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.24),
                borderRadius: BorderRadius.circular(999),
              ),
            ),
          ),
          // Rotating sleek silver tonearm rod + rectangular cartridge head
          Positioned(
            top: 28,
            child: TweenAnimationBuilder<double>(
              tween: Tween<double>(end: targetAngle),
              duration: reduceMotion
                  ? Duration.zero
                  : const Duration(milliseconds: 520),
              curve: Curves.easeOutCubic,
              builder: (context, angle, child) {
                return Transform.rotate(
                  alignment: const Alignment(0, -0.90),
                  angle: angle,
                  child: child,
                );
              },
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Circular pivot ring with bright center stud
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: const Color(0xFF3E3D3A).withValues(alpha: 0.85),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.28),
                        width: 1.4,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.45),
                          blurRadius: 12,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Center(
                      child: Container(
                        width: 14,
                        height: 14,
                        decoration: const BoxDecoration(
                          shape: BoxShape.circle,
                          color: Color(0xFFEAE7DF),
                        ),
                      ),
                    ),
                  ),
                  // Thin polished metallic tonearm rod
                  Container(
                    width: 4.5,
                    height: armLength * 0.78,
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        begin: Alignment.centerLeft,
                        end: Alignment.centerRight,
                        colors: [
                          Color(0xFFC2C0BA),
                          Color(0xFFF6F4EE),
                          Color(0xFFA2A09A),
                        ],
                      ),
                      borderRadius: BorderRadius.circular(3),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.48),
                          blurRadius: 10,
                          offset: const Offset(-2, 4),
                        ),
                      ],
                    ),
                  ),
                  // Clean rectangular cartridge / stylus headshell
                  Transform.translate(
                    offset: const Offset(0, -2),
                    child: Container(
                      width: 22,
                      height: 30,
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Color(0xFFAFAEA8), Color(0xFF7D7C78)],
                        ),
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.22),
                          width: 0.8,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.52),
                            blurRadius: 12,
                            offset: const Offset(0, 5),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTopUtilityPill({
    required IconData icon,
    required bool active,
    required String tooltip,
    required VoidCallback onTap,
  }) {
    return Tooltip(
      message: tooltip,
      child: PressableScale(
        onPressed: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: active
                ? const Color(0xFFD4C9A8).withValues(alpha: 0.34)
                : Colors.white.withValues(alpha: 0.08),
            border: Border.all(
              color: active
                  ? const Color(0xFFF2E7C6).withValues(alpha: 0.55)
                  : Colors.white.withValues(alpha: 0.14),
            ),
          ),
          child: Icon(
            icon,
            size: 18,
            color: active ? const Color(0xFFFFF8E6) : Colors.white.withValues(alpha: 0.78),
          ),
        ),
      ),
    );
  }

  Widget _buildVinylCenterStage(double discSize) {
    return SizedBox(
      width: discSize + 44,
      height: discSize + 24,
      child: Stack(
        alignment: Alignment.center,
        clipBehavior: Clip.none,
        children: [
          RepaintBoundary(
            child: CoverArtModeTrigger(
              onOpenStylePicker: widget.onOpenStylePicker,
              onOpenMoreActions: widget.onOpenMoreActions,
              child: ArgonVinylDisc(
                coverUrl: widget.track.coverUrl,
                isPlaying: widget.isPlaying,
                size: discSize,
                accentColor: widget.ambientColor,
                showTonearm: false,
              ),
            ),
          ),
          // Sleek silver tonearm resting on upper-right rim matching screenshot
          Positioned(
            top: -16,
            right: -6,
            child: IgnorePointer(
              child: _buildSleekTonearm(discSize),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSyncedLyricsColumn(double height) {
    return SizedBox(
      height: height,
      child: ValueListenableBuilder<int>(
        valueListenable: widget.controller.positionNotifier,
        builder: (context, posMs, _) {
          final lyrics = widget.controller.lyricsData;
          final activeIdx = widget.controller.activeLyricLineIndex;
          if (lyrics == null || lyrics.lines.isEmpty) {
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildThreeDotPulse(posMs),
                  const SizedBox(height: 16),
                  Text(
                    'Listening to ${widget.track.title}',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.55),
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Tap to open full lyrics studio',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.36),
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            );
          }

          WidgetsBinding.instance.addPostFrameCallback((_) {
            _scrollToLyricIndex(activeIdx);
          });

          return ShaderMask(
            shaderCallback: (bounds) => const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Colors.transparent,
                Colors.white,
                Colors.white,
                Colors.transparent,
              ],
              stops: [0.0, 0.14, 0.84, 1.0],
            ).createShader(bounds),
            blendMode: BlendMode.dstIn,
            child: ListView.builder(
              controller: _lyricsScrollCtrl,
              padding: const EdgeInsets.symmetric(vertical: 42),
              itemCount: lyrics.lines.length,
              itemBuilder: (context, index) {
                final line = lyrics.lines[index];
                final isCurrent = index == activeIdx;
                final isPast = index < activeIdx;

                if (line.isInstrumentalBreak || line.text.trim().isEmpty) {
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    child: _buildThreeDotPulse(posMs, active: isCurrent),
                  );
                }

                return GestureDetector(
                  onTap: () {
                    if (line.startMs > 0) {
                      widget.controller.seek(line.startMs);
                    }
                  },
                  child: AnimatedPadding(
                    duration: const Duration(milliseconds: 240),
                    padding: EdgeInsets.symmetric(
                      vertical: isCurrent ? 10 : 7,
                    ),
                    child: AnimatedDefaultTextStyle(
                      duration: const Duration(milliseconds: 240),
                      style: TextStyle(
                        color: isCurrent
                            ? const Color(0xFFFAF6EB)
                            : Colors.white.withValues(alpha: isPast ? 0.24 : 0.34),
                        fontSize: isCurrent ? 25 : 22,
                        fontWeight: isCurrent ? FontWeight.w800 : FontWeight.w600,
                        height: 1.32,
                        letterSpacing: -0.2,
                      ),
                      child: Text(
                        line.text,
                        textAlign: TextAlign.left,
                      ),
                    ),
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }

  Widget _buildThreeDotPulse(int posMs, {bool active = true}) {
    final phase = ((posMs ~/ 420) % 3);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: List.generate(3, (i) {
        final lit = active && i <= phase;
        return AnimatedContainer(
          duration: const Duration(milliseconds: 240),
          margin: const EdgeInsets.only(right: 10),
          width: lit ? 9 : 7,
          height: lit ? 9 : 7,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: lit
                ? const Color(0xFFFFF8E8)
                : Colors.white.withValues(alpha: 0.32),
          ),
        );
      }),
    );
  }

  Widget _buildQueueColumn(double height) {
    final queue = widget.controller.queue;
    final curIdx = widget.controller.queueIndex;
    return SizedBox(
      height: height,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'UP NEXT',
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.55),
              fontSize: 11,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.5,
            ),
          ),
          const SizedBox(height: 10),
          Expanded(
            child: ListView.builder(
              itemCount: queue.length,
              itemBuilder: (context, idx) {
                final t = queue[idx];
                final isCurr = idx == curIdx;
                return InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => widget.controller.jumpToQueueIndex(idx),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    margin: const EdgeInsets.only(bottom: 4),
                    decoration: BoxDecoration(
                      color: isCurr
                          ? Colors.white.withValues(alpha: 0.12)
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(6),
                          child: ArgonArtworkImage(
                            url: t.coverUrl,
                            width: 36,
                            height: 36,
                            targetResolution: 200,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                t.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: isCurr ? const Color(0xFFF6E3AC) : Colors.white,
                                  fontWeight: isCurr ? FontWeight.w700 : FontWeight.w500,
                                  fontSize: 13,
                                ),
                              ),
                              Text(
                                t.artistName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.58),
                                  fontSize: 11.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFloatingGlassDock(bool isWide) {
    final dockBg = Color.lerp(const Color(0xFF2B241A), widget.ambientColor, 0.25)!
        .withValues(alpha: 0.84);

    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: isWide ? 820 : double.infinity),
      child: RepaintBoundary(
        child: Container(
          key: const Key('vinyl_floating_bottom_dock'),
          padding: EdgeInsets.fromLTRB(isWide ? 28 : 16, 14, isWide ? 28 : 16, 16),
          decoration: BoxDecoration(
            color: dockBg,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.16),
              width: 1.0,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.30),
                blurRadius: 18,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Full-width progress scrubber + timestamps
                ValueListenableBuilder<int>(
                  valueListenable: widget.controller.positionNotifier,
                  builder: (context, posMs, _) {
                    final dur = widget.controller.durationMs;
                    final frac = dur > 0 ? (posMs / dur).clamp(0.0, 1.0) : 0.0;
                    return Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SliderTheme(
                          data: SliderTheme.of(context).copyWith(
                            trackHeight: 3.5,
                            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5.5),
                            overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
                            activeTrackColor: const Color(0xFFF6EFE0),
                            inactiveTrackColor: Colors.white.withValues(alpha: 0.18),
                            thumbColor: const Color(0xFFFFFAF0),
                          ),
                          child: Slider(
                            value: frac,
                            onChanged: dur > 0
                                ? (v) => widget.controller.seek((v * dur).round())
                                : null,
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                _formatTime(dur > 0 ? posMs.clamp(0, dur) : posMs),
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.65),
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                _formatTime(dur),
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.65),
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 8),
                // Controls Row: [Left pill: Repeat, Autoplay, Shuffle] [Center: Prev, Play, Next] [Right pill: Volume + Large Slider]
                Row(
                  children: [
                    // Left Frosted Mode Pill
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.10),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Tooltip(
                            message: widget.controller.repeatModeTooltip,
                            child: InkWell(
                              onTap: widget.controller.toggleRepeat,
                              borderRadius: BorderRadius.circular(999),
                              child: Padding(
                                padding: const EdgeInsets.all(6),
                                child: Icon(
                                  widget.controller.repeatMode == RepeatMode.one
                                      ? Icons.repeat_one_rounded
                                      : Icons.repeat_rounded,
                                  size: 18,
                                  color: widget.controller.repeatMode != RepeatMode.off
                                      ? const Color(0xFFF6E3AC)
                                      : Colors.white.withValues(alpha: 0.68),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 4),
                          Tooltip(
                            message: 'Autoplay Radio',
                            child: InkWell(
                              onTap: () {
                                AppSettings().setAutoplay(!AppSettings().autoplay);
                                setState(() {});
                              },
                              borderRadius: BorderRadius.circular(999),
                              child: Padding(
                                padding: const EdgeInsets.all(6),
                                child: Icon(
                                  Icons.all_inclusive_rounded,
                                  size: 18,
                                  color: AppSettings().autoplay
                                      ? const Color(0xFFF6E3AC)
                                      : Colors.white.withValues(alpha: 0.55),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 4),
                          Tooltip(
                            message: 'Shuffle',
                            child: InkWell(
                              onTap: widget.controller.toggleShuffle,
                              borderRadius: BorderRadius.circular(999),
                              child: Padding(
                                padding: const EdgeInsets.all(6),
                                child: Icon(
                                  Icons.shuffle_rounded,
                                  size: 18,
                                  color: widget.controller.isShuffle
                                      ? const Color(0xFFF6E3AC)
                                      : Colors.white.withValues(alpha: 0.68),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Spacer(),
                    // Center Transport Controls
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          icon: const Icon(Icons.skip_previous_rounded, color: Colors.white, size: 24),
                          tooltip: 'Previous',
                          onPressed: widget.controller.previous,
                        ),
                        const SizedBox(width: 8),
                        PressableScale(
                          onPressed: widget.controller.togglePlayPause,
                          child: Container(
                            width: 46,
                            height: 46,
                            decoration: const BoxDecoration(
                              color: Color(0xFFF5EFE1),
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              widget.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                              color: const Color(0xFF1A1713),
                              size: 26,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        IconButton(
                          icon: const Icon(Icons.skip_next_rounded, color: Colors.white, size: 24),
                          tooltip: 'Next',
                          onPressed: widget.controller.next,
                        ),
                      ],
                    ),
                    const Spacer(),
                    // Right Frosted Volume Pill with Larger Volume Slider
                    if (isWide)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.10),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            InkWell(
                              onTap: () {
                                if (widget.controller.volume > 0.01) {
                                  widget.controller.setVolume(0.0);
                                } else {
                                  widget.controller.setVolume(0.8);
                                }
                              },
                              child: Icon(
                                widget.controller.volume <= 0.01
                                    ? Icons.volume_off_rounded
                                    : Icons.volume_up_rounded,
                                size: 18,
                                color: Colors.white.withValues(alpha: 0.86),
                              ),
                            ),
                            const SizedBox(width: 6),
                            SizedBox(
                              key: const Key('vinyl_large_volume_slider'),
                              width: 136,
                              child: SliderTheme(
                                data: SliderTheme.of(context).copyWith(
                                  trackHeight: 5.0,
                                  thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7.0),
                                  overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
                                  activeTrackColor: const Color(0xFFF6EFE0),
                                  inactiveTrackColor: Colors.white.withValues(alpha: 0.22),
                                  thumbColor: const Color(0xFFFFFAF0),
                                ),
                                child: Slider(
                                  value: widget.controller.volume,
                                  onChanged: widget.controller.setVolume,
                                ),
                              ),
                            ),
                          ],
                        ),
                      )
                    else
                      IconButton(
                        icon: Icon(
                          widget.isLiked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                          color: widget.isLiked ? const Color(0xFFFF4D6D) : Colors.white,
                        ),
                        onPressed: widget.onToggleLike,
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final isWide = size.width >= 820;
    final discSize = isWide
        ? math.min(size.height * 0.48, size.width * 0.34).clamp(260.0, 390.0)
        : math.min(size.width * 0.68, size.height * 0.34).clamp(210.0, 310.0);
    final panelHeight = isWide ? discSize + 18 : 190.0;

    final warmBase = Color.lerp(const Color(0xFF4A4336), widget.ambientColor, 0.38)!;
    final warmDark = Color.lerp(const Color(0xFF1D1A15), widget.ambientColor, 0.22)!;

    return Scaffold(
      backgroundColor: warmDark,
      body: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onVerticalDragEnd: (details) {
          final v = details.primaryVelocity;
          if (v != null && v > 180) {
            widget.onClose();
          } else if (v != null && v < -240) {
            FullscreenLyricsScreen.show(context, widget.controller);
          }
        },
        onHorizontalDragEnd: (details) {
          final v = details.primaryVelocity;
          if (v != null) {
            if (v < -220) {
              widget.controller.next();
            } else if (v > 220) {
              widget.controller.previous();
            }
          }
        },
        child: Stack(
          fit: StackFit.expand,
          children: [
            // Zero-saveLayer silky ambient artwork backdrop (28px bilinear upscale = smooth blur, 0 MB GPU blur textures)
            if (widget.track.coverUrl != null && widget.track.coverUrl!.isNotEmpty)
              Image.network(
                ArtworkUtils.getHighResUrl(widget.track.coverUrl, targetSize: 120),
                width: size.width,
                height: size.height,
                cacheWidth: 28,
                fit: BoxFit.cover,
                filterQuality: FilterQuality.medium,
                color: warmDark.withValues(alpha: 0.44),
                colorBlendMode: BlendMode.darken,
                errorBuilder: (_, __, ___) => const SizedBox.shrink(),
              ),
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: const Alignment(-0.15, -0.25),
                  radius: 1.3,
                  colors: [
                    warmBase.withValues(alpha: 0.45),
                    warmDark.withValues(alpha: 0.72),
                    const Color(0xFF14120F).withValues(alpha: 0.88),
                  ],
                  stops: const [0.0, 0.56, 1.0],
                ),
              ),
            ),

            // Foreground stage
            SafeArea(
              child: Padding(
                padding: EdgeInsets.fromLTRB(isWide ? 36 : 16, 14, isWide ? 36 : 16, 14),
                child: Column(
                  children: [
                    // Top Bar: subtle left back chevron + top-right 3 utility pills matching screenshot
                    Row(
                      children: [
                        _buildTopUtilityPill(
                          icon: Icons.keyboard_arrow_down_rounded,
                          active: false,
                          tooltip: 'Minimize Player',
                          onTap: widget.onClose,
                        ),
                        const Spacer(),
                        _buildTopUtilityPill(
                          icon: Icons.album_outlined,
                          active: false,
                          tooltip: 'Switch Now Playing Mode',
                          onTap: widget.onOpenStylePicker,
                        ),
                        const SizedBox(width: 10),
                        _buildTopUtilityPill(
                          icon: Icons.chat_bubble_outline_rounded,
                          active: _showLyricsPanel && !_showQueuePanel,
                          tooltip: 'Synced Lyrics',
                          onTap: () => setState(() {
                            _showLyricsPanel = !_showLyricsPanel || _showQueuePanel;
                            _showQueuePanel = false;
                          }),
                        ),
                        const SizedBox(width: 10),
                        _buildTopUtilityPill(
                          icon: Icons.queue_music_rounded,
                          active: _showQueuePanel,
                          tooltip: 'Up Next Queue',
                          onTap: () => setState(() {
                            _showQueuePanel = !_showQueuePanel;
                          }),
                        ),
                      ],
                    ),

                    // Center Vinyl + Lyrics/Queue Split Stage
                    Expanded(
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 1060),
                          child: isWide
                              ? Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  crossAxisAlignment: CrossAxisAlignment.center,
                                  children: [
                                    _buildVinylCenterStage(discSize),
                                    if (_showLyricsPanel || _showQueuePanel) ...[
                                      const SizedBox(width: 56),
                                      Expanded(
                                        child: _showQueuePanel
                                            ? _buildQueueColumn(panelHeight)
                                            : _buildSyncedLyricsColumn(panelHeight),
                                      ),
                                    ],
                                  ],
                                )
                              : SingleChildScrollView(
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      _buildVinylCenterStage(discSize),
                                      if (_showLyricsPanel || _showQueuePanel) ...[
                                        const SizedBox(height: 18),
                                        _showQueuePanel
                                            ? _buildQueueColumn(panelHeight)
                                            : _buildSyncedLyricsColumn(panelHeight),
                                      ],
                                    ],
                                  ),
                                ),
                        ),
                      ),
                    ),

                    // Centered Serif Song Title + Artist Subtitle matching screenshot
                    Padding(
                      padding: const EdgeInsets.only(top: 6, bottom: 16),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            widget.track.title,
                            textAlign: TextAlign.center,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontFamily: 'Georgia',
                              color: Color(0xFFFAF4E6),
                              fontSize: 32,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.4,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            widget.track.artistName,
                            textAlign: TextAlign.center,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.65),
                              fontSize: 13.5,
                              fontWeight: FontWeight.w500,
                              letterSpacing: 0.4,
                            ),
                          ),
                        ],
                      ),
                    ),

                    // Floating Frosted Bottom Player Dock + Bottom-Right Collapse Icon
                    Stack(
                      alignment: Alignment.center,
                      children: [
                        _buildFloatingGlassDock(isWide),
                        if (isWide)
                          Positioned(
                            right: 0,
                            bottom: 8,
                            child: Tooltip(
                              message: 'Exit Fullscreen',
                              child: IconButton(
                                icon: Icon(
                                  Icons.close_fullscreen_rounded,
                                  color: Colors.white.withValues(alpha: 0.72),
                                  size: 20,
                                ),
                                onPressed: widget.onClose,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Full-bleed Cinema Music Video Mode matching the user's MV screenshot:
/// Edge-to-edge full-screen music video (with optional portrait->landscape rotation on mobile),
/// clean floating lyric subtitle line, whisper-thin scrubber edge, and auto-hiding minimal HUD.
class ArgonVideoLyricsStage extends StatefulWidget {
  final PlayerController controller;
  final Track track;
  final bool hasMusicVideo;
  final VoidCallback onClose;
  final VoidCallback onOpenStylePicker;
  final VoidCallback? onOpenMoreActions;
  final Color ambientColor;

  const ArgonVideoLyricsStage({
    super.key,
    required this.controller,
    required this.track,
    required this.hasMusicVideo,
    required this.onClose,
    required this.onOpenStylePicker,
    this.onOpenMoreActions,
    required this.ambientColor,
  });

  @override
  State<ArgonVideoLyricsStage> createState() => _ArgonVideoLyricsStageState();
}

class _ArgonVideoLyricsStageState extends State<ArgonVideoLyricsStage> {
  bool _showHud = true;
  bool _landscapeMode = false;
  Timer? _hudTimer;

  @override
  void initState() {
    super.initState();
    _armHudTimer();
  }

  @override
  void dispose() {
    _hudTimer?.cancel();
    if (_landscapeMode && (Platform.isAndroid || Platform.isIOS)) {
      SystemChrome.setPreferredOrientations([
        DeviceOrientation.portraitUp,
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }
    super.dispose();
  }

  void _armHudTimer() {
    _hudTimer?.cancel();
    _hudTimer = Timer(const Duration(seconds: 4), () {
      if (mounted && _showHud) {
        setState(() => _showHud = false);
      }
    });
  }

  void _toggleHud() {
    setState(() => _showHud = !_showHud);
    if (_showHud) _armHudTimer();
  }

  void _toggleLandscape() {
    setState(() => _landscapeMode = !_landscapeMode);
    if (Platform.isAndroid || Platform.isIOS) {
      if (_landscapeMode) {
        SystemChrome.setPreferredOrientations([
          DeviceOrientation.landscapeLeft,
          DeviceOrientation.landscapeRight,
        ]);
        SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
      } else {
        SystemChrome.setPreferredOrientations([
          DeviceOrientation.portraitUp,
          DeviceOrientation.landscapeLeft,
          DeviceOrientation.landscapeRight,
        ]);
        SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      }
    }
    _armHudTimer();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final isMobile = !kIsWeb && (Platform.isAndroid || Platform.isIOS);

    return Scaffold(
      backgroundColor: Colors.black,
      body: CoverArtModeTrigger(
        onOpenStylePicker: widget.onOpenStylePicker,
        onOpenMoreActions: widget.onOpenMoreActions,
        child: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onTap: _toggleHud,
          child: Stack(
            fit: StackFit.expand,
            children: [
              // 1. Edge-to-edge Music Video (or crisp high-res artwork cinema fallback)
              if (widget.hasMusicVideo)
                MusicVideoPlayerWidget(
                  videoId: widget.track.id,
                  title: widget.track.title,
                  artist: widget.track.artistName,
                  trackDurationMs: widget.track.durationMs,
                  controller: widget.controller,
                  borderRadius: BorderRadius.zero,
                  isFullscreen: true,
                  isLandscapeLocked: _landscapeMode,
                  onToggleLandscape: isMobile ? _toggleLandscape : null,
                  onBackToSong: widget.onOpenStylePicker,
                )
              else
                Stack(
                  fit: StackFit.expand,
                  children: [
                    ArgonArtworkImage(
                      url: widget.track.coverUrl,
                      width: size.width,
                      height: size.height,
                      targetResolution: 1200,
                      fit: BoxFit.cover,
                      borderRadius: BorderRadius.zero,
                      showGlassBorder: false,
                    ),
                    Container(color: Colors.black.withValues(alpha: 0.25)),
                  ],
                ),

              // 2. Subtle top & bottom cinema vignettes only when HUD or lyrics visible
              IgnorePointer(
                child: AnimatedOpacity(
                  opacity: _showHud ? 1.0 : 0.35,
                  duration: const Duration(milliseconds: 260),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.black.withValues(alpha: _showHud ? 0.56 : 0.0),
                          Colors.transparent,
                          Colors.transparent,
                          Colors.black.withValues(alpha: 0.65),
                        ],
                        stops: const [0.0, 0.24, 0.72, 1.0],
                      ),
                    ),
                  ),
                ),
              ),

              // 3. Clean cinema floating lyric subtitle (only when MusicVideoPlayerWidget
              // is not already rendering side-by-side or bottom lyrics)
              if (!(widget.hasMusicVideo &&
                  AppSettings().musicVideoLyricsPosition != 'off'))
                Positioned(
                left: 24,
                right: 24,
                bottom: _showHud ? 92 : 24,
                child: IgnorePointer(
                  child: ValueListenableBuilder<int>(
                    valueListenable: widget.controller.positionNotifier,
                    builder: (context, _, __) {
                      final lyrics = widget.controller.lyricsData;
                      final idx = widget.controller.activeLyricLineIndex;
                      if (lyrics == null ||
                          lyrics.lines.isEmpty ||
                          idx < 0 ||
                          idx >= lyrics.lines.length ||
                          lyrics.lines[idx].isInstrumentalBreak) {
                        return const SizedBox.shrink();
                      }
                      final line = lyrics.lines[idx].text.trim();
                      if (line.isEmpty) return const SizedBox.shrink();
                      return AnimatedSwitcher(
                        duration: const Duration(milliseconds: 220),
                        child: Text(
                          line,
                          key: ValueKey(idx),
                          textAlign: TextAlign.center,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                            height: 1.25,
                            shadows: [
                              Shadow(color: Colors.black, blurRadius: 12, offset: Offset(0, 2)),
                              Shadow(color: Colors.black87, blurRadius: 4, offset: Offset(0, 1)),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),

              // 4. Whisper-thin progress indicator edge along bottom when HUD is hidden
              if (!_showHud)
                Positioned(
                  left: 20,
                  right: 20,
                  bottom: 10,
                  child: IgnorePointer(
                    child: ValueListenableBuilder<int>(
                      valueListenable: widget.controller.positionNotifier,
                      builder: (context, posMs, _) {
                        final dur = widget.controller.durationMs;
                        final progress = dur > 0 ? (posMs / dur).clamp(0.0, 1.0) : 0.0;
                        return ClipRRect(
                          borderRadius: BorderRadius.circular(2),
                          child: LinearProgressIndicator(
                            value: progress,
                            minHeight: 2.5,
                            backgroundColor: Colors.white.withValues(alpha: 0.18),
                            valueColor: AlwaysStoppedAnimation<Color>(
                              Colors.white.withValues(alpha: 0.85),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),

              // 5. Minimal auto-hiding HUD (Top Bar + Compact Bottom Transport)
              IgnorePointer(
                ignoring: !_showHud,
                child: AnimatedOpacity(
                  opacity: _showHud ? 1.0 : 0.0,
                  duration: const Duration(milliseconds: 220),
                  child: SafeArea(
                    child: Column(
                      children: [
                        // Top bar
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                          child: Row(
                            children: [
                              _hudCircleButton(
                                icon: Icons.keyboard_arrow_down_rounded,
                                onTap: widget.onClose,
                                tooltip: 'Close',
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      widget.track.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 15,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    Text(
                                      widget.track.artistName,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: Colors.white.withValues(alpha: 0.72),
                                        fontSize: 12,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              if (isMobile) ...[
                                _hudCircleButton(
                                  icon: _landscapeMode
                                      ? Icons.screen_lock_portrait_rounded
                                      : Icons.screen_rotation_rounded,
                                  onTap: _toggleLandscape,
                                  tooltip: _landscapeMode ? 'Portrait' : 'Landscape MV',
                                ),
                                const SizedBox(width: 8),
                              ],
                              _hudCircleButton(
                                icon: Icons.auto_awesome_rounded,
                                onTap: widget.onOpenStylePicker,
                                tooltip: 'Switch Player Mode',
                              ),
                              if (widget.onOpenMoreActions != null) ...[
                                const SizedBox(width: 8),
                                _hudCircleButton(
                                  icon: Icons.more_horiz_rounded,
                                  onTap: widget.onOpenMoreActions!,
                                  tooltip: 'More Options',
                                ),
                              ],
                            ],
                          ),
                        ),
                        const Spacer(),
                        // Compact translucent bottom playback bar
                        Padding(
                          padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              ValueListenableBuilder<int>(
                                valueListenable: widget.controller.positionNotifier,
                                builder: (context, posMs, _) {
                                  final dur = widget.controller.durationMs;
                                  final frac = dur > 0 ? (posMs / dur).clamp(0.0, 1.0) : 0.0;
                                  return SliderTheme(
                                    data: SliderTheme.of(context).copyWith(
                                      trackHeight: 3,
                                      thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5.5),
                                      activeTrackColor: Colors.white,
                                      inactiveTrackColor: Colors.white.withValues(alpha: 0.24),
                                      thumbColor: Colors.white,
                                    ),
                                    child: Slider(
                                      value: frac,
                                      onChanged: dur > 0
                                          ? (v) {
                                              _armHudTimer();
                                              widget.controller.seek((v * dur).round());
                                            }
                                          : null,
                                    ),
                                  );
                                },
                              ),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  IconButton(
                                    onPressed: () {
                                      _armHudTimer();
                                      widget.controller.previous();
                                    },
                                    icon: const Icon(Icons.skip_previous_rounded, color: Colors.white, size: 28),
                                  ),
                                  const SizedBox(width: 14),
                                  _hudCircleButton(
                                    icon: widget.controller.isPlaying
                                        ? Icons.pause_rounded
                                        : Icons.play_arrow_rounded,
                                    size: 48,
                                    iconSize: 28,
                                    onTap: () {
                                      _armHudTimer();
                                      widget.controller.togglePlayPause();
                                    },
                                  ),
                                  const SizedBox(width: 14),
                                  IconButton(
                                    onPressed: () {
                                      _armHudTimer();
                                      widget.controller.next();
                                    },
                                    icon: const Icon(Icons.skip_next_rounded, color: Colors.white, size: 28),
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
            ],
          ),
        ),
      ),
    );
  }

  Widget _hudCircleButton({
    required IconData icon,
    required VoidCallback onTap,
    double size = 40,
    double iconSize = 22,
    String? tooltip,
  }) {
    final btn = PressableScale(
      onPressed: onTap,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.44),
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
        ),
        child: Icon(icon, color: Colors.white, size: iconSize),
      ),
    );
    return tooltip != null ? Tooltip(message: tooltip, child: btn) : btn;
  }
}
