import 'dart:async';
import 'package:flutter/material.dart';
import '../../../core/theme/argon_theme.dart';
import '../../../core/widgets/argon_artwork.dart';
import '../../../domain/cast/cast_service.dart';
import '../../controllers/player_controller.dart';

/// Sleek Chromecast & DLNA Sound System Cast Controller Sheet.
/// Provides real-time non-freezing progress bar, Next/Prev/Play/Pause/Volume controls,
/// automatic multi-track queue advancement, and manual IP receiver pairing.
class CastControllerSheet extends StatefulWidget {
  final PlayerController controller;

  const CastControllerSheet({super.key, required this.controller});

  static Future<void> show(BuildContext context, PlayerController controller) {
    CastService.instance.attachPlayerHooks(
      repository: controller.repository,
      onPauseLocalPlayback: () => controller.pause(),
      onRequestNextTrack: () async {
        final q = controller.queue;
        final nextIdx = controller.queueIndex + 1;
        if (nextIdx >= 0 && nextIdx < q.length) {
          return q[nextIdx];
        }
        return null;
      },
      onRequestPreviousTrack: () async {
        final q = controller.queue;
        final prevIdx = controller.queueIndex - 1;
        if (prevIdx >= 0 && prevIdx < q.length) {
          return q[prevIdx];
        }
        return null;
      },
    );
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => CastControllerSheet(controller: controller),
    );
  }

  @override
  State<CastControllerSheet> createState() => _CastControllerSheetState();
}

class _CastControllerSheetState extends State<CastControllerSheet> {
  final _cast = CastService.instance;
  final _ipCtrl = TextEditingController();
  double? _dragPosMs;
  bool _showManualIp = false;

  @override
  void initState() {
    super.initState();
    unawaited(_cast.discoverDevices());
  }

  @override
  void dispose() {
    _ipCtrl.dispose();
    super.dispose();
  }

