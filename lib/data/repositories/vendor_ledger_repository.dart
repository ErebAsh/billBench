// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/database/tables/purchase_tables.dart';
import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Shared Riverpod provider for vendor payable aging & supplier payments (`Phase 130`).
final vendorLedgerRepositoryProvider = Provider<VendorLedgerRepository>((
  Ref ref,
) {
  return VendorLedgerRepository(
    db: ref.watch(appDatabaseProvider),
    clock: ref.watch(appClockProvider),
  );
});

/// Reactive store-wide + per-supplier payable aging summary stream.
final vendorPayablesOverviewProvider =
    StreamProvider.autoDispose<VendorPayablesOverview>(
  (Ref ref) => ref.watch(vendorLedgerRepositoryProvider).watchOverview(),
);

/// Reactive ledger history + aging breakdown stream for a single supplier ID.
final supplierLedgerDetailProvider =
    StreamProvider.autoDispose.family<SupplierLedgerDetail, int>(
  (Ref ref, int supplierId) =>
      ref.watch(vendorLedgerRepositoryProvider).watchSupplierLedger(supplierId),
);

/// Standard 7 / 15 / 30-day payable aging filter buckets (`Phase 130`).
enum PayableAgingBucket {
  current0To7('0–7d'),
  days8To15('8–15d'),
  days16To30('16–30d'),
  over30('30+d');

  const PayableAgingBucket(this.label);

  final String label;
}

/// Filter options for [VendorLedgerScreen] (`Phase 130`).
enum VendorPayableFilter {
  all('All Suppliers'),
  hasDue('Has Balance'),
  due0To7('0–7d'),
  due8To15('8–15d'),
  due16To30('16–30d'),
  over30('30+d');

  const VendorPayableFilter(this.label);

  final String label;
}

/// Exact integer-paise 0–7 / 8–15 / 16–30 / 30+ day FIFO aging breakdown (`Phase 130`).
class VendorAgingBreakdown {
  const VendorAgingBreakdown({
    this.bucket0To7Paise = 0,
    this.bucket8To15Paise = 0,
    this.bucket16To30Paise = 0,
    this.bucketOver30Paise = 0,
    this.advanceCreditPaise = 0,
  });

  final int bucket0To7Paise;
  final int bucket8To15Paise;
  final int bucket16To30Paise;
  final int bucketOver30Paise;

  /// Non-zero when cumulative repayments + returns exceed billed credits.
  final int advanceCreditPaise;

  int get totalGrossPayablePaise =>
      bucket0To7Paise +
      bucket8To15Paise +
      bucket16To30Paise +
      bucketOver30Paise;

  int get netPayableBalancePaise => totalGrossPayablePaise - advanceCreditPaise;

  VendorAgingBreakdown add(VendorAgingBreakdown other) {
    return VendorAgingBreakdown(
      bucket0To7Paise: bucket0To7Paise + other.bucket0To7Paise,
      bucket8To15Paise: bucket8To15Paise + other.bucket8To15Paise,
      bucket16To30Paise: bucket16To30Paise + other.bucket16To30Paise,
      bucketOver30Paise: bucketOver30Paise + other.bucketOver30Paise,
      advanceCreditPaise: advanceCreditPaise + other.advanceCreditPaise,
    );
  }
}

/// Aggregated payable state for one supplier including credit, payment, return,
/// balance, and FIFO aging totals (`Phase 130`).
class SupplierPayableSummary {
  const SupplierPayableSummary({
    required this.supplier,
    required this.totalCreditsPaise,
    required this.totalPaymentsPaise,
    required this.totalReturnCreditsPaise,
    required this.balancePaise,
    required this.aging,
    this.entryCount = 0,
    this.lastActivityDate,
  });

  final SupplierRow supplier;
  final int totalCreditsPaise;
  final int totalPaymentsPaise;
  final int totalReturnCreditsPaise;

