// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/data/database/tables/core_tables.dart';
import 'package:billbench/data/database/tables/ledger_tables.dart';
import 'package:billbench/data/database/tables/returns_tables.dart';
import 'package:drift/drift.dart';

/// Append-only ledger movement type for [LoyaltyEntries] (`schema v20`, `Phase 165`).
enum LoyaltyEntryType {
  earn('earn', 'Earned on Bill'),
  redeem('redeem', 'Redeemed at Checkout'),
  cancelClawback('cancel_clawback', 'Cancelled Bill Clawback'),
  cancelRestore('cancel_restore', 'Cancelled Bill Restore'),
  returnClawback('return_clawback', 'Sales Return Clawback'),
  expire('expire', 'Points Expired'),
  adjust('adjust', 'Manual Adjustment');

  const LoyaltyEntryType(this.dbValue, this.displayLabel);

  final String dbValue;
  final String displayLabel;

  static LoyaltyEntryType fromDbValue(String raw) {
    final normalized = raw.trim().toLowerCase();
    for (final value in values) {
      if (value.dbValue == normalized) return value;
    }
    return LoyaltyEntryType.adjust;
  }
}

/// Append-only ledger movement type for [StoreCreditEntries] (`schema v20`, `Phase 165`).
enum StoreCreditEntryType {
  issueAdvance('issue_advance', 'Advance Wallet Top-Up'),
  issueReturn('issue_return', 'Sales Return Credit'),
  issuePointsConvert('issue_points_convert', 'Converted from Points'),
  redeem('redeem', 'Redeemed at Checkout'),
  cancelRestore('cancel_restore', 'Cancelled Bill Restore'),
  adjust('adjust', 'Manual Adjustment');

  const StoreCreditEntryType(this.dbValue, this.displayLabel);

  final String dbValue;
  final String displayLabel;

  static StoreCreditEntryType fromDbValue(String raw) {
    final normalized = raw.trim().toLowerCase();
    for (final value in values) {
      if (value.dbValue == normalized) return value;
    }
    return StoreCreditEntryType.adjust;
  }
}

/// Singleton (`id = 1`) integer-points loyalty configuration (`schema v20`, `Phase 165`).
@DataClassName('LoyaltyConfigRow')
class LoyaltyConfigs extends Table {
  @override
  String get tableName => 'loyalty_configs';

  IntColumn get id => integer()();
  BoolColumn get enabled =>
      boolean().withDefault(const Constant<bool>(false))();

  /// Minimum eligible spend step in paise required to earn [earnPointsPerStep]
  /// (default `10000` == ₹100.00).
  IntColumn get earnSpendStepPaise => integer()
      .named('earn_spend_step_paise')
      .withDefault(const Constant<int>(10000))();

  /// Integer loyalty points awarded per completed [earnSpendStepPaise] step.
  IntColumn get earnPointsPerStep => integer()
      .named('earn_points_per_step')
      .withDefault(const Constant<int>(1))();

  /// Minimum eligible bill spend in paise before points accrue (default `10000` == ₹100).
  IntColumn get minBillPaiseForEarn => integer()
      .named('min_bill_paise_for_earn')
      .withDefault(const Constant<int>(10000))();

  /// Exact integer-paise monetary value of `1` loyalty point (`1 pt = N paise`).
  IntColumn get pointValuePaise => integer()
      .named('point_value_paise')
      .withDefault(const Constant<int>(100))();

  /// Maximum bill proportion redeemable via loyalty points in basis points (`5000` == 50%).
  IntColumn get maxRedeemBps => integer()
      .named('max_redeem_bps')
      .withDefault(const Constant<int>(5000))();

  /// Minimum whole points per redemption transaction.
  IntColumn get minRedeemPoints => integer()
      .named('min_redeem_points')
      .withDefault(const Constant<int>(1))();

  /// Optional FIFO point expiry window in days (`null` = points never expire).
  IntColumn get expiryDays => integer().named('expiry_days').nullable()();

  /// Whether Khata credit tender counts toward eligible spend for earning points.
  BoolColumn get allowEarnOnKhata => boolean()
      .named('allow_earn_on_khata')
      .withDefault(const Constant<bool>(false))();

