// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:drift/drift.dart';

/// Signature for a single incremental schema upgrade targeting version `N`
/// (upgrading from `N - 1` to `N`).
typedef MigrationStep = Future<void> Function(
  Migrator migrator,
  GeneratedDatabase db,
);

/// Sequential schema migration router and safety verifier for BillBench SQLite.
abstract final class AppDatabaseMigrations {
  /// Active production schema version including V18 FY closing & opening balances.
  static const int currentSchemaVersion = 18;

  /// Registered incremental migration steps keyed by target version (`>= 2`).
  static const Map<int, MigrationStep> steps = <int, MigrationStep>{
    2: _upgradeToV2,
    3: _upgradeToV3,
    4: _upgradeToV4,
    5: _upgradeToV5,
    6: _upgradeToV6,
    7: _upgradeToV7,
    8: _upgradeToV8,
    9: _upgradeToV9,
    10: _upgradeToV10,
    11: _upgradeToV11,
    12: _upgradeToV12,
    13: _upgradeToV13,
    14: _upgradeToV14,
    15: _upgradeToV15,
    16: _upgradeToV16,
    17: _upgradeToV17,
    18: _upgradeToV18,
  };

  static Future<void> _upgradeToV2(
    Migrator migrator,
    GeneratedDatabase db,
  ) async {
    final appDb = db as AppDatabase;
    final columns = await db.customSelect('PRAGMA table_info(products);').get();
    final hasCostPaise =
        columns.any((QueryRow row) => row.read<String>('name') == 'cost_paise');
    if (!hasCostPaise) {
      await migrator.addColumn(appDb.products, appDb.products.costPaise);
    }
    final existingTables = await db
        .customSelect(
          "SELECT name FROM sqlite_master WHERE type = 'table' "
          "AND name IN ('suppliers', 'purchase_entries');",
        )
        .get();
    final tableNames =
        existingTables.map((QueryRow row) => row.read<String>('name')).toSet();
    if (!tableNames.contains('suppliers')) {
      await migrator.createTable(appDb.suppliers);
    }
    if (!tableNames.contains('purchase_entries')) {
      await migrator.createTable(appDb.purchaseEntries);
    }

    final existingIndexes = await db
        .customSelect(
          "SELECT name FROM sqlite_master WHERE type = 'index' "
          "AND name IN ('idx_purchase_entries_product', 'idx_purchase_entries_supplier', 'idx_purchase_entries_expiry');",
        )
        .get();
    final indexNames = existingIndexes
        .map((QueryRow row) => row.read<String>('name'))
        .toSet();
    for (final (name, index) in <(String, Index)>[
      ('idx_purchase_entries_product', appDb.idxPurchaseEntriesProduct),
      ('idx_purchase_entries_supplier', appDb.idxPurchaseEntriesSupplier),
      ('idx_purchase_entries_expiry', appDb.idxPurchaseEntriesExpiry),
    ]) {
      if (!indexNames.contains(name)) {
        await migrator.createIndex(index);
      }
    }
  }

  static Future<void> _upgradeToV3(
    Migrator migrator,
    GeneratedDatabase db,
  ) async {
    final appDb = db as AppDatabase;
    final columns = await db.customSelect('PRAGMA table_info(customers);').get();
    final hasPinned =
        columns.any((QueryRow row) => row.read<String>('name') == 'is_pinned');
    if (!hasPinned) {
      await migrator.addColumn(appDb.customers, appDb.customers.isPinned);
    }
  }

  static Future<void> _upgradeToV4(
    Migrator migrator,
    GeneratedDatabase db,
  ) async {
    final appDb = db as AppDatabase;
    final existingTables = await db
        .customSelect(
          "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'event_log';",
        )
        .get();
    if (existingTables.isEmpty) {
      await migrator.createTable(appDb.eventLog);
    }

    final existingIndexes = await db
        .customSelect(
          "SELECT name FROM sqlite_master WHERE type = 'index' "
          "AND name IN ('idx_event_log_hlc', 'idx_event_log_entity');",
        )
        .get();
    final indexNames =
        existingIndexes.map((QueryRow row) => row.read<String>('name')).toSet();
    for (final (name, index) in <(String, Index)>[
      ('idx_event_log_hlc', appDb.idxEventLogHlc),
      ('idx_event_log_entity', appDb.idxEventLogEntity),
    ]) {
      if (!indexNames.contains(name)) {
        await migrator.createIndex(index);
      }
    }
  }

