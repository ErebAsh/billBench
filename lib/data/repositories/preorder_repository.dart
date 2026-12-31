// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/database/tables/preorder_tables.dart';
import 'package:billbench/data/repositories/event_log_repository.dart';
import 'package:billbench/domain/pricing/bill_calculator.dart';
import 'package:billbench/domain/pricing/line_calculator.dart';
import 'package:billbench/domain/voice/order_list_parser.dart';
import 'package:billbench/domain/voice/voice_phrase_parser.dart';
import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Shared Riverpod provider for neighborhood morning pre-orders (`Phase 167`).
final preorderRepositoryProvider = Provider<PreorderRepository>((Ref ref) {
  return PreorderRepository(
    db: ref.watch(appDatabaseProvider),
    clock: ref.watch(appClockProvider),
    eventLogRepository: ref.watch(eventLogRepositoryProvider),
  );
});

/// Reactive list of pre-orders ordered newest-first.
final preorderQueueProvider = StreamProvider<List<PreorderDetail>>(
  (Ref ref) => ref.watch(preorderRepositoryProvider).watchPreorders(),
);

/// Reactive hydrated detail for a single [preorderId].
final preorderDetailProvider =
    StreamProvider.autoDispose.family<PreorderDetail?, int>(
  (Ref ref, int preorderId) =>
      ref.watch(preorderRepositoryProvider).watchPreorderDetail(preorderId),
);

/// Input payload for creating a neighborhood pre-order from pasted/voice text.
class CreatePreorderInput {
  const CreatePreorderInput({
    required this.customerName,
    required this.rawListText,
    this.customerId,
    this.customerPhone,
    this.deliveryNote,
  });

  final String customerName;
  final String rawListText;
  final int? customerId;
  final String? customerPhone;
  final String? deliveryNote;
}

/// Hydrated pre-order packing card combining header, lines, and progress metrics.
class PreorderDetail {
  const PreorderDetail({
    required this.header,
    required this.lines,
  });

  final PreorderRow header;
  final List<PreorderLineRow> lines;

  PreorderStatus get status => PreorderStatus.fromDbValue(header.status);

  int get totalLines => lines.length;

  int get packedCount =>
      lines.where((PreorderLineRow l) => l.isPacked).length;

  int get matchedCount => lines
      .where(
        (PreorderLineRow l) =>
            PreorderLineStatus.fromDbValue(l.status) ==
            PreorderLineStatus.matched,
      )
      .length;

  int get unresolvedCount => lines
      .where(
        (PreorderLineRow l) =>
            PreorderLineStatus.fromDbValue(l.status) !=
            PreorderLineStatus.matched,
      )
      .length;

  bool get allLinesResolved => lines.isNotEmpty && unresolvedCount == 0;

  bool get isReadyForCheckout =>
      status != PreorderStatus.converted &&
      status != PreorderStatus.cancelled &&
      allLinesResolved;

  int get estimatedTotalPaise {
    var total = 0;
    for (final l in lines) {
      if (PreorderLineStatus.fromDbValue(l.status) !=
              PreorderLineStatus.matched ||
          l.productId == null ||
          l.qty <= 0) {
        continue;
      }
      if (l.lockedBudgetPaise != null) {
        total += l.lockedBudgetPaise!;
      } else if (l.unitSnapshot != null) {
        total += lineTotalPaise(
          l.unitPricePaise,
          l.qty,
          ProductUnit.fromDbValue(l.unitSnapshot!),
        );
      }
    }
    return total;
  }

  /// Helper computing exact line total in integer paise for display.
  static int lineTotal(PreorderLineRow l) {
    if (PreorderLineStatus.fromDbValue(l.status) !=
            PreorderLineStatus.matched ||
        l.productId == null ||
        l.qty <= 0) {
      return 0;
    }
    if (l.lockedBudgetPaise != null) return l.lockedBudgetPaise!;
    if (l.unitSnapshot == null) return 0;
    return lineTotalPaise(
      l.unitPricePaise,
      l.qty,
      ProductUnit.fromDbValue(l.unitSnapshot!),
    );
  }
}

