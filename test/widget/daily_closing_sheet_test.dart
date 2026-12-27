// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/app/router.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/bill_repository.dart';
import 'package:billbench/data/repositories/closing_repository.dart';
import 'package:billbench/data/repositories/customer_repository.dart';
import 'package:billbench/data/repositories/dashboard_repository.dart';
import 'package:billbench/data/repositories/khata_repository.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/domain/pricing/bill_calculator.dart';
import 'package:billbench/main.dart';
import 'package:billbench/services/security/pin_hasher.dart';
import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late FixedClock clock;
  late ShopRepository shopRepo;
  late ProductRepository productRepo;
  late CustomerRepository customerRepo;
  late BillRepository billRepo;
  late KhataRepository khataRepo;
  late ClosingRepository closingRepo;

  setUp(() async {
    db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    clock = FixedClock(DateTime(2026, 12, 10, 21, 0));
    shopRepo = ShopRepository(
      db: db,
      pinHasher: PinHasher(iterations: 1000),
    );
    await shopRepo.saveInitialSetup(
      name: 'Sharma Kirana',
      language: 'en',
      pin: '1234',
      upiId: 'sharma.kirana@upi',
    );
    productRepo = ProductRepository(db: db);
    customerRepo = CustomerRepository(db: db);
    billRepo = BillRepository(db: db, clock: clock, shopRepository: shopRepo);
    khataRepo = KhataRepository(db: db, clock: clock);
    closingRepo = ClosingRepository(db: db, clock: clock);
  });

  tearDown(() async {
    await db.close();
  });

  testWidgets(
    'U3: ReportsScreen opens DailyClosingSheet, computes live expected cash and variance, and persists day_closings',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final item = await productRepo.upsertProduct(
        const ProductUpsertInput(
          name: 'Atta',
          unit: ProductUnit.piece,
          pricePaise: 20000,
          stockQty: 100,
        ),
      );
      final ramesh = await customerRepo.createCustomer(name: 'Ramesh');

      // ₹200.00 Cash sale + ₹50.00 Cash Khata repayment = ₹250.00 cash received.
      await billRepo.saveBill(
        CheckoutDraft(
          lines: <CartLine>[
            CartLine(
              productId: item.id,
              nameSnapshot: item.name,
              unit: ProductUnit.piece,
              unitPricePaise: 20000,
              qty: 1,
            ),
          ],
          discountPaise: 0,
          cashPaise: 20000,
          upiPaise: 0,
          khataPaise: 0,
        ),
      );
      await khataRepo.recordRepayment(
        customerId: ramesh.id,
        amountPaise: 5000,
        method: 'cash',
      );

      final navKey = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            appClockProvider.overrideWithValue(clock),
            shopRepositoryProvider.overrideWithValue(shopRepo),
            pinVerifierProvider.overrideWithValue(
              (String pin) => shopRepo.verifyPin(pin),
            ),
            shopConfiguredProvider.overrideWithValue(true),
            shopProfileProvider.overrideWithValue(
              const AsyncData<ShopProfile?>(null),
            ),
            dashboardSummaryProvider.overrideWithValue(
              const AsyncData<DashboardSummary>(DashboardSummary()),
            ),
          ],
          child: BillBenchApp(navigatorKey: navKey),
        ),
      );
      await tester.pumpAndSettle();

      unawaited(AppRouter.goToReports(navKey.currentContext!));
      await tester.pumpAndSettle();

      for (final d in <String>['1', '2', '3', '4']) {
        await tester.tap(find.byKey(ValueKey<String>('pin_key_$d')));
      }
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey<String>('pin_unlock_btn')));
      await tester.pumpAndSettle();

      final dailyClosingBtn =
          find.byKey(const ValueKey<String>('reports_daily_closing_btn'));
      await tester.scrollUntilVisible(
        dailyClosingBtn,
        250,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.ensureVisible(dailyClosingBtn);
      await tester.pumpAndSettle();
      await tester.tap(dailyClosingBtn);
      await tester.pumpAndSettle();

      expect(find.text('Daily Closing (10 Dec 2026)'), findsOneWidget);

      // Opening 500 + 250 received - 100 paid out = 650.00 expected.
      await tester.enterText(
        find.byKey(const ValueKey<String>('closing_opening_cash_input')),
        '500',
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('closing_cash_out_input')),
        '100',
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('closing_counted_cash_input')),
        '650',
      );
      await tester.pumpAndSettle();

      expect(find.text('₹650.00'), findsOneWidget);
      expect(find.text('₹0.00 (Matched)'), findsOneWidget);

      await tester.enterText(
        find.byKey(const ValueKey<String>('closing_note_input')),
        'Drawer balanced cleanly',
      );
      await tester.ensureVisible(
        find.byKey(const ValueKey<String>('closing_save_btn')),
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('closing_save_btn')),
      );
      await tester.pumpAndSettle();

      final saved = (await closingRepo.getPreview('2026-12-10')).existingClosing;
      expect(saved, isNotNull);
      expect(saved!.openingCashPaise, 50000);
      expect(saved.cashOutPaise, 10000);
      expect(saved.expectedCashPaise, 65000);
      expect(saved.countedCashPaise, 65000);
      expect(saved.note, 'Drawer balanced cleanly');
    },
  );
}
