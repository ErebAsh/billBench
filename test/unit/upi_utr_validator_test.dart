// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/domain/payments/upi_utr_validator.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('UpiUtrValidator', () {
    test('returns null when optional UTR input is empty or whitespace', () {
      expect(UpiUtrValidator.validateOptional(null), isNull);
      expect(UpiUtrValidator.validateOptional('   '), isNull);
      expect(UpiUtrValidator.validateOptional('---'), isNull);
    });

    test('normalizes and accepts standard 12-digit UTR and bank refs', () {
      expect(
        UpiUtrValidator.validateOptional('4321 9876-5432'),
        '432198765432',
      );
      expect(UpiUtrValidator.isStandard12DigitUtr('432198765432'), isTrue);

      expect(
        UpiUtrValidator.validateOptional('yesb1234567890'),
        'YESB1234567890',
      );
      expect(UpiUtrValidator.isStandard12DigitUtr('YESB1234567890'), isFalse);
    });

    test('rejects truncated numeric UTRs and letters-only inputs', () {
      expect(
        () => UpiUtrValidator.validateOptional('4321987654'),
        throwsA(isA<ValidationFailure>()),
      );
      expect(
        () => UpiUtrValidator.validateOptional('ABCDEFGHIJKL'),
        throwsA(isA<ValidationFailure>()),
      );
    });
  });

  group('UpiStatementParser', () {
    test('parses CSV, pipe, and DMY lines into exact integer paise', () {
      const raw = '''
Date,UTR,Bank,Amount
2026-12-31, 432198765432, HDFC Bank, ₹450.50
30/12/2026 | PhonePe Business | 432198765433 | Rs. 1,200.00
299.00
''';
      final parsed = UpiStatementParser.parseLines(
        rawText: raw,
        defaultDate: '2026-12-31',
        defaultBankName: 'SBI',
      );
      expect(parsed, hasLength(3));

      expect(parsed[0].settlementDate, '2026-12-31');
      expect(parsed[0].bankUtr, '432198765432');
      expect(parsed[0].bankName, 'HDFC Bank');
      expect(parsed[0].amountPaise, 45050);

      expect(parsed[1].settlementDate, '2026-12-30');
      expect(parsed[1].bankUtr, '432198765433');
      expect(parsed[1].bankName, 'PhonePe Business');
      expect(parsed[1].amountPaise, 120000);

      expect(parsed[2].settlementDate, '2026-12-31');
      expect(parsed[2].bankUtr, isNull);
      expect(parsed[2].bankName, 'SBI');
      expect(parsed[2].amountPaise, 29900);
    });
  });
}
