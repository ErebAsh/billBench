// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/data/database/tables/core_tables.dart';
import 'package:billbench/data/database/tables/ledger_tables.dart';
import 'package:drift/drift.dart';

/// Append-only ledger of returnable container security deposits & 1:1 exchanges (`Phase 169`).
@DataClassName('ContainerDepositEntryRow')
@TableIndex(
  name: 'idx_container_deposits_customer_time',
  columns: {#customerId, #createdAt},
)
@TableIndex(
  name: 'idx_container_deposits_bill',
  columns: {#billId},
)
class ContainerDepositEntries extends Table {
  @override
  String get tableName => 'container_deposit_entries';

  IntColumn get id => integer().autoIncrement()();
  IntColumn get customerId =>
      integer().named('customer_id').references(Customers, #id)();
  IntColumn get billId =>
      integer().named('bill_id').nullable().references(Bills, #id)();
  TextColumn get containerType => text().named('container_type')();
  TextColumn get containerLabel => text().named('container_label')();
  TextColumn get eventType => text().named('event_type')();
  IntColumn get signedQty => integer().named('signed_qty')();
  IntColumn get exchangeQty =>
      integer().named('exchange_qty').withDefault(const Constant<int>(0))();
  IntColumn get unitDepositPaise => integer().named('unit_deposit_paise')();
  IntColumn get signedLiabilityPaise =>
      integer().named('signed_liability_paise')();
  TextColumn get settlementMethod =>
      text().named('settlement_method').withDefault(const Constant<String>('cash'))();
  TextColumn get note => text().nullable()();
  TextColumn get createdAt => text().named('created_at')();

  @override
  List<String> get customConstraints => const <String>[
        "CHECK (container_type IN ('milk_bottle','crate','oil_can','water_jar','soda_crate','custom'))",
        "CHECK (event_type IN ('issue','return_refund','exchange','forfeit'))",
        "CHECK (settlement_method IN ('cash','upi','khata','none'))",
        'CHECK (unit_deposit_paise > 0)',
        'CHECK (exchange_qty >= 0)',
        "CHECK ((event_type = 'issue' AND signed_qty > 0 AND signed_liability_paise > 0) OR (event_type IN ('return_refund','forfeit') AND signed_qty < 0 AND signed_liability_paise < 0) OR (event_type = 'exchange' AND signed_qty = 0 AND signed_liability_paise = 0 AND exchange_qty > 0))",
      ];
}
