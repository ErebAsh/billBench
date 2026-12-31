// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:io';

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/database/db_health_service.dart';
import 'package:billbench/data/database/migrations.dart';
import 'package:billbench/data/database/tables/expense_tables.dart';
import 'package:billbench/data/database/tables/purchase_tables.dart';
import 'package:billbench/data/database/tables/staff_tables.dart';
import 'package:billbench/data/repositories/bill_repository.dart';
import 'package:billbench/data/repositories/customer_repository.dart';
import 'package:billbench/data/repositories/expense_repository.dart';
import 'package:billbench/data/repositories/khata_repository.dart';
import 'package:billbench/data/repositories/purchase_repository.dart';
import 'package:billbench/data/repositories/reports_repository.dart';
import 'package:billbench/data/repositories/returns_repository.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/data/repositories/vendor_ledger_repository.dart';
import 'package:billbench/domain/accounting/accounting_invariant_verifier.dart';
import 'package:billbench/domain/accounting/fy_rollover_service.dart';
import 'package:billbench/domain/auth/rbac_policy.dart';
import 'package:billbench/domain/pricing/returns_calculator.dart';
import 'package:billbench/domain/reports/pnl_calculator.dart';
import 'package:billbench/services/security/audit_chain_service.dart';
import 'package:billbench/services/security/pin_hasher.dart';
import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

/// Authentic pre-V2 V1 SQLite schema baseline matching BillBench's initial release
/// (before `cost_paise`, `suppliers`, `is_pinned`, `misc_charges_paise`, `staff_id`,
/// and V4–V18 tables were introduced).
class _AuthenticV1Database extends AppDatabase {
  _AuthenticV1Database(super.executor);

  @override
  int get schemaVersion => 1;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (Migrator m) async {
          await m.createTable(shops);
          await customStatement('''
            CREATE TABLE products (
              id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
              name TEXT NOT NULL,
              local_name TEXT NULL,
              unit TEXT NOT NULL CHECK (unit IN ('piece','kg','litre')),
              price_paise INTEGER NOT NULL CHECK (price_paise >= 0),
              barcode TEXT NULL UNIQUE,
              stock_qty INTEGER NOT NULL DEFAULT 0,
              low_stock_qty INTEGER NOT NULL DEFAULT 0,
              image_path TEXT NULL,
              active INTEGER NOT NULL DEFAULT 1 CHECK (active IN (0, 1))
            );
          ''');
          await m.createTable(productAliases);
          await customStatement('''
            CREATE TABLE customers (
              id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
              name TEXT NOT NULL,
              phone TEXT NULL,
              credit_limit_paise INTEGER NULL
            );
          ''');
          await customStatement('''
            CREATE TABLE bills (
              id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
              bill_no TEXT NOT NULL UNIQUE,
              created_at TEXT NOT NULL,
              customer_id INTEGER NULL REFERENCES customers(id),
              subtotal_paise INTEGER NOT NULL,
              discount_paise INTEGER NOT NULL DEFAULT 0,
              total_paise INTEGER NOT NULL,
              status TEXT NOT NULL DEFAULT 'final' CHECK (status IN ('final','cancelled'))
            );
          ''');
          await m.createTable(labels);
          await m.createTable(billItems);
          await m.createTable(payments);
          await m.createTable(khataEntries);
          await m.createTable(stockMovements);
          await m.createTable(dayClosings);
          await m.createIndex(idxProductsActiveName);
          await m.createIndex(idxBillsDate);
          await m.createIndex(idxKhataCustomer);
        },
        beforeOpen: (_) async {
          await customStatement('PRAGMA foreign_keys = ON;');
        },
      );
}

/// Test database supporting upgrades up to any arbitrary [targetVersion] in `1..18`.
class _MatrixTargetDatabase extends AppDatabase {
  _MatrixTargetDatabase(
    super.executor, {
    required this.targetVersion,
    this.stepsOverride = AppDatabaseMigrations.steps,
  });

  final int targetVersion;
  final Map<int, MigrationStep> stepsOverride;

  @override
  int get schemaVersion => targetVersion;

  @override
  MigrationStrategy get migration => AppDatabaseMigrations.buildMigrationStrategy(
        this,
        stepsOverride: stepsOverride,
      );
}

/// Canonical conservation vector capturing every table row count and integer-paise
/// sum before & after a schema upgrade (`Phase 148`).
class _ConservationVector {
  const _ConservationVector({
    required this.tableCounts,
    required this.billTotalSumPaise,
    required this.billItemSumPaise,
    required this.paymentSumPaise,
    required this.khataSumPaise,
    required this.stockMoveSumQty,
    required this.dayClosingExpectedSumPaise,
    required this.purchaseValueSumPaise,
    required this.salesReturnSumPaise,
    required this.writeoffLossSumPaise,
    required this.expenseSumPaise,
    required this.vendorLedgerSumPaise,
  });

  final Map<String, int> tableCounts;
  final int billTotalSumPaise;
  final int billItemSumPaise;
  final int paymentSumPaise;
  final int khataSumPaise;
  final int stockMoveSumQty;
  final int dayClosingExpectedSumPaise;
  final int purchaseValueSumPaise;
  final int salesReturnSumPaise;
  final int writeoffLossSumPaise;
  final int expenseSumPaise;
  final int vendorLedgerSumPaise;
}

Future<Set<String>> _readTables(GeneratedDatabase db) async {
  final rows = await db
      .customSelect(
        "SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%';",
      )
      .get();
  return rows.map((r) => r.read<String>('name')).toSet();
}

Future<Set<String>> _readIndexes(GeneratedDatabase db) async {
  final rows = await db
      .customSelect(
        "SELECT name FROM sqlite_master WHERE type = 'index' AND name NOT LIKE 'sqlite_%';",
      )
      .get();
  return rows.map((r) => r.read<String>('name')).toSet();
}

Future<int> _readUserVersion(GeneratedDatabase db) async {
  final row = await db.customSelect('PRAGMA user_version;').getSingle();
  return row.read<int>('user_version');
}

