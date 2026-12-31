// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/database/tables/upi_reconcile_tables.dart';
import 'package:billbench/data/repositories/event_log_repository.dart';
import 'package:billbench/data/repositories/reports_repository.dart';
import 'package:billbench/domain/payments/upi_utr_validator.dart';
import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Shared Riverpod provider for UPI UTR tracking & bank settlement reconciliation.
final upiReconciliationRepositoryProvider =
    Provider<UpiReconciliationRepository>((Ref ref) {
  return UpiReconciliationRepository(
    db: ref.watch(appDatabaseProvider),
    clock: ref.watch(appClockProvider),
    eventLogRepository: ref.watch(eventLogRepositoryProvider),
  );
});

/// Reactive daily/range UPI settlement reconciliation summary.
final upiReconciliationProvider =
    StreamProvider.autoDispose.family<UpiReconciliationSummary, ReportDateRange>(
  (Ref ref, ReportDateRange range) =>
      ref.watch(upiReconciliationRepositoryProvider).watchReconciliation(range),
);

/// Hydrated UPI collection row joining `payments`, optional `bills`/`customers`,
/// `upi_payment_references`, and linked `upi_bank_settlements`.
class UpiReceiptRecord {
  const UpiReceiptRecord({
    required this.paymentId,
    required this.amountPaise,
    required this.paidAt,
    required this.settlementStatus,
    this.billId,
    this.billNo,
    this.customerId,
    this.customerName,
    this.utrCode,
    this.payerApp,
    this.settlementEntryId,
    this.matchedAt,
    this.matchedSettlementDate,
    this.matchedBankName,
    this.notes,
  });

  final int paymentId;
  final int amountPaise;
  final String paidAt;
  final UpiSettlementStatus settlementStatus;
  final int? billId;
  final String? billNo;
  final int? customerId;
  final String? customerName;
  final String? utrCode;
  final String? payerApp;
  final int? settlementEntryId;
  final String? matchedAt;
  final String? matchedSettlementDate;
  final String? matchedBankName;
  final String? notes;

  bool get hasUtr => utrCode != null && utrCode!.isNotEmpty;

  bool get isKhataOrAdvance => billId == null;

  String get paidDate => paidAt.length >= 10 ? paidAt.substring(0, 10) : paidAt;

  String get sourceLabel {
    if (billNo != null && billNo!.isNotEmpty) return billNo!;
    if (billId != null) return 'Bill #$billId';
    return 'Khata / Advance';
  }
}

/// Hydrated bank/PSP statement entry showing allocated vs remaining credit paise.
class UpiBankSettlementEntry {
  const UpiBankSettlementEntry({
    required this.row,
    required this.allocatedPaise,
    required this.matchedCount,
  });

  final UpiBankSettlementRow row;
  final int allocatedPaise;
  final int matchedCount;

  int get unallocatedPaise => row.amountPaise - allocatedPaise;

  bool get isFullyAllocated => unallocatedPaise == 0;

  BankSettlementSource get source =>
      BankSettlementSource.fromDbValue(row.source);
}

/// Daily rollup of UPI receipts vs bank settlement credits.
class DailyUpiBreakdown {
  const DailyUpiBreakdown({
    required this.date,
    required this.paymentCount,
    required this.totalUpiPaise,
    required this.matchedPaise,
    required this.unsettledPaise,
    required this.disputedPaise,
    required this.bankStatementPaise,
  });

  final String date;
  final int paymentCount;
  final int totalUpiPaise;
  final int matchedPaise;
  final int unsettledPaise;
  final int disputedPaise;
  final int bankStatementPaise;

  int get conservationVariancePaise =>
      totalUpiPaise - (matchedPaise + unsettledPaise + disputedPaise);

  int get statementVariancePaise => bankStatementPaise - totalUpiPaise;
}

/// Aggregate reconciliation summary proving exact paise conservation with `payments`.
class UpiReconciliationSummary {
  const UpiReconciliationSummary({
    required this.range,
    required this.totalUpiPaymentsPaise,
    required this.matchedPaise,
    required this.unsettledPaise,
    required this.disputedPaise,
    required this.totalCount,
    required this.matchedCount,
    required this.unsettledCount,
    required this.disputedCount,
    required this.withUtrCount,
    required this.missingUtrCount,
    required this.bankStatementTotalPaise,
    required this.bankAllocatedPaise,
    required this.receipts,
    required this.settlements,
    required this.dailyBreakdown,
  });

