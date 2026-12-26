// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:io';

import 'package:billbench/core/time/clock.dart';
import 'package:billbench/services/backup/backup_envelope.dart';

/// Verifies exported `.bbbak` V2 files and tracks the 7-day backup reminder cue.
class BackupScheduler {
  const BackupScheduler({
    required AppClock clock,
    this.reminderInterval = const Duration(days: 7),
  }) : _clock = clock; // ignore: prefer_initializing_formals

  final AppClock _clock;
  final Duration reminderInterval;

  /// Re-reads [exportedFile] to confirm non-zero size and valid `BBBAK2` envelope.
  Future<bool> verifyExportedFile(File exportedFile) async {
    if (!await exportedFile.exists()) return false;
    final length = await exportedFile.length();
    if (length <
        BackupEnvelopeV2.headerLength + BackupEnvelopeV2.macLength) {
      return false;
    }
    final bytes = await exportedFile.readAsBytes();
    try {
      BackupEnvelopeV2.decode(bytes);
      return true;
    } on InvalidBackupEnvelopeException {
      return false;
    }
  }

  /// Returns `true` if no backup has been recorded or `>= 7 days` have elapsed.
  bool isBackupOverdue(DateTime? lastBackupAt) {
    if (lastBackupAt == null) return true;
    return _clock.now().difference(lastBackupAt) >= reminderInterval;
  }
}
