// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:convert';

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/sync/hlc.dart';
import 'package:billbench/core/sync/uuid_v7.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/database/migrations.dart';
import 'package:billbench/data/database/tables/branch_tables.dart';
import 'package:billbench/data/repositories/event_log_repository.dart';
import 'package:billbench/domain/inventory/stock_transfer_calculator.dart';
import 'package:billbench/domain/sync/branch_namespace.dart';
import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Shared Riverpod provider for atomic two-phase inter-branch stock transfers.
final stockTransferRepositoryProvider = Provider<StockTransferRepository>((
  Ref ref,
) {
  return StockTransferRepository(
    db: ref.watch(appDatabaseProvider),
    clock: ref.watch(appClockProvider),
    hlc: ref.watch(hlcClockProvider),
  );
});

/// Hydrated view of a branch stock transfer voucher and its SKU lines (`Phase 174`).
class StockTransferVoucherDetail {
  const StockTransferVoucherDetail({
    required this.voucher,
    required this.sourceBranch,
    required this.destBranch,
    required this.lines,
  });

  final StockTransferVoucherRow voucher;
  final BranchRow sourceBranch;
  final BranchRow destBranch;
  final List<StockTransferLineRow> lines;

  StockTransferStatus get status =>
      StockTransferStatus.fromDbValue(voucher.status);

  int get totalDispatchedQty => lines.fold<int>(
        0,
        (int sum, StockTransferLineRow l) => sum + l.dispatchedQty,
      );

  int get totalReceivedQty => lines.fold<int>(
        0,
        (int sum, StockTransferLineRow l) => sum + l.receivedQty,
      );

  int get totalReturnedQty => lines.fold<int>(
        0,
        (int sum, StockTransferLineRow l) => sum + l.returnedQty,
      );

  int get totalInTransitQty => lines.fold<int>(
        0,
        (int sum, StockTransferLineRow l) =>
            sum + (l.dispatchedQty - l.receivedQty - l.returnedQty),
      );
}

/// Branch inventory balance paired with catalog SKU metadata (`Phase 174`).
class BranchProductStockItem {
  const BranchProductStockItem({
    required this.product,
    required this.branchId,
    required this.branchStockQty,
    required this.inTransitIncomingQty,
  });

  final ProductRow product;
  final int branchId;
  final int branchStockQty;
  final int inTransitIncomingQty;
}

/// Atomic SQLite repository implementing two-phase inter-branch stock
/// transfers (`dispatched -> partially_received / received / cancelled`) with
/// strict integer-unit conservation (`Phase 174`).
class StockTransferRepository {
  StockTransferRepository({
    required this.db,
    this.clock = const SystemClock(),
    this.hlc,
    UuidV7Generator? uuidGenerator,
  }) : _uuidGenerator = uuidGenerator ?? UuidV7Generator();

  final AppDatabase db;
  final AppClock clock;
  final HybridLogicalClock? hlc;
  final UuidV7Generator _uuidGenerator;

  /// Lists active and inactive registered shop branches ordered by ID.
  Future<List<BranchRow>> listBranches({bool activeOnly = true}) {
    final q = db.select(db.branches);
    if (activeOnly) {
      q.where(($BranchesTable b) => b.status.equals(BranchStatus.active.dbValue));
    }
    q.orderBy(<OrderingTerm Function($BranchesTable)>[
      ($BranchesTable b) => OrderingTerm.asc(b.id),
    ]);
    return q.get();
  }

  /// Reactive stream of branches.
  Stream<List<BranchRow>> watchBranches({bool activeOnly = true}) {
    final q = db.select(db.branches);
    if (activeOnly) {
      q.where(($BranchesTable b) => b.status.equals(BranchStatus.active.dbValue));
    }
    q.orderBy(<OrderingTerm Function($BranchesTable)>[
      ($BranchesTable b) => OrderingTerm.asc(b.id),
    ]);
    return q.watch();
  }

  /// Reads current stock balance for [productId] at [branchId].
  Future<int> branchStockQty({
    required int branchId,
    required int productId,
  }) async {
    final row = await (db.select(db.branchStockBalances)
          ..where(
            ($BranchStockBalancesTable t) =>
                t.branchId.equals(branchId) & t.productId.equals(productId),
          ))
        .getSingleOrNull();
    if (row != null) return row.stockQty;
    if (branchId == BranchNamespace.defaultBranchId) {
      final prod = await (db.select(db.products)
            ..where(($ProductsTable p) => p.id.equals(productId)))
          .getSingleOrNull();
      return prod?.stockQty ?? 0;
    }
    return 0;
  }

