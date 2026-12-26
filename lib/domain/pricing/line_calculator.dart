// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';

/// Result of an amount-first ("₹20 ki cheeni") loose-goods calculation.
class BudgetLineResult {
  const BudgetLineResult({
    required this.qty,
    required this.lineTotalPaise,
  });

  /// Computed whole grams or millilitres nearest to [lineTotalPaise].
  final int qty;

  /// Locked rupee budget total in whole paise.
  final int lineTotalPaise;
}

/// Computes exact line total in integer paise without floating-point arithmetic.
///
/// For `piece`, multiplies [pricePaise] by whole piece count [qty].
/// For `kg` and `litre`, [qty] is in whole grams/millilitres and rounds
/// half-up to the nearest paisa: `(pricePaise * qty + 500) ~/ 1000`.
int lineTotalPaise(int pricePaise, int qty, ProductUnit unit) {
  if (pricePaise < 0) {
    throw const ValidationFailure('Unit price cannot be negative.');
  }
  if (qty < 0) {
    throw const ValidationFailure('Quantity cannot be negative.');
  }
  if (unit == ProductUnit.piece) {
    return pricePaise * qty;
  }
  return (pricePaise * qty + 500) ~/ 1000;
}

/// Computes nearest whole grams or millilitres for an amount-first order
/// (e.g. `₹20` of sugar at `₹44/kg` -> `455 g`) using integer half-up rounding.
///
/// Requires strictly positive [budgetPaise] and [pricePaise].
int qtyFromBudgetPaise(int budgetPaise, int pricePaise) {
  if (budgetPaise <= 0) {
    throw const ValidationFailure('Budget amount must be greater than zero.');
  }
  if (pricePaise <= 0) {
    throw const ValidationFailure(
      'Unit price must be greater than zero for budget calculation.',
    );
  }
  return (budgetPaise * 1000 + (pricePaise ~/ 2)) ~/ pricePaise;
}

/// Computes a locked-total budget line for loose `kg` or `litre` products.
BudgetLineResult computeBudgetLine({
  required int budgetPaise,
  required int pricePaise,
  required ProductUnit unit,
}) {
  if (unit == ProductUnit.piece) {
    throw const ValidationFailure(
      'Rupee-budget calculation is only supported for kg and litre items.',
    );
  }
  final qty = qtyFromBudgetPaise(budgetPaise, pricePaise);
  return BudgetLineResult(
    qty: qty,
    lineTotalPaise: budgetPaise,
  );
}
