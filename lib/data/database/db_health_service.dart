// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/app/router.dart';
import 'package:billbench/app/tokens.dart';
import 'package:billbench/app/widgets/counter_button.dart';
import 'package:billbench/core/logging/app_logger.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Integrity check outcome for the on-device SQLite database.
enum DbHealthStatus {
  healthy,
  corrupted,
  checkFailed,
}

/// Snapshot of startup or on-demand SQLite health checks.
class DbHealthReport {
  const DbHealthReport({
    required this.status,
    required this.journalMode,
    this.messages = const <String>[],
    this.errorDetail,
  });

  final DbHealthStatus status;
  final String journalMode;
  final List<String> messages;
  final String? errorDetail;

  bool get isHealthy => status == DbHealthStatus.healthy;
}

typedef IntegrityQueryRunner = Future<List<String>> Function(bool fullCheck);

/// Shared provider for SQLite health & WAL checkpoint operations.
final dbHealthServiceProvider = Provider<DbHealthService>((Ref ref) {
  return DbHealthService(
    ref.watch(appDatabaseProvider),
    logger: ref.read(appLoggerProvider),
  );
});

/// Holds the latest recorded [DbHealthReport] for UI recovery prompts.
class DbHealthReportNotifier extends Notifier<DbHealthReport?> {
  @override
  DbHealthReport? build() => null;

  void setReport(DbHealthReport report) => state = report;
}

final dbHealthReportProvider =
    NotifierProvider<DbHealthReportNotifier, DbHealthReport?>(
  DbHealthReportNotifier.new,
);

/// Runs non-destructive SQLite `quick_check` / `integrity_check` and flushes WAL.
class DbHealthService {
  DbHealthService(
    this._db, {
    this.logger,
    this.integrityQueryRunner,
  });

  final AppDatabase _db;
  final AppLogger? logger;
  final IntegrityQueryRunner? integrityQueryRunner;

  /// Runs `PRAGMA journal_mode;` and `PRAGMA quick_check;` (or `integrity_check`).
  /// Never modifies or deletes database files if corruption is detected.
  Future<DbHealthReport> checkHealth({bool fullIntegrityCheck = false}) async {
    try {
      final modeRows = await _db.customSelect('PRAGMA journal_mode;').get();
      final journalMode = modeRows.isEmpty
          ? 'unknown'
          : modeRows.first.data.values.first.toString().toLowerCase();

      final messages = integrityQueryRunner != null
          ? await integrityQueryRunner!(fullIntegrityCheck)
          : await _runSqliteCheck(fullIntegrityCheck);

      final isOk =
          messages.length == 1 && messages.first.trim().toLowerCase() == 'ok';

      if (!isOk) {
        final report = DbHealthReport(
          status: DbHealthStatus.corrupted,
          journalMode: journalMode,
          messages: messages,
        );
        await logger?.error(
          'DbHealthService',
          'SQLite integrity check reported anomalies: ${messages.join('; ')}',
        );
        return report;
      }

      return DbHealthReport(
        status: DbHealthStatus.healthy,
        journalMode: journalMode,
        messages: messages,
      );
    } on Object catch (err, st) {
      await logger?.error(
        'DbHealthService',
        'Failed to run SQLite health check',
        error: err,
        stackTrace: st,
      );
      return DbHealthReport(
        status: DbHealthStatus.checkFailed,
        journalMode: 'unknown',
        errorDetail: err.toString(),
      );
    }
  }

  /// Flushes WAL frames cleanly prior to backup export or app shutdown.
  Future<void> checkpointForBackupOrShutdown() async {
    try {
      await _db.checkpointWal();
    } on Object catch (err, st) {
      await logger?.warning(
        'DbHealthService',
        'WAL checkpoint failed during lifecycle/backup',
        error: err,
      );
      if (logger == null) {
        // Preserve trace only in debug diagnostics if logger is absent.
        Error.throwWithStackTrace(err, st);
      }
    }
  }

  Future<List<String>> _runSqliteCheck(bool fullIntegrityCheck) async {
    final pragma =
        fullIntegrityCheck ? 'PRAGMA integrity_check;' : 'PRAGMA quick_check;';
    final rows = await _db.customSelect(pragma).get();
    return rows
        .map((row) => row.data.values.first.toString())
        .toList(growable: false);
  }
}

/// Non-destructive recovery prompt guiding the shopkeeper to restore an
/// encrypted backup when SQLite corruption is detected.
class DbRecoveryDialog extends StatelessWidget {
  const DbRecoveryDialog({
    required this.report,
    super.key,
  });

  final DbHealthReport report;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AppColors.surface,
      title: const Text('Database Recovery Needed'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'A storage check found an issue with the local shop database. '
            'No data has been deleted.',
          ),
          const SizedBox(height: AppTokens.spaceSm),
          Text(
            'Restore your latest encrypted backup to recover safely.',
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: AppColors.danger,
                  fontWeight: FontWeight.w600,
                ),
          ),
        ],
      ),
      actions: [
        CounterButton(
          key: const ValueKey<String>('db_recovery_dismiss'),
          label: 'Dismiss',
          variant: CounterButtonVariant.secondary,
          onPressed: () => Navigator.of(context).pop(),
        ),
        CounterButton(
          key: const ValueKey<String>('db_recovery_restore'),
          label: 'Restore Backup',
          variant: CounterButtonVariant.primary,
          onPressed: () {
            Navigator.of(context).pop();
            // Caller navigates directly to PIN-protected Backup & Restore.
            unawaited(AppRouter.goToBackupRestore(context));
          },
        ),
      ],
    );
  }
}