  /// Exact net balance: `totalCreditsPaise - totalPaymentsPaise - totalReturnCreditsPaise`.
  final int balancePaise;
  final VendorAgingBreakdown aging;
  final int entryCount;
  final String? lastActivityDate;

  bool get hasBalance => balancePaise != 0;
  bool get hasOverdueOver30 => aging.bucketOver30Paise > 0;
}

/// Store-wide payable totals and sorted per-supplier ledger summaries (`Phase 130`).
class VendorPayablesOverview {
  const VendorPayablesOverview({
    required this.asOfDate,
    this.totalPayablePaise = 0,
    this.totalCreditsPaise = 0,
    this.totalPaymentsPaise = 0,
    this.totalReturnCreditsPaise = 0,
    this.storeAging = const VendorAgingBreakdown(),
    this.suppliers = const <SupplierPayableSummary>[],
  });

  final String asOfDate;
  final int totalPayablePaise;
  final int totalCreditsPaise;
  final int totalPaymentsPaise;
  final int totalReturnCreditsPaise;
  final VendorAgingBreakdown storeAging;
  final List<SupplierPayableSummary> suppliers;

  int get suppliersWithDueCount =>
      suppliers.where((SupplierPayableSummary s) => s.balancePaise > 0).length;
}

/// Single supplier's aging state paired with chronological ledger entries.
class SupplierLedgerDetail {
  const SupplierLedgerDetail({
    required this.summary,
    required this.entries,
  });

  final SupplierPayableSummary summary;
  final List<VendorLedgerEntryRow> entries;
}

/// Pure deterministic FIFO payable-aging calculator in integer paise (`Phase 130`).
abstract final class VendorPayableAgingCalculator {
  /// Classifies integer invoice age in days into standard retail payable buckets:
  /// `<= 7d` (`current0To7`), `8..15d` (`days8To15`), `16..30d` (`days16To30`),
  /// and `> 30d` (`over30`).
  static PayableAgingBucket classifyAgeDays(int ageDays) {
    if (ageDays <= 7) return PayableAgingBucket.current0To7;
    if (ageDays <= 15) return PayableAgingBucket.days8To15;
    if (ageDays <= 30) return PayableAgingBucket.days16To30;
    return PayableAgingBucket.over30;
  }

  /// Parses `YYYY-MM-DD` to a normalized UTC date for exact whole-day differences.
  static DateTime parseDate(String isoDate) {
    final parts = isoDate.split('-');
    if (parts.length != 3) {
      throw ValidationFailure(
        'Invalid ledger date "$isoDate". Expected YYYY-MM-DD.',
      );
    }
    final y = int.parse(parts[0]);
    final m = int.parse(parts[1]);
    final d = int.parse(parts[2]);
    final utc = DateTime.utc(y, m, d);
    if (utc.year != y || utc.month != m || utc.day != d) {
      throw ValidationFailure('Invalid calendar date "$isoDate".');
    }
    return utc;
  }

