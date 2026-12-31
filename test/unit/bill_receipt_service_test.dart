// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:convert';

import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/bill_repository.dart';
import 'package:billbench/services/printing/bill_receipt_service.dart';
import 'package:flutter_test/flutter_test.dart';

SavedBillSummary _sampleSummary({bool cancelled = false}) {
  const bill = BillRow(
    id: 1,
    billNo: 'BB-1043',
    createdAt: '2026-12-10T14:00:00.000Z',
    branchId: 1,
    customerId: 1,
    subtotalPaise: 9300,
    discountPaise: 300,
    miscChargesPaise: 0,
    roundOffPaise: 0,
    totalPaise: 9000,
    status: 'final',
  );
  final resolvedBill = cancelled
      ? const BillRow(
          id: 1,
          billNo: 'BB-1043',
          createdAt: '2026-12-10T14:00:00.000Z',
          branchId: 1,
          customerId: 1,
          subtotalPaise: 9300,
          discountPaise: 300,
          miscChargesPaise: 0,
          roundOffPaise: 0,
          totalPaise: 9000,
          status: 'cancelled',
        )
      : bill;

  return SavedBillSummary(
    bill: resolvedBill,
    items: const <BillItemRow>[
      BillItemRow(
        id: 1,
        billId: 1,
        productId: 10,
        labelId: 48,
        nameSnapshot: 'Sugar (चीनी)',
        qty: 750,
        unitPricePaise: 4400,
        lineTotalPaise: 3300,
      ),
      BillItemRow(
        id: 2,
        billId: 1,
        productId: 11,
        nameSnapshot: 'Soap Lux',
        qty: 2,
        unitPricePaise: 3000,
        lineTotalPaise: 6000,
      ),
    ],
    payments: const <PaymentRow>[
      PaymentRow(
        id: 1,
        branchId: 1,
        billId: 1,
        customerId: 1,
        method: 'cash',
        amountPaise: 2000,
        paidAt: '2026-12-10T14:00:00.000Z',
      ),
      PaymentRow(
        id: 2,
        branchId: 1,
        billId: 1,
        customerId: 1,
        method: 'upi',
        amountPaise: 4000,
        paidAt: '2026-12-10T14:00:00.000Z',
      ),
    ],
    khataEntry: const KhataEntryRow(
      id: 1,
      branchId: 1,
      customerId: 1,
      billId: 1,
      amountPaise: 3000,
      createdAt: '2026-12-10T14:00:00.000Z',
    ),
    customer: const CustomerRow(
      id: 1,
      name: 'Ramesh Verma',
      isPinned: false,
    ),
    unitByProductId: const <int, ProductUnit>{
      10: ProductUnit.kg,
      11: ProductUnit.piece,
    },
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('BillReceiptFormatter', () {
    test('formats finalized and cancelled bills for WhatsApp/text sharing (F15)', () {
      final finalText = BillReceiptFormatter.formatPlainText(
        _sampleSummary(),
        shopName: 'Sharma Kirana Store',
        shopPhone: '9876543210',
        shopAddress: 'Main Bazaar',
      );
      expect(finalText, contains('Sharma Kirana Store'));
      expect(finalText, contains('Bill #BB-1043'));
      expect(finalText, isNot(contains('[CANCELLED]')));
      expect(finalText, contains('Customer: Ramesh Verma'));
      expect(finalText, contains('Sugar (चीनी) (750 g)  ₹33.00'));
      expect(finalText, contains('Soap Lux (2 pc)  ₹60.00'));
      expect(finalText, contains('Subtotal: ₹93.00'));
      expect(finalText, contains('Discount: -₹3.00'));
      expect(finalText, contains('TOTAL: ₹90.00'));
      expect(finalText, contains('Paid: Cash ₹20.00 | UPI ₹40.00 | Khata ₹30.00'));

      final cancelledText = BillReceiptFormatter.formatPlainText(
        _sampleSummary(cancelled: true),
        shopName: 'Sharma Kirana Store',
      );
      expect(cancelledText, contains('Bill #BB-1043 [CANCELLED]'));
    });

    test('converts SavedBillSummary cleanly to ReceiptPrintPayload (F6)', () {
      final payload = BillReceiptFormatter.toPrintPayload(
        _sampleSummary(),
        shopName: 'Sharma Kirana Store',
      );
      expect(payload.shopName, 'Sharma Kirana Store');
      expect(payload.billNo, 'BB-1043');
      expect(payload.lines.length, 2);
      expect(payload.lines.first.qtyLabel, '750 g');
      expect(payload.totalPaise, 9000);
      expect(
        payload.tenderSummary,
        'Paid: Cash ₹20.00 | UPI ₹40.00 | Khata ₹30.00',
      );
    });
  });

  group('BillReceiptPdfService', () {
    test('generates valid offline Unicode PDF receipt bytes (F15)', () async {
      final service = BillReceiptPdfService();
      final bytes = await service.buildReceiptPdf(
        _sampleSummary(),
        shopName: 'Sharma Kirana Store',
        shopPhone: '9876543210',
        shopAddress: 'Main Bazaar',
      );

      expect(bytes.length, greaterThan(500));
      expect(ascii.decode(bytes.sublist(0, 5)), '%PDF-');
    });
  });
}
