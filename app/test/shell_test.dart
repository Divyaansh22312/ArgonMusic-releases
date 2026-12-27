import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:argonmusic/core/settings/app_settings.dart';
import 'package:argonmusic/presentation/controllers/player_controller.dart';
import 'package:argonmusic/presentation/shell/desktop_shell.dart';
import 'package:argonmusic/presentation/shell/sidebar.dart';
import 'package:argonmusic/presentation/shell/bottom_player_bar.dart';

void main() {
  testWidgets('DesktopShell navigation and responsive layout test', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final controller = PlayerController(startPolling: false);
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: DesktopShell(controller: controller),
      ),
    );
    await tester.pumpAndSettle();

    // Verify initial Home state
    expect(find.byType(ArgonSidebar), findsOneWidget);
    expect(find.byType(ArgonBottomPlayerBar), findsOneWidget);

    // Navigate to Search
    await tester.tap(find.text('Search'));
    await tester.pumpAndSettle();
    expect(find.text('What do you want to play? (Tracks, artists, albums...)'), findsOneWidget);

    // Navigate to Settings (center pane is < 850px wide so drilldown mode is active)
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Audio'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Audio'));
    await tester.pumpAndSettle();
    expect(find.text('Bit-Perfect Mode (Exclusive WASAPI Output)'), findsOneWidget);
    await tester.ensureVisible(find.text('Settings').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Settings').last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Performance'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Performance'));
    await tester.pumpAndSettle();
    expect(find.text('Reduce Transparency'), findsOneWidget);
    expect(find.text('Reduce Motion'), findsOneWidget);

    // Toggle Reduce Transparency (SettingsScreen uses custom _buildSwitchTile InkWell)
    final transparencyRow = find.text('Reduce Transparency');
    await tester.ensureVisible(transparencyRow);
    await tester.tap(transparencyRow);
    await tester.pumpAndSettle();
    expect(AppSettings().reduceTransparency, isTrue);

    // Toggle Reduce Motion
    final motionRow = find.text('Reduce Motion');
    await tester.ensureVisible(motionRow);
    await tester.tap(motionRow);
    await tester.pumpAndSettle();
    expect(AppSettings().reduceMotion, isTrue);

    // Reset settings for cleanliness
    AppSettings().setReduceTransparency(false);
    AppSettings().setReduceMotion(false);
  });

  testWidgets('DesktopShell collapses right panel in compact widths', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(900, 700); // Below 1050 threshold
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final controller = PlayerController(startPolling: false);
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: DesktopShell(controller: controller),
      ),
    );
    await tester.pumpAndSettle();

    // Now Playing panel should be collapsed in compact mode
    expect(find.text('Now Playing'), findsNothing);

    // Resize to large width
    tester.view.physicalSize = const Size(1400, 900);
    await tester.pumpWidget(
      MaterialApp(
        home: DesktopShell(controller: controller),
      ),
    );
    await tester.pumpAndSettle();

    // Now Playing panel should be visible
    expect(find.text('Now Playing'), findsOneWidget);
  });
}
