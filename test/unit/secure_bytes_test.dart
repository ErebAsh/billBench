// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:typed_data';

import 'package:billbench/services/security/key_scope.dart';
import 'package:billbench/services/security/secure_bytes.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('SecureBytes', () {
    test('dispose zeroes underlying buffer and blocks further access', () {
      final secure = SecureBytes.fromList(List<int>.generate(32, (i) => i + 1));
      final rawRef = secure.bytes;
      expect(rawRef.any((b) => b != 0), isTrue);

      secure.dispose();
      expect(secure.isDisposed, isTrue);
      expect(rawRef.every((b) => b == 0), isTrue);
      expect(() => secure.bytes, throwsStateError);
    });
  });

  group('KeyScope', () {
    test('withKey zeroes buffer on normal return and on exception', () async {
      late Uint8List capturedRef;
      final result = await KeyScope.withKey<int>(
        acquire: () async => SecureBytes.fromList(List<int>.filled(32, 0xAA)),
        action: (key) async {
          capturedRef = key;
          expect(key.every((b) => b == 0xAA), isTrue);
          return 42;
        },
      );
      expect(result, 42);
      expect(capturedRef.every((b) => b == 0), isTrue);

      await expectLater(
        () => KeyScope.withKey<void>(
          acquire: () async => SecureBytes.fromList(List<int>.filled(32, 0xBB)),
          action: (key) async {
            capturedRef = key;
            throw StateError('boom');
          },
        ),
        throwsStateError,
      );
      expect(capturedRef.every((b) => b == 0), isTrue);
    });
  });
}
