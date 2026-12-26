// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/core/errors/app_failure.dart';
import 'package:drift/drift.dart';

/// Signature for a single incremental schema upgrade targeting version `N`
/// (upgrading from `N - 1` to `N`).
typedef MigrationStep = Future<void> Function(
  Migrator migrator,
  GeneratedDatabase db,
);

/// Sequential schema migration router and safety verifier for BillBench SQLite.
abstract final class AppDatabaseMigrations {
  /// Active production schema version for the 11-table V1 schema.
  static const int currentSchemaVersion = 1;

  /// Registered incremental migration steps keyed by target version (`>= 2`).
  static const Map<int, MigrationStep> steps = <int, MigrationStep>{};

  /// Builds Drift's [MigrationStrategy] with step-by-step upgrade routing and
  /// WAL / foreign-key PRAGMAs applied on every database open.
  static MigrationStrategy buildMigrationStrategy(
    GeneratedDatabase db, {
    Map<int, MigrationStep> stepsOverride = steps,
  }) {
    return MigrationStrategy(
      onCreate: (Migrator m) async {
        await m.createAll();
      },
      onUpgrade: (Migrator m, int from, int to) async {
        await runStepByStepUpgrade(
          migrator: m,
          db: db,
          from: from,
          to: to,
          stepsOverride: stepsOverride,
        );
      },
      beforeOpen: (OpeningDetails details) async {
        await db.customStatement('PRAGMA foreign_keys = ON;');
        await db.customStatement('PRAGMA journal_mode = WAL;');
        await db.customStatement('PRAGMA synchronous = NORMAL;');
        await db.customStatement('PRAGMA busy_timeout = 5000;');
      },
    );
  }

  /// Executes registered additive migration steps sequentially from [from] to
  /// [to], rejecting downgrades and verifying post-upgrade foreign-key health.
  static Future<void> runStepByStepUpgrade({
    required Migrator migrator,
    required GeneratedDatabase db,
    required int from,
    required int to,
    Map<int, MigrationStep> stepsOverride = steps,
  }) async {
    if (from > to) {
      throw StorageFailure(
        'Database downgrade from v$from to v$to is not supported.',
      );
    }
    if (from == to) return;

    for (var targetVersion = from + 1; targetVersion <= to; targetVersion++) {
      final step = stepsOverride[targetVersion];
      if (step == null) {
        throw StorageFailure(
          'Missing schema migration step for version $targetVersion.',
        );
      }
      await step(migrator, db);
    }

    final fkViolations =
        await db.customSelect('PRAGMA foreign_key_check;').get();
    if (fkViolations.isNotEmpty) {
      throw StorageFailure(
        'Database migration v$from -> v$to left '
        '${fkViolations.length} foreign-key violation(s).',
      );
    }
  }
}
