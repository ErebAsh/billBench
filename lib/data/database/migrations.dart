// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:math' as math;

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/database/tables/batch_tables.dart';
import 'package:billbench/domain/sync/branch_namespace.dart';
import 'package:drift/drift.dart';

/// Signature for a single incremental schema upgrade targeting version `N`
/// (upgrading from `N - 1` to `N`).
typedef MigrationStep = Future<void> Function(
  Migrator migrator,
  GeneratedDatabase db,
);

/// Sequential schema migration router and safety verifier for BillBench SQLite.
abstract final class AppDatabaseMigrations {
  /// Active production schema version including V21 multi-branch registry & partitioning.
  static const int currentSchemaVersion = 21;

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
    19: _upgradeToV19,
    20: _upgradeToV20,
    21: _upgradeToV21,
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

  static Future<void> _upgradeToV19(
    Migrator migrator,
    GeneratedDatabase db,
  ) async {
    final appDb = db as AppDatabase;
    final existingTables = await db
        .customSelect(
          "SELECT name FROM sqlite_master WHERE type = 'table' "
          "AND name IN ('product_batches', 'batch_allocations', 'stock_audit_sessions', 'stock_audit_lines');",
        )
        .get();
    final tableNames =
        existingTables.map((QueryRow row) => row.read<String>('name')).toSet();
    if (!tableNames.contains('product_batches')) {
      await migrator.createTable(appDb.productBatches);
    }
    if (!tableNames.contains('batch_allocations')) {
      await migrator.createTable(appDb.batchAllocations);
    }
    if (!tableNames.contains('stock_audit_sessions')) {
      await migrator.createTable(appDb.stockAuditSessions);
    }
    if (!tableNames.contains('stock_audit_lines')) {
      await migrator.createTable(appDb.stockAuditLines);
    }

    final existingIndexes = await db
        .customSelect(
          "SELECT name FROM sqlite_master WHERE type = 'index' "
          'AND name IN ('
          "'idx_product_batches_fefo', "
          "'idx_product_batches_batch_no', "
          "'idx_product_batches_purchase', "
          "'idx_batch_allocations_batch', "
          "'idx_batch_allocations_bill', "
          "'idx_batch_allocations_product', "
          "'idx_stock_audit_sessions_status', "
          "'idx_stock_audit_lines_session'"
          ');',
        )
        .get();
    final indexNames =
        existingIndexes.map((QueryRow row) => row.read<String>('name')).toSet();
    for (final (name, index) in <(String, Index)>[
      ('idx_product_batches_fefo', appDb.idxProductBatchesFefo),
      ('idx_product_batches_batch_no', appDb.idxProductBatchesBatchNo),
      ('idx_product_batches_purchase', appDb.idxProductBatchesPurchase),
      ('idx_batch_allocations_batch', appDb.idxBatchAllocationsBatch),
      ('idx_batch_allocations_bill', appDb.idxBatchAllocationsBill),
      ('idx_batch_allocations_product', appDb.idxBatchAllocationsProduct),
      ('idx_stock_audit_sessions_status', appDb.idxStockAuditSessionsStatus),
      ('idx_stock_audit_lines_session', appDb.idxStockAuditLinesSession),
    ]) {
      if (!indexNames.contains(name)) {
        await migrator.createIndex(index);
      }
    }

    // Backfill opening stock safely per product (idempotent if batches already exist).
    final migrationTs = DateTime.now().toUtc().toIso8601String();
    final productRows = await db
        .customSelect(
          'SELECT id, price_paise, cost_paise, stock_qty FROM products ORDER BY id ASC;',
        )
        .get();

    for (final prod in productRows) {
      final productId = prod.read<int>('id');
      final pricePaise = prod.read<int>('price_paise');
      final costPaise = prod.readNullable<int>('cost_paise') ?? 0;
      final stockQty = prod.read<int>('stock_qty');

      final existingBatchCountRow = await db
          .customSelect(
            'SELECT COUNT(*) AS c FROM product_batches WHERE product_id = ?;',
            variables: <Variable<Object>>[Variable.withInt(productId)],
          )
          .getSingle();
      if (existingBatchCountRow.read<int>('c') > 0 || stockQty == 0) {
        continue;
      }

      if (stockQty < 0) {
        await db.customInsert(
          'INSERT INTO product_batches '
          '(product_id, batch_no, mrp_paise, cost_paise, qty_initial, qty_remaining, '
          'expiry_date, purchase_entry_id, is_opening_backfill, created_at) '
          'VALUES (?, ?, ?, ?, ?, ?, NULL, NULL, 1, ?);',
          variables: <Variable<Object>>[
            Variable.withInt(productId),
            Variable.withString(ProductBatches.openingDeficitBatchNo),
            Variable.withInt(pricePaise),
            Variable.withInt(costPaise),
            Variable.withInt(stockQty),
            Variable.withInt(stockQty),
            Variable.withString(migrationTs),
          ],
        );
        final batchIdRow = await db
            .customSelect('SELECT last_insert_rowid() AS id;')
            .getSingle();
        final batchId = batchIdRow.read<int>('id');
        await db.customInsert(
          'INSERT INTO batch_allocations '
          '(batch_id, product_id, allocation_type, qty_delta, '
          'unit_cost_paise_snapshot, mrp_paise_snapshot, note, created_at) '
          'VALUES (?, ?, ?, ?, ?, ?, ?, ?);',
          variables: <Variable<Object>>[
            Variable.withInt(batchId),
            Variable.withInt(productId),
            Variable.withString(BatchAllocationType.opening.dbValue),
            Variable.withInt(stockQty),
            Variable.withInt(costPaise),
            Variable.withInt(pricePaise),
            Variable.withString('v18 -> v19 legacy negative stock backfill'),
            Variable.withString(migrationTs),
          ],
        );
        continue;
      }

      var remaining = stockQty;
      final purchaseRows = await db
          .customSelect(
            'SELECT id, qty, cost_paise, expiry_date, created_at '
            'FROM purchase_entries '
            'WHERE product_id = ? '
            'ORDER BY created_at DESC, id DESC;',
            variables: <Variable<Object>>[Variable.withInt(productId)],
          )
          .get();

      for (final pe in purchaseRows) {
        if (remaining <= 0) break;
        final peId = pe.read<int>('id');
        final peQty = pe.read<int>('qty');
        if (peQty <= 0) continue;

        final take = math.min(remaining, peQty);
        final peCost = pe.read<int>('cost_paise');
        final peExpiry = pe.readNullable<String>('expiry_date');
        final peCreatedAt = pe.read<String>('created_at');

        await db.customInsert(
          'INSERT INTO product_batches '
          '(product_id, batch_no, mrp_paise, cost_paise, qty_initial, qty_remaining, '
          'expiry_date, purchase_entry_id, is_opening_backfill, created_at) '
          'VALUES (?, ?, ?, ?, ?, ?, ?, ?, 1, ?);',
          variables: <Variable<Object>>[
            Variable.withInt(productId),
            Variable.withString('LOT-PE-$peId'),
            Variable.withInt(pricePaise),
            Variable.withInt(peCost),
            Variable.withInt(peQty),
            Variable.withInt(take),
            peExpiry == null
                ? const Variable<Object>(null)
                : Variable.withString(peExpiry),
            Variable.withInt(peId),
            Variable.withString(peCreatedAt),
          ],
        );
        final batchIdRow = await db
            .customSelect('SELECT last_insert_rowid() AS id;')
            .getSingle();
        final batchId = batchIdRow.read<int>('id');
        await db.customInsert(
          'INSERT INTO batch_allocations '
          '(batch_id, product_id, allocation_type, qty_delta, '
          'unit_cost_paise_snapshot, mrp_paise_snapshot, note, created_at) '
          'VALUES (?, ?, ?, ?, ?, ?, ?, ?);',
          variables: <Variable<Object>>[
            Variable.withInt(batchId),
            Variable.withInt(productId),
            Variable.withString(BatchAllocationType.opening.dbValue),
            Variable.withInt(take),
            Variable.withInt(peCost),
            Variable.withInt(pricePaise),
            Variable.withString('v18 -> v19 backfill from purchase #$peId'),
            Variable.withString(migrationTs),
          ],
        );
        remaining -= take;
      }

      if (remaining > 0) {
        await db.customInsert(
          'INSERT INTO product_batches '
          '(product_id, batch_no, mrp_paise, cost_paise, qty_initial, qty_remaining, '
          'expiry_date, purchase_entry_id, is_opening_backfill, created_at) '
          'VALUES (?, ?, ?, ?, ?, ?, NULL, NULL, 1, ?);',
          variables: <Variable<Object>>[
            Variable.withInt(productId),
            Variable.withString(ProductBatches.openingUnbatchedBatchNo),
            Variable.withInt(pricePaise),
            Variable.withInt(costPaise),
            Variable.withInt(remaining),
            Variable.withInt(remaining),
            Variable.withString(migrationTs),
          ],
        );
        final batchIdRow = await db
            .customSelect('SELECT last_insert_rowid() AS id;')
            .getSingle();
        final batchId = batchIdRow.read<int>('id');
        await db.customInsert(
          'INSERT INTO batch_allocations '
          '(batch_id, product_id, allocation_type, qty_delta, '
          'unit_cost_paise_snapshot, mrp_paise_snapshot, note, created_at) '
          'VALUES (?, ?, ?, ?, ?, ?, ?, ?);',
          variables: <Variable<Object>>[
            Variable.withInt(batchId),
            Variable.withInt(productId),
            Variable.withString(BatchAllocationType.opening.dbValue),
            Variable.withInt(remaining),
            Variable.withInt(costPaise),
            Variable.withInt(pricePaise),
            Variable.withString('v18 -> v19 unbatched opening stock backfill'),
            Variable.withString(migrationTs),
          ],
        );
      }
    }

    // Verify 100% inventory conservation post-backfill.
    final driftRows = await db
        .customSelect(
          'SELECT p.id, p.stock_qty, COALESCE(SUM(pb.qty_remaining), 0) AS batch_sum '
          'FROM products p '
          'LEFT JOIN product_batches pb ON pb.product_id = p.id '
          'GROUP BY p.id, p.stock_qty '
          'HAVING COALESCE(SUM(pb.qty_remaining), 0) != p.stock_qty;',
        )
        .get();
    if (driftRows.isNotEmpty) {
      final first = driftRows.first;
      throw StorageFailure(
        'v18 -> v19 batch backfill failed conservation for product '
        '#${first.read<int>('id')} '
        '(stock=${first.read<int>('stock_qty')}, '
        'batches=${first.read<int>('batch_sum')}).',
      );
    }
  }

