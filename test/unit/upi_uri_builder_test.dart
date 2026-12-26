// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/domain/payments/upi_uri_builder.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('UpiUriBuilder', () {
    test('builds valid NPCI 1.6 upi://pay URI with RFC 3986 percent-encoding', () {
      final uri = UpiUriBuilder.build(
        upiId: 'sharma.kirana@okicici',
        payeeName: 'Sharma Kirana & Store',
        amountPaise: 6050,
        transactionNote: 'Bill #BB-1043',
      );

      expect(
        uri,
        'upi://pay?pa=sharma.kirana%40okicici'
        '&pn=Sharma%20Kirana%20%26%20Store'
        '&am=60.50'
        '&cu=INR'
        '&tn=Bill%20%23BB-1043',
      );
      expect(uri.contains('+'), isFalse);
    });

    test('includes optional tr reference and formats whole-rupee & sub-rupee amounts', () {
      final wholeUri = UpiUriBuilder.build(
        upiId: 'merchant@upi',
        payeeName: 'Fresh Mart',
        amountPaise: 6000,
        transactionRef: 'BB1043',
      );
      expect(wholeUri, contains('&am=60.00'));
      expect(wholeUri, contains('&tn=BillBench%20Payment'));
      expect(wholeUri, contains('&tr=BB1043'));

      final subRupeeUri = UpiUriBuilder.build(
        upiId: 'merchant@upi',
        payeeName: 'Fresh Mart',
        amountPaise: 50,
      );
      expect(subRupeeUri, contains('&am=0.50'));
    });

    test('rejects invalid UPI ID, empty payee name, or non-positive amount', () {
      expect(
        () => UpiUriBuilder.build(
          upiId: 'invalid-upi',
          payeeName: 'Shop',
          amountPaise: 1000,
        ),
        throwsA(isA<ValidationFailure>()),
      );
      expect(
        () => UpiUriBuilder.build(
          upiId: 'shop@upi',
          payeeName: '   ',
          amountPaise: 1000,
        ),
        throwsA(isA<ValidationFailure>()),
      );
      expect(
        () => UpiUriBuilder.build(
          upiId: 'shop@upi',
          payeeName: 'Shop',
          amountPaise: 0,
        ),
        throwsA(isA<ValidationFailure>()),
      );
    });
  });
}