  static Future<void> _upgradeToV5(
    Migrator migrator,
    GeneratedDatabase db,
  ) async {
    final appDb = db as AppDatabase;
    final existingTables = await db
        .customSelect(
          "SELECT name FROM sqlite_master WHERE type = 'table' "
          "AND name IN ('active_cart_header', 'active_cart_lines', 'parked_carts');",
        )
        .get();
    final tableNames =
        existingTables.map((QueryRow row) => row.read<String>('name')).toSet();
    if (!tableNames.contains('active_cart_header')) {
      await migrator.createTable(appDb.activeCartHeaders);
    }
    if (!tableNames.contains('active_cart_lines')) {
      await migrator.createTable(appDb.activeCartLines);
    }
    if (!tableNames.contains('parked_carts')) {
      await migrator.createTable(appDb.parkedCartRecords);
    }

    final existingIndexes = await db
        .customSelect(
          "SELECT name FROM sqlite_master WHERE type = 'index' "
          "AND name IN ('idx_active_cart_lines_order', 'idx_parked_carts_created');",
        )
        .get();
    final indexNames =
        existingIndexes.map((QueryRow row) => row.read<String>('name')).toSet();
    for (final (name, index) in <(String, Index)>[
      ('idx_active_cart_lines_order', appDb.idxActiveCartLinesOrder),
      ('idx_parked_carts_created', appDb.idxParkedCartsCreated),
    ]) {
      if (!indexNames.contains(name)) {
        await migrator.createIndex(index);
      }
    }
  }

  static Future<void> _upgradeToV6(
    Migrator migrator,
    GeneratedDatabase db,
  ) async {
    final appDb = db as AppDatabase;
    final existingTables = await db
        .customSelect(
          "SELECT name FROM sqlite_master WHERE type = 'table' "
          "AND name IN ('price_lists', 'price_tier_rules', 'customer_price_lists');",
        )
        .get();
    final tableNames =
        existingTables.map((QueryRow row) => row.read<String>('name')).toSet();
    if (!tableNames.contains('price_lists')) {
      await migrator.createTable(appDb.priceLists);
    }
    if (!tableNames.contains('price_tier_rules')) {
      await migrator.createTable(appDb.priceTierRules);
    }
    if (!tableNames.contains('customer_price_lists')) {
      await migrator.createTable(appDb.customerPriceLists);
    }

    final existingIndexes = await db
        .customSelect(
          "SELECT name FROM sqlite_master WHERE type = 'index' "
          "AND name IN ('idx_price_lists_active', 'idx_price_tier_rules_lookup', 'idx_customer_price_lists_list');",
        )
        .get();
    final indexNames =
        existingIndexes.map((QueryRow row) => row.read<String>('name')).toSet();
    for (final (name, index) in <(String, Index)>[
      ('idx_price_lists_active', appDb.idxPriceListsActive),
      ('idx_price_tier_rules_lookup', appDb.idxPriceTierRulesLookup),
      ('idx_customer_price_lists_list', appDb.idxCustomerPriceListsList),
    ]) {
      if (!indexNames.contains(name)) {
        await migrator.createIndex(index);
      }
    }
  }