  static Future<void> _upgradeToV20(
    Migrator migrator,
    GeneratedDatabase db,
  ) async {
    final appDb = db as AppDatabase;
    final existingTables = await db
        .customSelect(
          "SELECT name FROM sqlite_master WHERE type = 'table' "
          "AND name IN ('loyalty_configs', 'loyalty_entries', 'store_credit_entries');",
        )
        .get();
    final tableNames =
        existingTables.map((QueryRow row) => row.read<String>('name')).toSet();
    if (!tableNames.contains('loyalty_configs')) {
      await migrator.createTable(appDb.loyaltyConfigs);
    }
    if (!tableNames.contains('loyalty_entries')) {
      await migrator.createTable(appDb.loyaltyEntries);
    }
    if (!tableNames.contains('store_credit_entries')) {
      await migrator.createTable(appDb.storeCreditEntries);
    }

    final existingIndexes = await db
        .customSelect(
          "SELECT name FROM sqlite_master WHERE type = 'index' "
          'AND name IN ('
          "'idx_loyalty_entries_customer_time', "
          "'idx_loyalty_entries_bill', "
          "'idx_loyalty_entries_expiry', "
          "'idx_store_credit_customer_time', "
          "'idx_store_credit_bill'"
          ');',
        )
        .get();
    final indexNames =
        existingIndexes.map((QueryRow row) => row.read<String>('name')).toSet();
    for (final (name, index) in <(String, Index)>[
      (
        'idx_loyalty_entries_customer_time',
        appDb.idxLoyaltyEntriesCustomerTime,
      ),
      ('idx_loyalty_entries_bill', appDb.idxLoyaltyEntriesBill),
      ('idx_loyalty_entries_expiry', appDb.idxLoyaltyEntriesExpiry),
      ('idx_store_credit_customer_time', appDb.idxStoreCreditCustomerTime),
      ('idx_store_credit_bill', appDb.idxStoreCreditBill),
    ]) {
      if (!indexNames.contains(name)) {
        await migrator.createIndex(index);
      }
    }

    final configCountRow = await db
        .customSelect('SELECT COUNT(*) AS c FROM loyalty_configs WHERE id = 1;')
        .getSingle();
    if (configCountRow.read<int>('c') == 0) {
      await db.customInsert(
        'INSERT INTO loyalty_configs '
        '(id, enabled, earn_spend_step_paise, earn_points_per_step, '
        'min_bill_paise_for_earn, point_value_paise, max_redeem_bps, '
        'min_redeem_points, expiry_days, allow_earn_on_khata, updated_at) '
        'VALUES (1, 0, 10000, 1, 10000, 100, 5000, 1, NULL, 0, ?);',
        variables: <Variable<Object>>[
          Variable.withString(DateTime.now().toUtc().toIso8601String()),
        ],
      );
    }
  }

