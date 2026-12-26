// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:io';

import 'package:billbench/services/backup/backup_crypto_v2.dart';
import 'package:path/path.dart' as p;

/// Metadata preview extracted from a verified staged backup before committing.
class BackupPreview {
  const BackupPreview({
    required this.stagedFile,
    required this.byteLength,
  });

  final File stagedFile;
  final int byteLength;
}

/// Decrypts and verifies `.bbbak` V2 backups in an isolated staging directory
/// before atomically swapping into the live database path.
class BackupRestoreService {
  BackupRestoreService({
    required BackupCryptoV2 crypto,
    required Directory stagingDir,
  })  : _crypto = crypto, // ignore: prefer_initializing_formals
        _stagingDir = stagingDir; // ignore: prefer_initializing_formals

  final BackupCryptoV2 _crypto;
  final Directory _stagingDir;

  /// Decrypts [backupFile] into staging and runs [integrityCheck] before returning [BackupPreview].
  Future<BackupPreview> stageAndVerify({
    required File backupFile,
    required String password,
    Future<bool> Function(File stagedFile)? integrityCheck,
  }) async {
    if (!await _stagingDir.exists()) {
      await _stagingDir.create(recursive: true);
    }
    final stagedFile = File(p.join(_stagingDir.path, 'restore_staged.sqlite'));
    if (await stagedFile.exists()) {
      await stagedFile.delete();
    }

    final encryptedBytes = await backupFile.readAsBytes();
    final plainBytes = await _crypto.decrypt(
      encryptedBytes: encryptedBytes,
      password: password,
    );
    await stagedFile.writeAsBytes(plainBytes, flush: true);

    if (integrityCheck != null) {
      final ok = await integrityCheck(stagedFile);
      if (!ok) {
        await stagedFile.delete();
        throw const FormatException('Staged backup failed integrity_check.');
      }
    }

    return BackupPreview(
      stagedFile: stagedFile,
      byteLength: plainBytes.length,
    );
  }

  /// Atomically swaps [preview.stagedFile] into [liveDbFile] and cleans up staging.
  Future<void> commitStagedRestore({
    required BackupPreview preview,
    required File liveDbFile,
  }) async {
    if (!await preview.stagedFile.exists()) {
      throw StateError('Staged backup file no longer exists.');
    }
    final backupOld = File('${liveDbFile.path}.pre_restore.bak');
    if (await backupOld.exists()) {
      await backupOld.delete();
    }
    if (await liveDbFile.exists()) {
      await liveDbFile.rename(backupOld.path);
    }
    try {
      await preview.stagedFile.rename(liveDbFile.path);
      if (await backupOld.exists()) {
        await backupOld.delete();
      }
    } catch (_) {
      if (await backupOld.exists() && !await liveDbFile.exists()) {
        await backupOld.rename(liveDbFile.path);
      }
      rethrow;
    }
  }

  Future<void> cleanupStaging() async {
    if (await _stagingDir.exists()) {
      await _stagingDir.delete(recursive: true);
    }
  }
}
