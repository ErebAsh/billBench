// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

/// Parameters for Argon2id key derivation tuned for mobile devices.
class Argon2idParams {
  const Argon2idParams({
    this.memoryKiB = 65536,
    this.iterations = 3,
    this.parallelism = 1,
    this.hashLength = 32,
  });

  /// Lightweight parameters for fast unit testing.
  const Argon2idParams.test()
      : memoryKiB = 1024,
        iterations = 1,
        parallelism = 1,
        hashLength = 32;

  final int memoryKiB;
  final int iterations;
  final int parallelism;
  final int hashLength;
}

/// Derives 256-bit master keys and domain-separated subkeys using Argon2id + HKDF-SHA256.
class KdfService {
  KdfService({
    this.params = const Argon2idParams(),
    Random? random,
  }) : _random = random ?? Random.secure();

  final Argon2idParams params;
  final Random _random;

  /// Generates a cryptographically secure random salt of [length] bytes (default 16).
  Uint8List generateSalt({int length = 16}) {
    final salt = Uint8List(length);
    for (var i = 0; i < length; i++) {
      salt[i] = _random.nextInt(256);
    }
    return salt;
  }

  /// Derives a 32-byte master key from [pin] and [salt] using Argon2id.
  Future<Uint8List> deriveMasterKey({
    required String pin,
    required Uint8List salt,
  }) async {
    if (pin.isEmpty) {
      throw ArgumentError.value(pin, 'pin', 'PIN must not be empty.');
    }
    if (salt.length < 16) {
      throw ArgumentError.value(
        salt.length,
        'salt.length',
        'Salt must be at least 16 bytes.',
      );
    }

    final argon2id = Argon2id(
      memory: params.memoryKiB,
      parallelism: params.parallelism,
      iterations: params.iterations,
      hashLength: params.hashLength,
    );

    final secretKey = await argon2id.deriveKeyFromPassword(
      password: pin,
      nonce: salt,
    );
    final bytes = await secretKey.extractBytes();
    return Uint8List.fromList(bytes);
  }

  /// Derives a domain-separated 32-byte subkey (e.g. `db_master` or `backup_v2`)
  /// from [masterKey] using HKDF-SHA256.
  Future<Uint8List> deriveSubkey({
    required Uint8List masterKey,
    required String context,
    int length = 32,
  }) async {
    final hkdf = Hkdf(hmac: Hmac.sha256(), outputLength: length);
    final derived = await hkdf.deriveKey(
      secretKey: SecretKey(masterKey),
      info: utf8.encode(context),
      nonce: const <int>[],
    );
    final bytes = await derived.extractBytes();
    return Uint8List.fromList(bytes);
  }
}
