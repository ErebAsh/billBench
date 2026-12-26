// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:io';

import 'package:billbench/services/security/crypto_wipe_service.dart';
import 'package:billbench/services/security/kdf_service.dart';
import 'package:billbench/services/security/keystore_vault.dart';
import 'package:flutter_test/flutter_test.dart';

class _InMemoryStore implements SecureKeyValueStore {
  final Map<String, String> _map = {};

  @override
  Future<void> delete({required String key}) async => _map.remove(key);

  @override
  Future<void> deleteAll() async => _map.clear();

  @override
  Future<String?> read({required String key}) async => _map[key];

  @override
  Future<void> write({required String key, required String value}) async {
    _map[key] = value;
  }
}

void main() {
  group('CryptoWipeService', () {
    test('does not trigger when opt-in is false, wipes DB & keys at 10th failure when true',
        () async {
      final tempDir = await Directory.systemTemp.createTemp('bb_wipe_test_');
      addTearDown(() async {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });

      final store = _InMemoryStore();
      final vault = KeystoreVault(
        store: store,
        kdfService: KdfService(params: const Argon2idParams.test()),
      );
      await vault.getOrCreateSalt();
      await vault.writeKeyVersion(2);

      final dbFile = File('${tempDir.path}/billbench.sqlite');
      final walFile = File('${dbFile.path}-wal');
      final stagingDir = Directory('${tempDir.path}/staging');
      await dbFile.writeAsString('encrypted-db-bytes');
      await walFile.writeAsString('wal-bytes');
      await stagingDir.create();

      final wipeService = CryptoWipeService(vault: vault);

      expect(
        wipeService.shouldWipe(optInEnabled: false, failedAttempts: 10),
        isFalse,
      );
      expect(
        wipeService.shouldWipe(optInEnabled: true, failedAttempts: 9),
        isFalse,
      );
      expect(
        wipeService.shouldWipe(optInEnabled: true, failedAttempts: 10),
        isTrue,
      );

      await wipeService.executeWipe(
        databaseFile: dbFile,
        stagingDir: stagingDir,
      );

      expect(await dbFile.exists(), isFalse);
      expect(await walFile.exists(), isFalse);
      expect(await stagingDir.exists(), isFalse);
      expect(await store.read(key: KeystoreVault.saltKey), isNull);
    });
  });
}