  /// Aggregates [entries] for [supplier] using FIFO repayment settlement against
  /// oldest positive credit vouchers relative to [asOfDate].
  static SupplierPayableSummary computeSupplierSummary({
    required SupplierRow supplier,
    required List<VendorLedgerEntryRow> entries,
    required String asOfDate,
  }) {
    final asOf = parseDate(asOfDate);

    // Process oldest -> newest so FIFO payment offset hits oldest invoices first.
    final chronological = List<VendorLedgerEntryRow>.of(entries)
      ..sort((VendorLedgerEntryRow a, VendorLedgerEntryRow b) {
        final dateCmp = a.entryDate.compareTo(b.entryDate);
        if (dateCmp != 0) return dateCmp;
        return a.id.compareTo(b.id);
      });

    var totalCredits = 0;
    var totalPayments = 0;
    var totalReturns = 0;
    var creditPoolOffsetPaise = 0;
    final positiveInvoices = <VendorLedgerEntryRow>[];
    String? lastActivity;

    for (final row in chronological) {
      if (lastActivity == null || row.entryDate.compareTo(lastActivity) > 0) {
        lastActivity = row.entryDate;
      }
      final type = VendorLedgerEntryType.fromDbValue(row.entryType);
      final signed = row.signedAmountPaise;
      if (signed > 0) {
        totalCredits += signed;
        positiveInvoices.add(row);
      } else {
        final absCreditReduction = -signed;
        creditPoolOffsetPaise += absCreditReduction;
        if (type == VendorLedgerEntryType.payment) {
          totalPayments += absCreditReduction;
        } else if (type == VendorLedgerEntryType.returnCredit) {
          totalReturns += absCreditReduction;
        } else {
          // Negative adjustment still reduces net payable credit total.
          totalCredits -= absCreditReduction;
        }
      }
    }

    var remainingOffset = creditPoolOffsetPaise;
    var bucket0To7 = 0;
    var bucket8To15 = 0;
    var bucket16To30 = 0;
    var bucketOver30 = 0;

    for (final invoice in positiveInvoices) {
      var remainingPrincipal = invoice.signedAmountPaise;
      if (remainingOffset > 0) {
        final applied = remainingOffset >= remainingPrincipal
            ? remainingPrincipal
            : remainingOffset;
        remainingPrincipal -= applied;
        remainingOffset -= applied;
      }
      if (remainingPrincipal <= 0) continue;

      final invoiceDate = parseDate(invoice.entryDate);
      final ageDays = asOf.difference(invoiceDate).inDays;
      final clampedAge = ageDays < 0 ? 0 : ageDays;
      switch (classifyAgeDays(clampedAge)) {
        case PayableAgingBucket.current0To7:
          bucket0To7 += remainingPrincipal;
        case PayableAgingBucket.days8To15:
          bucket8To15 += remainingPrincipal;
        case PayableAgingBucket.days16To30:
          bucket16To30 += remainingPrincipal;
        case PayableAgingBucket.over30:
          bucketOver30 += remainingPrincipal;
      }
    }

    final aging = VendorAgingBreakdown(
      bucket0To7Paise: bucket0To7,
      bucket8To15Paise: bucket8To15,
      bucket16To30Paise: bucket16To30,
      bucketOver30Paise: bucketOver30,
      advanceCreditPaise: remainingOffset,
    );

    final computedBalance = totalCredits - totalPayments - totalReturns;
    return SupplierPayableSummary(
      supplier: supplier,
      totalCreditsPaise: totalCredits,
      totalPaymentsPaise: totalPayments,
      totalReturnCreditsPaise: totalReturns,
      balancePaise: computedBalance,
      aging: aging,
      entryCount: entries.length,
      lastActivityDate: lastActivity,
    );
  }
}

/// Input payload for recording a wholesaler credit purchase (`Phase 130`).
class RecordCreditPurchaseInput {
  const RecordCreditPurchaseInput({
    required this.supplierId,
    required this.amountPaise,
    required this.entryDate,
    this.dueDate,
    this.invoiceRef,
    this.purchaseEntryId,
    this.note,
    this.staffId,
    this.staffNameSnapshot,
  });

  final int supplierId;
  final int amountPaise;
  final String entryDate;
  final String? dueDate;
  final String? invoiceRef;
  final int? purchaseEntryId;
  final String? note;
  final int? staffId;
  final String? staffNameSnapshot;
}

/// Input payload for recording a full or partial supplier payment (`Phase 130`).
class RecordSupplierPaymentInput {
  const RecordSupplierPaymentInput({
    required this.supplierId,
    required this.amountPaise,
    required this.paymentMethod,
    required this.entryDate,
    this.referenceNo,
    this.note,
    this.allowAdvance = false,
    this.staffId,
    this.staffNameSnapshot,
  });

  final int supplierId;
  final int amountPaise;
  final VendorPaymentMethod paymentMethod;
  final String entryDate;
  final String? referenceNo;
  final String? note;
  final bool allowAdvance;
  final int? staffId;
  final String? staffNameSnapshot;
}

