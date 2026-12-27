import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../core/shortcuts/app_shortcuts.dart';
import '../../../core/theme/argon_theme.dart';

/// Shows the full keyboard shortcuts manager dialog.
Future<void> showShortcutsManagerDialog(BuildContext context) {
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black.withAlpha(180),
    builder: (context) => const ShortcutsManagerDialog(),
  );
}

/// Shows the quick-reference cheat sheet modal (triggered by '?').
Future<void> showShortcutsCheatSheetModal(BuildContext context) {
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black.withAlpha(180),
    builder: (context) => const ShortcutsCheatSheetModal(),
  );
}

/// Main dialog for configuring, rebinding, and importing/exporting keyboard shortcuts.
class ShortcutsManagerDialog extends StatefulWidget {
  const ShortcutsManagerDialog({super.key});

  @override
  State<ShortcutsManagerDialog> createState() => _ShortcutsManagerDialogState();
}

class _ShortcutsManagerDialogState extends State<ShortcutsManagerDialog> {
  final _searchController = TextEditingController();
  String _searchQuery = '';
  ShortcutCategory? _selectedCategory;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = ArgonTheme.of(context);
    final manager = AppShortcutManager.instance;

    return ListenableBuilder(
      listenable: manager,
      builder: (context, _) {
        final allShortcuts = manager.getAllShortcuts();
        final filteredEntries = allShortcuts.entries.where((entry) {
          final action = entry.key;
          final combo = entry.value;

          if (_selectedCategory != null && action.category != _selectedCategory) {
            return false;
          }

          if (_searchQuery.isNotEmpty) {
            final q = _searchQuery.toLowerCase();
            final matchesTitle = action.title.toLowerCase().contains(q);
            final matchesDesc = action.description.toLowerCase().contains(q);
            final matchesKey = combo.displayString.toLowerCase().contains(q);
            if (!matchesTitle && !matchesDesc && !matchesKey) return false;
          }

          return true;
        }).toList();

        return Dialog(
          backgroundColor: Colors.transparent,
          insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
          child: Container(
            width: 760,
            constraints: const BoxConstraints(maxHeight: 700),
            decoration: BoxDecoration(
              color: theme.surfaceElevated,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: theme.borderSubtle),
              boxShadow: [
                BoxShadow(
                  color: theme.glassShadowColor,
                  blurRadius: 32,
                  offset: const Offset(0, 12),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Header
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 20, 20, 16),
                  child: Row(
                    children: [
                      Icon(Icons.keyboard_outlined, color: theme.accent, size: 26),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Keyboard Shortcuts',
                              style: TextStyle(
                                color: theme.textPrimary,
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Customize and rebind application-wide keyboard controls',
                              style: TextStyle(color: theme.textSecondary, fontSize: 12),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'Cheat Sheet (?)',
                        icon: Icon(Icons.help_outline_rounded, color: theme.textSecondary, size: 20),
                        onPressed: () {
                          Navigator.of(context).pop();
                          showShortcutsCheatSheetModal(context);
                        },
                      ),
                      IconButton(
                        tooltip: 'Import / Export JSON',
                        icon: Icon(Icons.import_export_rounded, color: theme.textSecondary, size: 20),
                        onPressed: () => _showImportExportDialog(context),
                      ),
                      IconButton(
                        tooltip: 'Reset All to Defaults',
                        icon: Icon(Icons.restore_rounded, color: theme.textSecondary, size: 20),
                        onPressed: () => _confirmResetAll(context),
                      ),
                      IconButton(
                        icon: Icon(Icons.close_rounded, color: theme.textSecondary),
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                    ],
                  ),
                ),

                Divider(height: 1, color: theme.dividerColor),

                // Search & Filter Bar
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: Container(
                          height: 38,
                          decoration: BoxDecoration(
                            color: theme.surfaceCard,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: theme.borderSubtle),
                          ),
                          child: TextField(
                            controller: _searchController,
                            style: TextStyle(color: theme.textPrimary, fontSize: 13),
                            onChanged: (val) => setState(() => _searchQuery = val.trim()),
                            decoration: InputDecoration(
                              hintText: 'Search shortcuts or actions...',
                              hintStyle: TextStyle(color: theme.textSecondary.withAlpha(120), fontSize: 13),
                              prefixIcon: Icon(Icons.search_rounded, size: 18, color: theme.textSecondary),
                              suffixIcon: _searchQuery.isNotEmpty
                                  ? IconButton(
                                      icon: const Icon(Icons.clear, size: 16),
                                      onPressed: () {
                                        _searchController.clear();
                                        setState(() => _searchQuery = '');
                                      },
                                    )
                                  : null,
                              border: InputBorder.none,
                              contentPadding: const EdgeInsets.symmetric(vertical: 8),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      // Category Filter Pills
                      Wrap(
                        spacing: 6,
                        children: [
                          _buildCategoryPill(null, 'All', theme),
                          _buildCategoryPill(ShortcutCategory.playback, 'Playback', theme),
                          _buildCategoryPill(ShortcutCategory.audio, 'Audio', theme),
                          _buildCategoryPill(ShortcutCategory.navigation, 'Nav', theme),
                          _buildCategoryPill(ShortcutCategory.view, 'Views', theme),
                        ],
                      ),
                    ],
                  ),
                ),

                // Shortcuts List
                Expanded(
                  child: filteredEntries.isEmpty
                      ? Center(
                          child: Text(
                            'No shortcuts found matching "$_searchQuery"',
                            style: TextStyle(color: theme.textSecondary, fontSize: 13),
                          ),
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
                          itemCount: filteredEntries.length,
                          separatorBuilder: (_, __) => const SizedBox(height: 6),
                          itemBuilder: (context, idx) {
                            final entry = filteredEntries[idx];
                            final action = entry.key;
                            final combo = entry.value;
                            final isCustom = AppShortcutManager.defaultBindings[action] != combo;

                            return Container(
                              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                              decoration: BoxDecoration(
                                color: theme.surfaceCard.withAlpha(180),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: isCustom ? theme.accent.withAlpha(80) : theme.borderSubtle,
                                ),
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Text(
                                              action.title,
                                              style: TextStyle(
                                                color: theme.textPrimary,
                                                fontWeight: FontWeight.w600,
                                                fontSize: 13,
                                              ),
                                            ),
                                            if (isCustom) ...[
                                              const SizedBox(width: 8),
                                              Container(
                                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                                decoration: BoxDecoration(
                                                  color: theme.accent.withAlpha(40),
                                                  borderRadius: BorderRadius.circular(4),
                                                ),
                                                child: Text(
                                                  'CUSTOM',
                                                  style: TextStyle(
                                                    color: theme.accent,
                                                    fontSize: 9,
                                                    fontWeight: FontWeight.bold,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ],
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          action.description,
                                          style: TextStyle(color: theme.textSecondary, fontSize: 11),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 16),
                                  // Key combination pill
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                    decoration: BoxDecoration(
                                      color: theme.surfaceElevated,
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(
                                        color: isCustom ? theme.accent.withAlpha(120) : theme.borderSubtle,
                                      ),
                                    ),
                                    child: Text(
                                      combo.displayString,
                                      style: TextStyle(
                                        color: isCustom ? theme.accent : theme.textPrimary,
                                        fontFamily: 'monospace',
                                        fontWeight: FontWeight.w600,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  // Rebind button
                                  TextButton(
                                    style: TextButton.styleFrom(
                                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                      minimumSize: Size.zero,
                                      backgroundColor: theme.accent.withAlpha(25),
                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                    ),
                                    onPressed: () => _openRebindDialog(context, action, combo),
                                    child: Text(
                                      'Rebind',
                                      style: TextStyle(color: theme.accent, fontSize: 11, fontWeight: FontWeight.bold),
                                    ),
                                  ),
                                  if (isCustom) ...[
                                    const SizedBox(width: 6),
                                    IconButton(
                                      icon: const Icon(Icons.restore, size: 16),
                                      color: theme.textSecondary,
                                      tooltip: 'Reset to Default',
                                      onPressed: () => manager.resetToDefault(action),
                                    ),
                                  ],
                                ],
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildCategoryPill(ShortcutCategory? cat, String label, ArgonThemeData theme) {
    final isSelected = _selectedCategory == cat;
    return GestureDetector(
      onTap: () => setState(() => _selectedCategory = cat),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: isSelected ? theme.accent.withAlpha(40) : theme.surfaceCard,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: isSelected ? theme.accent : theme.borderSubtle,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: isSelected ? theme.accent : theme.textSecondary,
            fontSize: 11,
            fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
          ),
        ),
      ),
    );
  }

  Future<void> _openRebindDialog(BuildContext context, AppShortcutAction action, KeyCombo currentCombo) async {
    await showDialog<void>(
      context: context,
      barrierColor: Colors.black.withAlpha(180),
      builder: (context) => RebindShortcutDialog(action: action, currentCombo: currentCombo),
    );
  }

  Future<void> _confirmResetAll(BuildContext context) async {
    final confirm = await showDialog<bool>(
      context: context,
              builder: (ctx) {
        final dialogTheme = ArgonTheme.of(ctx);
        return AlertDialog(
        backgroundColor: dialogTheme.surfaceElevated,
        title: Text('Reset All Shortcuts?', style: TextStyle(color: dialogTheme.textPrimary, fontSize: 16)),
        content: Text(
          'This will revert all customized keyboard shortcuts back to default factory settings.',
          style: TextStyle(color: dialogTheme.textSecondary, fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Reset All'),
          ),
        ],
      );
      },
    );
    if (confirm == true) {
      AppShortcutManager.instance.resetAll();
    }
  }

  Future<void> _showImportExportDialog(BuildContext context) async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => const ImportExportShortcutsDialog(),
    );
  }
}

/// Interactive modal for capturing key events and rebinding an action.
class RebindShortcutDialog extends StatefulWidget {
  final AppShortcutAction action;
  final KeyCombo currentCombo;

  const RebindShortcutDialog({
    super.key,
    required this.action,
    required this.currentCombo,
  });

  @override
  State<RebindShortcutDialog> createState() => _RebindShortcutDialogState();
}

class _RebindShortcutDialogState extends State<RebindShortcutDialog> {
  KeyCombo? _capturedCombo;
  ShortcutConflict? _activeConflict;
  final FocusNode _focusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    AppShortcutManager.isCapturingShortcut = true;
    HardwareKeyboard.instance.addHandler(_handleKeyCapture);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_handleKeyCapture);
    AppShortcutManager.isCapturingShortcut = false;
    _focusNode.dispose();
    super.dispose();
  }

  bool _isModifierKey(LogicalKeyboardKey key) {
    return key == LogicalKeyboardKey.controlLeft ||
        key == LogicalKeyboardKey.controlRight ||
        key == LogicalKeyboardKey.shiftLeft ||
        key == LogicalKeyboardKey.shiftRight ||
        key == LogicalKeyboardKey.altLeft ||
        key == LogicalKeyboardKey.altRight ||
        key == LogicalKeyboardKey.metaLeft ||
        key == LogicalKeyboardKey.metaRight;
  }

  bool _handleKeyCapture(KeyEvent event) {
    if (event is! KeyDownEvent) return false;

    // Ignore pure modifier presses until the main trigger key is pressed
    if (_isModifierKey(event.logicalKey)) {
      setState(() {});
      return true;
    }

    // Escape closes without rebinding
    if (event.logicalKey == LogicalKeyboardKey.escape) {
      Navigator.of(context).pop();
      return true;
    }

    final isCtrl = HardwareKeyboard.instance.isControlPressed || HardwareKeyboard.instance.isMetaPressed;
    final isAlt = HardwareKeyboard.instance.isAltPressed;
    final isShift = HardwareKeyboard.instance.isShiftPressed;

    final newCombo = KeyCombo.fromKey(
      event.logicalKey,
      isCtrl: isCtrl,
      isAlt: isAlt,
      isShift: isShift,
    );

    final conflict = AppShortcutManager.instance.checkConflict(widget.action, newCombo);

    setState(() {
      _capturedCombo = newCombo;
      _activeConflict = conflict;
    });

    if (conflict == null) {
      // No conflict: save immediately
      AppShortcutManager.instance.rebind(widget.action, newCombo);
      Future.delayed(const Duration(milliseconds: 300), () {
        if (mounted) Navigator.of(context).pop();
      });
    }

    return true;
  }

  @override
  Widget build(BuildContext context) {
    final theme = ArgonTheme.of(context);
    final isCtrl = HardwareKeyboard.instance.isControlPressed;
    final isAlt = HardwareKeyboard.instance.isAltPressed;
    final isShift = HardwareKeyboard.instance.isShiftPressed;

    return Dialog(
      backgroundColor: Colors.transparent,
      child: Focus(
        focusNode: _focusNode,
        autofocus: true,
        child: Container(
          width: 480,
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: theme.surfaceElevated,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: theme.borderSubtle),
            boxShadow: [
              BoxShadow(
                color: theme.glassShadowColor,
                blurRadius: 32,
                offset: const Offset(0, 12),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Rebind Shortcut',
                style: TextStyle(color: theme.textPrimary, fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 4),
              Text(
                'Action: ${widget.action.title}',
                style: TextStyle(color: theme.accent, fontSize: 13, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 20),

              // Listening Banner
              Container(
                padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 16),
                decoration: BoxDecoration(
                  color: theme.surfaceCard,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: _activeConflict != null
                        ? Colors.redAccent
                        : (_capturedCombo != null ? theme.accent : theme.borderSubtle),
                  ),
                ),
                child: Column(
                  children: [
                    if (_capturedCombo == null) ...[
                      Icon(Icons.keyboard, size: 36, color: theme.textSecondary),
                      const SizedBox(height: 12),
                      Text(
                        'Press the desired key combination...',
                        style: TextStyle(color: theme.textPrimary, fontSize: 14, fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 8),
                      // Live active modifiers preview
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          _buildModifierBadge('Ctrl', isCtrl, theme),
                          const SizedBox(width: 6),
                          _buildModifierBadge('Alt', isAlt, theme),
                          const SizedBox(width: 6),
                          _buildModifierBadge('Shift', isShift, theme),
                        ],
                      ),
                    ] else ...[
                      Text(
                        _capturedCombo!.displayString,
                        style: TextStyle(
                          color: _activeConflict != null ? Colors.redAccent : theme.accent,
                          fontSize: 22,
                          fontWeight: FontWeight.bold,
                          fontFamily: 'monospace',
                        ),
                      ),
                      const SizedBox(height: 8),
                      if (_activeConflict == null)
                        const Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.check_circle, color: Colors.greenAccent, size: 16),
                            SizedBox(width: 6),
                            Text('Shortcut saved successfully', style: TextStyle(color: Colors.greenAccent, fontSize: 12)),
                          ],
                        ),
                    ],
                  ],
                ),
              ),

              // Conflict Warning
              if (_activeConflict != null) ...[
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.redAccent.withAlpha(30),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: Colors.redAccent.withAlpha(100)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.warning_amber_rounded, color: Colors.redAccent, size: 18),
                          const SizedBox(width: 8),
                          Text(
                            'Shortcut Conflict Detected',
                            style: TextStyle(color: Colors.redAccent.shade100, fontSize: 12, fontWeight: FontWeight.bold),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        _activeConflict!.message,
                        style: TextStyle(color: theme.textSecondary, fontSize: 11),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          TextButton(
                            onPressed: () {
                              setState(() {
                                _capturedCombo = null;
                                _activeConflict = null;
                              });
                            },
                            child: const Text('Try Another', style: TextStyle(fontSize: 11)),
                          ),
                          const SizedBox(width: 8),
                          ElevatedButton(
                            style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent),
                            onPressed: () {
                              AppShortcutManager.instance.rebind(
                                widget.action,
                                _capturedCombo!,
                                overrideConflict: true,
                              );
                              Navigator.of(context).pop();
                            },
                            child: const Text('Override & Reassign', style: TextStyle(fontSize: 11)),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],

              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: Text('Cancel (Esc)', style: TextStyle(color: theme.textSecondary, fontSize: 12)),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildModifierBadge(String label, bool active, ArgonThemeData theme) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: active ? theme.accent.withAlpha(50) : theme.surfaceElevated.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: active ? theme.accent : theme.borderSubtle),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: active ? theme.accent : theme.textMuted,
          fontSize: 10,
          fontWeight: active ? FontWeight.bold : FontWeight.normal,
        ),
      ),
    );
  }
}

