// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/database/tables/batch_tables.dart';
import 'package:billbench/data/database/tables/purchase_tables.dart';
import 'package:billbench/data/database/tables/stock_audit_tables.dart';
import 'package:billbench/data/repositories/batch_repository.dart';
import 'package:billbench/data/repositories/event_log_repository.dart';
import 'package:billbench/data/repositories/writeoff_repository.dart';
import 'package:billbench/domain/barcodes/barcode_parser.dart';
import 'package:billbench/domain/pricing/line_calculator.dart';
import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Shared Riverpod provider for physical cycle-count stock audits (`Phase 162`).
final stockAuditRepositoryProvider = Provider<StockAuditRepository>((Ref ref) {
  return StockAuditRepository(
    db: ref.watch(appDatabaseProvider),
    clock: ref.watch(appClockProvider),
    eventLogRepository: ref.watch(eventLogRepositoryProvider),
  );
});

/// Reactive list of cycle-count audit sessions ordered newest-first.
final stockAuditSessionsProvider = StreamProvider<List<StockAuditSessionRow>>(
  (Ref ref) => ref.watch(stockAuditRepositoryProvider).watchSessions(),
);

/// Reactive hydrated session detail (header + lines + variance summary).
final stockAuditSessionDetailProvider =
    StreamProvider.autoDispose.family<StockAuditSessionDetail?, int>(
  (Ref ref, int sessionId) =>
      ref.watch(stockAuditRepositoryProvider).watchSessionDetail(sessionId),
);

/// Input payload for starting a new blind or open cycle-count audit (`Phase 162`).
class CreateCycleCountInput {
  const CreateCycleCountInput({
    required this.scope,
    this.aisleLabel,
    this.blindMode = true,
    this.productIds = const <int>[],
    this.nameQuery,
    this.notes,
    this.createdByStaffId,
    this.createdByName,
  });

  final StockAuditScope scope;
  final String? aisleLabel;
  final bool blindMode;
  final List<int> productIds;
  final String? nameQuery;
  final String? notes;
  final int? createdByStaffId;
  final String? createdByName;
}

/// Hydrated cycle-count audit line paired with live product metadata.
class StockAuditLineDetail {
  const StockAuditLineDetail({
    required this.line,
    required this.unit,
    required this.liveStockQty,
    this.barcode,
    this.localName,
  });

  final StockAuditLineRow line;
  final ProductUnit unit;
  final int liveStockQty;
  final String? barcode;
  final String? localName;

  bool get isCounted => line.countedQty != null;

  bool get hasVariance => isCounted && line.varianceQty != 0;

  bool get isShrinkage => isCounted && line.varianceQty < 0;

  bool get isSurplus => isCounted && line.varianceQty > 0;
}

/// Aggregated integer-paise & SKU-count variance summary for one audit session.
class CycleCountSummary {
  const CycleCountSummary({
    required this.totalLines,
    required this.countedLines,
    required this.uncountedLines,
    required this.exactMatchCount,
    required this.surplusCount,
    required this.shrinkageCount,
    required this.totalSurplusPaise,
    required this.totalShrinkageLossPaise,
    required this.netVariancePaise,
  });

  factory CycleCountSummary.fromLines(List<StockAuditLineRow> lines) {
    var counted = 0;
    var uncounted = 0;
    var exact = 0;
    var surplus = 0;
    var shrinkage = 0;
    var surplusPaise = 0;
    var shrinkageLossPaise = 0;

    for (final line in lines) {
      if (line.countedQty == null) {
        uncounted++;
        continue;
      }
      counted++;
      if (line.varianceQty == 0) {
        exact++;
      } else if (line.varianceQty > 0) {
        surplus++;
        surplusPaise += line.signedVarianceValuePaise;
      } else {
        shrinkage++;
        shrinkageLossPaise += -line.signedVarianceValuePaise;
      }
    }

    return CycleCountSummary(
      totalLines: lines.length,
      countedLines: counted,
      uncountedLines: uncounted,
      exactMatchCount: exact,
      surplusCount: surplus,
      shrinkageCount: shrinkage,
      totalSurplusPaise: surplusPaise,
      totalShrinkageLossPaise: shrinkageLossPaise,
      netVariancePaise: surplusPaise - shrinkageLossPaise,
    );
  }

