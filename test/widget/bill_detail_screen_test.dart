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
import 'package:billbench/domain/pricing/bill_calculator.dart';
import 'package:billbench/features/bills/bill_detail_screen.dart';
import 'package:billbench/services/security/pin_hasher.dart';
import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late ShopRepository shopRepo;
  late ProductRepository productRepo;
  late CustomerRepository customerRepo;
  late BillRepository billRepo;

  setUp(() async {
    db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    final clock = FixedClock(DateTime.utc(2026, 12, 10, 19, 15));
    shopRepo = ShopRepository(
      db: db,
      pinHasher: PinHasher(iterations: 1000),
    );
    await shopRepo.saveInitialSetup(
      name: 'Sharma Kirana',
      language: 'en',
      pin: '1234',
    );
    productRepo = ProductRepository(db: db);
    customerRepo = CustomerRepository(db: db);
    billRepo = BillRepository(
      db: db,
      clock: clock,
      shopRepository: shopRepo,
    );
  });

  tearDown(() async {
    await db.close();
  });

  testWidgets(
    'T10: BillDetailScreen renders snapshot bill, validates PIN cancel dialog, displays refund summary & updates status to CANCELLED',
    (WidgetTester tester) async {
      final sugar = await productRepo.upsertProduct(
        const ProductUpsertInput(
          name: 'Sugar',
          unit: ProductUnit.kg,
          pricePaise: 4400,
          stockQty: 2000,
        ),
      );
      final soap = await productRepo.upsertProduct(
        const ProductUpsertInput(
          name: 'Soap Lux',
          unit: ProductUnit.piece,
          pricePaise: 3000,
          stockQty: 10,
        ),
      );
      final customer = await customerRepo.createCustomer(name: 'Ramesh Verma');

      // 750g Sugar (₹33.00) + 2pc Soap (₹60.00) = ₹93.00, Discount ₹3.00 -> Total ₹90.00
      final saved = await billRepo.saveBill(
        CheckoutDraft(
          lines: <CartLine>[
            CartLine(
              productId: sugar.id,
              nameSnapshot: sugar.name,
              unit: ProductUnit.kg,
              unitPricePaise: sugar.pricePaise,
              qty: 750,
            ),
            CartLine(
              productId: soap.id,
              nameSnapshot: soap.name,
              unit: ProductUnit.piece,
              unitPricePaise: soap.pricePaise,
              qty: 2,
            ),
          ],
          discountPaise: 300,
          cashPaise: 2000,
          upiPaise: 4000,
          khataPaise: 3000,
          customerId: customer.id,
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
            shopRepositoryProvider.overrideWithValue(shopRepo),
            billRepositoryProvider.overrideWithValue(billRepo),
            shopConfiguredProvider.overrideWithValue(true),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            onGenerateRoute: AppRouter.onGenerateRoute,
            home: BillDetailScreen(billId: saved.bill.id),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Bill #BB-1001'), findsOneWidget);
      expect(find.text('FINAL'), findsOneWidget);
      expect(find.text('Customer: Ramesh Verma'), findsOneWidget);
      expect(find.text('Sugar'), findsOneWidget);
      expect(find.text('Soap Lux'), findsOneWidget);
      expect(find.text('Paid: Cash ₹20.00 | UPI ₹40.00 | Khata ₹30.00'), findsOneWidget);

      final cancelBtn = find.byKey(const ValueKey<String>('bill_cancel_btn'));
      expect(
        tester.getSize(cancelBtn).height,
        greaterThanOrEqualTo(AppTokens.minTouchTarget),
      );

      // Open PIN cancel dialog and reject wrong PIN first.
      await tester.tap(cancelBtn);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('bill_cancel_pin_dialog')),
        findsOneWidget,
      );

      await tester.enterText(
        find.byKey(const ValueKey<String>('bill_cancel_pin_input')),
        '0000',
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('bill_cancel_confirm_btn')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Incorrect shopkeeper PIN.'), findsOneWidget);

      // Enter valid PIN -> cancels bill and shows refund/restoration dialog.
      await tester.enterText(
        find.byKey(const ValueKey<String>('bill_cancel_pin_input')),
        '1234',
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('bill_cancel_confirm_btn')),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('bill_cancel_summary_dialog')),
        findsOneWidget,
      );
      expect(find.textContaining('Khata reversed: -₹30.00'), findsOneWidget);
      expect(
        find.textContaining('Refund to customer: Cash ₹20.00 + UPI ₹40.00'),
        findsOneWidget,
      );

      await tester.tap(
        find.byKey(const ValueKey<String>('bill_cancel_done_btn')),
      );
      await tester.pumpAndSettle();

      // Screen live-updates status to CANCELLED and hides Cancel CTA.
      expect(find.text('CANCELLED'), findsOneWidget);
      expect(cancelBtn, findsNothing);
    },
  );
}
