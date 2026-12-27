import 'dart:async';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import '../../../core/settings/app_settings.dart';
import '../../../core/theme/argon_theme.dart';
import '../../../core/theme/argon_typography.dart';
import '../../../core/widgets/glass_container.dart';
import '../../../core/widgets/argon_motion_widgets.dart';
import '../../../domain/lyrics/lyrics_translation_service.dart';
import '../../../domain/models/lyrics_models.dart';
import '../../controllers/player_controller.dart';
import '../../screens/fullscreen_lyrics_screen.dart';
import 'instrumental_dots.dart';
import 'karaoke_word_line.dart';
import 'sync_offset_dialog.dart';
import 'lyric_share_dialog.dart';
import '../social/lyric_story_card_dialog.dart';
import 'lyric_chords_helper.dart';
import 'lyric_typography.dart';
import 'lyrics_3d_view.dart';
import 'lyrics_style_studio_sheet.dart';
import '../visualizer/visualizer_widget.dart';

class SyncedLyricsView extends StatefulWidget {
  final PlayerController controller;
  final bool isCompact;
  final bool isFullscreenMode;
  final VoidCallback? onUserInteraction;

  const SyncedLyricsView({
    super.key,
    required this.controller,
    this.isCompact = false,
    this.isFullscreenMode = false,
    this.onUserInteraction,
  });

  @override
  State<SyncedLyricsView> createState() => _SyncedLyricsViewState();
}

class _SyncedLyricsViewState extends State<SyncedLyricsView> {
  final ScrollController _scrollController = ScrollController();
  final Map<int, GlobalKey> _lineKeys = {};
  bool _userIsScrolling = false;
  bool _isProgrammaticScroll = false;
  int _scrollGeneration = 0;
  bool _showTranslations = true;
  bool _lastSettingShowTranslations = true;
  bool _showChords = false;
  int _chordTranspose = 0;
  Timer? _resumeSyncTimer;
  int _lastActiveIndex = -1;
  String? _lastLyricsTrackId;
  int _lastLyricsLineCount = -1;
  int _lastLyricsOffsetMs = 0;
  Map<int, String> _translatedLines = const {};
  String? _lastTranslatedKey;

