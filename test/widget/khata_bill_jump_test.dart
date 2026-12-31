// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/app/router.dart';
import 'package:billbench/app/theme.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/bill_repository.dart';
import 'package:billbench/data/repositories/customer_repository.dart';
import 'package:billbench/data/repositories/khata_repository.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/domain/pricing/bill_calculator.dart';
import 'package:billbench/features/bills/bill_detail_screen.dart';
import 'package:billbench/features/khata/customer_ledger_screen.dart';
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

  setUp(() async {
    db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    clock = FixedClock(DateTime.utc(2026, 12, 10, 14, 0));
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
  });

  tearDown(() async {
    await db.close();
  });

  testWidgets(
    'Phase 80: CustomerLedgerScreen supports dispute-proof entry notes, repayment notes, and tapping bill-linked entries jumps to BillDetailScreen',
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

      final savedBill = await billRepo.saveBill(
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

      final initialLedger = await khataRepo.getCustomerLedger(ramesh.id);
      expect(initialLedger, isNotNull);
      final creditEntry = initialLedger!.entries.single.entry;
      expect(creditEntry.billId, savedBill.bill.id);

      tester.view.physicalSize = const Size(390, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            appClockProvider.overrideWithValue(clock),
            shopConfiguredProvider.overrideWithValue(true),
            pinVerifierProvider.overrideWithValue(
              (String pin) async => pin == '1234',
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            onGenerateRoute: AppRouter.onGenerateRoute,
            home: CustomerLedgerScreen(customerId: ramesh.id),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Add a dispute-proof note to the credit entry without changing balance.
      final editNoteBtn = find.byKey(
        ValueKey<String>('ledger_edit_note_btn_${creditEntry.id}'),
      );
      await tester.ensureVisible(editNoteBtn);
      await tester.pumpAndSettle();
      await tester.tap(editNoteBtn);
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const ValueKey<String>('entry_note_input')),
        'Picked up by son Rajesh',
      );
      await tester.tap(find.byKey(const ValueKey<String>('entry_note_save_btn')));
      await tester.pumpAndSettle();

      expect(
        find.byKey(ValueKey<String>('ledger_entry_note_${creditEntry.id}')),
        findsOneWidget,
      );
      expect(find.text('Picked up by son Rajesh'), findsOneWidget);

      final updatedLedger = await khataRepo.getCustomerLedger(ramesh.id);
      expect(updatedLedger!.balancePaise, 2200);
      final slipText = KhataRepository.buildItemizedSlipText(
        updatedLedger,
        shopName: 'Sharma Kirana',
      );
      expect(slipText, contains('Note: Picked up by son Rajesh'));

      // Capture an optional dispute-proof note while recording a repayment.
      final receivePaymentBtn = find.byKey(
        const ValueKey<String>('ledger_receive_payment_btn'),
      );
      await tester.ensureVisible(receivePaymentBtn);
      await tester.pumpAndSettle();
      await tester.tap(receivePaymentBtn);
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const ValueKey<String>('repayment_amount_input')),
        '10',
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('repayment_note_input')),
        'Paid via son ref 4421',
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('repayment_confirm_btn')),
      );
      await tester.pumpAndSettle();

      expect(find.text('Paid via son ref 4421'), findsOneWidget);
      final postRepayLedger = await khataRepo.getCustomerLedger(ramesh.id);
      expect(postRepayLedger!.balancePaise, 1200);

      // Tapping the bill-linked entry card jumps directly to BillDetailScreen.
      final billCard = find.byKey(
        ValueKey<String>('ledger_entry_card_${creditEntry.id}'),
      );
      await tester.ensureVisible(billCard);
      await tester.pumpAndSettle();
      await tester.tap(billCard);
      await tester.pumpAndSettle();

      expect(find.byType(BillDetailScreen), findsOneWidget);
      expect(find.text('Bill #${savedBill.bill.billNo}'), findsOneWidget);
      expect(find.text('Sugar'), findsOneWidget);
    },
  );
}
