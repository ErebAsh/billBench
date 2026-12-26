// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:convert';
import 'dart:typed_data';

/// Thrown when a `.bbbak` V2 file has an invalid magic header, version, or length.
class InvalidBackupEnvelopeException implements Exception {
  const InvalidBackupEnvelopeException(this.message);
  final String message;

  @override
  String toString() => 'InvalidBackupEnvelopeException: $message';
}

/// Binary envelope for BillBench Backup Format V2:
/// `[BBBAK2 (6B)] [version=2 (1B)] [salt (16B)] [nonce (12B)] [ciphertext+mac (>=16B)]`
class BackupEnvelopeV2 {
  const BackupEnvelopeV2({
    required this.salt,
    required this.nonce,
    required this.cipherText,
    required this.macBytes,
  });

  static final List<int> magicBytes = utf8.encode('BBBAK2');
  static const int currentVersion = 2;
  static const int saltLength = 16;
  static const int nonceLength = 12;
  static const int macLength = 16;
  static const int headerLength = 6 + 1 + saltLength + nonceLength;

  final Uint8List salt;
  final Uint8List nonce;
  final Uint8List cipherText;
  final Uint8List macBytes;

  Uint8List encode() {
    final out = BytesBuilder(copy: false)
      ..add(magicBytes)
      ..addByte(currentVersion)
      ..add(salt)
      ..add(nonce)
      ..add(cipherText)
      ..add(macBytes);
    return out.toBytes();
  }

  static BackupEnvelopeV2 decode(Uint8List raw) {
    if (raw.length < headerLength + macLength) {
      throw const InvalidBackupEnvelopeException(
        'Backup file is truncated or too small.',
      );
    }
    for (var i = 0; i < magicBytes.length; i++) {
      if (raw[i] != magicBytes[i]) {
        throw const InvalidBackupEnvelopeException(
          'Invalid backup magic header.',
        );
      }
    }
    final version = raw[magicBytes.length];
    if (version != currentVersion) {
      throw InvalidBackupEnvelopeException(
        'Unsupported backup version: $version.',
      );
    }
    var offset = magicBytes.length + 1;
    final salt = Uint8List.sublistView(raw, offset, offset + saltLength);
    offset += saltLength;
    final nonce = Uint8List.sublistView(raw, offset, offset + nonceLength);
    offset += nonceLength;
    final macStart = raw.length - macLength;
    final cipherText = Uint8List.sublistView(raw, offset, macStart);
    final macBytes = Uint8List.sublistView(raw, macStart);

    return BackupEnvelopeV2(
      salt: Uint8List.fromList(salt),
      nonce: Uint8List.fromList(nonce),
      cipherText: Uint8List.fromList(cipherText),
      macBytes: Uint8List.fromList(macBytes),
    );
  }
}
