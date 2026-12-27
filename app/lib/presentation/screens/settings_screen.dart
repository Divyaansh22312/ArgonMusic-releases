import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import '../../core/l10n/app_localizations.dart';
import '../../core/platform/desktop_widget_service.dart';
import '../../core/services/gemini_service.dart';
import '../../core/services/system_integration_service.dart';
import '../../core/services/update_service.dart';
import '../../core/settings/app_settings.dart';
import '../../core/theme/argon_colors.dart';
import '../../core/theme/argon_theme.dart';
import '../../core/theme/argon_theme_catalog.dart';
import '../../core/theme/argon_typography.dart';
import '../../core/widgets/glass_container.dart';
import '../../core/widgets/argon_pill_switch.dart';
import '../widgets/settings/theme_picker_panel.dart';
import '../../domain/auth/youtube_auth_service.dart';
import '../../domain/auth/youtube_library_sync_service.dart';
import '../../domain/addons/addons_registry_service.dart';
import '../../domain/downloads/download_manager.dart';
import '../../domain/models/quality_tier.dart';
import '../../domain/providers/lossless_module_service.dart';
import '../controllers/player_controller.dart';
import '../widgets/recommendations/taste_profile_modal.dart';
import '../widgets/settings/equalizer_sheet.dart';
import '../widgets/settings/lossless_sources_sheet.dart';
import '../widgets/settings/progress_bar_style_picker.dart';
import '../widgets/settings/replay_stats_modal.dart';
import '../widgets/settings/spotify_import_dialog.dart';
import '../widgets/settings/youtube_playlist_import_dialog.dart';
import '../widgets/player/audio_device_picker_sheet.dart';
import '../widgets/player/cast_controller_sheet.dart';
import '../widgets/player/landscape_now_playing_layouts.dart';
import '../widgets/lyrics/lyrics_style_studio_sheet.dart';
import '../widgets/playlists/playlist_manager_sheet.dart';
import '../widgets/settings/argon_audio_lab_sheet.dart';
import '../widgets/settings/custom_addon_dialogs.dart';
import '../widgets/settings/listen_together_modal.dart';
import '../widgets/settings/shortcuts_dialog.dart';
import '../widgets/onboarding/onboarding_modal.dart';
import '../widgets/companion/argonman_companion.dart';
import '../../domain/services/aislist_filter_service.dart';
import '../../domain/services/discord_rpc_service.dart';
import '../../domain/listen_together/listen_together_service.dart';
import 'constellation_ambient_screen.dart';
import 'legal_screen.dart';
import 'licenses_screen.dart';
import '../tv/tv_pairing_dialog.dart';
import '../widgets/account/manual_cookie_dialog.dart';
import '../../domain/visualizer/visualizer_service.dart';
import '../../domain/services/android_media_session_service.dart';
import '../widgets/player/cinematic_mode_stage.dart';
import '../widgets/settings/argon_settings_studio_cards.dart';
import '../widgets/player/holodeck_artwork.dart';
import '../widgets/visualizer/visualizer_preset_editor.dart';
import 'visualizer/visualizer_screen.dart';
import '../../domain/transitions/intelligent_transition_engine.dart';
import '../../domain/models/music_models.dart';
import '../widgets/audio_engine/auto_eq_sheet.dart';
import '../widgets/audio_engine/audio_profiles_sheet.dart';
import '../widgets/audio_engine/upsampling_sheet.dart';
import '../widgets/audio_engine/effects_rack_sheet.dart';
import '../widgets/audio_engine/spatial_audio_sheet.dart';
import '../widgets/audio_engine/quality_lab_dialog.dart';
import '../../domain/audio_engine/animated_artwork_service.dart';
import '../../domain/audio_engine/spatial_audio_models.dart';
import '../../domain/audio_engine/spatial_audio_service.dart';

class SettingsScreen extends StatefulWidget {
  final PlayerController controller;

