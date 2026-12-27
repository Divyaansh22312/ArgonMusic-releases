import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../core/services/system_integration_service.dart';
import '../../../core/theme/argon_theme.dart';
import '../../../core/theme/argon_typography.dart';
import '../../../core/widgets/argon_artwork.dart';
import '../../../domain/models/music_models.dart';

/// Centralized ArgonMusic share link & caption builder so every shared song,
/// album, playlist, artist, lyric card, story, and rewind links straight back
/// to the ArgonMusic website (`https://argonmusic.vercel.app`).
class ArgonShareLinks {
  static const String baseUrl = 'https://argonmusic.vercel.app';

  static String buildUrl({
    required String type,
    required String title,
    String? artist,
    String? id,
  }) {
    final params = <String, String>{
      'share': type,
      'title': title,
      if (artist != null && artist.trim().isNotEmpty) 'artist': artist.trim(),
      if (id != null && id.trim().isNotEmpty) 'id': id.trim(),
    };
    return Uri.parse(baseUrl).replace(queryParameters: params).toString();
  }

  static String buildCaption({
    required String type,
    required String title,
    String? artist,
    String? album,
    String? quote,
    String? id,
  }) {
    final url = buildUrl(type: type, title: title, artist: artist, id: id);
    final buf = StringBuffer();
    if (quote != null && quote.trim().isNotEmpty) {
      buf.writeln('"$quote"');
    }
    if (type == 'artist') {
      buf.writeln('Listen to $title on ArgonMusic');
    } else if (type == 'album') {
      final by = (artist != null && artist.isNotEmpty) ? ' by $artist' : '';
      buf.writeln('Listen to the album "$title"$by on ArgonMusic');
    } else if (type == 'playlist') {
      buf.writeln('Check out the playlist "$title" on ArgonMusic');
    } else {
      final by = (artist != null && artist.isNotEmpty) ? ' by $artist' : '';
      buf.writeln('Listen to "$title"$by on ArgonMusic');
      if (album != null && album.trim().isNotEmpty) {
        buf.writeln('Album: $album');
      }
    }
    buf.write(url);
    return buf.toString();
  }
}

/// Rich ArgonMusic Share Studio Dialog for Tracks, Albums, Playlists & Artists.
/// Renders a crisp Cover Art Share Card PNG and attaches it alongside a clickable
/// `https://argonmusic.vercel.app` link for WhatsApp, Instagram Story, Share Sheet,
/// Gallery PNG export, and Clipboard.
class TrackShareDialog extends StatefulWidget {
  final Track? track;
  final String itemType; // 'track' | 'album' | 'playlist' | 'artist'
  final String title;
  final String subtitle;
  final String? albumName;
  final String? coverUrl;
  final String? itemId;

  const TrackShareDialog({
    super.key,
    required Track this.track,
  })  : itemType = 'track',
        title = '',
        subtitle = '',
        albumName = null,
        coverUrl = null,
        itemId = null;

  const TrackShareDialog.custom({
    super.key,
    required this.itemType,
    required this.title,
    required this.subtitle,
    this.albumName,
    this.coverUrl,
    this.itemId,
  }) : track = null;

  static void show(BuildContext context, Track track) {
    showDialog(
      context: context,
      builder: (_) => TrackShareDialog(track: track),
    );
  }

  static void showCollection(
    BuildContext context, {
    required String type,
    required String title,
    String subtitle = '',
    String? coverUrl,
    String? id,
  }) {
    showDialog(
      context: context,
      builder: (_) => TrackShareDialog.custom(
        itemType: type,
        title: title,
        subtitle: subtitle,
        coverUrl: coverUrl,
        itemId: id,
      ),
    );
  }

  static void showArtist(
    BuildContext context, {
    required String name,
    String? coverUrl,
    String? id,
  }) {
    showDialog(
      context: context,
      builder: (_) => TrackShareDialog.custom(
        itemType: 'artist',
        title: name,
        subtitle: 'Artist on ArgonMusic',
        coverUrl: coverUrl,
        itemId: id,
      ),
    );
  }

  @override
  State<TrackShareDialog> createState() => _TrackShareDialogState();
}

class _TrackShareDialogState extends State<TrackShareDialog> {
  final GlobalKey _cardKey = GlobalKey();
  Color _accentTint = const Color(0xFF2563EB);
  bool _busy = false;

  String get _effectiveTitle => widget.track?.title ?? widget.title;
  String get _effectiveSubtitle => widget.track?.artistName ?? widget.subtitle;
  String get _effectiveAlbum => widget.track?.albumName ?? (widget.albumName ?? '');
  String? get _effectiveCover => widget.track?.coverUrl ?? widget.coverUrl;
  String? get _effectiveId => widget.track?.id ?? widget.itemId;

  String get _shareUrl => ArgonShareLinks.buildUrl(
        type: widget.itemType,
        title: _effectiveTitle,
        artist: widget.itemType == 'artist' ? null : _effectiveSubtitle,
        id: _effectiveId,
      );