/// Atomic SQLite repository for morning intake parsing, packing state tracking,
/// and non-deducting pre-order-to-checkout conversion (`Phase 167`).
class PreorderRepository {
  PreorderRepository({
    required this.db,
    this.clock = const SystemClock(),
    this.eventLogRepository,
  });

  final AppDatabase db;
  final AppClock clock;
  final EventLogRepository? eventLogRepository;

  EventLogRepository get _eventLog =>
      eventLogRepository ?? EventLogRepository(db: db, clock: clock);

  static String formatOrderNo(int id) => 'PO-${1000 + id}';

  /// Loads active catalog candidates paired with `product_aliases` and
  /// historical `bill_items` sale frequencies for deterministic matching.
  Future<({List<VoiceProductCandidate> candidates, Map<int, int> frequencies})>
      loadCatalogForParsing() async {
    final products = await (db.select(db.products)
          ..where(($ProductsTable t) => t.active.equals(true))
          ..orderBy(<OrderingTerm Function($ProductsTable)>[
            ($ProductsTable t) => OrderingTerm.asc(t.name),
          ]))
        .get();
    final aliases = await db.select(db.productAliases).get();
    final aliasesByProduct = <int, List<String>>{};
    for (final a in aliases) {
      aliasesByProduct
          .putIfAbsent(a.productId, () => <String>[])
          .add(a.alias);
    }

    final freqRows = await db
        .customSelect(
          'SELECT product_id, COUNT(*) AS freq FROM bill_items GROUP BY product_id;',
        )
        .get();
    final freqMap = <int, int>{
      for (final r in freqRows) r.read<int>('product_id'): r.read<int>('freq'),
    };

    final candidates = <VoiceProductCandidate>[
      for (final p in products)
        VoiceProductCandidate(
          product: p,
          aliases: aliasesByProduct[p.id] ?? const <String>[],
        ),
    ];

    return (candidates: candidates, frequencies: freqMap);
  }

  /// Watches all pre-orders hydrated with their packing lines, newest first.
  Stream<List<PreorderDetail>> watchPreorders() {
    final trigger = db.customSelect(
      'SELECT COUNT(*) AS c FROM preorders;',
      readsFrom: <ResultSetImplementation<dynamic, dynamic>>{
        db.preorders,
        db.preorderLines,
      },
    );
    return trigger.watch().asyncMap((List<QueryRow> _) => listPreorders());
  }

  /// Loads all pre-orders hydrated with their packing lines, newest first.
  Future<List<PreorderDetail>> listPreorders() async {
    final headers = await (db.select(db.preorders)
          ..orderBy(<OrderingTerm Function($PreordersTable)>[
            ($PreordersTable t) => OrderingTerm.desc(t.id),
          ]))
        .get();
    if (headers.isEmpty) return const <PreorderDetail>[];

    final lines = await (db.select(db.preorderLines)
          ..orderBy(<OrderingTerm Function($PreorderLinesTable)>[
            ($PreorderLinesTable t) => OrderingTerm.asc(t.preorderId),
            ($PreorderLinesTable t) => OrderingTerm.asc(t.lineOrder),
            ($PreorderLinesTable t) => OrderingTerm.asc(t.id),
          ]))
        .get();

    final linesByOrder = <int, List<PreorderLineRow>>{};
    for (final l in lines) {
      linesByOrder.putIfAbsent(l.preorderId, () => <PreorderLineRow>[]).add(l);
    }

    return <PreorderDetail>[
      for (final h in headers)
        PreorderDetail(
          header: h,
          lines: List<PreorderLineRow>.unmodifiable(
            linesByOrder[h.id] ?? const <PreorderLineRow>[],
          ),
        ),
    ];
  }

  /// Watches a single hydrated pre-order by [preorderId].
  Stream<PreorderDetail?> watchPreorderDetail(int preorderId) {
    final trigger = db.customSelect(
      'SELECT updated_at FROM preorders WHERE id = ?;',
      variables: <Variable<Object>>[Variable.withInt(preorderId)],
      readsFrom: <ResultSetImplementation<dynamic, dynamic>>{
        db.preorders,
        db.preorderLines,
      },
    );
    return trigger.watch().asyncMap(
          (List<QueryRow> _) => getPreorderDetail(preorderId),
        );
  }

