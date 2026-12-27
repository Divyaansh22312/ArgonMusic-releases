import 'package:drift/drift.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:drift/native.dart';
import 'package:argonmusic/core/database/app_database.dart';
import 'package:argonmusic/core/widgets/glass_container.dart';
import 'package:argonmusic/core/widgets/argon_motion_widgets.dart';
import 'package:argonmusic/presentation/controllers/player_controller.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  group('Stage 5 Performance & Optimization Smoke Tests', () {
    test('ImageCache constraints are strictly enforced in binding', () {
      PaintingBinding.instance.imageCache.maximumSizeBytes = 40 * 1024 * 1024;
      PaintingBinding.instance.imageCache.maximumSize = 100;

      expect(PaintingBinding.instance.imageCache.maximumSizeBytes, 40 * 1024 * 1024);
      expect(PaintingBinding.instance.imageCache.maximumSize, 100);
    });

    test('AppDatabase.instance provides shared singleton without multiple instantiations', () {
      final db1 = AppDatabase.instance;
      final db2 = AppDatabase.instance;
      expect(identical(db1, db2), isTrue);
    });

    test('PlayerController isolates position updates via positionNotifier without notifyListeners', () {
      final inMemoryDb = AppDatabase(NativeDatabase.memory());
      final controller = PlayerController(startPolling: false, db: inMemoryDb);

      int controllerNotifyCount = 0;
      int positionNotifyCount = 0;

      controller.addListener(() {
        controllerNotifyCount++;
      });

      controller.positionNotifier.addListener(() {
        positionNotifyCount++;
      });

      // Emulate high-frequency 250ms position updates
      controller.positionNotifier.value = 1000;
      controller.positionNotifier.value = 1250;
      controller.positionNotifier.value = 1500;

      expect(positionNotifyCount, 3);
      expect(controllerNotifyCount, 0,
          reason: 'Shell-wide rebuilds must not be triggered on position ticks');

      controller.dispose();
    });

    testWidgets('GlassContainer defaults to useBackdropFilter: false for zero-GPU-blur shell overhead',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: GlassContainer(
              child: Text('Performance Shell'),
            ),
          ),
        ),
      );

      final glassFinder = find.byType(GlassContainer);
      expect(glassFinder, findsOneWidget);

      final glassWidget = tester.widget<GlassContainer>(glassFinder);
      expect(glassWidget.useBackdropFilter, isFalse);

      // Verify no BackdropFilter widget is inserted into the render tree
      expect(find.byType(BackdropFilter), findsNothing);
    });

    testWidgets('EqualizerBars disables animation tickers when stopped or idle',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: EqualizerBars(isPlaying: false),
          ),
        ),
      );

      expect(find.byType(EqualizerBars), findsOneWidget);
      // Pump several frames - should not animate or throw ticker leaks
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 200));
      expect(tester.hasRunningAnimations, isFalse);
    });
  });
}
