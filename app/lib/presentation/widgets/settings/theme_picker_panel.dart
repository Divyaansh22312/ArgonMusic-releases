import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../core/settings/app_settings.dart';
import '../../../core/theme/argon_custom_theme.dart';
import '../../../core/theme/argon_theme.dart';
import '../../../core/theme/argon_theme_catalog.dart';

class ThemePickerPanel extends StatefulWidget {
  final AppSettings settings;

  const ThemePickerPanel({super.key, required this.settings});

  @override
  State<ThemePickerPanel> createState() => _ThemePickerPanelState();
}

class _ThemePickerPanelState extends State<ThemePickerPanel> {
  String _selectedGroup = 'All'; // All, Dark, Light, Seasonal, Artistic, Favorites, Custom

  bool _isPresetActive(ArgonThemePresetInfo preset, ArgonThemeData activeTheme) {
    if (widget.settings.activeCustomThemeId != null) return false;
    return activeTheme.themeId == preset.id;
  }

  List<ArgonThemePresetInfo> _filteredPresets() {
    return ArgonThemeCatalog.presets.where((p) {
      switch (_selectedGroup) {
        case 'Dark':
          return p.category == ArgonThemeCategory.dark;
        case 'Light':
          return p.category == ArgonThemeCategory.light;
        case 'Seasonal':
          return p.category == ArgonThemeCategory.seasonal;
        case 'Artistic':
          return p.category == ArgonThemeCategory.artistic;
        case 'Favorites':
          return widget.settings.isFavoriteTheme(p.id);
        case 'Custom':
          return false;
        case 'All':
        default:
          return true;
      }
    }).toList();
  }

  Widget _buildPresetShowcase({
    required BuildContext context,
    required List<ArgonThemePresetInfo> presets,
    required ArgonThemeData theme,
    required bool isMobileFormFactor,
  }) {
    Widget buildCard(ArgonThemePresetInfo preset) {
      final selected = _isPresetActive(preset, theme);
      final isFav = widget.settings.isFavoriteTheme(preset.id);
      return _DeviceMockupThemeCard(
        key: Key('theme_card_${preset.id}'),
        preset: preset,
        isSelected: selected,
        isFavorite: isFav,
        isMobilePreview: isMobileFormFactor,
        activeTheme: theme,
        onTap: () => preset.apply(widget.settings),
        onToggleFavorite: () => widget.settings.toggleFavoriteTheme(preset.id),
      );
    }

    if (isMobileFormFactor) {
      return SizedBox(
        height: 196,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          itemCount: presets.length,
          separatorBuilder: (_, __) => const SizedBox(width: 12),
          itemBuilder: (_, idx) => buildCard(presets[idx]),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Wrap(
        spacing: 14,
        runSpacing: 14,
        children: presets.map(buildCard).toList(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = ArgonTheme.of(context);
    final customDefs = ArgonThemeCatalog.loadCustomThemes(widget.settings);
    final filtered = _filteredPresets();
    final showSnowControls = theme.resolvedPattern == ArgonThemePattern.snow ||
        widget.settings.selectedDarkTheme == 'Argon Festive' ||
        _selectedGroup == 'Seasonal';
    final screenW = MediaQuery.sizeOf(context).width;
    final isMobileFormFactor =
        (!Platform.isWindows && !Platform.isMacOS && !Platform.isLinux) || screenW < 680;

    const groups = ['All', 'Dark', 'Light', 'Artistic', 'Seasonal', 'Favorites', 'Custom'];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Style Showcase Header (sparkle icon + title + subtitle, matching reference design)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: theme.accentGradient,
                  boxShadow: [
                    BoxShadow(
                      color: theme.accent.withValues(alpha: 0.32),
                      blurRadius: 12,
                      offset: const Offset(0, 3),
                    ),
                  ],
                ),
                child: Icon(
                  Icons.auto_awesome_rounded,
                  size: 20,
                  color: theme.playButtonForeground,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Style & Themes',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: theme.textPrimary,
                        fontSize: 16,
                        letterSpacing: -0.2,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'How colour, surfaces and accents shape ArgonMusic',
                      style: TextStyle(
                        color: theme.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),

        // Auto by Time of Day Toggle
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Auto by time of day',
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        color: theme.textPrimary,
                        fontSize: 13.5,
                      ),
                    ),
                    Text(
                      'Uses your paired Light theme during daylight (07:00–19:00) and Dark theme at night',
                      style: TextStyle(color: theme.textSecondary, fontSize: 11.5),
                    ),
                  ],
                ),
              ),
              Switch(
                key: const Key('theme_auto_time_switch'),
                value: widget.settings.autoThemeByTimeOfDay,
                activeThumbColor: theme.accent,
                activeTrackColor: theme.accent.withValues(alpha: 0.45),
                onChanged: (val) => widget.settings.setAutoThemeByTimeOfDay(val),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),