  /// Loads a single hydrated pre-order by [preorderId].
  Future<PreorderDetail?> getPreorderDetail(int preorderId) async {
    final header = await (db.select(db.preorders)
          ..where(($PreordersTable t) => t.id.equals(preorderId)))
        .getSingleOrNull();
    if (header == null) return null;

    final lines = await (db.select(db.preorderLines)
          ..where(($PreorderLinesTable t) => t.preorderId.equals(preorderId))
          ..orderBy(<OrderingTerm Function($PreorderLinesTable)>[
            ($PreorderLinesTable t) => OrderingTerm.asc(t.lineOrder),
            ($PreorderLinesTable t) => OrderingTerm.asc(t.id),
          ]))
        .get();

    return PreorderDetail(
      header: header,
      lines: List<PreorderLineRow>.unmodifiable(lines),
    );
  }

  /// Parses [input.rawListText] and creates a packing card without deducting any
  /// inventory (`products.stock_qty` and `product_batches` remain untouched).
  Future<PreorderDetail> createFromRawList(CreatePreorderInput input) async {
    final cleanName = input.customerName.trim();
    if (cleanName.isEmpty) {
      throw const ValidationFailure('Customer or neighbor name is required.');
    }
    final cleanRaw = input.rawListText.trim();
    if (cleanRaw.isEmpty) {
      throw const ValidationFailure('Paste or speak at least one grocery item.');
    }

    final catalog = await loadCatalogForParsing();
    final parsed = OrderListParser.parse(
      cleanRaw,
      candidates: catalog.candidates,
      storeFrequencies: catalog.frequencies,
    );
    if (parsed.isEmpty) {
      throw const ValidationFailure(
        'No grocery items were recognized in the pasted list.',
      );
    }

    final nowIso = clock.nowIsoTimestamp();
    final nonce = clock.now().microsecondsSinceEpoch;
    final cleanPhone = input.customerPhone?.trim();
    final cleanNote = input.deliveryNote?.trim();

    return db.transaction<PreorderDetail>(() async {
      if (input.customerId != null) {
        final cust = await (db.select(db.customers)
              ..where(($CustomersTable t) => t.id.equals(input.customerId!)))
            .getSingleOrNull();
        if (cust == null) {
          throw StorageFailure('Customer #${input.customerId} was not found.');
        }
      }

      final preorderId = await db.into(db.preorders).insert(
            PreordersCompanion.insert(
              orderNo: '__po_pending_$nonce',
              customerId: Value<int?>(input.customerId),
              customerName: cleanName,
              customerPhone: Value<String?>(
                (cleanPhone == null || cleanPhone.isEmpty) ? null : cleanPhone,
              ),
              deliveryNote: Value<String?>(
                (cleanNote == null || cleanNote.isEmpty) ? null : cleanNote,
              ),
              rawListText: cleanRaw,
              status: Value<String>(PreorderStatus.intake.dbValue),
              createdAt: nowIso,
              updatedAt: nowIso,
            ),
          );

      final orderNo = formatOrderNo(preorderId);
      await (db.update(db.preorders)
            ..where(($PreordersTable t) => t.id.equals(preorderId)))
          .write(PreordersCompanion(orderNo: Value<String>(orderNo)));

      for (final line in parsed.lines) {
        await db.into(db.preorderLines).insert(
              PreorderLinesCompanion.insert(
                preorderId: preorderId,
                lineOrder: line.lineOrder,
                rawText: line.rawText,
                productId: Value<int?>(line.productId),
                nameSnapshot: line.nameSnapshot,
                unitSnapshot: Value<String?>(line.unit?.dbValue),
                qty: Value<int>(line.qty),
                unitPricePaise: Value<int>(line.unitPricePaise),
                lockedBudgetPaise: Value<int?>(line.lockedBudgetPaise),
                status: Value<String>(line.status.dbValue),
              ),
            );
      }

      await _eventLog.appendEvent(
        entityType: 'preorder',
        entityId: preorderId,
        eventType: 'preorder.created',
        payload: <String, Object?>{
          'preorderId': preorderId,
          'orderNo': orderNo,
          'customerName': cleanName,
          'lineCount': parsed.lines.length,
          'matchedCount': parsed.matchedCount,
          'ambiguousCount': parsed.ambiguousCount,
          'unresolvedCount': parsed.unresolvedCount,
        },
      );

      return (await getPreorderDetail(preorderId))!;
    });
  }