  final ReportDateRange range;
  final int totalUpiPaymentsPaise;
  final int matchedPaise;
  final int unsettledPaise;
  final int disputedPaise;
  final int totalCount;
  final int matchedCount;
  final int unsettledCount;
  final int disputedCount;
  final int withUtrCount;
  final int missingUtrCount;
  final int bankStatementTotalPaise;
  final int bankAllocatedPaise;
  final List<UpiReceiptRecord> receipts;
  final List<UpiBankSettlementEntry> settlements;
  final List<DailyUpiBreakdown> dailyBreakdown;

  int get bankUnallocatedPaise => bankStatementTotalPaise - bankAllocatedPaise;

  /// Must strictly equal `0` across all matched, unsettled, and disputed UPI rows.
  int get conservationVariancePaise =>
      totalUpiPaymentsPaise - (matchedPaise + unsettledPaise + disputedPaise);

  /// `bankStatementTotalPaise - totalUpiPaymentsPaise` (`0` = 100% banked).
  int get statementVariancePaise =>
      bankStatementTotalPaise - totalUpiPaymentsPaise;

  bool get isBalanced =>
      conservationVariancePaise == 0 &&
      unsettledPaise == 0 &&
      disputedPaise == 0 &&
      statementVariancePaise == 0;
}

/// Result returned by bulk bank statement import.
class UpiStatementImportResult {
  const UpiStatementImportResult({
    required this.importedCount,
    required this.autoMatchedCount,
    required this.totalImportedPaise,
  });

  final int importedCount;
  final int autoMatchedCount;
  final int totalImportedPaise;
}

/// Repository managing optional 12-digit UPI UTR capture and daily bank
/// settlement matching (`Phase 168`).
class UpiReconciliationRepository {
  UpiReconciliationRepository({
    required this.db,
    required this.clock,
    EventLogRepository? eventLogRepository,
  }) : _eventLog = eventLogRepository ??
            EventLogRepository(db: db, clock: clock);

  final AppDatabase db;
  final AppClock clock;
  final EventLogRepository _eventLog;

  /// Reactive stream recomputing reconciliation totals whenever payments, bills,
  /// references, or bank settlements change.
  Stream<UpiReconciliationSummary> watchReconciliation(ReportDateRange range) {
    final query = db.customSelect(
      'SELECT COUNT(*) AS c FROM payments;',
      readsFrom: <TableInfo<Table, dynamic>>{
        db.payments,
        db.bills,
        db.customers,
        db.upiBankSettlements,
        db.upiPaymentReferences,
      },
    );
    return query.watchSingle().asyncMap((_) => loadReconciliation(range));
  }

