import 'package:flutter/material.dart';
import '../../../core/theme/argon_theme.dart';
import '../../../core/theme/argon_typography.dart';
import '../../../core/widgets/glass_container.dart';
import '../../controllers/player_controller.dart';

Future<void> showSyncOffsetDialog(BuildContext context, PlayerController controller) {
  return showDialog(
    context: context,
    builder: (context) => _SyncOffsetDialogContent(controller: controller),
  );
}

class _SyncOffsetDialogContent extends StatefulWidget {
  final PlayerController controller;

  const _SyncOffsetDialogContent({required this.controller});

  @override
  State<_SyncOffsetDialogContent> createState() => _SyncOffsetDialogContentState();
}

class _SyncOffsetDialogContentState extends State<_SyncOffsetDialogContent> {
  late double _currentOffset;

  @override
  void initState() {
    super.initState();
    _currentOffset = widget.controller.lyricsOffsetMs.toDouble().clamp(-3000.0, 3000.0);
  }

  String _offsetDescription(int ms) {
    if (ms == 0) return "In perfect sync with audio";
    if (ms > 0) return "Lyrics delayed by ${ms}ms (starts later)";
    return "Lyrics advanced by ${-ms}ms (starts earlier)";
  }

  @override
  Widget build(BuildContext context) {
    final theme = ArgonTheme.of(context);
    final offsetInt = _currentOffset.toInt();

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: Dialog(
          backgroundColor: Colors.transparent,
          insetPadding: const EdgeInsets.symmetric(horizontal: 20),
          child: GlassContainer(
            borderRadius: BorderRadius.circular(24),
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Header
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          Icon(Icons.tune_rounded, size: 22, color: theme.accent),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              "Lyrics Sync Offset",
                              style: ArgonTypography.sectionTitleOf(context),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: Icon(Icons.close_rounded, color: theme.textSecondary),
                      onPressed: () => Navigator.of(context).pop(),
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(),
                    ),
                  ],
                ),
                const SizedBox(height: 16),

                // Offset Value Display
                Center(
                  child: Column(
                    children: [
                      Text(
                        "${offsetInt > 0 ? '+' : ''}$offsetInt ms",
                        style: TextStyle(
                          fontFamily: ArgonTypography.fontFamily,
                          fontSize: 36,
                          fontWeight: FontWeight.w800,
                          color: offsetInt == 0
                              ? theme.accent
                              : (offsetInt > 0
                                  ? (theme.isLight ? const Color(0xFFB45309) : Colors.amberAccent)
                                  : (theme.isLight ? theme.accent : Colors.lightBlueAccent)),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _offsetDescription(offsetInt),
                        style: TextStyle(fontSize: 12, color: theme.textSecondary),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),

                // Continuous Slider
                SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    activeTrackColor: theme.sliderActiveTrack,
                    inactiveTrackColor: theme.sliderInactiveTrack,
                    thumbColor: theme.sliderThumb,
                    trackHeight: 4,
                  ),
                  child: Slider(
                    value: _currentOffset,
                    min: -3000.0,
                    max: 3000.0,
                    divisions: 120, // 50ms increments
                    onChanged: (val) {
                      setState(() => _currentOffset = val);
                      widget.controller.setLyricsOffset(val.toInt());
                    },
                  ),
                ),

                const SizedBox(height: 12),

                // Quick Presets
                Text(
                  "QUICK PRESETS",
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, letterSpacing: 1.2, color: theme.textMuted),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [-500, -200, -50, 0, 50, 200, 500].map((preset) {
                    final isCurrent = offsetInt == preset;
                    return ActionChip(
                      label: Text(preset == 0 ? "Reset (0ms)" : "${preset > 0 ? '+' : ''}${preset}ms"),
                      labelStyle: TextStyle(
                        fontSize: 11,
                        fontWeight: isCurrent ? FontWeight.bold : FontWeight.normal,
                        color: isCurrent ? theme.accent : theme.textSecondary,
                      ),
                      backgroundColor: isCurrent ? theme.navSelectedBackground : theme.surfaceElevated.withValues(alpha: 0.45),
                      side: BorderSide(
                        color: isCurrent ? theme.accent : theme.borderSubtle,
                      ),
                      onPressed: () {
                        setState(() => _currentOffset = preset.toDouble());
                        widget.controller.setLyricsOffset(preset);
                      },
                    );
                  }).toList(),
                ),

                const SizedBox(height: 24),

                // Footer Buttons
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      onPressed: () {
                        setState(() => _currentOffset = 0.0);
                        widget.controller.resetLyricsOffset();
                      },
                      child: Text("Reset", style: TextStyle(color: theme.textSecondary)),
                    ),
                    const SizedBox(width: 8),
                    ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: theme.surfaceElevated,
                        foregroundColor: theme.textPrimary,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                          side: BorderSide(color: theme.borderSubtle),
                        ),
                      ),
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text("Done"),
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