  /// Reads total currently unreceived/unreturned in-transit quantity for [productId].
  Future<int> inTransitQtyForProduct({
    required int productId,
    int? sourceBranchId,
    int? destBranchId,
  }) async {
    final conditions = <String>[
      'l.product_id = ?',
      "v.status IN ('dispatched','partially_received')",
    ];
    final vars = <Variable<Object>>[Variable.withInt(productId)];
    if (sourceBranchId != null) {
      conditions.add('v.source_branch_id = ?');
      vars.add(Variable.withInt(sourceBranchId));
    }
    if (destBranchId != null) {
      conditions.add('v.dest_branch_id = ?');
      vars.add(Variable.withInt(destBranchId));
    }

    final row = await db
        .customSelect(
          'SELECT COALESCE(SUM(l.dispatched_qty - l.received_qty - l.returned_qty), 0) AS qty '
          'FROM stock_transfer_lines l '
          'INNER JOIN stock_transfer_vouchers v ON v.id = l.voucher_id '
          'WHERE ${conditions.join(' AND ')};',
          variables: vars,
          readsFrom: <TableInfo<Table, Object?>>{
            db.stockTransferVouchers,
            db.stockTransferLines,
          },
        )
        .getSingle();
    return row.read<int>('qty');
  }

  /// Phase 1: Atomically deducts stock from [sourceBranchId] and moves units
  /// into an open `dispatched` voucher bound for [destBranchId].
  Future<StockTransferVoucherDetail> dispatchTransfer({
    required int sourceBranchId,
    required int destBranchId,
    required List<StockTransferLineRequest> lines,
    String? voucherNo,
    String? note,
    int? dispatchedByStaffId,
    bool allowNegativeSourceStock = false,
  }) async {
    return db.transaction<StockTransferVoucherDetail>(() async {
      await AppDatabaseMigrations.ensureStockTransferSchema(db);

      final sourceBranch = await _requireActiveBranch(
        sourceBranchId,
        roleLabel: 'source',
      );
      final destBranch = await _requireActiveBranch(
        destBranchId,
        roleLabel: 'destination',
      );

      final productMap = <int, ProductRow>{};
      final availableMap = <int, int>{};
      for (final req in lines) {
        final product = await (db.select(db.products)
              ..where(($ProductsTable p) => p.id.equals(req.productId)))
            .getSingleOrNull();
        if (product == null) {
          throw StorageFailure('Product #${req.productId} was not found.');
        }
        productMap[req.productId] = product;
        availableMap[req.productId] = await branchStockQty(
          branchId: sourceBranchId,
          productId: req.productId,
        );
      }

      final normalizedLines = StockTransferCalculator.normalizeDispatchLines(
        sourceBranchId: sourceBranchId,
        destBranchId: destBranchId,
        lines: lines,
        availableSourceStockByProduct:
            allowNegativeSourceStock ? null : availableMap,
      );

      final nowIso = clock.nowIsoTimestamp();
      final effectiveVoucherNo = (voucherNo != null && voucherNo.trim().isNotEmpty)
          ? voucherNo.trim()
          : await _nextVoucherNo(sourceBranch.branchCode);

      final voucherId = await db.into(db.stockTransferVouchers).insert(
            StockTransferVouchersCompanion.insert(
              voucherNo: effectiveVoucherNo,
              sourceBranchId: sourceBranchId,
              destBranchId: destBranchId,
              status: Value<String>(StockTransferStatus.dispatched.dbValue),
              note: Value<String?>(note?.trim().isEmpty == true ? null : note?.trim()),
              dispatchedByStaffId: Value<int?>(dispatchedByStaffId),
              dispatchedAt: nowIso,
              updatedAt: nowIso,
            ),
          );

      for (final req in normalizedLines) {
        final product = productMap[req.productId]!;
        await db.into(db.stockTransferLines).insert(
              StockTransferLinesCompanion.insert(
                voucherId: voucherId,
                productId: req.productId,
                nameSnapshot: product.name,
                unitSnapshot: product.unit,
                dispatchedQty: req.qty,
                unitCostPaiseSnapshot: Value<int>(product.costPaise ?? 0),
              ),
            );

        await _adjustBranchStockInTx(
          branchId: sourceBranchId,
          productId: req.productId,
          qtyDelta: -req.qty,
          nowIso: nowIso,
        );

        await db.into(db.stockMovements).insert(
              StockMovementsCompanion.insert(
                branchId: Value<int>(sourceBranchId),
                productId: req.productId,
                qtyChange: -req.qty,
                reason: 'adjustment',
                createdAt: nowIso,
              ),
            );
      }

      await _appendTransferEventInTx(
        branch: sourceBranch,
        voucherId: voucherId,
        eventType: 'stock_transfer.dispatched',
        payload: <String, Object?>{
          'voucherNo': effectiveVoucherNo,
          'sourceBranchId': sourceBranchId,
          'destBranchId': destBranchId,
          'lines': normalizedLines
              .map(
                (StockTransferLineRequest l) => <String, Object?>{
                  'productId': l.productId,
                  'qty': l.qty,
                },
              )
              .toList(growable: false),
        },
        createdAt: nowIso,
      );

      return _loadVoucherDetailInTx(
        voucherId,
        sourceBranch: sourceBranch,
        destBranch: destBranch,
      );
    });
  }