/// Input payload for recording a supplier return credit against payable (`Phase 130`).
class RecordVendorReturnCreditInput {
  const RecordVendorReturnCreditInput({
    required this.supplierId,
    required this.amountPaise,
    required this.entryDate,
    this.writeoffId,
    this.referenceNo,
    this.note,
    this.staffId,
    this.staffNameSnapshot,
  });

  final int supplierId;
  final int amountPaise;
  final String entryDate;
  final int? writeoffId;
  final String? referenceNo;
  final String? note;
  final int? staffId;
  final String? staffNameSnapshot;
}

/// Manages wholesaler payable credits, partial repayments, return credits, and
/// FIFO 7/15/30-day aging queries in atomic SQLite transactions (`Phase 130`).
class VendorLedgerRepository {
  VendorLedgerRepository({
    required this.db,
    this.clock = const SystemClock(),
  });

  static final RegExp _isoDatePattern = RegExp(r'^\d{4}-\d{2}-\d{2}$');

  final AppDatabase db;
  final AppClock clock;

  static String formatVoucherNo(VendorLedgerEntryType type, int id) {
    final prefix = switch (type) {
      VendorLedgerEntryType.purchaseCredit => 'VL',
      VendorLedgerEntryType.payment => 'VP',
      VendorLedgerEntryType.returnCredit => 'VR',
      VendorLedgerEntryType.adjustment => 'VA',
    };
    return '$prefix-${1000 + id}';
  }

  /// Watches store-wide payable totals and per-supplier aging summaries live.
  Stream<VendorPayablesOverview> watchOverview({String? asOfDate}) {
    return db
        .customSelect(
          'SELECT 1',
          readsFrom: <TableInfo<Table, Object?>>{
            db.suppliers,
            db.vendorLedgerEntries,
            db.purchaseEntries,
          },
        )
        .watch()
        .asyncMap((_) => fetchOverview(asOfDate: asOfDate));
  }

  /// Fetches store-wide & per-supplier FIFO payable aging summary as of [asOfDate].
  Future<VendorPayablesOverview> fetchOverview({String? asOfDate}) async {
    final effectiveAsOf = _normalizeRequiredDate(
      asOfDate ?? clock.todayBusinessDate(),
      fieldLabel: 'As-of date',
    );
    final suppliers = await (db.select(db.suppliers)
          ..orderBy(<OrderingTerm Function($SuppliersTable)>[
            ($SuppliersTable t) => OrderingTerm.asc(t.name),
            ($SuppliersTable t) => OrderingTerm.asc(t.id),
          ]))
        .get();
    final entries = await db.select(db.vendorLedgerEntries).get();

    final bySupplier = <int, List<VendorLedgerEntryRow>>{};
    for (final entry in entries) {
      bySupplier
          .putIfAbsent(entry.supplierId, () => <VendorLedgerEntryRow>[])
          .add(entry);
    }

    var totalCredits = 0;
    var totalPayments = 0;
    var totalReturns = 0;
    var totalBalance = 0;
    var storeAging = const VendorAgingBreakdown();
    final summaries = <SupplierPayableSummary>[];

    for (final supplier in suppliers) {
      final summary = VendorPayableAgingCalculator.computeSupplierSummary(
        supplier: supplier,
        entries: bySupplier[supplier.id] ?? const <VendorLedgerEntryRow>[],
        asOfDate: effectiveAsOf,
      );
      summaries.add(summary);
      totalCredits += summary.totalCreditsPaise;
      totalPayments += summary.totalPaymentsPaise;
      totalReturns += summary.totalReturnCreditsPaise;
      totalBalance += summary.balancePaise;
      storeAging = storeAging.add(summary.aging);
    }

    summaries.sort((SupplierPayableSummary a, SupplierPayableSummary b) {
      final balCmp = b.balancePaise.compareTo(a.balancePaise);
      if (balCmp != 0) return balCmp;
      return a.supplier.name
          .toLowerCase()
          .compareTo(b.supplier.name.toLowerCase());
    });

    return VendorPayablesOverview(
      asOfDate: effectiveAsOf,
      totalPayablePaise: totalBalance,
      totalCreditsPaise: totalCredits,
      totalPaymentsPaise: totalPayments,
      totalReturnCreditsPaise: totalReturns,
      storeAging: storeAging,
      suppliers: List<SupplierPayableSummary>.unmodifiable(summaries),
    );
  }

