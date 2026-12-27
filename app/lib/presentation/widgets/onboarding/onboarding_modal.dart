import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../core/services/system_integration_service.dart';
import '../../../core/settings/app_settings.dart';
import '../../../core/theme/argon_theme.dart';
import '../../../core/theme/argon_theme_catalog.dart';
import '../../../core/widgets/glass_container.dart';
import '../../controllers/player_controller.dart';
import '../../screens/legal_screen.dart';

/// ArgonMusic v3.9.38 Interactive 8-Step Animated First-Time User Guide.
///
/// Features:
/// - 8 animated pill progress dots with Skip, Back, and Next controls
/// - Step 1: Welcome, Display Name & Terms consent
/// - Step 2: Live Quick Theme Picker (restyles ArgonMusic in real time!)
/// - Step 3: Home, Speed Mixes & Pin/Reorder animated showcase
/// - Step 4: Quality & Lossless Sources (Qobuz FLAC, Local Files, Source Priority)
/// - Step 5: Mood Badges, Cover Flow & Album Studio showcase
/// - Step 6: Navigation, Gaming Mode & Offline Mode
/// - Step 7: Player Controls & Audio with interactive sub-tabs (Swipe / Expand / Audio)
/// - Step 8: "You're all set!" celebration with live multicolored Confetti burst
class OnboardingModal extends StatefulWidget {
  final PlayerController controller;
  final VoidCallback? onComplete;

  const OnboardingModal({
    super.key,
    required this.controller,
    this.onComplete,
  });

  static void showIfNeeded(BuildContext context, PlayerController controller) {
    final s = AppSettings();
    final needsOnboarding = !s.hasCompletedOnboarding || !s.v3PermissionsPrompted;
    if (needsOnboarding) {
      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => OnboardingModal(controller: controller),
      );
    }
  }

  static Future<void> showTutorial(BuildContext context, PlayerController controller) {
    return showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (_) => OnboardingModal(controller: controller),
    );
  }

  @override
  State<OnboardingModal> createState() => _OnboardingModalState();
}