  /// Loads complete UPI payment references, bank settlements, and exact paise
  /// balance totals for [range].
  Future<UpiReconciliationSummary> loadReconciliation(
    ReportDateRange range,
  ) async {
    final startPrefix = range.startPrefix;
    final endPrefix = range.endExclusivePrefix;

    final receiptRows = await db.customSelect(
      'SELECT '
      'p.id AS payment_id, '
      'p.bill_id AS bill_id, '
      'b.bill_no AS bill_no, '
      'COALESCE(p.customer_id, b.customer_id) AS customer_id, '
      'c.name AS customer_name, '
      'p.amount_paise AS amount_paise, '
      'p.paid_at AS paid_at, '
      'r.utr_code AS utr_code, '
      'r.payer_app AS payer_app, '
      "COALESCE(r.settlement_status, 'unsettled') AS settlement_status, "
      'r.settlement_entry_id AS settlement_entry_id, '
      'r.matched_at AS matched_at, '
      'r.notes AS notes, '
      's.settlement_date AS settlement_date, '
      's.bank_name AS bank_name '
      'FROM payments p '
      'LEFT JOIN bills b ON b.id = p.bill_id '
      'LEFT JOIN customers c ON c.id = COALESCE(p.customer_id, b.customer_id) '
      'LEFT JOIN upi_payment_references r ON r.payment_id = p.id '
      'LEFT JOIN upi_bank_settlements s ON s.id = r.settlement_entry_id '
      "WHERE p.method = 'upi' "
      "AND (b.id IS NULL OR b.status = 'final') "
      'AND p.paid_at >= ? AND p.paid_at < ? '
      'ORDER BY p.paid_at DESC, p.id DESC;',
      variables: <Variable<Object>>[
        Variable.withString(startPrefix),
        Variable.withString(endPrefix),
      ],
    ).get();

    final receipts = <UpiReceiptRecord>[];
    var totalUpiPaymentsPaise = 0;
    var matchedPaise = 0;
    var unsettledPaise = 0;
    var disputedPaise = 0;
    var matchedCount = 0;
    var unsettledCount = 0;
    var disputedCount = 0;
    var withUtrCount = 0;
    var missingUtrCount = 0;

    final dayBuckets = <String, _MutableDayBucket>{};

    for (final row in receiptRows) {
      final status = UpiSettlementStatus.fromDbValue(
        row.read<String>('settlement_status'),
      );
      final amountPaise = row.read<int>('amount_paise');
      final paidAt = row.read<String>('paid_at');
      final utrCode = row.readNullable<String>('utr_code');

      final record = UpiReceiptRecord(
        paymentId: row.read<int>('payment_id'),
        amountPaise: amountPaise,
        paidAt: paidAt,
        settlementStatus: status,
        billId: row.readNullable<int>('bill_id'),
        billNo: row.readNullable<String>('bill_no'),
        customerId: row.readNullable<int>('customer_id'),
        customerName: row.readNullable<String>('customer_name'),
        utrCode: utrCode,
        payerApp: row.readNullable<String>('payer_app'),
        settlementEntryId: row.readNullable<int>('settlement_entry_id'),
        matchedAt: row.readNullable<String>('matched_at'),
        matchedSettlementDate: row.readNullable<String>('settlement_date'),
        matchedBankName: row.readNullable<String>('bank_name'),
        notes: row.readNullable<String>('notes'),
      );
      receipts.add(record);

      totalUpiPaymentsPaise += amountPaise;
      if (record.hasUtr) {
        withUtrCount += 1;
      } else {
        missingUtrCount += 1;
      }

      final bucket = dayBuckets.putIfAbsent(
        record.paidDate,
        () => _MutableDayBucket(record.paidDate),
      );
      bucket.paymentCount += 1;
      bucket.totalUpiPaise += amountPaise;

      switch (status) {
        case UpiSettlementStatus.matched:
          matchedPaise += amountPaise;
          matchedCount += 1;
          bucket.matchedPaise += amountPaise;
        case UpiSettlementStatus.unsettled:
          unsettledPaise += amountPaise;
          unsettledCount += 1;
          bucket.unsettledPaise += amountPaise;
        case UpiSettlementStatus.disputed:
          disputedPaise += amountPaise;
          disputedCount += 1;
          bucket.disputedPaise += amountPaise;
      }
    }

    final settlementRows = await db.customSelect(
      'SELECT '
      's.*, '
      'COALESCE(SUM(CASE WHEN '
      "r.settlement_status = 'matched' AND (b.id IS NULL OR b.status = 'final') "
      'THEN p.amount_paise ELSE 0 END), 0) AS allocated_paise, '
      'COUNT(CASE WHEN '
      "r.settlement_status = 'matched' AND (b.id IS NULL OR b.status = 'final') "
      'THEN 1 ELSE NULL END) AS matched_count '
      'FROM upi_bank_settlements s '
      'LEFT JOIN upi_payment_references r ON r.settlement_entry_id = s.id '
      'LEFT JOIN payments p ON p.id = r.payment_id '
      'LEFT JOIN bills b ON b.id = p.bill_id '
      'WHERE s.settlement_date >= ? AND s.settlement_date < ? '
      'GROUP BY s.id '
      'ORDER BY s.settlement_date DESC, s.id DESC;',
      variables: <Variable<Object>>[
        Variable.withString(startPrefix),
        Variable.withString(endPrefix),
      ],
    ).get();

    final settlements = <UpiBankSettlementEntry>[];
    var bankStatementTotalPaise = 0;
    var bankAllocatedPaise = 0;

    for (final row in settlementRows) {
      final entryRow = UpiBankSettlementRow(
        id: row.read<int>('id'),
        settlementDate: row.read<String>('settlement_date'),
        bankUtr: row.readNullable<String>('bank_utr'),
        bankName: row.readNullable<String>('bank_name'),
        source: row.read<String>('source'),
        amountPaise: row.read<int>('amount_paise'),
        note: row.readNullable<String>('note'),
        recordedByStaffId: row.readNullable<int>('recorded_by_staff_id'),
        createdAt: row.read<String>('created_at'),
        updatedAt: row.read<String>('updated_at'),
      );
      final allocatedPaise = row.read<int>('allocated_paise');
      final linkedCount = row.read<int>('matched_count');

      settlements.add(
        UpiBankSettlementEntry(
          row: entryRow,
          allocatedPaise: allocatedPaise,
          matchedCount: linkedCount,
        ),
      );
      bankStatementTotalPaise += entryRow.amountPaise;
      bankAllocatedPaise += allocatedPaise;

      final bucket = dayBuckets.putIfAbsent(
        entryRow.settlementDate,
        () => _MutableDayBucket(entryRow.settlementDate),
      );
      bucket.bankStatementPaise += entryRow.amountPaise;
    }

    final dailyBreakdown = dayBuckets.values
        .map(
          (_MutableDayBucket b) => DailyUpiBreakdown(
            date: b.date,
            paymentCount: b.paymentCount,
            totalUpiPaise: b.totalUpiPaise,
            matchedPaise: b.matchedPaise,
            unsettledPaise: b.unsettledPaise,
            disputedPaise: b.disputedPaise,
            bankStatementPaise: b.bankStatementPaise,
          ),
        )
        .toList()
      ..sort(
        (DailyUpiBreakdown a, DailyUpiBreakdown b) => b.date.compareTo(a.date),
      );

    return UpiReconciliationSummary(
      range: range,
      totalUpiPaymentsPaise: totalUpiPaymentsPaise,
      matchedPaise: matchedPaise,
      unsettledPaise: unsettledPaise,
      disputedPaise: disputedPaise,
      totalCount: receipts.length,
      matchedCount: matchedCount,
      unsettledCount: unsettledCount,
      disputedCount: disputedCount,
      withUtrCount: withUtrCount,
      missingUtrCount: missingUtrCount,
      bankStatementTotalPaise: bankStatementTotalPaise,
      bankAllocatedPaise: bankAllocatedPaise,
      receipts: receipts,
      settlements: settlements,
      dailyBreakdown: dailyBreakdown,
    );
  }

