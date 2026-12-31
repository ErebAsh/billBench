// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/money/paise_formatter.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/event_log_repository.dart';
import 'package:billbench/data/repositories/upi_reconciliation_repository.dart';
import 'package:billbench/domain/accounting/khata_risk_scorer.dart';
import 'package:billbench/domain/payments/upi_uri_builder.dart';
import 'package:billbench/domain/payments/upi_utr_validator.dart';
import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Shared Riverpod provider for customer ledger reads, repayments, and slips (`F12`, `U4`, `U6`).
final khataRepositoryProvider = Provider<KhataRepository>((Ref ref) {
  return KhataRepository(
    db: ref.watch(appDatabaseProvider),
    clock: ref.watch(appClockProvider),
    eventLogRepository: ref.watch(eventLogRepositoryProvider),
  );
});

/// Reactive itemized ledger snapshot for a single customer.
final customerLedgerProvider =
    StreamProvider.autoDispose.family<CustomerLedgerSnapshot?, int>(
  (Ref ref, int customerId) =>
      ref.watch(khataRepositoryProvider).watchCustomerLedger(customerId),
);

/// Reactive portfolio-wide Khata aging buckets & customer risk scores (`Phase 166`).
final khataAgingPortfolioProvider = StreamProvider<KhataAgingPortfolio>(
  (Ref ref) => ref.watch(khataRepositoryProvider).watchAgingPortfolio(),
);

/// Reactive per-customer Khata risk & aging profile (`Phase 166`).
final customerRiskProfileProvider =
    StreamProvider.autoDispose.family<CustomerRiskProfile?, int>(
  (Ref ref, int customerId) =>
      ref.watch(khataRepositoryProvider).watchCustomerRiskProfile(customerId),
);

/// Itemized line summary attached to a bill credit entry (`U6`, `T18`).
class LedgerItemDetail {
  const LedgerItemDetail({
    required this.nameSnapshot,
    required this.qty,
    required this.unit,
    required this.lineTotalPaise,
  });

  final String nameSnapshot;
  final int qty;
  final ProductUnit unit;
  final int lineTotalPaise;
}

/// Hydrated Khata ledger movement with optional bill items or repayment method.
class KhataLedgerEntryDetail {
  const KhataLedgerEntryDetail({
    required this.entry,
    this.billNo,
    this.billStatus,
    this.paymentMethod,
    this.billItems = const <LedgerItemDetail>[],
  });

  final KhataEntryRow entry;
  final String? billNo;
  final String? billStatus;
  final String? paymentMethod;
  final List<LedgerItemDetail> billItems;

  bool get isCredit => entry.amountPaise > 0;
  bool get isRepayment => entry.paymentId != null && entry.amountPaise < 0;
  bool get isCancellationReversal =>
      entry.billId != null && entry.paymentId == null && entry.amountPaise < 0;
}

/// Complete customer Khata ledger pairing derived balance and append-only entries.
class CustomerLedgerSnapshot {
  const CustomerLedgerSnapshot({
    required this.customer,
    required this.balancePaise,
    required this.entries,
  });

  final CustomerRow customer;
  final int balancePaise;
  final List<KhataLedgerEntryDetail> entries;

  bool get isSettled => balancePaise == 0;
}

/// Manages append-only Khata ledger queries, Cash/UPI repayments, and itemized
/// customer statements (`F12`, `U4`, `U6`, `T6`, `T18`).
class KhataRepository {
  KhataRepository({
    required this.db,
    this.clock = const SystemClock(),
    this.eventLogRepository,
  });

  static const Set<String> supportedMethods = <String>{'cash', 'upi'};

  final AppDatabase db;
  final AppClock clock;
  final EventLogRepository? eventLogRepository;

  EventLogRepository get _eventLog =>
      eventLogRepository ?? EventLogRepository(db: db, clock: clock);

