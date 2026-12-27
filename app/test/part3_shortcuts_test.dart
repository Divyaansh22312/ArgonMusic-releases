import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:argonmusic/core/shortcuts/app_shortcuts.dart';
import 'package:argonmusic/core/settings/app_settings.dart';
import 'package:argonmusic/presentation/controllers/player_controller.dart';
import 'package:argonmusic/presentation/widgets/settings/shortcuts_dialog.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late PlayerController controller;
  final manager = AppShortcutManager.instance;

  setUp(() {
    AppSettings.enablePersistenceTimer = false;
    AppSettings().resetToDefaults();
    manager.resetAll();
    controller = PlayerController(startPolling: false);
  });

  tearDown(() {
    controller.dispose();
  });

  group('Part 3: Keyboard Shortcuts Verification', () {
    test('1. Default keybindings remain backward-compatible (Space = play/pause)', () {
      final playPause = manager.getShortcut(AppShortcutAction.playPause);
      expect(playPause.keyId, equals(LogicalKeyboardKey.space.keyId));
      expect(playPause.displayString, equals('Space'));

      final nextTrack = manager.getShortcut(AppShortcutAction.nextTrack);
      expect(nextTrack.keyId, equals(LogicalKeyboardKey.arrowRight.keyId));
      expect(nextTrack.isCtrl, isTrue);

      final prevTrack = manager.getShortcut(AppShortcutAction.previousTrack);
      expect(prevTrack.keyId, equals(LogicalKeyboardKey.arrowLeft.keyId));
      expect(prevTrack.isCtrl, isTrue);

      final mute = manager.getShortcut(AppShortcutAction.mute);
      expect(mute.keyId, equals(LogicalKeyboardKey.keyM.keyId));
      expect(mute.displayString, equals('M'));

      final search = manager.getShortcut(AppShortcutAction.search);
      expect(search.keyId, equals(LogicalKeyboardKey.keyF.keyId));
      expect(search.isCtrl, isTrue);
    });

    test('2. Rebinding an action updates active combo and restores via resetToDefault', () {
      final customCombo = KeyCombo.fromKey(LogicalKeyboardKey.keyP, isCtrl: true);
      manager.rebind(AppShortcutAction.playPause, customCombo);

      final updated = manager.getShortcut(AppShortcutAction.playPause);
      expect(updated.keyId, equals(LogicalKeyboardKey.keyP.keyId));
      expect(updated.isCtrl, isTrue);
      expect(updated.displayString, contains('P'));

      // Reset single action
      manager.resetToDefault(AppShortcutAction.playPause);
      final reverted = manager.getShortcut(AppShortcutAction.playPause);
      expect(reverted.keyId, equals(LogicalKeyboardKey.space.keyId));
      expect(reverted.isCtrl, isFalse);
    });

    test('3. Conflict detection flags duplicate bindings and allows explicit override', () {
      // Space is already bound to playPause
      final spaceCombo = KeyCombo.fromKey(LogicalKeyboardKey.space);

      // Attempting to bind mute to Space without override should produce conflict
      final conflict = manager.checkConflict(AppShortcutAction.mute, spaceCombo);
      expect(conflict, isNotNull);
      expect(conflict!.conflictingAction, equals(AppShortcutAction.playPause));
      expect(conflict.message, contains('already bound to "Play / Pause"'));

      // rebind without override must throw StateError
      expect(
        () => manager.rebind(AppShortcutAction.mute, spaceCombo, overrideConflict: false),
        throwsA(isA<StateError>()),
      );

      // rebind with override replaces and succeeds
      manager.rebind(AppShortcutAction.mute, spaceCombo, overrideConflict: true);
      expect(manager.getShortcut(AppShortcutAction.mute).keyId, equals(LogicalKeyboardKey.space.keyId));
    });

    test('4. Persistence roundtrip preserves custom shortcuts and global hotkeys toggle', () {
      final customSearch = KeyCombo.fromKey(LogicalKeyboardKey.slash);
      manager.rebind(AppShortcutAction.search, customSearch);
      AppSettings().setEnableGlobalHotkeys(true);

      final jsonMap = AppSettings().toJson();
      expect(jsonMap['enableGlobalHotkeys'], isTrue);
      expect(jsonMap['customShortcuts'], isNotEmpty);
      expect(jsonMap['customShortcuts']['search']['keyId'], equals(LogicalKeyboardKey.slash.keyId));

      // Reset
      AppSettings().resetToDefaults();
      expect(AppSettings().enableGlobalHotkeys, isFalse);
      expect(manager.getShortcut(AppShortcutAction.search).isCtrl, isTrue);

      // Restore from json
      AppSettings().fromJson(jsonMap);
      expect(AppSettings().enableGlobalHotkeys, isTrue);
      expect(manager.getShortcut(AppShortcutAction.search).keyId, equals(LogicalKeyboardKey.slash.keyId));
      expect(manager.getShortcut(AppShortcutAction.search).isCtrl, isFalse);
    });

    test('5. JSON Import and Export Schema validation', () {
      final customSeek = KeyCombo.fromKey(LogicalKeyboardKey.keyF, isCtrl: true, isShift: true);
      manager.rebind(AppShortcutAction.seekForward5s, customSeek);

      final exported = manager.exportJson();
      expect(exported, contains('ArgonMusic.Shortcuts.v1'));
      expect(exported, contains('seek_forward_5s'));

      // Reset all
      manager.resetAll();
      expect(manager.getShortcut(AppShortcutAction.seekForward5s).isCtrl, isFalse);

      // Import back
      final success = manager.importJson(exported);
      expect(success, isTrue);
      final restored = manager.getShortcut(AppShortcutAction.seekForward5s);
      expect(restored.keyId, equals(LogicalKeyboardKey.keyF.keyId));
      expect(restored.isCtrl, isTrue);
      expect(restored.isShift, isTrue);
    });

    testWidgets('6. Scope Handling: Text-field typing is protected; media keys remain active', (tester) async {
      final textController = TextEditingController();
      final focusNode = FocusNode();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                TextField(
                  controller: textController,
                  focusNode: focusNode,
                  autofocus: true,
                ),
                const ElevatedButton(onPressed: null, child: Text('Other')),
              ],
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();
      expect(focusNode.hasFocus, isTrue);
      expect(AppShortcutManager.isTypingInTextField(), isTrue);

      // 1. Typing Space in text field should NOT trigger play/pause
      bool playPauseTriggered = false;
      controller.addListener(() {
        playPauseTriggered = true;
      });

      const spaceEvent = KeyDownEvent(
        physicalKey: PhysicalKeyboardKey.space,
        logicalKey: LogicalKeyboardKey.space,
        timeStamp: Duration.zero,
      );

      final handledSpace = manager.handleKeyEvent(spaceEvent, controller);
      expect(handledSpace, isFalse);
      expect(playPauseTriggered, isFalse);

      // 2. Typing 'M' in text field should NOT toggle mute
      const mEvent = KeyDownEvent(
        physicalKey: PhysicalKeyboardKey.keyM,
        logicalKey: LogicalKeyboardKey.keyM,
        timeStamp: Duration.zero,
      );
      final handledM = manager.handleKeyEvent(mEvent, controller);
      expect(handledM, isFalse);

      // 3. Dedicated hardware Media keys DO work while typing
      const mediaNextEvent = KeyDownEvent(
        physicalKey: PhysicalKeyboardKey.mediaTrackNext,
        logicalKey: LogicalKeyboardKey.mediaTrackNext,
        timeStamp: Duration.zero,
      );
      final handledMedia = manager.handleKeyEvent(mediaNextEvent, controller);
      expect(handledMedia, isTrue);

      // 4. When focus is unfocused, app-wide shortcuts work again
      focusNode.unfocus();
      await tester.pumpAndSettle();
      expect(AppShortcutManager.isTypingInTextField(), isFalse);

      final handledSpaceAfterUnfocus = manager.handleKeyEvent(spaceEvent, controller);
      expect(handledSpaceAfterUnfocus, isTrue);
    });

    testWidgets('7. UI: ShortcutsManagerDialog renders list, filters by query, and opens rebind', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: ShortcutsManagerDialog(),
          ),
        ),
      );

      await tester.pumpAndSettle();
      expect(find.text('Keyboard Shortcuts'), findsOneWidget);
      expect(find.text('Play / Pause'), findsOneWidget);
      expect(find.text('Space'), findsWidgets);

      // Search filter
      await tester.enterText(find.byType(TextField), 'Volume');
      await tester.pumpAndSettle();

      expect(find.text('Volume Up (+5%)'), findsOneWidget);
      expect(find.text('Volume Down (-5%)'), findsOneWidget);
      expect(find.text('Play / Pause'), findsNothing);

      // Clear search
      await tester.enterText(find.byType(TextField), '');
      await tester.pumpAndSettle();
      expect(find.text('Play / Pause'), findsOneWidget);
    });

    testWidgets('8. UI: ShortcutsCheatSheetModal displays all 4 categories and key badges', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: ShortcutsCheatSheetModal(),
          ),
        ),
      );

      await tester.pumpAndSettle();
      expect(find.text('Shortcuts Quick Reference'), findsOneWidget);
      expect(find.text('Playback'), findsOneWidget);
      expect(find.text('Audio & Track'), findsOneWidget);
      expect(find.text('Navigation & Shell'), findsOneWidget);
      expect(find.text('Views & Modals'), findsOneWidget);
      expect(find.text('Space'), findsWidgets);
    });

    test('9. Shifted punctuation aliases, KeyRepeatEvent, capture gate, and UI focus requests', () {
      // Shift + / (?) cheat sheet alias
      final cheatCombo = manager.getShortcut(AppShortcutAction.cheatSheet);
      const questionEvent = KeyDownEvent(
        physicalKey: PhysicalKeyboardKey.slash,
        logicalKey: LogicalKeyboardKey.question,
        timeStamp: Duration.zero,
      );
      expect(
        cheatCombo.matchesEvent(questionEvent, ctrlOverride: false, altOverride: false, shiftOverride: true, metaOverride: false),
        isTrue,
      );

      // KeyRepeatEvent repeats volumeUp, but does NOT repeat playPause
      final initialVol = controller.volume;
      const upRepeat = KeyRepeatEvent(
        physicalKey: PhysicalKeyboardKey.arrowUp,
        logicalKey: LogicalKeyboardKey.arrowUp,
        timeStamp: Duration(milliseconds: 100),
      );
      expect(manager.handleKeyEvent(upRepeat, controller), isTrue);
      expect(controller.volume, greaterThanOrEqualTo(initialVol));

      const spaceRepeat = KeyRepeatEvent(
        physicalKey: PhysicalKeyboardKey.space,
        logicalKey: LogicalKeyboardKey.space,
        timeStamp: Duration(milliseconds: 100),
      );
      expect(manager.handleKeyEvent(spaceRepeat, controller), isFalse);

      // Rebind capture gate pauses global shortcut dispatch
      AppShortcutManager.isCapturingShortcut = true;
      const spaceDown = KeyDownEvent(
        physicalKey: PhysicalKeyboardKey.space,
        logicalKey: LogicalKeyboardKey.space,
        timeStamp: Duration.zero,
      );
      expect(manager.handleKeyEvent(spaceDown, controller), isFalse);
      AppShortcutManager.isCapturingShortcut = false;

      // Search & Lyrics requests notify listeners
      int searchRequests = 0;
      controller.focusSearchRequestNotifier.addListener(() => searchRequests++);
      controller.requestSearchFocus();
      expect(searchRequests, equals(1));

      int lyricsRequests = 0;
      controller.toggleLyricsPanelRequestNotifier.addListener(() => lyricsRequests++);
      controller.requestToggleLyricsPanel();
      expect(lyricsRequests, equals(1));
    });
  });
}
