// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/data/database/tables/returns_tables.dart';

/// Snapshot of an original `bill_items` row enriched with prior return history.
class ReturnableBillItemState {
  const ReturnableBillItemState({
    required this.billItemId,
    required this.productId,
    required this.nameSnapshot,
    required this.originalQty,
    required this.unitPricePaise,
    required this.originalLineTotalPaise,
    this.priorReturnedQty = 0,
    this.priorRefundPaise = 0,
  });

  final int billItemId;
  final int productId;
  final String nameSnapshot;
  final int originalQty;
  final int unitPricePaise;
  final int originalLineTotalPaise;
  final int priorReturnedQty;
  final int priorRefundPaise;

  int get remainingQty =>
      originalQty > priorReturnedQty ? originalQty - priorReturnedQty : 0;
}

/// Requested return quantity for a single `bill_item_id`.
class ReturnLineRequest {
  const ReturnLineRequest({
    required this.billItemId,
    required this.qtyReturned,
  });

  final int billItemId;
  final int qtyReturned;
}

/// Calculated integer-paise refund allocation for a single returned line.
class ComputedReturnLine {
  const ComputedReturnLine({
    required this.billItemId,
    required this.productId,
    required this.nameSnapshot,
    required this.qtyReturned,
    required this.unitPricePaise,
    required this.refundPaise,
    required this.remainingQtyAfterReturn,
  });

  final int billItemId;
  final int productId;
  final String nameSnapshot;
  final int qtyReturned;
  final int unitPricePaise;
  final int refundPaise;
  final int remainingQtyAfterReturn;
}

/// Complete validated return quote before persistence.
class SalesReturnQuote {
  const SalesReturnQuote({
    required this.lines,
    required this.totalRefundPaise,
  });

  final List<ComputedReturnLine> lines;
  final int totalRefundPaise;
}

/// Pure integer-paise return & credit-note calculator guaranteeing exact
/// quantity bounds and zero cumulative rounding drift (`Phase 117`).
abstract final class ReturnsCalculator {
  /// Computes exact integer-paise line refunds for [requests] against an
  /// original bill's [items], [billSubtotalPaise], and [billTotalPaise].
  ///
  /// Pro-rata bill-level discounts are distributed across line ceilings using
  /// largest-remainder integer allocation so returning every remaining item
  /// across sequential partial returns equals exact `billTotalPaise` with
  /// zero 1-paise drift.
  static SalesReturnQuote computeQuote({
    required List<ReturnableBillItemState> items,
    required List<ReturnLineRequest> requests,
    required int billSubtotalPaise,
    required int billTotalPaise,
  }) {
    if (requests.isEmpty) {
      throw const ValidationFailure('Select at least one item to return.');
    }
    if (billSubtotalPaise < 0 || billTotalPaise < 0) {
      throw const ValidationFailure('Bill totals cannot be negative.');
    }

    final itemById = <int, ReturnableBillItemState>{};
    for (final item in items) {
      if (item.originalQty <= 0) {
        throw const ValidationFailure('Original billed quantity must be positive.');
      }
      if (item.priorReturnedQty < 0 ||
          item.priorReturnedQty > item.originalQty) {
        throw const ValidationFailure('Corrupt prior return quantity detected.');
      }
      itemById[item.billItemId] = item;
    }

    final netLineCeilings = _allocateNetLineCeilings(
      items: items,
      billSubtotalPaise: billSubtotalPaise,
      billTotalPaise: billTotalPaise,
    );

    final seenBillItemIds = <int>{};
    final computed = <ComputedReturnLine>[];
    var totalRefund = 0;

    for (final req in requests) {
      if (req.qtyReturned <= 0) {
        throw const ValidationFailure(
          'Returned quantity must be greater than zero.',
        );
      }
      if (!seenBillItemIds.add(req.billItemId)) {
        throw ValidationFailure(
          'Duplicate return entry for bill item #${req.billItemId}.',
        );
      }
      final item = itemById[req.billItemId];
      if (item == null) {
        throw ValidationFailure(
          'Bill item #${req.billItemId} does not belong to this bill.',
        );
      }
      if (req.qtyReturned > item.remainingQty) {
        throw ValidationFailure(
          'Cannot return ${req.qtyReturned} of ${item.nameSnapshot}: '
          'only ${item.remainingQty} remaining from original ${item.originalQty}.',
        );
      }

      final lineCeilingPaise = netLineCeilings[item.billItemId]!;
      final cumulativeQty = item.priorReturnedQty + req.qtyReturned;

      final int cumulativeRefundTarget;
      if (cumulativeQty == item.originalQty) {
        // Exact full-line closure eliminates any residual rounding remainder.
        cumulativeRefundTarget = lineCeilingPaise;
      } else {
        cumulativeRefundTarget =
            (lineCeilingPaise * cumulativeQty + (item.originalQty ~/ 2)) ~/
                item.originalQty;
      }

      var lineRefund = cumulativeRefundTarget - item.priorRefundPaise;
      if (lineRefund < 0) lineRefund = 0;

      computed.add(
        ComputedReturnLine(
          billItemId: item.billItemId,
          productId: item.productId,
          nameSnapshot: item.nameSnapshot,
          qtyReturned: req.qtyReturned,
          unitPricePaise: item.unitPricePaise,
          refundPaise: lineRefund,
          remainingQtyAfterReturn: item.remainingQty - req.qtyReturned,
        ),
      );
      totalRefund += lineRefund;
    }

    if (totalRefund <= 0) {
      throw const ValidationFailure('Return refund total must be positive.');
    }

    return SalesReturnQuote(
      lines: List<ComputedReturnLine>.unmodifiable(computed),
      totalRefundPaise: totalRefund,
    );
  }

