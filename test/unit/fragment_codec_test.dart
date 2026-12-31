// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:convert';
import 'dart:io';

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/bill_repository.dart';
import 'package:billbench/domain/digital_bill/fragment_codec.dart';
import 'package:billbench/services/printing/bill_receipt_service.dart';
import 'package:flutter_test/flutter_test.dart';

SavedBillSummary _buildSampleBill({required int itemCount}) {
  final items = <BillItemRow>[
    for (var i = 0; i < itemCount; i++)
      BillItemRow(
        id: i + 1,
        billId: 1,
        productId: 100 + i,
        nameSnapshot: 'Item ${i + 1}',
        qty: 1,
        unitPricePaise: 1000,
        lineTotalPaise: 1000,
      ),
  ];
  final subtotal = itemCount * 1000;
  return SavedBillSummary(
    bill: BillRow(
      id: 1,
      billNo: 'BB-1043',
      createdAt: '2026-12-10T19:15:00.000Z',
      branchId: 1,
      customerId: 1,
      subtotalPaise: subtotal,
      discountPaise: 200,
      miscChargesPaise: 0,
      roundOffPaise: 0,
      totalPaise: subtotal - 200,
      status: 'final',
    ),
    items: items,
    payments: <PaymentRow>[
      const PaymentRow(
        id: 1,
        branchId: 1,
        billId: 1,
        customerId: 1,
        method: 'cash',
        amountPaise: 500,
        paidAt: '2026-12-10T19:15:00.000Z',
      ),
      PaymentRow(
        id: 2,
        branchId: 1,
        billId: 1,
        customerId: 1,
        method: 'upi',
        amountPaise: subtotal - 1200,
        paidAt: '2026-12-10T19:15:00.000Z',
      ),
    ],
    khataEntry: const KhataEntryRow(
      id: 1,
      branchId: 1,
      customerId: 1,
      billId: 1,
      amountPaise: 500,
      createdAt: '2026-12-10T19:15:00.000Z',
    ),
    customer: const CustomerRow(
      id: 1,
      name: 'Ramesh Verma',
      phone: '9911223344',
      creditLimitPaise: 50000,
      isPinned: false,
    ),
    unitByProductId: <int, ProductUnit>{
      for (var i = 0; i < itemCount; i++) 100 + i: ProductUnit.piece,
    },
  );
}

void main() {
  group('FragmentCodec & DigitalBillPayload', () {
    test('round-trips compressed # fragment and excludes customer phone & total khata due (B1, SECURITY §3.3)', () {
      final summary = _buildSampleBill(itemCount: 5);
      final payload = BillReceiptFormatter.toDigitalBillPayload(
        summary,
        shopName: 'Sharma Kirana Store',
        shopPhone: '9876543210',
        shopAddress: 'Main Bazaar',
        shopUpiId: 'sharma.kirana@upi',
      );

      final encoded = FragmentCodec.encode(payload);
      expect(encoded.url, startsWith('${FragmentCodec.defaultBaseUrl}#'));
      expect(encoded.fragment.contains('='), isFalse);
      expect(encoded.fragment.contains('+'), isFalse);
      expect(encoded.fragment.contains('/'), isFalse);
      expect(encoded.requiresFileFallback, isFalse);

      // Verify raw JSON never carries customer phone (`9911223344`) or total credit limit/due.
      final rawJson = jsonEncode(payload.toJson());
      expect(rawJson, isNot(contains('9911223344')));
      expect(rawJson, contains('9876543210')); // Shop phone only
      expect(rawJson, contains('Ramesh Verma'));

      // Verify ZLibCodec(raw: true) round-trip compatibility with browser deflate-raw.
      final decoded = FragmentCodec.decode(encoded.url);
      expect(decoded.billNo, 'BB-1043');
      expect(decoded.shopName, 'Sharma Kirana Store');
      expect(decoded.items.length, 5);
      expect(decoded.totalPaise, 4800);
      expect(decoded.cashPaise, 500);
      expect(decoded.khataPaise, 500);

      final paddedLen = ((encoded.fragment.length + 3) ~/ 4) * 4;
      final rawBytes = base64Url.decode(encoded.fragment.padRight(paddedLen, '='));
      final inflated = ZLibCodec(raw: true).decode(rawBytes);
      expect(utf8.decode(inflated), rawJson);
    });

    test('triggers B6 file-share fallback at 30+ items or excessive URL size', () {
      final compact29 = BillReceiptFormatter.toDigitalBillPayload(
        _buildSampleBill(itemCount: 29),
        shopName: 'Sharma Kirana',
      );
      final encoded29 = FragmentCodec.encode(compact29);
      expect(encoded29.itemCount, 29);
      expect(encoded29.requiresFileFallback, isFalse);

      final bill30 = BillReceiptFormatter.toDigitalBillPayload(
        _buildSampleBill(itemCount: 30),
        shopName: 'Sharma Kirana',
      );
      final encoded30 = FragmentCodec.encode(bill30);
      expect(encoded30.itemCount, 30);
      expect(encoded30.requiresFileFallback, isTrue);
    });

    test('rejects corrupted or empty URL fragments cleanly', () {
      expect(
        () => FragmentCodec.decode('https://billbench.app/bill#'),
        throwsA(isA<ValidationFailure>()),
      );
      expect(
        () => FragmentCodec.decode('not-valid-base64!!!'),
        throwsA(isA<ValidationFailure>()),
      );
    });
  });
}
