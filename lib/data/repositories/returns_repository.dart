// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/batch_repository.dart';
import 'package:billbench/data/repositories/bill_repository.dart';
import 'package:billbench/data/repositories/event_log_repository.dart';
import 'package:billbench/data/repositories/loyalty_repository.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/domain/pricing/returns_calculator.dart';
import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Shared Riverpod provider for atomic sales returns and numbered Credit Notes (`Phase 117`).
final returnsRepositoryProvider = Provider<ReturnsRepository>((Ref ref) {
  return ReturnsRepository(
    db: ref.watch(appDatabaseProvider),
    clock: ref.watch(appClockProvider),
    shopRepository: ref.watch(shopRepositoryProvider),
    eventLogRepository: ref.watch(eventLogRepositoryProvider),
    billRepository: ref.watch(billRepositoryProvider),
  );
});

/// Reactive stream of issued Credit Notes linked to [billId].
final billReturnsProvider =
    StreamProvider.autoDispose.family<List<SalesReturnRecord>, int>(
  (Ref ref, int billId) =>
      ref.watch(returnsRepositoryProvider).watchReturnsForBill(billId),
);

/// Reactive returnable snapshot for [billId] combining bill items, prior returns,
/// and remaining returnable quantities.
final returnableBillSummaryProvider =
    StreamProvider.autoDispose.family<ReturnableBillSnapshot?, int>(
  (Ref ref, int billId) =>
      ref.watch(returnsRepositoryProvider).watchReturnableSnapshot(billId),
);

/// Input draft submitted to [ReturnsRepository.processReturn].
class SalesReturnDraft {
  const SalesReturnDraft({
    required this.originalBillId,
    required this.items,
    required this.cashRefundPaise,
    required this.upiRefundPaise,
    required this.khataCreditPaise,
    this.customerId,
    this.reason,
  });

  final int originalBillId;
  final List<ReturnLineRequest> items;
  final int cashRefundPaise;
  final int upiRefundPaise;
  final int khataCreditPaise;
  final int? customerId;
  final String? reason;
}

/// Complete persisted Credit Note paired with its returned item rows.
class SalesReturnRecord {
  const SalesReturnRecord({
    required this.creditNote,
    required this.items,
    required this.originalBillNo,
  });

  final SalesReturnRow creditNote;
  final List<SalesReturnItemRow> items;
  final String originalBillNo;
}

/// Hydrated bill + remaining returnable quantities + issued Credit Notes.
class ReturnableBillSnapshot {
  const ReturnableBillSnapshot({
    required this.billSummary,
    required this.returnableItems,
    required this.issuedCreditNotes,
  });

  final SavedBillSummary billSummary;
  final List<ReturnableBillItemState> returnableItems;
  final List<SalesReturnRecord> issuedCreditNotes;

  int get totalRefundedPaise => issuedCreditNotes.fold<int>(
        0,
        (int sum, SalesReturnRecord r) => sum + r.creditNote.totalRefundPaise,
      );

  bool get hasAnyRemaining => returnableItems
      .any((ReturnableBillItemState item) => item.remainingQty > 0);
}

/// Atomic SQLite repository for item-level partial & full sales returns, stock
/// restoration, Khata credit notes, and numbered `CN-<id>` generation (`Phase 117`).
class ReturnsRepository {
  ReturnsRepository({
    required this.db,
    this.clock = const SystemClock(),
    this.shopRepository,
    this.eventLogRepository,
    this.billRepository,
  });

  final AppDatabase db;
  final AppClock clock;
  final ShopRepository? shopRepository;
  final EventLogRepository? eventLogRepository;
  final BillRepository? billRepository;

  EventLogRepository get _eventLog =>
      eventLogRepository ?? EventLogRepository(db: db, clock: clock);

  static String formatCreditNoteNo(int returnId) => 'CN-${1000 + returnId}';