  /// Toggles pack completion on [lineId] and recomputes header status
  /// (`intake` -> `packing` -> `ready`).
  Future<PreorderDetail> toggleLinePacked(
    int lineId, {
    required bool isPacked,
  }) async {
    final nowIso = clock.nowIsoTimestamp();
    return db.transaction<PreorderDetail>(() async {
      final line = await (db.select(db.preorderLines)
            ..where(($PreorderLinesTable t) => t.id.equals(lineId)))
          .getSingleOrNull();
      if (line == null) {
        throw StorageFailure('Pre-order line #$lineId was not found.');
      }
      final header = await _requireEditableHeaderInTx(line.preorderId);

      await (db.update(db.preorderLines)
            ..where(($PreorderLinesTable t) => t.id.equals(lineId)))
          .write(
        PreorderLinesCompanion(
          isPacked: Value<bool>(isPacked),
          packedAt: Value<String?>(isPacked ? nowIso : null),
        ),
      );

      await _syncHeaderStatusInTx(header.id, nowIso);
      return (await getPreorderDetail(header.id))!;
    });
  }

  /// Maps an ambiguous or unresolved line to catalog [productId] with [qty].
  Future<PreorderDetail> resolveLineProduct({
    required int lineId,
    required int productId,
    required int qty,
  }) async {
    if (qty <= 0) {
      throw const ValidationFailure('Line quantity must be greater than zero.');
    }
    final nowIso = clock.nowIsoTimestamp();
    return db.transaction<PreorderDetail>(() async {
      final line = await (db.select(db.preorderLines)
            ..where(($PreorderLinesTable t) => t.id.equals(lineId)))
          .getSingleOrNull();
      if (line == null) {
        throw StorageFailure('Pre-order line #$lineId was not found.');
      }
      final header = await _requireEditableHeaderInTx(line.preorderId);

      final product = await (db.select(db.products)
            ..where(($ProductsTable t) => t.id.equals(productId)))
          .getSingleOrNull();
      if (product == null || !product.active) {
        throw StorageFailure('Active product #$productId was not found.');
      }

      await (db.update(db.preorderLines)
            ..where(($PreorderLinesTable t) => t.id.equals(lineId)))
          .write(
        PreorderLinesCompanion(
          productId: Value<int?>(product.id),
          nameSnapshot: Value<String>(product.name),
          unitSnapshot: Value<String?>(product.unit),
          qty: Value<int>(qty),
          unitPricePaise: Value<int>(product.pricePaise),
          lockedBudgetPaise: const Value<int?>(null),
          status: Value<String>(PreorderLineStatus.matched.dbValue),
        ),
      );

      await _syncHeaderStatusInTx(header.id, nowIso);
      return (await getPreorderDetail(header.id))!;
    });
  }

  /// Updates quantity on a matched line without mutating inventory.
  Future<PreorderDetail> updateLineQty({
    required int lineId,
    required int qty,
  }) async {
    if (qty <= 0) {
      throw const ValidationFailure('Line quantity must be greater than zero.');
    }
    final nowIso = clock.nowIsoTimestamp();
    return db.transaction<PreorderDetail>(() async {
      final line = await (db.select(db.preorderLines)
            ..where(($PreorderLinesTable t) => t.id.equals(lineId)))
          .getSingleOrNull();
      if (line == null) {
        throw StorageFailure('Pre-order line #$lineId was not found.');
      }
      final header = await _requireEditableHeaderInTx(line.preorderId);

      await (db.update(db.preorderLines)
            ..where(($PreorderLinesTable t) => t.id.equals(lineId)))
          .write(
        PreorderLinesCompanion(
          qty: Value<int>(qty),
          lockedBudgetPaise: const Value<int?>(null),
        ),
      );

      await _syncHeaderStatusInTx(header.id, nowIso);
      return (await getPreorderDetail(header.id))!;
    });
  }

