import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../platform/platform_media_service.dart';
import '../settings/app_settings.dart';
import '../../presentation/controllers/player_controller.dart';
import '../../presentation/shell/sidebar.dart';

/// Categories for organizing keyboard shortcuts.
enum ShortcutCategory {
  playback('Playback'),
  audio('Audio & Track'),
  navigation('Navigation & Shell'),
  view('Views & Modals');

  final String label;
  const ShortcutCategory(this.label);
}

/// All configurable shortcut actions in ArgonMusic.
enum AppShortcutAction {
  playPause(
    id: 'play_pause',
    title: 'Play / Pause',
    description: 'Toggle audio playback or pause',
    category: ShortcutCategory.playback,
  ),
  nextTrack(
    id: 'next_track',
    title: 'Next Track',
    description: 'Skip to next track in queue',
    category: ShortcutCategory.playback,
  ),
  previousTrack(
    id: 'previous_track',
    title: 'Previous Track',
    description: 'Skip to previous track in queue',
    category: ShortcutCategory.playback,
  ),
  stop(
    id: 'stop',
    title: 'Stop Playback',
    description: 'Stop active playback and reset position',
    category: ShortcutCategory.playback,
  ),
  seekForward5s(
    id: 'seek_forward_5s',
    title: 'Seek Forward 5s',
    description: 'Fast-forward active playback by 5 seconds',
    category: ShortcutCategory.playback,
  ),
  seekBackward5s(
    id: 'seek_backward_5s',
    title: 'Seek Backward 5s',
    description: 'Rewind active playback by 5 seconds',
    category: ShortcutCategory.playback,
  ),
  seekForward10s(
    id: 'seek_forward_10s',
    title: 'Seek Forward 10s',
    description: 'Fast-forward active playback by 10 seconds',
    category: ShortcutCategory.playback,
  ),
  seekBackward10s(
    id: 'seek_backward_10s',
    title: 'Seek Backward 10s',
    description: 'Rewind active playback by 10 seconds',
    category: ShortcutCategory.playback,
  ),
  speedUp(
    id: 'speed_up',
    title: 'Speed Up (+0.25x)',
    description: 'Increase playback speed multiplier by 0.25x',
    category: ShortcutCategory.playback,
  ),
  speedDown(
    id: 'speed_down',
    title: 'Speed Down (-0.25x)',
    description: 'Decrease playback speed multiplier by 0.25x',
    category: ShortcutCategory.playback,
  ),
  speedReset(
    id: 'speed_reset',
    title: 'Reset Speed (1.0x)',
    description: 'Reset playback speed to standard 1.0x',
    category: ShortcutCategory.playback,
  ),
  volumeUp(
    id: 'volume_up',
    title: 'Volume Up (+5%)',
    description: 'Increase audio output volume by 5%',
    category: ShortcutCategory.audio,
  ),
  volumeDown(
    id: 'volume_down',
    title: 'Volume Down (-5%)',
    description: 'Decrease audio output volume by 5%',
    category: ShortcutCategory.audio,
  ),
  mute(
    id: 'mute',
    title: 'Mute / Unmute',
    description: 'Toggle audio volume mute state',
    category: ShortcutCategory.audio,
  ),
  likeTrack(
    id: 'like_track',
    title: 'Like / Favorite Track',
    description: 'Add or remove active track from Liked Songs',
    category: ShortcutCategory.audio,
  ),
  search(
    id: 'search',
    title: 'Search Focus',
    description: 'Jump to search screen and focus query input',
    category: ShortcutCategory.navigation,
  ),
  settings(
    id: 'settings',
    title: 'Open Settings',
    description: 'Navigate directly to app settings screen',
    category: ShortcutCategory.navigation,
  ),
  home(
    id: 'home',
    title: 'Go to Home',
    description: 'Navigate to discovery home feed',
    category: ShortcutCategory.navigation,
  ),
  toggleQueue(
    id: 'toggle_queue',
    title: 'Toggle Queue Panel',
    description: 'Show or hide the active playback queue sidebar',
    category: ShortcutCategory.navigation,
  ),
  fullscreenPlayer(
    id: 'fullscreen_player',
    title: 'Fullscreen Player',
    description: 'Toggle immersive fullscreen Now Playing view',
    category: ShortcutCategory.view,
  ),
  miniPlayer(
    id: 'mini_player',
    title: 'Mini Player Dialog',
    description: 'Launch compact desktop floating mini-player',
    category: ShortcutCategory.view,
  ),
  lyrics(
    id: 'lyrics',
    title: 'Toggle Lyrics Panel',
    description: 'Show or hide synced lyrics right sidebar',
    category: ShortcutCategory.view,
  ),
  fullscreenLyrics(
    id: 'fullscreen_lyrics',
    title: 'Fullscreen Lyrics',
    description: 'Open or close immersive fullscreen lyrics mode',
    category: ShortcutCategory.view,
  ),
  sleepTimer(
    id: 'sleep_timer',
    title: 'Sleep Timer Modal',
    description: 'Open sleep timer duration picker modal',
    category: ShortcutCategory.view,
  ),
  themeSwitch(
    id: 'theme_switch',
    title: 'Switch Theme',
    description: 'Toggle between Dark and Light color themes',
    category: ShortcutCategory.view,
  ),
  visualizer(
    id: 'visualizer',
    title: 'Toggle Audio Visualizer',
    description: 'Open or close real-time spectrum visualizer',
    category: ShortcutCategory.view,
  ),
  bookmarks(
    id: 'bookmarks',
    title: 'Bookmarks',
    description: 'Bookmark active timestamp in currently playing track',
    category: ShortcutCategory.view,
  ),
  cheatSheet(
    id: 'cheat_sheet',
    title: 'Shortcuts Cheat Sheet',
    description: 'Show dialog of all available keyboard shortcuts',
    category: ShortcutCategory.view,
  ),
  closeModal(
    id: 'close_modal',
    title: 'Close Modal / Fullscreen',
    description: 'Dismiss open dialog, detail view, or fullscreen player',
    category: ShortcutCategory.view,
  );

