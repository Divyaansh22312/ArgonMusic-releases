import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import '../../../core/settings/app_settings.dart';
import '../../../core/theme/argon_theme.dart';
import '../../../core/widgets/glass_container.dart';

/// Cover Studio: Design custom playlist covers with gradients, bold typography,
/// album-inspired palettes, and user photos — also powering Adaptive Theme Per Playlist.
class CoverStudioDialog extends StatefulWidget {
  final String playlistId;
  final String initialTitle;

  const CoverStudioDialog({
    super.key,
    required this.playlistId,
    required this.initialTitle,
  });

  static Future<bool> show(
    BuildContext context, {
    required String playlistId,
    required String initialTitle,
  }) async {
    final res = await showDialog<bool>(
      context: context,
      builder: (_) => CoverStudioDialog(
        playlistId: playlistId,
        initialTitle: initialTitle,
      ),
    );
    return res ?? false;
  }

  @override
  State<CoverStudioDialog> createState() => _CoverStudioDialogState();
}

class _CoverStudioDialogState extends State<CoverStudioDialog> {
  late final TextEditingController _titleCtrl;
  int _gradientIdx = 0;
  String _fontStyle = 'Bold';
  String? _photoPath;

  static const List<List<int>> _palettes = [
    [0xFF7C3AED, 0xFF06B6D4],
    [0xFFBE185D, 0xFFF59E0B],
    [0xFF0F766E, 0xFF3B82F6],
    [0xFF1A070E, 0xFFD4AF37],
    [0xFF111827, 0xFFA855F7],
    [0xFF991B1B, 0xFFEA580C],
  ];

  static const List<String> _fonts = ['Bold', 'Editorial', 'Minimal', 'Mono'];

  @override
  void initState() {
    super.initState();
    final existing = AppSettings().getCustomPlaylistCover(widget.playlistId);
    _titleCtrl = TextEditingController(
      text: existing?['customTitle']?.toString() ?? widget.initialTitle,
    );
    _gradientIdx = (existing?['paletteIdx'] as int? ?? 0).clamp(0, _palettes.length - 1);
    _fontStyle = existing?['fontStyle']?.toString() ?? 'Bold';
    _photoPath = existing?['imagePath']?.toString();
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickPhoto() async {
    try {
      final result = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['png', 'jpg', 'jpeg', 'webp', 'gif'],
      );
      if (result.isNotEmpty && result.first.path != null) {
        final srcPath = result.first.path!;
        String persistedPath = srcPath;
        try {
          final supportDir = await getApplicationSupportDirectory();
          final coversDir = Directory(p.join(supportDir.path, 'playlist_covers'));
          if (!await coversDir.exists()) {
            await coversDir.create(recursive: true);
          }
          final ext = p.extension(srcPath).toLowerCase();
          final safeId = widget.playlistId.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
          final dest = File(p.join(coversDir.path, '$safeId${ext.isEmpty ? '.png' : ext}'));
          await File(srcPath).copy(dest.path);
          persistedPath = dest.path;
        } catch (_) {}
        if (mounted) {
          setState(() => _photoPath = persistedPath);
        }
      }
    } catch (_) {}
  }

  void _saveCover() {
    final palette = _palettes[_gradientIdx];
    AppSettings().setCustomPlaylistCover(widget.playlistId, {
      'paletteIdx': _gradientIdx,
      'gradientA': palette[0],
      'gradientB': palette[1],
      'accentHex': palette[1],
      'bgHex': palette[0],
      'fontStyle': _fontStyle,
      'customTitle': _titleCtrl.text.trim(),
      'imagePath': _photoPath ?? '',
    });
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final theme = ArgonTheme.of(context);
    final pal = _palettes[_gradientIdx];

    TextStyle previewTextStyle() {
      switch (_fontStyle) {
        case 'Editorial':
          return const TextStyle(fontSize: 22, fontWeight: FontWeight.w500, fontStyle: FontStyle.italic, color: Colors.white, letterSpacing: 0.4);
        case 'Minimal':
          return const TextStyle(fontSize: 19, fontWeight: FontWeight.w300, color: Colors.white, letterSpacing: 2.0);
        case 'Mono':
          return const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, fontFamily: 'monospace', color: Colors.white);
        default:
          return const TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: Colors.white, letterSpacing: -0.5);
      }
    }

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: GlassContainer(
          borderRadius: BorderRadius.circular(22),
          padding: const EdgeInsets.all(20),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.brush_rounded, color: theme.accent, size: 22),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text('Cover Studio', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: theme.textPrimary)),
                    ),
                    IconButton(
                      icon: Icon(Icons.close_rounded, color: theme.textMuted),
                      onPressed: () => Navigator.of(context).pop(false),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                // Live 1:1 Cover Preview
                Center(
                  child: Container(
                    width: 180,
                    height: 180,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(18),
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [Color(pal[0]), Color(pal[1])],
                      ),
                      boxShadow: [
                        BoxShadow(color: Color(pal[1]).withValues(alpha: 0.35), blurRadius: 24),
                      ],
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(18),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          if (_photoPath != null && _photoPath!.isNotEmpty && File(_photoPath!).existsSync())
                            Image.file(File(_photoPath!), fit: BoxFit.cover),
                          Container(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [Colors.transparent, Colors.black.withValues(alpha: 0.68)],
                              ),
                            ),
                          ),
                          Align(
                            alignment: Alignment.bottomLeft,
                            child: Padding(
                              padding: const EdgeInsets.all(14),
                              child: Text(
                                _titleCtrl.text.trim().isNotEmpty ? _titleCtrl.text.trim() : widget.initialTitle,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: previewTextStyle(),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _titleCtrl,
                  onChanged: (_) => setState(() {}),
                  style: TextStyle(color: theme.textPrimary),
                  decoration: const InputDecoration(
                    labelText: 'Cover Typography Title',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 12),
                Text('Gradient & Adaptive Palette', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: theme.textSecondary)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: List.generate(_palettes.length, (i) {
                    final sel = i == _gradientIdx;
                    return InkWell(
                      onTap: () => setState(() => _gradientIdx = i),
                      child: Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: LinearGradient(colors: [Color(_palettes[i][0]), Color(_palettes[i][1])]),
                          border: Border.all(
                            color: sel ? Colors.white : Colors.transparent,
                            width: 2.5,
                          ),
                        ),
                      ),
                    );
                  }),
                ),
                const SizedBox(height: 12),
                Text('Typography Style', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: theme.textSecondary)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  children: _fonts.map((f) {
                    return ChoiceChip(
                      label: Text(f),
                      selected: _fontStyle == f,
                      onSelected: (_) => setState(() => _fontStyle = f),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    OutlinedButton.icon(
                      icon: const Icon(Icons.photo_library_outlined, size: 17),
                      label: Text(_photoPath == null || _photoPath!.isEmpty ? 'Choose Photo' : 'Change Photo'),
                      onPressed: _pickPhoto,
                    ),
                    if (_photoPath != null && _photoPath!.isNotEmpty) ...[
                      const SizedBox(width: 8),
                      IconButton(
                        tooltip: 'Remove Photo',
                        icon: const Icon(Icons.delete_outline_rounded, size: 18),
                        onPressed: () => setState(() => _photoPath = ''),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    TextButton(
                      onPressed: () {
                        AppSettings().setCustomPlaylistCover(widget.playlistId, null);
                        Navigator.of(context).pop(true);
                      },
                      child: const Text('Reset Default'),
                    ),
                    FilledButton.icon(
                      icon: const Icon(Icons.check_rounded, size: 18),
                      label: const Text('Apply Cover & Theme'),
                      onPressed: _saveCover,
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
