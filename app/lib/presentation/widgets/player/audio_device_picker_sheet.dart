import 'package:flutter/material.dart' hide RepeatMode;
import '../../../core/settings/app_settings.dart';
import '../../../core/theme/argon_theme.dart';
import '../../../core/theme/argon_typography.dart';
import '../../../src/rust/output_win.dart';
import '../../controllers/player_controller.dart';

/// Audio Output Device Switcher modal/bottom-sheet.
/// Supports switching output endpoints immediately (live hot-swap) OR
/// queueing the switch to take effect cleanly between songs.
class AudioOutputDeviceSheet extends StatefulWidget {
  final PlayerController controller;

  const AudioOutputDeviceSheet({super.key, required this.controller});

  static Future<void> show(
    BuildContext context, {
    required PlayerController controller,
  }) {
    final isWide = MediaQuery.of(context).size.width >= 720;
    if (isWide) {
      return showDialog<void>(
        context: context,
        builder: (_) => Dialog(
          backgroundColor: Colors.transparent,
          insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460, maxHeight: 580),
            child: AudioOutputDeviceSheet(controller: controller),
          ),
        ),
      );
    }
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * 0.72,
          ),
          child: AudioOutputDeviceSheet(controller: controller),
        ),
      ),
    );
  }

  @override
  State<AudioOutputDeviceSheet> createState() => _AudioOutputDeviceSheetState();
}

class _AudioOutputDeviceSheetState extends State<AudioOutputDeviceSheet> {
  List<AudioOutputDeviceInfo> _devices = const [];
  bool _switchBetweenSongs = false;
  bool _isSwitching = false;
  String? _statusMessage;

  @override
  void initState() {
    super.initState();
    _switchBetweenSongs = AppSettings().switchAudioDeviceBetweenSongs;
    _refresh();
  }

  void _refresh() {
    final list = widget.controller.refreshAudioOutputDevices();
    setState(() {
      _devices = list.isNotEmpty
          ? list
          : const [
              AudioOutputDeviceInfo(
                id: 'default',
                name: 'System Default',
                deviceType: 'default',
                isDefault: true,
                isActive: true,
              ),
            ];
    });
  }

  IconData _iconForType(String type) {
    switch (type) {
      case 'bluetooth':
        return Icons.bluetooth_audio_rounded;
      case 'usb':
        return Icons.usb_rounded;
      case 'headphones':
        return Icons.headphones_rounded;
      case 'hdmi':
        return Icons.tv_rounded;
      case 'speaker':
        return Icons.speaker_rounded;
      default:
        return Icons.surround_sound_rounded;
    }
  }

  String _subtitleForDevice(AudioOutputDeviceInfo d) {
    switch (d.deviceType) {
      case 'bluetooth':
        return 'Bluetooth Audio Endpoint';
      case 'usb':
        return 'USB DAC / External Audio Interface';
      case 'headphones':
        return 'Wired Headphones / Headset';
      case 'hdmi':
        return 'HDMI / Display Audio Output';
      case 'speaker':
        return 'Built-in / Desktop Speaker';
      default:
        return 'Follows operating system default endpoint';
    }
  }