  final int totalLines;
  final int countedLines;
  final int uncountedLines;
  final int exactMatchCount;
  final int surplusCount;
  final int shrinkageCount;
  final int totalSurplusPaise;
  final int totalShrinkageLossPaise;
  final int netVariancePaise;
}

/// Complete cycle-count audit session paired with hydrated lines & totals.
class StockAuditSessionDetail {
  const StockAuditSessionDetail({
    required this.session,
    required this.lines,
    required this.summary,
  });

  final StockAuditSessionRow session;
  final List<StockAuditLineDetail> lines;
  final CycleCountSummary summary;

  StockAuditStatus get status => StockAuditStatus.fromDbValue(session.status);

  StockAuditScope get scope => StockAuditScope.fromDbValue(session.scopeType);
}

/// Result returned when scanning a barcode during an active cycle count.
class BarcodeIncrementResult {
  const BarcodeIncrementResult({
    required this.line,
    required this.product,
    required this.unit,
    required this.addedQty,
  });

  final StockAuditLineRow line;
  final ProductRow product;
  final ProductUnit unit;
  final int addedQty;
}

/// Result returned after atomically reconciling an audit session into inventory & P&L.
class CycleCountReconcileResult {
  const CycleCountReconcileResult({
    required this.session,
    required this.adjustedLineCount,
    required this.writeoffCount,
    required this.totalShrinkageLossPaise,
    required this.totalSurplusValuePaise,
    required this.netVariancePaise,
  });

  final StockAuditSessionRow session;
  final int adjustedLineCount;
  final int writeoffCount;
  final int totalShrinkageLossPaise;
  final int totalSurplusValuePaise;
  final int netVariancePaise;
}

/// Atomic SQLite repository for blind cycle-count audits, barcode/scale count
/// capture, batch conservation, and P&L shrinkage posting (`Phase 162`).
class StockAuditRepository {
  StockAuditRepository({
    required this.db,
    this.clock = const SystemClock(),
    this.eventLogRepository,
  });

  final AppDatabase db;
  final AppClock clock;
  final EventLogRepository? eventLogRepository;

  EventLogRepository get _eventLog =>
      eventLogRepository ?? EventLogRepository(db: db, clock: clock);

  static String formatAuditNo(int id) => 'CA-${1000 + id}';

  /// Computes signed integer-paise cost variance (`> 0` surplus, `< 0` loss).
  static int computeSignedVariancePaise({
    required int varianceQty,
    required int unitCostPaise,
    required ProductUnit unit,
  }) {
    if (varianceQty == 0 || unitCostPaise == 0) return 0;
    final absValue = lineTotalPaise(unitCostPaise, varianceQty.abs(), unit);
    return varianceQty < 0 ? -absValue : absValue;
  }

  /// Watches all cycle-count sessions ordered newest-first.
  Stream<List<StockAuditSessionRow>> watchSessions() {
    final query = db.select(db.stockAuditSessions)
      ..orderBy(<OrderingTerm Function($StockAuditSessionsTable)>[
        ($StockAuditSessionsTable t) => OrderingTerm.desc(t.id),
      ]);
    return query.watch();
  }

  /// Watches hydrated lines & summary for [sessionId].
  Stream<StockAuditSessionDetail?> watchSessionDetail(int sessionId) {
    return db
        .customSelect(
          'SELECT 1',
          readsFrom: <TableInfo<Table, Object?>>{
            db.stockAuditSessions,
            db.stockAuditLines,
            db.products,
          },
        )
        .watch()
        .asyncMap((_) => getSessionDetail(sessionId));
  }

