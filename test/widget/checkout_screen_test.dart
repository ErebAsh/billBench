// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/app/router.dart';
import 'package:billbench/app/theme.dart';
import 'package:billbench/app/tokens.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/bill_repository.dart';
import 'package:billbench/data/repositories/customer_repository.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/features/billing/billing_screen.dart';
import 'package:billbench/features/billing/state/cart_notifier.dart';
import 'package:billbench/services/security/pin_hasher.dart';
import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late ProductRepository productRepo;
  late BillRepository billRepo;
  late CustomerRepository customerRepo;

  setUp(() async {
    db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    await ShopRepository(
      db: db,
      pinHasher: PinHasher(iterations: 1000),
    ).saveInitialSetup(
      name: 'Sharma Kirana',
      language: 'en',
      pin: '1234',
      upiId: 'sharma.kirana@upi',
    );
    final clock = FixedClock(DateTime.utc(2026, 12, 10, 15, 0));
    productRepo = ProductRepository(db: db);
    billRepo = BillRepository(db: db, clock: clock);
    customerRepo = CustomerRepository(db: db);
  });

  tearDown(() async {
    await db.close();
  });

  testWidgets(
    'F10, T6, T7 & T8: CheckoutScreen validates discount/split/customer, creates Khata customer, saves ₹500 split & navigates to BillDetail',
    (WidgetTester tester) async {
      final oil = await productRepo.upsertProduct(
        const ProductUpsertInput(
          name: 'Mustard Oil 1L',
          unit: ProductUnit.piece,
          pricePaise: 10000,
          stockQty: 12,
        ),
      );

      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            appClockProvider.overrideWithValue(
              FixedClock(DateTime.utc(2026, 12, 10, 15, 0)),
            ),
            shopConfiguredProvider.overrideWithValue(true),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            onGenerateRoute: AppRouter.onGenerateRoute,
            home: const BillingScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Populate active cart with ₹500.00 (5 x ₹100.00) and navigate to Checkout.
      final container = ProviderScope.containerOf(
        tester.element(find.byType(BillingScreen)),
      );
      container.read(cartProvider.notifier).addManualProduct(oil, qty: 5);
      await tester.pumpAndSettle();
      expect(find.text('TOTAL ₹500.00'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey<String>('billing_checkout_btn')));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey<String>('checkout_subtotal_text')), findsOneWidget);
      expect(
        tester
            .getSize(find.byKey(const ValueKey<String>('checkout_complete_btn')))
            .height,
        greaterThanOrEqualTo(AppTokens.minTouchTarget),
      );

      // T8: Discount exceeding subtotal shows error and rejects completion.
      await tester.enterText(
        find.byKey(const ValueKey<String>('checkout_discount_input')),
        '600',
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Discount cannot exceed subtotal'), findsWidgets);

      final completeBtn =
          find.byKey(const ValueKey<String>('checkout_complete_btn'));
      await tester.tap(completeBtn);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey<String>('checkout_error_banner')), findsOneWidget);

      // Reset discount to ₹0.
      await tester.enterText(
        find.byKey(const ValueKey<String>('checkout_discount_input')),
        '',
      );
      await tester.pumpAndSettle();

      // T7: Mismatched split tender (Cash ₹200 + UPI ₹100 + Khata ₹100 = ₹400 != ₹500).
      await tester.tap(find.byKey(const ValueKey<String>('checkout_mode_split')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey<String>('checkout_cash_input')),
        '200',
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('checkout_upi_input')),
        '100',
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('checkout_khata_input')),
        '100',
      );
      await tester.pumpAndSettle();
      expect(find.text('Split Sum: ₹400.00'), findsOneWidget);
      expect(find.text('Diff: ₹100.00'), findsOneWidget);

      await tester.tap(completeBtn);
      await tester.pumpAndSettle();
      expect(find.textContaining('must add up to ₹500.00'), findsOneWidget);

      // T6: Set balanced ₹500 split (Cash ₹200 + UPI ₹100 + Khata ₹200), still missing customer.
      await tester.enterText(
        find.byKey(const ValueKey<String>('checkout_khata_input')),
        '200',
      );
      await tester.pumpAndSettle();
      expect(find.text('Balanced'), findsOneWidget);
      final newCustomerBtn =
          find.byKey(const ValueKey<String>('checkout_new_customer_btn'));
      await tester.ensureVisible(newCustomerBtn);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('checkout_customer_required_hint')),
        findsOneWidget,
      );

      await tester.tap(completeBtn);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('checkout_error_banner')),
        findsOneWidget,
      );

      // Create Khata customer via "+ New" with ₹150 limit -> triggers credit limit warning.
      await tester.tap(newCustomerBtn);
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const ValueKey<String>('new_customer_name_input')),
        'Ramesh Verma',
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('new_customer_limit_input')),
        '150',
      );
      await tester.tap(find.byKey(const ValueKey<String>('new_customer_save_btn')));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('checkout_credit_limit_warning')),
        findsOneWidget,
      );

      // Complete balanced bill with ₹100 UPI -> confirms soft credit override -> shows UPI QR modal -> Payment Received -> navigates to Bill #1 detail.
      await tester.tap(completeBtn);
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('checkout_credit_override_dialog')),
        findsOneWidget,
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('checkout_credit_override_confirm_btn')),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey<String>('upi_qr_dialog')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey<String>('upi_qr_confirm_btn')));
      await tester.pumpAndSettle();

      expect(find.text('Bill #BB-1001'), findsOneWidget);
      expect(container.read(cartProvider).isEmpty, isTrue);

      final saved = await billRepo.getBillDetail(1);
      expect(saved, isNotNull);
      expect(saved!.bill.billNo, 'BB-1001');
      expect(saved.bill.totalPaise, 50000);
      expect(saved.cashPaise, 20000);
      expect(saved.upiPaise, 10000);
      expect(saved.khataPaise, 20000);
      expect(
        (await customerRepo.listCustomersWithBalance()).single.balancePaise,
        20000,
      );
    },
  );
}
