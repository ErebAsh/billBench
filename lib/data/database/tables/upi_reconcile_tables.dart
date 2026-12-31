// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/data/database/tables/ledger_tables.dart';
import 'package:drift/drift.dart';

/// Settlement reconciliation status of a collected UPI [Payments] row (`Phase 168`).
enum UpiSettlementStatus {
  unsettled('unsettled', 'Unsettled'),
  matched('matched', 'Matched'),
  disputed('disputed', 'Disputed');

  const UpiSettlementStatus(this.dbValue, this.displayLabel);

  final String dbValue;
  final String displayLabel;

  static UpiSettlementStatus fromDbValue(String raw) {
    final normalized = raw.trim().toLowerCase();
    for (final value in values) {
      if (value.dbValue == normalized) return value;
    }
    return UpiSettlementStatus.unsettled;
  }
}

/// Origin of a bank/PSP settlement statement entry (`Phase 168`).
enum BankSettlementSource {
  manual('manual', 'Manual Entry'),
  statementPaste('statement_paste', 'Statement Import'),
  pspBatch('psp_batch', 'PSP Batch');

  const BankSettlementSource(this.dbValue, this.displayLabel);

  final String dbValue;
  final String displayLabel;

  static BankSettlementSource fromDbValue(String raw) {
    final normalized = raw.trim().toLowerCase();
    for (final value in values) {
      if (value.dbValue == normalized) return value;
    }
    return BankSettlementSource.manual;
  }
}

/// Shopkeeper bank statement / merchant PSP settlement credit entries (`Phase 168`).
@DataClassName('UpiBankSettlementRow')
@TableIndex(
  name: 'idx_upi_settlements_date',
  columns: {#settlementDate, #createdAt},
)
class UpiBankSettlements extends Table {
  @override
  String get tableName => 'upi_bank_settlements';

  IntColumn get id => integer().autoIncrement()();
  TextColumn get settlementDate => text().named('settlement_date')();
  TextColumn get bankUtr => text().named('bank_utr').nullable()();
  TextColumn get bankName => text().named('bank_name').nullable()();
  TextColumn get source =>
      text().withDefault(const Constant<String>('manual'))();
  IntColumn get amountPaise => integer().named('amount_paise')();
  TextColumn get note => text().nullable()();
  IntColumn get recordedByStaffId =>
      integer().named('recorded_by_staff_id').nullable()();
  TextColumn get createdAt => text().named('created_at')();
  TextColumn get updatedAt => text().named('updated_at')();

  @override
  List<String> get customConstraints => const <String>[
        'CHECK (amount_paise > 0)',
        "CHECK (source IN ('manual','statement_paste','psp_batch'))",
      ];
}

/// 1:1 optional UTR reference and settlement allocation record for a UPI [Payments] row (`Phase 168`).
///
/// Leaving historical or rapid-checkout UPI [Payments] rows without a record in
/// this table treats them as `unsettled` cleanly via `LEFT JOIN` without mutating
/// immutable payment rows.
@DataClassName('UpiPaymentReferenceRow')
@TableIndex(
  name: 'idx_upi_payment_refs_status',
  columns: {#settlementStatus, #settlementEntryId},
)
class UpiPaymentReferences extends Table {
  @override
  String get tableName => 'upi_payment_references';

  IntColumn get id => integer().autoIncrement()();
  IntColumn get paymentId =>
      integer().named('payment_id').unique().references(Payments, #id)();
  TextColumn get utrCode => text().named('utr_code').nullable()();
  TextColumn get payerApp => text().named('payer_app').nullable()();
  TextColumn get settlementStatus =>
      text().named('settlement_status').withDefault(
            const Constant<String>('unsettled'),
          )();
  IntColumn get settlementEntryId => integer()
      .named('settlement_entry_id')
      .nullable()
      .references(UpiBankSettlements, #id)();
  TextColumn get matchedAt => text().named('matched_at').nullable()();
  TextColumn get notes => text().nullable()();
  TextColumn get createdAt => text().named('created_at')();
  TextColumn get updatedAt => text().named('updated_at')();

  @override
  List<String> get customConstraints => const <String>[
        "CHECK (settlement_status IN ('unsettled','matched','disputed'))",
        "CHECK ((settlement_status = 'matched' AND settlement_entry_id IS NOT NULL) OR settlement_status != 'matched')",
      ];
}