  /// Loads hydrated lines & summary for [sessionId] once.
  Future<StockAuditSessionDetail?> getSessionDetail(int sessionId) async {
    final session = await (db.select(db.stockAuditSessions)
          ..where(($StockAuditSessionsTable t) => t.id.equals(sessionId)))
        .getSingleOrNull();
    if (session == null) return null;

    final rows = await db
        .customSelect(
          'SELECT l.*, p.stock_qty AS live_stock_qty, p.barcode, p.local_name '
          'FROM stock_audit_lines l '
          'INNER JOIN products p ON p.id = l.product_id '
          'WHERE l.session_id = ? '
          'ORDER BY (CASE WHEN l.counted_qty IS NULL THEN 0 ELSE 1 END) ASC, '
          'LOWER(l.product_name_snapshot) ASC, l.id ASC;',
          variables: <Variable<Object>>[Variable.withInt(sessionId)],
        )
        .get();

    final lineRows = <StockAuditLineRow>[];
    final details = <StockAuditLineDetail>[];
    for (final r in rows) {
      final line = StockAuditLineRow(
        id: r.read<int>('id'),
        sessionId: r.read<int>('session_id'),
        productId: r.read<int>('product_id'),
        productNameSnapshot: r.read<String>('product_name_snapshot'),
        unitSnapshot: r.read<String>('unit_snapshot'),
        unitCostPaiseSnapshot: r.read<int>('unit_cost_paise_snapshot'),
        expectedQty: r.read<int>('expected_qty'),
        countedQty: r.readNullable<int>('counted_qty'),
        varianceQty: r.read<int>('variance_qty'),
        signedVarianceValuePaise: r.read<int>('signed_variance_value_paise'),
        writeoffId: r.readNullable<int>('writeoff_id'),
        countedAt: r.readNullable<String>('counted_at'),
        updatedAt: r.read<String>('updated_at'),
      );
      lineRows.add(line);
      details.add(
        StockAuditLineDetail(
          line: line,
          unit: ProductUnit.fromDbValue(line.unitSnapshot),
          liveStockQty: r.read<int>('live_stock_qty'),
          barcode: r.readNullable<String>('barcode'),
          localName: r.readNullable<String>('local_name'),
        ),
      );
    }

    return StockAuditSessionDetail(
      session: session,
      lines: List<StockAuditLineDetail>.unmodifiable(details),
      summary: CycleCountSummary.fromLines(lineRows),
    );
  }

  /// Creates a new physical cycle-count session and snapshots matching active products.
  Future<StockAuditSessionDetail> createSession(
    CreateCycleCountInput input,
  ) async {
    final nowTs = clock.nowIsoTimestamp();
    final cleanAisle = _cleanOptional(input.aisleLabel);
    final cleanNotes = _cleanOptional(input.notes);
    final cleanQuery = input.nameQuery?.trim().toLowerCase() ?? '';
    final nonce = clock.now().microsecondsSinceEpoch;

    final sessionId = await db.transaction<int>(() async {
      final allActive = await (db.select(db.products)
            ..where(($ProductsTable t) => t.active.equals(true))
            ..orderBy(<OrderingTerm Function($ProductsTable)>[
              ($ProductsTable t) => OrderingTerm(expression: t.name.lower()),
            ]))
          .get();

      Iterable<ProductRow> selected = switch (input.scope) {
        StockAuditScope.allActive => allActive,
        StockAuditScope.lowStock => allActive.where(
            (ProductRow p) => p.stockQty <= p.lowStockQty,
          ),
        StockAuditScope.custom => () {
            if (input.productIds.isEmpty) {
              throw const ValidationFailure(
                'Select at least one product for a custom cycle count.',
              );
            }
            final wanted = input.productIds.toSet();
            return allActive.where((ProductRow p) => wanted.contains(p.id));
          }(),
      };

      if (cleanQuery.isNotEmpty) {
        selected = selected.where((ProductRow p) {
          final inName = p.name.toLowerCase().contains(cleanQuery);
          final inLocal =
              p.localName?.toLowerCase().contains(cleanQuery) ?? false;
          final inBarcode =
              p.barcode?.toLowerCase().contains(cleanQuery) ?? false;
          return inName || inLocal || inBarcode;
        });
      }

      final products = selected.toList(growable: false);
      if (products.isEmpty) {
        throw const ValidationFailure(
          'No active products match the selected cycle-count scope.',
        );
      }

      final insertedId = await db.into(db.stockAuditSessions).insert(
            StockAuditSessionsCompanion.insert(
              auditNo: 'TMP-CA-$nonce',
              aisleLabel: Value<String?>(cleanAisle),
              scopeType: input.scope.dbValue,
              blindMode: Value<bool>(input.blindMode),
              createdByStaffId: Value<int?>(input.createdByStaffId),
              createdByName: Value<String?>(input.createdByName),
              notes: Value<String?>(cleanNotes),
              createdAt: nowTs,
            ),
          );

      final auditNo = formatAuditNo(insertedId);
      await (db.update(db.stockAuditSessions)
            ..where(($StockAuditSessionsTable t) => t.id.equals(insertedId)))
          .write(StockAuditSessionsCompanion(auditNo: Value<String>(auditNo)));

      for (final product in products) {
        await db.into(db.stockAuditLines).insert(
              StockAuditLinesCompanion.insert(
                sessionId: insertedId,
                productId: product.id,
                productNameSnapshot: product.name,
                unitSnapshot: product.unit,
                unitCostPaiseSnapshot: product.costPaise ?? 0,
                expectedQty: product.stockQty,
                updatedAt: nowTs,
              ),
            );
      }

      await _eventLog.appendEvent(
        entityType: 'stock_audit',
        entityId: insertedId,
        eventType: 'stock_audit.created',
        payload: <String, Object?>{
          'auditNo': auditNo,
          'scope': input.scope.dbValue,
          'aisleLabel': cleanAisle,
          'blindMode': input.blindMode,
          'lineCount': products.length,
        },
      );

      return insertedId;
    });

    final detail = await getSessionDetail(sessionId);
    return detail!;
  }

