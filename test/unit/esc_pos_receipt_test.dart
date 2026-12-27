// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:convert';

import 'package:billbench/services/printer/esc_pos_receipt_builder.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('EscPosReceiptBuilder (Phase 89)', () {
    const payload = ReceiptPayload(
      shopName: 'Sharma Kirana',
      shopPhone: '9876543210',
      billNo: 'B0042',
      dateLabel: '27-12-2026',
      lines: [
        ReceiptLine(name: 'Sugar', qtyLabel: '500 g', totalPaise: 2200),
        ReceiptLine(name: 'Salt', qtyLabel: '2 pcs', totalPaise: 5000),
      ],
      totalPaise: 7200,
      cashPaise: 5000,
      upiPaise: 2200,
    );

    test('formats 58mm (32-col) and 80mm (48-col) receipts with exact column alignment, init, and cut bytes',
        () {
      final mm58 = EscPosReceiptBuilder.buildBytes(
        payload,
        paperWidth: ReceiptPaperWidth.mm58,
      );
      expect(mm58.take(2), [0x1B, 0x40]);
      expect(mm58.skip(mm58.length - 4), [0x1D, 0x56, 0x42, 0x00]);
      final decoded58 = utf8.decode(mm58, allowMalformed: true);
      expect(decoded58, contains('-' * 32));
      expect(decoded58, contains('Sharma Kirana'));
      expect(decoded58, contains('Cash'));
      expect(decoded58, contains('UPI'));

      final mm80 = EscPosReceiptBuilder.buildBytes(
        payload,
        paperWidth: ReceiptPaperWidth.mm80,
      );
      final decoded80 = utf8.decode(mm80, allowMalformed: true);
      expect(decoded80, contains('-' * 48));
    });

    test('formatTwoColumn respects exact column width for both 32 and 48 cols', () {
      expect(
        EscPosReceiptBuilder.formatTwoColumn('Sugar (500 g)', '₹22.00', 32).length,
        32,
      );
      expect(
        EscPosReceiptBuilder.formatTwoColumn('Basmati Rice (5 kg)', '₹450.00', 48).length,
        48,
      );
    });

    test('embeds ESC/POS GS ( k UPI QR commands when upiId is configured', () {
      const upiPayload = ReceiptPayload(
        shopName: 'Sharma Kirana',
        billNo: 'B0099',
        dateLabel: '27-12-2026',
        lines: [
          ReceiptLine(name: 'Tea', qtyLabel: '250 g', totalPaise: 12000),
        ],
        totalPaise: 12000,
        upiPaise: 12000,
        upiId: 'sharma@upi',
      );

      final bytes = EscPosReceiptBuilder.buildBytes(
        upiPayload,
        paperWidth: ReceiptPaperWidth.mm80,
      );
      final decoded = utf8.decode(bytes, allowMalformed: true);
      expect(decoded, contains('Scan & Pay via UPI'));
      expect(decoded, contains('upi://pay?pa=sharma%40upi'));
      expect(decoded, contains('am=120.00'));
      // Verify GS ( k sequence [0x1D, 0x28, 0x6B] exists in byte stream.
      expect(
        bytes.toList(),
        containsAllInOrder(<int>[0x1D, 0x28, 0x6B, 0x04, 0x00, 0x31, 0x41, 0x32, 0x00]),
      );
    });

    test('buildBarcodeBatchBytes emits GS k Code 128 commands repeated across copies', () {
      final batchBytes = EscPosReceiptBuilder.buildBarcodeBatchBytes(
        const <EscPosBarcodeLabel>[
          EscPosBarcodeLabel(
            code: 'SL42',
            title: 'Toor Dal',
            qtyLabel: '750 g',
            pricePaise: 3300,
            copies: 2,
          ),
          EscPosBarcodeLabel(
            code: 'SP10',
            title: 'Bath Soap',
            pricePaise: 3000,
          ),
        ],
        paperWidth: ReceiptPaperWidth.mm58,
      );

      final decoded = utf8.decode(batchBytes, allowMalformed: true);
      expect('{BSL42'.allMatches(decoded).length, 2);
      expect(decoded, contains('{BSP10'));
      expect(decoded, contains('₹33.00'));
      expect(decoded, contains('₹30.00'));
      expect(batchBytes.skip(batchBytes.length - 4), [0x1D, 0x56, 0x42, 0x00]);
    });
  });
}
