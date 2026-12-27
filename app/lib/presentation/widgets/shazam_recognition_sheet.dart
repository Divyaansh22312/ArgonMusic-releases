import 'dart:async';
import 'package:flutter/material.dart';
import '../../core/settings/app_settings.dart';
import '../../core/services/system_integration_service.dart';
import '../../core/theme/argon_theme.dart';
import '../../core/widgets/argon_artwork.dart';
import '../../core/widgets/glass_container.dart';
import '../../domain/models/music_models.dart';
import '../../domain/search/shazam_recognition_service.dart';
import '../controllers/player_controller.dart';

/// Animated Shazam-style Song Recognition sheet supporting Android & Windows microphone capture.
class ShazamRecognitionSheet extends StatefulWidget {
  final PlayerController controller;

  const ShazamRecognitionSheet({super.key, required this.controller});

  static Future<void> show(BuildContext context, {required PlayerController controller}) {
    return showDialog<void>(
      context: context,
      builder: (_) => ShazamRecognitionSheet(controller: controller),
    );
  }

  @override
  State<ShazamRecognitionSheet> createState() => _ShazamRecognitionSheetState();
}

class _ShazamRecognitionSheetState extends State<ShazamRecognitionSheet>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulseCtrl;
  bool _listening = true;
  bool _showTokenEditor = false;
  ShazamRecognitionResponse? _response;
  final TextEditingController _tokenCtrl = TextEditingController(text: AppSettings().auddApiToken);
  final TextEditingController _endpointCtrl = TextEditingController(text: AppSettings().recognitionEndpoint);

  @override
  void initState() {
    super.initState();
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    )..repeat(reverse: true);
    unawaited(_startListening());
  }

  @override
  void dispose() {
    _pulseCtrl.dispose();
    _tokenCtrl.dispose();
    _endpointCtrl.dispose();
    SystemIntegrationService.instance.stopHumCapture();
    super.dispose();
  }

  Future<void> _startListening() async {
    setState(() {
      _listening = true;
      _response = null;
    });

    final perms = await SystemIntegrationService.instance.requestPermissions(includeMic: true);
    if (!mounted) return;
    if (perms['mic'] != true) {
      setState(() {
        _listening = false;
        _response = const ShazamRecognitionResponse(
          telemetry: ShazamAcousticTelemetry(
            rmsLevel: 0,
            constellationHashCount: 0,
            estimatedBpm: 0,
            hasAudibleSignal: false,
          ),
          statusMessage: 'Microphone permission denied or no mic found on this device.',
        );
      });
      return;
    }

    final Map<String, Track> deduped = {};
    for (final t in widget.controller.queue) {
      deduped[t.id] = t;
    }
    try {
      final liked = await widget.controller.database.getAllLikedTracks();
      for (final l in liked) {
        deduped.putIfAbsent(
          l.trackId,
          () => Track(
            id: l.trackId,
            title: l.title,
            artistName: l.artistName,
            albumName: l.albumName,
            coverUrl: l.coverUrl,
            durationMs: l.durationMs,
            sourceProviderId: l.sourceProviderId,
          ),
        );
      }
      final history = await widget.controller.database.getAllListeningHistory();
      for (final h in history.take(150)) {
        deduped.putIfAbsent(
          h.trackId,
          () => Track(
            id: h.trackId,
            title: h.title,
            artistName: h.artistName,
            albumName: h.albumName ?? '',
            coverUrl: h.coverUrl,
            durationMs: h.durationMs,
            sourceProviderId: 'youtube',
          ),
        );
      }
    } catch (_) {}

    final res = await ShazamRecognitionService.instance.captureAndIdentify(
      db: widget.controller.database,
      repository: widget.controller.repository,
      libraryTracks: deduped.values.toList(),
      durationMs: 5500,
    );
    if (!mounted) return;
    setState(() {
      _listening = false;
      _response = res;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = ArgonTheme.of(context);
    final resp = _response;
    final best = resp?.bestMatch;

    return Dialog(
      backgroundColor: Colors.transparent,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: GlassContainer(
          borderRadius: BorderRadius.circular(24),
          padding: const EdgeInsets.all(22),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Icon(Icons.radar_rounded, color: theme.accent, size: 24),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Shazam Music Recognition',
                            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: theme.textPrimary),
                          ),
                          Text(
                            'Constellation Peak + Cloud Acoustic Match',
                            style: TextStyle(fontSize: 11, color: theme.textMuted),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Configure recognition token / server',
                      icon: Icon(Icons.tune_rounded, size: 19, color: theme.textSecondary),
                      onPressed: () => setState(() => _showTokenEditor = !_showTokenEditor),
                    ),
                    IconButton(
                      icon: Icon(Icons.close_rounded, color: theme.textMuted),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
                const SizedBox(height: 16),

                if (_listening) ...[
                  AnimatedBuilder(
                    animation: _pulseCtrl,
                    builder: (context, child) {
                      final scale = 0.92 + (_pulseCtrl.value * 0.22);
                      return Transform.scale(
                        scale: scale,
                        child: Container(
                          width: 96,
                          height: 96,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: theme.accent.withValues(alpha: 0.16),
                            border: Border.all(
                              color: theme.accent.withValues(alpha: 0.65),
                              width: 2.5,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: theme.accent.withValues(alpha: 0.28 * _pulseCtrl.value),
                                blurRadius: 28,
                                spreadRadius: 6,
                              ),
                            ],
                          ),
                          child: Icon(Icons.graphic_eq_rounded, color: theme.accent, size: 42),
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Listening for music around you...',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: theme.textPrimary),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Hold mic near speaker for ~5 seconds',
                    style: TextStyle(fontSize: 12, color: theme.textSecondary),
                  ),
                ] else if (best != null) ...[
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: theme.accent.withValues(alpha: 0.10),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: theme.accent.withValues(alpha: 0.35)),
                    ),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            ArgonArtworkImage(
                              url: best.track.coverUrl,
                              width: 64,
                              height: 64,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: theme.accent.withValues(alpha: 0.2),
                                      borderRadius: BorderRadius.circular(5),
                                    ),
                                    child: Text(
                                      '${(best.confidence * 100).round()}% MATCH • ${best.sourceLabel.toUpperCase()}',
                                      style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, color: theme.accent),
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    best.track.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: theme.textPrimary),
                                  ),
                                  Text(
                                    best.track.artistName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(fontSize: 13, color: theme.textSecondary),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: ElevatedButton.icon(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: theme.accent,
                                  foregroundColor: theme.playButtonForeground,
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                ),
                                icon: const Icon(Icons.play_arrow_rounded, size: 18),
                                label: const Text('Play Track'),
                                onPressed: () {
                                  Navigator.of(context).pop();
                                  widget.controller.playTrackItem(best.track);
                                },
                              ),
                            ),
                            const SizedBox(width: 8),
                            OutlinedButton.icon(
                              icon: const Icon(Icons.queue_music_rounded, size: 17),
                              label: const Text('Queue'),
                              onPressed: () {
                                widget.controller.addToQueue(best.track);
                                Navigator.of(context).pop();
                              },
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ] else if (resp != null) ...[
                  Icon(Icons.music_off_rounded, size: 40, color: theme.textMuted),
                  const SizedBox(height: 10),
                  Text(
                    resp.statusMessage,
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 13, color: theme.textSecondary, height: 1.35),
                  ),
                ],

                if (!_listening && resp != null && resp.telemetry.constellationHashCount > 0) ...[
                  const SizedBox(height: 10),
                  Text(
                    'Telemetry: ${resp.telemetry.constellationHashCount} constellation hashes'
                    '${resp.telemetry.estimatedBpm > 0 ? ' • ~${resp.telemetry.estimatedBpm.round()} BPM' : ''}',
                    style: TextStyle(fontSize: 11, color: theme.textMuted),
                  ),
                ],

                if (_showTokenEditor) ...[
                  const SizedBox(height: 14),
                  TextField(
                    controller: _tokenCtrl,
                    decoration: const InputDecoration(
                      labelText: 'AudD API Token (optional for global Shazam lookup)',
                      isDense: true,
                    ),
                    onChanged: (v) => AppSettings().setAuddApiToken(v),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _endpointCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Custom Recognition Webhook URL (optional)',
                      hintText: 'https://your-shazam-recognizer.example/recognize',
                      isDense: true,
                    ),
                    onChanged: (v) => AppSettings().setRecognitionEndpoint(v),
                  ),
                ],

                if (!_listening) ...[
                  const SizedBox(height: 16),
                  OutlinedButton.icon(
                    onPressed: _startListening,
                    icon: const Icon(Icons.refresh_rounded, size: 17),
                    label: const Text('Listen Again'),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
