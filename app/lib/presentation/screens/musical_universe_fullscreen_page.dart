import 'package:flutter/material.dart';

import '../../core/theme/argon_theme.dart';
import '../../core/widgets/glass_container.dart';
import '../../domain/models/music_models.dart';
import '../controllers/player_controller.dart';
import '../widgets/universe/musical_universe_widget.dart';

/// Fullscreen Immersive Voyage Page for the Musical Universe
class MusicalUniverseFullscreenPage extends StatelessWidget {
  final Track track;
  final PlayerController controller;

  const MusicalUniverseFullscreenPage({
    super.key,
    required this.track,
    required this.controller,
  });

  @override
  Widget build(BuildContext context) {
    final theme = ArgonTheme.of(context);

    return Scaffold(
      backgroundColor: theme.background,
      body: SafeArea(
        child: Stack(
          children: [
            // Fullscreen Musical Universe Widget
            Positioned.fill(
              child: MusicalUniverseWidget(
                track: track,
                controller: controller,
                isFullscreen: true,
              ),
            ),

            // Top Header Bar
            Positioned(
              top: 12,
              left: 16,
              right: 16,
              child: Row(
                children: [
                  GlassContainer(
                    borderRadius: BorderRadius.circular(14),
                    padding: const EdgeInsets.all(8),
                    child: InkWell(
                      onTap: () => Navigator.of(context).pop(),
                      borderRadius: BorderRadius.circular(10),
                      child: Icon(Icons.arrow_back_rounded, color: theme.textPrimary, size: 20),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(Icons.auto_awesome_rounded, size: 14, color: theme.accent),
                            const SizedBox(width: 6),
                            Text(
                              'MUSICAL UNIVERSE',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 1.2,
                                color: theme.accent,
                              ),
                            ),
                          ],
                        ),
                        Text(
                          track.title,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                            color: theme.textPrimary,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  GlassContainer(
                    borderRadius: BorderRadius.circular(14),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.touch_app_rounded, size: 13, color: theme.textSecondary),
                        const SizedBox(width: 4),
                        Text(
                          'Pinch to Zoom • Tap to Travel',
                          style: TextStyle(fontSize: 10, color: theme.textSecondary),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
