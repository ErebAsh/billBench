// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:io';

import 'package:billbench/data/database/migration_sqlcipher.dart';
import 'package:billbench/services/security/keystore_vault.dart';

/// Executes opt-in crypto-wipe after [wipeThreshold] consecutive failed PIN attempts.
class CryptoWipeService {
  const CryptoWipeService({
    required KeystoreVault vault,
    this.wipeThreshold = 10,
  }) : _vault = vault; // ignore: prefer_initializing_formals

  final KeystoreVault _vault;
  final int wipeThreshold;

  bool shouldWipe({
    required bool optInEnabled,
    required int failedAttempts,
  }) =>
      optInEnabled && failedAttempts >= wipeThreshold;

  /// Clears Keystore secrets and securely deletes the SQLCipher DB, sidecars, and staging dir.
  Future<void> executeWipe({
    required File databaseFile,
    Directory? stagingDir,
  }) async {
    await _vault.clearAll();
    await SqlCipherMigrationEngine.secureDeleteFile(databaseFile);
    await SqlCipherMigrationEngine.secureDeleteFile(
      File('${databaseFile.path}-wal'),
    );
    await SqlCipherMigrationEngine.secureDeleteFile(
      File('${databaseFile.path}-shm'),
    );
    if (stagingDir != null && await stagingDir.exists()) {
      await stagingDir.delete(recursive: true);
    }
  }
}
