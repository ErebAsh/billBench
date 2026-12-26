// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:typed_data';

import 'package:billbench/domain/digital_bill/bill_fragment_hmac.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('BillFragmentHmac', () {
    final key = Uint8List.fromList(List<int>.generate(32, (i) => i + 5));

    test('signPayload and verifyPayload succeed for untampered fragment', () async {
      const payload = 'v1_encoded_bill_payload_abc123';
      final signed = await BillFragmentHmac.signPayload(payload, key);

      expect(signed, startsWith('$payload.'));
      expect(await BillFragmentHmac.verifyPayload(signed, key), isTrue);
    });

    test('verifyPayload rejects tampered payload, wrong key, or missing tag', () async {
      const payload = 'v1_encoded_bill_payload_abc123';
      final signed = await BillFragmentHmac.signPayload(payload, key);

      final tampered = 'v1_encoded_bill_payload_abc124${signed.substring(payload.length)}';
      expect(await BillFragmentHmac.verifyPayload(tampered, key), isFalse);

      final wrongKey = Uint8List.fromList(List<int>.filled(32, 99));
      expect(await BillFragmentHmac.verifyPayload(signed, wrongKey), isFalse);

      expect(await BillFragmentHmac.verifyPayload(payload, key), isFalse);
    });
  });
}