  /// Phase 2A: Atomically confirms receipt of partial or full quantities at
  /// `destBranchId`, transitioning voucher status cleanly and crediting destination stock.
  Future<StockTransferVoucherDetail> receiveTransferLines({
    required int voucherId,
    required Map<int, int> receivedQuantitiesByProduct,
    int? receivedByStaffId,
    String? note,
  }) async {
    return db.transaction<StockTransferVoucherDetail>(() async {
      await AppDatabaseMigrations.ensureStockTransferSchema(db);

      final voucher = await (db.select(db.stockTransferVouchers)
            ..where(($StockTransferVouchersTable t) => t.id.equals(voucherId)))
          .getSingleOrNull();
      if (voucher == null) {
        throw StorageFailure('Stock transfer voucher #$voucherId not found.');
      }

      final lineRows = await (db.select(db.stockTransferLines)
            ..where(
              ($StockTransferLinesTable l) => l.voucherId.equals(voucherId),
            )
            ..orderBy(<OrderingTerm Function($StockTransferLinesTable)>[
              ($StockTransferLinesTable l) => OrderingTerm.asc(l.id),
            ]))
          .get();

      final plan = StockTransferCalculator.planReceipt(
        currentStatus: StockTransferStatus.fromDbValue(voucher.status),
        currentLines: lineRows
            .map(
              (StockTransferLineRow r) => StockTransferLineSnapshot(
                productId: r.productId,
                dispatchedQty: r.dispatchedQty,
                receivedQty: r.receivedQty,
                returnedQty: r.returnedQty,
              ),
            )
            .toList(growable: false),
        receiveQuantitiesByProduct: receivedQuantitiesByProduct,
      );

      final nowIso = clock.nowIsoTimestamp();
      final rowByProduct = <int, StockTransferLineRow>{
        for (final r in lineRows) r.productId: r,
      };

      for (final updated in plan.updatedLines) {
        final delta = plan.receivedDeltasByProduct[updated.productId] ?? 0;
        if (delta <= 0) continue;

        final existingLine = rowByProduct[updated.productId]!;
        await (db.update(db.stockTransferLines)
              ..where(($StockTransferLinesTable l) => l.id.equals(existingLine.id)))
            .write(
          StockTransferLinesCompanion(
            receivedQty: Value<int>(updated.receivedQty),
          ),
        );

        await _adjustBranchStockInTx(
          branchId: voucher.destBranchId,
          productId: updated.productId,
          qtyDelta: delta,
          nowIso: nowIso,
        );

        await db.into(db.stockMovements).insert(
              StockMovementsCompanion.insert(
                branchId: Value<int>(voucher.destBranchId),
                productId: updated.productId,
                qtyChange: delta,
                reason: 'adjustment',
                createdAt: nowIso,
              ),
            );
      }

      await (db.update(db.stockTransferVouchers)
            ..where(($StockTransferVouchersTable v) => v.id.equals(voucherId)))
          .write(
        StockTransferVouchersCompanion(
          status: Value<String>(plan.nextStatus.dbValue),
          receivedByStaffId: Value<int?>(
            receivedByStaffId ?? voucher.receivedByStaffId,
          ),
          note: note != null && note.trim().isNotEmpty
              ? Value<String?>(note.trim())
              : const Value<String?>.absent(),
          closedAt: plan.nextStatus == StockTransferStatus.received
              ? Value<String?>(nowIso)
              : const Value<String?>.absent(),
          updatedAt: Value<String>(nowIso),
        ),
      );

      final destBranch = await (db.select(db.branches)
            ..where(($BranchesTable b) => b.id.equals(voucher.destBranchId)))
          .getSingle();

      await _appendTransferEventInTx(
        branch: destBranch,
        voucherId: voucherId,
        eventType: 'stock_transfer.received',
        payload: <String, Object?>{
          'voucherNo': voucher.voucherNo,
          'status': plan.nextStatus.dbValue,
          'receivedDeltas': plan.receivedDeltasByProduct.map(
            (int k, int v) => MapEntry<String, int>(k.toString(), v),
          ),
        },
        createdAt: nowIso,
      );

      return _loadVoucherDetailInTx(voucherId);
    });
  }

