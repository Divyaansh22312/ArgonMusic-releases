import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import '../../../core/services/system_integration_service.dart';
import '../../../core/theme/argon_colors.dart';
import '../../../core/theme/argon_theme.dart';
import '../../../core/widgets/argon_artwork.dart';
import '../../../core/widgets/glass_container.dart';
import '../../../domain/models/lyrics_models.dart';
import '../../../domain/models/music_models.dart';

/// Share Favorite Lyrics Card Dialog:
/// - Uses the song's cover artwork as full-bleed blurred/scrimmed card backdrop
/// - Includes a personal friend message field
/// - Displays ArgonMusic branding + https://argonmusic.vercel.app
/// - Renders card to PNG for native Android sharing / local export or copies quote text
Future<void> showLyricShareDialog({
  required BuildContext context,
  required Track? track,
  List<LyricLine>? selectedLines,
  List<LyricLine>? lines,
  int initialSelectedIndex = 0,
  bool isStoryFormat = false,
}) {
  final effectiveLines = (selectedLines != null && selectedLines.isNotEmpty)
      ? selectedLines
      : ((lines != null && lines.isNotEmpty)
          ? [lines[initialSelectedIndex.clamp(0, lines.length - 1)]]
          : const <LyricLine>[]);
  return showDialog<void>(
    context: context,
    builder: (context) => _LyricShareDialogContent(
      track: track,
      selectedLines: effectiveLines,
      initialStoryFormat: isStoryFormat,
    ),
  );
}

class _LyricShareDialogContent extends StatefulWidget {
  final Track? track;
  final List<LyricLine> selectedLines;
  final bool initialStoryFormat;

  const _LyricShareDialogContent({
    required this.track,
    required this.selectedLines,
    required this.initialStoryFormat,
  });

  @override
  State<_LyricShareDialogContent> createState() => _LyricShareDialogContentState();
}

class _LyricShareDialogContentState extends State<_LyricShareDialogContent> {
  final GlobalKey _cardKey = GlobalKey();
  final TextEditingController _messageCtrl = TextEditingController(
    text: 'This line hits hard — give it a listen!',
  );
  late bool _isStoryFormat;
  bool _saving = false;

  static const String _siteUrl = 'https://argonmusic.vercel.app';

  @override
  void initState() {
    super.initState();
    _isStoryFormat = widget.initialStoryFormat;
  }

  @override
  void dispose() {
    _messageCtrl.dispose();
    super.dispose();
  }

  String get _quoteText {
    final text = widget.selectedLines.map((l) => l.text.trim()).where((s) => s.isNotEmpty).join('\n');
    return text.isNotEmpty ? text : 'Listening on ArgonMusic';
  }

