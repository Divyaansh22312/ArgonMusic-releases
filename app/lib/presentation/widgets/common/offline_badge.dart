import 'package:flutter/material.dart';

import '../../../core/theme/argon_colors.dart';
import '../../../domain/downloads/download_manager.dart';

/// A reactive badge that displays an offline indicator when a track is downloaded.
class OfflineBadge extends StatelessWidget {
  final String trackId;
  final double size;
  final EdgeInsetsGeometry padding;

  const OfflineBadge({
    super.key,
    required this.trackId,
    this.size = 13.0,
    this.padding = const EdgeInsets.only(left: 6.0),
  });

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: DownloadManager.instance,
      builder: (context, _) {
        if (!DownloadManager.instance.isDownloaded(trackId)) {
          return const SizedBox.shrink();
        }

        return Padding(
          padding: padding,
          child: Tooltip(
            message: "Downloaded (Offline ready)",
            child: Container(
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                color: ArgonColors.argonCyan.withValues(alpha: 0.15),
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.download_done_rounded,
                size: size,
                color: ArgonColors.argonCyan,
              ),
            ),
          ),
        );
      },
    );
  }
}
