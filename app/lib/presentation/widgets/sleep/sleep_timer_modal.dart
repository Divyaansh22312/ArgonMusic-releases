import 'dart:io';
import 'package:flutter/material.dart';
import '../../../core/theme/argon_theme.dart';
import '../../../core/theme/argon_typography.dart';
import '../../../core/widgets/glass_container.dart';
import '../../../domain/sleep/sleep_timer_controller.dart';
import '../../controllers/player_controller.dart';
import 'sleep_mode_overlay.dart';

Future<void> showSleepTimerModal(BuildContext context, PlayerController controller) {
  return showModalBottomSheet(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (context) {
      return _SleepTimerModalContent(controller: controller);
    },
  );
}

class _SleepTimerModalContent extends StatefulWidget {
  final PlayerController controller;

  const _SleepTimerModalContent({required this.controller});

  @override
  State<_SleepTimerModalContent> createState() => _SleepTimerModalContentState();
}

class _SleepTimerModalContentState extends State<_SleepTimerModalContent> {
  int _selectedMinutes = 30;
  int _selectedFadeSeconds = 30;
  bool _sleepPC = false;
  bool _aiWindDown = false;
  int _nTracks = 2;
  SleepTimerMode _selectedMode = SleepTimerMode.duration;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final sleepTimer = widget.controller.sleepTimer;
        final theme = ArgonTheme.of(context);

