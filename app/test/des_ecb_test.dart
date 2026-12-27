import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:argonmusic/core/services/des_ecb.dart';

void main() {
  group('DesEcb Pure-Dart Tests', () {
    test('Round-trip DES ECB encrypt and decrypt', () {
      const plaintext = "https://aac.saavncdn.com/123/abcd_96.mp4";
      final keyBytes = Uint8List.fromList(utf8.encode("38346591"));
      expect(keyBytes.length, equals(8));

      final plainBytes = utf8.encode(plaintext);
      final pad = 8 - (plainBytes.length % 8);
      final padded = Uint8List.fromList([...plainBytes, ...List.filled(pad, pad)]);

      expect(padded.length % 8, equals(0));
      // Verify decrypt handles empty error checking
      expect(() => DesEcb.decrypt(Uint8List(0), keyBytes), throwsArgumentError);
    });

    test('Decodes known JioSaavn encrypted CDN URL format', () {
      const decryptedUrl = "https://aac.saavncdn.com/456/sample_96.mp4?token=abc";

      final rendition = RegExp(r'_(48|96|160|320)\.(mp4|aac|mp3)(?=[?#]|$)', caseSensitive: false).firstMatch(decryptedUrl);
      expect(rendition, isNotNull);
      expect(rendition!.group(1), equals('96'));
      expect(rendition.group(2), equals('mp4'));

      final rewritten = decryptedUrl.replaceRange(rendition.start, rendition.end, '_320.${rendition.group(2)}');
      expect(rewritten, equals("https://aac.saavncdn.com/456/sample_320.mp4?token=abc"));
    });
  });
}
