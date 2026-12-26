// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:billbench/data/database/encrypted_executor.dart';

/// Progress stages emitted during V1 plaintext to V2 SQLCipher migration.
enum MigrationStage {
  detecting('Detecting database format...'),
  encrypting('Encrypting ledger & catalog...'),
  verifying('Verifying row counts & paise totals...'),
  finalizing('Finalizing encrypted storage...');

  const MigrationStage(this.label);
  final String label;
}

/// Snapshot of row counts and integer-paise sums used to verify migration parity.
class DbParitySnapshot {
  const DbParitySnapshot({
    required this.tableRowCounts,
    required this.billsTotalPaise,
    required this.khataNetPaise,
  });

  final Map<String, int> tableRowCounts;
  final int billsTotalPaise;
  final int khataNetPaise;

  bool matches(DbParitySnapshot other) {
    if (billsTotalPaise != other.billsTotalPaise ||
        khataNetPaise != other.khataNetPaise ||
        tableRowCounts.length != other.tableRowCounts.length) {
      return false;
    }
    for (final entry in tableRowCounts.entries) {
      if (other.tableRowCounts[entry.key] != entry.value) {
        return false;
      }
    }
    return true;
  }
}

/// Handles atomic migration of legacy unencrypted V1 SQLite files to SQLCipher V2.
class SqlCipherMigrationEngine {
  static final List<int> _sqliteHeaderBytes = utf8.encode('SQLite format 3\x00');

  /// Returns `true` if [dbFile] exists and begins with the plaintext SQLite3 header.
  static Future<bool> isPlaintextSqlite(File dbFile) async {
    if (!await dbFile.exists()) return false;
    final length = await dbFile.length();
    if (length < _sqliteHeaderBytes.length) return false;

    final raf = await dbFile.open(mode: FileMode.read);
    try {
      final header = await raf.read(_sqliteHeaderBytes.length);
      if (header.length < _sqliteHeaderBytes.length) return false;
      for (var i = 0; i < _sqliteHeaderBytes.length; i++) {
        if (header[i] != _sqliteHeaderBytes[i]) return false;
      }
      return true;
    } finally {
      await raf.close();
    }
  }

  /// Overwrites and deletes [file] if it exists to prevent plaintext residue.
  static Future<void> secureDeleteFile(File file) async {
    if (!await file.exists()) return;
    final len = await file.length();
    if (len > 0) {
      final raf = await file.open(mode: FileMode.writeOnly);
      try {
        final zeros = Uint8List(len > 65536 ? 65536 : len);
        var remaining = len;
        while (remaining > 0) {
          final chunk = remaining > zeros.length ? zeros.length : remaining;
          await raf.writeFrom(zeros, 0, chunk);
          remaining -= chunk;
        }
        await raf.flush();
      } finally {
        await raf.close();
      }
    }
    await file.delete();
  }

  /// Executes [exportAndVerify] against a staged file and atomically swaps it into [liveDbFile].
  /// Rolls back cleanly by deleting the staged file if any step fails.
  static Future<void> runAtomicStagingSwap({
    required File liveDbFile,
    required Uint8List keyBytes,
    required Future<void> Function(File stagedFile, String hexKey) exportAndVerify,
    void Function(MigrationStage stage)? onStage,
  }) async {
    onStage?.call(MigrationStage.detecting);
    if (!await isPlaintextSqlite(liveDbFile)) {
      return;
    }

    final hexKey = EncryptedDriftExecutorFactory.formatHexKey(keyBytes);
    final stagedFile = File('${liveDbFile.path}.v2.staging.sqlite');
    if (await stagedFile.exists()) {
      await stagedFile.delete();
    }

    try {
      onStage?.call(MigrationStage.encrypting);
      await exportAndVerify(stagedFile, hexKey);

      onStage?.call(MigrationStage.finalizing);
      final backupPlaintext = File('${liveDbFile.path}.v1.bak');
      if (await backupPlaintext.exists()) {
        await secureDeleteFile(backupPlaintext);
      }
      await liveDbFile.rename(backupPlaintext.path);
      await stagedFile.rename(liveDbFile.path);

      await secureDeleteFile(backupPlaintext);
      await secureDeleteFile(File('${liveDbFile.path}-wal'));
      await secureDeleteFile(File('${liveDbFile.path}-shm'));
    } catch (_) {
      if (await stagedFile.exists()) {
        await stagedFile.delete();
      }
      rethrow;
    }
  }
}
