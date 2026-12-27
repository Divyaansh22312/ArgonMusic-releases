import 'dart:io';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('PATCH_FIXES_2 Part 8: Rename "AI Mixes" to "Mixes"', () {
    test('No Dart file in lib/ contains user-facing string "AI Mixes" or "AI Mix"', () {
      final libDir = Directory('lib');
      expect(libDir.existsSync(), isTrue);

      final stringLiteralPattern = RegExp(
        r'''(['"])(?:(?=(\\?))\2.)*?\1''',
        multiLine: false,
      );
      final forbiddenPattern = RegExp(r'\bai\s+mix(?:es)?\b', caseSensitive: false);
      final violations = <String>[];

      for (final entity in libDir.listSync(recursive: true)) {
        if (entity is! File || !entity.path.endsWith('.dart')) continue;
        final lines = entity.readAsLinesSync();
        for (int i = 0; i < lines.length; i++) {
          final line = lines[i];
          if (line.trimLeft().startsWith('//')) continue;
          for (final match in stringLiteralPattern.allMatches(line)) {
            final literal = match.group(0) ?? '';
            if (forbiddenPattern.hasMatch(literal)) {
              violations.add('${entity.path}:${i + 1}: $literal');
            }
          }
        }
      }

      expect(
        violations,
        isEmpty,
        reason: 'Found forbidden "AI Mixes"/"AI Mix" string literals:\n${violations.join('\n')}',
      );
    });
  });
}