  /// Watches detailed voucher ledger and FIFO aging breakdown for [supplierId].
  Stream<SupplierLedgerDetail> watchSupplierLedger(
    int supplierId, {
    String? asOfDate,
  }) {
    return db
        .customSelect(
          'SELECT 1',
          readsFrom: <TableInfo<Table, Object?>>{
            db.suppliers,
            db.vendorLedgerEntries,
          },
        )
        .watch()
        .asyncMap(
          (_) => fetchSupplierLedger(supplierId, asOfDate: asOfDate),
        );
  }

  /// Loads single supplier's FIFO payable summary paired with newest-first vouchers.
  Future<SupplierLedgerDetail> fetchSupplierLedger(
    int supplierId, {
    String? asOfDate,
  }) async {
    final effectiveAsOf = _normalizeRequiredDate(
      asOfDate ?? clock.todayBusinessDate(),
      fieldLabel: 'As-of date',
    );
    final supplier = await (db.select(db.suppliers)
          ..where(($SuppliersTable t) => t.id.equals(supplierId)))
        .getSingleOrNull();
    if (supplier == null) {
      throw StorageFailure('Supplier #$supplierId was not found.');
    }

    final rows = await (db.select(db.vendorLedgerEntries)
          ..where(
            ($VendorLedgerEntriesTable t) => t.supplierId.equals(supplierId),
          )
          ..orderBy(<OrderingTerm Function($VendorLedgerEntriesTable)>[
            ($VendorLedgerEntriesTable t) => OrderingTerm.desc(t.entryDate),
            ($VendorLedgerEntriesTable t) => OrderingTerm.desc(t.id),
          ]))
        .get();

    final summary = VendorPayableAgingCalculator.computeSupplierSummary(
      supplier: supplier,
      entries: rows,
      asOfDate: effectiveAsOf,
    );

    return SupplierLedgerDetail(
      summary: summary,
      entries: List<VendorLedgerEntryRow>.unmodifiable(rows),
    );
  }

  /// Atomically posts a credit purchase liability (`+amountPaise`) for [input.supplierId].
  Future<VendorLedgerEntryRow> recordCreditPurchase(
    RecordCreditPurchaseInput input,
  ) async {
    if (input.amountPaise <= 0) {
      throw const ValidationFailure(
        'Credit purchase amount must be greater than zero.',
      );
    }
    final cleanDate = _normalizeRequiredDate(
      input.entryDate,
      fieldLabel: 'Purchase date',
    );
    final cleanDue = _normalizeOptionalDate(
      input.dueDate,
      fieldLabel: 'Due date',
    );

    return db.transaction<VendorLedgerEntryRow>(() async {
      await _assertSupplierExists(input.supplierId);
      if (input.purchaseEntryId != null) {
        final purchase = await (db.select(db.purchaseEntries)
              ..where(
                ($PurchaseEntriesTable t) =>
                    t.id.equals(input.purchaseEntryId!),
              ))
            .getSingleOrNull();
        if (purchase == null) {
          throw StorageFailure(
            'Purchase entry #${input.purchaseEntryId} was not found.',
          );
        }
      }

      return _insertLedgerRowInTx(
        supplierId: input.supplierId,
        type: VendorLedgerEntryType.purchaseCredit,
        signedAmountPaise: input.amountPaise,
        paymentMethod: null,
        purchaseEntryId: input.purchaseEntryId,
        writeoffId: null,
        invoiceRef: input.invoiceRef,
        entryDate: cleanDate,
        dueDate: cleanDue,
        note: input.note,
        staffId: input.staffId,
        staffNameSnapshot: input.staffNameSnapshot,
      );
    });
  }