  /// Records or updates the physical [countedQty] for one product line in [sessionId].
  Future<StockAuditLineRow> setLineCount({
    required int sessionId,
    required int productId,
    required int countedQty,
  }) async {
    if (countedQty < 0) {
      throw const ValidationFailure('Counted quantity cannot be negative.');
    }
    final nowTs = clock.nowIsoTimestamp();

    return db.transaction<StockAuditLineRow>(() async {
      final session = await _requireCountingSessionInTx(sessionId);
      final line = await (db.select(db.stockAuditLines)
            ..where(
              ($StockAuditLinesTable t) =>
                  t.sessionId.equals(session.id) &
                  t.productId.equals(productId),
            ))
          .getSingleOrNull();
      if (line == null) {
        throw StorageFailure(
          'Product #$productId is not in audit ${session.auditNo}.',
        );
      }

      final unit = ProductUnit.fromDbValue(line.unitSnapshot);
      final variance = countedQty - line.expectedQty;
      final variancePaise = computeSignedVariancePaise(
        varianceQty: variance,
        unitCostPaise: line.unitCostPaiseSnapshot,
        unit: unit,
      );

      await (db.update(db.stockAuditLines)
            ..where(($StockAuditLinesTable t) => t.id.equals(line.id)))
          .write(
        StockAuditLinesCompanion(
          countedQty: Value<int?>(countedQty),
          varianceQty: Value<int>(variance),
          signedVarianceValuePaise: Value<int>(variancePaise),
          countedAt: Value<String?>(nowTs),
          updatedAt: Value<String>(nowTs),
        ),
      );

      return (db.select(db.stockAuditLines)
            ..where(($StockAuditLinesTable t) => t.id.equals(line.id)))
          .getSingle();
    });
  }

