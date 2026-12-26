// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:convert';
import 'dart:math';

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/database/database_executor_factory.dart';
import 'package:billbench/services/security/device_keystore_service.dart';
import 'package:drift/drift.dart' show QueryExecutor, Value;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _InMemorySecureStorage implements SecureKeyValueStorage {
  final Map<String, String> values = <String, String>{};
  bool failReads = false;
  bool failWrites = false;
  bool failDeletes = false;

  @override
  Future<String?> read(String key) async {
    if (failReads) throw StateError('Keystore read failure');
    return values[key];
  }

  @override
  Future<void> write(String key, String value) async {
    if (failWrites) throw StateError('Keystore write failure');
    values[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    if (failDeletes) throw StateError('Keystore delete failure');
    values.remove(key);
  }

  @override
  Future<bool> containsKey(String key) async => values.containsKey(key);
}

void main() {
  group('DeviceKeystoreService', () {
    test(
      'generates 256-bit key once, persists across lookups, rotates cleanly, and handles CRUD',
      () async {
        final storage = _InMemorySecureStorage();
        final keystore = DeviceKeystoreService(
          storage: storage,
          random: Random(1337),
        );

        final firstKey = await keystore.getOrCreateDatabaseKey();
        final decoded = base64Url.decode(firstKey);
        expect(decoded, hasLength(DeviceKeystoreService.databaseKeyLengthBytes));
        expect(
          await keystore.hasSecret(DeviceKeystoreService.defaultDatabaseKeyAlias),
          isTrue,
        );

        // Subsequent calls reuse persisted key instead of regenerating.
        final secondKey = await keystore.getOrCreateDatabaseKey();
        expect(secondKey, firstKey);

        // Key rotation replaces with a distinct 256-bit key.
        final rotatedKey = await keystore.rotateDatabaseKey();
        expect(rotatedKey, isNot(firstKey));
        expect(
          base64Url.decode(rotatedKey),
          hasLength(DeviceKeystoreService.databaseKeyLengthBytes),
        );
        expect(await keystore.getOrCreateDatabaseKey(), rotatedKey);

        // Arbitrary secret CRUD round-trips cleanly.
        await keystore.writeSecret('session.nonce', 'nonce-value-1');
        expect(await keystore.hasSecret('session.nonce'), isTrue);
        expect(await keystore.readSecret('session.nonce'), 'nonce-value-1');
        await keystore.deleteSecret('session.nonce');
        expect(await keystore.hasSecret('session.nonce'), isFalse);
        expect(await keystore.readSecret('session.nonce'), isNull);
      },
    );

    test(
      'validates inputs, rejects corrupted key material, and never leaks secrets in errors',
      () async {
        final storage = _InMemorySecureStorage();
        final keystore = DeviceKeystoreService(storage: storage);

        expect(
          () => keystore.getOrCreateDatabaseKey(alias: '   '),
          throwsA(isA<ValidationFailure>()),
        );
        expect(
          () => keystore.writeSecret('alias', ''),
          throwsA(isA<ValidationFailure>()),
        );

        // Wrong-length base64 secret in storage raises StorageFailure without leaking payload.
        const shortSecret = 'c2hvcnQ='; // "short"
        storage.values[DeviceKeystoreService.defaultDatabaseKeyAlias] =
            shortSecret;
        await expectLater(
          keystore.getOrCreateDatabaseKey(),
          throwsA(
            isA<StorageFailure>().having(
              (StorageFailure f) => f.message,
              'message',
              isNot(contains(shortSecret)),
            ),
          ),
        );

        // Platform error wraps cleanly into StorageFailure.
        storage.failWrites = true;
        await expectLater(
          keystore.writeSecret('k', 'secret-value-xyz'),
          throwsA(
            isA<StorageFailure>().having(
              (StorageFailure f) => f.message,
              'message',
              isNot(contains('secret-value-xyz')),
            ),
          ),
        );
      },
    );

    test(
      'serializes concurrent getOrCreateDatabaseKey calls to one consistent key',
      () async {
        final storage = _InMemorySecureStorage();
        final keystore = DeviceKeystoreService(
          storage: storage,
          random: Random.secure(),
        );

        final keys = await Future.wait<String>(
          List<Future<String>>.generate(
            6,
            (_) => keystore.getOrCreateDatabaseKey(),
          ),
        );

        expect(keys.toSet(), hasLength(1));
      },
    );
  });

  group('SqliteExecutorFactory & SQLCipher seam', () {
    test(
      'EncryptedSqliteExecutorFactory resolves keystore key lazily and runs AppDatabase cleanly',
      () async {
        final storage = _InMemorySecureStorage();
        final keystore = DeviceKeystoreService(storage: storage);

        String? receivedDbName;
        String? receivedKey;

        final encryptedFactory = EncryptedSqliteExecutorFactory(
          keystore: keystore,
          opener: ({
            required String databaseName,
            required String base64UrlKey,
          }) async {
            receivedDbName = databaseName;
            receivedKey = base64UrlKey;
            return NativeDatabase.memory();
          },
        );

        final container = ProviderContainer(
          overrides: [
            deviceKeystoreServiceProvider.overrideWithValue(keystore),
            sqliteExecutorFactoryProvider.overrideWithValue(encryptedFactory),
          ],
        );
        addTearDown(container.dispose);

        // Before DB queries run, lazy key resolution has not yet fired.
        expect(receivedKey, isNull);

        final db = container.read(appDatabaseProvider);
        await db.into(db.shops).insert(
              ShopsCompanion.insert(
                id: const Value<int>(1),
                name: 'Keystore Ready Store',
              ),
            );
        final shop = await db.select(db.shops).getSingle();
        expect(shop.name, 'Keystore Ready Store');

        // Keystore key was generated and forwarded to the encrypted opener seam.
        expect(receivedDbName, AppDatabase.defaultDbName);
        expect(receivedKey, isNotNull);
        expect(
          base64Url.decode(receivedKey!),
          hasLength(DeviceKeystoreService.databaseKeyLengthBytes),
        );
        expect(
          storage.values[DeviceKeystoreService.defaultDatabaseKeyAlias],
          receivedKey,
        );
      },
    );

    test('rejects blank database names on executor factories', () {
      const defaultFactory = UnencryptedDriftExecutorFactory();
      expect(
        () => defaultFactory.openExecutor(databaseName: ' '),
        throwsA(isA<ValidationFailure>()),
      );

      final encryptedFactory = EncryptedSqliteExecutorFactory(
        keystore: DeviceKeystoreService(storage: _InMemorySecureStorage()),
        opener: ({
          required String databaseName,
          required String base64UrlKey,
        }) =>
            NativeDatabase.memory() as QueryExecutor,
      );
      expect(
        () => encryptedFactory.openExecutor(databaseName: ''),
        throwsA(isA<ValidationFailure>()),
      );
    });
  });
}
