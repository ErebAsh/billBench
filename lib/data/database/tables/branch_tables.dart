// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/data/database/tables/core_tables.dart';
import 'package:drift/drift.dart';

/// Lifecycle status of a two-phase inter-branch stock transfer voucher (`Phase 174`).
enum StockTransferStatus {
  dispatched('dispatched', 'In Transit'),
  partiallyReceived('partially_received', 'Partially Received'),
  received('received', 'Received'),
  cancelled('cancelled', 'Cancelled');

  const StockTransferStatus(this.dbValue, this.displayLabel);

  final String dbValue;
  final String displayLabel;

  bool get isClosed =>
      this == StockTransferStatus.received ||
      this == StockTransferStatus.cancelled;

  static StockTransferStatus fromDbValue(String raw) {
    final normalized = raw.trim().toLowerCase();
    for (final value in values) {
      if (value.dbValue == normalized) return value;
    }
    return StockTransferStatus.dispatched;
  }
}

/// Role of a shop branch inside a multi-store BillBench deployment (`schema v21`, `Phase 172`).
enum BranchRole {
  headOffice('head_office', 'Head Office / Hub'),
  outlet('outlet', 'Branch Outlet');

  const BranchRole(this.dbValue, this.displayLabel);

  final String dbValue;
  final String displayLabel;

  static BranchRole fromDbValue(String raw) {
    final normalized = raw.trim().toLowerCase();
    for (final value in values) {
      if (value.dbValue == normalized) return value;
    }
    return BranchRole.outlet;
  }
}

/// Lifecycle status of a registered shop branch (`Phase 172`).
enum BranchStatus {
  active('active', 'Active'),
  inactive('inactive', 'Inactive');

  const BranchStatus(this.dbValue, this.displayLabel);

  final String dbValue;
  final String displayLabel;

  static BranchStatus fromDbValue(String raw) {
    final normalized = raw.trim().toLowerCase();
    for (final value in values) {
      if (value.dbValue == normalized) return value;
    }
    return BranchStatus.active;
  }
}

