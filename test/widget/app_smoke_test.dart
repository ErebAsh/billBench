// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/app/pin_gate_view.dart';
import 'package:billbench/data/repositories/dashboard_repository.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/domain/inventory/expiry_checker.dart';
import 'package:billbench/main.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('First-run launch boots to Setup when shop is unconfigured', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const ProviderScope(child: BillBenchApp()));
    expect(find.text('BillBench Setup'), findsOneWidget);
    expect(find.text('Shop Setup'), findsOneWidget);
  });

  testWidgets('Configured shop boots directly to Home', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          shopConfiguredProvider.overrideWithValue(true),
          shopProfileProvider.overrideWithValue(
            const AsyncData<ShopProfile?>(null),
          ),
          dashboardSummaryProvider.overrideWithValue(
            const AsyncData<DashboardSummary>(DashboardSummary()),
          ),
          expiryAlertsProvider.overrideWithValue(
            const AsyncData<ExpirySummary>(ExpirySummary()),
          ),
        ],
        child: const BillBenchApp(),
      ),
    );
    expect(find.text('BillBench'), findsOneWidget);
    expect(find.text('Home'), findsOneWidget);
  });
}