  /// Inserts an optional UTR / payer app reference for [paymentId] inside an
  /// active SQLite transaction (used by checkout & Khata/loyalty UPI receipts).
  Future<void> attachReferenceInTx({
    required int paymentId,
    required String createdAt,
    String? utrCode,
    String? payerApp,
    String? notes,
  }) async {
    final normalizedUtr = UpiUtrValidator.validateOptional(utrCode);
    final cleanApp = _cleanOptional(payerApp);
    final cleanNotes = _cleanOptional(notes);

    if (normalizedUtr == null && cleanApp == null && cleanNotes == null) {
      return;
    }

    if (normalizedUtr != null) {
      await _assertUtrAvailableInTx(
        utrCode: normalizedUtr,
        excludingPaymentId: paymentId,
      );
    }

    await db.into(db.upiPaymentReferences).insert(
          UpiPaymentReferencesCompanion.insert(
            paymentId: paymentId,
            utrCode: Value<String?>(normalizedUtr),
            payerApp: Value<String?>(cleanApp),
            notes: Value<String?>(cleanNotes),
            createdAt: createdAt,
            updatedAt: createdAt,
          ),
        );
  }

  /// Assigns, updates, or clears an optional 12-digit UTR / note on an existing
  /// UPI [paymentId], preserving any existing matched settlement linkage.
  Future<UpiPaymentReferenceRow> upsertPaymentUtr({
    required int paymentId,
    String? utrCode,
    String? payerApp,
    String? notes,
  }) async {
    final normalizedUtr = UpiUtrValidator.validateOptional(utrCode);
    final cleanApp = _cleanOptional(payerApp);
    final cleanNotes = _cleanOptional(notes);
    final nowIso = clock.nowIsoTimestamp();

    return db.transaction<UpiPaymentReferenceRow>(() async {
      final payment = await (db.select(db.payments)
            ..where(($PaymentsTable t) => t.id.equals(paymentId)))
          .getSingleOrNull();
      if (payment == null) {
        throw StorageFailure('Payment #$paymentId was not found.');
      }
      if (payment.method.trim().toLowerCase() != 'upi') {
        throw ValidationFailure(
          'Payment #$paymentId uses "${payment.method}" instead of UPI.',
        );
      }

      if (normalizedUtr != null) {
        await _assertUtrAvailableInTx(
          utrCode: normalizedUtr,
          excludingPaymentId: paymentId,
        );
      }

      final existing = await (db.select(db.upiPaymentReferences)
            ..where(($UpiPaymentReferencesTable t) => t.paymentId.equals(paymentId)))
          .getSingleOrNull();

      final UpiPaymentReferenceRow result;
      if (existing == null) {
        final id = await db.into(db.upiPaymentReferences).insert(
              UpiPaymentReferencesCompanion.insert(
                paymentId: paymentId,
                utrCode: Value<String?>(normalizedUtr),
                payerApp: Value<String?>(cleanApp),
                notes: Value<String?>(cleanNotes),
                createdAt: nowIso,
                updatedAt: nowIso,
              ),
            );
        result = await (db.select(db.upiPaymentReferences)
              ..where(($UpiPaymentReferencesTable t) => t.id.equals(id)))
            .getSingle();
      } else {
        await (db.update(db.upiPaymentReferences)
              ..where(($UpiPaymentReferencesTable t) => t.id.equals(existing.id)))
            .write(
          UpiPaymentReferencesCompanion(
            utrCode: Value<String?>(normalizedUtr),
            payerApp: Value<String?>(cleanApp ?? existing.payerApp),
            notes: Value<String?>(cleanNotes ?? existing.notes),
            updatedAt: Value<String>(nowIso),
          ),
        );
        result = await (db.select(db.upiPaymentReferences)
              ..where(($UpiPaymentReferencesTable t) => t.id.equals(existing.id)))
            .getSingle();
      }

      await _eventLog.appendEvent(
        entityType: 'upi_reconcile',
        entityId: paymentId,
        eventType: 'upi.utr_updated',
        payload: <String, Object?>{
          'paymentId': paymentId,
          'utrCode': normalizedUtr,
        },
      );
      return result;
    });
  }

