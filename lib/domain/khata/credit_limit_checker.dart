// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/core/errors/app_failure.dart';

/// Pure integer-paise evaluation of a customer's Khata credit limit (`Phase 78`).
class CreditLimitEvaluation {
  const CreditLimitEvaluation({
    required this.currentBalancePaise,
    required this.additionalKhataPaise,
    required this.projectedBalancePaise,
    required this.creditLimitPaise,
    required this.isExceeded,
    required this.excessPaise,
  });

  final int currentBalancePaise;
  final int additionalKhataPaise;
  final int projectedBalancePaise;
  final int? creditLimitPaise;
  final bool isExceeded;
  final int excessPaise;

  bool get hasLimit => creditLimitPaise != null;
}

/// Evaluates soft credit-limit boundaries (`current + khata > limit`) without
/// blocking owner overrides (`Phase 78`).
abstract final class CreditLimitChecker {
  /// Returns exact boundary evaluation for adding [additionalKhataPaise].
  ///
  /// Does not warn when [creditLimitPaise] is `null`, when
  /// [additionalKhataPaise] is `0` (cash/UPI checkout), or when
  /// `currentBalancePaise + additionalKhataPaise <= creditLimitPaise`.
  static CreditLimitEvaluation evaluate({
    required int currentBalancePaise,
    required int additionalKhataPaise,
    required int? creditLimitPaise,
  }) {
    if (additionalKhataPaise < 0) {
      throw const ValidationFailure('Khata credit amount cannot be negative.');
    }
    if (creditLimitPaise != null && creditLimitPaise < 0) {
      throw const ValidationFailure('Credit limit cannot be negative.');
    }

    final projected = currentBalancePaise + additionalKhataPaise;
    if (creditLimitPaise == null || additionalKhataPaise == 0) {
      return CreditLimitEvaluation(
        currentBalancePaise: currentBalancePaise,
        additionalKhataPaise: additionalKhataPaise,
        projectedBalancePaise: projected,
        creditLimitPaise: creditLimitPaise,
        isExceeded: false,
        excessPaise: 0,
      );
    }

    final excess = projected - creditLimitPaise;
    final exceeded = excess > 0;
    return CreditLimitEvaluation(
      currentBalancePaise: currentBalancePaise,
      additionalKhataPaise: additionalKhataPaise,
      projectedBalancePaise: projected,
      creditLimitPaise: creditLimitPaise,
      isExceeded: exceeded,
      excessPaise: exceeded ? excess : 0,
    );
  }
}
