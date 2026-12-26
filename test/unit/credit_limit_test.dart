// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/app/router.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/customer_repository.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/domain/khata/credit_limit_checker.dart';
import 'package:billbench/features/billing/state/cart_notifier.dart';
import 'package:billbench/main.dart';
import 'package:billbench/services/security/pin_hasher.dart';
import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('CreditLimitChecker triggers warning strictly at exact >1 paisa over limit', () {
    // No limit -> never exceeded
    expect(
      CreditLimitChecker.evaluate(
        currentBalancePaise: 50000,
        additionalKhataPaise: 10000,
        creditLimitPaise: null,
      ).isExceeded,
      isFalse,
    );

    // Exact boundary: 40000 + 10000 == 50000 -> NOT exceeded
    final atBoundary = CreditLimitChecker.evaluate(
      currentBalancePaise: 40000,
      additionalKhataPaise: 10000,
      creditLimitPaise: 50000,
    );
    expect(atBoundary.isExceeded, isFalse);
    expect(atBoundary.projectedBalancePaise, 50000);
    expect(atBoundary.excessPaise, 0);

    // 1 paisa over limit: 40000 + 10001 == 50001 -> exceeded by 1 paisa
    final onePaisaOver = CreditLimitChecker.evaluate(
      currentBalancePaise: 40000,
      additionalKhataPaise: 10001,
      creditLimitPaise: 50000,
    );
    expect(onePaisaOver.isExceeded, isTrue);
    expect(onePaisaOver.excessPaise, 1);

    // Already over limit, but paying Cash/UPI (additionalKhataPaise == 0) -> allowed without warning
    expect(
      CreditLimitChecker.evaluate(
        currentBalancePaise: 70000,
        additionalKhataPaise: 0,
        creditLimitPaise: 50000,
      ).isExceeded,
      isFalse,
    );
  });

  testWidgets('CheckoutScreen prompts soft credit-limit override on excess Khata and allows explicit owner confirmation', (
    WidgetTester tester,
  ) async {
    final db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    addTearDown(db.close);
    final clock = FixedClock(DateTime(2026, 12, 27, 15, 0));

    await ShopRepository(
      db: db,
      pinHasher: PinHasher(iterations: 1000),
    ).saveInitialSetup(name: 'Credit Shop', language: 'en', pin: '1234');

    final item = await ProductRepository(db: db, clock: clock).upsertProduct(
      const ProductUpsertInput(
        name: 'Rice 5kg',
        unit: ProductUnit.piece,
        pricePaise: 30000,
        stockQty: 10,
      ),
    );
    final customer = await CustomerRepository(db: db).createCustomer(
      name: 'Rohan Credit',
      creditLimitPaise: 25000,
    );

    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final navKey = GlobalKey<NavigatorState>();
    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        appClockProvider.overrideWithValue(clock),
        shopConfiguredProvider.overrideWithValue(true),
      ],
    );
    addTearDown(container.dispose);

    container.read(cartProvider.notifier).addManualProduct(item, qty: 1);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: BillBenchApp(navigatorKey: navKey),
      ),
    );
    await tester.pumpAndSettle();

    unawaited(AppRouter.goToCheckout(navKey.currentContext!));
    await tester.pumpAndSettle();

    // Select Khata tender and customer Rohan (₹300.00 > ₹250.00 limit)
    await tester.tap(find.byKey(const ValueKey<String>('checkout_mode_khata')));
    await tester.pumpAndSettle();

    await tester.ensureVisible(
      find.byKey(const ValueKey<String>('checkout_customer_dropdown')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(ValueKey<String>('pinned_customer_chip_${customer.id}')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>('checkout_credit_limit_warning')), findsOneWidget);

    // Tapping Complete prompts soft override dialog; Cancel aborts without saving.
    await tester.tap(find.byKey(const ValueKey<String>('checkout_complete_btn')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>('checkout_credit_override_dialog')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('checkout_credit_override_cancel_btn')));
    await tester.pumpAndSettle();
    expect(await db.select(db.bills).get(), isEmpty);

    // Tapping Allow & Save finalizes the Khata bill cleanly.
    await tester.tap(find.byKey(const ValueKey<String>('checkout_complete_btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('checkout_credit_override_confirm_btn')));
    await tester.pumpAndSettle();

    final savedBills = await db.select(db.bills).get();
    expect(savedBills, hasLength(1));
    expect(savedBills.single.totalPaise, 30000);
  });
}
