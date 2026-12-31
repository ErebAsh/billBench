// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/data/database/database_executor_factory.dart';
import 'package:billbench/data/database/migrations.dart';
import 'package:billbench/data/database/tables/audit_log_table.dart';
import 'package:billbench/data/database/tables/batch_tables.dart';
import 'package:billbench/data/database/tables/branch_tables.dart';
import 'package:billbench/data/database/tables/cart_tables.dart';
import 'package:billbench/data/database/tables/core_tables.dart';
import 'package:billbench/data/database/tables/deposit_tables.dart';
import 'package:billbench/data/database/tables/event_log_table.dart';
import 'package:billbench/data/database/tables/expense_tables.dart';
import 'package:billbench/data/database/tables/ledger_tables.dart';
import 'package:billbench/data/database/tables/loyalty_tables.dart';
import 'package:billbench/data/database/tables/preorder_tables.dart';
import 'package:billbench/data/database/tables/price_history_table.dart';
import 'package:billbench/data/database/tables/pricing_tables.dart';
import 'package:billbench/data/database/tables/purchase_tables.dart';
import 'package:billbench/data/database/tables/returns_tables.dart';
import 'package:billbench/data/database/tables/staff_tables.dart';
import 'package:billbench/data/database/tables/stock_audit_tables.dart';
import 'package:billbench/data/database/tables/upi_reconcile_tables.dart';
import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

part 'app_database.g.dart';

bool _hasOpenAppDatabase = false;

/// Returns `true` after [appDatabaseProvider] has initialized a database instance.
bool get hasOpenAppDatabase => _hasOpenAppDatabase;

/// Shared Riverpod provider for the local on-device Drift SQLite database.
final appDatabaseProvider = Provider<AppDatabase>((Ref ref) {
  final executorFactory = ref.watch(sqliteExecutorFactoryProvider);
  final db = AppDatabase(
    executorFactory.openExecutor(
      databaseName: AppDatabase.defaultDbName,
    ),
  );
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
    Suppliers,
    PurchaseEntries,
    EventLog,
    ActiveCartHeaders,
    ActiveCartLines,
    ParkedCartRecords,
    PriceLists,
    PriceTierRules,
    CustomerPriceLists,
    PromoSchemes,
    PromoSchemeComponents,
    SalesReturns,
    SalesReturnItems,
    StockWriteoffs,
    PriceHistory,
    StaffProfiles,
    CashShifts,
    SecurityAuditLog,
    ShopExpenses,
    VendorLedgerEntries,
    FiscalYearClosings,
    FiscalYearOpeningBalances,
    ProductBatches,
    BatchAllocations,
    StockAuditSessions,
    StockAuditLines,
    LoyaltyConfigs,
    LoyaltyEntries,
    StoreCreditEntries,
    Preorders,
    PreorderLines,
    UpiBankSettlements,
    UpiPaymentReferences,
    ContainerDepositEntries,
    Branches,
    BranchNodeBindings,
    BranchStockBalances,
    StockTransferVouchers,
    StockTransferLines,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor]) : super(executor ?? _openConnection());

  static const String defaultDbName = defaultDatabaseName;

  @override
  int get schemaVersion => AppDatabaseMigrations.currentSchemaVersion;

  @override
  MigrationStrategy get migration =>
      AppDatabaseMigrations.buildMigrationStrategy(this);

  /// Flushes pending WAL frames into the main SQLite file prior to backup or shutdown.
  Future<void> checkpointWal() => customStatement('PRAGMA wal_checkpoint(TRUNCATE);');

  static QueryExecutor _openConnection() =>
      const UnencryptedDriftExecutorFactory().openExecutor(
        databaseName: defaultDbName,
      );
}
