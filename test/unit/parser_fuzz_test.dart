// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:math';
import 'dart:typed_data';

import 'package:billbench/core/money/paise_formatter.dart';
import 'package:billbench/domain/digital_bill/bill_fragment_hmac.dart';
import 'package:billbench/services/backup/backup_envelope.dart';
import 'package:flutter_test/flutter_test.dart';

String _randomFuzzString(Random rng, int maxLen) {
  const alphabet =
      '0123456789.,-₹ \t\n\rabcXYZ._!@#\$%^&*()[]{}अआइईउऊएऐओऔकखगघ';
  final len = rng.nextInt(maxLen);
  final buf = StringBuffer();
  for (var i = 0; i < len; i++) {
    buf.write(alphabet[rng.nextInt(alphabet.length)]);
  }
  return buf.toString();
}

void main() {
  group('Phase 96 Parser & Decoder Fuzz Suite', () {
    test('PaiseFormatter.parseInput handles 5,000 fuzzed strings without crashing',
        () {
      final rng = Random(20261227);
      for (var i = 0; i < 5000; i++) {
        final input = _randomFuzzString(rng, 40);
        try {
          final result = PaiseFormatter.parseInput(input);
          if (result != null) {
            expect(result, greaterThanOrEqualTo(0));
          }
        } on FormatException {
          // Expected for malformed inputs
        } on ArgumentError {
          // Expected for out-of-range inputs
        }
      }
    });

    test('BillFragmentHmac.verifyPayload handles 2,500 fuzzed inputs cleanly',
        () async {
      final rng = Random(20261228);
      final key = Uint8List.fromList(List<int>.generate(32, (i) => i));
      for (var i = 0; i < 2500; i++) {
        final input = _randomFuzzString(rng, 80);
        final ok = await BillFragmentHmac.verifyPayload(input, key);
        expect(ok, isA<bool>());
      }
    });

    test('BackupEnvelopeV2.decode handles 2,500 fuzzed byte arrays cleanly', () {
      final rng = Random(20261229);
      for (var i = 0; i < 2500; i++) {
        final len = rng.nextInt(128);
        final bytes = Uint8List.fromList(
          List<int>.generate(len, (_) => rng.nextInt(256)),
        );
        try {
          BackupEnvelopeV2.decode(bytes);
        } on InvalidBackupEnvelopeException {
          // Expected for invalid envelopes
        }
      }
    });
  });
}