  /// Resolves [rawBarcode] (`products.barcode`, `SP<id>`, or `SL<id>`) and increments
  /// the line's physical count inside [sessionId], inserting the product line if missing.
  Future<BarcodeIncrementResult> incrementByBarcode({
    required int sessionId,
    required String rawBarcode,
    int pieceIncrement = 1,
    int measuredIncrement = 1000,
  }) async {
    final trimmed = rawBarcode.trim();
    if (trimmed.isEmpty) {
      throw const ValidationFailure('Enter or scan a product barcode.');
    }
    if (pieceIncrement <= 0 || measuredIncrement <= 0) {
      throw const ValidationFailure('Scan increment must be greater than zero.');
    }
    final nowTs = clock.nowIsoTimestamp();

    return db.transaction<BarcodeIncrementResult>(() async {
      final session = await _requireCountingSessionInTx(sessionId);
      final product = await _resolveProductByBarcodeInTx(trimmed);
      if (product == null) {
        throw ValidationFailure('No active product matched "$trimmed".');
      }

      final unit = ProductUnit.fromDbValue(product.unit);
      final stepQty =
          unit == ProductUnit.piece ? pieceIncrement : measuredIncrement;

      final existingLine = await (db.select(db.stockAuditLines)
            ..where(
              ($StockAuditLinesTable t) =>
                  t.sessionId.equals(session.id) &
                  t.productId.equals(product.id),
            ))
          .getSingleOrNull();

      final int nextCounted;
      final int lineId;
      if (existingLine == null) {
        nextCounted = stepQty;
        final variance = nextCounted - product.stockQty;
        final variancePaise = computeSignedVariancePaise(
          varianceQty: variance,
          unitCostPaise: product.costPaise ?? 0,
          unit: unit,
        );
        lineId = await db.into(db.stockAuditLines).insert(
              StockAuditLinesCompanion.insert(
                sessionId: session.id,
                productId: product.id,
                productNameSnapshot: product.name,
                unitSnapshot: product.unit,
                unitCostPaiseSnapshot: product.costPaise ?? 0,
                expectedQty: product.stockQty,
                countedQty: Value<int?>(nextCounted),
                varianceQty: Value<int>(variance),
                signedVarianceValuePaise: Value<int>(variancePaise),
                countedAt: Value<String?>(nowTs),
                updatedAt: nowTs,
              ),
            );
      } else {
        nextCounted = (existingLine.countedQty ?? 0) + stepQty;
        final variance = nextCounted - existingLine.expectedQty;
        final variancePaise = computeSignedVariancePaise(
          varianceQty: variance,
          unitCostPaise: existingLine.unitCostPaiseSnapshot,
          unit: unit,
        );
        lineId = existingLine.id;
        await (db.update(db.stockAuditLines)
              ..where(($StockAuditLinesTable t) => t.id.equals(lineId)))
            .write(
          StockAuditLinesCompanion(
            countedQty: Value<int?>(nextCounted),
            varianceQty: Value<int>(variance),
            signedVarianceValuePaise: Value<int>(variancePaise),
            countedAt: Value<String?>(nowTs),
            updatedAt: Value<String>(nowTs),
          ),
        );
      }

      final updated = await (db.select(db.stockAuditLines)
            ..where(($StockAuditLinesTable t) => t.id.equals(lineId)))
          .getSingle();

      return BarcodeIncrementResult(
        line: updated,
        product: product,
        unit: unit,
        addedQty: stepQty,
      );
    });
  }

  /// Reveals blind expected stock & variances before PIN reconciliation.
  Future<StockAuditSessionRow> revealBlindSession(int sessionId) async {
    return db.transaction<StockAuditSessionRow>(() async {
      final session = await _requireCountingSessionInTx(sessionId);
      if (!session.blindMode) return session;
      await (db.update(db.stockAuditSessions)
            ..where(($StockAuditSessionsTable t) => t.id.equals(sessionId)))
          .write(const StockAuditSessionsCompanion(
        blindMode: Value<bool>(false),
      ));
      return (db.select(db.stockAuditSessions)
            ..where(($StockAuditSessionsTable t) => t.id.equals(sessionId)))
          .getSingle();
    });
  }