  /// Validates PIN, enforces cumulative return quantity guards, restores stock,
  /// appends Khata reversal if requested, and issues a numbered Credit Note
  /// atomically inside one SQLite transaction.
  Future<SalesReturnRecord> processReturn(
    SalesReturnDraft draft, {
    required String pin,
    @visibleForTesting Future<void> Function(int returnId)? onBeforeCommit,
  }) async {
    final trimmedPin = pin.trim();
    if (trimmedPin.isEmpty) {
      throw const AuthFailure('Shopkeeper PIN is required for sales returns.');
    }
    final shopRepo = shopRepository ?? ShopRepository(db: db);
    final pinValid = await shopRepo.verifyPin(trimmedPin);
    if (!pinValid) {
      throw const AuthFailure('Incorrect shopkeeper PIN.');
    }

    final createdAt = clock.nowIsoTimestamp();
    final nonce = clock.now().microsecondsSinceEpoch;
    final cleanReason = draft.reason?.trim();

    return db.transaction<SalesReturnRecord>(() async {
      final bill = await (db.select(db.bills)
            ..where(($BillsTable t) => t.id.equals(draft.originalBillId)))
          .getSingleOrNull();
      if (bill == null) {
        throw StorageFailure('Original Bill #${draft.originalBillId} not found.');
      }
      if (bill.status == 'cancelled') {
        throw ValidationFailure(
          'Cannot issue a return on cancelled Bill ${bill.billNo}.',
        );
      }

      final billItems = await (db.select(db.billItems)
            ..where(($BillItemsTable t) => t.billId.equals(bill.id))
            ..orderBy(<OrderingTerm Function($BillItemsTable)>[
              ($BillItemsTable t) => OrderingTerm.asc(t.id),
            ]))
          .get();

      final returnableStates = await _computeReturnableStates(
        billId: bill.id,
        billItems: billItems,
      );

      final quote = ReturnsCalculator.computeQuote(
        items: returnableStates,
        requests: draft.items,
        billSubtotalPaise: bill.subtotalPaise,
        billTotalPaise: bill.totalPaise,
      );

      final effectiveCustomerId = draft.customerId ?? bill.customerId;
      ReturnsCalculator.validateRefundSplit(
        totalRefundPaise: quote.totalRefundPaise,
        cashRefundPaise: draft.cashRefundPaise,
        upiRefundPaise: draft.upiRefundPaise,
        khataCreditPaise: draft.khataCreditPaise,
        customerId: effectiveCustomerId,
      );

      final method = ReturnsCalculator.inferMethod(
        cashRefundPaise: draft.cashRefundPaise,
        upiRefundPaise: draft.upiRefundPaise,
        khataCreditPaise: draft.khataCreditPaise,
      );

      final tempNo = '__cn_pending_$nonce';
      final returnId = await db.into(db.salesReturns).insert(
            SalesReturnsCompanion.insert(
              creditNoteNo: tempNo,
              originalBillId: bill.id,
              customerId: Value<int?>(effectiveCustomerId),
              refundMethod: method.dbValue,
              cashRefundPaise: Value<int>(draft.cashRefundPaise),
              upiRefundPaise: Value<int>(draft.upiRefundPaise),
              khataCreditPaise: Value<int>(draft.khataCreditPaise),
              totalRefundPaise: quote.totalRefundPaise,
              reason: Value<String?>(
                (cleanReason == null || cleanReason.isEmpty) ? null : cleanReason,
              ),
              createdAt: createdAt,
            ),
          );

      final creditNoteNo = formatCreditNoteNo(returnId);
      await (db.update(db.salesReturns)
            ..where(($SalesReturnsTable t) => t.id.equals(returnId)))
          .write(
        SalesReturnsCompanion(creditNoteNo: Value<String>(creditNoteNo)),
      );

      final batchRepo = BatchRepository(db: db, clock: clock);
      final stockRestoredByProduct = <int, int>{};
      final productMetaById = <int, ProductRow>{};
      for (final line in quote.lines) {
        await db.into(db.salesReturnItems).insert(
              SalesReturnItemsCompanion.insert(
                salesReturnId: returnId,
                billItemId: line.billItemId,
                productId: line.productId,
                nameSnapshot: line.nameSnapshot,
                qtyReturned: line.qtyReturned,
                unitPricePaise: line.unitPricePaise,
                refundPaise: line.refundPaise,
              ),
            );
        stockRestoredByProduct[line.productId] =
            (stockRestoredByProduct[line.productId] ?? 0) + line.qtyReturned;
        final product = productMetaById[line.productId] ??=
            await (db.select(db.products)
                  ..where(($ProductsTable t) => t.id.equals(line.productId)))
                .getSingle();
        await batchRepo.reverseReturnLineAllocationsInTx(
          billId: bill.id,
          billItemId: line.billItemId,
          productId: line.productId,
          qtyReturned: line.qtyReturned,
          salesReturnId: returnId,
          fallbackMrpPaise: product.pricePaise,
          fallbackCostPaise: product.costPaise ?? 0,
          createdAt: createdAt,
        );
      }

      for (final entry in stockRestoredByProduct.entries) {
        final product = productMetaById[entry.key]!;
        await (db.update(db.products)
              ..where(($ProductsTable t) => t.id.equals(entry.key)))
            .write(
          ProductsCompanion(
            stockQty: Value<int>(product.stockQty + entry.value),
          ),
        );
        await db.into(db.stockMovements).insert(
              StockMovementsCompanion.insert(
                productId: entry.key,
                qtyChange: entry.value,
                reason: 'adjustment',
                billId: Value<int?>(bill.id),
                createdAt: createdAt,
              ),
            );
      }

      if (draft.khataCreditPaise > 0) {
        await db.into(db.khataEntries).insert(
              KhataEntriesCompanion.insert(
                customerId: effectiveCustomerId!,
                billId: Value<int?>(bill.id),
                amountPaise: -draft.khataCreditPaise,
                createdAt: createdAt,
                note: Value<String?>(
                  'Credit Note $creditNoteNo for Bill ${bill.billNo}',
                ),
              ),
            );
      }

      final loyaltyClawbackPoints = await LoyaltyRepository(
        db: db,
        clock: clock,
        eventLogRepository: _eventLog,
      ).applyReturnClawbackInTx(
        originalBillId: bill.id,
        originalBillNo: bill.billNo,
        salesReturnId: returnId,
        creditNoteNo: creditNoteNo,
        returnedPaise: quote.totalRefundPaise,
        billTotalPaise: bill.totalPaise,
        createdAtIso: createdAt,
      );

      await _eventLog.appendEvent(
        entityType: 'sales_return',
        entityId: returnId,
        eventType: 'sales_return.issued',
        payload: <String, Object?>{
          'returnId': returnId,
          'creditNoteNo': creditNoteNo,
          'originalBillId': bill.id,
          'billNo': bill.billNo,
          'totalRefundPaise': quote.totalRefundPaise,
          'cashRefundPaise': draft.cashRefundPaise,
          'upiRefundPaise': draft.upiRefundPaise,
          'khataCreditPaise': draft.khataCreditPaise,
          if (loyaltyClawbackPoints > 0)
            'loyaltyClawbackPoints': loyaltyClawbackPoints,
          'itemCount': quote.lines.length,
        },
      );

      if (onBeforeCommit != null) {
        await onBeforeCommit(returnId);
      }

      final record = await getReturnById(returnId);
      return record!;
    });
  }