  static Future<void> _upgradeToV21(
    Migrator migrator,
    GeneratedDatabase db,
  ) async {
    final appDb = db as AppDatabase;
    final existingTables = await db
        .customSelect(
          "SELECT name FROM sqlite_master WHERE type = 'table' "
          "AND name IN ('branches', 'branch_node_bindings', 'branch_stock_balances');",
        )
        .get();
    final tableNames =
        existingTables.map((QueryRow row) => row.read<String>('name')).toSet();
    if (!tableNames.contains('branches')) {
      await migrator.createTable(appDb.branches);
    }
    if (!tableNames.contains('branch_node_bindings')) {
      await migrator.createTable(appDb.branchNodeBindings);
    }
    if (!tableNames.contains('branch_stock_balances')) {
      await migrator.createTable(appDb.branchStockBalances);
    }

    for (final (name, index) in <(String, Index)>[
      ('idx_branches_store_status', appDb.idxBranchesStoreStatus),
      ('idx_branch_nodes_branch', appDb.idxBranchNodesBranch),
      ('idx_branch_stock_branch_product', appDb.idxBranchStockBranchProduct),
    ]) {
      final idxRows = await db
          .customSelect(
            "SELECT 1 FROM sqlite_master WHERE type = 'index' AND name = ?;",
            variables: <Variable<Object>>[Variable.withString(name)],
          )
          .get();
      if (idxRows.isEmpty) {
        await migrator.createIndex(index);
      }
    }

    const branchScopedTables = <String>[
      'bills',
      'payments',
      'khata_entries',
      'stock_movements',
      'day_closings',
      'cash_shifts',
      'shop_expenses',
      'purchase_entries',
      'stock_writeoffs',
      'vendor_ledger_entries',
      'sales_returns',
      'product_batches',
      'event_log',
    ];

    for (final tableName in branchScopedTables) {
      final tableExists = await db
          .customSelect(
            "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = ?;",
            variables: <Variable<Object>>[Variable.withString(tableName)],
          )
          .get();
      if (tableExists.isEmpty) continue;

      final cols = await db.customSelect('PRAGMA table_info($tableName);').get();
      final hasBranchId =
          cols.any((QueryRow r) => r.read<String>('name') == 'branch_id');
      if (!hasBranchId) {
        await db.customStatement(
          'ALTER TABLE $tableName ADD COLUMN branch_id INTEGER NOT NULL DEFAULT 1;',
        );
      }
    }

    await db.customStatement(
      'CREATE INDEX IF NOT EXISTS idx_bills_branch_date '
      'ON bills (branch_id, created_at);',
    );
    await db.customStatement(
      'CREATE INDEX IF NOT EXISTS idx_payments_branch '
      'ON payments (branch_id, paid_at);',
    );
    await db.customStatement(
      'CREATE INDEX IF NOT EXISTS idx_khata_branch '
      'ON khata_entries (branch_id, customer_id);',
    );
    await db.customStatement(
      'CREATE INDEX IF NOT EXISTS idx_stock_movements_branch '
      'ON stock_movements (branch_id, product_id);',
    );
    await db.customStatement(
      'CREATE INDEX IF NOT EXISTS idx_cash_shifts_branch '
      'ON cash_shifts (branch_id, opened_at);',
    );
    await db.customStatement(
      'CREATE INDEX IF NOT EXISTS idx_event_log_branch '
      'ON event_log (branch_id, hlc_physical_ms, hlc_logical);',
    );

    await ensureDefaultBranchSeed(db);
  }

