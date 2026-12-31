// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/data/database/tables/core_tables.dart';
import 'package:drift/drift.dart';

/// Finalized or cancelled customer bills.
@DataClassName('BillRow')
@TableIndex(name: 'idx_bills_date', columns: {#createdAt})
@TableIndex(name: 'idx_bills_staff_date', columns: {#staffId, #createdAt})
class Bills extends Table {
  @override
  String get tableName => 'bills';

  IntColumn get id => integer().autoIncrement()();
  TextColumn get billNo => text().named('bill_no').unique()();
  TextColumn get createdAt => text().named('created_at')();
  IntColumn get branchId =>
      integer().named('branch_id').withDefault(const Constant(1))();
  IntColumn get customerId =>
      integer().named('customer_id').nullable().references(Customers, #id)();
  IntColumn get staffId => integer().named('staff_id').nullable()();
  IntColumn get subtotalPaise => integer().named('subtotal_paise')();
  IntColumn get discountPaise =>
      integer().named('discount_paise').withDefault(const Constant(0))();
  IntColumn get miscChargesPaise => integer()
      .named('misc_charges_paise')
      .withDefault(const Constant(0))();
  TextColumn get miscChargeLabel =>
      text().named('misc_charge_label').nullable()();
  IntColumn get roundOffPaise => integer()
      .named('round_off_paise')
      .withDefault(const Constant(0))();
  IntColumn get totalPaise => integer().named('total_paise')();
  TextColumn get status => text().withDefault(const Constant('final'))();

  @override
  List<String> get customConstraints => const <String>[
        "CHECK (status IN ('final','cancelled'))",
        'CHECK (misc_charges_paise >= 0)',
        'CHECK (round_off_paise >= -99 AND round_off_paise <= 99)',
      ];
}

/// Immutable line-item snapshots captured at bill creation time.
@DataClassName('BillItemRow')
class BillItems extends Table {
  @override
  String get tableName => 'bill_items';

  IntColumn get id => integer().autoIncrement()();
  IntColumn get billId => integer().named('bill_id').references(Bills, #id)();
  IntColumn get productId =>
      integer().named('product_id').references(Products, #id)();
  IntColumn get labelId =>
      integer().named('label_id').nullable().references(Labels, #id)();
  TextColumn get nameSnapshot => text().named('name_snapshot')();
  IntColumn get qty => integer()();
  IntColumn get unitPricePaise => integer().named('unit_price_paise')();
  IntColumn get lineTotalPaise => integer().named('line_total_paise')();
}

/// Cash and UPI payment records for bills or khata repayments.
@DataClassName('PaymentRow')
class Payments extends Table {
  @override
  String get tableName => 'payments';

  IntColumn get id => integer().autoIncrement()();
  IntColumn get branchId =>
      integer().named('branch_id').withDefault(const Constant(1))();
  IntColumn get billId =>
      integer().named('bill_id').nullable().references(Bills, #id)();
  IntColumn get customerId =>
      integer().named('customer_id').nullable().references(Customers, #id)();
  TextColumn get method => text()();
  IntColumn get amountPaise => integer().named('amount_paise')();
  TextColumn get paidAt => text().named('paid_at')();

  @override
  List<String> get customConstraints => const <String>[
        "CHECK (method IN ('cash','upi'))",
        'CHECK (amount_paise > 0)',
      ];
}

/// Append-only customer credit ledger entries (positive = credit, negative = repayment/cancel).
@DataClassName('KhataEntryRow')
@TableIndex(name: 'idx_khata_customer', columns: {#customerId})
class KhataEntries extends Table {
  @override
  String get tableName => 'khata_entries';

  IntColumn get id => integer().autoIncrement()();
  IntColumn get branchId =>
      integer().named('branch_id').withDefault(const Constant(1))();
  IntColumn get customerId =>
      integer().named('customer_id').references(Customers, #id)();
  IntColumn get billId =>
      integer().named('bill_id').nullable().references(Bills, #id)();
  IntColumn get paymentId =>
      integer().named('payment_id').nullable().references(Payments, #id)();
  IntColumn get amountPaise => integer().named('amount_paise')();
  TextColumn get createdAt => text().named('created_at')();
  TextColumn get note => text().nullable()();
}

/// Append-only inventory movement audit trail.
@DataClassName('StockMovementRow')
class StockMovements extends Table {
  @override
  String get tableName => 'stock_movements';

  IntColumn get id => integer().autoIncrement()();
  IntColumn get branchId =>
      integer().named('branch_id').withDefault(const Constant(1))();
  IntColumn get productId =>
      integer().named('product_id').references(Products, #id)();
  IntColumn get qtyChange => integer().named('qty_change')();
  TextColumn get reason => text()();
  IntColumn get billId =>
      integer().named('bill_id').nullable().references(Bills, #id)();
  TextColumn get createdAt => text().named('created_at')();

  @override
  List<String> get customConstraints => const <String>[
        "CHECK (reason IN ('opening','purchase','sale','cancel','adjustment'))",
      ];
}

/// End-of-day cash drawer reconciliation snapshots (`U3`).
@DataClassName('DayClosingRow')
class DayClosings extends Table {
  @override
  String get tableName => 'day_closings';

  IntColumn get id => integer().autoIncrement()();
  IntColumn get branchId =>
      integer().named('branch_id').withDefault(const Constant(1))();
  TextColumn get businessDate => text().named('business_date').unique()();
  IntColumn get openingCashPaise => integer().named('opening_cash_paise')();
  IntColumn get cashOutPaise =>
      integer().named('cash_out_paise').withDefault(const Constant(0))();
  IntColumn get expectedCashPaise => integer().named('expected_cash_paise')();
  IntColumn get countedCashPaise => integer().named('counted_cash_paise')();
  TextColumn get note => text().nullable()();
}
