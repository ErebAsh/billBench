// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/services/scanner/hid_batch_scanner.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('HidBatchScanner (Phase 90)', () {
    test('aggregates 50-scan HID burst without dropping characters', () {
      final scanner = HidBatchScanner();
      const barcodes = ['8901234567890', 'SP00012', 'SL00099'];

      for (var i = 0; i < 50; i++) {
        final code = barcodes[i % barcodes.length];
        for (var j = 0; j < code.length; j++) {
          expect(scanner.handleCharacter(code[j]), isNull);
        }
        expect(scanner.handleCharacter('\n'), code);
      }

      expect(scanner.totalScans, 50);
      expect(scanner.distinctBarcodes, 3);
      expect(scanner.counts['8901234567890'], 17);
      expect(scanner.counts['SP00012'], 17);
      expect(scanner.counts['SL00099'], 16);

      final drained = scanner.drainBatch();
      expect(drained['8901234567890'], 17);
      expect(scanner.totalScans, 0);
    });
  });
}
