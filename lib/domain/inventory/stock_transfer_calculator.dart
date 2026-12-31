// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/data/database/tables/branch_tables.dart';

/// Requested SKU quantity to move between branches (`Phase 174`).
class StockTransferLineRequest {
  const StockTransferLineRequest({
    required this.productId,
    required this.qty,
  });

  final int productId;
  final int qty;
}

/// Immutable per-SKU balance state within an inter-branch transfer voucher (`Phase 174`).
class StockTransferLineSnapshot {
  const StockTransferLineSnapshot({
    required this.productId,
    required this.dispatchedQty,
    required this.receivedQty,
    required this.returnedQty,
  });

  final int productId;
  final int dispatchedQty;
  final int receivedQty;
  final int returnedQty;

  /// Stock currently in transit between source and destination branches.
  int get inTransitQty => dispatchedQty - receivedQty - returnedQty;
}

/// Validated state transitions produced when receiving partial or full units
/// of an active inter-branch transfer voucher (`Phase 174`).
class StockTransferReceivePlan {
  const StockTransferReceivePlan({
    required this.receivedDeltasByProduct,
    required this.updatedLines,
    required this.nextStatus,
    required this.totalNewlyReceivedQty,
    required this.remainingInTransitQty,
  });

  final Map<int, int> receivedDeltasByProduct;
  final List<StockTransferLineSnapshot> updatedLines;
  final StockTransferStatus nextStatus;
  final int totalNewlyReceivedQty;
  final int remainingInTransitQty;
}

/// Validated state transitions produced when cancelling remaining unreceived
/// in-transit quantities and returning them to the source branch (`Phase 174`).
class StockTransferCancelPlan {
  const StockTransferCancelPlan({
    required this.returnedDeltasByProduct,
    required this.updatedLines,
    required this.totalReturnedToSourceQty,
  });

  final Map<int, int> returnedDeltasByProduct;
  final List<StockTransferLineSnapshot> updatedLines;
  final int totalReturnedToSourceQty;
}

/// Provable conservation proof for one SKU across branches + in-transit state.
class BranchInventoryConservationAudit {
  const BranchInventoryConservationAudit({
    required this.productId,
    required this.sourceQty,
    required this.inTransitQty,
    required this.destQty,
    required this.expectedTotalQty,
  });

  final int productId;
  final int sourceQty;
  final int inTransitQty;
  final int destQty;
  final int expectedTotalQty;

  int get actualTotalQty => sourceQty + inTransitQty + destQty;
  bool get isConserved => actualTotalQty == expectedTotalQty;
}

/// Pure-Dart state machine & integer conservation calculator for two-phase
/// inter-branch stock transfers (`Phase 174`).
abstract final class StockTransferCalculator {
  /// Validates dispatch line requests, collapsing duplicate SKU rows cleanly
  /// and rejecting non-positive quantities or same-branch transfers.
  static List<StockTransferLineRequest> normalizeDispatchLines({
    required int sourceBranchId,
    required int destBranchId,
    required List<StockTransferLineRequest> lines,
    Map<int, int>? availableSourceStockByProduct,
  }) {
    if (sourceBranchId < 1 || destBranchId < 1) {
      throw const ValidationFailure(
        'Source and destination branch IDs must be >= 1.',
      );
    }
    if (sourceBranchId == destBranchId) {
      throw const ValidationFailure(
        'Source and destination branches must be different.',
      );
    }
    if (lines.isEmpty) {
      throw const ValidationFailure(
        'At least one item is required to dispatch a stock transfer.',
      );
    }

    final merged = <int, int>{};
    for (final line in lines) {
      if (line.productId <= 0) {
        throw const ValidationFailure('Invalid productId in transfer line.');
      }
      if (line.qty <= 0) {
        throw ValidationFailure(
          'Transfer quantity for product #${line.productId} must be > 0.',
        );
      }
      merged[line.productId] = (merged[line.productId] ?? 0) + line.qty;
    }

    if (availableSourceStockByProduct != null) {
      for (final entry in merged.entries) {
        final available = availableSourceStockByProduct[entry.key] ?? 0;
        if (entry.value > available) {
          throw ValidationFailure(
            'Insufficient source branch stock for product #${entry.key}: '
            'requested ${entry.value}, available $available.',
          );
        }
      }
    }

    return merged.entries
        .map(
          (MapEntry<int, int> e) => StockTransferLineRequest(
            productId: e.key,
            qty: e.value,
          ),
        )
        .toList(growable: false);
  }