  static Future<void> _upgradeToV7(
    Migrator migrator,
    GeneratedDatabase db,
  ) async {
    final appDb = db as AppDatabase;
    final existingTables = await db
        .customSelect(
          "SELECT name FROM sqlite_master WHERE type = 'table' "
          "AND name IN ('promo_schemes', 'promo_scheme_components');",
        )
        .get();
    final tableNames =
        existingTables.map((QueryRow row) => row.read<String>('name')).toSet();
    if (!tableNames.contains('promo_schemes')) {
      await migrator.createTable(appDb.promoSchemes);
    }
    if (!tableNames.contains('promo_scheme_components')) {
      await migrator.createTable(appDb.promoSchemeComponents);
    }

    final existingIndexes = await db
        .customSelect(
          "SELECT name FROM sqlite_master WHERE type = 'index' "
          "AND name IN ('idx_promo_schemes_active', 'idx_promo_components_scheme');",
        )
        .get();
    final indexNames =
        existingIndexes.map((QueryRow row) => row.read<String>('name')).toSet();
    for (final (name, index) in <(String, Index)>[
      ('idx_promo_schemes_active', appDb.idxPromoSchemesActive),
      ('idx_promo_components_scheme', appDb.idxPromoComponentsScheme),
    ]) {
      if (!indexNames.contains(name)) {
        await migrator.createIndex(index);
      }
    }
  }

  static Future<void> _upgradeToV8(
    Migrator migrator,
    GeneratedDatabase db,
  ) async {
    final appDb = db as AppDatabase;
    final existingTables = await db
        .customSelect(
          "SELECT name FROM sqlite_master WHERE type = 'table' "
          "AND name IN ('sales_returns', 'sales_return_items');",
        )
        .get();
    final tableNames =
        existingTables.map((QueryRow row) => row.read<String>('name')).toSet();
    if (!tableNames.contains('sales_returns')) {
      await migrator.createTable(appDb.salesReturns);
    }
    if (!tableNames.contains('sales_return_items')) {
      await migrator.createTable(appDb.salesReturnItems);
    }

    final existingIndexes = await db
        .customSelect(
          "SELECT name FROM sqlite_master WHERE type = 'index' "
          "AND name IN ('idx_sales_returns_bill', 'idx_sales_return_items_bill_item');",
        )
        .get();
    final indexNames =
        existingIndexes.map((QueryRow row) => row.read<String>('name')).toSet();
    for (final (name, index) in <(String, Index)>[
      ('idx_sales_returns_bill', appDb.idxSalesReturnsBill),
      ('idx_sales_return_items_bill_item', appDb.idxSalesReturnItemsBillItem),
    ]) {
      if (!indexNames.contains(name)) {
        await migrator.createIndex(index);
      }
    }
  }

  static Future<void> _upgradeToV9(
    Migrator migrator,
    GeneratedDatabase db,
  ) async {
    final appDb = db as AppDatabase;
    final columns = await db.customSelect('PRAGMA table_info(bills);').get();
    final colNames =
        columns.map((QueryRow row) => row.read<String>('name')).toSet();
    if (!colNames.contains('misc_charges_paise')) {
      await migrator.addColumn(appDb.bills, appDb.bills.miscChargesPaise);
    }
    if (!colNames.contains('misc_charge_label')) {
      await migrator.addColumn(appDb.bills, appDb.bills.miscChargeLabel);
    }
    if (!colNames.contains('round_off_paise')) {
      await migrator.addColumn(appDb.bills, appDb.bills.roundOffPaise);
    }
  }

  static Future<void> _upgradeToV10(
    Migrator migrator,
    GeneratedDatabase db,
  ) async {
    final appDb = db as AppDatabase;
    final existingTables = await db
        .customSelect(
          "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'stock_writeoffs';",
        )
        .get();
    if (existingTables.isEmpty) {
      await migrator.createTable(appDb.stockWriteoffs);
    }

    final existingIndexes = await db
        .customSelect(
          "SELECT name FROM sqlite_master WHERE type = 'index' "
          "AND name IN ('idx_stock_writeoffs_product', 'idx_stock_writeoffs_reason');",
        )
        .get();
    final indexNames =
        existingIndexes.map((QueryRow row) => row.read<String>('name')).toSet();
    for (final (name, index) in <(String, Index)>[
      ('idx_stock_writeoffs_product', appDb.idxStockWriteoffsProduct),
      ('idx_stock_writeoffs_reason', appDb.idxStockWriteoffsReason),
    ]) {
      if (!indexNames.contains(name)) {
        await migrator.createIndex(index);
      }
    }
  }

