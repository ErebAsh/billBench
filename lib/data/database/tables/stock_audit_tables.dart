// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/data/database/tables/core_tables.dart';
import 'package:billbench/data/database/tables/purchase_tables.dart';
import 'package:drift/drift.dart';

/// Lifecycle status of a physical cycle-count stock audit session (`Phase 162`).
enum StockAuditStatus {
  counting('counting', 'Counting'),
  reconciled('reconciled', 'Reconciled'),
  cancelled('cancelled', 'Cancelled');

  const StockAuditStatus(this.dbValue, this.displayLabel);

  final String dbValue;
  final String displayLabel;

  static StockAuditStatus fromDbValue(String raw) {
    final normalized = raw.trim().toLowerCase();
    for (final value in values) {
      if (value.dbValue == normalized) return value;
    }
    return StockAuditStatus.counting;
  }
}

/// Product inclusion filter used when seeding a cycle-count audit (`Phase 162`).
enum StockAuditScope {
  allActive('all_active', 'All Active SKUs'),
  lowStock('low_stock', 'Low Stock SKUs'),
  custom('custom', 'Selected SKUs');

  const StockAuditScope(this.dbValue, this.displayLabel);

  final String dbValue;
  final String displayLabel;

  static StockAuditScope fromDbValue(String raw) {
    final normalized = raw.trim().toLowerCase();
    for (final value in values) {
      if (value.dbValue == normalized) return value;
    }
    return StockAuditScope.allActive;
  }
}

/// Header record for a blind or open aisle/category cycle-count audit (`Phase 162`).
@DataClassName('StockAuditSessionRow')
@TableIndex(
  name: 'idx_stock_audit_sessions_status',
  columns: {#status, #createdAt},
)
class StockAuditSessions extends Table {
  @override
  String get tableName => 'stock_audit_sessions';

  IntColumn get id => integer().autoIncrement()();
  TextColumn get auditNo => text().named('audit_no').unique()();
  TextColumn get aisleLabel => text().named('aisle_label').nullable()();
  TextColumn get scopeType => text().named('scope_type')();
  BoolColumn get blindMode =>
      boolean().named('blind_mode').withDefault(const Constant<bool>(true))();
  TextColumn get status =>
      text().withDefault(const Constant<String>('counting'))();
  IntColumn get createdByStaffId =>
      integer().named('created_by_staff_id').nullable()();
  TextColumn get createdByName =>
      text().named('created_by_name').nullable()();
  IntColumn get approvedByStaffId =>
      integer().named('approved_by_staff_id').nullable()();
  TextColumn get approvedByName =>
      text().named('approved_by_name').nullable()();
  TextColumn get notes => text().nullable()();
  TextColumn get createdAt => text().named('created_at')();
  TextColumn get reconciledAt => text().named('reconciled_at').nullable()();

  @override
  List<String> get customConstraints => const <String>[
        "CHECK (scope_type IN ('all_active','low_stock','custom'))",
        "CHECK (status IN ('counting','reconciled','cancelled'))",
      ];
}

/// Item-level expected vs physical counted quantities & integer-paise variances (`Phase 162`).
@DataClassName('StockAuditLineRow')
@TableIndex(
  name: 'idx_stock_audit_lines_session',
  columns: {#sessionId, #productId},
)
class StockAuditLines extends Table {
  @override
  String get tableName => 'stock_audit_lines';

  IntColumn get id => integer().autoIncrement()();
  IntColumn get sessionId =>
      integer().named('session_id').references(StockAuditSessions, #id)();
  IntColumn get productId =>
      integer().named('product_id').references(Products, #id)();
  TextColumn get productNameSnapshot =>
      text().named('product_name_snapshot')();
  TextColumn get unitSnapshot => text().named('unit_snapshot')();
  IntColumn get unitCostPaiseSnapshot =>
      integer().named('unit_cost_paise_snapshot')();
  IntColumn get expectedQty => integer().named('expected_qty')();
  IntColumn get countedQty => integer().named('counted_qty').nullable()();

  /// Signed base-unit variance (`countedQty - expectedQty`).
  IntColumn get varianceQty =>
      integer().named('variance_qty').withDefault(const Constant<int>(0))();

  /// Signed integer-paise cost variance (`> 0` surplus gain, `< 0` shrinkage loss).
  IntColumn get signedVarianceValuePaise => integer()
      .named('signed_variance_value_paise')
      .withDefault(const Constant<int>(0))();
  IntColumn get writeoffId => integer()
      .named('writeoff_id')
      .nullable()
      .references(StockWriteoffs, #id)();
  TextColumn get countedAt => text().named('counted_at').nullable()();
  TextColumn get updatedAt => text().named('updated_at')();

  @override
  List<Set<Column<Object>>> get uniqueKeys => <Set<Column<Object>>>[
        <Column<Object>>{sessionId, productId},
      ];

  @override
  List<String> get customConstraints => const <String>[
        'CHECK (unit_cost_paise_snapshot >= 0)',
        'CHECK (counted_qty IS NULL OR counted_qty >= 0)',
      ];
}
