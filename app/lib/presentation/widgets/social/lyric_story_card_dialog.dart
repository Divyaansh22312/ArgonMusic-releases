import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../core/services/system_integration_service.dart';
import '../../../core/theme/argon_theme.dart';
import '../../../core/theme/argon_typography.dart';
import '../../../core/theme/dynamic_theme_service.dart';
import '../../../core/widgets/argon_artwork.dart';
import '../../../domain/models/lyrics_models.dart';
import '../../../domain/models/music_models.dart';

class _CardStylePreset {
  final String id;
  final String label;
  final List<Color> colors;
  final Color ink;
  final bool usesCoverArt;
  final bool blurCover;

  const _CardStylePreset({
    required this.id,
    required this.label,
    required this.colors,
    required this.ink,
    this.usesCoverArt = false,
    this.blurCover = false,
  });
}

/// Customizable Lyric Share Card & Story Studio (1:1 Square, 4:5 Portrait, 9:16 Story).
/// Features album artwork, song & artist header, selectable synced lyric lines,
/// Cover Art / 12 vibrant color & gradient backgrounds, 8 cool typography fonts,
/// alignment/waveform/grain toggles, ArgonMusic signature mark underneath, and
/// direct 1-tap share to Instagram Stories, WhatsApp, Instagram, or PNG export.
class LyricStoryCardDialog extends StatefulWidget {
  final Track track;
  final LyricsData? lyrics;
  final int initialLineIndex;

  const LyricStoryCardDialog({
    super.key,
    required this.track,
    this.lyrics,
    this.initialLineIndex = 0,
  });

  /// Computes a sharp Retina pixelRatio guaranteeing crisp >= 1620px–2600px PNGs
  /// so Instagram Stories & WhatsApp never look blurry or 720p.
  static double computeSharePixelRatio(Size logicalSize) {
    return _LyricStoryCardDialogState.computeHighResPixelRatio(logicalSize);
  }

  static Future<void> show(
    BuildContext context, {
    required Track track,
    LyricsData? lyrics,
    int initialLineIndex = 0,
  }) {
    return showDialog<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.78),
      builder: (_) => LyricStoryCardDialog(
        track: track,
        lyrics: lyrics,
        initialLineIndex: initialLineIndex,
      ),
    );
  }

  @override
  State<LyricStoryCardDialog> createState() => _LyricStoryCardDialogState();
}

class _LyricStoryCardDialogState extends State<LyricStoryCardDialog> {
  final GlobalKey _cardCaptureKey = GlobalKey();

  static const List<String> _fonts = [
    'Segoe UI',
    'Georgia',
    'Impact',
    'Garamond',
    'Consolas',
    'Trebuchet MS',
    'Cambria',
    'Segoe Script',
  ];

  late List<String> _availableLines;
  final Set<int> _selectedIndices = {};
  String _selectedBgId = 'rose_crimson';
  String _selectedFont = 'Segoe UI';
  String _aspectId = '1:1'; // '1:1', '4:5', '9:16'
  TextAlign _textAlign = TextAlign.left;
  double _fontScale = 1.0;
  bool _italic = false;
  bool _showWaveform = true;
  bool _showVinylStamp = false;
  bool _exporting = false;

  @override
  void initState() {
    super.initState();
    final raw = widget.lyrics?.lines
            .where((l) => !l.isInstrumentalBreak && l.text.trim().isNotEmpty)
            .map((l) => l.text.trim())
            .toList() ??
        [];
    _availableLines = raw.isNotEmpty
        ? raw
        : [
            widget.track.title,
            'by ${widget.track.artistName}',
          ];

    final int start = widget.initialLineIndex.clamp(0, math.max(0, _availableLines.length - 1)).toInt();
    for (int i = start; i < math.min(_availableLines.length, start + 4); i++) {
      _selectedIndices.add(i);
    }
  }

