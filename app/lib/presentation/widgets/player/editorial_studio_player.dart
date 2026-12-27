import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart' hide RepeatMode;

import '../../../core/settings/app_settings.dart';
import '../../../core/theme/argon_motion.dart';
import '../../../core/theme/argon_theme.dart';
import '../../../core/theme/argon_typography.dart';
import '../../../core/widgets/argon_artwork.dart';
import '../../../core/widgets/argon_motion_widgets.dart';
import '../../../core/widgets/argon_shell_backdrop.dart';
import '../../../domain/models/music_models.dart';
import '../../../src/rust/signal_path.dart';
import '../../controllers/player_controller.dart';
import '../../screens/constellation_ambient_screen.dart';
import '../lyrics/synced_lyrics_view.dart';
import 'audio_device_picker_sheet.dart';
import 'clickable_artist_text.dart';
import 'argon_now_playing_styles.dart';

/// Editorial Studio Now-Playing UI (v3.9.30 Craft Redesign):
/// Quiet gallery-grade framing, genuine cover-art pigment atmosphere, expressive
/// editorial serif + sans hierarchy, live sliding lyric preview, precision
/// scrubber, tactile circular transport, and interactive spring drag-to-dismiss.
class EditorialStudioNowPlaying extends StatefulWidget {
  final PlayerController controller;
  final Track? track;
  final bool isLive;
  final bool showMusicVideo;
  final bool showLyrics;
  final bool hasMusicVideo;
  final Widget? musicVideoBuilder;
  final VoidCallback onClose;
  final VoidCallback onToggleLyrics;
  final VoidCallback onToggleVideo;
  final VoidCallback onOpenMoreActions;
  final VoidCallback onOpenSignalPath;
  final VoidCallback? onOpenQueue;
  final VoidCallback? onOpenStylePicker;
  final ValueChanged<dynamic>? onOpenDetail;

  const EditorialStudioNowPlaying({
    super.key,
    required this.controller,
    required this.track,
    required this.isLive,
    required this.showMusicVideo,
    required this.showLyrics,
    required this.hasMusicVideo,
    this.musicVideoBuilder,
    required this.onClose,
    required this.onToggleLyrics,
    required this.onToggleVideo,
    required this.onOpenMoreActions,
    required this.onOpenSignalPath,
    this.onOpenQueue,
    this.onOpenStylePicker,
    this.onOpenDetail,
  });

  @override
  State<EditorialStudioNowPlaying> createState() =>
      _EditorialStudioNowPlayingState();
}

class _EditorialStudioNowPlayingState extends State<EditorialStudioNowPlaying> {
  String? _lastExtractedUrl;

  @override
  void initState() {
    super.initState();
    _primeCoverPigment(widget.track?.coverUrl);
  }

