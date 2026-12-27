import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';
import '../../../core/services/fvp_registrar.dart';
import '../../../core/settings/app_settings.dart';
import '../../../core/theme/argon_colors.dart';
import '../../../core/widgets/argon_artwork.dart';
import '../../../domain/audio_engine/animated_artwork_models.dart';
import '../../../domain/audio_engine/animated_artwork_service.dart';
import '../../../domain/models/music_models.dart';

/// Animated and Motion Album Artwork Widget.
/// Supports live motion streams (Apple Music editorialVideo / Tidal videoCover /
/// Community Canvas), local looping video/gif sidecars, and synthesized parallax,
/// with automatic Battery Saver / Data Saver fallback to static cover art.
class AnimatedArtworkWidget extends StatefulWidget {
  final Track? track;
  final String? trackId;
  final String? trackTitle;
  final String? artistName;
  final String? albumName;
  final String? sidecarPath;
  final String? streamMotionUrl;
  final Widget? staticChild;
  final double? size;
  final double width;
  final double height;
  final BorderRadius borderRadius;

  const AnimatedArtworkWidget({
    super.key,
    this.track,
    this.trackId,
    this.trackTitle,
    this.artistName,
    this.albumName,
    this.sidecarPath,
    this.streamMotionUrl,
    this.staticChild,
    this.size,
    this.width = 240,
    this.height = 240,
    this.borderRadius = const BorderRadius.all(Radius.circular(16)),
  });

  @override
  State<AnimatedArtworkWidget> createState() => _AnimatedArtworkWidgetState();
}

class _AnimatedArtworkWidgetState extends State<AnimatedArtworkWidget> {
  final AnimatedArtworkService _service = AnimatedArtworkService.instance;
  VideoPlayerController? _videoController;
  bool _videoReady = false;
  String? _activeUrl;
  int _loadEpoch = 0;
  Offset _tiltOffset = Offset.zero;

  double get _w => widget.size ?? widget.width;
  double get _h => widget.size ?? widget.height;
  String? get _effectiveId => widget.trackId ?? widget.track?.id;
  String? get _effectiveTitle => widget.trackTitle ?? widget.track?.title;
  String? get _effectiveArtist => widget.artistName ?? widget.track?.artistName;
  String? get _effectiveAlbum => widget.albumName ?? widget.track?.albumName;

  @override
  void initState() {
    super.initState();
    _service.addListener(_onServiceChanged);
    _initMotionArt();
  }

  @override
  void didUpdateWidget(AnimatedArtworkWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldId = oldWidget.trackId ?? oldWidget.track?.id;
    final oldTitle = oldWidget.trackTitle ?? oldWidget.track?.title;
    if (oldId != _effectiveId ||
        oldTitle != _effectiveTitle ||
        oldWidget.streamMotionUrl != widget.streamMotionUrl ||
        oldWidget.sidecarPath != widget.sidecarPath) {
      _disposeVideo();
      _initMotionArt();
    }
  }

  void _onServiceChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _initMotionArt() async {
    final epoch = ++_loadEpoch;
    final settings = AppSettings();
    if (!settings.animatedCoverArt ||
        settings.batterySaverMode ||
        settings.reduceMotion) {
      return;
    }

    String? url = widget.streamMotionUrl;
    if ((url == null || url.isEmpty) &&
        _effectiveTitle != null &&
        _effectiveArtist != null) {
      final resolved = await _service.resolveLiveMotionArtwork(
        title: _effectiveTitle!,
        artist: _effectiveArtist!,
        album: _effectiveAlbum,
        trackId: _effectiveId,
      );
      url = resolved?.videoUrl;
    }

    if (!mounted || epoch != _loadEpoch) return;
    if (url != null && url.isNotEmpty) {
      await _startLoopVideo(url, epoch);
    }
  }

