import 'package:flutter/material.dart';
import '../../core/services/update_service.dart';
import '../../core/settings/app_settings.dart';
import '../../core/theme/argon_theme.dart';
import '../../core/theme/argon_theme_catalog.dart';
import '../../domain/auth/youtube_auth_service.dart';
import '../../domain/models/quality_tier.dart';
import '../../domain/providers/lossless_module_service.dart';
import '../controllers/player_controller.dart';
import '../screens/legal_screen.dart';
import '../widgets/player/music_video_player_widget.dart';
import '../widgets/settings/argon_audio_lab_sheet.dart';
import '../widgets/settings/custom_addon_dialogs.dart';
import '../widgets/settings/lossless_sources_sheet.dart';
import '../widgets/sleep/sleep_timer_modal.dart';
import 'tv_focus_widgets.dart';
import 'tv_kinetic_ambient.dart';
import 'tv_pairing_dialog.dart';

/// Calm, clean 10-foot TV Settings view using structured tvOS-style rows and
/// focused modal pickers (replacing cluttered badge walls) while preserving
/// every setting, key, and accessibility option.
/// (Discord is hidden on TV and Year Rewind is removed.)
class TvSettingsView extends StatefulWidget {
  final ArgonThemeData theme;
  final TvMetrics metrics;
  final PlayerController controller;
  final VoidCallback? onOpenModeChooser;
  final VoidCallback? onOpenAmbientPreview;

  const TvSettingsView({
    super.key,
    required this.theme,
    required this.metrics,
    required this.controller,
    this.onOpenModeChooser,
    this.onOpenAmbientPreview,
  });

  @override
  State<TvSettingsView> createState() => _TvSettingsViewState();
}

class _TvSettingsViewState extends State<TvSettingsView> {
  static const List<String> _languages = [
    'English',
    'Hindi',
    'Spanish',
    'French',
    'German',
    'Japanese',
    'Korean',
  ];

  String _focusedHint =
      'Configure interface style, 4K music video quality, lossless audio, ambient motion, and pairing.';

