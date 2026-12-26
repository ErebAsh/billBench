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
import 'package:billbench/features/khata/customer_ledger_screen.dart';
import 'package:billbench/features/khata/khata_list_screen.dart';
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
    final clock = FixedClock(DateTime.utc(2026, 12, 10, 14, 0));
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
  });

  tearDown(() async {
    await db.close();
  });

  testWidgets(
    'F12, U4, U6 & T18: KhataListScreen unlocks, searches/creates customer, and CustomerLedgerScreen shares itemized slip, settles payment & erases PII',
    (WidgetTester tester) async {
      final sugar = await productRepo.upsertProduct(
        const ProductUpsertInput(
          name: 'Sugar',
          unit: ProductUnit.kg,
          pricePaise: 4400,
        ),
      );
      final ramesh = await customerRepo.createCustomer(
        name: 'Ramesh Verma',
        phone: '9876543210',
        creditLimitPaise: 50000,
      );
      await customerRepo.createCustomer(
        name: 'Mohit Settled',
        phone: '9988776655',
      );

      await billRepo.saveBill(
        CheckoutDraft(
          lines: <CartLine>[
            CartLine(
              productId: sugar.id,
              nameSnapshot: sugar.name,
              unit: ProductUnit.kg,
              unitPricePaise: sugar.pricePaise,
              qty: 500,
            ),
          ],
          discountPaise: 0,
          cashPaise: 0,
          upiPaise: 0,
          khataPaise: 2200,
          customerId: ramesh.id,
        ),
      );

      String? sharedText;

      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            appClockProvider.overrideWithValue(
              FixedClock(DateTime.utc(2026, 12, 10, 14, 0)),
            ),
            shopConfiguredProvider.overrideWithValue(true),
            pinVerifierProvider.overrideWithValue(
              (String pin) async => pin == '1234',
            ),
            khataSlipShareProvider.overrideWithValue(
              (String text, {String? subject}) async {
                sharedText = text;
              },
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            onGenerateRoute: AppRouter.onGenerateRoute,
            home: const KhataListScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Verify total receivables & masked phone formatting.
      expect(find.text('₹22.00'), findsWidgets);
      expect(find.textContaining('98XXXXXX10'), findsOneWidget);

      // Search filters to Ramesh Verma, then open CustomerLedgerScreen via unlocked PIN session.
      await tester.enterText(
        find.byKey(const ValueKey<String>('khata_search_input')),
        'Ramesh',
      );
      await tester.pumpAndSettle();
      expect(find.text('Mohit Settled'), findsNothing);

      final container = ProviderScope.containerOf(
        tester.element(find.byType(KhataListScreen)),
      );
      await container.read(pinSessionProvider.notifier).verifyAndUnlock('1234');

      await tester.tap(
        find.byKey(ValueKey<String>('khata_customer_tile_${ramesh.id}')),
      );
      await tester.pumpAndSettle();

      expect(find.byType(CustomerLedgerScreen), findsOneWidget);
      expect(find.text('• Sugar (500 g) — ₹22.00'), findsOneWidget);

      // Touch target checks >= 48 dp.
      for (final btnKey in const <String>[
        'ledger_receive_payment_btn',
        'ledger_share_slip_btn',
        'ledger_erase_pii_btn',
      ]) {
        expect(
          tester.getSize(find.byKey(ValueKey<String>(btnKey))).height,
          greaterThanOrEqualTo(AppTokens.minTouchTarget),
        );
      }

      // Open Share Slip / QR (`U4`, `U6`, `T18`).
      await tester.tap(
        find.byKey(const ValueKey<String>('ledger_share_slip_btn')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('itemized_slip_dialog')),
        findsOneWidget,
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('ledger_share_text_btn')),
      );
      await tester.pumpAndSettle();
      expect(sharedText, isNotNull);
      expect(sharedText, contains('Sugar (500 g) ₹22.00'));
      expect(sharedText, contains('upi://pay?pa=sharma.kirana%40upi'));

      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();

      // Receive full Cash payment -> balance settles to ₹0.00 -> enables PII erase (`F12`).
      await tester.tap(
        find.byKey(const ValueKey<String>('ledger_receive_payment_btn')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('repayment_full_due_btn')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('repayment_confirm_btn')),
      );
      await tester.pumpAndSettle();

      expect(find.text('₹0.00'), findsOneWidget);

      await tester.tap(
        find.byKey(const ValueKey<String>('ledger_erase_pii_btn')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('erase_customer_confirm_btn')),
      );
      await tester.pumpAndSettle();

      expect(find.text('Settled Customer #${ramesh.id}'), findsOneWidget);
    },
  );
}
