// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/app/theme.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/bill_repository.dart';
import 'package:billbench/data/repositories/khata_repository.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/data/repositories/returns_repository.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/domain/pricing/bill_calculator.dart';
import 'package:billbench/domain/pricing/returns_calculator.dart';
import 'package:billbench/features/billing/sales_return_screen.dart';
import 'package:billbench/l10n/l10n.dart';
import 'package:billbench/services/security/pin_hasher.dart';
import 'package:drift/drift.dart'
    show BooleanExpressionOperators, DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/touch_target_checker.dart';

void main() {
  late AppDatabase db;
  late FixedClock clock;
  late ShopRepository shopRepo;
  late ProductRepository productRepo;
  late BillRepository billRepo;
  late KhataRepository khataRepo;
  late ReturnsRepository returnsRepo;

  setUp(() async {
    db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    clock = FixedClock(DateTime.utc(2026, 12, 27, 10, 0));
    shopRepo = ShopRepository(
      db: db,
      pinHasher: PinHasher(iterations: 1000),
    );
    await shopRepo.saveInitialSetup(
      name: 'Sharma Kirana Store',
      upiId: 'sharma@upi',
      language: 'en',
      pin: '1234',
    );
    productRepo = ProductRepository(db: db, clock: clock);
    billRepo = BillRepository(
      db: db,
      clock: clock,
      shopRepository: shopRepo,
    );
    khataRepo = KhataRepository(db: db, clock: clock);
    returnsRepo = ReturnsRepository(
      db: db,
      clock: clock,
      shopRepository: shopRepo,
      billRepository: billRepo,
    );
  });

  tearDown(() async {
    await db.close().timeout(const Duration(seconds: 2), onTimeout: () {});
  });

  group('ReturnsCalculator & ReturnsRepository atomic guards', () {
    test('return cannot exceed original billed quantity across single or sequential partial returns', () async {
      final biscuit = await productRepo.upsertProduct(
        const ProductUpsertInput(
          name: 'Parle-G Gold',
          unit: ProductUnit.piece,
          pricePaise: 1000,
          stockQty: 40,
        ),
      );
      final sugar = await productRepo.upsertProduct(
        const ProductUpsertInput(
          name: 'Sugar',
          unit: ProductUnit.kg,
          pricePaise: 4400,
          stockQty: 50000,
        ),
      );

      final saved = await billRepo.saveBill(
        CheckoutDraft(
          lines: <CartLine>[
            CartLine(
              productId: biscuit.id,
              nameSnapshot: biscuit.name,
              unit: ProductUnit.piece,
              unitPricePaise: 1000,
              qty: 5,
            ),
            CartLine(
              productId: sugar.id,
              nameSnapshot: sugar.name,
              unit: ProductUnit.kg,
              unitPricePaise: 4400,
              qty: 1000,
            ),
          ],
          discountPaise: 0,
          cashPaise: 9400,
          upiPaise: 0,
          khataPaise: 0,
        ),
      );

      final biscuitItem =
          saved.items.firstWhere((BillItemRow i) => i.productId == biscuit.id);

      // Exceeding original 5 pcs directly fails cleanly with ValidationFailure
      await expectLater(
        () => returnsRepo.processReturn(
          SalesReturnDraft(
            originalBillId: saved.bill.id,
            items: <ReturnLineRequest>[
              ReturnLineRequest(billItemId: biscuitItem.id, qtyReturned: 6),
            ],
            cashRefundPaise: 6000,
            upiRefundPaise: 0,
            khataCreditPaise: 0,
          ),
          pin: '1234',
        ),
        throwsA(isA<ValidationFailure>()),
      );

      // Partial return #1: 3 of 5 pieces -> CN-1001, ₹30.00 cash
      final cn1 = await returnsRepo.processReturn(
        SalesReturnDraft(
          originalBillId: saved.bill.id,
          items: <ReturnLineRequest>[
            ReturnLineRequest(billItemId: biscuitItem.id, qtyReturned: 3),
          ],
          cashRefundPaise: 3000,
          upiRefundPaise: 0,
          khataCreditPaise: 0,
          reason: 'Customer bought extra',
        ),
        pin: '1234',
      );
      expect(cn1.creditNote.creditNoteNo, 'CN-1001');
      expect(cn1.creditNote.totalRefundPaise, 3000);
      expect((await productRepo.getById(biscuit.id))!.stockQty, 38); // 40 - 5 + 3

      // Trying to return 3 more (cumulative 6 > 5) must fail cleanly
      await expectLater(
        () => returnsRepo.processReturn(
          SalesReturnDraft(
            originalBillId: saved.bill.id,
            items: <ReturnLineRequest>[
              ReturnLineRequest(billItemId: biscuitItem.id, qtyReturned: 3),
            ],
            cashRefundPaise: 3000,
            upiRefundPaise: 0,
            khataCreditPaise: 0,
          ),
          pin: '1234',
        ),
        throwsA(isA<ValidationFailure>()),
      );

      // Partial return #2: remaining 2 of 5 -> CN-1002, stock fully restored to 40
      final cn2 = await returnsRepo.processReturn(
        SalesReturnDraft(
          originalBillId: saved.bill.id,
          items: <ReturnLineRequest>[
            ReturnLineRequest(billItemId: biscuitItem.id, qtyReturned: 2),
          ],
          cashRefundPaise: 2000,
          upiRefundPaise: 0,
          khataCreditPaise: 0,
        ),
        pin: '1234',
      );
      expect(cn2.creditNote.creditNoteNo, 'CN-1002');
      expect((await productRepo.getById(biscuit.id))!.stockQty, 40);

      // Attempting 1 more after 5/5 returned must fail cleanly
      await expectLater(
        () => returnsRepo.processReturn(
          SalesReturnDraft(
            originalBillId: saved.bill.id,
            items: <ReturnLineRequest>[
              ReturnLineRequest(billItemId: biscuitItem.id, qtyReturned: 1),
            ],
            cashRefundPaise: 1000,
            upiRefundPaise: 0,
            khataCreditPaise: 0,
          ),
          pin: '1234',
        ),
        throwsA(isA<ValidationFailure>()),
      );
    });

    test('full & split partial return on discounted bill sums to exact bill.totalPaise and reverses Khata balance', () async {
      final rice = await productRepo.upsertProduct(
        const ProductUpsertInput(
          name: 'Basmati Rice',
          unit: ProductUnit.kg,
          pricePaise: 9000,
          stockQty: 20000,
        ),
      );
      final soap = await productRepo.upsertProduct(
        const ProductUpsertInput(
          name: 'Bath Soap',
          unit: ProductUnit.piece,
          pricePaise: 3500,
          stockQty: 10,
        ),
      );
      final customerId = await db.into(db.customers).insert(
            CustomersCompanion.insert(name: 'Ramesh Kirana'),
          );

      // Subtotal = 9000 + 10500 = 19500; Discount = 1000; Net Total = 18500
      final saved = await billRepo.saveBill(
        CheckoutDraft(
          lines: <CartLine>[
            CartLine(
              productId: rice.id,
              nameSnapshot: rice.name,
              unit: ProductUnit.kg,
              unitPricePaise: 9000,
              qty: 1000,
            ),
            CartLine(
              productId: soap.id,
              nameSnapshot: soap.name,
              unit: ProductUnit.piece,
              unitPricePaise: 3500,
              qty: 3,
            ),
          ],
          discountPaise: 1000,
          cashPaise: 8500,
          upiPaise: 0,
          khataPaise: 10000,
          customerId: customerId,
        ),
      );

      final riceItem =
          saved.items.firstWhere((BillItemRow i) => i.productId == rice.id);
      final soapItem =
          saved.items.firstWhere((BillItemRow i) => i.productId == soap.id);

      // Return 1/3 Soap first, then rest of bill -> sum of refunds must equal 18500 exact!
      final q1 = await returnsRepo.previewReturnQuote(
        billId: saved.bill.id,
        requests: <ReturnLineRequest>[
          ReturnLineRequest(billItemId: soapItem.id, qtyReturned: 1),
        ],
      );
      final cn1 = await returnsRepo.processReturn(
        SalesReturnDraft(
          originalBillId: saved.bill.id,
          items: <ReturnLineRequest>[
            ReturnLineRequest(billItemId: soapItem.id, qtyReturned: 1),
          ],
          cashRefundPaise: q1.totalRefundPaise,
          upiRefundPaise: 0,
          khataCreditPaise: 0,
        ),
        pin: '1234',
      );

      final q2 = await returnsRepo.previewReturnQuote(
        billId: saved.bill.id,
        requests: <ReturnLineRequest>[
          ReturnLineRequest(billItemId: riceItem.id, qtyReturned: 1000),
          ReturnLineRequest(billItemId: soapItem.id, qtyReturned: 2),
        ],
      );
      // Credit remaining refund to Khata (10000) + remainder in UPI
      final khataPart = q2.totalRefundPaise >= 10000 ? 10000 : q2.totalRefundPaise;
      final upiPart = q2.totalRefundPaise - khataPart;
      final cn2 = await returnsRepo.processReturn(
        SalesReturnDraft(
          originalBillId: saved.bill.id,
          items: <ReturnLineRequest>[
            ReturnLineRequest(billItemId: riceItem.id, qtyReturned: 1000),
            ReturnLineRequest(billItemId: soapItem.id, qtyReturned: 2),
          ],
          cashRefundPaise: 0,
          upiRefundPaise: upiPart,
          khataCreditPaise: khataPart,
        ),
        pin: '1234',
      );

      // Exact conservation: 0 paise drift across discount allocation
      expect(
        cn1.creditNote.totalRefundPaise + cn2.creditNote.totalRefundPaise,
        18500,
      );
      expect((await productRepo.getById(rice.id))!.stockQty, 20000);
      expect((await productRepo.getById(soap.id))!.stockQty, 10);

      // Customer Khata balance settled back cleanly to 0 after ₹100.00 credit note
      final ledger = await khataRepo.watchCustomerLedger(customerId).first;
      expect(ledger!.balancePaise, 0);

      final movements = await (db.select(db.stockMovements)
            ..where(
              ($StockMovementsTable t) =>
                  t.billId.equals(saved.bill.id) &
                  t.reason.equals('adjustment'),
            ))
          .get();
      expect(movements, hasLength(3));
    });

    test('rejects wrong PIN, cancelled bills, and rolls back atomically on transaction abort', () async {
      final biscuit = await productRepo.upsertProduct(
        const ProductUpsertInput(
          name: 'Biscuit',
          unit: ProductUnit.piece,
          pricePaise: 1000,
          stockQty: 10,
        ),
      );
      final saved = await billRepo.saveBill(
        CheckoutDraft(
          lines: <CartLine>[
            CartLine(
              productId: biscuit.id,
              nameSnapshot: biscuit.name,
              unit: ProductUnit.piece,
              unitPricePaise: 1000,
              qty: 2,
            ),
          ],
          discountPaise: 0,
          cashPaise: 2000,
          upiPaise: 0,
          khataPaise: 0,
        ),
      );
      final item = saved.items.single;

      await expectLater(
        () => returnsRepo.processReturn(
          SalesReturnDraft(
            originalBillId: saved.bill.id,
            items: <ReturnLineRequest>[
              ReturnLineRequest(billItemId: item.id, qtyReturned: 1),
            ],
            cashRefundPaise: 1000,
            upiRefundPaise: 0,
            khataCreditPaise: 0,
          ),
          pin: '9999',
        ),
        throwsA(isA<AuthFailure>()),
      );

      // Rollback test on mid-transaction abort -> 0 rows written
      await expectLater(
        () => returnsRepo.processReturn(
          SalesReturnDraft(
            originalBillId: saved.bill.id,
            items: <ReturnLineRequest>[
              ReturnLineRequest(billItemId: item.id, qtyReturned: 1),
            ],
            cashRefundPaise: 1000,
            upiRefundPaise: 0,
            khataCreditPaise: 0,
          ),
          pin: '1234',
          onBeforeCommit: (_) async => throw StateError('Simulated crash'),
        ),
        throwsA(isA<StateError>()),
      );
      expect(await db.select(db.salesReturns).get(), isEmpty);
      expect((await productRepo.getById(biscuit.id))!.stockQty, 8);

      // Cancelled bill blocks returns
      await billRepo.cancelBill(billId: saved.bill.id, pin: '1234');
      await expectLater(
        () => returnsRepo.processReturn(
          SalesReturnDraft(
            originalBillId: saved.bill.id,
            items: <ReturnLineRequest>[
              ReturnLineRequest(billItemId: item.id, qtyReturned: 1),
            ],
            cashRefundPaise: 1000,
            upiRefundPaise: 0,
            khataCreditPaise: 0,
          ),
          pin: '1234',
        ),
        throwsA(isA<ValidationFailure>()),
      );
    });
  });

  group('SalesReturnScreen widget flow', () {
    testWidgets('issues Credit Note via UI with PIN check and >= 48dp touch targets',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final biscuit = await productRepo.upsertProduct(
        const ProductUpsertInput(
          name: 'Parle-G Gold',
          unit: ProductUnit.piece,
          pricePaise: 1000,
          stockQty: 20,
        ),
      );
      final saved = await billRepo.saveBill(
        CheckoutDraft(
          lines: <CartLine>[
            CartLine(
              productId: biscuit.id,
              nameSnapshot: biscuit.name,
              unit: ProductUnit.piece,
              unitPricePaise: 1000,
              qty: 3,
            ),
          ],
          discountPaise: 0,
          cashPaise: 3000,
          upiPaise: 0,
          khataPaise: 0,
        ),
      );
      final billItem = saved.items.single;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            appClockProvider.overrideWithValue(clock),
            shopRepositoryProvider.overrideWithValue(shopRepo),
            billRepositoryProvider.overrideWithValue(billRepo),
            returnsRepositoryProvider.overrideWithValue(returnsRepo),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: SalesReturnScreen(billId: saved.bill.id),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expectMinimumTouchTargets(tester);

      // Increment returned quantity by 1 -> ₹10.00 refund
      await tester.tap(
        find.byKey(ValueKey<String>('return_inc_${billItem.id}')),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('Issue Credit Note (₹10.00)'),
        findsOneWidget,
      );

      await tester.tap(
        find.byKey(const ValueKey<String>('sales_return_submit_btn')),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const ValueKey<String>('sales_return_pin_field')),
        '1234',
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('sales_return_pin_confirm_btn')),
      );
      await tester.pumpAndSettle();

      final creditNoteCard = find.byKey(
        const ValueKey<String>('credit_note_card_CN-1001'),
      );
      await tester.scrollUntilVisible(
        creditNoteCard,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(creditNoteCard, findsOneWidget);
      expect((await productRepo.getById(biscuit.id))!.stockQty, 18);

      await tester.pumpWidget(const SizedBox.shrink());
    });
  });
}