  /// Records a bank/PSP statement settlement entry and optionally auto-matches
  /// an unsettled UPI payment carrying the identical [bankUtr].
  Future<({UpiBankSettlementRow settlement, int autoMatchedCount})>
      recordBankSettlement({
    required String settlementDate,
    required int amountPaise,
    String? bankUtr,
    String? bankName,
    BankSettlementSource source = BankSettlementSource.manual,
    String? note,
    int? recordedByStaffId,
    bool autoMatchByUtr = true,
  }) async {
    final validDate = UpiUtrValidator.validateSettlementDate(settlementDate);
    if (amountPaise <= 0) {
      throw const ValidationFailure(
        'Bank settlement amount must be greater than zero.',
      );
    }
    final normalizedUtr = UpiUtrValidator.validateOptional(bankUtr);
    final cleanBank = _cleanOptional(bankName);
    final cleanNote = _cleanOptional(note);
    final nowIso = clock.nowIsoTimestamp();

    return db.transaction<({UpiBankSettlementRow settlement, int autoMatchedCount})>(
      () async {
        final inserted = await _insertSettlementAndAutoMatchInTx(
          settlementDate: validDate,
          amountPaise: amountPaise,
          bankUtr: normalizedUtr,
          bankName: cleanBank,
          source: source,
          note: cleanNote,
          recordedByStaffId: recordedByStaffId,
          nowIso: nowIso,
          autoMatchByUtr: autoMatchByUtr,
        );
        return inserted;
      },
    );
  }

  /// Bulk-imports pasted bank/PSP statement lines inside a single transaction
  /// and auto-matches any exact UTR hits.
  Future<UpiStatementImportResult> importBankStatementText({
    required String defaultDate,
    required String rawText,
    String? defaultBankName,
    int? recordedByStaffId,
    bool autoMatchByUtr = true,
  }) async {
    final parsed = UpiStatementParser.parseLines(
      rawText: rawText,
      defaultDate: defaultDate,
      defaultBankName: defaultBankName,
    );
    if (parsed.isEmpty) {
      throw const ValidationFailure(
        'No valid statement entries with rupee amounts were found.',
      );
    }

    final nowIso = clock.nowIsoTimestamp();
    return db.transaction<UpiStatementImportResult>(() async {
      var autoMatchedCount = 0;
      var totalImportedPaise = 0;

      for (final item in parsed) {
        final validatedUtr = item.bankUtr == null
            ? null
            : UpiUtrValidator.validateOptional(item.bankUtr);
        final res = await _insertSettlementAndAutoMatchInTx(
          settlementDate: item.settlementDate,
          amountPaise: item.amountPaise,
          bankUtr: validatedUtr,
          bankName: _cleanOptional(item.bankName),
          source: BankSettlementSource.statementPaste,
          note: _cleanOptional(item.note),
          recordedByStaffId: recordedByStaffId,
          nowIso: nowIso,
          autoMatchByUtr: autoMatchByUtr,
        );
        totalImportedPaise += res.settlement.amountPaise;
        autoMatchedCount += res.autoMatchedCount;
      }

      return UpiStatementImportResult(
        importedCount: parsed.length,
        autoMatchedCount: autoMatchedCount,
        totalImportedPaise: totalImportedPaise,
      );
    });
  }

