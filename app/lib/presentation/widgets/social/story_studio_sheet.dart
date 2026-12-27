import 'dart:async';
import 'dart:convert';
import 'dart:ffi' as ffi;
import 'dart:io';
import 'dart:isolate';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import '../../../core/services/network_type_service.dart';
import '../../../core/services/system_integration_service.dart';
import '../../../core/settings/app_settings.dart';
import '../../../core/theme/argon_theme.dart';
import '../../../core/utils/qr_matrix.dart';
import '../../../core/widgets/argon_artwork.dart';
import '../../../core/widgets/glass_container.dart';
import '../../../domain/models/lyrics_models.dart';
import '../../../domain/models/music_models.dart';
import '../../../domain/visualizer/visualizer_service.dart';
import '../../controllers/player_controller.dart';

typedef _NativeExtractWavC = ffi.Int32 Function(
  ffi.Pointer<ffi.Char> inputPtr,
  ffi.Pointer<ffi.Char> outWavPtr,
  ffi.Uint64 startMs,
  ffi.Uint64 durationMs,
);
typedef _NativeExtractWavDart = int Function(
  ffi.Pointer<ffi.Char> inputPtr,
  ffi.Pointer<ffi.Char> outWavPtr,
  int startMs,
  int durationMs,
);

/// Extracts a 16-bit WAV audio snippet starting at [startMs] inside a fresh background Isolate
/// using librust_core's Symphonia decoder so UI animations stay completely smooth.
Future<({bool ok, int code, String? error})> _extractAudioClipInIsolate(
  String inputPathOrUrl,
  String outWavPath,
  int startMs,
  int durationMs,
) {
  return Isolate.run(() {
    try {
      final lib = Platform.isAndroid
          ? ffi.DynamicLibrary.open('librust_core.so')
          : (Platform.isWindows ? ffi.DynamicLibrary.open('rust_core.dll') : null);
      if (lib == null) {
        return (ok: false, code: -100, error: 'Unsupported platform for native WAV clip extraction');
      }
      final libc = Platform.isWindows
          ? ffi.DynamicLibrary.open('msvcrt.dll')
          : (Platform.isAndroid
              ? ffi.DynamicLibrary.open('libc.so')
              : ffi.DynamicLibrary.process());
      final malloc = libc.lookupFunction<
          ffi.Pointer<ffi.Void> Function(ffi.Size),
          ffi.Pointer<ffi.Void> Function(int)>('malloc');
      final free = libc.lookupFunction<
          ffi.Void Function(ffi.Pointer<ffi.Void>),
          void Function(ffi.Pointer<ffi.Void>)>('free');

      ffi.Pointer<ffi.Char> toCString(String s) {
        final encoded = utf8.encode(s);
        final mem = malloc(encoded.length + 1).cast<ffi.Uint8>();
        for (int i = 0; i < encoded.length; i++) {
          mem[i] = encoded[i];
        }
        mem[encoded.length] = 0;
        return mem.cast<ffi.Char>();
      }

      final fn = lib.lookupFunction<_NativeExtractWavC, _NativeExtractWavDart>(
        'argon_extract_wav_clip',
      );
      final inPtr = toCString(inputPathOrUrl);
      final outPtr = toCString(outWavPath);
      try {
        final code = fn(inPtr, outPtr, startMs < 0 ? 0 : startMs, durationMs);
        final outFile = File(outWavPath);
        final ok = code == 0 && outFile.existsSync() && outFile.lengthSync() > 44;
        return (
          ok: ok,
          code: code,
          error: ok ? null : 'Rust clip extractor returned code $code',
        );
      } finally {
        free(inPtr.cast<ffi.Void>());
        free(outPtr.cast<ffi.Void>());
      }
    } catch (e) {
      return (ok: false, code: -101, error: 'Isolate extraction exception: $e');
    }
  });
}

enum StoryTextMode { liveLyrics, singleLyric, customQuote, off }

/// Argon Story Studio (9:16 Poster-Grade Music Story Generator) & Argon Share Cards.
/// Supports Live Synced Lyrics, Custom Quote lines, and Android Video+Audio export starting
/// from the exact paused timestamp directly into Instagram Stories or Android Share Sheet.
class StoryStudioSheet extends StatefulWidget {
  final Track track;
  final PlayerController controller;
  final LyricsData? lyrics;
  final bool startAsCard;

  const StoryStudioSheet({
    super.key,
    required this.track,
    required this.controller,
    this.lyrics,
    this.startAsCard = false,
  });