  /// Idempotently seeds primary Branch #1 (`branch_id = 1`), the local counter
  /// node binding, and branch-scoped stock balances from existing `products`.
  static Future<void> ensureDefaultBranchSeed(GeneratedDatabase db) async {
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final branchTableRows = await db
        .customSelect(
          "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = 'branches';",
        )
        .get();
    if (branchTableRows.isEmpty) return;

    final shopRow = await db
        .customSelect('SELECT name, phone, address FROM shop WHERE id = 1;')
        .getSingleOrNull();
    final shopName = shopRow?.read<String>('name') ?? 'Main Store';
    final storeUid = BranchNamespace.deriveStoreUid(shopName);

    final primaryCount = (await db
            .customSelect('SELECT COUNT(*) AS c FROM branches WHERE id = 1;')
            .getSingle())
        .read<int>('c');
    if (primaryCount == 0) {
      await db.customInsert(
        'INSERT INTO branches '
        '(id, store_uid, branch_code, name, role, phone, address, '
        'is_primary, allow_local_price_override, status, created_at, updated_at) '
        "VALUES (1, ?, 'MAIN', ?, 'head_office', ?, ?, 1, 0, 'active', ?, ?);",
        variables: <Variable<Object>>[
          Variable.withString(storeUid),
          Variable.withString(shopName),
          shopRow?.readNullable<String>('phone') == null
              ? const Variable<Object>(null)
              : Variable.withString(shopRow!.readNullable<String>('phone')!),
          shopRow?.readNullable<String>('address') == null
              ? const Variable<Object>(null)
              : Variable.withString(shopRow!.readNullable<String>('address')!),
          Variable.withString(nowIso),
          Variable.withString(nowIso),
        ],
      );
    }

    final namespacedLocalNode = BranchNamespace.formatNodeId(
      storeUid: storeUid,
      branchId: 1,
      branchCode: BranchNamespace.defaultBranchCode,
      rawNodeId: 'counter-local',
    );
    await db.customInsert(
      'INSERT OR IGNORE INTO branch_node_bindings '
      '(branch_id, raw_node_id, namespaced_node_id, device_label, '
      'last_hlc_physical_ms, last_hlc_logical, is_local_device, updated_at) '
      "VALUES (1, 'counter-local', ?, 'Primary Counter', 0, 0, 1, ?);",
      variables: <Variable<Object>>[
        Variable.withString(namespacedLocalNode),
        Variable.withString(nowIso),
      ],
    );

    await db.customInsert(
      'INSERT OR IGNORE INTO branch_stock_balances '
      '(branch_id, product_id, stock_qty, low_stock_qty, updated_at) '
      'SELECT 1, id, stock_qty, low_stock_qty, ? FROM products;',
      variables: <Variable<Object>>[Variable.withString(nowIso)],
    );
  }

