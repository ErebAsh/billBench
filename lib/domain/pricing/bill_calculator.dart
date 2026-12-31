// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/domain/pricing/line_calculator.dart';

/// Immutable domain representation of a bill/cart line item.
class CartLine {
  const CartLine({
    required this.productId,
    required this.nameSnapshot,
    required this.unit,
    required this.unitPricePaise,
    required this.qty,
    this.labelId,
    this.lockedLineTotalPaise,
    this.overrideBatchId,
  });

  final int productId;
  final String nameSnapshot;
  final ProductUnit unit;
  final int unitPricePaise;
  final int qty;

  /// Populated when billed from a unique weighed `SL` label.
  final int? labelId;

  /// Explicit locked total for `SL` label snapshots and `₹`-budget orders.
  final int? lockedLineTotalPaise;

  /// Optional explicit batch/lot ID overriding automatic FEFO selection (`Phase 159`).
  final int? overrideBatchId;

  /// Resolves the exact integer-paise line total without floating-point drift.
  int resolveLineTotalPaise() {
    if (lockedLineTotalPaise != null) {
      if (lockedLineTotalPaise! < 0) {
        throw const ValidationFailure('Locked line total cannot be negative.');
      }
      if (unitPricePaise < 0 || qty < 0) {
        throw const ValidationFailure(
          'Line unit price and quantity cannot be negative.',
        );
      }
      return lockedLineTotalPaise!;
    }
    return lineTotalPaise(unitPricePaise, qty, unit);
  }
}

/// Calculated subtotal, discount, optional misc/round-off, and net payable total in whole paise.
class BillTotals {
  const BillTotals({
    required this.subtotalPaise,
    required this.discountPaise,
    required this.totalPaise,
    this.miscChargesPaise = 0,
    this.roundOffPaise = 0,
  });

  final int subtotalPaise;
  final int discountPaise;
  final int miscChargesPaise;
  final int roundOffPaise;
  final int totalPaise;
}

/// Validated Cash + UPI + Khata + Loyalty + Store-Credit tender breakdown equal to [totalPaise].
class SplitTenderValidation {
  const SplitTenderValidation({
    required this.totalPaise,
    required this.cashPaise,
    required this.upiPaise,
    required this.khataPaise,
    this.loyaltyPaise = 0,
    this.storeCreditPaise = 0,
    required this.customerId,
  });

  final int totalPaise;
  final int cashPaise;
  final int upiPaise;
  final int khataPaise;
  final int loyaltyPaise;
  final int storeCreditPaise;
  final int? customerId;
}

/// Computes [BillTotals] from [lines], [discountPaise], optional [miscChargesPaise],
/// and optional signed [roundOffPaise], enforcing `0 <= discountPaise <= subtotalPaise` (`T8`)
/// and exact conservation `subtotal - discount + misc + roundOff == total >= 0`.
BillTotals computeBillTotals(
  List<CartLine> lines,
  int discountPaise, {
  int miscChargesPaise = 0,
  int roundOffPaise = 0,
  bool allowEmptyCart = false,
}) {
  if (!allowEmptyCart && lines.isEmpty) {
    throw const ValidationFailure('Cart cannot be empty.');
  }
  if (discountPaise < 0) {
    throw const ValidationFailure('Discount cannot be negative.');
  }
  if (miscChargesPaise < 0) {
    throw const ValidationFailure('Misc charges cannot be negative.');
  }
  if (roundOffPaise < -99 || roundOffPaise > 99) {
    throw const ValidationFailure('Round-off must stay within -99..+99 paise.');
  }

  var subtotal = 0;
  for (final line in lines) {
    subtotal += line.resolveLineTotalPaise();
  }

  if (discountPaise > subtotal) {
    throw const ValidationFailure('Discount cannot exceed bill subtotal.');
  }

  final total = subtotal - discountPaise + miscChargesPaise + roundOffPaise;
  if (total < 0) {
    throw const ValidationFailure('Bill total cannot be negative.');
  }

  return BillTotals(
    subtotalPaise: subtotal,
    discountPaise: discountPaise,
    miscChargesPaise: miscChargesPaise,
    roundOffPaise: roundOffPaise,
    totalPaise: total,
  );
}

/// Validates split-tender payment conservation (`T7`) and mandatory customer
/// selection whenever `khataPaise > 0`, `loyaltyPaise > 0`, or `storeCreditPaise > 0` (`T6`, `Phase 165`).
SplitTenderValidation validateSplitTender({
  required int totalPaise,
  required int cashPaise,
  required int upiPaise,
  required int khataPaise,
  int loyaltyPaise = 0,
  int storeCreditPaise = 0,
  required int? customerId,
}) {
  if (totalPaise < 0 ||
      cashPaise < 0 ||
      upiPaise < 0 ||
      khataPaise < 0 ||
      loyaltyPaise < 0 ||
      storeCreditPaise < 0) {
    throw const ValidationFailure(
      'Bill total and payment amounts cannot be negative.',
    );
  }
  if (cashPaise + upiPaise + khataPaise + loyaltyPaise + storeCreditPaise !=
      totalPaise) {
    throw const ValidationFailure(
      'Cash, UPI, Khata, and wallet amounts must equal the bill total.',
    );
  }
  if (khataPaise > 0 && (customerId == null || customerId <= 0)) {
    throw const ValidationFailure(
      'Select a customer before adding credit to Khata.',
    );
  }
  if ((loyaltyPaise > 0 || storeCreditPaise > 0) &&
      (customerId == null || customerId <= 0)) {
    throw const ValidationFailure(
      'Select a customer before redeeming loyalty points or store credit.',
    );
  }

  return SplitTenderValidation(
    totalPaise: totalPaise,
    cashPaise: cashPaise,
    upiPaise: upiPaise,
    khataPaise: khataPaise,
    loyaltyPaise: loyaltyPaise,
    storeCreditPaise: storeCreditPaise,
    customerId: customerId,
  );
}
