import 'package:flutter/material.dart';
import '../../../core/theme/argon_theme.dart';
import '../../../core/theme/argon_typography.dart';

/// Helper to parse a multi-artist string into primary and featured artist segments.
class ArtistSegments {
  final String primary;
  final List<String> featured;

  const ArtistSegments({required this.primary, required this.featured});

  static ArtistSegments parse(String raw) {
    if (raw.trim().isEmpty) {
      return const ArtistSegments(primary: '', featured: []);
    }

    // Split patterns for featured / collaborating artists:
    // "feat.", "ft.", "featuring", "with", "&", "x", ",", "/"
    final featRegex = RegExp(r'\s+(?:feat\.|ft\.|featuring|with)\s+', caseSensitive: false);
    final featMatch = featRegex.firstMatch(raw);

    if (featMatch != null) {
      final primaryPart = raw.substring(0, featMatch.start).trim();
      final featPart = raw.substring(featMatch.end).trim();
      final featList = featPart
          .split(RegExp(r'\s*(?:,|&|/|\bx\b)\s*', caseSensitive: false))
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty)
          .toList();
      return ArtistSegments(primary: primaryPart, featured: featList);
    }

    // Check for " & " or " / " or ", "
    if (raw.contains(' & ') || raw.contains(' / ') || raw.contains(', ')) {
      final parts = raw
          .split(RegExp(r'\s*(?:&|/|,)\s*'))
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty)
          .toList();
      if (parts.isNotEmpty) {
        return ArtistSegments(
          primary: parts.first,
          featured: parts.sublist(1),
        );
      }
    }

    return ArtistSegments(primary: raw.trim(), featured: const []);
  }
}

/// A text widget that displays the primary artist and all featured artists,
/// making each artist name individually clickable to navigate to their artist page.
class ClickableArtistText extends StatelessWidget {
  final String rawArtistString;
  final ValueChanged<String>? onArtistTap;
  final TextStyle? style;
  final int maxLines;
  final TextOverflow overflow;

  const ClickableArtistText({
    super.key,
    required this.rawArtistString,
    this.onArtistTap,
    this.style,
    this.maxLines = 1,
    this.overflow = TextOverflow.ellipsis,
  });

  @override
  Widget build(BuildContext context) {
    final theme = ArgonTheme.of(context);
    final segments = ArtistSegments.parse(rawArtistString);

    final defaultStyle = style ??
        TextStyle(
          fontFamily: ArgonTypography.fontFamily,
          fontSize: 12,
          color: theme.textSecondary,
        );

    final clickableStyle = defaultStyle.copyWith(
      color: theme.textPrimary,
      fontWeight: FontWeight.w600,
    );

    final widgets = <Widget>[];

    // Primary Artist
    if (segments.primary.isNotEmpty) {
      widgets.add(
        MouseRegion(
          cursor: onArtistTap != null ? SystemMouseCursors.click : SystemMouseCursors.basic,
          child: GestureDetector(
            onTap: onArtistTap != null ? () => onArtistTap!(segments.primary) : null,
            child: Text(
              segments.primary,
              style: onArtistTap != null ? clickableStyle : defaultStyle,
              maxLines: maxLines,
              overflow: overflow,
            ),
          ),
        ),
      );
    }

    // Featured Artists
    if (segments.featured.isNotEmpty) {
      widgets.add(
        Text(
          " feat. ",
          style: defaultStyle.copyWith(color: theme.textMuted),
        ),
      );

      for (int i = 0; i < segments.featured.length; i++) {
        final artist = segments.featured[i];
        if (i > 0) {
          widgets.add(
            Text(
              ", ",
              style: defaultStyle.copyWith(color: theme.textMuted),
            ),
          );
        }
        widgets.add(
          MouseRegion(
            cursor: onArtistTap != null ? SystemMouseCursors.click : SystemMouseCursors.basic,
            child: GestureDetector(
              onTap: onArtistTap != null ? () => onArtistTap!(artist) : null,
              child: Text(
                artist,
                style: onArtistTap != null ? clickableStyle : defaultStyle,
                maxLines: maxLines,
                overflow: overflow,
              ),
            ),
          ),
        );
      }
    }

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      physics: const NeverScrollableScrollPhysics(),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: widgets,
      ),
    );
  }
}
