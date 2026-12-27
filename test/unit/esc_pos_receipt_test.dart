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

    test('formats 58mm (32-col) and 80mm (48-col) receipts with init and cut bytes',
        () {
      final mm58 = EscPosReceiptBuilder.buildBytes(
        payload,
        paperWidth: ReceiptPaperWidth.mm58,
      );
      expect(mm58.take(2), [0x1B, 0x40]);
      expect(mm58.skip(mm58.length - 4), [0x1D, 0x56, 0x42, 0x00]);
      expect(utf8.decode(mm58, allowMalformed: true), contains('-' * 32));

      final mm80 = EscPosReceiptBuilder.buildBytes(
        payload,
        paperWidth: ReceiptPaperWidth.mm80,
      );
      expect(utf8.decode(mm80, allowMalformed: true), contains('-' * 48));
    });

    test('formatTwoColumn respects exact column width', () {
      final line = EscPosReceiptBuilder.formatTwoColumn('Sugar (500 g)', '22.00', 32);
      expect(line.length, 32);
    });
  });
}