  /// Builds Drift's [MigrationStrategy] with step-by-step upgrade routing and
  /// WAL / foreign-key PRAGMAs applied on every database open.
  static MigrationStrategy buildMigrationStrategy(
    GeneratedDatabase db, {
    Map<int, MigrationStep> stepsOverride = steps,
  }) {
    return MigrationStrategy(
      onCreate: (Migrator m) async {
        // Wrap full DDL + seed + partial indexes in a single atomic transaction
        // so fresh cold opens perform one journal commit instead of ~100 fsyncs.
        await db.transaction(() async {
          await m.createAll();
          await ensureStockAuditSchema(db);
          await ensurePreorderSchema(db);
          await ensureUpiReconcileSchema(db);
          await ensureContainerDepositSchema(db);
          await ensureStockTransferSchema(db);
          await ensureDefaultBranchSeed(db);
        });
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
        if (!details.wasCreated &&
            details.versionNow >= currentSchemaVersion) {
          await db.transaction(() async {
            await ensureStockAuditSchema(db);
            await ensurePreorderSchema(db);
            await ensureUpiReconcileSchema(db);
            await ensureContainerDepositSchema(db);
            await ensureStockTransferSchema(db);
          });
        }
      },
    );
  }

  /// Idempotently creates `stock_audit_sessions` and `stock_audit_lines`
  /// on pre-Phase-162 V19 SQLite files without bumping `currentSchemaVersion`.
  static Future<void> ensureStockAuditSchema(GeneratedDatabase db) async {
    await db.customStatement(
      'CREATE TABLE IF NOT EXISTS stock_audit_sessions ('
      'id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, '
      'audit_no TEXT NOT NULL UNIQUE, '
      'aisle_label TEXT NULL, '
      'scope_type TEXT NOT NULL, '
      'blind_mode INTEGER NOT NULL DEFAULT 1, '
      "status TEXT NOT NULL DEFAULT 'counting', "
      'created_by_staff_id INTEGER NULL, '
      'created_by_name TEXT NULL, '
      'approved_by_staff_id INTEGER NULL, '
      'approved_by_name TEXT NULL, '
      'notes TEXT NULL, '
      'created_at TEXT NOT NULL, '
      'reconciled_at TEXT NULL, '
      "CHECK (scope_type IN ('all_active','low_stock','custom')), "
      "CHECK (status IN ('counting','reconciled','cancelled'))"
      ');',
    );
    await db.customStatement(
      'CREATE INDEX IF NOT EXISTS idx_stock_audit_sessions_status '
      'ON stock_audit_sessions (status, created_at);',
    );
    await db.customStatement(
      'CREATE TABLE IF NOT EXISTS stock_audit_lines ('
      'id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, '
      'session_id INTEGER NOT NULL REFERENCES stock_audit_sessions (id), '
      'product_id INTEGER NOT NULL REFERENCES products (id), '
      'product_name_snapshot TEXT NOT NULL, '
      'unit_snapshot TEXT NOT NULL, '
      'unit_cost_paise_snapshot INTEGER NOT NULL, '
      'expected_qty INTEGER NOT NULL, '
      'counted_qty INTEGER NULL, '
      'variance_qty INTEGER NOT NULL DEFAULT 0, '
      'signed_variance_value_paise INTEGER NOT NULL DEFAULT 0, '
      'writeoff_id INTEGER NULL REFERENCES stock_writeoffs (id), '
      'counted_at TEXT NULL, '
      'updated_at TEXT NOT NULL, '
      'UNIQUE (session_id, product_id), '
      'CHECK (unit_cost_paise_snapshot >= 0), '
      'CHECK (counted_qty IS NULL OR counted_qty >= 0)'
      ');',
    );
    await db.customStatement(
      'CREATE INDEX IF NOT EXISTS idx_stock_audit_lines_session '
      'ON stock_audit_lines (session_id, product_id);',
    );
  }