Future<_ConservationVector> _captureConservationVector(
  GeneratedDatabase db,
) async {
  final existingTables = await _readTables(db);

  Future<int> safeCount(String table) async {
    if (!existingTables.contains(table)) return 0;
    final row =
        await db.customSelect('SELECT COUNT(*) AS c FROM $table;').getSingle();
    return row.read<int>('c');
  }

  Future<int> safeSum(String table, String expr) async {
    if (!existingTables.contains(table)) return 0;
    final row = await db
        .customSelect('SELECT COALESCE(SUM($expr), 0) AS s FROM $table;')
        .getSingle();
    return row.read<int>('s');
  }

  const allTrackedTables = <String>[
    'shop',
    'products',
    'product_aliases',
    'labels',
    'customers',
    'bills',
    'bill_items',
    'payments',
    'khata_entries',
    'stock_movements',
    'day_closings',
    'suppliers',
    'purchase_entries',
    'event_log',
    'active_cart_header',
    'active_cart_lines',
    'parked_carts',
    'price_lists',
    'price_tier_rules',
    'customer_price_lists',
    'promo_schemes',
    'promo_scheme_components',
    'sales_returns',
    'sales_return_items',
    'stock_writeoffs',
    'price_history',
    'staff_profiles',
    'cash_shifts',
    'security_audit_log',
    'shop_expenses',
    'vendor_ledger_entries',
    'fiscal_year_closings',
    'fiscal_year_opening_balances',
  ];

  final counts = <String, int>{};
  for (final t in allTrackedTables) {
    counts[t] = await safeCount(t);
  }

  return _ConservationVector(
    tableCounts: counts,
    billTotalSumPaise: await safeSum('bills', 'total_paise'),
    billItemSumPaise: await safeSum('bill_items', 'line_total_paise'),
    paymentSumPaise: await safeSum('payments', 'amount_paise'),
    khataSumPaise: await safeSum('khata_entries', 'amount_paise'),
    stockMoveSumQty: await safeSum('stock_movements', 'qty_change'),
    dayClosingExpectedSumPaise:
        await safeSum('day_closings', 'expected_cash_paise'),
    purchaseValueSumPaise: await safeSum('purchase_entries', 'cost_paise * qty'),
    salesReturnSumPaise: await safeSum('sales_returns', 'total_refund_paise'),
    writeoffLossSumPaise: await safeSum('stock_writeoffs', 'cost_impact_paise'),
    expenseSumPaise: await safeSum('shop_expenses', 'amount_paise'),
    vendorLedgerSumPaise:
        await safeSum('vendor_ledger_entries', 'signed_amount_paise'),
  );
}

void _assertVectorsEqual(
  _ConservationVector before,
  _ConservationVector after, {
  required String contextLabel,
}) {
  for (final entry in before.tableCounts.entries) {
    expect(
      after.tableCounts[entry.key],
      entry.value,
      reason: '$contextLabel: row count mismatch on table ${entry.key}',
    );
  }
  expect(
    after.billTotalSumPaise,
    before.billTotalSumPaise,
    reason: '$contextLabel: bills.total_paise sum drifted',
  );
  expect(
    after.billItemSumPaise,
    before.billItemSumPaise,
    reason: '$contextLabel: bill_items.line_total_paise sum drifted',
  );
  expect(
    after.paymentSumPaise,
    before.paymentSumPaise,
    reason: '$contextLabel: payments.amount_paise sum drifted',
  );
  expect(
    after.khataSumPaise,
    before.khataSumPaise,
    reason: '$contextLabel: khata_entries.amount_paise sum drifted',
  );
  expect(
    after.stockMoveSumQty,
    before.stockMoveSumQty,
    reason: '$contextLabel: stock_movements.qty_change sum drifted',
  );
  expect(
    after.dayClosingExpectedSumPaise,
    before.dayClosingExpectedSumPaise,
    reason: '$contextLabel: day_closings sum drifted',
  );
  expect(
    after.purchaseValueSumPaise,
    before.purchaseValueSumPaise,
    reason: '$contextLabel: purchase_entries value sum drifted',
  );
  expect(
    after.salesReturnSumPaise,
    before.salesReturnSumPaise,
    reason: '$contextLabel: sales_returns refund sum drifted',
  );
  expect(
    after.writeoffLossSumPaise,
    before.writeoffLossSumPaise,
    reason: '$contextLabel: stock_writeoffs loss sum drifted',
  );
  expect(
    after.expenseSumPaise,
    before.expenseSumPaise,
    reason: '$contextLabel: shop_expenses sum drifted',
  );
  expect(
    after.vendorLedgerSumPaise,
    before.vendorLedgerSumPaise,
    reason: '$contextLabel: vendor_ledger_entries sum drifted',
  );
}