  /// Watches [customerId]'s customer profile, net due, and itemized entries live.
  Stream<CustomerLedgerSnapshot?> watchCustomerLedger(int customerId) {
    final watchTrigger = db.customSelect(
      'SELECT COUNT(*) AS c FROM khata_entries WHERE customer_id = ?',
      variables: <Variable<Object>>[Variable.withInt(customerId)],
      readsFrom: <ResultSetImplementation<dynamic, dynamic>>{
        db.customers,
        db.khataEntries,
        db.bills,
        db.billItems,
        db.payments,
      },
    );
    return watchTrigger.watch().asyncMap(
          (List<QueryRow> _) => getCustomerLedger(customerId),
        );
  }

  /// Loads [customerId]'s net integer-paise balance and itemized entry list.
  Future<CustomerLedgerSnapshot?> getCustomerLedger(int customerId) async {
    final customer = await (db.select(db.customers)
          ..where(($CustomersTable t) => t.id.equals(customerId)))
        .getSingleOrNull();
    if (customer == null) return null;

    final entries = await (db.select(db.khataEntries)
          ..where(($KhataEntriesTable t) => t.customerId.equals(customerId))
          ..orderBy(<OrderingTerm Function($KhataEntriesTable)>[
            ($KhataEntriesTable t) => OrderingTerm.desc(t.id),
          ]))
        .get();

    final balancePaise = entries.fold<int>(
      0,
      (int sum, KhataEntryRow row) => sum + row.amountPaise,
    );

    final billIds = entries
        .map((KhataEntryRow e) => e.billId)
        .whereType<int>()
        .toSet()
        .toList();
    final paymentIds = entries
        .map((KhataEntryRow e) => e.paymentId)
        .whereType<int>()
        .toSet()
        .toList();

    final billById = <int, BillRow>{};
    final itemsByBillId = <int, List<LedgerItemDetail>>{};
    if (billIds.isNotEmpty) {
      final bills = await (db.select(db.bills)
            ..where(($BillsTable t) => t.id.isIn(billIds)))
          .get();
      for (final b in bills) {
        billById[b.id] = b;
      }

      final billItems = await (db.select(db.billItems)
            ..where(($BillItemsTable t) => t.billId.isIn(billIds))
            ..orderBy(<OrderingTerm Function($BillItemsTable)>[
              ($BillItemsTable t) => OrderingTerm.asc(t.id),
            ]))
          .get();

      final productIds =
          billItems.map((BillItemRow i) => i.productId).toSet().toList();
      final unitsByProductId = <int, ProductUnit>{};
      if (productIds.isNotEmpty) {
        final products = await (db.select(db.products)
              ..where(($ProductsTable t) => t.id.isIn(productIds)))
            .get();
        for (final p in products) {
          unitsByProductId[p.id] = ProductUnit.fromDbValue(p.unit);
        }
      }

      for (final item in billItems) {
        final list = itemsByBillId.putIfAbsent(
          item.billId,
          () => <LedgerItemDetail>[],
        );
        list.add(
          LedgerItemDetail(
            nameSnapshot: item.nameSnapshot,
            qty: item.qty,
            unit: unitsByProductId[item.productId] ?? ProductUnit.piece,
            lineTotalPaise: item.lineTotalPaise,
          ),
        );
      }
    }

    final paymentById = <int, PaymentRow>{};
    if (paymentIds.isNotEmpty) {
      final payments = await (db.select(db.payments)
            ..where(($PaymentsTable t) => t.id.isIn(paymentIds)))
          .get();
      for (final p in payments) {
        paymentById[p.id] = p;
      }
    }

    final details = <KhataLedgerEntryDetail>[
      for (final entry in entries)
        KhataLedgerEntryDetail(
          entry: entry,
          billNo: entry.billId == null ? null : billById[entry.billId!]?.billNo,
          billStatus:
              entry.billId == null ? null : billById[entry.billId!]?.status,
          paymentMethod: entry.paymentId == null
              ? null
              : paymentById[entry.paymentId!]?.method,
          billItems: (entry.billId != null && entry.amountPaise > 0)
              ? (itemsByBillId[entry.billId!] ?? const <LedgerItemDetail>[])
              : const <LedgerItemDetail>[],
        ),
    ];

    return CustomerLedgerSnapshot(
      customer: customer,
      balancePaise: balancePaise,
      entries: details,
    );
  }