  /// Phase 2B: Atomically cancels any remaining in-transit quantities on an open
  /// or partially received voucher, returning unreceived units to `sourceBranchId`
  /// while leaving previously received units untouched at `destBranchId`.
  Future<StockTransferVoucherDetail> cancelRemainingTransfer({
    required int voucherId,
    String? reason,
  }) async {
    return db.transaction<StockTransferVoucherDetail>(() async {
      await AppDatabaseMigrations.ensureStockTransferSchema(db);

      final voucher = await (db.select(db.stockTransferVouchers)
            ..where(($StockTransferVouchersTable t) => t.id.equals(voucherId)))
          .getSingleOrNull();
      if (voucher == null) {
        throw StorageFailure('Stock transfer voucher #$voucherId not found.');
      }

      final lineRows = await (db.select(db.stockTransferLines)
            ..where(
              ($StockTransferLinesTable l) => l.voucherId.equals(voucherId),
            )
            ..orderBy(<OrderingTerm Function($StockTransferLinesTable)>[
              ($StockTransferLinesTable l) => OrderingTerm.asc(l.id),
            ]))
          .get();

      final plan = StockTransferCalculator.planCancelRemaining(
        currentStatus: StockTransferStatus.fromDbValue(voucher.status),
        currentLines: lineRows
            .map(
              (StockTransferLineRow r) => StockTransferLineSnapshot(
                productId: r.productId,
                dispatchedQty: r.dispatchedQty,
                receivedQty: r.receivedQty,
                returnedQty: r.returnedQty,
              ),
            )
            .toList(growable: false),
      );

      final nowIso = clock.nowIsoTimestamp();
      final rowByProduct = <int, StockTransferLineRow>{
        for (final r in lineRows) r.productId: r,
      };

      for (final updated in plan.updatedLines) {
        final returnedDelta =
            plan.returnedDeltasByProduct[updated.productId] ?? 0;
        if (returnedDelta <= 0) continue;

        final existingLine = rowByProduct[updated.productId]!;
        await (db.update(db.stockTransferLines)
              ..where(($StockTransferLinesTable l) => l.id.equals(existingLine.id)))
            .write(
          StockTransferLinesCompanion(
            returnedQty: Value<int>(updated.returnedQty),
          ),
        );

        await _adjustBranchStockInTx(
          branchId: voucher.sourceBranchId,
          productId: updated.productId,
          qtyDelta: returnedDelta,
          nowIso: nowIso,
        );

        await db.into(db.stockMovements).insert(
              StockMovementsCompanion.insert(
                branchId: Value<int>(voucher.sourceBranchId),
                productId: updated.productId,
                qtyChange: returnedDelta,
                reason: 'adjustment',
                createdAt: nowIso,
              ),
            );
      }

      final updatedNote = (reason != null && reason.trim().isNotEmpty)
          ? (voucher.note == null || voucher.note!.isEmpty
              ? reason.trim()
              : '${voucher.note} | Cancelled: ${reason.trim()}')
          : voucher.note;

      await (db.update(db.stockTransferVouchers)
            ..where(($StockTransferVouchersTable v) => v.id.equals(voucherId)))
          .write(
        StockTransferVouchersCompanion(
          status: Value<String>(StockTransferStatus.cancelled.dbValue),
          note: Value<String?>(updatedNote),
          closedAt: Value<String?>(nowIso),
          updatedAt: Value<String>(nowIso),
        ),
      );

      final sourceBranch = await (db.select(db.branches)
            ..where(($BranchesTable b) => b.id.equals(voucher.sourceBranchId)))
          .getSingle();

      await _appendTransferEventInTx(
        branch: sourceBranch,
        voucherId: voucherId,
        eventType: 'stock_transfer.cancelled',
        payload: <String, Object?>{
          'voucherNo': voucher.voucherNo,
          'returnedToSourceDeltas': plan.returnedDeltasByProduct.map(
            (int k, int v) => MapEntry<String, int>(k.toString(), v),
          ),
        },
        createdAt: nowIso,
      );

      return _loadVoucherDetailInTx(voucherId);
    });
  }