  /// Idempotently creates `preorders` and `preorder_lines` on V20 SQLite files
  /// without bumping `currentSchemaVersion` (`Phase 167`).
  static Future<void> ensurePreorderSchema(GeneratedDatabase db) async {
    await db.customStatement(
      'CREATE TABLE IF NOT EXISTS preorders ('
      'id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, '
      'order_no TEXT NOT NULL UNIQUE, '
      'customer_id INTEGER NULL REFERENCES customers (id), '
      'customer_name TEXT NOT NULL, '
      'customer_phone TEXT NULL, '
      'delivery_note TEXT NULL, '
      'raw_list_text TEXT NOT NULL, '
      "status TEXT NOT NULL DEFAULT 'intake', "
      'converted_bill_id INTEGER NULL REFERENCES bills (id), '
      'created_at TEXT NOT NULL, '
      'updated_at TEXT NOT NULL, '
      'converted_at TEXT NULL, '
      "CHECK (status IN ('intake','packing','ready','converted','cancelled'))"
      ');',
    );
    await db.customStatement(
      'CREATE INDEX IF NOT EXISTS idx_preorders_status_created '
      'ON preorders (status, created_at);',
    );
    await db.customStatement(
      'CREATE TABLE IF NOT EXISTS preorder_lines ('
      'id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, '
      'preorder_id INTEGER NOT NULL REFERENCES preorders (id), '
      'line_order INTEGER NOT NULL, '
      'raw_text TEXT NOT NULL, '
      'product_id INTEGER NULL REFERENCES products (id), '
      'name_snapshot TEXT NOT NULL, '
      'unit_snapshot TEXT NULL, '
      'qty INTEGER NOT NULL DEFAULT 0, '
      'unit_price_paise INTEGER NOT NULL DEFAULT 0, '
      'locked_budget_paise INTEGER NULL, '
      'is_packed INTEGER NOT NULL DEFAULT 0, '
      'packed_at TEXT NULL, '
      "status TEXT NOT NULL DEFAULT 'unresolved', "
      "CHECK (unit_snapshot IS NULL OR unit_snapshot IN ('piece','kg','litre')), "
      'CHECK (qty >= 0), '
      'CHECK (unit_price_paise >= 0), '
      'CHECK (locked_budget_paise IS NULL OR locked_budget_paise >= 0), '
      "CHECK (status IN ('matched','ambiguous','unresolved'))"
      ');',
    );
    await db.customStatement(
      'CREATE INDEX IF NOT EXISTS idx_preorder_lines_order '
      'ON preorder_lines (preorder_id, line_order, id);',
    );
  }

