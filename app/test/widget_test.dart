import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:argonmusic/main.dart';
import 'package:argonmusic/core/settings/app_settings.dart';
import 'package:argonmusic/core/widgets/glass_container.dart';
import 'package:argonmusic/presentation/controllers/player_controller.dart';

void main() {
  testWidgets('ArgonMusicApp shell smoke test', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final controller = PlayerController(startPolling: false);
    addTearDown(controller.dispose);

    await tester.pumpWidget(ArgonMusicApp(playerController: controller));
    await tester.pumpAndSettle();

    // Verify Brand Logo
    expect(find.text('ArgonMusic'), findsOneWidget);

    // Verify Left Navigation
    expect(find.text('Home'), findsOneWidget);
    expect(find.text('Explore'), findsOneWidget);
    expect(find.text('Search'), findsOneWidget);
    expect(find.text('Library'), findsOneWidget);
    expect(find.text('Settings'), findsOneWidget);

    // Verify Player Bar
    expect(find.text('No Track Playing'), findsOneWidget);
  });

  testWidgets('GlassContainer responds to reduceTransparency', (WidgetTester tester) async {
    final settings = AppSettings();
    settings.setReduceTransparency(false);

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: GlassContainer(
            useBackdropFilter: true,
            child: Text('Glass Child'),
          ),
        ),
      ),
    );

    expect(find.text('Glass Child'), findsOneWidget);
    expect(find.byType(BackdropFilter), findsOneWidget);

    // Turn reduceTransparency ON
    settings.setReduceTransparency(true);
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: GlassContainer(
            useBackdropFilter: true,
            child: Text('Glass Child'),
          ),
        ),
      ),
    );

    expect(find.text('Glass Child'), findsOneWidget);
    // BackdropFilter should be disabled in solid surface mode
    expect(find.byType(BackdropFilter), findsNothing);
  });
}
