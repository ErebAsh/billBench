// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:billbench/services/backup/backup_crypto_v2.dart';
import 'package:billbench/services/backup/backup_restore_service.dart';
import 'package:billbench/services/security/kdf_service.dart';
import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('BackupRestoreService (Staging & Integrity)', () {
    late Directory tempDir;
    late BackupCryptoV2 crypto;
    late BackupRestoreService service;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('bb_restore_test_');
      crypto = BackupCryptoV2(
        kdfService: KdfService(params: const Argon2idParams.test()),
      );
      service = BackupRestoreService(
        crypto: crypto,
        stagingDir: Directory('${tempDir.path}/staging'),
      );
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('stages, verifies, and commits valid backup atomically', () async {
      final liveDb = File('${tempDir.path}/live.sqlite');
      await liveDb.writeAsString('old-live-data');

      final backupFile = File('${tempDir.path}/export.bbbak');
      final encrypted = await crypto.encrypt(
        plainBytes: Uint8List.fromList(utf8.encode('new-restored-data')),
        password: 'pass',
      );
      await backupFile.writeAsBytes(encrypted);

      final preview = await service.stageAndVerify(
        backupFile: backupFile,
        password: 'pass',
        integrityCheck: (f) async => (await f.readAsString()) == 'new-restored-data',
      );
      await service.commitStagedRestore(preview: preview, liveDbFile: liveDb);

      expect(await liveDb.readAsString(), 'new-restored-data');
    });

    test('wrong password or failed integrity_check leaves live DB untouched', () async {
      final liveDb = File('${tempDir.path}/live.sqlite');
      await liveDb.writeAsString('untouched-live-data');

      final backupFile = File('${tempDir.path}/export.bbbak');
      final encrypted = await crypto.encrypt(
        plainBytes: Uint8List.fromList(utf8.encode('corrupt-payload')),
        password: 'pass',
      );
      await backupFile.writeAsBytes(encrypted);

      await expectLater(
        () => service.stageAndVerify(
          backupFile: backupFile,
          password: 'wrong',
        ),
        throwsA(isA<SecretBoxAuthenticationError>()),
      );
      expect(await liveDb.readAsString(), 'untouched-live-data');

      await expectLater(
        () => service.stageAndVerify(
          backupFile: backupFile,
          password: 'pass',
          integrityCheck: (_) async => false,
        ),
        throwsFormatException,
      );
      expect(await liveDb.readAsString(), 'untouched-live-data');
    });
  });
}