  /// Idempotently creates `upi_bank_settlements` and `upi_payment_references`
  /// on V20 SQLite files without bumping `currentSchemaVersion` (`Phase 168`).
  static Future<void> ensureUpiReconcileSchema(GeneratedDatabase db) async {
    await db.customStatement(
      'CREATE TABLE IF NOT EXISTS upi_bank_settlements ('
      'id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, '
      'settlement_date TEXT NOT NULL, '
      'bank_utr TEXT NULL, '
      'bank_name TEXT NULL, '
      "source TEXT NOT NULL DEFAULT 'manual', "
      'amount_paise INTEGER NOT NULL, '
      'note TEXT NULL, '
      'recorded_by_staff_id INTEGER NULL, '
      'created_at TEXT NOT NULL, '
      'updated_at TEXT NOT NULL, '
      'CHECK (amount_paise > 0), '
      "CHECK (source IN ('manual','statement_paste','psp_batch'))"
      ');',
    );
    await db.customStatement(
      'CREATE INDEX IF NOT EXISTS idx_upi_settlements_date '
      'ON upi_bank_settlements (settlement_date, created_at);',
    );
    await db.customStatement(
      'CREATE TABLE IF NOT EXISTS upi_payment_references ('
      'id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, '
      'payment_id INTEGER NOT NULL UNIQUE REFERENCES payments (id), '
      'utr_code TEXT NULL, '
      'payer_app TEXT NULL, '
      "settlement_status TEXT NOT NULL DEFAULT 'unsettled', "
      'settlement_entry_id INTEGER NULL REFERENCES upi_bank_settlements (id), '
      'matched_at TEXT NULL, '
      'notes TEXT NULL, '
      'created_at TEXT NOT NULL, '
      'updated_at TEXT NOT NULL, '
      "CHECK (settlement_status IN ('unsettled','matched','disputed')), "
      "CHECK ((settlement_status = 'matched' AND settlement_entry_id IS NOT NULL) OR settlement_status != 'matched')"
      ');',
    );
    await db.customStatement(
      'CREATE INDEX IF NOT EXISTS idx_upi_payment_refs_status '
      'ON upi_payment_references (settlement_status, settlement_entry_id);',
    );
    await db.customStatement(
      'CREATE UNIQUE INDEX IF NOT EXISTS idx_upi_payment_refs_utr '
      'ON upi_payment_references (utr_code) '
      'WHERE utr_code IS NOT NULL;',
    );
  }

