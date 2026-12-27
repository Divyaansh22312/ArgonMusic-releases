import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../core/settings/app_settings.dart';

/// Native Android Gyroscope bridge for HoloDeck 3D perspective Player.
class HoloDeckSensorBridge {
  static const MethodChannel _method = MethodChannel('com.argonmusic.player/sensors');
  static const EventChannel _gyroStream = EventChannel('com.argonmusic.player/gyro_stream');

  static bool? _cachedHasGyro;

  static Future<bool> hasGyroscope() async {
    if (_cachedHasGyro != null) return _cachedHasGyro!;
    if (!Platform.isAndroid) {
      // Desktop uses mouse parallax; hardware gyroscope is Android mobile-only.
      _cachedHasGyro = false;
      return false;
    }
    try {
      final res = await _method.invokeMethod<bool>('hasGyroscope');
      _cachedHasGyro = res ?? false;
      return _cachedHasGyro!;
    } catch (_) {
      _cachedHasGyro = false;
      return false;
    }
  }

  static Stream<Offset> tiltStream() {
    if (!Platform.isAndroid) {
      return const Stream.empty();
    }
    return _gyroStream.receiveBroadcastStream().map((event) {
      if (event is List && event.length >= 2) {
        final x = (event[0] as num).toDouble().clamp(-1.0, 1.0);
        final y = (event[1] as num).toDouble().clamp(-1.0, 1.0);
        return Offset(x, y);
      }
      return Offset.zero;
    });
  }
}

/// HoloDeck 3D Interactive Artwork Container:
/// - Gyroscope sensor tilt (Android devices with gyroscope) + mouse hover (Windows)
/// - Touch-and-drag 3D card rotation with spring return animation
/// - Layered depth shadows & specular light sheen
/// - Liquidy-flowy ripple morph transition when switching tracks
class HoloDeckArtwork extends StatefulWidget {
  final String trackKey;
  final Widget child;
  final double size;
  final BorderRadius borderRadius;
  final Color accentColor;

  const HoloDeckArtwork({
    super.key,
    required this.trackKey,
    required this.child,
    required this.size,
    this.borderRadius = const BorderRadius.all(Radius.circular(24)),
    this.accentColor = Colors.white,
  });

  @override
  State<HoloDeckArtwork> createState() => _HoloDeckArtworkState();
}