  static Future<void> _upgradeToV11(
    Migrator migrator,
    GeneratedDatabase db,
  ) async {
    final appDb = db as AppDatabase;
    final existingTables = await db
        .customSelect(
          "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'price_history';",
        )
        .get();
    if (existingTables.isEmpty) {
      await migrator.createTable(appDb.priceHistory);
    }

    final existingIndexes = await db
        .customSelect(
          "SELECT name FROM sqlite_master WHERE type = 'index' "
          "AND name = 'idx_price_history_product_time';",
        )
        .get();
    if (existingIndexes.isEmpty) {
      await migrator.createIndex(appDb.idxPriceHistoryProductTime);
    }
  }

  static Future<void> _upgradeToV12(
    Migrator migrator,
    GeneratedDatabase db,
  ) async {
    final appDb = db as AppDatabase;
    final existingTables = await db
        .customSelect(
          "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'staff_profiles';",
        )
        .get();
    if (existingTables.isEmpty) {
      await migrator.createTable(appDb.staffProfiles);
    }

    final existingIndexes = await db
        .customSelect(
          "SELECT name FROM sqlite_master WHERE type = 'index' "
          "AND name = 'idx_staff_profiles_role_active';",
        )
        .get();
    if (existingIndexes.isEmpty) {
      await migrator.createIndex(appDb.idxStaffProfilesRoleActive);
    }
  }

  static Future<void> _upgradeToV13(
    Migrator migrator,
    GeneratedDatabase db,
  ) async {
    final appDb = db as AppDatabase;
    final existingTables = await db
        .customSelect(
          "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'cash_shifts';",
        )
        .get();
    if (existingTables.isEmpty) {
      await migrator.createTable(appDb.cashShifts);
    }

    final existingIndexes = await db
        .customSelect(
          "SELECT name FROM sqlite_master WHERE type = 'index' "
          "AND name IN ('idx_cash_shifts_status_opened', 'idx_cash_shifts_staff');",
        )
        .get();
    final indexNames = existingIndexes
        .map((QueryRow row) => row.read<String>('name'))
        .toSet();
    for (final (name, index) in <(String, Index)>[
      ('idx_cash_shifts_status_opened', appDb.idxCashShiftsStatusOpened),
      ('idx_cash_shifts_staff', appDb.idxCashShiftsStaff),
    ]) {
      if (!indexNames.contains(name)) {
        await migrator.createIndex(index);
      }
    }
  }

  static Future<void> _upgradeToV14(
    Migrator migrator,
    GeneratedDatabase db,
  ) async {
    final appDb = db as AppDatabase;
    final existingTables = await db
        .customSelect(
          "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'security_audit_log';",
        )
        .get();
    if (existingTables.isEmpty) {
      await migrator.createTable(appDb.securityAuditLog);
    }

    final existingIndexes = await db
        .customSelect(
          "SELECT name FROM sqlite_master WHERE type = 'index' "
          "AND name IN ('idx_audit_log_type_time', 'idx_audit_log_actor_time');",
        )
        .get();
    final indexNames = existingIndexes
        .map((QueryRow row) => row.read<String>('name'))
        .toSet();
    for (final (name, index) in <(String, Index)>[
      ('idx_audit_log_type_time', appDb.idxAuditLogTypeTime),
      ('idx_audit_log_actor_time', appDb.idxAuditLogActorTime),
    ]) {
      if (!indexNames.contains(name)) {
        await migrator.createIndex(index);
      }
    }
  }

  static Future<void> _upgradeToV15(
    Migrator migrator,
    GeneratedDatabase db,
  ) async {
    final appDb = db as AppDatabase;
    final columns = await db.customSelect('PRAGMA table_info(bills);').get();
    final hasStaffId =
        columns.any((QueryRow row) => row.read<String>('name') == 'staff_id');
    if (!hasStaffId) {
      await migrator.addColumn(appDb.bills, appDb.bills.staffId);
    }

    final existingIndexes = await db
        .customSelect(
          "SELECT name FROM sqlite_master WHERE type = 'index' "
          "AND name = 'idx_bills_staff_date';",
        )
        .get();
    if (existingIndexes.isEmpty) {
      await migrator.createIndex(appDb.idxBillsStaffDate);
    }
  }

