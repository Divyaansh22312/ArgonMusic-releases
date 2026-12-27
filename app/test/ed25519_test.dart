import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:argonmusic/core/crypto/ed25519.dart';

void main() {
  group('RFC 8032 Ed25519 Verification Tests', () {
    test('RFC 8032 Test Vector 1 (empty message)', () {
      const pkHex = 'd1a8e4df38654d7ed1712e3020180e530334b29265d3d72cdf87fafdf5b7b354';
      final msg = Uint8List(0);
      const sigHex = '34a5fb3d05ea68e2b0b59af5725ddc5a21ae1646ea5b27aeb27c94847aa50990c0518df9a09a5dde36566b6722b0049c33f3bbf59ff27e9a2226a53eb793f30e';

      final valid = Ed25519.verifyHex(
        publicKeyHex: pkHex,
        message: msg,
        signatureHex: sigHex,
      );
      expect(valid, isTrue);

      // Mutated message must fail
      final invalid = Ed25519.verifyHex(
        publicKeyHex: pkHex,
        message: Uint8List.fromList([1]),
        signatureHex: sigHex,
      );
      expect(invalid, isFalse);

      // Mutated signature must fail
      final badSig = sigHex.replaceRange(0, 2, 'ff');
      expect(
        Ed25519.verifyHex(publicKeyHex: pkHex, message: msg, signatureHex: badSig),
        isFalse,
      );
    });

    test('RFC 8032 Test Vector 2 (1-byte message)', () {
      const pkHex = '3d4017c3e843895a92b70aa74d1b7ebc9c982ccf2ec4968cc0cd55f12af4660c';
      final msg = Uint8List.fromList([0x72]);
      const sigHex = '92a009a9f0d4cab8720e820b5f642540a2b27b5416503f8fb3762223ebdb69da085ac1e43e15996e458f3613d0f11d8c387b2eaeb4302aeeb00d291612bb0c00';

      final valid = Ed25519.verifyHex(
        publicKeyHex: pkHex,
        message: msg,
        signatureHex: sigHex,
      );
      expect(valid, isTrue);
    });

    test('String message verification', () {
      // Generated with standard Ed25519 tool
      const pkHex = '145568c66c14b5f23f8e29480013306d9dba558cda5edbd38a69614ce1fd1f21';
      const msg = 'hello world';
      const sigHex = '9a014af2cddf543e036d72bdaf5bbd1e05bed4f9d95c864e076e6d56cb15ef3d6de660cdc70472c607d132422c7c36b1e1f7c4b50fb869906ac604967a0c2500';

      expect(
        Ed25519.verifyStringHex(publicKeyHex: pkHex, message: msg, signatureHex: sigHex),
        isTrue,
      );
      expect(
        Ed25519.verifyStringHex(publicKeyHex: pkHex, message: 'hello world!', signatureHex: sigHex),
        isFalse,
      );
    });
  });
}