/// Populates authentic V1 records cleanly without referencing columns added in V2..V18.
Future<void> _seedAuthenticV1Data(GeneratedDatabase db) async {
  final pinHash = await PinHasher(iterations: 100).hash('1234');
  await db.customInsert(
    'INSERT INTO shop (id, name, phone, address, upi_id, language, pin_hash) '
    "VALUES (1, 'Lakshmi Kirana Store', '9876500000', 'Main Market', 'lakshmi@upi', 'hi', '$pinHash');",
  );

  // 3 products: sugar (kg), rice (kg), soap (piece).
  await db.customInsert(
    'INSERT INTO products (id, name, local_name, unit, price_paise, barcode, stock_qty, low_stock_qty, active) '
    "VALUES (1, 'Loose Sugar', 'चीनी', 'kg', 4400, '8901001', 48500, 5000, 1);",
  );
  await db.customInsert(
    'INSERT INTO products (id, name, local_name, unit, price_paise, barcode, stock_qty, low_stock_qty, active) '
    "VALUES (2, 'Basmati Rice', 'चावल', 'kg', 9000, '8901002', 30000, 4000, 1);",
  );
  await db.customInsert(
    'INSERT INTO products (id, name, local_name, unit, price_paise, barcode, stock_qty, low_stock_qty, active) '
    "VALUES (3, 'Bath Soap', 'साबुन', 'piece', 3500, '8901003', 98, 10, 1);",
  );

  await db.customInsert(
    "INSERT INTO product_aliases (product_id, alias, language) VALUES (1, 'cheeni', 'hi');",
  );
  await db.customInsert(
    "INSERT INTO product_aliases (product_id, alias, language) VALUES (2, 'chawal', 'hi');",
  );

  await db.customInsert(
    'INSERT INTO customers (id, name, phone, credit_limit_paise) '
    "VALUES (1, 'Ramesh Verma', '9876500001', 500000);",
  );
  await db.customInsert(
    'INSERT INTO customers (id, name, phone, credit_limit_paise) '
    "VALUES (2, 'Sita Devi', '9876500002', 200000);",
  );

  await db.customInsert(
    'INSERT INTO labels (id, code, product_id, qty, price_paise, created_at, sold_bill_id) '
    "VALUES (1, 'SL1001', 1, 500, 2200, '2026-01-10T09:00:00Z', NULL);",
  );

  // Bill #1: ₹22.00 sugar + ₹70.00 soaps - ₹2.00 discount = ₹90.00 (₹40 cash, ₹50 khata).
  await db.customInsert(
    'INSERT INTO bills (id, bill_no, created_at, customer_id, subtotal_paise, discount_paise, total_paise, status) '
    "VALUES (1, 'BB-1001', '2026-01-10T10:00:00Z', 1, 9200, 200, 9000, 'final');",
  );
  await db.customInsert(
    'INSERT INTO bill_items (id, bill_id, product_id, label_id, name_snapshot, qty, unit_price_paise, line_total_paise) '
    "VALUES (1, 1, 1, 1, 'Loose Sugar', 500, 4400, 2200);",
  );
  await db.customUpdate('UPDATE labels SET sold_bill_id = 1 WHERE id = 1;');
  await db.customInsert(
    'INSERT INTO bill_items (id, bill_id, product_id, label_id, name_snapshot, qty, unit_price_paise, line_total_paise) '
    "VALUES (2, 1, 3, NULL, 'Bath Soap', 2, 3500, 7000);",
  );
  await db.customInsert(
    'INSERT INTO payments (id, bill_id, customer_id, method, amount_paise, paid_at) '
    "VALUES (1, 1, 1, 'cash', 4000, '2026-01-10T10:00:00Z');",
  );
  await db.customInsert(
    'INSERT INTO khata_entries (id, customer_id, bill_id, payment_id, amount_paise, created_at, note) '
    "VALUES (1, 1, 1, NULL, 5000, '2026-01-10T10:00:00Z', 'Credit on BB-1001');",
  );

  // Stock movements matching initial + sales.
  await db.customInsert(
    'INSERT INTO stock_movements (product_id, qty_change, reason, bill_id, created_at) '
    "VALUES (1, 50000, 'opening', NULL, '2026-01-01T08:00:00Z');",
  );
  await db.customInsert(
    'INSERT INTO stock_movements (product_id, qty_change, reason, bill_id, created_at) '
    "VALUES (1, -500, 'sale', 1, '2026-01-10T10:00:00Z');",
  );
  await db.customInsert(
    'INSERT INTO stock_movements (product_id, qty_change, reason, bill_id, created_at) '
    "VALUES (2, 30000, 'opening', NULL, '2026-01-01T08:00:00Z');",
  );
  await db.customInsert(
    'INSERT INTO stock_movements (product_id, qty_change, reason, bill_id, created_at) '
    "VALUES (3, 100, 'opening', NULL, '2026-01-01T08:00:00Z');",
  );
  await db.customInsert(
    'INSERT INTO stock_movements (product_id, qty_change, reason, bill_id, created_at) '
    "VALUES (3, -2, 'sale', 1, '2026-01-10T10:00:00Z');",
  );

  // Partial khata repayment by Ramesh: ₹15.00 UPI -> remaining due ₹35.00.
  await db.customInsert(
    'INSERT INTO payments (id, bill_id, customer_id, method, amount_paise, paid_at) '
    "VALUES (2, NULL, 1, 'upi', 1500, '2026-01-12T17:00:00Z');",
  );
  await db.customInsert(
    'INSERT INTO khata_entries (id, customer_id, bill_id, payment_id, amount_paise, created_at, note) '
    "VALUES (2, 1, NULL, 2, -1500, '2026-01-12T17:00:00Z', 'UPI repayment');",
  );

  await db.customInsert(
    'INSERT INTO day_closings (business_date, opening_cash_paise, expected_cash_paise, counted_cash_paise, note) '
    "VALUES ('2026-01-10', 20000, 24000, 24000, 'V1 Day 1 Close');",
  );
}