  const SettingsScreen({super.key, required this.controller});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsCategoryItem {
  final String id;
  final String title;
  final String subtitle;
  final IconData icon;

  const _SettingsCategoryItem({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.icon,
  });
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _settings = AppSettings();
  final _auth = YouTubeAuthService();
  final _searchController = TextEditingController();
  Timer? _settingsSearchDebounce;
  String _searchQuery = '';
  String? _activeCategory;
  bool _showAdvancedAccountOptions = false;

  static const Set<String> _coreCategoryIds = {
    'integrations',
    'appearance',
    'audio',
    'downloads',
    'language',
    'performance',
    'playback',
    'your_data',
  };

  static final List<_SettingsCategoryItem> _categories = [
    _SettingsCategoryItem(
      id: 'integrations',
      title: 'Account & Integrations',
      subtitle: 'Streaming Accounts, Last.fm, Discord Rich Presence',
      icon: Icons.account_circle_rounded,
    ),
    _SettingsCategoryItem(
      id: 'gemini_ai',
      title: 'AI Music Intelligence',
      subtitle: 'Gemini AI DJ, commentary, and track insights',
      icon: Icons.psychology_rounded,
    ),
    _SettingsCategoryItem(
      id: 'appearance',
      title: 'Appearance',
      subtitle: 'Themes, liquid glass, glowing progress bar & cover artwork',
      icon: Icons.palette_rounded,
    ),
    const _SettingsCategoryItem(
      id: 'argonman_companion',
      title: 'ArgonMan Companion',
      subtitle: 'Snowman guide toggle & rewind walkthroughs for any page or section',
      icon: Icons.ac_unit_rounded,
    ),
    _SettingsCategoryItem(
      id: 'audio',
      title: 'Audio',
      subtitle: 'Output devices, lossless FLAC addons, bit-perfect DAC, EQ & spatial DSP',
      icon: Icons.graphic_eq_rounded,
    ),
    _SettingsCategoryItem(
      id: 'audiolab',
      title: 'Audio Lab (Pro)',
      subtitle: 'Only for Professionals — DSP chain, crossfeed, IRs & ABX',
      icon: Icons.science_rounded,
    ),
    _SettingsCategoryItem(
      id: 'visualizer',
      title: 'Audio Visualizer',
      subtitle: '3D spectrum engine, particles, and shaders',
      icon: Icons.auto_awesome_mosaic_rounded,
    ),
    _SettingsCategoryItem(
      id: 'addons',
      title: 'Built-in Addons',
      subtitle: 'Enable or configure built-in plugins & enhancers',
      icon: Icons.extension_rounded,
    ),
    _SettingsCategoryItem(
      id: 'content_pref',
      title: 'Content Preferences',
      subtitle: 'Catalog source priority, music video quality & explicit filter',
      icon: Icons.video_library_rounded,
    ),
    _SettingsCategoryItem(
      id: 'desktop_widgets',
      title: (!kIsWeb && Platform.isWindows) ? 'Desktop Widgets (Windows)' : 'Ambient & Kinetic Stage',
      subtitle: (!kIsWeb && Platform.isWindows) ? 'Floating vinyl visualizer, synced lyrics & 60fps stage' : 'Constellation Web, Kinetic Stack, Echo Wave & Lock-Screen',
      icon: Icons.widgets_rounded,
    ),
    _SettingsCategoryItem(
      id: 'downloads',
      title: 'Downloads',
      subtitle: 'Offline caching, download quality, and local storage',
      icon: Icons.arrow_circle_down_rounded,
    ),
    _SettingsCategoryItem(
      id: 'headset',
      title: 'Earphone & Bluetooth Buttons',
      subtitle: 'Multi-tap controls, disconnect pause, car mode',
      icon: Icons.headphones_rounded,
    ),
    _SettingsCategoryItem(
      id: 'language',
      title: 'Language',
      subtitle: 'Display language, lyrics translation & Romanization',
      icon: Icons.language_rounded,
    ),
    _SettingsCategoryItem(
      id: 'local_music',
      title: 'Local Music',
      subtitle: 'Indexed folders, directory scans, and non-music filter',
      icon: Icons.folder_special_rounded,
    ),
    _SettingsCategoryItem(
      id: 'lyrics',
      title: 'Lyrics',
      subtitle: 'Fullscreen mode, fonts, alignment, LRCLIB & sync',
      icon: Icons.lyrics_rounded,
    ),
    _SettingsCategoryItem(
      id: 'minimalist',
      title: 'Minimalist Mode',
      subtitle: 'Editorial Studio, Argon Fluid, Minimalist & Cinematic focus',
      icon: Icons.spa_rounded,
    ),
    _SettingsCategoryItem(
      id: 'miscellaneous',
      title: 'Miscellaneous',
      subtitle: 'Notifications, Car Mode, tutorial, and legal notices',
      icon: Icons.more_horiz_rounded,
    ),
    _SettingsCategoryItem(
      id: 'performance',
      title: 'Performance',
      subtitle: 'High performance mode, battery saver, blur & motion controls',
      icon: Icons.speed_rounded,
    ),
    _SettingsCategoryItem(
      id: 'playback',
      title: 'Playback',
      subtitle: 'Crossfade, Automix, skip silence, launch resume & swipe controls',
      icon: Icons.play_circle_filled_rounded,
    ),
    _SettingsCategoryItem(
      id: 'shortcuts',
      title: 'Shortcuts',
      subtitle: 'Keyboard hotkeys and global media keys cheat sheet',
      icon: Icons.keyboard_rounded,
    ),
    _SettingsCategoryItem(
      id: 'storage',
      title: 'Storage',
      subtitle: 'Cache limits, image and audio cache cleanup',
      icon: Icons.storage_rounded,
    ),
    _SettingsCategoryItem(
      id: 'support',
      title: 'Support ArgonMusic',
      subtitle: 'GitHub Releases & Donate UPI QR',
      icon: Icons.favorite_outline_rounded,
    ),
    _SettingsCategoryItem(
      id: 'updates',
      title: 'Updates & About',
      subtitle: 'Version v${UpdateService.currentAppVersion}, direct in-app updater, and release notes',
      icon: Icons.system_update_rounded,
    ),
    _SettingsCategoryItem(
      id: 'your_data',
      title: 'Your data',
      subtitle: 'Replay listening stats, backup, and restore',
      icon: Icons.bar_chart_rounded,
    ),
  ]..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));

  ArgonThemeData get theme => ArgonTheme.of(context);

  bool _isUpdatingEngine = false;
  late TextEditingController _subsonicUrlController;
  late TextEditingController _subsonicUserController;
  late TextEditingController _subsonicPassController;
  late TextEditingController _lastFmUserController;
  late TextEditingController _lastFmKeyController;
  late TextEditingController _geminiKeyController;
  final ScrollController _mobileScrollController = ScrollController();
  bool _obscureGeminiKey = true;
  bool _isTestingGemini = false;
  String? _geminiTestResult;
  bool _geminiTestSuccess = false;
  late Future<String> _discordStatusFuture;
  late Future<bool> _hasGyroFuture;
  dynamic _cachedEngineStatus;

  void _refreshDiscordStatus() {
    _discordStatusFuture = DiscordRpcService().getStatus();
  }

  void _refreshEngineStatus() {
    Future<void>.microtask(() {
      if (!mounted) return;
      final status = widget.controller.youtubeProvider.getEngineStatus();
      if (mounted) {
        setState(() => _cachedEngineStatus = status);
      }
    });
  }

  @override
  void initState() {
    super.initState();
    _auth.init();
    _refreshDiscordStatus();
    _refreshEngineStatus();
    _hasGyroFuture = HoloDeckSensorBridge.hasGyroscope();
    _subsonicUrlController = TextEditingController(text: _settings.subsonicUrl);
    _subsonicUserController = TextEditingController(text: _settings.subsonicUser);
    _subsonicPassController = TextEditingController(text: _settings.subsonicPass);
    _lastFmUserController = TextEditingController(text: _settings.lastFmUsername);
    _lastFmKeyController = TextEditingController(text: _settings.lastFmSessionKey);
    _geminiKeyController = TextEditingController(text: _settings.geminiApiKey);
  }

  @override
  void dispose() {
    _settingsSearchDebounce?.cancel();
    _mobileScrollController.dispose();
    _searchController.dispose();
    _subsonicUrlController.dispose();
    _subsonicUserController.dispose();
    _subsonicPassController.dispose();
    _lastFmUserController.dispose();
    _lastFmKeyController.dispose();
    _geminiKeyController.dispose();
    super.dispose();
  }

  bool _matchesSearch(String text, [List<String>? keywords]) {
    if (_searchQuery.isEmpty) return true;
    final q = _searchQuery.toLowerCase();
    if (text.toLowerCase().contains(q)) return true;
    if (keywords != null) {
      for (final k in keywords) {
        if (k.toLowerCase().contains(q)) return true;
      }
    }
    return false;
  }

  Widget _buildSwitchTile({
    Key? key,
    required Widget title,
    Widget? subtitle,
    required bool value,
    required ValueChanged<bool>? onChanged,
    Widget? secondary,
    Color? activeColor,
    EdgeInsetsGeometry? contentPadding,
  }) {
    final onColor = activeColor ?? const Color(0xFF34C759);
    return Padding(
      key: key,
      padding: contentPadding ?? const EdgeInsets.symmetric(vertical: 2),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onChanged != null ? () => onChanged(!value) : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
          child: Row(
            children: [
              if (secondary != null) ...[
                secondary,
                const SizedBox(width: 14),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    title,
                    if (subtitle != null) ...[
                      const SizedBox(height: 3),
                      subtitle,
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 12),
              ArgonPillSwitch(
                value: value,
                onChanged: onChanged ?? (_) {},
                activeColor: onColor,
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _activeArgonManGuideId() {
    switch (_activeCategory) {
      case 'appearance':
      case 'minimalist':
        return 'settings_appearance';
      case 'desktop_widgets':
        return 'settings_desktop_widgets';
      case 'lyrics':
        return 'settings_lyrics';
      default:
        return 'settings';
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _settings,
      builder: (context, _) {
        final content = LayoutBuilder(
          builder: (context, constraints) {
            final isDesktop = constraints.maxWidth >= 850;

            // If searching, show matched sections lazily in ListView.builder
            if (_searchQuery.isNotEmpty) {
              return _buildSearchResultsScrollView();
            }

            // Desktop Master-Detail Split Pane Layout
            if (isDesktop) {
              final activeId = _activeCategory ?? 'audio';
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Left Navigation Pane
                  RepaintBoundary(
                    child: SizedBox(
                      width: 360,
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(24, 20, 16, 48),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _buildSettingsHeader(),
                            const SizedBox(height: 16),
                            _buildSearchBar(),
                            const SizedBox(height: 20),
                            _buildTopAudioQualityCard(),
                            if (kIsWeb || !Platform.isWindows)
                              ArgonSettingsHighlightsCard(
                                controller: widget.controller,
                                onSelectCategory: (id) => setState(() => _activeCategory = id),
                              ),
                            _buildCategoriesList(isDesktop: true),
                            const SizedBox(height: 24),
                            _buildBrandFooter(),
                          ],
                        ),
                      ),
                    ),
                  ),
                  VerticalDivider(width: 1, color: theme.borderSubtle),
                  // Right Detail Content Pane
                  Expanded(
                    child: RepaintBoundary(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(28, 24, 28, 48),
                        child: _buildSectionForCategory(activeId),
                      ),
                    ),
                  ),
                ],
              );
            }

            // Mobile / Narrow Layout with Drilldown Subpages
            return PopScope(
              canPop: _activeCategory == null,
              onPopInvokedWithResult: (didPop, result) {
                if (!didPop && _activeCategory != null) {
                  setState(() => _activeCategory = null);
                  if (_mobileScrollController.hasClients) {
                    _mobileScrollController.jumpTo(0);
                  }
                }
              },
              child: SingleChildScrollView(
                controller: _mobileScrollController,
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 48),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (_activeCategory == null) ...[
                      _buildSettingsHeader(),
                      const SizedBox(height: 16),
                      _buildSearchBar(),
                      const SizedBox(height: 20),
                      _buildTopAudioQualityCard(),
                      ArgonSettingsHighlightsCard(
                        controller: widget.controller,
                        onSelectCategory: (id) {
                          setState(() => _activeCategory = id);
                          if (_mobileScrollController.hasClients) {
                            _mobileScrollController.jumpTo(0);
                          }
                        },
                      ),
                      _buildCategoriesList(isDesktop: false),
                      const SizedBox(height: 24),
                      _buildBrandFooter(),
                    ] else ...[
                      // Mobile Subpage Back Header
                      InkWell(
                        key: const Key('settings_subpage_back'),
                        onTap: () {
                          setState(() => _activeCategory = null);
                          if (_mobileScrollController.hasClients) {
                            _mobileScrollController.jumpTo(0);
                          }
                        },
                        borderRadius: BorderRadius.circular(10),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.arrow_back_ios_new_rounded, size: 16, color: theme.accent),
                              const SizedBox(width: 6),
                              Text(
                                "Settings",
                                style: TextStyle(
                                  color: theme.accent,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      _buildSectionForCategory(_activeCategory!),
                    ],
                  ],
                ),
              ),
            );
          },
        );
        return Stack(
          children: [
            content,
            if (_activeCategory != 'argonman_companion')
              ArgonManGuideOverlay(
                guideId: _activeArgonManGuideId(),
                padding: const EdgeInsets.only(right: 20, bottom: 20, left: 20),
              ),
          ],
        );
      },
    );
  }

  Widget _buildSettingsHeader() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text("Settings", style: ArgonTypography.heroTitleOf(context)),
        const SizedBox(height: 4),
        Text(
          "Audio quality, appearance, streaming sources, and storage",
          style: TextStyle(fontSize: 12.5, color: theme.textSecondary),
        ),
      ],
    );
  }

  Widget _buildBrandFooter() {
    Widget link(String label, String url) {
      return InkWell(
        borderRadius: BorderRadius.circular(6),
        onTap: () => AddonsRegistryService.instance.openExternalHttpsUrl(url),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: theme.textPrimary,
              decoration: TextDecoration.underline,
              decorationColor: theme.textPrimary.withValues(alpha: 0.75),
            ),
          ),
        ),
      );
    }

    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Wrap(
              alignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 6,
              runSpacing: 4,
              children: [
                Text(
                  'ArgonMusic ${UpdateService.currentAppVersion}',
                  style: TextStyle(
                    fontSize: 13.5,
                    color: theme.textSecondary,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                link('GitHub', 'https://github.com/Divyaansh22312/ArgonMusic-releases'),
                link('Website', 'https://argonmusic.vercel.app'),
                link('Reddit', 'https://www.reddit.com/r/ArgonMusic/'),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              '~Precision Rust Audio Engine & Music Client',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                color: theme.textMuted,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSearchBar() {
    return TextField(
      controller: _searchController,
      style: TextStyle(fontSize: 14, color: theme.textPrimary),
      decoration: InputDecoration(
        hintText: "Search settings (audio, quality, lyrics, last.fm...)",
        hintStyle: TextStyle(fontSize: 13, color: theme.textMuted),
        prefixIcon: Icon(Icons.search_rounded, color: theme.accent, size: 20),
        suffixIcon: ValueListenableBuilder<TextEditingValue>(
          valueListenable: _searchController,
          builder: (context, val, _) {
            if (val.text.isEmpty) return const SizedBox.shrink();
            return IconButton(
              icon: Icon(Icons.close_rounded, color: theme.textSecondary, size: 18),
              onPressed: () {
                _searchController.clear();
                _settingsSearchDebounce?.cancel();
                setState(() => _searchQuery = '');
              },
            );
          },
        ),
        filled: true,
        fillColor: theme.isLight ? Colors.black.withValues(alpha: 0.03) : Colors.white.withValues(alpha: 0.04),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: theme.borderSubtle),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: theme.accent),
        ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      ),
      onChanged: (val) {
        _settingsSearchDebounce?.cancel();
        _settingsSearchDebounce = Timer(const Duration(milliseconds: 200), () {
          if (mounted) {
            setState(() => _searchQuery = val.trim());
          }
        });
      },
    );
  }

  Widget _buildTopAudioQualityCard() {
    final isWindowsDesktop = !kIsWeb && Platform.isWindows;
    return Container(
      margin: const EdgeInsets.only(bottom: 18),
      decoration: BoxDecoration(
        color: theme.isLight ? Colors.black.withValues(alpha: 0.035) : const Color(0xFF16161C),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: theme.borderSubtle),
      ),
      child: Column(
        children: [
          // Row 1: Streaming Quality (On Wi-Fi on mobile) -> Quality >
          InkWell(
            onTap: () => _showQualitySelectorModal(context, isWiFi: true),
            borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
              child: Row(
                children: [
                  Icon(isWindowsDesktop ? Icons.high_quality_rounded : Icons.wifi_rounded, size: 19, color: theme.textSecondary),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          isWindowsDesktop ? "Streaming Quality" : "On Wi-Fi",
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: theme.textPrimary),
                        ),
                        if (!isWindowsDesktop)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                            decoration: BoxDecoration(
                              color: const Color(0xFF34C759).withValues(alpha: 0.18),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: const Text(
                              "IN USE",
                              style: TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: Color(0xFF34C759)),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    fit: FlexFit.loose,
                    child: Text(
                      _formatQualityShort(_settings.wiFiQuality),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13, color: theme.textMuted),
                    ),
                  ),
                  const SizedBox(width: 2),
                  Icon(Icons.chevron_right_rounded, size: 18, color: theme.textMuted),
                ],
              ),
            ),
          ),
          Divider(color: theme.borderSubtle, height: 1, indent: 48),

          // Row 2: On mobile data -> Quality > (hidden on Windows desktop)
          if (!isWindowsDesktop) ...[
            InkWell(
              onTap: () => _showQualitySelectorModal(context, isWiFi: false),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                child: Row(
                  children: [
                    Icon(Icons.signal_cellular_alt_rounded, size: 19, color: theme.textSecondary),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        "On mobile data",
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: theme.textPrimary),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      fit: FlexFit.loose,
                      child: Text(
                        _formatQualityShort(_settings.cellularQuality),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13, color: theme.textMuted),
                      ),
                    ),
                    const SizedBox(width: 2),
                    Icon(Icons.chevron_right_rounded, size: 18, color: theme.textMuted),
                  ],
                ),
              ),
            ),
            Divider(color: theme.borderSubtle, height: 1, indent: 48),
          ],

          // Row 3: Dolby Atmos -> Subtitle & Pill Switch
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              children: [
                Icon(Icons.surround_sound_rounded, size: 22, color: theme.textSecondary),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        "Dolby Atmos",
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: theme.textPrimary),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        "Play the more immersive, surround version of a song when there is one.",
                        style: TextStyle(fontSize: 11.5, color: theme.textMuted, height: 1.25),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                ArgonPillSwitch(
                  value: _settings.dolbyAtmosEnabled,
                  onChanged: (val) {
                    _settings.setDolbyAtmosEnabled(val);
                    _settings.setSpatialAudio(val);
                    widget.controller.updateSpatialAudio(
                      val,
                      mode: val ? SpatialMode.dolbyAtmos : null,
                    );
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _formatQualityShort(AudioQualityTier tier) {
    switch (tier) {
      case AudioQualityTier.lossless:
        return "Lossless";
      case AudioQualityTier.ultra:
        return "Ultra 320k";
      case AudioQualityTier.high:
        return "High";
      case AudioQualityTier.medium:
        return "Medium";
      case AudioQualityTier.low:
        return "Low";
    }
  }

  void _showQualitySelectorModal(BuildContext context, {required bool isWiFi}) {
    final current = isWiFi ? _settings.wiFiQuality : _settings.cellularQuality;
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) {
        return Container(
          decoration: BoxDecoration(
            color: theme.isLight ? Colors.white : const Color(0xFF141419),
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
            border: Border.all(color: theme.borderSubtle),
          ),
          padding: EdgeInsets.fromLTRB(20, 16, 20, MediaQuery.of(ctx).padding.bottom + 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: theme.borderSubtle,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                isWiFi ? "On Wi-Fi Streaming Quality" : "On Mobile Data Streaming Quality",
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: theme.textPrimary),
              ),
              const SizedBox(height: 4),
              Text(
                "Select streaming resolution for ${isWiFi ? 'Wi-Fi networks' : 'cellular data'}",
                style: TextStyle(fontSize: 12, color: theme.textSecondary),
              ),
              const SizedBox(height: 16),
              ...AudioQualityTier.values.reversed.map((tier) {
                final isSelected = tier == current;
                return InkWell(
                  onTap: () {
                    if (isWiFi) {
                      _settings.setWiFiQuality(tier);
                    } else {
                      _settings.setCellularQuality(tier);
                    }
                    unawaited(widget.controller.reloadCurrentTrackForQualityChange());
                    Navigator.pop(ctx);
                  },
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    decoration: BoxDecoration(
                      color: isSelected ? theme.accent.withValues(alpha: 0.12) : theme.surfaceElevated,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: isSelected ? theme.accent : theme.borderSubtle,
                        width: isSelected ? 1.5 : 1.0,
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          isSelected ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
                          size: 20,
                          color: isSelected ? theme.accent : theme.textMuted,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                tier.displayName,
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: isSelected ? FontWeight.bold : FontWeight.w600,
                                  color: isSelected ? theme.accent : theme.textPrimary,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                tier.description,
                                style: TextStyle(fontSize: 11, color: theme.textSecondary),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }),
            ],
          ),
        );
      },
    );
  }

  Widget _buildCategoriesList({required bool isDesktop}) {
    final count = _categories.length;
    return Container(
      decoration: BoxDecoration(
        color: theme.isLight ? Colors.black.withValues(alpha: 0.03) : theme.surfaceCard,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: theme.borderSubtle),
      ),
      child: Column(
        children: [
          for (int index = 0; index < count; index++) ...[
            if (index > 0)
              Divider(color: theme.borderSubtle, height: 1, indent: 52),
            _buildCategoryRow(_categories[index], index, count, isDesktop),
          ],
        ],
      ),
    );
  }

  Widget _buildCategoryRow(_SettingsCategoryItem cat, int index, int count, bool isDesktop) {
    final isSelected = isDesktop && (_activeCategory ?? 'audio') == cat.id;
    final isCore = _coreCategoryIds.contains(cat.id);
    return InkWell(
      onTap: () => setState(() => _activeCategory = cat.id),
      borderRadius: BorderRadius.vertical(
        top: index == 0 ? const Radius.circular(20) : Radius.zero,
        bottom: index == count - 1 ? const Radius.circular(20) : Radius.zero,
      ),
      child: Container(
        color: isSelected ? theme.accent.withValues(alpha: 0.12) : Colors.transparent,
        padding: EdgeInsets.symmetric(horizontal: 16, vertical: isCore ? 12.5 : 10.5),
        child: Row(
          children: [
            Container(
              width: isCore ? 32 : 28,
              height: isCore ? 32 : 28,
              decoration: BoxDecoration(
                color: isSelected
                    ? theme.accent.withValues(alpha: 0.20)
                    : (isCore ? theme.surfaceElevated : theme.surfaceElevated.withValues(alpha: 0.55)),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(
                cat.icon,
                size: isCore ? 18 : 16,
                color: isSelected
                    ? theme.accent
                    : (isCore ? theme.textPrimary.withValues(alpha: 0.88) : theme.textMuted),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                cat.title,
                style: TextStyle(
                  fontSize: isCore ? 14.5 : 13.5,
                  fontWeight: isSelected ? FontWeight.bold : (isCore ? FontWeight.w600 : FontWeight.w400),
                  color: isSelected ? theme.accent : (isCore ? theme.textPrimary : theme.textSecondary),
                ),
              ),
            ),
            if (isCore && !isSelected)
              Container(
                width: 5,
                height: 5,
                margin: const EdgeInsets.only(right: 6),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: theme.accent.withValues(alpha: 0.45),
                ),
              ),
            Icon(
              Icons.chevron_right_rounded,
              size: 18,
              color: isSelected ? theme.accent : theme.textMuted,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSectionForCategory(String id) {
    switch (id) {
      case 'audio':
      case 'audio_quality':
        return _buildAudioSection();
      case 'downloads':
        return _buildDownloadsSection();
      case 'playback':
        return _buildPlaybackSection();
      case 'content_pref':
        return _buildContentPreferencesSection();
      case 'appearance':
        return _buildAppearanceSection();
      case 'minimalist':
        return _buildMinimalistModeSection();
      case 'desktop_widgets':
        return _buildDesktopWidgetSection();
      case 'argonman_companion':
        return _buildArgonManCompanionSection();
      case 'performance':
        return _buildPerformanceSection();
      case 'local_music':
        return _buildLocalMusicSection();
      case 'storage':
        return _buildStorageSection();
      case 'your_data':
        return _buildYourDataSection();
      case 'miscellaneous':
        return _buildMiscellaneousSection();
      case 'language':
        return _buildLanguageSection();
      case 'headset':
        return _buildHeadsetSection();
      case 'shortcuts':
        return _buildShortcutsSection();
      case 'visualizer':
        return _buildVisualizerSection();
      case 'integrations':
        return _buildAccountAndIntegrationsSection();
      case 'gemini_ai':
        return _buildGeminiAiSection();
      case 'lyrics':
        return _buildLyricsSourcesSection();
      case 'updates':
        return _buildUpdatesSection();
      case 'audiolab':
        return _buildAudioLabSection();
      case 'addons':
        return _buildAddonsSection();
      case 'support':
        return _buildSupportSection();
      default:
        return _buildAudioSection();
    }
  }

  Widget _buildSearchResultsScrollView() {
    final List<Widget> matched = _collectSearchMatchedSections();
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(28, 20, 28, 48),
      itemCount: 1 + (matched.isEmpty ? 1 : matched.length),
      itemBuilder: (context, index) {
        if (index == 0) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildSettingsHeader(),
              const SizedBox(height: 18),
              _buildSearchBar(),
              const SizedBox(height: 24),
            ],
          );
        }
        if (matched.isEmpty) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 48),
              child: Column(
                children: [
                  Icon(Icons.search_off_rounded, size: 48, color: theme.textMuted),
                  const SizedBox(height: 12),
                  Text(
                    "No settings found for \"$_searchQuery\"",
                    style: TextStyle(color: theme.textSecondary, fontSize: 14),
                  ),
                ],
              ),
            ),
          );
        }
        return matched[index - 1];
      },
    );
  }

  List<Widget> _collectSearchMatchedSections() {
    final List<Widget> matched = [];

    // 1. AUDIO & LOSSLESS
    if (_matchesSearch("Audio & Lossless", ["audio", "wi-fi", "cellular", "dolby atmos", "dolby resonance", "dirac live", "dts:x", "dts", "meridian", "thx", "lossless", "flac", "monochrome", "bitrate", "stream", "bit-perfect", "wasapi", "usb dac", "loudness", "equalizer", "eq", "spatial", "8d", "speaker", "output device", "precision"]))
      matched.add(RepaintBoundary(child: _buildAudioSection()));

    // 2. PLAYBACK
    if (_matchesSearch("Playback", ["playback", "crossfade", "automix", "skip silence", "resume", "swipe", "repeat", "volume bar", "stop music", "music-only"]))
      matched.add(RepaintBoundary(child: _buildPlaybackSection()));

    // 2b. CONTENT PREFERENCES
    if (_matchesSearch("Content Preferences", ["sources", "catalog", "video", "music video", "explicit", "a/v sync", "subsonic"]))
      matched.add(RepaintBoundary(child: _buildContentPreferencesSection()));

    // 3. APPEARANCE
    if (_matchesSearch("Appearance & Themes", ["theme", "liquid glass", "cover art", "appearance", "glow", "progress bar", "holodeck", "pixel shift", "dynamic", "accent"]))
      matched.add(RepaintBoundary(child: _buildAppearanceSection()));

    // 3b. PERFORMANCE
    if (_matchesSearch("Performance", ["performance", "gpu", "battery", "motion", "transparency", "blur", "scroll"]))
      matched.add(RepaintBoundary(child: _buildPerformanceSection()));

    // 3c. MINIMALIST MODE
    if (_matchesSearch("Minimalist Mode", ["minimal", "minimalist", "clean", "focus", "cinematic", "distraction", "compact", "hairline", "badges", "studio", "editorial", "fluid", "frosted"]))
      matched.add(RepaintBoundary(child: _buildMinimalistModeSection()));

    // 3d. WINDOWS DESKTOP WIDGETS & AMBIENT KINETIC STAGE
    if (_matchesSearch("Desktop Widgets & Ambient Kinetic Stage", ["widget", "desktop", "vinyl", "visualizer", "floating", "lyrics", "overlay", "orbital", "fps", "constellation", "kinetic", "echo wave", "scale"]))
      matched.add(RepaintBoundary(child: _buildDesktopWidgetSection()));

    // 3e. ARGONMAN COMPANION
    if (_matchesSearch("ArgonMan Companion", ["argonman", "snowman", "companion", "guide", "tutorial", "rewind", "walkthrough", "help"]))
      matched.add(RepaintBoundary(child: _buildArgonManCompanionSection()));

    // 3f. LANGUAGE
    if (_matchesSearch("Language", ["language", "romanization", "translation", "english", "spanish", "french", "german", "japanese"]))
      matched.add(RepaintBoundary(child: _buildLanguageSection()));

    // HEADSET & BLUETOOTH CONTROLS
    if (_matchesSearch("Earphone & Bluetooth Buttons", ["headset", "earphone", "bluetooth", "airpods", "buttons", "multi-tap", "car", "media button", "battery"]))
      matched.add(RepaintBoundary(child: _buildHeadsetSection()));

    // SHORTCUTS
    if (_matchesSearch("Shortcuts", ["keyboard", "hotkeys", "keybindings", "rebind", "media keys", "cheat sheet", "space"]))
      matched.add(RepaintBoundary(child: _buildShortcutsSection()));

    // AUDIO VISUALIZER
    if (_matchesSearch("Audio Visualizer", ["visualizer", "spectrum", "3d", "bars", "ring", "terrain", "particles", "beat", "fft"]))
      matched.add(RepaintBoundary(child: _buildVisualizerSection()));

    // 4. ACCOUNT AND INTEGRATIONS
    if (_matchesSearch("Account and Integrations", ["google", "youtube", "last.fm", "spotify", "discord", "rpc", "listen together", "scrobble", "playlist import"]))
      matched.add(RepaintBoundary(child: _buildAccountAndIntegrationsSection()));

    // 5. DOWNLOADS
    if (_matchesSearch("Downloads", ["offline", "wi-fi only", "export downloads", "quality"]))
      matched.add(RepaintBoundary(child: _buildDownloadsSection()));

    // 6. LYRICS SOURCES
    if (_matchesSearch("Lyrics Sources", ["lrclib", "synced lyrics", "captions", "genius", "betterlyrics", "tags"]))
      matched.add(RepaintBoundary(child: _buildLyricsSourcesSection()));

    // 7. LOCAL MUSIC
    if (_matchesSearch("Local Music", ["folders", "scan", "flac", "non-music", "filter audio"]))
      matched.add(RepaintBoundary(child: _buildLocalMusicSection()));

    // 8. STORAGE
    if (_matchesSearch("Storage", ["cache", "clear image cache", "song cache", "limit"]))
      matched.add(RepaintBoundary(child: _buildStorageSection()));

    // 9. YOUR DATA
    if (_matchesSearch("Your Data", ["replay", "stats", "genres", "musicbrainz", "export", "import", "backup", "restore"]))
      matched.add(RepaintBoundary(child: _buildYourDataSection()));

    // 10. MISCELLANEOUS
    if (_matchesSearch("Miscellaneous", ["swipe", "repeat", "recents", "volume bar", "explicit", "language", "debug", "legal"]))
      matched.add(RepaintBoundary(child: _buildMiscellaneousSection()));

    // 11. AI MUSIC INTELLIGENCE
    if (_matchesSearch("AI Music Intelligence", ["gemini", "ai", "ai dj", "dj", "commentary", "insights", "api key", "intelligence", "prompts", "models"]))
      matched.add(RepaintBoundary(child: _buildGeminiAiSection()));

    // 12. UPDATES & ABOUT
    if (_matchesSearch("Updates & About", ["update", "version", "install", "apk", "exe", "releases", "changelog", "engine"]))
      matched.add(RepaintBoundary(child: _buildUpdatesSection()));

    // 13. ARGON AUDIO LAB (ONLY FOR PROFESSIONALS)
    if (_matchesSearch("Argon Audio Lab Only for Professionals", ["audio lab", "professional", "dsp", "signal chain", "spectrum", "loudness", "crossfeed", "convolution", "ir", "abx", "preset"]))
      matched.add(RepaintBoundary(child: _buildAudioLabSection()));

    // 13b. BUILT-IN ADDONS
    if (_matchesSearch("Built-in Addons", ["addons", "plugins", "extensions", "modules", "lossless", "flac", "canvas", "motion", "fingerprinting", "discord", "last.fm", "8d audio", "listen together", "gemini"]))
      matched.add(RepaintBoundary(child: _buildAddonsSection()));

    // 14. SUPPORT
    if (_matchesSearch("Support ArgonMusic", ["support", "donate", "upi", "github", "releases", "qr"]))
      matched.add(RepaintBoundary(child: _buildSupportSection()));

    return matched;
  }

  // ==========================================
  // SECTION 1: ACCOUNT & INTEGRATIONS
  // ==========================================
  Widget _buildAccountAndIntegrationsSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionHeader("Account & Integrations", Icons.account_circle_rounded),
        GlassContainer(
          useBackdropFilter: false,
          padding: const EdgeInsets.all(20),
          borderRadius: ArgonRadii.radiusLg,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Google / YouTube Music Account
              ListenableBuilder(
                listenable: Listenable.merge([_auth, YouTubeLibrarySyncService.instance]),
                builder: (context, _) {
                  final isAuth = _auth.isAuthenticated;
                  final sync = YouTubeLibrarySyncService.instance;
                  final syncSummary = sync.isSyncing
                      ? 'Syncing playlists, albums & liked songs...'
                      : sync.lastResult?.toUserMessage();
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 12,
                        runSpacing: 10,
                        children: [
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text("Google & YouTube Music", style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: theme.textPrimary)),
                              const SizedBox(height: 2),
                              Text(
                                isAuth ? "Signed in as ${_auth.userEmail ?? 'Google Account'}" : "Signed out (Anonymous guest mode active)",
                                style: TextStyle(fontSize: 12, color: isAuth ? theme.accent : theme.textSecondary),
                              ),
                              if (isAuth && syncSummary != null) ...[
                                const SizedBox(height: 2),
                                Text(
                                  syncSummary,
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: (sync.lastResult?.hasError ?? false) ? const Color(0xFFEF4444) : theme.textMuted,
                                  ),
                                ),
                              ],
                            ],
                          ),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              ElevatedButton.icon(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: isAuth ? Colors.red.withValues(alpha: 0.25) : theme.accent,
                                  foregroundColor: isAuth ? theme.textPrimary : theme.playButtonForeground,
                                  side: isAuth ? BorderSide(color: Colors.red.withValues(alpha: 0.4)) : BorderSide.none,
                                  elevation: 0,
                                ),
                                icon: Icon(isAuth ? Icons.logout_rounded : Icons.login_rounded, size: 16),
                                label: Text(
                                  isAuth ? "Sign Out" : "Sign in with Google",
                                  style: const TextStyle(fontWeight: FontWeight.w600),
                                ),
                                onPressed: _auth.isLoading
                                    ? null
                                    : () async {
                                        if (isAuth) {
                                          await _auth.signOut();
                                          if (context.mounted) {
                                            ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Signed out. Session wiped.")));
                                          }
                                        } else {
                                          final ok = await _auth.signInWithGoogle(context: context);
                                          if (context.mounted) {
                                            final err = _auth.lastSignInError;
                                            ScaffoldMessenger.of(context).showSnackBar(
                                              SnackBar(
                                                content: Text(
                                                  ok
                                                      ? "Connected! Syncing your playlists, albums & liked songs..."
                                                      : (err ?? "Sign-in cancelled"),
                                                ),
                                              ),
                                            );
                                          }
                                        }
                                      },
                              ),
                              if (isAuth)
                                OutlinedButton.icon(
                                  key: const Key('sync_library_now_btn'),
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: theme.textPrimary,
                                    side: BorderSide(color: theme.borderLight),
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                  ),
                                  icon: sync.isSyncing
                                      ? SizedBox(
                                          width: 13,
                                          height: 13,
                                          child: CircularProgressIndicator(strokeWidth: 2, color: theme.accent),
                                        )
                                      : const Icon(Icons.sync_rounded, size: 15),
                                  label: Text(sync.isSyncing ? "Syncing..." : "Sync Library", style: const TextStyle(fontSize: 12)),
                                  onPressed: sync.isSyncing
                                      ? null
                                      : () async {
                                          final res = await sync.syncNow(widget.controller.database, force: true);
                                          if (context.mounted && res != null) {
                                            ScaffoldMessenger.of(context).showSnackBar(
                                              SnackBar(content: Text(res.toUserMessage())),
                                            );
                                          }
                                        },
                                ),
                              if (isAuth)
                                OutlinedButton.icon(
                                  key: const Key('pair_with_tv_btn'),
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: theme.accent,
                                    side: BorderSide(color: theme.accent.withValues(alpha: 0.45)),
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                  ),
                                  icon: const Icon(Icons.tv_rounded, size: 14),
                                  label: const Text("Pair with TV", style: TextStyle(fontSize: 12)),
                                  onPressed: () => PhoneToTvPairDialog.show(context),
                                ),
                            ],
                          ),
                        ],
                      ),
                      if (!isAuth) ...[
                        const SizedBox(height: 8),
                        InkWell(
                          onTap: () => setState(() => _showAdvancedAccountOptions = !_showAdvancedAccountOptions),
                          borderRadius: BorderRadius.circular(8),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  _showAdvancedAccountOptions ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                                  size: 16,
                                  color: theme.textMuted,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  "Trouble signing in? Advanced options",
                                  style: TextStyle(fontSize: 11.5, color: theme.textMuted, fontWeight: FontWeight.w500),
                                ),
                              ],
                            ),
                          ),
                        ),
                        if (_showAdvancedAccountOptions) ...[
                          const SizedBox(height: 8),
                          OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: theme.textSecondary,
                              side: BorderSide(color: theme.borderLight),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            ),
                            icon: const Icon(Icons.vpn_key_outlined, size: 14),
                            label: const Text("Paste Cookie (Advanced Fallback)", style: TextStyle(fontSize: 12)),
                            onPressed: () async {
                              final ok = await ManualCookieDialog.show(context);
                              if (ok && context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(content: Text("Connected! Syncing your playlists, albums & liked songs...")),
                                );
                              }
                            },
                          ),
                        ],
                      ],
                      _buildEngineStatusWidget(),
                    ],
                  );
                },
              ),
              Divider(color: theme.dividerColor, height: 28),

              // Last.fm Scrobbling
              _buildSwitchTile(
                title: Text("Last.fm Scrobbling", style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary)),
                subtitle: Text("Scrobble played tracks to your Last.fm profile automatically", style: TextStyle(color: theme.textSecondary, fontSize: 12)),
                value: _settings.lastFmEnabled,
                activeColor: theme.accent,
                onChanged: (val) => _settings.setLastFmEnabled(val),
              ),
              if (_settings.lastFmEnabled) ...[
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _lastFmUserController,
                        style: TextStyle(fontSize: 13, color: theme.textPrimary),
                        decoration: InputDecoration(labelText: "Last.fm Username", isDense: true, border: OutlineInputBorder()),
                        onChanged: (val) => _settings.setLastFmCredentials(username: val, sessionKey: _lastFmKeyController.text),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextField(
                        controller: _lastFmKeyController,
                        obscureText: true,
                        style: TextStyle(fontSize: 13, color: theme.textPrimary),
                        decoration: InputDecoration(labelText: "Session Key / Token", isDense: true, border: OutlineInputBorder()),
                        onChanged: (val) => _settings.setLastFmCredentials(username: _lastFmUserController.text, sessionKey: val),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text("Scrobble Trigger Point", style: TextStyle(fontSize: 12, color: theme.textSecondary)),
                    Text("${_settings.lastFmScrobblePercent}% of track", style: TextStyle(fontSize: 12, color: theme.accent, fontWeight: FontWeight.bold)),
                  ],
                ),
                Slider(
                  value: _settings.lastFmScrobblePercent.toDouble(),
                  min: 50.0,
                  max: 100.0,
                  divisions: 10,
                  activeColor: theme.accent,
                  inactiveColor: theme.sliderInactiveTrack,
                  onChanged: (val) => _settings.setLastFmScrobblePercent(val.toInt()),
                ),
              ],
              Divider(color: theme.dividerColor, height: 28),

              // Discord Rich Presence (Windows official local IPC + Android official Discord Social SDK; hidden on TV)
              if (_settings.tvModeEnabled)
                const SizedBox.shrink()
              else if (!Platform.isWindows && !Platform.isAndroid)
                Container(
                  padding: const EdgeInsets.all(14),
                  margin: const EdgeInsets.symmetric(vertical: 8),
                  decoration: BoxDecoration(
                    color: theme.surfaceCard,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: theme.borderSubtle),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.headset_off_rounded, color: theme.textMuted, size: 22),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              "Discord Rich Presence",
                              style: TextStyle(fontWeight: FontWeight.w600, color: theme.textSecondary),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              "Supported on Windows Desktop and Android via Discord's official SDK.",
                              style: TextStyle(color: theme.textMuted, fontSize: 11, height: 1.35),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                )
              else ...[
                _buildSwitchTile(
                  contentPadding: EdgeInsets.zero,
                  secondary: const Icon(Icons.headset_rounded, color: Color(0xFF5865F2), size: 20),
                  title: Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      Text("Discord Rich Presence", style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary)),
                      FutureBuilder<String>(
                        future: _discordStatusFuture,
                        builder: (context, snapshot) {
                          final status = snapshot.data ?? (_settings.discordRichPresence ? "Checking..." : "Disabled");
                          Color badgeColor = theme.textMuted;
                          if (status.startsWith("Connected") || status.startsWith("Ready")) {
                            badgeColor = const Color(0xFF57F287);
                          } else if (status.startsWith("Connecting")) {
                            badgeColor = const Color(0xFF5865F2);
                          } else if (status.contains("Discord not") || status.contains("not installed") || status.contains("Missing") || status.contains("Link Discord") || status.contains("cancelled") || status.contains("expired")) {
                            badgeColor = const Color(0xFFFEE75C);
                          } else if (status.startsWith("Error") || status.startsWith("ERROR:") || status.contains("Invalid") || status.contains("failed") || status.contains("unavailable")) {
                            badgeColor = const Color(0xFFED4245);
                          }
                          return Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: badgeColor.withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(color: badgeColor.withValues(alpha: 0.5)),
                            ),
                            child: Text(
                              status.toUpperCase(),
                              style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: badgeColor),
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                  subtitle: Text(
                    Platform.isAndroid
                        ? "Broadcast 'Listening to ArgonMusic', track, artist, album art, live progress timer, and the ArgonMusic Website button via the official Discord Android app"
                        : "Broadcast 'Listening to ArgonMusic', track, artist, album art, live progress timer, and the ArgonMusic Website button to Discord Desktop",
                    style: TextStyle(color: theme.textSecondary, fontSize: 12),
                  ),
                  value: _settings.discordRichPresence,
                  activeColor: const Color(0xFF5865F2),
                  onChanged: (val) {
                    _settings.setDiscordRichPresence(val);
                    if (val) {
                      DiscordRpcService().updateActivity(
                        widget.controller.currentTrack,
                        isPlaying: widget.controller.isPlaying,
                        positionMs: widget.controller.positionMs,
                      );
                    } else {
                      DiscordRpcService().clearActivity();
                    }
                    _refreshDiscordStatus();
                    setState(() {});
                  },
                ),
                if (_settings.discordRichPresence) ...[
                  Padding(
                    padding: const EdgeInsets.only(left: 16.0, top: 4.0),
                    child: Column(
                      children: [
                        // Discord client instruction notice
                        Container(
                          padding: const EdgeInsets.all(12),
                          margin: const EdgeInsets.symmetric(vertical: 6),
                          decoration: BoxDecoration(
                            color: const Color(0xFF5865F2).withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: const Color(0xFF5865F2).withValues(alpha: 0.3)),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  const Icon(Icons.info_outline_rounded, color: Color(0xFF5865F2), size: 16),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Text("Discord Client Setting Required", style: TextStyle(fontWeight: FontWeight.bold, color: theme.textPrimary, fontSize: 12)),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                Platform.isAndroid
                                    ? "Make sure the official Discord Android app is installed and signed in, and enable \"Share your activity\" in Discord Settings → Activity Privacy."
                                    : "In your Discord Desktop App: User Settings → Activity Privacy → enable \"Display current activity as a status message\".",
                                style: TextStyle(color: theme.textSecondary, fontSize: 11, height: 1.3),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                "Note: Discord hides your own Rich Presence buttons when viewing your own profile. View from a second account or friend to verify the 'ArgonMusic Website' button.",
                                style: TextStyle(color: theme.textMuted, fontSize: 10, fontStyle: FontStyle.italic),
                              ),
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  ElevatedButton.icon(
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: const Color(0xFF5865F2),
                                      foregroundColor: Colors.white,
                                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                      textStyle: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
                                    ),
                                    icon: const Icon(Icons.send_rounded, size: 14),
                                    label: const Text("Test Presence Now"),
                                      onPressed: () async {
                                        ScaffoldMessenger.of(context).showSnackBar(
                                          SnackBar(
                                            content: Text(Platform.isAndroid
                                                ? "Sending 'Listening to ArgonMusic' test presence via Discord Social SDK..."
                                                : "Sending 'Listening to ArgonMusic' test presence to Discord Desktop..."),
                                            duration: const Duration(seconds: 1),
                                          ),
                                        );
                                        final ok = await DiscordRpcService().sendTestActivity();
                                        if (Platform.isAndroid) {
                                          await Future<void>.delayed(const Duration(milliseconds: 900));
                                        }
                                        if (!mounted) return;
                                        _refreshDiscordStatus();
                                        setState(() {});
                                        final latestStatus = Platform.isAndroid ? await DiscordRpcService().getStatus() : '';
                                        if (!mounted) return;
                                        _refreshDiscordStatus();
                                        final succeeded = Platform.isAndroid
                                            ? (latestStatus.startsWith('Connected') || latestStatus.startsWith('Connecting'))
                                            : ok;
                                        ScaffoldMessenger.of(context).showSnackBar(
                                          SnackBar(
                                            content: Text(succeeded
                                                ? "Discord Presence updated! ('Listening to ArgonMusic' + Website button)"
                                                : (Platform.isAndroid
                                                    ? "Android RPC: $latestStatus"
                                                    : "Could not send presence. Make sure Discord Desktop is running.")),
                                            backgroundColor: succeeded ? const Color(0xFF57F287) : Colors.redAccent,
                                          ),
                                        );
                                      },
                                    ),
                                  if (Platform.isAndroid)
                                    FutureBuilder<bool>(
                                      future: DiscordRpcService().isAndroidDiscordLinked(),
                                      builder: (context, linkedSnap) {
                                        final isLinked = linkedSnap.data == true;
                                        return OutlinedButton.icon(
                                          style: OutlinedButton.styleFrom(
                                            foregroundColor: isLinked ? const Color(0xFF57F287) : const Color(0xFF5865F2),
                                            side: BorderSide(
                                              color: isLinked
                                                  ? const Color(0xFF57F287).withValues(alpha: 0.6)
                                                  : const Color(0xFF5865F2).withValues(alpha: 0.6),
                                            ),
                                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                            textStyle: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
                                          ),
                                          icon: Icon(isLinked ? Icons.link_off_rounded : Icons.link_rounded, size: 14),
                                          label: Text(isLinked ? "Unlink Discord" : "Link Discord Account"),
                                          onPressed: () async {
                                            if (isLinked) {
                                              await DiscordRpcService().unlinkDiscordAccount();
                                              if (!mounted) return;
                                              _refreshDiscordStatus();
                                              setState(() {});
                                            } else {
                                              final res = await DiscordRpcService().linkDiscordAccount();
                                              if (!mounted) return;
                                              if (res.ok) {
                                                await DiscordRpcService().updateActivity(
                                                  widget.controller.currentTrack ??
                                                      const Track(
                                                        id: 'test_track_discord_rpc',
                                                        title: 'ArgonMusic Hi-Res Audio',
                                                        artistName: 'ArgonMusic Team',
                                                        albumName: 'Argon Audio Engine',
                                                        durationMs: 180000,
                                                        sourceProviderId: 'local',
                                                        isLossless: true,
                                                      ),
                                                  isPlaying: widget.controller.currentTrack != null
                                                      ? widget.controller.isPlaying
                                                      : true,
                                                  positionMs: widget.controller.currentTrack != null
                                                      ? widget.controller.positionMs
                                                      : 0,
                                                );
                                              }
                                              if (!mounted) return;
                                              _refreshDiscordStatus();
                                              setState(() {});
                                              ScaffoldMessenger.of(context).showSnackBar(
                                                SnackBar(
                                                  content: Text(res.ok
                                                      ? "Discord account linked! Rich Presence connected."
                                                      : "Discord link: ${res.message}"),
                                                  backgroundColor: res.ok ? const Color(0xFF57F287) : Colors.redAccent,
                                                ),
                                              );
                                            }
                                          },
                                        );
                                      },
                                    ),
                                  OutlinedButton.icon(
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: theme.textPrimary,
                                      side: BorderSide(color: theme.borderSubtle),
                                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                      textStyle: const TextStyle(fontSize: 11),
                                    ),
                                    icon: const Icon(Icons.edit_note_rounded, size: 14),
                                    label: Text("App ID: ${_settings.discordCustomClientId.isEmpty ? 'Default' : 'Custom'}"),
                                    onPressed: () {
                                      final textCtrl = TextEditingController(text: _settings.discordCustomClientId);
                                      showDialog(
                                        context: context,
                                        builder: (ctx) => AlertDialog(
                                          backgroundColor: theme.surfaceCard,
                                          title: Text("Discord Application ID", style: TextStyle(color: theme.textPrimary)),
                                          content: Column(
                                            mainAxisSize: MainAxisSize.min,
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                "Leave empty to use ArgonMusic's default presence config, or enter your own Discord Application ID from https://discord.com/developers/applications.",
                                                style: TextStyle(color: theme.textSecondary, fontSize: 12),
                                              ),
                                              const SizedBox(height: 12),
                                              TextField(
                                                controller: textCtrl,
                                                style: TextStyle(color: theme.textPrimary),
                                                decoration: InputDecoration(
                                                  hintText: "Enter Application Client ID",
                                                  hintStyle: TextStyle(color: theme.textMuted),
                                                  border: const OutlineInputBorder(),
                                                ),
                                              ),
                                            ],
                                          ),
                                          actions: [
                                            TextButton(
                                              onPressed: () => Navigator.of(ctx).pop(),
                                              child: const Text("Cancel"),
                                            ),
                                            TextButton(
                                              onPressed: () {
                                                _settings.setDiscordCustomClientId(textCtrl.text.trim());
                                                DiscordRpcService().disconnect();
                                                Navigator.of(ctx).pop();
                                                setState(() {});
                                              },
                                              child: const Text("Save"),
                                            ),
                                          ],
                                        ),
                                      );
                                    },
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        _buildSwitchTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text("Show Website Button", style: TextStyle(fontWeight: FontWeight.w500, color: theme.textPrimary, fontSize: 13)),
                          subtitle: Text("Attaches 'ArgonMusic Website' button linking to https://argonmusic.vercel.app", style: TextStyle(color: theme.textSecondary, fontSize: 11)),
                          value: _settings.discordRpcShowWebsiteButton,
                          activeColor: const Color(0xFF5865F2),
                          onChanged: (val) {
                            _settings.setDiscordRpcShowWebsiteButton(val);
                            DiscordRpcService().updateActivity(
                              widget.controller.currentTrack,
                              isPlaying: widget.controller.isPlaying,
                              positionMs: widget.controller.positionMs,
                            );
                            setState(() {});
                          },
                        ),
                        _buildSwitchTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text("Hide While Paused", style: TextStyle(fontWeight: FontWeight.w500, color: theme.textPrimary, fontSize: 13)),
                          subtitle: Text("Clears presence activity immediately when playback is paused", style: TextStyle(color: theme.textSecondary, fontSize: 11)),
                          value: _settings.discordRpcHideWhilePaused,
                          activeColor: const Color(0xFF5865F2),
                          onChanged: (val) {
                            _settings.setDiscordRpcHideWhilePaused(val);
                            DiscordRpcService().updateActivity(
                              widget.controller.currentTrack,
                              isPlaying: widget.controller.isPlaying,
                              positionMs: widget.controller.positionMs,
                            );
                            setState(() {});
                          },
                        ),
                        _buildSwitchTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text("Incognito Mode (Hide Track Details)", style: TextStyle(fontWeight: FontWeight.w500, color: theme.textPrimary, fontSize: 13)),
                          subtitle: Text("Broadcasts 'Listening to music' instead of title & artist name for privacy", style: TextStyle(color: theme.textSecondary, fontSize: 11)),
                          value: _settings.discordRpcHideDetails,
                          activeColor: const Color(0xFF5865F2),
                          onChanged: (val) {
                            _settings.setDiscordRpcHideDetails(val);
                            DiscordRpcService().updateActivity(
                              widget.controller.currentTrack,
                              isPlaying: widget.controller.isPlaying,
                              positionMs: widget.controller.positionMs,
                            );
                            setState(() {});
                          },
                        ),
                      ],
                    ),
                  ),
                ],
              ],
              Divider(color: theme.dividerColor, height: 28),

              // Playlist Import & Social Sync
              Wrap(
                spacing: 12,
                runSpacing: 10,
                children: [
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFFFF0033),
                      side: const BorderSide(color: Color(0xFFFF0033)),
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    ),
                    icon: const Icon(Icons.playlist_add_rounded, size: 18),
                    label: const Text("Import Online Playlist", style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                    onPressed: () => YouTubePlaylistImportDialog.show(context, widget.controller),
                  ),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFF1DB954),
                      side: const BorderSide(color: Color(0xFF1DB954)),
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    ),
                    icon: const Icon(Icons.playlist_add_rounded, size: 18),
                    label: const Text("Import External Playlist", style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                    onPressed: () => showSpotifyImportDialog(context, widget.controller),
                  ),
                  ListenableBuilder(
                    listenable: ListenTogetherService(),
                    builder: (context, _) {
                      final lt = ListenTogetherService();
                      return OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: theme.accent,
                          side: BorderSide(color: theme.accent),
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                        ),
                        icon: const Icon(Icons.group_work_rounded, size: 18),
                        label: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Flexible(
                              child: Text(
                                "Listen Together",
                                style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            if (lt.isSessionActive) ...[
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                                decoration: BoxDecoration(
                                  color: Colors.greenAccent.withValues(alpha: 0.18),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(
                                  lt.roomCode ?? "LIVE",
                                  style: const TextStyle(
                                    fontSize: 8.5,
                                    fontWeight: FontWeight.bold,
                                    color: Colors.greenAccent,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        onPressed: () => showListenTogetherModal(context, widget.controller),
                      );
                    },
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 28),
      ],
    );
  }

  // ==========================================
  // SECTION 2: AUDIO QUALITY
  // ==========================================
  // ==========================================
  // SECTION 2: AUDIO & LOSSLESS
  // ==========================================
  Widget _buildAudioSection() {
    final activeDevice = widget.controller.activeAudioDeviceName;
    final hasPendingSwitch = widget.controller.pendingAudioDeviceId.isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionHeader("Audio & Lossless", Icons.graphic_eq_rounded),
        ArgonAudioSpotlightDeck(
          controller: widget.controller,
          onOpenAudioQuality: () => setState(() => _activeCategory = 'audio'),
          onOpenTransition: () => setState(() => _activeCategory = 'playback'),
        ),
        const SizedBox(height: 16),
        GlassContainer(
          useBackdropFilter: false,
          padding: const EdgeInsets.all(20),
          borderRadius: ArgonRadii.radiusLg,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Audio Output Device & Switching Card
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: theme.textPrimary.withValues(alpha: 0.03),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: theme.borderLight),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.speaker_group_rounded, color: theme.accent, size: 22),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                "Active Audio Output Endpoint",
                                style: TextStyle(fontSize: 11, color: theme.textMuted, fontWeight: FontWeight.bold),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                hasPendingSwitch
                                    ? "$activeDevice (Switching on next song)"
                                    : activeDevice,
                                style: TextStyle(fontSize: 13.5, color: theme.textPrimary, fontWeight: FontWeight.w600),
                              ),
                            ],
                          ),
                        ),
                        ElevatedButton.icon(
                          key: const Key('settings_switch_audio_device_btn'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: theme.accent,
                            foregroundColor: theme.playButtonForeground,
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                          icon: const Icon(Icons.swap_horiz_rounded, size: 16),
                          label: const Text("Switch", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                          onPressed: () => AudioOutputDeviceSheet.show(
                            context,
                            controller: widget.controller,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            "Output Precision",
                            style: TextStyle(fontSize: 12.5, color: theme.textSecondary, fontWeight: FontWeight.w500),
                          ),
                        ),
                        ChoiceChip(
                          key: const Key('output_precision_selector'),
                          label: Text(_settings.outputPrecision32Bit ? "32-bit Float" : "16-bit PCM"),
                          selected: true,
                          selectedColor: theme.surfaceElevated,
                          labelStyle: TextStyle(color: theme.accent, fontWeight: FontWeight.bold, fontSize: 11),
                          onSelected: (_) {
                            final newVal = !_settings.outputPrecision32Bit;
                            _settings.setOutputPrecision32Bit(newVal);
                            widget.controller.updateOutputPrecision(is32Bit: newVal);
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text("Audio output precision set to ${newVal ? '32-bit Float' : '16-bit PCM (TPDF Dithered)'}")),
                            );
                          },
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              _buildSwitchTile(
                title: Text("Switch Output Device Between Songs by Default", style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary)),
                subtitle: Text("When enabled, choosing a new audio device queues the switch cleanly for the next track transition", style: TextStyle(color: theme.textSecondary, fontSize: 12)),
                value: _settings.switchAudioDeviceBetweenSongs,
                activeColor: theme.accent,
                onChanged: (val) => _settings.setSwitchAudioDeviceBetweenSongs(val),
              ),
              Divider(color: theme.dividerColor, height: 24),

              // Bit-Perfect Mode
              _buildSwitchTile(
                title: Text(
                  Platform.isAndroid
                      ? "Bit-Perfect Mode (USB DAC Direct Output)"
                      : "Bit-Perfect Mode (Exclusive WASAPI Output)",
                  style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary),
                ),
                subtitle: Text("Feeds raw PCM directly to DAC bypassing OS mixer and EQ (locks volume to 100%)", style: TextStyle(color: theme.textSecondary, fontSize: 12)),
                value: _settings.bitPerfectEnabled,
                activeColor: theme.accent,
                onChanged: (val) {
                  _settings.setBitPerfect(val);
                  widget.controller.reapplyBitPerfectSetting();
                },
              ),
              Divider(color: theme.dividerColor, height: 20),

              // Prefer USB DAC
              _buildSwitchTile(
                title: Text("Prefer USB DAC", style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary)),
                subtitle: Text("Prioritizes external USB DAC endpoints for exclusive hardware lock", style: TextStyle(color: theme.textSecondary, fontSize: 12)),
                value: _settings.preferUsbDac,
                activeColor: theme.accent,
                onChanged: (val) => _settings.setPreferUsbDac(val),
              ),
              Divider(color: theme.dividerColor, height: 20),

              // High-Rate Studio Audio
              _buildSwitchTile(
                title: Text("High-Rate Studio Audio (~256 kbps Opus)", style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary)),
                subtitle: Text("Streams higher-fidelity ~256 kbps Opus/AAC audio streams when authenticated or available", style: TextStyle(color: theme.textSecondary, fontSize: 12)),
                value: _settings.youtubePremiumAudio,
                activeColor: theme.accent,
                onChanged: (val) => _settings.setYoutubePremiumAudio(val),
              ),
              Divider(color: theme.dividerColor, height: 24),

              // Wi-Fi Stream Quality (with IN USE badge)
              _buildDropdownRow<AudioQualityTier>(
                title: "On Wi-Fi Quality",
                badge: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: theme.accent.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text("IN USE", style: TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: theme.accent)),
                ),
                value: _settings.wiFiQuality,
                items: AudioQualityTier.values.map((t) => DropdownMenuItem(value: t, child: Text(t.displayName))).toList(),
                onChanged: (val) {
                  if (val != null) {
                    _settings.setWiFiQuality(val);
                    unawaited(widget.controller.reloadCurrentTrackForQualityChange());
                  }
                },
              ),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Text(
                  _settings.wiFiQuality.description,
                  style: TextStyle(fontSize: 11, color: theme.textMuted, height: 1.3),
                ),
              ),
              Divider(color: theme.dividerColor, height: 24),

              // Mobile Data Stream Quality
              _buildDropdownRow<AudioQualityTier>(
                title: "On Mobile Data Quality",
                value: _settings.cellularQuality,
                items: AudioQualityTier.values.map((t) => DropdownMenuItem(value: t, child: Text(t.displayName))).toList(),
                onChanged: (val) {
                  if (val != null) {
                    _settings.setCellularQuality(val);
                    unawaited(widget.controller.reloadCurrentTrackForQualityChange());
                  }
                },
              ),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Text(
                  _settings.cellularQuality.description,
                  style: TextStyle(fontSize: 11, color: theme.textMuted, height: 1.3),
                ),
              ),
              Divider(color: theme.dividerColor, height: 24),

              // Lossless Sources & Draggable Playback Provider Order
              LosslessSourcesCard(controller: widget.controller),
              const SizedBox(height: 12),

              // Pluggable Lossless Modules (Monochrome FLAC / Archive.org FLAC / Manifest installer)
              _buildSwitchTile(
                title: Text("Pluggable Lossless Modules (Streaming Fallback)", style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary)),
                subtitle: Text(
                  "Resolves FLAC/ALAC streams from configured open lossless modules and automatically falls back to standard streaming if unavailable.",
                  style: TextStyle(color: theme.textSecondary, fontSize: 12),
                ),
                value: _settings.losslessModulesEnabled,
                activeColor: theme.accent,
                onChanged: (val) {
                  _settings.setLosslessModulesEnabled(val);
                  unawaited(widget.controller.reloadCurrentTrackForQualityChange());
                },
              ),
              if (_settings.losslessModulesEnabled)
                ListenableBuilder(
                  listenable: LosslessModuleService.instance,
                  builder: (context, _) {
                    final svc = LosslessModuleService.instance;
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const SizedBox(height: 8),
                        // Honest Lossless FLAC Sources Status Banner
                        Container(
                          margin: const EdgeInsets.only(bottom: 10),
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                          decoration: BoxDecoration(
                            color: theme.textPrimary.withValues(alpha: 0.04),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: theme.borderSubtle),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(Icons.high_quality_rounded, size: 18, color: theme.accent),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Lossless FLAC Addons & Personal Servers',
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w700,
                                        color: theme.textPrimary,
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      'Add any Lossless JSON / manifest.json addon (/search + /stream/{id}), connect a personal OpenSubsonic / Subsonic FLAC server (HTTPS or local LAN), stream Internet Archive Open FLAC, or play local FLAC/WAV/ALAC files.',
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: theme.textSecondary,
                                        height: 1.35,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        ...svc.modules.map((mod) {
                          return Container(
                            margin: const EdgeInsets.only(bottom: 8),
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            decoration: BoxDecoration(
                              color: theme.textPrimary.withValues(alpha: 0.03),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: theme.borderSubtle),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  mod.lastHealthy == true
                                      ? Icons.check_circle_outline_rounded
                                      : (mod.isSubsonic ? Icons.dns_rounded : Icons.extension_rounded),
                                  size: 16,
                                  color: mod.lastHealthy == true ? Colors.greenAccent : theme.accent,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(mod.name, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: theme.textPrimary)),
                                      Text(
                                        mod.lastStatusMessage != null
                                            ? '${mod.manifestUrl ?? mod.baseUrl} • ${mod.lastStatusMessage}'
                                            : ((mod.id == 'in.kouzu.data.muzo' && (mod.apiKey == null || mod.apiKey!.trim().isEmpty))
                                                ? '${mod.baseUrl} • API key required (tap key icon)'
                                                : (mod.manifestUrl ?? mod.baseUrl)),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(fontSize: 10.5, color: theme.textMuted),
                                      ),
                                    ],
                                  ),
                                ),
                                if (!mod.isOpenArchive)
                                  IconButton(
                                    tooltip: 'Configure URL / API Key',
                                    icon: Icon(Icons.key_rounded, size: 16, color: theme.textSecondary),
                                    onPressed: () => _showEditLosslessModuleDialog(mod),
                                  ),
                                IconButton(
                                  tooltip: 'Check module health',
                                  icon: Icon(Icons.network_check_rounded, size: 16, color: theme.accent),
                                  onPressed: () => svc.checkModuleHealth(mod.id),
                                ),
                                ArgonPillSwitch(
                                  value: mod.enabled,
                                  activeColor: theme.accent,
                                  onChanged: (v) {
                                    svc.setModuleEnabled(mod.id, v);
                                    _settings.persistExternalAddons();
                                    unawaited(widget.controller.reloadCurrentTrackForQualityChange());
                                  },
                                ),
                                if (!mod.isOpenArchive && !mod.isBuiltIn)
                                  IconButton(
                                    tooltip: 'Remove module',
                                    icon: Icon(Icons.delete_outline_rounded, size: 16, color: theme.textMuted),
                                    onPressed: () {
                                      svc.removeModule(mod.id);
                                      _settings.persistExternalAddons();
                                    },
                                  ),
                              ],
                            ),
                          );
                        }),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            OutlinedButton.icon(
                              key: const Key('add_lossless_addon_audio_btn'),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: theme.accent,
                                side: BorderSide(color: theme.borderSubtle),
                              ),
                              icon: const Icon(Icons.add_link_rounded, size: 16),
                              label: const Text('Add Lossless Addon / Subsonic Server'),
                              onPressed: () => _showAddCustomAddonDialog(
                                initialMode: 'lossless_json',
                              ),
                            ),
                          ],
                        ),
                      ],
                    );
                  },
                ),
              Divider(color: theme.dividerColor, height: 24),

              // Loudness Normalization
              _buildSwitchTile(
                title: Text("Loudness Normalization (EBU R128)", style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary)),
                subtitle: Text("Targets -14.0 LUFS broadcast volume across mixed sources", style: TextStyle(color: theme.textSecondary, fontSize: 12)),
                value: _settings.loudnessNormalization,
                activeColor: theme.accent,
                onChanged: (val) {
                  _settings.setLoudnessNormalization(val);
                  widget.controller.updateLoudnessNormalization(enabled: val);
                },
              ),
              Divider(color: theme.dividerColor, height: 20),

              // Signature Spatial & Acoustic DSP Profiles (Dolby Atmos, Dolby Resonance, Dirac Live, DTS:X, Meridian, THX)
              ListenableBuilder(
                listenable: SpatialAudioService.instance,
                builder: (context, _) {
                  final spatialSvc = SpatialAudioService.instance;
                  final spatial = spatialSvc.settings;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _buildSwitchTile(
                        title: Text("Spatial & Acoustic DSP Engine", style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary)),
                        subtitle: Text(
                          spatial.isEnabled
                              ? "Active: ${spatial.mode.title} — Real-time 64-bit DSP soundstage & acoustic voicing."
                              : "Dolby Atmos, Dolby Resonance, Dirac Live, DTS:X, Meridian & THX DSP profiles.",
                          style: TextStyle(color: theme.textSecondary, fontSize: 12),
                        ),
                        value: spatial.isEnabled,
                        activeColor: theme.accent,
                        onChanged: (val) {
                          spatialSvc.setEnabled(val);
                          widget.controller.updateSpatialAudio(val);
                        },
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: SpatialMode.signatureProfiles.map((mode) {
                                final isSelected = spatial.isEnabled && spatial.mode == mode;
                                return ChoiceChip(
                                  key: Key('spatial_profile_${mode.name}'),
                                  label: Text(
                                    mode.title,
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                                      color: isSelected ? theme.accent : theme.textPrimary,
                                    ),
                                  ),
                                  selected: isSelected,
                                  selectedColor: theme.accent.withValues(alpha: 0.18),
                                  backgroundColor: theme.surfaceElevated,
                                  side: BorderSide(
                                    color: isSelected ? theme.accent : theme.borderSubtle,
                                  ),
                                  onSelected: (selected) {
                                    if (selected) {
                                      spatialSvc.setMode(mode, autoEnable: true);
                                      widget.controller.updateSpatialAudio(true, mode: mode);
                                    } else {
                                      spatialSvc.setEnabled(false);
                                      widget.controller.updateSpatialAudio(false);
                                    }
                                  },
                                );
                              }).toList(),
                            ),
                            if (spatial.isEnabled) ...[
                              const SizedBox(height: 8),
                              Text(
                                spatial.mode.description,
                                style: TextStyle(color: theme.textMuted, fontSize: 11.5),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  );
                },
              ),
              Divider(color: theme.dividerColor, height: 20),

              // 8D Audio (360-degree head-orbiting spatial rotation)
              _buildSwitchTile(
                title: Text("8D Audio (360° Head Orbit)", style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary)),
                subtitle: Text("Rotates the music smoothly 360° around your head for headphones", style: TextStyle(color: theme.textSecondary, fontSize: 12)),
                value: _settings.eightDAudio,
                activeColor: theme.accent,
                onChanged: (val) {
                  _settings.setEightDAudio(val);
                  widget.controller.updateEightDAudio(val, speedHz: _settings.eightDAudioSpeedHz);
                },
              ),
              if (_settings.eightDAudio) ...[
                Padding(
                  padding: const EdgeInsets.only(left: 16, right: 16, bottom: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        "8D Orbit Speed: ${(1.0 / _settings.eightDAudioSpeedHz).toStringAsFixed(1)}s per circle (${_settings.eightDAudioSpeedHz.toStringAsFixed(2)} Hz)",
                        style: TextStyle(fontSize: 12, color: theme.textSecondary),
                      ),
                      Slider(
                        key: const Key('eight_d_speed_slider'),
                        value: _settings.eightDAudioSpeedHz.clamp(0.05, 0.50),
                        min: 0.05,
                        max: 0.50,
                        divisions: 18,
                        activeColor: theme.accent,
                        onChanged: (val) {
                          _settings.setEightDAudioSpeedHz(val);
                          widget.controller.updateEightDAudio(_settings.eightDAudio, speedHz: val);
                        },
                      ),
                    ],
                  ),
                ),
              ],
              Divider(color: theme.dividerColor, height: 20),

              // Volume Boost / Preamp Gain (0 to +6 dB with True-Peak Limiter)
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          "Volume Boost (Preamp Gain)",
                          style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        _settings.volumeBoostDb <= 0.05
                            ? "0.0 dB (Unity)"
                            : "+${_settings.volumeBoostDb.toStringAsFixed(1)} dB",
                        style: TextStyle(fontWeight: FontWeight.bold, color: theme.accent, fontSize: 12.5),
                      ),
                    ],
                  ),
                  Text(
                    "Boosts quiet tracks cleanly with a -0.1 dBFS true-peak limiter (0 dB keeps bit-perfect untouched)",
                    style: TextStyle(color: theme.textSecondary, fontSize: 11.5),
                  ),
                  Slider(
                    value: _settings.volumeBoostDb.clamp(0.0, 6.0),
                    min: 0.0,
                    max: 6.0,
                    divisions: 12,
                    activeColor: theme.accent,
                    onChanged: (val) => widget.controller.updateVolumeBoostDb(val),
                  ),
                ],
              ),
              Divider(color: theme.dividerColor, height: 20),

              // Stereo Studio Reverb (Freeverb / Schroeder DSP)
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              "Stereo Studio Reverb",
                              style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary),
                            ),
                            Text(
                              "Real-time Schroeder-Freeverb acoustic space (${_settings.reverbPreset})",
                              style: TextStyle(color: theme.textSecondary, fontSize: 11.5),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      ArgonPillSwitch(
                        value: _settings.reverbEnabled,
                        activeColor: theme.accent,
                        onChanged: (val) {
                          if (val && _settings.reverbPreset == 'Off') {
                            widget.controller.updateReverb(enabled: true, preset: 'Studio');
                          } else {
                            widget.controller.updateReverb(enabled: val);
                          }
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: ['Off', 'Room', 'Studio', 'Concert Hall', 'Cathedral', 'Plate'].map((preset) {
                      final active = (_settings.reverbEnabled && _settings.reverbPreset == preset) ||
                          (!_settings.reverbEnabled && preset == 'Off');
                      return ChoiceChip(
                        label: Text(preset, style: TextStyle(fontSize: 11.5, color: active ? theme.accent : theme.textSecondary, fontWeight: active ? FontWeight.w700 : FontWeight.w500)),
                        selected: active,
                        selectedColor: theme.accent.withValues(alpha: 0.16),
                        backgroundColor: Colors.transparent,
                        side: BorderSide(color: active ? theme.accent : theme.borderSubtle),
                        visualDensity: VisualDensity.compact,
                        onSelected: (_) => widget.controller.updateReverb(
                          enabled: preset != 'Off',
                          preset: preset,
                        ),
                      );
                    }).toList(),
                  ),
                  if (_settings.reverbEnabled) ...[
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        SizedBox(width: 72, child: Text("Room Size", style: TextStyle(fontSize: 11.5, color: theme.textSecondary))),
                        Expanded(
                          child: Slider(
                            value: _settings.reverbRoomSize,
                            min: 0.1,
                            max: 1.0,
                            activeColor: theme.accent,
                            onChanged: (v) => widget.controller.updateReverb(enabled: true, roomSize: v),
                          ),
                        ),
                        SizedBox(width: 36, child: Text("${(_settings.reverbRoomSize * 100).round()}%", style: TextStyle(fontSize: 11, color: theme.accent))),
                      ],
                    ),
                    Row(
                      children: [
                        SizedBox(width: 72, child: Text("Wet Mix", style: TextStyle(fontSize: 11.5, color: theme.textSecondary))),
                        Expanded(
                          child: Slider(
                            value: _settings.reverbWetMix,
                            min: 0.05,
                            max: 0.85,
                            activeColor: theme.accent,
                            onChanged: (v) => widget.controller.updateReverb(enabled: true, wetMix: v),
                          ),
                        ),
                        SizedBox(width: 36, child: Text("${(_settings.reverbWetMix * 100).round()}%", style: TextStyle(fontSize: 11, color: theme.accent))),
                      ],
                    ),
                  ],
                ],
              ),
              Divider(color: theme.dividerColor, height: 20),

              // Karaoke Vocal Remover
              _buildSwitchTile(
                title: Text("Karaoke Mode (Vocal Cut)", style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary)),
                subtitle: Text("Suppresses lead vocals via Mid/Side DSP while preserving bass & backing instruments", style: TextStyle(color: theme.textSecondary, fontSize: 12)),
                value: _settings.karaokeModeEnabled,
                activeColor: theme.accent,
                onChanged: (val) => widget.controller.updateKaraokeMode(val),
              ),
              if (_settings.karaokeModeEnabled)
                Row(
                  children: [
                    SizedBox(width: 82, child: Text("Vocal Cut", style: TextStyle(fontSize: 11.5, color: theme.textSecondary))),
                    Expanded(
                      child: Slider(
                        value: _settings.karaokeVocalCutStrength,
                        min: 0.2,
                        max: 1.0,
                        activeColor: theme.accent,
                        onChanged: (v) => widget.controller.updateKaraokeMode(true, strength: v),
                      ),
                    ),
                    SizedBox(width: 36, child: Text("${(_settings.karaokeVocalCutStrength * 100).round()}%", style: TextStyle(fontSize: 11, color: theme.accent))),
                  ],
                ),
              Divider(color: theme.dividerColor, height: 20),

              // 7-Band Equalizer Launch Button
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: theme.accent,
                  foregroundColor: theme.playButtonForeground,
                  minimumSize: const Size(double.infinity, 42),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                icon: const Icon(Icons.tune_rounded, size: 18),
                label: Text("Open 7-Band Equalizer (${_settings.eqPreset})", style: const TextStyle(fontWeight: FontWeight.bold)),
                onPressed: () => showEqualizerSheet(context, widget.controller),
              ),
              const SizedBox(height: 14),

              // Studio DSP Suite
              Text(
                "Studio DSP Suite & Engine Hardening",
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: theme.textSecondary),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: theme.accent,
                      side: BorderSide(color: theme.borderSubtle),
                    ),
                    icon: const Icon(Icons.headphones_outlined, size: 16),
                    label: const Text('AutoEQ (Headphone Correction)'),
                    onPressed: () => AutoEqSheet.show(context, controller: widget.controller),
                  ),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: theme.accent,
                      side: BorderSide(color: theme.borderSubtle),
                    ),
                    icon: const Icon(Icons.alt_route_outlined, size: 16),
                    label: const Text('Audio Profiles & Routing'),
                    onPressed: () => AudioProfilesSheet.show(context, controller: widget.controller),
                  ),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: theme.accent,
                      side: BorderSide(color: theme.borderSubtle),
                    ),
                    icon: const Icon(Icons.graphic_eq, size: 16),
                    label: const Text('High-Res Sinc Upsampling'),
                    onPressed: () => UpsamplingSheet.show(context, controller: widget.controller),
                  ),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: theme.accent,
                      side: BorderSide(color: theme.borderSubtle),
                    ),
                    icon: const Icon(Icons.surround_sound_outlined, size: 16),
                    label: const Text('Spatial Audio & Binaural HRTF'),
                    onPressed: () => SpatialAudioSheet.show(context, controller: widget.controller),
                  ),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: theme.accent,
                      side: BorderSide(color: theme.borderSubtle),
                    ),
                    icon: const Icon(Icons.settings_input_component_outlined, size: 16),
                    label: const Text('DSP Effects Rack & Plugins'),
                    onPressed: () => EffectsRackSheet.show(context, controller: widget.controller),
                  ),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: theme.isLight ? const Color(0xFFB45309) : Colors.amber,
                      side: BorderSide(color: (theme.isLight ? const Color(0xFFB45309) : Colors.amber).withValues(alpha: 0.5)),
                    ),
                    icon: const Icon(Icons.science_outlined, size: 16),
                    label: const Text('Audio Quality Lab (THD+N / SNR / Jitter)'),
                    onPressed: () => QualityLabDialog.show(context, controller: widget.controller),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 28),
      ],
    );
  }

  // ==========================================
  // SECTION 2b: CONTENT PREFERENCES (Catalog Sources, Video & Filtering)
  // ==========================================
  Widget _buildContentPreferencesSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionHeader("Content Preferences", Icons.video_library_rounded),
        GlassContainer(
          useBackdropFilter: false,
          padding: const EdgeInsets.all(20),
          borderRadius: ArgonRadii.radiusLg,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text("Active Catalog Sources (Drag / Toggle)", style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: theme.textPrimary)),
              const SizedBox(height: 8),
              Text("Enable or reorder priority when resolving matching tracks", style: TextStyle(fontSize: 12, color: theme.textSecondary)),
              const SizedBox(height: 14),

              // Reorderable Sources
              ..._settings.sourcesOrder.map((src) {
                final isLocal = src == 'local';
                final isSubsonic = src == 'subsonic';
                final title = isLocal ? "Local Library (Bit-Perfect FLAC)" : (isSubsonic ? "OpenSubsonic / Subsonic" : "Streaming (Opus / AAC)");
                final enabled = isLocal ? _settings.localLibraryEnabled : (isSubsonic ? _settings.subsonicEnabled : _settings.youtubeEnabled);

                return Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  decoration: BoxDecoration(
                    color: theme.textPrimary.withValues(alpha: 0.03),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: theme.borderSubtle),
                  ),
                  child: Row(
                    children: [
                      Icon(isLocal ? Icons.folder_rounded : (isSubsonic ? Icons.cloud_rounded : Icons.play_circle_filled_rounded),
                          size: 18, color: theme.accent),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(title, style: TextStyle(fontSize: 13, color: theme.textPrimary, fontWeight: FontWeight.w600)),
                      ),
                      ArgonPillSwitch(
                        value: enabled,
                        activeColor: theme.accent,
                        onChanged: (val) {
                          if (isLocal) {
                            _settings.setLocalLibraryEnabled(val);
                            widget.controller.localProvider.isEnabled = val;
                          } else if (isSubsonic) {
                            _settings.setSubsonicEnabled(val);
                            widget.controller.subsonicProvider.isEnabled = val;
                          } else {
                            _settings.setYouTubeEnabled(val);
                            widget.controller.youtubeProvider.isEnabled = val;
                          }
                        },
                      ),
                    ],
                  ),
                );
              }),
              Divider(color: theme.dividerColor, height: 24),

              // Music Video Streaming Quality
              _buildDropdownRow<String>(
                title: "Music Video Quality",
                badge: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: theme.accent.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    "MASTER SYNC",
                    style: TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: theme.accent),
                  ),
                ),
                value: AppSettings.normalizeMusicVideoQuality(_settings.musicVideoQuality),
                items: const [
                  DropdownMenuItem(value: 'Auto', child: Text("Auto")),
                  DropdownMenuItem(value: '2160p', child: Text("4K (2160p UHD)")),
                  DropdownMenuItem(value: '1440p', child: Text("2K (1440p QHD)")),
                  DropdownMenuItem(value: '1080p', child: Text("1080p (Full HD)")),
                  DropdownMenuItem(value: '720p', child: Text("720p (HD)")),
                  DropdownMenuItem(value: '480p', child: Text("480p (SD)")),
                  DropdownMenuItem(value: '360p', child: Text("360p")),
                  DropdownMenuItem(value: 'Data Saver', child: Text("Data Saver")),
                ],
                onChanged: (val) {
                  if (val != null) {
                    _settings.setMusicVideoQuality(val);
                  }
                },
              ),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Text(
                  "Video follows the bit-perfect Rust audio clock with hardware decoding and pauses when backgrounded or in Battery Saver.",
                  style: TextStyle(fontSize: 11, color: theme.textMuted, height: 1.3),
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      "Video A/V Sync Offset",
                      style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary, fontSize: 13.5),
                    ),
                  ),
                  Text(
                    "${_settings.videoAvSyncOffsetMs >= 0 ? '+' : ''}${_settings.videoAvSyncOffsetMs} ms",
                    style: TextStyle(color: theme.accent, fontWeight: FontWeight.bold, fontSize: 12.5),
                  ),
                ],
              ),
              Slider(
                value: _settings.videoAvSyncOffsetMs.toDouble(),
                min: -500,
                max: 500,
                divisions: 40,
                activeColor: theme.accent,
                onChanged: (v) => _settings.setVideoAvSyncOffsetMs(v.round()),
              ),
              Divider(color: theme.dividerColor, height: 24),

              // Hide Explicit Content
              _buildSwitchTile(
                title: Text("Hide Explicit Content", style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary)),
                subtitle: Text("Filters explicit tracks from recommendation shelves and search", style: TextStyle(color: theme.textSecondary, fontSize: 12)),
                value: _settings.hideExplicitContent,
                activeColor: theme.accent,
                onChanged: (val) => _settings.setHideExplicitContent(val),
              ),
              Divider(color: theme.dividerColor, height: 20),
              // Hide AI-generated songs (AiSList blocklist, CC BY-NC 4.0)
              _buildSwitchTile(
                title: Row(
                  children: [
                    Icon(Icons.smart_toy_outlined, size: 19, color: theme.textPrimary),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        "Hide AI-generated songs",
                        style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary),
                      ),
                    ),
                  ],
                ),
                subtitle: Text(
                  "Keeps songs from channels on the AiSList blocklist (AiSList, aisloplist.com, CC BY-NC 4.0) out of Home, search and radio",
                  style: TextStyle(color: theme.textSecondary, fontSize: 12),
                ),
                value: _settings.hideAiGeneratedSongs,
                activeColor: theme.accent,
                onChanged: (val) {
                  _settings.setHideAiGeneratedSongs(val);
                  if (val) {
                    unawaited(AiSListFilterService.instance.ensureLoaded());
                  }
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 28),
      ],
    );
  }

  // ==========================================
  // SECTION 3: DOWNLOADS
  // ==========================================
  Widget _buildDownloadsSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionHeader("Downloads", Icons.download_for_offline_rounded),
        GlassContainer(
          useBackdropFilter: false,
          padding: const EdgeInsets.all(20),
          borderRadius: ArgonRadii.radiusLg,
          child: Column(
            children: [
              _buildDropdownRow<AudioQualityTier>(
                title: "Download Quality Tier",
                value: _settings.downloadQuality,
                items: AudioQualityTier.values.map((t) => DropdownMenuItem(value: t, child: Text(t.displayName))).toList(),
                onChanged: (val) {
                  if (val != null) _settings.setDownloadQuality(val);
                },
              ),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Text(
                  _settings.downloadQuality.description,
                  style: TextStyle(fontSize: 11, color: theme.textMuted, height: 1.3),
                ),
              ),
              Divider(color: theme.dividerColor, height: 24),
              _buildSwitchTile(
                title: Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    Text("Download Over Wi-Fi Only", style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary)),
                    if (_settings.downloadWifiOnly)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: Colors.amber.withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: const Text("BLOCKING CELLULAR", style: TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: Colors.amber)),
                      ),
                  ],
                ),
                subtitle: Text("Prevents downloads on metered cellular data", style: TextStyle(color: theme.textSecondary, fontSize: 12)),
                value: _settings.downloadWifiOnly,
                activeColor: theme.accent,
                onChanged: (val) {
                  _settings.setDownloadWifiOnly(val);
                  if (!val) {
                    DownloadManager.instance.resumeAllWaiting();
                  }
                },
              ),
              Divider(color: theme.dividerColor, height: 24),
              _buildSwitchTile(
                title: Text("Keep Liked Songs Downloaded", style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary)),
                subtitle: Text("Liked songs download automatically to ArgonDownloads and stay offline", style: TextStyle(color: theme.textSecondary, fontSize: 12)),
                value: _settings.smartDownloadsLikedSongs,
                activeColor: theme.accent,
                onChanged: (val) => _settings.setSmartDownloadsLikedSongs(val),
              ),
              Divider(color: theme.dividerColor, height: 24),
              // Download Storage Directory Setting
              if (Platform.isAndroid || Platform.isIOS)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.folder_special_rounded, color: theme.accent),
                  title: Text("Storage Location", style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary, fontSize: 13)),
                  subtitle: Text(
                    DownloadManager.instance.downloadsDir?.path ?? "/storage/emulated/0/ArgonDownloads",
                    style: TextStyle(color: theme.textSecondary, fontSize: 11),
                  ),
                )
              else
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.folder_open_rounded, color: theme.accent),
                  title: Text("Download Location", style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary, fontSize: 13)),
                  subtitle: Text(
                    _settings.customDownloadPath ?? "Default: Documents/ArgonMusic/Downloads",
                    style: TextStyle(color: theme.textSecondary, fontSize: 11),
                  ),
                  trailing: Wrap(
                    spacing: 8,
                    children: [
                      if (_settings.customDownloadPath != null)
                        TextButton(
                          onPressed: () async {
                            _settings.setCustomDownloadPath(null);
                            await DownloadManager.instance.init();
                            setState(() {});
                          },
                          child: Text("Reset", style: TextStyle(color: theme.textSecondary, fontSize: 12)),
                        ),
                      OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          side: BorderSide(color: theme.accent),
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        ),
                        onPressed: () async {
                          final selected = await FilePicker.getDirectoryPath();
                          if (selected != null) {
                            _settings.setCustomDownloadPath(selected);
                            await DownloadManager.instance.init();
                            setState(() {});
                          }
                        },
                        child: Text("Change...", style: TextStyle(color: theme.accent, fontSize: 12)),
                      ),
                    ],
                  ),
                ),
              Divider(color: theme.dividerColor, height: 24),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: theme.surfaceCard,
                  foregroundColor: theme.textPrimary,
                  minimumSize: const Size(double.infinity, 40),
                ),
                icon: const Icon(Icons.file_upload_outlined, size: 16),
                label: const Text("Export Downloads from Your Own Sources"),
                onPressed: () async {
                  final dm = DownloadManager.instance;
                  final userSourceTasks = dm.completedTasks.where((t) => t.track.sourceProviderId != 'youtube').toList();
                  final catalogTasks = dm.completedTasks.where((t) => t.track.sourceProviderId == 'youtube').toList();

                  if (userSourceTasks.isEmpty) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          catalogTasks.isNotEmpty
                              ? "Catalog downloads stay in private storage for offline listening only. Files from your own sources (local/Subsonic) can be exported."
                              : "No downloaded tracks from your own sources to export.",
                        ),
                      ),
                    );
                    return;
                  }

                  final targetDir = await FilePicker.getDirectoryPath();
                  if (targetDir != null) {
                    int exported = 0;
                    for (final task in userSourceTasks) {
                      if (task.filePath != null) {
                        final src = File(task.filePath!);
                        if (await src.exists()) {
                          final destPath = p.join(targetDir, p.basename(task.filePath!));
                          await src.copy(destPath);
                          exported++;
                        }
                      }
                    }
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text("Exported $exported tracks to $targetDir. (Catalog downloads remain in private storage).")),
                      );
                    }
                  }
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 28),
      ],
    );
  }

  // ==========================================
  // SECTION 4: PLAYBACK
  // ==========================================
  Widget _buildPlaybackSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionHeader("Playback & Queue", Icons.play_circle_outline_rounded),
        GlassContainer(
          useBackdropFilter: false,
          padding: const EdgeInsets.all(20),
          borderRadius: ArgonRadii.radiusLg,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // True Offline Mode (Local Files + Downloaded Songs & Music Videos only)
              _buildSwitchTile(
                title: Text("True Offline Mode", style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary)),
                subtitle: Text("Plays exclusively from Downloads & Local Files (including CUE sheets & offline MVs) with zero data usage", style: TextStyle(color: theme.textSecondary, fontSize: 12)),
                value: _settings.offlineMode,
                activeColor: theme.accent,
                onChanged: (val) => _settings.setOfflineMode(val),
              ),
              Divider(color: theme.dividerColor, height: 20),

              if (Platform.isWindows) ...[
                _buildSwitchTile(
                  title: Text("Windows System Tray Player", style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary)),
                  subtitle: Text("Show live track tooltip & quick Play/Pause/Next/Prev tray menu while running (closes cleanly on Exit)", style: TextStyle(color: theme.textSecondary, fontSize: 12)),
                  value: _settings.windowsSystemTrayEnabled,
                  activeColor: theme.accent,
                  onChanged: (val) => _settings.setWindowsSystemTrayEnabled(val),
                ),
                Divider(color: theme.dividerColor, height: 20),
                _buildSwitchTile(
                  title: Text("Windows Taskbar Miniplayer Bar", style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary)),
                  subtitle: Text("Compact miniplayer widget docked right in the Windows taskbar with song name, Previous/Play/Next, seek bar — drag anywhere along the taskbar!", style: TextStyle(color: theme.textSecondary, fontSize: 12)),
                  value: _settings.windowsTaskbarMiniPlayerEnabled,
                  activeColor: theme.accent,
                  onChanged: (val) => _settings.setWindowsTaskbarMiniPlayerEnabled(val),
                ),
                if (_settings.windowsTaskbarMiniPlayerEnabled) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final pos in const [
                        ('left', 'Left'),
                        ('center', 'Center'),
                        ('right', 'Right'),
                        ('custom', 'Custom Drag'),
                      ])
                        ChoiceChip(
                          label: Text(
                            pos.$2,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: _settings.windowsTaskbarMiniPlayerPosition == pos.$1
                                  ? theme.onAccent
                                  : theme.textPrimary,
                            ),
                          ),
                          selected: _settings.windowsTaskbarMiniPlayerPosition == pos.$1,
                          showCheckmark: false,
                          selectedColor: theme.accent,
                          backgroundColor: theme.surfaceElevated,
                          onSelected: (_) => _settings.setWindowsTaskbarMiniPlayerPosition(pos.$1),
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Text('Taskbar Slot:', style: TextStyle(fontSize: 12, color: theme.textSecondary)),
                      Expanded(
                        child: Slider(
                          value: _settings.windowsTaskbarMiniPlayerX >= 0
                              ? _settings.windowsTaskbarMiniPlayerX
                              : (_settings.windowsTaskbarMiniPlayerPosition == 'left'
                                  ? 0.12
                                  : (_settings.windowsTaskbarMiniPlayerPosition == 'center' ? 0.50 : 0.82)),
                          min: 0.0,
                          max: 1.0,
                          activeColor: theme.accent,
                          onChanged: (v) => _settings.setWindowsTaskbarMiniPlayerX(v),
                        ),
                      ),
                    ],
                  ),
                ],
                Divider(color: theme.dividerColor, height: 20),
              ],

              // Music Video Synced Lyrics Placement
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text("Music Video Lyrics Position", style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary)),
                        const SizedBox(height: 2),
                        Text("Show previous, active & next synced lyrics alongside Music Video (Right by default)", style: TextStyle(color: theme.textSecondary, fontSize: 12)),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  DropdownButton<String>(
                    value: _settings.musicVideoLyricsPosition,
                    dropdownColor: theme.surfaceSolid,
                    style: TextStyle(color: theme.textPrimary, fontSize: 13, fontWeight: FontWeight.w600),
                    underline: const SizedBox.shrink(),
                    items: const [
                      DropdownMenuItem(value: 'right', child: Text('Right Side')),
                      DropdownMenuItem(value: 'left', child: Text('Left Side')),
                      DropdownMenuItem(value: 'bottom', child: Text('Bottom')),
                      DropdownMenuItem(value: 'off', child: Text('Off')),
                    ],
                    onChanged: (v) {
                      if (v != null) _settings.setMusicVideoLyricsPosition(v);
                    },
                  ),
                ],
              ),
              Divider(color: theme.dividerColor, height: 20),

              if (Platform.isAndroid) ...[
                _buildSwitchTile(
                  title: Text("Picture-in-Picture Mini-Player", style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary)),
                  subtitle: Text("Compact native Picture-in-Picture player when switching apps — 100% safe with zero overlay permissions", style: TextStyle(color: theme.textSecondary, fontSize: 12)),
                  value: _settings.floatingMiniPlayerEnabled,
                  activeColor: theme.accent,
                  onChanged: (val) async {
                    final track = widget.controller.currentTrack;
                    final ok = await AndroidMediaSessionService().setFloatingMiniPlayer(
                      enabled: val,
                      title: track?.title ?? 'ArgonMusic',
                      artist: track?.artistName ?? '',
                      lyric: widget.controller.activeLyricLineIndex >= 0 &&
                              widget.controller.lyricsData != null &&
                              widget.controller.activeLyricLineIndex < widget.controller.lyricsData!.lines.length
                          ? widget.controller.lyricsData!.lines[widget.controller.activeLyricLineIndex].text
                          : '',
                      isPlaying: widget.controller.isPlaying,
                    );
                    _settings.setFloatingMiniPlayerEnabled(val && ok);
                  },
                ),
                Divider(color: theme.dividerColor, height: 20),
                _buildSwitchTile(
                  title: Text("Smart Island / Dynamic Island Pill", style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary)),
                  subtitle: Text("Show live now-playing status capsule on supported Android phones", style: TextStyle(color: theme.textSecondary, fontSize: 12)),
                  value: _settings.smartIslandEnabled,
                  activeColor: theme.accent,
                  onChanged: (val) => _settings.setSmartIslandEnabled(val),
                ),
                Divider(color: theme.dividerColor, height: 20),
              ],

              // Daily Listening Charts & Analytics quick button
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.bar_chart_rounded, color: theme.accent),
                title: Text("Daily Listening Charts & Stats", style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary)),
                subtitle: Text("View 7/14/30-day listening minutes, most played artist & streak", style: TextStyle(color: theme.textSecondary, fontSize: 12)),
                trailing: Icon(Icons.chevron_right_rounded, color: theme.textMuted),
                onTap: () => showReplayStatsModal(context, widget.controller),
              ),
              Divider(color: theme.dividerColor, height: 20),

              // Autoplay Endless Queue
              _buildSwitchTile(
                title: Text("Autoplay Similar Songs", style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary)),
                subtitle: Text("Automatically queues related tracks when your queue reaches the end (disabled while Looping Playlist)", style: TextStyle(color: theme.textSecondary, fontSize: 12)),
                value: _settings.autoplay,
                activeColor: theme.accent,
                onChanged: (val) => _settings.setAutoplay(val),
              ),
              Divider(color: theme.dividerColor, height: 20),

              // Crossfade Slider
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text("Crossfade Duration", style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: theme.textPrimary)),
                  Text("${_settings.crossfadeDurationSec.toStringAsFixed(1)}s", style: TextStyle(fontSize: 13, color: theme.accent, fontWeight: FontWeight.bold)),
                ],
              ),
              Slider(
                value: _settings.crossfadeDurationSec,
                min: 0.0,
                max: 12.0,
                divisions: 24,
                activeColor: theme.accent,
                inactiveColor: theme.sliderInactiveTrack,
                onChanged: (val) => _settings.setCrossfadeDurationSec(val),
              ),
              Divider(color: theme.dividerColor, height: 20),

              // Automix & Skip Silence
              _buildDropdownRow<String>(
                title: "Automix Engine",
                value: ['Off', 'Smart DJ', 'Smooth', 'Harmonic', 'High Energy'].contains(_settings.automixLevel)
                    ? _settings.automixLevel
                    : 'Smart DJ',
                items: ['Off', 'Smart DJ', 'Smooth', 'Harmonic', 'High Energy']
                    .map((l) => DropdownMenuItem(value: l, child: Text(l)))
                    .toList(),
                onChanged: (val) {
                  if (val != null) _settings.setAutomixLevel(val);
                },
              ),
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                leading: Icon(Icons.speed_rounded, color: theme.accent),
                title: Text("Playback Speed (0.5x – 2.0x)", style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary)),
                subtitle: Text(
                  "Current: ${widget.controller.speed.toStringAsFixed(2)}x • Pitch-preserved Rust WSOLA time-stretching",
                  style: TextStyle(color: theme.textSecondary, fontSize: 12),
                ),
                trailing: Icon(Icons.chevron_right_rounded, color: theme.textMuted),
                onTap: () => PlaybackSpeedSheet.show(context, widget.controller),
              ),
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                leading: Icon(Icons.cast_rounded, color: theme.accent),
                title: Text("Cast to Sound System (Chromecast / DLNA)", style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary)),
                subtitle: Text(
                  "Live progress sync, keep-alive heartbeat & unlimited auto-queue",
                  style: TextStyle(color: theme.textSecondary, fontSize: 12),
                ),
                trailing: Icon(Icons.chevron_right_rounded, color: theme.textMuted),
                onTap: () => CastControllerSheet.show(context, widget.controller),
              ),
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                leading: Icon(Icons.backup_rounded, color: theme.accent),
                title: Text("Playlist Backup & 1k+ Song Manager", style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary)),
                subtitle: Text(
                  "Unlimited JSON / M3U8 / CSV backup, restore & duplicate cleaner",
                  style: TextStyle(color: theme.textSecondary, fontSize: 12),
                ),
                trailing: Icon(Icons.chevron_right_rounded, color: theme.textMuted),
                onTap: () => PlaylistBackupManagerSheet.show(context, widget.controller),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        "Intelligent transition timing, harmonic key matching & gapless protection.",
                        style: TextStyle(color: theme.textSecondary, fontSize: 11),
                      ),
                    ),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: theme.accent,
                        side: BorderSide(color: theme.borderSubtle),
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        visualDensity: VisualDensity.compact,
                      ),
                      icon: const Icon(Icons.preview_rounded, size: 14),
                      label: const Text("Preview Transition", style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                      onPressed: _showTransitionPreviewDialog,
                    ),
                  ],
                ),
              ),
              _buildSwitchTile(
                title: Text("Skip Silence", style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary)),
                subtitle: Text("Automatically trims digital lead-in and lead-out silence", style: TextStyle(color: theme.textSecondary, fontSize: 12)),
                value: _settings.skipSilence,
                activeColor: theme.accent,
                onChanged: (val) => _settings.setSkipSilence(val),
              ),
              Divider(color: theme.dividerColor, height: 20),

              // Prefer Music-Only Version
              _buildSwitchTile(
                title: Text("Prefer Music-Only Version", style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary)),
                subtitle: Text("Filters video intros, commentary, and dialogue from streaming catalog", style: TextStyle(color: theme.textSecondary, fontSize: 12)),
                value: _settings.preferMusicOnlyVersion,
                activeColor: theme.accent,
                onChanged: (val) => _settings.setPreferMusicOnlyVersion(val),
              ),
              Divider(color: theme.dividerColor, height: 20),

              _buildSwitchTile(
                title: Text("Resume Playback on Launch", style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary)),
                subtitle: Text("Restores queue and previous track position automatically on app start", style: TextStyle(color: theme.textSecondary, fontSize: 12)),
                value: _settings.resumeOnLaunch,
                activeColor: theme.accent,
                onChanged: (val) => _settings.setResumeOnLaunch(val),
              ),
              if (_settings.resumeOnLaunch) ...[
                Divider(color: theme.dividerColor, height: 20),
                _buildSwitchTile(
                  title: Text("Resume Playing on Launch", style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary)),
                  subtitle: Text("Automatically begins audio playback where you left off instead of waiting paused", style: TextStyle(color: theme.textSecondary, fontSize: 12)),
                  value: _settings.resumePlayingOnLaunch,
                  activeColor: theme.accent,
                  onChanged: (val) => _settings.setResumePlayingOnLaunch(val),
                ),
              ],
              Divider(color: theme.dividerColor, height: 20),
              _buildSwitchTile(
                title: Text("Play Next on Swipe", style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary)),
                subtitle: Text("Advances to next track when swiping album art", style: TextStyle(color: theme.textSecondary, fontSize: 12)),
                value: _settings.playNextOnSwipe,
                activeColor: theme.accent,
                onChanged: (val) => _settings.setPlayNextOnSwipe(val),
              ),
              Divider(color: theme.dividerColor, height: 20),
              _buildSwitchTile(
                title: Text("Don't Repeat Songs in Current Session", style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary)),
                subtitle: Text("Prevents duplicate songs from playing in queue or radio mixes", style: TextStyle(color: theme.textSecondary, fontSize: 12)),
                value: _settings.dontRepeatCurrentSession,
                activeColor: theme.accent,
                onChanged: (val) => _settings.setDontRepeatCurrentSession(val),
              ),
              Divider(color: theme.dividerColor, height: 20),
              _buildSwitchTile(
                title: Text("Stop music when I close the app", style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary)),
                subtitle: Text("Immediately stops playback and tears down native workers and services when closed", style: TextStyle(color: theme.textSecondary, fontSize: 12)),
                value: _settings.stopMusicOnAppClose,
                activeColor: theme.accent,
                onChanged: (val) => _settings.setStopMusicOnAppClose(val),
              ),
              Divider(color: theme.dividerColor, height: 20),
              _buildSwitchTile(
                title: Text("Hide Volume Bar", style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary)),
                subtitle: Text("Hides player volume slider (useful when controlling volume on external DAC)", style: TextStyle(color: theme.textSecondary, fontSize: 12)),
                value: _settings.hideVolumeBar,
                activeColor: theme.accent,
                onChanged: (val) => _settings.setHideVolumeBar(val),
              ),
            ],
          ),
        ),
        const SizedBox(height: 28),
      ],
    );
  }

  // ==========================================
  // SECTION: KEYBOARD SHORTCUTS
  // ==========================================
  Widget _buildShortcutsSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionHeader("Keyboard Shortcuts & Hotkeys", Icons.keyboard_rounded),
        GlassContainer(
          useBackdropFilter: false,
          padding: const EdgeInsets.all(20),
          borderRadius: ArgonRadii.radiusLg,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                "Fully Customizable Keybindings",
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: theme.textPrimary),
              ),
              const SizedBox(height: 4),
              Text(
                "Configure, rebind, and export key combinations for all playback, navigation, and shell controls.",
                style: TextStyle(color: theme.textSecondary, fontSize: 12),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: theme.accent,
                      foregroundColor: theme.background,
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    onPressed: () => showShortcutsManagerDialog(context),
                    icon: const Icon(Icons.tune_rounded, size: 16),
                    label: const Text("Configure Shortcuts", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                  ),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: theme.textPrimary,
                      side: BorderSide(color: theme.borderSubtle),
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    onPressed: () => showShortcutsCheatSheetModal(context),
                    icon: const Icon(Icons.help_outline_rounded, size: 16),
                    label: const Text("Cheat Sheet (?)", style: TextStyle(fontSize: 12)),
                  ),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: theme.textPrimary,
                      side: BorderSide(color: theme.borderSubtle),
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    onPressed: () => showDialog(
                      context: context,
                      builder: (_) => const ImportExportShortcutsDialog(),
                    ),
                    icon: const Icon(Icons.import_export_rounded, size: 16),
                    label: const Text("Import / Export JSON", style: TextStyle(fontSize: 12)),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Divider(height: 1, color: theme.dividerColor),
              const SizedBox(height: 12),

              // Global Hotkeys on Windows Toggle
              _buildSwitchTile(
                contentPadding: EdgeInsets.zero,
                activeColor: theme.accent,
                title: Text(
                  "System-Wide Global Hotkeys (Windows)",
                  style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary, fontSize: 13),
                ),
                subtitle: Text(
                  "Enables media transport keys and global shortcuts even when ArgonMusic is minimized or in background",
                  style: TextStyle(color: theme.textSecondary, fontSize: 11),
                ),
                value: _settings.enableGlobalHotkeys,
                onChanged: (val) => _settings.setEnableGlobalHotkeys(val),
              ),
            ],
          ),
        ),
        const SizedBox(height: 28),
      ],
    );
  }

  // ==========================================
  // SECTION: AUDIO VISUALIZER (PATCH_NEW_FEATURES Part 6)
  // ==========================================
  Widget _buildVisualizerSection() {
    final vService = VisualizerService.instance;
    final currentPreset = vService.currentPreset;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionHeader("Audio Visualizer", Icons.equalizer_rounded),
        GlassContainer(
          useBackdropFilter: false,
          padding: const EdgeInsets.all(20),
          borderRadius: ArgonRadii.radiusLg,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                "Real-Time 3D Spectrum & Dynamic Beat Effects",
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: theme.textPrimary),
              ),
              const SizedBox(height: 4),
              Text(
                "Hardware-accelerated audio visualization with lock-free FFT engine, 3D spectrum (bars, ring, terrain), reactive particles, and custom JSON presets.",
                style: TextStyle(color: theme.textSecondary, fontSize: 12),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: theme.accent,
                      foregroundColor: theme.background,
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    onPressed: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(builder: (_) => const VisualizerScreen()),
                      );
                    },
                    icon: const Icon(Icons.open_in_full_rounded, size: 16),
                    label: const Text("Open Fullscreen Visualizer", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                  ),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: theme.textPrimary,
                      side: BorderSide(color: theme.borderSubtle),
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    onPressed: () async {
                      await VisualizerPresetEditor.show(context);
                      setState(() {});
                    },
                    icon: const Icon(Icons.tune_rounded, size: 16),
                    label: const Text("Preset Editor & Themes", style: TextStyle(fontSize: 12)),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Divider(height: 1, color: theme.dividerColor),
              const SizedBox(height: 12),

              // Active Theme Preset Selector
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text("Active Visualizer Preset", style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary, fontSize: 13)),
                        Text("Currently: ${currentPreset.name} (${currentPreset.style.name.toUpperCase()})",
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: theme.textSecondary, fontSize: 11)),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  DropdownButton<String>(
                    value: currentPreset.id,
                    dropdownColor: theme.surfaceElevated,
                    style: TextStyle(color: theme.textPrimary, fontSize: 12),
                    underline: const SizedBox(),
                    items: vService.allPresets.map((p) {
                      return DropdownMenuItem<String>(
                        value: p.id,
                        child: Text(p.name),
                      );
                    }).toList(),
                    onChanged: (id) {
                      if (id != null) {
                        setState(() {
                          vService.selectPreset(id);
                        });
                      }
                    },
                  ),
                ],
              ),
              const SizedBox(height: 8),

              // Master background visualizer toggle
              _buildSwitchTile(
                contentPadding: EdgeInsets.zero,
                activeColor: theme.accent,
                title: Text("Now Playing Ambient Visualizer", style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary, fontSize: 13)),
                subtitle: Text("Render music-reactive particles and ambient glow in fullscreen player backdrop", style: TextStyle(color: theme.textSecondary, fontSize: 11)),
                value: _settings.visualizerEnabled,
                onChanged: (val) => _settings.setVisualizerEnabled(val),
              ),

              // Lyrics screen background toggle
              _buildSwitchTile(
                contentPadding: EdgeInsets.zero,
                activeColor: theme.accent,
                title: Text("Lyrics Screen Spectrum Background", style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary, fontSize: 13)),
                subtitle: Text("Subtle audio frequency wave behind word-synced karaoke lyrics", style: TextStyle(color: theme.textSecondary, fontSize: 11)),
                value: _settings.visualizerLyricsBackground,
                onChanged: (val) => _settings.setVisualizerLyricsBackground(val),
              ),

              // Adaptive Quality toggle
              _buildSwitchTile(
                contentPadding: EdgeInsets.zero,
                activeColor: theme.accent,
                title: Text("Adaptive Quality (Cap CPU & GPU)", style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary, fontSize: 13)),
                subtitle: Text("Automatically scales down particle counts and resolution if frame drops occur (< 55 FPS)", style: TextStyle(color: theme.textSecondary, fontSize: 11)),
                value: _settings.visualizerAdaptiveQuality,
                onChanged: (val) => _settings.setVisualizerAdaptiveQuality(val),
              ),
            ],
          ),
        ),
        const SizedBox(height: 28),
      ],
    );
  }

  // ==========================================
  // SECTION 5B: MINIMALIST MODE
  // ==========================================
  Widget _buildMinimalistModeSection() {
    final isMin = _settings.minimalistMode;
    final isEditorial = _settings.editorialStudioMode;
    final isCinematic = _settings.cinematicFocusMode;
    final isBlocky = _settings.blockyUiMode;
    final activeStyleId = isBlocky
        ? 'blocky'
        : (isEditorial
            ? 'editorial'
            : (isCinematic ? 'cinematic' : (isMin ? 'minimalist' : 'standard')));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionHeader("Interface Styles & Minimalist Mode", Icons.spa_rounded),
        GlassContainer(
          useBackdropFilter: false,
          padding: const EdgeInsets.all(20),
          borderRadius: ArgonRadii.radiusLg,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                "CHOOSE UI STYLE",
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.6,
                  color: theme.textSecondary,
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (final style in const [
                    ('standard', 'Argon Glass', 'Liquid glass shell & floating bar', Icons.auto_awesome_mosaic_rounded),
                    ('blocky', 'Argon Fluid', 'Frosted translucent cards, floating pill bar & clean editorial shelves', Icons.music_note_rounded),
                    ('editorial', 'Editorial Studio', 'Gallery artwork, cover pigment wash & serif studio', Icons.album_outlined),
                    ('minimalist', 'Minimalist Focus', 'Distraction-free cover focus & compact bar', Icons.spa_rounded),
                    ('cinematic', 'Cinematic Focus', 'Edge-to-edge full-bleed cinema stage', Icons.movie_filter_rounded),
                  ])
                    InkWell(
                      key: Key('ui_style_card_${style.$1}'),
                      borderRadius: BorderRadius.circular(14),
                      onTap: () {
                        if (style.$1 == 'standard') {
                          _settings.setBlockyUiMode(false);
                          _settings.setEditorialStudioMode(false);
                          _settings.setMinimalistMode(false);
                          _settings.setCinematicFocusMode(false);
                        } else if (style.$1 == 'blocky') {
                          _settings.setEditorialStudioMode(false);
                          _settings.setMinimalistMode(false);
                          _settings.setCinematicFocusMode(false);
                          _settings.setBlockyUiMode(true);
                        } else if (style.$1 == 'editorial') {
                          _settings.setBlockyUiMode(false);
                          _settings.setEditorialStudioMode(true);
                        } else if (style.$1 == 'minimalist') {
                          _settings.setBlockyUiMode(false);
                          _settings.setEditorialStudioMode(false);
                          _settings.setCinematicFocusMode(false);
                          _settings.setMinimalistMode(true);
                        } else if (style.$1 == 'cinematic') {
                          _settings.setBlockyUiMode(false);
                          _settings.setEditorialStudioMode(false);
                          _settings.setMinimalistMode(false);
                          _settings.setCinematicFocusMode(true);
                        }
                      },
                      child: Container(
                        width: 215,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: activeStyleId == style.$1
                              ? theme.accent.withValues(alpha: 0.14)
                              : theme.background.withValues(alpha: 0.6),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: activeStyleId == style.$1
                                ? theme.accent
                                : theme.borderSubtle,
                            width: activeStyleId == style.$1 ? 1.6 : 1.0,
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              style.$4,
                              size: 20,
                              color: activeStyleId == style.$1
                                  ? theme.accent
                                  : theme.textSecondary,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    style.$2,
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                      color: theme.textPrimary,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    style.$3,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      color: theme.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              // Live Theme-Aware Preview Banner
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: theme.background,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: isMin ? theme.accent.withValues(alpha: 0.6) : theme.borderSubtle,
                    width: isMin ? 1.4 : 1.0,
                  ),
                ),
                child: Row(
                  children: [
                    // Mini Artwork Square
                    Container(
                      width: 54,
                      height: 54,
                      decoration: BoxDecoration(
                        gradient: theme.accentGradient,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(
                        Icons.music_note_rounded,
                        color: theme.playButtonForeground,
                        size: 26,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            "Audiophile Studio Minimal",
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.2,
                              color: theme.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            isMin
                                ? "Active • Inherits your current theme & accent"
                                : "Distraction-free artwork, clean typography & hairline controls",
                            style: TextStyle(
                              fontSize: 11.5,
                              color: isMin ? theme.accent : theme.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 8),
                          // Simulated hairline scrubber
                          Container(
                            height: 2.5,
                            decoration: BoxDecoration(
                              color: theme.sliderInactiveTrack,
                              borderRadius: BorderRadius.circular(2),
                            ),
                            child: FractionallySizedBox(
                              alignment: Alignment.centerLeft,
                              widthFactor: 0.62,
                              child: Container(
                                decoration: BoxDecoration(
                                  color: theme.accent,
                                  borderRadius: BorderRadius.circular(2),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: theme.accent,
                      ),
                      child: Icon(
                        Icons.play_arrow_rounded,
                        color: theme.playButtonForeground,
                        size: 20,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),

              // Master Switch
              _buildSwitchTile(
                title: Text(
                  "Enable Minimalist Mode",
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15, color: theme.textPrimary),
                ),
                subtitle: Text(
                  "Transforms ArgonMusic into a pure, fluid listening space using translucent glass & your theme accent",
                  style: TextStyle(color: theme.textSecondary, fontSize: 12),
                ),
                value: _settings.minimalistMode,
                activeColor: theme.accent,
                onChanged: (val) => _settings.setMinimalistMode(val),
              ),
              Divider(color: theme.dividerColor, height: 18),
              _buildSwitchTile(
                title: Text(
                  "Cinematic Focus Mode",
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15, color: theme.textPrimary),
                ),
                subtitle: Text(
                  "Immersive fullscreen stage with 12 studio themes, translucent cover art, spinning vinyl & synced lyrics",
                  style: TextStyle(color: theme.textSecondary, fontSize: 12),
                ),
                value: _settings.cinematicFocusMode,
                activeColor: theme.accent,
                onChanged: (val) => _settings.setCinematicFocusMode(val),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 6, 4, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            "Cinematic Theme (${CinematicThemePreset.byId(_settings.cinematicThemeId).name})",
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: theme.textPrimary,
                            ),
                          ),
                        ),
                        TextButton.icon(
                          onPressed: () => CinematicModeStage.showThemePicker(context),
                          icon: Icon(Icons.auto_awesome_mosaic_rounded, size: 15, color: theme.accent),
                          label: Text(
                            "All 12 Themes",
                            style: TextStyle(color: theme.accent, fontWeight: FontWeight.w700, fontSize: 12),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: CinematicThemePreset.all.map((preset) {
                        final selected = _settings.cinematicThemeId == preset.id;
                        return ChoiceChip(
                          label: Text(
                            preset.name,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                              color: selected ? theme.playButtonForeground : theme.textPrimary,
                            ),
                          ),
                          selected: selected,
                          selectedColor: theme.accent,
                          backgroundColor: theme.surfaceElevated,
                          side: BorderSide(
                            color: selected ? theme.accent : theme.borderSubtle,
                          ),
                          onSelected: (_) => _settings.setCinematicThemeId(preset.id),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 8),
                    _buildSwitchTile(
                      title: Text(
                        "Cinematic Translucent Cover Art",
                        style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5, color: theme.textPrimary),
                      ),
                      subtitle: Text(
                        "Softly reveal the active song's cover art behind the Cinematic stage",
                        style: TextStyle(color: theme.textSecondary, fontSize: 11.5),
                      ),
                      value: _settings.cinematicTranslucentCover,
                      activeColor: theme.accent,
                      onChanged: _settings.setCinematicTranslucentCover,
                    ),
                    if (_settings.cinematicTranslucentCover)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        child: Row(
                          children: [
                            Text(
                              "Backdrop Opacity",
                              style: TextStyle(fontSize: 12, color: theme.textSecondary),
                            ),
                            Expanded(
                              child: Slider(
                                value: _settings.cinematicCoverOpacity,
                                min: 0.12,
                                max: 0.78,
                                activeColor: theme.accent,
                                onChanged: _settings.setCinematicCoverOpacity,
                              ),
                            ),
                            Text(
                              "${(_settings.cinematicCoverOpacity * 100).round()}%",
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: theme.textPrimary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    _buildSwitchTile(
                      title: Text(
                        "Show Synced Lyrics in Cinematic Mode",
                        style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5, color: theme.textPrimary),
                      ),
                      subtitle: Text(
                        "Display split or floating word-synced lyrics alongside the cover art or spinning vinyl",
                        style: TextStyle(color: theme.textSecondary, fontSize: 11.5),
                      ),
                      value: _settings.cinematicShowLyrics,
                      activeColor: theme.accent,
                      onChanged: _settings.setCinematicShowLyrics,
                    ),
                  ],
                ),
              ),
              Divider(color: theme.dividerColor, height: 18),
              _buildSwitchTile(
                title: Text(
                  "Android TV / Living-Room Layout",
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15, color: theme.textPrimary),
                ),
                subtitle: Text(
                  "Activates automatically on Android TV; toggle on here to preview 10-foot D-pad TV UI",
                  style: TextStyle(color: theme.textSecondary, fontSize: 12),
                ),
                value: _settings.tvModeEnabled,
                activeColor: theme.accent,
                onChanged: (val) => _settings.setTvModeEnabled(val),
              ),
              Divider(color: theme.dividerColor, height: 22),

              // Granular Minimalist Controls
              AnimatedOpacity(
                opacity: isMin ? 1.0 : 0.5,
                duration: const Duration(milliseconds: 200),
                child: IgnorePointer(
                  ignoring: !isMin,
                  child: Column(
                    children: [
                      _buildSwitchTile(
                        title: Text(
                          "Focus Now-Playing Canvas",
                          style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary),
                        ),
                        subtitle: Text(
                          "Spatial artwork presentation, uncluttered transport controls, and subtle hairline scrubber",
                          style: TextStyle(color: theme.textSecondary, fontSize: 12),
                        ),
                        value: _settings.minimalistArtworkFocus,
                        activeColor: theme.accent,
                        onChanged: (val) => _settings.setMinimalistArtworkFocus(val),
                      ),
                      Divider(color: theme.dividerColor, height: 20),
                      _buildSwitchTile(
                        title: Text(
                          "Ultra-Clean Mini Player & Bar",
                          style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary),
                        ),
                        subtitle: Text(
                          "Hides secondary utility icons from the bottom bar for a serene single-line playback strip",
                          style: TextStyle(color: theme.textSecondary, fontSize: 12),
                        ),
                        value: _settings.minimalistCompactPlayer,
                        activeColor: theme.accent,
                        onChanged: (val) => _settings.setMinimalistCompactPlayer(val),
                      ),
                      Divider(color: theme.dividerColor, height: 20),
                      _buildSwitchTile(
                        title: Text(
                          "Hide Quality & Promo Badges",
                          style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary),
                        ),
                        subtitle: Text(
                          "Removes pill overlays on album/track cards and hides home promo banners for an art-first gallery",
                          style: TextStyle(color: theme.textSecondary, fontSize: 12),
                        ),
                        value: _settings.minimalistHideBadges,
                        activeColor: theme.accent,
                        onChanged: (val) => _settings.setMinimalistHideBadges(val),
                      ),
                      Divider(color: theme.dividerColor, height: 20),
                      _buildSwitchTile(
                        title: Text(
                          "Hairline Surfaces",
                          style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary),
                        ),
                        subtitle: Text(
                          "Uses crisp 1px subtle dividers and flat theme surfaces instead of specular glass shadows",
                          style: TextStyle(color: theme.textSecondary, fontSize: 12),
                        ),
                        value: _settings.minimalistHairlineSurfaces,
                        activeColor: theme.accent,
                        onChanged: (val) => _settings.setMinimalistHairlineSurfaces(val),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Divider(color: theme.dividerColor, height: 18),
              _buildSwitchTile(
                key: const Key('translucent_cover_art_ui_switch'),
                title: Text(
                  "Translucent Cover Art Across App UI",
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5, color: theme.textPrimary),
                ),
                subtitle: Text(
                  "Softly reveals the currently playing album cover across every screen behind frosted surfaces",
                  style: TextStyle(color: theme.textSecondary, fontSize: 12),
                ),
                value: _settings.translucentCoverArtUiMode,
                activeColor: theme.accent,
                onChanged: (val) => _settings.setTranslucentCoverArtUiMode(val),
              ),
              if (_settings.translucentCoverArtUiMode) ...[
                const SizedBox(height: 6),
                Row(
                  children: [
                    Text(
                      "Cover Art Veil Opacity",
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: theme.textSecondary),
                    ),
                    const Spacer(),
                    Text(
                      "${(_settings.translucentCoverArtOpacity * 100).round()}%",
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: theme.accent),
                    ),
                  ],
                ),
                Slider(
                  value: _settings.translucentCoverArtOpacity,
                  min: 0.08,
                  max: 0.45,
                  activeColor: theme.accent,
                  onChanged: (v) => _settings.setTranslucentCoverArtOpacity(v),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 28),
      ],
    );
  }

  // ==========================================
  // SECTION 5C: WINDOWS DESKTOP WIDGETS
  // ==========================================
  Widget _buildDesktopWidgetSection() {
    final isWindows = !kIsWeb && Platform.isWindows;
    if (!isWindows) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildSectionHeader("Ambient & Kinetic Stage", Icons.track_changes_rounded),
          GlassContainer(
            useBackdropFilter: false,
            padding: const EdgeInsets.all(20),
            borderRadius: ArgonRadii.radiusLg,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFF10B981).withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFF10B981).withValues(alpha: 0.35)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.verified_user_rounded, color: Color(0xFF10B981), size: 20),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          "Play Protect Safe · Runs natively inside ArgonMusic's immersive fullscreen stage — zero overlay permissions or background daemons required. You can also pin ArgonMusic's Live Lyrics Home Screen Widget from your launcher.",
                          style: TextStyle(fontSize: 11.5, color: theme.textSecondary, height: 1.35),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                _buildConstellationAmbientCard(isWindows: false),
              ],
            ),
          ),
          const SizedBox(height: 28),
        ],
      );
    }
    final enabled = _settings.desktopWidgetEnabled;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionHeader("Windows Desktop Widgets", Icons.widgets_rounded),
        GlassContainer(
          useBackdropFilter: false,
          padding: const EdgeInsets.all(20),
          borderRadius: ArgonRadii.radiusLg,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Overview Banner
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: theme.accent.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: enabled ? theme.accent.withValues(alpha: 0.45) : theme.borderSubtle,
                  ),
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: theme.accent.withValues(alpha: 0.16),
                      ),
                      child: Icon(Icons.album_rounded, color: theme.accent, size: 22),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            "Native Low-Overhead Desktop Overlays",
                            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5, color: theme.textPrimary),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            "Lightweight Win32 GDI+ layered widgets with 0% animation CPU when paused and delta-only lyric rendering.",
                            style: TextStyle(fontSize: 11.5, color: theme.textSecondary, height: 1.35),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // Master Enable Toggle
              KeyedSubtree(
                key: const Key('desktop_widget_master_switch'),
                child: _buildSwitchTile(
                  title: Text(
                    "Enable Windows Desktop Widgets",
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15, color: theme.textPrimary),
                  ),
                  subtitle: Text(
                    "Shows draggable Floating Lyrics, Rotating Vinyl + Radial Visualizer, and Orbital Now-Playing Hub on your Windows desktop",
                    style: TextStyle(color: theme.textSecondary, fontSize: 12),
                  ),
                  value: enabled,
                  activeColor: theme.accent,
                  onChanged: (val) => _settings.setDesktopWidgetEnabled(val),
                ),
              ),
              Divider(color: theme.dividerColor, height: 22),

              AnimatedOpacity(
                opacity: enabled ? 1.0 : 0.48,
                duration: const Duration(milliseconds: 180),
                child: IgnorePointer(
                  ignoring: !enabled,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _buildSwitchTile(
                        title: Text(
                          "Rotating Vinyl & 360° Live Visualizer",
                          style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary),
                        ),
                        subtitle: Text(
                          "Spinning album disc inside a live audio-reactive radial frequency ring",
                          style: TextStyle(color: theme.textSecondary, fontSize: 12),
                        ),
                        value: _settings.desktopWidgetVinylVisualizer,
                        activeColor: theme.accent,
                        onChanged: (val) => _settings.setDesktopWidgetVinylVisualizer(val),
                      ),
                      Divider(color: theme.dividerColor, height: 18),
                      _buildSwitchTile(
                        title: Text(
                          "Floating Synced Lyrics",
                          style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary),
                        ),
                        subtitle: Text(
                          "Bold 3-line animated desktop lyrics (previous / active / next); idles at 0% CPU between lines",
                          style: TextStyle(color: theme.textSecondary, fontSize: 12),
                        ),
                        value: _settings.desktopWidgetLyrics,
                        activeColor: theme.accent,
                        onChanged: (val) => _settings.setDesktopWidgetLyrics(val),
                      ),
                      Divider(color: theme.dividerColor, height: 18),
                      _buildSwitchTile(
                        title: Text(
                          "Orbital Now-Playing & Next-Up Hub",
                          style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary),
                        ),
                        subtitle: Text(
                          "Compact bottom-left disc with quick action buttons, current track, and next queue item",
                          style: TextStyle(color: theme.textSecondary, fontSize: 12),
                        ),
                        value: _settings.desktopWidgetNowPlayingHub,
                        activeColor: theme.accent,
                        onChanged: (val) => _settings.setDesktopWidgetNowPlayingHub(val),
                      ),
                      Divider(color: theme.dividerColor, height: 22),

                      // Widget Size / Scale Controls
                      Text(
                        "Widget Size Controls",
                        style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13, color: theme.textPrimary),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final preset in const [
                            ('Small', 0.85, 0.85, 0.80),
                            ('Balanced', 1.15, 1.05, 1.00),
                            ('Large', 1.35, 1.25, 1.15),
                            ('Extra Big', 1.60, 1.45, 1.30),
                          ])
                            ChoiceChip(
                              label: Text(preset.$1),
                              selected: (_settings.desktopWidgetVinylScale - preset.$2).abs() < 0.06 &&
                                  (_settings.desktopWidgetLyricsScale - preset.$3).abs() < 0.06,
                              selectedColor: theme.accent,
                              backgroundColor: theme.surfaceElevated,
                              labelStyle: TextStyle(
                                color: ((_settings.desktopWidgetVinylScale - preset.$2).abs() < 0.06 &&
                                        (_settings.desktopWidgetLyricsScale - preset.$3).abs() < 0.06)
                                    ? theme.playButtonForeground
                                    : theme.textSecondary,
                                fontWeight: FontWeight.w600,
                                fontSize: 12,
                              ),
                              onSelected: (_) => _settings.setDesktopWidgetPresetScale(
                                preset.$2,
                                preset.$3,
                                preset.$4,
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text("Vinyl & Visualizer Size", style: TextStyle(fontSize: 12.5, color: theme.textPrimary, fontWeight: FontWeight.w500)),
                          Text("${(_settings.desktopWidgetVinylScale * 100).round()}%", style: TextStyle(fontSize: 12, color: theme.accent, fontWeight: FontWeight.bold)),
                        ],
                      ),
                      Slider(
                        value: _settings.desktopWidgetVinylScale,
                        min: 0.70,
                        max: 1.80,
                        divisions: 22,
                        activeColor: theme.accent,
                        inactiveColor: theme.sliderInactiveTrack,
                        onChanged: (v) => _settings.setDesktopWidgetVinylScale(v),
                      ),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text("Live Lyrics Size", style: TextStyle(fontSize: 12.5, color: theme.textPrimary, fontWeight: FontWeight.w500)),
                          Text("${(_settings.desktopWidgetLyricsScale * 100).round()}%", style: TextStyle(fontSize: 12, color: theme.accent, fontWeight: FontWeight.bold)),
                        ],
                      ),
                      Slider(
                        value: _settings.desktopWidgetLyricsScale,
                        min: 0.70,
                        max: 1.80,
                        divisions: 22,
                        activeColor: theme.accent,
                        inactiveColor: theme.sliderInactiveTrack,
                        onChanged: (v) => _settings.setDesktopWidgetLyricsScale(v),
                      ),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text("Orbital Hub Size", style: TextStyle(fontSize: 12.5, color: theme.textPrimary, fontWeight: FontWeight.w500)),
                          Text("${(_settings.desktopWidgetHubScale * 100).round()}%", style: TextStyle(fontSize: 12, color: theme.accent, fontWeight: FontWeight.bold)),
                        ],
                      ),
                      Slider(
                        value: _settings.desktopWidgetHubScale,
                        min: 0.70,
                        max: 1.60,
                        divisions: 18,
                        activeColor: theme.accent,
                        inactiveColor: theme.sliderInactiveTrack,
                        onChanged: (v) => _settings.setDesktopWidgetHubScale(v),
                      ),
                      Divider(color: theme.dividerColor, height: 18),

                      // Glow Style Picker
                      Text(
                        "Ring & Accent Style",
                        style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13, color: theme.textPrimary),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final entry in const [
                            ('neon_pink', 'Neon Pink'),
                            ('match_theme', 'Match App Theme'),
                            ('cyan_ice', 'Cyan Ice'),
                          ])
                            ChoiceChip(
                              label: Text(entry.$2),
                              selected: _settings.desktopWidgetStyle == entry.$1,
                              selectedColor: theme.accent,
                              backgroundColor: theme.surfaceElevated,
                              labelStyle: TextStyle(
                                color: _settings.desktopWidgetStyle == entry.$1
                                    ? theme.playButtonForeground
                                    : theme.textSecondary,
                                fontWeight: FontWeight.w600,
                                fontSize: 12,
                              ),
                              onSelected: (_) => _settings.setDesktopWidgetStyle(entry.$1),
                            ),
                        ],
                      ),
                      const SizedBox(height: 16),

                      // Frame Rate Optimization Picker
                      Text(
                        "Visualizer Frame Rate (Resource Budget)",
                        style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13, color: theme.textPrimary),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        "Caps animation & FFT polling while playing. Stops completely (0% CPU) when paused.",
                        style: TextStyle(color: theme.textSecondary, fontSize: 11.5),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final opt in const [
                            (15, '15 FPS (Eco)'),
                            (30, '30 FPS (Balanced)'),
                            (60, '60 FPS (Smooth)'),
                          ])
                            ChoiceChip(
                              label: Text(opt.$2),
                              selected: _settings.desktopWidgetFps == opt.$1,
                              selectedColor: theme.accent,
                              backgroundColor: theme.surfaceElevated,
                              labelStyle: TextStyle(
                                color: _settings.desktopWidgetFps == opt.$1
                                    ? theme.playButtonForeground
                                    : theme.textSecondary,
                                fontWeight: FontWeight.w600,
                                fontSize: 12,
                              ),
                              onSelected: (_) => _settings.setDesktopWidgetFps(opt.$1),
                            ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      _buildSwitchTile(
                        key: const Key('desktop_widget_motion_blur_switch'),
                        title: Text(
                          "Smooth Motion Blur",
                          style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary),
                        ),
                        subtitle: Text(
                          "Adds cinematic directional motion blur to floating lyrics transitions and rotating vinyl",
                          style: TextStyle(color: theme.textSecondary, fontSize: 12),
                        ),
                        value: _settings.desktopWidgetMotionBlur,
                        activeColor: theme.accent,
                        onChanged: (val) => _settings.setDesktopWidgetMotionBlur(val),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        "Desktop Lyrics Typography Font",
                        style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13, color: theme.textPrimary),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        "Applies to floating Desktop Lyrics, Live Desktop Stage & Ambient Kinetic displays.",
                        style: TextStyle(color: theme.textSecondary, fontSize: 11.5),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final fontName in AppSettings.allowedDesktopLyricsFonts)
                            ChoiceChip(
                              label: Text(
                                fontName,
                                style: TextStyle(
                                  fontFamily: fontName,
                                  color: _settings.desktopWidgetLyricsFont == fontName
                                      ? theme.playButtonForeground
                                      : theme.textSecondary,
                                  fontWeight: FontWeight.w600,
                                  fontSize: 12,
                                ),
                              ),
                              selected: _settings.desktopWidgetLyricsFont == fontName,
                              selectedColor: theme.accent,
                              backgroundColor: theme.surfaceElevated,
                              onSelected: (_) => _settings.setDesktopWidgetLyricsFont(fontName),
                            ),
                        ],
                      ),
                      Divider(color: theme.dividerColor, height: 22),

                      _buildSwitchTile(
                        title: Text(
                          "Keep Widgets Above Other Windows",
                          style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary),
                        ),
                        subtitle: Text(
                          "Turn off to keep widgets pinned to the desktop wallpaper behind apps",
                          style: TextStyle(color: theme.textSecondary, fontSize: 12),
                        ),
                        value: _settings.desktopWidgetAlwaysOnTop,
                        activeColor: theme.accent,
                        onChanged: (val) => _settings.setDesktopWidgetAlwaysOnTop(val),
                      ),
                      Divider(color: theme.dividerColor, height: 18),
                      _buildSwitchTile(
                        title: Text(
                          "Lock Widget Positions (Click-Through Lyrics & Vinyl)",
                          style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary),
                        ),
                        subtitle: Text(
                          "Prevents accidental dragging; lets clicks pass through Lyrics & Vinyl to windows underneath",
                          style: TextStyle(color: theme.textSecondary, fontSize: 12),
                        ),
                        value: _settings.desktopWidgetLocked,
                        activeColor: theme.accent,
                        onChanged: (val) => _settings.setDesktopWidgetLocked(val),
                      ),
                      const SizedBox(height: 12),
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: theme.textPrimary,
                          side: BorderSide(color: theme.borderLight),
                          minimumSize: const Size(double.infinity, 40),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        icon: const Icon(Icons.restart_alt_rounded, size: 18),
                        label: const Text("Reset Widget Positions to Default Corners"),
                        onPressed: () async {
                          await DesktopWidgetService.instance.resetPositions();
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text("Desktop widget positions reset.")),
                            );
                          }
                        },
                      ),
                    ],
                  ),
                ),
              ),
              Divider(color: theme.dividerColor, height: 28),
              _buildConstellationAmbientCard(isWindows: true),
            ],
          ),
        ),
        const SizedBox(height: 28),
      ],
    );
  }

  Widget _buildConstellationAmbientCard({required bool isWindows}) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF2B0509), Color(0xFF5A0B14)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.22),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(9),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.withValues(alpha: 0.12),
                ),
                child: const Icon(
                  Icons.track_changes_rounded,
                  color: Colors.white,
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      "Constellation & Kinetic Ambient Display",
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      isWindows
                          ? "Constellation Web, Kinetic Stack, Kinetic Stage & Echo Wave in fullscreen or smooth 60fps directly on your desktop."
                          : "Constellation Web, Kinetic Stack, Kinetic Stage & Echo Wave in immersive fullscreen or Lock-Screen ambient display.",
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: Colors.white70,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          const Text(
            "VISUAL LYRIC MODE",
            style: TextStyle(
              color: Colors.white70,
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.2,
            ),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final styleEntry in const [
                ('constellation', 'Constellation Web'),
                ('kinetic_stack', 'Kinetic Stack'),
                ('kinetic_stage', 'Kinetic Stage (Poster & Metro)'),
                ('kinetic_echo', 'Echo Wave'),
                ('kinetic_prism', 'Chromatic Drift (Minimal Color)'),
                ('kinetic_neon', 'Neon Verse (Kinetic Flow)'),
                ('kinetic_timepiece', 'Timepiece (Clockwork Dial)'),
              ])
                ChoiceChip(
                  label: Text(
                    styleEntry.$2,
                    style: TextStyle(
                      fontSize: 11.5,
                      color: _settings.constellationStyle == styleEntry.$1
                          ? Colors.black
                          : Colors.white,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  selected: _settings.constellationStyle == styleEntry.$1,
                  selectedColor: Colors.white,
                  backgroundColor: Colors.white.withValues(alpha: 0.12),
                  side: BorderSide(color: Colors.white.withValues(alpha: 0.24)),
                  onSelected: (_) =>
                      _settings.setConstellationStyle(styleEntry.$1),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              const Text(
                "DISPLAY SIZE / SCALE",
                style: TextStyle(
                  color: Colors.white70,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.2,
                ),
              ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  "${(_settings.desktopStageScale * 100).round()}%",
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          Slider(
            key: const Key('desktop_stage_scale_slider'),
            value: _settings.desktopStageScale.clamp(0.70, 2.20),
            min: 0.70,
            max: 2.20,
            divisions: 15,
            activeColor: Colors.white,
            inactiveColor: Colors.white24,
            onChanged: (v) => _settings.setDesktopStageScale(v),
          ),
          const SizedBox(height: 6),
          const Text(
            "BACKDROP & COLOR THEME",
            style: TextStyle(
              color: Colors.white70,
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.2,
            ),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final entry in const [
                ('cover_art', 'Cover Art'),
                ('black', 'Pure Black'),
                ('white', 'Pure White'),
                ('blue', 'Electric Blue'),
                ('crimson', 'Crimson Velvet'),
                ('album', 'Album Gradient'),
                ('obsidian', 'Midnight Obsidian'),
                ('gold', 'Royal Noir'),
                ('emerald', 'Emerald Dusk'),
                ('violet', 'Ultraviolet'),
              ])
                ChoiceChip(
                  label: Text(
                    entry.$2,
                    style: TextStyle(
                      fontSize: 11.5,
                      color: _settings.constellationPalette == entry.$1
                          ? Colors.black
                          : Colors.white,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  selected: _settings.constellationPalette == entry.$1,
                  selectedColor: Colors.white,
                  backgroundColor: Colors.white.withValues(alpha: 0.12),
                  side: BorderSide(
                    color: Colors.white.withValues(alpha: 0.24),
                  ),
                  onSelected: (_) =>
                      _settings.setConstellationPalette(entry.$1),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: CheckboxListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  activeColor: Colors.white,
                  checkColor: const Color(0xFF2B0509),
                  title: const Text(
                    "Glowing Edge",
                    style: TextStyle(color: Colors.white, fontSize: 12),
                  ),
                  value: _settings.constellationGlowBorder,
                  onChanged: (v) =>
                      _settings.setConstellationGlowBorder(v ?? true),
                ),
              ),
              Expanded(
                child: CheckboxListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  activeColor: Colors.white,
                  checkColor: const Color(0xFF2B0509),
                  title: const Text(
                    "Motion Blur",
                    style: TextStyle(color: Colors.white, fontSize: 12),
                  ),
                  value: _settings.constellationMotionBlur,
                  onChanged: (v) =>
                      _settings.setConstellationMotionBlur(v ?? true),
                ),
              ),
              Expanded(
                child: CheckboxListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  activeColor: Colors.white,
                  checkColor: const Color(0xFF2B0509),
                  title: const Text(
                    "Lock Quote",
                    style: TextStyle(color: Colors.white, fontSize: 12),
                  ),
                  value: _settings.constellationShowQuote,
                  onChanged: (v) =>
                      _settings.setConstellationShowQuote(v ?? true),
                ),
              ),
            ],
          ),
          if (isWindows) ...[
            const SizedBox(height: 8),
            // Play directly on Windows Desktop Screen (Live Desktop Stage)
            SwitchListTile(
              key: const Key('desktop_live_stage_switch'),
              dense: true,
              contentPadding: EdgeInsets.zero,
              activeThumbColor: Colors.white,
              activeTrackColor: Colors.white38,
              title: const Text(
                "Play Live on Windows Desktop Screen (60fps)",
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              subtitle: const Text(
                "Projects the active Constellation / Kinetic lyric mode directly onto your desktop screen behind windows",
                style: TextStyle(color: Colors.white70, fontSize: 11),
              ),
              value: _settings.desktopStageEnabled,
              onChanged: (v) => _settings.setDesktopStageEnabled(v),
            ),
            if (_settings.desktopStageEnabled) ...[
              const SizedBox(height: 4),
              const Text(
                "DESKTOP SCREEN BACKDROP",
                style: TextStyle(
                  color: Colors.white70,
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.2,
                ),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final bg in const [
                    ('cover_art', 'Cover Art'),
                    ('transparent', 'My Wallpaper'),
                    ('black', 'Black'),
                    ('white', 'White'),
                    ('blue', 'Blue'),
                    ('crimson', 'Crimson'),
                    ('obsidian', 'Obsidian'),
                    ('gold', 'Gold'),
                    ('emerald', 'Emerald'),
                    ('violet', 'Violet'),
                  ])
                    ChoiceChip(
                      label: Text(
                        bg.$2,
                        style: TextStyle(
                          fontSize: 11,
                          color: _settings.desktopStageBackdrop == bg.$1
                              ? Colors.black
                              : Colors.white,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      selected: _settings.desktopStageBackdrop == bg.$1,
                      selectedColor: Colors.white,
                      backgroundColor: Colors.white.withValues(alpha: 0.12),
                      side: BorderSide(color: Colors.white.withValues(alpha: 0.24)),
                      onSelected: (_) => _settings.setDesktopStageBackdrop(bg.$1),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 8),
            const Text(
              "AUTO AMBIENT LOCK-SCREEN ON PC IDLE",
              style: TextStyle(
                color: Colors.white70,
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.2,
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final entry in const [
                  (0, 'Off'),
                  (1, '1 min'),
                  (2, '2 min'),
                  (5, '5 min'),
                  (10, '10 min'),
                ])
                  ChoiceChip(
                    label: Text(
                      entry.$2,
                      style: TextStyle(
                        fontSize: 11,
                        color: _settings.constellationAutoLockMinutes ==
                                entry.$1
                            ? Colors.black
                            : Colors.white,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    selected:
                        _settings.constellationAutoLockMinutes ==
                            entry.$1,
                    selectedColor: Colors.white,
                    backgroundColor:
                        Colors.white.withValues(alpha: 0.12),
                    side: BorderSide(
                      color: Colors.white.withValues(alpha: 0.24),
                    ),
                    onSelected: (_) =>
                        _settings.setConstellationAutoLockMinutes(
                            entry.$1),
                  ),
              ],
            ),
            CheckboxListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              activeColor: Colors.white,
              checkColor: const Color(0xFF2B0509),
              title: const Text(
                "Live Lyrics & Cover Art on Windows Lock Screen (Win+L SMTC)",
                style: TextStyle(color: Colors.white, fontSize: 12),
              ),
              value: _settings.windowsLockScreenLyrics,
              onChanged: (v) =>
                  _settings.setWindowsLockScreenLyrics(v ?? true),
            ),
          ],
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  key: const Key('launch_constellation_ambient_btn'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: const Color(0xFF2B0509),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    padding: const EdgeInsets.symmetric(vertical: 11),
                  ),
                  icon: const Icon(Icons.fullscreen_rounded, size: 18),
                  label: Text(
                    isWindows ? "Fullscreen on PC" : "Launch Fullscreen",
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  onPressed: () {
                    ConstellationAmbientScreen.show(
                      context,
                      widget.controller,
                      startInLockMode: false,
                      autoFullscreenOnDesktop: true,
                    );
                  },
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  key: const Key('launch_constellation_lock_btn'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: BorderSide(
                      color: Colors.white.withValues(alpha: 0.45),
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    padding: const EdgeInsets.symmetric(vertical: 11),
                  ),
                  icon: const Icon(Icons.lock_clock_rounded, size: 18),
                  label: const Text(
                    "Lock-Screen Mode",
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  onPressed: () {
                    ConstellationAmbientScreen.show(
                      context,
                      widget.controller,
                      startInLockMode: true,
                      autoFullscreenOnDesktop: true,
                    );
                  },
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildArgonManCompanionSection() {
    final seenCount = ArgonManGuides.all
        .where((g) => _settings.hasSeenArgonManGuide(g.id))
        .length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionHeader("ArgonMan Snowman Companion", Icons.ac_unit_rounded),
        GlassContainer(
          useBackdropFilter: false,
          padding: const EdgeInsets.all(20),
          borderRadius: ArgonRadii.radiusLg,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  ArgonManAvatar(size: 72, accentColor: theme.accent),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          "Meet ArgonMan",
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w900,
                            color: theme.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          "Your friendly snowman guide appears once on each page and Settings section to explain features and how to turn them on.",
                          style: TextStyle(
                            fontSize: 12.2,
                            color: theme.textSecondary,
                            height: 1.35,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              _buildSwitchTile(
                key: const Key('argonman_enabled_switch'),
                title: Text(
                  "Enable ArgonMan Companion",
                  style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary),
                ),
                subtitle: Text(
                  "Show one-time interactive guides when exploring new pages ($seenCount/${ArgonManGuides.all.length} completed)",
                  style: TextStyle(color: theme.textSecondary, fontSize: 12),
                ),
                value: _settings.argonManEnabled,
                activeColor: theme.accent,
                onChanged: (v) => _settings.setArgonManEnabled(v),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                children: [
                  ElevatedButton.icon(
                    key: const Key('argonman_rewind_all_btn'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: theme.accent,
                      foregroundColor: theme.playButtonForeground,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    icon: const Icon(Icons.replay_rounded, size: 17),
                    label: const Text(
                      "Rewind Entire App Tour",
                      style: TextStyle(fontWeight: FontWeight.w800),
                    ),
                    onPressed: () {
                      _settings.setArgonManEnabled(true);
                      _settings.rewindAllArgonManGuides();
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text("ArgonMan rewound! He will guide you again on every page."),
                        ),
                      );
                    },
                  ),
                ],
              ),
              Divider(color: theme.dividerColor, height: 28),
              Text(
                "REWIND SPECIFIC SECTION GUIDES",
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.4,
                  color: theme.textSecondary,
                ),
              ),
              const SizedBox(height: 10),
              for (final guide in ArgonManGuides.all) ...[
                Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: theme.textPrimary.withValues(alpha: 0.03),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: theme.borderSubtle),
                  ),
                  child: Row(
                    children: [
                      Icon(guide.icon, size: 19, color: theme.accent),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              guide.categoryLabel,
                              style: TextStyle(
                                fontSize: 13.2,
                                fontWeight: FontWeight.w700,
                                color: theme.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              _settings.hasSeenArgonManGuide(guide.id)
                                  ? "Completed · Tap Rewind to hear ArgonMan explain this section again"
                                  : "Ready to appear on next visit",
                              style: TextStyle(
                                fontSize: 11,
                                color: _settings.hasSeenArgonManGuide(guide.id)
                                    ? theme.textSecondary
                                    : theme.accent,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton.icon(
                        key: Key('argonman_rewind_${guide.id}'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: theme.accent,
                          side: BorderSide(color: theme.accent.withValues(alpha: 0.45)),
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          minimumSize: Size.zero,
                        ),
                        icon: const Icon(Icons.replay_rounded, size: 14),
                        label: const Text("Rewind", style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
                        onPressed: () {
                          _settings.setArgonManEnabled(true);
                          _settings.rewindArgonManGuide(guide.id);
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text("ArgonMan will guide '${guide.categoryLabel}' on your next visit!"),
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 28),
      ],
    );
  }

  // ==========================================
  // SECTION 5: APPEARANCE & THEMES
  // ==========================================
  Widget _buildAppearanceSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionHeader("Appearance & Themes", Icons.palette_rounded),
        const ArgonVisualAnimationDeck(),
        const SizedBox(height: 16),
        const ArgonGestureMotionCards(),
        const SizedBox(height: 16),
        GlassContainer(
          useBackdropFilter: false,
          padding: const EdgeInsets.all(20),
          borderRadius: ArgonRadii.radiusLg,
          child: Column(
            children: [
              _buildSwitchTile(
                title: Text("Liquid Glass Surfaces", style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary)),
                subtitle: Text("Renders specular highlights, translucency, and selective structural blur", style: TextStyle(color: theme.textSecondary, fontSize: 12)),
                value: _settings.liquidGlass,
                activeColor: theme.accent,
                onChanged: (val) => _settings.setLiquidGlass(val),
              ),
              Divider(color: theme.dividerColor, height: 20),
              const ProgressBarStylePicker(),
              Divider(color: theme.dividerColor, height: 20),
              _buildSwitchTile(
                title: Text("Tactile 3D Press Animations", style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary)),
                subtitle: Text("Realistic 3D perspective press tilt & spring rebound across cards and buttons", style: TextStyle(color: theme.textSecondary, fontSize: 12)),
                value: _settings.tactile3dEnabled,
                activeColor: theme.accent,
                onChanged: (val) => _settings.setTactile3dEnabled(val),
              ),
              Divider(color: theme.dividerColor, height: 20),
              _buildSwitchTile(
                title: Text("Haptic Feedback", style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary)),
                subtitle: Text("Crisp tactile haptics on presses, Cover Flow swipes, and seeking", style: TextStyle(color: theme.textSecondary, fontSize: 12)),
                value: _settings.hapticsEnabled,
                activeColor: theme.accent,
                onChanged: (val) => _settings.setHapticsEnabled(val),
              ),
              Divider(color: theme.dividerColor, height: 20),
              _buildSwitchTile(
                title: Text("3D Perspective Lyrics Mode", style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary)),
                subtitle: Text("Floating 3D depth-field synced lyrics with touch & mouse parallax everywhere", style: TextStyle(color: theme.textSecondary, fontSize: 12)),
                value: _settings.lyrics3dMode,
                activeColor: theme.accent,
                onChanged: (val) => _settings.setLyrics3dMode(val),
              ),
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                leading: Icon(Icons.palette_outlined, color: theme.accent),
                title: Text("Lyrics Style Studio (Effects, Fonts & Colors)", style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary)),
                subtitle: Text(
                  "Effect: ${_settings.lyricsEffect} • Font: ${_settings.lyricsFontFamily}",
                  style: TextStyle(color: theme.textSecondary, fontSize: 12),
                ),
                trailing: Icon(Icons.chevron_right_rounded, color: theme.textMuted),
                onTap: () => LyricsStyleStudioSheet.show(context),
              ),
              Divider(color: theme.dividerColor, height: 20),
              _buildSwitchTile(
                title: Text("AMOLED Pure Black Mode", style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary)),
                subtitle: Text("True #000000 zero-pixel-power black surfaces across the entire app", style: TextStyle(color: theme.textSecondary, fontSize: 12)),
                value: _settings.amoledBlackMode,
                activeColor: theme.accent,
                onChanged: (val) => _settings.setAmoledBlackMode(val),
              ),
              Divider(color: theme.dividerColor, height: 20),
              _buildSwitchTile(
                title: Text("Premium Glowing Progress Bar", style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary)),
                subtitle: Text("Thin timeline scrubber with a luminous glowing progress indicator across players", style: TextStyle(color: theme.textSecondary, fontSize: 12)),
                value: _settings.glowingProgressBar,
                activeColor: theme.accent,
                onChanged: (val) => _settings.setGlowingProgressBar(val),
              ),
              Divider(color: theme.dividerColor, height: 20),
              _buildDropdownRow<String>(
                title: "Theme Mode",
                value: _settings.themeMode,
                items: ['Dark', 'Light', 'System'].map((m) => DropdownMenuItem(value: m, child: Text(m))).toList(),
                onChanged: (val) {
                  if (val != null) _settings.setThemeMode(val);
                },
              ),
              const SizedBox(height: 12),
              // Theme Picker with Categories, Live Animated Previews, Favorites, Auto Time & Custom JSON
              ThemePickerPanel(settings: _settings),
              if (_settings.themeMode == 'System') ...[
                Divider(color: theme.dividerColor, height: 20),
                _buildDropdownRow<String>(
                  title: "When System is Dark",
                  value: ArgonThemeCatalog.darkDropdownNames.contains(_settings.selectedDarkTheme)
                      ? _settings.selectedDarkTheme
                      : 'Aurora',
                  items: ArgonThemeCatalog.darkDropdownNames
                      .map((t) => DropdownMenuItem(value: t, child: Text(t)))
                      .toList(),
                  onChanged: (val) {
                    if (val != null) _settings.setSelectedDarkTheme(val);
                  },
                ),
                Divider(color: theme.dividerColor, height: 20),
                _buildDropdownRow<String>(
                  title: "When System is Light",
                  value: ArgonThemeCatalog.lightDropdownNames.contains(_settings.selectedLightTheme)
                      ? _settings.selectedLightTheme
                      : 'White and Gold',
                  items: ArgonThemeCatalog.lightDropdownNames
                      .map((t) => DropdownMenuItem(value: t, child: Text(t)))
                      .toList(),
                  onChanged: (val) {
                    if (val != null) _settings.setSelectedLightTheme(val);
                  },
                ),
              ],
              Divider(color: theme.dividerColor, height: 20),
              if (theme.themeId == 'royal_aurum' || _settings.selectedDarkTheme == 'Royal Aurum') ...[
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text(
                    "Royal Aurum Effects",
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: theme.accent,
                      letterSpacing: 0.4,
                    ),
                  ),
                ),
                _buildSwitchTile(
                  title: Text("Velvet Background Animation", style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary)),
                  subtitle: Text("Animated burgundy velvet gradient waves behind the player", style: TextStyle(color: theme.textSecondary, fontSize: 12)),
                  value: _settings.velvetBackgroundAnimation,
                  activeColor: theme.accent,
                  onChanged: (val) => _settings.setVelvetBackgroundAnimation(val),
                ),
                _buildSwitchTile(
                  title: Text("Gold Particle Effects", style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary)),
                  subtitle: Text("Very subtle floating gold dust motes across Royal Aurum surfaces", style: TextStyle(color: theme.textSecondary, fontSize: 12)),
                  value: _settings.goldParticleEffects,
                  activeColor: theme.accent,
                  onChanged: (val) => _settings.setGoldParticleEffects(val),
                ),
                _buildSwitchTile(
                  title: Text("Dynamic Album Glow", style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary)),
                  subtitle: Text("Album-art-reactive ruby and champagne ambient lighting", style: TextStyle(color: theme.textSecondary, fontSize: 12)),
                  value: _settings.royalDynamicAlbumGlow,
                  activeColor: theme.accent,
                  onChanged: (val) => _settings.setRoyalDynamicAlbumGlow(val),
                ),
                _buildDropdownRow<String>(
                  title: "Glass Intensity",
                  value: _settings.royalGlassIntensity,
                  items: ['Low', 'Medium', 'High']
                      .map((v) => DropdownMenuItem(value: v, child: Text(v)))
                      .toList(),
                  onChanged: (val) {
                    if (val != null) _settings.setRoyalGlassIntensity(val);
                  },
                ),
                _buildDropdownRow<String>(
                  title: "Animation Intensity",
                  value: _settings.royalAnimationIntensity,
                  items: ['Subtle', 'Normal']
                      .map((v) => DropdownMenuItem(value: v, child: Text(v)))
                      .toList(),
                  onChanged: (val) {
                    if (val != null) _settings.setRoyalAnimationIntensity(val);
                  },
                ),
                Divider(color: theme.dividerColor, height: 20),
              ],
              _buildSwitchTile(
                title: Text("Custom Accent Colour", style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary)),
                subtitle: Text("Override theme's native accent with your personalized palette color", style: TextStyle(color: theme.textSecondary, fontSize: 12)),
                value: _settings.useCustomAccent,
                activeColor: theme.accent,
                onChanged: (val) {
                  _settings.setUseCustomAccent(val);
                  if (val && _settings.customAccentColor == null) {
                    _settings.setCustomAccentColor(theme.accent.toARGB32());
                  }
                },
              ),
              if (_settings.useCustomAccent) ...[
                _buildCustomAccentPicker(theme),
              ],
              Divider(color: theme.dividerColor, height: 20),
              _buildDropdownRow<String>(
                title: "Cover Quality",
                value: _settings.coverQuality,
                items: [
                  const DropdownMenuItem(value: 'HD', child: Text("HD (1200px High-DPI)")),
                  const DropdownMenuItem(value: 'Standard', child: Text("Standard (512px)")),
                  const DropdownMenuItem(value: 'Data saver', child: Text("Data saver (256px)")),
                ],
                onChanged: (val) {
                  if (val != null) _settings.setCoverQuality(val);
                },
              ),
              Divider(color: theme.dividerColor, height: 20),
              _buildSwitchTile(
                title: Text("Dynamic Colours (Artwork Theming)", style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary)),
                subtitle: Text("Extracts palette from album art and subtly tints UI surfaces, lyrics, and player", style: TextStyle(color: theme.textSecondary, fontSize: 12)),
                value: _settings.dynamicArtTheming,
                activeColor: theme.accent,
                onChanged: (val) => _settings.setDynamicArtTheming(val),
              ),
              if (_settings.dynamicArtTheming) ...[
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text("Theming Intensity", style: TextStyle(fontSize: 12, color: theme.textSecondary)),
                      Text("${(_settings.dynamicArtIntensity * 100).toInt()}%", style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: theme.accent)),
                    ],
                  ),
                ),
                Slider(
                  value: _settings.dynamicArtIntensity,
                  min: 0.1,
                  max: 1.0,
                  activeColor: theme.accent,
                  inactiveColor: theme.sliderInactiveTrack,
                  onChanged: (val) => _settings.setDynamicArtIntensity(val),
                ),
              ],
              Divider(color: theme.dividerColor, height: 20),
              _buildSwitchTile(
                title: Text("Full-Screen Hero Cover Art", style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary)),
                subtitle: Text("Expands high-resolution artwork across full window in now playing mode", style: TextStyle(color: theme.textSecondary, fontSize: 12)),
                value: _settings.fullscreenCoverArt,
                activeColor: theme.accent,
                onChanged: (val) => _settings.setFullscreenCoverArt(val),
              ),
              Divider(color: theme.dividerColor, height: 20),
              _buildSwitchTile(
                title: Text("Animated Cover Art (Canvases)", style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary)),
                subtitle: Text("Plays looping video art only when provided by track source", style: TextStyle(color: theme.textSecondary, fontSize: 12)),
                value: _settings.animatedCoverArt,
                activeColor: theme.accent,
                onChanged: (val) => _settings.setAnimatedCoverArt(val),
              ),
              if (_settings.animatedCoverArt) ...[
                _buildSwitchTile(
                  title: Text("Animated Art over Wi-Fi Only", style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary)),
                  subtitle: Text("Disables motion canvas on metered cellular data to conserve bandwidth", style: TextStyle(color: theme.textSecondary, fontSize: 12)),
                  value: !_settings.animatedArtCellular,
                  activeColor: theme.accent,
                  onChanged: (val) => _settings.setAnimatedArtCellular(!val),
                ),
              ],
              Divider(color: theme.dividerColor, height: 20),
              _buildSwitchTile(
                title: Text("Pixel Shift", style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary)),
                subtitle: Text("Breaks album artwork into digital square tiles that disperse and reconstruct on track changes", style: TextStyle(color: theme.textSecondary, fontSize: 12)),
                value: _settings.pixelShiftEnabled,
                activeColor: theme.accent,
                onChanged: (val) => _settings.setPixelShiftEnabled(val),
              ),
              Divider(color: theme.dividerColor, height: 20),
              FutureBuilder<bool>(
                future: _hasGyroFuture,
                builder: (context, snap) {
                  final hasGyro = snap.data ?? false;
                  final desktopPreview = !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;
                  final canEnable = hasGyro || desktopPreview;
                  return _buildSwitchTile(
                    title: Text("HoloDeck 3D Player", style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary)),
                    subtitle: Text(
                      canEnable
                          ? (hasGyro
                              ? "Gyroscope-driven 3D perspective artwork, drag tilt, spring physics & liquid track transitions"
                              : "Desktop interactive 3D floating artwork, drag tilt, spring physics & liquid track transitions")
                          : "Requires hardware gyroscope sensor (not detected on this Android device)",
                      style: TextStyle(color: theme.textSecondary, fontSize: 12),
                    ),
                    value: canEnable ? _settings.holoDeckEnabled : false,
                    activeColor: theme.accent,
                    onChanged: canEnable ? (val) => _settings.setHoloDeckEnabled(val) : null,
                  );
                },
              ),
              Divider(color: theme.dividerColor, height: 20),
              _buildSwitchTile(
                title: Text("Adaptive Theme Per Playlist", style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary)),
                subtitle: Text("Applies each playlist's custom or extracted color palette to playlist views and player backdrop", style: TextStyle(color: theme.textSecondary, fontSize: 12)),
                value: _settings.adaptivePlaylistThemes,
                activeColor: theme.accent,
                onChanged: (val) => _settings.setAdaptivePlaylistThemes(val),
              ),
              Divider(color: theme.dividerColor, height: 20),
              ListenableBuilder(
                listenable: AnimatedArtworkService.instance,
                builder: (context, _) {
                  final animService = AnimatedArtworkService.instance;
                  return Column(
                    children: [
                      _buildSwitchTile(
                        title: Text("Synthesized Motion Cover Effect", style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary)),
                        subtitle: Text(
                          "Subtle 3D perspective parallax and tilt from still artwork (Clearly labelled as an effect, never presented as real video artwork)",
                          style: TextStyle(color: theme.textSecondary, fontSize: 12),
                        ),
                        value: animService.synthesizedParallaxEnabled,
                        activeColor: theme.accent,
                        onChanged: (val) => animService.setSynthesizedParallaxEnabled(val),
                      ),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 28),
      ],
    );
  }

  // ==========================================
  // SECTION 5b: PERFORMANCE & BATTERY
  // ==========================================
  Widget _buildPerformanceSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionHeader("Performance & Battery", Icons.speed_rounded),
        GlassContainer(
          useBackdropFilter: false,
          padding: const EdgeInsets.all(20),
          borderRadius: ArgonRadii.radiusLg,
          child: Column(
            children: [
              _buildSwitchTile(
                title: Text("Gaming Mode (Max Performance)", style: TextStyle(fontWeight: FontWeight.w700, color: theme.textPrimary)),
                subtitle: Text("Cuts RAM, CPU & GPU to the minimum (disables blurs, particles, shaders & caps image cache to 10 MB) for ultra-smooth 165Hz multitasking", style: TextStyle(color: theme.textSecondary, fontSize: 12)),
                value: _settings.gamingMode,
                activeColor: const Color(0xFF10B981),
                onChanged: (val) => _settings.setGamingMode(val),
              ),
              Divider(color: theme.dividerColor, height: 20),
              _buildSwitchTile(
                title: Text("High Performance Mode", style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary)),
                subtitle: Text("Disables all blur passes and enforces solid opaque fills to minimize GPU overhead", style: TextStyle(color: theme.textSecondary, fontSize: 12)),
                value: _settings.highPerformanceMode,
                activeColor: theme.accent,
                onChanged: (val) => _settings.setHighPerformanceMode(val),
              ),
              Divider(color: theme.dividerColor, height: 20),
              _buildSwitchTile(
                title: Text("Reduce Transparency", style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary)),
                subtitle: Text("Swaps liquid glass backdrop blur with solid opaque surfaces to conserve GPU resources", style: TextStyle(color: theme.textSecondary, fontSize: 12)),
                value: _settings.reduceTransparency,
                activeColor: theme.accent,
                onChanged: (val) => _settings.setReduceTransparency(val),
              ),
              Divider(color: theme.dividerColor, height: 20),
              _buildSwitchTile(
                title: Text("Reduce Motion", style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary)),
                subtitle: Text("Disables heavy UI transitions and animations", style: TextStyle(color: theme.textSecondary, fontSize: 12)),
                value: _settings.reduceMotion,
                activeColor: theme.accent,
                onChanged: (val) => _settings.setReduceMotion(val),
              ),
              Divider(color: theme.dividerColor, height: 20),
              _buildSwitchTile(
                title: Text("UI Motion Blur", style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary)),
                subtitle: Text("Applies cinematic directional velocity blur during scroll, page transitions, and gestures", style: TextStyle(color: theme.textSecondary, fontSize: 12)),
                value: _settings.motionBlur,
                activeColor: theme.accent,
                onChanged: (val) => _settings.setMotionBlur(val),
              ),
              Divider(color: theme.dividerColor, height: 20),
              _buildSwitchTile(
                title: Text("Battery Saver Mode", style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary)),
                subtitle: Text("Reduces animations, pauses visual particles, liquid blur & motion cover videos to save battery", style: TextStyle(color: theme.textSecondary, fontSize: 12)),
                value: _settings.batterySaverMode,
                activeColor: theme.accent,
                onChanged: (val) => _settings.setBatterySaverMode(val),
              ),
              Divider(color: theme.dividerColor, height: 20),
              _buildDropdownRow<String>(
                title: "Scroll Type",
                value: _settings.scrollType,
                items: const [
                  DropdownMenuItem(value: 'Bouncing', child: Text('Bouncing (Fluid)')),
                  DropdownMenuItem(value: 'Clamping', child: Text('Clamping (Crisp)')),
                  DropdownMenuItem(value: 'Snap', child: Text('Snap (Paginated Shelves)')),
                ],
                onChanged: (val) {
                  if (val != null) _settings.setScrollType(val);
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 28),
      ],
    );
  }

  // ==========================================
  // SECTION 5c: LANGUAGE & TRANSLATION
  // ==========================================
  Widget _buildLanguageSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionHeader("Language & Translation", Icons.language_rounded),
        GlassContainer(
          useBackdropFilter: false,
          padding: const EdgeInsets.all(20),
          borderRadius: ArgonRadii.radiusLg,
          child: Column(
            children: [
              _buildDropdownRow<String>(
                title: "Application Language",
                value: AppL10n.supportedLanguages.any((e) => e.name == _settings.appLanguage)
                    ? _settings.appLanguage
                    : 'English',
                items: AppL10n.supportedLanguages
                    .map((l) => DropdownMenuItem(
                          value: l.name,
                          child: Text('${l.name} (${l.nativeName})'),
                        ))
                    .toList(),
                onChanged: (val) {
                  if (val != null) _settings.setAppLanguage(val);
                },
              ),
              Divider(color: theme.dividerColor, height: 20),
              _buildSwitchTile(
                title: Text("Show Translations & Romanization", style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary)),
                subtitle: Text("Display translated or romanized sub-lines beneath original script lyrics", style: TextStyle(color: theme.textSecondary, fontSize: 12)),
                value: _settings.showLyricsTranslation,
                activeColor: theme.accent,
                onChanged: (val) => _settings.setShowLyricsTranslation(val),
              ),
              Divider(color: theme.dividerColor, height: 20),
              _buildDropdownRow<String>(
                title: "Lyrics Translation Target",
                value: AppL10n.supportedLanguages.any((e) => e.name == _settings.translationLanguage)
                    ? _settings.translationLanguage
                    : 'English',
                items: AppL10n.supportedLanguages
                    .map((l) => DropdownMenuItem(
                          value: l.name,
                          child: Text('${l.name} (${l.nativeName})'),
                        ))
                    .toList(),
                onChanged: (val) {
                  if (val != null) _settings.setTranslationLanguage(val);
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 28),
      ],
    );
  }

  // ==========================================
  // SECTION 6: LYRICS SOURCES
  // ==========================================
  Widget _buildLyricsSourcesSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionHeader("Lyrics Sources & Ordering", Icons.lyrics_rounded),
        GlassContainer(
          useBackdropFilter: false,
          padding: const EdgeInsets.all(20),
          borderRadius: ArgonRadii.radiusLg,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ArgonLyricsProvidersDeck(controller: widget.controller),
              Divider(color: theme.dividerColor, height: 24),
              const ArgonLyricsAnimationPanel(),
              Divider(color: theme.dividerColor, height: 24),
              _buildSwitchTile(
                title: Text("Open Lyrics in Fullscreen by Default", style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary)),
                subtitle: Text("Launch dedicated fullscreen lyrics view when opening lyrics from player", style: TextStyle(color: theme.textSecondary, fontSize: 12)),
                value: _settings.openLyricsInFullscreenByDefault,
                activeColor: theme.accent,
                onChanged: (val) => _settings.setOpenLyricsInFullscreenByDefault(val),
              ),
              Divider(color: theme.dividerColor, height: 20),
              _buildSwitchTile(
                key: const Key('smart_lyric_provider_switch'),
                title: Text("Smart Auto Lyric Provider Switch", style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary)),
                subtitle: Text("Automatically detects delayed or off-beat lyrics and switches providers until the best sync is found (reverts to original if none is better)", style: TextStyle(color: theme.textSecondary, fontSize: 12)),
                value: _settings.smartLyricProviderSwitch,
                activeColor: theme.accent,
                onChanged: (val) {
                  _settings.setSmartLyricProviderSwitch(val);
                  widget.controller.reloadLyrics();
                },
              ),
              Divider(color: theme.dividerColor, height: 20),
              _buildSwitchTile(
                title: Text("Synchronized Lyrics", style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary)),
                subtitle: Text("Scroll lines dynamically with music and track word-by-word timing", style: TextStyle(color: theme.textSecondary, fontSize: 12)),
                value: _settings.syncedLyrics,
                activeColor: theme.accent,
                onChanged: (val) => _settings.setSyncedLyrics(val),
              ),
              Divider(color: theme.dividerColor, height: 20),
              _buildDropdownRow<String>(
                title: "Lyrics Font Size",
                value: _settings.lyricsFontSize,
                items: ['Small', 'Medium', 'Large', 'Extra Large']
                    .map((s) => DropdownMenuItem(value: s, child: Text(s)))
                    .toList(),
                onChanged: (val) {
                  if (val != null) _settings.setLyricsFontSize(val);
                },
              ),
              Divider(color: theme.dividerColor, height: 20),
              _buildDropdownRow<String>(
                title: "Lyrics Alignment",
                value: _settings.lyricsAlignment,
                items: ['Centre', 'Left']
                    .map((a) => DropdownMenuItem(value: a, child: Text(a)))
                    .toList(),
                onChanged: (val) {
                  if (val != null) _settings.setLyricsAlignment(val);
                },
              ),
              Divider(color: theme.dividerColor, height: 20),
              _buildSwitchTile(
                title: Text("Blur Unfocused Lyrics", style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary)),
                subtitle: Text("Gently blurs past and future lines to spotlight currently sung lyric", style: TextStyle(color: theme.textSecondary, fontSize: 12)),
                value: _settings.blurUnfocusedLyrics,
                activeColor: theme.accent,
                onChanged: (val) => _settings.setBlurUnfocusedLyrics(val),
              ),
              Divider(color: theme.dividerColor, height: 20),
              _buildDropdownRow<String>(
                title: "Lyrics Background Style",
                value: _settings.lyricsBackgroundStyle,
                items: ['Album Gradient', 'Visualizer', 'Minimal Theme']
                    .map((s) => DropdownMenuItem(value: s, child: Text(s)))
                    .toList(),
                onChanged: (val) {
                  if (val != null) _settings.setLyricsBackgroundStyle(val);
                },
              ),
              Divider(color: theme.dividerColor, height: 20),
              _buildSwitchTile(
                title: Text("Show Translations & Romanization", style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary)),
                subtitle: Text("Display translated or romanized sub-lines beneath original script lyrics", style: TextStyle(color: theme.textSecondary, fontSize: 12)),
                value: _settings.showLyricsTranslation,
                activeColor: theme.accent,
                onChanged: (val) => _settings.setShowLyricsTranslation(val),
              ),
              Divider(color: theme.dividerColor, height: 20),
              _buildDropdownRow<String>(
                title: "Lyrics Translation Target",
                value: _settings.translationLanguage,
                items: ['English', 'Spanish', 'French', 'German', 'Japanese', 'Korean', 'Chinese']
                    .map((l) => DropdownMenuItem(value: l, child: Text(l)))
                    .toList(),
                onChanged: (val) {
                  if (val != null) _settings.setTranslationLanguage(val);
                },
              ),
              Divider(color: theme.dividerColor, height: 20),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text("Default Lyrics Sync Offset", style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary)),
                        Text("Compensates Bluetooth or DAC audio latency across tracks", style: TextStyle(color: theme.textSecondary, fontSize: 12)),
                      ],
                    ),
                  ),
                  Text(
                    _settings.defaultLyricsOffsetMs == 0
                        ? "0 ms"
                        : "${_settings.defaultLyricsOffsetMs > 0 ? '+' : ''}${_settings.defaultLyricsOffsetMs} ms",
                    style: TextStyle(fontWeight: FontWeight.bold, color: theme.accent),
                  ),
                ],
              ),
              Slider(
                value: _settings.defaultLyricsOffsetMs.clamp(-2000, 2000).toDouble(),
                min: -2000.0,
                max: 2000.0,
                divisions: 80,
                activeColor: theme.accent,
                inactiveColor: theme.sliderInactiveTrack,
                onChanged: (val) {
                  final snapped = ((val / 50).round() * 50).clamp(-2000, 2000);
                  _settings.setDefaultLyricsOffsetMs(snapped);
                  widget.controller.setLyricsOffset(snapped);
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 28),
      ],
    );
  }

  // ==========================================
  // SECTION 7: LOCAL MUSIC
  // ==========================================
  Widget _buildLocalMusicSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionHeader("Local Music & Directories", Icons.folder_special_rounded),
        GlassContainer(
          useBackdropFilter: false,
          padding: const EdgeInsets.all(20),
          borderRadius: ArgonRadii.radiusLg,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 8,
                children: [
                  Text("Monitored Scan Folders", style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: theme.textPrimary)),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: theme.surfaceElevated,
                      foregroundColor: theme.textPrimary,
                      side: BorderSide(color: theme.borderLight),
                    ),
                    icon: const Icon(Icons.add_rounded, size: 16),
                    label: const Text("Add Directory"),
                    onPressed: () async {
                      final path = await FilePicker.getDirectoryPath();
                      if (path != null) {
                        _settings.addLibraryFolder(path);
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("Added: $path")));
                        }
                      }
                    },
                  ),
                ],
              ),
              const SizedBox(height: 12),
              ..._settings.libraryFolders.map((f) => Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: theme.textPrimary.withValues(alpha: 0.04),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: theme.borderSubtle),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.folder_rounded, color: theme.accent, size: 18),
                        const SizedBox(width: 10),
                        Expanded(child: Text(f, style: TextStyle(fontSize: 13, color: theme.textPrimary))),
                        IconButton(
                          icon: Icon(Icons.close_rounded, size: 16, color: theme.textMuted),
                          onPressed: () => _settings.removeLibraryFolder(f),
                        ),
                      ],
                    ),
                  )),
              Divider(color: theme.dividerColor, height: 24),
              _buildSwitchTile(
                title: Text("Filter Non-Music Audio", style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary)),
                subtitle: Text("Excludes audio under 30s, voice notes, recordings, and ringtones", style: TextStyle(color: theme.textSecondary, fontSize: 12)),
                value: _settings.filterNonMusicAudio,
                activeColor: theme.accent,
                onChanged: (val) => _settings.setFilterNonMusicAudio(val),
              ),
              Divider(color: theme.dividerColor, height: 24),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: theme.surfaceCard,
                  foregroundColor: theme.textPrimary,
                  minimumSize: const Size(double.infinity, 38),
                ),
                icon: const Icon(Icons.sync_rounded, size: 16),
                label: const Text("Rescan All Local Folders Now"),
                onPressed: () {
                  widget.controller.localProvider.scanLibrary();
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Rescanning local library folders...")));
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 28),
      ],
    );
  }

  // ==========================================
  // SECTION 8: STORAGE
  // ==========================================
  Widget _buildStorageSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionHeader("Storage & Caching", Icons.storage_rounded),
        const ArgonStorageBreakdownCard(),
        GlassContainer(
          useBackdropFilter: false,
          padding: const EdgeInsets.all(20),
          borderRadius: ArgonRadii.radiusLg,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text("Song Cache Size Limit", style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary)),
                  ),
                  Text("${_settings.songCacheLimitMb ~/ 1024} GB", style: TextStyle(fontWeight: FontWeight.bold, color: theme.accent)),
                ],
              ),
              Slider(
                value: _settings.songCacheLimitMb.toDouble(),
                min: 512.0,
                max: 20480.0,
                divisions: 39,
                activeColor: theme.accent,
                inactiveColor: theme.sliderInactiveTrack,
                onChanged: (val) => _settings.setSongCacheLimitMb(val.toInt()),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: theme.surfaceCard,
                        foregroundColor: theme.textPrimary,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                      icon: const Icon(Icons.cleaning_services_rounded, size: 16),
                      label: const Text("Clean Disk Cache", style: TextStyle(fontSize: 12)),
                      onPressed: () async {
                        int freedBytes = 0;
                        try {
                          final tempDir = await getTemporaryDirectory();
                          if (tempDir.existsSync()) {
                            final files = tempDir.listSync(recursive: true);
                            for (final f in files) {
                              if (f is File) {
                                try {
                                  final len = f.lengthSync();
                                  f.deleteSync();
                                  freedBytes += len;
                                } catch (_) {}
                              }
                            }
                          }
                        } catch (_) {}
                        PaintingBinding.instance.imageCache.clear();
                        PaintingBinding.instance.imageCache.clearLiveImages();
                        final freedMb = (freedBytes / (1024 * 1024)).toStringAsFixed(1);
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text("Disk cache purged! Freed $freedMb MB of temporary and cache files.")),
                        );
                      },
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: theme.surfaceCard,
                        foregroundColor: theme.textPrimary,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                      icon: const Icon(Icons.image_not_supported_rounded, size: 16),
                      label: const Text("Clear Image Cache", style: TextStyle(fontSize: 12)),
                      onPressed: () {
                        PaintingBinding.instance.imageCache.clear();
                        PaintingBinding.instance.imageCache.clearLiveImages();
                        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Image cache cleared. GPU textures released.")));
                      },
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 28),
      ],
    );
  }

  // ==========================================
  // SECTION 9: YOUR DATA
  // ==========================================
  Widget _buildYourDataSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionHeader("Your Data & Analytics", Icons.analytics_rounded),
        GlassContainer(
          useBackdropFilter: false,
          padding: const EdgeInsets.all(20),
          borderRadius: ArgonRadii.radiusLg,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildSectionHeader("AI Recommendations & Discovery", Icons.psychology_rounded),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: theme.surfaceElevated,
                  foregroundColor: theme.textPrimary,
                  side: BorderSide(color: theme.borderLight),
                  minimumSize: const Size(double.infinity, 38),
                ),
                icon: const Icon(Icons.tune_rounded, size: 16),
                label: const Text("Manage Taste Profile & Dislikes"),
                onPressed: () => showTasteProfileModal(context: context, controller: widget.controller),
              ),
              Divider(color: theme.dividerColor, height: 24),

              // Work out genres
              _buildSwitchTile(
                title: Text("Enrich Missing Genres (MusicBrainz)", style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary)),
                subtitle: Text("Queries open MusicBrainz database with artist name only (zero private telemetry sent)", style: TextStyle(color: theme.textSecondary, fontSize: 12)),
                value: _settings.workOutGenres,
                activeColor: theme.accent,
                onChanged: (val) => _settings.setWorkOutGenres(val),
              ),
              Divider(color: theme.dividerColor, height: 24),

              // Export & Import Data
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: theme.textPrimary,
                        side: BorderSide(color: theme.borderLight),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                      icon: const Icon(Icons.file_download_rounded, size: 16),
                      label: const Text("Export Backup JSON", style: TextStyle(fontSize: 12)),
                      onPressed: () async {
                        final data = await widget.controller.db.exportAllUserData(_settings.toJson());
                        final jsonStr = const JsonEncoder.withIndent('  ').convert(data);
                        await Clipboard.setData(ClipboardData(text: jsonStr));
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text("Unified backup JSON copied to clipboard!")),
                          );
                        }
                      },
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: theme.textPrimary,
                        side: BorderSide(color: theme.borderLight),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                      icon: const Icon(Icons.file_upload_rounded, size: 16),
                      label: const Text("Import Backup JSON", style: TextStyle(fontSize: 12)),
                      onPressed: () async {
                        final clip = await Clipboard.getData(Clipboard.kTextPlain);
                        if (clip?.text != null && clip!.text!.isNotEmpty) {
                          try {
                            final map = jsonDecode(clip.text!) as Map<String, dynamic>;
                            final ok = await widget.controller.db.importUserData(map);
                            if (map['settings'] is Map) {
                              _settings.fromJson(Map<String, dynamic>.from(map['settings']));
                            }
                            if (mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text(ok ? "Backup successfully restored!" : "Import failed")),
                              );
                            }
                          } catch (e) {
                            if (mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(content: Text("Clipboard does not contain valid backup JSON")),
                              );
                            }
                          }
                        }
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.redAccent,
                  side: const BorderSide(color: Colors.redAccent),
                  minimumSize: const Size(double.infinity, 38),
                ),
                icon: const Icon(Icons.restore_rounded, size: 16),
                label: const Text("Reset Settings to Factory Defaults"),
                onPressed: () {
                  showDialog(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      backgroundColor: theme.surfaceCard,
                      title: Text("Reset Settings?", style: TextStyle(color: theme.textPrimary)),
                      content: Text("All settings will return to factory defaults.", style: TextStyle(color: theme.textSecondary)),
                      actions: [
                        TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text("Cancel")),
                        TextButton(
                          onPressed: () {
                            _settings.resetToDefaults();
                            Navigator.of(ctx).pop();
                            ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Settings reset to defaults.")));
                          },
                          child: const Text("Reset", style: TextStyle(color: Colors.redAccent)),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 28),
      ],
    );
  }

  // ==========================================
  // SECTION 10: MISCELLANEOUS
  // ==========================================
  Widget _buildMiscellaneousSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionHeader("Miscellaneous & Legal", Icons.more_horiz_rounded),
        GlassContainer(
          useBackdropFilter: false,
          padding: const EdgeInsets.all(20),
          borderRadius: ArgonRadii.radiusLg,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildSwitchTile(
                title: Text("Playful Notifications (2–12 hrs)", style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary)),
                subtitle: Text("Randomized fun vibes reminders every 2 to 12 hours when idle", style: TextStyle(color: theme.textSecondary, fontSize: 12)),
                value: _settings.funNotificationsEnabled,
                activeColor: theme.accent,
                onChanged: (val) {
                  _settings.setFunNotificationsEnabled(val);
                  SystemIntegrationService.instance.syncFunNotificationsSchedule();
                  setState(() {});
                },
              ),
              Divider(color: theme.dividerColor, height: 20),
              _buildSwitchTile(
                title: Text("Auto-Detect Car Mode", style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary)),
                subtitle: Text("Offers Car Mode automatically when connected to Android Auto or a car stereo", style: TextStyle(color: theme.textSecondary, fontSize: 12)),
                value: _settings.carModeAutoDetect,
                activeColor: theme.accent,
                onChanged: (val) => _settings.setCarModeAutoDetect(val),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.school_outlined, size: 17),
                  label: const Text("Interactive Feature Tutorial"),
                  onPressed: () => OnboardingModal.showTutorial(context, widget.controller),
                ),
              ),
              const SizedBox(height: 12),

              // Dedicated Updates Shortcut
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: theme.textPrimary.withValues(alpha: 0.03),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: theme.borderSubtle),
                ),
                child: Row(
                  children: [
                    Icon(Icons.system_update_rounded, color: theme.accent, size: 22),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text("App Updates & Engine", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: theme.textPrimary)),
                          const SizedBox(height: 2),
                          Text("Direct in-app releases, background checks, engine updates", style: TextStyle(fontSize: 11, color: theme.textSecondary)),
                        ],
                      ),
                    ),
                    ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: theme.surfaceElevated,
                        foregroundColor: theme.textPrimary,
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                      ),
                      onPressed: () => setState(() => _activeCategory = 'updates'),
                      child: const Text("Open Updates", style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),

              // Diagnostics & Debug Copy
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: theme.surfaceElevated,
                  foregroundColor: theme.textPrimary,
                  minimumSize: const Size(double.infinity, 38),
                ),
                icon: const Icon(Icons.copy_rounded, size: 16),
                label: const Text("Copy Debug Diagnostics Info"),
                onPressed: () {
                  final engine = widget.controller.youtubeProvider.getEngineStatus();
                  final debugInfo = "ArgonMusic v${UpdateService.currentAppVersion} Release\n"
                      "OS: ${Platform.operatingSystem} ${Platform.operatingSystemVersion}\n"
                      "Engine Status: ${engine.status}\n"
                      "Bit-Perfect: ${_settings.bitPerfectEnabled}\n"
                      "Liquid Glass: ${_settings.liquidGlass}\n"
                      "Audio Output: ${widget.controller.signalPath?.outputDevice ?? 'WASAPI Default'}\n"
                      "Memory ImageCache: ${PaintingBinding.instance.imageCache.currentSizeBytes ~/ (1024 * 1024)} MB";
                  Clipboard.setData(ClipboardData(text: debugInfo));
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Diagnostics info copied (no tokens or secrets included).")));
                },
              ),
              const SizedBox(height: 18),

              // Official ArgonMusic Website
              Container(
                key: const Key('official_website_card'),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: theme.surfaceCard,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: theme.accent.withValues(alpha: 0.3)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: theme.accent.withValues(alpha: 0.15),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(Icons.language_rounded, color: theme.accent, size: 20),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                "Official ArgonMusic Website",
                                style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: theme.textPrimary),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                "https://argonmusic.vercel.app",
                                style: TextStyle(fontSize: 11.5, color: theme.accent, fontWeight: FontWeight.w600),
                              ),
                            ],
                          ),
                        ),
                        ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: theme.accent,
                            foregroundColor: theme.playButtonForeground,
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                            minimumSize: const Size(60, 34),
                          ),
                          icon: const Icon(Icons.open_in_new_rounded, size: 14),
                          label: const Text("Visit", style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                          onPressed: () {
                            const url = "https://argonmusic.vercel.app";
                            if (Platform.isWindows) {
                              Process.run('explorer.exe', [url]);
                            }
                            Clipboard.setData(const ClipboardData(text: url));
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text("Opened https://argonmusic.vercel.app (link copied to clipboard)")),
                            );
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      "Explore releases, updates, documentation, and changelogs for ArgonMusic v${UpdateService.currentAppVersion}.",
                      style: TextStyle(fontSize: 11, color: theme.textSecondary, height: 1.3),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),

              // Legal Notice
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: theme.textPrimary.withValues(alpha: 0.02),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: theme.borderSubtle),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            "Legal & Fair Use Notice",
                            style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: theme.textSecondary),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        TextButton(
                          style: TextButton.styleFrom(padding: EdgeInsets.zero, minimumSize: const Size(50, 24)),
                          onPressed: () => LegalScreen.show(context),
                          child: Text("View Full Notices", style: TextStyle(color: theme.accent, fontSize: 11)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      "ArgonMusic is an independent, unofficial client and is not affiliated with, endorsed by, or sponsored by any third-party streaming service or brand. Users must respect third-party terms of service and copyrights.",
                      style: TextStyle(fontSize: 11, color: theme.textMuted, height: 1.4),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),

              // Open Source Licences & Credits
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: theme.textPrimary.withValues(alpha: 0.02),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: theme.borderSubtle),
                ),
                child: Row(
                  children: [
                    Icon(Icons.source_rounded, size: 20, color: theme.accent),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text("Open Source Licences & Credits", style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: theme.textPrimary)),
                          const SizedBox(height: 2),
                          Text("Dart, Rust (Symphonia, CPAL, Rubato), and Android libraries", style: TextStyle(fontSize: 11, color: theme.textMuted)),
                        ],
                      ),
                    ),
                    ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: theme.accent,
                        foregroundColor: theme.playButtonForeground,
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                        minimumSize: const Size(60, 32),
                      ),
                      onPressed: () => LicensesScreen.show(context),
                      child: const Text("View Licences", style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ==========================================
  // SECTION: UPDATES & ABOUT
  // ==========================================
  Widget _buildUpdatesSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionHeader("Updates & Releases", Icons.system_update_rounded),
        GlassContainer(
          useBackdropFilter: false,
          padding: const EdgeInsets.all(20),
          borderRadius: ArgonRadii.radiusLg,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: theme.accent.withValues(alpha: 0.15),
                      shape: BoxShape.circle,
                      border: Border.all(color: theme.accent.withValues(alpha: 0.4)),
                    ),
                    child: Icon(Icons.verified_rounded, color: theme.accent, size: 26),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text("Argon Music", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: theme.textPrimary)),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: theme.accent.withValues(alpha: 0.15),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: theme.accent.withValues(alpha: 0.4)),
                              ),
                              child: Text("v${UpdateService.currentAppVersion}", style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: theme.accent)),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          "Production Release • Precision Rust Audio Engine",
                          style: TextStyle(fontSize: 12, color: theme.textSecondary),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              Divider(color: theme.dividerColor, height: 26),

              _buildSwitchTile(
                title: Text("Check for Updates Automatically", style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary)),
                subtitle: Text("Automatically check for signed releases in the background (every 12 hours).", style: TextStyle(color: theme.textSecondary, fontSize: 11)),
                value: _settings.checkUpdatesAutomatically,
                activeColor: theme.accent,
                onChanged: (val) => _settings.setCheckUpdatesAutomatically(val),
              ),
              Divider(color: theme.dividerColor, height: 26),

              // Check for Updates Button
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: theme.surfaceElevated,
                  foregroundColor: theme.textPrimary,
                  minimumSize: const Size(double.infinity, 44),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                icon: Icon(Icons.refresh_rounded, size: 18, color: theme.accent),
                label: const Text("Check for Updates Now", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                onPressed: () async {
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Checking for Argon Music updates...")));
                  final info = await UpdateService.checkForUpdates(isManual: true);
                  if (!mounted) return;
                  if (info.hasUpdate) {
                    UpdateService.showUpdatePromptDialog(context, info);
                  } else if (info.error != null) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text("Update check note: ${info.error}")),
                    );
                  } else {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text("You are running the latest version of Argon Music (v${info.currentVersion}).")),
                    );
                  }
                },
              ),
              const SizedBox(height: 12),

              // Engine update button
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(double.infinity, 40),
                  side: BorderSide(color: theme.borderSubtle),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                icon: Icon(Icons.sync_rounded, size: 16, color: theme.accent),
                label: Text("Update Playback Engine", style: TextStyle(fontSize: 12, color: theme.textPrimary)),
                onPressed: () async {
                  setState(() => _isUpdatingEngine = true);
                  final res = await widget.controller.youtubeProvider.updateEngine();
                  if (mounted) {
                    setState(() => _isUpdatingEngine = false);
                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(res)));
                  }
                },
              ),
              const SizedBox(height: 12),

              // Direct in-app update notice
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: theme.textPrimary.withValues(alpha: 0.04),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: theme.borderSubtle),
                ),
                child: Row(
                  children: [
                    Icon(Icons.download_done_rounded, color: theme.accent, size: 20),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        Platform.isAndroid
                            ? "Cryptographically Verified Updates: Releases are verified with Ed25519 signatures and opened over HTTPS in your system browser so no risky APK-installer permissions are needed."
                            : "In-App Direct Installation: Updates download directly inside the app with cryptographic Ed25519 verification and prompt native installation without redirecting to a browser.",
                        style: TextStyle(fontSize: 11, color: theme.textSecondary, height: 1.35),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              _buildSupportCardInner(),
            ],
          ),
        ),
      ],
    );
  }

  // ==========================================
  // SECTION 13: ARGON AUDIO LAB (ONLY FOR PROFESSIONALS)
  // ==========================================
  Widget _buildAudioLabSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionHeader("Argon Audio Lab", Icons.science_rounded),
        GlassContainer(
          useBackdropFilter: false,
          padding: const EdgeInsets.all(20),
          borderRadius: ArgonRadii.radiusLg,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: theme.accent.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: theme.accent.withValues(alpha: 0.45)),
                ),
                child: Text(
                  "ONLY FOR PROFESSIONALS",
                  style: TextStyle(color: theme.accent, fontWeight: FontWeight.w900, fontSize: 10.5, letterSpacing: 1.0),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                "Precision Mastering & DSP Workbench",
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: theme.textPrimary),
              ),
              const SizedBox(height: 6),
              Text(
                "Customize a reorderable signal chain, inspect live spectrum & buffer loudness, tune Bauer headphone crossfeed, load WAV convolution impulse responses, run blind ABX comparisons, and import or export JSON DSP presets.",
                style: TextStyle(fontSize: 12.5, color: theme.textSecondary, height: 1.45),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  icon: const Icon(Icons.tune_rounded, size: 18),
                  label: const Text("Launch Argon Audio Lab"),
                  onPressed: () => ArgonAudioLabSheet.show(context),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 28),
      ],
    );
  }

  // ==========================================
  // SECTION 13b: BUILT-IN ADDONS
  // ==========================================
  Widget _buildAddonTile({
    required IconData icon,
    required String name,
    required String description,
    required String tag,
    required bool enabled,
    required ValueChanged<bool> onChanged,
    String? configureCategoryId,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: enabled
                  ? theme.accent.withValues(alpha: 0.14)
                  : theme.surfaceElevated,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: enabled
                    ? theme.accent.withValues(alpha: 0.4)
                    : theme.borderSubtle,
              ),
            ),
            child: Icon(
              icon,
              size: 20,
              color: enabled ? theme.accent : theme.textMuted,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 2,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      name,
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 13.5,
                        color: theme.textPrimary,
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: enabled
                            ? theme.accent.withValues(alpha: 0.14)
                            : theme.surfaceElevated,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        tag,
                        style: TextStyle(
                          fontSize: 9.5,
                          fontWeight: FontWeight.w700,
                          color: enabled ? theme.accent : theme.textMuted,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  description,
                  style: TextStyle(color: theme.textSecondary, fontSize: 11.5),
                ),
              ],
            ),
          ),
          if (configureCategoryId != null) ...[
            const SizedBox(width: 6),
            IconButton(
              icon: Icon(Icons.tune_rounded, size: 18, color: theme.textSecondary),
              tooltip: 'Configure $name',
              onPressed: () => setState(() => _activeCategory = configureCategoryId),
            ),
          ],
          ArgonPillSwitch(
            value: enabled,
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }

  Future<void> _showEditLosslessModuleDialog(LosslessModuleSource mod) async {
    await EditLosslessModuleDialog.show(
      context,
      module: mod,
      onSaved: () {
        if (mounted) setState(() {});
        unawaited(widget.controller.reloadCurrentTrackForQualityChange());
      },
    );
  }

  Future<void> _showAddCustomAddonDialog({String initialMode = 'lossless_json'}) async {
    await AddCustomAddonDialog.show(
      context,
      initialMode: initialMode,
      onSaved: () {
        if (mounted) setState(() {});
        unawaited(widget.controller.reloadCurrentTrackForQualityChange());
      },
    );
  }

  Widget _buildAddonsSection() {
    return ListenableBuilder(
      listenable: Listenable.merge([
        AddonsRegistryService.instance,
        LosslessModuleService.instance,
      ]),
      builder: (context, _) {
        final catalogAddons = AddonsRegistryService.instance.addons;
        final losslessModules = LosslessModuleService.instance.modules;
        final activeCatalogCount = catalogAddons.where((a) => a.enabled).length;
        final activeLosslessCount = losslessModules.where((m) => m.enabled && !m.isBuiltIn).length;
        final activeCount = [
          _settings.losslessModulesEnabled,
          _settings.animatedCoverArt,
          _settings.syncedLyrics,
          _settings.addonShazamEnabled,
          _settings.discordRichPresence && (Platform.isWindows || Platform.isAndroid),
          _settings.addonListenTogetherEnabled,
          _settings.lastFmEnabled,
          _settings.addonGeminiAiEnabled,
          _settings.eightDAudio,
        ].where((e) => e).length + activeCatalogCount + activeLosslessCount;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildSectionHeader("Built-in & Catalog Addons", Icons.extension_rounded),
            GlassContainer(
              useBackdropFilter: false,
              borderRadius: ArgonRadii.radiusLg,
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          "Enable built-in Argon plugins or add your own Lossless JSON / OpenSubsonic server addon.",
                          style: TextStyle(color: theme.textSecondary, fontSize: 12.5),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          color: theme.accent.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: theme.accent.withValues(alpha: 0.35)),
                        ),
                        child: Text(
                          "$activeCount Active",
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: theme.accent,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      FilledButton.icon(
                        key: const Key('add_custom_addon_btn'),
                        onPressed: () => _showAddCustomAddonDialog(initialMode: 'lossless_json'),
                        icon: const Icon(Icons.add_rounded, size: 17),
                        label: const Text("Add Custom Addon", style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                        style: FilledButton.styleFrom(
                          backgroundColor: theme.accent,
                          foregroundColor: theme.playButtonForeground,
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                        ),
                      ),
                      OutlinedButton.icon(
                        onPressed: () => setState(() => _activeCategory = 'audio'),
                        icon: Icon(Icons.dns_rounded, size: 16, color: theme.accent),
                        label: Text("Lossless & Audio Config", style: TextStyle(fontSize: 12.5, color: theme.textPrimary)),
                      ),
                    ],
                  ),
                  Divider(color: theme.dividerColor, height: 24),
                  Text(
                    "Lossless & Personal Server Addons",
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: theme.accent, letterSpacing: 0.5),
                  ),
                  const SizedBox(height: 6),
                  for (int i = 0; i < losslessModules.length; i++) ...[
                    if (i > 0) Divider(color: theme.dividerColor, height: 12),
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        children: [
                          Container(
                            width: 36,
                            height: 36,
                            decoration: BoxDecoration(
                              color: losslessModules[i].enabled
                                  ? theme.accent.withValues(alpha: 0.14)
                                  : theme.surfaceElevated,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: losslessModules[i].enabled
                                    ? theme.accent.withValues(alpha: 0.4)
                                    : theme.borderSubtle,
                              ),
                            ),
                            child: Icon(
                              losslessModules[i].isSubsonic
                                  ? Icons.dns_rounded
                                  : Icons.high_quality_rounded,
                              size: 18,
                              color: losslessModules[i].enabled ? theme.accent : theme.textMuted,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Wrap(
                                  spacing: 6,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Text(
                                      losslessModules[i].name,
                                      style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: theme.textPrimary),
                                    ),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: theme.surfaceElevated,
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text(
                                        losslessModules[i].isSubsonic
                                            ? 'SUBSONIC FLAC'
                                            : (losslessModules[i].isBuiltIn ? 'BUILT-IN' : 'CUSTOM ADDON'),
                                        style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w700, color: theme.textMuted),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  losslessModules[i].lastStatusMessage != null
                                      ? '${losslessModules[i].baseUrl} • ${losslessModules[i].lastStatusMessage}'
                                      : (losslessModules[i].description ?? losslessModules[i].baseUrl),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(color: theme.textSecondary, fontSize: 11),
                                ),
                              ],
                            ),
                          ),
                          if (!losslessModules[i].isOpenArchive)
                            IconButton(
                              tooltip: "Configure URL / API Key",
                              icon: Icon(Icons.key_rounded, size: 17, color: theme.textSecondary),
                              onPressed: () => _showEditLosslessModuleDialog(losslessModules[i]),
                            ),
                          IconButton(
                            tooltip: "Test connection",
                            icon: Icon(Icons.network_check_rounded, size: 17, color: theme.accent),
                            onPressed: () => LosslessModuleService.instance.checkModuleHealth(losslessModules[i].id),
                          ),
                          if (!losslessModules[i].isBuiltIn)
                            IconButton(
                              tooltip: "Remove custom addon",
                              icon: const Icon(Icons.delete_outline_rounded, size: 18, color: Colors.redAccent),
                              onPressed: () {
                                LosslessModuleService.instance.removeModule(losslessModules[i].id);
                                _settings.persistExternalAddons();
                              },
                            ),
                          ArgonPillSwitch(
                            value: losslessModules[i].enabled,
                            onChanged: (val) {
                              LosslessModuleService.instance.setModuleEnabled(losslessModules[i].id, val);
                              _settings.persistExternalAddons();
                            },
                          ),
                        ],
                      ),
                    ),
                  ],
                  Divider(color: theme.dividerColor, height: 24),
                  Text(
                    "Music Services & Catalog Addons",
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: theme.accent, letterSpacing: 0.5),
                  ),
                  const SizedBox(height: 6),
                  for (int i = 0; i < catalogAddons.length; i++) ...[
                    if (i > 0) Divider(color: theme.dividerColor, height: 14),
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        children: [
                          Container(
                            width: 38,
                            height: 38,
                            decoration: BoxDecoration(
                              color: catalogAddons[i].enabled
                                  ? theme.accent.withValues(alpha: 0.14)
                                  : theme.surfaceElevated,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: catalogAddons[i].enabled
                                    ? theme.accent.withValues(alpha: 0.4)
                                    : theme.borderSubtle,
                              ),
                            ),
                            child: Icon(
                              Icons.library_music_rounded,
                              size: 19,
                              color: catalogAddons[i].enabled ? theme.accent : theme.textMuted,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Wrap(
                                  spacing: 6,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Text(
                                      catalogAddons[i].name,
                                      style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5, color: theme.textPrimary),
                                    ),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: theme.surfaceElevated,
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text(
                                        catalogAddons[i].category.toUpperCase(),
                                        style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w700, color: theme.textMuted),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  catalogAddons[i].description,
                                  style: TextStyle(color: theme.textSecondary, fontSize: 11.5),
                                ),
                              ],
                            ),
                          ),
                          if (!catalogAddons[i].isBuiltIn)
                            IconButton(
                              icon: const Icon(Icons.delete_outline_rounded, size: 18, color: Colors.redAccent),
                              tooltip: "Remove custom addon",
                              onPressed: () {
                                AddonsRegistryService.instance.removeCustomAddon(catalogAddons[i].id);
                                _settings.persistExternalAddons();
                              },
                            ),
                          ArgonPillSwitch(
                            value: catalogAddons[i].enabled,
                            onChanged: (val) {
                              AddonsRegistryService.instance.setAddonEnabled(catalogAddons[i].id, val);
                              _settings.persistExternalAddons();
                            },
                          ),
                        ],
                      ),
                    ),
                  ],
                  Divider(color: theme.dividerColor, height: 24),
                  Text(
                    "Core Built-in Plugins",
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: theme.accent, letterSpacing: 0.5),
                  ),
                  const SizedBox(height: 6),
                  _buildAddonTile(
                    icon: Icons.album_rounded,
                    name: "Lossless FLAC & Subsonic Addons",
                    description: "Hi-Res & CD-Quality FLAC streaming via custom JSON/manifest addons, OpenSubsonic servers, local FLAC libraries, and Internet Archive.",
                    tag: "LOSSLESS • ADDON",
                    enabled: _settings.losslessModulesEnabled,
                    onChanged: (val) => _settings.setLosslessModulesEnabled(val),
                    configureCategoryId: 'audio',
                  ),
              Divider(color: theme.dividerColor, height: 18),
              _buildAddonTile(
                icon: Icons.movie_filter_rounded,
                name: "Live Motion Cover Art",
                description: "Looping 9:16 & square animated cover videos in Fullscreen Now Playing.",
                tag: "VISUAL • BUILT-IN",
                enabled: _settings.animatedCoverArt,
                onChanged: (val) => _settings.setAnimatedCoverArt(val),
                configureCategoryId: 'appearance',
              ),
              Divider(color: theme.dividerColor, height: 18),
              _buildAddonTile(
                icon: Icons.lyrics_rounded,
                name: "Live Synced Lyrics & Karaoke",
                description: "Multi-provider word-by-word karaoke timing, blur focus, and translation.",
                tag: "LYRICS • BUILT-IN",
                enabled: _settings.syncedLyrics,
                onChanged: (val) => _settings.setSyncedLyrics(val),
                configureCategoryId: 'lyrics',
              ),
              Divider(color: theme.dividerColor, height: 18),
              _buildAddonTile(
                icon: Icons.graphic_eq_rounded,
                name: "Audio Fingerprinting & Song ID",
                description: "Identify songs playing around you via spectral constellation matching.",
                tag: "RECOGNITION • BUILT-IN",
                enabled: _settings.addonShazamEnabled,
                onChanged: (val) => _settings.setAddonShazamEnabled(val),
              ),
              if (Platform.isWindows && !_settings.tvModeEnabled) ...[
                Divider(color: theme.dividerColor, height: 18),
                _buildAddonTile(
                  icon: Icons.sports_esports_rounded,
                  name: "Discord Rich Presence",
                  description: "Broadcast 'Listening to ArgonMusic', album art, timestamps & Website button to Discord Desktop.",
                  tag: "SOCIAL • WINDOWS",
                  enabled: _settings.discordRichPresence,
                  onChanged: (val) => _settings.setDiscordRichPresence(val),
                  configureCategoryId: 'integrations',
                ),
              ],
              Divider(color: theme.dividerColor, height: 18),
              _buildAddonTile(
                icon: Icons.group_rounded,
                name: "Listen Together (P2P Sync)",
                description: "Host or join synchronized group listening rooms with live reactions.",
                tag: "SOCIAL • BUILT-IN",
                enabled: _settings.addonListenTogetherEnabled,
                onChanged: (val) => _settings.setAddonListenTogetherEnabled(val),
                configureCategoryId: 'integrations',
              ),
              Divider(color: theme.dividerColor, height: 18),
              _buildAddonTile(
                icon: Icons.radio_rounded,
                name: "Last.fm Scrobbler",
                description: "Automatically scrobble played tracks to your Last.fm listening profile.",
                tag: "SCROBBLE • BUILT-IN",
                enabled: _settings.lastFmEnabled,
                onChanged: (val) => _settings.setLastFmEnabled(val),
                configureCategoryId: 'integrations',
              ),
              Divider(color: theme.dividerColor, height: 18),
              _buildAddonTile(
                icon: Icons.psychology_rounded,
                name: "Gemini AI Music Intelligence",
                description: "AI DJ commentary, smart prompt mixes, and deep track insights.",
                tag: "AI • BUILT-IN",
                enabled: _settings.addonGeminiAiEnabled,
                onChanged: (val) => _settings.setAddonGeminiAiEnabled(val),
                configureCategoryId: 'gemini_ai',
              ),
              Divider(color: theme.dividerColor, height: 18),
              _buildAddonTile(
                icon: Icons.surround_sound_rounded,
                name: "8D Audio 360° Head Orbit",
                description: "Real-time Rust DSP binaural orbit rotation around the listener.",
                tag: "DSP • BUILT-IN",
                enabled: _settings.eightDAudio,
                onChanged: (val) {
                  _settings.setEightDAudio(val);
                  widget.controller.updateEightDAudio(
                    val,
                    speedHz: _settings.eightDAudioSpeedHz,
                  );
                },
                configureCategoryId: 'playback',
              ),
            ],
          ),
        ),
        const SizedBox(height: 28),
      ],
    );
      },
    );
  }

  // ==========================================
  // SECTION 14: SUPPORT (AT BOTTOM OF SETTINGS)
  // ==========================================
  Widget _buildSupportSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionHeader("Support ArgonMusic", Icons.favorite_outline_rounded),
        GlassContainer(
          useBackdropFilter: false,
          padding: const EdgeInsets.all(20),
          borderRadius: ArgonRadii.radiusLg,
          child: _buildSupportCardInner(),
        ),
        const SizedBox(height: 32),
      ],
    );
  }

  void _openReleasesUrl(String url) {
    final uri = Uri.tryParse(url.trim());
    if (uri == null || uri.scheme.toLowerCase() != 'https' || uri.host.isEmpty) {
      return;
    }
    final safeUrl = uri.toString();
    if (Platform.isWindows) {
      Process.run('explorer.exe', [safeUrl]);
    } else if (Platform.isAndroid) {
      const MethodChannel('com.argonmusic.app/updater')
          .invokeMethod('openBrowser', {'url': safeUrl});
    }
    Clipboard.setData(ClipboardData(text: safeUrl));
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text("Opened $safeUrl (copied to clipboard)")),
      );
    }
  }

  void _showUpiQrDialog() {
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.transparent,
        child: GlassContainer(
          borderRadius: BorderRadius.circular(20),
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text("Support ArgonMusic via UPI", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: theme.textPrimary)),
              const SizedBox(height: 12),
              ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: Image.asset(
                  'assets/images/donate_upi.jpeg',
                  width: 260,
                  fit: BoxFit.contain,
                ),
              ),
              const SizedBox(height: 10),
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text("Close"),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSupportCardInner() {
    const releasesUrl = 'https://github.com/Divyaansh22312/ArgonMusic-releases/releases';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          "Support Independent Development",
          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15, color: theme.textPrimary),
        ),
        const SizedBox(height: 4),
        Text(
          "ArgonMusic is free, private, and ad-free. Grab official builds on GitHub Releases or scan the UPI QR code to support future releases.",
          style: TextStyle(fontSize: 12, color: theme.textSecondary, height: 1.4),
        ),
        const SizedBox(height: 14),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            GestureDetector(
              onTap: _showUpiQrDialog,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Image.asset(
                  'assets/images/donate_upi.jpeg',
                  width: 96,
                  height: 96,
                  fit: BoxFit.cover,
                ),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  FilledButton.icon(
                    icon: const Icon(Icons.open_in_new_rounded, size: 16),
                    label: const Text("GitHub Releases"),
                    onPressed: () => _openReleasesUrl(releasesUrl),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.qr_code_scanner_rounded, size: 16),
                    label: const Text("View Full UPI QR"),
                    onPressed: _showUpiQrDialog,
                  ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }

  // ==========================================
  // SECTION 11: AI MUSIC INTELLIGENCE
  // ==========================================
  Widget _buildGeminiAiSection() {
    final isConfigured = GeminiService.instance.isConfigured;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionHeader("AI Music Intelligence", Icons.auto_awesome_rounded),
        GlassContainer(
          useBackdropFilter: false,
          padding: const EdgeInsets.all(20),
          borderRadius: ArgonRadii.radiusLg,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header Status Row
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          "Argon Music Intelligence",
                          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: theme.textPrimary),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          isConfigured
                              ? "Active & Connected"
                              : "API Key required for real-time live generation",
                          style: TextStyle(
                            fontSize: 12,
                            color: isConfigured ? ArgonColors.mintGreen : Colors.amber,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: isConfigured
                          ? ArgonColors.mintGreen.withValues(alpha: 0.15)
                          : Colors.amber.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: isConfigured ? ArgonColors.mintGreen : Colors.amber,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          isConfigured ? Icons.check_circle_rounded : Icons.info_outline_rounded,
                          size: 14,
                          color: isConfigured ? ArgonColors.mintGreen : Colors.amber,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          isConfigured ? "ONLINE" : "CONFIG REQUIRED",
                          style: TextStyle(
                            color: isConfigured ? ArgonColors.mintGreen : Colors.amber,
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),

              // API Key Input Field
              Text(
                "AI Engine API Key",
                style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13, color: theme.textPrimary),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _geminiKeyController,
                      obscureText: _obscureGeminiKey,
                      style: TextStyle(color: theme.textPrimary, fontSize: 13),
                      decoration: InputDecoration(
                        hintText: "Paste your API key (AIzaSy...)",
                        hintStyle: TextStyle(color: theme.textSecondary, fontSize: 12),
                        prefixIcon: Icon(Icons.vpn_key_rounded, size: 18, color: theme.accent),
                        suffixIcon: IconButton(
                          icon: Icon(
                            _obscureGeminiKey ? Icons.visibility_off_rounded : Icons.visibility_rounded,
                            size: 18,
                            color: theme.textSecondary,
                          ),
                          onPressed: () => setState(() => _obscureGeminiKey = !_obscureGeminiKey),
                        ),
                        filled: true,
                        fillColor: theme.surfaceElevated,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: BorderSide(color: theme.borderSubtle),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: BorderSide(color: theme.borderSubtle),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: BorderSide(color: theme.accent),
                        ),
                      ),
                      onChanged: (val) {
                        _settings.setGeminiApiKey(val);
                        setState(() {});
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: theme.accent,
                      foregroundColor: Colors.black,
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    onPressed: _isTestingGemini
                        ? null
                        : () async {
                            setState(() {
                              _isTestingGemini = true;
                              _geminiTestResult = null;
                            });
                            try {
                              final ok = await GeminiService.instance.testConnection();
                              if (mounted) {
                                setState(() {
                                  _geminiTestSuccess = ok;
                                  _geminiTestResult = ok
                                      ? "Connection successful! AI Engine is ready."
                                      : "Failed to connect.";
                                });
                              }
                            } catch (e) {
                              if (mounted) {
                                setState(() {
                                  _geminiTestSuccess = false;
                                  _geminiTestResult = "Test failed: $e";
                                });
                              }
                            } finally {
                              if (mounted) {
                                setState(() => _isTestingGemini = false);
                              }
                            }
                          },
                    child: _isTestingGemini
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black),
                          )
                        : const Text("Test Key", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                  ),
                ],
              ),

              if (_geminiTestResult != null) ...[
                const SizedBox(height: 8),
                Text(
                  _geminiTestResult!,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: _geminiTestSuccess ? ArgonColors.mintGreen : Colors.redAccent,
                  ),
                ),
              ],

              const SizedBox(height: 16),
              Divider(color: theme.dividerColor, height: 16),

              _buildSwitchTile(
                title: Text("Dynamic AI DJ Banter", style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary)),
                subtitle: Text("Live contextual host commentary, artist trivia, and song transitions in AI DJ sessions",
                    style: TextStyle(color: theme.textSecondary, fontSize: 12)),
                value: _settings.geminiAiDjEnabled,
                activeColor: theme.accent,
                onChanged: (val) => _settings.setGeminiAiDjEnabled(val),
              ),
              Divider(color: theme.dividerColor, height: 16),
              _buildSwitchTile(
                title: Text("Deep Track & Lyric Insights", style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary)),
                subtitle: Text("Multimodal musical analysis, lyric breakdown, and acoustic spectrum radar in track menu & player",
                    style: TextStyle(color: theme.textSecondary, fontSize: 12)),
                value: _settings.geminiInsightsEnabled,
                activeColor: theme.accent,
                onChanged: (val) => _settings.setGeminiInsightsEnabled(val),
              ),
              Divider(color: theme.dividerColor, height: 16),
              _buildSwitchTile(
                title: Text("Natural Language Prompt Mix", style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary)),
                subtitle: Text("Converts creative and evocative descriptions into curated playlist recommendations",
                    style: TextStyle(color: theme.textSecondary, fontSize: 12)),
                value: _settings.geminiPromptMixEnabled,
                activeColor: theme.accent,
                onChanged: (val) => _settings.setGeminiPromptMixEnabled(val),
              ),

              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: theme.surfaceElevated,
                  borderRadius: ArgonRadii.radiusSm,
                  border: Border.all(color: theme.borderSubtle),
                ),
                child: Row(
                  children: [
                    Icon(Icons.info_outline_rounded, color: theme.accent, size: 16),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        "ArgonMusic communicates securely with high-performance neural music intelligence models using your personal API key. Keys can be created at aistudio.google.com.",
                        style: TextStyle(color: theme.textSecondary, fontSize: 11, height: 1.4),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 28),
      ],
    );
  }

  Widget _buildDropdownRow<T>({
    required String title,
    Widget? badge,
    required T value,
    required List<DropdownMenuItem<T>> items,
    required ValueChanged<T?> onChanged,
  }) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 700) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (badge != null) ...[
                    const SizedBox(width: 8),
                    badge,
                  ],
                ],
              ),
              const SizedBox(height: 4),
              DropdownButton<T>(
                isExpanded: true,
                value: value,
                dropdownColor: theme.surfaceCard,
                style: TextStyle(color: theme.accent, fontWeight: FontWeight.bold),
                underline: const SizedBox(),
                items: items,
                onChanged: onChanged,
              ),
            ],
          );
        }
        return Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Text(
                title,
                style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (badge != null) ...[
              const SizedBox(width: 8),
              badge,
            ],
            const SizedBox(width: 12),
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: constraints.maxWidth * 0.45),
              child: DropdownButton<T>(
                isExpanded: true,
                value: value,
                dropdownColor: theme.surfaceCard,
                style: TextStyle(color: theme.accent, fontWeight: FontWeight.bold),
                underline: const SizedBox(),
                items: items,
                onChanged: onChanged,
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildSectionHeader(String title, IconData icon) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          Icon(icon, size: 20, color: theme.accent),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              title,
              style: ArgonTypography.sectionTitle.copyWith(fontSize: 18, color: theme.textPrimary),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCustomAccentPicker(ArgonThemeData theme) {
    const swatches = [
      Color(0xFF00E5FF), // Cyan
      Color(0xFF10B981), // Emerald
      Color(0xFFF59E0B), // Amber
      Color(0xFFF43F5E), // Rose
      Color(0xFF8B5CF6), // Purple
      Color(0xFF3B82F6), // Blue
      Color(0xFF00E676), // Mint
      Color(0xFFC9A24B), // Gold
      Color(0xFFE11D48), // Crimson
    ];

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text("Accent Swatch Palette", style: TextStyle(fontSize: 12, color: theme.textSecondary, fontWeight: FontWeight.w600)),
              const Spacer(),
              if (_settings.customAccentColor != null)
                Text(
                  "#${_settings.customAccentColor!.toRadixString(16).padLeft(8, '0').substring(2).toUpperCase()}",
                  style: TextStyle(fontSize: 11, color: theme.accent, fontWeight: FontWeight.bold),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: swatches.map((color) {
              final isCurrent = _settings.customAccentColor == color.toARGB32();
              return GestureDetector(
                onTap: () => _settings.setCustomAccentColor(color.toARGB32()),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: color,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: isCurrent ? theme.textPrimary : Colors.transparent,
                      width: 2.5,
                    ),
                    boxShadow: [
                      if (isCurrent)
                        BoxShadow(
                          color: color.withValues(alpha: 0.5),
                          blurRadius: 8,
                          spreadRadius: 1,
                        ),
                    ],
                  ),
                  child: isCurrent ? Icon(Icons.check_rounded, size: 16, color: color.computeLuminance() > 0.5 ? Colors.black : Colors.white) : null,
                ),
              );
            }).toList(),
          ),
        ],
      ),
    );
  }

  Widget _buildEngineStatusWidget() {
    final status = _cachedEngineStatus;
    if (status == null) {
      return Container(
        margin: const EdgeInsets.only(top: 10),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: theme.textPrimary.withValues(alpha: 0.03),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: theme.borderSubtle),
        ),
        child: Row(
          children: [
            SizedBox(
              width: 10,
              height: 10,
              child: CircularProgressIndicator(strokeWidth: 1.5, color: theme.accent),
            ),
            const SizedBox(width: 8),
            Text(
              "Engine Status: Checking...",
              style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12, color: theme.textSecondary),
            ),
          ],
        ),
      );
    }
    final isOk = status.status == 'OK';
    final isDegraded = status.status == 'Degraded';
    final statusColor = isOk ? ArgonColors.success : (isDegraded ? Colors.amber : ArgonColors.error);

    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.textPrimary.withValues(alpha: 0.03),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: theme.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(shape: BoxShape.circle, color: statusColor),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  "Engine Status: ${status.status}",
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: statusColor),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            status.details,
            style: TextStyle(fontSize: 11, color: theme.textSecondary),
          ),
          const SizedBox(height: 10),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: theme.surfaceCard,
              foregroundColor: theme.textPrimary,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              minimumSize: const Size(double.infinity, 32),
            ),
            onPressed: _isUpdatingEngine
                ? null
                : () async {
                    setState(() => _isUpdatingEngine = true);
                    final res = await widget.controller.youtubeProvider.updateEngine();
                    _refreshEngineStatus();
                    if (mounted) {
                      setState(() => _isUpdatingEngine = false);
                      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(res)));
                    }
                  },
            icon: _isUpdatingEngine
                ? SizedBox(
                    width: 12,
                    height: 12,
                    child: CircularProgressIndicator(strokeWidth: 2, color: theme.accent),
                  )
                : const Icon(Icons.sync_rounded, size: 14),
            label: const Text("Update playback engine", style: TextStyle(fontSize: 11)),
          ),
        ],
      ),
    );
  }

  void _showTransitionPreviewDialog() {
    final t1 = widget.controller.currentTrack ?? const Track(
      id: 'demo_1',
      title: 'Midnight City',
      artistName: 'M83',
      albumName: 'Hurry Up, We\'re Dreaming',
      durationMs: 243000,
      sourceProviderId: 'demo',
    );
    final t2 = const Track(
      id: 'demo_2',
      title: 'Resonance',
      artistName: 'HOME',
      albumName: 'Odyssey',
      durationMs: 212000,
      sourceProviderId: 'demo',
    );

    final plan = IntelligentTransitionEngine.instance.planTransition(fromTrack: t1, toTrack: t2);

    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.transparent,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: GlassContainer(
            borderRadius: BorderRadius.circular(20),
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.swap_horiz_rounded, color: theme.accent, size: 22),
                    const SizedBox(width: 8),
                    Text('Transition Preview', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: theme.textPrimary)),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  '${t1.title} ➔ ${t2.title}',
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13, color: theme.textPrimary),
                ),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: theme.textPrimary.withValues(alpha: 0.05),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: theme.borderSubtle),
                  ),
                  child: Column(
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text('Transition Style:', style: TextStyle(color: theme.textSecondary, fontSize: 12)),
                          Text(plan.style.label, style: TextStyle(fontWeight: FontWeight.bold, color: theme.accent, fontSize: 12)),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text('Calculated Duration:', style: TextStyle(color: theme.textSecondary, fontSize: 12)),
                          Text('${plan.durationSec.toStringAsFixed(1)}s', style: TextStyle(fontWeight: FontWeight.bold, color: theme.textPrimary, fontSize: 12)),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text('Harmonic Key Match:', style: TextStyle(color: theme.textSecondary, fontSize: 12)),
                          Text(plan.harmonic.description, style: TextStyle(fontWeight: FontWeight.bold, color: theme.isLight ? ArgonColors.forestGreen : Colors.greenAccent, fontSize: 11)),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text('Cue Points Trimming:', style: TextStyle(color: theme.textSecondary, fontSize: 12)),
                          Text('-${plan.outroCuePointSec.toStringAsFixed(1)}s outro / +${plan.introCuePointSec.toStringAsFixed(1)}s intro', style: TextStyle(color: theme.textSecondary, fontSize: 11)),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Text(plan.explanation, style: TextStyle(fontSize: 11, color: theme.textSecondary, fontStyle: FontStyle.italic)),
                const SizedBox(height: 16),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: theme.accent,
                    foregroundColor: theme.playButtonForeground,
                    minimumSize: const Size(double.infinity, 38),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Simulate Transition (OK)', style: TextStyle(fontWeight: FontWeight.bold)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ==========================================
  // SECTION: HEADSET & BLUETOOTH CONTROLS (PATCH_BUGS_3 Part 2)
  // ==========================================
  Widget _buildHeadsetSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionHeader("Earphone & Bluetooth Buttons", Icons.headphones_rounded),
        GlassContainer(
          useBackdropFilter: false,
          padding: const EdgeInsets.all(20),
          borderRadius: ArgonRadii.radiusLg,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                "Wired Earbuds & AirPods Controls",
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: theme.textPrimary),
              ),
              const SizedBox(height: 6),
              Text(
                "Full hardware control for single-button in-line remotes, AirPods, Bluetooth earbuds, and car stereos (AVRCP).",
                style: TextStyle(fontSize: 12, color: theme.textSecondary),
              ),
              const SizedBox(height: 14),
              _buildSwitchTile(
                title: Text("Multi-Tap Hook Detection", style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary)),
                subtitle: Text("1 tap: Play/Pause • 2 taps: Skip Next • 3 taps: Skip Previous (350ms window)", style: TextStyle(color: theme.textSecondary, fontSize: 12)),
                value: _settings.headsetMultiTapEnabled,
                activeColor: theme.accent,
                onChanged: (val) => setState(() => _settings.setHeadsetMultiTapEnabled(val)),
              ),
              Divider(color: theme.dividerColor, height: 20),
              _buildSwitchTile(
                title: Text("Play / Pause Button", style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary)),
                subtitle: Text("Respond to single press or play/pause button events", style: TextStyle(color: theme.textSecondary, fontSize: 12)),
                value: _settings.headsetPlayPauseEnabled,
                activeColor: theme.accent,
                onChanged: (val) => setState(() => _settings.setHeadsetPlayPauseEnabled(val)),
              ),
              Divider(color: theme.dividerColor, height: 20),
              _buildSwitchTile(
                title: Text("Next Track Button", style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary)),
                subtitle: Text("Respond to double tap or skip forward button", style: TextStyle(color: theme.textSecondary, fontSize: 12)),
                value: _settings.headsetNextEnabled,
                activeColor: theme.accent,
                onChanged: (val) => setState(() => _settings.setHeadsetNextEnabled(val)),
              ),
              Divider(color: theme.dividerColor, height: 20),
              _buildSwitchTile(
                title: Text("Previous Track Button", style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary)),
                subtitle: Text("Respond to triple tap or skip backward button", style: TextStyle(color: theme.textSecondary, fontSize: 12)),
                value: _settings.headsetPrevEnabled,
                activeColor: theme.accent,
                onChanged: (val) => setState(() => _settings.setHeadsetPrevEnabled(val)),
              ),
              Divider(color: theme.dividerColor, height: 20),
              _buildSwitchTile(
                title: Text("Pause on Headphone Disconnect", style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary)),
                subtitle: Text("Automatically pauses music when earphones are unplugged or Bluetooth disconnects (audio becoming noisy)", style: TextStyle(color: theme.textSecondary, fontSize: 12)),
                value: _settings.headsetPauseOnDisconnect,
                activeColor: theme.accent,
                onChanged: (val) => setState(() => _settings.setHeadsetPauseOnDisconnect(val)),
              ),
              Divider(color: theme.dividerColor, height: 24),
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: theme.accent,
                        foregroundColor: theme.playButtonForeground,
                        minimumSize: const Size(double.infinity, 42),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      icon: const Icon(Icons.settings_remote_rounded, size: 18),
                      label: const Text("Test Earphone & Bluetooth Buttons", style: TextStyle(fontWeight: FontWeight.bold)),
                      onPressed: _showHeadsetTestDialog,
                    ),
                  ),
                ],
              ),
              if (!kIsWeb && Platform.isAndroid) ...[
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: ArgonColors.gold.withOpacity(0.12),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: ArgonColors.gold.withOpacity(0.3)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.battery_charging_full_rounded, color: ArgonColors.gold, size: 20),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              "Keep Playback Smooth (Anti-Jitter)",
                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: ArgonColors.gold),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        "Exempt ArgonMusic from Android battery optimizations to ensure the audio decoder and network buffer never stall when the screen is turned off.",
                        style: TextStyle(fontSize: 11, color: theme.textSecondary, height: 1.4),
                      ),
                      const SizedBox(height: 10),
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: ArgonColors.gold,
                          side: const BorderSide(color: ArgonColors.gold),
                        ),
                        icon: const Icon(Icons.power_settings_new_rounded, size: 16),
                        label: const Text(
                          "Exempt from Battery Optimization",
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        onPressed: () async {
                          final res = await AndroidMediaSessionService().requestIgnoreBatteryOptimizations();
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(res
                                    ? "ArgonMusic is exempted from battery optimizations!"
                                    : "Please approve battery optimization exemption in system settings."),
                              ),
                            );
                          }
                        },
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 28),
      ],
    );
  }

  void _showHeadsetTestDialog() {
    showDialog(
      context: context,
      builder: (ctx) => const _HeadsetButtonTestDialog(),
    );
  }
}