  /// Computes a live return quote for [requests] against persisted [billId].
  Future<SalesReturnQuote> previewReturnQuote({
    required int billId,
    required List<ReturnLineRequest> requests,
  }) async {
    final bill = await (db.select(db.bills)
          ..where(($BillsTable t) => t.id.equals(billId)))
        .getSingleOrNull();
    if (bill == null) {
      throw StorageFailure('Bill #$billId not found.');
    }
    if (bill.status == 'cancelled') {
      throw ValidationFailure('Cancelled Bill ${bill.billNo} cannot be returned.');
    }

    final billItems = await (db.select(db.billItems)
          ..where(($BillItemsTable t) => t.billId.equals(bill.id))
          ..orderBy(<OrderingTerm Function($BillItemsTable)>[
            ($BillItemsTable t) => OrderingTerm.asc(t.id),
          ]))
        .get();
    final states = await _computeReturnableStates(
      billId: bill.id,
      billItems: billItems,
    );

    return ReturnsCalculator.computeQuote(
      items: states,
      requests: requests,
      billSubtotalPaise: bill.subtotalPaise,
      billTotalPaise: bill.totalPaise,
    );
  }

  Future<SalesReturnRecord?> getReturnById(int returnId) async {
    final row = await (db.select(db.salesReturns)
          ..where(($SalesReturnsTable t) => t.id.equals(returnId)))
        .getSingleOrNull();
    if (row == null) return null;

    final bill = await (db.select(db.bills)
          ..where(($BillsTable t) => t.id.equals(row.originalBillId)))
        .getSingleOrNull();
    final items = await (db.select(db.salesReturnItems)
          ..where(($SalesReturnItemsTable t) => t.salesReturnId.equals(returnId))
          ..orderBy(<OrderingTerm Function($SalesReturnItemsTable)>[
            ($SalesReturnItemsTable t) => OrderingTerm.asc(t.id),
          ]))
        .get();

    return SalesReturnRecord(
      creditNote: row,
      items: items,
      originalBillNo: bill?.billNo ?? 'BB-${1000 + row.originalBillId}',
    );
  }