  String _fmt(int ms) {
    final s = (ms / 1000).floor().clamp(0, 359999);
    final m = s ~/ 60;
    final rem = s % 60;
    return '$m:${rem.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final theme = ArgonTheme.of(context);
    return ListenableBuilder(
      listenable: _cast,
      builder: (context, _) {
        final connected = _cast.connectedDevice;
        final track = _cast.castingTrack ?? widget.controller.currentTrack;
        final durMs = _cast.durationMs > 0 ? _cast.durationMs : (track?.durationMs ?? 1);
        final posMs = (_dragPosMs ?? _cast.positionMs.toDouble()).clamp(0.0, durMs.toDouble());

        return Container(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.82,
          ),
          decoration: BoxDecoration(
            color: theme.surfaceElevated,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
            border: Border.all(color: theme.borderLight.withValues(alpha: 0.45)),
          ),
          padding: EdgeInsets.fromLTRB(
            20,
            12,
            20,
            20 + MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 16),
                    decoration: BoxDecoration(
                      color: theme.textSecondary.withValues(alpha: 0.35),
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ),
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: theme.accent.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Icon(
                        connected != null ? Icons.cast_connected_rounded : Icons.cast_rounded,
                        color: theme.accent,
                        size: 22,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            connected != null ? 'Casting to ${connected.name}' : 'Cast to Sound System',
                            style: TextStyle(
                              color: theme.textPrimary,
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            connected != null
                                ? '${connected.model} • Keep-Alive & Auto-Queue Active'
                                : 'Chromecast, Google Home & DLNA/UPnP Speakers',
                            style: TextStyle(
                              color: theme.textSecondary,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Rescan network',
                      onPressed: _cast.isScanning ? null : () => _cast.discoverDevices(),
                      icon: _cast.isScanning
                          ? SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2, color: theme.accent),
                            )
                          : Icon(Icons.refresh_rounded, color: theme.textSecondary),
                    ),
                  ],
                ),
                if (_cast.lastError != null) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.redAccent.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: Colors.redAccent.withValues(alpha: 0.35)),
                    ),
                    child: Text(
                      _cast.lastError!,
                      style: const TextStyle(color: Colors.redAccent, fontSize: 12.5),
                    ),
                  ),
                ],
                if (connected != null && track != null) ...[
                  const SizedBox(height: 18),
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: theme.surfaceCard.withValues(alpha: 0.72),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: theme.borderLight.withValues(alpha: 0.4)),
                    ),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            ArgonArtworkImage(
                              url: track.coverUrl,
                              width: 56,
                              height: 56,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    track.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: theme.textPrimary,
                                      fontSize: 15,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    track.artistName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(color: theme.textSecondary, fontSize: 13),
                                  ),
                                ],
                              ),
                            ),
                            if (_cast.isBuffering)
                              SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(strokeWidth: 2, color: theme.accent),
                              ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        SliderTheme(
                          data: SliderTheme.of(context).copyWith(
                            trackHeight: 4,
                            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                            activeTrackColor: theme.accent,
                            inactiveTrackColor: theme.textSecondary.withValues(alpha: 0.25),
                            thumbColor: theme.accent,
                          ),
                          child: Slider(
                            value: posMs,
                            min: 0,
                            max: durMs > 0 ? durMs.toDouble() : 1.0,
                            onChanged: (v) => setState(() => _dragPosMs = v),
                            onChangeEnd: (v) {
                              setState(() => _dragPosMs = null);
                              unawaited(_cast.seek(v.round()));
                            },
                          ),
                        ),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(_fmt(posMs.round()), style: TextStyle(color: theme.textSecondary, fontSize: 11.5)),
                            Text(_fmt(durMs), style: TextStyle(color: theme.textSecondary, fontSize: 11.5)),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            IconButton(
                              onPressed: () => unawaited(_cast.previousTrack()),
                              icon: Icon(Icons.skip_previous_rounded, color: theme.textPrimary, size: 30),
                            ),
                            const SizedBox(width: 14),
                            FilledButton(
                              style: FilledButton.styleFrom(
                                backgroundColor: theme.accent,
                                shape: const CircleBorder(),
                                padding: const EdgeInsets.all(14),
                              ),
                              onPressed: () => unawaited(_cast.togglePlayPause()),
                              child: Icon(
                                _cast.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                                color: Colors.black,
                                size: 28,
                              ),
                            ),
                            const SizedBox(width: 14),
                            IconButton(
                              onPressed: () => unawaited(_cast.nextTrack()),
                              icon: Icon(Icons.skip_next_rounded, color: theme.textPrimary, size: 30),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Icon(Icons.volume_down_rounded, color: theme.textSecondary, size: 18),
                            Expanded(
                              child: Slider(
                                value: _cast.volume,
                                activeColor: theme.accent,
                                onChanged: (v) => unawaited(_cast.setVolume(v)),
                              ),
                            ),
                            Icon(Icons.volume_up_rounded, color: theme.textSecondary, size: 18),
                          ],
                        ),
                        const SizedBox(height: 8),
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            onPressed: () => unawaited(_cast.disconnect()),
                            icon: const Icon(Icons.cast_connected_rounded, size: 18),
                            label: const Text('Stop Casting'),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Available Receivers',
                      style: TextStyle(
                        color: theme.textPrimary,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    TextButton.icon(
                      onPressed: () => setState(() => _showManualIp = !_showManualIp),
                      icon: const Icon(Icons.add_link_rounded, size: 16),
                      label: const Text('Add IP'),
                    ),
                  ],
                ),
                if (_showManualIp) ...[
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _ipCtrl,
                          style: TextStyle(color: theme.textPrimary, fontSize: 13.5),
                          decoration: InputDecoration(
                            hintText: 'e.g. 192.168.1.42',
                            hintStyle: TextStyle(color: theme.textSecondary),
                            filled: true,
                            fillColor: theme.surfaceCard,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: BorderSide(color: theme.borderLight),
                            ),
                            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        onPressed: () {
                          final ip = _ipCtrl.text.trim();
                          if (ip.isEmpty) return;
                          final dev = _cast.addManualDevice(ip);
                          _ipCtrl.clear();
                          setState(() => _showManualIp = false);
                          unawaited(_cast.connect(
                            dev,
                            initialTrack: widget.controller.currentTrack,
                            startPositionMs: widget.controller.positionMs,
                          ));
                        },
                        child: const Text('Connect'),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 8),
                if (_cast.discoveredDevices.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 18),
                    child: Text(
                      _cast.statusMessage ?? 'Scanning local Wi-Fi...',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: theme.textSecondary, fontSize: 13),
                    ),
                  )
                else
                  ..._cast.discoveredDevices.map((dev) {
                    final isCurrent = connected?.id == dev.id;
                    return ListTile(
                      contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      tileColor: isCurrent ? theme.accent.withValues(alpha: 0.12) : null,
                      leading: Icon(
                        dev.protocol == CastDeviceProtocol.chromecast
                            ? Icons.cast_rounded
                            : Icons.speaker_group_rounded,
                        color: isCurrent ? theme.accent : theme.textSecondary,
                      ),
                      title: Text(
                        dev.name,
                        style: TextStyle(
                          color: theme.textPrimary,
                          fontWeight: FontWeight.w600,
                          fontSize: 14,
                        ),
                      ),
                      subtitle: Text(
                        '${dev.model} • ${dev.host}',
                        style: TextStyle(color: theme.textSecondary, fontSize: 12),
                      ),
                      trailing: isCurrent
                          ? Icon(Icons.check_circle_rounded, color: theme.accent)
                          : Icon(Icons.chevron_right_rounded, color: theme.textSecondary),
                      onTap: () => unawaited(_cast.connect(
                        dev,
                        initialTrack: widget.controller.currentTrack,
                        startPositionMs: widget.controller.positionMs,
                      )),
                    );
                  }),
              ],
            ),
          ),
        );
      },
    );
  }
}