  Future<void> _copyQuoteAndMessage() async {
    final msg = _messageCtrl.text.trim();
    final t = widget.track;
    final body = [
      if (msg.isNotEmpty) msg,
      '"$_quoteText"',
      if (t != null) '— ${t.title} by ${t.artistName}',
      'Listen on ArgonMusic: $_siteUrl',
    ].join('\n\n');
    await Clipboard.setData(ClipboardData(text: body));
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Copied lyric quote, message & ArgonMusic link!')),
      );
    }
  }

  Future<Uint8List?> _renderCardPngBytes() async {
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return null;
    final boundary = _cardKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (boundary == null) return null;
    final w = boundary.size.width > 0 ? boundary.size.width : 340.0;
    final h = boundary.size.height > 0 ? boundary.size.height : 340.0;
    final prefRatio = math.min((1620.0 / w).clamp(3.5, 6.5), (2600.0 / math.max(w, h)).clamp(3.0, 6.5)).clamp(3.0, 6.5);
    for (final ratio in [prefRatio, 3.0, 2.0]) {
      ui.Image? image;
      try {
        image = await boundary.toImage(pixelRatio: ratio);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        if (bytes != null && bytes.lengthInBytes > 0) {
          return bytes.buffer.asUint8List();
        }
      } catch (_) {
      } finally {
        image?.dispose();
      }
    }
    return null;
  }

  Future<void> _savePngOnly() async {
    setState(() => _saving = true);
    try {
      final png = await _renderCardPngBytes();
      if (png == null) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Could not render lyric card PNG.')),
          );
        }
        return;
      }
      final safeTitle = (widget.track?.title ?? 'ArgonMusic').replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
      final res = await SystemIntegrationService.instance.saveImageToGallery(
        pngBytes: png,
        fileName: 'ArgonMusic_Lyrics_${safeTitle}_${DateTime.now().millisecondsSinceEpoch}.png',
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              res.ok
                  ? 'Saved Lyric Card PNG to ${res.displayPath}'
                  : 'Save error: ${res.error ?? 'Unknown error'}',
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Save error: $e')));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _exportAndShareImage() async {
    setState(() => _saving = true);
    try {
      final png = await _renderCardPngBytes();
      if (png == null) return;

      final dir = await getTemporaryDirectory();
      final outPath = p.join(dir.path, 'argon_lyric_card_${DateTime.now().millisecondsSinceEpoch}.png');
      await File(outPath).writeAsBytes(png, flush: true);

      if (Platform.isAndroid) {
        await SystemIntegrationService.instance.shareFile(
          filePath: outPath,
          mimeType: 'image/png',
          text: '${_messageCtrl.text.trim()}\n$_siteUrl',
        );
      } else {
        final safeTitle = (widget.track?.title ?? 'ArgonMusic').replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
        final res = await SystemIntegrationService.instance.saveImageToGallery(
          pngBytes: png,
          fileName: 'ArgonMusic_Lyrics_${safeTitle}_${DateTime.now().millisecondsSinceEpoch}.png',
        );
        await _copyQuoteAndMessage();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(res.ok ? 'Saved lyric card PNG to ${res.displayPath}' : 'Save error: ${res.error}')),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Share error: $e')));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = ArgonTheme.of(context);
    final track = widget.track;
    final size = MediaQuery.sizeOf(context);

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 460, maxHeight: size.height * 0.9),
        child: GlassContainer(
          borderRadius: BorderRadius.circular(22),
          padding: const EdgeInsets.all(18),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Icon(Icons.format_quote_rounded, color: theme.accent, size: 22),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Share Favorite Lyrics',
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: theme.textPrimary),
                      ),
                    ),
                    IconButton(
                      icon: Icon(Icons.close_rounded, color: theme.textMuted),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(value: false, label: Text('Square Card')),
                    ButtonSegment(value: true, label: Text('9:16 Story')),
                  ],
                  selected: {_isStoryFormat},
                  onSelectionChanged: (s) => setState(() => _isStoryFormat = s.first),
                ),
                const SizedBox(height: 12),

                // Preview Card with Song Cover Art as full background
                RepaintBoundary(
                  key: _cardKey,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: _isStoryFormat ? 250 : 340),
                    child: AspectRatio(
                      aspectRatio: _isStoryFormat ? 9 / 16 : 1.05,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(18),
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            if (track?.coverUrl != null && track!.coverUrl!.isNotEmpty)
                              ArgonArtworkImage(
                                url: track.coverUrl,
                                width: 400,
                                height: 400,
                                fit: BoxFit.cover,
                              )
                            else
                              Container(color: ArgonColors.surfaceElevated),
                            // Dark scrim gradient ensuring crisp readable lyrics over artwork
                            Container(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [
                                    Colors.black.withValues(alpha: 0.48),
                                    Colors.black.withValues(alpha: 0.68),
                                    Colors.black.withValues(alpha: 0.88),
                                  ],
                                ),
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.all(18),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  // Track header pill
                                  Row(
                                    children: [
                                      if (track != null)
                                        ArgonArtworkImage(
                                          url: track.coverUrl,
                                          width: 34,
                                          height: 34,
                                          borderRadius: BorderRadius.circular(7),
                                        ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              track?.title ?? 'ArgonMusic',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 13),
                                            ),
                                            Text(
                                              track?.artistName ?? '',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(color: Colors.white70, fontSize: 11),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                  const Spacer(),
                                  if (_messageCtrl.text.trim().isNotEmpty) ...[
                                    Text(
                                      _messageCtrl.text.trim(),
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: ArgonColors.argonCyan.withValues(alpha: 0.92),
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                  ],
                                  Text(
                                    _quoteText,
                                    maxLines: _isStoryFormat ? 8 : 5,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 16.5,
                                      fontWeight: FontWeight.w800,
                                      height: 1.32,
                                    ),
                                  ),
                                  const Spacer(),
                                  Row(
                                    children: [
                                      const Icon(Icons.music_note_rounded, color: Colors.white70, size: 14),
                                      const SizedBox(width: 4),
                                      const Flexible(
                                        child: Text(
                                          'ArgonMusic',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 11),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Flexible(
                                        child: Text(
                                          'argonmusic.vercel.app',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          textAlign: TextAlign.right,
                                          style: TextStyle(color: Colors.white.withValues(alpha: 0.78), fontSize: 10, fontWeight: FontWeight.w600),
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

                const SizedBox(height: 12),
                TextField(
                  controller: _messageCtrl,
                  onChanged: (_) => setState(() {}),
                  maxLines: 2,
                  style: TextStyle(color: theme.textPrimary, fontSize: 13),
                  decoration: const InputDecoration(
                    labelText: 'Personal message for your friend',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: [
                    OutlinedButton.icon(
                      icon: const Icon(Icons.copy_rounded, size: 16),
                      label: const Text('Copy Quote'),
                      onPressed: _copyQuoteAndMessage,
                    ),
                    OutlinedButton.icon(
                      key: const Key('lyric_share_save_png_btn'),
                      icon: const Icon(Icons.download_rounded, size: 16),
                      label: Text(_saving ? 'Saving...' : 'Save PNG'),
                      onPressed: _saving ? null : _savePngOnly,
                    ),
                    FilledButton.icon(
                      icon: const Icon(Icons.share_rounded, size: 16),
                      label: Text(_saving ? 'Rendering...' : 'Share Card'),
                      onPressed: _saving ? null : _exportAndShareImage,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