  void _setHint(String hint) {
    if (_focusedHint != hint && mounted) {
      setState(() => _focusedHint = hint);
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = AppSettings();
    final themes = ArgonThemeCatalog.presets;
    final auth = YouTubeAuthService();
    final t = widget.theme;
    final m = widget.metrics;

    return ListenableBuilder(
      listenable: Listenable.merge([settings, LosslessModuleService.instance, auth]),
      builder: (context, _) {
        final isEditorial = settings.isTvEditorialMode;
        final eqPresetNames = AppSettings.eqPresets.keys.toList();
        final curEqPreset = settings.eqPreset.isNotEmpty ? settings.eqPreset : 'Flat';
        final curVideoQuality =
            AppSettings.normalizeMusicVideoQuality(settings.musicVideoQuality);
        final activeThemePreset = themes.where((p) => p.id == t.themeId).firstOrNull;
        final enabledAddons =
            LosslessModuleService.instance.modules.where((mod) => mod.enabled).length;

        return Padding(
          padding: m.stagePadding,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Left Info / Context Column
              SizedBox(
                width: (m.railWidth * 1.18).clamp(240.0, 360.0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Settings',
                      style: TextStyle(
                        color: t.textPrimary,
                        fontSize: m.heroTitleSize * 0.9,
                        fontWeight: FontWeight.w900,
                        letterSpacing: -0.6,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      isEditorial ? 'Editorial Studio' : 'Minimalist Focus',
                      style: TextStyle(
                        color: t.accent,
                        fontSize: m.captionFontSize,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 24),
                    AnimatedContainer(
                      duration: settings.reduceMotion
                          ? Duration.zero
                          : const Duration(milliseconds: 160),
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: t.surfaceCard.withValues(alpha: 0.65),
                        borderRadius: BorderRadius.circular(isEditorial ? 8 : 18),
                        border: Border.all(color: t.borderSubtle),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(Icons.info_outline_rounded, color: t.accent, size: 22),
                          const SizedBox(height: 10),
                          Text(
                            _focusedHint,
                            style: TextStyle(
                              color: t.textSecondary,
                              fontSize: m.captionFontSize * 0.95,
                              height: 1.45,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Spacer(),
                    Text(
                      'ArgonMusic TV · v${UpdateService.currentAppVersion}',
                      style: TextStyle(
                        color: t.textMuted,
                        fontSize: m.captionFontSize * 0.85,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 32),

              // Right Structured Settings List
              Expanded(
                child: SingleChildScrollView(
                  child: FocusTraversalGroup(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // 1. Interface Mode
                        TvShelfHeader(
                          title: 'Interface Mode',
                          eyebrow: 'F2 / Info to flip anytime',
                          color: t.textPrimary,
                          accentColor: t.accent,
                          fontSize: m.shelfTitleSize * 0.9,
                          editorial: isEditorial,
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: _modeRow(
                                key: const Key('tv_setting_mode_minimalist'),
                                title: 'Minimalist Focus',
                                subtitle: 'Calm & spacious',
                                selected: !isEditorial,
                                hint: 'Auto-fading navigation rail, edge-to-edge art, and pigment-washed lyrics.',
                                onTap: () => settings.setTvInterfaceMode('minimalist'),
                              ),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: _modeRow(
                                key: const Key('tv_setting_mode_editorial'),
                                title: 'Editorial Studio',
                                subtitle: 'Magazine spreads',
                                selected: isEditorial,
                                hint: 'Cover Story spreads, numbered shelves, editorial palettes, and pull-quote lyrics.',
                                onTap: () => settings.setTvInterfaceMode('editorial_studio'),
                              ),
                            ),
                          ],
                        ),
                        if (widget.onOpenModeChooser != null) ...[
                          const SizedBox(height: 10),
                          _settingRow(
                            icon: Icons.compare_rounded,
                            title: 'Compare Live Mode Previews',
                            value: 'Open Chooser',
                            hint: 'Preview Minimalist Focus and Editorial Studio side by side.',
                            onTap: widget.onOpenModeChooser!,
                          ),
                        ],
                        const SizedBox(height: 26),

                        // 2. Theme & Living-Room Visuals
                        TvShelfHeader(
                          title: 'Theme & Living-Room Visuals',
                          color: t.textPrimary,
                          accentColor: t.accent,
                          fontSize: m.shelfTitleSize * 0.9,
                          editorial: isEditorial,
                        ),
                        const SizedBox(height: 12),
                        _settingRow(
                          key: const Key('tv_setting_theme_picker'),
                          icon: Icons.palette_rounded,
                          title: 'Appearance Theme',
                          value: activeThemePreset?.displayName ?? t.themeId,
                          hint: 'Choose Dark, Aurora, Nocturne Editorial, Editorial Paper, or any curated theme.',
                          onTap: () => _showThemePickerDialog(themes, t.themeId, settings),
                        ),
                        const SizedBox(height: 26),

                        // 3. Ambient Display & Kinetic Motion
                        TvShelfHeader(
                          title: 'Ambient Display & Kinetic Motion',
                          eyebrow: 'OLED burn-in drift active',
                          color: t.textPrimary,
                          accentColor: t.accent,
                          fontSize: m.shelfTitleSize * 0.9,
                          editorial: isEditorial,
                        ),
                        const SizedBox(height: 12),
                        _settingRow(
                          icon: Icons.auto_awesome_rounded,
                          title: 'Kinetic Style',
                          value: tvKineticStyleLabel(settings.tvKineticStyle),
                          hint: 'Cycle through Kinetic Stack, Kinetic Stage, Echo Wave, Constellation Web, and Kinetic Type.',
                          onTap: () => settings.cycleTvKineticStyle(),
                        ),
                        const SizedBox(height: 8),
                        _settingRow(
                          icon: Icons.bolt_rounded,
                          title: 'Motion Intensity',
                          value: '${(settings.tvKineticIntensity * 100).round()}%',
                          hint: 'Adjust visual energy and beat-reactivity of the TV ambient display.',
                          onTap: () {
                            final next = settings.tvKineticIntensity >= 0.95
                                ? 0.35
                                : (settings.tvKineticIntensity + 0.2).clamp(0.35, 1.0);
                            settings.setTvKineticIntensity(next);
                          },
                        ),
                        const SizedBox(height: 8),
                        _settingRow(
                          icon: Icons.timer_rounded,
                          title: 'Idle Ambient Delay',
                          value: settings.tvIdleDelaySeconds == 0
                              ? 'Off'
                              : '${settings.tvIdleDelaySeconds}s',
                          hint: 'Automatically switch to the Kinetic Ambient screen after inactivity while playing.',
                          onTap: () {
                            const opts = [0, 30, 60, 120, 300];
                            final idx = opts.indexOf(settings.tvIdleDelaySeconds);
                            settings.setTvIdleDelaySeconds(opts[(idx + 1) % opts.length]);
                          },
                        ),
                        const SizedBox(height: 8),
                        _settingRow(
                          icon: Icons.speed_rounded,
                          title: 'Frame Rate Cap',
                          value: '${settings.tvKineticFpsCap} fps',
                          hint: 'Choose 60 fps for flagship TVs or 30 fps for low-power TV sticks.',
                          onTap: () => settings.setTvKineticFpsCap(
                            settings.tvKineticFpsCap >= 60 ? 30 : 60,
                          ),
                        ),
                        if (widget.onOpenAmbientPreview != null) ...[
                          const SizedBox(height: 8),
                          _settingRow(
                            icon: Icons.fullscreen_rounded,
                            title: 'Launch Ambient Display Now',
                            value: 'Preview',
                            hint: 'Open fullscreen Kinetic Ambient mode right away (press K to cycle styles).',
                            onTap: widget.onOpenAmbientPreview!,
                          ),
                        ],
                        const SizedBox(height: 26),

                        // 4. Audio Quality, Lossless Addons & Music Video
                        TvShelfHeader(
                          title: 'Audio Quality, Equalizer & Music Video',
                          color: t.textPrimary,
                          accentColor: t.accent,
                          fontSize: m.shelfTitleSize * 0.9,
                          editorial: isEditorial,
                        ),
                        const SizedBox(height: 12),
                        _settingRow(
                          key: const Key('tv_setting_video_quality'),
                          icon: Icons.hd_rounded,
                          title: 'Music Video Quality',
                          value: MusicVideoPlayerWidgetState.qualityOptionDisplayLabel(
                            curVideoQuality,
                            isTv: true,
                          ),
                          hint: 'Stream official music videos up to 4K (2160p) or 2K (1440p) synced to the Rust audio clock.',
                          onTap: () => _showVideoQualityPickerDialog(curVideoQuality, settings),
                        ),
                        const SizedBox(height: 8),
                        _settingRow(
                          icon: Icons.high_quality_rounded,
                          title: 'Streaming Audio Quality',
                          value: settings.wiFiQuality.displayName,
                          hint: 'Select streaming tier or Lossless FLAC playback.',
                          onTap: () {
                            const tiers = AudioQualityTier.values;
                            final idx = tiers.indexOf(settings.wiFiQuality);
                            final next = tiers[(idx + 1) % tiers.length];
                            settings.setWiFiQuality(next);
                            settings.setCellularQuality(next);
                            if (next == AudioQualityTier.lossless) {
                              settings.setLosslessModulesEnabled(true);
                            }
                            widget.controller.reloadCurrentTrackForQualityChange();
                          },
                        ),
                        const SizedBox(height: 8),
                        _toggleRow(
                          icon: Icons.layers_rounded,
                          title: 'Pluggable Lossless Addons',
                          valueLabel: settings.losslessModulesEnabled
                              ? '$enabledAddons enabled'
                              : 'Off',
                          value: settings.losslessModulesEnabled,
                          hint: 'Enable OpenSubsonic, local FLAC library matching, and configured lossless addons.',
                          onTap: () {
                            settings.setLosslessModulesEnabled(!settings.losslessModulesEnabled);
                            widget.controller.reloadCurrentTrackForQualityChange();
                          },
                        ),
                        const SizedBox(height: 8),
                        _settingRow(
                          icon: Icons.swap_vert_rounded,
                          title: 'Playback Provider Order',
                          value: settings.playbackProviderSummary(
                            LosslessModuleService.instance.modules,
                          ),
                          hint: 'Configure priority order for Lossless FLAC addons, Local library, JioSaavn, and Standard streaming.',
                          onTap: () => LosslessSourcesCard.showPlaybackProviderOrderSheet(
                            context,
                            controller: widget.controller,
                          ),
                        ),
                        const SizedBox(height: 8),
                        _settingRow(
                          icon: Icons.add_circle_outline_rounded,
                          title: 'Add Custom Lossless Addon',
                          value: 'Configure',
                          hint: 'Connect a custom self-hosted or compatible lossless FLAC stream endpoint.',
                          onTap: () => AddCustomAddonDialog.show(
                            context,
                            onSaved: () {
                              settings.setLosslessModulesEnabled(true);
                              widget.controller.reloadCurrentTrackForQualityChange();
                            },
                          ),
                        ),
                        const SizedBox(height: 8),
                        _settingRow(
                          icon: Icons.equalizer_rounded,
                          title: 'Equalizer Preset',
                          value: curEqPreset,
                          hint: 'Cycle through studio EQ curves or open Audio Lab for full parametric control.',
                          onTap: () {
                            final idx = eqPresetNames.indexOf(curEqPreset);
                            final next = eqPresetNames[(idx + 1) % eqPresetNames.length];
                            settings.setEqPreset(next);
                          },
                        ),
                        const SizedBox(height: 8),
                        _settingRow(
                          icon: Icons.tune_rounded,
                          title: 'Open Audio Lab & Profiles',
                          value: 'Open',
                          hint: 'Adjust 10-band parametric EQ, crossfeed, loudness normalization, and spatial profiles.',
                          onTap: () => ArgonAudioLabSheet.show(context),
                        ),
                        const SizedBox(height: 26),

                        // 5. Lyrics & Accessibility
                        TvShelfHeader(
                          title: 'Lyrics & Accessibility',
                          color: t.textPrimary,
                          accentColor: t.accent,
                          fontSize: m.shelfTitleSize * 0.9,
                          editorial: isEditorial,
                        ),
                        const SizedBox(height: 12),
                        _toggleRow(
                          icon: Icons.lyrics_rounded,
                          title: 'Synced Lyrics',
                          valueLabel: settings.syncedLyrics ? 'On' : 'Off',
                          value: settings.syncedLyrics,
                          hint: 'Display real-time synchronized lyrics in Now Playing and Kinetic modes.',
                          onTap: () => settings.setSyncedLyrics(!settings.syncedLyrics),
                        ),
                        const SizedBox(height: 8),
                        _toggleRow(
                          key: const Key('tv_setting_large_text'),
                          icon: Icons.format_size_rounded,
                          title: 'Large 10-Foot Text',
                          valueLabel: settings.tvLargeText ? 'Boosted +16%' : 'Standard',
                          value: settings.tvLargeText,
                          hint: 'Increase TV typography scale across every screen for easier viewing.',
                          onTap: () => settings.setTvLargeText(!settings.tvLargeText),
                        ),
                        const SizedBox(height: 8),
                        _toggleRow(
                          key: const Key('tv_setting_high_contrast'),
                          icon: Icons.contrast_rounded,
                          title: 'High-Contrast Focus Rings',
                          valueLabel: settings.tvHighContrast ? 'On' : 'Off',
                          value: settings.tvHighContrast,
                          hint: 'Draw extra-bold high-contrast white/black outlines around the focused remote option.',
                          onTap: () => settings.setTvHighContrast(!settings.tvHighContrast),
                        ),
                        const SizedBox(height: 8),
                        _toggleRow(
                          key: const Key('tv_setting_reduce_motion'),
                          icon: Icons.motion_photos_off_rounded,
                          title: 'Reduce Motion',
                          valueLabel: settings.reduceMotion ? 'On' : 'Off',
                          value: settings.reduceMotion,
                          hint: 'Disable spring animations and drifting kinetic backgrounds.',
                          onTap: () => settings.setReduceMotion(!settings.reduceMotion),
                        ),
                        const SizedBox(height: 8),
                        _settingRow(
                          icon: Icons.bedtime_rounded,
                          title: 'Sleep Timer',
                          value: widget.controller.sleepTimer.isActive ? 'Active' : 'Off',
                          hint: 'Stop playback automatically after a timer or track count.',
                          onTap: () => showSleepTimerModal(context, widget.controller),
                        ),
                        const SizedBox(height: 26),

                        // 6. Account, Language & Updates
                        TvShelfHeader(
                          title: 'Account, Language & Updates',
                          color: t.textPrimary,
                          accentColor: t.accent,
                          fontSize: m.shelfTitleSize * 0.9,
                          editorial: isEditorial,
                        ),
                        const SizedBox(height: 12),
                        _settingRow(
                          key: const Key('tv_setting_pair_phone'),
                          icon: Icons.qr_code_2_rounded,
                          title: auth.isAuthenticated
                              ? 'Signed in: ${auth.userEmail ?? 'Account'}'
                              : 'Pair with Phone (QR / Code)',
                          value: auth.isAuthenticated ? 'Manage' : 'Pair Now',
                          hint: 'Sign in without typing on TV using an encrypted local Wi-Fi transfer from your phone.',
                          onTap: () => TvPairingDialog.show(
                            context,
                            theme: t,
                            metrics: m,
                          ),
                        ),
                        if (auth.isAuthenticated) ...[
                          const SizedBox(height: 8),
                          _settingRow(
                            icon: Icons.logout_rounded,
                            title: 'Sign Out on TV',
                            value: 'Sign Out',
                            hint: 'Remove your signed-in session from this TV.',
                            onTap: () => auth.signOut(),
                          ),
                        ],
                        const SizedBox(height: 8),
                        _settingRow(
                          icon: Icons.language_rounded,
                          title: 'Language',
                          value: settings.appLanguage,
                          hint: 'Switch display language preference.',
                          onTap: () {
                            final idx = _languages.indexOf(settings.appLanguage);
                            final next = _languages[(idx + 1) % _languages.length];
                            settings.setAppLanguage(next);
                          },
                        ),
                        const SizedBox(height: 8),
                        _settingRow(
                          icon: Icons.gavel_rounded,
                          title: 'Legal Notices & Disclaimer',
                          value: 'View',
                          hint: 'Review Terms of Service, Copyright Compliance, and Open-Source Licenses.',
                          onTap: () => LegalScreen.show(context),
                        ),
                        const SizedBox(height: 8),
                        _settingRow(
                          icon: Icons.system_update_rounded,
                          title: 'Software Updates',
                          value: 'v${UpdateService.currentAppVersion}',
                          hint: 'Check GitHub releases for an updated ArgonMusic TV build.',
                          onTap: () async {
                            final res = await UpdateService.checkForUpdates(isManual: true);
                            if (!context.mounted) return;
                            if (res.hasUpdate) {
                              await UpdateService.showUpdatePromptDialog(context, res);
                            } else {
                              ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                                const SnackBar(
                                  content: Text(
                                    'ArgonMusic TV v${UpdateService.currentAppVersion} is up to date.',
                                  ),
                                ),
                              );
                            }
                          },
                        ),
                        const SizedBox(height: 40),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _showThemePickerDialog(
    List<dynamic> themes,
    String activeId,
    AppSettings settings,
  ) {
    final t = widget.theme;
    final m = widget.metrics;
    return showDialog<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.78),
      builder: (ctx) => Center(
        child: Material(
          color: Colors.transparent,
          child: Container(
            constraints: const BoxConstraints(maxWidth: 620, maxHeight: 620),
            padding: const EdgeInsets.all(28),
            decoration: BoxDecoration(
              color: t.backgroundSecondary,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: t.borderLight, width: 1.5),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Choose Theme',
                  style: TextStyle(
                    color: t.textPrimary,
                    fontSize: m.shelfTitleSize,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 16),
                Flexible(
                  child: SingleChildScrollView(
                    child: FocusTraversalGroup(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (final preset in themes)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: TvFocusableTile(
                                autofocus: preset.id == activeId,
                                selected: preset.id == activeId,
                                enableParallax: false,
                                accent: t.accent,
                                backgroundColor: preset.id == activeId
                                    ? t.accent.withValues(alpha: 0.18)
                                    : t.surfaceCard,
                                borderRadius: BorderRadius.circular(14),
                                semanticLabel: 'Theme ${preset.displayName}',
                                onPressed: () {
                                  preset.apply(settings);
                                  Navigator.of(ctx).pop();
                                },
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 18,
                                    vertical: 14,
                                  ),
                                  child: Row(
                                    children: [
                                      Container(
                                        width: 18,
                                        height: 18,
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          color: preset.previewAccent,
                                        ),
                                      ),
                                      const SizedBox(width: 14),
                                      Expanded(
                                        child: Text(
                                          preset.displayName,
                                          style: TextStyle(
                                            color: preset.id == activeId
                                                ? t.accent
                                                : t.textPrimary,
                                            fontWeight: preset.id == activeId
                                                ? FontWeight.w800
                                                : FontWeight.w600,
                                            fontSize: m.titleFontSize * 0.88,
                                          ),
                                        ),
                                      ),
                                      if (preset.id == activeId)
                                        Icon(Icons.check_rounded, color: t.accent, size: 22),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _showVideoQualityPickerDialog(
    String currentQuality,
    AppSettings settings,
  ) {
    final t = widget.theme;
    final m = widget.metrics;
    return showDialog<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.78),
      builder: (ctx) => Center(
        child: Material(
          color: Colors.transparent,
          child: Container(
            constraints: const BoxConstraints(maxWidth: 560, maxHeight: 620),
            padding: const EdgeInsets.all(28),
            decoration: BoxDecoration(
              color: t.backgroundSecondary,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: t.borderLight, width: 1.5),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Music Video Quality',
                  style: TextStyle(
                    color: t.textPrimary,
                    fontSize: m.shelfTitleSize,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Higher resolutions (2K / 4K) stream when offered by the video and supported by your TV decoder.',
                  style: TextStyle(
                    color: t.textSecondary,
                    fontSize: m.captionFontSize * 0.9,
                  ),
                ),
                const SizedBox(height: 16),
                Flexible(
                  child: SingleChildScrollView(
                    child: FocusTraversalGroup(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (final q in MusicVideoPlayerWidgetState.qualityOptions)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: TvFocusableTile(
                                key: Key('tv_settings_vq_$q'),
                                autofocus: q == currentQuality,
                                selected: q == currentQuality,
                                enableParallax: false,
                                accent: t.accent,
                                backgroundColor: q == currentQuality
                                    ? t.accent.withValues(alpha: 0.18)
                                    : t.surfaceCard,
                                borderRadius: BorderRadius.circular(14),
                                semanticLabel: MusicVideoPlayerWidgetState.qualityOptionDisplayLabel(
                                  q,
                                  isTv: true,
                                ),
                                onPressed: () {
                                  settings.setMusicVideoQuality(q);
                                  Navigator.of(ctx).pop();
                                },
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 18,
                                    vertical: 14,
                                  ),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          MusicVideoPlayerWidgetState.qualityOptionDisplayLabel(
                                            q,
                                            isTv: true,
                                          ),
                                          style: TextStyle(
                                            color: q == currentQuality
                                                ? t.accent
                                                : t.textPrimary,
                                            fontWeight: q == currentQuality
                                                ? FontWeight.w800
                                                : FontWeight.w600,
                                            fontSize: m.titleFontSize * 0.88,
                                          ),
                                        ),
                                      ),
                                      if (q == currentQuality)
                                        Icon(Icons.check_rounded, color: t.accent, size: 22),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _modeRow({
    Key? key,
    required String title,
    required String subtitle,
    required bool selected,
    required String hint,
    required VoidCallback onTap,
  }) {
    final t = widget.theme;
    final m = widget.metrics;
    return TvFocusableTile(
      key: key,
      accent: t.accent,
      selected: selected,
      enableParallax: false,
      backgroundColor: selected ? t.accent.withValues(alpha: 0.16) : t.surfaceCard,
      borderRadius: BorderRadius.circular(16),
      semanticLabel: '$title, $subtitle',
      onFocusChange: (f) {
        if (f) _setHint(hint);
      },
      onPressed: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: t.textPrimary,
                      fontWeight: FontWeight.w800,
                      fontSize: m.titleFontSize * 0.88,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: t.textSecondary,
                      fontSize: m.captionFontSize * 0.86,
                    ),
                  ),
                ],
              ),
            ),
            if (selected)
              Icon(Icons.check_circle_rounded, color: t.accent, size: 22),
          ],
        ),
      ),
    );
  }

  Widget _toggleRow({
    Key? key,
    required IconData icon,
    required String title,
    required String valueLabel,
    required bool value,
    required String hint,
    required VoidCallback onTap,
  }) {
    final t = widget.theme;
    final m = widget.metrics;
    return TvFocusableTile(
      key: key,
      accent: t.accent,
      selected: value,
      enableParallax: false,
      backgroundColor: t.surfaceCard.withValues(alpha: 0.85),
      borderRadius: BorderRadius.circular(14),
      semanticLabel: '$title: $valueLabel',
      onFocusChange: (f) {
        if (f) _setHint(hint);
      },
      onPressed: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        child: Row(
          children: [
            Icon(icon, color: value ? t.accent : t.textSecondary, size: 22),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                title,
                style: TextStyle(
                  color: t.textPrimary,
                  fontWeight: FontWeight.w700,
                  fontSize: m.titleFontSize * 0.86,
                ),
              ),
            ),
            Text(
              valueLabel,
              style: TextStyle(
                color: value ? t.accent : t.textMuted,
                fontWeight: FontWeight.w700,
                fontSize: m.captionFontSize * 0.92,
              ),
            ),
            const SizedBox(width: 10),
            Icon(
              value ? Icons.toggle_on_rounded : Icons.toggle_off_outlined,
              size: 32,
              color: value ? t.accent : t.textMuted,
            ),
          ],
        ),
      ),
    );
  }

  Widget _settingRow({
    Key? key,
    required IconData icon,
    required String title,
    required String value,
    required String hint,
    required VoidCallback onTap,
  }) {
    final t = widget.theme;
    final m = widget.metrics;
    return TvFocusableTile(
      key: key,
      accent: t.accent,
      enableParallax: false,
      backgroundColor: t.surfaceCard.withValues(alpha: 0.85),
      borderRadius: BorderRadius.circular(14),
      semanticLabel: '$title: $value',
      onFocusChange: (f) {
        if (f) _setHint(hint);
      },
      onPressed: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 15),
        child: Row(
          children: [
            Icon(icon, color: t.accent, size: 22),
            const SizedBox(width: 14),
            Expanded(
              flex: 5,
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: t.textPrimary,
                  fontWeight: FontWeight.w700,
                  fontSize: m.titleFontSize * 0.86,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Flexible(
              flex: 4,
              child: Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.end,
                style: TextStyle(
                  color: t.textSecondary,
                  fontWeight: FontWeight.w600,
                  fontSize: m.captionFontSize * 0.92,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Icon(Icons.chevron_right_rounded, color: t.textMuted, size: 22),
          ],
        ),
      ),
    );
  }
}
