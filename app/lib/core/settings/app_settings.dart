import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import '../../domain/addons/addons_registry_service.dart';
import '../../domain/models/quality_tier.dart';
import '../../domain/providers/lossless_module_service.dart';
import '../services/performance_manager.dart';

class AppSettings extends ChangeNotifier {
  static final AppSettings _instance = AppSettings._internal();
  factory AppSettings() => _instance;
  AppSettings._internal();

  /// Cached support directory path for zero-latency synchronous disk writes on Android and desktop
  static String? cachedSupportDirPath;

  /// Canonical internal key for the standard online fallback stream provider.
  static const String fallbackOnlineProviderId = 'youtube';

  // Useful listener-oriented 7-band equalizer templates (60, 150, 400, 1k, 2.4k, 6k, 15k Hz)
  static const Map<String, List<double>> eqPresets = {
    'Flat': [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0],
    'More Bass': [4.5, 3.2, 1.5, 0.0, 0.0, 0.0, 0.0],
    'Less Bass': [-4.5, -3.0, -1.2, 0.0, 0.0, 0.0, 0.0],
    'Deep Sub-Bass': [6.0, 3.5, 0.5, 0.0, 0.0, 0.5, 0.5],
    'More Treble': [0.0, 0.0, 0.0, 0.5, 2.0, 3.5, 5.0],
    'Less Treble': [0.0, 0.0, 0.0, 0.0, -1.5, -3.5, -5.0],
    'More Vocal': [-1.5, -0.5, 1.8, 3.5, 2.5, 0.5, -0.5],
    'Less Vocal': [1.5, 1.0, -2.0, -3.5, -2.5, 1.0, 1.5],
    'Bass & Treble': [4.0, 2.5, -0.5, -1.0, 1.0, 3.0, 4.0],
    'Warm & Smooth': [2.5, 2.0, 1.0, 0.0, -1.0, -2.0, -2.5],
    'Bright & Airy': [-0.5, 0.0, 0.0, 1.0, 2.2, 3.5, 4.5],
    'Late Night': [3.0, 1.8, 0.5, 1.5, 0.5, -1.5, -2.5],
    'Podcast / Speech': [-3.0, -1.5, 1.5, 4.0, 3.0, 0.5, -2.0],
    'Studio Monitor': [0.5, 0.0, -0.5, 0.0, 0.5, 0.5, 0.5],
  };

  /// Legacy preset aliases kept for backward compatibility with older saved settings & tests.
  static const Map<String, String> _legacyEqPresetAliases = {
    'Bass Boost': 'More Bass',
    'Treble Boost': 'More Treble',
    'Vocal': 'More Vocal',
    'Electronic': 'Bass & Treble',
    'Rock': 'Bass & Treble',
    'Acoustic': 'Warm & Smooth',
  };

  /// Combines the 7-band parametric EQ gains with the Bass Tone and Treble Tone shelf trims.
  List<double> get effectiveEqGains {
    if (!_eqEnabled && _bassGain.abs() < 0.05 && _trebleGain.abs() < 0.05) {
      return const [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0];
    }
    return [
      (_eqGains[0] + _bassGain).clamp(-12.0, 12.0),
      (_eqGains[1] + _bassGain * 0.6).clamp(-12.0, 12.0),
      _eqGains[2].clamp(-12.0, 12.0),
      _eqGains[3].clamp(-12.0, 12.0),
      _eqGains[4].clamp(-12.0, 12.0),
      (_eqGains[5] + _trebleGain * 0.6).clamp(-12.0, 12.0),
      (_eqGains[6] + _trebleGain).clamp(-12.0, 12.0),
    ];
  }

  // 1. ACCOUNT & INTEGRATIONS
  bool _lastFmEnabled = false;
  String _lastFmUsername = '';
  String _lastFmSessionKey = '';
  int _lastFmScrobblePercent = 50;
  String _listenTogetherRoomCode = generateUniqueRoomCode();
  bool _listenTogetherActive = false;
  String _listenTogetherRelayUrl = 'wss://relay.argonmusic.app/ws';
  String _phoneRemoteRelayUrl = 'wss://argonmusic-relay.onrender.com/ws';
  String _listenTogetherUsername = 'Argon Listener';
  bool _listenTogetherDiscordPresence = true;
  bool _listenTogetherAutoNudge = true;
  int _listenTogetherMaxDriftMs = 1500;

  static String generateUniqueRoomCode() {
    const chars = '23456789ABCDEFGHJKLMNPQRSTUVWXYZ';
    final rand = math.Random();
    final suffix = List.generate(4, (_) => chars[rand.nextInt(chars.length)]).join();
    return 'ARGN-$suffix';
  }

  // 2. AUDIO QUALITY
  static const List<String> standardDefaultProviderOrder = [
    'local',
    'downloads',
    'jiosaavn',
    'youtube',
    'mod:com.igameten10.qobuz',
    'mod:org.monochrome.music',
    'mod:in.kouzu.data.muzo',
    'mod:archive_org_flac',
  ];

  static const List<String> losslessDefaultProviderOrder = [
    'mod:com.igameten10.qobuz',
    'mod:org.monochrome.music',
    'local',
    'downloads',
    'jiosaavn',
    'youtube',
    'mod:in.kouzu.data.muzo',
    'mod:archive_org_flac',
  ];

  List<String> _sourcesOrder = ['local', 'subsonic', 'youtube'];
  List<String> _playbackProviderOrder = List<String>.from(standardDefaultProviderOrder);
  bool _playbackProviderOrderCustomized = false;
  bool _downloadsSourceEnabled = true;
  bool _qobuzEnabled = true;
  String _qobuzAddonUrl = 'https://qbz-api.fly.dev';
  String _qobuzQuality = 'hi-res'; // 'hi-res-24', 'hi-res', 'lossless', 'mp3'
  bool _losslessOnlyOnWifi = true;
  bool _allowAlternativeSource = true;
  bool _offlineMode = false;
  bool _jiosaavnEnabled = true;
  bool _localLibraryEnabled = true;
  bool _subsonicEnabled = true;
  bool _youtubeEnabled = true;
  AudioQualityTier _wiFiQuality = AudioQualityTier.ultra;
  AudioQualityTier _cellularQuality = AudioQualityTier.ultra;
  bool _dolbyAtmosEnabled = false;

  // 3. DOWNLOADS
  AudioQualityTier _downloadQuality = AudioQualityTier.ultra;
  bool _downloadWifiOnly = true;
  bool _smartDownloadsLikedSongs = false;
  String? _customDownloadPath;

