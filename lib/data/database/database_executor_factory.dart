// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/services/security/device_keystore_service.dart';
import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Default local SQLite database file name for BillBench.
const String defaultDatabaseName = 'billbench';

/// Callback that constructs a page-encrypted SQLite [QueryExecutor] (e.g.
/// SQLCipher via `sqlite3mc` or `sqlcipher_flutter_libs`) using [base64UrlKey].
typedef EncryptedExecutorOpener = FutureOr<QueryExecutor> Function({
  required String databaseName,
  required String base64UrlKey,
});

/// Pluggable SQLite [QueryExecutor] factory so page encryption (`SECURITY.md §7`)
/// can be enabled without altering Drift tables, migrations, or repositories.
abstract interface class SqliteExecutorFactory {
  QueryExecutor openExecutor({String databaseName = defaultDatabaseName});
}

/// Shared Riverpod provider selecting the active [SqliteExecutorFactory].
final sqliteExecutorFactoryProvider = Provider<SqliteExecutorFactory>(
  (Ref ref) => const UnencryptedDriftExecutorFactory(),
);

/// Default V1 unencrypted Drift executor factory using WAL-mode SQLite.
class UnencryptedDriftExecutorFactory implements SqliteExecutorFactory {
  const UnencryptedDriftExecutorFactory();

  @override
  QueryExecutor openExecutor({String databaseName = defaultDatabaseName}) {
    final normalized = databaseName.trim();
    if (normalized.isEmpty) {
      throw const ValidationFailure('Database name cannot be empty.');
    }
    return driftDatabase(name: normalized);
  }
}

/// Hardware-keystore-backed [SqliteExecutorFactory] seam for SQLCipher (`SECURITY.md §7`).
///
/// Uses Drift's [LazyDatabase] so retrieving/creating the 256-bit key in
/// [DeviceKeystoreService] stays asynchronous while [openExecutor] returns a
/// drop-in synchronous [QueryExecutor].
class EncryptedSqliteExecutorFactory implements SqliteExecutorFactory {
  const EncryptedSqliteExecutorFactory({
    required this.keystore,
    required this.opener,
    this.keyAlias = DeviceKeystoreService.defaultDatabaseKeyAlias,
  });

  final DeviceKeystoreService keystore;
  final EncryptedExecutorOpener opener;
  final String keyAlias;

  @override
  QueryExecutor openExecutor({String databaseName = defaultDatabaseName}) {
    final normalized = databaseName.trim();
    if (normalized.isEmpty) {
      throw const ValidationFailure('Database name cannot be empty.');
    }
    return LazyDatabase(() async {
      final base64UrlKey =
          await keystore.getOrCreateDatabaseKey(alias: keyAlias);
      return opener(
        databaseName: normalized,
        base64UrlKey: base64UrlKey,
      );
    });
  }
}