/// Store-ID & branch registry partitioning stock/cash ledgers across shop
/// outlets while sharing global catalog IDs (`schema v21`, `Phase 172`).
@DataClassName('BranchRow')
@TableIndex(
  name: 'idx_branches_store_status',
  columns: {#storeUid, #status},
)
class Branches extends Table {
  @override
  String get tableName => 'branches';

  IntColumn get id => integer().autoIncrement()();
  TextColumn get storeUid => text().named('store_uid')();
  TextColumn get branchCode => text().named('branch_code').unique()();
  TextColumn get name => text()();
  TextColumn get role =>
      text().withDefault(const Constant<String>('outlet'))();
  TextColumn get phone => text().nullable()();
  TextColumn get address => text().nullable()();
  BoolColumn get isPrimary =>
      boolean().named('is_primary').withDefault(const Constant<bool>(false))();
  BoolColumn get allowLocalPriceOverride => boolean()
      .named('allow_local_price_override')
      .withDefault(const Constant<bool>(false))();
  TextColumn get status =>
      text().withDefault(const Constant<String>('active'))();
  TextColumn get createdAt => text().named('created_at')();
  TextColumn get updatedAt => text().named('updated_at')();

  @override
  List<String> get customConstraints => const <String>[
        "CHECK (role IN ('head_office','outlet'))",
        "CHECK (status IN ('active','inactive'))",
      ];
}

/// Branch-scoped HLC/CRDT counter node binding and replication cursor (`schema v21`, `Phase 172`).
@DataClassName('BranchNodeBindingRow')
@TableIndex(
  name: 'idx_branch_nodes_branch',
  columns: {#branchId, #isLocalDevice},
)
class BranchNodeBindings extends Table {
  @override
  String get tableName => 'branch_node_bindings';

  IntColumn get id => integer().autoIncrement()();
  IntColumn get branchId =>
      integer().named('branch_id').references(Branches, #id)();
  TextColumn get rawNodeId => text().named('raw_node_id')();
  TextColumn get namespacedNodeId =>
      text().named('namespaced_node_id').unique()();
  TextColumn get deviceLabel => text().named('device_label').nullable()();
  IntColumn get lastHlcPhysicalMs => integer()
      .named('last_hlc_physical_ms')
      .withDefault(const Constant<int>(0))();
  IntColumn get lastHlcLogical =>
      integer().named('last_hlc_logical').withDefault(const Constant<int>(0))();
  BoolColumn get isLocalDevice => boolean()
      .named('is_local_device')
      .withDefault(const Constant<bool>(false))();
  TextColumn get updatedAt => text().named('updated_at')();

  @override
  List<Set<Column<Object>>> get uniqueKeys => <Set<Column<Object>>>[
        <Column<Object>>{branchId, rawNodeId},
      ];

  @override
  List<String> get customConstraints => const <String>[
        'CHECK (last_hlc_physical_ms >= 0)',
        'CHECK (last_hlc_logical >= 0)',
      ];
}

/// Per-branch inventory balance partitioned over shared global [Products] IDs
/// (`schema v21`, `Phase 172`).
@DataClassName('BranchStockBalanceRow')
@TableIndex(
  name: 'idx_branch_stock_branch_product',
  columns: {#branchId, #productId},
)
class BranchStockBalances extends Table {
  @override
  String get tableName => 'branch_stock_balances';

  IntColumn get id => integer().autoIncrement()();
  IntColumn get branchId =>
      integer().named('branch_id').references(Branches, #id)();
  IntColumn get productId =>
      integer().named('product_id').references(Products, #id)();
  IntColumn get stockQty =>
      integer().named('stock_qty').withDefault(const Constant<int>(0))();
  IntColumn get lowStockQty =>
      integer().named('low_stock_qty').withDefault(const Constant<int>(0))();
  TextColumn get updatedAt => text().named('updated_at')();

  @override
  List<Set<Column<Object>>> get uniqueKeys => <Set<Column<Object>>>[
        <Column<Object>>{branchId, productId},
      ];
}

/// Header voucher for two-phase inter-branch stock transfers (`Phase 174`).
@DataClassName('StockTransferVoucherRow')
@TableIndex(
  name: 'idx_stock_transfers_branches_status',
  columns: {#sourceBranchId, #destBranchId, #status},
)
@TableIndex(
  name: 'idx_stock_transfers_dest_status',
  columns: {#destBranchId, #status, #dispatchedAt},
)
class StockTransferVouchers extends Table {
  @override
  String get tableName => 'stock_transfer_vouchers';

  IntColumn get id => integer().autoIncrement()();
  TextColumn get voucherNo => text().named('voucher_no').unique()();
  IntColumn get sourceBranchId =>
      integer().named('source_branch_id').references(Branches, #id)();
  IntColumn get destBranchId =>
      integer().named('dest_branch_id').references(Branches, #id)();
  TextColumn get status =>
      text().withDefault(const Constant<String>('dispatched'))();
  TextColumn get note => text().nullable()();
  IntColumn get dispatchedByStaffId =>
      integer().named('dispatched_by_staff_id').nullable()();
  IntColumn get receivedByStaffId =>
      integer().named('received_by_staff_id').nullable()();
  TextColumn get dispatchedAt => text().named('dispatched_at')();
  TextColumn get closedAt => text().named('closed_at').nullable()();
  TextColumn get updatedAt => text().named('updated_at')();

  @override
  List<String> get customConstraints => const <String>[
        'CHECK (source_branch_id != dest_branch_id)',
        "CHECK (status IN ('dispatched','partially_received','received','cancelled'))",
      ];
}

/// Item-level dispatch, receipt, and return quantities for an inter-branch
/// stock transfer voucher (`Phase 174`).
@DataClassName('StockTransferLineRow')
@TableIndex(
  name: 'idx_stock_transfer_lines_voucher',
  columns: {#voucherId, #productId},
)
class StockTransferLines extends Table {
  @override
  String get tableName => 'stock_transfer_lines';

  IntColumn get id => integer().autoIncrement()();
  IntColumn get voucherId => integer()
      .named('voucher_id')
      .references(StockTransferVouchers, #id)();
  IntColumn get productId =>
      integer().named('product_id').references(Products, #id)();
  TextColumn get nameSnapshot => text().named('name_snapshot')();
  TextColumn get unitSnapshot => text().named('unit_snapshot')();
  IntColumn get dispatchedQty => integer().named('dispatched_qty')();
  IntColumn get receivedQty =>
      integer().named('received_qty').withDefault(const Constant<int>(0))();
  IntColumn get returnedQty =>
      integer().named('returned_qty').withDefault(const Constant<int>(0))();
  IntColumn get unitCostPaiseSnapshot => integer()
      .named('unit_cost_paise_snapshot')
      .withDefault(const Constant<int>(0))();

  @override
  List<Set<Column<Object>>> get uniqueKeys => <Set<Column<Object>>>[
        <Column<Object>>{voucherId, productId},
      ];

  @override
  List<String> get customConstraints => const <String>[
        'CHECK (dispatched_qty > 0)',
        'CHECK (received_qty >= 0)',
        'CHECK (returned_qty >= 0)',
        'CHECK (received_qty + returned_qty <= dispatched_qty)',
        'CHECK (unit_cost_paise_snapshot >= 0)',
      ];
}