        return GlassContainer(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
          child: SafeArea(
            top: false,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // 1. Drag handle & Header
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      margin: const EdgeInsets.only(bottom: 16),
                      decoration: BoxDecoration(
                        color: theme.textMuted.withValues(alpha: 0.35),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),

                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: [
                          Icon(
                            sleepTimer.isActive ? Icons.bedtime_rounded : Icons.bedtime_outlined,
                            color: sleepTimer.isActive ? theme.accent : theme.textPrimary,
                            size: 22,
                          ),
                          const SizedBox(width: 10),
                          Text("Sleep Timer", style: ArgonTypography.sectionTitleOf(context)),
                        ],
                      ),
                      IconButton(
                        icon: Icon(Icons.close_rounded, color: theme.textSecondary),
                        onPressed: () => Navigator.of(context).pop(),
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),

                  // 2. Active Timer Status Card
                  if (sleepTimer.isActive) ...[
                    _buildActiveTimerCard(sleepTimer, theme),
                    const SizedBox(height: 20),
                  ] else ...[
                    // 3. Preset Duration Chips
                    Text(
                      "QUICK PRESETS",
                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, letterSpacing: 1.2, color: theme.textMuted),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [5, 10, 15, 30, 45, 60, 90].map((mins) {
                        final isSelected = _selectedMode == SleepTimerMode.duration && _selectedMinutes == mins;
                        return ChoiceChip(
                          label: Text("$mins min"),
                          selected: isSelected,
                          selectedColor: theme.accent.withValues(alpha: 0.22),
                          backgroundColor: theme.surfaceCard,
                          labelStyle: TextStyle(
                            color: isSelected ? theme.accent : theme.textPrimary,
                            fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                          ),
                          side: BorderSide(
                            color: isSelected ? theme.accent : theme.borderSubtle,
                          ),
                          onSelected: (_) {
                            setState(() {
                              _selectedMode = SleepTimerMode.duration;
                              _selectedMinutes = mins;
                            });
                          },
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 18),

                    // 4. Custom Slider
                    if (_selectedMode == SleepTimerMode.duration) ...[
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text("Custom Duration", style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary)),
                          Text(
                            "$_selectedMinutes min",
                            style: TextStyle(fontWeight: FontWeight.bold, color: theme.accent),
                          ),
                        ],
                      ),
                      SliderTheme(
                        data: SliderTheme.of(context).copyWith(
                          activeTrackColor: theme.sliderActiveTrack,
                          inactiveTrackColor: theme.sliderInactiveTrack,
                          thumbColor: theme.sliderThumb,
                          trackHeight: 4,
                        ),
                        child: Slider(
                          value: _selectedMinutes.toDouble(),
                          min: 5,
                          max: 180,
                          divisions: 35,
                          onChanged: (val) => setState(() => _selectedMinutes = val.toInt()),
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],

                    // 5. Smart Triggers
                    Text(
                      "SMART TRIGGERS",
                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, letterSpacing: 1.2, color: theme.textMuted),
                    ),
                    const SizedBox(height: 10),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        Icons.skip_next_rounded,
                        color: _selectedMode == SleepTimerMode.endOfTrack ? theme.accent : theme.textSecondary,
                      ),
                      title: Text("End of this track", style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary)),
                      subtitle: Text("Pause audio when the current song completes", style: TextStyle(fontSize: 12, color: theme.textSecondary)),
                      trailing: Radio<SleepTimerMode>(
                        value: SleepTimerMode.endOfTrack,
                        groupValue: _selectedMode,
                        activeColor: theme.accent,
                        onChanged: (val) => setState(() => _selectedMode = val!),
                      ),
                      onTap: () => setState(() => _selectedMode = SleepTimerMode.endOfTrack),
                    ),
                    Divider(color: theme.borderSubtle, height: 16),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        Icons.playlist_play_rounded,
                        color: _selectedMode == SleepTimerMode.endOfQueue ? theme.accent : theme.textSecondary,
                      ),
                      title: Text("End of queue / album", style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary)),
                      subtitle: Text("Stops when all queued songs finish playing", style: TextStyle(fontSize: 12, color: theme.textSecondary)),
                      trailing: Radio<SleepTimerMode>(
                        value: SleepTimerMode.endOfQueue,
                        groupValue: _selectedMode,
                        activeColor: theme.accent,
                        onChanged: (val) => setState(() => _selectedMode = val!),
                      ),
                      onTap: () => setState(() => _selectedMode = SleepTimerMode.endOfQueue),
                    ),
                    Divider(color: theme.borderSubtle, height: 16),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        Icons.queue_music_rounded,
                        color: _selectedMode == SleepTimerMode.afterNTracks ? theme.accent : theme.textSecondary,
                      ),
                      title: Text("After $_nTracks tracks", style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary)),
                      subtitle: Row(
                        children: [
                          IconButton(
                            icon: Icon(Icons.remove_circle_outline_rounded, size: 18, color: theme.textSecondary),
                            onPressed: _nTracks > 1 ? () => setState(() => _nTracks--) : null,
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(),
                          ),
                          const SizedBox(width: 8),
                          Text("$_nTracks", style: TextStyle(fontWeight: FontWeight.bold, color: theme.textPrimary)),
                          const SizedBox(width: 8),
                          IconButton(
                            icon: Icon(Icons.add_circle_outline_rounded, size: 18, color: theme.accent),
                            onPressed: _nTracks < 20 ? () => setState(() => _nTracks++) : null,
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(),
                          ),
                        ],
                      ),
                      trailing: Radio<SleepTimerMode>(
                        value: SleepTimerMode.afterNTracks,
                        groupValue: _selectedMode,
                        activeColor: theme.accent,
                        onChanged: (val) => setState(() => _selectedMode = val!),
                      ),
                      onTap: () => setState(() => _selectedMode = SleepTimerMode.afterNTracks),
                    ),
                    const SizedBox(height: 16),

                    // 6. Options: Gentle Volume Fade & AI Wind-Down
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text("Gentle Volume Fade", style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary)),
                              Text("Gradually lowers volume before stopping playback", style: TextStyle(fontSize: 11.5, color: theme.textSecondary)),
                            ],
                          ),
                        ),
                        DropdownButton<int>(
                          value: _selectedFadeSeconds,
                          dropdownColor: theme.surfaceCard,
                          style: TextStyle(color: theme.accent, fontWeight: FontWeight.bold),
                          underline: const SizedBox(),
                          items: const [
                            DropdownMenuItem(value: 0, child: Text("Immediate")),
                            DropdownMenuItem(value: 15, child: Text("15s gentle fade")),
                            DropdownMenuItem(value: 30, child: Text("30s gentle fade")),
                            DropdownMenuItem(value: 60, child: Text("60s gentle fade")),
                          ],
                          onChanged: (val) {
                            if (val != null) setState(() => _selectedFadeSeconds = val);
                          },
                        ),
                      ],
                    ),

                    const SizedBox(height: 6),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text("AI Wind-Down Queue", style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary)),
                      subtitle: Text("Automatically queues calming ambient tracks as bedtime approaches", style: TextStyle(fontSize: 12, color: theme.textSecondary)),
                      value: _aiWindDown,
                      activeThumbColor: theme.playButtonForeground,
                      activeTrackColor: theme.accent,
                      onChanged: (val) => setState(() => _aiWindDown = val),
                    ),

                    // Optional Windows PC sleep
                    if (Platform.isWindows) ...[
                      const SizedBox(height: 4),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text("Put PC to sleep when timer ends", style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary)),
                        subtitle: Text("Enter Windows standby mode automatically", style: TextStyle(fontSize: 12, color: theme.textSecondary)),
                        value: _sleepPC,
                        activeThumbColor: theme.playButtonForeground,
                        activeTrackColor: theme.accent,
                        onChanged: (val) => setState(() => _sleepPC = val),
                      ),
                    ],

                    const SizedBox(height: 20),

                    // 7. Start Button
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: theme.accent,
                          foregroundColor: theme.playButtonForeground,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
                        ),
                        icon: const Icon(Icons.bedtime_rounded, size: 20),
                        label: const Text("Start Sleep Timer", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                        onPressed: () {
                          sleepTimer.setAiWindDown(_aiWindDown);
                          if (_selectedMode == SleepTimerMode.duration) {
                            sleepTimer.startDurationTimer(
                              _selectedMinutes,
                              fadeOutSeconds: _selectedFadeSeconds,
                              sleepPC: _sleepPC,
                            );
                          } else if (_selectedMode == SleepTimerMode.endOfTrack) {
                            sleepTimer.startEndOfTrackTimer(
                              fadeOutSeconds: _selectedFadeSeconds,
                              sleepPC: _sleepPC,
                            );
                          } else if (_selectedMode == SleepTimerMode.endOfQueue) {
                            sleepTimer.startEndOfQueueTimer(
                              fadeOutSeconds: _selectedFadeSeconds,
                              sleepPC: _sleepPC,
                            );
                          } else if (_selectedMode == SleepTimerMode.afterNTracks) {
                            sleepTimer.startAfterNTracksTimer(
                              _nTracks,
                              fadeOutSeconds: _selectedFadeSeconds,
                              sleepPC: _sleepPC,
                            );
                          }
                          Navigator.of(context).pop();
                        },
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildActiveTimerCard(SleepTimerController sleepTimer, ArgonThemeData theme) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: theme.textPrimary.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: theme.borderSubtle),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: (sleepTimer.isFading ? Colors.amberAccent : theme.accent).withValues(alpha: 0.15),
                ),
                child: Icon(
                  Icons.bedtime_rounded,
                  color: sleepTimer.isFading ? Colors.amberAccent : theme.accent,
                  size: 24,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      sleepTimer.formattedRemaining,
                      style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: theme.textPrimary),
                    ),
                    Text(
                      sleepTimer.statusDescription,
                      style: TextStyle(
                        fontSize: 12,
                        color: sleepTimer.isFading ? Colors.amberAccent : theme.textSecondary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.add_rounded, size: 16),
                  label: const Text("+5 min"),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: theme.textPrimary,
                    side: BorderSide(color: theme.borderLight),
                  ),
                  onPressed: sleepTimer.extend5Minutes,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: ElevatedButton.icon(
                  icon: const Icon(Icons.fullscreen_rounded, size: 16),
                  label: const Text("Dimmed UI"),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF6D28D9),
                    foregroundColor: Colors.white,
                  ),
                  onPressed: () {
                    Navigator.of(context).pop();
                    SleepModeOverlay.show(context, widget.controller);
                  },
                ),
              ),
              const SizedBox(width: 10),
              IconButton(
                icon: const Icon(Icons.stop_rounded, color: Colors.redAccent),
                tooltip: "Cancel Timer",
                onPressed: () {
                  sleepTimer.cancel();
                  Navigator.of(context).pop();
                },
              ),
            ],
          ),
        ],
      ),
    );
  }
}
