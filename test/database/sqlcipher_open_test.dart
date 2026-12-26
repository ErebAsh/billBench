// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:typed_data';

import 'package:billbench/data/database/encrypted_executor.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('EncryptedDriftExecutorFactory', () {
    test('formatHexKey formats 32-byte key as SQLCipher x-literal', () {
      final key = Uint8List.fromList(List<int>.generate(32, (i) => i));
      final formatted = EncryptedDriftExecutorFactory.formatHexKey(key);
      expect(formatted, startsWith("x'"));
      expect(formatted, endsWith("'"));
      expect(formatted.length, 2 + 64 + 1);
      expect(
        formatted,
        "x'000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f'",
      );
    });

    test('formatHexKey rejects non-32-byte keys', () {
      expect(
        () => EncryptedDriftExecutorFactory.formatHexKey(Uint8List(16)),
        throwsArgumentError,
      );
    });

    test('mapCipherException maps wrong key and corruption errors', () {
      expect(
        EncryptedDriftExecutorFactory.mapCipherException(
          Exception('SqliteException(26): file is not a database'),
        ),
        isA<WrongKeyFailure>(),
      );
      expect(
        EncryptedDriftExecutorFactory.mapCipherException(
          Exception('database disk image is malformed'),
        ),
        isA<CorruptCipherFailure>(),
      );
      expect(
        EncryptedDriftExecutorFactory.mapCipherException(
          Exception('disk full'),
        ),
        isA<CipherDatabaseFailure>(),
      );
    });
  });
}
