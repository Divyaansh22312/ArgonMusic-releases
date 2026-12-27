import 'package:flutter/material.dart';
import '../../../core/theme/argon_theme.dart';
import '../../../core/theme/argon_typography.dart';
import '../../../domain/playlists/playlist_cover_models.dart';
import '../../../domain/playlists/playlist_cover_service.dart';
import 'animated_playlist_cover.dart';

/// Interactive designer modal for customizing a playlist's animated cover art.
class PlaylistCoverCustomizerSheet extends StatefulWidget {
  final String playlistId;
  final String playlistTitle;
  final List<String> trackCoverUrls;

  const PlaylistCoverCustomizerSheet({
    super.key,
    required this.playlistId,
    required this.playlistTitle,
    this.trackCoverUrls = const [],
  });

  static Future<CustomPlaylistCoverConfig?> show(
    BuildContext context, {
    required String playlistId,
    required String playlistTitle,
    List<String> trackCoverUrls = const [],
  }) {
    return showModalBottomSheet<CustomPlaylistCoverConfig>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => PlaylistCoverCustomizerSheet(
        playlistId: playlistId,
        playlistTitle: playlistTitle,
        trackCoverUrls: trackCoverUrls,
      ),
    );
  }

  @override
  State<PlaylistCoverCustomizerSheet> createState() =>
      _PlaylistCoverCustomizerSheetState();
}