  /// Matches one or more active UPI payments to a bank [settlementEntryId],
  /// rejecting any allocation that exceeds the statement entry's credited amount.
  Future<int> matchPaymentsToSettlement({
    required int settlementEntryId,
    required List<int> paymentIds,
  }) async {
    final uniqueIds = paymentIds.toSet().toList(growable: false);
    if (uniqueIds.isEmpty) {
      throw const ValidationFailure('Select at least one UPI payment to match.');
    }
    final nowIso = clock.nowIsoTimestamp();

    return db.transaction<int>(() async {
      final settlement = await (db.select(db.upiBankSettlements)
            ..where(($UpiBankSettlementsTable t) => t.id.equals(settlementEntryId)))
          .getSingleOrNull();
      if (settlement == null) {
        throw StorageFailure(
          'Bank settlement entry #$settlementEntryId was not found.',
        );
      }

      final allocatedRow = await db.customSelect(
        'SELECT COALESCE(SUM(p.amount_paise), 0) AS allocated_paise '
        'FROM upi_payment_references r '
        'INNER JOIN payments p ON p.id = r.payment_id '
        'LEFT JOIN bills b ON b.id = p.bill_id '
        'WHERE r.settlement_entry_id = ? '
        "AND r.settlement_status = 'matched' "
        "AND (b.id IS NULL OR b.status = 'final');",
        variables: <Variable<Object>>[Variable.withInt(settlementEntryId)],
      ).getSingle();
      final alreadyAllocatedPaise = allocatedRow.read<int>('allocated_paise');

      var newlyAllocatedPaise = 0;
      var matchedHere = 0;

      for (final paymentId in uniqueIds) {
        final paymentRow = await db.customSelect(
          'SELECT p.id, p.method, p.amount_paise, b.status AS bill_status, '
          'r.id AS ref_id, r.settlement_status, r.settlement_entry_id '
          'FROM payments p '
          'LEFT JOIN bills b ON b.id = p.bill_id '
          'LEFT JOIN upi_payment_references r ON r.payment_id = p.id '
          'WHERE p.id = ?;',
          variables: <Variable<Object>>[Variable.withInt(paymentId)],
        ).getSingleOrNull();

        if (paymentRow == null) {
          throw StorageFailure('Payment #$paymentId was not found.');
        }
        if (paymentRow.read<String>('method').toLowerCase() != 'upi') {
          throw ValidationFailure('Payment #$paymentId is not a UPI receipt.');
        }
        final billStatus = paymentRow.readNullable<String>('bill_status');
        if (billStatus != null && billStatus != 'final') {
          throw ValidationFailure(
            'Cancelled bill UPI payment #$paymentId cannot be settled.',
          );
        }

        final existingStatus =
            paymentRow.readNullable<String>('settlement_status');
        final existingSettlementId =
            paymentRow.readNullable<int>('settlement_entry_id');
        if (existingStatus == UpiSettlementStatus.matched.dbValue) {
          if (existingSettlementId == settlementEntryId) {
            continue;
          }
          throw ValidationFailure(
            'Payment #$paymentId is already matched to settlement #$existingSettlementId.',
          );
        }

        final amountPaise = paymentRow.read<int>('amount_paise');
        newlyAllocatedPaise += amountPaise;
        if (alreadyAllocatedPaise + newlyAllocatedPaise > settlement.amountPaise) {
          throw const ValidationFailure(
            'Selected UPI receipts exceed the bank settlement amount.',
          );
        }

        await _setMatchedReferenceInTx(
          paymentId: paymentId,
          settlementEntryId: settlementEntryId,
          existingRefId: paymentRow.readNullable<int>('ref_id'),
          nowIso: nowIso,
        );
        matchedHere += 1;
      }

      await _eventLog.appendEvent(
        entityType: 'upi_reconcile',
        entityId: settlementEntryId,
        eventType: 'upi.settlement_matched',
        payload: <String, Object?>{
          'settlementEntryId': settlementEntryId,
          'paymentIds': uniqueIds,
          'matchedCount': matchedHere,
        },
      );
      return matchedHere;
    });
  }

