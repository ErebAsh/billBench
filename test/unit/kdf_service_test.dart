// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:typed_data';

import 'package:billbench/services/security/kdf_service.dart';
import 'package:billbench/services/security/keystore_vault.dart';
import 'package:flutter_test/flutter_test.dart';

class _InMemorySecureStore implements SecureKeyValueStore {
  final Map<String, String> _data = {};

  @override
  Future<void> delete({required String key}) async => _data.remove(key);

  @override
  Future<void> deleteAll() async => _data.clear();

  @override
  Future<String?> read({required String key}) async => _data[key];

  @override
  Future<void> write({required String key, required String value}) async {
    _data[key] = value;
  }
}

void main() {
  group('KdfService (Argon2id + HKDF)', () {
    final kdf = KdfService(params: const Argon2idParams.test());

    test('deriveMasterKey is deterministic for same PIN and salt', () async {
      final salt = Uint8List.fromList(List<int>.generate(16, (i) => i + 1));
      final key1 = await kdf.deriveMasterKey(pin: '1234', salt: salt);
      final key2 = await kdf.deriveMasterKey(pin: '1234', salt: salt);

      expect(key1.length, 32);
      expect(key1, equals(key2));
    });

    test('deriveMasterKey produces distinct keys for different PINs or salts', () async {
      final salt1 = Uint8List.fromList(List<int>.generate(16, (i) => i + 1));
      final salt2 = Uint8List.fromList(List<int>.generate(16, (i) => i + 2));

      final k1 = await kdf.deriveMasterKey(pin: '1234', salt: salt1);
      final k2 = await kdf.deriveMasterKey(pin: '5678', salt: salt1);
      final k3 = await kdf.deriveMasterKey(pin: '1234', salt: salt2);

      expect(k1, isNot(equals(k2)));
      expect(k1, isNot(equals(k3)));
    });

    test('deriveSubkey separates db_master and backup_v2 domains', () async {
      final salt = Uint8List.fromList(List<int>.generate(16, (i) => i + 1));
      final master = await kdf.deriveMasterKey(pin: '1234', salt: salt);

      final dbKey = await kdf.deriveSubkey(masterKey: master, context: 'db_master');
      final backupKey = await kdf.deriveSubkey(masterKey: master, context: 'backup_v2');

      expect(dbKey.length, 32);
      expect(backupKey.length, 32);
      expect(dbKey, isNot(equals(backupKey)));
    });
  });

  group('KeystoreVault', () {
    test('getOrCreateSalt persists and reuses 16-byte salt', () async {
      final store = _InMemorySecureStore();
      final vault = KeystoreVault(
        store: store,
        kdfService: KdfService(params: const Argon2idParams.test()),
      );

      final first = await vault.getOrCreateSalt();
      final second = await vault.getOrCreateSalt();

      expect(first.length, 16);
      expect(second, equals(first));

      await vault.writeKeyVersion(2);
      expect(await vault.readKeyVersion(), 2);

      await vault.clearAll();
      expect(await vault.readKeyVersion(), 1);
    });
  });
}