  Future<void> _startLoopVideo(String url, int epoch) async {
    if (_activeUrl == url && _videoReady) return;
    _activeUrl = url;
    VideoPlayerController? vc;
    try {
      FvpLazyRegistrar.ensureRegistered();
      vc = url.startsWith('http')
          ? VideoPlayerController.networkUrl(
              Uri.parse(url),
              videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
            )
          : VideoPlayerController.file(
              File(url),
              videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
            );
      await vc.initialize().timeout(const Duration(seconds: 8));
      if (!mounted || epoch != _loadEpoch || !vc.value.isInitialized) {
        await vc.dispose();
        if (epoch == _loadEpoch) _activeUrl = null;
        return;
      }
      await vc.setVolume(0.0);
      await vc.setLooping(true);
      await vc.play();
      if (!mounted || epoch != _loadEpoch) {
        await vc.dispose();
        return;
      }
      _disposeVideo();
      _activeUrl = url;
      setState(() {
        _videoController = vc;
        _videoReady = true;
      });
    } catch (_) {
      await vc?.dispose().timeout(const Duration(seconds: 2), onTimeout: () {});
      if (epoch == _loadEpoch) _activeUrl = null;
    }
  }

  void _disposeVideo() {
    _loadEpoch++;
    _videoReady = false;
    _activeUrl = null;
    final vc = _videoController;
    _videoController = null;
    if (vc != null) {
      unawaited(vc.pause());
      // Defer native texture disposal until after the current frame finishes compositing
      // so Windows D3D11 / ANGLE never reads a freed texture handle.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        unawaited(vc.dispose().timeout(const Duration(seconds: 2), onTimeout: () {}));
      });
    }
  }

  @override
  void dispose() {
    _service.removeListener(_onServiceChanged);
    _disposeVideo();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final settings = AppSettings();
    final isBatterySaver = settings.batterySaverMode || settings.highPerformanceMode;

    final type = _service.resolveArtworkType(
      sidecarPath: widget.sidecarPath,
      streamMotionUrl: _activeUrl ?? widget.streamMotionUrl,
      isBatterySaverOn: isBatterySaver,
    );

    final fallbackStatic = widget.staticChild ??
        ClipRRect(
          borderRadius: widget.borderRadius,
          child: ArgonArtworkImage(
            url: widget.track?.coverUrl ?? '',
            width: _w,
            height: _h,
            fit: BoxFit.cover,
          ),
        );

    Widget content;
    if (_videoReady && _videoController != null && !isBatterySaver) {
      content = ClipRRect(
        borderRadius: widget.borderRadius,
        child: FittedBox(
          fit: BoxFit.cover,
          child: SizedBox(
            width: _videoController!.value.size.width > 0
                ? _videoController!.value.size.width
                : _w,
            height: _videoController!.value.size.height > 0
                ? _videoController!.value.size.height
                : _h,
            child: VideoPlayer(_videoController!),
          ),
        ),
      );
    } else if (type == AnimatedArtworkType.sidecarAnimatedImage &&
        widget.sidecarPath != null) {
      content = ClipRRect(
        borderRadius: widget.borderRadius,
        child: Image.file(
          File(widget.sidecarPath!),
          width: _w,
          height: _h,
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => fallbackStatic,
        ),
      );
    } else if (type == AnimatedArtworkType.synthesizedParallax && !isBatterySaver) {
      content = MouseRegion(
        onHover: (e) {
          setState(() {
            _tiltOffset = Offset(
              ((e.localPosition.dx / _w) - 0.5) * 12,
              ((e.localPosition.dy / _h) - 0.5) * 12,
            );
          });
        },
        onExit: (_) => setState(() => _tiltOffset = Offset.zero),
        child: ClipRRect(
          borderRadius: widget.borderRadius,
          child: Stack(
            fit: StackFit.expand,
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                transformAlignment: Alignment.center,
                transform: Matrix4.identity()
                  ..translateByDouble(-_tiltOffset.dx * 0.35, -_tiltOffset.dy * 0.35, 0, 1)
                  ..scaleByDouble(1.03, 1.03, 1.0, 1.0),
                child: fallbackStatic,
              ),
              if (widget.borderRadius != BorderRadius.zero)
                Positioned(
                  bottom: 10,
                  left: 10,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.62),
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(
                        color: ArgonColors.argonCyan.withValues(alpha: 0.45),
                      ),
                    ),
                    child: const Text(
                      'MOTION ART',
                      style: TextStyle(
                        color: ArgonColors.argonCyan,
                        fontSize: 9,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
    } else {
      content = fallbackStatic;
    }

    return SizedBox(
      width: _w,
      height: _h,
      child: content,
    );
  }
}