  String get _shareText => ArgonShareLinks.buildCaption(
        type: widget.itemType,
        title: _effectiveTitle,
        artist: widget.itemType == 'artist' ? null : _effectiveSubtitle,
        album: _effectiveAlbum,
        id: _effectiveId,
      );

  @override
  void initState() {
    super.initState();
    _loadCoverTint();
  }

  Future<void> _loadCoverTint() async {
    final url = _effectiveCover;
    if (url == null || url.isEmpty) return;
    final c = await ArtworkColorExtractor.extract(url);
    if (mounted && c != null) {
      setState(() => _accentTint = c);
    }
  }

  Future<Uint8List?> _captureCardPng() async {
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return null;
    final ctx = _cardKey.currentContext;
    if (ctx == null) return null;
    final boundary = ctx.findRenderObject() as RenderRepaintBoundary?;
    if (boundary == null) return null;
    for (final ratio in [3.5, 2.5, 1.8]) {
      try {
        final image = await boundary.toImage(pixelRatio: ratio);
        final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
        if (byteData != null) return byteData.buffer.asUint8List();
      } catch (_) {}
    }
    return null;
  }

  Future<String?> _writeTempCardFile(Uint8List bytes) async {
    final dir = await getTemporaryDirectory();
    final safe = _effectiveTitle.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    final file = File(
      p.join(dir.path, 'argon_share_${safe}_${DateTime.now().millisecondsSinceEpoch}.png'),
    );
    await file.writeAsBytes(bytes, flush: true);
    return file.path;
  }