  /// Removes a line from an active pre-order packing card.
  Future<PreorderDetail> removeLine(int lineId) async {
    final nowIso = clock.nowIsoTimestamp();
    return db.transaction<PreorderDetail>(() async {
      final line = await (db.select(db.preorderLines)
            ..where(($PreorderLinesTable t) => t.id.equals(lineId)))
          .getSingleOrNull();
      if (line == null) {
        throw StorageFailure('Pre-order line #$lineId was not found.');
      }
      final header = await _requireEditableHeaderInTx(line.preorderId);

      await (db.delete(db.preorderLines)
            ..where(($PreorderLinesTable t) => t.id.equals(lineId)))
          .go();

      await _syncHeaderStatusInTx(header.id, nowIso);
      return (await getPreorderDetail(header.id))!;
    });
  }

  /// Cancels an active pre-order with zero stock or ledger mutations.
  Future<PreorderDetail> cancelPreorder(int preorderId) async {
    final nowIso = clock.nowIsoTimestamp();
    return db.transaction<PreorderDetail>(() async {
      final header = await _requireEditableHeaderInTx(preorderId);
      await (db.update(db.preorders)
            ..where(($PreordersTable t) => t.id.equals(preorderId)))
          .write(
        PreordersCompanion(
          status: Value<String>(PreorderStatus.cancelled.dbValue),
          updatedAt: Value<String>(nowIso),
        ),
      );
      await _eventLog.appendEvent(
        entityType: 'preorder',
        entityId: preorderId,
        eventType: 'preorder.cancelled',
        payload: <String, Object?>{
          'preorderId': preorderId,
          'orderNo': header.orderNo,
        },
      );
      return (await getPreorderDetail(preorderId))!;
    });
  }

  /// Validates and converts [preorderId] into checkout [CartLine] entries
  /// without deducting stock until `BillRepository.saveBill` runs.
  Future<({PreorderDetail detail, List<CartLine> cartLines, Map<int, int> stockByProduct})>
      prepareForCheckout(int preorderId) async {
    final detail = await getPreorderDetail(preorderId);
    if (detail == null) {
      throw StorageFailure('Pre-order #$preorderId was not found.');
    }
    if (detail.status == PreorderStatus.converted) {
      throw ValidationFailure(
        'Pre-order ${detail.header.orderNo} was already converted to Bill #${detail.header.convertedBillId}.',
      );
    }
    if (detail.status == PreorderStatus.cancelled) {
      throw ValidationFailure(
        'Cancelled pre-order ${detail.header.orderNo} cannot be billed.',
      );
    }
    if (detail.lines.isEmpty) {
      throw ValidationFailure(
        'Pre-order ${detail.header.orderNo} has no items.',
      );
    }
    if (detail.unresolvedCount > 0) {
      throw ValidationFailure(
        'Resolve ${detail.unresolvedCount} unmapped item(s) before converting ${detail.header.orderNo} to a bill.',
      );
    }

    final productIds = detail.lines
        .map((PreorderLineRow l) => l.productId)
        .whereType<int>()
        .toSet()
        .toList(growable: false);
    final products = await (db.select(db.products)
          ..where(($ProductsTable t) => t.id.isIn(productIds)))
        .get();
    final productMap = <int, ProductRow>{
      for (final p in products) p.id: p,
    };

    final cartLines = <CartLine>[];
    final stockByProduct = <int, int>{};

    for (final line in detail.lines) {
      final pid = line.productId;
      if (pid == null || line.qty <= 0 || line.unitSnapshot == null) {
        throw ValidationFailure(
          'Line "${line.nameSnapshot}" has an invalid product or quantity.',
        );
      }
      final product = productMap[pid];
      if (product == null || !product.active) {
        throw ValidationFailure(
          'Product "${line.nameSnapshot}" is inactive or missing.',
        );
      }
      stockByProduct[pid] = product.stockQty;
      cartLines.add(
        CartLine(
          productId: pid,
          nameSnapshot: product.name,
          unit: ProductUnit.fromDbValue(product.unit),
          unitPricePaise: product.pricePaise,
          qty: line.qty,
          lockedLineTotalPaise: line.lockedBudgetPaise,
        ),
      );
    }

    return (
      detail: detail,
      cartLines: List<CartLine>.unmodifiable(cartLines),
      stockByProduct: stockByProduct,
    );
  }