  /// Atomically records a full or partial payment (`-amountPaise`) reducing vendor balance.
  Future<VendorLedgerEntryRow> recordSupplierPayment(
    RecordSupplierPaymentInput input,
  ) async {
    if (input.amountPaise <= 0) {
      throw const ValidationFailure(
        'Payment amount must be greater than zero.',
      );
    }
    final cleanDate = _normalizeRequiredDate(
      input.entryDate,
      fieldLabel: 'Payment date',
    );

    return db.transaction<VendorLedgerEntryRow>(() async {
      await _assertSupplierExists(input.supplierId);
      if (!input.allowAdvance) {
        final currentBalance = await _computeCurrentBalanceInTx(input.supplierId);
        if (input.amountPaise > currentBalance) {
          throw ValidationFailure(
            'Payment exceeds payable balance for supplier #${input.supplierId}.',
          );
        }
      }

      return _insertLedgerRowInTx(
        supplierId: input.supplierId,
        type: VendorLedgerEntryType.payment,
        signedAmountPaise: -input.amountPaise,
        paymentMethod: input.paymentMethod,
        purchaseEntryId: null,
        writeoffId: null,
        invoiceRef: input.referenceNo,
        entryDate: cleanDate,
        dueDate: null,
        note: input.note,
        staffId: input.staffId,
        staffNameSnapshot: input.staffNameSnapshot,
      );
    });
  }

  /// Atomically records a supplier return credit (`-amountPaise`) against payable.
  Future<VendorLedgerEntryRow> recordReturnCredit(
    RecordVendorReturnCreditInput input,
  ) async {
    if (input.amountPaise <= 0) {
      throw const ValidationFailure(
        'Return credit amount must be greater than zero.',
      );
    }
    final cleanDate = _normalizeRequiredDate(
      input.entryDate,
      fieldLabel: 'Return date',
    );

    return db.transaction<VendorLedgerEntryRow>(() async {
      await _assertSupplierExists(input.supplierId);
      return _insertLedgerRowInTx(
        supplierId: input.supplierId,
        type: VendorLedgerEntryType.returnCredit,
        signedAmountPaise: -input.amountPaise,
        paymentMethod: null,
        purchaseEntryId: null,
        writeoffId: input.writeoffId,
        invoiceRef: input.referenceNo,
        entryDate: cleanDate,
        dueDate: null,
        note: input.note,
        staffId: input.staffId,
        staffNameSnapshot: input.staffNameSnapshot,
      );
    });
  }

  /// Internal transactional helper used by `PurchaseRepository` when recording
  /// stock-in batches on supplier credit.
  Future<VendorLedgerEntryRow> recordCreditPurchaseInTx({
    required int supplierId,
    required int amountPaise,
    required String entryDate,
    String? dueDate,
    String? invoiceRef,
    int? purchaseEntryId,
    String? note,
    int? staffId,
    String? staffNameSnapshot,
  }) async {
    if (amountPaise <= 0) {
      throw const ValidationFailure(
        'Credit purchase amount must be greater than zero.',
      );
    }
    final cleanDate = _normalizeRequiredDate(
      entryDate,
      fieldLabel: 'Purchase date',
    );
    final cleanDue = _normalizeOptionalDate(dueDate, fieldLabel: 'Due date');
    await _assertSupplierExists(supplierId);
    return _insertLedgerRowInTx(
      supplierId: supplierId,
      type: VendorLedgerEntryType.purchaseCredit,
      signedAmountPaise: amountPaise,
      paymentMethod: null,
      purchaseEntryId: purchaseEntryId,
      writeoffId: null,
      invoiceRef: invoiceRef,
      entryDate: cleanDate,
      dueDate: cleanDue,
      note: note,
      staffId: staffId,
      staffNameSnapshot: staffNameSnapshot,
    );
  }