  /// Moves a UPI payment back to `unsettled` and clears its settlement link.
  Future<void> unmatchPayment(int paymentId) async {
    final nowIso = clock.nowIsoTimestamp();
    await db.transaction<void>(() async {
      final existing = await (db.select(db.upiPaymentReferences)
            ..where(($UpiPaymentReferencesTable t) => t.paymentId.equals(paymentId)))
          .getSingleOrNull();
      if (existing == null) return;

      await (db.update(db.upiPaymentReferences)
            ..where(($UpiPaymentReferencesTable t) => t.id.equals(existing.id)))
          .write(
        UpiPaymentReferencesCompanion(
          settlementStatus:
              Value<String>(UpiSettlementStatus.unsettled.dbValue),
          settlementEntryId: const Value<int?>(null),
          matchedAt: const Value<String?>(null),
          updatedAt: Value<String>(nowIso),
        ),
      );

      await _eventLog.appendEvent(
        entityType: 'upi_reconcile',
        entityId: paymentId,
        eventType: 'upi.payment_unmatched',
        payload: <String, Object?>{'paymentId': paymentId},
      );
    });
  }

  /// Flags or unflags a UPI payment as `disputed` for bank follow-up.
  Future<void> markDisputed({
    required int paymentId,
    String? notes,
  }) async {
    final nowIso = clock.nowIsoTimestamp();
    final cleanNotes = _cleanOptional(notes);
    await db.transaction<void>(() async {
      final payment = await (db.select(db.payments)
            ..where(($PaymentsTable t) => t.id.equals(paymentId)))
          .getSingleOrNull();
      if (payment == null) {
        throw StorageFailure('Payment #$paymentId was not found.');
      }

      final existing = await (db.select(db.upiPaymentReferences)
            ..where(($UpiPaymentReferencesTable t) => t.paymentId.equals(paymentId)))
          .getSingleOrNull();
      if (existing == null) {
        await db.into(db.upiPaymentReferences).insert(
              UpiPaymentReferencesCompanion.insert(
                paymentId: paymentId,
                settlementStatus:
                    Value<String>(UpiSettlementStatus.disputed.dbValue),
                notes: Value<String?>(cleanNotes),
                createdAt: nowIso,
                updatedAt: nowIso,
              ),
            );
      } else {
        await (db.update(db.upiPaymentReferences)
              ..where(($UpiPaymentReferencesTable t) => t.id.equals(existing.id)))
            .write(
          UpiPaymentReferencesCompanion(
            settlementStatus:
                Value<String>(UpiSettlementStatus.disputed.dbValue),
            settlementEntryId: const Value<int?>(null),
            matchedAt: const Value<String?>(null),
            notes: cleanNotes == null
                ? const Value<String?>.absent()
                : Value<String?>(cleanNotes),
            updatedAt: Value<String>(nowIso),
          ),
        );
      }

      await _eventLog.appendEvent(
        entityType: 'upi_reconcile',
        entityId: paymentId,
        eventType: 'upi.payment_disputed',
        payload: <String, Object?>{
          'paymentId': paymentId,
          'notes': cleanNotes,
        },
      );
    });
  }

  /// Unlinks any matched payments and removes [settlementEntryId] cleanly.
  Future<void> deleteSettlement(int settlementEntryId) async {
    final nowIso = clock.nowIsoTimestamp();
    await db.transaction<void>(() async {
      await (db.update(db.upiPaymentReferences)
            ..where(
              ($UpiPaymentReferencesTable t) =>
                  t.settlementEntryId.equals(settlementEntryId),
            ))
          .write(
        UpiPaymentReferencesCompanion(
          settlementStatus:
              Value<String>(UpiSettlementStatus.unsettled.dbValue),
          settlementEntryId: const Value<int?>(null),
          matchedAt: const Value<String?>(null),
          updatedAt: Value<String>(nowIso),
        ),
      );

      final deleted = await (db.delete(db.upiBankSettlements)
            ..where(
              ($UpiBankSettlementsTable t) => t.id.equals(settlementEntryId),
            ))
          .go();
      if (deleted == 0) {
        throw StorageFailure(
          'Bank settlement entry #$settlementEntryId was not found.',
        );
      }

      await _eventLog.appendEvent(
        entityType: 'upi_reconcile',
        entityId: settlementEntryId,
        eventType: 'upi.settlement_deleted',
        payload: <String, Object?>{'settlementEntryId': settlementEntryId},
      );
    });
  }