  Future<List<SalesReturnRecord>> listReturnsForBill(int billId) async {
    final bill = await (db.select(db.bills)
          ..where(($BillsTable t) => t.id.equals(billId)))
        .getSingleOrNull();
    final billNo = bill?.billNo ?? 'BB-${1000 + billId}';

    final headers = await (db.select(db.salesReturns)
          ..where(($SalesReturnsTable t) => t.originalBillId.equals(billId))
          ..orderBy(<OrderingTerm Function($SalesReturnsTable)>[
            ($SalesReturnsTable t) => OrderingTerm.desc(t.id),
          ]))
        .get();
    if (headers.isEmpty) return const <SalesReturnRecord>[];

    final ids = <int>[for (final h in headers) h.id];
    final items = await (db.select(db.salesReturnItems)
          ..where(($SalesReturnItemsTable t) => t.salesReturnId.isIn(ids))
          ..orderBy(<OrderingTerm Function($SalesReturnItemsTable)>[
            ($SalesReturnItemsTable t) => OrderingTerm.asc(t.id),
          ]))
        .get();

    final grouped = <int, List<SalesReturnItemRow>>{};
    for (final item in items) {
      grouped.putIfAbsent(item.salesReturnId, () => <SalesReturnItemRow>[]).add(item);
    }

    return <SalesReturnRecord>[
      for (final h in headers)
        SalesReturnRecord(
          creditNote: h,
          items: grouped[h.id] ?? const <SalesReturnItemRow>[],
          originalBillNo: billNo,
        ),
    ];
  }

  Stream<List<SalesReturnRecord>> watchReturnsForBill(int billId) {
    return (db.select(db.salesReturns)
          ..where(($SalesReturnsTable t) => t.originalBillId.equals(billId)))
        .watch()
        .asyncMap((_) => listReturnsForBill(billId));
  }

  Future<ReturnableBillSnapshot?> loadReturnableSnapshot(int billId) async {
    final billRepo = billRepository ?? BillRepository(db: db, clock: clock);
    final summary = await billRepo.getBillDetail(billId);
    if (summary == null) return null;

    final states = await _computeReturnableStates(
      billId: billId,
      billItems: summary.items,
    );
    final creditNotes = await listReturnsForBill(billId);

    return ReturnableBillSnapshot(
      billSummary: summary,
      returnableItems: states,
      issuedCreditNotes: creditNotes,
    );
  }

  Stream<ReturnableBillSnapshot?> watchReturnableSnapshot(int billId) {
    return (db.select(db.salesReturns)
          ..where(($SalesReturnsTable t) => t.originalBillId.equals(billId)))
        .watch()
        .asyncMap((_) => loadReturnableSnapshot(billId));
  }

  Future<List<ReturnableBillItemState>> _computeReturnableStates({
    required int billId,
    required List<BillItemRow> billItems,
  }) async {
    if (billItems.isEmpty) return const <ReturnableBillItemState>[];

    final existingReturns = await (db.select(db.salesReturns)
          ..where(($SalesReturnsTable t) => t.originalBillId.equals(billId)))
        .get();
    final returnedQtyByBillItem = <int, int>{};
    final refundedByBillItem = <int, int>{};

    if (existingReturns.isNotEmpty) {
      final returnIds = <int>[for (final r in existingReturns) r.id];
      final priorItems = await (db.select(db.salesReturnItems)
            ..where(
              ($SalesReturnItemsTable t) => t.salesReturnId.isIn(returnIds),
            ))
          .get();
      for (final p in priorItems) {
        returnedQtyByBillItem[p.billItemId] =
            (returnedQtyByBillItem[p.billItemId] ?? 0) + p.qtyReturned;
        refundedByBillItem[p.billItemId] =
            (refundedByBillItem[p.billItemId] ?? 0) + p.refundPaise;
      }
    }

    return <ReturnableBillItemState>[
      for (final item in billItems)
        ReturnableBillItemState(
          billItemId: item.id,
          productId: item.productId,
          nameSnapshot: item.nameSnapshot,
          originalQty: item.qty,
          unitPricePaise: item.unitPricePaise,
          originalLineTotalPaise: item.lineTotalPaise,
          priorReturnedQty: returnedQtyByBillItem[item.id] ?? 0,
          priorRefundPaise: refundedByBillItem[item.id] ?? 0,
        ),
    ];
  }
}
