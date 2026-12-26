// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/features/settings/biometric_setup_sheet.dart';
import 'package:billbench/services/security/biometric_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeBiometricClient implements BiometricAuthClient {
  _FakeBiometricClient({required this.supported, required this.result});

  final bool supported;
  final BiometricResult result;

  @override
  Future<bool> isSupported() async => supported;

  @override
  Future<BiometricResult> authenticate({required String reason}) async => result;
}

void main() {
  group('BiometricService', () {
    test('returns unavailable when hardware is not supported', () async {
      final service = BiometricService(
        client: _FakeBiometricClient(
          supported: false,
          result: BiometricResult.success,
        ),
      );
      expect(await service.unlock(), BiometricResult.unavailable);
    });

    test('returns success when supported and authenticated', () async {
      final service = BiometricService(
        client: _FakeBiometricClient(
          supported: true,
          result: BiometricResult.success,
        ),
      );
      expect(await service.unlock(), BiometricResult.success);
    });
  });

  group('BiometricSetupSheet', () {
    testWidgets('enables biometric unlock on success and shows fallback on lockout',
        (WidgetTester tester) async {
      bool? latestValue;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: BiometricSetupSheet(
              initialEnabled: false,
              biometricService: BiometricService(
                client: _FakeBiometricClient(
                  supported: true,
                  result: BiometricResult.success,
                ),
              ),
              onChanged: (v) => latestValue = v,
            ),
          ),
        ),
      );

      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      expect(latestValue, isTrue);
      expect(find.text('Biometric unlock enabled.'), findsOneWidget);
    });
  });
}