  final String id;
  final String title;
  final String description;
  final ShortcutCategory category;

  const AppShortcutAction({
    required this.id,
    required this.title,
    required this.description,
    required this.category,
  });

  static AppShortcutAction? fromId(String id) {
    for (final a in values) {
      if (a.id == id) return a;
    }
    return null;
  }
}

/// Represents a single key combination (modifiers + trigger key).
class KeyCombo {
  final int keyId;
  final String keyLabel;
  final bool isCtrl;
  final bool isAlt;
  final bool isShift;
  final bool isMeta;

  const KeyCombo({
    required this.keyId,
    required this.keyLabel,
    this.isCtrl = false,
    this.isAlt = false,
    this.isShift = false,
    this.isMeta = false,
  });

  factory KeyCombo.fromKey(
    LogicalKeyboardKey key, {
    bool isCtrl = false,
    bool isAlt = false,
    bool isShift = false,
    bool isMeta = false,
  }) {
    return KeyCombo(
      keyId: key.keyId,
      keyLabel: formatKeyLabel(key),
      isCtrl: isCtrl,
      isAlt: isAlt,
      isShift: isShift,
      isMeta: isMeta,
    );
  }

  static String formatKeyLabel(LogicalKeyboardKey key) {
    if (key == LogicalKeyboardKey.space) return 'Space';
    if (key == LogicalKeyboardKey.arrowRight) return 'Right Arrow';
    if (key == LogicalKeyboardKey.arrowLeft) return 'Left Arrow';
    if (key == LogicalKeyboardKey.arrowUp) return 'Up Arrow';
    if (key == LogicalKeyboardKey.arrowDown) return 'Down Arrow';
    if (key == LogicalKeyboardKey.escape) return 'Esc';
    if (key == LogicalKeyboardKey.enter) return 'Enter';
    if (key == LogicalKeyboardKey.tab) return 'Tab';
    if (key == LogicalKeyboardKey.backspace) return 'Backspace';
    if (key == LogicalKeyboardKey.delete) return 'Delete';
    if (key == LogicalKeyboardKey.comma) return ',';
    if (key == LogicalKeyboardKey.period) return '.';
    if (key == LogicalKeyboardKey.slash) return '/';
    if (key == LogicalKeyboardKey.equal) return '=';
    if (key == LogicalKeyboardKey.minus) return '-';
    if (key == LogicalKeyboardKey.mediaPlayPause) return 'Media Play/Pause';
    if (key == LogicalKeyboardKey.mediaTrackNext) return 'Media Next';
    if (key == LogicalKeyboardKey.mediaTrackPrevious) return 'Media Prev';
    if (key == LogicalKeyboardKey.mediaStop) return 'Media Stop';

    if (key.keyLabel.isNotEmpty && key.keyLabel.trim().isNotEmpty) {
      return key.keyLabel.toUpperCase();
    }
    return key.debugName ?? 'Key';
  }