/// Polished cheat sheet modal (displayed on '?' press).
class ShortcutsCheatSheetModal extends StatelessWidget {
  const ShortcutsCheatSheetModal({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = ArgonTheme.of(context);
    final manager = AppShortcutManager.instance;
    final allShortcuts = manager.getAllShortcuts();

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
      child: Container(
        width: 820,
        constraints: const BoxConstraints(maxHeight: 720),
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: theme.surfaceElevated,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: theme.borderSubtle),
          boxShadow: [
            BoxShadow(
              color: theme.glassShadowColor,
              blurRadius: 32,
              offset: const Offset(0, 12),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.keyboard_outlined, color: theme.accent, size: 24),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Shortcuts Quick Reference',
                    style: TextStyle(
                      color: theme.textPrimary,
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                TextButton.icon(
                  icon: const Icon(Icons.tune, size: 14),
                  label: const Text('Customize Shortcuts'),
                  onPressed: () {
                    Navigator.of(context).pop();
                    showShortcutsManagerDialog(context);
                  },
                ),
                const SizedBox(width: 8),
                IconButton(
                  icon: Icon(Icons.close_rounded, color: theme.textSecondary),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Divider(height: 1, color: theme.dividerColor),
            const SizedBox(height: 16),
            Expanded(
              child: SingleChildScrollView(
                child: Wrap(
                  spacing: 20,
                  runSpacing: 20,
                  children: ShortcutCategory.values.map((cat) {
                    final items = allShortcuts.entries.where((e) => e.key.category == cat).toList();
                    return SizedBox(
                      width: 360,
                      child: Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: theme.surfaceCard.withAlpha(180),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: theme.borderSubtle),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              cat.label,
                              style: TextStyle(
                                color: theme.accent,
                                fontSize: 13,
                                fontWeight: FontWeight.bold,
                                letterSpacing: 0.5,
                              ),
                            ),
                            const SizedBox(height: 10),
                            ...items.map((item) {
                              return Padding(
                                padding: const EdgeInsets.symmetric(vertical: 4),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        item.key.title,
                                        style: TextStyle(color: theme.textPrimary, fontSize: 12),
                                      ),
                                    ),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                      decoration: BoxDecoration(
                                        color: theme.surfaceElevated,
                                        borderRadius: BorderRadius.circular(6),
                                        border: Border.all(color: theme.borderSubtle),
                                      ),
                                      child: Text(
                                        item.value.displayString,
                                        style: TextStyle(
                                          color: theme.textPrimary,
                                          fontFamily: 'monospace',
                                          fontSize: 11,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            }),
                          ],
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Dialog for importing and exporting shortcuts as JSON.
class ImportExportShortcutsDialog extends StatefulWidget {
  const ImportExportShortcutsDialog({super.key});

  @override
  State<ImportExportShortcutsDialog> createState() => _ImportExportShortcutsDialogState();
}

class _ImportExportShortcutsDialogState extends State<ImportExportShortcutsDialog> {
  late final TextEditingController _jsonController;
  String? _statusMessage;
  bool _isSuccess = false;

  @override
  void initState() {
    super.initState();
    final jsonStr = AppShortcutManager.instance.exportJson();
    _jsonController = TextEditingController(text: jsonStr);
  }

  @override
  void dispose() {
    _jsonController.dispose();
    super.dispose();
  }

  void _import() {
    final success = AppShortcutManager.instance.importJson(_jsonController.text);
    setState(() {
      _isSuccess = success;
      _statusMessage = success
          ? 'Shortcuts imported successfully!'
          : 'Invalid JSON format or missing schema.';
    });
    if (success) {
      Future.delayed(const Duration(milliseconds: 700), () {
        if (mounted) Navigator.of(context).pop();
      });
    }
  }

  void _copy() {
    Clipboard.setData(ClipboardData(text: _jsonController.text));
    setState(() {
      _isSuccess = true;
      _statusMessage = 'Shortcuts JSON copied to clipboard!';
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = ArgonTheme.of(context);

    return Dialog(
      backgroundColor: Colors.transparent,
      child: Container(
        width: 600,
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: theme.surfaceElevated,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: theme.borderSubtle),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.import_export_rounded, color: theme.accent, size: 24),
                const SizedBox(width: 10),
                Text(
                  'Import / Export Shortcuts JSON',
                  style: TextStyle(color: theme.textPrimary, fontSize: 16, fontWeight: FontWeight.bold),
                ),
                const Spacer(),
                IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Container(
              height: 240,
              decoration: BoxDecoration(
                color: theme.surfaceCard,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: theme.borderSubtle),
              ),
              child: TextField(
                controller: _jsonController,
                maxLines: null,
                style: TextStyle(fontFamily: 'monospace', fontSize: 11, color: theme.textPrimary),
                decoration: const InputDecoration(
                  contentPadding: EdgeInsets.all(12),
                  border: InputBorder.none,
                ),
              ),
            ),
            if (_statusMessage != null) ...[
              const SizedBox(height: 10),
              Text(
                _statusMessage!,
                style: TextStyle(
                  color: _isSuccess ? Colors.greenAccent : Colors.redAccent,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                OutlinedButton.icon(
                  icon: const Icon(Icons.copy, size: 14),
                  label: const Text('Copy JSON'),
                  onPressed: _copy,
                ),
                const SizedBox(width: 10),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(backgroundColor: theme.accent),
                  icon: const Icon(Icons.file_download, size: 14),
                  label: const Text('Apply / Import'),
                  onPressed: _import,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
