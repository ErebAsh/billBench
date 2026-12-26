// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/data/database/tables/core_tables.dart';
import 'package:billbench/data/database/tables/ledger_tables.dart';
import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

part 'app_database.g.dart';

bool _hasOpenAppDatabase = false;

/// Returns `true` after [appDatabaseProvider] has initialized a database instance.
bool get hasOpenAppDatabase => _hasOpenAppDatabase;

/// Shared Riverpod provider for the local on-device Drift SQLite database.
final appDatabaseProvider = Provider<AppDatabase>((Ref ref) {
  final db = AppDatabase();
  _hasOpenAppDatabase = true;
  ref.onDispose(() {
    _hasOpenAppDatabase = false;
    unawaited(db.close());
  });
  return db;
});

/// BillBench local SQLite database via Drift.
@DriftDatabase(
  tables: [
    Shops,
    Products,
    ProductAliases,
    Labels,
    Customers,
    Bills,
    BillItems,
    Payments,
    KhataEntries,
    StockMovements,
    DayClosings,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor]) : super(executor ?? _openConnection());

  @override
  int get schemaVersion => 1;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (Migrator m) async {
          await m.createAll();
        },
        beforeOpen: (OpeningDetails details) async {
          await customStatement('PRAGMA foreign_keys = ON;');
          await customStatement('PRAGMA journal_mode = WAL;');
          await customStatement('PRAGMA synchronous = NORMAL;');
          await customStatement('PRAGMA busy_timeout = 5000;');
        },
      );

  /// Flushes pending WAL frames into the main SQLite file prior to backup or shutdown.
  Future<void> checkpointWal() => customStatement('PRAGMA wal_checkpoint(TRUNCATE);');

  static QueryExecutor _openConnection() => driftDatabase(name: 'billbench');
}