  @override
  void didUpdateWidget(EditorialStudioNowPlaying oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.track?.coverUrl != widget.track?.coverUrl) {
      _primeCoverPigment(widget.track?.coverUrl);
    }
  }

  void _primeCoverPigment(String? url) {
    if (url == null || url.trim().isEmpty || url == _lastExtractedUrl) return;
    _lastExtractedUrl = url;
    unawaited(ArtworkColorExtractor.extract(url));
  }

  String _fmtMs(int ms) {
    final sec = (ms / 1000).floor().clamp(0, 86400);
    final m = sec ~/ 60;
    final s = sec % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final theme = ArgonTheme.of(context);
    final track = widget.track;
    final sp = widget.controller.currentSignalPath;
    final queueNum = (widget.controller.queueIndex + 1).clamp(1, 999);
    final queueLen = math.max(queueNum, widget.controller.queue.length);
    final isFestiveOrRoyal = theme.themeId == 'argon_festive' ||
        theme.themeId == 'royal_aurum';
    final reduceMotion = AppSettings().reduceMotion;

    return ValueListenableBuilder<int>(
      valueListenable: ArtworkColorExtractor.colorVersionNotifier,
      builder: (context, _, __) {
        final pigment = ArtworkColorExtractor.peekCached(track?.coverUrl);
        final canvasBase = theme.background;
        final inkPrimary = theme.textPrimary;
        final inkSecondary = theme.textSecondary;
        final inkMuted = theme.textMuted;
        final subtleRule = theme.borderLight.withValues(
          alpha: theme.isLight ? 0.24 : 0.18,
        );
        final accent = pigment != null
            ? (Color.lerp(theme.accent, pigment, theme.isLight ? 0.28 : 0.35) ??
                theme.accent)
            : theme.accent;

        final washColor = pigment ?? theme.albumGlowColor;
        final washAlpha = theme.isLight ? 0.08 : 0.14;

        return ArgonSpringDismissWrapper(
          onDismiss: widget.onClose,
          onSwipeUp: widget.showLyrics ? null : widget.onToggleLyrics,
          onSwipeLeft: widget.controller.next,
          onSwipeRight: widget.controller.previous,
          child: Material(
            key: const Key('editorial_studio_now_playing'),
            color: canvasBase,
            child: Stack(
              fit: StackFit.expand,
              children: [
                // Subtle real cover-art atmospheric pigment wash (soft, gallery-lit)
                Positioned.fill(
                  child: AnimatedContainer(
                    duration: ArgonMotion.getDuration(
                      const Duration(milliseconds: 520),
                      reduceMotion,
                    ),
                    curve: ArgonMotion.smooth,
                    decoration: BoxDecoration(
                      gradient: RadialGradient(
                        center: const Alignment(-0.35, -0.55),
                        radius: 1.35,
                        colors: [
                          washColor.withValues(alpha: washAlpha),
                          washColor.withValues(alpha: washAlpha * 0.32),
                          canvasBase,
                        ],
                        stops: const [0.0, 0.48, 1.0],
                      ),
                    ),
                  ),
                ),

                if (isFestiveOrRoyal)
                  const Positioned.fill(
                    child: ThemeAmbientParticleOverlay(),
                  ),

                SafeArea(
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final isWide = constraints.maxWidth >= 860;
                      final isNarrow = constraints.maxWidth < 520;
                      return Column(
                        children: [
                          _buildHeader(
                            context: context,
                            theme: theme,
                            isNarrow: isNarrow,
                            queueNum: queueNum,
                            queueLen: queueLen,
                            inkPrimary: inkPrimary,
                            inkMuted: inkMuted,
                            accent: accent,
                            subtleRule: subtleRule,
                          ),
                          Expanded(
                            child: isWide
                                ? _buildDesktopBody(
                                    context: context,
                                    constraints: constraints,
                                    theme: theme,
                                    track: track,
                                    sp: sp,
                                    pigment: pigment,
                                    inkPrimary: inkPrimary,
                                    inkSecondary: inkSecondary,
                                    inkMuted: inkMuted,
                                    subtleRule: subtleRule,
                                    accent: accent,
                                  )
                                : _buildMobileBody(
                                    context: context,
                                    theme: theme,
                                    track: track,
                                    sp: sp,
                                    pigment: pigment,
                                    inkPrimary: inkPrimary,
                                    inkSecondary: inkSecondary,
                                    inkMuted: inkMuted,
                                    subtleRule: subtleRule,
                                    accent: accent,
                                  ),
                          ),
                        ],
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

  Widget _buildHeader({
    required BuildContext context,
    required ArgonThemeData theme,
    required bool isNarrow,
    required int queueNum,
    required int queueLen,
    required Color inkPrimary,
    required Color inkMuted,
    required Color accent,
    required Color subtleRule,
  }) {
    final contextTitle = widget.controller.displayContextTitle;
    final showContextTitle = !isNarrow &&
        contextTitle.isNotEmpty &&
        contextTitle != 'Now Playing';

    return Padding(
      padding: EdgeInsets.fromLTRB(
        isNarrow ? 10 : 24,
        isNarrow ? 6 : 12,
        isNarrow ? 10 : 24,
        isNarrow ? 4 : 8,
      ),
      child: Row(
        children: [
          PressableScale(
            onPressed: widget.onClose,
            scaleDown: 0.90,
            child: Tooltip(
              message: 'Close',
              child: Container(
                width: isNarrow ? 34 : 38,
                height: isNarrow ? 34 : 38,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: inkPrimary.withValues(alpha: theme.isLight ? 0.05 : 0.07),
                ),
                child: Icon(
                  Icons.keyboard_arrow_down_rounded,
                  color: inkPrimary,
                  size: isNarrow ? 22 : 24,
                ),
              ),
            ),
          ),
          SizedBox(width: isNarrow ? 6 : 14),
          if (!isNarrow)
            Flexible(
              flex: 2,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'ARGON STUDIO',
                        style: ArgonTypography.caption.copyWith(
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 1.2,
                          color: inkMuted,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '${queueNum.toString().padLeft(2, '0')} / ${queueLen.toString().padLeft(2, '0')}',
                        style: ArgonTypography.timecode.copyWith(
                          fontSize: 10.5,
                          color: inkMuted.withValues(alpha: 0.8),
                        ),
                      ),
                    ],
                  ),
                  if (showContextTitle)
                    Text(
                      contextTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: ArgonTypography.fontFamily,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: inkPrimary,
                      ),
                    ),
                ],
              ),
            ),
          if (!isNarrow) const Spacer(),
          // Quiet segmented view switch (scale-safe on 360px phones)
          if (isNarrow)
            Expanded(
              child: Center(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: _buildModeSwitchRow(
                    theme: theme,
                    isNarrow: true,
                    inkPrimary: inkPrimary,
                    inkMuted: inkMuted,
                    subtleRule: subtleRule,
                  ),
                ),
              ),
            )
          else
            _buildModeSwitchRow(
              theme: theme,
              isNarrow: false,
              inkPrimary: inkPrimary,
              inkMuted: inkMuted,
              subtleRule: subtleRule,
            ),
          SizedBox(width: isNarrow ? 4 : 10),
          if (!isNarrow)
            IconButton(
              tooltip: 'Audio Output Device',
              icon: Icon(
                Icons.speaker_group_outlined,
                color: widget.controller.pendingAudioDeviceId.isNotEmpty
                    ? theme.warning
                    : inkMuted,
                size: 19,
              ),
              onPressed: () => AudioOutputDeviceSheet.show(
                context,
                controller: widget.controller,
              ),
            ),
          IconButton(
            tooltip: 'Ambient Display',
            visualDensity:
                isNarrow ? VisualDensity.compact : VisualDensity.standard,
            padding: isNarrow ? EdgeInsets.zero : null,
            constraints: isNarrow
                ? const BoxConstraints.tightFor(width: 32, height: 32)
                : null,
            icon: Icon(
              Icons.blur_on_rounded,
              color: inkMuted,
              size: isNarrow ? 18 : 20,
            ),
            onPressed: () => ConstellationAmbientScreen.show(
              context,
              widget.controller,
            ),
          ),
          IconButton(
            tooltip: 'More Options',
            visualDensity:
                isNarrow ? VisualDensity.compact : VisualDensity.standard,
            padding: isNarrow ? EdgeInsets.zero : null,
            constraints: isNarrow
                ? const BoxConstraints.tightFor(width: 32, height: 32)
                : null,
            icon: Icon(
              Icons.more_horiz_rounded,
              color: inkPrimary,
              size: isNarrow ? 19 : 22,
            ),
            onPressed: widget.onOpenMoreActions,
          ),
        ],
      ),
    );
  }

  Widget _buildModeSwitchRow({
    required ArgonThemeData theme,
    required bool isNarrow,
    required Color inkPrimary,
    required Color inkMuted,
    required Color subtleRule,
  }) {
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: inkPrimary.withValues(alpha: theme.isLight ? 0.05 : 0.07),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: subtleRule, width: 0.7),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _StudioModePill(
            label: 'Cover',
            compact: isNarrow,
            active: !widget.showLyrics && !widget.showMusicVideo,
            ink: inkPrimary,
            muted: inkMuted,
            surface: theme.surfaceElevated,
            isLight: theme.isLight,
            onTap: () {
              if (widget.showLyrics) widget.onToggleLyrics();
              if (widget.showMusicVideo) widget.onToggleVideo();
            },
          ),
          _StudioModePill(
            label: 'Lyrics',
            compact: isNarrow,
            active: widget.showLyrics,
            ink: inkPrimary,
            muted: inkMuted,
            surface: theme.surfaceElevated,
            isLight: theme.isLight,
            onTap: widget.onToggleLyrics,
          ),
          if (widget.hasMusicVideo)
            _StudioModePill(
              label: 'Video',
              compact: isNarrow,
              active: widget.showMusicVideo,
              ink: inkPrimary,
              muted: inkMuted,
              surface: theme.surfaceElevated,
              isLight: theme.isLight,
              onTap: widget.onToggleVideo,
            ),
        ],
      ),
    );
  }

  Widget _buildDesktopBody({
    required BuildContext context,
    required BoxConstraints constraints,
    required ArgonThemeData theme,
    required Track? track,
    required SignalPathInfo? sp,
    required Color? pigment,
    required Color inkPrimary,
    required Color inkSecondary,
    required Color inkMuted,
    required Color subtleRule,
    required Color accent,
  }) {
    final artSize = math
        .min(constraints.maxHeight * 0.62, constraints.maxWidth * 0.36)
        .clamp(250.0, 440.0);
    final reduceMotion = AppSettings().reduceMotion;

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1180),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 40, vertical: 16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              // Left: Gallery Artwork or Music Video
              Expanded(
                flex: 5,
                child: Center(
                  child: AnimatedSwitcher(
                    duration: ArgonMotion.getDuration(
                      const Duration(milliseconds: 300),
                      reduceMotion,
                    ),
                    switchInCurve: ArgonMotion.outExpo,
                    switchOutCurve: ArgonMotion.exitSwift,
                    child: widget.showMusicVideo &&
                            widget.musicVideoBuilder != null
                        ? ClipRRect(
                            key: const ValueKey('editorial_desktop_video'),
                            borderRadius: BorderRadius.circular(14),
                            child: SizedBox(
                              width: artSize * 1.15,
                              height: artSize * 0.72,
                              child: widget.musicVideoBuilder!,
                            ),
                          )
                        : _buildGalleryArtwork(
                            key: ValueKey('art_${track?.id ?? 'none'}'),
                            track: track,
                            size: artSize,
                            pigment: pigment,
                            theme: theme,
                            radius: 12,
                          ),
                  ),
                ),
              ),
              const SizedBox(width: 48),
              // Right: Typography, Synced Lyrics, Scrubber & Transport
              Expanded(
                flex: 6,
                child: AnimatedSwitcher(
                  duration: ArgonMotion.getDuration(
                    const Duration(milliseconds: 280),
                    reduceMotion,
                  ),
                  switchInCurve: ArgonMotion.outExpo,
                  switchOutCurve: ArgonMotion.exitSwift,
                  child: widget.showLyrics
                      ? KeyedSubtree(
                          key: const ValueKey('editorial_desktop_lyrics'),
                          child: SyncedLyricsView(
                            controller: widget.controller,
                            isFullscreenMode: true,
                          ),
                        )
                      : KeyedSubtree(
                          key: const ValueKey('editorial_desktop_controls'),
                          child: _buildEditorialControlsColumn(
                            context: context,
                            theme: theme,
                            track: track,
                            sp: sp,
                            inkPrimary: inkPrimary,
                            inkSecondary: inkSecondary,
                            inkMuted: inkMuted,
                            subtleRule: subtleRule,
                            accent: accent,
                          ),
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMobileBody({
    required BuildContext context,
    required ArgonThemeData theme,
    required Track? track,
    required SignalPathInfo? sp,
    required Color? pigment,
    required Color inkPrimary,
    required Color inkSecondary,
    required Color inkMuted,
    required Color subtleRule,
    required Color accent,
  }) {
    final reduceMotion = AppSettings().reduceMotion;

    if (widget.showLyrics) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
        child: SyncedLyricsView(
          controller: widget.controller,
          isFullscreenMode: true,
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, bodyConstraints) {
        final availH = bodyConstraints.maxHeight;
        final availW = bodyConstraints.maxWidth;
        final tightHeight = availH < 640;
        final artSize = math
            .min(availW - 48, availH * (tightHeight ? 0.34 : 0.38))
            .clamp(150.0, 310.0);

        final stageWidget = Center(
          child: AnimatedSwitcher(
            duration: ArgonMotion.getDuration(
              const Duration(milliseconds: 280),
              reduceMotion,
            ),
            switchInCurve: ArgonMotion.outExpo,
            child: widget.showMusicVideo && widget.musicVideoBuilder != null
                ? ClipRRect(
                    key: const ValueKey('editorial_mob_video'),
                    borderRadius: BorderRadius.circular(14),
                    child: SizedBox(
                      height: (availH * 0.34).clamp(160.0, 240.0),
                      width: double.infinity,
                      child: widget.musicVideoBuilder!,
                    ),
                  )
                : _buildGalleryArtwork(
                    key: ValueKey('mob_art_${track?.id ?? 'none'}'),
                    track: track,
                    size: artSize,
                    pigment: pigment,
                    theme: theme,
                    radius: 14,
                  ),
          ),
        );

        final controlsWidget = _buildEditorialControlsColumn(
          context: context,
          theme: theme,
          track: track,
          sp: sp,
          inkPrimary: inkPrimary,
          inkSecondary: inkSecondary,
          inkMuted: inkMuted,
          subtleRule: subtleRule,
          accent: accent,
          compact: true,
          ultraCompact: tightHeight,
        );

        if (tightHeight) {
          return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(22, 8, 22, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                stageWidget,
                const SizedBox(height: 18),
                controlsWidget,
              ],
            ),
          );
        }

        return Padding(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Spacer(flex: 1),
              stageWidget,
              const Spacer(flex: 2),
              controlsWidget,
            ],
          ),
        );
      },
    );
  }

  Widget _buildGalleryArtwork({
    Key? key,
    required Track? track,
    required double size,
    required Color? pigment,
    required ArgonThemeData theme,
    required double radius,
  }) {
    final isPlaying = widget.controller.isPlaying;
    final reduceMotion = AppSettings().reduceMotion;
    final shadowTint = pigment ?? Colors.black;

    Widget artFrame = AnimatedScale(
      scale: isPlaying ? 1.0 : 0.955,
      duration: ArgonMotion.getDuration(
        const Duration(milliseconds: 360),
        reduceMotion,
      ),
      curve: ArgonMotion.outExpo,
      child: Container(
        key: key,
        width: size,
        height: size,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(
            color: theme.isLight
                ? Colors.black.withValues(alpha: 0.08)
                : Colors.white.withValues(alpha: 0.10),
            width: 0.8,
          ),
          boxShadow: [
            // Soft ambient pigment shadow
            BoxShadow(
              color: shadowTint.withValues(
                alpha: theme.isLight ? 0.18 : 0.34,
              ),
              blurRadius: 42,
              spreadRadius: -6,
              offset: const Offset(0, 22),
            ),
            // Crisp grounding contact shadow
            BoxShadow(
              color: Colors.black.withValues(
                alpha: theme.isLight ? 0.10 : 0.38,
              ),
              blurRadius: 16,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: track != null
            ? ArgonArtworkImage(
                url: track.coverUrl,
                width: size,
                height: size,
                targetResolution: 1200,
                borderRadius: BorderRadius.circular(radius),
                showDepthShadow: false,
                showGlassBorder: false,
              )
            : Container(
                decoration: BoxDecoration(
                  color: theme.surfaceElevated,
                  borderRadius: BorderRadius.circular(radius),
                ),
                child: Icon(
                  Icons.album_rounded,
                  size: size * 0.32,
                  color: theme.textMuted.withValues(alpha: 0.4),
                ),
              ),
      ),
    );

    if (widget.onOpenStylePicker != null) {
      artFrame = CoverArtModeTrigger(
        onOpenStylePicker: widget.onOpenStylePicker!,
        onOpenMoreActions: widget.onOpenMoreActions,
        child: artFrame,
      );
    }

    return artFrame;
  }

  Widget _buildEditorialControlsColumn({
    required BuildContext context,
    required ArgonThemeData theme,
    required Track? track,
    required SignalPathInfo? sp,
    required Color inkPrimary,
    required Color inkSecondary,
    required Color inkMuted,
    required Color subtleRule,
    required Color accent,
    bool compact = false,
    bool ultraCompact = false,
  }) {
    final isPlaying = widget.controller.isPlaying;
    final reduceMotion = AppSettings().reduceMotion;
    final showAlbum = track != null &&
        track.albumName.isNotEmpty &&
        track.albumName != '-' &&
        track.albumName.toLowerCase() != track.title.toLowerCase() &&
        !track.albumName.toLowerCase().contains('streaming');

    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        // Title + Artist + Tactile Heart
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: AnimatedSwitcher(
                duration: ArgonMotion.getDuration(
                  const Duration(milliseconds: 240),
                  reduceMotion,
                ),
                switchInCurve: ArgonMotion.outExpo,
                layoutBuilder: (current, previous) => Stack(
                  alignment: Alignment.centerLeft,
                  children: [
                    ...previous,
                    if (current != null) current,
                  ],
                ),
                child: Column(
                  key: ValueKey('meta_${track?.id ?? 'none'}'),
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      track?.title ?? 'No Track Selected',
                      maxLines: compact ? 1 : 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: ArgonTypography.displayFontFamily,
                        fontFamilyFallback: ArgonTypography.displayFontFallback,
                        fontSize: ultraCompact ? 22 : (compact ? 25 : 36),
                        height: 1.12,
                        fontWeight: FontWeight.w700,
                        letterSpacing: compact ? -0.5 : -0.85,
                        color: inkPrimary,
                      ),
                    ),
                    SizedBox(height: compact ? 4 : 7),
                    if (track != null)
                      ClickableArtistText(
                        rawArtistString: track.artistName,
                        onArtistTap: (artist) => widget.onOpenDetail?.call(
                          Artist(id: '', name: artist, sourceProviderId: 'youtube'),
                        ),
                        style: TextStyle(
                          fontFamily: ArgonTypography.fontFamily,
                          fontSize: compact ? 14 : 15.5,
                          fontWeight: FontWeight.w500,
                          color: inkSecondary,
                        ),
                      ),
                    if (showAlbum) ...[
                      const SizedBox(height: 2),
                      Text(
                        track.albumName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: ArgonTypography.displayFontFamily,
                          fontFamilyFallback: ArgonTypography.displayFontFallback,
                          fontStyle: FontStyle.italic,
                          fontSize: compact ? 12.5 : 13.5,
                          color: inkMuted.withValues(alpha: 0.85),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            if (track != null) ...[
              const SizedBox(width: 10),
              HeartBurstButton(
                isLiked: widget.controller.isTrackLikedSync(track.id),
                size: compact ? 22 : 24,
                onToggle: () => widget.controller.toggleLikeTrack(track),
              ),
            ],
          ],
        ),

        // Smoothly sliding live lyric preview (left hairline accent, zero wireframe boxes)
        ValueListenableBuilder<int>(
          valueListenable: widget.controller.positionNotifier,
          builder: (context, _, __) {
            final lyrics = widget.controller.lyricsData;
            final idx = widget.controller.activeLyricLineIndex;
            if (lyrics == null || !lyrics.isSynced || lyrics.lines.isEmpty) {
              return const SizedBox.shrink();
            }
            final activeText = (idx >= 0 && idx < lyrics.lines.length)
                ? lyrics.lines[idx].text.trim()
                : lyrics.lines.first.text.trim();
            final nextText = (idx >= 0 && idx + 1 < lyrics.lines.length)
                ? lyrics.lines[idx + 1].text.trim()
                : '';
            if (activeText.isEmpty && nextText.isEmpty) {
              return const SizedBox.shrink();
            }
            return Padding(
              padding: EdgeInsets.only(
                top: ultraCompact ? 10 : (compact ? 14 : 20),
              ),
              child: GestureDetector(
                onTap: widget.onToggleLyrics,
                child: Container(
                  width: double.infinity,
                  padding: EdgeInsets.fromLTRB(
                    14,
                    compact ? 10 : 12,
                    12,
                    compact ? 10 : 12,
                  ),
                  decoration: BoxDecoration(
                    color: inkPrimary.withValues(alpha: theme.isLight ? 0.05 : 0.08),
                    borderRadius: BorderRadius.circular(12),
                    border: Border(
                      left: BorderSide(
                        color: accent,
                        width: 3.0,
                      ),
                    ),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: AnimatedSwitcher(
                          duration: ArgonMotion.getDuration(
                            const Duration(milliseconds: 300),
                            reduceMotion,
                          ),
                          switchInCurve: ArgonMotion.outExpo,
                          switchOutCurve: ArgonMotion.exitSwift,
                          layoutBuilder: (current, previous) => Stack(
                            alignment: Alignment.centerLeft,
                            children: [
                              ...previous,
                              if (current != null) current,
                            ],
                          ),
                          transitionBuilder: (child, anim) {
                            if (reduceMotion) return child;
                            return FadeTransition(
                              opacity: anim,
                              child: SlideTransition(
                                position: Tween<Offset>(
                                  begin: const Offset(0, 0.25),
                                  end: Offset.zero,
                                ).animate(anim),
                                child: child,
                              ),
                            );
                          },
                          child: Column(
                            key: ValueKey('lyr_$activeText'),
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                activeText,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontFamily: ArgonTypography.displayFontFamily,
                                  fontFamilyFallback: ArgonTypography.displayFontFallback,
                                  fontSize: compact ? 16 : 18.5,
                                  height: 1.25,
                                  fontWeight: FontWeight.w700,
                                  color: inkPrimary,
                                ),
                              ),
                              if (nextText.isNotEmpty) ...[
                                const SizedBox(height: 4),
                                Text(
                                  nextText,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontFamily: ArgonTypography.displayFontFamily,
                                    fontFamilyFallback:
                                        ArgonTypography.displayFontFallback,
                                    fontSize: compact ? 13 : 14,
                                    color: inkSecondary.withValues(alpha: 0.80),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 20,
                        color: accent.withValues(alpha: 0.85),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),

        SizedBox(height: ultraCompact ? 10 : (compact ? 14 : 24)),

        // Precision Studio Scrubber + Tabular Timestamps
        RepaintBoundary(
          child: ValueListenableBuilder<int>(
            valueListenable: widget.controller.positionNotifier,
            builder: (context, posMs, _) {
              final durMs = widget.controller.durationMs > 0
                  ? widget.controller.durationMs
                  : (track?.durationMs ?? 0);
              final liveRatio =
                  durMs > 0 ? (posMs / durMs).clamp(0.0, 1.0) : 0.0;

              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  HoverSeekSlider(
                    progress: liveRatio,
                    durationMs: durMs,
                    isLiveOrUnknown: widget.isLive && durMs <= 0,
                    isBuffering: widget.controller.isBuffering,
                    formatTime: _fmtMs,
                    onSeek: (v) {
                      if (durMs > 0) {
                        widget.controller.seek((v * durMs).round());
                      }
                    },
                  ),
                  const SizedBox(height: 2),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        _fmtMs(posMs),
                        style: ArgonTypography.timecode.copyWith(
                          fontSize: 11,
                          color: inkMuted,
                        ),
                      ),
                      Text(
                        widget.isLive && durMs <= 0 ? 'LIVE' : _fmtMs(durMs),
                        style: ArgonTypography.timecode.copyWith(
                          fontSize: 11,
                          color: inkMuted,
                        ),
                      ),
                    ],
                  ),
                ],
              );
            },
          ),
        ),

        SizedBox(height: ultraCompact ? 8 : (compact ? 12 : 20)),

        // Tactile Balanced Transport Row
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            _TransportToggleIcon(
              tooltip: 'Shuffle',
              icon: Icons.shuffle_rounded,
              active: widget.controller.isShuffle,
              accent: accent,
              muted: inkMuted,
              onTap: widget.controller.toggleShuffle,
            ),
            PressableScale(
              onPressed: widget.controller.previous,
              scaleDown: 0.88,
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Icon(
                  Icons.skip_previous_rounded,
                  size: compact ? 32 : 36,
                  color: inkPrimary,
                ),
              ),
            ),
            PressableScale(
              onPressed: widget.controller.togglePlayPause,
              scaleDown: 0.91,
              child: AnimatedContainer(
                duration: ArgonMotion.getDuration(
                  const Duration(milliseconds: 220),
                  reduceMotion,
                ),
                curve: ArgonMotion.outExpo,
                width: compact ? 60 : 66,
                height: compact ? 60 : 66,
                decoration: BoxDecoration(
                  color: inkPrimary,
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(
                        alpha: theme.isLight ? 0.14 : 0.36,
                      ),
                      blurRadius: 18,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: Icon(
                  isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                  size: compact ? 30 : 34,
                  color: theme.background,
                ),
              ),
            ),
            PressableScale(
              onPressed: widget.controller.next,
              scaleDown: 0.88,
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Icon(
                  Icons.skip_next_rounded,
                  size: compact ? 32 : 36,
                  color: inkPrimary,
                ),
              ),
            ),
            _TransportToggleIcon(
              tooltip: widget.controller.repeatModeTooltip,
              icon: widget.controller.repeatMode == RepeatMode.one
                  ? Icons.repeat_one_rounded
                  : Icons.repeat_rounded,
              active: widget.controller.repeatMode != RepeatMode.off,
              accent: accent,
              muted: inkMuted,
              onTap: widget.controller.toggleRepeat,
            ),
          ],
        ),

        // Quiet Utility Strip (Queue + Output)
        if (!ultraCompact) ...[
          SizedBox(height: compact ? 10 : 18),
          Container(height: 0.8, color: subtleRule),
          const SizedBox(height: 8),
          Row(
            children: [
              PressableScale(
                onPressed: () => AudioOutputDeviceSheet.show(
                  context,
                  controller: widget.controller,
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.speaker_group_outlined,
                        size: 16,
                        color: widget.controller.pendingAudioDeviceId.isNotEmpty
                            ? theme.warning
                            : inkMuted,
                      ),
                      const SizedBox(width: 6),
                      ConstrainedBox(
                        constraints: BoxConstraints(maxWidth: compact ? 130 : 210),
                        child: Text(
                          widget.controller.activeAudioDeviceName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w500,
                            color: inkMuted,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const Spacer(),
              if (widget.onOpenQueue != null)
                PressableScale(
                  onPressed: widget.onOpenQueue,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 6),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.queue_music_rounded,
                          size: 17,
                          color: inkSecondary,
                        ),
                        const SizedBox(width: 5),
                        Text(
                          'Queue (${widget.controller.queue.length})',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: inkSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

class _StudioModePill extends StatelessWidget {
  final String label;
  final bool active;
  final bool compact;
  final Color ink;
  final Color muted;
  final Color surface;
  final bool isLight;
  final VoidCallback onTap;

  const _StudioModePill({
    required this.label,
    required this.active,
    this.compact = false,
    required this.ink,
    required this.muted,
    required this.surface,
    required this.isLight,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: AnimatedContainer(
        duration: ArgonMotion.scaled(const Duration(milliseconds: 200)),
        curve: ArgonMotion.outExpo,
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 10 : 14,
          vertical: compact ? 5 : 6,
        ),
        decoration: BoxDecoration(
          color: active
              ? (isLight ? Colors.white : surface.withValues(alpha: 0.92))
              : Colors.transparent,
          borderRadius: BorderRadius.circular(999),
          boxShadow: active
              ? [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: isLight ? 0.08 : 0.24),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  ),
                ]
              : null,
        ),
        child: Text(
          label,
          style: TextStyle(
            fontFamily: ArgonTypography.fontFamily,
            fontSize: compact ? 11.5 : 12,
            fontWeight: active ? FontWeight.w700 : FontWeight.w500,
            color: active ? ink : muted,
          ),
        ),
      ),
    );
  }
}

class _TransportToggleIcon extends StatelessWidget {
  final String tooltip;
  final IconData icon;
  final bool active;
  final Color accent;
  final Color muted;
  final VoidCallback onTap;

  const _TransportToggleIcon({
    required this.tooltip,
    required this.icon,
    required this.active,
    required this.accent,
    required this.muted,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: PressableScale(
        onPressed: onTap,
        scaleDown: 0.88,
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 20,
                color: active ? accent : muted,
              ),
              const SizedBox(height: 3),
              AnimatedContainer(
                duration: ArgonMotion.scaled(const Duration(milliseconds: 180)),
                curve: ArgonMotion.outExpo,
                width: active ? 4 : 0,
                height: 4,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: accent,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