class _OnboardingModalState extends State<OnboardingModal>
    with TickerProviderStateMixin {
  final AppSettings _settings = AppSettings();
  final PageController _pageController = PageController();
  final TextEditingController _usernameController = TextEditingController();
  late final AnimationController _demoCtrl;
  late final AnimationController _confettiCtrl;

  int _pageIndex = 0;
  int _mixesSubTab = 0; // 0 = Mixes swipe, 1 = Cover Flow
  int _playerSubTab = 0; // 0 = Swipe songs, 1 = Expand, 2 = Audio settings
  int _selectedMoodIdx = 3; // Relax
  String _selectedQuickTheme = 'Dark (Gold)';

  bool _storageGranted = !Platform.isAndroid;
  bool _notificationsGranted = !Platform.isAndroid;
  bool _acceptedTermsCheck = false;

  static const int _totalPages = 8;

  static const _quickThemes = [
    (
      setting: 'Dark (Gold)',
      name: 'Gold',
      sub: 'Argon · Default',
      swatches: [Color(0xFFD4AF37), Color(0xFF1F1D17), Color(0xFF8C8574)],
    ),
    (
      setting: 'Prism Glass',
      name: 'Glass',
      sub: 'Studio · Coral',
      swatches: [Color(0xFFFA2D48), Color(0xFF282834), Color(0xFF9CA3AF)],
    ),
    (
      setting: 'Neo Block',
      name: 'Neo Block',
      sub: 'Bold · Colorful',
      swatches: [Color(0xFF6B85FF), Color(0xFFF6D55C), Color(0xFF6EE7A8)],
    ),
  ];

  @override
  void initState() {
    super.initState();
    _usernameController.text = _settings.userDisplayName;
    _acceptedTermsCheck = _settings.hasAcceptedTerms;
    _selectedQuickTheme = _settings.selectedDarkTheme;

    _demoCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2400),
    );
    _confettiCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 3200),
    );
    if (!Platform.environment.containsKey('FLUTTER_TEST') && !_settings.reduceMotion) {
      _demoCtrl.repeat(reverse: true);
    }
    _refreshPermissions();
  }

  Future<void> _refreshPermissions() async {
    final map = await SystemIntegrationService.instance.checkPermissions();
    if (!mounted) return;
    setState(() {
      _storageGranted = map['storage'] ?? !Platform.isAndroid;
      _notificationsGranted = map['notifications'] ?? !Platform.isAndroid;
    });
  }

  Future<void> _requestAndroidPermissions() async {
    final res = await SystemIntegrationService.instance.requestPermissions();
    if (res['notifications'] == true) {
      await SystemIntegrationService.instance.syncFunNotificationsSchedule();
    }
    if (!mounted) return;
    setState(() {
      _storageGranted = res['storage'] ?? _storageGranted;
      _notificationsGranted = res['notifications'] ?? _notificationsGranted;
    });
  }

  Future<void> _completeOnboarding() async {
    final name = _usernameController.text.trim();
    if (name.isNotEmpty) {
      _settings.setUserDisplayName(name);
    }
    if (!_settings.hasAcceptedTerms && _acceptedTermsCheck) {
      _settings.setHasAcceptedTerms(true, version: ArgonTermsContent.currentTermsVersion);
    }
    if (Platform.isAndroid && (!_storageGranted || !_notificationsGranted)) {
      await _requestAndroidPermissions();
    }
    _settings.setHasCompletedOnboarding(true);
    _settings.setV3PermissionsPrompted(true);
    SystemIntegrationService.instance.syncFunNotificationsSchedule();
    widget.onComplete?.call();
    if (mounted) Navigator.of(context).pop();
  }

  void _goToPage(int target) {
    final clamped = target.clamp(0, _totalPages - 1);
    if (_settings.hapticsEnabled && !Platform.environment.containsKey('FLUTTER_TEST')) {
      HapticFeedback.selectionClick();
    }
    _pageController.animateToPage(
      clamped,
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOutCubic,
    );
    if (clamped == _totalPages - 1 &&
        !Platform.environment.containsKey('FLUTTER_TEST') &&
        !_settings.reduceMotion) {
      _confettiCtrl.forward(from: 0.0);
    }
  }

  void _applyQuickTheme(String settingName) {
    setState(() => _selectedQuickTheme = settingName);
    final preset = ArgonThemeCatalog.presets
        .where((p) => p.settingName == settingName)
        .firstOrNull;
    if (preset != null) {
      preset.apply(_settings);
    } else {
      _settings.setSelectedDarkTheme(settingName, switchToDarkMode: true);
    }
    if (_settings.hapticsEnabled && !Platform.environment.containsKey('FLUTTER_TEST')) {
      HapticFeedback.lightImpact();
    }
  }

  @override
  void dispose() {
    _demoCtrl.dispose();
    _confettiCtrl.dispose();
    _usernameController.dispose();
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = ArgonTheme.of(context);
    final size = MediaQuery.sizeOf(context);
    final isMobile = size.width < 600;
    final isFinalStep = _pageIndex == _totalPages - 1;

    return Stack(
      children: [
        if (isFinalStep)
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedBuilder(
                animation: _confettiCtrl,
                builder: (_, __) => CustomPaint(
                  painter: _ConfettiBurstPainter(progress: _confettiCtrl.value),
                ),
              ),
            ),
          ),
        Dialog(
          backgroundColor: Colors.transparent,
          insetPadding: EdgeInsets.symmetric(horizontal: isMobile ? 14 : 32, vertical: 20),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: 560,
              maxHeight: size.height * 0.86,
            ),
            child: GlassContainer(
              borderRadius: BorderRadius.circular(26),
              padding: EdgeInsets.all(isMobile ? 18 : 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Top row: 8 animated progress dots + Skip
                  Row(
                    children: [
                      Row(
                        children: List.generate(_totalPages, (idx) {
                          final active = idx == _pageIndex;
                          final passed = idx < _pageIndex;
                          return AnimatedContainer(
                            duration: const Duration(milliseconds: 240),
                            curve: Curves.easeOutCubic,
                            margin: const EdgeInsets.only(right: 5),
                            width: active ? 22 : 7,
                            height: 7,
                            decoration: BoxDecoration(
                              color: active
                                  ? theme.accent
                                  : (passed
                                      ? theme.accent.withValues(alpha: 0.55)
                                      : theme.textMuted.withValues(alpha: 0.30)),
                              borderRadius: BorderRadius.circular(4),
                            ),
                          );
                        }),
                      ),
                      const Spacer(),
                      if (!isFinalStep && _acceptedTermsCheck)
                        TextButton(
                          onPressed: _completeOnboarding,
                          child: Text(
                            'Skip',
                            style: TextStyle(
                              color: theme.textSecondary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),

                  // 8 interactive animated steps
                  Expanded(
                    child: PageView(
                      controller: _pageController,
                      physics: const NeverScrollableScrollPhysics(),
                      onPageChanged: (idx) => setState(() => _pageIndex = idx),
                      children: [
                        _buildStep1WelcomeAndTerms(theme),
                        _buildStep2PickYourLook(theme),
                        _buildStep3MeetArgonHome(theme),
                        _buildStep4QualityAndSources(theme),
                        _buildStep5MoodsAndCoverFlow(theme),
                        _buildStep6NavAndPerformance(theme),
                        _buildStep7PlayerControls(theme),
                        _buildStep8AllSet(theme),
                      ],
                    ),
                  ),

                  const SizedBox(height: 14),
                  if (isFinalStep)
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        key: const Key('onboarding_start_listening_btn'),
                        style: FilledButton.styleFrom(
                          backgroundColor: theme.accent,
                          foregroundColor: theme.playButtonForeground,
                          padding: const EdgeInsets.symmetric(vertical: 15),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(24),
                          ),
                        ),
                        onPressed: _completeOnboarding,
                        child: const Text(
                          'Start listening',
                          style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800),
                        ),
                      ),
                    )
                  else
                    Row(
                      children: [
                        if (_pageIndex > 0)
                          TextButton.icon(
                            onPressed: () => _goToPage(_pageIndex - 1),
                            icon: Icon(Icons.chevron_left_rounded, color: theme.textSecondary),
                            label: Text('Back', style: TextStyle(color: theme.textSecondary)),
                          )
                        else
                          const SizedBox(width: 8),
                        const Spacer(),
                        FilledButton(
                          key: const Key('onboarding_next_btn'),
                          style: FilledButton.styleFrom(
                            backgroundColor: theme.accent,
                            foregroundColor: theme.playButtonForeground,
                            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(22),
                            ),
                          ),
                          onPressed: (_pageIndex == 0 && !_acceptedTermsCheck)
                              ? null
                              : () => _goToPage(_pageIndex + 1),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text('Next', style: TextStyle(fontWeight: FontWeight.w800)),
                              SizedBox(width: 4),
                              Icon(Icons.chevron_right_rounded, size: 18),
                            ],
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildStep1WelcomeAndTerms(ArgonThemeData theme) {
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: Image.asset(
                  'assets/images/logo.png',
                  width: 44,
                  height: 44,
                  errorBuilder: (_, __, ___) => Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: theme.accent.withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Icon(Icons.music_note_rounded, color: theme.accent),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Welcome to ArgonMusic',
                      style: TextStyle(
                        fontSize: 21,
                        fontWeight: FontWeight.w900,
                        color: theme.textPrimary,
                      ),
                    ),
                    Text(
                      'Lossless FLAC · 165Hz Fluid UI · Zero Telemetry',
                      style: TextStyle(fontSize: 12, color: theme.textSecondary),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Text(
            'What should we call you?',
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: theme.textPrimary,
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _usernameController,
            style: TextStyle(color: theme.textPrimary),
            decoration: InputDecoration(
              hintText: 'Your name (optional)',
              hintStyle: TextStyle(color: theme.textMuted),
              filled: true,
              fillColor: theme.surfaceCard.withValues(alpha: 0.65),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide(color: theme.borderSubtle),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: theme.surfaceCard.withValues(alpha: 0.65),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: theme.borderSubtle),
            ),
            child: Material(
              type: MaterialType.transparency,
              child: CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                activeColor: theme.accent,
                value: _acceptedTermsCheck,
                onChanged: (v) => setState(() => _acceptedTermsCheck = v ?? false),
                title: Text(
                  'I accept ArgonMusic Terms & Privacy Notice',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: theme.textPrimary,
                  ),
                ),
                subtitle: Text(
                  'Listening history stays strictly on your device. No ads or tracking.',
                  style: TextStyle(fontSize: 11.5, color: theme.textSecondary),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStep2PickYourLook(ArgonThemeData theme) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text(
          'Pick your look',
          style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: theme.textPrimary),
        ),
        const SizedBox(height: 6),
        Text(
          'Tap a Quick Theme to restyle ArgonMusic live right away.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 13, color: theme.textSecondary),
        ),
        const SizedBox(height: 20),
        Row(
          children: _quickThemes.map((qt) {
            final selected = _selectedQuickTheme == qt.setting;
            return Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 5),
                child: GestureDetector(
                  key: Key('onboarding_theme_${qt.name.toLowerCase().replaceAll(' ', '_')}'),
                  onTap: () => _applyQuickTheme(qt.setting),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 220),
                    padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 8),
                    decoration: BoxDecoration(
                      color: theme.surfaceCard.withValues(alpha: selected ? 0.95 : 0.6),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(
                        color: selected ? theme.accent : theme.borderSubtle,
                        width: selected ? 2.2 : 1.0,
                      ),
                    ),
                    child: Column(
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: qt.swatches
                              .map((c) => Container(
                                    width: 18,
                                    height: 18,
                                    margin: const EdgeInsets.symmetric(horizontal: 2.5),
                                    decoration: BoxDecoration(
                                      color: c,
                                      shape: BoxShape.circle,
                                      border: Border.all(color: Colors.white24),
                                    ),
                                  ))
                              .toList(),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          qt.name,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                            color: theme.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          qt.sub,
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 10.5, color: theme.textMuted),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          }).toList(),
        ),
        const SizedBox(height: 16),
        Text(
          'You can fine-tune every theme and progress bar anytime in Settings > Appearance.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 11.5, color: theme.textMuted),
        ),
      ],
    );
  }

  Widget _buildStep3MeetArgonHome(ArgonThemeData theme) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        AnimatedBuilder(
          animation: _demoCtrl,
          builder: (_, __) {
            final shift = (_demoCtrl.value - 0.5) * 34.0;
            return Container(
              height: 148,
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: theme.surfaceCard.withValues(alpha: 0.72),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: theme.accent.withValues(alpha: 0.65), width: 1.5),
              ),
              child: Column(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: theme.accent,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Text(
                      _mixesSubTab == 0
                          ? 'Swipe to explore personalized Mixes'
                          : 'Switch playlists to iPod Cover Flow',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: theme.playButtonForeground,
                      ),
                    ),
                  ),
                  const Spacer(),
                  Transform.translate(
                    offset: Offset(shift, 0),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        _demoTile(theme, const Color(0xFF6B85FF), Icons.auto_awesome_rounded),
                        const SizedBox(width: 10),
                        _demoTile(theme, theme.accent, Icons.album_rounded),
                        const SizedBox(width: 10),
                        _demoTile(theme, const Color(0xFF10B981), Icons.headphones_rounded),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        ),
        const SizedBox(height: 18),
        Text(
          'Meet your ArgonMusic',
          style: TextStyle(fontSize: 21, fontWeight: FontWeight.w900, color: theme.textPrimary),
        ),
        const SizedBox(height: 6),
        Text(
          'Your favorite mixes, albums, and Folder Tree playlists sit one tap away.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 13, color: theme.textSecondary),
        ),
        const SizedBox(height: 12),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _subTabChip(theme, 'Mixes swipe', _mixesSubTab == 0, () => setState(() => _mixesSubTab = 0)),
            const SizedBox(width: 8),
            _subTabChip(theme, 'Cover Flow', _mixesSubTab == 1, () => setState(() => _mixesSubTab = 1)),
          ],
        ),
      ],
    );
  }

  Widget _buildStep4QualityAndSources(ArgonThemeData theme) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: theme.surfaceCard.withValues(alpha: 0.78),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: theme.borderSubtle),
          ),
          child: Column(
            children: [
              _sourcePreviewRow(theme, '1', 'Downloads & Local FLAC / CUE', 'Offline', const Color(0xFF10B981)),
              const SizedBox(height: 8),
              _sourcePreviewRow(theme, '2', 'Qobuz Lossless Stream', 'Hi-Res FLAC', const Color(0xFF2563EB)),
              const SizedBox(height: 8),
              _sourcePreviewRow(theme, '3', 'Monochrome & Standard Catalog', 'Auto Fallback', theme.accent),
            ],
          ),
        ),
        const SizedBox(height: 18),
        Text(
          'True Lossless Source Order',
          style: TextStyle(fontSize: 21, fontWeight: FontWeight.w900, color: theme.textPrimary),
        ),
        const SizedBox(height: 6),
        Text(
          'Drag and reorder Downloads, Local Files, Qobuz Hi-Res FLAC, and fallback streams in Settings > Quality & Sources.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 13, color: theme.textSecondary),
        ),
      ],
    );
  }

  Widget _buildStep5MoodsAndCoverFlow(ArgonThemeData theme) {
    const moods = ['Romance', 'Feel good', 'Party', 'Relax', 'Energy'];
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          alignment: WrapAlignment.center,
          children: List.generate(moods.length, (i) {
            final active = i == _selectedMoodIdx;
            return GestureDetector(
              onTap: () => setState(() => _selectedMoodIdx = i),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                decoration: BoxDecoration(
                  color: active ? theme.accent : theme.surfaceCard,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: active ? theme.accent : theme.borderSubtle),
                ),
                child: Text(
                  moods[i],
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: active ? theme.playButtonForeground : theme.textPrimary,
                  ),
                ),
              ),
            );
          }),
        ),
        const SizedBox(height: 18),
        Text(
          'Mood Filters & Daily Charts',
          style: TextStyle(fontSize: 21, fontWeight: FontWeight.w900, color: theme.textPrimary),
        ),
        const SizedBox(height: 6),
        Text(
          'Filter your For You mixes by mood, track Daily Listening Charts, and browse albums in 3D Cover Flow.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 13, color: theme.textSecondary),
        ),
      ],
    );
  }

  Widget _buildStep6NavAndPerformance(ArgonThemeData theme) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Row(
          children: [
            Expanded(
              child: _featurePillCard(
                theme,
                Icons.speed_rounded,
                'Gaming Mode',
                'Ultra-low RAM & zero-lag 165Hz performance',
                const Color(0xFF10B981),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _featurePillCard(
                theme,
                Icons.cloud_off_rounded,
                'True Offline Mode',
                'Instant offline songs & downloaded music videos',
                const Color(0xFF6B85FF),
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),
        Text(
          'Fast Everywhere',
          style: TextStyle(fontSize: 21, fontWeight: FontWeight.w900, color: theme.textPrimary),
        ),
        const SizedBox(height: 6),
        Text(
          'Toggle Gaming Mode for minimal RAM/CPU while playing games, or True Offline Mode on flights.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 13, color: theme.textSecondary),
        ),
      ],
    );
  }

  Widget _buildStep7PlayerControls(ArgonThemeData theme) {
    final subtitles = [
      'Swipe sideways on the mini-player to jump to the previous or next song.',
      'Swipe up on the mini-player anytime to open Fullscreen Player & 3D Lyrics.',
      'Enable Dolby Atmos, RTS 3D, AutoEQ, and 4 Progress Bar styles in Audio Lab.',
    ];
    final tips = [
      'Swipe mini-player to change songs',
      'Swipe up to expand player',
      'Dolby Atmos & RTS 3D spatial sound',
    ];
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text(
          'Player controls & audio',
          style: TextStyle(fontSize: 21, fontWeight: FontWeight.w900, color: theme.textPrimary),
        ),
        const SizedBox(height: 6),
        Text(
          subtitles[_playerSubTab],
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 13, color: theme.textSecondary),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 6,
          children: [
            _subTabChip(theme, 'Swipe songs', _playerSubTab == 0, () => setState(() => _playerSubTab = 0)),
            _subTabChip(theme, 'Expand', _playerSubTab == 1, () => setState(() => _playerSubTab = 1)),
            _subTabChip(theme, 'Audio', _playerSubTab == 2, () => setState(() => _playerSubTab = 2)),
          ],
        ),
        const SizedBox(height: 18),
        AnimatedBuilder(
          animation: _demoCtrl,
          builder: (_, __) {
            final dx = _playerSubTab == 0 ? (_demoCtrl.value - 0.5) * 20 : 0.0;
            final dy = _playerSubTab == 1 ? -_demoCtrl.value * 10 : 0.0;
            return Column(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: theme.accent,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Text(
                    tips[_playerSubTab],
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: theme.playButtonForeground,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Transform.translate(
                  offset: Offset(dx, dy),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(
                      color: theme.surfaceCard,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: theme.accent, width: 1.5),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 38,
                          height: 38,
                          decoration: BoxDecoration(
                            gradient: theme.accentGradient,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Icon(Icons.music_note_rounded, color: theme.playButtonForeground),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Instant Hi-Res Playback',
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w800,
                                  color: theme.textPrimary,
                                ),
                              ),
                              Text(
                                '24-bit / 96 kHz FLAC · RTS 3D',
                                style: TextStyle(fontSize: 11.5, color: theme.textSecondary),
                              ),
                            ],
                          ),
                        ),
                        Icon(Icons.play_arrow_rounded, color: theme.textPrimary, size: 28),
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _buildStep8AllSet(ArgonThemeData theme) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(20),
          child: Image.asset(
            'assets/images/logo.png',
            width: 72,
            height: 72,
            errorBuilder: (_, __, ___) => Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                gradient: theme.accentGradient,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Icon(Icons.graphic_eq_rounded, color: theme.playButtonForeground, size: 38),
            ),
          ),
        ),
        const SizedBox(height: 18),
        Text(
          "You're all set!",
          style: TextStyle(
            fontSize: 25,
            fontWeight: FontWeight.w900,
            color: theme.textPrimary,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          "That's the basics! Explore Settings to customize progress bars, languages, 3D lyrics, and lossless sources. Enjoy!",
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 13.5, color: theme.textSecondary, height: 1.4),
        ),
      ],
    );
  }

  Widget _demoTile(ArgonThemeData theme, Color color, IconData icon) {
    return Container(
      width: 64,
      height: 64,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.22),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.55)),
      ),
      child: Icon(icon, color: color, size: 28),
    );
  }

  Widget _subTabChip(ArgonThemeData theme, String label, bool active, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
        decoration: BoxDecoration(
          color: active ? theme.accent : theme.surfaceCard,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: active ? theme.accent : theme.borderSubtle),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: active ? theme.playButtonForeground : theme.textSecondary,
          ),
        ),
      ),
    );
  }

  Widget _sourcePreviewRow(ArgonThemeData theme, String rank, String title, String badge, Color badgeColor) {
    return Row(
      children: [
        CircleAvatar(
          radius: 12,
          backgroundColor: badgeColor.withValues(alpha: 0.2),
          child: Text(rank, style: TextStyle(color: badgeColor, fontSize: 11, fontWeight: FontWeight.w800)),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            title,
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: theme.textPrimary),
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
            color: badgeColor.withValues(alpha: 0.18),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Text(badge, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: badgeColor)),
        ),
      ],
    );
  }

  Widget _featurePillCard(ArgonThemeData theme, IconData icon, String title, String sub, Color color) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.surfaceCard.withValues(alpha: 0.78),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 26),
          const SizedBox(height: 10),
          Text(title, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: theme.textPrimary)),
          const SizedBox(height: 4),
          Text(sub, style: TextStyle(fontSize: 11.5, color: theme.textSecondary)),
        ],
      ),
    );
  }
}