/// Seeds incremental version-specific production data for every milestone `2..upToVersion`.
Future<void> _seedIncrementalFeatureData(
  GeneratedDatabase db, {
  required int upToVersion,
}) async {
  if (upToVersion >= 2) {
    await db.customUpdate(
      'UPDATE products SET cost_paise = 3800 WHERE id = 1;',
    );
    await db.customInsert(
      'INSERT INTO suppliers (id, name, phone, notes) '
      "VALUES (1, 'Metro Wholesale', '9800011111', 'Primary distributor');",
    );
    await db.customInsert(
      'INSERT INTO purchase_entries (id, supplier_id, product_id, qty, cost_paise, expiry_date, created_at) '
      "VALUES (1, 1, 3, 20, 2600, '2027-06-30', '2026-01-15T11:00:00Z');",
    );
  }
  if (upToVersion >= 3) {
    await db.customUpdate('UPDATE customers SET is_pinned = 1 WHERE id = 1;');
  }
  if (upToVersion >= 4) {
    await db.customInsert(
      'INSERT INTO event_log (event_id, entity_type, entity_id, event_type, hlc_physical_ms, hlc_logical, node_id, payload_json, created_at) '
      "VALUES ('01945000-0000-7000-8000-000000000001', 'bill', 1, 'bill.finalized', 1768039200000, 1, 'counter-a', '{}', '2026-01-10T10:00:00Z');",
    );
  }
  if (upToVersion >= 5) {
    await db.customInsert(
      'INSERT INTO active_cart_header (id, discount_paise, selected_customer_id, selected_customer_name, updated_at) '
      "VALUES (1, 0, 2, 'Sita Devi', '2026-01-20T09:00:00Z');",
    );
    await db.customInsert(
      'INSERT INTO active_cart_lines (id, line_order, line_id, product_id, name_snapshot, unit, unit_price_paise, qty) '
      "VALUES (1, 0, 'line-1', 3, 'Bath Soap', 'piece', 3500, 1);",
    );
    await db.customInsert(
      'INSERT INTO parked_carts (parked_id, label, created_at, items_json) '
      "VALUES ('park-1', 'Customer #2', '2026-01-20T09:05:00Z', '[]');",
    );
  }
  if (upToVersion >= 6) {
    await db.customInsert(
      'INSERT INTO price_lists (id, code, name, tier_type, is_default, active, created_at) '
      "VALUES (1, 'WHOLESALE', 'Wholesale', 'wholesale', 0, 1, '2026-01-20T10:00:00Z');",
    );
    await db.customInsert(
      'INSERT INTO price_tier_rules (id, price_list_id, product_id, min_qty, unit_price_paise, updated_at) '
      "VALUES (1, 1, 3, 10, 3100, '2026-01-20T10:00:00Z');",
    );
    await db.customInsert(
      'INSERT INTO customer_price_lists (customer_id, price_list_id, assigned_at) '
      "VALUES (1, 1, '2026-01-20T10:05:00Z');",
    );
  }
  if (upToVersion >= 7) {
    await db.customInsert(
      'INSERT INTO promo_schemes (id, code, name, scheme_type, bundle_price_paise, active, created_at, updated_at) '
      "VALUES (1, 'COMBO1', 'Soap Combo', 'combo', 6500, 1, '2026-01-21T09:00:00Z', '2026-01-21T09:00:00Z');",
    );
    await db.customInsert(
      'INSERT INTO promo_scheme_components (id, scheme_id, product_id, role, required_qty) '
      "VALUES (1, 1, 3, 'combo_item', 2);",
    );
  }
  if (upToVersion >= 8) {
    // Partial return of 1 Bath Soap (₹35.00 cash refund).
    await db.customInsert(
      'INSERT INTO sales_returns (id, credit_note_no, original_bill_id, customer_id, total_refund_paise, refund_method, cash_refund_paise, upi_refund_paise, khata_credit_paise, created_at, reason) '
      "VALUES (1, 'CN-1001', 1, 1, 3500, 'cash', 3500, 0, 0, '2026-01-22T14:00:00Z', 'Pack dented');",
    );
    await db.customInsert(
      'INSERT INTO sales_return_items (id, sales_return_id, bill_item_id, product_id, name_snapshot, qty_returned, unit_price_paise, refund_paise) '
      "VALUES (1, 1, 2, 3, 'Bath Soap', 1, 3500, 3500);",
    );
  }
  if (upToVersion >= 9) {
    await db.customInsert(
      'INSERT INTO bills (id, bill_no, created_at, customer_id, subtotal_paise, discount_paise, misc_charges_paise, misc_charge_label, round_off_paise, total_paise, status) '
      "VALUES (2, 'BB-1002', '2026-01-25T11:00:00Z', 2, 9000, 0, 200, 'Carry Bag', -20, 9180, 'final');",
    );
    await db.customInsert(
      'INSERT INTO bill_items (id, bill_id, product_id, label_id, name_snapshot, qty, unit_price_paise, line_total_paise) '
      "VALUES (3, 2, 2, NULL, 'Basmati Rice', 1000, 9000, 9000);",
    );
    await db.customInsert(
      'INSERT INTO payments (id, bill_id, customer_id, method, amount_paise, paid_at) '
      "VALUES (3, 2, 2, 'upi', 9180, '2026-01-25T11:00:00Z');",
    );
  }
  if (upToVersion >= 10) {
    await db.customInsert(
      'INSERT INTO stock_writeoffs (id, writeoff_no, product_id, supplier_id, qty, unit_cost_paise, cost_impact_paise, recovered_paise, net_loss_paise, reason_code, notes, created_at) '
      "VALUES (1, 'WO-1001', 1, 1, 500, 3800, 1900, 0, 1900, 'damaged', 'Moisture clump', '2026-01-26T15:00:00Z');",
    );
  }
  if (upToVersion >= 11) {
    await db.customInsert(
      'INSERT INTO price_history (id, product_id, old_price_paise, new_price_paise, old_cost_paise, new_cost_paise, change_source, reason, changed_at) '
      "VALUES (1, 1, 4200, 4400, 3600, 3800, 'catalog_edit', 'Mandi rate revision', '2026-01-27T09:00:00Z');",
    );
  }
  if (upToVersion >= 12) {
    await db.customInsert(
      'INSERT INTO staff_profiles (id, name, role, pin_hash, max_discount_bps, active, created_at, updated_at) '
      "VALUES (1, 'Owner', 'owner', 'salt:hash', 10000, 1, '2026-01-01T00:00:00Z', '2026-01-01T00:00:00Z');",
    );
  }
  if (upToVersion >= 13) {
    await db.customInsert(
      'INSERT INTO cash_shifts (id, shift_no, staff_id, staff_name_snapshot, status, opened_at, opening_cash_paise, expected_cash_paise) '
      "VALUES (1, 'SH-1001', 1, 'Owner', 'open', '2026-01-28T08:00:00Z', 20000, 20000);",
    );
  }
  if (upToVersion >= 14) {
    final hex64 = 'a' * 64;
    final zero64 = '0' * 64;
    await db.customInsert(
      'INSERT INTO security_audit_log (id, seq_no, event_type, severity, actor_staff_id, actor_name, actor_role, entity_type, summary, payload_json, occurred_at, prev_hash, entry_hash) '
      "VALUES (1, 1, 'staff_login', 'info', 1, 'Owner', 'owner', 'staff', 'Signed in', '{}', '2026-01-28T08:00:00Z', '$zero64', '$hex64');",
    );
  }
  if (upToVersion >= 15) {
    await db.customInsert(
      'INSERT INTO bills (id, bill_no, created_at, customer_id, staff_id, subtotal_paise, discount_paise, misc_charges_paise, round_off_paise, total_paise, status) '
      "VALUES (3, 'BB-1003', '2026-01-29T12:00:00Z', 1, 1, 3500, 0, 0, 0, 3500, 'final');",
    );
    await db.customInsert(
      'INSERT INTO bill_items (id, bill_id, product_id, label_id, name_snapshot, qty, unit_price_paise, line_total_paise) '
      "VALUES (4, 3, 3, NULL, 'Bath Soap', 1, 3500, 3500);",
    );
    await db.customInsert(
      'INSERT INTO payments (id, bill_id, customer_id, method, amount_paise, paid_at) '
      "VALUES (4, 3, 1, 'cash', 3500, '2026-01-29T12:00:00Z');",
    );
  }
  if (upToVersion >= 16) {
    await db.customInsert(
      'INSERT INTO shop_expenses (id, expense_no, business_date, category, payment_mode, amount_paise, status, paid_to, staff_id, created_at) '
      "VALUES (1, 'EX-1001', '2026-01-30', 'petty_cash', 'cash_drawer', 1200, 'posted', 'Tea vendor', 1, '2026-01-30T16:00:00Z');",
    );
  }
  if (upToVersion >= 17) {
    await db.customInsert(
      'INSERT INTO vendor_ledger_entries (id, voucher_no, supplier_id, entry_type, signed_amount_paise, entry_date, invoice_ref, staff_id, created_at) '
      "VALUES (1, 'VC-1001', 1, 'purchase_credit', 52000, '2026-01-15', 'MW-01', 1, '2026-01-15T11:00:00Z');",
    );
    await db.customInsert(
      'INSERT INTO vendor_ledger_entries (id, voucher_no, supplier_id, entry_type, signed_amount_paise, payment_method, entry_date, staff_id, created_at) '
      "VALUES (2, 'VP-1002', 1, 'payment', -12000, 'upi', '2026-01-31', 1, '2026-01-31T17:00:00Z');",
    );
  }
}

