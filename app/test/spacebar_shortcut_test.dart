import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:argonmusic/domain/models/music_models.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Spacebar & Keyboard Shortcuts Tests (PATCH_BUGS Part 2)', () {
    testWidgets('Spacebar triggers play/pause when a button or list item has focus, but NOT while typing', (tester) async {
      int toggleCount = 0;

      bool handleGlobalKey(KeyEvent event) {
        if (event is! KeyDownEvent) return false;
        final currentFocus = FocusManager.instance.primaryFocus;
        final isTyping = currentFocus != null &&
            (currentFocus.context?.widget is EditableText ||
                currentFocus.context?.findAncestorWidgetOfExactType<EditableText>() != null);
        if (isTyping) return false;
        if (event.logicalKey == LogicalKeyboardKey.space) {
          toggleCount++;
          return true;
        }
        return false;
      }

      HardwareKeyboard.instance.addHandler(handleGlobalKey);

      final buttonFocus = FocusNode();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                ElevatedButton(
                  focusNode: buttonFocus,
                  onPressed: () {},
                  child: const Text('Action Button'),
                ),
                const TextField(
                  key: Key('search_field'),
                ),
              ],
            ),
          ),
        ),
      );

      // Focus the button
      buttonFocus.requestFocus();
      await tester.pump();
      expect(buttonFocus.hasFocus, isTrue);

      // Press Space while button is focused
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump();
      expect(toggleCount, equals(1), reason: 'Spacebar should trigger play/pause even when button is focused');

      // Now focus the text field
      await tester.tap(find.byKey(const Key('search_field')));
      await tester.pump();

      // Press Space while typing in text field
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump();
      expect(toggleCount, equals(1), reason: 'Spacebar must NOT trigger play/pause while typing in an input field');

      HardwareKeyboard.instance.removeHandler(handleGlobalKey);
      buttonFocus.dispose();
    });

    test('PlaybackContext handles separators and titles correctly', () {
      expect(PlaybackContext.isSeparator('&'), isTrue);
      expect(PlaybackContext.isSeparator(','), isTrue);
      expect(PlaybackContext.isSeparator('•'), isTrue);
      expect(PlaybackContext.isSeparator('Streaming'), isTrue);
      expect(PlaybackContext.isSeparator('   '), isTrue);
      expect(PlaybackContext.isSeparator('Rockstar'), isFalse);

      const ctxAlbum = PlaybackContext(type: PlaybackContextType.album, title: 'Rockstar');
      expect(ctxAlbum.typeLabel, equals('PLAYING FROM ALBUM'));

      const ctxSearch = PlaybackContext(type: PlaybackContextType.search, title: 'Atif Aslam');
      expect(ctxSearch.typeLabel, equals('PLAYING FROM SEARCH'));

      const ctxRadio = PlaybackContext(type: PlaybackContextType.radio, title: 'Daily Mix');
      expect(ctxRadio.typeLabel, equals('PLAYING FROM RADIO'));
    });
  });
}