  Future<({UpiBankSettlementRow settlement, int autoMatchedCount})>
      _insertSettlementAndAutoMatchInTx({
    required String settlementDate,
    required int amountPaise,
    required String? bankUtr,
    required String? bankName,
    required BankSettlementSource source,
    required String? note,
    required int? recordedByStaffId,
    required String nowIso,
    required bool autoMatchByUtr,
  }) async {
    final id = await db.into(db.upiBankSettlements).insert(
          UpiBankSettlementsCompanion.insert(
            settlementDate: settlementDate,
            bankUtr: Value<String?>(bankUtr),
            bankName: Value<String?>(bankName),
            source: Value<String>(source.dbValue),
            amountPaise: amountPaise,
            note: Value<String?>(note),
            recordedByStaffId: Value<int?>(recordedByStaffId),
            createdAt: nowIso,
            updatedAt: nowIso,
          ),
        );
    final settlement = await (db.select(db.upiBankSettlements)
          ..where(($UpiBankSettlementsTable t) => t.id.equals(id)))
        .getSingle();

    var autoMatchedCount = 0;
    if (autoMatchByUtr && bankUtr != null) {
      final candidate = await db.customSelect(
        'SELECT p.id AS payment_id, p.amount_paise, r.id AS ref_id '
        'FROM upi_payment_references r '
        'INNER JOIN payments p ON p.id = r.payment_id '
        'LEFT JOIN bills b ON b.id = p.bill_id '
        'WHERE r.utr_code = ? '
        "AND r.settlement_status = 'unsettled' "
        "AND (b.id IS NULL OR b.status = 'final') "
        'LIMIT 1;',
        variables: <Variable<Object>>[Variable.withString(bankUtr)],
      ).getSingleOrNull();

      if (candidate != null &&
          candidate.read<int>('amount_paise') <= settlement.amountPaise) {
        await _setMatchedReferenceInTx(
          paymentId: candidate.read<int>('payment_id'),
          settlementEntryId: settlement.id,
          existingRefId: candidate.read<int>('ref_id'),
          nowIso: nowIso,
        );
        autoMatchedCount = 1;
      }
    }

    await _eventLog.appendEvent(
      entityType: 'upi_reconcile',
      entityId: settlement.id,
      eventType: 'upi.settlement_recorded',
      payload: <String, Object?>{
        'settlementId': settlement.id,
        'settlementDate': settlementDate,
        'amountPaise': amountPaise,
        'bankUtr': bankUtr,
        'autoMatchedCount': autoMatchedCount,
      },
    );

    return (settlement: settlement, autoMatchedCount: autoMatchedCount);
  }

  Future<void> _setMatchedReferenceInTx({
    required int paymentId,
    required int settlementEntryId,
    required int? existingRefId,
    required String nowIso,
  }) async {
    if (existingRefId == null) {
      await db.into(db.upiPaymentReferences).insert(
            UpiPaymentReferencesCompanion.insert(
              paymentId: paymentId,
              settlementStatus:
                  Value<String>(UpiSettlementStatus.matched.dbValue),
              settlementEntryId: Value<int?>(settlementEntryId),
              matchedAt: Value<String?>(nowIso),
              createdAt: nowIso,
              updatedAt: nowIso,
            ),
          );
    } else {
      await (db.update(db.upiPaymentReferences)
            ..where(($UpiPaymentReferencesTable t) => t.id.equals(existingRefId)))
          .write(
        UpiPaymentReferencesCompanion(
          settlementStatus: Value<String>(UpiSettlementStatus.matched.dbValue),
          settlementEntryId: Value<int?>(settlementEntryId),
          matchedAt: Value<String?>(nowIso),
          updatedAt: Value<String>(nowIso),
        ),
      );
    }
  }

  Future<void> _assertUtrAvailableInTx({
    required String utrCode,
    required int excludingPaymentId,
  }) async {
    final conflict = await db.customSelect(
      'SELECT payment_id FROM upi_payment_references '
      'WHERE utr_code = ? AND payment_id != ? '
      'LIMIT 1;',
      variables: <Variable<Object>>[
        Variable.withString(utrCode),
        Variable.withInt(excludingPaymentId),
      ],
    ).getSingleOrNull();
    if (conflict != null) {
      final otherId = conflict.read<int>('payment_id');
      throw ValidationFailure(
        'UTR "$utrCode" is already recorded against UPI payment #$otherId.',
      );
    }
  }

  String? _cleanOptional(String? raw) {
    final trimmed = raw?.trim();
    return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
  }
}

class _MutableDayBucket {
  _MutableDayBucket(this.date);

  final String date;
  int paymentCount = 0;
  int totalUpiPaise = 0;
  int matchedPaise = 0;
  int unsettledPaise = 0;
  int disputedPaise = 0;
  int bankStatementPaise = 0;
}