  /// Validates that refund split tenders sum to [totalRefundPaise] and that
  /// `khataCreditPaise > 0` binds to a customer account.
  static void validateRefundSplit({
    required int totalRefundPaise,
    required int cashRefundPaise,
    required int upiRefundPaise,
    required int khataCreditPaise,
    required int? customerId,
  }) {
    if (totalRefundPaise <= 0) {
      throw const ValidationFailure('Total refund must be greater than zero.');
    }
    if (cashRefundPaise < 0 || upiRefundPaise < 0 || khataCreditPaise < 0) {
      throw const ValidationFailure('Refund split amounts cannot be negative.');
    }
    final sum = cashRefundPaise + upiRefundPaise + khataCreditPaise;
    if (sum != totalRefundPaise) {
      throw ValidationFailure(
        'Refund split sum ($sum) must equal total refund ($totalRefundPaise).',
      );
    }
    if (khataCreditPaise > 0 && (customerId == null || customerId <= 0)) {
      throw const ValidationFailure(
        'Select a customer account to credit refund onto Khata.',
      );
    }
  }

  static ReturnRefundMethod inferMethod({
    required int cashRefundPaise,
    required int upiRefundPaise,
    required int khataCreditPaise,
  }) {
    final activeModes = (cashRefundPaise > 0 ? 1 : 0) +
        (upiRefundPaise > 0 ? 1 : 0) +
        (khataCreditPaise > 0 ? 1 : 0);
    if (activeModes > 1) return ReturnRefundMethod.split;
    if (upiRefundPaise > 0) return ReturnRefundMethod.upi;
    if (khataCreditPaise > 0) return ReturnRefundMethod.khata;
    return ReturnRefundMethod.cash;
  }

  /// Distributes [billTotalPaise] across [items] in exact integer paise so the
  /// sum of net ceilings equals `min(billTotalPaise, billSubtotalPaise)`.
  static Map<int, int> _allocateNetLineCeilings({
    required List<ReturnableBillItemState> items,
    required int billSubtotalPaise,
    required int billTotalPaise,
  }) {
    final ceilings = <int, int>{};
    if (items.isEmpty) return ceilings;

    if (billSubtotalPaise <= 0 || billTotalPaise >= billSubtotalPaise) {
      for (final item in items) {
        ceilings[item.billItemId] = item.originalLineTotalPaise;
      }
      return ceilings;
    }

    var allocatedSum = 0;
    final remainders = <({int billItemId, int rem})>[];
    for (final item in items) {
      final numerator = item.originalLineTotalPaise * billTotalPaise;
      final floorVal = numerator ~/ billSubtotalPaise;
      final rem = numerator % billSubtotalPaise;
      ceilings[item.billItemId] = floorVal;
      allocatedSum += floorVal;
      remainders.add((billItemId: item.billItemId, rem: rem));
    }

    var deficit = billTotalPaise - allocatedSum;
    if (deficit > 0) {
      remainders.sort((a, b) {
        final cmp = b.rem.compareTo(a.rem);
        return cmp != 0 ? cmp : a.billItemId.compareTo(b.billItemId);
      });
      var idx = 0;
      while (deficit > 0 && remainders.isNotEmpty) {
        final id = remainders[idx % remainders.length].billItemId;
        ceilings[id] = ceilings[id]! + 1;
        deficit -= 1;
        idx += 1;
      }
    }

    return ceilings;
  }
}