  /// Watches portfolio-wide FIFO aging buckets (`0–7d`, `8–30d`, `31–60d`, `61+d`)
  /// and deterministic customer risk scores live (`Phase 166`).
  Stream<KhataAgingPortfolio> watchAgingPortfolio({
    DateTime? asOf,
    KhataRiskPolicy policy = const KhataRiskPolicy(),
  }) {
    final trigger = db.customSelect(
      'SELECT COUNT(*) AS c FROM khata_entries;',
      readsFrom: <ResultSetImplementation<dynamic, dynamic>>{
        db.customers,
        db.khataEntries,
      },
    );
    return trigger.watch().asyncMap(
          (List<QueryRow> _) =>
              fetchAgingPortfolio(asOf: asOf, policy: policy),
        );
  }

  /// Computes deterministic FIFO aging & risk scores across all Khata customers (`Phase 166`).
  Future<KhataAgingPortfolio> fetchAgingPortfolio({
    DateTime? asOf,
    KhataRiskPolicy policy = const KhataRiskPolicy(),
  }) async {
    final customers = await db.select(db.customers).get();
    final entries = await (db.select(db.khataEntries)
          ..orderBy(<OrderingTerm Function($KhataEntriesTable)>[
            ($KhataEntriesTable t) => OrderingTerm.asc(t.createdAt),
            ($KhataEntriesTable t) => OrderingTerm.asc(t.id),
          ]))
        .get();

    final byCustomer = <int, List<KhataLedgerInputEntry>>{};
    for (final row in entries) {
      byCustomer
          .putIfAbsent(row.customerId, () => <KhataLedgerInputEntry>[])
          .add(
            KhataLedgerInputEntry(
              id: row.id,
              amountPaise: row.amountPaise,
              createdAtIso: row.createdAt,
              billId: row.billId,
              paymentId: row.paymentId,
            ),
          );
    }

    final inputs = <KhataCustomerInput>[
      for (final c in customers)
        KhataCustomerInput(
          customerId: c.id,
          name: c.name,
          phone: c.phone,
          creditLimitPaise: c.creditLimitPaise,
          entries: byCustomer[c.id] ?? const <KhataLedgerInputEntry>[],
        ),
    ];

    return KhataRiskScorer.scorePortfolio(
      customers: inputs,
      asOf: asOf ?? clock.now(),
      policy: policy,
    );
  }

  /// Watches [customerId]'s live risk & aging profile (`Phase 166`).
  Stream<CustomerRiskProfile?> watchCustomerRiskProfile(
    int customerId, {
    DateTime? asOf,
    KhataRiskPolicy policy = const KhataRiskPolicy(),
  }) {
    final trigger = db.customSelect(
      'SELECT COUNT(*) AS c FROM khata_entries WHERE customer_id = ?;',
      variables: <Variable<Object>>[Variable.withInt(customerId)],
      readsFrom: <ResultSetImplementation<dynamic, dynamic>>{
        db.customers,
        db.khataEntries,
      },
    );
    return trigger.watch().asyncMap(
          (List<QueryRow> _) => getCustomerRiskProfile(
            customerId,
            asOf: asOf,
            policy: policy,
          ),
        );
  }

  /// Scores a single customer's Khata aging & repayment regularity (`Phase 166`).
  Future<CustomerRiskProfile?> getCustomerRiskProfile(
    int customerId, {
    DateTime? asOf,
    KhataRiskPolicy policy = const KhataRiskPolicy(),
  }) async {
    final customer = await (db.select(db.customers)
          ..where(($CustomersTable t) => t.id.equals(customerId)))
        .getSingleOrNull();
    if (customer == null) return null;

    final entries = await (db.select(db.khataEntries)
          ..where(($KhataEntriesTable t) => t.customerId.equals(customerId))
          ..orderBy(<OrderingTerm Function($KhataEntriesTable)>[
            ($KhataEntriesTable t) => OrderingTerm.asc(t.createdAt),
            ($KhataEntriesTable t) => OrderingTerm.asc(t.id),
          ]))
        .get();

    return KhataRiskScorer.scoreCustomer(
      customer: KhataCustomerInput(
        customerId: customer.id,
        name: customer.name,
        phone: customer.phone,
        creditLimitPaise: customer.creditLimitPaise,
        entries: <KhataLedgerInputEntry>[
          for (final e in entries)
            KhataLedgerInputEntry(
              id: e.id,
              amountPaise: e.amountPaise,
              createdAtIso: e.createdAt,
              billId: e.billId,
              paymentId: e.paymentId,
            ),
        ],
      ),
      asOf: asOf ?? clock.now(),
      policy: policy,
    );
  }

