// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/app/lifecycle_privacy_guard.dart';
import 'package:billbench/services/security/screen_privacy_channel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeScreenPrivacyClient implements ScreenPrivacyClient {
  final List<bool> calls = [];

  @override
  Future<void> setSecure(bool enabled) async {
    calls.add(enabled);
  }
}

void main() {
  testWidgets('LifecyclePrivacyGuard enables FLAG_SECURE and obscures on pause',
      (WidgetTester tester) async {
    final client = _FakeScreenPrivacyClient();

    await tester.pumpWidget(
      MaterialApp(
        home: LifecyclePrivacyGuard(
          privacyClient: client,
          child: const Scaffold(body: Text('Sensitive Ledger')),
        ),
      ),
    );

    expect(client.calls, [true]);
    expect(find.byKey(const Key('privacy_shield_overlay')), findsNothing);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    expect(find.byKey(const Key('privacy_shield_overlay')), findsOneWidget);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(find.byKey(const Key('privacy_shield_overlay')), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    expect(client.calls, [true, false]);
  });
}