class _HeadsetButtonTestDialog extends StatefulWidget {
  const _HeadsetButtonTestDialog();

  @override
  State<_HeadsetButtonTestDialog> createState() => _HeadsetButtonTestDialogState();
}

class _HeadsetButtonTestDialogState extends State<_HeadsetButtonTestDialog> {
  final List<String> _events = [];
  MediaButtonEventCallback? _prevCallback;

  @override
  void initState() {
    super.initState();
    final service = AndroidMediaSessionService();
    _prevCallback = service.onMediaButtonEvent;
    service.onMediaButtonEvent = (event) {
      if (!mounted) return;
      setState(() {
        final now = DateTime.now();
        final timeStr = "${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}:${now.second.toString().padLeft(2, '0')}.${now.millisecond.toString().padLeft(3, '0')}";
        _events.insert(0, "[$timeStr] $event");
        if (_events.length > 50) _events.removeLast();
      });
    };
  }

  @override
  void dispose() {
    AndroidMediaSessionService().onMediaButtonEvent = _prevCallback;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = ArgonTheme.of(context);

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
      child: GlassContainer(
        borderRadius: ArgonRadii.radiusLg,
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.settings_remote_rounded, color: theme.accent, size: 24),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    "Headset & Bluetooth Button Tester",
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: theme.textPrimary),
                  ),
                ),
                IconButton(
                  icon: Icon(Icons.close_rounded, color: theme.textMuted),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              "Press any button on your wired earphones, AirPods, Bluetooth headset, or car controls. Received events will appear in real time below.",
              style: TextStyle(fontSize: 12, color: theme.textSecondary, height: 1.3),
            ),
            const SizedBox(height: 16),
            Container(
              height: 200,
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.black.withOpacity(0.4),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: theme.borderSubtle),
              ),
              child: _events.isEmpty
                  ? Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.touch_app_rounded, color: theme.textMuted, size: 32),
                          const SizedBox(height: 8),
                          Text(
                            "Waiting for button press events...",
                            style: TextStyle(fontSize: 12, color: theme.textMuted),
                          ),
                        ],
                      ),
                    )
                  : ListView.builder(
                      itemCount: _events.length,
                      itemBuilder: (ctx, idx) {
                        final evt = _events[idx];
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 3),
                          child: Text(
                            evt,
                            style: TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 11,
                              color: theme.accent,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        );
                      },
                    ),
            ),
            const SizedBox(height: 14),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                TextButton(
                  onPressed: () => setState(() => _events.clear()),
                  child: const Text("Clear Log"),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: theme.accent,
                    foregroundColor: Colors.black,
                  ),
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text("Done", style: TextStyle(fontWeight: FontWeight.bold)),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