class _PlaylistCoverCustomizerSheetState
    extends State<PlaylistCoverCustomizerSheet> {
  late CustomPlaylistCoverConfig _draft;
  late TextEditingController _labelController;

  @override
  void initState() {
    super.initState();
    _draft = PlaylistCoverService.instance.resolveConfig(
      playlistId: widget.playlistId,
      title: widget.playlistTitle,
    );
    _labelController = TextEditingController(text: _draft.customLabel ?? '');
  }

  @override
  void dispose() {
    _labelController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = ArgonTheme.of(context);
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.88,
      ),
      decoration: BoxDecoration(
        color: theme.surfaceCard,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        border: Border.all(color: theme.borderLight, width: 1),
      ),
      padding: EdgeInsets.fromLTRB(24, 14, 24, 20 + bottomInset),
      child: SingleChildScrollView(
        physics: const BouncingScrollPhysics(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: theme.borderLight,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 16),

            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Customize Animated Cover',
                        style: TextStyle(
                          fontFamily: ArgonTypography.fontFamily,
                          fontSize: 19,
                          fontWeight: FontWeight.w800,
                          color: theme.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        widget.playlistTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12.5, color: theme.textSecondary),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: Icon(Icons.close_rounded, color: theme.textMuted),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
            const SizedBox(height: 18),

            // Live Animated Preview
            Center(
              child: SizedBox(
                width: 176,
                height: 176,
                child: AnimatedPlaylistCover(
                  playlistId: widget.playlistId,
                  title: widget.playlistTitle,
                  configOverride: _draft,
                  trackCoverUrls: widget.trackCoverUrls,
                  borderRadius: BorderRadius.circular(18),
                ),
              ),
            ),
            const SizedBox(height: 22),

            // 1. Motion Style
            Text(
              'MOTION STYLE',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.0,
                color: theme.textMuted,
              ),
            ),
            const SizedBox(height: 10),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: AnimatedCoverStyle.values.map((style) {
                  final isSel = _draft.style == style;
                  return Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: InkWell(
                      onTap: () => setState(() => _draft = _draft.copyWith(style: style)),
                      borderRadius: BorderRadius.circular(14),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 160),
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                        decoration: BoxDecoration(
                          color: isSel ? theme.accent.withValues(alpha: 0.16) : theme.surfaceElevated,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: isSel ? theme.accent : theme.borderSubtle,
                            width: isSel ? 1.4 : 1.0,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(style.icon, size: 16, color: isSel ? theme.accent : theme.textSecondary),
                            const SizedBox(width: 6),
                            Text(
                              style.displayName,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: isSel ? FontWeight.w700 : FontWeight.w500,
                                color: isSel ? theme.accent : theme.textPrimary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
            const SizedBox(height: 18),

            // 2. Color Palette
            Text(
              'PALETTE',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.0,
                color: theme.textMuted,
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: PlaylistCoverPalette.presets.map((p) {
                final isSel = _draft.paletteId == p.id;
                final previewColor1 = p.colors.isNotEmpty ? Color(p.colors[0]) : theme.accent;
                final previewColor2 = p.colors.length > 1 ? Color(p.colors[1]) : theme.surfaceElevated;
                return InkWell(
                  onTap: () => setState(() {
                    _draft = _draft.copyWith(
                      paletteId: p.id,
                      customColors: p.colors,
                    );
                  }),
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                    decoration: BoxDecoration(
                      color: isSel ? theme.accent.withValues(alpha: 0.14) : theme.surfaceElevated,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: isSel ? theme.accent : theme.borderSubtle,
                        width: isSel ? 1.4 : 1.0,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 18,
                          height: 18,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: LinearGradient(colors: [previewColor1, previewColor2]),
                            border: Border.all(color: Colors.white30, width: 0.8),
                          ),
                        ),
                        const SizedBox(width: 7),
                        Text(
                          p.name,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: isSel ? FontWeight.w700 : FontWeight.w500,
                            color: isSel ? theme.accent : theme.textPrimary,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 18),

            // 3. Emblem Icon
            Text(
              'EMBLEM',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.0,
                color: theme.textMuted,
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: PlaylistCoverIcons.options.map((ic) {
                final isSel = _draft.iconCode == ic.codePoint;
                return InkWell(
                  onTap: () => setState(() => _draft = _draft.copyWith(iconCode: ic.codePoint)),
                  borderRadius: BorderRadius.circular(10),
                  child: Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: isSel ? theme.accent.withValues(alpha: 0.18) : theme.surfaceElevated,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: isSel ? theme.accent : theme.borderSubtle,
                        width: isSel ? 1.4 : 1.0,
                      ),
                    ),
                    child: Icon(ic, size: 20, color: isSel ? theme.accent : theme.textSecondary),
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 18),

            // 4. Editorial Badge Label + Motion Toggle
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _labelController,
                    maxLength: 16,
                    style: TextStyle(color: theme.textPrimary, fontSize: 13.5),
                    decoration: InputDecoration(
                      labelText: 'Editorial Tag (optional)',
                      labelStyle: TextStyle(color: theme.textMuted, fontSize: 12),
                      hintText: 'e.g. REPLAY, STUDIO, 2026',
                      hintStyle: TextStyle(color: theme.textMuted, fontSize: 12),
                      counterText: '',
                      filled: true,
                      fillColor: theme.surfaceElevated,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide(color: theme.borderSubtle),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide(color: theme.borderSubtle),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide(color: theme.accent),
                      ),
                    ),
                    onChanged: (val) {
                      setState(() {
                        final trimmed = val.trim();
                        _draft = _draft.copyWith(
                          customLabel: trimmed,
                          clearLabel: trimmed.isEmpty,
                        );
                      });
                    },
                  ),
                ),
                const SizedBox(width: 14),
                Column(
                  children: [
                    Text('Animate', style: TextStyle(fontSize: 11, color: theme.textSecondary)),
                    Switch(
                      value: _draft.animate,
                      activeThumbColor: theme.playButtonForeground,
                      activeTrackColor: theme.accent,
                      onChanged: (val) => setState(() => _draft = _draft.copyWith(animate: val)),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 22),

            // Save / Cancel Actions
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text('Cancel', style: TextStyle(color: theme.textSecondary)),
                ),
                const SizedBox(width: 10),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: theme.accent,
                    foregroundColor: theme.playButtonForeground,
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  icon: const Icon(Icons.check_rounded, size: 18),
                  label: const Text('Save Cover', style: TextStyle(fontWeight: FontWeight.w700)),
                  onPressed: () async {
                    final nav = Navigator.of(context);
                    await PlaylistCoverService.instance.saveConfig(_draft);
                    nav.pop(_draft);
                  },
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