        // Category Group Tabs
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: groups.map((group) {
                final selected = _selectedGroup == group;
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    key: Key('theme_group_$group'),
                    label: Text(group),
                    selected: selected,
                    selectedColor: theme.navSelectedBackground,
                    backgroundColor: theme.surfaceElevated.withValues(alpha: 0.5),
                    labelStyle: TextStyle(
                      color: selected ? theme.navSelectedText : theme.textSecondary,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                      fontSize: 12,
                    ),
                    side: BorderSide(
                      color: selected ? theme.navSelectedBorder : theme.borderSubtle,
                    ),
                    onSelected: (_) => setState(() => _selectedGroup = group),
                  ),
                );
              }).toList(),
            ),
          ),
        ),
        const SizedBox(height: 14),

        // Sorted Device-Mockup Theme Showcase
        if (_selectedGroup == 'All') ...[
          for (final cat in const [
            ArgonThemeCategory.dark,
            ArgonThemeCategory.light,
            ArgonThemeCategory.artistic,
            ArgonThemeCategory.seasonal,
          ]) ...[
            Builder(builder: (context) {
              final catPresets = ArgonThemeCatalog.presets
                  .where((p) => p.category == cat)
                  .toList();
              if (catPresets.isEmpty) return const SizedBox.shrink();
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                    child: Row(
                      children: [
                        Text(
                          cat.label.toUpperCase(),
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.0,
                            color: theme.textMuted,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                          decoration: BoxDecoration(
                            color: theme.surfaceElevated,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            '${catPresets.length}',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: theme.textSecondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  _buildPresetShowcase(
                    context: context,
                    presets: catPresets,
                    theme: theme,
                    isMobileFormFactor: isMobileFormFactor,
                  ),
                  const SizedBox(height: 14),
                ],
              );
            }),
          ],
        ] else if (filtered.isNotEmpty)
          _buildPresetShowcase(
            context: context,
            presets: filtered,
            theme: theme,
            isMobileFormFactor: isMobileFormFactor,
          )
        else if (_selectedGroup == 'Favorites')
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Text(
              'No favorite themes yet. Tap the star icon on any theme preview to pin it here.',
              style: TextStyle(color: theme.textSecondary, fontSize: 12),
            ),
          ),

        // Christmas Snowfall Controls
        if (showSnowControls) ...[
          const SizedBox(height: 16),
          Container(
            margin: const EdgeInsets.symmetric(horizontal: 16),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: theme.surfaceElevated.withValues(alpha: 0.65),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: theme.borderLight),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Christmas Snowfall Settings',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: theme.accent,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  'Snow Intensity',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: theme.textPrimary),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: ['Off', 'Light', 'Medium', 'Heavy'].map((level) {
                    final active = widget.settings.snowIntensity == level;
                    return ChoiceChip(
                      key: Key('snow_intensity_$level'),
                      label: Text(level),
                      selected: active,
                      selectedColor: theme.navSelectedBackground,
                      labelStyle: TextStyle(
                        color: active ? theme.navSelectedText : theme.textSecondary,
                        fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                        fontSize: 12,
                      ),
                      side: BorderSide(
                        color: active ? theme.navSelectedBorder : theme.borderSubtle,
                      ),
                      onSelected: (_) => widget.settings.setSnowIntensity(level),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Snow only on the player screen',
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              color: theme.textPrimary,
                              fontSize: 12.5,
                            ),
                          ),
                          Text(
                            'Shows winter snowfall on Fullscreen Now Playing & Lyrics only',
                            style: TextStyle(color: theme.textSecondary, fontSize: 11),
                          ),
                        ],
                      ),
                    ),
                    Switch(
                      key: const Key('snow_player_only_switch'),
                      value: widget.settings.snowOnlyOnPlayerScreen,
                      activeThumbColor: theme.accent,
                      onChanged: (v) => widget.settings.setSnowOnlyOnPlayerScreen(v),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],

        // Custom Themes Section + Editor / JSON Import-Export
        const SizedBox(height: 16),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final titleWidget = Text(
                'Custom Themes (${customDefs.length})',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: theme.textPrimary,
                ),
              );
              final importBtn = OutlinedButton.icon(
                key: const Key('custom_theme_import_btn'),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  visualDensity: VisualDensity.compact,
                ),
                icon: const Icon(Icons.file_upload_outlined, size: 15),
                label: const Text('Import JSON', style: TextStyle(fontSize: 11.5)),
                onPressed: () => _showImportJsonDialog(context),
              );
              final createBtn = ElevatedButton.icon(
                key: const Key('custom_theme_create_btn'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: theme.accent,
                  foregroundColor: theme.playButtonForeground,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  visualDensity: VisualDensity.compact,
                ),
                icon: const Icon(Icons.palette_outlined, size: 15),
                label: const Text('New Custom Theme', style: TextStyle(fontSize: 11.5)),
                onPressed: () => _openCustomThemeEditor(context, baseTheme: theme),
              );

              if (constraints.maxWidth < 460) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    titleWidget,
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [importBtn, createBtn],
                    ),
                  ],
                );
              }

              return Row(
                children: [
                  Expanded(child: titleWidget),
                  importBtn,
                  const SizedBox(width: 8),
                  createBtn,
                ],
              );
            },
          ),
        ),
        if (customDefs.isNotEmpty) ...[
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Wrap(
              spacing: 10,
              runSpacing: 10,
              children: customDefs.map((def) {
                final isSelected = widget.settings.activeCustomThemeId == def.id;
                return Container(
                  width: 215,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: def.background,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: isSelected ? def.accent : def.accent.withValues(alpha: 0.35),
                      width: isSelected ? 2 : 1,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 14,
                            height: 14,
                            decoration: BoxDecoration(color: def.accent, shape: BoxShape.circle),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              def.name,
                              style: TextStyle(
                                color: def.textPrimary,
                                fontWeight: FontWeight.bold,
                                fontSize: 12.5,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          TextButton(
                            onPressed: () => widget.settings.setActiveCustomThemeId(def.id),
                            style: TextButton.styleFrom(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                              minimumSize: const Size(0, 28),
                            ),
                            child: Text(
                              isSelected ? 'Active' : 'Apply',
                              style: TextStyle(color: def.accent, fontSize: 11.5, fontWeight: FontWeight.bold),
                            ),
                          ),
                          IconButton(
                            tooltip: 'Edit',
                            icon: Icon(Icons.edit_outlined, size: 15, color: def.textSecondary),
                            onPressed: () => _openCustomThemeEditor(context, editing: def),
                            constraints: const BoxConstraints(),
                            padding: const EdgeInsets.all(4),
                          ),
                          IconButton(
                            tooltip: 'Export JSON',
                            icon: Icon(Icons.copy_all_rounded, size: 15, color: def.textSecondary),
                            onPressed: () {
                              Clipboard.setData(ClipboardData(text: def.toJsonString()));
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text('Copied "${def.name}" JSON to clipboard.')),
                              );
                            },
                            constraints: const BoxConstraints(),
                            padding: const EdgeInsets.all(4),
                          ),
                          IconButton(
                            tooltip: 'Delete',
                            icon: Icon(Icons.delete_outline_rounded, size: 15, color: def.textMuted),
                            onPressed: () => ArgonThemeCatalog.deleteCustomTheme(widget.settings, def.id),
                            constraints: const BoxConstraints(),
                            padding: const EdgeInsets.all(4),
                          ),
                        ],
                      ),
                    ],
                  ),
                );
              }).toList(),
            ),
          ),
        ],
      ],
    );
  }

  Future<void> _showImportJsonDialog(BuildContext context) async {
    final textCtrl = TextEditingController();
    String? errorMsg;

    await showDialog<void>(
      context: context,
      builder: (ctx) {
        final theme = ArgonTheme.of(ctx);
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return AlertDialog(
              backgroundColor: theme.surfaceCard,
              title: Text('Import Custom Theme JSON', style: TextStyle(color: theme.textPrimary)),
              content: SizedBox(
                width: 440,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextField(
                      key: const Key('custom_theme_import_input'),
                      controller: textCtrl,
                      maxLines: 8,
                      style: TextStyle(color: theme.textPrimary, fontSize: 12, fontFamily: 'Consolas'),
                      decoration: InputDecoration(
                        hintText: 'Paste ArgonMusic theme JSON here...',
                        hintStyle: TextStyle(color: theme.textMuted),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                    ),
                    if (errorMsg != null) ...[
                      const SizedBox(height: 8),
                      Text(errorMsg!, style: const TextStyle(color: Colors.redAccent, fontSize: 12)),
                    ],
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  key: const Key('custom_theme_import_confirm'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: theme.accent,
                    foregroundColor: theme.playButtonForeground,
                  ),
                  onPressed: () {
                    try {
                      final def = ArgonCustomThemeDefinition.fromJsonString(textCtrl.text);
                      ArgonThemeCatalog.saveCustomTheme(widget.settings, def);
                      widget.settings.setActiveCustomThemeId(def.id);
                      Navigator.of(ctx).pop();
                    } catch (e) {
                      setDialogState(() => errorMsg = e.toString());
                    }
                  },
                  child: const Text('Import & Apply'),
                ),
              ],
            );
          },
        );
      },
    );
    textCtrl.dispose();
  }

  Future<void> _openCustomThemeEditor(
    BuildContext context, {
    ArgonThemeData? baseTheme,
    ArgonCustomThemeDefinition? editing,
  }) async {
    var draft = editing ??
        ArgonCustomThemeDefinition.fromExistingTheme(
          theme: baseTheme ?? ArgonThemeData.auroraDark(),
          name: 'My Custom Theme',
          pattern: ArgonThemePattern.aurora,
        );
    final nameCtrl = TextEditingController(text: draft.name);

    await showDialog<void>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            final previewTheme = draft.toArgonThemeData();
            final report = ArgonThemeContrastChecker.evaluate(previewTheme);
            final theme = ArgonTheme.of(ctx);

            Widget colorRow(String label, Color color, ValueChanged<Color> onPicked) {
              const swatches = [
                Color(0xFF060A14),
                Color(0xFF101A30),
                Color(0xFFFAF7F0),
                Color(0xFF2EE6C5),
                Color(0xFF8B5CFF),
                Color(0xFFF97316),
                Color(0xFFE11D48),
                Color(0xFFD4A24E),
                Color(0xFFFFFFFF),
                Color(0xFF14181F),
              ];
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    SizedBox(
                      width: 120,
                      child: Text(label, style: TextStyle(color: theme.textSecondary, fontSize: 12)),
                    ),
                    Expanded(
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: swatches.map((sw) {
                          final active = sw.toARGB32() == color.toARGB32();
                          return GestureDetector(
                            onTap: () => onPicked(sw),
                            child: Container(
                              width: 20,
                              height: 20,
                              decoration: BoxDecoration(
                                color: sw,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: active ? theme.accent : theme.borderLight,
                                  width: active ? 2.2 : 1,
                                ),
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                  ],
                ),
              );
            }

            return AlertDialog(
              backgroundColor: theme.surfaceCard,
              title: Text('Custom Theme Editor', style: TextStyle(color: theme.textPrimary)),
              content: SizedBox(
                width: 480,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      TextField(
                        key: const Key('custom_theme_name_field'),
                        controller: nameCtrl,
                        style: TextStyle(color: theme.textPrimary),
                        onChanged: (v) => draft = draft.copyWith(name: v),
                        decoration: InputDecoration(
                          labelText: 'Theme Name',
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Text('Light Mode', style: TextStyle(color: theme.textPrimary, fontSize: 12.5)),
                          Switch(
                            value: draft.isLight,
                            onChanged: (v) => setDialogState(() => draft = draft.copyWith(isLight: v)),
                          ),
                          const Spacer(),
                          DropdownButton<ArgonThemePattern>(
                            value: draft.pattern,
                            dropdownColor: theme.surfaceElevated,
                            items: ArgonThemePattern.values
                                .map((p) => DropdownMenuItem(value: p, child: Text('Pattern: ${p.name}')))
                                .toList(),
                            onChanged: (p) {
                              if (p != null) {
                                setDialogState(() => draft = draft.copyWith(pattern: p));
                              }
                            },
                          ),
                        ],
                      ),
                      const Divider(),
                      colorRow('Background', draft.background,
                          (c) => setDialogState(() => draft = draft.copyWith(background: c, backgroundSecondary: c))),
                      colorRow('Card Surface', draft.surfaceCard,
                          (c) => setDialogState(() => draft = draft.copyWith(surfaceCard: c, surfaceElevated: c))),
                      colorRow('Primary Text', draft.textPrimary,
                          (c) => setDialogState(() => draft = draft.copyWith(textPrimary: c))),
                      colorRow('Accent', draft.accent,
                          (c) => setDialogState(() => draft = draft.copyWith(accent: c))),
                      colorRow('Secondary Accent', draft.secondaryAccent,
                          (c) => setDialogState(() => draft = draft.copyWith(secondaryAccent: c))),
                      const SizedBox(height: 10),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: previewTheme.background,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: previewTheme.accent.withValues(alpha: 0.5)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Live Preview (WCAG AA Auto-Verified: ${report.passesWcagAa ? "PASS" : "Adjusted"})',
                              style: TextStyle(color: previewTheme.textPrimary, fontWeight: FontWeight.bold, fontSize: 12),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Primary contrast ${report.primaryOnBackground.toStringAsFixed(1)}:1 • Secondary ${report.secondaryOnBackground.toStringAsFixed(1)}:1',
                              style: TextStyle(color: previewTheme.textSecondary, fontSize: 11),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: draft.toJsonString()));
                    ScaffoldMessenger.of(ctx).showSnackBar(
                      const SnackBar(content: Text('Theme JSON copied to clipboard.')),
                    );
                  },
                  child: const Text('Export JSON'),
                ),
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  key: const Key('custom_theme_save_apply_btn'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: theme.accent,
                    foregroundColor: theme.playButtonForeground,
                  ),
                  onPressed: () {
                    final finalName = nameCtrl.text.trim().isEmpty ? 'Custom Theme' : nameCtrl.text.trim();
                    final saved = draft.copyWith(name: finalName);
                    ArgonThemeCatalog.saveCustomTheme(widget.settings, saved);
                    widget.settings.setActiveCustomThemeId(saved.id);
                    Navigator.of(ctx).pop();
                  },
                  child: const Text('Save & Apply'),
                ),
              ],
            );
          },
        );
      },
    );
    nameCtrl.dispose();
  }
}