  Future<void> _handleAction(String target) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await Clipboard.setData(ClipboardData(text: _shareText));
      if (target == 'copy') {
        if (mounted) {
          Navigator.of(context).pop();
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Copied ArgonMusic share link to clipboard!'),
            ),
          );
        }
        return;
      }

      final pngBytes = await _captureCardPng();
      if (pngBytes == null) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Could not render cover card — copied share link instead.'),
            ),
          );
        }
        return;
      }

      final safe = _effectiveTitle.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
      final fileName = 'ArgonMusic_${safe}_${DateTime.now().millisecondsSinceEpoch}.png';

      if (target == 'save' || !Platform.isAndroid) {
        final saved = await SystemIntegrationService.instance.saveImageToGallery(
          pngBytes: pngBytes,
          fileName: fileName,
        );
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                saved.ok
                    ? 'Saved cover share card to ${saved.displayPath} & copied link!'
                    : 'Saved link to clipboard (card error: ${saved.error ?? 'unknown'})',
              ),
            ),
          );
        }
        return;
      }

      final tempPath = await _writeTempCardFile(pngBytes);
      if (tempPath == null) return;

      if (target == 'whatsapp') {
        await SystemIntegrationService.instance.shareToWhatsApp(
          filePath: tempPath,
          text: _shareText,
        );
      } else if (target == 'ig_story') {
        final opened = await SystemIntegrationService.instance.shareToInstagramStory(
          filePath: tempPath,
          mimeType: 'image/png',
          contentUrl: _shareUrl,
        );
        if (!opened) {
          await SystemIntegrationService.instance.shareFile(
            filePath: tempPath,
            mimeType: 'image/png',
            text: _shareText,
          );
        }
      } else {
        await SystemIntegrationService.instance.shareFile(
          filePath: tempPath,
          mimeType: 'image/png',
          text: _shareText,
        );
      }
      if (mounted) Navigator.of(context).pop();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = ArgonTheme.of(context);
    final hsl = HSLColor.fromColor(_accentTint);
    final gradTop = hsl
        .withLightness((hsl.lightness * 0.45).clamp(0.16, 0.38))
        .withSaturation((hsl.saturation * 0.9).clamp(0.28, 0.85))
        .toColor();
    final gradBottom = hsl
        .withLightness((hsl.lightness * 0.18).clamp(0.05, 0.14))
        .withSaturation((hsl.saturation * 0.75).clamp(0.2, 0.65))
        .toColor();

    final badgeLabel = switch (widget.itemType) {
      'album' => 'ALBUM ON ARGONMUSIC',
      'playlist' => 'PLAYLIST ON ARGONMUSIC',
      'artist' => 'ARTIST ON ARGONMUSIC',
      _ => 'LISTEN ON ARGONMUSIC',
    };

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: theme.surfaceCard,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: theme.borderLight),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.55),
                blurRadius: 32,
                offset: const Offset(0, 14),
              ),
            ],
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(Icons.share_rounded, color: theme.accent, size: 21),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Share on ArgonMusic',
                        style: TextStyle(
                          color: theme.textPrimary,
                          fontWeight: FontWeight.w800,
                          fontSize: 17,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: Icon(Icons.close_rounded, color: theme.textSecondary, size: 20),
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                // Rendered Cover Art Share Card (visually distinctive editorial Story & Cover export)
                RepaintBoundary(
                  key: _cardKey,
                  child: Container(
                    key: const Key('argon_rich_share_card'),
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(24),
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [gradTop, gradBottom, const Color(0xFF07090D)],
                      ),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.22),
                        width: 1.2,
                      ),
                    ),
                    child: Stack(
                      children: [
                        // Subtle editorial radial cover aura behind artwork
                        Positioned(
                          top: -40,
                          right: -30,
                          child: Container(
                            width: 180,
                            height: 180,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: RadialGradient(
                                colors: [
                                  _accentTint.withValues(alpha: 0.34),
                                  Colors.transparent,
                                ],
                              ),
                            ),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(22, 20, 22, 20),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                    decoration: BoxDecoration(
                                      color: Colors.white.withValues(alpha: 0.14),
                                      borderRadius: BorderRadius.circular(999),
                                      border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
                                    ),
                                    child: Text(
                                      badgeLabel,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 9.5,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: 1.1,
                                      ),
                                    ),
                                  ),
                                  // Distinctive micro-waveform studio signature bars
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      for (final h in const [7.0, 14.0, 10.0, 16.0, 9.0])
                                        Container(
                                          width: 2.6,
                                          height: h,
                                          margin: const EdgeInsets.only(left: 2.5),
                                          decoration: BoxDecoration(
                                            color: Colors.white.withValues(alpha: 0.78),
                                            borderRadius: BorderRadius.circular(2),
                                          ),
                                        ),
                                    ],
                                  ),
                                ],
                              ),
                              const SizedBox(height: 20),
                              Container(
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(
                                    widget.itemType == 'artist' ? 92 : 20,
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color: _accentTint.withValues(alpha: 0.42),
                                      blurRadius: 34,
                                      spreadRadius: -4,
                                      offset: const Offset(0, 16),
                                    ),
                                    BoxShadow(
                                      color: Colors.black.withValues(alpha: 0.55),
                                      blurRadius: 16,
                                      offset: const Offset(0, 8),
                                    ),
                                  ],
                                ),
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(
                                    widget.itemType == 'artist' ? 92 : 18,
                                  ),
                                  child: ArgonArtworkImage(
                                    url: _effectiveCover,
                                    width: 184,
                                    height: 184,
                                    targetResolution: 600,
                                    borderRadius: BorderRadius.circular(
                                      widget.itemType == 'artist' ? 92 : 18,
                                    ),
                                    showDepthShadow: false,
                                    showGlassBorder: true,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 18),
                              Text(
                                _effectiveTitle,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontFamily: ArgonTypography.displayFontFamily,
                                  fontFamilyFallback: ArgonTypography.displayFontFallback,
                                  color: Colors.white,
                                  fontSize: 22,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -0.4,
                                  height: 1.15,
                                ),
                              ),
                              if (_effectiveSubtitle.isNotEmpty) ...[
                                const SizedBox(height: 5),
                                Text(
                                  _effectiveSubtitle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: Colors.white.withValues(alpha: 0.80),
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                    letterSpacing: 0.2,
                                  ),
                                ),
                              ],
                              const SizedBox(height: 18),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.36),
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: const [
                                    Icon(Icons.play_circle_fill_rounded,
                                        color: Colors.white, size: 15),
                                    SizedBox(width: 6),
                                    Flexible(
                                      child: Text(
                                        'argonmusic.vercel.app',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: Colors.white,
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

                const SizedBox(height: 12),
                // Clean minimized link chip (replaces raw query-string URL dump in preview)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: theme.surfaceElevated.withValues(alpha: 0.55),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: theme.borderSubtle),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.link_rounded, size: 15, color: theme.accent),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Share link ready · argonmusic.vercel.app',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: theme.textSecondary,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),

                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: [
                    FilledButton.icon(
                      key: const Key('share_whatsapp_btn'),
                      onPressed: _busy ? null : () => _handleAction('whatsapp'),
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF25D366),
                        foregroundColor: const Color(0xFF042211),
                      ),
                      icon: const Icon(Icons.chat_rounded, size: 16),
                      label: const Text('WhatsApp', style: TextStyle(fontWeight: FontWeight.w800)),
                    ),
                    FilledButton.icon(
                      key: const Key('share_ig_story_btn'),
                      onPressed: _busy ? null : () => _handleAction('ig_story'),
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFFE1306C),
                        foregroundColor: Colors.white,
                      ),
                      icon: const Icon(Icons.auto_awesome_rounded, size: 16),
                      label: const Text('IG Story', style: TextStyle(fontWeight: FontWeight.w800)),
                    ),
                    FilledButton.tonalIcon(
                      key: const Key('share_native_btn'),
                      onPressed: _busy ? null : () => _handleAction('share'),
                      icon: const Icon(Icons.ios_share_rounded, size: 16),
                      label: const Text('Share'),
                    ),
                    OutlinedButton.icon(
                      key: const Key('share_save_png_btn'),
                      onPressed: _busy ? null : () => _handleAction('save'),
                      icon: const Icon(Icons.download_rounded, size: 16),
                      label: const Text('Save PNG'),
                    ),
                    OutlinedButton.icon(
                      key: const Key('share_copy_link_btn'),
                      onPressed: _busy ? null : () => _handleAction('copy'),
                      icon: const Icon(Icons.link_rounded, size: 16),
                      label: const Text('Copy Link'),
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
