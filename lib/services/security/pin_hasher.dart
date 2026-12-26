// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:convert';
import 'dart:math';

import 'package:billbench/core/errors/app_failure.dart';
import 'package:cryptography/cryptography.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Shared provider for salted slow PIN hashing.
final pinHasherProvider = Provider<PinHasher>((Ref ref) => PinHasher());

/// Salted slow-hash engine for `shop.pin_hash` (`SECURITY.md §4.1`, `ADR-010`).
class PinHasher {
  PinHasher({
    this.iterations = defaultIterations,
    Random? random,
  }) : _random = random ?? Random.secure();

  static const String algorithmId = 'pbkdf2-sha256';
  static const int defaultIterations = 120000;
  static const int saltLengthBytes = 16;
  static const int derivedKeyBits = 256;

  static final RegExp _pinFormat = RegExp(r'^[0-9]{4,6}$');

  final int iterations;
  final Random _random;

  /// Validates [pin] (`4–6` ASCII digits) and derives a salted PBKDF2 digest
  /// encoded as `pbkdf2-sha256$<iterations>$<base64UrlSalt>$<base64UrlDigest>`.
  Future<String> hash(String pin) async {
    if (!_pinFormat.hasMatch(pin)) {
      throw const ValidationFailure('PIN must be 4 to 6 numeric digits.');
    }

    final salt = List<int>.generate(
      saltLengthBytes,
      (_) => _random.nextInt(256),
    );
    final digest = await _derive(pin, salt, iterations);

    final saltB64 = base64UrlEncode(salt);
    final digestB64 = base64UrlEncode(digest);
    return '$algorithmId\$$iterations\$$saltB64\$$digestB64';
  }

  /// Verifies [pin] against [storedHash] in constant time.
  /// Returns `false` for wrong PINs or malformed hash strings.
  Future<bool> verify(String pin, String storedHash) async {
    if (!_pinFormat.hasMatch(pin)) return false;

    final parts = storedHash.split(r'$');
    if (parts.length != 4 || parts[0] != algorithmId) {
      return false;
    }

    final parsedIterations = int.tryParse(parts[1]);
    if (parsedIterations == null || parsedIterations <= 0) {
      return false;
    }

    final List<int> salt;
    final List<int> expectedDigest;
    try {
      salt = base64Url.decode(parts[2]);
      expectedDigest = base64Url.decode(parts[3]);
    } on FormatException {
      return false;
    }

    if (salt.isEmpty || expectedDigest.isEmpty) {
      return false;
    }

    final actualDigest = await _derive(
      pin,
      salt,
      parsedIterations,
      bits: expectedDigest.length * 8,
    );
    return _constantTimeEquals(actualDigest, expectedDigest);
  }

  Future<List<int>> _derive(
    String pin,
    List<int> salt,
    int iterCount, {
    int bits = derivedKeyBits,
  }) async {
    final algorithm = Pbkdf2(
      macAlgorithm: Hmac.sha256(),
      iterations: iterCount,
      bits: bits,
    );
    final key = await algorithm.deriveKeyFromPassword(
      password: pin,
      nonce: salt,
    );
    return key.extractBytes();
  }

  bool _constantTimeEquals(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a[i] ^ b[i];
    }
    return diff == 0;
  }
}
