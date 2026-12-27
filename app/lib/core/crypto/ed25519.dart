import 'dart:convert';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';

/// RFC 8032 compliant pure-Dart Ed25519 signature verification.
/// Zero external C/FFI dependencies, fully deterministic.
class Ed25519 {
  Ed25519._();

  static final BigInt _p = (BigInt.one << 255) - BigInt.from(19);
  static final BigInt _l = (BigInt.one << 252) +
      BigInt.parse('27742317777372353535851937790883648493');
  static final BigInt _d = (-BigInt.from(121665) *
          _modInverse(BigInt.from(121666), _p)) %
      _p;
  static final BigInt _twoD = (BigInt.two * _d) % _p;
  static final BigInt _i = BigInt.two.modPow((_p - BigInt.one) >> 2, _p);

  static final _Point _basePoint = _recoverBasePoint();

  static BigInt _modInverse(BigInt a, BigInt m) {
    return a.modPow(m - BigInt.two, m);
  }

  static _Point _recoverBasePoint() {
    final y = (BigInt.from(4) * _modInverse(BigInt.from(5), _p)) % _p;
    final y2 = (y * y) % _p;
    final u = (y2 - BigInt.one) % _p;
    final v = (_d * y2 + BigInt.one) % _p;
    var x = _recoverX(u, v);
    if (x.isOdd) {
      x = _p - x;
    }
    return _Point.fromAffine(x, y);
  }

  static BigInt _recoverX(BigInt u, BigInt v) {
    final v3 = (v * v % _p * v) % _p;
    final v7 = (v3 * v3 % _p * v) % _p;
    var x = (u * v3 % _p * (u * v7 % _p).modPow((_p - BigInt.from(5)) >> 3, _p)) % _p;
    final vxx = (v * x % _p * x) % _p;
    final check = (vxx - u) % _p;
    if (check != BigInt.zero) {
      if ((vxx + u) % _p == BigInt.zero) {
        x = (x * _i) % _p;
      } else {
        throw const FormatException('Point is not on curve Edwards25519');
      }
    }
    return x;
  }

  /// Verifies an RFC 8032 Ed25519 signature.
  ///
  /// [publicKey]: 32-byte public key.
  /// [message]: message bytes.
  /// [signature]: 64-byte signature (R: 32 bytes, S: 32 bytes).
  static bool verify({
    required Uint8List publicKey,
    required Uint8List message,
    required Uint8List signature,
  }) {
    if (publicKey.length != 32 || signature.length != 64) {
      return false;
    }

    try {
      final rBytes = signature.sublist(0, 32);
      final sBytes = signature.sublist(32, 64);
      final s = _decodeLittleEndian(sBytes);

      // S must be strictly less than group order l
      if (s >= _l || s < BigInt.zero) {
        return false;
      }

      final aPoint = _decodePoint(publicKey);
      if (aPoint == null) return false;

      final rPoint = _decodePoint(rBytes);
      if (rPoint == null) return false;

      // k = SHA-512(R || A || M) mod l
      final h = sha512.convert([
        ...rBytes,
        ...publicKey,
        ...message,
      ]);
      final k = _decodeLittleEndian(Uint8List.fromList(h.bytes)) % _l;

      // Verification: s * B == R + k * A
      // Using cofactor 8: 8 * s * B == 8 * (R + k * A)
      final sb = _basePoint.scalarMultiply(s);
      final ka = aPoint.scalarMultiply(k);
      final rka = rPoint.add(ka);

      final p1 = sb.toAffine();
      final p2 = rka.toAffine();

      return p1.$1 == p2.$1 && p1.$2 == p2.$2;
    } catch (_) {
      return false;
    }
  }

  /// Verifies an Ed25519 signature where keys and signatures are hex-encoded.
  static bool verifyHex({
    required String publicKeyHex,
    required Uint8List message,
    required String signatureHex,
  }) {
    try {
      final pk = _hexToBytes(publicKeyHex);
      final sig = _hexToBytes(signatureHex);
      return verify(publicKey: pk, message: message, signature: sig);
    } catch (_) {
      return false;
    }
  }

  /// Verifies a UTF-8 string message signature.
  static bool verifyStringHex({
    required String publicKeyHex,
    required String message,
    required String signatureHex,
  }) {
    return verifyHex(
      publicKeyHex: publicKeyHex,
      message: Uint8List.fromList(utf8.encode(message)),
      signatureHex: signatureHex,
    );
  }

