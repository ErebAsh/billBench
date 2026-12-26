// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:io';

import 'package:billbench/data/database/database_executor_factory.dart';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path/path.dart' as p;

/// Base sealed failure for SQLCipher / `sqlite3mc` database operations.
sealed class CipherFailure implements Exception {
  const CipherFailure(this.message);
  final String message;

  @override
  String toString() => '$runtimeType: $message';
}

/// Typed failure thrown when SQLCipher cannot decrypt the database with the supplied key.
final class WrongKeyFailure extends CipherFailure {
  const WrongKeyFailure([
    super.message = 'Incorrect database encryption key or PIN.',
  ]);
}

/// Typed failure thrown when SQLCipher reports a corrupted cipher header or page.
final class CorruptCipherFailure extends CipherFailure {
  const CorruptCipherFailure([
    super.message = 'Encrypted database header or cipher state is corrupted.',
  ]);
}

/// Fallback failure for other encrypted database errors.
final class CipherDatabaseFailure extends CipherFailure {
  const CipherDatabaseFailure(super.message);
}

/// Configuration for opening an encrypted Drift SQLite database via SQLCipher / `sqlite3mc`.
class SqlCipherConfig {
  const SqlCipherConfig({
    this.cipherCompatibility = 4,
    this.kdfIterations = 256000,
    this.busyTimeoutMs = 5000,
  });

  final int cipherCompatibility;
  final int kdfIterations;
  final int busyTimeoutMs;
}

/// Drift [SqliteExecutorFactory] that configures SQLCipher / `sqlite3mc` encryption
/// via `PRAGMA key` before any table access.
class EncryptedDriftExecutorFactory implements SqliteExecutorFactory {
  const EncryptedDriftExecutorFactory({
    required this.keyBytes,
    required this.directoryProvider,
    this.config = const SqlCipherConfig(),
  });

  final Uint8List keyBytes;
  final Future<Directory> Function() directoryProvider;
  final SqlCipherConfig config;

  /// Formats a 32-byte key into SQLCipher's raw hex literal (`x'...'`).
  static String formatHexKey(Uint8List key) {
    if (key.length != 32) {
      throw ArgumentError.value(
        key.length,
        'key.length',
        'SQLCipher AES-256 key must be exactly 32 bytes.',
      );
    }
    final buffer = StringBuffer("x'");
    for (final byte in key) {
      buffer.write(byte.toRadixString(16).padLeft(2, '0'));
    }
    buffer.write("'");
    return buffer.toString();
  }

  /// Maps native SQLite/SQLCipher exceptions into typed [CipherFailure]s.
  static CipherFailure mapCipherException(Object error) {
    final msg = error.toString().toLowerCase();
    if (msg.contains('file is not a database') ||
        msg.contains('hmac check failed') ||
        msg.contains('wrong key')) {
      return const WrongKeyFailure();
    }
    if (msg.contains('corrupt') || msg.contains('malformed')) {
      return const CorruptCipherFailure();
    }
    return CipherDatabaseFailure('Encrypted database error: $error');
  }

  @override
  QueryExecutor openExecutor({String databaseName = defaultDatabaseName}) {
    final hexKey = formatHexKey(keyBytes);
    return LazyDatabase(() async {
      final dir = await directoryProvider();
      final dbFile = File(p.join(dir.path, '$databaseName.sqlite'));
      return NativeDatabase.createInBackground(
        dbFile,
        setup: (rawDb) {
          try {
            rawDb.execute('PRAGMA cipher_compatibility = ${config.cipherCompatibility};');
            rawDb.execute('PRAGMA key = "$hexKey";');
            rawDb.execute('PRAGMA kdf_iter = ${config.kdfIterations};');
            rawDb.execute('PRAGMA foreign_keys = ON;');
            rawDb.execute('PRAGMA journal_mode = WAL;');
            rawDb.execute('PRAGMA synchronous = NORMAL;');
            rawDb.execute('PRAGMA busy_timeout = ${config.busyTimeoutMs};');
          } catch (e) {
            throw mapCipherException(e);
          }
        },
      );
    });
  }
}