  Future<void> _onSelectDevice(AudioOutputDeviceInfo dev) async {
    if (_isSwitching) return;
    setState(() {
      _isSwitching = true;
      _statusMessage = null;
    });
    try {
      await widget.controller.selectAudioOutputDevice(
        dev.id,
        onNextSong: _switchBetweenSongs,
      );
      if (!mounted) return;
      _refresh();
      setState(() {
        _statusMessage = _switchBetweenSongs
            ? 'Queued "${dev.name}" — will switch automatically on next song'
            : 'Now outputting to "${dev.name}"';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _statusMessage = 'Switch failed: $e';
      });
    } finally {
      if (mounted) {
        setState(() => _isSwitching = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = ArgonTheme.of(context);
    final selectedId = widget.controller.selectedAudioDeviceId;
    final pendingId = widget.controller.pendingAudioDeviceId;
    final sp = widget.controller.signalPath;

    return Container(
      decoration: BoxDecoration(
        color: theme.surfaceSolid,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: theme.borderLight, width: 1),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: theme.isLight ? 0.14 : 0.45),
            blurRadius: 32,
            offset: const Offset(0, 14),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Header
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 20, 14, 14),
            child: Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: theme.accent.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: theme.accent.withValues(alpha: 0.35)),
                  ),
                  child: Icon(Icons.speaker_group_rounded, color: theme.accent, size: 20),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Audio Output Device',
                        style: ArgonTypography.cardTitleOf(context).copyWith(fontSize: 17),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        sp != null && sp.outputSampleRate > 0
                            ? '${widget.controller.activeAudioDeviceName} • ${(sp.outputSampleRate / 1000).toStringAsFixed(1)} kHz'
                            : widget.controller.activeAudioDeviceName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ArgonTypography.captionOf(context),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Refresh devices',
                  onPressed: _refresh,
                  icon: Icon(Icons.refresh_rounded, color: theme.textSecondary, size: 20),
                ),
                IconButton(
                  tooltip: 'Close',
                  onPressed: () => Navigator.of(context).pop(),
                  icon: Icon(Icons.close_rounded, color: theme.textSecondary, size: 20),
                ),
              ],
            ),
          ),

          // Live vs Between-Songs Switch Mode Toggle
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: theme.surfaceElevated,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: theme.borderSubtle),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: _ModeTabButton(
                      label: 'Switch Live Now',
                      icon: Icons.bolt_rounded,
                      selected: !_switchBetweenSongs,
                      accent: theme.accent,
                      textPrimary: theme.textPrimary,
                      textMuted: theme.textMuted,
                      onTap: () {
                        AppSettings().setSwitchAudioDeviceBetweenSongs(false);
                        setState(() => _switchBetweenSongs = false);
                      },
                    ),
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: _ModeTabButton(
                      label: 'Switch Next Song',
                      icon: Icons.skip_next_rounded,
                      selected: _switchBetweenSongs,
                      accent: theme.accent,
                      textPrimary: theme.textPrimary,
                      textMuted: theme.textMuted,
                      onTap: () {
                        AppSettings().setSwitchAudioDeviceBetweenSongs(true);
                        setState(() => _switchBetweenSongs = true);
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),

          if (_statusMessage != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: theme.accent.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: theme.accent.withValues(alpha: 0.30)),
                ),
                child: Text(
                  _statusMessage!,
                  style: ArgonTypography.captionOf(context).copyWith(
                    color: theme.accent,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),

          const SizedBox(height: 12),
          Divider(height: 1, color: theme.dividerColor),

          // Device list
          Flexible(
            child: ListView.separated(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 18),
              itemCount: _devices.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (context, index) {
                final dev = _devices[index];
                final isSelected = dev.id == selectedId || (selectedId == 'default' && dev.id == 'default');
                final isPending = pendingId.isNotEmpty && dev.id == pendingId;

                return Material(
                  color: Colors.transparent,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: _isSwitching ? null : () => _onSelectDevice(dev),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      decoration: BoxDecoration(
                        color: isSelected
                            ? theme.accent.withValues(alpha: 0.13)
                            : theme.surfaceCard.withValues(alpha: 0.72),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: isSelected
                              ? theme.accent.withValues(alpha: 0.55)
                              : (isPending
                                  ? theme.warning.withValues(alpha: 0.55)
                                  : theme.borderSubtle),
                          width: isSelected ? 1.3 : 0.9,
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            _iconForType(dev.deviceType),
                            size: 20,
                            color: isSelected ? theme.accent : theme.textSecondary,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  dev.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: ArgonTypography.trackTitleOf(context).copyWith(
                                    color: isSelected ? theme.accent : theme.textPrimary,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  _subtitleForDevice(dev),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: ArgonTypography.captionOf(context),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          if (isPending)
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                              decoration: BoxDecoration(
                                color: theme.warning.withValues(alpha: 0.18),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                'NEXT SONG',
                                style: TextStyle(
                                  fontFamily: ArgonTypography.fontFamily,
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 0.5,
                                  color: theme.warning,
                                ),
                              ),
                            )
                          else if (isSelected)
                            Icon(Icons.check_circle_rounded, color: theme.accent, size: 20)
                          else
                            Icon(Icons.radio_button_unchecked_rounded,
                                color: theme.textMuted.withValues(alpha: 0.6), size: 18),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _ModeTabButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool selected;
  final Color accent;
  final Color textPrimary;
  final Color textMuted;
  final VoidCallback onTap;

  const _ModeTabButton({
    required this.label,
    required this.icon,
    required this.selected,
    required this.accent,
    required this.textPrimary,
    required this.textMuted,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 10),
        decoration: BoxDecoration(
          color: selected ? accent.withValues(alpha: 0.16) : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected ? accent.withValues(alpha: 0.48) : Colors.transparent,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 15, color: selected ? accent : textMuted),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: ArgonTypography.fontFamily,
                  fontSize: 12,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected ? textPrimary : textMuted,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
