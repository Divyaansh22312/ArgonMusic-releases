import 'package:flutter/material.dart';
import '../../../core/l10n/app_localizations.dart';
import '../../../core/settings/app_settings.dart';
import '../../../core/theme/argon_theme.dart';
import '../../../domain/lyrics/lyrics_translation_service.dart';

/// Resolves the user's chosen Lyrics Font Family to a real cross-platform font stack.
String? resolveLyricsFontFamily(String settingName) {
  switch (settingName) {
    case 'Serif':
      return 'Georgia';
    case 'Mono':
      return 'Consolas';
    case 'Editorial':
      return 'Times New Roman';
    case 'Cursive':
      return 'Segoe Script';
    case 'Rounded':
      return 'Segoe UI';
    case 'System':
    default:
      return null;
  }
}

/// Interactive Lyrics Style Studio: Effects, Fonts, Custom Colors, 3D Perspective, & Live Translation.
class LyricsStyleStudioSheet extends StatefulWidget {
  const LyricsStyleStudioSheet({super.key});

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const LyricsStyleStudioSheet(),
    );
  }

  @override
  State<LyricsStyleStudioSheet> createState() => _LyricsStyleStudioSheetState();
}

class _LyricsStyleStudioSheetState extends State<LyricsStyleStudioSheet> {
  static const List<String> _effects = [
    'Glow',
    'Neon Pulse',
    'Karaoke Sweep',
    'Elastic Pop',
    'Cinematic Fade',
    'Wave',
    'Typewriter',
  ];

  static const List<String> _fonts = [
    'System',
    'Serif',
    'Editorial',
    'Rounded',
    'Mono',
    'Cursive',
  ];

  static const List<Color?> _colorSwatches = [
    null, // Theme / Dynamic default
    Color(0xFFFFFFFF),
    Color(0xFFE6C16E),
    Color(0xFF60A5FA),
    Color(0xFFA855F7),
    Color(0xFFFF4D6D),
    Color(0xFF34D399),
    Color(0xFFFF9F1C),
    Color(0xFF22D3EE),
  ];