  /// Atomically records a Cash or UPI repayment and appends an offsetting
  /// negative `khata_entries` row (`F12`, `T6`).
  Future<KhataEntryRow> recordRepayment({
    required int customerId,
    required int amountPaise,
    required String method,
    String? note,
    String? upiUtr,
  }) async {
    if (amountPaise <= 0) {
      throw const ValidationFailure('Repayment amount must be greater than zero.');
    }
    final normalizedMethod = method.trim().toLowerCase();
    if (!supportedMethods.contains(normalizedMethod)) {
      throw ValidationFailure('Unsupported payment method "$method".');
    }

    final validatedUtr = normalizedMethod == 'upi'
        ? UpiUtrValidator.validateOptional(upiUtr)
        : null;
    if (normalizedMethod != 'upi' &&
        upiUtr != null &&
        upiUtr.trim().isNotEmpty) {
      throw const ValidationFailure(
        'UPI UTR reference is only valid for UPI repayments.',
      );
    }

    final paidAt = clock.nowIsoTimestamp();
    final cleanNote = note?.trim();

    return db.transaction<KhataEntryRow>(() async {
      final customer = await (db.select(db.customers)
            ..where(($CustomersTable t) => t.id.equals(customerId)))
          .getSingleOrNull();
      if (customer == null) {
        throw StorageFailure('Customer #$customerId was not found.');
      }

      final paymentId = await db.into(db.payments).insert(
            PaymentsCompanion.insert(
              billId: const Value<int?>(null),
              customerId: Value<int?>(customerId),
              method: normalizedMethod,
              amountPaise: amountPaise,
              paidAt: paidAt,
            ),
          );

      if (normalizedMethod == 'upi' && validatedUtr != null) {
        await UpiReconciliationRepository(
          db: db,
          clock: clock,
          eventLogRepository: _eventLog,
        ).attachReferenceInTx(
          paymentId: paymentId,
          createdAt: paidAt,
          utrCode: validatedUtr,
        );
      }

      final methodLabel = normalizedMethod == 'upi' ? 'UPI' : 'Cash';
      final entryId = await db.into(db.khataEntries).insert(
            KhataEntriesCompanion.insert(
              customerId: customerId,
              paymentId: Value<int?>(paymentId),
              amountPaise: -amountPaise,
              createdAt: paidAt,
              note: Value<String?>(
                cleanNote == null || cleanNote.isEmpty
                    ? '$methodLabel Repayment'
                    : cleanNote,
              ),
            ),
          );

      await _eventLog.appendEvent(
        entityType: 'khata',
        entityId: entryId,
        eventType: 'khata.repayment_recorded',
        payload: <String, Object?>{
          'entryId': entryId,
          'customerId': customerId,
          'paymentId': paymentId,
          'amountPaise': amountPaise,
          'method': normalizedMethod,
        },
      );

      return (db.select(db.khataEntries)
            ..where(($KhataEntriesTable t) => t.id.equals(entryId)))
          .getSingle();
    });
  }