  Future<void> _assertSupplierExists(int supplierId) async {
    final supplier = await (db.select(db.suppliers)
          ..where(($SuppliersTable t) => t.id.equals(supplierId)))
        .getSingleOrNull();
    if (supplier == null) {
      throw StorageFailure('Supplier #$supplierId was not found.');
    }
  }

  Future<int> _computeCurrentBalanceInTx(int supplierId) async {
    final row = await db
        .customSelect(
          'SELECT COALESCE(SUM(signed_amount_paise), 0) AS bal '
          'FROM vendor_ledger_entries '
          'WHERE supplier_id = ?;',
          variables: <Variable<Object>>[Variable.withInt(supplierId)],
        )
        .getSingle();
    return row.read<int>('bal');
  }

  Future<VendorLedgerEntryRow> _insertLedgerRowInTx({
    required int supplierId,
    required VendorLedgerEntryType type,
    required int signedAmountPaise,
    required VendorPaymentMethod? paymentMethod,
    required int? purchaseEntryId,
    required int? writeoffId,
    required String? invoiceRef,
    required String entryDate,
    required String? dueDate,
    required String? note,
    required int? staffId,
    required String? staffNameSnapshot,
  }) async {
    final createdAt = clock.nowIsoTimestamp();
    final nonce = clock.now().microsecondsSinceEpoch;
    final cleanRef = _normalizeOptionalText(invoiceRef);
    final cleanNote = _normalizeOptionalText(note);
    final cleanStaff = _normalizeOptionalText(staffNameSnapshot);

    final id = await db.into(db.vendorLedgerEntries).insert(
          VendorLedgerEntriesCompanion.insert(
            voucherNo: '__pending_vl_${type.dbValue}_$nonce',
            supplierId: supplierId,
            entryType: type.dbValue,
            signedAmountPaise: signedAmountPaise,
            paymentMethod: Value<String?>(paymentMethod?.dbValue),
            purchaseEntryId: Value<int?>(purchaseEntryId),
            writeoffId: Value<int?>(writeoffId),
            invoiceRef: Value<String?>(cleanRef),
            entryDate: entryDate,
            dueDate: Value<String?>(dueDate),
            note: Value<String?>(cleanNote),
            staffId: Value<int?>(staffId),
            staffNameSnapshot: Value<String?>(cleanStaff),
            createdAt: createdAt,
          ),
        );

    final voucherNo = formatVoucherNo(type, id);
    await (db.update(db.vendorLedgerEntries)
          ..where(($VendorLedgerEntriesTable t) => t.id.equals(id)))
        .write(
      VendorLedgerEntriesCompanion(voucherNo: Value<String>(voucherNo)),
    );

    return (await (db.select(db.vendorLedgerEntries)
          ..where(($VendorLedgerEntriesTable t) => t.id.equals(id)))
        .getSingle());
  }

  static String _normalizeRequiredDate(
    String rawDate, {
    required String fieldLabel,
  }) {
    final normalized = _normalizeOptionalDate(rawDate, fieldLabel: fieldLabel);
    if (normalized == null) {
      throw ValidationFailure('$fieldLabel is required.');
    }
    return normalized;
  }

  static String? _normalizeOptionalDate(
    String? rawDate, {
    required String fieldLabel,
  }) {
    final trimmed = _normalizeOptionalText(rawDate);
    if (trimmed == null) return null;
    if (!_isoDatePattern.hasMatch(trimmed)) {
      throw ValidationFailure(
        '$fieldLabel "$trimmed" must follow YYYY-MM-DD format.',
      );
    }
    VendorPayableAgingCalculator.parseDate(trimmed);
    return trimmed;
  }

  static String? _normalizeOptionalText(String? raw) {
    final trimmed = raw?.trim();
    return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
  }
}