  String get displayString {
    final parts = <String>[];
    if (isCtrl) parts.add(Platform.isMacOS ? 'Cmd' : 'Ctrl');
    if (isAlt) parts.add('Alt');
    if (isShift) parts.add('Shift');
    if (isMeta && !Platform.isMacOS) parts.add('Win');
    parts.add(keyLabel);
    return parts.join(' + ');
  }

  bool matchesEvent(
    KeyEvent event, {
    bool? ctrlOverride,
    bool? altOverride,
    bool? shiftOverride,
    bool? metaOverride,
  }) {
    final ctrl = ctrlOverride ??
        (HardwareKeyboard.instance.isControlPressed ||
            HardwareKeyboard.instance.isMetaPressed);
    final alt = altOverride ?? HardwareKeyboard.instance.isAltPressed;
    final shift = shiftOverride ?? HardwareKeyboard.instance.isShiftPressed;
    final meta = metaOverride ?? HardwareKeyboard.instance.isMetaPressed;

    final incomingId = event.logicalKey.keyId;
    bool keyMatches = incomingId == keyId;
    bool effectiveShift = isShift;

    // Handle Windows US/international shifted & numpad logical key aliases
    if (!keyMatches) {
      if (keyId == LogicalKeyboardKey.slash.keyId &&
          isShift &&
          incomingId == LogicalKeyboardKey.question.keyId) {
        keyMatches = true;
      } else if (keyId == LogicalKeyboardKey.equal.keyId &&
          (incomingId == LogicalKeyboardKey.add.keyId ||
              incomingId == LogicalKeyboardKey.numpadAdd.keyId)) {
        keyMatches = true;
        if (incomingId == LogicalKeyboardKey.add.keyId) {
          effectiveShift = shift;
        }
      } else if (keyId == LogicalKeyboardKey.minus.keyId &&
          incomingId == LogicalKeyboardKey.numpadSubtract.keyId) {
        keyMatches = true;
      } else if (keyId == LogicalKeyboardKey.enter.keyId &&
          incomingId == LogicalKeyboardKey.numpadEnter.keyId) {
        keyMatches = true;
      }
    }

    if (!keyMatches) return false;
    if (isCtrl != ctrl) return false;
    if (isAlt != alt) return false;
    if (effectiveShift != shift) return false;
    if (isMeta != meta && !Platform.isMacOS) return false;

    return true;
  }

  bool matchesCombo(KeyCombo other) {
    return keyId == other.keyId &&
        isCtrl == other.isCtrl &&
        isAlt == other.isAlt &&
        isShift == other.isShift &&
        isMeta == other.isMeta;
  }

  Map<String, dynamic> toJson() => {
    'keyId': keyId,
    'keyLabel': keyLabel,
    'isCtrl': isCtrl,
    'isAlt': isAlt,
    'isShift': isShift,
    'isMeta': isMeta,
  };

