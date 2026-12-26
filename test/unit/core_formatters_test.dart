// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/money/paise_formatter.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('PaiseFormatter', () {
    test('formats zero, small, Indian-grouped, and negative paise', () {
      expect(PaiseFormatter.format(0), equals('₹0.00'));
      expect(PaiseFormatter.format(5), equals('₹0.05'));
      expect(PaiseFormatter.format(3300), equals('₹33.00'));
      expect(PaiseFormatter.format(482000), equals('₹4,820.00'));
      expect(PaiseFormatter.format(10000000), equals('₹1,00,000.00'));
      expect(PaiseFormatter.format(-3000), equals('-₹30.00'));
      expect(PaiseFormatter.formatPlain(30000), equals('300.00'));
      expect(PaiseFormatter.formatPlain(1998), equals('19.98'));
    });

    test('parses valid rupee strings into exact integer paise', () {
      expect(PaiseFormatter.parseInput('0'), equals(0));
      expect(PaiseFormatter.parseInput('33'), equals(3300));
      expect(PaiseFormatter.parseInput('33.5'), equals(3350));
      expect(PaiseFormatter.parseInput('33.50'), equals(3350));
      expect(PaiseFormatter.parseInput('.5'), equals(50));
      expect(PaiseFormatter.parseInput('0.05'), equals(5));
      expect(PaiseFormatter.parseInput(' ₹1,250.05 '), equals(125005));
      expect(
        PaiseFormatter.parseInput('-12.34', allowNegative: true),
        equals(-1234),
      );
    });

    test('rejects empty, negative by default, and malformed inputs', () {
      expect(PaiseFormatter.parseInput(''), isNull);
      expect(PaiseFormatter.parseInput('   '), isNull);
      expect(PaiseFormatter.parseInput('₹'), isNull);
      expect(PaiseFormatter.parseInput('.'), isNull);
      expect(PaiseFormatter.parseInput('abc'), isNull);
      expect(PaiseFormatter.parseInput('-5'), isNull);
      expect(PaiseFormatter.parseInput('10.123'), isNull);
      expect(PaiseFormatter.parseInput('10.1.2'), isNull);
    });
  });

  group('ProductUnit & QuantityFormatter', () {
    test('maps database unit strings cleanly', () {
      expect(ProductUnit.fromDbValue('piece'), equals(ProductUnit.piece));
      expect(ProductUnit.fromDbValue('kg'), equals(ProductUnit.kg));
      expect(ProductUnit.fromDbValue('litre'), equals(ProductUnit.litre));
      expect(
        () => ProductUnit.fromDbValue('box'),
        throwsArgumentError,
      );
    });

    test('formats piece, g/kg, and ml/L cleanly', () {
      expect(QuantityFormatter.format(2, ProductUnit.piece), equals('2 pc'));
      expect(QuantityFormatter.format(750, ProductUnit.kg), equals('750 g'));
      expect(QuantityFormatter.format(1000, ProductUnit.kg), equals('1 kg'));
      expect(QuantityFormatter.format(1500, ProductUnit.kg), equals('1.5 kg'));
      expect(QuantityFormatter.format(1250, ProductUnit.kg), equals('1.25 kg'));
      expect(QuantityFormatter.format(500, ProductUnit.litre), equals('500 ml'));
      expect(QuantityFormatter.format(1000, ProductUnit.litre), equals('1 L'));
      expect(QuantityFormatter.format(2500, ProductUnit.litre), equals('2.5 L'));
    });

    test('parses valid quantities to base units and rejects invalid input', () {
      expect(
        QuantityFormatter.parseToBaseUnit('3', unit: ProductUnit.piece),
        equals(3),
      );
      expect(
        QuantityFormatter.parseToBaseUnit('1.5', unit: ProductUnit.kg),
        equals(1500),
      );
      expect(
        QuantityFormatter.parseToBaseUnit('0.25', unit: ProductUnit.litre),
        equals(250),
      );
      expect(
        QuantityFormatter.parseToBaseUnit(
          '750',
          unit: ProductUnit.kg,
          asSubUnit: true,
        ),
        equals(750),
      );

      expect(
        QuantityFormatter.parseToBaseUnit('1.5', unit: ProductUnit.piece),
        isNull,
      );
      expect(
        QuantityFormatter.parseToBaseUnit('-1', unit: ProductUnit.kg),
        isNull,
      );
      expect(
        QuantityFormatter.parseToBaseUnit('1.2345', unit: ProductUnit.kg),
        isNull,
      );
      expect(
        QuantityFormatter.parseToBaseUnit('', unit: ProductUnit.litre),
        isNull,
      );
    });
  });

  group('AppClock & AppDates', () {
    test('FixedClock formats business dates and display dates deterministically', () {
      final clock = FixedClock(DateTime(2026, 12, 5, 19, 15, 30));
      expect(clock.todayBusinessDate(), equals('2026-12-05'));
      expect(
        AppDates.formatDisplayDate(clock.now()),
        equals('05 Dec 2026'),
      );
      expect(clock.nowIsoTimestamp(), startsWith('2026-12-05T19:15:30'));

      const systemClock = SystemClock();
      expect(systemClock.todayBusinessDate().length, equals(10));
    });
  });

  group('AppFailure', () {
    test('supports exhaustive pattern matching and structured fields', () {
      const failures = <AppFailure>[
        ValidationFailure('Invalid discount'),
        DuplicateLabelFailure(
          'Already sold',
          labelCode: 'SL1048',
          soldBillId: 12,
        ),
        DuplicateBarcodeFailure(
          'Barcode exists',
          barcode: '8901058001122',
          existingProductId: 4,
        ),
        AuthFailure('Wrong PIN'),
        StorageFailure('Disk full'),
        PeripheralFailure('Camera unavailable'),
      ];

      final tags = <String>[
        for (final f in failures)
          switch (f) {
            ValidationFailure() => 'val',
            DuplicateLabelFailure(:final labelCode) => labelCode,
            DuplicateBarcodeFailure(:final barcode) => barcode,
            AuthFailure() => 'auth',
            StorageFailure() => 'storage',
            PeripheralFailure() => 'peripheral',
          },
      ];

      expect(
        tags,
        equals(['val', 'SL1048', '8901058001122', 'auth', 'storage', 'peripheral']),
      );
    });
  });
}
