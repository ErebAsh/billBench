// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:typed_data';

import 'package:billbench/services/backup/backup_envelope.dart';
import 'package:billbench/services/security/kdf_service.dart';
import 'package:billbench/services/security/key_scope.dart';
import 'package:billbench/services/security/secure_bytes.dart';
import 'package:cryptography/cryptography.dart';

/// Encrypts and decrypts BillBench Backup V2 payloads using Argon2id + AES-256-GCM.
class BackupCryptoV2 {
  BackupCryptoV2({required KdfService kdfService})
      : _kdfService = kdfService; // ignore: prefer_initializing_formals

  static const String _backupDomainContext = 'billbench_backup_v2';

  final KdfService _kdfService;
  final AesGcm _aesGcm = AesGcm.with256bits();

  Future<Uint8List> encrypt({
    required Uint8List plainBytes,
    required String password,
  }) async {
    final salt = _kdfService.generateSalt(length: BackupEnvelopeV2.saltLength);
    final nonce = _kdfService.generateSalt(length: BackupEnvelopeV2.nonceLength);

    return KeyScope.withKey<Uint8List>(
      acquire: () async {
        final master = await _kdfService.deriveMasterKey(
          pin: password,
          salt: salt,
        );
        try {
          final subkey = await _kdfService.deriveSubkey(
            masterKey: master,
            context: _backupDomainContext,
          );
          return SecureBytes.fromList(subkey);
        } finally {
          master.fillRange(0, master.length, 0);
        }
      },
      action: (backupKey) async {
        final secretBox = await _aesGcm.encrypt(
          plainBytes,
          secretKey: SecretKey(backupKey),
          nonce: nonce,
        );
        return BackupEnvelopeV2(
          salt: salt,
          nonce: nonce,
          cipherText: Uint8List.fromList(secretBox.cipherText),
          macBytes: Uint8List.fromList(secretBox.mac.bytes),
        ).encode();
      },
    );
  }

  Future<Uint8List> decrypt({
    required Uint8List encryptedBytes,
    required String password,
  }) async {
    final envelope = BackupEnvelopeV2.decode(encryptedBytes);

    return KeyScope.withKey<Uint8List>(
      acquire: () async {
        final master = await _kdfService.deriveMasterKey(
          pin: password,
          salt: envelope.salt,
        );
        try {
          final subkey = await _kdfService.deriveSubkey(
            masterKey: master,
            context: _backupDomainContext,
          );
          return SecureBytes.fromList(subkey);
        } finally {
          master.fillRange(0, master.length, 0);
        }
      },
      action: (backupKey) async {
        final box = SecretBox(
          envelope.cipherText,
          nonce: envelope.nonce,
          mac: Mac(envelope.macBytes),
        );
        final clear = await _aesGcm.decrypt(
          box,
          secretKey: SecretKey(backupKey),
        );
        return Uint8List.fromList(clear);
      },
    );
  }
}
