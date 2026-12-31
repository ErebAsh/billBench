// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/customer_repository.dart';
import 'package:billbench/data/repositories/deposit_repository.dart';
import 'package:billbench/features/khata/container_deposits_sheet.dart';
import 'package:billbench/l10n/app_localizations.dart';
import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'ContainerDepositsSheet issues containers, performs partial return & 1:1 exchange, and reconciles liability',
    (WidgetTester tester) async {
      final db = AppDatabase(
        DatabaseConnection(
          NativeDatabase.memory(),
          closeStreamsSynchronously: true,
        ),
      );
      addTearDown(db.close);
      final clock = FixedClock(DateTime.utc(2026, 12, 31, 8, 0));

      final customer = await CustomerRepository(db: db).createCustomer(
        name: 'Mehta Household',
        phone: '9876509876',
      );

      tester.view.physicalSize = const Size(420, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            appClockProvider.overrideWithValue(clock),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: ContainerDepositsSheet(
                customerId: customer.id,
                customerName: customer.name,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Issue 5 Milk Bottles @ ₹10.00 each (₹50.00).
      await tester.enterText(
        find.byKey(const ValueKey<String>('deposit_issue_qty_input')),
        '5',
      );
      final issueBtn = find.byKey(
        const ValueKey<String>('deposit_issue_submit_btn'),
      );
      await tester.ensureVisible(issueBtn);
      await tester.pumpAndSettle();
      await tester.tap(issueBtn);
      await tester.pumpAndSettle();

      final heldQtyWidget = tester.widget<Text>(
        find.byKey(
          const ValueKey<String>('deposit_held_qty_text'),
          skipOffstage: false,
        ),
      );
      expect(heldQtyWidget.data, '5');

      final liabilityWidget = tester.widget<Text>(
        find.byKey(
          const ValueKey<String>('deposit_liability_paise_text'),
          skipOffstage: false,
        ),
      );
      expect(liabilityWidget.data, '₹50.00');

      // Partial return: 2 bottles -> ₹20.00 refund, 3 bottles / ₹30.00 left.
      final returnBtn = find.byKey(
        const ValueKey<String>('deposit_return_btn_milk_bottle'),
      );
      await tester.ensureVisible(returnBtn);
      await tester.pumpAndSettle();
      await tester.tap(returnBtn);
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const ValueKey<String>('deposit_return_qty_input')),
        '2',
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Exact Refund: ₹20.00'), findsOneWidget);

      await tester.tap(
        find.byKey(const ValueKey<String>('deposit_return_confirm_btn')),
      );
      await tester.pumpAndSettle();

      // 1:1 exchange keeps held qty at 3 & liability at ₹30.00.
      final exchangeBtn = find.byKey(
        const ValueKey<String>('deposit_exchange_btn_milk_bottle'),
      );
      await tester.ensureVisible(exchangeBtn);
      await tester.pumpAndSettle();
      await tester.tap(exchangeBtn);
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('deposit_exchange_confirm_btn')),
      );
      await tester.pumpAndSettle();

      final summary = await DepositRepository(db: db, clock: clock)
          .getCustomerDeposits(customer.id);
      expect(summary.totalOutstandingQty, 3);
      expect(summary.totalOutstandingLiabilityPaise, 3000);
      expect(summary.totalExchangedQty, 1);
      expect(summary.isBalanced, isTrue);
    },
  );
}