  // 4. PLAYBACK
  bool _preferMusicOnlyVersion = true;
  bool _youtubePremiumAudio = false;
  bool _outputPrecision32Bit = true;
  bool _preferUsbDac = true;
  bool _bitPerfectEnabled = true;
  bool _predictiveCaching = true;
  bool _preferLosslessCopy = true;
  bool _losslessModulesEnabled = true;
  String _auddApiToken = '';
  String _recognitionEndpoint = '';
  bool _loudnessNormalization = false;
  bool _disableOnSpeaker = true;
  double _crossfadeDurationSec = 4.0;
  String _automixLevel = 'Smooth'; // Off, Smooth, Harmonic, High Energy
  bool _sonicBoomEnabled = false;
  String _musicVideoLyricsPosition = 'right'; // 'right', 'left', 'bottom', 'off'
  bool _windowsTaskbarMiniPlayerEnabled = false;
  String _windowsTaskbarMiniPlayerPosition = 'left'; // 'left', 'center', 'right', 'custom'
  double _windowsTaskbarMiniPlayerX = -1.0; // 0.0..1.0 normalized X on taskbar when custom
  bool _skipSilence = false;
  bool _spatialAudio = false;
  bool _eightDAudio = false;
  double _eightDAudioSpeedHz = 0.125;
  double _volumeBoostDb = 0.0;
  bool _reverbEnabled = false;
  String _reverbPreset = 'Off'; // Off, Room, Studio, Concert Hall, Cathedral, Plate
  double _reverbRoomSize = 0.55;
  double _reverbDamping = 0.40;
  double _reverbWetMix = 0.28;
  bool _karaokeModeEnabled = false;
  double _karaokeVocalCutStrength = 0.96;
  bool _autoEqAutoDetect = false;
  bool _hideAiGeneratedSongs = false;
  String _userDisplayName = '';
  String _musicVideoQuality = 'Auto'; // 'Auto', '360p', '480p', '720p', '1080p', '1440p', '2160p', 'Data Saver'
  String get musicVideoQuality => _musicVideoQuality;
  static String normalizeMusicVideoQuality(String raw) {
    switch (raw.trim().toLowerCase()) {
      case '360p':
        return '360p';
      case '480p':
        return '480p';
      case '720p':
        return '720p';
      case '1080p':
      case 'full hd':
      case 'fhd':
        return '1080p';
      case '1440p':
      case '1440':
      case '2k':
      case 'qhd':
        return '1440p';
      case '2160p':
      case '2160':
      case '4k':
      case 'uhd':
        return '2160p';
      case 'data saver':
      case 'data_saver':
      case 'datasaver':
        return 'Data Saver';
      case 'auto':
      default:
        return 'Auto';
    }
  }
  void setMusicVideoQuality(String quality) {
    final normalized = normalizeMusicVideoQuality(quality);
    if (_musicVideoQuality != normalized) {
      _musicVideoQuality = normalized;
      _notifyAndScheduleSave();
    }
  }
  int _videoAvSyncOffsetMs = 0; // -500..+500 ms
  int get videoAvSyncOffsetMs => _videoAvSyncOffsetMs;
  void setVideoAvSyncOffsetMs(int ms) {
    final clamped = ms.clamp(-500, 500);
    if (_videoAvSyncOffsetMs != clamped) {
      _videoAvSyncOffsetMs = clamped;
      _notifyAndScheduleSave();
    }
  }
  bool _resumeOnLaunch = true;
  bool _resumePlayingOnLaunch = false;
  Map<String, dynamic> _customShortcuts = {};
  bool _enableGlobalHotkeys = false;
  bool _autoplay = true;
  bool _eqEnabled = true;
  final List<double> _eqGains = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0];
  String _eqPreset = 'Flat';
  double _bassGain = 0.0;
  double _trebleGain = 0.0;
  double _audioBalance = 0.0; // -1.0 (Left) to +1.0 (Right)

  // 5. APPEARANCE
  String _themeMode = 'Dark'; // Dark, Light, System
  String _accentColor = 'Gold'; // Gold (default), White (legacy fallback)
  String _selectedDarkTheme = 'Dark (Gold)'; // 'Dark (Gold)' (default), 'Dark (Ice-White)', 'Black and Purple'
  String _selectedLightTheme = 'White and Gold'; // 'White and Gold', 'White and Forest Green'
  bool _useCustomAccent = false;
  int? _customAccentColor;
  String _coverQuality = 'HD'; // HD, Standard, Data saver
  bool _reduceTransparency = false;
  bool _reduceMotion = false;
  String _scrollType = 'Bouncing'; // Bouncing, Clamping, Snap
  bool _addonShazamEnabled = true;
  bool _addonListenTogetherEnabled = true;
  bool _addonGeminiAiEnabled = true;
  bool _liquidGlass = true;
  bool _motionBlur = true;
  bool _highPerformanceMode = false;
  bool _gamingMode = false;
  String _progressBarStyle = 'glow'; // 'glow', 'wave', 'plain', 'squiggle'
  bool _tactile3dEnabled = true;
  bool _hapticsEnabled = true;
  bool _lyrics3dMode = false;
  bool _floatingMiniPlayerEnabled = false;
  bool _smartIslandEnabled = true;
  bool _windowsSystemTrayEnabled = true;
  String _playlistViewMode = 'list'; // 'list', 'cover_flow'
  String _libraryPlaylistsLayout = 'grid'; // 'grid', 'tree'
  bool _rts3dEnabled = false;
  bool _fullscreenCoverArt = true;
  bool _meshGradient = true;
  bool _animatedCoverArt = true;
  bool _animatedArtCellular = false;
  bool _dynamicArtTheming = false;
  double _dynamicArtIntensity = 0.5;
  bool _velvetBackgroundAnimation = true;
  bool _goldParticleEffects = true;
  bool _royalDynamicAlbumGlow = true;
  String _royalGlassIntensity = 'Medium'; // 'Low', 'Medium', 'High'
  String _royalAnimationIntensity = 'Normal'; // 'Subtle', 'Normal'
  String _snowIntensity = 'Medium'; // 'Off', 'Light', 'Medium', 'Heavy'
  bool _snowOnlyOnPlayerScreen = false;
  final List<String> _favoriteThemeIds = [];
  bool _autoThemeByTimeOfDay = false;
  DateTime Function()? nowProviderOverrideForTest;
  String? _activeCustomThemeId;
  List<String> _customThemesJson = [];
  bool _statsForNerds = false;
  bool _syncedLyrics = true;
  bool _blurUnfocusedLyrics = true;
  bool _openLyricsInFullscreenByDefault = false;
  String _lyricsFontSize = 'Medium'; // Small, Medium, Large, Extra Large
  String _lyricsAlignment = 'Centre'; // Left, Centre
  String _lyricsBackgroundStyle = 'Album Gradient'; // Album Gradient, Visualizer, Minimal Theme
  bool _showLyricsTranslation = true;
  int _defaultLyricsOffsetMs = 0;
  List<String> _lyricsSourcesOrder = [
    'YouLyPlus',
    'Apple Music',
    'Unison',
    'lrc.red',
    'OpenLyrics',
    'LRCLIB',
    'Deezer',
    'Streaming Captions',
    'Streaming Lyrics',
    'NetEase',
    'QQ Music',
    'Embedded/LRC',
    'BetterLyrics',
    'Genius',
  ];
  Map<String, bool> _lyricsSourcesEnabled = {
    'YouLyPlus': true,
    'Apple Music': true,
    'Unison': true,
    'lrc.red': true,
    'OpenLyrics': true,
    'LRCLIB': true,
    'Deezer': true,
    'Streaming Captions': true,
    'Streaming Lyrics': true,
    'NetEase': true,
    'QQ Music': true,
    'Embedded/LRC': true,
    'BetterLyrics': true,
    'Genius': true,
  };
  String _translationLanguage = 'English';

  // 6. LOCAL MUSIC
  final List<String> _libraryFolders =
      (Platform.isWindows || Platform.environment.containsKey('FLUTTER_TEST'))
          ? ['D:\\Music\\FLAC']
          : [];
  bool _filterNonMusicAudio = true;

  // 7. STORAGE
  String _cachedSongsFolder = 'Default cache directory';
  int _songCacheLimitMb = 2048;

  // 8. YOUR DATA
  bool _workOutGenres = true;

  // 9. MISCELLANEOUS
  bool _playNextOnSwipe = true;
  bool _dontRepeatCurrentSession = false;
  bool _stopMusicOnCloseRecents = true;
  bool _hideVolumeBar = false;
  bool _hideSongStatus = false;
  bool _hideExplicitContent = false;
  bool _discordRichPresence = true;
  bool _discordRpcHideDetails = false;
  bool _discordRpcHideWhilePaused = false;
  bool _discordRpcShowWebsiteButton = true;
  String _discordCustomClientId = '';
  String _appLanguage = 'English';

  // 10. STAGE 8 ESSENTIAL EXTRAS
  bool _hasCompletedOnboarding = false;
  bool _hasAcceptedTerms = false;
  String _termsAcceptedVersion = '';
  final List<String> _recentSearches = [];
  final List<Map<String, dynamic>> _recentSearchHistory = [];
  Map<String, dynamic> _savedQueueState = {};

  // 11. GOOGLE GEMINI AI
  String _geminiApiKey = '';
  String _geminiModel = 'gemini-3.8-flash';
  bool _geminiAiDjEnabled = true;
  bool _geminiInsightsEnabled = true;
  bool _geminiPromptMixEnabled = true;

  // 12. IN-APP UPDATES (PATCH_BUGS_2 Part 6)
  bool _checkUpdatesAutomatically = true;
  String? _skippedUpdateVersion;
  DateTime? _lastUpdateCheckTime;
  String _updateManifestUrl = 'https://raw.githubusercontent.com/Divyaansh22312/ArgonMusic-releases/main/update.json';

  // 14. HEADSET & BLUETOOTH CONTROLS (PATCH_BUGS_3 Part 2)
  bool _headsetMultiTapEnabled = true;
  bool _headsetPlayPauseEnabled = true;
  bool _headsetNextEnabled = true;
  bool _headsetPrevEnabled = true;
  bool _headsetPauseOnDisconnect = true;

  // 13. AUDIO VISUALIZER (PATCH_NEW_FEATURES Part 6)
  bool _visualizerEnabled = false;
  String _visualizerSelectedPresetId = 'neon_horizon';
  List<String> _visualizerCustomPresetsJson = [];
  bool _visualizerLyricsBackground = false;
  bool _visualizerAdaptiveQuality = true;
  bool _visualizerReduceMotion = false;

  // 15. MINIMALIST MODE
  bool _minimalistMode = false;
  bool _minimalistArtworkFocus = true;
  bool _minimalistCompactPlayer = true;
  bool _minimalistHideBadges = true;
  bool _minimalistHairlineSurfaces = true;

  // v3.0 Visual, Audio Lab, Identity & Notification Settings
  bool _cinematicFocusMode = false;
  String _cinematicThemeId = 'apple_music';
  bool _cinematicTranslucentCover = true;
  double _cinematicCoverOpacity = 0.38;
  bool _cinematicShowLyrics = true;
  bool _elementBlurEnabled = true;
  double _animationSpeedScale = 1.0;
  int _lyricsAnimationStyle = 1;
  String _swipeRightAction = 'Add or remove from library';
  String _swipeLeftAction = 'Add to queue';

  String _nowPlayingStyle = 'standard'; // 'standard' | 'vinyl' | 'video_lyrics' | 'lyrics_focus'
  bool _editorialStudioMode = false;
  bool _blockyUiMode = false;
  String _preferredAudioDeviceId = 'default';
  bool _switchAudioDeviceBetweenSongs = false;
  bool _glowingProgressBar = true;
  String _constellationStyle = 'ambient_studio'; // 'ambient_studio', 'constellation', 'kinetic_pulse', ...
  String _constellationPalette = 'blue';
  int _ambientEdgeGlowColor = 0xFF5B7CFF;
  double _ambientEdgeGlowIntensity = 0.82;
  double _ambientEdgeGlowThickness = 11.0;
  bool _ambientEdgeDynamicColor = false;
  bool _ambientInlineLyricIcons = true;
  bool _amoledBlackMode = false;
  String _lyricsEffect = 'Glow'; // Glow, Neon Pulse, Karaoke Sweep, Elastic Pop, Cinematic Fade, Wave, Typewriter
  String _lyricsFontFamily = 'System'; // System, Serif, Mono, Rounded, Editorial, Cursive
  int? _lyricsCustomColor;
  int? _lyricsHighlightColor;
  List<String> _customPlayerButtons = ['like', 'quick_add', 'lyrics', 'speed', 'cast', 'ambient'];
  String? _quickAddPlaylistId;
  String? _quickAddPlaylistName;
  bool _constellationMotionBlur = true;
  double _desktopStageScale = 1.30; // 0.70..2.20
  bool _constellationShowQuote = true;
  bool _constellationGlowBorder = true;
  String _constellationQuote = 'Before you start anything, learn how to finish it.';
  int _constellationAutoLockMinutes = 0; // 0 = Off, 1, 2, 5, 10
  bool _windowsLockScreenLyrics = true;
  bool _translucentCoverArtUiMode = false;
  double _translucentCoverArtOpacity = 0.22;
  bool _rewindHomePopupEnabled = true;
  int _rewindPopupDismissedYear = 0;
  bool _smartLyricProviderSwitch = true;
  bool _argonManEnabled = true;
  final Set<String> _argonManSeenGuides = {};
  bool _pixelShiftEnabled = true;
  bool _holoDeckEnabled = true;
  bool _v3PermissionsPrompted = false;
  bool _batterySaverMode = false;
  bool _adaptivePlaylistThemes = true;
  bool _carModeAutoDetect = true;
  bool _carModeEnabled = false;
  bool _sleepTimerFadeEnabled = true;
  int _sleepTimerFadeDurationSec = 20;
  bool _funNotificationsEnabled = true;
  bool _tvModeEnabled = false;
  String _tvInterfaceMode = 'minimalist'; // 'minimalist' | 'editorial_studio'
  bool _tvModeChosen = false;
  String _tvKineticStyle = 'kinetic_stack'; // kinetic_stack | kinetic_stage_poster | kinetic_stage_metro | echo_wave | constellation_web | kinetic_type
  double _tvKineticIntensity = 0.72;
  int _tvIdleDelaySeconds = 120; // 0 (off), 60, 120, 300
  int _tvKineticFpsCap = 30; // 30 or 60
  bool _tvLargeText = false;
  bool _tvHighContrast = false;
  bool _legacyDiscordTokenWiped = false;
  Map<String, dynamic> _customPlaylistCovers = {};
  Map<String, dynamic> _argonIdentity = {
    'displayName': 'Argon Listener',
    'bio': 'Lossless & spatial sound explorer',
    'aesthetic': 'Obsidian Glass',
    'avatarPath': '',
    'favoriteGenres': <String>[],
  };

  // Providers Config
  String _subsonicUrl = 'http://127.0.0.1:4533';
  String _subsonicUser = '';
  String _subsonicPass = '';

  // Windows Desktop Widget Suite Config (Windows-only, opt-in)
  bool _desktopWidgetEnabled = false;
  bool _desktopWidgetVinylVisualizer = true;
  bool _desktopWidgetLyrics = true;
  bool _desktopWidgetNowPlayingHub = true;
  bool _desktopWidgetAlwaysOnTop = true;
  bool _desktopWidgetLocked = false;
  String _desktopWidgetStyle = 'neon_pink';
  int _desktopWidgetFps = 30;
  bool _desktopWidgetMotionBlur = true;
  String _desktopWidgetLyricsFont = 'Segoe UI';
  bool _desktopStageEnabled = false;
  String _desktopStageBackdrop = 'cover_art';
  double _desktopWidgetVinylScale = 1.25;
  double _desktopWidgetLyricsScale = 1.15;
  double _desktopWidgetHubScale = 1.05;
  int _desktopWidgetLyricsX = -1;
  int _desktopWidgetLyricsY = -1;
  int _desktopWidgetVinylX = -1;
  int _desktopWidgetVinylY = -1;
  int _desktopWidgetHubX = -1;
  int _desktopWidgetHubY = -1;

  // Persistence State
  static bool enablePersistenceTimer = !Platform.environment.containsKey('FLUTTER_TEST');
  bool _isLoaded = false;
  Timer? _saveTimer;
  File? _customSettingsFile;

  // GETTERS
  bool get lastFmEnabled => _lastFmEnabled;
  String get lastFmUsername => _lastFmUsername;
  String get lastFmSessionKey => _lastFmSessionKey;
  int get lastFmScrobblePercent => _lastFmScrobblePercent;
  String get listenTogetherRoomCode => _listenTogetherRoomCode;
  bool get listenTogetherActive => _listenTogetherActive;
  String get listenTogetherRelayUrl => _listenTogetherRelayUrl;
  String get phoneRemoteRelayUrl => _phoneRemoteRelayUrl;
  String get listenTogetherUsername => _listenTogetherUsername;
  bool get listenTogetherDiscordPresence => _listenTogetherDiscordPresence;
  bool get listenTogetherAutoNudge => _listenTogetherAutoNudge;
  int get listenTogetherMaxDriftMs => _listenTogetherMaxDriftMs;

  List<String> get sourcesOrder => List.unmodifiable(_sourcesOrder);
  List<String> get playbackProviderOrder => List.unmodifiable(_playbackProviderOrder);
  bool get jiosaavnEnabled => _jiosaavnEnabled;
  bool get localLibraryEnabled => _localLibraryEnabled;
  bool get subsonicEnabled => _subsonicEnabled;
  bool get youtubeEnabled => _youtubeEnabled;
  AudioQualityTier get wiFiQuality => _wiFiQuality;
  AudioQualityTier get cellularQuality => _cellularQuality;
  bool get dolbyAtmosEnabled => _dolbyAtmosEnabled;

  AudioQualityTier get downloadQuality => _downloadQuality;
  bool get downloadWifiOnly => _downloadWifiOnly;
  bool get smartDownloadsLikedSongs => _smartDownloadsLikedSongs;
  String? get customDownloadPath => _customDownloadPath;

  bool get preferMusicOnlyVersion => _preferMusicOnlyVersion;
  bool get youtubePremiumAudio => _youtubePremiumAudio;
  bool get outputPrecision32Bit => _outputPrecision32Bit;
  bool get preferUsbDac => _preferUsbDac;
  bool get bitPerfectEnabled => _bitPerfectEnabled;
  bool get predictiveCaching => _predictiveCaching;
  bool get preferLosslessCopy => _preferLosslessCopy;
  bool get losslessModulesEnabled => _losslessModulesEnabled;
  String get auddApiToken => _auddApiToken;
  String get recognitionEndpoint => _recognitionEndpoint;
  bool get loudnessNormalization => _loudnessNormalization;
  bool get disableOnSpeaker => _disableOnSpeaker;
  double get crossfadeDurationSec => _crossfadeDurationSec;
  String get automixLevel => _automixLevel;
  bool get skipSilence => _skipSilence;
  bool get spatialAudio => _spatialAudio;
  bool get eightDAudio => _eightDAudio;
  double get eightDAudioSpeedHz => _eightDAudioSpeedHz;
  double get volumeBoostDb => _volumeBoostDb;
  bool get reverbEnabled => _reverbEnabled;
  String get reverbPreset => _reverbPreset;
  double get reverbRoomSize => _reverbRoomSize;
  double get reverbDamping => _reverbDamping;
  double get reverbWetMix => _reverbWetMix;
  bool get karaokeModeEnabled => _karaokeModeEnabled;
  double get karaokeVocalCutStrength => _karaokeVocalCutStrength;
  bool get autoEqAutoDetect => _autoEqAutoDetect;
  bool get hideAiGeneratedSongs => _hideAiGeneratedSongs;
  String get userDisplayName => _userDisplayName;

  /// Friendly display name for user-created playlists ("Created by <name>").
  String get effectiveCreatorName {
    final display = _userDisplayName.trim();
    if (display.isNotEmpty) return display;
    final lt = _listenTogetherUsername.trim();
    if (lt.isNotEmpty && lt != 'Argon Listener') return lt;
    return 'You';
  }

  /// Normalizes legacy "Created via Argon Music" / "Created in Argon Music Library"
  /// descriptions into "Created by <userName>".
  String formatPlaylistCreatorDescription(String? rawDescription) {
    final trimmed = (rawDescription ?? '').trim();
    if (trimmed.isEmpty ||
        trimmed == 'Created via Argon Music' ||
        trimmed == 'Created in Argon Music Library' ||
        trimmed == 'Local Playlist' ||
        trimmed == 'Local Collection') {
      return 'Created by $effectiveCreatorName';
    }
    return trimmed;
  }
  bool get resumeOnLaunch => _resumeOnLaunch;
  bool get resumePlayingOnLaunch => _resumePlayingOnLaunch;
  Map<String, dynamic> get customShortcuts => _customShortcuts;
  bool get enableGlobalHotkeys => _enableGlobalHotkeys;
  bool get autoplay => _autoplay;
  bool get eqEnabled => _eqEnabled;
  List<double> get eqGains => List.unmodifiable(_eqGains);
  String get eqPreset => _eqPreset;
  double get bassGain => _bassGain;
  double get trebleGain => _trebleGain;
  double get audioBalance => _audioBalance;

  String get themeMode => _themeMode;
  String get accentColor => _accentColor;
  String get selectedDarkTheme => _selectedDarkTheme;
  String get selectedLightTheme => _selectedLightTheme;
  bool get useCustomAccent => _useCustomAccent;
  int? get customAccentColor => _customAccentColor;
  bool get velvetBackgroundAnimation => _velvetBackgroundAnimation;
  bool get goldParticleEffects => _goldParticleEffects;
  bool get royalDynamicAlbumGlow => _royalDynamicAlbumGlow;
  String get royalGlassIntensity => _royalGlassIntensity;
  String get royalAnimationIntensity => _royalAnimationIntensity;
  String get snowIntensity => _snowIntensity;
  bool get snowOnlyOnPlayerScreen => _snowOnlyOnPlayerScreen;
  List<String> get favoriteThemeIds => List.unmodifiable(_favoriteThemeIds);
  bool isFavoriteTheme(String themeId) => _favoriteThemeIds.contains(themeId);
  bool get autoThemeByTimeOfDay => _autoThemeByTimeOfDay;
  String? get activeCustomThemeId => _activeCustomThemeId;
  List<String> get customThemesJson => List.unmodifiable(_customThemesJson);

  bool isLightMode([BuildContext? context]) {
    if (_autoThemeByTimeOfDay) {
      final now = nowProviderOverrideForTest?.call() ?? DateTime.now();
      return now.hour >= 7 && now.hour < 19;
    }
    if (_themeMode == 'Light') return true;
    if (_themeMode == 'Dark') return false;
    if (context != null) {
      return MediaQuery.platformBrightnessOf(context) == Brightness.light;
    }
    return false;
  }

  ThemeMode get materialThemeMode {
    if (_autoThemeByTimeOfDay) {
      return isLightMode() ? ThemeMode.light : ThemeMode.dark;
    }
    if (_themeMode == 'Light') return ThemeMode.light;
    if (_themeMode == 'Dark') return ThemeMode.dark;
    return ThemeMode.system;
  }
  String get coverQuality => _coverQuality;
  bool get reduceTransparency => _reduceTransparency;
  bool get reduceMotion => _reduceMotion;
  String get scrollType => _scrollType;
  bool get isSnapShelfScroll => _scrollType == 'Snap';
  ScrollPhysics get scrollPhysics {
    switch (_scrollType) {
      case 'Clamping':
        return const AlwaysScrollableScrollPhysics(parent: ClampingScrollPhysics());
      case 'Snap':
        return const AlwaysScrollableScrollPhysics(
          parent: BouncingScrollPhysics(decelerationRate: ScrollDecelerationRate.fast),
        );
      case 'Bouncing':
      default:
        return const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics());
    }
  }
  bool get addonShazamEnabled => _addonShazamEnabled;
  bool get addonListenTogetherEnabled => _addonListenTogetherEnabled;
  bool get addonGeminiAiEnabled => _addonGeminiAiEnabled;
  bool get liquidGlass => _liquidGlass && !_reduceTransparency && !_highPerformanceMode && !_gamingMode;
  bool get motionBlur => _motionBlur && !_reduceMotion && !_highPerformanceMode && !_gamingMode;
  bool get highPerformanceMode => _highPerformanceMode || _gamingMode;
  bool get gamingMode => _gamingMode;
  bool get offlineMode => _offlineMode;
  bool get downloadsSourceEnabled => _downloadsSourceEnabled;
  bool get qobuzEnabled => _qobuzEnabled;
  String get qobuzAddonUrl => _qobuzAddonUrl;
  String get qobuzQuality => _qobuzQuality;
  bool get losslessOnlyOnWifi => _losslessOnlyOnWifi;
  bool get allowAlternativeSource => _allowAlternativeSource;
  String get progressBarStyle => _progressBarStyle;
  bool get tactile3dEnabled => _tactile3dEnabled && !_reduceMotion && !_gamingMode;
  bool get hapticsEnabled => _hapticsEnabled;
  bool get lyrics3dMode => _lyrics3dMode && !_gamingMode;
  bool get floatingMiniPlayerEnabled => _floatingMiniPlayerEnabled;
  bool get smartIslandEnabled => _smartIslandEnabled;
  bool get windowsSystemTrayEnabled => _windowsSystemTrayEnabled;
  String get playlistViewMode => _playlistViewMode;
  String get libraryPlaylistsLayout => _libraryPlaylistsLayout;
  bool get rts3dEnabled => _rts3dEnabled;
  bool get fullscreenCoverArt => _fullscreenCoverArt;
  bool get meshGradient => _meshGradient && !_gamingMode;
  bool get animatedCoverArt => _animatedCoverArt && !_gamingMode;
  bool get animatedArtCellular => _animatedArtCellular;
  bool get dynamicArtTheming => _dynamicArtTheming;
  double get dynamicArtIntensity => _dynamicArtIntensity;
  bool get statsForNerds => _statsForNerds;
  bool get syncedLyrics => _syncedLyrics;
  bool get blurUnfocusedLyrics => _blurUnfocusedLyrics;
  bool get openLyricsInFullscreenByDefault => _openLyricsInFullscreenByDefault;
  String get lyricsFontSize => _lyricsFontSize;
  String get lyricsAlignment => _lyricsAlignment;
  String get lyricsBackgroundStyle => _lyricsBackgroundStyle;
  bool get showLyricsTranslation => _showLyricsTranslation;
  int get defaultLyricsOffsetMs => _defaultLyricsOffsetMs;
  List<String> get lyricsSourcesOrder => List.unmodifiable(_lyricsSourcesOrder);
  Map<String, bool> get lyricsSourcesEnabled => Map.unmodifiable(_lyricsSourcesEnabled);
  String get translationLanguage => _translationLanguage;

  List<String> get libraryFolders => List.unmodifiable(_libraryFolders);
  bool get filterNonMusicAudio => _filterNonMusicAudio;

  String get cachedSongsFolder => _cachedSongsFolder;
  int get songCacheLimitMb => _songCacheLimitMb;

  bool get workOutGenres => _workOutGenres;

  bool get playNextOnSwipe => _playNextOnSwipe;
  bool get dontRepeatCurrentSession => _dontRepeatCurrentSession;
  bool get stopMusicOnCloseRecents => _stopMusicOnCloseRecents;
  bool get stopMusicOnAppClose => _stopMusicOnCloseRecents;
  void setStopMusicOnAppClose(bool val) => setStopMusicOnCloseRecents(val);
  bool get hideVolumeBar => _hideVolumeBar;
  bool get hideSongStatus => _hideSongStatus;
  bool get hideExplicitContent => _hideExplicitContent;
  bool get discordRichPresence => _discordRichPresence;
  bool get discordRpcHideDetails => _discordRpcHideDetails;
  bool get discordRpcHideWhilePaused => _discordRpcHideWhilePaused;
  bool get discordRpcShowWebsiteButton => _discordRpcShowWebsiteButton;
  String get discordCustomClientId => _discordCustomClientId;
  String get appLanguage => _appLanguage;

  String get subsonicUrl => _subsonicUrl;
  String get subsonicUser => _subsonicUser;
  String get subsonicPass => _subsonicPass;
  bool get hasCompletedOnboarding => _hasCompletedOnboarding;
  bool get hasAcceptedTerms => _hasAcceptedTerms;
  String get termsAcceptedVersion => _termsAcceptedVersion;
  List<String> get recentSearches => List.unmodifiable(_recentSearches);
  List<Map<String, dynamic>> get recentSearchHistory =>
      _recentSearchHistory.map((e) => Map<String, dynamic>.from(e)).toList(growable: false);
  Map<String, dynamic> get savedQueueState => Map.unmodifiable(_savedQueueState);
  bool get isLoaded => _isLoaded;

  String get geminiApiKey => _geminiApiKey;
  String get geminiModel => _geminiModel;
  bool get geminiAiDjEnabled => _geminiAiDjEnabled;
  bool get geminiInsightsEnabled => _geminiInsightsEnabled;
  bool get geminiPromptMixEnabled => _geminiPromptMixEnabled;

  bool get checkUpdatesAutomatically => _checkUpdatesAutomatically;
  String? get skippedUpdateVersion => _skippedUpdateVersion;
  DateTime? get lastUpdateCheckTime => _lastUpdateCheckTime;
  String get updateManifestUrl => _updateManifestUrl;

  bool get visualizerEnabled => _visualizerEnabled;
  String get visualizerSelectedPresetId => _visualizerSelectedPresetId;
  List<String> get visualizerCustomPresetsJson => List.unmodifiable(_visualizerCustomPresetsJson);
  bool get visualizerLyricsBackground => _visualizerLyricsBackground;
  bool get visualizerAdaptiveQuality => _visualizerAdaptiveQuality;
  bool get visualizerReduceMotion => _visualizerReduceMotion;

  // Headset Controls Getters
  bool get headsetMultiTapEnabled => _headsetMultiTapEnabled;
  bool get headsetPlayPauseEnabled => _headsetPlayPauseEnabled;
  bool get headsetNextEnabled => _headsetNextEnabled;
  bool get headsetPrevEnabled => _headsetPrevEnabled;
  bool get headsetPauseOnDisconnect => _headsetPauseOnDisconnect;

  // Minimalist Mode Getters
  bool get minimalistMode => _minimalistMode;
  bool get minimalistArtworkFocus => _minimalistArtworkFocus;
  bool get minimalistCompactPlayer => _minimalistCompactPlayer;
  bool get minimalistHideBadges => _minimalistHideBadges;
  bool get minimalistHairlineSurfaces => _minimalistHairlineSurfaces;
  bool get isMinimalistFocusPlayer => _minimalistMode && _minimalistArtworkFocus;
  bool get isMinimalistCompactBar => _minimalistMode && _minimalistCompactPlayer;
  bool get isMinimalistBadgesHidden => _minimalistMode && _minimalistHideBadges;
  bool get isMinimalistHairline => _minimalistMode && _minimalistHairlineSurfaces;

  // Windows Desktop Widget Getters
  bool get desktopWidgetEnabled => _desktopWidgetEnabled;
  bool get desktopWidgetVinylVisualizer => _desktopWidgetVinylVisualizer;
  bool get desktopWidgetLyrics => _desktopWidgetLyrics;
  bool get desktopWidgetNowPlayingHub => _desktopWidgetNowPlayingHub;
  bool get desktopWidgetAlwaysOnTop => _desktopWidgetAlwaysOnTop;
  bool get desktopWidgetLocked => _desktopWidgetLocked;
  String get desktopWidgetStyle => _desktopWidgetStyle;
  int get desktopWidgetFps => _desktopWidgetFps;
  double get desktopWidgetVinylScale => _desktopWidgetVinylScale;
  double get desktopWidgetLyricsScale => _desktopWidgetLyricsScale;
  double get desktopWidgetHubScale => _desktopWidgetHubScale;
  int get desktopWidgetLyricsX => _desktopWidgetLyricsX;
  int get desktopWidgetLyricsY => _desktopWidgetLyricsY;
  int get desktopWidgetVinylX => _desktopWidgetVinylX;
  int get desktopWidgetVinylY => _desktopWidgetVinylY;
  int get desktopWidgetHubX => _desktopWidgetHubX;
  int get desktopWidgetHubY => _desktopWidgetHubY;
  bool get tvModeEnabled => _tvModeEnabled;
  String get tvInterfaceMode => _tvInterfaceMode;
  bool get isTvEditorialMode => _tvInterfaceMode == 'editorial_studio';
  bool get tvModeChosen => _tvModeChosen;
  String get tvKineticStyle => _tvKineticStyle;
  double get tvKineticIntensity => _tvKineticIntensity;
  int get tvIdleDelaySeconds => _tvIdleDelaySeconds;
  int get tvKineticFpsCap => _tvKineticFpsCap;
  bool get tvLargeText => _tvLargeText;
  bool get tvHighContrast => _tvHighContrast;

  static const List<String> tvKineticStyles = [
    'kinetic_stack',
    'kinetic_stage_poster',
    'kinetic_stage_metro',
    'echo_wave',
    'constellation_web',
    'kinetic_type',
  ];

  void setTvModeEnabled(bool val) {
    if (_tvModeEnabled != val) {
      _tvModeEnabled = val;
      _notifyAndScheduleSave();
    }
  }

  void setTvInterfaceMode(String mode, {bool markChosen = true}) {
    final normalized = mode == 'editorial_studio' ? 'editorial_studio' : 'minimalist';
    bool changed = false;
    if (_tvInterfaceMode != normalized) {
      _tvInterfaceMode = normalized;
      changed = true;
    }
    if (markChosen && !_tvModeChosen) {
      _tvModeChosen = true;
      changed = true;
    }
    if (changed) _notifyAndScheduleSave();
  }

  void toggleTvInterfaceMode() {
    setTvInterfaceMode(
      _tvInterfaceMode == 'editorial_studio' ? 'minimalist' : 'editorial_studio',
      markChosen: true,
    );
  }

  void setTvModeChosen(bool val) {
    if (_tvModeChosen != val) {
      _tvModeChosen = val;
      _notifyAndScheduleSave();
    }
  }

  void setTvKineticStyle(String style) {
    final normalized = tvKineticStyles.contains(style) ? style : 'kinetic_stack';
    if (_tvKineticStyle != normalized) {
      _tvKineticStyle = normalized;
      _notifyAndScheduleSave();
    }
  }

  void cycleTvKineticStyle() {
    final idx = tvKineticStyles.indexOf(_tvKineticStyle);
    final next = tvKineticStyles[(idx + 1) % tvKineticStyles.length];
    setTvKineticStyle(next);
  }

  void setTvKineticIntensity(double value) {
    final clamped = value.clamp(0.2, 1.0);
    if ((_tvKineticIntensity - clamped).abs() > 0.001) {
      _tvKineticIntensity = clamped;
      _notifyAndScheduleSave();
    }
  }

  void setTvIdleDelaySeconds(int seconds) {
    final allowed = const [0, 30, 60, 120, 300];
    final normalized = allowed.contains(seconds) ? seconds : 120;
    if (_tvIdleDelaySeconds != normalized) {
      _tvIdleDelaySeconds = normalized;
      _notifyAndScheduleSave();
    }
  }

  void setTvKineticFpsCap(int fps) {
    final normalized = fps >= 60 ? 60 : 30;
    if (_tvKineticFpsCap != normalized) {
      _tvKineticFpsCap = normalized;
      _notifyAndScheduleSave();
    }
  }

  void setTvLargeText(bool val) {
    if (_tvLargeText != val) {
      _tvLargeText = val;
      _notifyAndScheduleSave();
    }
  }

  void setTvHighContrast(bool val) {
    if (_tvHighContrast != val) {
      _tvHighContrast = val;
      _notifyAndScheduleSave();
    }
  }

  void setDesktopWidgetEnabled(bool val) {
    if (_desktopWidgetEnabled != val) {
      _desktopWidgetEnabled = val;
      _notifyAndScheduleSave();
    }
  }

  void setDesktopWidgetVinylVisualizer(bool val) {
    if (_desktopWidgetVinylVisualizer != val) {
      _desktopWidgetVinylVisualizer = val;
      _notifyAndScheduleSave();
    }
  }

  void setDesktopWidgetLyrics(bool val) {
    if (_desktopWidgetLyrics != val) {
      _desktopWidgetLyrics = val;
      _notifyAndScheduleSave();
    }
  }

  void setDesktopWidgetNowPlayingHub(bool val) {
    if (_desktopWidgetNowPlayingHub != val) {
      _desktopWidgetNowPlayingHub = val;
      _notifyAndScheduleSave();
    }
  }

  void setDesktopWidgetAlwaysOnTop(bool val) {
    if (_desktopWidgetAlwaysOnTop != val) {
      _desktopWidgetAlwaysOnTop = val;
      _notifyAndScheduleSave();
    }
  }

  void setDesktopWidgetLocked(bool val) {
    if (_desktopWidgetLocked != val) {
      _desktopWidgetLocked = val;
      _notifyAndScheduleSave();
    }
  }

  void setDesktopWidgetStyle(String style) {
    if (_desktopWidgetStyle != style) {
      _desktopWidgetStyle = style;
      _notifyAndScheduleSave();
    }
  }

  void setDesktopWidgetFps(int fps) {
    final clamped = fps.clamp(15, 60);
    if (_desktopWidgetFps != clamped) {
      _desktopWidgetFps = clamped;
      _notifyAndScheduleSave();
    }
  }

  void setDesktopWidgetVinylScale(double scale) {
    final clamped = scale.clamp(0.7, 1.8);
    if ((_desktopWidgetVinylScale - clamped).abs() > 0.005) {
      _desktopWidgetVinylScale = clamped;
      _notifyAndScheduleSave();
    }
  }

  void setDesktopWidgetLyricsScale(double scale) {
    final clamped = scale.clamp(0.7, 1.8);
    if ((_desktopWidgetLyricsScale - clamped).abs() > 0.005) {
      _desktopWidgetLyricsScale = clamped;
      _notifyAndScheduleSave();
    }
  }

  void setDesktopWidgetHubScale(double scale) {
    final clamped = scale.clamp(0.7, 1.6);
    if ((_desktopWidgetHubScale - clamped).abs() > 0.005) {
      _desktopWidgetHubScale = clamped;
      _notifyAndScheduleSave();
    }
  }

  void setDesktopWidgetPresetScale(double vinyl, double lyrics, double hub) {
    _desktopWidgetVinylScale = vinyl.clamp(0.7, 1.8);
    _desktopWidgetLyricsScale = lyrics.clamp(0.7, 1.8);
    _desktopWidgetHubScale = hub.clamp(0.7, 1.6);
    _notifyAndScheduleSave();
  }

  void setDesktopWidgetPositions({
    int? lyricsX,
    int? lyricsY,
    int? vinylX,
    int? vinylY,
    int? hubX,
    int? hubY,
  }) {
    if (lyricsX != null) _desktopWidgetLyricsX = lyricsX;
    if (lyricsY != null) _desktopWidgetLyricsY = lyricsY;
    if (vinylX != null) _desktopWidgetVinylX = vinylX;
    if (vinylY != null) _desktopWidgetVinylY = vinylY;
    if (hubX != null) _desktopWidgetHubX = hubX;
    if (hubY != null) _desktopWidgetHubY = hubY;
    if (!enablePersistenceTimer) return;
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 300), () {
      saveToFile();
    });
  }

  void resetDesktopWidgetPositions() {
    _desktopWidgetLyricsX = -1;
    _desktopWidgetLyricsY = -1;
    _desktopWidgetVinylX = -1;
    _desktopWidgetVinylY = -1;
    _desktopWidgetHubX = -1;
    _desktopWidgetHubY = -1;
    _notifyAndScheduleSave();
  }

  // SETTERS WITH REACTIVE NOTIFICATION & DEBOUNCED PERSISTENCE

  void setCustomSettingsFile(File? file) {
    _customSettingsFile = file;
  }

  void setLastFmEnabled(bool val) {
    if (_lastFmEnabled != val) {
      _lastFmEnabled = val;
      _notifyAndScheduleSave();
    }
  }

  void setLastFmCredentials({required String username, required String sessionKey}) {
    _lastFmUsername = username;
    _lastFmSessionKey = sessionKey;
    _notifyAndScheduleSave();
  }

  void setLastFmScrobblePercent(int val) {
    if (_lastFmScrobblePercent != val) {
      _lastFmScrobblePercent = val.clamp(50, 100);
      _notifyAndScheduleSave();
    }
  }

  void setListenTogetherActive(bool val) {
    if (_listenTogetherActive != val) {
      _listenTogetherActive = val;
      _notifyAndScheduleSave();
    }
  }

  void setListenTogetherRoomCode(String code) {
    if (_listenTogetherRoomCode != code) {
      _listenTogetherRoomCode = code;
      _notifyAndScheduleSave();
    }
  }

  void regenerateRoomCode() {
    _listenTogetherRoomCode = generateUniqueRoomCode();
    _notifyAndScheduleSave();
  }

  void setListenTogetherRelayUrl(String url) {
    if (_listenTogetherRelayUrl != url) {
      _listenTogetherRelayUrl = url;
      _notifyAndScheduleSave();
    }
  }

  void setPhoneRemoteRelayUrl(String url) {
    final trimmed = url.trim();
    if (_phoneRemoteRelayUrl != trimmed) {
      _phoneRemoteRelayUrl = trimmed;
      _notifyAndScheduleSave();
    }
  }

  void setListenTogetherUsername(String name) {
    if (_listenTogetherUsername != name) {
      _listenTogetherUsername = name;
      _notifyAndScheduleSave();
    }
  }

  void setListenTogetherDiscordPresence(bool val) {
    if (_listenTogetherDiscordPresence != val) {
      _listenTogetherDiscordPresence = val;
      _notifyAndScheduleSave();
    }
  }

  void setListenTogetherAutoNudge(bool val) {
    if (_listenTogetherAutoNudge != val) {
      _listenTogetherAutoNudge = val;
      _notifyAndScheduleSave();
    }
  }

  void setListenTogetherMaxDriftMs(int val) {
    if (_listenTogetherMaxDriftMs != val) {
      _listenTogetherMaxDriftMs = val;
      _notifyAndScheduleSave();
    }
  }

  void setSourcesOrder(List<String> order) {
    _sourcesOrder = List.from(order);
    _notifyAndScheduleSave();
  }

  static String moduleProviderKey(String moduleId) => 'mod:$moduleId';

  List<String> effectivePlaybackProviderOrder(List<LosslessModuleSource> modules) {
    final validModKeys = modules.map((m) => moduleProviderKey(m.id)).toList();
    final customModKeys = modules.where((m) => !m.isBuiltIn).map((m) => moduleProviderKey(m.id)).toList();
    final knownKeys = <String>{
      'downloads',
      'local',
      ...validModKeys,
      'jiosaavn',
      'youtube',
    };

    final ordered = <String>[];
    for (final k in _playbackProviderOrder) {
      if (knownKeys.contains(k) && !ordered.contains(k)) {
        ordered.add(k);
      }
    }
    // Insert any newly added custom lossless addons right above Monochrome / built-ins
    for (final k in customModKeys) {
      if (!ordered.contains(k)) {
        final insertAt = ordered.indexWhere((e) => e.startsWith('mod:'));
        if (insertAt >= 0) {
          ordered.insert(insertAt, k);
        } else {
          ordered.insert(0, k);
        }
      }
    }
    for (final k in [
      'downloads',
      'local',
      ...validModKeys,
      'jiosaavn',
      'youtube',
    ]) {
      if (!ordered.contains(k)) {
        if (k == 'downloads') {
          ordered.insert(0, k);
        } else if (k == 'youtube') {
          ordered.add(k);
        } else if (k == 'mod:com.igameten10.qobuz') {
          final firstMod = ordered.indexWhere((e) => e.startsWith('mod:'));
          if (firstMod >= 0) {
            ordered.insert(firstMod, k);
          } else {
            final ytIdx = ordered.indexOf('youtube');
            ordered.insert(ytIdx >= 0 ? ytIdx : ordered.length, k);
          }
        } else {
          final ytIdx = ordered.indexOf('youtube');
          if (ytIdx >= 0) {
            ordered.insert(ytIdx, k);
          } else {
            ordered.add(k);
          }
        }
      }
    }
    // Keep standard fallback at the end if missing or explicitly ordered
    return ordered;
  }

  void setPlaybackProviderOrder(List<String> order, {bool markCustomized = true}) {
    _playbackProviderOrder = List<String>.from(order);
    if (markCustomized) {
      _playbackProviderOrderCustomized = true;
    }
    _notifyAndScheduleSave();
  }

  /// Applies the recommended Lossless priority order:
  /// Qobuz -> Monochrome -> Local -> Downloads -> JioSaavn -> YouTube -> remaining modules.
  void applyLosslessDefaultProviderOrder({bool force = false}) {
    if (!force && _playbackProviderOrderCustomized) return;
    _playbackProviderOrder = List<String>.from(losslessDefaultProviderOrder);
    _notifyAndScheduleSave();
  }

  void setJiosaavnEnabled(bool val) {
    if (_jiosaavnEnabled != val) {
      _jiosaavnEnabled = val;
      _notifyAndScheduleSave();
    }
  }

  String playbackProviderSummary(List<LosslessModuleSource> modules) {
    final modById = {for (final m in modules) m.id: m};
    final labels = <String>[];
    for (final key in effectivePlaybackProviderOrder(modules)) {
      if (key == 'downloads') {
        if (_downloadsSourceEnabled) labels.add('Downloads');
      } else if (key == 'local') {
        if (_localLibraryEnabled && _preferLosslessCopy && _losslessModulesEnabled) {
          labels.add('Local FLAC');
        }
      } else if (key.startsWith('mod:')) {
        final mod = modById[key.substring(4)];
        if (mod != null && mod.enabled && _losslessModulesEnabled) {
          if (mod.id == 'com.igameten10.qobuz') {
            labels.add('Qobuz FLAC');
          } else if (mod.id == 'org.monochrome.music') {
            labels.add('Monochrome');
          } else if (mod.id == 'in.kouzu.data.muzo') {
            labels.add('Muzo Data');
          } else if (mod.id == 'archive_org_flac') {
            labels.add('Archive FLAC');
          } else {
            labels.add(mod.name.split(' (').first);
          }
        }
      } else if (key == 'jiosaavn') {
        if (_jiosaavnEnabled) labels.add('JioSaavn');
      } else if (key == 'youtube') {
        labels.add('Standard Stream');
      }
    }
    return labels.isEmpty ? 'Standard Stream' : labels.join(' → ');
  }

  void setLocalLibraryEnabled(bool val) {
    if (_localLibraryEnabled != val) {
      _localLibraryEnabled = val;
      _notifyAndScheduleSave();
    }
  }

  void setSubsonicEnabled(bool val) {
    if (_subsonicEnabled != val) {
      _subsonicEnabled = val;
      _notifyAndScheduleSave();
    }
  }

  void setYouTubeEnabled(bool val) {
    if (_youtubeEnabled != val) {
      _youtubeEnabled = val;
      _notifyAndScheduleSave();
    }
  }

  void setWiFiQuality(AudioQualityTier tier) {
    if (_wiFiQuality != tier) {
      _wiFiQuality = tier;
      if (tier == AudioQualityTier.lossless && !_playbackProviderOrderCustomized) {
        _playbackProviderOrder = List<String>.from(losslessDefaultProviderOrder);
      }
      _notifyAndScheduleSave();
    }
  }

  void setCellularQuality(AudioQualityTier tier) {
    if (_cellularQuality != tier) {
      _cellularQuality = tier;
      if (tier == AudioQualityTier.lossless && !_playbackProviderOrderCustomized) {
        _playbackProviderOrder = List<String>.from(losslessDefaultProviderOrder);
      }
      _notifyAndScheduleSave();
    }
  }

  void setDolbyAtmosEnabled(bool val) {
    if (_dolbyAtmosEnabled != val) {
      _dolbyAtmosEnabled = val;
      _notifyAndScheduleSave();
    }
  }

  void setDownloadQuality(AudioQualityTier tier) {
    if (_downloadQuality != tier) {
      _downloadQuality = tier;
      _notifyAndScheduleSave();
    }
  }

  void setDownloadWifiOnly(bool val) {
    if (_downloadWifiOnly != val) {
      _downloadWifiOnly = val;
      _notifyAndScheduleSave();
    }
  }

  void setSmartDownloadsLikedSongs(bool val) {
    if (_smartDownloadsLikedSongs != val) {
      _smartDownloadsLikedSongs = val;
      _notifyAndScheduleSave();
    }
  }

  void setCustomDownloadPath(String? path) {
    if (_customDownloadPath != path) {
      _customDownloadPath = path;
      _notifyAndScheduleSave();
    }
  }

  void setPreferMusicOnlyVersion(bool val) {
    if (_preferMusicOnlyVersion != val) {
      _preferMusicOnlyVersion = val;
      _notifyAndScheduleSave();
    }
  }

  void setYoutubePremiumAudio(bool val) {
    if (_youtubePremiumAudio != val) {
      _youtubePremiumAudio = val;
      _notifyAndScheduleSave();
    }
  }

  void setOutputPrecision32Bit(bool val) {
    if (_outputPrecision32Bit != val) {
      _outputPrecision32Bit = val;
      _notifyAndScheduleSave();
    }
  }

  void setPreferUsbDac(bool val) {
    if (_preferUsbDac != val) {
      _preferUsbDac = val;
      _notifyAndScheduleSave();
    }
  }

  void setBitPerfect(bool val) {
    if (_bitPerfectEnabled != val) {
      _bitPerfectEnabled = val;
      _notifyAndScheduleSave();
    }
  }

  void setPredictiveCaching(bool val) {
    if (_predictiveCaching != val) {
      _predictiveCaching = val;
      _notifyAndScheduleSave();
    }
  }

  void setPreferLosslessCopy(bool val) {
    if (_preferLosslessCopy != val) {
      _preferLosslessCopy = val;
      _notifyAndScheduleSave();
    }
  }

  void setLosslessModulesEnabled(bool val) {
    if (_losslessModulesEnabled != val) {
      _losslessModulesEnabled = val;
      _notifyAndScheduleSave();
    }
  }

  void setAuddApiToken(String token) {
    final clean = token.trim();
    if (_auddApiToken != clean) {
      _auddApiToken = clean;
      _notifyAndScheduleSave();
    }
  }

  void setRecognitionEndpoint(String url) {
    final clean = url.trim();
    if (_recognitionEndpoint != clean) {
      _recognitionEndpoint = clean;
      _notifyAndScheduleSave();
    }
  }

  void setLoudnessNormalization(bool val) {
    if (_loudnessNormalization != val) {
      _loudnessNormalization = val;
      _notifyAndScheduleSave();
    }
  }

  void setVolumeBoostDb(double db) {
    final clamped = db.clamp(0.0, 6.0);
    if ((_volumeBoostDb - clamped).abs() > 0.01) {
      _volumeBoostDb = clamped;
      _notifyAndScheduleSave();
    }
  }

  void setReverb({
    required bool enabled,
    String? preset,
    double? roomSize,
    double? damping,
    double? wetMix,
  }) {
    _reverbEnabled = enabled;
    if (preset != null) _reverbPreset = preset;
    if (roomSize != null) _reverbRoomSize = roomSize.clamp(0.1, 1.0);
    if (damping != null) _reverbDamping = damping.clamp(0.0, 1.0);
    if (wetMix != null) _reverbWetMix = wetMix.clamp(0.0, 1.0);
    _notifyAndScheduleSave();
  }

  void applyReverbPreset(String preset) {
    switch (preset) {
      case 'Room':
        setReverb(enabled: true, preset: preset, roomSize: 0.35, damping: 0.55, wetMix: 0.22);
        break;
      case 'Studio':
        setReverb(enabled: true, preset: preset, roomSize: 0.50, damping: 0.45, wetMix: 0.28);
        break;
      case 'Concert Hall':
        setReverb(enabled: true, preset: preset, roomSize: 0.78, damping: 0.35, wetMix: 0.38);
        break;
      case 'Cathedral':
        setReverb(enabled: true, preset: preset, roomSize: 0.94, damping: 0.25, wetMix: 0.48);
        break;
      case 'Plate':
        setReverb(enabled: true, preset: preset, roomSize: 0.65, damping: 0.18, wetMix: 0.32);
        break;
      case 'Off':
      default:
        setReverb(enabled: false, preset: 'Off', roomSize: 0.50, damping: 0.40, wetMix: 0.0);
        break;
    }
  }

  void setKaraokeMode(bool enabled, {double? strength}) {
    _karaokeModeEnabled = enabled;
    if (strength != null) {
      _karaokeVocalCutStrength = strength.clamp(0.0, 1.0);
    }
    _notifyAndScheduleSave();
  }

  void setAutoEqAutoDetect(bool val) {
    if (_autoEqAutoDetect != val) {
      _autoEqAutoDetect = val;
      _notifyAndScheduleSave();
    }
  }

  void setHideAiGeneratedSongs(bool val) {
    if (_hideAiGeneratedSongs != val) {
      _hideAiGeneratedSongs = val;
      _notifyAndScheduleSave();
      if (enablePersistenceTimer) saveToFileSync();
    }
  }

  void setUserDisplayName(String name) {
    final clean = name.trim();
    if (_userDisplayName != clean) {
      _userDisplayName = clean;
      if (clean.isNotEmpty &&
          (_listenTogetherUsername.isEmpty || _listenTogetherUsername == 'Argon Listener')) {
        _listenTogetherUsername = clean;
      }
      _notifyAndScheduleSave();
      if (enablePersistenceTimer) saveToFileSync();
    }
  }

  void setDisableOnSpeaker(bool val) {
    if (_disableOnSpeaker != val) {
      _disableOnSpeaker = val;
      _notifyAndScheduleSave();
    }
  }

  void setCrossfadeDurationSec(double val) {
    if (_crossfadeDurationSec != val) {
      _crossfadeDurationSec = val.clamp(0.0, 12.0);
      _notifyAndScheduleSave();
    }
  }

  void setAutomixLevel(String level) {
    if (_automixLevel != level) {
      _automixLevel = level;
      _notifyAndScheduleSave();
    }
  }

  void setSkipSilence(bool val) {
    if (_skipSilence != val) {
      _skipSilence = val;
      _notifyAndScheduleSave();
    }
  }

  void setSpatialAudio(bool val) {
    if (_spatialAudio != val) {
      _spatialAudio = val;
      _notifyAndScheduleSave();
    }
  }

  void setEightDAudio(bool val) {
    if (_eightDAudio != val) {
      _eightDAudio = val;
      _notifyAndScheduleSave();
    }
  }

  void setEightDAudioSpeedHz(double val) {
    final clamped = val.clamp(0.04, 1.0);
    if ((_eightDAudioSpeedHz - clamped).abs() > 0.001) {
      _eightDAudioSpeedHz = clamped;
      _notifyAndScheduleSave();
    }
  }

  void setResumeOnLaunch(bool val) {
    if (_resumeOnLaunch != val) {
      _resumeOnLaunch = val;
      _notifyAndScheduleSave();
    }
  }

  void setResumePlayingOnLaunch(bool val) {
    if (_resumePlayingOnLaunch != val) {
      _resumePlayingOnLaunch = val;
      _notifyAndScheduleSave();
    }
  }

  void setCustomShortcuts(Map<String, dynamic> val) {
    _customShortcuts = Map<String, dynamic>.from(val);
    _notifyAndScheduleSave();
  }

  void setEnableGlobalHotkeys(bool val) {
    if (_enableGlobalHotkeys != val) {
      _enableGlobalHotkeys = val;
      _notifyAndScheduleSave();
    }
  }

  void setAutoplay(bool val) {
    if (_autoplay != val) {
      _autoplay = val;
      _notifyAndScheduleSave();
    }
  }

  void setEqEnabled(bool val) {
    if (_eqEnabled != val) {
      _eqEnabled = val;
      _notifyAndScheduleSave();
    }
  }

  void resetEq() {
    _eqPreset = 'Flat';
    for (int i = 0; i < 7; i++) {
      _eqGains[i] = 0.0;
    }
    _bassGain = 0.0;
    _trebleGain = 0.0;
    _audioBalance = 0.0;
    _notifyAndScheduleSave();
  }

  void setEqGain(int bandIndex, double gainDb) {
    if (bandIndex >= 0 && bandIndex < _eqGains.length) {
      if (_eqGains[bandIndex] != gainDb) {
        _eqGains[bandIndex] = gainDb.clamp(-12.0, 12.0);
        _eqPreset = 'Custom';
        _notifyAndScheduleSave();
      }
    }
  }

  void setEqPreset(String presetName) {
    final resolvedKey = eqPresets.containsKey(presetName)
        ? presetName
        : _legacyEqPresetAliases[presetName];
    if (resolvedKey != null && eqPresets.containsKey(resolvedKey)) {
      _eqPreset = presetName;
      final presetValues = eqPresets[resolvedKey]!;
      for (int i = 0; i < 7; i++) {
        _eqGains[i] = presetValues[i];
      }
      _notifyAndScheduleSave();
    }
  }

  void setBassGain(double val) {
    if (_bassGain != val) {
      _bassGain = val.clamp(-6.0, 6.0);
      _notifyAndScheduleSave();
    }
  }

  void setTrebleGain(double val) {
    if (_trebleGain != val) {
      _trebleGain = val.clamp(-6.0, 6.0);
      _notifyAndScheduleSave();
    }
  }

  void setAudioBalance(double val) {
    if (_audioBalance != val) {
      _audioBalance = val.clamp(-1.0, 1.0);
      _notifyAndScheduleSave();
    }
  }

  void setThemeMode(String mode) {
    bool changed = _themeMode != mode;
    _themeMode = mode;
    if (mode != 'System' && _autoThemeByTimeOfDay) {
      _autoThemeByTimeOfDay = false;
      changed = true;
    }
    if (changed) {
      _notifyAndScheduleSave();
      if (enablePersistenceTimer) saveToFileSync();
    }
  }

  void setSelectedDarkTheme(String val, {bool switchToDarkMode = false}) {
    final normalized = val == 'Christmas' ? 'Argon Festive' : val;
    bool changed = _selectedDarkTheme != normalized || _activeCustomThemeId != null;
    _selectedDarkTheme = normalized;
    _activeCustomThemeId = null;
    if (normalized == 'Dark (Gold)') {
      _accentColor = 'Gold';
    } else if (normalized == 'Dark (Ice-White)') {
      _accentColor = 'White';
    }
    if (switchToDarkMode) {
      if (_autoThemeByTimeOfDay) {
        _autoThemeByTimeOfDay = false;
        changed = true;
      }
      if (_themeMode != 'Dark') {
        _themeMode = 'Dark';
        changed = true;
      }
      if (_dynamicArtTheming) {
        _dynamicArtTheming = false;
        changed = true;
      }
      if (_useCustomAccent) {
        _useCustomAccent = false;
        changed = true;
      }
    }
    if (changed) {
      _notifyAndScheduleSave();
      if (enablePersistenceTimer) saveToFileSync();
    }
  }

  void setSelectedLightTheme(String val, {bool switchToLightMode = false}) {
    bool changed = _selectedLightTheme != val || _activeCustomThemeId != null;
    _selectedLightTheme = val;
    _activeCustomThemeId = null;
    if (switchToLightMode) {
      if (_autoThemeByTimeOfDay) {
        _autoThemeByTimeOfDay = false;
        changed = true;
      }
      if (_themeMode != 'Light') {
        _themeMode = 'Light';
        changed = true;
      }
      if (_dynamicArtTheming) {
        _dynamicArtTheming = false;
        changed = true;
      }
      if (_useCustomAccent) {
        _useCustomAccent = false;
        changed = true;
      }
    }
    if (changed) {
      _notifyAndScheduleSave();
      if (enablePersistenceTimer) saveToFileSync();
    }
  }

  void setSnowIntensity(String val) {
    if (['Off', 'Light', 'Medium', 'Heavy'].contains(val) && _snowIntensity != val) {
      _snowIntensity = val;
      _notifyAndScheduleSave();
      if (enablePersistenceTimer) saveToFileSync();
    }
  }

  void setSnowOnlyOnPlayerScreen(bool val) {
    if (_snowOnlyOnPlayerScreen != val) {
      _snowOnlyOnPlayerScreen = val;
      _notifyAndScheduleSave();
      if (enablePersistenceTimer) saveToFileSync();
    }
  }

  void toggleFavoriteTheme(String themeId) {
    if (_favoriteThemeIds.contains(themeId)) {
      _favoriteThemeIds.remove(themeId);
    } else {
      _favoriteThemeIds.add(themeId);
    }
    _notifyAndScheduleSave();
    if (enablePersistenceTimer) saveToFileSync();
  }

  void setAutoThemeByTimeOfDay(bool val) {
    if (_autoThemeByTimeOfDay != val) {
      _autoThemeByTimeOfDay = val;
      _notifyAndScheduleSave();
      if (enablePersistenceTimer) saveToFileSync();
    }
  }

  void setActiveCustomThemeId(String? id) {
    if (_activeCustomThemeId != id) {
      _activeCustomThemeId = id;
      _notifyAndScheduleSave();
      if (enablePersistenceTimer) saveToFileSync();
    }
  }

  void setCustomThemesJson(List<String> entries) {
    _customThemesJson = List<String>.from(entries);
    _notifyAndScheduleSave();
    if (enablePersistenceTimer) saveToFileSync();
  }

  void setUseCustomAccent(bool val) {
    if (_useCustomAccent != val) {
      _useCustomAccent = val;
      _notifyAndScheduleSave();
      if (enablePersistenceTimer) saveToFileSync();
    }
  }

  void setCustomAccentColor(int? val) {
    if (_customAccentColor != val) {
      _customAccentColor = val;
      _notifyAndScheduleSave();
      if (enablePersistenceTimer) saveToFileSync();
    }
  }

  void setVelvetBackgroundAnimation(bool val) {
    if (_velvetBackgroundAnimation != val) {
      _velvetBackgroundAnimation = val;
      _notifyAndScheduleSave();
    }
  }

  void setGoldParticleEffects(bool val) {
    if (_goldParticleEffects != val) {
      _goldParticleEffects = val;
      _notifyAndScheduleSave();
    }
  }

  void setRoyalDynamicAlbumGlow(bool val) {
    if (_royalDynamicAlbumGlow != val) {
      _royalDynamicAlbumGlow = val;
      _notifyAndScheduleSave();
    }
  }

  void setRoyalGlassIntensity(String val) {
    const allowed = ['Low', 'Medium', 'High'];
    final normalized = allowed.contains(val) ? val : 'Medium';
    if (_royalGlassIntensity != normalized) {
      _royalGlassIntensity = normalized;
      _notifyAndScheduleSave();
    }
  }

  void setRoyalAnimationIntensity(String val) {
    const allowed = ['Subtle', 'Normal'];
    final normalized = allowed.contains(val) ? val : 'Normal';
    if (_royalAnimationIntensity != normalized) {
      _royalAnimationIntensity = normalized;
      _notifyAndScheduleSave();
    }
  }

  void setAccentColor(String val) {
    if (_accentColor != val) {
      _accentColor = val;
      if (val == 'Gold') {
        _selectedDarkTheme = 'Dark (Gold)';
        _selectedLightTheme = 'White and Gold';
      } else if (val == 'White') {
        _selectedDarkTheme = 'Dark (Ice-White)';
      }
      _notifyAndScheduleSave();
      if (enablePersistenceTimer) saveToFileSync();
    }
  }

  void setCoverQuality(String quality) {
    if (_coverQuality != quality) {
      _coverQuality = quality;
      _notifyAndScheduleSave();
    }
  }

  void setLiquidGlass(bool val) {
    if (_liquidGlass != val) {
      _liquidGlass = val;
      _notifyAndScheduleSave();
    }
  }

  void setHighPerformanceMode(bool val) {
    if (_highPerformanceMode != val) {
      _highPerformanceMode = val;
      AppPerformanceManager.configurePerformanceLimits(gamingOverride: val || _gamingMode);
      _notifyAndScheduleSave();
    }
  }

  void setGamingMode(bool val) {
    if (_gamingMode != val) {
      _gamingMode = val;
      AppPerformanceManager.configurePerformanceLimits(gamingOverride: val || _highPerformanceMode);
      if (val) {
        AppPerformanceManager.trimImageCacheIfNeeded(aggressive: true);
      }
      _notifyAndScheduleSave();
    }
  }

  void setOfflineMode(bool val) {
    if (_offlineMode != val) {
      _offlineMode = val;
      _notifyAndScheduleSave();
    }
  }

  void setDownloadsSourceEnabled(bool val) {
    if (_downloadsSourceEnabled != val) {
      _downloadsSourceEnabled = val;
      _notifyAndScheduleSave();
    }
  }

  void setQobuzEnabled(bool val) {
    if (_qobuzEnabled != val) {
      _qobuzEnabled = val;
      LosslessModuleService.instance.setModuleEnabled('com.igameten10.qobuz', val);
      _notifyAndScheduleSave();
    }
  }

  void setQobuzAddonUrl(String url) {
    final clean = url.trim().isEmpty ? 'https://qbz-api.fly.dev' : url.trim();
    if (_qobuzAddonUrl != clean) {
      _qobuzAddonUrl = clean;
      _notifyAndScheduleSave();
    }
  }

  void setQobuzQuality(String quality) {
    const allowed = {'hi-res-24', 'hi-res', 'lossless', 'mp3'};
    final norm = allowed.contains(quality) ? quality : 'hi-res';
    if (_qobuzQuality != norm) {
      _qobuzQuality = norm;
      _notifyAndScheduleSave();
    }
  }

  void setLosslessOnlyOnWifi(bool val) {
    if (_losslessOnlyOnWifi != val) {
      _losslessOnlyOnWifi = val;
      _notifyAndScheduleSave();
    }
  }

  void setAllowAlternativeSource(bool val) {
    if (_allowAlternativeSource != val) {
      _allowAlternativeSource = val;
      _notifyAndScheduleSave();
    }
  }

  static const List<String> allowedProgressBarStyles = ['glow', 'wave', 'plain', 'squiggle'];

  void setProgressBarStyle(String style) {
    final norm = allowedProgressBarStyles.contains(style) ? style : 'glow';
    if (_progressBarStyle != norm) {
      _progressBarStyle = norm;
      _glowingProgressBar = norm == 'glow';
      _notifyAndScheduleSave();
    }
  }

  void setTactile3dEnabled(bool val) {
    if (_tactile3dEnabled != val) {
      _tactile3dEnabled = val;
      _notifyAndScheduleSave();
    }
  }

  void setHapticsEnabled(bool val) {
    if (_hapticsEnabled != val) {
      _hapticsEnabled = val;
      _notifyAndScheduleSave();
    }
  }

  void setLyrics3dMode(bool val) {
    if (_lyrics3dMode != val) {
      _lyrics3dMode = val;
      _notifyAndScheduleSave();
    }
  }

  void setFloatingMiniPlayerEnabled(bool val) {
    if (_floatingMiniPlayerEnabled != val) {
      _floatingMiniPlayerEnabled = val;
      _notifyAndScheduleSave();
    }
  }

  void setSmartIslandEnabled(bool val) {
    if (_smartIslandEnabled != val) {
      _smartIslandEnabled = val;
      _notifyAndScheduleSave();
    }
  }

  void setWindowsSystemTrayEnabled(bool val) {
    if (_windowsSystemTrayEnabled != val) {
      _windowsSystemTrayEnabled = val;
      _notifyAndScheduleSave();
    }
  }

  void setPlaylistViewMode(String mode) {
    final norm = (mode == 'cover_flow') ? 'cover_flow' : 'list';
    if (_playlistViewMode != norm) {
      _playlistViewMode = norm;
      _notifyAndScheduleSave();
    }
  }

  void setLibraryPlaylistsLayout(String layout) {
    final norm = (layout == 'tree') ? 'tree' : 'grid';
    if (_libraryPlaylistsLayout != norm) {
      _libraryPlaylistsLayout = norm;
      _notifyAndScheduleSave();
    }
  }

  void setRts3dEnabled(bool val) {
    if (_rts3dEnabled != val) {
      _rts3dEnabled = val;
      _notifyAndScheduleSave();
    }
  }

  void setReduceTransparency(bool val) {
    if (_reduceTransparency != val) {
      _reduceTransparency = val;
      _notifyAndScheduleSave();
    }
  }

  void setReduceMotion(bool val) {
    if (_reduceMotion != val) {
      _reduceMotion = val;
      _notifyAndScheduleSave();
    }
  }

  void setScrollType(String val) {
    if (_scrollType != val) {
      _scrollType = val;
      _notifyAndScheduleSave();
    }
  }

  void setAddonShazamEnabled(bool val) {
    if (_addonShazamEnabled != val) {
      _addonShazamEnabled = val;
      _notifyAndScheduleSave();
    }
  }

  void setAddonListenTogetherEnabled(bool val) {
    if (_addonListenTogetherEnabled != val) {
      _addonListenTogetherEnabled = val;
      _notifyAndScheduleSave();
    }
  }

  void setAddonGeminiAiEnabled(bool val) {
    if (_addonGeminiAiEnabled != val) {
      _addonGeminiAiEnabled = val;
      _notifyAndScheduleSave();
    }
  }

  void persistExternalAddons() {
    _notifyAndScheduleSave();
    if (enablePersistenceTimer) saveToFileSync();
  }

  void setMotionBlur(bool val) {
    if (_motionBlur != val) {
      _motionBlur = val;
      _notifyAndScheduleSave();
    }
  }

  void setFullscreenCoverArt(bool val) {
    if (_fullscreenCoverArt != val) {
      _fullscreenCoverArt = val;
      _notifyAndScheduleSave();
    }
  }

  void setMeshGradient(bool val) {
    if (_meshGradient != val) {
      _meshGradient = val;
      _notifyAndScheduleSave();
    }
  }

  void setAnimatedCoverArt(bool val) {
    if (_animatedCoverArt != val) {
      _animatedCoverArt = val;
      _notifyAndScheduleSave();
    }
  }

  void setAnimatedArtCellular(bool val) {
    if (_animatedArtCellular != val) {
      _animatedArtCellular = val;
      _notifyAndScheduleSave();
    }
  }

  void setDynamicArtTheming(bool val) {
    if (_dynamicArtTheming != val) {
      _dynamicArtTheming = val;
      _notifyAndScheduleSave();
    }
  }

  void setDynamicArtIntensity(double val) {
    if (_dynamicArtIntensity != val) {
      _dynamicArtIntensity = val.clamp(0.0, 1.0);
      _notifyAndScheduleSave();
    }
  }

  void setStatsForNerds(bool val) {
    if (_statsForNerds != val) {
      _statsForNerds = val;
      _notifyAndScheduleSave();
    }
  }

  void setSyncedLyrics(bool val) {
    if (_syncedLyrics != val) {
      _syncedLyrics = val;
      _notifyAndScheduleSave();
    }
  }

  void setBlurUnfocusedLyrics(bool val) {
    if (_blurUnfocusedLyrics != val) {
      _blurUnfocusedLyrics = val;
      _notifyAndScheduleSave();
    }
  }

  void setOpenLyricsInFullscreenByDefault(bool val) {
    if (_openLyricsInFullscreenByDefault != val) {
      _openLyricsInFullscreenByDefault = val;
      _notifyAndScheduleSave();
    }
  }

  void setLyricsFontSize(String size) {
    if (['Small', 'Medium', 'Large', 'Extra Large'].contains(size) &&
        _lyricsFontSize != size) {
      _lyricsFontSize = size;
      _notifyAndScheduleSave();
    }
  }

  void setLyricsAlignment(String alignment) {
    if (['Left', 'Centre', 'Center'].contains(alignment)) {
      final norm = alignment == 'Center' ? 'Centre' : alignment;
      if (_lyricsAlignment != norm) {
        _lyricsAlignment = norm;
        _notifyAndScheduleSave();
      }
    }
  }

  void setLyricsBackgroundStyle(String style) {
    if (['Album Gradient', 'Visualizer', 'Minimal Theme'].contains(style) &&
        _lyricsBackgroundStyle != style) {
      _lyricsBackgroundStyle = style;
      _visualizerLyricsBackground = style == 'Visualizer';
      _notifyAndScheduleSave();
    }
  }

  void setShowLyricsTranslation(bool val) {
    if (_showLyricsTranslation != val) {
      _showLyricsTranslation = val;
      _notifyAndScheduleSave();
    }
  }

  void setDefaultLyricsOffsetMs(int offsetMs) {
    final clamped = offsetMs.clamp(-5000, 5000);
    if (_defaultLyricsOffsetMs != clamped) {
      _defaultLyricsOffsetMs = clamped;
      _notifyAndScheduleSave();
    }
  }

  void setLyricsSourcesOrder(List<String> order) {
    _lyricsSourcesOrder = List.from(order);
    _notifyAndScheduleSave();
  }

  void setLyricsSourceEnabled(String sourceName, bool enabled) {
    _lyricsSourcesEnabled[sourceName] = enabled;
    _notifyAndScheduleSave();
  }

  void setTranslationLanguage(String lang) {
    if (_translationLanguage != lang) {
      _translationLanguage = lang;
      _notifyAndScheduleSave();
    }
  }

  void addLibraryFolder(String folder) {
    final clean = folder.trim();
    if (clean.isEmpty) return;
    final normClean = p.normalize(clean);
    if (!_libraryFolders.any((f) => p.normalize(f) == normClean)) {
      _libraryFolders.add(normClean);
      _notifyAndScheduleSave();
      if (enablePersistenceTimer) {
        saveToFileSync();
        unawaited(saveToFile());
      }
    }
  }

  void removeLibraryFolder(String folder) {
    final norm = p.normalize(folder.trim());
    final before = _libraryFolders.length;
    _libraryFolders.removeWhere((f) => p.normalize(f) == norm || f == folder);
    if (_libraryFolders.length != before) {
      _notifyAndScheduleSave();
      if (enablePersistenceTimer) {
        saveToFileSync();
        unawaited(saveToFile());
      }
    }
  }

  void setFilterNonMusicAudio(bool val) {
    if (_filterNonMusicAudio != val) {
      _filterNonMusicAudio = val;
      _notifyAndScheduleSave();
    }
  }

  void setSongCacheLimitMb(int val) {
    if (_songCacheLimitMb != val) {
      _songCacheLimitMb = val;
      _notifyAndScheduleSave();
    }
  }

  void setWorkOutGenres(bool val) {
    if (_workOutGenres != val) {
      _workOutGenres = val;
      _notifyAndScheduleSave();
    }
  }

  void setPlayNextOnSwipe(bool val) {
    if (_playNextOnSwipe != val) {
      _playNextOnSwipe = val;
      _notifyAndScheduleSave();
    }
  }

  void setDontRepeatCurrentSession(bool val) {
    if (_dontRepeatCurrentSession != val) {
      _dontRepeatCurrentSession = val;
      _notifyAndScheduleSave();
    }
  }

  void setStopMusicOnCloseRecents(bool val) {
    if (_stopMusicOnCloseRecents != val) {
      _stopMusicOnCloseRecents = val;
      _notifyAndScheduleSave();
    }
  }

  void setHideVolumeBar(bool val) {
    if (_hideVolumeBar != val) {
      _hideVolumeBar = val;
      _notifyAndScheduleSave();
    }
  }

  void setHideSongStatus(bool val) {
    if (_hideSongStatus != val) {
      _hideSongStatus = val;
      _notifyAndScheduleSave();
    }
  }

  void setHideExplicitContent(bool val) {
    if (_hideExplicitContent != val) {
      _hideExplicitContent = val;
      _notifyAndScheduleSave();
    }
  }

  void setDiscordRichPresence(bool val) {
    if (_discordRichPresence != val) {
      _discordRichPresence = val;
      _notifyAndScheduleSave();
    }
  }

  void setDiscordRpcHideDetails(bool val) {
    if (_discordRpcHideDetails != val) {
      _discordRpcHideDetails = val;
      _notifyAndScheduleSave();
    }
  }

  void setDiscordRpcHideWhilePaused(bool val) {
    if (_discordRpcHideWhilePaused != val) {
      _discordRpcHideWhilePaused = val;
      _notifyAndScheduleSave();
    }
  }

  void setDiscordRpcShowWebsiteButton(bool val) {
    if (_discordRpcShowWebsiteButton != val) {
      _discordRpcShowWebsiteButton = val;
      _notifyAndScheduleSave();
    }
  }

  void setDiscordCustomClientId(String val) {
    final trimmed = val.trim();
    if (_discordCustomClientId != trimmed) {
      _discordCustomClientId = trimmed;
      _notifyAndScheduleSave();
    }
  }

  void setAppLanguage(String lang) {
    if (_appLanguage != lang) {
      _appLanguage = lang;
      _notifyAndScheduleSave();
    }
  }

  void updateSubsonicConfig({required String url, required String user, required String pass}) {
    _subsonicUrl = url;
    _subsonicUser = user;
    _subsonicPass = pass;
    _notifyAndScheduleSave();
  }

  void setHasCompletedOnboarding(bool val) {
    if (_hasCompletedOnboarding != val) {
      _hasCompletedOnboarding = val;
      _notifyAndScheduleSave();
    }
  }

  void setHasAcceptedTerms(bool val, {String version = '3.9.30'}) {
    final nextVersion = val ? version : '';
    if (_hasAcceptedTerms != val || _termsAcceptedVersion != nextVersion) {
      _hasAcceptedTerms = val;
      _termsAcceptedVersion = nextVersion;
      if (enablePersistenceTimer) {
        saveToFileSync();
      }
      _notifyAndScheduleSave();
    }
  }

  void addRecentSearch(String query) {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return;
    _recentSearches.remove(trimmed);
    _recentSearches.insert(0, trimmed);
    if (_recentSearches.length > 10) {
      _recentSearches.removeLast();
    }
    _recentSearchHistory.removeWhere(
      (e) => (e['title']?.toString().toLowerCase() ?? '') == trimmed.toLowerCase() &&
          (e['kind']?.toString() ?? 'query') == 'query',
    );
    _recentSearchHistory.insert(0, {
      'title': trimmed,
      'subtitle': 'Search query',
      'coverUrl': '',
      'kind': 'query',
      'id': '',
      'query': trimmed,
    });
    if (_recentSearchHistory.length > 15) {
      _recentSearchHistory.removeLast();
    }
    _notifyAndScheduleSave();
  }

  void addRecentSearchEntry({
    required String title,
    String subtitle = '',
    String coverUrl = '',
    String kind = 'song',
    String id = '',
    String? query,
  }) {
    final cleanTitle = title.trim();
    if (cleanTitle.isEmpty) return;
    _recentSearchHistory.removeWhere((e) {
      if (id.isNotEmpty && e['id'] == id && e['kind'] == kind) return true;
      return (e['title']?.toString().toLowerCase() ?? '') == cleanTitle.toLowerCase() &&
          (e['kind']?.toString() ?? '') == kind;
    });
    _recentSearchHistory.insert(0, {
      'title': cleanTitle,
      'subtitle': subtitle.trim(),
      'coverUrl': coverUrl.trim(),
      'kind': kind,
      'id': id,
      'query': (query ?? cleanTitle).trim(),
    });
    if (_recentSearchHistory.length > 15) {
      _recentSearchHistory.removeLast();
    }
    _recentSearches.remove(cleanTitle);
    _recentSearches.insert(0, cleanTitle);
    if (_recentSearches.length > 10) {
      _recentSearches.removeLast();
    }
    _notifyAndScheduleSave();
  }

  void removeRecentSearch(String query) {
    bool changed = _recentSearches.remove(query);
    final before = _recentSearchHistory.length;
    _recentSearchHistory.removeWhere(
      (e) => e['title'] == query || e['query'] == query,
    );
    if (_recentSearchHistory.length != before) changed = true;
    if (changed) {
      _notifyAndScheduleSave();
    }
  }

  void removeRecentSearchEntryAt(int index) {
    if (index < 0 || index >= _recentSearchHistory.length) return;
    final removed = _recentSearchHistory.removeAt(index);
    final t = removed['title']?.toString();
    if (t != null) _recentSearches.remove(t);
    _notifyAndScheduleSave();
  }

  void clearRecentSearches() {
    if (_recentSearches.isNotEmpty || _recentSearchHistory.isNotEmpty) {
      _recentSearches.clear();
      _recentSearchHistory.clear();
      _notifyAndScheduleSave();
    }
  }

  void setSavedQueueState(Map<String, dynamic> state) {
    _savedQueueState = Map<String, dynamic>.from(state);
    _notifyAndScheduleSave();
  }

  void setGeminiApiKey(String key) {
    final trimmed = key.trim();
    if (_geminiApiKey != trimmed) {
      _geminiApiKey = trimmed;
      _notifyAndScheduleSave();
    }
  }

  void setGeminiModel(String model) {
    final trimmed = model.trim();
    if (_geminiModel != trimmed && trimmed.isNotEmpty) {
      _geminiModel = trimmed;
      _notifyAndScheduleSave();
    }
  }

  void setGeminiAiDjEnabled(bool val) {
    if (_geminiAiDjEnabled != val) {
      _geminiAiDjEnabled = val;
      _notifyAndScheduleSave();
    }
  }

  void setGeminiInsightsEnabled(bool val) {
    if (_geminiInsightsEnabled != val) {
      _geminiInsightsEnabled = val;
      _notifyAndScheduleSave();
    }
  }

  void setGeminiPromptMixEnabled(bool val) {
    if (_geminiPromptMixEnabled != val) {
      _geminiPromptMixEnabled = val;
      _notifyAndScheduleSave();
    }
  }

  void setCheckUpdatesAutomatically(bool val) {
    if (_checkUpdatesAutomatically != val) {
      _checkUpdatesAutomatically = val;
      _notifyAndScheduleSave();
    }
  }

  void setSkippedUpdateVersion(String? ver) {
    if (_skippedUpdateVersion != ver) {
      _skippedUpdateVersion = ver;
      _notifyAndScheduleSave();
    }
  }

  void setLastUpdateCheckTime(DateTime? time) {
    if (_lastUpdateCheckTime != time) {
      _lastUpdateCheckTime = time;
      _notifyAndScheduleSave();
    }
  }

  void setUpdateManifestUrl(String url) {
    final trimmed = url.trim();
    if (_updateManifestUrl != trimmed && trimmed.isNotEmpty) {
      _updateManifestUrl = trimmed;
      _notifyAndScheduleSave();
    }
  }

  void setVisualizerEnabled(bool val) {
    if (_visualizerEnabled != val) {
      _visualizerEnabled = val;
      _notifyAndScheduleSave();
    }
  }

  void setVisualizerSelectedPresetId(String id) {
    if (_visualizerSelectedPresetId != id) {
      _visualizerSelectedPresetId = id;
      _notifyAndScheduleSave();
    }
  }

  void setVisualizerCustomPresetsJson(List<String> list) {
    _visualizerCustomPresetsJson = List<String>.from(list);
    _notifyAndScheduleSave();
  }

  void setVisualizerLyricsBackground(bool val) {
    if (_visualizerLyricsBackground != val) {
      _visualizerLyricsBackground = val;
      _notifyAndScheduleSave();
    }
  }

  void setVisualizerAdaptiveQuality(bool val) {
    if (_visualizerAdaptiveQuality != val) {
      _visualizerAdaptiveQuality = val;
      _notifyAndScheduleSave();
    }
  }

  void setVisualizerReduceMotion(bool val) {
    if (_visualizerReduceMotion != val) {
      _visualizerReduceMotion = val;
      _notifyAndScheduleSave();
    }
  }

  // PERSISTENCE IMPLEMENTATION

  void cancelPendingSave() {
    _saveTimer?.cancel();
    _saveTimer = null;
  }

  void setHeadsetMultiTapEnabled(bool val) {
    if (_headsetMultiTapEnabled != val) {
      _headsetMultiTapEnabled = val;
      _notifyAndScheduleSave();
    }
  }

  void setHeadsetPlayPauseEnabled(bool val) {
    if (_headsetPlayPauseEnabled != val) {
      _headsetPlayPauseEnabled = val;
      _notifyAndScheduleSave();
    }
  }

  void setHeadsetNextEnabled(bool val) {
    if (_headsetNextEnabled != val) {
      _headsetNextEnabled = val;
      _notifyAndScheduleSave();
    }
  }

  void setHeadsetPrevEnabled(bool val) {
    if (_headsetPrevEnabled != val) {
      _headsetPrevEnabled = val;
      _notifyAndScheduleSave();
    }
  }

  void setHeadsetPauseOnDisconnect(bool val) {
    if (_headsetPauseOnDisconnect != val) {
      _headsetPauseOnDisconnect = val;
      _notifyAndScheduleSave();
    }
  }

  void setMinimalistMode(bool val) {
    if (_minimalistMode != val) {
      _minimalistMode = val;
      if (val) {
        _editorialStudioMode = false;
        _blockyUiMode = false;
        _cinematicFocusMode = false;
      }
      _notifyAndScheduleSave();
    }
  }

  void setMinimalistArtworkFocus(bool val) {
    if (_minimalistArtworkFocus != val) {
      _minimalistArtworkFocus = val;
      _notifyAndScheduleSave();
    }
  }

  void setMinimalistCompactPlayer(bool val) {
    if (_minimalistCompactPlayer != val) {
      _minimalistCompactPlayer = val;
      _notifyAndScheduleSave();
    }
  }

  void setMinimalistHideBadges(bool val) {
    if (_minimalistHideBadges != val) {
      _minimalistHideBadges = val;
      _notifyAndScheduleSave();
    }
  }

  void setMinimalistHairlineSurfaces(bool val) {
    if (_minimalistHairlineSurfaces != val) {
      _minimalistHairlineSurfaces = val;
      _notifyAndScheduleSave();
    }
  }

  // v3.0 Getters & Setters
  bool get cinematicFocusMode => _cinematicFocusMode;
  bool get elementBlurEnabled => _elementBlurEnabled;
  double get animationSpeedScale => _animationSpeedScale;
  int get lyricsAnimationStyle => _lyricsAnimationStyle;
  String get swipeRightAction => _swipeRightAction;
  String get swipeLeftAction => _swipeLeftAction;

  void setElementBlurEnabled(bool val) {
    if (_elementBlurEnabled != val) {
      _elementBlurEnabled = val;
      _notifyAndScheduleSave();
    }
  }

  void setAnimationSpeedScale(double val) {
    final clamped = val.clamp(0.5, 2.0);
    if ((_animationSpeedScale - clamped).abs() > 0.01) {
      _animationSpeedScale = clamped;
      _notifyAndScheduleSave();
    }
  }

  void setLyricsAnimationStyle(int style) {
    final clamped = style.clamp(1, 3);
    if (_lyricsAnimationStyle != clamped) {
      _lyricsAnimationStyle = clamped;
      _notifyAndScheduleSave();
    }
  }

  void setSwipeRightAction(String action) {
    if (_swipeRightAction != action) {
      _swipeRightAction = action;
      _notifyAndScheduleSave();
    }
  }

  void setSwipeLeftAction(String action) {
    if (_swipeLeftAction != action) {
      _swipeLeftAction = action;
      _notifyAndScheduleSave();
    }
  }

  String get nowPlayingStyle => _nowPlayingStyle;
  String get cinematicThemeId => _cinematicThemeId;
  bool get cinematicTranslucentCover => _cinematicTranslucentCover;
  double get cinematicCoverOpacity => _cinematicCoverOpacity;
  bool get cinematicShowLyrics => _cinematicShowLyrics;
  bool get editorialStudioMode => _editorialStudioMode;
  String get preferredAudioDeviceId => _preferredAudioDeviceId;
  bool get switchAudioDeviceBetweenSongs => _switchAudioDeviceBetweenSongs;
  bool get glowingProgressBar => _glowingProgressBar;
  bool get blockyUiMode => _blockyUiMode;
  /// Semantic alias for the Apple Fluid Fluid UI style across Home, Search, Explore, Library, and navigation shells.
  bool get fluidUiMode => _blockyUiMode;
  void setFluidUiMode(bool val) => setBlockyUiMode(val);
  bool get appleFluidUiMode => _blockyUiMode;
  void setAppleFluidUiMode(bool val) => setBlockyUiMode(val);
  String get constellationStyle => _constellationStyle;
  String get constellationPalette => _constellationPalette;
  int get ambientEdgeGlowColor => _ambientEdgeGlowColor;
  double get ambientEdgeGlowIntensity => _ambientEdgeGlowIntensity;
  double get ambientEdgeGlowThickness => _ambientEdgeGlowThickness;
  bool get ambientEdgeDynamicColor => _ambientEdgeDynamicColor;
  bool get ambientInlineLyricIcons => _ambientInlineLyricIcons;
  bool get amoledBlackMode => _amoledBlackMode;
  String get lyricsEffect => _lyricsEffect;
  String get lyricsFontFamily => _lyricsFontFamily;
  int? get lyricsCustomColor => _lyricsCustomColor;
  int? get lyricsHighlightColor => _lyricsHighlightColor;
  List<String> get customPlayerButtons => List.unmodifiable(_customPlayerButtons);
  String? get quickAddPlaylistId => _quickAddPlaylistId;
  String? get quickAddPlaylistName => _quickAddPlaylistName;

  void setAmbientEdgeGlowColor(int argb) {
    if (_ambientEdgeGlowColor != argb) {
      _ambientEdgeGlowColor = argb;
      _notifyAndScheduleSave();
    }
  }

  void setAmbientEdgeGlowIntensity(double val) {
    final c = val.clamp(0.15, 1.0);
    if ((_ambientEdgeGlowIntensity - c).abs() > 0.005) {
      _ambientEdgeGlowIntensity = c;
      _notifyAndScheduleSave();
    }
  }

  void setAmbientEdgeGlowThickness(double val) {
    final c = val.clamp(4.0, 28.0);
    if ((_ambientEdgeGlowThickness - c).abs() > 0.1) {
      _ambientEdgeGlowThickness = c;
      _notifyAndScheduleSave();
    }
  }

  void setAmbientEdgeDynamicColor(bool val) {
    if (_ambientEdgeDynamicColor != val) {
      _ambientEdgeDynamicColor = val;
      _notifyAndScheduleSave();
    }
  }

  void setAmbientInlineLyricIcons(bool val) {
    if (_ambientInlineLyricIcons != val) {
      _ambientInlineLyricIcons = val;
      _notifyAndScheduleSave();
    }
  }

  void setAmoledBlackMode(bool val) {
    if (_amoledBlackMode != val) {
      _amoledBlackMode = val;
      _notifyAndScheduleSave();
    }
  }

  void setLyricsEffect(String val) {
    if (_lyricsEffect != val) {
      _lyricsEffect = val;
      _notifyAndScheduleSave();
    }
  }

  void setLyricsFontFamily(String val) {
    if (_lyricsFontFamily != val) {
      _lyricsFontFamily = val;
      _notifyAndScheduleSave();
    }
  }

  void setLyricsCustomColor(int? argb) {
    if (_lyricsCustomColor != argb) {
      _lyricsCustomColor = argb;
      _notifyAndScheduleSave();
    }
  }

  void setLyricsHighlightColor(int? argb) {
    if (_lyricsHighlightColor != argb) {
      _lyricsHighlightColor = argb;
      _notifyAndScheduleSave();
    }
  }

  void setCustomPlayerButtons(List<String> buttons) {
    _customPlayerButtons = List<String>.from(buttons);
    _notifyAndScheduleSave();
  }

  void setQuickAddPlaylist(String? id, String? name) {
    _quickAddPlaylistId = id;
    _quickAddPlaylistName = name;
    _notifyAndScheduleSave();
  }
  bool get constellationMotionBlur => _constellationMotionBlur;
  double get desktopStageScale => _desktopStageScale;
  bool get constellationShowQuote => _constellationShowQuote;
  bool get constellationGlowBorder => _constellationGlowBorder;
  String get constellationQuote => _constellationQuote;
  int get constellationAutoLockMinutes => _constellationAutoLockMinutes;
  bool get windowsLockScreenLyrics => _windowsLockScreenLyrics;
  bool get translucentCoverArtUiMode => _translucentCoverArtUiMode;
  double get translucentCoverArtOpacity => _translucentCoverArtOpacity;
  bool get rewindHomePopupEnabled => _rewindHomePopupEnabled;
  int get rewindPopupDismissedYear => _rewindPopupDismissedYear;
  bool get smartLyricProviderSwitch => _smartLyricProviderSwitch;
  bool get argonManEnabled => _argonManEnabled;
  Set<String> get argonManSeenGuides => Set<String>.unmodifiable(_argonManSeenGuides);
  bool get desktopWidgetMotionBlur => _desktopWidgetMotionBlur;
  String get desktopWidgetLyricsFont => _desktopWidgetLyricsFont;
  bool get desktopStageEnabled => _desktopStageEnabled;
  String get desktopStageBackdrop => _desktopStageBackdrop;

  bool get sonicBoomEnabled => _sonicBoomEnabled;
  String get musicVideoLyricsPosition => _musicVideoLyricsPosition;
  bool get windowsTaskbarMiniPlayerEnabled => _windowsTaskbarMiniPlayerEnabled;
  String get windowsTaskbarMiniPlayerPosition => _windowsTaskbarMiniPlayerPosition;
  double get windowsTaskbarMiniPlayerX => _windowsTaskbarMiniPlayerX;

  void setSonicBoomEnabled(bool val) {
    if (_sonicBoomEnabled != val) {
      _sonicBoomEnabled = val;
      _notifyAndScheduleSave();
    }
  }

  static const List<String> allowedMvLyricsPositions = ['right', 'left', 'bottom', 'off'];
  void setMusicVideoLyricsPosition(String pos) {
    final norm = allowedMvLyricsPositions.contains(pos) ? pos : 'right';
    if (_musicVideoLyricsPosition != norm) {
      _musicVideoLyricsPosition = norm;
      _notifyAndScheduleSave();
    }
  }

  void setWindowsTaskbarMiniPlayerEnabled(bool val) {
    if (_windowsTaskbarMiniPlayerEnabled != val) {
      _windowsTaskbarMiniPlayerEnabled = val;
      _notifyAndScheduleSave();
    }
  }

  static const List<String> allowedTaskbarPositions = ['left', 'center', 'right', 'custom'];
  void setWindowsTaskbarMiniPlayerPosition(String pos) {
    final norm = allowedTaskbarPositions.contains(pos) ? pos : 'right';
    if (_windowsTaskbarMiniPlayerPosition != norm) {
      _windowsTaskbarMiniPlayerPosition = norm;
      _notifyAndScheduleSave();
    }
  }

  void setWindowsTaskbarMiniPlayerX(double x) {
    final clamped = x < 0 ? -1.0 : x.clamp(0.0, 1.0);
    if ((_windowsTaskbarMiniPlayerX - clamped).abs() > 0.001) {
      _windowsTaskbarMiniPlayerX = clamped;
      if (clamped >= 0.0) {
        _windowsTaskbarMiniPlayerPosition = 'custom';
      }
      _notifyAndScheduleSave();
    }
  }

  static const List<String> allowedConstellationStyles = [
    'ambient_studio',
    'constellation',
    'kinetic_pulse',
    'kinetic_stack',
    'kinetic_stage',
    'kinetic_echo',
    'kinetic_prism',
    'kinetic_neon',
    'kinetic_timepiece',
  ];

  static const List<String> allowedConstellationPalettes = [
    'cover_art',
    'black',
    'white',
    'blue',
    'crimson',
    'album',
    'obsidian',
    'gold',
    'emerald',
    'violet',
  ];

  static const List<String> allowedDesktopLyricsFonts = [
    'Segoe UI',
    'Georgia',
    'Bahnschrift',
    'Impact',
    'Garamond',
    'Consolas',
    'Trebuchet MS',
    'Cambria',
    'Franklin Gothic Medium',
    'Segoe Script',
  ];

  static const List<String> allowedDesktopStageBackdrops = [
    'cover_art',
    'transparent',
    'black',
    'white',
    'blue',
    'crimson',
    'obsidian',
    'gold',
    'emerald',
    'violet',
  ];
  bool get pixelShiftEnabled => _pixelShiftEnabled;
  bool get holoDeckEnabled => _holoDeckEnabled;
  bool get v3PermissionsPrompted => _v3PermissionsPrompted;
  bool get batterySaverMode => _batterySaverMode;
  bool get adaptivePlaylistThemes => _adaptivePlaylistThemes;
  bool get carModeAutoDetect => _carModeAutoDetect;
  bool get carModeEnabled => _carModeEnabled;
  bool get sleepTimerFadeEnabled => _sleepTimerFadeEnabled;
  int get sleepTimerFadeDurationSec => _sleepTimerFadeDurationSec;
  bool get funNotificationsEnabled => _funNotificationsEnabled;
  bool get legacyDiscordTokenWiped => _legacyDiscordTokenWiped;
  Map<String, dynamic> get customPlaylistCovers => Map<String, dynamic>.unmodifiable(_customPlaylistCovers);
  Map<String, dynamic> get argonIdentity => Map<String, dynamic>.unmodifiable(_argonIdentity);

  static const Set<String> allowedNowPlayingStyles = {
    'standard',
    'vinyl',
    'video_lyrics',
    'lyrics_focus',
  };

  void setNowPlayingStyle(String style) {
    final normalized = allowedNowPlayingStyles.contains(style) ? style : 'standard';
    if (_nowPlayingStyle != normalized) {
      _nowPlayingStyle = normalized;
      saveToFile();
      notifyListeners();
    }
  }

  /// Compact signature of active shell/home UI layout modes so cached screens
  /// (Home, Explore, Library, Search) immediately rebuild on Quick Hub / Settings switches.
  String get uiLayoutSignature =>
      '${_editorialStudioMode ? 1 : 0}'
      '${_minimalistMode ? 1 : 0}'
      '${_blockyUiMode ? 1 : 0}'
      '${_cinematicFocusMode ? 1 : 0}'
      '${_translucentCoverArtUiMode ? 1 : 0}'
      '${_minimalistArtworkFocus ? 1 : 0}'
      '${_minimalistCompactPlayer ? 1 : 0}'
      '${_minimalistHideBadges ? 1 : 0}'
      '${_minimalistHairlineSurfaces ? 1 : 0}'
      '_${(_translucentCoverArtOpacity * 100).round()}';

  void setCinematicFocusMode(bool val) {
    if (_cinematicFocusMode != val) {
      _cinematicFocusMode = val;
      if (val) {
        _editorialStudioMode = false;
        _minimalistMode = false;
        _blockyUiMode = false;
      }
      _notifyAndScheduleSave();
    }
  }

  static const Set<String> allowedCinematicThemes = {
    'apple_music',
    'ytm_rs',
    'material_3',
    'spicy',
    'spinning_record',
    'recover',
    'even_better_lyrics',
    'spotlight',
    'fluent_glass',
    'aurora_mesh',
    'noir_cinema',
    'ambient_focus',
  };

  void setCinematicThemeId(String id) {
    final normalized = allowedCinematicThemes.contains(id) ? id : 'apple_music';
    if (_cinematicThemeId != normalized) {
      _cinematicThemeId = normalized;
      _notifyAndScheduleSave();
    }
  }

  void setCinematicTranslucentCover(bool val) {
    if (_cinematicTranslucentCover != val) {
      _cinematicTranslucentCover = val;
      _notifyAndScheduleSave();
    }
  }

  void setCinematicCoverOpacity(double val) {
    final clamped = val.clamp(0.12, 0.78);
    if ((_cinematicCoverOpacity - clamped).abs() > 0.005) {
      _cinematicCoverOpacity = clamped;
      _notifyAndScheduleSave();
    }
  }

  void setCinematicShowLyrics(bool val) {
    if (_cinematicShowLyrics != val) {
      _cinematicShowLyrics = val;
      _notifyAndScheduleSave();
    }
  }

  void setEditorialStudioMode(bool val) {
    if (_editorialStudioMode != val) {
      _editorialStudioMode = val;
      if (val) {
        _cinematicFocusMode = false;
        _minimalistMode = false;
        _blockyUiMode = false;
      }
      _notifyAndScheduleSave();
    }
  }

  void setBlockyUiMode(bool val) {
    if (_blockyUiMode != val) {
      _blockyUiMode = val;
      if (val) {
        _editorialStudioMode = false;
        _cinematicFocusMode = false;
        _minimalistMode = false;
      }
      _notifyAndScheduleSave();
    }
  }

  void setPreferredAudioDeviceId(String id) {
    final normalized = id.trim().isEmpty ? 'default' : id.trim();
    if (_preferredAudioDeviceId != normalized) {
      _preferredAudioDeviceId = normalized;
      _notifyAndScheduleSave();
    }
  }

  void setSwitchAudioDeviceBetweenSongs(bool val) {
    if (_switchAudioDeviceBetweenSongs != val) {
      _switchAudioDeviceBetweenSongs = val;
      _notifyAndScheduleSave();
    }
  }

  void setGlowingProgressBar(bool val) {
    if (_glowingProgressBar != val) {
      _glowingProgressBar = val;
      _notifyAndScheduleSave();
    }
  }

  void setDesktopStageScale(double val) {
    final clamped = val.clamp(0.70, 2.20);
    if ((_desktopStageScale - clamped).abs() > 0.005) {
      _desktopStageScale = clamped;
      _notifyAndScheduleSave();
    }
  }

  void setSmartLyricProviderSwitch(bool val) {
    if (_smartLyricProviderSwitch != val) {
      _smartLyricProviderSwitch = val;
      _notifyAndScheduleSave();
    }
  }

  void setArgonManEnabled(bool val) {
    if (_argonManEnabled != val) {
      _argonManEnabled = val;
      _notifyAndScheduleSave();
    }
  }

  bool hasSeenArgonManGuide(String guideId) => _argonManSeenGuides.contains(guideId);

  void markArgonManGuideSeen(String guideId) {
    if (_argonManSeenGuides.add(guideId)) {
      _notifyAndScheduleSave();
    }
  }

  void rewindArgonManGuide(String guideId) {
    if (_argonManSeenGuides.remove(guideId)) {
      _argonManEnabled = true;
      _notifyAndScheduleSave();
    } else if (!_argonManEnabled) {
      _argonManEnabled = true;
      _notifyAndScheduleSave();
    }
  }

  void rewindAllArgonManGuides() {
    _argonManSeenGuides.clear();
    _argonManEnabled = true;
    _notifyAndScheduleSave();
  }

  void setConstellationStyle(String val) {
    final mapped = val == 'kinetic_eclipse' ? 'kinetic_prism' : val;
    final norm = allowedConstellationStyles.contains(mapped) ? mapped : 'constellation';
    if (_constellationStyle != norm) {
      _constellationStyle = norm;
      _notifyAndScheduleSave();
    }
  }

  void setConstellationPalette(String val) {
    final norm = allowedConstellationPalettes.contains(val) ? val : 'crimson';
    if (_constellationPalette != norm) {
      _constellationPalette = norm;
      _notifyAndScheduleSave();
    }
  }

  void setConstellationMotionBlur(bool val) {
    if (_constellationMotionBlur != val) {
      _constellationMotionBlur = val;
      _notifyAndScheduleSave();
    }
  }

  void setTranslucentCoverArtUiMode(bool val) {
    if (_translucentCoverArtUiMode != val) {
      _translucentCoverArtUiMode = val;
      _notifyAndScheduleSave();
    }
  }

  void setTranslucentCoverArtOpacity(double val) {
    final clamped = val.clamp(0.08, 0.45);
    if ((_translucentCoverArtOpacity - clamped).abs() > 0.001) {
      _translucentCoverArtOpacity = clamped;
      _notifyAndScheduleSave();
    }
  }

  void setRewindHomePopupEnabled(bool val) {
    if (_rewindHomePopupEnabled != val) {
      _rewindHomePopupEnabled = val;
      _notifyAndScheduleSave();
    }
  }

  void setRewindPopupDismissedYear(int year) {
    if (_rewindPopupDismissedYear != year) {
      _rewindPopupDismissedYear = year;
      _notifyAndScheduleSave();
    }
  }

  void setDesktopWidgetMotionBlur(bool val) {
    if (_desktopWidgetMotionBlur != val) {
      _desktopWidgetMotionBlur = val;
      _notifyAndScheduleSave();
    }
  }

  void setDesktopWidgetLyricsFont(String font) {
    final norm = allowedDesktopLyricsFonts.contains(font) ? font : 'Segoe UI';
    if (_desktopWidgetLyricsFont != norm) {
      _desktopWidgetLyricsFont = norm;
      _notifyAndScheduleSave();
    }
  }

  void setDesktopStageEnabled(bool val) {
    if (_desktopStageEnabled != val) {
      _desktopStageEnabled = val;
      _notifyAndScheduleSave();
    }
  }

  void setDesktopStageBackdrop(String val) {
    final norm = allowedDesktopStageBackdrops.contains(val) ? val : 'cover_art';
    if (_desktopStageBackdrop != norm) {
      _desktopStageBackdrop = norm;
      _notifyAndScheduleSave();
    }
  }

  void setConstellationShowQuote(bool val) {
    if (_constellationShowQuote != val) {
      _constellationShowQuote = val;
      _notifyAndScheduleSave();
    }
  }

  void setConstellationGlowBorder(bool val) {
    if (_constellationGlowBorder != val) {
      _constellationGlowBorder = val;
      _notifyAndScheduleSave();
    }
  }

  void setConstellationQuote(String val) {
    final trimmed = val.trim();
    if (_constellationQuote != trimmed) {
      _constellationQuote = trimmed;
      _notifyAndScheduleSave();
    }
  }

  void setConstellationAutoLockMinutes(int minutes) {
    final clamped = minutes <= 0 ? 0 : minutes.clamp(1, 60);
    if (_constellationAutoLockMinutes != clamped) {
      _constellationAutoLockMinutes = clamped;
      _notifyAndScheduleSave();
    }
  }

  void setWindowsLockScreenLyrics(bool val) {
    if (_windowsLockScreenLyrics != val) {
      _windowsLockScreenLyrics = val;
      _notifyAndScheduleSave();
    }
  }

  void setPixelShiftEnabled(bool val) {
    if (_pixelShiftEnabled != val) {
      _pixelShiftEnabled = val;
      _notifyAndScheduleSave();
    }
  }

  void setHoloDeckEnabled(bool val) {
    if (_holoDeckEnabled != val) {
      _holoDeckEnabled = val;
      _notifyAndScheduleSave();
    }
  }

  void setV3PermissionsPrompted(bool val) {
    if (_v3PermissionsPrompted != val) {
      _v3PermissionsPrompted = val;
      _notifyAndScheduleSave();
    }
  }

  void setBatterySaverMode(bool val) {
    if (_batterySaverMode != val) {
      _batterySaverMode = val;
      _notifyAndScheduleSave();
    }
  }

  void setAdaptivePlaylistThemes(bool val) {
    if (_adaptivePlaylistThemes != val) {
      _adaptivePlaylistThemes = val;
      _notifyAndScheduleSave();
    }
  }

  void setCarModeAutoDetect(bool val) {
    if (_carModeAutoDetect != val) {
      _carModeAutoDetect = val;
      _notifyAndScheduleSave();
    }
  }

  void setCarModeEnabled(bool val) {
    if (_carModeEnabled != val) {
      _carModeEnabled = val;
      _notifyAndScheduleSave();
    }
  }

  void setSleepTimerFadeEnabled(bool val) {
    if (_sleepTimerFadeEnabled != val) {
      _sleepTimerFadeEnabled = val;
      _notifyAndScheduleSave();
    }
  }

  void setSleepTimerFadeDurationSec(int val) {
    final clamped = val.clamp(5, 120);
    if (_sleepTimerFadeDurationSec != clamped) {
      _sleepTimerFadeDurationSec = clamped;
      _notifyAndScheduleSave();
    }
  }

  void setFunNotificationsEnabled(bool val) {
    if (_funNotificationsEnabled != val) {
      _funNotificationsEnabled = val;
      _notifyAndScheduleSave();
    }
  }

  /// Securely removes any legacy Discord user-token keys from a settings map
  /// so no user-token credentials remain in memory or on disk.
  static bool stripLegacyDiscordTokenKeys(Map<String, dynamic> map) {
    var removed = false;
    for (final key in const [
      'discordAndroidToken',
      'discord_android_token',
      'discordUserToken',
      'discord_user_token',
    ]) {
      if (map.containsKey(key)) {
        map.remove(key);
        removed = true;
      }
    }
    return removed;
  }

  /// Standalone migration helper that securely wipes legacy Discord user tokens
  /// from an existing settings.json file on disk.
  static Future<bool> wipeLegacyDiscordTokenFromFile(File file) async {
    if (!await file.exists()) return false;
    try {
      final raw = await file.readAsString();
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return false;
      final removed = stripLegacyDiscordTokenKeys(decoded);
      if (removed) {
        await file.writeAsString(jsonEncode(decoded), flush: true);
      }
      return removed;
    } catch (_) {
      return false;
    }
  }

  void setCustomPlaylistCover(String playlistId, Map<String, dynamic>? config) {
    if (config == null) {
      _customPlaylistCovers.remove(playlistId);
    } else {
      _customPlaylistCovers[playlistId] = Map<String, dynamic>.from(config);
    }
    _notifyAndScheduleSave();
  }

  Map<String, dynamic>? getCustomPlaylistCover(String playlistId) {
    final val = _customPlaylistCovers[playlistId];
    return val is Map ? Map<String, dynamic>.from(val) : null;
  }

  void updateArgonIdentity(Map<String, dynamic> updates) {
    _argonIdentity = {
      ..._argonIdentity,
      ...updates,
    };
    _notifyAndScheduleSave();
  }

  void _notifyAndScheduleSave() {
    notifyListeners();
    if (!enablePersistenceTimer) return;
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 300), () {
      saveToFile();
    });
  }

  Future<File?> _resolveConfigFile() async {
    if (_customSettingsFile != null) return _customSettingsFile;
    try {
      final dir = await getApplicationSupportDirectory();
      cachedSupportDirPath = dir.path;
      return File(p.join(dir.path, 'settings.json'));
    } catch (_) {
      try {
        final docDir = await getApplicationDocumentsDirectory();
        cachedSupportDirPath = docDir.path;
        return File(p.join(docDir.path, 'settings.json'));
      } catch (_) {
        try {
          if (Platform.environment.containsKey('FLUTTER_TEST')) {
            return File(p.join(Directory.systemTemp.path, 'argon_test_settings.json'));
          }
          return File('settings.json');
        } catch (_) {
          return null;
        }
      }
    }
  }

  Future<void> init() async {
    if (_isLoaded) return;
    try {
      final file = await _resolveConfigFile();
      if (file != null && await file.exists()) {
        final content = await file.readAsString();
        final map = jsonDecode(content) as Map<String, dynamic>;
        final wipedLegacyToken = stripLegacyDiscordTokenKeys(map);
        fromJson(map);
        if (wipedLegacyToken) {
          _legacyDiscordTokenWiped = true;
          // Immediately overwrite settings.json on disk so legacy token is wiped.
          await file.writeAsString(exportSettingsJson(), flush: true);
        }
      }
    } catch (e) {
      debugPrint("AppSettings.init error (using defaults): $e");
    } finally {
      _isLoaded = true;
      notifyListeners();
    }
  }

  void saveToFileSync() {
    try {
      final path = cachedSupportDirPath != null
          ? p.join(cachedSupportDirPath!, 'settings.json')
          : (_customSettingsFile?.path ?? (Platform.environment.containsKey('FLUTTER_TEST') ? p.join(Directory.systemTemp.path, 'argon_test_settings.json') : 'settings.json'));
      final file = File(path);
      final parent = file.parent;
      if (!parent.existsSync()) {
        parent.createSync(recursive: true);
      }
      final jsonStr = exportSettingsJson();
      file.writeAsStringSync(jsonStr, flush: true);
    } catch (e) {
      debugPrint('[AppSettings] Synchronous save error: $e');
    }
  }

  Future<void> saveToFile() async {
    try {
      final file = await _resolveConfigFile();
      if (file != null) {
        final parent = file.parent;
        if (!parent.existsSync()) {
          parent.createSync(recursive: true);
        }
        final jsonStr = exportSettingsJson();
        await file.writeAsString(jsonStr);
      }
    } catch (_) {
      // Gracefully ignore file write errors in transient test directories
    }
  }

  Map<String, dynamic> toJson() {
    return {
      'lastFmEnabled': _lastFmEnabled,
      'lastFmUsername': _lastFmUsername,
      'lastFmSessionKey': _lastFmSessionKey,
      'lastFmScrobblePercent': _lastFmScrobblePercent,
      'listenTogetherRoomCode': _listenTogetherRoomCode,
      'listenTogetherActive': _listenTogetherActive,
      'listenTogetherRelayUrl': _listenTogetherRelayUrl,
      'phoneRemoteRelayUrl': _phoneRemoteRelayUrl,
      'listenTogetherUsername': _listenTogetherUsername,
      'listenTogetherDiscordPresence': _listenTogetherDiscordPresence,
      'listenTogetherAutoNudge': _listenTogetherAutoNudge,
      'listenTogetherMaxDriftMs': _listenTogetherMaxDriftMs,
      'sourcesOrder': _sourcesOrder,
      'playbackProviderOrder': _playbackProviderOrder,
      'jiosaavnEnabled': _jiosaavnEnabled,
      'localLibraryEnabled': _localLibraryEnabled,
      'subsonicEnabled': _subsonicEnabled,
      'youtubeEnabled': _youtubeEnabled,
      'wiFiQuality': _wiFiQuality.name,
      'cellularQuality': _cellularQuality.name,
      'dolbyAtmosEnabled': _dolbyAtmosEnabled,
      'downloadQuality': _downloadQuality.name,
      'downloadWifiOnly': _downloadWifiOnly,
      'smartDownloadsLikedSongs': _smartDownloadsLikedSongs,
      'customDownloadPath': _customDownloadPath,
      'preferMusicOnlyVersion': _preferMusicOnlyVersion,
      'youtubePremiumAudio': _youtubePremiumAudio,
      'outputPrecision32Bit': _outputPrecision32Bit,
      'preferUsbDac': _preferUsbDac,
      'bitPerfectEnabled': _bitPerfectEnabled,
      'predictiveCaching': _predictiveCaching,
      'preferLosslessCopy': _preferLosslessCopy,
      'losslessModulesEnabled': _losslessModulesEnabled,
      'losslessModules': LosslessModuleService.instance.toJsonList(),
      'scrollType': _scrollType,
      'addonShazamEnabled': _addonShazamEnabled,
      'addonListenTogetherEnabled': _addonListenTogetherEnabled,
      'addonGeminiAiEnabled': _addonGeminiAiEnabled,
      'externalAddons': AddonsRegistryService.instance.toJsonList(),
      'auddApiToken': _auddApiToken,
      'recognitionEndpoint': _recognitionEndpoint,
      'loudnessNormalization': _loudnessNormalization,
      'disableOnSpeaker': _disableOnSpeaker,
      'crossfadeDurationSec': _crossfadeDurationSec,
      'automixLevel': _automixLevel,
      'skipSilence': _skipSilence,
      'spatialAudio': _spatialAudio,
      'eightDAudio': _eightDAudio,
      'eightDAudioSpeedHz': _eightDAudioSpeedHz,
      'volumeBoostDb': _volumeBoostDb,
      'reverbEnabled': _reverbEnabled,
      'reverbPreset': _reverbPreset,
      'reverbRoomSize': _reverbRoomSize,
      'reverbDamping': _reverbDamping,
      'reverbWetMix': _reverbWetMix,
      'karaokeModeEnabled': _karaokeModeEnabled,
      'karaokeVocalCutStrength': _karaokeVocalCutStrength,
      'autoEqAutoDetect': _autoEqAutoDetect,
      'hideAiGeneratedSongs': _hideAiGeneratedSongs,
      'userDisplayName': _userDisplayName,
      'musicVideoQuality': _musicVideoQuality,
      'videoAvSyncOffsetMs': _videoAvSyncOffsetMs,
      'resumeOnLaunch': _resumeOnLaunch,
      'resumePlayingOnLaunch': _resumePlayingOnLaunch,
      'customShortcuts': _customShortcuts,
      'enableGlobalHotkeys': _enableGlobalHotkeys,
      'autoplay': _autoplay,
      'eqEnabled': _eqEnabled,
      'eqGains': _eqGains,
      'eqPreset': _eqPreset,
      'bassGain': _bassGain,
      'trebleGain': _trebleGain,
      'audioBalance': _audioBalance,
      'themeMode': _themeMode,
      'accentColor': _accentColor,
      'selectedDarkTheme': _selectedDarkTheme,
      'selectedLightTheme': _selectedLightTheme,
      'useCustomAccent': _useCustomAccent,
      'customAccentColor': _customAccentColor,
      'coverQuality': _coverQuality,
      'reduceTransparency': _reduceTransparency,
      'reduceMotion': _reduceMotion,
      'liquidGlass': _liquidGlass,
      'motionBlur': _motionBlur,
      'highPerformanceMode': _highPerformanceMode,
      'fullscreenCoverArt': _fullscreenCoverArt,
      'meshGradient': _meshGradient,
      'animatedCoverArt': _animatedCoverArt,
      'animatedArtCellular': _animatedArtCellular,
      'dynamicArtTheming': _dynamicArtTheming,
      'dynamicArtIntensity': _dynamicArtIntensity,
      'velvetBackgroundAnimation': _velvetBackgroundAnimation,
      'goldParticleEffects': _goldParticleEffects,
      'royalDynamicAlbumGlow': _royalDynamicAlbumGlow,
      'royalGlassIntensity': _royalGlassIntensity,
      'royalAnimationIntensity': _royalAnimationIntensity,
      'snowIntensity': _snowIntensity,
      'snowOnlyOnPlayerScreen': _snowOnlyOnPlayerScreen,
      'favoriteThemeIds': List<String>.from(_favoriteThemeIds),
      'autoThemeByTimeOfDay': _autoThemeByTimeOfDay,
      'activeCustomThemeId': _activeCustomThemeId,
      'customThemesJson': List<String>.from(_customThemesJson),
      'statsForNerds': _statsForNerds,
      'syncedLyrics': _syncedLyrics,
      'blurUnfocusedLyrics': _blurUnfocusedLyrics,
      'openLyricsInFullscreenByDefault': _openLyricsInFullscreenByDefault,
      'lyricsFontSize': _lyricsFontSize,
      'lyricsAlignment': _lyricsAlignment,
      'lyricsBackgroundStyle': _lyricsBackgroundStyle,
      'showLyricsTranslation': _showLyricsTranslation,
      'defaultLyricsOffsetMs': _defaultLyricsOffsetMs,
      'lyricsSourcesOrder': _lyricsSourcesOrder,
      'lyricsSourcesEnabled': _lyricsSourcesEnabled,
      'translationLanguage': _translationLanguage,
      'libraryFolders': List<String>.from(_libraryFolders),
      'filterNonMusicAudio': _filterNonMusicAudio,
      'cachedSongsFolder': _cachedSongsFolder,
      'songCacheLimitMb': _songCacheLimitMb,
      'workOutGenres': _workOutGenres,
      'playNextOnSwipe': _playNextOnSwipe,
      'dontRepeatCurrentSession': _dontRepeatCurrentSession,
      'stopMusicOnCloseRecents': _stopMusicOnCloseRecents,
      'hideVolumeBar': _hideVolumeBar,
      'hideSongStatus': _hideSongStatus,
      'hideExplicitContent': _hideExplicitContent,
      'discordRichPresence': _discordRichPresence,
      'discordRpcHideDetails': _discordRpcHideDetails,
      'discordRpcHideWhilePaused': _discordRpcHideWhilePaused,
      'discordRpcShowWebsiteButton': _discordRpcShowWebsiteButton,
      'discordCustomClientId': _discordCustomClientId,
      'appLanguage': _appLanguage,
      'subsonicUrl': _subsonicUrl,
      'subsonicUser': _subsonicUser,
      'subsonicPass': _subsonicPass,
      'hasCompletedOnboarding': _hasCompletedOnboarding,
      'hasAcceptedTerms': _hasAcceptedTerms,
      'termsAcceptedVersion': _termsAcceptedVersion,
      'recentSearches': List<String>.from(_recentSearches),
      'recentSearchHistory': _recentSearchHistory
          .map((e) => Map<String, dynamic>.from(e))
          .toList(),
      'savedQueueState': _savedQueueState,
      'geminiApiKey': _geminiApiKey,
      'geminiModel': _geminiModel,
      'geminiAiDjEnabled': _geminiAiDjEnabled,
      'geminiInsightsEnabled': _geminiInsightsEnabled,
      'geminiPromptMixEnabled': _geminiPromptMixEnabled,
      'checkUpdatesAutomatically': _checkUpdatesAutomatically,
      'skippedUpdateVersion': _skippedUpdateVersion,
      'lastUpdateCheckTime': _lastUpdateCheckTime?.toIso8601String(),
      'updateManifestUrl': _updateManifestUrl,
      'visualizerEnabled': _visualizerEnabled,
      'visualizerSelectedPresetId': _visualizerSelectedPresetId,
      'visualizerCustomPresetsJson': _visualizerCustomPresetsJson,
      'visualizerLyricsBackground': _visualizerLyricsBackground,
      'visualizerAdaptiveQuality': _visualizerAdaptiveQuality,
      'visualizerReduceMotion': _visualizerReduceMotion,
      'headsetMultiTapEnabled': _headsetMultiTapEnabled,
      'headsetPlayPauseEnabled': _headsetPlayPauseEnabled,
      'headsetNextEnabled': _headsetNextEnabled,
      'headsetPrevEnabled': _headsetPrevEnabled,
      'headsetPauseOnDisconnect': _headsetPauseOnDisconnect,
      'minimalistMode': _minimalistMode,
      'minimalistArtworkFocus': _minimalistArtworkFocus,
      'minimalistCompactPlayer': _minimalistCompactPlayer,
      'minimalistHideBadges': _minimalistHideBadges,
      'minimalistHairlineSurfaces': _minimalistHairlineSurfaces,
      'cinematicFocusMode': _cinematicFocusMode,
      'nowPlayingStyle': _nowPlayingStyle,
      'elementBlurEnabled': _elementBlurEnabled,
      'animationSpeedScale': _animationSpeedScale,
      'lyricsAnimationStyle': _lyricsAnimationStyle,
      'swipeRightAction': _swipeRightAction,
      'swipeLeftAction': _swipeLeftAction,
      'cinematicThemeId': _cinematicThemeId,
      'cinematicTranslucentCover': _cinematicTranslucentCover,
      'cinematicCoverOpacity': _cinematicCoverOpacity,
      'cinematicShowLyrics': _cinematicShowLyrics,
      'editorialStudioMode': _editorialStudioMode,
      'blockyUiMode': _blockyUiMode,
      'preferredAudioDeviceId': _preferredAudioDeviceId,
      'switchAudioDeviceBetweenSongs': _switchAudioDeviceBetweenSongs,
      'glowingProgressBar': _glowingProgressBar,
      'gamingMode': _gamingMode,
      'offlineMode': _offlineMode,
      'downloadsSourceEnabled': _downloadsSourceEnabled,
      'qobuzEnabled': _qobuzEnabled,
      'qobuzAddonUrl': _qobuzAddonUrl,
      'qobuzQuality': _qobuzQuality,
      'losslessOnlyOnWifi': _losslessOnlyOnWifi,
      'allowAlternativeSource': _allowAlternativeSource,
      'progressBarStyle': _progressBarStyle,
      'tactile3dEnabled': _tactile3dEnabled,
      'hapticsEnabled': _hapticsEnabled,
      'lyrics3dMode': _lyrics3dMode,
      'floatingMiniPlayerEnabled': _floatingMiniPlayerEnabled,
      'smartIslandEnabled': _smartIslandEnabled,
      'windowsSystemTrayEnabled': _windowsSystemTrayEnabled,
      'windowsTaskbarMiniPlayerEnabled': _windowsTaskbarMiniPlayerEnabled,
      'windowsTaskbarMiniPlayerPosition': _windowsTaskbarMiniPlayerPosition,
      'windowsTaskbarMiniPlayerX': _windowsTaskbarMiniPlayerX,
      'sonicBoomEnabled': _sonicBoomEnabled,
      'musicVideoLyricsPosition': _musicVideoLyricsPosition,
      'playlistViewMode': _playlistViewMode,
      'libraryPlaylistsLayout': _libraryPlaylistsLayout,
      'rts3dEnabled': _rts3dEnabled,
      'constellationStyle': _constellationStyle,
      'constellationPalette': _constellationPalette,
      'ambientEdgeGlowColor': _ambientEdgeGlowColor,
      'ambientEdgeGlowIntensity': _ambientEdgeGlowIntensity,
      'ambientEdgeGlowThickness': _ambientEdgeGlowThickness,
      'ambientEdgeDynamicColor': _ambientEdgeDynamicColor,
      'ambientInlineLyricIcons': _ambientInlineLyricIcons,
      'amoledBlackMode': _amoledBlackMode,
      'lyricsEffect': _lyricsEffect,
      'lyricsFontFamily': _lyricsFontFamily,
      'lyricsCustomColor': _lyricsCustomColor,
      'lyricsHighlightColor': _lyricsHighlightColor,
      'customPlayerButtons': _customPlayerButtons,
      'quickAddPlaylistId': _quickAddPlaylistId,
      'quickAddPlaylistName': _quickAddPlaylistName,
      'playbackProviderOrderCustomized': _playbackProviderOrderCustomized,
      'constellationMotionBlur': _constellationMotionBlur,
      'desktopStageScale': _desktopStageScale,
      'constellationShowQuote': _constellationShowQuote,
      'constellationGlowBorder': _constellationGlowBorder,
      'constellationQuote': _constellationQuote,
      'constellationAutoLockMinutes': _constellationAutoLockMinutes,
      'windowsLockScreenLyrics': _windowsLockScreenLyrics,
      'translucentCoverArtUiMode': _translucentCoverArtUiMode,
      'translucentCoverArtOpacity': _translucentCoverArtOpacity,
      'rewindHomePopupEnabled': _rewindHomePopupEnabled,
      'rewindPopupDismissedYear': _rewindPopupDismissedYear,
      'smartLyricProviderSwitch': _smartLyricProviderSwitch,
      'argonManEnabled': _argonManEnabled,
      'argonManSeenGuides': _argonManSeenGuides.toList(),
      'pixelShiftEnabled': _pixelShiftEnabled,
      'holoDeckEnabled': _holoDeckEnabled,
      'v3PermissionsPrompted': _v3PermissionsPrompted,
      'batterySaverMode': _batterySaverMode,
      'adaptivePlaylistThemes': _adaptivePlaylistThemes,
      'carModeAutoDetect': _carModeAutoDetect,
      'carModeEnabled': _carModeEnabled,
      'sleepTimerFadeEnabled': _sleepTimerFadeEnabled,
      'sleepTimerFadeDurationSec': _sleepTimerFadeDurationSec,
      'funNotificationsEnabled': _funNotificationsEnabled,
      'tvModeEnabled': _tvModeEnabled,
      'tvInterfaceMode': _tvInterfaceMode,
      'tvModeChosen': _tvModeChosen,
      'tvKineticStyle': _tvKineticStyle,
      'tvKineticIntensity': _tvKineticIntensity,
      'tvIdleDelaySeconds': _tvIdleDelaySeconds,
      'tvKineticFpsCap': _tvKineticFpsCap,
      'tvLargeText': _tvLargeText,
      'tvHighContrast': _tvHighContrast,
      'customPlaylistCovers': _customPlaylistCovers,
      'argonIdentity': _argonIdentity,
      'desktopWidgetEnabled': _desktopWidgetEnabled,
      'desktopWidgetVinylVisualizer': _desktopWidgetVinylVisualizer,
      'desktopWidgetLyrics': _desktopWidgetLyrics,
      'desktopWidgetNowPlayingHub': _desktopWidgetNowPlayingHub,
      'desktopWidgetAlwaysOnTop': _desktopWidgetAlwaysOnTop,
      'desktopWidgetLocked': _desktopWidgetLocked,
      'desktopWidgetStyle': _desktopWidgetStyle,
      'desktopWidgetFps': _desktopWidgetFps,
      'desktopWidgetMotionBlur': _desktopWidgetMotionBlur,
      'desktopWidgetLyricsFont': _desktopWidgetLyricsFont,
      'desktopStageEnabled': _desktopStageEnabled,
      'desktopStageBackdrop': _desktopStageBackdrop,
      'desktopWidgetVinylScale': _desktopWidgetVinylScale,
      'desktopWidgetLyricsScale': _desktopWidgetLyricsScale,
      'desktopWidgetHubScale': _desktopWidgetHubScale,
      'desktopWidgetLyricsX': _desktopWidgetLyricsX,
      'desktopWidgetLyricsY': _desktopWidgetLyricsY,
      'desktopWidgetVinylX': _desktopWidgetVinylX,
      'desktopWidgetVinylY': _desktopWidgetVinylY,
      'desktopWidgetHubX': _desktopWidgetHubX,
      'desktopWidgetHubY': _desktopWidgetHubY,
    };
  }

  void fromJson(Map<String, dynamic> map) {
    if (map['lastFmEnabled'] is bool) _lastFmEnabled = map['lastFmEnabled'];
    if (map['lastFmUsername'] is String) _lastFmUsername = map['lastFmUsername'];
    if (map['lastFmSessionKey'] is String) _lastFmSessionKey = map['lastFmSessionKey'];
    if (map['lastFmScrobblePercent'] is int) _lastFmScrobblePercent = map['lastFmScrobblePercent'];
    if (map['listenTogetherRoomCode'] is String) {
      final code = (map['listenTogetherRoomCode'] as String).trim();
      if (code.isEmpty || code == 'ARG-742') {
        _listenTogetherRoomCode = generateUniqueRoomCode();
      } else {
        _listenTogetherRoomCode = code;
      }
    } else {
      _listenTogetherRoomCode = generateUniqueRoomCode();
    }
    if (map['listenTogetherActive'] is bool) _listenTogetherActive = map['listenTogetherActive'];
    if (map['listenTogetherRelayUrl'] is String) {
      final url = (map['listenTogetherRelayUrl'] as String).trim();
      if (url.isEmpty || url == 'wss://relay.argonmusic.app/ws') {
        _listenTogetherRelayUrl = 'wss://relay.argonmusic.app/ws';
      } else {
        _listenTogetherRelayUrl = url;
      }
    }
    if (map['phoneRemoteRelayUrl'] is String) {
      final rUrl = (map['phoneRemoteRelayUrl'] as String).trim();
      _phoneRemoteRelayUrl =
          rUrl.isEmpty ? 'wss://argonmusic-relay.onrender.com/ws' : rUrl;
    }
    if (map['listenTogetherUsername'] is String) _listenTogetherUsername = map['listenTogetherUsername'];
    if (map['listenTogetherDiscordPresence'] is bool) _listenTogetherDiscordPresence = map['listenTogetherDiscordPresence'];
    if (map['listenTogetherAutoNudge'] is bool) _listenTogetherAutoNudge = map['listenTogetherAutoNudge'];
    if (map['listenTogetherMaxDriftMs'] is int) _listenTogetherMaxDriftMs = map['listenTogetherMaxDriftMs'];

    if (map['sourcesOrder'] is List) {
      _sourcesOrder = List<String>.from(map['sourcesOrder']);
    }
    if (map['playbackProviderOrder'] is List) {
      _playbackProviderOrder = List<String>.from(map['playbackProviderOrder']);
    }
    if (map['jiosaavnEnabled'] is bool) _jiosaavnEnabled = map['jiosaavnEnabled'];
    if (map['scrollType'] is String) _scrollType = map['scrollType'] as String;
    if (map['addonShazamEnabled'] is bool) _addonShazamEnabled = map['addonShazamEnabled'] as bool;
    if (map['addonListenTogetherEnabled'] is bool) _addonListenTogetherEnabled = map['addonListenTogetherEnabled'] as bool;
    if (map['addonGeminiAiEnabled'] is bool) _addonGeminiAiEnabled = map['addonGeminiAiEnabled'] as bool;
    if (map['externalAddons'] is List) {
      final list = (map['externalAddons'] as List)
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      AddonsRegistryService.instance.loadFromJsonList(list);
    }
    if (map['losslessModules'] is List) {
      final list = (map['losslessModules'] as List)
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      LosslessModuleService.instance.loadFromJsonList(list);
    }
    if (map['localLibraryEnabled'] is bool) _localLibraryEnabled = map['localLibraryEnabled'];
    if (map['subsonicEnabled'] is bool) _subsonicEnabled = map['subsonicEnabled'];
    if (map['youtubeEnabled'] is bool) _youtubeEnabled = map['youtubeEnabled'];

    if (map['wiFiQuality'] is String) {
      _wiFiQuality = AudioQualityTier.fromString(map['wiFiQuality'] as String);
    }
    if (map['cellularQuality'] is String) {
      _cellularQuality = AudioQualityTier.fromString(map['cellularQuality'] as String);
    }
    if (map['dolbyAtmosEnabled'] is bool) _dolbyAtmosEnabled = map['dolbyAtmosEnabled'];

    if (map['downloadQuality'] is String) {
      _downloadQuality = AudioQualityTier.fromString(map['downloadQuality'] as String);
    }
    if (map['downloadWifiOnly'] is bool) _downloadWifiOnly = map['downloadWifiOnly'];
    if (map['smartDownloadsLikedSongs'] is bool) _smartDownloadsLikedSongs = map['smartDownloadsLikedSongs'];
    if (map['customDownloadPath'] is String) _customDownloadPath = map['customDownloadPath'] as String?;

    if (map['preferMusicOnlyVersion'] is bool) _preferMusicOnlyVersion = map['preferMusicOnlyVersion'];
    if (map['youtubePremiumAudio'] is bool) _youtubePremiumAudio = map['youtubePremiumAudio'];
    if (map['outputPrecision32Bit'] is bool) _outputPrecision32Bit = map['outputPrecision32Bit'];
    if (map['preferUsbDac'] is bool) _preferUsbDac = map['preferUsbDac'];
    if (map['bitPerfectEnabled'] is bool) _bitPerfectEnabled = map['bitPerfectEnabled'];
    if (map['predictiveCaching'] is bool) _predictiveCaching = map['predictiveCaching'];
    if (map['preferLosslessCopy'] is bool) _preferLosslessCopy = map['preferLosslessCopy'];
    if (map['losslessModulesEnabled'] is bool) _losslessModulesEnabled = map['losslessModulesEnabled'];
    if (map['auddApiToken'] is String) _auddApiToken = map['auddApiToken'];
    if (map['recognitionEndpoint'] is String) _recognitionEndpoint = map['recognitionEndpoint'];
    if (map['loudnessNormalization'] is bool) _loudnessNormalization = map['loudnessNormalization'];
    if (map['disableOnSpeaker'] is bool) _disableOnSpeaker = map['disableOnSpeaker'];
    if (map['crossfadeDurationSec'] is num) _crossfadeDurationSec = (map['crossfadeDurationSec'] as num).toDouble();
    if (map['automixLevel'] is String) _automixLevel = map['automixLevel'];
    if (map['skipSilence'] is bool) _skipSilence = map['skipSilence'];
    if (map['spatialAudio'] is bool) _spatialAudio = map['spatialAudio'];
    if (map['eightDAudio'] is bool) _eightDAudio = map['eightDAudio'];
    if (map['eightDAudioSpeedHz'] is num) {
      _eightDAudioSpeedHz = (map['eightDAudioSpeedHz'] as num).toDouble().clamp(0.04, 1.0);
    }
    if (map['volumeBoostDb'] is num) {
      _volumeBoostDb = (map['volumeBoostDb'] as num).toDouble().clamp(0.0, 6.0);
    }
    if (map['reverbEnabled'] is bool) _reverbEnabled = map['reverbEnabled'];
    if (map['reverbPreset'] is String) _reverbPreset = map['reverbPreset'];
    if (map['reverbRoomSize'] is num) _reverbRoomSize = (map['reverbRoomSize'] as num).toDouble().clamp(0.1, 1.0);
    if (map['reverbDamping'] is num) _reverbDamping = (map['reverbDamping'] as num).toDouble().clamp(0.0, 1.0);
    if (map['reverbWetMix'] is num) _reverbWetMix = (map['reverbWetMix'] as num).toDouble().clamp(0.0, 1.0);
    if (map['karaokeModeEnabled'] is bool) _karaokeModeEnabled = map['karaokeModeEnabled'];
    if (map['karaokeVocalCutStrength'] is num) {
      _karaokeVocalCutStrength = (map['karaokeVocalCutStrength'] as num).toDouble().clamp(0.0, 1.0);
    }
    if (map['autoEqAutoDetect'] is bool) _autoEqAutoDetect = map['autoEqAutoDetect'];
    if (map['hideAiGeneratedSongs'] is bool) _hideAiGeneratedSongs = map['hideAiGeneratedSongs'];
    if (map['userDisplayName'] is String) _userDisplayName = map['userDisplayName'];
    if (map['resumeOnLaunch'] is bool) _resumeOnLaunch = map['resumeOnLaunch'];
    if (map['resumePlayingOnLaunch'] is bool) _resumePlayingOnLaunch = map['resumePlayingOnLaunch'];
    if (map['customShortcuts'] is Map) _customShortcuts = Map<String, dynamic>.from(map['customShortcuts'] as Map);
    if (map['enableGlobalHotkeys'] is bool) _enableGlobalHotkeys = map['enableGlobalHotkeys'];
    if (map['autoplay'] is bool) _autoplay = map['autoplay'];
    if (map['eqEnabled'] is bool) _eqEnabled = map['eqEnabled'];

    if (map['eqGains'] is List) {
      final list = map['eqGains'] as List;
      for (int i = 0; i < 7 && i < list.length; i++) {
        _eqGains[i] = (list[i] as num).toDouble();
      }
    }
    if (map['eqPreset'] is String) _eqPreset = map['eqPreset'];
    if (map['bassGain'] is num) _bassGain = (map['bassGain'] as num).toDouble();
    if (map['trebleGain'] is num) _trebleGain = (map['trebleGain'] as num).toDouble();
    if (map['audioBalance'] is num) _audioBalance = (map['audioBalance'] as num).toDouble();

    if (map['themeMode'] is String) _themeMode = map['themeMode'];
    if (map['accentColor'] is String) _accentColor = map['accentColor'];
    if (map['selectedDarkTheme'] is String) {
      final rawDark = map['selectedDarkTheme'] as String;
      if (rawDark == 'Neon Pulse' || rawDark == 'Neon Synth' || rawDark == 'Christmas') {
        _selectedDarkTheme = 'Argon Festive';
      } else if (rawDark == 'Royal Gold') {
        _selectedDarkTheme = 'Royal Aurum';
      } else {
        _selectedDarkTheme = rawDark;
      }
    } else if (_accentColor == 'Gold') {
      _selectedDarkTheme = 'Dark (Gold)';
    }
    if (map['selectedLightTheme'] is String) _selectedLightTheme = map['selectedLightTheme'];
    if (map['snowIntensity'] is String) {
      final v = map['snowIntensity'] as String;
      if (['Off', 'Light', 'Medium', 'Heavy'].contains(v)) _snowIntensity = v;
    }
    if (map['snowOnlyOnPlayerScreen'] is bool) _snowOnlyOnPlayerScreen = map['snowOnlyOnPlayerScreen'];
    if (map['favoriteThemeIds'] is List) {
      _favoriteThemeIds
        ..clear()
        ..addAll(List<String>.from(map['favoriteThemeIds']));
    }
    if (map['autoThemeByTimeOfDay'] is bool) _autoThemeByTimeOfDay = map['autoThemeByTimeOfDay'];
    if (map['activeCustomThemeId'] is String) _activeCustomThemeId = map['activeCustomThemeId'];
    if (map['customThemesJson'] is List) {
      _customThemesJson = List<String>.from(map['customThemesJson']);
    }
    if (map['useCustomAccent'] is bool) _useCustomAccent = map['useCustomAccent'];
    if (map['customAccentColor'] is int) _customAccentColor = map['customAccentColor'];
    if (map['coverQuality'] is String) _coverQuality = map['coverQuality'];
    if (map['reduceTransparency'] is bool) _reduceTransparency = map['reduceTransparency'];
    if (map['reduceMotion'] is bool) _reduceMotion = map['reduceMotion'];
    if (map['liquidGlass'] is bool) _liquidGlass = map['liquidGlass'];
    if (map['motionBlur'] is bool) _motionBlur = map['motionBlur'];
    if (map['highPerformanceMode'] is bool) _highPerformanceMode = map['highPerformanceMode'];
    if (map['fullscreenCoverArt'] is bool) _fullscreenCoverArt = map['fullscreenCoverArt'];
    if (map['meshGradient'] is bool) _meshGradient = map['meshGradient'];
    if (map['animatedCoverArt'] is bool) _animatedCoverArt = map['animatedCoverArt'];
    if (map['animatedArtCellular'] is bool) _animatedArtCellular = map['animatedArtCellular'];
    if (map['dynamicArtTheming'] is bool) _dynamicArtTheming = map['dynamicArtTheming'];
    if (map['dynamicArtIntensity'] is num) _dynamicArtIntensity = (map['dynamicArtIntensity'] as num).toDouble();
    if (map['velvetBackgroundAnimation'] is bool) _velvetBackgroundAnimation = map['velvetBackgroundAnimation'];
    if (map['goldParticleEffects'] is bool) _goldParticleEffects = map['goldParticleEffects'];
    if (map['royalDynamicAlbumGlow'] is bool) _royalDynamicAlbumGlow = map['royalDynamicAlbumGlow'];
    if (map['royalGlassIntensity'] is String) {
      final v = map['royalGlassIntensity'] as String;
      if (['Low', 'Medium', 'High'].contains(v)) _royalGlassIntensity = v;
    }
    if (map['royalAnimationIntensity'] is String) {
      final v = map['royalAnimationIntensity'] as String;
      if (['Subtle', 'Normal'].contains(v)) _royalAnimationIntensity = v;
    }
    if (map['statsForNerds'] is bool) _statsForNerds = map['statsForNerds'];
    if (map['syncedLyrics'] is bool) _syncedLyrics = map['syncedLyrics'];
    if (map['blurUnfocusedLyrics'] is bool) _blurUnfocusedLyrics = map['blurUnfocusedLyrics'];
    if (map['openLyricsInFullscreenByDefault'] is bool) {
      _openLyricsInFullscreenByDefault = map['openLyricsInFullscreenByDefault'];
    }
    if (map['lyricsFontSize'] is String) {
      final v = map['lyricsFontSize'] as String;
      if (['Small', 'Medium', 'Large', 'Extra Large'].contains(v)) {
        _lyricsFontSize = v;
      }
    }
    if (map['lyricsAlignment'] is String) {
      final v = map['lyricsAlignment'] as String;
      if (['Left', 'Centre', 'Center'].contains(v)) {
        _lyricsAlignment = v == 'Center' ? 'Centre' : v;
      }
    }
    if (map['lyricsBackgroundStyle'] is String) {
      final v = map['lyricsBackgroundStyle'] as String;
      if (['Album Gradient', 'Visualizer', 'Minimal Theme'].contains(v)) {
        _lyricsBackgroundStyle = v;
      }
    }
    if (map['showLyricsTranslation'] is bool) {
      _showLyricsTranslation = map['showLyricsTranslation'];
    }
    if (map['defaultLyricsOffsetMs'] is int) {
      _defaultLyricsOffsetMs = (map['defaultLyricsOffsetMs'] as int).clamp(-5000, 5000);
    }

    if (map['musicVideoQuality'] is String) {
      _musicVideoQuality = normalizeMusicVideoQuality(map['musicVideoQuality'] as String);
    }
    if (map['videoAvSyncOffsetMs'] is int) {
      _videoAvSyncOffsetMs = (map['videoAvSyncOffsetMs'] as int).clamp(-500, 500);
    }
    if (map['lyricsSourcesOrder'] is List) {
      _lyricsSourcesOrder = (map['lyricsSourcesOrder'] as List).map((e) {
        final str = e.toString();
        if (str == 'YouTube Music') return 'Streaming Lyrics';
        if (str == 'YouTube Captions') return 'Streaming Captions';
        return str;
      }).toList();
      if (!_lyricsSourcesOrder.contains('LyricsPlus')) {
        _lyricsSourcesOrder.insert(0, 'LyricsPlus');
      }
      if (!_lyricsSourcesOrder.contains('lrc.red')) {
        _lyricsSourcesOrder.insert(1, 'lrc.red');
      }
    }
    if (map['lyricsSourcesEnabled'] is Map) {
      _lyricsSourcesEnabled = {};
      (map['lyricsSourcesEnabled'] as Map).forEach((k, v) {
        var key = k.toString();
        if (key == 'YouTube Music') key = 'Streaming Lyrics';
        if (key == 'YouTube Captions') key = 'Streaming Captions';
        if (v is bool) _lyricsSourcesEnabled[key] = v;
      });
      _lyricsSourcesEnabled.putIfAbsent('YouLyPlus', () => true);
      _lyricsSourcesEnabled.putIfAbsent('Apple Music', () => true);
      _lyricsSourcesEnabled.putIfAbsent('Unison', () => true);
      _lyricsSourcesEnabled.putIfAbsent('lrc.red', () => true);
      _lyricsSourcesEnabled.putIfAbsent('OpenLyrics', () => true);
      _lyricsSourcesEnabled.putIfAbsent('LRCLIB', () => true);
      _lyricsSourcesEnabled.putIfAbsent('Deezer', () => true);
      _lyricsSourcesEnabled.putIfAbsent('Streaming Captions', () => true);
      _lyricsSourcesEnabled.putIfAbsent('Streaming Lyrics', () => true);
      _lyricsSourcesEnabled.putIfAbsent('NetEase', () => true);
      _lyricsSourcesEnabled.putIfAbsent('QQ Music', () => true);
      for (final provider in const [
        'YouLyPlus',
        'Apple Music',
        'Unison',
        'lrc.red',
        'OpenLyrics',
        'LRCLIB',
        'Deezer',
        'Streaming Captions',
        'Streaming Lyrics',
        'NetEase',
        'QQ Music',
      ]) {
        if (!_lyricsSourcesOrder.contains(provider)) {
          _lyricsSourcesOrder.add(provider);
        }
      }
    }
    if (map['translationLanguage'] is String) _translationLanguage = map['translationLanguage'];

    if (map['libraryFolders'] is List) {
      _libraryFolders.clear();
      _libraryFolders.addAll(List<String>.from(map['libraryFolders']));
    }
    if (map['filterNonMusicAudio'] is bool) _filterNonMusicAudio = map['filterNonMusicAudio'];

    if (map['cachedSongsFolder'] is String) _cachedSongsFolder = map['cachedSongsFolder'];
    if (map['songCacheLimitMb'] is int) _songCacheLimitMb = map['songCacheLimitMb'];
    if (map['workOutGenres'] is bool) _workOutGenres = map['workOutGenres'];

    if (map['playNextOnSwipe'] is bool) _playNextOnSwipe = map['playNextOnSwipe'];
    if (map['dontRepeatCurrentSession'] is bool) _dontRepeatCurrentSession = map['dontRepeatCurrentSession'];
    if (map['stopMusicOnCloseRecents'] is bool) _stopMusicOnCloseRecents = map['stopMusicOnCloseRecents'];
    if (map['hideVolumeBar'] is bool) _hideVolumeBar = map['hideVolumeBar'];
    if (map['hideSongStatus'] is bool) _hideSongStatus = map['hideSongStatus'];
    if (map['hideExplicitContent'] is bool) _hideExplicitContent = map['hideExplicitContent'];
    if (map['discordRichPresence'] is bool) _discordRichPresence = map['discordRichPresence'];
    if (map['discordRpcHideDetails'] is bool) _discordRpcHideDetails = map['discordRpcHideDetails'];
    if (map['discordRpcHideWhilePaused'] is bool) _discordRpcHideWhilePaused = map['discordRpcHideWhilePaused'];
    if (map['discordRpcShowWebsiteButton'] is bool) _discordRpcShowWebsiteButton = map['discordRpcShowWebsiteButton'];
    if (map['discordCustomClientId'] is String) _discordCustomClientId = map['discordCustomClientId'];
    if (map['appLanguage'] is String) _appLanguage = map['appLanguage'];

    if (map['subsonicUrl'] is String) _subsonicUrl = map['subsonicUrl'];
    if (map['subsonicUser'] is String) _subsonicUser = map['subsonicUser'];
    if (map['subsonicPass'] is String) _subsonicPass = map['subsonicPass'];

    if (map['hasCompletedOnboarding'] is bool) _hasCompletedOnboarding = map['hasCompletedOnboarding'];
    if (map['hasAcceptedTerms'] is bool) {
      _hasAcceptedTerms = map['hasAcceptedTerms'];
    } else if (_hasCompletedOnboarding) {
      // Returning users migrating from pre-v3.9.30 settings
      _hasAcceptedTerms = true;
    }
    if (map['termsAcceptedVersion'] is String) {
      _termsAcceptedVersion = map['termsAcceptedVersion'];
    }
    if (map['recentSearches'] is List) {
      _recentSearches.clear();
      _recentSearches.addAll(List<String>.from(map['recentSearches']));
    }
    if (map['recentSearchHistory'] is List) {
      _recentSearchHistory.clear();
      for (final raw in (map['recentSearchHistory'] as List)) {
        if (raw is Map) {
          _recentSearchHistory.add(Map<String, dynamic>.from(raw));
        }
      }
    } else if (_recentSearches.isNotEmpty) {
      _recentSearchHistory.clear();
      for (final q in _recentSearches) {
        _recentSearchHistory.add({
          'title': q,
          'subtitle': 'Search query',
          'coverUrl': '',
          'kind': 'query',
          'id': '',
          'query': q,
        });
      }
    }
    if (map['savedQueueState'] is Map) {
      _savedQueueState = Map<String, dynamic>.from(map['savedQueueState']);
    }

    if (map['geminiApiKey'] is String) _geminiApiKey = map['geminiApiKey'];
    if (map['geminiModel'] is String) {
      final m = map['geminiModel'] as String;
      _geminiModel = m.isNotEmpty ? m : 'gemini-3.8-flash';
    }
    if (map['geminiAiDjEnabled'] is bool) _geminiAiDjEnabled = map['geminiAiDjEnabled'];
    if (map['geminiInsightsEnabled'] is bool) _geminiInsightsEnabled = map['geminiInsightsEnabled'];
    if (map['geminiPromptMixEnabled'] is bool) _geminiPromptMixEnabled = map['geminiPromptMixEnabled'];

    if (map['checkUpdatesAutomatically'] is bool) _checkUpdatesAutomatically = map['checkUpdatesAutomatically'];
    if (map['skippedUpdateVersion'] is String) _skippedUpdateVersion = map['skippedUpdateVersion'];
    if (map['lastUpdateCheckTime'] is String) _lastUpdateCheckTime = DateTime.tryParse(map['lastUpdateCheckTime']);
    if (map['updateManifestUrl'] is String && (map['updateManifestUrl'] as String).isNotEmpty) {
      final raw = (map['updateManifestUrl'] as String).trim();
      if (raw.contains('argonmusic.vercel.app') || raw.contains('ArgonMusic/main')) {
        _updateManifestUrl = 'https://raw.githubusercontent.com/Divyaansh22312/ArgonMusic-releases/main/update.json';
      } else {
        _updateManifestUrl = raw;
      }
    }

    if (map['visualizerEnabled'] is bool) _visualizerEnabled = map['visualizerEnabled'];
    if (map['visualizerSelectedPresetId'] is String) _visualizerSelectedPresetId = map['visualizerSelectedPresetId'];
    if (map['visualizerCustomPresetsJson'] is List) {
      _visualizerCustomPresetsJson = List<String>.from(map['visualizerCustomPresetsJson']);
    }
    if (map['visualizerLyricsBackground'] is bool) _visualizerLyricsBackground = map['visualizerLyricsBackground'];
    if (map['visualizerAdaptiveQuality'] is bool) _visualizerAdaptiveQuality = map['visualizerAdaptiveQuality'];
    if (map['visualizerReduceMotion'] is bool) _visualizerReduceMotion = map['visualizerReduceMotion'];

    if (map['headsetMultiTapEnabled'] is bool) _headsetMultiTapEnabled = map['headsetMultiTapEnabled'];
    if (map['headsetPlayPauseEnabled'] is bool) _headsetPlayPauseEnabled = map['headsetPlayPauseEnabled'];
    if (map['headsetNextEnabled'] is bool) _headsetNextEnabled = map['headsetNextEnabled'];
    if (map['headsetPrevEnabled'] is bool) _headsetPrevEnabled = map['headsetPrevEnabled'];
    if (map['headsetPauseOnDisconnect'] is bool) _headsetPauseOnDisconnect = map['headsetPauseOnDisconnect'];

    if (map['minimalistMode'] is bool) _minimalistMode = map['minimalistMode'];
    if (map['minimalistArtworkFocus'] is bool) _minimalistArtworkFocus = map['minimalistArtworkFocus'];
    if (map['minimalistCompactPlayer'] is bool) _minimalistCompactPlayer = map['minimalistCompactPlayer'];
    if (map['minimalistHideBadges'] is bool) _minimalistHideBadges = map['minimalistHideBadges'];
    if (map['minimalistHairlineSurfaces'] is bool) _minimalistHairlineSurfaces = map['minimalistHairlineSurfaces'];
    if (map['cinematicFocusMode'] is bool) _cinematicFocusMode = map['cinematicFocusMode'];
    if (map['nowPlayingStyle'] is String) {
      final s = map['nowPlayingStyle'] as String;
      _nowPlayingStyle = allowedNowPlayingStyles.contains(s) ? s : 'standard';
    }
    if (map['elementBlurEnabled'] is bool) _elementBlurEnabled = map['elementBlurEnabled'];
    if (map['animationSpeedScale'] is num) {
      _animationSpeedScale = (map['animationSpeedScale'] as num).toDouble().clamp(0.5, 2.0);
    }
    if (map['lyricsAnimationStyle'] is int) {
      _lyricsAnimationStyle = (map['lyricsAnimationStyle'] as int).clamp(1, 3);
    }
    if (map['swipeRightAction'] is String) _swipeRightAction = map['swipeRightAction'];
    if (map['swipeLeftAction'] is String) _swipeLeftAction = map['swipeLeftAction'];
    if (map['cinematicThemeId'] is String && allowedCinematicThemes.contains(map['cinematicThemeId'])) {
      _cinematicThemeId = map['cinematicThemeId'];
    }
    if (map['cinematicTranslucentCover'] is bool) {
      _cinematicTranslucentCover = map['cinematicTranslucentCover'];
    }
    if (map['cinematicCoverOpacity'] is num) {
      _cinematicCoverOpacity = (map['cinematicCoverOpacity'] as num).toDouble().clamp(0.12, 0.78);
    }
    if (map['cinematicShowLyrics'] is bool) {
      _cinematicShowLyrics = map['cinematicShowLyrics'];
    }
    if (map['editorialStudioMode'] is bool) _editorialStudioMode = map['editorialStudioMode'];
    if (map['blockyUiMode'] is bool) _blockyUiMode = map['blockyUiMode'];
    if (map['preferredAudioDeviceId'] is String && (map['preferredAudioDeviceId'] as String).isNotEmpty) {
      _preferredAudioDeviceId = map['preferredAudioDeviceId'] as String;
    }
    if (map['switchAudioDeviceBetweenSongs'] is bool) {
      _switchAudioDeviceBetweenSongs = map['switchAudioDeviceBetweenSongs'] as bool;
    }
    if (map['glowingProgressBar'] is bool) {
      _glowingProgressBar = map['glowingProgressBar'] as bool;
    }
    if (map['gamingMode'] is bool) _gamingMode = map['gamingMode'] as bool;
    if (map['offlineMode'] is bool) _offlineMode = map['offlineMode'] as bool;
    if (map['downloadsSourceEnabled'] is bool) _downloadsSourceEnabled = map['downloadsSourceEnabled'] as bool;
    if (map['qobuzEnabled'] is bool) _qobuzEnabled = map['qobuzEnabled'] as bool;
    if (map['qobuzAddonUrl'] is String && (map['qobuzAddonUrl'] as String).trim().isNotEmpty) {
      _qobuzAddonUrl = (map['qobuzAddonUrl'] as String).trim();
    }
    if (map['qobuzQuality'] is String) {
      const allowedQ = {'hi-res-24', 'hi-res', 'lossless', 'mp3'};
      if (allowedQ.contains(map['qobuzQuality'])) {
        _qobuzQuality = map['qobuzQuality'] as String;
      }
    }
    if (map['losslessOnlyOnWifi'] is bool) _losslessOnlyOnWifi = map['losslessOnlyOnWifi'] as bool;
    if (map['allowAlternativeSource'] is bool) _allowAlternativeSource = map['allowAlternativeSource'] as bool;
    if (map['progressBarStyle'] is String && allowedProgressBarStyles.contains(map['progressBarStyle'])) {
      _progressBarStyle = map['progressBarStyle'] as String;
    } else {
      _progressBarStyle = _glowingProgressBar ? 'glow' : 'plain';
    }
    if (map['tactile3dEnabled'] is bool) _tactile3dEnabled = map['tactile3dEnabled'] as bool;
    if (map['hapticsEnabled'] is bool) _hapticsEnabled = map['hapticsEnabled'] as bool;
    if (map['lyrics3dMode'] is bool) _lyrics3dMode = map['lyrics3dMode'] as bool;
    if (map['floatingMiniPlayerEnabled'] is bool) _floatingMiniPlayerEnabled = map['floatingMiniPlayerEnabled'] as bool;
    if (map['smartIslandEnabled'] is bool) _smartIslandEnabled = map['smartIslandEnabled'] as bool;
    if (map['windowsSystemTrayEnabled'] is bool) _windowsSystemTrayEnabled = map['windowsSystemTrayEnabled'] as bool;
    if (map['playlistViewMode'] is String) {
      _playlistViewMode = map['playlistViewMode'] == 'cover_flow' ? 'cover_flow' : 'list';
    }
    if (map['libraryPlaylistsLayout'] is String) {
      _libraryPlaylistsLayout = map['libraryPlaylistsLayout'] == 'tree' ? 'tree' : 'grid';
    }
    if (map['rts3dEnabled'] is bool) _rts3dEnabled = map['rts3dEnabled'] as bool;
    if (map['sonicBoomEnabled'] is bool) _sonicBoomEnabled = map['sonicBoomEnabled'] as bool;
    if (map['musicVideoLyricsPosition'] is String) {
      final mvPos = map['musicVideoLyricsPosition'] as String;
      _musicVideoLyricsPosition = allowedMvLyricsPositions.contains(mvPos) ? mvPos : 'right';
    }
    if (map['windowsTaskbarMiniPlayerEnabled'] is bool) {
      _windowsTaskbarMiniPlayerEnabled = map['windowsTaskbarMiniPlayerEnabled'] as bool;
    }
    if (map['windowsTaskbarMiniPlayerPosition'] is String) {
      final tp = map['windowsTaskbarMiniPlayerPosition'] as String;
      _windowsTaskbarMiniPlayerPosition = allowedTaskbarPositions.contains(tp) ? tp : 'right';
    }
    if (map['windowsTaskbarMiniPlayerX'] is num) {
      _windowsTaskbarMiniPlayerX = (map['windowsTaskbarMiniPlayerX'] as num).toDouble();
    }
    if (map['constellationStyle'] is String) {
      final rawStyle = map['constellationStyle'] as String;
      final mappedStyle = rawStyle == 'kinetic_eclipse' ? 'kinetic_prism' : rawStyle;
      _constellationStyle = allowedConstellationStyles.contains(mappedStyle)
          ? mappedStyle
          : 'ambient_studio';
    }
    if (map['ambientEdgeGlowColor'] is int) _ambientEdgeGlowColor = map['ambientEdgeGlowColor'];
    if (map['ambientEdgeGlowIntensity'] is num) {
      _ambientEdgeGlowIntensity = (map['ambientEdgeGlowIntensity'] as num).toDouble().clamp(0.15, 1.0);
    }
    if (map['ambientEdgeGlowThickness'] is num) {
      _ambientEdgeGlowThickness = (map['ambientEdgeGlowThickness'] as num).toDouble().clamp(4.0, 28.0);
    }
    if (map['ambientEdgeDynamicColor'] is bool) _ambientEdgeDynamicColor = map['ambientEdgeDynamicColor'];
    if (map['ambientInlineLyricIcons'] is bool) _ambientInlineLyricIcons = map['ambientInlineLyricIcons'];
    if (map['amoledBlackMode'] is bool) _amoledBlackMode = map['amoledBlackMode'];
    if (map['lyricsEffect'] is String) _lyricsEffect = map['lyricsEffect'];
    if (map['lyricsFontFamily'] is String) _lyricsFontFamily = map['lyricsFontFamily'];
    if (map['lyricsCustomColor'] is int) _lyricsCustomColor = map['lyricsCustomColor'];
    if (map['lyricsHighlightColor'] is int) _lyricsHighlightColor = map['lyricsHighlightColor'];
    if (map['customPlayerButtons'] is List) {
      _customPlayerButtons = List<String>.from(map['customPlayerButtons']);
    }
    if (map['quickAddPlaylistId'] is String) _quickAddPlaylistId = map['quickAddPlaylistId'];
    if (map['quickAddPlaylistName'] is String) _quickAddPlaylistName = map['quickAddPlaylistName'];
    if (map['playbackProviderOrderCustomized'] is bool) {
      _playbackProviderOrderCustomized = map['playbackProviderOrderCustomized'];
    }
    if (map['constellationPalette'] is String) {
      _constellationPalette = allowedConstellationPalettes.contains(map['constellationPalette'])
          ? map['constellationPalette']
          : 'crimson';
    }
    if (map['constellationMotionBlur'] is bool) {
      _constellationMotionBlur = map['constellationMotionBlur'];
    }
    if (map['desktopStageScale'] is num) {
      _desktopStageScale = (map['desktopStageScale'] as num).toDouble().clamp(0.70, 2.20);
    }
    if (map['constellationShowQuote'] is bool) _constellationShowQuote = map['constellationShowQuote'];
    if (map['constellationGlowBorder'] is bool) _constellationGlowBorder = map['constellationGlowBorder'];
    if (map['constellationQuote'] is String) _constellationQuote = map['constellationQuote'];
    if (map['constellationAutoLockMinutes'] is int) {
      final m = map['constellationAutoLockMinutes'] as int;
      _constellationAutoLockMinutes = m <= 0 ? 0 : m.clamp(1, 60);
    }
    if (map['windowsLockScreenLyrics'] is bool) {
      _windowsLockScreenLyrics = map['windowsLockScreenLyrics'];
    }
    if (map['translucentCoverArtUiMode'] is bool) {
      _translucentCoverArtUiMode = map['translucentCoverArtUiMode'];
    }
    if (map['translucentCoverArtOpacity'] is num) {
      _translucentCoverArtOpacity = (map['translucentCoverArtOpacity'] as num).toDouble().clamp(0.08, 0.45);
    }
    if (map['rewindHomePopupEnabled'] is bool) {
      _rewindHomePopupEnabled = map['rewindHomePopupEnabled'];
    }
    if (map['rewindPopupDismissedYear'] is int) {
      _rewindPopupDismissedYear = map['rewindPopupDismissedYear'];
    }
    if (map['smartLyricProviderSwitch'] is bool) {
      _smartLyricProviderSwitch = map['smartLyricProviderSwitch'];
    }
    if (map['argonManEnabled'] is bool) {
      _argonManEnabled = map['argonManEnabled'];
    }
    if (map['argonManSeenGuides'] is List) {
      _argonManSeenGuides
        ..clear()
        ..addAll((map['argonManSeenGuides'] as List).map((e) => e.toString()));
    }
    if (map['pixelShiftEnabled'] is bool) _pixelShiftEnabled = map['pixelShiftEnabled'];
    if (map['holoDeckEnabled'] is bool) _holoDeckEnabled = map['holoDeckEnabled'];
    if (map['v3PermissionsPrompted'] is bool) _v3PermissionsPrompted = map['v3PermissionsPrompted'];
    if (map['tvModeEnabled'] is bool) _tvModeEnabled = map['tvModeEnabled'];
    if (map['tvInterfaceMode'] is String) {
      _tvInterfaceMode = map['tvInterfaceMode'] == 'editorial_studio' ? 'editorial_studio' : 'minimalist';
    }
    if (map['tvModeChosen'] is bool) _tvModeChosen = map['tvModeChosen'];
    if (map['tvKineticStyle'] is String && tvKineticStyles.contains(map['tvKineticStyle'])) {
      _tvKineticStyle = map['tvKineticStyle'];
    }
    if (map['tvKineticIntensity'] is num) {
      _tvKineticIntensity = (map['tvKineticIntensity'] as num).toDouble().clamp(0.2, 1.0);
    }
    if (map['tvIdleDelaySeconds'] is num) {
      _tvIdleDelaySeconds = (map['tvIdleDelaySeconds'] as num).round();
    }
    if (map['tvKineticFpsCap'] is num) {
      _tvKineticFpsCap = (map['tvKineticFpsCap'] as num).round() >= 60 ? 60 : 30;
    }
    if (map['tvLargeText'] is bool) _tvLargeText = map['tvLargeText'];
    if (map['tvHighContrast'] is bool) _tvHighContrast = map['tvHighContrast'];
    if (map['batterySaverMode'] is bool) _batterySaverMode = map['batterySaverMode'];
    if (map['adaptivePlaylistThemes'] is bool) _adaptivePlaylistThemes = map['adaptivePlaylistThemes'];
    if (map['carModeAutoDetect'] is bool) _carModeAutoDetect = map['carModeAutoDetect'];
    if (map['carModeEnabled'] is bool) _carModeEnabled = map['carModeEnabled'];
    if (map['sleepTimerFadeEnabled'] is bool) _sleepTimerFadeEnabled = map['sleepTimerFadeEnabled'];
    if (map['sleepTimerFadeDurationSec'] is int) _sleepTimerFadeDurationSec = (map['sleepTimerFadeDurationSec'] as int).clamp(5, 120);
    if (map['funNotificationsEnabled'] is bool) _funNotificationsEnabled = map['funNotificationsEnabled'];
    if (stripLegacyDiscordTokenKeys(map)) {
      _legacyDiscordTokenWiped = true;
    }
    if (map['customPlaylistCovers'] is Map) {
      _customPlaylistCovers = Map<String, dynamic>.from(map['customPlaylistCovers']);
    }
    if (map['argonIdentity'] is Map) {
      _argonIdentity = {
        ..._argonIdentity,
        ...Map<String, dynamic>.from(map['argonIdentity']),
      };
    }
    if (map['desktopWidgetEnabled'] is bool) _desktopWidgetEnabled = map['desktopWidgetEnabled'];
    if (map['desktopWidgetVinylVisualizer'] is bool) _desktopWidgetVinylVisualizer = map['desktopWidgetVinylVisualizer'];
    if (map['desktopWidgetLyrics'] is bool) _desktopWidgetLyrics = map['desktopWidgetLyrics'];
    if (map['desktopWidgetNowPlayingHub'] is bool) _desktopWidgetNowPlayingHub = map['desktopWidgetNowPlayingHub'];
    if (map['desktopWidgetAlwaysOnTop'] is bool) _desktopWidgetAlwaysOnTop = map['desktopWidgetAlwaysOnTop'];
    if (map['desktopWidgetLocked'] is bool) _desktopWidgetLocked = map['desktopWidgetLocked'];
    if (map['desktopWidgetStyle'] is String) _desktopWidgetStyle = map['desktopWidgetStyle'];
    if (map['desktopWidgetFps'] is int) _desktopWidgetFps = (map['desktopWidgetFps'] as int).clamp(15, 60);
    if (map['desktopWidgetMotionBlur'] is bool) _desktopWidgetMotionBlur = map['desktopWidgetMotionBlur'];
    if (map['desktopWidgetLyricsFont'] is String && allowedDesktopLyricsFonts.contains(map['desktopWidgetLyricsFont'])) {
      _desktopWidgetLyricsFont = map['desktopWidgetLyricsFont'];
    }
    if (map['desktopStageEnabled'] is bool) _desktopStageEnabled = map['desktopStageEnabled'];
    if (map['desktopStageBackdrop'] is String && allowedDesktopStageBackdrops.contains(map['desktopStageBackdrop'])) {
      _desktopStageBackdrop = map['desktopStageBackdrop'];
    }
    if (map['desktopWidgetVinylScale'] is num) {
      _desktopWidgetVinylScale = (map['desktopWidgetVinylScale'] as num).toDouble().clamp(0.7, 1.8);
    }
    if (map['desktopWidgetLyricsScale'] is num) {
      _desktopWidgetLyricsScale = (map['desktopWidgetLyricsScale'] as num).toDouble().clamp(0.7, 1.8);
    }
    if (map['desktopWidgetHubScale'] is num) {
      _desktopWidgetHubScale = (map['desktopWidgetHubScale'] as num).toDouble().clamp(0.7, 1.6);
    }
    if (map['desktopWidgetLyricsX'] is int) _desktopWidgetLyricsX = map['desktopWidgetLyricsX'];
    if (map['desktopWidgetLyricsY'] is int) _desktopWidgetLyricsY = map['desktopWidgetLyricsY'];
    if (map['desktopWidgetVinylX'] is int) _desktopWidgetVinylX = map['desktopWidgetVinylX'];
    if (map['desktopWidgetVinylY'] is int) _desktopWidgetVinylY = map['desktopWidgetVinylY'];
    if (map['desktopWidgetHubX'] is int) _desktopWidgetHubX = map['desktopWidgetHubX'];
    if (map['desktopWidgetHubY'] is int) _desktopWidgetHubY = map['desktopWidgetHubY'];

    notifyListeners();
  }

  String exportSettingsJson() {
    return const JsonEncoder.withIndent('  ').convert(toJson());
  }

  void importSettingsJson(String jsonStr) {
    final map = jsonDecode(jsonStr) as Map<String, dynamic>;
    fromJson(map);
    saveToFile();
  }

  void resetToDefaults() {
    _lastFmEnabled = false;
    _lastFmUsername = '';
    _lastFmSessionKey = '';
    _lastFmScrobblePercent = 50;
    _listenTogetherRoomCode = generateUniqueRoomCode();
    _listenTogetherActive = false;
    _listenTogetherRelayUrl = 'wss://relay.argonmusic.app/ws';
    _phoneRemoteRelayUrl = 'wss://argonmusic-relay.onrender.com/ws';
    _listenTogetherUsername = 'Argon Listener';
    _listenTogetherDiscordPresence = true;
    _listenTogetherAutoNudge = true;
    _listenTogetherMaxDriftMs = 1500;

    _sourcesOrder = ['local', 'subsonic', 'youtube'];
    _playbackProviderOrder = [
      'local',
      'mod:org.monochrome.music',
      'mod:in.kouzu.data.muzo',
      'mod:archive_org_flac',
      'jiosaavn',
      'youtube',
    ];
    _jiosaavnEnabled = true;
    _localLibraryEnabled = true;
    _subsonicEnabled = true;
    _youtubeEnabled = true;
    _wiFiQuality = AudioQualityTier.ultra;
    _cellularQuality = AudioQualityTier.ultra;
    _dolbyAtmosEnabled = false;

    _downloadQuality = AudioQualityTier.ultra;
    _downloadWifiOnly = true;
    _smartDownloadsLikedSongs = false;
    _customDownloadPath = null;

    _preferMusicOnlyVersion = true;
    _youtubePremiumAudio = false;
    _outputPrecision32Bit = true;
    _preferUsbDac = true;
    _bitPerfectEnabled = true;
    _predictiveCaching = true;
    _preferLosslessCopy = true;
    _losslessModulesEnabled = true;
    _loudnessNormalization = false;
    _disableOnSpeaker = true;
    _crossfadeDurationSec = 4.0;
    _automixLevel = 'Smooth';
    _skipSilence = false;
    _spatialAudio = false;
    _eightDAudio = false;
    _eightDAudioSpeedHz = 0.125;
    _volumeBoostDb = 0.0;
    _reverbEnabled = false;
    _reverbPreset = 'Off';
    _reverbRoomSize = 0.55;
    _reverbDamping = 0.40;
    _reverbWetMix = 0.28;
    _karaokeModeEnabled = false;
    _karaokeVocalCutStrength = 0.96;
    _autoEqAutoDetect = false;
    _hideAiGeneratedSongs = false;
    _userDisplayName = '';
    _resumeOnLaunch = true;
    _resumePlayingOnLaunch = false;
    _customShortcuts = {};
    _enableGlobalHotkeys = false;
    _autoplay = true;
    _eqEnabled = true;
    for (int i = 0; i < 7; i++) {
      _eqGains[i] = 0.0;
    }
    _eqPreset = 'Flat';
    _bassGain = 0.0;
    _trebleGain = 0.0;
    _audioBalance = 0.0;

    _themeMode = 'Dark';
    _accentColor = 'Gold';
    _selectedDarkTheme = 'Dark (Gold)';
    _selectedLightTheme = 'White and Gold';
    _useCustomAccent = false;
    _customAccentColor = null;
    _coverQuality = 'HD';
    _reduceTransparency = false;
    _reduceMotion = false;
    _liquidGlass = true;
    _motionBlur = true;
    _highPerformanceMode = false;
    _fullscreenCoverArt = true;
    _meshGradient = true;
    _animatedCoverArt = true;
    _animatedArtCellular = false;
    _dynamicArtTheming = false;
    _dynamicArtIntensity = 0.5;
    _statsForNerds = false;
    _syncedLyrics = true;
    _blurUnfocusedLyrics = true;
    _openLyricsInFullscreenByDefault = false;
    _lyricsFontSize = 'Medium';
    _lyricsAlignment = 'Centre';
    _lyricsBackgroundStyle = 'Album Gradient';
    _showLyricsTranslation = true;
    _defaultLyricsOffsetMs = 0;
    _lyricsSourcesOrder = [
      'YouLyPlus',
      'Apple Music',
      'Unison',
      'lrc.red',
      'OpenLyrics',
      'LRCLIB',
      'Deezer',
      'Streaming Captions',
      'Streaming Lyrics',
      'NetEase',
      'QQ Music',
      'Embedded/LRC',
      'BetterLyrics',
      'Genius',
    ];
    _lyricsSourcesEnabled = {
      'YouLyPlus': true,
      'Apple Music': true,
      'Unison': true,
      'lrc.red': true,
      'OpenLyrics': true,
      'LRCLIB': true,
      'Deezer': true,
      'Streaming Captions': true,
      'Streaming Lyrics': true,
      'NetEase': true,
      'QQ Music': true,
      'Embedded/LRC': true,
      'BetterLyrics': true,
      'Genius': true,
    };
    _translationLanguage = 'English';

    _libraryFolders.clear();
    _libraryFolders.add('D:\\Music\\FLAC');
    _filterNonMusicAudio = true;

    _cachedSongsFolder = 'Default cache directory';
    _songCacheLimitMb = 2048;
    _workOutGenres = true;

    _playNextOnSwipe = true;
    _dontRepeatCurrentSession = false;
    _stopMusicOnCloseRecents = true;
    _hideVolumeBar = false;
    _hideSongStatus = false;
    _hideExplicitContent = false;
    _discordRichPresence = true;
    _discordRpcHideDetails = false;
    _discordRpcHideWhilePaused = false;
    _discordRpcShowWebsiteButton = true;
    _discordCustomClientId = '';
    _appLanguage = 'English';

    _subsonicUrl = 'http://127.0.0.1:4533';
    _subsonicUser = '';
    _subsonicPass = '';

    _hasCompletedOnboarding = false;
    _hasAcceptedTerms = false;
    _termsAcceptedVersion = '';
    _recentSearches.clear();
    _recentSearchHistory.clear();
    _velvetBackgroundAnimation = true;
    _goldParticleEffects = true;
    _royalDynamicAlbumGlow = true;
    _royalGlassIntensity = 'Medium';
    _royalAnimationIntensity = 'Normal';
    _snowIntensity = 'Medium';
    _snowOnlyOnPlayerScreen = false;
    _favoriteThemeIds.clear();
    _autoThemeByTimeOfDay = false;
    _activeCustomThemeId = null;
    _customThemesJson.clear();
    _savedQueueState = {};

    _geminiApiKey = '';
    _geminiModel = 'gemini-3.8-flash';
    _geminiAiDjEnabled = true;
    _geminiInsightsEnabled = true;
    _geminiPromptMixEnabled = true;

    _visualizerEnabled = false;
    _visualizerSelectedPresetId = 'neon_horizon';
    _visualizerCustomPresetsJson.clear();
    _visualizerLyricsBackground = false;
    _visualizerAdaptiveQuality = true;
    _visualizerReduceMotion = false;

    _minimalistMode = false;
    _minimalistArtworkFocus = true;
    _minimalistCompactPlayer = true;
    _minimalistHideBadges = true;
    _minimalistHairlineSurfaces = true;

    _desktopWidgetEnabled = false;
    _desktopWidgetVinylVisualizer = true;
    _desktopWidgetLyrics = true;
    _desktopWidgetNowPlayingHub = true;
    _desktopWidgetAlwaysOnTop = true;
    _desktopWidgetLocked = false;
    _desktopWidgetStyle = 'neon_pink';
    _editorialStudioMode = false;
    _blockyUiMode = false;
    _preferredAudioDeviceId = 'default';
    _switchAudioDeviceBetweenSongs = false;
    _glowingProgressBar = true;
    _gamingMode = false;
    _offlineMode = false;
    _downloadsSourceEnabled = true;
    _qobuzEnabled = true;
    _qobuzAddonUrl = 'https://qbz-api.fly.dev';
    _qobuzQuality = 'hi-res';
    _losslessOnlyOnWifi = true;
    _allowAlternativeSource = true;
    _progressBarStyle = 'glow';
    _tactile3dEnabled = true;
    _hapticsEnabled = true;
    _lyrics3dMode = false;
    _floatingMiniPlayerEnabled = false;
    _smartIslandEnabled = true;
    _windowsSystemTrayEnabled = true;
    _windowsTaskbarMiniPlayerEnabled = false;
    _windowsTaskbarMiniPlayerPosition = 'right';
    _windowsTaskbarMiniPlayerX = -1.0;
    _sonicBoomEnabled = false;
    _musicVideoLyricsPosition = 'right';
    _playlistViewMode = 'list';
    _libraryPlaylistsLayout = 'grid';
    _rts3dEnabled = false;
    _constellationStyle = 'constellation';
    _constellationPalette = 'crimson';
    _constellationMotionBlur = true;
    _desktopStageScale = 1.30;
    _constellationShowQuote = true;
    _constellationGlowBorder = true;
    _constellationQuote = 'Before you start anything, learn how to finish it.';
    _constellationAutoLockMinutes = 0;
    _windowsLockScreenLyrics = true;
    _translucentCoverArtUiMode = false;
    _translucentCoverArtOpacity = 0.22;
    _rewindHomePopupEnabled = true;
    _rewindPopupDismissedYear = 0;
    _smartLyricProviderSwitch = true;
    _argonManEnabled = true;
    _argonManSeenGuides.clear();
    _desktopWidgetFps = 30;
    _desktopWidgetMotionBlur = true;
    _desktopWidgetLyricsFont = 'Segoe UI';
    _desktopStageEnabled = false;
    _desktopStageBackdrop = 'cover_art';
    _desktopWidgetVinylScale = 1.25;
    _desktopWidgetLyricsScale = 1.15;
    _desktopWidgetHubScale = 1.05;
    _desktopWidgetLyricsX = -1;
    _desktopWidgetLyricsY = -1;
    _desktopWidgetVinylX = -1;
    _desktopWidgetVinylY = -1;
    _desktopWidgetHubX = -1;
    _desktopWidgetHubY = -1;
    _tvModeEnabled = false;
    _tvInterfaceMode = 'minimalist';
    _tvModeChosen = false;
    _tvKineticStyle = 'kinetic_stack';
    _tvKineticIntensity = 0.72;
    _tvIdleDelaySeconds = 120;
    _tvKineticFpsCap = 30;
    _tvLargeText = false;
    _tvHighContrast = false;
    _musicVideoQuality = 'Auto';
    _videoAvSyncOffsetMs = 0;

    notifyListeners();
    saveToFile();
  }
}
