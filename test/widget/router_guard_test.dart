// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/app/pin_gate_view.dart';
import 'package:billbench/app/router.dart';
import 'package:billbench/app/tokens.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/bill_repository.dart';
import 'package:billbench/data/repositories/customer_repository.dart';
import 'package:billbench/data/repositories/dashboard_repository.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'First-run guard redirects /home and /billing to Setup when shop missing',
    (WidgetTester tester) async {
      final navKey = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            shopConfiguredProvider.overrideWithValue(false),
          ],
          child: BillBenchApp(navigatorKey: navKey),
        ),
      );

      unawaited(AppRouter.goToBilling(navKey.currentContext!));
      await tester.pumpAndSettle();

      expect(find.text('BillBench Setup'), findsOneWidget);
      expect(find.text('Billing'), findsNothing);
    },
  );

  testWidgets(
    'Unauthenticated sensitive routes display PinGateView and unlock on valid PIN',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final navKey = GlobalKey<NavigatorState>();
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
            customersWithBalanceProvider.overrideWithValue(
              const AsyncData<List<CustomerSummary>>(<CustomerSummary>[]),
            ),
            pinVerifierProvider.overrideWithValue(
              (String pin) async => pin == '1234',
            ),
          ],
          child: BillBenchApp(navigatorKey: navKey),
        ),
      );

      // Verify protected routes prompt for PIN.
      final protectedCalls = <({String label, Future<void> Function() open})>[
        (
          label: 'Khata',
          open: () => AppRouter.goToKhataList(navKey.currentContext!),
        ),
        (
          label: 'Customer Ledger',
          open: () => AppRouter.goToCustomerLedger(
            navKey.currentContext!,
            args: const CustomerLedgerArgs(customerId: 7),
          ),
        ),
        (
          label: 'Reports',
          open: () => AppRouter.goToReports(navKey.currentContext!),
        ),
        (
          label: 'Backup Restore',
          open: () => AppRouter.goToBackupRestore(navKey.currentContext!),
        ),
      ];

      for (final entry in protectedCalls) {
        unawaited(entry.open());
        await tester.pumpAndSettle();

        expect(find.text('Enter Shopkeeper PIN'), findsOneWidget);
        expect(find.text('Required to open: ${entry.label}'), findsOneWidget);

        await tester.tap(find.byKey(const ValueKey<String>('pin_cancel_btn')));
        await tester.pumpAndSettle();
      }

      // Open Khata and verify keypad button sizes >= 48x48 dp.
      unawaited(AppRouter.goToKhataList(navKey.currentContext!));
      await tester.pumpAndSettle();

      for (final keyId in ['0', '1', '5', '9', 'clear', 'backspace']) {
        final size = tester.getSize(
          find.byKey(ValueKey<String>('pin_key_$keyId')),
        );
        expect(size.width, greaterThanOrEqualTo(AppTokens.minTouchTarget));
        expect(size.height, greaterThanOrEqualTo(AppTokens.minTouchTarget));
      }

      // Enter wrong PIN 9999 -> denied with error message.
      for (final d in ['9', '9', '9', '9']) {
        await tester.tap(find.byKey(ValueKey<String>('pin_key_$d')));
      }
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey<String>('pin_unlock_btn')));
      await tester.pumpAndSettle();

      expect(find.text('Incorrect PIN. Please try again.'), findsOneWidget);
      expect(find.text('Enter Shopkeeper PIN'), findsOneWidget);

      // Enter valid PIN 1234 -> unlocks Khata screen.
      for (final d in ['1', '2', '3', '4']) {
        await tester.tap(find.byKey(ValueKey<String>('pin_key_$d')));
      }
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey<String>('pin_unlock_btn')));
      await tester.pumpAndSettle();

      expect(find.text('Enter Shopkeeper PIN'), findsNothing);
      expect(
        find.text('Total Shop Receivables'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'Non-sensitive routes open directly without PIN when shop is configured',
    (WidgetTester tester) async {
      final navKey = GlobalKey<NavigatorState>();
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
            allProductsProvider.overrideWithValue(
              const AsyncData<List<ProductRow>>(<ProductRow>[]),
            ),
            activeProductsProvider.overrideWithValue(
              const AsyncData<List<ProductRow>>(<ProductRow>[]),
            ),
            billDetailProvider(42).overrideWithValue(
              const AsyncData<SavedBillSummary?>(null),
            ),
          ],
          child: BillBenchApp(navigatorKey: navKey),
        ),
      );

      final directRoutes = <({String expectedText, Future<void> Function() open})>[
        (
          expectedText: 'Bill cart is empty',
          open: () => AppRouter.goToBilling(navKey.currentContext!),
        ),
        (
          expectedText: 'No products added yet',
          open: () => AppRouter.goToProducts(navKey.currentContext!),
        ),
        (
          expectedText: '8901058001122',
          open: () => AppRouter.goToProductForm(
            navKey.currentContext!,
            args: const ProductFormArgs(prefilledBarcode: '8901058001122'),
          ),
        ),
        (
          expectedText: 'Add a product before printing labels',
          open: () => AppRouter.goToLabelMaker(navKey.currentContext!),
        ),
        (
          expectedText: 'No items in cart to check out.',
          open: () => AppRouter.goToCheckout(navKey.currentContext!),
        ),
        (
          expectedText: 'Bill #42',
          open: () => AppRouter.goToBillDetail(
            navKey.currentContext!,
            args: const BillDetailArgs(billId: 42),
          ),
        ),
        (
          expectedText: 'SHOP & SECURITY',
          open: () => AppRouter.goToSettings(navKey.currentContext!),
        ),
        (
          expectedText: 'A4 PDF Only Mode Active',
          open: () => AppRouter.goToPrinterSettings(navKey.currentContext!),
        ),
        (
          expectedText: 'GNU AGPL-3.0-or-later',
          open: () => AppRouter.goToAbout(navKey.currentContext!),
        ),
      ];

      for (final item in directRoutes) {
        unawaited(item.open());
        await tester.pumpAndSettle();
        expect(find.text('Enter Shopkeeper PIN'), findsNothing);
        expect(find.text(item.expectedText), findsOneWidget);
      }
    },
  );
}
