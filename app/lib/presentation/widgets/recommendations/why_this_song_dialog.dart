import 'package:flutter/material.dart';
import '../../../core/theme/argon_theme.dart';
import '../../../core/theme/argon_typography.dart';
import '../../../core/widgets/glass_container.dart';
import '../../../domain/models/music_models.dart';
import '../../controllers/player_controller.dart';

void showWhyThisSongDialog({
  required BuildContext context,
  required Track track,
  required PlayerController controller,
  String? customReason,
}) {
  showDialog(
    context: context,
    builder: (ctx) => _WhyThisSongDialog(
      track: track,
      controller: controller,
      customReason: customReason,
    ),
  );
}

class _WhyThisSongDialog extends StatelessWidget {
  final Track track;
  final PlayerController controller;
  final String? customReason;

  const _WhyThisSongDialog({
    required this.track,
    required this.controller,
    this.customReason,
  });

  @override
  Widget build(BuildContext context) {
    final theme = ArgonTheme.of(context);
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 40),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: GlassContainer(
          borderRadius: ArgonRadii.radiusXl,
          padding: const EdgeInsets.all(20),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Header
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: theme.accentGradient,
                    ),
                    child: Icon(
                      Icons.auto_awesome_rounded,
                      color: theme.playButtonForeground,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      "Why this song was recommended",
                      style: TextStyle(
                        color: theme.textPrimary,
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: Icon(Icons.close_rounded, color: theme.textSecondary),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 20),

              // Track metadata card
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: theme.surfaceElevated.withValues(alpha: 0.45),
                  borderRadius: ArgonRadii.radiusMd,
                  border: Border.all(color: theme.borderSubtle),
                ),
                child: Row(
                  children: [
                    ClipRRect(
                      borderRadius: ArgonRadii.radiusSm,
                      child: Container(
                        width: 52,
                        height: 52,
                        decoration: BoxDecoration(
                          gradient: track.isLossless
                              ? theme.accentGradient
                              : const LinearGradient(colors: [Color(0xFF7209B7), Color(0xFF3A0CA3)]),
                        ),
                        child: track.coverUrl != null
                            ? Image.network(
                                track.coverUrl!,
                                fit: BoxFit.cover,
                                cacheWidth: 100,
                                cacheHeight: 100,
                                errorBuilder: (context, error, stackTrace) => Icon(Icons.music_note_rounded, color: theme.textPrimary),
                              )
                            : Icon(Icons.music_note_rounded, color: theme.textPrimary),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            track.title,
                            style: TextStyle(
                              color: theme.textPrimary,
                              fontWeight: FontWeight.w600,
                              fontSize: 15,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 3),
                          Text(
                            track.artistName,
                            style: TextStyle(
                              color: theme.accent,
                              fontSize: 13,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    if (track.isLossless)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: theme.accent.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(color: theme.accent.withValues(alpha: 0.4)),
                        ),
                        child: Text(
                          "FLAC",
                          style: TextStyle(
                            color: theme.accent,
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 20),

              // Attribution reasoning
              _buildReasonBullet(
                theme: theme,
                icon: Icons.psychology_rounded,
                title: "Personalized Signal Match",
                description: customReason ??
                    "Selected based on your repeat listening history and positive completion affinity with ${track.artistName}.",
              ),
              const SizedBox(height: 12),
              _buildReasonBullet(
                theme: theme,
                icon: Icons.equalizer_rounded,
                title: "Acoustic Similarity",
                description:
                    "Shares melodic progression, tempo, and dynamic range with your high-dwell favorites.",
              ),
              const SizedBox(height: 12),
              _buildReasonBullet(
                theme: theme,
                icon: Icons.tune_rounded,
                title: "Diversification Filter",
                description:
                    "Passed Maximal Marginal Relevance (MMR) exploration to keep your playlist fresh without artist clustering.",
              ),
              const SizedBox(height: 24),

              // Actions
              Wrap(
                alignment: WrapAlignment.end,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 8,
                children: [
                  TextButton.icon(
                    icon: Icon(Icons.thumb_down_outlined, size: 16, color: theme.textSecondary),
                    label: Text(
                      "Not interested",
                      style: TextStyle(color: theme.textSecondary, fontSize: 13),
                    ),
                    onPressed: () async {
                      await controller.dislikeTrack(track);
                      if (context.mounted) {
                        Navigator.of(context).pop();
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text("We won't recommend \"${track.title}\" again"),
                            duration: const Duration(seconds: 3),
                          ),
                        );
                      }
                    },
                  ),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: theme.accent,
                      foregroundColor: theme.playButtonForeground,
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                      shape: RoundedRectangleBorder(borderRadius: ArgonRadii.radiusPill),
                    ),
                    icon: const Icon(Icons.radio_rounded, size: 18),
                    label: const Text("Start Radio", style: TextStyle(fontWeight: FontWeight.bold)),
                    onPressed: () {
                      controller.startSmartRadio(track);
                      Navigator.of(context).pop();
                    },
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

  Widget _buildReasonBullet({
    required ArgonThemeData theme,
    required IconData icon,
    required String title,
    required String description,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18, color: theme.accent),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  color: theme.textPrimary,
                  fontWeight: FontWeight.w600,
                  fontSize: 13,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                description,
                style: TextStyle(
                  color: theme.textSecondary,
                  fontSize: 12,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