  List<_CardStylePreset> _buildPresets() {
    final dyn = DynamicThemeService().currentDynamicColor ?? const Color(0xFFD6455D);
    final dynDark = HSLColor.fromColor(dyn).withLightness(0.16).toColor();
    return [
      const _CardStylePreset(
        id: 'rose_crimson',
        label: 'Rose Pop',
        colors: [Color(0xFFC94458), Color(0xFFB3384C)],
        ink: Color(0xFF14080A),
      ),
      const _CardStylePreset(
        id: 'cover_full',
        label: 'Cover Art',
        colors: [Color(0xFF120C14), Color(0xFF0A0A0F)],
        ink: Colors.white,
        usesCoverArt: true,
        blurCover: false,
      ),
      const _CardStylePreset(
        id: 'cover_frosted',
        label: 'Frosted Cover',
        colors: [Color(0xFF16121C), Color(0xFF0C0C14)],
        ink: Colors.white,
        usesCoverArt: true,
        blurCover: true,
      ),
      _CardStylePreset(
        id: 'dynamic_album',
        label: 'Album Hue',
        colors: [dyn, dynDark],
        ink: dyn.computeLuminance() > 0.55 ? const Color(0xFF141418) : Colors.white,
      ),
      const _CardStylePreset(
        id: 'oled_black',
        label: 'OLED Black',
        colors: [Color(0xFF0A0A0D), Color(0xFF030305)],
        ink: Colors.white,
      ),
      const _CardStylePreset(
        id: 'editorial_cream',
        label: 'Editorial Paper',
        colors: [Color(0xFFF3EFE6), Color(0xFFE7E0D0)],
        ink: Color(0xFF161513),
      ),
      const _CardStylePreset(
        id: 'electric_blue',
        label: 'Electric Blue',
        colors: [Color(0xFF1D4ED8), Color(0xFF0B1F5C)],
        ink: Colors.white,
      ),
      const _CardStylePreset(
        id: 'emerald_velvet',
        label: 'Emerald',
        colors: [Color(0xFF0D6B4F), Color(0xFF072B21)],
        ink: Colors.white,
      ),
      const _CardStylePreset(
        id: 'royal_aurum',
        label: 'Royal Gold',
        colors: [Color(0xFF5A1624), Color(0xFF1B070C)],
        ink: Color(0xFFF6DFB0),
      ),
      const _CardStylePreset(
        id: 'ultraviolet',
        label: 'Ultraviolet',
        colors: [Color(0xFF7E22CE), Color(0xFF1E0B38)],
        ink: Colors.white,
      ),
      const _CardStylePreset(
        id: 'sunset_coral',
        label: 'Sunset',
        colors: [Color(0xFFFF6B57), Color(0xFF8B2358)],
        ink: Colors.white,
      ),
      const _CardStylePreset(
        id: 'aurora_mesh',
        label: 'Aurora',
        colors: [Color(0xFF0EA5E9), Color(0xFF6D28D9)],
        ink: Colors.white,
      ),
    ];
  }

  List<String> get _chosenLines {
    final sorted = _selectedIndices.toList()..sort();
    if (sorted.isEmpty) return [_availableLines.first];
    return sorted.map((i) => _availableLines[i]).toList();
  }

  double get _aspectRatio {
    switch (_aspectId) {
      case '4:5':
        return 4 / 5;
      case '9:16':
        return 9 / 16;
      case '1:1':
      default:
        return 1.0;
    }
  }

  /// Computes a sharp Retina pixelRatio guaranteeing crisp >= 1620px–2600px PNGs
  /// so Instagram Stories & WhatsApp never look blurry or 720p.
  static double computeHighResPixelRatio(Size logicalSize) {
    final w = logicalSize.width > 0 ? logicalSize.width : 320.0;
    final h = logicalSize.height > 0 ? logicalSize.height : 320.0;
    final targetByWidth = 1620.0 / w;
    final capByLongestEdge = 2600.0 / math.max(w, h);
    return math.min(targetByWidth.clamp(3.5, 7.0), capByLongestEdge.clamp(3.0, 7.0))
        .clamp(3.0, 7.0);
  }

  Future<Uint8List?> _capturePngBytes() async {
    // Ensure the current frame has finished layout & paint before snapshotting
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return null;
    final boundary = _cardCaptureKey.currentContext?.findRenderObject()
        as RenderRepaintBoundary?;
    if (boundary == null) return null;
    final preferredRatio = computeHighResPixelRatio(boundary.size);
    final ratiosToTry = <double>[
      preferredRatio,
      if (preferredRatio > 3.5) 3.5,
      2.5,
      1.5,
    ];
    for (final ratio in ratiosToTry) {
      ui.Image? img;
      try {
        img = await boundary.toImage(pixelRatio: ratio);
        final bd = await img.toByteData(format: ui.ImageByteFormat.png);
        if (bd != null && bd.lengthInBytes > 0) {
          return bd.buffer.asUint8List();
        }
      } catch (e) {
        debugPrint('[LyricStoryCard] toImage(pixelRatio: $ratio) retry note: $e');
      } finally {
        img?.dispose();
      }
    }
    return null;
  }