  /// Updates only the dispute-proof text [note] on an existing ledger row
  /// without mutating immutable accounting amounts or references.
  Future<KhataEntryRow> updateEntryNote({
    required int entryId,
    required String note,
  }) async {
    final trimmed = note.trim();
    if (trimmed.length > 240) {
      throw const ValidationFailure(
        'Entry note must be 240 characters or fewer.',
      );
    }

    return db.transaction<KhataEntryRow>(() async {
      final existing = await (db.select(db.khataEntries)
            ..where(($KhataEntriesTable t) => t.id.equals(entryId)))
          .getSingleOrNull();
      if (existing == null) {
        throw StorageFailure('Khata entry #$entryId was not found.');
      }

      await (db.update(db.khataEntries)
            ..where(($KhataEntriesTable t) => t.id.equals(entryId)))
          .write(
        KhataEntriesCompanion(
          note: Value<String?>(trimmed.isEmpty ? null : trimmed),
        ),
      );

      await _eventLog.appendEvent(
        entityType: 'khata',
        entityId: entryId,
        eventType: 'khata.note_updated',
        payload: <String, Object?>{
          'entryId': entryId,
          'customerId': existing.customerId,
          'hasNote': trimmed.isNotEmpty,
        },
      );

      return (db.select(db.khataEntries)
            ..where(($KhataEntriesTable t) => t.id.equals(entryId)))
          .getSingle();
    });
  }

  /// Formats a human-readable itemized Khata statement & optional UPI reminder (`U4`, `U6`, `T18`).
  static String buildItemizedSlipText(
    CustomerLedgerSnapshot ledger, {
    required String shopName,
    String? upiId,
  }) {
    final buffer = StringBuffer()
      ..writeln('${shopName.trim()} — Khata Statement')
      ..writeln('Customer: ${ledger.customer.name}')
      ..writeln('Net Balance Due: ${PaiseFormatter.format(ledger.balancePaise)}')
      ..writeln();

    if (ledger.entries.isEmpty) {
      buffer.writeln('No ledger entries recorded.');
    } else {
      buffer.writeln('Ledger Entries:');
      for (final detail in ledger.entries) {
        final dateLabel = detail.entry.createdAt.length >= 10
            ? detail.entry.createdAt.substring(0, 10)
            : detail.entry.createdAt;
        final sign = detail.entry.amountPaise >= 0 ? '+' : '-';
        final amountStr =
            '$sign${PaiseFormatter.format(detail.entry.amountPaise.abs())}';

        if (detail.billNo != null) {
          final prefix =
              detail.isCredit ? 'Bill #${detail.billNo}' : 'Cancelled #${detail.billNo}';
          buffer.writeln('- $dateLabel | $prefix | $amountStr');
        } else if (detail.paymentMethod != null) {
          final methodLabel = detail.paymentMethod == 'upi' ? 'UPI' : 'Cash';
          buffer.writeln('- $dateLabel | $methodLabel Repayment | $amountStr');
        } else {
          final label = detail.entry.note ?? 'Adjustment';
          buffer.writeln('- $dateLabel | $label | $amountStr');
        }

        for (final item in detail.billItems) {
          buffer.writeln(
            '   • ${item.nameSnapshot} (${QuantityFormatter.format(item.qty, item.unit)}) '
            '${PaiseFormatter.format(item.lineTotalPaise)}',
          );
        }

        final noteText = detail.entry.note?.trim() ?? '';
        final defaultRepaymentNote = detail.paymentMethod == 'upi'
            ? 'UPI Repayment'
            : (detail.paymentMethod == 'cash' ? 'Cash Repayment' : '');
        if (noteText.isNotEmpty &&
            (detail.billNo != null ||
                (detail.paymentMethod != null &&
                    noteText != defaultRepaymentNote))) {
          buffer.writeln('   Note: $noteText');
        }
      }
    }

    final cleanUpiId = upiId?.trim() ?? '';
    if (ledger.balancePaise > 0 && cleanUpiId.isNotEmpty) {
      try {
        final upiUri = UpiUriBuilder.build(
          upiId: cleanUpiId,
          payeeName: shopName,
          amountPaise: ledger.balancePaise,
          transactionNote: 'Khata Settlement - ${ledger.customer.name}',
        );
        buffer
          ..writeln()
          ..writeln('Pay due via UPI ($cleanUpiId):')
          ..writeln(upiUri);
      } on ValidationFailure {
        // Skip invalid UPI link gracefully without breaking statement sharing.
      }
    }

    return buffer.toString().trimRight();
  }
}