class _HoloDeckArtworkState extends State<HoloDeckArtwork>
    with TickerProviderStateMixin {
  final ValueNotifier<Offset> _dragTiltNotifier = ValueNotifier<Offset>(Offset.zero);
  final ValueNotifier<Offset> _sensorTiltNotifier = ValueNotifier<Offset>(Offset.zero);
  StreamSubscription<Offset>? _gyroSub;

  late final AnimationController _springController;
  late final AnimationController _liquidController;
  Animation<Offset>? _springAnim;

  @override
  void initState() {
    super.initState();
    _springController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 520),
    )..addListener(() {
        if (_springAnim != null && mounted) {
          _dragTiltNotifier.value = _springAnim!.value;
        }
      });

    _liquidController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 780),
    );

    AppSettings().addListener(_onSettingsChanged);
    _bindGyro();
  }

  void _onSettingsChanged() {
    if (!mounted) return;
    final active = AppSettings().holoDeckEnabled && !AppSettings().batterySaverMode;
    if (active && _gyroSub == null) {
      _bindGyro();
    } else if (!active && _gyroSub != null) {
      _gyroSub?.cancel();
      _gyroSub = null;
    }
    setState(() {});
  }

  Future<void> _bindGyro() async {
    if (!AppSettings().holoDeckEnabled || AppSettings().batterySaverMode) return;
    if (await HoloDeckSensorBridge.hasGyroscope()) {
      await _gyroSub?.cancel();
      _gyroSub = HoloDeckSensorBridge.tiltStream().listen(
        (offset) {
          if (!mounted) return;
          final prev = _sensorTiltNotifier.value;
          _sensorTiltNotifier.value = Offset(
            prev.dx * 0.65 + offset.dx * 0.35,
            prev.dy * 0.65 + offset.dy * 0.35,
          );
        },
        onError: (_) {},
      );
    }
  }

  @override
  void didUpdateWidget(HoloDeckArtwork oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.trackKey != widget.trackKey &&
        AppSettings().holoDeckEnabled &&
        !AppSettings().batterySaverMode &&
        !AppSettings().reduceMotion) {
      _liquidController.forward(from: 0.0);
    }
  }

  @override
  void dispose() {
    AppSettings().removeListener(_onSettingsChanged);
    _gyroSub?.cancel();
    _springController.dispose();
    _liquidController.dispose();
    _dragTiltNotifier.dispose();
    _sensorTiltNotifier.dispose();
    super.dispose();
  }

  void _releaseSpring() {
    _springAnim = Tween<Offset>(
      begin: _dragTiltNotifier.value,
      end: Offset.zero,
    ).animate(
      CurvedAnimation(parent: _springController, curve: Curves.elasticOut),
    );
    _springController.forward(from: 0.0);
  }

  @override
  Widget build(BuildContext context) {
    final enabled = AppSettings().holoDeckEnabled && !AppSettings().batterySaverMode;
    if (!enabled) return widget.child;

    return MouseRegion(
      onHover: (event) {
        final local = event.localPosition;
        final nx = ((local.dx / widget.size) - 0.5) * 0.25;
        final ny = -((local.dy / widget.size) - 0.5) * 0.25;
        _dragTiltNotifier.value = Offset(nx, ny);
      },
      onExit: (_) => _releaseSpring(),
      child: GestureDetector(
        onPanStart: (_) => _springController.stop(),
        onPanUpdate: (details) {
          final cur = _dragTiltNotifier.value;
          _dragTiltNotifier.value = Offset(
            (cur.dx + details.delta.dx * 0.0045).clamp(-0.38, 0.38),
            (cur.dy - details.delta.dy * 0.0045).clamp(-0.38, 0.38),
          );
        },
        onPanEnd: (_) => _releaseSpring(),
        onPanCancel: _releaseSpring,
        child: ListenableBuilder(
          listenable: Listenable.merge([
            _dragTiltNotifier,
            _sensorTiltNotifier,
            _liquidController,
          ]),
          builder: (context, child) {
            final dragTilt = _dragTiltNotifier.value;
            final sensorTilt = _sensorTiltNotifier.value;
            final combinedX = (dragTilt.dx + sensorTilt.dx * 0.42).clamp(-0.52, 0.52);
            final combinedY = (dragTilt.dy + sensorTilt.dy * 0.42).clamp(-0.52, 0.52);
            final liqT = _liquidController.value;
            final wave = _liquidController.isAnimating
                ? math.sin(liqT * math.pi)
                : 0.0;

            final matrix = Matrix4.identity()
              ..setEntry(3, 2, 0.00145)
              ..rotateY(-combinedX * 0.85)
              ..rotateX(combinedY * 0.85)
              ..scale(1.0 + wave * 0.045, 1.0 - wave * 0.03, 1.0);

            return Transform(
              alignment: Alignment.center,
              transform: matrix,
              child: Container(
                width: widget.size,
                height: widget.size,
                decoration: BoxDecoration(
                  borderRadius: widget.borderRadius,
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.52),
                      blurRadius: 34,
                      offset: Offset(-combinedX * 36, 16 + combinedY * 26),
                    ),
                    BoxShadow(
                      color: widget.accentColor.withValues(alpha: 0.22 + wave * 0.25),
                      blurRadius: 42 + wave * 18,
                      spreadRadius: wave * 4,
                    ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: widget.borderRadius,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      child!,
                      // Specular glass highlight reacting to 3D tilt angle
                      IgnorePointer(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment(-1.0 + combinedX * 2.2, -1.0 - combinedY * 2.2),
                              end: Alignment(1.0 + combinedX * 2.2, 1.0 - combinedY * 2.2),
                              colors: [
                                Colors.white.withValues(alpha: 0.16),
                                Colors.transparent,
                                Colors.black.withValues(alpha: 0.12),
                              ],
                              stops: const [0.0, 0.45, 1.0],
                            ),
                          ),
                        ),
                      ),
                      // Liquid flow ripple overlay on track transition
                      if (wave > 0.01)
                        IgnorePointer(
                          child: CustomPaint(
                            painter: _LiquidTransitionPainter(
                              progress: liqT,
                              waveStrength: wave,
                              accent: widget.accentColor,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            );
          },
          child: widget.child,
        ),
      ),
    );
  }
}

class _LiquidTransitionPainter extends CustomPainter {
  final double progress;
  final double waveStrength;
  final Color accent;

  _LiquidTransitionPainter({
    required this.progress,
    required this.waveStrength,
    required this.accent,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(
      size.width * (0.2 + 0.6 * progress),
      size.height * (0.5 + 0.18 * math.sin(progress * math.pi * 2)),
    );
    final shader = RadialGradient(
      colors: [
        Colors.white.withValues(alpha: 0.26 * waveStrength),
        accent.withValues(alpha: 0.22 * waveStrength),
        Colors.transparent,
      ],
      stops: const [0.0, 0.48, 1.0],
    ).createShader(Rect.fromCircle(center: center, radius: size.width * (0.45 + 0.55 * progress)));

    canvas.drawRect(Offset.zero & size, Paint()..shader = shader);
  }

  @override
  bool shouldRepaint(covariant _LiquidTransitionPainter oldDelegate) =>
      oldDelegate.progress != progress;
}