Future<void> _createPopulatedDbAtVersion({
  required File dbFile,
  required int startVersion,
}) async {
  // 1) Always start from authentic V1 table layout + V1 data.
  final v1 = _AuthenticV1Database(NativeDatabase(dbFile));
  try {
    await _seedAuthenticV1Data(v1);
  } finally {
    await v1.close();
  }

  // 2) Step incrementally to `startVersion` (if > 1) and add version-specific records.
  if (startVersion > 1) {
    final vMid = _MatrixTargetDatabase(
      NativeDatabase(dbFile),
      targetVersion: startVersion,
    );
    try {
      await _seedIncrementalFeatureData(vMid, upToVersion: startVersion);
    } finally {
      await vMid.close();
    }
  }
}

const List<String> _expectedV18Tables = <String>[
  'shop',
  'products',
  'product_aliases',
  'labels',
  'customers',
  'bills',
  'bill_items',
  'payments',
  'khata_entries',
  'stock_movements',
  'day_closings',
  'suppliers',
  'purchase_entries',
  'event_log',
  'active_cart_header',
  'active_cart_lines',
  'parked_carts',
  'price_lists',
  'price_tier_rules',
  'customer_price_lists',
  'promo_schemes',
  'promo_scheme_components',
  'sales_returns',
  'sales_return_items',
  'stock_writeoffs',
  'price_history',
  'staff_profiles',
  'cash_shifts',
  'security_audit_log',
  'shop_expenses',
  'vendor_ledger_entries',
  'fiscal_year_closings',
  'fiscal_year_opening_balances',
];

const List<String> _expectedV18Indexes = <String>[
  'idx_products_active_name',
  'idx_bills_date',
  'idx_khata_customer',
  'idx_purchase_entries_product',
  'idx_purchase_entries_supplier',
  'idx_purchase_entries_expiry',
  'idx_event_log_hlc',
  'idx_event_log_entity',
  'idx_active_cart_lines_order',
  'idx_parked_carts_created',
  'idx_price_lists_active',
  'idx_price_tier_rules_lookup',
  'idx_customer_price_lists_list',
  'idx_promo_schemes_active',
  'idx_promo_components_scheme',
  'idx_sales_returns_bill',
  'idx_sales_return_items_bill_item',
  'idx_stock_writeoffs_product',
  'idx_stock_writeoffs_reason',
  'idx_price_history_product_time',
  'idx_staff_profiles_role_active',
  'idx_cash_shifts_status_opened',
  'idx_cash_shifts_staff',
  'idx_audit_log_type_time',
  'idx_audit_log_actor_time',
  'idx_bills_staff_date',
  'idx_shop_expenses_date_status',
  'idx_shop_expenses_closing',
  'idx_vendor_ledger_supplier_date',
  'idx_vendor_ledger_type_date',
  'idx_fy_closings_dates',
  'idx_fy_openings_closing',
  'idx_fy_openings_date_entity',
];

const List<String> _expectedV19Tables = <String>[
  ..._expectedV18Tables,
  'product_batches',
  'batch_allocations',
];

const List<String> _expectedV19Indexes = <String>[
  ..._expectedV18Indexes,
  'idx_product_batches_fefo',
  'idx_product_batches_batch_no',
  'idx_product_batches_purchase',
  'idx_batch_allocations_batch',
  'idx_batch_allocations_bill',
  'idx_batch_allocations_product',
];

const List<String> _expectedV20Tables = <String>[
  ..._expectedV19Tables,
  'loyalty_configs',
  'loyalty_entries',
  'store_credit_entries',
];