  /// Atomically reconciles counted quantities into `products.stock_qty`,
  /// `stock_movements`, `product_batches` (`cycle_adjust`), and P&L shrinkage
  /// `stock_writeoffs` inside a single SQLite transaction (`Phase 162`).
  Future<CycleCountReconcileResult> reconcileSession({
    required int sessionId,
    int? approvedByStaffId,
    String? approvedByName,
    String? approvalNote,
  }) async {
    final nowTs = clock.nowIsoTimestamp();
    final batchRepo = BatchRepository(db: db, clock: clock);
    final nonce = clock.now().microsecondsSinceEpoch;

    return db.transaction<CycleCountReconcileResult>(() async {
      final session = await _requireCountingSessionInTx(sessionId);
      final lines = await (db.select(db.stockAuditLines)
            ..where(($StockAuditLinesTable t) => t.sessionId.equals(session.id))
            ..orderBy(<OrderingTerm Function($StockAuditLinesTable)>[
              ($StockAuditLinesTable t) => OrderingTerm.asc(t.id),
            ]))
          .get();

      final countedLines =
          lines.where((StockAuditLineRow l) => l.countedQty != null).toList();
      if (countedLines.isEmpty) {
        throw const ValidationFailure(
          'Count at least one item before reconciling this audit.',
        );
      }

      var adjustedCount = 0;
      var writeoffCount = 0;
      var shrinkageLossTotal = 0;
      var surplusTotal = 0;

      for (final line in countedLines) {
        final product = await (db.select(db.products)
              ..where(($ProductsTable t) => t.id.equals(line.productId)))
            .getSingleOrNull();
        if (product == null) {
          throw StorageFailure('Product #${line.productId} was not found.');
        }

        final countedQty = line.countedQty!;
        final liveExpected = product.stockQty;
        final netDelta = countedQty - liveExpected;
        final unit = ProductUnit.fromDbValue(line.unitSnapshot);
        final costPaise =
            product.costPaise ?? line.unitCostPaiseSnapshot;
        final variancePaise = computeSignedVariancePaise(
          varianceQty: netDelta,
          unitCostPaise: costPaise,
          unit: unit,
        );

        int? linkedWriteoffId;

        if (netDelta != 0) {
          adjustedCount++;
          await (db.update(db.products)
                ..where(($ProductsTable t) => t.id.equals(product.id)))
              .write(ProductsCompanion(stockQty: Value<int>(countedQty)));

          await db.into(db.stockMovements).insert(
                StockMovementsCompanion.insert(
                  productId: product.id,
                  qtyChange: netDelta,
                  reason: 'adjustment',
                  createdAt: nowTs,
                ),
              );

          await batchRepo.syncStockDeltaInTx(
            productId: product.id,
            qtyDelta: netDelta,
            mrpPaise: product.pricePaise,
            costPaise: costPaise,
            allocationType: BatchAllocationType.cycleAdjust,
            note: 'Cycle count ${session.auditNo}',
            createdAt: nowTs,
          );

          if (netDelta < 0) {
            final lossQty = -netDelta;
            final lossPaise = -variancePaise;
            shrinkageLossTotal += lossPaise;
            writeoffCount++;

            final writeoffId = await db.into(db.stockWriteoffs).insert(
                  StockWriteoffsCompanion.insert(
                    writeoffNo: 'TMP-CAWO-$nonce-${line.id}',
                    productId: product.id,
                    reasonCode: WriteoffReasonCode.shrinkage.dbValue,
                    qty: lossQty,
                    unitCostPaise: costPaise,
                    costImpactPaise: lossPaise,
                    netLossPaise: lossPaise,
                    notes: Value<String?>(
                      'Cycle count ${session.auditNo}'
                      '${session.aisleLabel != null ? ' (${session.aisleLabel})' : ''}',
                    ),
                    createdAt: nowTs,
                  ),
                );
            final writeoffNo = WriteoffRepository.formatWriteoffNo(
              writeoffId,
              reasonCode: WriteoffReasonCode.shrinkage,
            );
            await (db.update(db.stockWriteoffs)
                  ..where(($StockWriteoffsTable t) => t.id.equals(writeoffId)))
                .write(
              StockWriteoffsCompanion(
                writeoffNo: Value<String>(writeoffNo),
              ),
            );
            linkedWriteoffId = writeoffId;
          } else {
            surplusTotal += variancePaise;
          }
        }

        await (db.update(db.stockAuditLines)
              ..where(($StockAuditLinesTable t) => t.id.equals(line.id)))
            .write(
          StockAuditLinesCompanion(
            unitCostPaiseSnapshot: Value<int>(costPaise),
            expectedQty: Value<int>(liveExpected),
            varianceQty: Value<int>(netDelta),
            signedVarianceValuePaise: Value<int>(variancePaise),
            writeoffId: Value<int?>(linkedWriteoffId),
            updatedAt: Value<String>(nowTs),
          ),
        );
      }

      final cleanNote = _cleanOptional(approvalNote);
      await (db.update(db.stockAuditSessions)
            ..where(($StockAuditSessionsTable t) => t.id.equals(session.id)))
          .write(
        StockAuditSessionsCompanion(
          blindMode: const Value<bool>(false),
          status: Value<String>(StockAuditStatus.reconciled.dbValue),
          approvedByStaffId: Value<int?>(approvedByStaffId),
          approvedByName: Value<String?>(_cleanOptional(approvedByName)),
          notes: cleanNote != null
              ? Value<String?>(cleanNote)
              : const Value<String?>.absent(),
          reconciledAt: Value<String?>(nowTs),
        ),
      );

      final updatedSession = await (db.select(db.stockAuditSessions)
            ..where(($StockAuditSessionsTable t) => t.id.equals(session.id)))
          .getSingle();

      await _eventLog.appendEvent(
        entityType: 'stock_audit',
        entityId: session.id,
        eventType: 'stock_audit.reconciled',
        payload: <String, Object?>{
          'auditNo': session.auditNo,
          'adjustedLineCount': adjustedCount,
          'writeoffCount': writeoffCount,
          'totalShrinkageLossPaise': shrinkageLossTotal,
          'totalSurplusValuePaise': surplusTotal,
          'approvedByStaffId': approvedByStaffId,
          'approvedByName': approvedByName,
        },
      );

      return CycleCountReconcileResult(
        session: updatedSession,
        adjustedLineCount: adjustedCount,
        writeoffCount: writeoffCount,
        totalShrinkageLossPaise: shrinkageLossTotal,
        totalSurplusValuePaise: surplusTotal,
        netVariancePaise: surplusTotal - shrinkageLossTotal,
      );
    });
  }