  /// Verifies conservation `source.qty + in_transit.qty + dest.qty == expectedTotalQty`.
  Future<BranchInventoryConservationAudit> auditProductConservation({
    required int productId,
    required int sourceBranchId,
    required int destBranchId,
    required int expectedTotalQty,
  }) async {
    final sourceQty = await branchStockQty(
      branchId: sourceBranchId,
      productId: productId,
    );
    final destQty = await branchStockQty(
      branchId: destBranchId,
      productId: productId,
    );
    final inTransit = await inTransitQtyForProduct(
      productId: productId,
      sourceBranchId: sourceBranchId,
      destBranchId: destBranchId,
    );
    return StockTransferCalculator.verifyConservation(
      productId: productId,
      sourceQty: sourceQty,
      inTransitQty: inTransit,
      destQty: destQty,
      expectedTotalQty: expectedTotalQty,
    );
  }

  /// Fetches full voucher details with source/destination branches and line items.
  Future<StockTransferVoucherDetail> getVoucherDetail(int voucherId) =>
      _loadVoucherDetailInTx(voucherId);

  /// Reactive stream of transfer vouchers filtered optionally by [branchId] or [status].
  Stream<List<StockTransferVoucherDetail>> watchVouchers({
    int? branchId,
    StockTransferStatus? status,
  }) {
    final query = db.select(db.stockTransferVouchers);
    if (branchId != null) {
      query.where(
        ($StockTransferVouchersTable v) =>
            v.sourceBranchId.equals(branchId) | v.destBranchId.equals(branchId),
      );
    }
    if (status != null) {
      query.where(
        ($StockTransferVouchersTable v) => v.status.equals(status.dbValue),
      );
    }
    query.orderBy(<OrderingTerm Function($StockTransferVouchersTable)>[
      ($StockTransferVouchersTable v) => OrderingTerm.desc(v.id),
    ]);

    return query.watch().asyncMap((List<StockTransferVoucherRow> vouchers) async {
      if (vouchers.isEmpty) return const <StockTransferVoucherDetail>[];
      final branches = await db.select(db.branches).get();
      final branchById = <int, BranchRow>{
        for (final b in branches) b.id: b,
      };
      final voucherIds =
          vouchers.map((StockTransferVoucherRow v) => v.id).toList();
      final lines = await (db.select(db.stockTransferLines)
            ..where(($StockTransferLinesTable l) => l.voucherId.isIn(voucherIds))
            ..orderBy(<OrderingTerm Function($StockTransferLinesTable)>[
              ($StockTransferLinesTable l) => OrderingTerm.asc(l.id),
            ]))
          .get();
      final linesByVoucher = <int, List<StockTransferLineRow>>{};
      for (final line in lines) {
        linesByVoucher
            .putIfAbsent(line.voucherId, () => <StockTransferLineRow>[])
            .add(line);
      }
      return vouchers
          .map(
            (StockTransferVoucherRow v) => StockTransferVoucherDetail(
              voucher: v,
              sourceBranch: branchById[v.sourceBranchId]!,
              destBranch: branchById[v.destBranchId]!,
              lines: List<StockTransferLineRow>.unmodifiable(
                linesByVoucher[v.id] ?? const <StockTransferLineRow>[],
              ),
            ),
          )
          .toList(growable: false);
    });
  }

  Future<StockTransferVoucherDetail> _loadVoucherDetailInTx(
    int voucherId, {
    BranchRow? sourceBranch,
    BranchRow? destBranch,
  }) async {
    final voucher = await (db.select(db.stockTransferVouchers)
          ..where(($StockTransferVouchersTable v) => v.id.equals(voucherId)))
        .getSingle();
    final resolvedSource = sourceBranch ??
        await (db.select(db.branches)
              ..where(($BranchesTable b) => b.id.equals(voucher.sourceBranchId)))
            .getSingle();
    final resolvedDest = destBranch ??
        await (db.select(db.branches)
              ..where(($BranchesTable b) => b.id.equals(voucher.destBranchId)))
            .getSingle();
    final lines = await (db.select(db.stockTransferLines)
          ..where(($StockTransferLinesTable l) => l.voucherId.equals(voucherId))
          ..orderBy(<OrderingTerm Function($StockTransferLinesTable)>[
            ($StockTransferLinesTable l) => OrderingTerm.asc(l.id),
          ]))
        .get();
    return StockTransferVoucherDetail(
      voucher: voucher,
      sourceBranch: resolvedSource,
      destBranch: resolvedDest,
      lines: List<StockTransferLineRow>.unmodifiable(lines),
    );
  }