const List<String> _expectedV20Indexes = <String>[
  ..._expectedV19Indexes,
  'idx_loyalty_entries_customer_time',
  'idx_loyalty_entries_bill',
  'idx_loyalty_entries_expiry',
  'idx_store_credit_customer_time',
  'idx_store_credit_bill',
];

const List<String> _expectedV21Tables = <String>[
  ..._expectedV20Tables,
  'branches',
  'branch_node_bindings',
  'branch_stock_balances',
];

const List<String> _expectedV21Indexes = <String>[
  ..._expectedV20Indexes,
  'idx_branches_store_status',
  'idx_branch_nodes_branch',
  'idx_branch_stock_branch_product',
  'idx_bills_branch_date',
  'idx_payments_branch',
  'idx_khata_branch',
  'idx_stock_movements_branch',
  'idx_cash_shifts_branch',
  'idx_event_log_branch',
];

void main() {
  late Directory tempDir;

  setUp(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    tempDir = await Directory.systemTemp.createTemp('billbench_matrix_148_');
  });

  tearDown(() async {
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  group(
    'Phase 148 Group 1: Complete Direct Schema Upgrade Matrix (v1..v20 -> v21)',
    () {
      test(
        'upgrades every historical schema version 1 through 20 directly to v21 preserving 100% row counts and paise sums',
        () async {
          expect(AppDatabaseMigrations.currentSchemaVersion, 21);

          for (var fromVersion = 1;
              fromVersion < AppDatabaseMigrations.currentSchemaVersion;
              fromVersion++) {
            final dbFile = File(p.join(tempDir.path, 'direct_v${fromVersion}_to_18.sqlite'));
            await _createPopulatedDbAtVersion(
              dbFile: dbFile,
              startVersion: fromVersion,
            );

            // Capture exact pre-upgrade snapshot at `fromVersion`.
            final preInspectDb = _MatrixTargetDatabase(
              NativeDatabase(dbFile),
              targetVersion: fromVersion,
            );
            late _ConservationVector preVector;
            try {
              expect(await _readUserVersion(preInspectDb), fromVersion);
              preVector = await _captureConservationVector(preInspectDb);
            } finally {
              await preInspectDb.close();
            }

            // Upgrade directly to production V18 schema (`AppDatabase`).
            final upgradedDb = AppDatabase(NativeDatabase(dbFile));
            try {
              expect(
                await _readUserVersion(upgradedDb),
                AppDatabaseMigrations.currentSchemaVersion,
              );

              final postVector = await _captureConservationVector(upgradedDb);
              _assertVectorsEqual(
                preVector,
                postVector,
                contextLabel: 'Direct v$fromVersion -> v18',
              );

              // Verify all V21 tables & indexes exist.
              final tables = await _readTables(upgradedDb);
              expect(
                tables,
                containsAll(_expectedV21Tables),
                reason: 'Missing tables after v$fromVersion -> v21',
              );
              final indexes = await _readIndexes(upgradedDb);
              expect(
                indexes,
                containsAll(_expectedV21Indexes),
                reason: 'Missing indexes after v$fromVersion -> v21',
              );

              // Idempotency: re-running every migration step 2..21 preserves zero drift.
              for (var s = 2; s <= 21; s++) {
                await AppDatabaseMigrations.steps[s]!(
                  upgradedDb.createMigrator(),
                  upgradedDb,
                );
              }
              _assertVectorsEqual(
                preVector,
                await _captureConservationVector(upgradedDb),
                contextLabel: 'Idempotent re-run v$fromVersion -> v19',
              );

              // Structural integrity & FK check must pass cleanly.
              final health = await DbHealthService(upgradedDb)
                  .checkHealth(fullIntegrityCheck: true);
              expect(
                health.isHealthy,
                isTrue,
                reason:
                    'integrity_check failed on v$fromVersion -> v18: ${health.messages}',
              );
              expect(
                await upgradedDb.customSelect('PRAGMA foreign_key_check;').get(),
                isEmpty,
              );
            } finally {
              await upgradedDb.close();
            }
          }
        },
      );
    },
  );

  group(
    'Phase 148 Group 2: Multi-Hop Generational Upgrade Paths (V1 -> V2 -> V3) with Live Writes',
    () {
      test(
        'runs v1 -> v3 -> v8 -> v12 -> v15 -> v18 writing live transactions at every hop with 0-paise post-upgrade trial balance',
        () async {
          final dbFile = File(p.join(tempDir.path, 'multihop_v1_v2_v3.sqlite'));
          final clock = FixedClock(DateTime(2026, 2, 10, 10, 0));

          // Hop 1: Start as V1 database.
          final v1 = _AuthenticV1Database(NativeDatabase(dbFile));
          try {
            await _seedAuthenticV1Data(v1);
          } finally {
            await v1.close();
          }

          // Hop 2: V1 -> V3 (adds suppliers/purchases + pinned customers).
          final v3 = _MatrixTargetDatabase(
            NativeDatabase(dbFile),
            targetVersion: 3,
          );
          try {
            expect(await _readUserVersion(v3), 3);
            await v3.customUpdate(
              'UPDATE products SET cost_paise = 3800 WHERE id = 1;',
            );
            await v3.customUpdate(
              'UPDATE products SET cost_paise = 7200 WHERE id = 2;',
            );
            await v3.customUpdate(
              'UPDATE products SET cost_paise = 2600 WHERE id = 3;',
            );
            final supp = await PurchaseRepository(db: v3, clock: clock)
                .upsertSupplier(
              const SupplierUpsertInput(
                name: 'Hop Wholesale',
                phone: '9800055555',
              ),
            );
            expect(supp.id, greaterThan(0));
            await v3.customUpdate('UPDATE customers SET is_pinned = 1 WHERE id = 1;');
          } finally {
            await v3.close();
          }

          // Hop 3: V3 -> V8 (adds event log, carts, tiers, schemes, sales returns).
          final v8 = _MatrixTargetDatabase(
            NativeDatabase(dbFile),
            targetVersion: 8,
          );
          try {
            expect(await _readUserVersion(v8), 8);
            // Record a live V8 sales return (1 Bath Soap, ₹35.00 cash refund).
            await v8.customInsert(
              'INSERT INTO sales_returns (id, credit_note_no, original_bill_id, customer_id, total_refund_paise, refund_method, cash_refund_paise, upi_refund_paise, khata_credit_paise, created_at, reason) '
              "VALUES (1, 'CN-1001', 1, 1, 3500, 'cash', 3500, 0, 0, '2026-02-10T10:00:00Z', 'Damaged wrapper');",
            );
            await v8.customInsert(
              'INSERT INTO sales_return_items (id, sales_return_id, bill_item_id, product_id, name_snapshot, qty_returned, unit_price_paise, refund_paise) '
              "VALUES (1, 1, 2, 3, 'Bath Soap', 1, 3500, 3500);",
            );
            await v8.customUpdate(
              'UPDATE products SET stock_qty = stock_qty + 1 WHERE id = 3;',
            );
          } finally {
            await v8.close();
          }

          // Hop 4: V8 -> V12 (adds misc charges/round-off, writeoffs, price history, staff).
          final v12 = _MatrixTargetDatabase(
            NativeDatabase(dbFile),
            targetVersion: 12,
          );
          try {
            expect(await _readUserVersion(v12), 12);
            await v12.customInsert(
              'INSERT INTO staff_profiles (id, name, role, pin_hash, max_discount_bps, active, created_at, updated_at) '
              "VALUES (1, 'Owner', 'owner', 'salt:hash', 10000, 1, '2026-02-01T08:00:00Z', '2026-02-01T08:00:00Z');",
            );
          } finally {
            await v12.close();
          }

          // Hop 5: V12 -> V15 (adds shifts, audit chain, staff bills).
          final v15 = _MatrixTargetDatabase(
            NativeDatabase(dbFile),
            targetVersion: 15,
          );
          try {
            expect(await _readUserVersion(v15), 15);
            await v15.customInsert(
              'INSERT INTO bills (id, bill_no, created_at, customer_id, staff_id, subtotal_paise, discount_paise, misc_charges_paise, round_off_paise, total_paise, status) '
              "VALUES (2, 'BB-2', '2026-02-10T10:00:00Z', NULL, 1, 9000, 0, 0, 0, 9000, 'final');",
            );
            await v15.customInsert(
              'INSERT INTO bill_items (bill_id, product_id, name_snapshot, qty, unit_price_paise, line_total_paise) '
              "VALUES (2, 2, 'Basmati Rice', 1000, 9000, 9000);",
            );
            await v15.customInsert(
              'INSERT INTO payments (bill_id, customer_id, method, amount_paise, paid_at) '
              "VALUES (2, NULL, 'cash', 5000, '2026-02-10T10:00:00Z');",
            );
            await v15.customInsert(
              'INSERT INTO payments (bill_id, customer_id, method, amount_paise, paid_at) '
              "VALUES (2, NULL, 'upi', 4000, '2026-02-10T10:00:00Z');",
            );
            await v15.customInsert(
              'INSERT INTO stock_movements (product_id, qty_change, reason, bill_id, created_at) '
              "VALUES (2, -1000, 'sale', 2, '2026-02-10T10:00:00Z');",
            );
            await v15.customUpdate(
              'UPDATE products SET stock_qty = stock_qty - 1000 WHERE id = 2;',
            );
          } finally {
            await v15.close();
          }

          // Capture snapshot right before final V15 -> V18 jump.
          final v15Inspect = _MatrixTargetDatabase(
            NativeDatabase(dbFile),
            targetVersion: 15,
          );
          final preFinalVector = await _captureConservationVector(v15Inspect);
          await v15Inspect.close();

          // Final Hop: V15 -> V20 production AppDatabase.
          final v18 = AppDatabase(NativeDatabase(dbFile));
          try {
            expect(
              await _readUserVersion(v18),
              AppDatabaseMigrations.currentSchemaVersion,
            );
            final postFinalVector = await _captureConservationVector(v18);
            _assertVectorsEqual(
              preFinalVector,
              postFinalVector,
              contextLabel: 'Multi-hop v15 -> v18',
            );

            // Exercise ReturnsRepository, ExpenseRepository, VendorLedgerRepository,
            // KhataRepository, CustomerRepository, ReportsRepository,
            // AuditChainService, and FyRolloverService on the migrated V18 DB!
            final shopRepoV18 = ShopRepository(
              db: v18,
              pinHasher: PinHasher(iterations: 100),
            );
            final billRepoV18 = BillRepository(
              db: v18,
              clock: clock,
              shopRepository: shopRepoV18,
            );
            final retRepoV18 = ReturnsRepository(
              db: v18,
              clock: clock,
              shopRepository: shopRepoV18,
              billRepository: billRepoV18,
            );
            final bill2Items = await (v18.select(v18.billItems)
                  ..where(($BillItemsTable t) => t.billId.equals(2)))
                .get();
            final cnV18 = await retRepoV18.processReturn(
              SalesReturnDraft(
                originalBillId: 2,
                items: <ReturnLineRequest>[
                  ReturnLineRequest(
                    billItemId: bill2Items.single.id,
                    qtyReturned: 500,
                  ),
                ],
                cashRefundPaise: 4500,
                upiRefundPaise: 0,
                khataCreditPaise: 0,
                reason: 'Partial pack return post-V18 upgrade',
              ),
              pin: '1234',
            );
            expect(cnV18.creditNote.totalRefundPaise, 4500);

            final expenseRepo = ExpenseRepository(db: v18, clock: clock);
            await expenseRepo.recordExpense(
              const RecordExpenseInput(
                businessDate: '2026-02-12',
                category: ExpenseCategory.transport,
                paymentMode: ExpensePaymentMode.cashDrawer,
                amountPaise: 2000,
                paidTo: 'Tempo Auto',
              ),
            );

            final vendorRepo = VendorLedgerRepository(db: v18, clock: clock);
            await vendorRepo.recordCreditPurchase(
              const RecordCreditPurchaseInput(
                supplierId: 1,
                amountPaise: 45000,
                entryDate: '2026-02-13',
                invoiceRef: 'HW-09',
              ),
            );
            await vendorRepo.recordSupplierPayment(
              const RecordSupplierPaymentInput(
                supplierId: 1,
                amountPaise: 15000,
                paymentMethod: VendorPaymentMethod.upi,
                entryDate: '2026-02-14',
              ),
            );

            // Also verify Khata repayment, CustomerRepository, ReportsRepository,
            // AuditChainService, and FyRolloverService work smoothly end-to-end.
            await KhataRepository(db: v18, clock: clock).recordRepayment(
              customerId: 1,
              amountPaise: 1500,
              method: 'cash',
            );
            final customers =
                await CustomerRepository(db: v18).listCustomersWithBalance();
            expect(customers, hasLength(2));
            expect(
              customers.singleWhere((c) => c.id == 1).balancePaise,
              2000, // +5000 - 1500(v1) - 1500(v18)
            );

            final reportsRepo = ReportsRepository(db: v18, clock: clock);
            final fy2025 = FiscalYearPeriod.indianFy(2025);
            final book = await reportsRepo.fetchCashBankBook(
              ReportDateRange(
                startDate: fy2025.startDate,
                endDateInclusive: fy2025.endDateInclusive,
              ),
            );
            final pnl = await reportsRepo.fetchPnlSummary(
              PnlReportQuery(
                range: PnlDateRange(
                  startDate: fy2025.startDate,
                  endDateInclusive: fy2025.endDateInclusive,
                ),
                granularity: PnlPeriodGranularity.monthly,
              ),
            );
            expect(pnl.statement.netRevenuePaise, greaterThan(0));

            clock.current = DateTime(2026, 4, 1, 9, 0);
            final fyClose = await FyRolloverService(db: v18, clock: clock)
                .closeFiscalYear(
              fy2025,
              actor: StaffActor.roleDefaults(
                id: 1,
                name: 'Owner',
                role: StaffRole.owner,
              ),
            );
            expect(
              await FyRolloverService(db: v18, clock: clock)
                  .verifyArchivedSnapshotHash(fyClose.closing.id),
              isTrue,
            );

            final parity = AccountingInvariantVerifier.verifySubsidiaryParity(
              book: book,
              rawKhataSumPaise: 2000,
              rawVendorPayablesSumPaise: 30000,
              fyRolloverCashPaise: fyClose.closing.closingCashPaise,
              fyRolloverBankUpiPaise: fyClose.closing.closingBankUpiPaise,
              fyRolloverKhataPaise: fyClose.closing.closingKhataPaise,
              fyRolloverPayablesPaise: fyClose.closing.closingPayablesPaise,
            );
            expect(parity, isEmpty, reason: 'Parity mismatch: $parity');

            final chain = await AuditChainService(db: v18).verifyChain();
            expect(chain.isValid, isTrue);

            final health =
                await DbHealthService(v18).checkHealth(fullIntegrityCheck: true);
            expect(health.isHealthy, isTrue);
          } finally {
            await v18.close();
          }
        },
      );
    },
  );

  group(
    'Phase 148 Group 3: Rollback on Failed Upgrade, Downgrade Rejection & Legacy Read Parity',
    () {
      test(
        'rolls back schema version & preserves V1..V11 sums when step 12 crashes mid-migration, and rejects downgrades',
        () async {
          final dbFile = File(p.join(tempDir.path, 'rollback_v1_to_18.sqlite'));
          await _createPopulatedDbAtVersion(
            dbFile: dbFile,
            startVersion: 11,
          );

          final beforeDb = _MatrixTargetDatabase(
            NativeDatabase(dbFile),
            targetVersion: 11,
          );
          final preVector = await _captureConservationVector(beforeDb);
          await beforeDb.close();

          // Inject mid-upgrade failure on step 12 (`v11 -> v18`).
          final failingSteps = Map<int, MigrationStep>.of(
            AppDatabaseMigrations.steps,
          );
          failingSteps[12] = (Migrator _, GeneratedDatabase _) async {
            throw const StorageFailure('Simulated disk error at step 12');
          };

          final failedUpgradeDb = _MatrixTargetDatabase(
            NativeDatabase(dbFile),
            targetVersion: 19,
            stepsOverride: failingSteps,
          );
          try {
            await expectLater(
              failedUpgradeDb.select(failedUpgradeDb.shops).get(),
              throwsA(isA<StorageFailure>()),
            );
          } finally {
            await failedUpgradeDb.close();
          }

          // Reopen at V11 -> user_version and all V11 rows & paise sums MUST be untouched.
          final inspectUnchanged = _MatrixTargetDatabase(
            NativeDatabase(dbFile),
            targetVersion: 11,
          );
          try {
            expect(await _readUserVersion(inspectUnchanged), 11);
            _assertVectorsEqual(
              preVector,
              await _captureConservationVector(inspectUnchanged),
              contextLabel: 'Mid-migration crash preservation',
            );
          } finally {
            await inspectUnchanged.close();
          }

          // Retry upgrade to V21 cleanly -> succeeds with 100% conservation.
          final retryDb = AppDatabase(NativeDatabase(dbFile));
          try {
            expect(await _readUserVersion(retryDb), 21);
            _assertVectorsEqual(
              preVector,
              await _captureConservationVector(retryDb),
              contextLabel: 'Retry v11 -> v18 after crash',
            );
            expect(
              (await DbHealthService(retryDb).checkHealth(fullIntegrityCheck: true))
                  .isHealthy,
              isTrue,
            );
          } finally {
            await retryDb.close();
          }

          // Downgrade v18 -> v10 must throw StorageFailure cleanly.
          final downgradedDb = _MatrixTargetDatabase(
            NativeDatabase(dbFile),
            targetVersion: 10,
          );
          try {
            await expectLater(
              downgradedDb.select(downgradedDb.shops).get(),
              throwsA(isA<StorageFailure>()),
            );
          } finally {
            await downgradedDb.close();
          }
        },
      );
    },
  );
}
