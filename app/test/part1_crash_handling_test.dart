import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:argonmusic/core/services/crash_logger.dart';
import 'package:argonmusic/core/services/rust_service.dart';
import 'package:argonmusic/presentation/widgets/errors/crash_banner.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Part 1: Crash Reporting & Unwind Protection', () {
    final testCrashLog = File(CrashLogger.logPath);
    final sessionFile = File(CrashLogger.sessionMarkerPath);

    setUp(() {
      CrashLogger.resetForTesting();
      if (testCrashLog.existsSync()) testCrashLog.deleteSync();
      if (sessionFile.existsSync()) sessionFile.deleteSync();
    });

    tearDown(() {
      try {
        if (sessionFile.existsSync()) sessionFile.deleteSync();
      } catch (_) {}
    });

    test('CrashLogger sanitizes sensitive tokens and logs properly', () {
      CrashLogger.init();

      CrashLogger.logError(
        'TEST_AUTH_ERROR',
        'Request failed with cookie: SAPISID=secret_cookie_val; token=super_secret_jwt_token',
      );

      expect(testCrashLog.existsSync(), isTrue);
      final content = testCrashLog.readAsStringSync();
      expect(content.contains('[REDACTED]'), isTrue);
      expect(content.contains('secret_cookie_val'), isFalse);
      expect(content.contains('super_secret_jwt_token'), isFalse);
    });

    test('CrashLogger detects unclean exit / previous crash', () {
      // Simulate an unclean exit from a previous run
      sessionFile.createSync(recursive: true);
      sessionFile.writeAsStringSync('2026-11-09T00:00:00Z PID:99999');

      CrashLogger.init();
      expect(CrashLogger.previousCrashReport, isNotNull);

      // Acknowledge should clear the report and session file
      CrashLogger.acknowledgePreviousCrash();
      expect(CrashLogger.previousCrashReport, isNull);
      expect(sessionFile.existsSync(), isFalse);
    });

    testWidgets('CrashBanner renders "ArgonMusic closed unexpectedly, copy report"', (tester) async {
      CrashLogger.previousCrashReport = 'Simulated prior native engine crash log';

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CrashBanner(
              child: const Center(child: Text('Main Shell Content')),
            ),
          ),
        ),
      );

      // Verify banner text is present
      expect(find.text('ArgonMusic closed unexpectedly, copy report'), findsOneWidget);
      expect(find.text('Copy report'), findsOneWidget);
      expect(find.text('Main Shell Content'), findsOneWidget);

      // Tap Copy report
      await tester.tap(find.text('Copy report'));
      await tester.pump();

      // Banner should be dismissed
      expect(find.text('ArgonMusic closed unexpectedly, copy report'), findsNothing);
      expect(CrashLogger.previousCrashReport, isNull);
    });

    test('RustService marks ready and fulfills rustReady future', () async {
      RustService.markReadyForTesting();
      expect(RustService.isRustReady, isTrue);
      await expectLater(RustService.rustReady, completes);
    });
  });
}