class _DeviceMockupThemeCard extends StatelessWidget {
  final ArgonThemePresetInfo preset;
  final bool isSelected;
  final bool isFavorite;
  final bool isMobilePreview;
  final ArgonThemeData activeTheme;
  final VoidCallback onTap;
  final VoidCallback onToggleFavorite;

  const _DeviceMockupThemeCard({
    super.key,
    required this.preset,
    required this.isSelected,
    required this.isFavorite,
    required this.isMobilePreview,
    required this.activeTheme,
    required this.onTap,
    required this.onToggleFavorite,
  });

  @override
  Widget build(BuildContext context) {
    final frameW = isMobilePreview ? 104.0 : 196.0;
    final frameH = isMobilePreview ? 162.0 : 122.0;
    final frameRadius = isMobilePreview ? 20.0 : 14.0;

    return RepaintBoundary(
      child: GestureDetector(
        onTap: onTap,
        child: SizedBox(
          width: frameW,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                width: frameW,
                height: frameH,
                decoration: BoxDecoration(
                  color: preset.previewBackground,
                  borderRadius: BorderRadius.circular(frameRadius),
                  border: Border.all(
                    color: isSelected
                        ? preset.previewAccent
                        : (activeTheme.isLight
                            ? Colors.black.withValues(alpha: 0.16)
                            : Colors.white.withValues(alpha: 0.14)),
                    width: isSelected ? 2.4 : 1.1,
                  ),
                  boxShadow: isSelected
                      ? [
                          BoxShadow(
                            color: preset.previewAccent.withValues(alpha: 0.34),
                            blurRadius: 14,
                            offset: const Offset(0, 4),
                          ),
                        ]
                      : [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: activeTheme.isLight ? 0.08 : 0.28),
                            blurRadius: 8,
                            offset: const Offset(0, 3),
                          ),
                        ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(frameRadius - 1.5),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      // Top ambient colour wash inside mockup
                      Positioned.fill(
                        child: CustomPaint(
                          painter: _ThemeMiniPreviewPainter(preset: preset),
                        ),
                      ),
                      if (isMobilePreview)
                        _buildMobileMockupBody()
                      else
                        _buildDesktopMockupBody(),
                      // Subtle favorite star top-right
                      Positioned(
                        top: 5,
                        right: 5,
                        child: GestureDetector(
                          onTap: onToggleFavorite,
                          behavior: HitTestBehavior.opaque,
                          child: Container(
                            padding: const EdgeInsets.all(3),
                            decoration: BoxDecoration(
                              color: preset.previewBackground.withValues(alpha: 0.55),
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              isFavorite ? Icons.star_rounded : Icons.star_border_rounded,
                              size: 12,
                              color: isFavorite
                                  ? preset.previewAccent
                                  : preset.previewText.withValues(alpha: 0.55),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 7),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(
                      preset.displayName,
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: isMobilePreview ? 12 : 12.5,
                        fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                        color: isSelected ? preset.previewAccent : activeTheme.textPrimary,
                      ),
                    ),
                  ),
                  if (isSelected) ...[
                    const SizedBox(width: 4),
                    Icon(Icons.check_circle_rounded, size: 13, color: preset.previewAccent),
                  ],
                ],
              ),
              if (!isMobilePreview) ...[
                const SizedBox(height: 1),
                Text(
                  preset.subtitle,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10,
                    color: activeTheme.textSecondary,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  /// Mini phone UI mockup matching reference screenshot (header bars, filter pills, 2x2 grid, mini player & nav pill)
  Widget _buildMobileMockupBody() {
    final cardCol = preset.previewCard.withValues(alpha: 0.90);
    final pillDim = preset.previewCard.withValues(alpha: 0.78);
    return Padding(
      padding: const EdgeInsets.fromLTRB(9, 12, 9, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Accent eyebrow line
          Container(
            width: 34,
            height: 4.5,
            decoration: BoxDecoration(
              color: preset.previewAccent.withValues(alpha: 0.92),
              borderRadius: BorderRadius.circular(3),
            ),
          ),
          const SizedBox(height: 5),
          // Bold headline bar
          Container(
            width: 56,
            height: 6.5,
            decoration: BoxDecoration(
              color: preset.previewText.withValues(alpha: 0.92),
              borderRadius: BorderRadius.circular(4),
            ),
          ),
          const SizedBox(height: 9),
          // 3 Filter pills (first highlighted with theme accent gradient)
          Row(
            children: [
              Container(
                width: 20,
                height: 8,
                decoration: BoxDecoration(
                  gradient: preset.previewGradient,
                  borderRadius: BorderRadius.circular(6),
                ),
              ),
              const SizedBox(width: 4),
              Container(
                width: 18,
                height: 8,
                decoration: BoxDecoration(
                  color: pillDim,
                  borderRadius: BorderRadius.circular(6),
                ),
              ),
              const SizedBox(width: 4),
              Container(
                width: 16,
                height: 8,
                decoration: BoxDecoration(
                  color: pillDim,
                  borderRadius: BorderRadius.circular(6),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          // 2x2 Mini Card Grid
          Row(
            children: [
              Expanded(
                child: Container(
                  height: 22,
                  decoration: BoxDecoration(
                    color: cardCol,
                    borderRadius: BorderRadius.circular(5),
                  ),
                ),
              ),
              const SizedBox(width: 5),
              Expanded(
                child: Container(
                  height: 22,
                  decoration: BoxDecoration(
                    color: cardCol,
                    borderRadius: BorderRadius.circular(5),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          Row(
            children: [
              Expanded(
                child: Container(
                  height: 22,
                  decoration: BoxDecoration(
                    color: cardCol,
                    borderRadius: BorderRadius.circular(5),
                  ),
                ),
              ),
              const SizedBox(width: 5),
              Expanded(
                child: Container(
                  height: 22,
                  decoration: BoxDecoration(
                    color: cardCol,
                    borderRadius: BorderRadius.circular(5),
                  ),
                ),
              ),
            ],
          ),
          const Spacer(),
          // Mini Player Bar
          Container(
            height: 10,
            decoration: BoxDecoration(
              gradient: preset.id == 'prism_glass' || preset.id == 'aurora_dark' || preset.id == 'nebula_dark'
                  ? preset.previewGradient
                  : null,
              color: preset.id == 'prism_glass' || preset.id == 'aurora_dark' || preset.id == 'nebula_dark'
                  ? null
                  : cardCol,
              borderRadius: BorderRadius.circular(6),
            ),
          ),
          const SizedBox(height: 5),
          // Floating Bottom Pill Nav
          Center(
            child: Container(
              width: 56,
              height: 9,
              decoration: BoxDecoration(
                color: cardCol.withValues(alpha: 0.92),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(
                  color: preset.previewAccent.withValues(alpha: 0.25),
                  width: 0.6,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Mini PC desktop app window mockup (sidebar + hero + 3x2 album grid + bottom playback bar)
  Widget _buildDesktopMockupBody() {
    final cardCol = preset.previewCard.withValues(alpha: 0.92);
    final dimCol = preset.previewText.withValues(alpha: 0.16);
    return Padding(
      padding: const EdgeInsets.all(7),
      child: Column(
        children: [
          // Mini desktop top bar with subtle window dots
          Row(
            children: [
              Container(width: 4.5, height: 4.5, decoration: BoxDecoration(shape: BoxShape.circle, color: preset.previewAccent.withValues(alpha: 0.85))),
              const SizedBox(width: 3),
              Container(width: 4.5, height: 4.5, decoration: BoxDecoration(shape: BoxShape.circle, color: dimCol)),
              const SizedBox(width: 3),
              Container(width: 4.5, height: 4.5, decoration: BoxDecoration(shape: BoxShape.circle, color: dimCol)),
              const SizedBox(width: 8),
              Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: preset.previewText.withValues(alpha: 0.28),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Expanded(
            child: Row(
              children: [
                // Mini Left Sidebar
                Container(
                  width: 34,
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: cardCol.withValues(alpha: 0.72),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        height: 6,
                        decoration: BoxDecoration(
                          gradient: preset.previewGradient,
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Container(height: 4, width: 20, decoration: BoxDecoration(color: dimCol, borderRadius: BorderRadius.circular(2))),
                      const SizedBox(height: 4),
                      Container(height: 4, width: 22, decoration: BoxDecoration(color: dimCol, borderRadius: BorderRadius.circular(2))),
                      const SizedBox(height: 4),
                      Container(height: 4, width: 16, decoration: BoxDecoration(color: dimCol, borderRadius: BorderRadius.circular(2))),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                // Main Content Area (header + 3x2 album grid)
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 44,
                            height: 5.5,
                            decoration: BoxDecoration(
                              color: preset.previewText.withValues(alpha: 0.90),
                              borderRadius: BorderRadius.circular(3),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Container(
                            width: 18,
                            height: 5.5,
                            decoration: BoxDecoration(
                              gradient: preset.previewGradient,
                              borderRadius: BorderRadius.circular(3),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Expanded(
                        child: Row(
                          children: List.generate(3, (i) {
                            return Expanded(
                              child: Container(
                                margin: EdgeInsets.only(right: i < 2 ? 4 : 0),
                                decoration: BoxDecoration(
                                  color: cardCol,
                                  borderRadius: BorderRadius.circular(5),
                                  border: Border.all(
                                    color: i == 0
                                        ? preset.previewAccent.withValues(alpha: 0.45)
                                        : preset.previewText.withValues(alpha: 0.06),
                                    width: 0.7,
                                  ),
                                ),
                              ),
                            );
                          }),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Expanded(
                        child: Row(
                          children: List.generate(3, (i) {
                            return Expanded(
                              child: Container(
                                margin: EdgeInsets.only(right: i < 2 ? 4 : 0),
                                decoration: BoxDecoration(
                                  color: cardCol.withValues(alpha: 0.78),
                                  borderRadius: BorderRadius.circular(5),
                                ),
                              ),
                            );
                          }),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          // Mini Desktop Bottom Player Bar
          Container(
            height: 14,
            padding: const EdgeInsets.symmetric(horizontal: 6),
            decoration: BoxDecoration(
              color: cardCol,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(
                color: preset.previewAccent.withValues(alpha: 0.24),
                width: 0.6,
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(2),
                    gradient: preset.previewGradient,
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Container(
                    height: 2.8,
                    decoration: BoxDecoration(
                      color: preset.previewText.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(2),
                    ),
                    alignment: Alignment.centerLeft,
                    child: FractionallySizedBox(
                      widthFactor: 0.56,
                      child: Container(
                        decoration: BoxDecoration(
                          gradient: preset.previewGradient,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: preset.previewAccent,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ThemeMiniPreviewPainter extends CustomPainter {
  final ArgonThemePresetInfo preset;

  const _ThemeMiniPreviewPainter({required this.preset});

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..style = PaintingStyle.fill;
    // Ambient top-right radial glow giving every theme card its signature depth
    p.shader = RadialGradient(
      center: const Alignment(0.45, -0.75),
      radius: 1.05,
      colors: [
        preset.previewAccent.withValues(alpha: preset.isLight ? 0.20 : 0.34),
        Colors.transparent,
      ],
    ).createShader(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, p);

    p.shader = null;
    if (preset.pattern == ArgonThemePattern.snow) {
      for (int i = 0; i < 8; i++) {
        final x = ((i * 23 + 11) % 100) / 100.0 * size.width;
        final y = ((i * 19 + 17) % 100) / 100.0 * size.height;
        p.color = Colors.white.withValues(alpha: 0.55);
        canvas.drawCircle(Offset(x, y), 1.3, p);
      }
    } else if (preset.pattern == ArgonThemePattern.seigaiha) {
      final stroke = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8
        ..color = preset.previewAccent.withValues(alpha: 0.24);
      canvas.drawCircle(Offset(size.width * 0.85, size.height * 0.82), 18, stroke);
      canvas.drawCircle(Offset(size.width * 0.85, size.height * 0.82), 11, stroke);
    } else if (preset.pattern == ArgonThemePattern.nebula) {
      for (int i = 0; i < 7; i++) {
        p.color = Colors.white.withValues(alpha: 0.45);
        canvas.drawCircle(Offset((i * 27.0) % size.width, (i * 17.0) % size.height), 0.9, p);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _ThemeMiniPreviewPainter oldDelegate) =>
      oldDelegate.preset.id != preset.id;
}