  TextColumn get updatedAt => text().named('updated_at')();

  @override
  Set<Column<Object>> get primaryKey => {id};

  @override
  List<String> get customConstraints => const <String>[
        'CHECK (id = 1)',
        'CHECK (earn_spend_step_paise > 0)',
        'CHECK (earn_points_per_step >= 0)',
        'CHECK (min_bill_paise_for_earn >= 0)',
        'CHECK (point_value_paise > 0)',
        'CHECK (max_redeem_bps >= 0 AND max_redeem_bps <= 10000)',
        'CHECK (min_redeem_points >= 1)',
        'CHECK (expiry_days IS NULL OR expiry_days > 0)',
      ];
}

/// Append-only integer loyalty-points ledger (`SUM(signed_points) == balance`)
/// (`schema v20`, `Phase 165`).
@DataClassName('LoyaltyEntryRow')
@TableIndex(
  name: 'idx_loyalty_entries_customer_time',
  columns: {#customerId, #createdAt, #id},
)
@TableIndex(
  name: 'idx_loyalty_entries_bill',
  columns: {#billId},
)
@TableIndex(
  name: 'idx_loyalty_entries_expiry',
  columns: {#customerId, #expiresAt},
)
class LoyaltyEntries extends Table {
  @override
  String get tableName => 'loyalty_entries';

  IntColumn get id => integer().autoIncrement()();
  IntColumn get customerId =>
      integer().named('customer_id').references(Customers, #id)();
  TextColumn get entryType => text().named('entry_type')();
  IntColumn get signedPoints => integer().named('signed_points')();
  IntColumn get pointValuePaiseSnapshot =>
      integer().named('point_value_paise_snapshot')();
  IntColumn get paiseEquivalent => integer().named('paise_equivalent')();
  IntColumn get billId =>
      integer().named('bill_id').nullable().references(Bills, #id)();
  IntColumn get salesReturnId => integer()
      .named('sales_return_id')
      .nullable()
      .references(SalesReturns, #id)();
  TextColumn get expiresAt => text().named('expires_at').nullable()();
  IntColumn get sourceEarnEntryId =>
      integer().named('source_earn_entry_id').nullable()();
  TextColumn get note => text().nullable()();
  TextColumn get createdAt => text().named('created_at')();

  @override
  List<String> get customConstraints => const <String>[
        "CHECK (entry_type IN ('earn','redeem','cancel_clawback','cancel_restore','return_clawback','expire','adjust'))",
        'CHECK (signed_points != 0)',
        'CHECK (point_value_paise_snapshot > 0)',
        'CHECK (paise_equivalent = signed_points * point_value_paise_snapshot)',
      ];
}

/// Append-only integer-paise store-credit wallet ledger (`SUM(signed_paise) == balance`)
/// (`schema v20`, `Phase 165`).
@DataClassName('StoreCreditEntryRow')
@TableIndex(
  name: 'idx_store_credit_customer_time',
  columns: {#customerId, #createdAt, #id},
)
@TableIndex(
  name: 'idx_store_credit_bill',
  columns: {#billId},
)
class StoreCreditEntries extends Table {
  @override
  String get tableName => 'store_credit_entries';

  IntColumn get id => integer().autoIncrement()();
  IntColumn get customerId =>
      integer().named('customer_id').references(Customers, #id)();
  TextColumn get entryType => text().named('entry_type')();
  IntColumn get signedPaise => integer().named('signed_paise')();
  IntColumn get billId =>
      integer().named('bill_id').nullable().references(Bills, #id)();
  IntColumn get salesReturnId => integer()
      .named('sales_return_id')
      .nullable()
      .references(SalesReturns, #id)();
  IntColumn get paymentId =>
      integer().named('payment_id').nullable().references(Payments, #id)();
  TextColumn get note => text().nullable()();
  TextColumn get createdAt => text().named('created_at')();

  @override
  List<String> get customConstraints => const <String>[
        "CHECK (entry_type IN ('issue_advance','issue_return','issue_points_convert','redeem','cancel_restore','adjust'))",
        'CHECK (signed_paise != 0)',
      ];
}