  static Future<void> _upgradeToV16(
    Migrator migrator,
    GeneratedDatabase db,
  ) async {
    final appDb = db as AppDatabase;
    final existingTables = await db
        .customSelect(
          "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'shop_expenses';",
        )
        .get();
    if (existingTables.isEmpty) {
      await migrator.createTable(appDb.shopExpenses);
    }

    final existingIndexes = await db
        .customSelect(
          "SELECT name FROM sqlite_master WHERE type = 'index' "
          "AND name IN ('idx_shop_expenses_date_status', 'idx_shop_expenses_closing');",
        )
        .get();
    final indexNames =
        existingIndexes.map((QueryRow row) => row.read<String>('name')).toSet();
    for (final (name, index) in <(String, Index)>[
      ('idx_shop_expenses_date_status', appDb.idxShopExpensesDateStatus),
      ('idx_shop_expenses_closing', appDb.idxShopExpensesClosing),
    ]) {
      if (!indexNames.contains(name)) {
        await migrator.createIndex(index);
      }
    }
  }

  static Future<void> _upgradeToV17(
    Migrator migrator,
    GeneratedDatabase db,
  ) async {
    final appDb = db as AppDatabase;
    final existingTables = await db
        .customSelect(
          "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'vendor_ledger_entries';",
        )
        .get();
    if (existingTables.isEmpty) {
      await migrator.createTable(appDb.vendorLedgerEntries);
    }

    final existingIndexes = await db
        .customSelect(
          "SELECT name FROM sqlite_master WHERE type = 'index' "
          "AND name IN ('idx_vendor_ledger_supplier_date', 'idx_vendor_ledger_type_date');",
        )
        .get();
    final indexNames =
        existingIndexes.map((QueryRow row) => row.read<String>('name')).toSet();
    for (final (name, index) in <(String, Index)>[
      ('idx_vendor_ledger_supplier_date', appDb.idxVendorLedgerSupplierDate),
      ('idx_vendor_ledger_type_date', appDb.idxVendorLedgerTypeDate),
    ]) {
      if (!indexNames.contains(name)) {
        await migrator.createIndex(index);
      }
    }
  }

  static Future<void> _upgradeToV18(
    Migrator migrator,
    GeneratedDatabase db,
  ) async {
    final appDb = db as AppDatabase;
    final existingTables = await db
        .customSelect(
          "SELECT name FROM sqlite_master WHERE type = 'table' "
          "AND name IN ('fiscal_year_closings', 'fiscal_year_opening_balances');",
        )
        .get();
    final tableNames =
        existingTables.map((QueryRow row) => row.read<String>('name')).toSet();
    if (!tableNames.contains('fiscal_year_closings')) {
      await migrator.createTable(appDb.fiscalYearClosings);
    }
    if (!tableNames.contains('fiscal_year_opening_balances')) {
      await migrator.createTable(appDb.fiscalYearOpeningBalances);
    }

    final existingIndexes = await db
        .customSelect(
          "SELECT name FROM sqlite_master WHERE type = 'index' "
          "AND name IN ('idx_fy_closings_dates', 'idx_fy_openings_closing', 'idx_fy_openings_date_entity');",
        )
        .get();
    final indexNames =
        existingIndexes.map((QueryRow row) => row.read<String>('name')).toSet();
    for (final (name, index) in <(String, Index)>[
      ('idx_fy_closings_dates', appDb.idxFyClosingsDates),
      ('idx_fy_openings_closing', appDb.idxFyOpeningsClosing),
      ('idx_fy_openings_date_entity', appDb.idxFyOpeningsDateEntity),
    ]) {
      if (!indexNames.contains(name)) {
        await migrator.createIndex(index);
      }
    }
  }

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