  Future<BranchRow> _requireActiveBranch(
    int branchId, {
    required String roleLabel,
  }) async {
    final row = await (db.select(db.branches)
          ..where(($BranchesTable b) => b.id.equals(branchId)))
        .getSingleOrNull();
    if (row == null) {
      throw StorageFailure('Transfer $roleLabel branch #$branchId was not found.');
    }
    if (row.status != BranchStatus.active.dbValue) {
      throw ValidationFailure(
        'Transfer $roleLabel branch ${row.branchCode} is inactive.',
      );
    }
    return row;
  }

  Future<String> _nextVoucherNo(String sourceCode) async {
    final countRow = await db
        .customSelect('SELECT COALESCE(MAX(id), 0) AS max_id FROM stock_transfer_vouchers;')
        .getSingle();
    final nextSeq = countRow.read<int>('max_id') + 1;
    final cleanCode = BranchNamespace.normalizeBranchCode(sourceCode);
    return 'ST-$cleanCode-${nextSeq.toString().padLeft(4, '0')}';
  }

  Future<void> _adjustBranchStockInTx({
    required int branchId,
    required int productId,
    required int qtyDelta,
    required String nowIso,
  }) async {
    final existing = await (db.select(db.branchStockBalances)
          ..where(
            ($BranchStockBalancesTable t) =>
                t.branchId.equals(branchId) & t.productId.equals(productId),
          ))
        .getSingleOrNull();
    final int nextQty;
    if (existing != null) {
      nextQty = existing.stockQty + qtyDelta;
      await (db.update(db.branchStockBalances)
            ..where(($BranchStockBalancesTable t) => t.id.equals(existing.id)))
          .write(
        BranchStockBalancesCompanion(
          stockQty: Value<int>(nextQty),
          updatedAt: Value<String>(nowIso),
        ),
      );
    } else {
      var initialQty = 0;
      var lowStockQty = 0;
      if (branchId == BranchNamespace.defaultBranchId) {
        final product = await (db.select(db.products)
              ..where(($ProductsTable p) => p.id.equals(productId)))
            .getSingleOrNull();
        initialQty = product?.stockQty ?? 0;
        lowStockQty = product?.lowStockQty ?? 0;
      }
      nextQty = initialQty + qtyDelta;
      await db.into(db.branchStockBalances).insert(
            BranchStockBalancesCompanion.insert(
              branchId: branchId,
              productId: productId,
              stockQty: Value<int>(nextQty),
              lowStockQty: Value<int>(lowStockQty),
              updatedAt: nowIso,
            ),
          );
    }

    if (branchId == BranchNamespace.defaultBranchId) {
      await (db.update(db.products)
            ..where(($ProductsTable p) => p.id.equals(productId)))
          .write(ProductsCompanion(stockQty: Value<int>(nextQty)));
    }
  }

  Future<void> _appendTransferEventInTx({
    required BranchRow branch,
    required int voucherId,
    required String eventType,
    required Map<String, Object?> payload,
    required String createdAt,
  }) async {
    final nodeId = BranchNamespace.formatNodeId(
      storeUid: branch.storeUid,
      branchId: branch.id,
      branchCode: branch.branchCode,
      rawNodeId: 'counter-local',
    );
    final clockSource = hlc ??
        HybridLogicalClock(
          nodeId: nodeId,
          wallClockMs: () => clock.now().toUtc().millisecondsSinceEpoch,
        );
    final stamped = clockSource.send();
    await db.into(db.eventLog).insert(
          EventLogCompanion.insert(
            branchId: Value<int>(branch.id),
            eventId: _uuidGenerator.next(),
            entityType: 'stock_transfer',
            entityId: voucherId,
            eventType: eventType,
            hlcPhysicalMs: stamped.physicalMs,
            hlcLogical: stamped.logicalCounter,
            nodeId: nodeId,
            payloadJson: jsonEncode(payload),
            createdAt: createdAt,
          ),
        );
  }
}