  /// Atomically marks [preorderId] as `converted` and links [billId] inside
  /// `BillRepository.saveBill`'s SQLite transaction.
  Future<void> markConvertedInTx({
    required int preorderId,
    required int billId,
    required String billNo,
    required String convertedAtIso,
  }) async {
    final header = await (db.select(db.preorders)
          ..where(($PreordersTable t) => t.id.equals(preorderId)))
        .getSingleOrNull();
    if (header == null) {
      throw StorageFailure('Pre-order #$preorderId was not found.');
    }
    final status = PreorderStatus.fromDbValue(header.status);
    if (status == PreorderStatus.converted) {
      throw ValidationFailure(
        'Pre-order ${header.orderNo} was already converted to Bill #${header.convertedBillId}.',
      );
    }
    if (status == PreorderStatus.cancelled) {
      throw ValidationFailure(
        'Pre-order ${header.orderNo} was cancelled and cannot be converted.',
      );
    }

    await (db.update(db.preorders)
          ..where(($PreordersTable t) => t.id.equals(preorderId)))
        .write(
      PreordersCompanion(
        status: Value<String>(PreorderStatus.converted.dbValue),
        convertedBillId: Value<int?>(billId),
        convertedAt: Value<String?>(convertedAtIso),
        updatedAt: Value<String>(convertedAtIso),
      ),
    );

    await _eventLog.appendEvent(
      entityType: 'preorder',
      entityId: preorderId,
      eventType: 'preorder.converted',
      payload: <String, Object?>{
        'preorderId': preorderId,
        'orderNo': header.orderNo,
        'billId': billId,
        'billNo': billNo,
      },
    );
  }

  Future<PreorderRow> _requireEditableHeaderInTx(int preorderId) async {
    final header = await (db.select(db.preorders)
          ..where(($PreordersTable t) => t.id.equals(preorderId)))
        .getSingleOrNull();
    if (header == null) {
      throw StorageFailure('Pre-order #$preorderId was not found.');
    }
    final status = PreorderStatus.fromDbValue(header.status);
    if (status == PreorderStatus.converted ||
        status == PreorderStatus.cancelled) {
      throw ValidationFailure(
        'Pre-order ${header.orderNo} is already ${status.displayLabel.toLowerCase()}.',
      );
    }
    return header;
  }

  Future<void> _syncHeaderStatusInTx(int preorderId, String nowIso) async {
    final lines = await (db.select(db.preorderLines)
          ..where(($PreorderLinesTable t) => t.preorderId.equals(preorderId)))
        .get();
    final packedCount = lines.where((PreorderLineRow l) => l.isPacked).length;
    final allResolved = lines.isNotEmpty &&
        lines.every(
          (PreorderLineRow l) =>
              PreorderLineStatus.fromDbValue(l.status) ==
              PreorderLineStatus.matched,
        );

    final PreorderStatus nextStatus;
    if (lines.isNotEmpty && packedCount == lines.length && allResolved) {
      nextStatus = PreorderStatus.ready;
    } else if (packedCount > 0) {
      nextStatus = PreorderStatus.packing;
    } else {
      nextStatus = PreorderStatus.intake;
    }

    await (db.update(db.preorders)
          ..where(($PreordersTable t) => t.id.equals(preorderId)))
        .write(
      PreordersCompanion(
        status: Value<String>(nextStatus.dbValue),
        updatedAt: Value<String>(nowIso),
      ),
    );
  }
}
