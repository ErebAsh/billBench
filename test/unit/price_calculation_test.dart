// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/domain/pricing/line_calculator.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('lineTotalPaise (T1, T2 & rounding invariants)', () {
    test('T1 & T2: rounds kg and litre line totals to nearest paisa', () {
      expect(lineTotalPaise(4400, 750, ProductUnit.kg), equals(3300)); // ₹33.00
      expect(lineTotalPaise(6000, 333, ProductUnit.kg), equals(1998)); // ₹19.98
      expect(
        lineTotalPaise(8000, 250, ProductUnit.litre),
        equals(2000),
      ); // ₹20.00
      expect(
        lineTotalPaise(3000, 2, ProductUnit.piece),
        equals(6000),
      ); // ₹60.00
    });

    test('rounds exact half-paisa (500/1000) up and <500/1000 down', () {
      // 1 g at ₹5.00/kg (500 paise/kg) -> 0.500 paisa -> rounds up to 1 paisa
      expect(lineTotalPaise(500, 1, ProductUnit.kg), equals(1));
      // 1 g at ₹4.99/kg (499 paise/kg) -> 0.499 paisa -> rounds down to 0
      expect(lineTotalPaise(499, 1, ProductUnit.kg), equals(0));
      // 333 g at ₹100.00/kg (10000 paise/kg) -> 3330.000 -> 3330
      expect(lineTotalPaise(10000, 333, ProductUnit.kg), equals(3330));
    });

    test('handles zero price and zero quantity safely', () {
      expect(lineTotalPaise(0, 500, ProductUnit.kg), equals(0));
      expect(lineTotalPaise(4400, 0, ProductUnit.kg), equals(0));
      expect(lineTotalPaise(0, 3, ProductUnit.piece), equals(0));
    });

    test('throws ValidationFailure on negative price or quantity', () {
      expect(
        () => lineTotalPaise(-1, 500, ProductUnit.kg),
        throwsA(isA<ValidationFailure>()),
      );
      expect(
        () => lineTotalPaise(4400, -1, ProductUnit.kg),
        throwsA(isA<ValidationFailure>()),
      );
      expect(
        () => lineTotalPaise(1000, -2, ProductUnit.piece),
        throwsA(isA<ValidationFailure>()),
      );
    });
  });

  group('qtyFromBudgetPaise & computeBudgetLine (T15)', () {
    test('T15: ₹20 sugar at ₹44/kg resolves to 455 g locked at ₹20.00', () {
      expect(qtyFromBudgetPaise(2000, 4400), equals(455));

      final result = computeBudgetLine(
        budgetPaise: 2000,
        pricePaise: 4400,
        unit: ProductUnit.kg,
      );
      expect(result.qty, equals(455));
      expect(result.lineTotalPaise, equals(2000));
    });

    test('computes exact and half-rounded ml/g quantities for litre and kg', () {
      // ₹50 at ₹100/L -> 500 ml
      final oil = computeBudgetLine(
        budgetPaise: 5000,
        pricePaise: 10000,
        unit: ProductUnit.litre,
      );
      expect(oil.qty, equals(500));
      expect(oil.lineTotalPaise, equals(5000));

      // ₹10 at ₹40/kg -> 250 g
      expect(qtyFromBudgetPaise(1000, 4000), equals(250));
      // Half-gram tie: ₹1 at ₹2000/kg -> (100*1000 + 1000) ~/ 2000 = 50 g
      expect(qtyFromBudgetPaise(100, 2000), equals(50));
    });

    test('rejects non-positive budget/price or piece unit for budget orders', () {
      expect(
        () => qtyFromBudgetPaise(0, 4400),
        throwsA(isA<ValidationFailure>()),
      );
      expect(
        () => qtyFromBudgetPaise(-500, 4400),
        throwsA(isA<ValidationFailure>()),
      );
      expect(
        () => qtyFromBudgetPaise(2000, 0),
        throwsA(isA<ValidationFailure>()),
      );
      expect(
        () => qtyFromBudgetPaise(2000, -4400),
        throwsA(isA<ValidationFailure>()),
      );
      expect(
        () => computeBudgetLine(
          budgetPaise: 2000,
          pricePaise: 1000,
          unit: ProductUnit.piece,
        ),
        throwsA(isA<ValidationFailure>()),
      );
    });
  });
}