  void _maybeFetchDynamicTranslation() {
    final lyrics = widget.controller.lyricsData;
    if (!_showTranslations || lyrics == null || lyrics.lines.isEmpty) return;
    final lang = AppSettings().translationLanguage;
    final key = '${lyrics.trackId}|$lang|${lyrics.lines.length}';
    if (_lastTranslatedKey == key) return;
    _lastTranslatedKey = key;
    if (_translatedLines.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() => _translatedLines = const {});
      });
    }
    LyricsTranslationService.instance
        .translateLyrics(lyrics, targetLanguage: lang)
        .then((map) {
      if (!mounted || _lastTranslatedKey != key) return;
      setState(() => _translatedLines = map);
    }).catchError((_) {});
  }

  static final ui.ImageFilter _blurFilterLight =
      ui.ImageFilter.blur(sigmaX: 0.85, sigmaY: 0.85);
  static final ui.ImageFilter _blurFilterMedium =
      ui.ImageFilter.blur(sigmaX: 1.65, sigmaY: 1.65);
  static final ui.ImageFilter _blurFilterStrong =
      ui.ImageFilter.blur(sigmaX: 2.45, sigmaY: 2.45);

  GlobalKey _keyForIndex(int index) {
    return _lineKeys.putIfAbsent(index, () => GlobalKey());
  }

  static const double _activeAnchorFraction = 0.37;
  static const Cubic _springCurve = Cubic(0.18, 1.0, 0.32, 1.0);

  @override
  void initState() {
    super.initState();
    _showTranslations = AppSettings().showLyricsTranslation;
    _lastSettingShowTranslations = _showTranslations;
    _lastLyricsOffsetMs = widget.controller.lyricsOffsetMs;
    _lastLyricsTrackId = widget.controller.lyricsData?.trackId;
    _lastLyricsLineCount = widget.controller.lyricsData?.lines.length ?? -1;
    widget.controller.addListener(_onControllerChanged);
    widget.controller.positionNotifier.addListener(_onPositionChanged);

    final initialIndex = widget.controller.activeLyricLineIndex;
    _lastActiveIndex = initialIndex;
    if (initialIndex >= 0) {
      final gen = ++_scrollGeneration;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _performScrollToActiveLine(initialIndex, gen, instantIfFar: true);
      });
    }
  }

  @override
  void didUpdateWidget(SyncedLyricsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.controller, widget.controller)) {
      oldWidget.controller.removeListener(_onControllerChanged);
      oldWidget.controller.positionNotifier.removeListener(_onPositionChanged);
      widget.controller.addListener(_onControllerChanged);
      widget.controller.positionNotifier.addListener(_onPositionChanged);
      _lineKeys.clear();
      _lastActiveIndex = widget.controller.activeLyricLineIndex;
      if (_lastActiveIndex >= 0) {
        _scrollToActiveLine(_lastActiveIndex, instantIfFar: true);
      }
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    widget.controller.positionNotifier.removeListener(_onPositionChanged);
    _resumeSyncTimer?.cancel();
    _scrollController.dispose();
    _lineKeys.clear();
    super.dispose();
  }

  int _currentActiveIndex() {
    final lyr = widget.controller.lyricsData;
    if (lyr == null || !lyr.isSynced) return -1;
    final pos = widget.controller.positionNotifier.value;
    return lyr.findActiveLineIndex(pos, offsetMs: widget.controller.lyricsOffsetMs);
  }

  void _onControllerChanged() {
    if (!mounted) return;
    final lyrics = widget.controller.lyricsData;
    final trackId = lyrics?.trackId;
    final lineCount = lyrics?.lines.length ?? -1;
    final offsetMs = widget.controller.lyricsOffsetMs;
    final lyricsChanged = trackId != _lastLyricsTrackId ||
        lineCount != _lastLyricsLineCount ||
        offsetMs != _lastLyricsOffsetMs;

    if (lyricsChanged) {
      final isNewSong = trackId != _lastLyricsTrackId || lineCount != _lastLyricsLineCount;
      _lastLyricsTrackId = trackId;
      _lastLyricsLineCount = lineCount;
      _lastLyricsOffsetMs = offsetMs;
      if (isNewSong) {
        _lineKeys.clear();
        _userIsScrolling = false;
        _resumeSyncTimer?.cancel();
      }
      final idx = _currentActiveIndex();
      _lastActiveIndex = idx;
      setState(() {});
      if (!_userIsScrolling) {
        if (idx >= 0) {
          _scrollToActiveLine(idx, instantIfFar: isNewSong);
        } else if (isNewSong && _scrollController.hasClients) {
          _scrollController.jumpTo(0.0);
        }
      }
      return;
    }

    _onPositionChanged();
  }

  void _onPositionChanged() {
    if (!mounted) return;
    final activeIndex = _currentActiveIndex();
    if (activeIndex != _lastActiveIndex) {
      final jumpDistance = (activeIndex - _lastActiveIndex).abs();
      _lastActiveIndex = activeIndex;
      if (!_userIsScrolling && activeIndex >= 0) {
        _scrollToActiveLine(activeIndex, instantIfFar: jumpDistance > 8);
      }
      setState(() {});
    }
  }

  void _scrollToActiveLine(int index, {bool instantIfFar = false}) {
    final gen = ++_scrollGeneration;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _performScrollToActiveLine(index, gen, instantIfFar: instantIfFar);
    });
  }

  void _performScrollToActiveLine(int index, int gen, {bool instantIfFar = false}) {
    if (!mounted || _userIsScrolling || !_scrollController.hasClients || gen != _scrollGeneration) {
      return;
    }

    _isProgrammaticScroll = true;
    final reduceMotion = AppSettings().reduceMotion;
    final lineContext = _lineKeys[index]?.currentContext;

    if (lineContext != null && lineContext.mounted) {
      Scrollable.ensureVisible(
        lineContext,
        alignment: _activeAnchorFraction,
        duration: reduceMotion ? Duration.zero : const Duration(milliseconds: 360),
        curve: reduceMotion ? Curves.linear : _springCurve,
      ).whenComplete(() {
        if (mounted && gen == _scrollGeneration) {
          _isProgrammaticScroll = false;
        }
      });
      return;
    }

    // Off-screen fallback: jump or glide close, then refine with ensureVisible once built
    final approxItemHeight = widget.isCompact ? 54.0 : (widget.isFullscreenMode ? 96.0 : 72.0);
    final topPad = widget.isCompact ? 48.0 : (widget.isFullscreenMode ? 140.0 : 120.0);
    final viewportHeight = _scrollController.position.viewportDimension;
    final targetOffset = topPad + (index * approxItemHeight) - (viewportHeight * _activeAnchorFraction);
    final clamped = targetOffset.clamp(0.0, _scrollController.position.maxScrollExtent);
    final delta = (clamped - _scrollController.offset).abs();

    if (reduceMotion || (instantIfFar && delta > viewportHeight * 1.25)) {
      _scrollController.jumpTo(clamped);
      _refineEnsureVisible(index, gen, reduceMotion: reduceMotion);
    } else {
      _scrollController
          .animateTo(
            clamped,
            duration: const Duration(milliseconds: 280),
            curve: _springCurve,
          )
          .whenComplete(() {
        if (mounted && !_userIsScrolling && gen == _scrollGeneration) {
          _refineEnsureVisible(index, gen, reduceMotion: reduceMotion);
        } else if (gen == _scrollGeneration) {
          _isProgrammaticScroll = false;
        }
      });
    }
  }

  void _refineEnsureVisible(int index, int gen, {required bool reduceMotion}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _userIsScrolling || !_scrollController.hasClients || gen != _scrollGeneration) {
        if (gen == _scrollGeneration) _isProgrammaticScroll = false;
        return;
      }
      final ctx = _lineKeys[index]?.currentContext;
      if (ctx != null && ctx.mounted) {
        Scrollable.ensureVisible(
          ctx,
          alignment: _activeAnchorFraction,
          duration: reduceMotion ? Duration.zero : const Duration(milliseconds: 220),
          curve: reduceMotion ? Curves.linear : _springCurve,
        ).whenComplete(() {
          if (gen == _scrollGeneration) {
            _isProgrammaticScroll = false;
          }
        });
      } else if (gen == _scrollGeneration) {
        _isProgrammaticScroll = false;
      }
    });
  }

  void _onUserScrolled() {
    if (!_userIsScrolling) {
      setState(() {
        _userIsScrolling = true;
      });
    }
    _resumeSyncTimer?.cancel();
    _resumeSyncTimer = Timer(const Duration(milliseconds: 3500), () {
      if (mounted) {
        setState(() {
          _userIsScrolling = false;
        });
        final idx = _currentActiveIndex();
        if (idx >= 0) {
          _scrollToActiveLine(idx);
        }
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: AppSettings(),
      builder: (context, _) {
        final settings = AppSettings();
        if (settings.showLyricsTranslation != _lastSettingShowTranslations) {
          _lastSettingShowTranslations = settings.showLyricsTranslation;
          _showTranslations = settings.showLyricsTranslation;
        }
        final lyrics = widget.controller.lyricsData;
        final track = widget.controller.currentTrack;

        // 1. Loading / No Lyrics Found State
        if (lyrics == null || lyrics.isEmpty) {
          return _buildEmptyState(track?.title, track?.artistName);
        }

        // 2. Unsynced Plain Text Fallback State or synced lyrics disabled in settings
        if (!lyrics.isSynced || !settings.syncedLyrics) {
          return _buildPlainTextState(lyrics.plainText ?? widget.controller.currentLyrics ?? "");
        }

        // 3. Synced Lyrics State
        _maybeFetchDynamicTranslation();
        final lines = lyrics.lines;
        final activeIndex = _currentActiveIndex();

        // Render True 3D Perspective Lyrics everywhere when enabled!
        if (settings.lyrics3dMode && !widget.isCompact) {
          return Stack(
            children: [
              Positioned.fill(
                child: Padding(
                  padding: EdgeInsets.only(top: widget.isFullscreenMode ? 24 : 56),
                  child: Lyrics3DView(
                    key: ValueKey('synced_3d_${lyrics.trackId}_${settings.lyricsEffect}_${settings.lyricsFontFamily}'),
                    lyrics: lyrics,
                    positionNotifier: widget.controller.positionNotifier,
                    offsetMs: widget.controller.lyricsOffsetMs,
                    translatedLines: _showTranslations ? _translatedLines : null,
                    onSeekToMs: (ms) {
                      widget.onUserInteraction?.call();
                      widget.controller.seek(ms);
                    },
                  ),
                ),
              ),
              if (!widget.isFullscreenMode)
                Positioned(
                  top: 16,
                  left: 24,
                  right: 24,
                  child: _buildHeaderPill(lyrics.source, lines, activeIndex, track),
                ),
            ],
          );
        }

        return LayoutBuilder(
          builder: (context, constraints) {
            final viewportWidth = constraints.maxWidth.isFinite && constraints.maxWidth > 0
                ? constraints.maxWidth
                : MediaQuery.sizeOf(context).width;
            final viewportHeight = constraints.maxHeight.isFinite && constraints.maxHeight > 0
                ? constraints.maxHeight
                : MediaQuery.sizeOf(context).height;

            return Stack(
              children: [
                // Optional ambient visualizer background behind inline lyrics
                if (!widget.isFullscreenMode && settings.visualizerLyricsBackground)
                  const Positioned.fill(
                    child: Opacity(
                      opacity: 0.28,
                      child: VisualizerWidget(
                        showSpectrum: true,
                        showParticles: true,
                        showBackgroundGlow: false,
                      ),
                    ),
                  ),
                NotificationListener<ScrollNotification>(
                  onNotification: (notification) {
                    if (notification is UserScrollNotification && !_isProgrammaticScroll) {
                      if (notification.direction != ScrollDirection.idle) {
                        widget.onUserInteraction?.call();
                        _onUserScrolled();
                      }
                    }
                    return false;
                  },
                  child: ListView.builder(
                    controller: _scrollController,
                    padding: EdgeInsets.symmetric(
                      vertical: widget.isCompact
                          ? 48
                          : (widget.isFullscreenMode ? 140 : 120),
                      horizontal: widget.isCompact
                          ? 14
                          : (widget.isFullscreenMode ? 36 : 28),
                    ),
                    itemCount: lines.length,
                    itemBuilder: (context, index) {
                      final line = lines[index];
                      final isActive = index == activeIndex;
                      final isPast = index < activeIndex;

                      return RepaintBoundary(
                        key: _keyForIndex(index),
                        child: _buildLyricLineItem(
                          line: line,
                          index: index,
                          isActive: isActive,
                          isPast: isPast,
                          activeIndex: activeIndex,
                          lines: lines,
                          viewportWidth: viewportWidth,
                          viewportHeight: viewportHeight,
                        ),
                      );
                    },
                  ),
                ),

                // Top Header: Fullscreen toggle, Offset Controls, Translation Toggle, Share & Provider Tag
                if (!widget.isFullscreenMode)
                  Positioned(
                    top: widget.isCompact ? 8 : 16,
                    left: widget.isCompact ? 8 : 24,
                    right: widget.isCompact ? 8 : 24,
                    child: _buildHeaderPill(lyrics.source, lines, activeIndex, track),
                  ),

                // Bottom Floating "Sync to Now Playing" button when manually scrolled
                if (_userIsScrolling && activeIndex >= 0)
                  Positioned(
                    bottom: widget.isCompact
                        ? 12
                        : (widget.isFullscreenMode ? 88 : 24),
                    right: widget.isCompact ? 12 : 32,
                    child: _buildSyncPill(activeIndex),
                  ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _buildLyricLineItem({
    required LyricLine line,
    required int index,
    required bool isActive,
    required bool isPast,
    required int activeIndex,
    required List<LyricLine> lines,
    required double viewportWidth,
    required double viewportHeight,
  }) {
    final isCompact = widget.isCompact;
    final theme = ArgonTheme.of(context);
    final settings = AppSettings();
    final reduceMotion = settings.reduceMotion;
    final animDuration = reduceMotion ? Duration.zero : const Duration(milliseconds: 240);

    // Handle Instrumental Break Lines
    if (line.isInstrumentalBreak) {
      return GestureDetector(
        onTap: () {
          widget.onUserInteraction?.call();
          widget.controller.seek(line.startMs);
        },
        child: Container(
          padding: EdgeInsets.symmetric(vertical: isCompact ? 14 : 22),
          alignment: Alignment.center,
          child: AnimatedScale(
            scale: isActive ? 1.25 : 1.0,
            duration: animDuration,
            curve: Curves.easeOutCubic,
            child: InstrumentalDots(
              size: isCompact ? 6 : (widget.isFullscreenMode ? 10 : 8),
              color: isActive
                  ? theme.accent
                  : (theme.isLight
                      ? theme.textPrimary.withValues(alpha: 0.25)
                      : Colors.white.withValues(alpha: 0.3)),
            ),
          ),
        ),
      );
    }

    // Script-aware, viewport-responsive typography & RTL layout
    final horizontalPad = isCompact ? 28.0 : (widget.isFullscreenMode ? 72.0 : 56.0);
    final baseFontSize = LyricTypographyHelper.responsiveFontSize(
      width: viewportWidth,
      height: viewportHeight,
      isCompact: isCompact,
      isFullscreen: widget.isFullscreenMode,
      fontSizeSetting: settings.lyricsFontSize,
    );
    final maxLineWidth = LyricTypographyHelper.maxLineWidth(
      availableWidth: (viewportWidth - horizontalPad).clamp(180.0, 1400.0),
      isCompact: isCompact,
      isFullscreen: widget.isFullscreenMode,
    );
    final textDir = LyricTypographyHelper.directionForText(line.text);
    final isRtl = textDir == TextDirection.rtl;
    final centerAligned = settings.lyricsAlignment == 'Centre';

    final customFont = resolveLyricsFontFamily(settings.lyricsFontFamily);
    final effect = settings.lyricsEffect;
    final customActiveColor = settings.lyricsCustomColor != null
        ? Color(settings.lyricsCustomColor!)
        : (theme.isLight ? theme.accent : Colors.white);
    final customGlowColor = settings.lyricsHighlightColor != null
        ? Color(settings.lyricsHighlightColor!)
        : theme.accent;

    final List<Shadow> effectShadows;
    if (effect == 'Neon Pulse') {
      effectShadows = [
        Shadow(color: customGlowColor.withValues(alpha: 0.90), blurRadius: 24),
        Shadow(color: customActiveColor.withValues(alpha: 0.55), blurRadius: 8),
      ];
    } else if (effect == 'Cinematic Fade') {
      effectShadows = [
        Shadow(color: Colors.black.withValues(alpha: 0.55), blurRadius: 12, offset: const Offset(0, 3)),
      ];
    } else {
      effectShadows = [
        Shadow(
          color: customGlowColor.withValues(alpha: theme.isLight ? 0.28 : 0.54),
          blurRadius: 18,
        ),
      ];
    }

    final activeStyle = LyricTypographyHelper.buildLyricStyle(
      sampleText: line.text,
      fontSize: effect == 'Elastic Pop' ? baseFontSize * 1.08 : baseFontSize,
      fontWeight: FontWeight.w800,
      color: customActiveColor,
      shadows: effectShadows,
    ).copyWith(
      fontFamily: customFont,
      letterSpacing: effect == 'Cinematic Fade' ? 0.8 : null,
    );

    final inactiveStyle = LyricTypographyHelper.buildLyricStyle(
      sampleText: line.text,
      fontSize: baseFontSize,
      fontWeight: FontWeight.w500,
      color: (settings.lyricsCustomColor != null
              ? Color(settings.lyricsCustomColor!)
              : (theme.isLight ? theme.textPrimary : Colors.white))
          .withValues(alpha: isPast ? 0.34 : 0.46),
    ).copyWith(fontFamily: customFont);

    final amExpressive = !reduceMotion && (!isCompact || settings.minimalistMode);
    final TextAlign resolvedTextAlign = centerAligned
        ? TextAlign.center
        : (isRtl ? TextAlign.right : TextAlign.left);
    final CrossAxisAlignment resolvedCrossAxis = centerAligned
        ? CrossAxisAlignment.center
        : CrossAxisAlignment.start; // Respects Directionality(textDir)
    final Alignment resolvedAlignment = centerAligned
        ? Alignment.center
        : (isRtl ? Alignment.centerRight : Alignment.centerLeft);

    final lineAnimDuration = reduceMotion
        ? Duration.zero
        : (isCompact ? const Duration(milliseconds: 280) : const Duration(milliseconds: 340));
    final animCurve = reduceMotion ? Curves.linear : _springCurve;

    final chords = _showChords
        ? LyricChordsHelper.getChordsForLine(line.text, index, transposeDelta: _chordTranspose)
        : const <String>[];

    Widget lineContent = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: resolvedCrossAxis,
      children: [
        if (_showChords && chords.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Wrap(
              alignment: centerAligned ? WrapAlignment.center : WrapAlignment.start,
              spacing: 6,
              children: chords.map((ch) {
                return InkWell(
                  onTap: () => showGuitarChordDialog(context, ch),
                  borderRadius: BorderRadius.circular(6),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(
                      color: theme.accent.withValues(alpha: isActive ? 0.22 : 0.10),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(
                        color: theme.accent.withValues(alpha: isActive ? 0.60 : 0.25),
                        width: 1,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          ch,
                          style: TextStyle(
                            fontFamily: ArgonTypography.fontFamily,
                            fontSize: isCompact ? 10.5 : 12.5,
                            fontWeight: FontWeight.bold,
                            color: isActive ? theme.accent : theme.textPrimary.withValues(alpha: 0.85),
                            letterSpacing: 0.3,
                          ),
                        ),
                        const SizedBox(width: 3),
                        Icon(
                          Icons.touch_app_rounded,
                          size: 10,
                          color: theme.accent.withValues(alpha: 0.65),
                        ),
                      ],
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
        ],
        (line.hasWordSync && isActive)
            ? ValueListenableBuilder<int>(
                valueListenable: widget.controller.positionNotifier,
                builder: (context, pos, _) {
                  final livePos = pos + widget.controller.lyricsOffsetMs;
                  return KaraokeWordLine(
                    words: line.words,
                    currentPositionMs: livePos,
                    baseStyle: inactiveStyle,
                    activeStyle: activeStyle,
                    textAlign: resolvedTextAlign,
                    textDirection: textDir,
                    isPlaying: widget.controller.isPlaying,
                    expressiveLift: amExpressive || !reduceMotion,
                  );
                },
              )
            : Text(
                line.text,
                textAlign: resolvedTextAlign,
                textDirection: textDir,
                style: isActive ? activeStyle : inactiveStyle,
              ),
        if (_showTranslations &&
            (line.romanization != null ||
                line.translation != null ||
                (_translatedLines[index]?.isNotEmpty ?? false))) ...[
          const SizedBox(height: 4),
          if (line.romanization != null && line.romanization!.isNotEmpty)
            Text(
              line.romanization!,
              textAlign: resolvedTextAlign,
              textDirection: LyricTypographyHelper.directionForText(line.romanization!),
              style: LyricTypographyHelper.buildLyricStyle(
                sampleText: line.romanization!,
                fontSize: isCompact ? 11.5 : (widget.isFullscreenMode ? 16 : 14),
                fontWeight: FontWeight.w400,
                color: isActive ? (theme.isLight ? theme.textSecondary : Colors.white70) : theme.textMuted,
              ).copyWith(fontStyle: FontStyle.italic),
            ),
          if ((_translatedLines[index]?.isNotEmpty ?? false) ||
              (line.translation != null && line.translation!.isNotEmpty))
            Text(
              (_translatedLines[index]?.isNotEmpty ?? false)
                  ? _translatedLines[index]!
                  : line.translation!,
              textAlign: resolvedTextAlign,
              textDirection: LyricTypographyHelper.directionForText(
                (_translatedLines[index]?.isNotEmpty ?? false)
                    ? _translatedLines[index]!
                    : line.translation!,
              ),
              style: LyricTypographyHelper.buildLyricStyle(
                sampleText: (line.translation != null && line.translation!.isNotEmpty)
                    ? line.translation!
                    : _translatedLines[index]!,
                fontSize: isCompact ? 11.5 : (widget.isFullscreenMode ? 16 : 14),
                fontWeight: FontWeight.w500,
                color: isActive ? theme.accent : theme.textMuted,
              ),
            ),
        ],
      ],
    );

    lineContent = Directionality(
      textDirection: textDir,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxLineWidth),
        child: lineContent,
      ),
    );

    // Smooth GPU scale + opacity honoring lyricsAnimationStyle (1: Glide, 2: Spring Lift, 3: Stage Focus)
    final lyrStyle = settings.lyricsAnimationStyle;
    final effectiveScale = reduceMotion
        ? 1.0
        : (isActive
            ? (lyrStyle == 2
                ? (isCompact ? 1.06 : 1.09)
                : (isCompact ? 1.04 : 1.06))
            : (lyrStyle == 3 ? 0.94 : 0.96));
    final effectiveCurve = lyrStyle == 2 ? Curves.easeOutBack : animCurve;
    final inactiveOpacity = lyrStyle == 3
        ? (isPast ? 0.32 : 0.54)
        : (isPast ? (amExpressive ? 0.42 : 0.58) : (amExpressive ? 0.68 : 0.78));

    lineContent = AnimatedOpacity(
      opacity: isActive ? 1.0 : inactiveOpacity,
      duration: lineAnimDuration,
      curve: animCurve,
      child: AnimatedScale(
        scale: effectiveScale,
        alignment: resolvedAlignment,
        duration: lineAnimDuration,
        curve: effectiveCurve,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: lineContent,
        ),
      ),
    );

    // Quantized blur by distance (capped to nearby lines & cached ImageFilter instances to avoid frame drops)
    if (!isActive &&
        activeIndex >= 0 &&
        settings.blurUnfocusedLyrics &&
        settings.elementBlurEnabled &&
        !settings.highPerformanceMode &&
        !reduceMotion) {
      final dist = (index - activeIndex).abs();
      if (dist >= 1 && dist <= 4) {
        final filter = dist == 1
            ? _blurFilterLight
            : (dist == 2 ? _blurFilterMedium : _blurFilterStrong);
        lineContent = ImageFiltered(
          imageFilter: filter,
          child: lineContent,
        );
      }
    }

    return InkWell(
      onTap: () {
        widget.onUserInteraction?.call();
        widget.controller.seek(line.startMs);
        if (_userIsScrolling) {
          setState(() => _userIsScrolling = false);
        }
      },
      onLongPress: () {
        widget.onUserInteraction?.call();
        showLyricShareDialog(
          context: context,
          track: widget.controller.currentTrack,
          lines: lines,
          initialSelectedIndex: index,
        );
      },
      borderRadius: BorderRadius.circular(12),
      hoverColor: theme.textPrimary.withValues(alpha: 0.06),
      child: Padding(
        padding: EdgeInsets.symmetric(
          vertical: isCompact ? 10 : (widget.isFullscreenMode ? 18 : 15),
          horizontal: isCompact ? 8 : (widget.isFullscreenMode ? 20 : 16),
        ),
        child: Align(
          alignment: resolvedAlignment,
          child: lineContent,
        ),
      ),
    );
  }

  Widget _buildHeaderPill(String source, List<LyricLine> lines, int activeIndex, dynamic track) {
    final theme = ArgonTheme.of(context);
    final offset = widget.controller.lyricsOffsetMs;
    final offsetText = offset == 0 ? "Synced" : "${offset > 0 ? '+' : ''}${offset}ms";
    final isCompact = widget.isCompact;
    final displaySource = isCompact ? source.split(' ').first : source;

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Source Badge
          GlassContainer(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            borderRadius: BorderRadius.circular(16),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.lyrics_rounded, size: 14, color: theme.accent),
                const SizedBox(width: 6),
                Text(
                  displaySource,
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: theme.textSecondary),
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          // Translation / Romanization Toggle
          IconButton(
            icon: Icon(
              _showTranslations ? Icons.translate_rounded : Icons.g_translate_outlined,
              size: 16,
              color: _showTranslations ? theme.accent : theme.textMuted,
            ),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
            tooltip: _showTranslations ? "Hide Translations" : "Show Translations",
            onPressed: () {
              setState(() => _showTranslations = !_showTranslations);
              if (_showTranslations) {
                _maybeFetchDynamicTranslation();
              }
            },
          ),
          const SizedBox(width: 4),
          // Interactive Guitar Chords Toggle
          IconButton(
            icon: Icon(
              Icons.music_note_rounded,
              size: 16,
              color: _showChords ? theme.accent : theme.textMuted,
            ),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
            tooltip: _showChords ? "Hide Chords & Guitar Tabs" : "Show Chords & Guitar Tabs",
            onPressed: () => setState(() => _showChords = !_showChords),
          ),
          if (_showChords) ...[
            const SizedBox(width: 4),
            // Transpose Pill: [-] Key +0 [+]
            GlassContainer(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
              borderRadius: BorderRadius.circular(16),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    icon: Icon(Icons.remove_rounded, size: 14, color: theme.textSecondary),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(minWidth: 22, minHeight: 22),
                    tooltip: "Transpose Down (-1 semitone)",
                    onPressed: () => setState(() => _chordTranspose = (_chordTranspose - 1).clamp(-11, 11)),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Text(
                      "Key ${_chordTranspose >= 0 ? '+' : ''}$_chordTranspose",
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.bold,
                        color: _chordTranspose != 0 ? theme.accent : theme.textSecondary,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: Icon(Icons.add_rounded, size: 14, color: theme.textSecondary),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(minWidth: 22, minHeight: 22),
                    tooltip: "Transpose Up (+1 semitone)",
                    onPressed: () => setState(() => _chordTranspose = (_chordTranspose + 1).clamp(-11, 11)),
                  ),
                ],
              ),
            ),
          ],
          if (!isCompact) ...[
            const SizedBox(width: 4),
            // Lyrics Style Studio (Effects, Fonts, Colors, 3D, Translation Language)
            IconButton(
              key: const Key('lyrics_style_studio_button'),
              icon: Icon(Icons.palette_outlined, size: 16, color: theme.accent),
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
              tooltip: "Lyrics Style Studio (Effects, Fonts, Colors, 3D)",
              onPressed: () => LyricsStyleStudioSheet.show(context),
            ),
            const SizedBox(width: 2),
            // Share Lyric Story Card Studio Button
            IconButton(
              key: const Key('lyrics_story_card_button'),
              icon: Icon(Icons.auto_awesome_mosaic_rounded, size: 16, color: theme.accent),
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
              tooltip: "Create Lyric Story Card (WhatsApp / Insta)",
              onPressed: () => LyricStoryCardDialog.show(
                context,
                track: track,
                lyrics: widget.controller.lyricsData,
                initialLineIndex: activeIndex >= 0 ? activeIndex : 0,
              ),
            ),
            const SizedBox(width: 2),
            // Share Lyric Quote Button
            IconButton(
              icon: Icon(Icons.format_quote_rounded, size: 16, color: theme.textSecondary),
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
              tooltip: "Share Lyric Quote",
              onPressed: () => showLyricShareDialog(
                context: context,
                track: track,
                lines: lines,
                initialSelectedIndex: activeIndex >= 0 ? activeIndex : 0,
              ),
            ),
          ],
          const SizedBox(width: 8),
          // Offset Tuning Pill: [-] Offset [+] (Tap for Continuous Slider)
          GlassContainer(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            borderRadius: BorderRadius.circular(16),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  icon: Icon(Icons.remove_rounded, size: 14, color: theme.textSecondary),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 24, minHeight: 24),
                  tooltip: "-50ms offset",
                  onPressed: () => widget.controller.adjustLyricsOffset(-50),
                ),
                GestureDetector(
                  onTap: () => showSyncOffsetDialog(context, widget.controller),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Text(
                      offsetText,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: offset == 0 ? theme.accent : (theme.isLight ? const Color(0xFFC97A00) : Colors.amberAccent),
                      ),
                    ),
                  ),
                ),
                IconButton(
                  icon: Icon(Icons.add_rounded, size: 14, color: theme.textSecondary),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 24, minHeight: 24),
                  tooltip: "+50ms offset",
                  onPressed: () => widget.controller.adjustLyricsOffset(50),
                ),
              ],
            ),
          ),
          const SizedBox(width: 4),
          // Smart Auto-Sync Provider Switch Button
          IconButton(
            key: const Key('lyrics_smart_provider_switch_button'),
            icon: Icon(Icons.auto_fix_high_rounded, size: 16, color: theme.accent),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
            tooltip: "Smart Auto-Switch Lyric Provider (Fix Delayed Sync)",
            onPressed: () async {
              widget.onUserInteraction?.call();
              final msg = await widget.controller.smartSwitchLyricsProvider();
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(msg)),
                );
              }
            },
          ),
          const SizedBox(width: 2),
          // Fullscreen Lyrics Button
          IconButton(
            key: const Key('lyrics_fullscreen_button'),
            icon: Icon(Icons.open_in_full_rounded, size: 16, color: theme.accent),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
            tooltip: "Fullscreen Lyrics (L)",
            onPressed: () {
              widget.onUserInteraction?.call();
              FullscreenLyricsScreen.show(context, widget.controller);
            },
          ),
        ],
      ),
    );
  }

  Widget _buildSyncPill(int activeIndex) {
    final theme = ArgonTheme.of(context);
    return PressableScale(
      onPressed: () {
        setState(() => _userIsScrolling = false);
        _scrollToActiveLine(activeIndex);
      },
      child: GlassContainer(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        borderRadius: BorderRadius.circular(20),
        borderColor: theme.accent.withValues(alpha: 0.6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.sync_rounded, size: 16, color: theme.accent),
            const SizedBox(width: 6),
            Text(
              "Sync to current",
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: theme.textPrimary),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState(String? title, String? artist) {
    final isCompact = widget.isCompact;
    final theme = ArgonTheme.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: EdgeInsets.all(isCompact ? 8.0 : 24.0),
        child: GlassContainer(
          padding: EdgeInsets.symmetric(
            horizontal: isCompact ? 12 : 24,
            vertical: isCompact ? 14 : 32,
          ),
          borderRadius: BorderRadius.circular(isCompact ? 16 : 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: EdgeInsets.all(isCompact ? 10 : 16),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: theme.accent.withValues(alpha: 0.12),
                ),
                child: Icon(
                  Icons.music_off_rounded,
                  size: isCompact ? 24 : 36,
                  color: theme.accent,
                ),
              ),
              SizedBox(height: isCompact ? 10 : 16),
              Text(
                "No Synchronized Lyrics Found",
                style: ArgonTypography.sectionTitle.copyWith(
                  fontSize: isCompact ? 14 : 18,
                  color: theme.textPrimary,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 6),
              Text(
                title != null && artist != null
                    ? "$title — $artist"
                    : "No lyrics available for this track",
                style: TextStyle(
                  fontSize: isCompact ? 11 : 13,
                  color: theme.textSecondary,
                ),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPlainTextState(String text) {
    final theme = ArgonTheme.of(context);
    final dir = LyricTypographyHelper.directionForText(text);
    final centerAligned = AppSettings().lyricsAlignment == 'Centre';
    final align = centerAligned
        ? TextAlign.center
        : (dir == TextDirection.rtl ? TextAlign.right : TextAlign.left);
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth.isFinite && constraints.maxWidth > 0
            ? constraints.maxWidth
            : MediaQuery.sizeOf(context).width;
        final height = constraints.maxHeight.isFinite && constraints.maxHeight > 0
            ? constraints.maxHeight
            : MediaQuery.sizeOf(context).height;
        final fontSize = LyricTypographyHelper.responsiveFontSize(
          width: width,
          height: height,
          isCompact: widget.isCompact,
          isFullscreen: widget.isFullscreenMode,
          fontSizeSetting: AppSettings().lyricsFontSize,
        );
        return Padding(
          padding: EdgeInsets.symmetric(
            vertical: widget.isCompact ? 20 : 40,
            horizontal: widget.isCompact ? 16 : 32,
          ),
          child: SingleChildScrollView(
            child: Column(
              children: [
                if (!widget.isFullscreenMode) ...[
                  Align(
                    alignment: Alignment.centerRight,
                    child: IconButton(
                      key: const Key('lyrics_fullscreen_button'),
                      icon: Icon(Icons.open_in_full_rounded, size: 16, color: theme.accent),
                      tooltip: "Fullscreen Lyrics (L)",
                      onPressed: () => FullscreenLyricsScreen.show(context, widget.controller),
                    ),
                  ),
                ],
                Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: Text(
                    "UNSYNCHRONIZED LYRICS",
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 1.2,
                      color: theme.textMuted,
                    ),
                  ),
                ),
                Directionality(
                  textDirection: dir,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: LyricTypographyHelper.maxLineWidth(
                        availableWidth: width,
                        isCompact: widget.isCompact,
                        isFullscreen: widget.isFullscreenMode,
                      ),
                    ),
                    child: Text(
                      text,
                      textAlign: align,
                      textDirection: dir,
                      style: LyricTypographyHelper.buildLyricStyle(
                        sampleText: text,
                        fontSize: fontSize * 0.85,
                        fontWeight: FontWeight.w500,
                        color: theme.textPrimary.withValues(alpha: 0.88),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