  /// Idempotently creates `container_deposit_entries` on V20 SQLite files
  /// without bumping `currentSchemaVersion` (`Phase 169`).
  static Future<void> ensureContainerDepositSchema(GeneratedDatabase db) async {
    await db.customStatement(
      'CREATE TABLE IF NOT EXISTS container_deposit_entries ('
      'id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, '
      'customer_id INTEGER NOT NULL REFERENCES customers (id), '
      'bill_id INTEGER NULL REFERENCES bills (id), '
      'container_type TEXT NOT NULL, '
      'container_label TEXT NOT NULL, '
      'event_type TEXT NOT NULL, '
      'signed_qty INTEGER NOT NULL, '
      'exchange_qty INTEGER NOT NULL DEFAULT 0, '
      'unit_deposit_paise INTEGER NOT NULL, '
      'signed_liability_paise INTEGER NOT NULL, '
      "settlement_method TEXT NOT NULL DEFAULT 'cash', "
      'note TEXT NULL, '
      'created_at TEXT NOT NULL, '
      "CHECK (container_type IN ('milk_bottle','crate','oil_can','water_jar','soda_crate','custom')), "
      "CHECK (event_type IN ('issue','return_refund','exchange','forfeit')), "
      "CHECK (settlement_method IN ('cash','upi','khata','none')), "
      'CHECK (unit_deposit_paise > 0), '
      'CHECK (exchange_qty >= 0), '
      "CHECK ((event_type = 'issue' AND signed_qty > 0 AND signed_liability_paise > 0) OR (event_type IN ('return_refund','forfeit') AND signed_qty < 0 AND signed_liability_paise < 0) OR (event_type = 'exchange' AND signed_qty = 0 AND signed_liability_paise = 0 AND exchange_qty > 0))"
      ');',
    );
    await db.customStatement(
      'CREATE INDEX IF NOT EXISTS idx_container_deposits_customer_time '
      'ON container_deposit_entries (customer_id, created_at);',
    );
    await db.customStatement(
      'CREATE INDEX IF NOT EXISTS idx_container_deposits_bill '
      'ON container_deposit_entries (bill_id);',
    );
  }

  /// Idempotently creates `stock_transfer_vouchers` and `stock_transfer_lines`
  /// on V21 SQLite files without bumping `currentSchemaVersion` (`Phase 174`).
  static Future<void> ensureStockTransferSchema(GeneratedDatabase db) async {
    await db.customStatement(
      'CREATE TABLE IF NOT EXISTS stock_transfer_vouchers ('
      'id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, '
      'voucher_no TEXT NOT NULL UNIQUE, '
      'source_branch_id INTEGER NOT NULL REFERENCES branches (id), '
      'dest_branch_id INTEGER NOT NULL REFERENCES branches (id), '
      "status TEXT NOT NULL DEFAULT 'dispatched', "
      'note TEXT NULL, '
      'dispatched_by_staff_id INTEGER NULL, '
      'received_by_staff_id INTEGER NULL, '
      'dispatched_at TEXT NOT NULL, '
      'closed_at TEXT NULL, '
      'updated_at TEXT NOT NULL, '
      'CHECK (source_branch_id != dest_branch_id), '
      "CHECK (status IN ('dispatched','partially_received','received','cancelled'))"
      ');',
    );
    await db.customStatement(
      'CREATE INDEX IF NOT EXISTS idx_stock_transfers_branches_status '
      'ON stock_transfer_vouchers (source_branch_id, dest_branch_id, status);',
    );
    await db.customStatement(
      'CREATE INDEX IF NOT EXISTS idx_stock_transfers_dest_status '
      'ON stock_transfer_vouchers (dest_branch_id, status, dispatched_at);',
    );
    await db.customStatement(
      'CREATE TABLE IF NOT EXISTS stock_transfer_lines ('
      'id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, '
      'voucher_id INTEGER NOT NULL REFERENCES stock_transfer_vouchers (id), '
      'product_id INTEGER NOT NULL REFERENCES products (id), '
      'name_snapshot TEXT NOT NULL, '
      'unit_snapshot TEXT NOT NULL, '
      'dispatched_qty INTEGER NOT NULL, '
      'received_qty INTEGER NOT NULL DEFAULT 0, '
      'returned_qty INTEGER NOT NULL DEFAULT 0, '
      'unit_cost_paise_snapshot INTEGER NOT NULL DEFAULT 0, '
      'UNIQUE (voucher_id, product_id), '
      'CHECK (dispatched_qty > 0), '
      'CHECK (received_qty >= 0), '
      'CHECK (returned_qty >= 0), '
      'CHECK (received_qty + returned_qty <= dispatched_qty), '
      'CHECK (unit_cost_paise_snapshot >= 0)'
      ');',
    );
    await db.customStatement(
      'CREATE INDEX IF NOT EXISTS idx_stock_transfer_lines_voucher '
      'ON stock_transfer_lines (voucher_id, product_id);',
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

    await db.transaction(() async {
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
    });
  }
}
