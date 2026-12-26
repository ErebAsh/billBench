// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/domain/pricing/bill_calculator.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const sampleLines = <CartLine>[
    CartLine(
      productId: 1,
      nameSnapshot: 'Sugar',
      unit: ProductUnit.kg,
      unitPricePaise: 4400,
      qty: 750,
    ), // 3300 paise
    CartLine(
      productId: 2,
      nameSnapshot: 'Soap',
      unit: ProductUnit.piece,
      unitPricePaise: 3000,
      qty: 2,
    ), // 6000 paise
    CartLine(
      productId: 3,
      nameSnapshot: 'Sugar Budget Pack',
      unit: ProductUnit.kg,
      unitPricePaise: 4400,
      qty: 455,
      lockedLineTotalPaise: 2000,
    ), // 2000 paise locked (not 2002)
  ]; // subtotal = 11300 paise (₹113.00)

  group('computeBillTotals (T8 & snapshot preservation)', () {
    test('sums mixed piece, weighed, and locked-budget/SL lines accurately', () {
      final zeroDiscount = computeBillTotals(sampleLines, 0);
      expect(zeroDiscount.subtotalPaise, equals(11300));
      expect(zeroDiscount.discountPaise, equals(0));
      expect(zeroDiscount.totalPaise, equals(11300));

      final withDiscount = computeBillTotals(sampleLines, 300);
      expect(withDiscount.subtotalPaise, equals(11300));
      expect(withDiscount.discountPaise, equals(300));
      expect(withDiscount.totalPaise, equals(11000));

      final fullDiscount = computeBillTotals(sampleLines, 11300);
      expect(fullDiscount.totalPaise, equals(0));
    });

    test('T8: rejects discount exceeding subtotal or negative discount', () {
      expect(
        () => computeBillTotals(sampleLines, 11301),
        throwsA(isA<ValidationFailure>()),
      );
      expect(
        () => computeBillTotals(sampleLines, -1),
        throwsA(isA<ValidationFailure>()),
      );
    });

    test('rejects empty cart by default and supports optional allowEmptyCart', () {
      expect(
        () => computeBillTotals(const <CartLine>[], 0),
        throwsA(isA<ValidationFailure>()),
      );
      final emptyAllowed = computeBillTotals(
        const <CartLine>[],
        0,
        allowEmptyCart: true,
      );
      expect(emptyAllowed.subtotalPaise, equals(0));
      expect(emptyAllowed.totalPaise, equals(0));
    });

    test('rejects negative locked line total', () {
      expect(
        () => computeBillTotals(
          const <CartLine>[
            CartLine(
              productId: 1,
              nameSnapshot: 'Sugar',
              unit: ProductUnit.kg,
              unitPricePaise: 4400,
              qty: 500,
              lockedLineTotalPaise: -10,
            ),
          ],
          0,
        ),
        throwsA(isA<ValidationFailure>()),
      );
    });
  });

  group('validateSplitTender (T6 & T7)', () {
    test('T6: accepts ₹500 bill with ₹300 paid + ₹200 Khata for valid customer', () {
      final split = validateSplitTender(
        totalPaise: 50000,
        cashPaise: 10000,
        upiPaise: 20000,
        khataPaise: 20000,
        customerId: 7,
      );
      expect(split.totalPaise, equals(50000));
      expect(split.cashPaise, equals(10000));
      expect(split.upiPaise, equals(20000));
      expect(split.khataPaise, equals(20000));
      expect(split.customerId, equals(7));
    });

    test('T6: rejects Khata credit without valid customerId', () {
      expect(
        () => validateSplitTender(
          totalPaise: 50000,
          cashPaise: 30000,
          upiPaise: 0,
          khataPaise: 20000,
          customerId: null,
        ),
        throwsA(isA<ValidationFailure>()),
      );
      expect(
        () => validateSplitTender(
          totalPaise: 50000,
          cashPaise: 30000,
          upiPaise: 0,
          khataPaise: 20000,
          customerId: 0,
        ),
        throwsA(isA<ValidationFailure>()),
      );
    });

    test('T7: rejects split sums not equal to bill total or negative amounts', () {
      expect(
        () => validateSplitTender(
          totalPaise: 50000,
          cashPaise: 20000,
          upiPaise: 20000,
          khataPaise: 0,
          customerId: null,
        ),
        throwsA(isA<ValidationFailure>()),
      );
      expect(
        () => validateSplitTender(
          totalPaise: 50000,
          cashPaise: 30000,
          upiPaise: 25000,
          khataPaise: 0,
          customerId: null,
        ),
        throwsA(isA<ValidationFailure>()),
      );
      expect(
        () => validateSplitTender(
          totalPaise: 50000,
          cashPaise: -100,
          upiPaise: 50100,
          khataPaise: 0,
          customerId: null,
        ),
        throwsA(isA<ValidationFailure>()),
      );
    });

    test('accepts zero-total 100%-discounted bill with zero tender parts', () {
      final zeroBill = validateSplitTender(
        totalPaise: 0,
        cashPaise: 0,
        upiPaise: 0,
        khataPaise: 0,
        customerId: null,
      );
      expect(zeroBill.totalPaise, equals(0));
    });
  });
}
