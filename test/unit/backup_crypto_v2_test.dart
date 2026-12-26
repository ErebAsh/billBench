// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:convert';
import 'dart:typed_data';

import 'package:billbench/services/backup/backup_crypto_v2.dart';
import 'package:billbench/services/backup/backup_envelope.dart';
import 'package:billbench/services/security/kdf_service.dart';
import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('BackupCryptoV2 (Argon2id + AES-256-GCM)', () {
    final crypto = BackupCryptoV2(
      kdfService: KdfService(params: const Argon2idParams.test()),
    );

    test('round-trips payload and uses unique salt/nonce per export', () async {
      final plain = Uint8List.fromList(utf8.encode('{"bills":10,"paise":5000}'));

      final enc1 = await crypto.encrypt(plainBytes: plain, password: 'shop-pass-1');
      final enc2 = await crypto.encrypt(plainBytes: plain, password: 'shop-pass-1');

      expect(enc1, isNot(equals(enc2)));

      final dec1 = await crypto.decrypt(encryptedBytes: enc1, password: 'shop-pass-1');
      expect(dec1, equals(plain));
    });

    test('rejects wrong password and bit-flip tampering', () async {
      final plain = Uint8List.fromList(utf8.encode('sensitive-khata-data'));
      final enc = await crypto.encrypt(plainBytes: plain, password: 'correct-pass');

      await expectLater(
        () => crypto.decrypt(encryptedBytes: enc, password: 'wrong-pass'),
        throwsA(isA<SecretBoxAuthenticationError>()),
      );

      final tampered = Uint8List.fromList(enc);
      tampered[tampered.length - 1] ^= 0x01;
      await expectLater(
        () => crypto.decrypt(encryptedBytes: tampered, password: 'correct-pass'),
        throwsA(isA<SecretBoxAuthenticationError>()),
      );

      final badHeader = Uint8List.fromList(enc);
      badHeader[0] = 0x00;
      await expectLater(
        () => crypto.decrypt(encryptedBytes: badHeader, password: 'correct-pass'),
        throwsA(isA<InvalidBackupEnvelopeException>()),
      );
    });
  });
}
