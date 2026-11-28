import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

/// Utilitas hashing PIN 4 digit menggunakan salted SHA-256.
abstract final class PinHasher {
  static final Random _secureRandom = Random.secure();

  /// Menghasilkan salt acak 16-byte dalam format hex (32 karakter).
  static String generateSalt() {
    final bytes = List<int>.generate(16, (_) => _secureRandom.nextInt(256));
    return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }

  /// Menghitung hash SHA-256 dari kombinasi `salt:pin`.
  static String hashPin(String pin, String salt) {
    final payload = utf8.encode('$salt:$pin');
    return sha256.convert(payload).toString();
  }

  /// Memverifikasi kecocokan PIN dengan perbandingan constant-time.
  static bool verifyPin(String pin, String salt, String expectedHash) {
    final actual = hashPin(pin, salt);
    if (actual.length != expectedHash.length) return false;
    var diff = 0;
    for (var i = 0; i < actual.length; i++) {
      diff |= actual.codeUnitAt(i) ^ expectedHash.codeUnitAt(i);
    }
    return diff == 0;
  }
}