class _ConfettiBurstPainter extends CustomPainter {
  final double progress;
  const _ConfettiBurstPainter({required this.progress});

  static const _colors = [
    Color(0xFFFF4D6D),
    Color(0xFFF6D55C),
    Color(0xFF6B85FF),
    Color(0xFF34D399),
    Color(0xFFFF8C42),
    Colors.white,
  ];

  @override
  void paint(Canvas canvas, Size size) {
    if (progress <= 0.0 || progress >= 1.0) return;
    final rng = math.Random(2026);
    final fade = (1.0 - ((progress - 0.65).clamp(0.0, 0.35) / 0.35)).clamp(0.0, 1.0);
    for (int i = 0; i < 42; i++) {
      final startX = rng.nextDouble() * size.width;
      final startY = -20.0 - rng.nextDouble() * 140.0;
      final speedY = size.height * (0.75 + rng.nextDouble() * 0.65);
      final sway = math.sin(progress * math.pi * 4 + i) * 28.0;
      final x = startX + sway;
      final y = startY + speedY * progress;
      final rot = progress * 6.0 * (i.isEven ? 1 : -1) + i;
      final paint = Paint()..color = _colors[i % _colors.length].withValues(alpha: fade);
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(rot);
      canvas.drawRect(const Rect.fromLTWH(-4, -2.5, 8, 5), paint);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _ConfettiBurstPainter oldDelegate) =>
      oldDelegate.progress != progress;
}