  static Future<void> show(
    BuildContext context, {
    required Track track,
    required PlayerController controller,
    LyricsData? lyrics,
    bool startAsCard = false,
  }) {
    return showDialog<void>(
      context: context,
      builder: (_) => StoryStudioSheet(
        track: track,
        controller: controller,
        lyrics: lyrics,
        startAsCard: startAsCard,
      ),
    );
  }

  @override
  State<StoryStudioSheet> createState() => _StoryStudioSheetState();
}

class _StoryStudioSheetState extends State<StoryStudioSheet>
    with SingleTickerProviderStateMixin {
  final GlobalKey _posterKey = GlobalKey();
  late final AnimationController _pulseCtrl;
  late final TextEditingController _quoteController;

  int _templateIdx = 0;
  String _moodLabel = 'Midnight Vibes';
  bool _showQr = true;
  StoryTextMode _textMode = StoryTextMode.liveLyrics;
  bool _motionArt = true;
  bool _beatReactive = true;
  bool _includePausedAudio = true;
  bool _isStoryAspect = true;
  int _selectedLyricIdx = 0;
  late int _pausedPositionMs;
  int _previewElapsedMs = 0;
  bool _previewAnimating = false;
  Timer? _previewTimer;
  LyricsData? _loadedLyrics;
  bool _loadingLyrics = false;
  bool _exporting = false;
  bool _capturingVideoBackdrop = false;
  String? _exportStatus;

  static const List<String> _moods = [
    'Midnight Vibes',
    'Golden Hour',
    'Focus Flow',
    'Electric Rush',
    'Late Night Drive',
    'Pure Immersion',
  ];

  static const List<_PosterTheme> _templates = [
    _PosterTheme(
      name: 'Minimal Instagram',
      colors: [Color(0xFF0C0C10), Color(0xFF14141B), Color(0xFF09090D)],
      accent: Color(0xFFF5F5F7),
      text: Colors.white,
    ),
    _PosterTheme(
      name: 'Nocturne Editorial',
      colors: [Color(0xFF0A0A12), Color(0xFF1A102B), Color(0xFF07070B)],
      accent: Color(0xFFA855F7),
      text: Colors.white,
    ),
    _PosterTheme(
      name: 'Royal Champagne',
      colors: [Color(0xFF1A070E), Color(0xFF3A1021), Color(0xFF120409)],
      accent: Color(0xFFD4AF37),
      text: Color(0xFFFFF8EC),
    ),
    _PosterTheme(
      name: 'Cryo Glass',
      colors: [Color(0xFF07131A), Color(0xFF0E2936), Color(0xFF060B10)],
      accent: Color(0xFF00F5D4),
      text: Colors.white,
    ),
    _PosterTheme(
      name: 'Swiss Mono',
      colors: [Color(0xFFFDFDFD), Color(0xFFEFEFEF), Color(0xFFFFFFFF)],
      accent: Color(0xFF000000),
      text: Color(0xFF090909),
    ),
  ];

  @override
  void initState() {
    super.initState();
    _isStoryAspect = !widget.startAsCard;
    _pausedPositionMs = widget.controller.positionMs;
    _loadedLyrics = widget.lyrics ?? widget.controller.lyricsData;
    _quoteController = TextEditingController(text: 'Lost inside every frequency.');

    _syncSelectedLineToPausedTime();
    if (_loadedLyrics == null || _loadedLyrics!.lines.isEmpty) {
      _fetchLyricsIfNeeded();
    }

    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 6),
    );
    if (!AppSettings().batterySaverMode) {
      _pulseCtrl.repeat(reverse: true);
    }
    if (!Platform.environment.containsKey('FLUTTER_TEST') && !AppSettings().batterySaverMode) {
      _startPreviewLoop();
    }
  }

  void _startPreviewLoop() {
    _previewTimer?.cancel();
    _previewAnimating = true;
    _previewTimer = Timer.periodic(const Duration(milliseconds: 200), (_) {
      if (!mounted) return;
      setState(() {
        _previewElapsedMs = (_previewElapsedMs + 200) % 15000;
        _syncSelectedLineToPreviewTime();
      });
    });
  }

  void _togglePreviewLoop() {
    if (_previewAnimating) {
      _previewTimer?.cancel();
      _previewTimer = null;
      setState(() {
        _previewAnimating = false;
        _previewElapsedMs = 0;
        _syncSelectedLineToPausedTime();
      });
    } else {
      setState(() => _previewElapsedMs = 0);
      _startPreviewLoop();
    }
  }

  int get _effectivePreviewPosMs =>
      _previewAnimating ? (_pausedPositionMs + _previewElapsedMs) : _pausedPositionMs;

  void _syncSelectedLineToPausedTime() {
    final lines = _loadedLyrics?.lines ?? const [];
    if (lines.isEmpty) return;
    final idx = _loadedLyrics!.findActiveLineIndex(_pausedPositionMs);
    if (idx >= 0 && idx < lines.length) {
      _selectedLyricIdx = idx;
    }
  }

  void _syncSelectedLineToPreviewTime() {
    final lines = _loadedLyrics?.lines ?? const [];
    if (lines.isEmpty) return;
    final idx = _loadedLyrics!.findActiveLineIndex(_effectivePreviewPosMs);
    if (idx >= 0 && idx < lines.length && idx != _selectedLyricIdx) {
      _selectedLyricIdx = idx;
    }
  }

  Future<void> _fetchLyricsIfNeeded() async {
    if (Platform.environment.containsKey('FLUTTER_TEST')) return;
    setState(() => _loadingLyrics = true);
    try {
      final fetched = await widget.controller.lyricsRepository.getLyricsForTrack(widget.track);
      if (!mounted) return;
      if (fetched.lines.isNotEmpty) {
        setState(() {
          _loadedLyrics = fetched;
          _syncSelectedLineToPausedTime();
        });
      }
    } catch (_) {
    } finally {
      if (mounted) setState(() => _loadingLyrics = false);
    }
  }

  @override
  void dispose() {
    _previewTimer?.cancel();
    _pulseCtrl.dispose();
    _quoteController.dispose();
    super.dispose();
  }

  String get _shareUrl =>
      'https://argonmusic.vercel.app/?track=${Uri.encodeComponent(widget.track.id)}&t=${Uri.encodeComponent(widget.track.title)}&pos=${(_pausedPositionMs / 1000).floor()}';

  String _formatTimestamp(int ms) {
    final sec = (ms / 1000).floor().clamp(0, 36000);
    final m = (sec ~/ 60).toString();
    final s = (sec % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  String _colorToHex(Color c) {
    final argb = c.toARGB32();
    final rgb = argb & 0x00FFFFFF;
    return '#${rgb.toRadixString(16).padLeft(6, '0').toUpperCase()}';
  }

  List<String> get _liveSnippetLines {
    final lines = _loadedLyrics?.lines ?? const [];
    if (lines.isEmpty) return const [];
    final idx = _selectedLyricIdx.clamp(0, lines.length - 1);
    final start = (idx - 1).clamp(0, lines.length - 1);
    final end = (idx + 1).clamp(0, lines.length - 1);
    return [for (int i = start; i <= end; i++) lines[i].text.trim()];
  }

  String get _singleLyricOrQuote {
    if (_textMode == StoryTextMode.customQuote) {
      final custom = _quoteController.text.trim();
      return custom.isNotEmpty ? '"$custom"' : '"Pure frequency."';
    }
    final lines = _loadedLyrics?.lines ?? const [];
    if (lines.isNotEmpty) {
      final safeIdx = _selectedLyricIdx.clamp(0, lines.length - 1);
      final text = lines[safeIdx].text.trim();
      if (text.isNotEmpty) return '"$text"';
    }
    return '"${_quoteController.text.trim().isNotEmpty ? _quoteController.text.trim() : "Lost inside every frequency."}"';
  }

  Future<({bool ok, String? error})> _tryExtractWavWithFallbacks(
    List<String> sources,
    String wavPath,
  ) async {
    String? lastError;
    for (final source in sources) {
      if (source.isEmpty) continue;
      // 1. Try high-precision Rust Symphonia clip extractor first
      final rustRes = await _extractAudioClipInIsolate(
        source,
        wavPath,
        _pausedPositionMs,
        15000,
      );
      if (rustRes.ok) return (ok: true, error: null);
      lastError = rustRes.error;

      // 2. Fall back to Android native MediaExtractor + MediaCodec decoder (supports HTTP + content:// + AAC/OPUS)
      if (Platform.isAndroid) {
        final nativeRes = await SystemIntegrationService.instance.extractStoryAudioClip(
          input: source,
          outWavPath: wavPath,
          startMs: _pausedPositionMs,
          durationMs: 15000,
        );
        if (nativeRes.ok && File(wavPath).existsSync() && File(wavPath).lengthSync() > 44) {
          return (ok: true, error: null);
        }
        if (nativeRes.error != null && nativeRes.error!.isNotEmpty) {
          lastError = nativeRes.error;
        }
      }
    }
    return (ok: false, error: lastError ?? 'Could not extract audio clip from stream or local file');
  }

  Future<void> _exportPoster({
    bool instagramStory = false,
    bool genericShare = false,
    bool saveVideo = false,
  }) async {
    final wantsVideo = Platform.isAndroid && _includePausedAudio && (instagramStory || genericShare || saveVideo);
    final wasPreviewPlaying = _previewAnimating;
    _previewTimer?.cancel();
    setState(() {
      _previewAnimating = false;
      _previewElapsedMs = 0;
      _syncSelectedLineToPausedTime();
      _exporting = true;
      _exportStatus = wantsVideo ? 'Preparing animated lyrics stage...' : 'Rendering poster...';
      if (wantsVideo) _capturingVideoBackdrop = true;
    });
    try {
      if (wantsVideo) {
        await WidgetsBinding.instance.endOfFrame;
      }
      final boundary = _posterKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) return;
      final image = await boundary.toImage(pixelRatio: wantsVideo ? 2.0 : 3.0);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      if (mounted && _capturingVideoBackdrop) {
        setState(() => _capturingVideoBackdrop = false);
      }
      if (byteData == null) return;
      final pngBytes = byteData.buffer.asUint8List();

      final dir = await getTemporaryDirectory();
      final ts = DateTime.now().millisecondsSinceEpoch;
      final pngPath = p.join(dir.path, 'argon_story_$ts.png');
      await File(pngPath).writeAsBytes(pngBytes);

      String finalSharePath = pngPath;
      String finalMime = 'image/png';
      String? videoSkipNote;

      // Render animated 9:16 MP4 playing continuing live lyrics & song audio from paused timestamp
      if (wantsVideo) {
        final candidates = <String>[];
        final active = widget.controller.activeAudioPathOrUrl;
        if (active != null && active.isNotEmpty) candidates.add(active);
        if (widget.track.localPath != null &&
            widget.track.localPath!.isNotEmpty &&
            !candidates.contains(widget.track.localPath)) {
          candidates.add(widget.track.localPath!);
        }

        // Always try resolving a fresh stream URL if local/active wasn't available OR fails extraction
        Future<void> appendFreshResolvedCandidate() async {
          try {
            if (mounted) {
              setState(() => _exportStatus = 'Fetching fresh song stream...');
            }
            final q = await NetworkTypeService().getEffectiveStreamingQuality();
            final resolved = await widget.controller.repository.resolveStream(widget.track, q);
            if (resolved.url.isNotEmpty && !candidates.contains(resolved.url)) {
              candidates.add(resolved.url);
            }
          } catch (_) {}
        }

        if (candidates.isEmpty) {
          await appendFreshResolvedCandidate();
        }

        if (candidates.isEmpty) {
          videoSkipNote = 'Track audio stream unavailable offline — exporting poster PNG.';
        } else {
          if (mounted) {
            setState(() => _exportStatus = 'Extracting audio from ${_formatTimestamp(_pausedPositionMs)}...');
          }
          final wavPath = p.join(dir.path, 'argon_story_clip_$ts.wav');
          var extractRes = await _tryExtractWavWithFallbacks(candidates, wavPath);
          if (!extractRes.ok && widget.track.localPath == null) {
            final beforeLen = candidates.length;
            await appendFreshResolvedCandidate();
            if (candidates.length > beforeLen) {
              extractRes = await _tryExtractWavWithFallbacks([candidates.last], wavPath);
            }
          }

          if (!extractRes.ok) {
            videoSkipNote = 'Audio clip unavailable (${extractRes.error ?? 'decode error'}) — exported poster PNG.';
          } else {
            if (mounted) {
              setState(() => _exportStatus = 'Encoding 15fps Live Lyrics Story MP4...');
            }
            final mp4Path = p.join(dir.path, 'argon_story_$ts.mp4');
            final linesJson = jsonEncode(
              (_loadedLyrics?.lines ?? const [])
                  .map((l) => {'startMs': l.startMs, 'text': l.text})
                  .toList(),
            );
            final tpl = _templates[_templateIdx];
            final videoRes = await SystemIntegrationService.instance.createStoryVideo(
              imagePath: pngPath,
              wavPath: wavPath,
              outMp4Path: mp4Path,
              pausedPosMs: _pausedPositionMs,
              lyricsJson: linesJson,
              textMode: _textMode.name,
              quoteText: _textMode == StoryTextMode.customQuote
                  ? _quoteController.text.trim()
                  : _singleLyricOrQuote,
              accentHex: _colorToHex(tpl.accent),
            );
            try { File(wavPath).deleteSync(); } catch (_) {}
            if (videoRes.ok && File(mp4Path).existsSync() && File(mp4Path).lengthSync() > 1024) {
              finalSharePath = mp4Path;
              finalMime = 'video/mp4';
            } else {
              videoSkipNote = 'Video encoder note (${videoRes.error ?? 'muxer error'}) — exported poster PNG.';
            }
          }
        }
      }

      if (videoSkipNote != null && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(videoSkipNote), duration: const Duration(seconds: 4)),
        );
      }

      if (instagramStory && Platform.isAndroid) {
        final tpl = _templates[_templateIdx];
        final openedIg = await SystemIntegrationService.instance.shareToInstagramStory(
          filePath: finalSharePath,
          mimeType: finalMime,
          contentUrl: _shareUrl,
          bgTopHex: _colorToHex(tpl.colors.first),
          bgBottomHex: _colorToHex(tpl.colors.last),
        );
        if (!openedIg && mounted) {
          await SystemIntegrationService.instance.shareFile(
            filePath: finalSharePath,
            mimeType: finalMime,
            text: 'Listening to ${widget.track.title} by ${widget.track.artistName} — $_shareUrl',
          );
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(videoSkipNote ?? 'Instagram not detected — opened Android Share Sheet.')),
            );
          }
        }
      } else if (genericShare && Platform.isAndroid) {
        await SystemIntegrationService.instance.shareFile(
          filePath: finalSharePath,
          mimeType: finalMime,
          text: 'Listening to ${widget.track.title} by ${widget.track.artistName} on ArgonMusic — $_shareUrl',
        );
      } else {
        final docs = await getApplicationDocumentsDirectory();
        final saveDir = Directory(p.join(docs.path, 'ArgonMusic_Stories'));
        if (!saveDir.existsSync()) saveDir.createSync(recursive: true);
        final safeName = widget.track.title.replaceAll(RegExp(r'[^a-zA-Z0-9]+'), '_');
        if (saveVideo && finalMime == 'video/mp4' && File(finalSharePath).existsSync()) {
          final savedMp4 = p.join(saveDir.path, 'argon_${safeName}_$ts.mp4');
          await File(finalSharePath).copy(savedMp4);
          await Clipboard.setData(ClipboardData(text: _shareUrl));
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('Saved Story Video (MP4) to $savedMp4!')),
            );
          }
        } else {
          final savedPath = p.join(saveDir.path, 'argon_${safeName}_$ts.png');
          await File(savedPath).writeAsBytes(pngBytes);
          await Clipboard.setData(ClipboardData(text: _shareUrl));
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(videoSkipNote ?? 'Saved poster to $savedPath & copied share link!')),
            );
          }
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Export note: $e')));
      }
    } finally {
      if (mounted) {
        setState(() {
          _exporting = false;
          _capturingVideoBackdrop = false;
          _exportStatus = null;
        });
        if (wasPreviewPlaying && !Platform.environment.containsKey('FLUTTER_TEST')) {
          _startPreviewLoop();
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = ArgonTheme.of(context);
    final size = MediaQuery.sizeOf(context);
    final isNarrow = size.width < 760;
    final tpl = _templates[_templateIdx];
    final lines = _loadedLyrics?.lines ?? const [];

    final preview = RepaintBoundary(
      key: _posterKey,
      child: AspectRatio(
        aspectRatio: _isStoryAspect ? 9 / 16 : 4 / 5,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: tpl.colors,
            ),
            border: Border.all(color: tpl.accent.withValues(alpha: 0.4), width: 1.2),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: Stack(
              fit: StackFit.expand,
              children: [
                Opacity(
                  opacity: 0.16,
                  child: ArgonArtworkImage(
                    url: widget.track.coverUrl,
                    width: 400,
                    height: 600,
                    fit: BoxFit.cover,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Flexible(
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                              decoration: BoxDecoration(
                                color: tpl.accent.withValues(alpha: 0.18),
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(color: tpl.accent.withValues(alpha: 0.5)),
                              ),
                              child: Text(
                                '${_moodLabel.toUpperCase()} · ${_formatTimestamp(_effectivePreviewPosMs)}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: tpl.accent,
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 0.7,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          // Subtle minimal ArgonMusic logo + tiny wordmark for clean Instagram Stories
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              ClipRRect(
                                borderRadius: BorderRadius.circular(4),
                                child: Image.asset(
                                  'assets/images/logo.png',
                                  width: 13,
                                  height: 13,
                                  errorBuilder: (_, __, ___) => Icon(
                                    Icons.graphic_eq_rounded,
                                    size: 12,
                                    color: tpl.text.withValues(alpha: 0.60),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 5),
                              Text(
                                'ArgonMusic',
                                style: TextStyle(
                                  color: tpl.text.withValues(alpha: 0.52),
                                  fontSize: 8.5,
                                  fontWeight: FontWeight.w600,
                                  letterSpacing: 0.5,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),

                      const Spacer(),

                      Center(
                        child: AnimatedBuilder(
                          animation: _pulseCtrl,
                          builder: (_, child) {
                            final scale = _motionArt && !AppSettings().batterySaverMode
                                ? 0.98 + (_pulseCtrl.value * 0.04)
                                : 1.0;
                            return Transform.scale(scale: scale, child: child);
                          },
                          child: Container(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(18),
                              boxShadow: [
                                BoxShadow(
                                  color: tpl.accent.withValues(alpha: 0.35),
                                  blurRadius: 28,
                                  spreadRadius: 2,
                                ),
                              ],
                            ),
                            child: ArgonArtworkImage(
                              url: widget.track.coverUrl,
                              width: _isStoryAspect ? 175 : 165,
                              height: _isStoryAspect ? 175 : 165,
                              borderRadius: BorderRadius.circular(18),
                            ),
                          ),
                        ),
                      ),

                      const SizedBox(height: 14),

                      if (_beatReactive)
                        Opacity(
                          opacity: _capturingVideoBackdrop ? 0.0 : 1.0,
                          child: ValueListenableBuilder(
                            valueListenable: VisualizerService.instance.frameNotifier,
                            builder: (_, frame, __) {
                              final bars = frame.bands;
                              final phase = _previewElapsedMs / 180.0;
                              return SizedBox(
                                height: 22,
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: List.generate(24, (i) {
                                    final animatedVal = _previewAnimating
                                        ? (0.28 + 0.65 * (((phase + i * 0.43) % 2.0 - 1.0).abs()))
                                        : (0.25 + ((i * 7) % 5) * 0.14);
                                    final v = bars.isNotEmpty
                                        ? bars[i % bars.length].clamp(0.15, 1.0)
                                        : animatedVal.clamp(0.18, 1.0);
                                    return AnimatedContainer(
                                      duration: const Duration(milliseconds: 140),
                                      width: 3.5,
                                      height: 4 + v * 16,
                                      margin: const EdgeInsets.symmetric(horizontal: 2),
                                      decoration: BoxDecoration(
                                        color: tpl.accent.withValues(alpha: 0.88),
                                        borderRadius: BorderRadius.circular(2),
                                      ),
                                    );
                                  }),
                                ),
                              );
                            },
                          ),
                        ),

                      const SizedBox(height: 10),

                      Opacity(
                        opacity: _capturingVideoBackdrop ? 0.0 : 1.0,
                        child: _textMode == StoryTextMode.liveLyrics && _liveSnippetLines.isNotEmpty
                            ? AnimatedSwitcher(
                                duration: const Duration(milliseconds: 340),
                                switchInCurve: Curves.easeOutCubic,
                                switchOutCurve: Curves.easeIn,
                                transitionBuilder: (child, anim) {
                                  return FadeTransition(
                                    opacity: anim,
                                    child: SlideTransition(
                                      position: Tween<Offset>(
                                        begin: const Offset(0, 0.22),
                                        end: Offset.zero,
                                      ).animate(anim),
                                      child: child,
                                    ),
                                  );
                                },
                                child: Column(
                                  key: ValueKey<int>(_selectedLyricIdx),
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: _liveSnippetLines.asMap().entries.map((entry) {
                                    final mid = _liveSnippetLines.length == 3 ? 1 : 0;
                                    final isCurrent = entry.key == mid;
                                    return Container(
                                      margin: const EdgeInsets.only(bottom: 4),
                                      padding: isCurrent
                                          ? const EdgeInsets.symmetric(horizontal: 8, vertical: 4)
                                          : EdgeInsets.zero,
                                      decoration: isCurrent
                                          ? BoxDecoration(
                                              color: tpl.accent.withValues(alpha: 0.16),
                                              borderRadius: BorderRadius.circular(8),
                                              border: Border(
                                                left: BorderSide(color: tpl.accent, width: 2.5),
                                              ),
                                            )
                                          : null,
                                      child: Text(
                                        entry.value,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: isCurrent
                                              ? tpl.text
                                              : tpl.text.withValues(alpha: 0.58),
                                          fontSize: isCurrent ? 13 : 10.5,
                                          fontWeight: isCurrent ? FontWeight.w800 : FontWeight.w500,
                                          height: 1.25,
                                        ),
                                      ),
                                    );
                                  }).toList(),
                                ),
                              )
                            : (_textMode != StoryTextMode.off
                                ? Text(
                                    _singleLyricOrQuote,
                                    maxLines: 3,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: tpl.text.withValues(alpha: 0.92),
                                      fontSize: 13.5,
                                      fontStyle: FontStyle.italic,
                                      fontWeight: FontWeight.w600,
                                      height: 1.35,
                                    ),
                                  )
                                : const SizedBox.shrink()),
                      ),

                      const Spacer(),

                      Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  widget.track.title,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: tpl.text,
                                    fontSize: 16.5,
                                    fontWeight: FontWeight.w900,
                                    height: 1.15,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  widget.track.artistName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: tpl.text.withValues(alpha: 0.7),
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 5),
                                Text(
                                  'argonmusic.vercel.app',
                                  style: TextStyle(
                                    color: tpl.accent,
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (_showQr) ...[
                            const SizedBox(width: 10),
                            ArgonQrCodeWidget(
                              data: _shareUrl,
                              size: 58,
                              foreground: Colors.black,
                              background: Colors.white,
                              borderRadius: BorderRadius.circular(8),
                            ),
                          ],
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
    );

    final controls = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            ChoiceChip(
              label: const Text('9:16 Story Poster'),
              selected: _isStoryAspect,
              onSelected: (_) => setState(() => _isStoryAspect = true),
            ),
            ChoiceChip(
              label: const Text('4:5 Share Card'),
              selected: !_isStoryAspect,
              onSelected: (_) => setState(() => _isStoryAspect = false),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Text('Poster Style', style: TextStyle(fontWeight: FontWeight.bold, color: theme.textPrimary, fontSize: 13)),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: List.generate(_templates.length, (i) {
            return ChoiceChip(
              label: Text(_templates[i].name),
              selected: i == _templateIdx,
              onSelected: (_) => setState(() => _templateIdx = i),
            );
          }),
        ),
        const SizedBox(height: 12),
        SizedBox(
          width: double.infinity,
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 4,
            children: [
              Text('Lyrics & Quote Overlay', style: TextStyle(fontWeight: FontWeight.bold, color: theme.textPrimary, fontSize: 13)),
              TextButton.icon(
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                ),
                icon: Icon(_previewAnimating ? Icons.pause_circle_outline : Icons.play_circle_outline, size: 16),
                label: Text(_previewAnimating ? 'Pause Preview' : 'Preview Live', style: const TextStyle(fontSize: 11.5)),
                onPressed: _togglePreviewLoop,
              ),
            ],
          ),
        ),
        const SizedBox(height: 4),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            ChoiceChip(
              label: Text(_loadingLyrics ? 'Loading Lyrics...' : 'Live Lyrics'),
              selected: _textMode == StoryTextMode.liveLyrics,
              onSelected: (_) => setState(() => _textMode = StoryTextMode.liveLyrics),
            ),
            ChoiceChip(
              label: const Text('Pick Line'),
              selected: _textMode == StoryTextMode.singleLyric,
              onSelected: (_) => setState(() => _textMode = StoryTextMode.singleLyric),
            ),
            ChoiceChip(
              label: const Text('Custom Quote'),
              selected: _textMode == StoryTextMode.customQuote,
              onSelected: (_) => setState(() => _textMode = StoryTextMode.customQuote),
            ),
            ChoiceChip(
              label: const Text('No Text'),
              selected: _textMode == StoryTextMode.off,
              onSelected: (_) => setState(() => _textMode = StoryTextMode.off),
            ),
          ],
        ),
        if (_textMode == StoryTextMode.customQuote) ...[
          const SizedBox(height: 8),
          TextField(
            controller: _quoteController,
            maxLines: 2,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              labelText: 'Custom Quote Line',
              hintText: 'Type your quote or memory...',
              isDense: true,
              border: OutlineInputBorder(),
            ),
          ),
        ] else if ((_textMode == StoryTextMode.liveLyrics || _textMode == StoryTextMode.singleLyric) &&
            lines.isNotEmpty) ...[
          const SizedBox(height: 8),
          DropdownButtonFormField<int>(
            isExpanded: true,
            value: _selectedLyricIdx.clamp(0, lines.length - 1),
            decoration: const InputDecoration(labelText: 'Synced Lyric Line', isDense: true),
            items: List.generate(
              lines.length.clamp(0, 40),
              (i) => DropdownMenuItem(
                value: i,
                child: Text(lines[i].text, maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
            ),
            onChanged: (v) {
              if (v != null) setState(() => _selectedLyricIdx = v);
            },
          ),
        ],
        const SizedBox(height: 12),
        Text('Listening Mood', style: TextStyle(fontWeight: FontWeight.bold, color: theme.textPrimary, fontSize: 13)),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: _moods.map((m) {
            return ChoiceChip(
              label: Text(m, style: const TextStyle(fontSize: 11.5)),
              selected: _moodLabel == m,
              onSelected: (_) => setState(() => _moodLabel = m),
            );
          }).toList(),
        ),
        const SizedBox(height: 8),
        if (Platform.isAndroid)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: Text(
              'Start Story Audio from ${_formatTimestamp(_pausedPositionMs)}',
              style: TextStyle(color: theme.textPrimary, fontSize: 13),
            ),
            subtitle: Text(
              'Embeds a 15s music clip from your paused position when sharing',
              style: TextStyle(color: theme.textMuted, fontSize: 11),
            ),
            value: _includePausedAudio,
            onChanged: (v) => setState(() => _includePausedAudio = v),
          ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: Text('Scannable QR Code Badge', style: TextStyle(color: theme.textPrimary, fontSize: 13)),
          value: _showQr,
          onChanged: (v) => setState(() => _showQr = v),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: Text('Beat-Synced Visualizer & Motion', style: TextStyle(color: theme.textPrimary, fontSize: 13)),
          value: _beatReactive && _motionArt,
          onChanged: (v) => setState(() {
            _beatReactive = v;
            _motionArt = v;
          }),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (Platform.isAndroid)
              FilledButton.icon(
                icon: const Icon(Icons.camera_alt_rounded, size: 18),
                label: Text(_exporting ? (_exportStatus ?? 'Preparing...') : 'Instagram Story'),
                onPressed: _exporting ? null : () => _exportPoster(instagramStory: true),
              ),
            if (Platform.isAndroid)
              FilledButton.tonalIcon(
                icon: const Icon(Icons.share_rounded, size: 18),
                label: const Text('Share Video'),
                onPressed: _exporting ? null : () => _exportPoster(genericShare: true),
              ),
            if (Platform.isAndroid)
              OutlinedButton.icon(
                icon: const Icon(Icons.movie_creation_outlined, size: 18),
                label: const Text('Save Video'),
                onPressed: _exporting ? null : () => _exportPoster(saveVideo: true),
              ),
            OutlinedButton.icon(
              icon: const Icon(Icons.download_rounded, size: 18),
              label: Text(_exporting && !Platform.isAndroid ? 'Rendering...' : 'Save PNG'),
              onPressed: _exporting ? null : () => _exportPoster(),
            ),
          ],
        ),
      ],
    );

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 18),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 840, maxHeight: size.height * 0.92),
        child: GlassContainer(
          borderRadius: BorderRadius.circular(24),
          padding: const EdgeInsets.all(18),
          child: Column(
            children: [
              Row(
                children: [
                  Icon(Icons.auto_awesome_rounded, color: theme.accent, size: 22),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Argon Story & Card Studio',
                      style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: theme.textPrimary),
                    ),
                  ),
                  IconButton(
                    icon: Icon(Icons.close_rounded, color: theme.textMuted),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Expanded(
                child: isNarrow
                    ? SingleChildScrollView(
                        child: Column(
                          children: [
                            ConstrainedBox(constraints: const BoxConstraints(maxWidth: 280), child: preview),
                            const SizedBox(height: 16),
                            controls,
                          ],
                        ),
                      )
                    : Row(
                        children: [
                          SizedBox(width: 280, child: Center(child: preview)),
                          const SizedBox(width: 20),
                          Expanded(child: SingleChildScrollView(child: controls)),
                        ],
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PosterTheme {
  final String name;
  final List<Color> colors;
  final Color accent;
  final Color text;

  const _PosterTheme({
    required this.name,
    required this.colors,
    required this.accent,
    required this.text,
  });
}