  Future<String?> _writeTempShareFile(Uint8List pngBytes, String fileName) async {
    final dir = await getTemporaryDirectory();
    final file = File(p.join(dir.path, fileName));
    await file.writeAsBytes(pngBytes, flush: true);
    return file.path;
  }

  Future<void> _exportAndShare(String target) async {
    if (_exporting) return;
    setState(() => _exporting = true);
    try {
      final pngBytes = await _capturePngBytes();
      if (pngBytes == null) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Could not render Lyric Card image. Please try again.')),
          );
        }
        return;
      }

      final safeTitle = widget.track.title.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
      final fileName = 'ArgonMusic_LyricCard_${safeTitle}_${DateTime.now().millisecondsSinceEpoch}.png';
      final shareUrl = Uri.parse('https://argonmusic.vercel.app').replace(
        queryParameters: {
          'share': 'lyrics',
          'title': widget.track.title,
          'artist': widget.track.artistName,
          'id': widget.track.id,
        },
      ).toString();
      final caption =
          '"${_chosenLines.join(' / ')}"\n— ${widget.track.title} by ${widget.track.artistName}\nListen on ArgonMusic: $shareUrl';
      await Clipboard.setData(ClipboardData(text: caption));

      if (target == 'save') {
        final saved = await SystemIntegrationService.instance.saveImageToGallery(
          pngBytes: pngBytes,
          fileName: fileName,
        );
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              saved.ok
                  ? 'Saved PNG to ${saved.displayPath ?? fileName}!'
                  : 'Failed to save PNG: ${saved.error ?? 'Unknown error'}',
            ),
          ),
        );
        return;
      }

      // Share flows: write to cacheDir (required by Android FileProvider) AND save on desktop
      final sharePath = await _writeTempShareFile(pngBytes, fileName);
      if (sharePath == null) return;

      bool shared = false;
      if (Platform.isAndroid) {
        if (target == 'ig_story') {
          shared = await SystemIntegrationService.instance.shareToInstagramStory(
            filePath: sharePath,
            mimeType: 'image/png',
            contentUrl: shareUrl,
          );
        } else if (target == 'whatsapp') {
          shared = await SystemIntegrationService.instance.shareToWhatsApp(
            filePath: sharePath,
            text: caption,
          );
        } else if (target == 'instagram') {
          shared = await SystemIntegrationService.instance.shareToInstagram(
            filePath: sharePath,
            text: caption,
          );
        } else if (target == 'share') {
          shared = await SystemIntegrationService.instance.shareFile(
            filePath: sharePath,
            text: caption,
          );
        }
      } else {
        final saved = await SystemIntegrationService.instance.saveImageToGallery(
          pngBytes: pngBytes,
          fileName: fileName,
        );
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              saved.ok
                  ? 'Saved PNG to ${saved.displayPath} & copied caption!'
                  : 'Save error: ${saved.error ?? 'Unknown error'}',
            ),
          ),
        );
        return;
      }

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            shared
                ? 'Opening share sheet for $fileName'
                : 'Share sheet unavailable — tap Save PNG to export to Gallery!',
          ),
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Lyric Card export error: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = ArgonTheme.of(context);
    final presets = _buildPresets();
    final activePreset = presets.firstWhere(
      (p) => p.id == _selectedBgId,
      orElse: () => presets.first,
    );
    final isWide = MediaQuery.of(context).size.width >= 820;

    return Dialog(
      key: const Key('lyric_story_card_dialog'),
      backgroundColor: theme.surfaceSolid,
      insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 20),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: BorderSide(color: theme.borderLight),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 960, maxHeight: 720),
        child: Column(
          children: [
            // Header
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 14, 10),
              child: Row(
                children: [
                  Icon(Icons.auto_stories_rounded, color: theme.accent, size: 22),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Argon Lyric Story Studio',
                          style: TextStyle(
                            color: theme.textPrimary,
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          'Customize lyrics, cover art, colors & fonts — share straight to Stories & WhatsApp',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: theme.textSecondary, fontSize: 11.5),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: Icon(Icons.close_rounded, color: theme.textSecondary),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            Divider(color: theme.dividerColor, height: 1),
            Expanded(
              child: isWide
                  ? Row(
                      children: [
                        Expanded(
                          flex: 5,
                          child: Center(
                            child: Padding(
                              padding: const EdgeInsets.all(20),
                              child: _buildLiveCardPreview(activePreset),
                            ),
                          ),
                        ),
                        VerticalDivider(color: theme.dividerColor, width: 1),
                        Expanded(
                          flex: 5,
                          child: _buildCustomizerControls(theme, presets),
                        ),
                      ],
                    )
                  : SingleChildScrollView(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        children: [
                          SizedBox(
                            height: 330,
                            child: Center(child: _buildLiveCardPreview(activePreset)),
                          ),
                          const SizedBox(height: 14),
                          _buildCustomizerControls(theme, presets, embedded: true),
                        ],
                      ),
                    ),
            ),
            Divider(color: theme.dividerColor, height: 1),
            // Direct Share Action Bar
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.end,
                children: [
                  ElevatedButton.icon(
                    key: const Key('share_card_ig_story_btn'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFFE1306C),
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    icon: const Icon(Icons.camera_alt_rounded, size: 17),
                    label: const Text('Insta Story', style: TextStyle(fontWeight: FontWeight.w700)),
                    onPressed: _exporting ? null : () => _exportAndShare('ig_story'),
                  ),
                  ElevatedButton.icon(
                    key: const Key('share_card_whatsapp_btn'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF25D366),
                      foregroundColor: const Color(0xFF062111),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    icon: const Icon(Icons.chat_rounded, size: 17),
                    label: const Text('WhatsApp', style: TextStyle(fontWeight: FontWeight.w700)),
                    onPressed: _exporting ? null : () => _exportAndShare('whatsapp'),
                  ),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: theme.textPrimary,
                      side: BorderSide(color: theme.borderLight),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    icon: const Icon(Icons.share_rounded, size: 17),
                    label: const Text('Share'),
                    onPressed: _exporting ? null : () => _exportAndShare('share'),
                  ),
                  FilledButton.icon(
                    key: const Key('share_card_save_png_btn'),
                    style: FilledButton.styleFrom(
                      backgroundColor: theme.accent,
                      foregroundColor: theme.playButtonForeground,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    icon: const Icon(Icons.download_rounded, size: 17),
                    label: const Text('Save PNG'),
                    onPressed: _exporting ? null : () => _exportAndShare('save'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLiveCardPreview(_CardStylePreset preset) {
    final chosen = _chosenLines;
    final hasCover = (widget.track.coverUrl ?? '').trim().isNotEmpty;

    return AspectRatio(
      aspectRatio: _aspectRatio,
      child: RepaintBoundary(
        key: _cardCaptureKey,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(24),
          child: Stack(
            fit: StackFit.expand,
            children: [
              // Base color/gradient
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: preset.colors,
                  ),
                ),
              ),
              // Optional Full-Bleed or Frosted Album Cover Art backdrop
              if (preset.usesCoverArt && hasCover) ...[
                if (preset.blurCover)
                  ImageFiltered(
                    imageFilter: ui.ImageFilter.blur(sigmaX: 20, sigmaY: 20),
                    child: ArgonArtworkImage(
                      url: widget.track.coverUrl,
                      width: double.infinity,
                      height: double.infinity,
                      targetResolution: 720,
                      borderRadius: BorderRadius.zero,
                    ),
                  )
                else
                  ArgonArtworkImage(
                    url: widget.track.coverUrl,
                    width: double.infinity,
                    height: double.infinity,
                    targetResolution: 720,
                    borderRadius: BorderRadius.zero,
                  ),
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.black.withValues(alpha: 0.45),
                        Colors.black.withValues(alpha: 0.62),
                        Colors.black.withValues(alpha: 0.78),
                      ],
                    ),
                  ),
                ),
              ],
              // Optional subtle vinyl corner watermark
              if (_showVinylStamp)
                Positioned(
                  right: -42,
                  top: -42,
                  child: Container(
                    width: 140,
                    height: 140,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: preset.ink.withValues(alpha: 0.14),
                        width: 12,
                      ),
                    ),
                  ),
                ),
              // Foreground Card Content (matching Lovers Rock layout + ArgonMusic polish!)
              Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  crossAxisAlignment: _textAlign == TextAlign.center
                      ? CrossAxisAlignment.center
                      : CrossAxisAlignment.start,
                  children: [
                    // Track Header (Cover Thumb + Title + Artist)
                    Row(
                      mainAxisAlignment: _textAlign == TextAlign.center
                          ? MainAxisAlignment.center
                          : MainAxisAlignment.start,
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: ArgonArtworkImage(
                            url: widget.track.coverUrl,
                            width: 44,
                            height: 44,
                            targetResolution: 600,
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Flexible(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                widget.track.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontFamily: _selectedFont,
                                  color: preset.ink,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 1),
                              Text(
                                widget.track.artistName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontFamily: _selectedFont,
                                  color: preset.ink.withValues(alpha: 0.74),
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    // Bold Customizable Selected Lyrics Block (auto-fits cleanly without overflow)
                    Expanded(
                      child: Align(
                        alignment: _textAlign == TextAlign.center
                            ? Alignment.center
                            : Alignment.centerLeft,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: _textAlign == TextAlign.center
                              ? Alignment.center
                              : Alignment.centerLeft,
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 310),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: _textAlign == TextAlign.center
                                  ? CrossAxisAlignment.center
                                  : CrossAxisAlignment.start,
                              children: [
                                for (final line in chosen)
                                  Padding(
                                    padding: const EdgeInsets.only(bottom: 4),
                                    child: Text(
                                      line,
                                      textAlign: _textAlign,
                                      style: TextStyle(
                                        fontFamily: _selectedFont,
                                        fontStyle: _italic ? FontStyle.italic : FontStyle.normal,
                                        color: preset.ink,
                                        fontSize: (chosen.length >= 5 ? 18.0 : 22.5) * _fontScale,
                                        height: 1.20,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: -0.4,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    // Optional decorative waveform strip
                    if (_showWaveform) ...[
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: List.generate(18, (i) {
                          final h = 4.0 + ((i * 7 + 3) % 9) * 1.4;
                          return Container(
                            width: 2.5,
                            height: h,
                            margin: const EdgeInsets.only(right: 3),
                            decoration: BoxDecoration(
                              color: preset.ink.withValues(alpha: 0.34),
                              borderRadius: BorderRadius.circular(2),
                            ),
                          );
                        }),
                      ),
                      const SizedBox(height: 12),
                    ],
                    // ArgonMusic Signature Mark Underneath (like screenshot!)
                    Row(
                      mainAxisAlignment: _textAlign == TextAlign.center
                          ? MainAxisAlignment.center
                          : MainAxisAlignment.start,
                      children: [
                        Container(
                          width: 24,
                          height: 24,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: preset.ink,
                          ),
                          child: Icon(
                            Icons.graphic_eq_rounded,
                            size: 14,
                            color: preset.colors.first,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'ArgonMusic',
                          style: TextStyle(
                            fontFamily: ArgonTypography.fontFamily,
                            color: preset.ink,
                            fontSize: 15,
                            fontWeight: FontWeight.w900,
                            letterSpacing: -0.3,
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
    );
  }

  Widget _buildCustomizerControls(
    ArgonThemeData theme,
    List<_CardStylePreset> presets, {
    bool embedded = false,
  }) {
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 1. Format / Aspect Ratio
        Text(
          'CARD FORMAT',
          style: TextStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.w800,
            letterSpacing: 1.4,
            color: theme.textSecondary,
          ),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          children: [
            for (final fmt in const [
              ('1:1', 'Square (1:1)'),
              ('4:5', 'Post (4:5)'),
              ('9:16', 'Story (9:16)'),
            ])
              ChoiceChip(
                label: Text(fmt.$2, style: const TextStyle(fontSize: 11.5)),
                selected: _aspectId == fmt.$1,
                onSelected: (_) => setState(() => _aspectId = fmt.$1),
              ),
          ],
        ),
        const SizedBox(height: 14),

        // 2. Backdrop & Colors
        Text(
          'BACKDROP & COLOR THEME',
          style: TextStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.w800,
            letterSpacing: 1.4,
            color: theme.textSecondary,
          ),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final p in presets)
              InkWell(
                borderRadius: BorderRadius.circular(18),
                onTap: () => setState(() => _selectedBgId = p.id),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(colors: p.colors),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: _selectedBgId == p.id ? theme.accent : Colors.white24,
                      width: _selectedBgId == p.id ? 2.2 : 1.0,
                    ),
                  ),
                  child: Text(
                    p.label,
                    style: TextStyle(
                      color: p.ink,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 14),

        // 3. Fonts
        Text(
          'TYPOGRAPHY FONT',
          style: TextStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.w800,
            letterSpacing: 1.4,
            color: theme.textSecondary,
          ),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final f in _fonts)
              ChoiceChip(
                label: Text(f, style: TextStyle(fontFamily: f, fontSize: 11.5)),
                selected: _selectedFont == f,
                onSelected: (_) => setState(() => _selectedFont = f),
              ),
          ],
        ),
        const SizedBox(height: 12),

        // 4. Size, Align & Extras
        Row(
          children: [
            Text('Text Size', style: TextStyle(fontSize: 12, color: theme.textSecondary)),
            Expanded(
              child: Slider(
                value: _fontScale,
                min: 0.75,
                max: 1.35,
                activeColor: theme.accent,
                onChanged: (v) => setState(() => _fontScale = v),
              ),
            ),
            IconButton(
              tooltip: 'Toggle Alignment',
              icon: Icon(
                _textAlign == TextAlign.center
                    ? Icons.format_align_center_rounded
                    : Icons.format_align_left_rounded,
                size: 19,
                color: theme.textPrimary,
              ),
              onPressed: () => setState(() {
                _textAlign = _textAlign == TextAlign.left
                    ? TextAlign.center
                    : TextAlign.left;
              }),
            ),
            IconButton(
              tooltip: 'Italic',
              icon: Icon(
                Icons.format_italic_rounded,
                size: 19,
                color: _italic ? theme.accent : theme.textSecondary,
              ),
              onPressed: () => setState(() => _italic = !_italic),
            ),
          ],
        ),
        Wrap(
          spacing: 8,
          children: [
            FilterChip(
              label: const Text('Waveform Strip', style: TextStyle(fontSize: 11)),
              selected: _showWaveform,
              onSelected: (v) => setState(() => _showWaveform = v),
            ),
            FilterChip(
              label: const Text('Vinyl Stamp', style: TextStyle(fontSize: 11)),
              selected: _showVinylStamp,
              onSelected: (v) => setState(() => _showVinylStamp = v),
            ),
          ],
        ),
        const SizedBox(height: 14),

        // 5. Select Lyrics Lines (up to 6)
        Text(
          'PICK LYRIC LINES (${_selectedIndices.length}/6)',
          style: TextStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.w800,
            letterSpacing: 1.4,
            color: theme.textSecondary,
          ),
        ),
        const SizedBox(height: 6),
        for (int i = 0; i < math.min(_availableLines.length, 24); i++)
          InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: () {
              setState(() {
                if (_selectedIndices.contains(i)) {
                  if (_selectedIndices.length > 1) _selectedIndices.remove(i);
                } else if (_selectedIndices.length < 6) {
                  _selectedIndices.add(i);
                }
              });
            },
            child: Container(
              width: double.infinity,
              margin: const EdgeInsets.only(bottom: 4),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                color: _selectedIndices.contains(i)
                    ? theme.accent.withValues(alpha: 0.16)
                    : theme.background.withValues(alpha: 0.45),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: _selectedIndices.contains(i)
                      ? theme.accent
                      : theme.borderSubtle,
                ),
              ),
              child: Text(
                _availableLines[i],
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: theme.textPrimary,
                  fontSize: 12,
                  fontWeight:
                      _selectedIndices.contains(i) ? FontWeight.w700 : FontWeight.w400,
                ),
              ),
            ),
          ),
      ],
    );

    if (embedded) return content;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(18),
      child: content,
    );
  }
}