  /// Marks an un-reconciled session cancelled without touching stock or P&L.
  Future<StockAuditSessionRow> cancelSession(int sessionId) async {
    return db.transaction<StockAuditSessionRow>(() async {
      await _requireCountingSessionInTx(sessionId);
      await (db.update(db.stockAuditSessions)
            ..where(($StockAuditSessionsTable t) => t.id.equals(sessionId)))
          .write(
        StockAuditSessionsCompanion(
          status: Value<String>(StockAuditStatus.cancelled.dbValue),
        ),
      );
      return (db.select(db.stockAuditSessions)
            ..where(($StockAuditSessionsTable t) => t.id.equals(sessionId)))
          .getSingle();
    });
  }

  Future<StockAuditSessionRow> _requireCountingSessionInTx(
    int sessionId,
  ) async {
    final session = await (db.select(db.stockAuditSessions)
          ..where(($StockAuditSessionsTable t) => t.id.equals(sessionId)))
        .getSingleOrNull();
    if (session == null) {
      throw StorageFailure('Stock audit session #$sessionId was not found.');
    }
    final status = StockAuditStatus.fromDbValue(session.status);
    if (status != StockAuditStatus.counting) {
      throw ValidationFailure(
        'Audit ${session.auditNo} is already ${status.displayLabel.toLowerCase()}.',
      );
    }
    return session;
  }

  Future<ProductRow?> _resolveProductByBarcodeInTx(String trimmed) async {
    final byBarcode = await (db.select(db.products)
          ..where(
            ($ProductsTable t) =>
                t.active.equals(true) & t.barcode.equals(trimmed),
          )
          ..limit(1))
        .getSingleOrNull();
    if (byBarcode != null) return byBarcode;

    final parsed = BarcodeParser.parse(trimmed);
    switch (parsed) {
      case ShopPackBarcode(:final productId):
        return (db.select(db.products)
              ..where(
                ($ProductsTable t) =>
                    t.active.equals(true) & t.id.equals(productId),
              ))
            .getSingleOrNull();
      case WeighedLabelBarcode(:final labelId):
        final label = await (db.select(db.labels)
              ..where(($LabelsTable t) => t.id.equals(labelId)))
            .getSingleOrNull();
        if (label == null) return null;
        return (db.select(db.products)
              ..where(
                ($ProductsTable t) =>
                    t.active.equals(true) & t.id.equals(label.productId),
              ))
            .getSingleOrNull();
      case ManufacturerBarcode(:final code):
        return (db.select(db.products)
              ..where(
                ($ProductsTable t) =>
                    t.active.equals(true) & t.barcode.equals(code),
              )
              ..limit(1))
            .getSingleOrNull();
    }
  }

  static String? _cleanOptional(String? raw) {
    final trimmed = raw?.trim();
    if (trimmed == null || trimmed.isEmpty) return null;
    return trimmed;
  }
}