  /// Validates and computes a partial or full receipt transition for a voucher.
  static StockTransferReceivePlan planReceipt({
    required StockTransferStatus currentStatus,
    required List<StockTransferLineSnapshot> currentLines,
    required Map<int, int> receiveQuantitiesByProduct,
  }) {
    if (currentStatus.isClosed) {
      throw ValidationFailure(
        'Cannot receive stock for closed transfer voucher (${currentStatus.displayLabel}).',
      );
    }
    if (receiveQuantitiesByProduct.isEmpty) {
      throw const ValidationFailure(
        'Specify at least one non-zero received quantity.',
      );
    }

    final linesByProduct = <int, StockTransferLineSnapshot>{
      for (final line in currentLines) line.productId: line,
    };
    final deltas = <int, int>{};
    var totalNewlyReceived = 0;

    for (final entry in receiveQuantitiesByProduct.entries) {
      final line = linesByProduct[entry.key];
      if (line == null) {
        throw ValidationFailure(
          'Product #${entry.key} is not part of this transfer voucher.',
        );
      }
      if (entry.value < 0) {
        throw ValidationFailure(
          'Received quantity for product #${entry.key} cannot be negative.',
        );
      }
      if (entry.value == 0) continue;
      if (entry.value > line.inTransitQty) {
        throw ValidationFailure(
          'Cannot receive ${entry.value} units for product #${entry.key}: '
          'only ${line.inTransitQty} units remain in transit.',
        );
      }
      deltas[entry.key] = entry.value;
      totalNewlyReceived += entry.value;
    }

    if (totalNewlyReceived == 0) {
      throw const ValidationFailure(
        'Received quantity total must be greater than zero.',
      );
    }

    final updated = <StockTransferLineSnapshot>[];
    var remainingInTransit = 0;
    for (final line in currentLines) {
      final added = deltas[line.productId] ?? 0;
      final nextLine = StockTransferLineSnapshot(
        productId: line.productId,
        dispatchedQty: line.dispatchedQty,
        receivedQty: line.receivedQty + added,
        returnedQty: line.returnedQty,
      );
      remainingInTransit += nextLine.inTransitQty;
      updated.add(nextLine);
    }

    final nextStatus = remainingInTransit == 0
        ? StockTransferStatus.received
        : StockTransferStatus.partiallyReceived;

    return StockTransferReceivePlan(
      receivedDeltasByProduct: Map<int, int>.unmodifiable(deltas),
      updatedLines: List<StockTransferLineSnapshot>.unmodifiable(updated),
      nextStatus: nextStatus,
      totalNewlyReceivedQty: totalNewlyReceived,
      remainingInTransitQty: remainingInTransit,
    );
  }

  /// Validates and computes returning all remaining in-transit stock back to
  /// the source branch upon cancellation of the open/partial voucher.
  static StockTransferCancelPlan planCancelRemaining({
    required StockTransferStatus currentStatus,
    required List<StockTransferLineSnapshot> currentLines,
  }) {
    if (currentStatus.isClosed) {
      throw ValidationFailure(
        'Cannot cancel transfer voucher already in status "${currentStatus.displayLabel}".',
      );
    }

    final returnedDeltas = <int, int>{};
    final updated = <StockTransferLineSnapshot>[];
    var totalReturned = 0;

    for (final line in currentLines) {
      final remaining = line.inTransitQty;
      if (remaining > 0) {
        returnedDeltas[line.productId] = remaining;
        totalReturned += remaining;
      }
      updated.add(
        StockTransferLineSnapshot(
          productId: line.productId,
          dispatchedQty: line.dispatchedQty,
          receivedQty: line.receivedQty,
          returnedQty: line.returnedQty + remaining,
        ),
      );
    }

    if (totalReturned == 0) {
      throw const ValidationFailure(
        'No remaining in-transit stock to cancel on this voucher.',
      );
    }

    return StockTransferCancelPlan(
      returnedDeltasByProduct: Map<int, int>.unmodifiable(returnedDeltas),
      updatedLines: List<StockTransferLineSnapshot>.unmodifiable(updated),
      totalReturnedToSourceQty: totalReturned,
    );
  }

  /// Computes a conservation audit verifying `source + inTransit + dest == expected`.
  static BranchInventoryConservationAudit verifyConservation({
    required int productId,
    required int sourceQty,
    required int inTransitQty,
    required int destQty,
    required int expectedTotalQty,
  }) {
    return BranchInventoryConservationAudit(
      productId: productId,
      sourceQty: sourceQty,
      inTransitQty: inTransitQty,
      destQty: destQty,
      expectedTotalQty: expectedTotalQty,
    );
  }
}