  static KeyCombo? fromJson(dynamic json) {
    if (json is! Map) return null;
    final map = Map<String, dynamic>.from(json);
    final kid = map['keyId'];
    if (kid is! int) return null;
    return KeyCombo(
      keyId: kid,
      keyLabel: map['keyLabel'] as String? ?? 'Key',
      isCtrl: map['isCtrl'] as bool? ?? false,
      isAlt: map['isAlt'] as bool? ?? false,
      isShift: map['isShift'] as bool? ?? false,
      isMeta: map['isMeta'] as bool? ?? false,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is KeyCombo &&
          runtimeType == other.runtimeType &&
          keyId == other.keyId &&
          isCtrl == other.isCtrl &&
          isAlt == other.isAlt &&
          isShift == other.isShift &&
          isMeta == other.isMeta;

  @override
  int get hashCode => Object.hash(keyId, isCtrl, isAlt, isShift, isMeta);
}

/// Details about a conflicting shortcut assignment.
class ShortcutConflict {
  final AppShortcutAction conflictingAction;
  final KeyCombo combo;
  final String message;

  const ShortcutConflict({
    required this.conflictingAction,
    required this.combo,
    required this.message,
  });
}

/// Central manager for configurable keyboard shortcuts and global key dispatching.
class AppShortcutManager extends ChangeNotifier {
  static final AppShortcutManager _instance = AppShortcutManager._internal();
  factory AppShortcutManager() => _instance;
  AppShortcutManager._internal();

  static AppShortcutManager get instance => _instance;

  /// Default bindings guaranteeing backward compatibility.
  static final Map<AppShortcutAction, KeyCombo> defaultBindings = {
    AppShortcutAction.playPause: KeyCombo.fromKey(LogicalKeyboardKey.space),
    AppShortcutAction.nextTrack: KeyCombo.fromKey(LogicalKeyboardKey.arrowRight, isCtrl: true),
    AppShortcutAction.previousTrack: KeyCombo.fromKey(LogicalKeyboardKey.arrowLeft, isCtrl: true),
    AppShortcutAction.stop: KeyCombo.fromKey(LogicalKeyboardKey.period, isCtrl: true),
    AppShortcutAction.seekForward5s: KeyCombo.fromKey(LogicalKeyboardKey.arrowRight),
    AppShortcutAction.seekBackward5s: KeyCombo.fromKey(LogicalKeyboardKey.arrowLeft),
    AppShortcutAction.seekForward10s: KeyCombo.fromKey(LogicalKeyboardKey.keyK),
    AppShortcutAction.seekBackward10s: KeyCombo.fromKey(LogicalKeyboardKey.keyJ),
    AppShortcutAction.speedUp: KeyCombo.fromKey(LogicalKeyboardKey.equal, isCtrl: true),
    AppShortcutAction.speedDown: KeyCombo.fromKey(LogicalKeyboardKey.minus, isCtrl: true),
    AppShortcutAction.speedReset: KeyCombo.fromKey(LogicalKeyboardKey.keyR, isShift: true),
    AppShortcutAction.volumeUp: KeyCombo.fromKey(LogicalKeyboardKey.arrowUp),
    AppShortcutAction.volumeDown: KeyCombo.fromKey(LogicalKeyboardKey.arrowDown),
    AppShortcutAction.mute: KeyCombo.fromKey(LogicalKeyboardKey.keyM),
    AppShortcutAction.likeTrack: KeyCombo.fromKey(LogicalKeyboardKey.keyL, isAlt: true),
    AppShortcutAction.search: KeyCombo.fromKey(LogicalKeyboardKey.keyF, isCtrl: true),
    AppShortcutAction.settings: KeyCombo.fromKey(LogicalKeyboardKey.comma, isCtrl: true),
    AppShortcutAction.home: KeyCombo.fromKey(LogicalKeyboardKey.keyH, isCtrl: true),
    AppShortcutAction.toggleQueue: KeyCombo.fromKey(LogicalKeyboardKey.keyQ),
    AppShortcutAction.fullscreenPlayer: KeyCombo.fromKey(LogicalKeyboardKey.f11),
    AppShortcutAction.miniPlayer: KeyCombo.fromKey(LogicalKeyboardKey.keyP),
    AppShortcutAction.lyrics: KeyCombo.fromKey(LogicalKeyboardKey.keyL, isCtrl: true),
    AppShortcutAction.fullscreenLyrics: KeyCombo.fromKey(LogicalKeyboardKey.keyL),
    AppShortcutAction.sleepTimer: KeyCombo.fromKey(LogicalKeyboardKey.keyS),
    AppShortcutAction.themeSwitch: KeyCombo.fromKey(LogicalKeyboardKey.keyT, isCtrl: true),
    AppShortcutAction.visualizer: KeyCombo.fromKey(LogicalKeyboardKey.keyV),
    AppShortcutAction.bookmarks: KeyCombo.fromKey(LogicalKeyboardKey.keyB),
    AppShortcutAction.cheatSheet: KeyCombo.fromKey(LogicalKeyboardKey.slash, isShift: true),
    AppShortcutAction.closeModal: KeyCombo.fromKey(LogicalKeyboardKey.escape),
  };

  /// Secondary hardwired aliases that always work (strictly physical media keys)
  static bool matchesHardwiredAlias(KeyEvent event, AppShortcutAction action) {
    final key = event.logicalKey;

    switch (action) {
      case AppShortcutAction.playPause:
        return key == LogicalKeyboardKey.mediaPlayPause ||
            key == LogicalKeyboardKey.mediaPlay ||
            key == LogicalKeyboardKey.mediaPause;
      case AppShortcutAction.nextTrack:
        return key == LogicalKeyboardKey.mediaTrackNext;
      case AppShortcutAction.previousTrack:
        return key == LogicalKeyboardKey.mediaTrackPrevious;
      case AppShortcutAction.stop:
        return key == LogicalKeyboardKey.mediaStop;
      default:
        return false;
    }
  }

  /// Returns the current active KeyCombo for the specified action.
  KeyCombo getShortcut(AppShortcutAction action) {
    final custom = AppSettings().customShortcuts;
    if (custom.containsKey(action.id)) {
      final parsed = KeyCombo.fromJson(custom[action.id]);
      if (parsed != null) return parsed;
    }
    return defaultBindings[action] ?? KeyCombo.fromKey(LogicalKeyboardKey.escape);
  }

  /// Returns all current active bindings.
  Map<AppShortcutAction, KeyCombo> getAllShortcuts() {
    final result = <AppShortcutAction, KeyCombo>{};
    for (final a in AppShortcutAction.values) {
      result[a] = getShortcut(a);
    }
    return result;
  }

  /// Checks if assigning [combo] to [action] conflicts with an existing assignment.
  ShortcutConflict? checkConflict(AppShortcutAction action, KeyCombo combo) {
    for (final otherAction in AppShortcutAction.values) {
      if (otherAction == action) continue;
      final currentCombo = getShortcut(otherAction);
      if (currentCombo.matchesCombo(combo)) {
        return ShortcutConflict(
          conflictingAction: otherAction,
          combo: combo,
          message: 'The shortcut "${combo.displayString}" is already bound to "${otherAction.title}".',
        );
      }
    }
    return null;
  }

  /// Rebinds [action] to [combo]. If [overrideConflict] is true, unbinds conflicting action.
  void rebind(
    AppShortcutAction action,
    KeyCombo combo, {
    bool overrideConflict = false,
  }) {
    final conflict = checkConflict(action, combo);
    final map = Map<String, dynamic>.from(AppSettings().customShortcuts);

    if (conflict != null) {
      if (!overrideConflict) {
        throw StateError(conflict.message);
      }
      // Conflict override: reset or unbind the conflicting action
      map.remove(conflict.conflictingAction.id);
    }

    map[action.id] = combo.toJson();
    AppSettings().setCustomShortcuts(map);
    notifyListeners();
  }

  /// Resets a single shortcut to its factory default.
  void resetToDefault(AppShortcutAction action) {
    final map = Map<String, dynamic>.from(AppSettings().customShortcuts);
    if (map.containsKey(action.id)) {
      map.remove(action.id);
      AppSettings().setCustomShortcuts(map);
      notifyListeners();
    }
  }

  /// Resets all shortcuts to their factory defaults.
  void resetAll() {
    AppSettings().setCustomShortcuts({});
    notifyListeners();
  }

  /// Exports current shortcut configuration as a JSON string.
  String exportJson() {
    final shortcutsMap = <String, dynamic>{};
    for (final a in AppShortcutAction.values) {
      shortcutsMap[a.id] = getShortcut(a).toJson();
    }

    final payload = {
      'schema': 'ArgonMusic.Shortcuts.v1',
      'exportedAt': DateTime.now().toUtc().toIso8601String(),
      'shortcuts': shortcutsMap,
    };
    return const JsonEncoder.withIndent('  ').convert(payload);
  }

  /// Imports shortcuts from a JSON string. Returns true on success.
  bool importJson(String jsonStr) {
    try {
      final decoded = json.decode(jsonStr);
      if (decoded is! Map) return false;
      final rawShortcuts = decoded['shortcuts'];
      if (rawShortcuts is! Map) return false;

      final updated = <String, dynamic>{};
      for (final entry in rawShortcuts.entries) {
        final action = AppShortcutAction.fromId(entry.key.toString());
        if (action != null) {
          final combo = KeyCombo.fromJson(entry.value);
          if (combo != null) {
            updated[action.id] = combo.toJson();
          }
        }
      }

      AppSettings().setCustomShortcuts(updated);
      notifyListeners();
      return true;
    } catch (_) {
      return false;
    }
  }

  /// True while RebindShortcutDialog is capturing a new key combo.
  static bool isCapturingShortcut = false;

  /// Checks if the user is currently typing in an active, visible editable text field.
  static bool isTypingInTextField() {
    final currentFocus = FocusManager.instance.primaryFocus;
    if (currentFocus == null || !currentFocus.hasFocus) return false;
    final ctx = currentFocus.context;
    if (ctx == null || !ctx.mounted) return false;

    // Ignore stale focus from background/inactive routes or detached widgets
    final ro = ctx.findRenderObject();
    if (ro == null || !ro.attached) return false;
    final route = ModalRoute.of(ctx);
    if (route != null && !route.isCurrent) return false;

    final widget = ctx.widget;
    if (widget is EditableText) return true;
    if (ctx.findAncestorWidgetOfExactType<EditableText>() != null) return true;
    if (ctx.findAncestorStateOfType<EditableTextState>() != null) return true;
    final label = currentFocus.debugLabel;
    if (label != null &&
        (label.contains('EditableText') ||
         label.contains('TextField') ||
         label.contains('TextFormField'))) {
      return true;
    }
    return false;
  }

  static bool _isRepeatableAction(AppShortcutAction action) {
    return action == AppShortcutAction.seekForward5s ||
        action == AppShortcutAction.seekBackward5s ||
        action == AppShortcutAction.seekForward10s ||
        action == AppShortcutAction.seekBackward10s ||
        action == AppShortcutAction.volumeUp ||
        action == AppShortcutAction.volumeDown;
  }

  /// Dispatches incoming key events to matching shortcuts.
  /// Handles text-field typing suppression, hardwired media keys, and platform scopes.
  bool handleKeyEvent(
    KeyEvent event,
    PlayerController controller, {
    void Function(ShellNavPage page)? onNavigate,
    bool Function(AppShortcutAction action)? onShellAction,
  }) {
    if (isCapturingShortcut) {
      return false;
    }

    final isRepeat = event is KeyRepeatEvent;
    if (event is! KeyDownEvent && !isRepeat) {
      return false;
    }

    final isTyping = isTypingInTextField();

    // While typing in a text box, normal keys (Space, Letters, Arrows, etc.) must NEVER trigger shortcuts!
    // Only hardware media keys (Play/Pause, Next, Prev, Stop) are permitted while typing.
    if (isTyping) {
      if (isRepeat) return false;
      if (matchesHardwiredAlias(event, AppShortcutAction.playPause)) {
        controller.togglePlayPause();
        return true;
      }
      if (matchesHardwiredAlias(event, AppShortcutAction.nextTrack)) {
        controller.next();
        return true;
      }
      if (matchesHardwiredAlias(event, AppShortcutAction.previousTrack)) {
        controller.previous();
        return true;
      }
      if (matchesHardwiredAlias(event, AppShortcutAction.stop)) {
        controller.stop();
        return true;
      }
      return false;
    }

    // Check hardwired media key aliases first (always active regardless of custom bindings)
    if (!isRepeat) {
      if (matchesHardwiredAlias(event, AppShortcutAction.playPause)) {
        controller.togglePlayPause();
        return true;
      }
      if (matchesHardwiredAlias(event, AppShortcutAction.nextTrack)) {
        controller.next();
        return true;
      }
      if (matchesHardwiredAlias(event, AppShortcutAction.previousTrack)) {
        controller.previous();
        return true;
      }
      if (matchesHardwiredAlias(event, AppShortcutAction.stop)) {
        controller.stop();
        return true;
      }
    }

    // Match against active shortcut bindings
    for (final action in AppShortcutAction.values) {
      if (isRepeat && !_isRepeatableAction(action)) continue;
      final combo = getShortcut(action);
      if (combo.matchesEvent(event)) {
        // Let shell action delegate handle UI-specific actions first
        if (onShellAction != null && onShellAction(action)) {
          return true;
        }

        // Direct execution for playback/audio/navigation actions
        switch (action) {
          case AppShortcutAction.playPause:
            controller.togglePlayPause();
            return true;
          case AppShortcutAction.nextTrack:
            controller.next();
            return true;
          case AppShortcutAction.previousTrack:
            controller.previous();
            return true;
          case AppShortcutAction.stop:
            controller.stop();
            return true;
          case AppShortcutAction.seekForward5s:
            if (!controller.isLiveOrUnknownDuration && controller.durationMs > 0) {
              final target = (controller.positionMs + 5000).clamp(0, controller.durationMs);
              controller.seek(target);
            }
            return true;
          case AppShortcutAction.seekBackward5s:
            if (!controller.isLiveOrUnknownDuration && controller.durationMs > 0) {
              final target = (controller.positionMs - 5000).clamp(0, controller.durationMs);
              controller.seek(target);
            }
            return true;
          case AppShortcutAction.seekForward10s:
            if (!controller.isLiveOrUnknownDuration && controller.durationMs > 0) {
              final target = (controller.positionMs + 10000).clamp(0, controller.durationMs);
              controller.seek(target);
            }
            return true;
          case AppShortcutAction.seekBackward10s:
            if (!controller.isLiveOrUnknownDuration && controller.durationMs > 0) {
              final target = (controller.positionMs - 10000).clamp(0, controller.durationMs);
              controller.seek(target);
            }
            return true;
          case AppShortcutAction.speedUp:
            controller.setSpeed((controller.speed + 0.25).clamp(0.25, 3.0));
            return true;
          case AppShortcutAction.speedDown:
            controller.setSpeed((controller.speed - 0.25).clamp(0.25, 3.0));
            return true;
          case AppShortcutAction.speedReset:
            controller.setSpeed(1.0);
            return true;
          case AppShortcutAction.volumeUp:
            controller.setVolume((controller.volume + 0.05).clamp(0.0, 1.0));
            return true;
          case AppShortcutAction.volumeDown:
            controller.setVolume((controller.volume - 0.05).clamp(0.0, 1.0));
            return true;
          case AppShortcutAction.mute:
            PlatformMediaService.instance.toggleMute(controller);
            return true;
          case AppShortcutAction.likeTrack:
            if (controller.currentTrack != null) {
              controller.toggleLikeTrack(controller.currentTrack!);
            }
            return true;
          case AppShortcutAction.search:
            onNavigate?.call(ShellNavPage.search);
            controller.requestSearchFocus();
            return true;
          case AppShortcutAction.settings:
            onNavigate?.call(ShellNavPage.settings);
            return true;
          case AppShortcutAction.home:
            onNavigate?.call(ShellNavPage.home);
            return true;
          case AppShortcutAction.toggleQueue:
            controller.toggleRightPanel();
            return true;
          case AppShortcutAction.lyrics:
            if (!controller.isRightPanelOpen) {
              controller.toggleRightPanel();
            }
            controller.requestToggleLyricsPanel();
            return true;
          case AppShortcutAction.themeSwitch:
            final current = AppSettings().themeMode;
            AppSettings().setThemeMode(current == 'Dark' ? 'Light' : 'Dark');
            return true;
          default:
            break;
        }
      }
    }

    return false;
  }
}