  @override
  Widget build(BuildContext context) {
    final theme = ArgonTheme.of(context);
    final s = AppSettings();

    return Container(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.84),
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
      decoration: BoxDecoration(
        color: theme.surfaceElevated,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
        border: Border.all(color: theme.borderLight.withValues(alpha: 0.45)),
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 38,
                height: 4,
                margin: const EdgeInsets.only(bottom: 14),
                decoration: BoxDecoration(
                  color: theme.textMuted.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
            Row(
              children: [
                Icon(Icons.auto_awesome_rounded, color: theme.accent, size: 22),
                const SizedBox(width: 10),
                Text(
                  'Lyrics Style Studio',
                  style: TextStyle(
                    color: theme.textPrimary,
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Material(
              type: MaterialType.transparency,
              child: SwitchListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                secondary: Icon(Icons.view_in_ar_rounded, color: theme.accent),
                title: Text('3D Perspective Lyrics', style: TextStyle(color: theme.textPrimary, fontWeight: FontWeight.w600)),
                subtitle: Text('Floating depth ribbon with touch & hover parallax', style: TextStyle(color: theme.textMuted, fontSize: 12)),
                value: s.lyrics3dMode,
                activeThumbColor: theme.accent,
                onChanged: (v) {
                  s.setLyrics3dMode(v);
                  setState(() {});
                },
              ),
            ),
            const SizedBox(height: 10),
            Text('Lyric Effect', style: TextStyle(color: theme.textPrimary, fontWeight: FontWeight.w700, fontSize: 13.5)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: _effects.map((eff) {
                final sel = s.lyricsEffect == eff;
                return ChoiceChip(
                  label: Text(eff),
                  selected: sel,
                  selectedColor: theme.accent,
                  labelStyle: TextStyle(
                    color: sel ? theme.onAccent : theme.textPrimary,
                    fontWeight: FontWeight.w600,
                    fontSize: 12.5,
                  ),
                  onSelected: (_) {
                    s.setLyricsEffect(eff);
                    setState(() {});
                  },
                );
              }).toList(),
            ),
            const SizedBox(height: 16),
            Text('Font Family', style: TextStyle(color: theme.textPrimary, fontWeight: FontWeight.w700, fontSize: 13.5)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: _fonts.map((font) {
                final sel = s.lyricsFontFamily == font;
                return ChoiceChip(
                  label: Text(
                    font,
                    style: TextStyle(
                      fontFamily: resolveLyricsFontFamily(font),
                      color: sel ? theme.onAccent : theme.textPrimary,
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                    ),
                  ),
                  selected: sel,
                  selectedColor: theme.accent,
                  onSelected: (_) {
                    s.setLyricsFontFamily(font);
                    setState(() {});
                  },
                );
              }).toList(),
            ),
            const SizedBox(height: 16),
            Text('Active Line Color', style: TextStyle(color: theme.textPrimary, fontWeight: FontWeight.w700, fontSize: 13.5)),
            const SizedBox(height: 8),
            _buildColorRow(
              selectedArgb: s.lyricsCustomColor,
              theme: theme,
              onPick: (c) {
                s.setLyricsCustomColor(c);
                setState(() {});
              },
            ),
            const SizedBox(height: 14),
            Text('Glow / Highlight Accent', style: TextStyle(color: theme.textPrimary, fontWeight: FontWeight.w700, fontSize: 13.5)),
            const SizedBox(height: 8),
            _buildColorRow(
              selectedArgb: s.lyricsHighlightColor,
              theme: theme,
              onPick: (c) {
                s.setLyricsHighlightColor(c);
                setState(() {});
              },
            ),
            const SizedBox(height: 16),
            Divider(color: theme.borderSubtle),
            const SizedBox(height: 10),
            Row(
              children: [
                Icon(Icons.translate_rounded, color: theme.accent, size: 19),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    AppL10n.t('lyrics_language'),
                    style: TextStyle(color: theme.textPrimary, fontWeight: FontWeight.w700, fontSize: 13.5),
                  ),
                ),
                Switch(
                  value: s.showLyricsTranslation,
                  activeThumbColor: theme.accent,
                  onChanged: (v) {
                    s.setShowLyricsTranslation(v);
                    setState(() {});
                  },
                ),
              ],
            ),
            const SizedBox(height: 6),
            DropdownButtonFormField<String>(
              initialValue: AppL10n.supportedLanguages.any((e) => e.name == s.translationLanguage)
                  ? s.translationLanguage
                  : 'English',
              dropdownColor: theme.surfaceElevated,
              decoration: InputDecoration(
                filled: true,
                fillColor: theme.surfaceCard,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(color: theme.borderLight),
                ),
                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              ),
              items: AppL10n.supportedLanguages
                  .map((e) => DropdownMenuItem<String>(
                        value: e.name,
                        child: Text(
                          '${e.name} (${e.nativeName})',
                          style: TextStyle(color: theme.textPrimary, fontSize: 13.5),
                        ),
                      ))
                  .toList(),
              onChanged: (val) {
                if (val == null) return;
                LyricsTranslationService.instance.clearCache();
                s.setShowLyricsTranslation(true);
                s.setTranslationLanguage(val);
                setState(() {});
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildColorRow({
    required int? selectedArgb,
    required ArgonThemeData theme,
    required ValueChanged<int?> onPick,
  }) {
    return Wrap(
      spacing: 10,
      runSpacing: 10,
      children: _colorSwatches.map((col) {
        final isSel = col == null ? selectedArgb == null : selectedArgb == col.toARGB32();
        return GestureDetector(
          onTap: () => onPick(col?.toARGB32()),
          child: Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              color: col ?? theme.accent,
              shape: BoxShape.circle,
              border: Border.all(
                color: isSel ? Colors.white : theme.borderLight,
                width: isSel ? 2.6 : 1.0,
              ),
            ),
            child: col == null
                ? Icon(Icons.auto_awesome_rounded, size: 15, color: theme.onAccent)
                : (isSel ? const Icon(Icons.check_rounded, size: 16, color: Colors.black) : null),
          ),
        );
      }).toList(),
    );
  }
}