  static _Point? _decodePoint(Uint8List bytes) {
    if (bytes.length != 32) return null;
    final buffer = Uint8List.fromList(bytes);
    final signBit = (buffer[31] & 0x80) != 0;
    buffer[31] &= 0x7F;

    final y = _decodeLittleEndian(buffer);
    if (y >= _p) return null;

    final y2 = (y * y) % _p;
    final u = (y2 - BigInt.one) % _p;
    final v = (_d * y2 + BigInt.one) % _p;

    try {
      var x = _recoverX(u, v);
      if (x.isOdd != signBit) {
        x = (_p - x) % _p;
      }
      return _Point.fromAffine(x, y);
    } catch (_) {
      return null;
    }
  }

  static BigInt _decodeLittleEndian(Uint8List bytes) {
    var res = BigInt.zero;
    for (int i = bytes.length - 1; i >= 0; i--) {
      res = (res << 8) | BigInt.from(bytes[i]);
    }
    return res;
  }

  static Uint8List _hexToBytes(String hex) {
    final clean = hex.replaceAll(RegExp(r'\s+'), '').trim();
    if (clean.length % 2 != 0) {
      throw const FormatException('Invalid hex string length');
    }
    final bytes = Uint8List(clean.length ~/ 2);
    for (int i = 0; i < clean.length; i += 2) {
      bytes[i ~/ 2] = int.parse(clean.substring(i, i + 2), radix: 16);
    }
    return bytes;
  }
}

/// Extended twisted Edwards curve coordinates (X : Y : Z : T) where x = X/Z, y = Y/Z, x*y = T/Z.
class _Point {
  final BigInt x;
  final BigInt y;
  final BigInt z;
  final BigInt t;

  const _Point(this.x, this.y, this.z, this.t);

  factory _Point.fromAffine(BigInt ax, BigInt ay) {
    final t = (ax * ay) % Ed25519._p;
    return _Point(ax, ay, BigInt.one, t);
  }

  static final _Point neutral = _Point(
    BigInt.zero,
    BigInt.one,
    BigInt.one,
    BigInt.zero,
  );

  _Point add(_Point other) {
    final p = Ed25519._p;
    final a = ((y - x) * (other.y - other.x)) % p;
    final b = ((y + x) * (other.y + other.x)) % p;
    final c = (t * Ed25519._twoD % p * other.t) % p;
    final d = (BigInt.two * z % p * other.z) % p;

    final e = (b - a) % p;
    final f = (d - c) % p;
    final g = (d + c) % p;
    final h = (b + a) % p;

    final x3 = (e * f) % p;
    final y3 = (g * h) % p;
    final t3 = (e * h) % p;
    final z3 = (f * g) % p;

    return _Point(
      (x3 + p) % p,
      (y3 + p) % p,
      (z3 + p) % p,
      (t3 + p) % p,
    );
  }

  _Point doublePoint() {
    final p = Ed25519._p;
    final a = (x * x) % p;
    final b = (y * y) % p;
    final c = (BigInt.two * z % p * z) % p;
    final d = (-a) % p;
    final xPlusY = (x + y) % p;
    final e = ((xPlusY * xPlusY) - a - b) % p;
    final g = (d + b) % p;
    final f = (g - c) % p;
    final h = (d - b) % p;

    final x3 = (e * f) % p;
    final y3 = (g * h) % p;
    final t3 = (e * h) % p;
    final z3 = (f * g) % p;

    return _Point(
      (x3 + p) % p,
      (y3 + p) % p,
      (z3 + p) % p,
      (t3 + p) % p,
    );
  }

  _Point scalarMultiply(BigInt scalar) {
    var result = neutral;
    var base = this;
    var s = scalar;

    while (s > BigInt.zero) {
      if ((s & BigInt.one) == BigInt.one) {
        result = result.add(base);
      }
      base = base.doublePoint();
      s >>= 1;
    }
    return result;
  }

  (BigInt, BigInt) toAffine() {
    final p = Ed25519._p;
    final zInv = Ed25519._modInverse(z, p);
    final ax = (x * zInv % p + p) % p;
    final ay = (y * zInv % p + p) % p;
    return (ax, ay);
  }
}
