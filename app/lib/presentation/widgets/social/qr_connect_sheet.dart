import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../core/theme/argon_theme.dart';
import '../../../core/utils/qr_matrix.dart';
import '../../../core/widgets/glass_container.dart';
import '../../../domain/models/music_models.dart';
import '../../controllers/player_controller.dart';

/// Argon QR Connect: generate scannable QR codes & argonmusic:// links for
/// any Track, Album, or Playlist — and decode/open shared links from another device.
class QrConnectSheet extends StatefulWidget {
  final PlayerController controller;
  final Track? track;
  final Playlist? playlist;
  final Album? album;

  const QrConnectSheet({
    super.key,
    required this.controller,
    this.track,
    this.playlist,
    this.album,
  });

  static Future<void> show(
    BuildContext context, {
    required PlayerController controller,
    Track? track,
    Playlist? playlist,
    Album? album,
  }) {
    return showDialog<void>(
      context: context,
      builder: (_) => QrConnectSheet(
        controller: controller,
        track: track,
        playlist: playlist,
        album: album,
      ),
    );
  }

  @override
  State<QrConnectSheet> createState() => _QrConnectSheetState();
}

class _QrConnectSheetState extends State<QrConnectSheet> {
  final TextEditingController _inputController = TextEditingController();
  bool _receiveTab = false;
  String? _status;

  String get _payloadUri {
    if (widget.track != null) {
      final t = widget.track!;
      return Uri(
        scheme: 'argonmusic',
        host: 'share',
        queryParameters: {
          'type': 'track',
          'id': t.id,
          'title': t.title,
          'artist': t.artistName,
          if (t.coverUrl != null) 'cover': t.coverUrl!,
        },
      ).toString();
    }
    if (widget.playlist != null) {
      final p = widget.playlist!;
      return Uri(
        scheme: 'argonmusic',
        host: 'share',
        queryParameters: {
          'type': 'playlist',
          'id': p.id,
          'title': p.title,
        },
      ).toString();
    }
    if (widget.album != null) {
      final a = widget.album!;
      return Uri(
        scheme: 'argonmusic',
        host: 'share',
        queryParameters: {
          'type': 'album',
          'id': a.id,
          'title': a.title,
          'artist': a.artistName,
        },
      ).toString();
    }
    return 'https://argonmusic.vercel.app';
  }

  String get _displayTitle {
    if (widget.track != null) return widget.track!.title;
    if (widget.playlist != null) return widget.playlist!.title;
    if (widget.album != null) return widget.album!.title;
    return 'ArgonMusic';
  }

  Future<void> _openSharedLink(String raw) async {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return;

    try {
      Map<String, String> params = {};
      if (trimmed.startsWith('{')) {
        final decoded = jsonDecode(trimmed) as Map<String, dynamic>;
        params = decoded.map((k, v) => MapEntry(k, v.toString()));
      } else {
        final uri = Uri.parse(trimmed);
        params = uri.queryParameters;
      }

      final type = params['type'] ?? 'track';
      final id = params['id'] ?? '';
      final title = params['title'] ?? 'Shared Item';
      final artist = params['artist'] ?? 'ArgonMusic';

      if (type == 'track' && id.isNotEmpty) {
        final t = Track(
          id: id,
          title: title,
          artistName: artist,
          albumName: params['album'] ?? '',
          durationMs: 0,
          coverUrl: params['cover'],
          sourceProviderId: 'youtube',
        );
        await widget.controller.playTrackItem(t);
        if (mounted) Navigator.of(context).pop();
        return;
      }

      setState(() => _status = 'Loaded $type: $title ($id)');
    } catch (e) {
      setState(() => _status = 'Invalid Argon QR link: $e');
    }
  }

  @override
  void dispose() {
    _inputController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = ArgonTheme.of(context);

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: GlassContainer(
          borderRadius: BorderRadius.circular(22),
          padding: const EdgeInsets.all(20),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Icon(Icons.qr_code_2_rounded, color: theme.accent, size: 24),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Argon QR Connect',
                        style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: theme.textPrimary),
                      ),
                    ),
                    IconButton(
                      icon: Icon(Icons.close_rounded, color: theme.textMuted),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(value: false, label: Text('Share QR')),
                    ButtonSegment(value: true, label: Text('Open Shared Link')),
                  ],
                  selected: {_receiveTab},
                  onSelectionChanged: (s) => setState(() => _receiveTab = s.first),
                ),
                const SizedBox(height: 16),
                if (!_receiveTab) ...[
                  ArgonQrCodeWidget(
                    data: _payloadUri,
                    size: 200,
                    foreground: Colors.black,
                    background: Colors.white,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    _displayTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15, color: theme.textPrimary),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Scan with another ArgonMusic device or copy the Argon QR link below.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12, color: theme.textSecondary),
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.copy_rounded, size: 16),
                    label: const Text('Copy Argon QR Link'),
                    onPressed: () async {
                      await Clipboard.setData(ClipboardData(text: _payloadUri));
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Copied Argon QR Connect link')),
                        );
                      }
                    },
                  ),
                ] else ...[
                  TextField(
                    controller: _inputController,
                    maxLines: 3,
                    style: TextStyle(color: theme.textPrimary, fontSize: 12.5),
                    decoration: const InputDecoration(
                      labelText: 'Paste scanned argonmusic:// link or QR text',
                      hintText: 'argonmusic://share?type=track&id=...',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      OutlinedButton.icon(
                        icon: const Icon(Icons.paste_rounded, size: 16),
                        label: const Text('Paste Clipboard'),
                        onPressed: () async {
                          final data = await Clipboard.getData(Clipboard.kTextPlain);
                          if (data?.text != null) {
                            _inputController.text = data!.text!;
                          }
                        },
                      ),
                      const Spacer(),
                      FilledButton.icon(
                        icon: const Icon(Icons.play_arrow_rounded, size: 18),
                        label: const Text('Open & Play'),
                        onPressed: () => _openSharedLink(_inputController.text),
                      ),
                    ],
                  ),
                  if (_status != null) ...[
                    const SizedBox(height: 10),
                    Text(_status!, style: TextStyle(color: theme.accent, fontSize: 12)),
                  ],
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
