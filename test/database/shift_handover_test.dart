// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/app/theme.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/database/tables/returns_tables.dart';
import 'package:billbench/data/database/tables/staff_tables.dart';
import 'package:billbench/data/repositories/bill_repository.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/data/repositories/shift_repository.dart';
import 'package:billbench/data/repositories/staff_repository.dart';
import 'package:billbench/domain/pricing/bill_calculator.dart';
import 'package:billbench/features/reports/shift_handover_screen.dart';
import 'package:billbench/l10n/l10n.dart';
import 'package:billbench/services/security/pin_hasher.dart';
import 'package:drift/drift.dart' show DatabaseConnection, Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/touch_target_checker.dart';

void main() {
  late AppDatabase db;
  late FixedClock clock;
  late ShiftRepository shiftRepo;
  late StaffRepository staffRepo;
  late ProductRepository productRepo;
  late BillRepository billRepo;

  setUp(() {
    db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    clock = FixedClock(DateTime.utc(2026, 12, 27, 9, 0));
    shiftRepo = ShiftRepository(db: db, clock: clock);
    staffRepo = StaffRepository(
      db: db,
      pinHasher: PinHasher(iterations: 100),
      clock: clock,
    );
    productRepo = ProductRepository(db: db, clock: clock);
    billRepo = BillRepository(db: db, clock: clock);
  });

  tearDown(() async {
    await db.close().timeout(const Duration(seconds: 2), onTimeout: () {});
  });

  group('CashDenominationCount & ShiftVarianceMath unit invariants', () {
    test('sums ₹500 notes down to 50p coins strictly in integer paise and round-trips JSON', () {
      final count = CashDenominationCount(<int, int>{
        50000: 2, // ₹1,000.00
        20000: 1, // ₹200.00
        10000: 3, // ₹300.00
        5000: 1, // ₹50.00
        2000: 2, // ₹40.00
        1000: 4, // ₹40.00
        500: 3, // ₹15.00
        200: 2, // ₹4.00
        100: 5, // ₹5.00
        50: 3, // ₹1.50
      });

      expect(count.totalPaise, 165550);
      expect(count.totalNoteAndCoinPieces, 26);

      final parsed = CashDenominationCount.fromJsonString(count.toJsonString());
      expect(parsed.totalPaise, 165550);
      expect(parsed.countFor(50000), 2);
      expect(parsed.countFor(50), 3);

      expect(
        () => CashDenominationCount(<int, int>{50000: -1}),
        throwsA(isA<ValidationFailure>()),
      );
      expect(
        () => CashDenominationCount(<int, int>{1234: 1}),
        throwsA(isA<ValidationFailure>()),
      );
    });

    test('computes integer-paise expected cash and over/short/matched variance', () {
      final short = ShiftVarianceMath.compute(
        openingCashPaise: 100000,
        cashSalesPaise: 45500,
        cashKhataRepaymentsPaise: 20000,
        cashRefundsPaise: 5500,
        cashOutPaise: 10000,
        countedCashPaise: 147500,
      );
      expect(short.expectedCashPaise, 150000);
      expect(short.variancePaise, -2500);
      expect(short.isShort, isTrue);
      expect(short.formatVarianceLabel(), '-₹25.00 Short');

      final matched = ShiftVarianceMath.compute(
        openingCashPaise: 50000,
        cashSalesPaise: 30000,
        cashKhataRepaymentsPaise: 0,
        cashRefundsPaise: 0,
        cashOutPaise: 5000,
        countedCashPaise: 75000,
      );
      expect(matched.isBalanced, isTrue);
      expect(matched.variancePaise, 0);

      final over = ShiftVarianceMath.compute(
        openingCashPaise: 50000,
        cashSalesPaise: 10000,
        cashKhataRepaymentsPaise: 0,
        cashRefundsPaise: 0,
        cashOutPaise: 0,
        countedCashPaise: 61250,
      );
      expect(over.isExcess, isTrue);
      expect(over.variancePaise, 1250);
    });
  });

  group('ShiftRepository SQLite v13 blind close & atomic handover', () {
    test('tracks finalized cash bills, ignores UPI/cancelled bills, subtracts cash refunds/outs, and reconciles variance', () async {
      final owner = await staffRepo.ensureDefaultOwnerIfEmpty(
        name: 'Ravi Owner',
        pin: '1234',
      );
      final milk = await productRepo.upsertProduct(
        const ProductUpsertInput(
          name: 'Fresh Milk 1L',
          unit: ProductUnit.piece,
          pricePaise: 6000,
          stockQty: 50,
        ),
      );
      final customerId = await db.into(db.customers).insert(
            CustomersCompanion.insert(name: 'Sita Devi'),
          );

      // Open shift SH-1001 with ₹1,000.00 float.
      final opened = await shiftRepo.openShift(
        OpenShiftInput(
          staffId: owner.id,
          staffName: owner.name,
          denominations: CashDenominationCount(<int, int>{50000: 2}),
        ),
      );
      expect(opened.shiftNo, 'SH-1001');
      expect(opened.openingCashPaise, 100000);
      expect(opened.expectedCashPaise, isNull);

      // Concurrent duplicate open shift is rejected.
      await expectLater(
        shiftRepo.openShift(const OpenShiftInput(staffName: 'Other', openingCashPaise: 0)),
        throwsA(isA<ValidationFailure>()),
      );

      // 1. Finalized cash bill (+₹300.00) + UPI portion (+₹120.00 UPI ignored for cash drawer).
      clock.current = clock.current.add(const Duration(minutes: 20));
      final cashBill = await billRepo.saveBill(
        CheckoutDraft(
          lines: <CartLine>[
            CartLine(
              productId: milk.id,
              nameSnapshot: milk.name,
              unit: ProductUnit.piece,
              unitPricePaise: 6000,
              qty: 7,
            ),
          ],
          discountPaise: 0,
          cashPaise: 30000,
          upiPaise: 12000,
          khataPaise: 0,
          customerId: null,
        ),
      );

      // 2. Cancelled cash bill (must NOT be included in expected cash).
      clock.current = clock.current.add(const Duration(minutes: 10));
      final voidedBill = await billRepo.saveBill(
        CheckoutDraft(
          lines: <CartLine>[
            CartLine(
              productId: milk.id,
              nameSnapshot: milk.name,
              unit: ProductUnit.piece,
              unitPricePaise: 6000,
              qty: 2,
            ),
          ],
          discountPaise: 0,
          cashPaise: 12000,
          upiPaise: 0,
          khataPaise: 0,
          customerId: null,
        ),
      );
      await (db.update(db.bills)
            ..where(($BillsTable t) => t.id.equals(voidedBill.bill.id)))
          .write(const BillsCompanion(status: Value<String>('cancelled')));

      // 3. Cash Khata repayment (+₹150.00).
      clock.current = clock.current.add(const Duration(minutes: 10));
      await db.into(db.payments).insert(
            PaymentsCompanion.insert(
              customerId: Value<int?>(customerId),
              method: 'cash',
              amountPaise: 15000,
              paidAt: clock.nowIsoTimestamp(),
            ),
          );

      // 4. Cash sales return refund (-₹60.00).
      clock.current = clock.current.add(const Duration(minutes: 10));
      await db.into(db.salesReturns).insert(
            SalesReturnsCompanion.insert(
              creditNoteNo: 'CN-1001',
              originalBillId: cashBill.bill.id,
              refundMethod: ReturnRefundMethod.cash.dbValue,
              cashRefundPaise: const Value<int>(6000),
              totalRefundPaise: 6000,
              createdAt: clock.nowIsoTimestamp(),
            ),
          );

      // Expected cash = 100000 (float) + 30000 (cash bill) + 15000 (khata repay)
      //               - 6000 (cash refund) - 4000 (tea petty out) = 135000 (₹1,350.00).
      // Blind count entered: 2 x ₹500 + 3 x ₹100 + 1 x ₹50 - 500 short = ₹1,345.00 (134500 paise).
      clock.current = clock.current.add(const Duration(minutes: 15));
      final closed = await shiftRepo.closeShift(
        CloseShiftInput(
          shiftId: opened.id,
          denominations: CashDenominationCount(<int, int>{
            50000: 2,
            10000: 3,
            2000: 2,
            500: 1,
          }),
          cashOutPaise: 4000,
          notes: 'Tea & Milk crate drop',
        ),
      );

      expect(closed.breakdown.expectedCashPaise, 135000);
      expect(closed.breakdown.countedCashPaise, 134500);
      expect(closed.breakdown.variancePaise, -500);
      expect(closed.closedShift.status, ShiftStatus.closed.dbValue);

      // Closing same shift again fails cleanly.
      await expectLater(
        shiftRepo.closeShift(CloseShiftInput(shiftId: opened.id, countedCashPaise: 134500)),
        throwsA(isA<ValidationFailure>()),
      );
    });

    test('handoverShift atomically transfers float and rolls back cleanly on error', () async {
      final owner = await staffRepo.ensureDefaultOwnerIfEmpty(name: 'Owner', pin: '1234');
      final cashier = await staffRepo.upsertStaff(
        StaffUpsertInput.roleDefaults(
          name: 'Kiran Cashier',
          role: StaffRole.cashier,
          pin: '5678',
        ),
        actingActor: StaffRepository.toActor(owner),
      );

      final morning = await shiftRepo.openShift(
        OpenShiftInput(
          staffId: owner.id,
          staffName: owner.name,
          openingCashPaise: 50000,
        ),
      );

      // Simulated crash midway through handover leaves SH-1001 open and zero second shift.
      clock.current = clock.current.add(const Duration(hours: 4));
      await expectLater(
        () => shiftRepo.handoverShift(
          HandoverShiftInput(
            outgoingShiftId: morning.id,
            incomingStaffId: cashier.id,
            incomingStaffName: cashier.name,
            countedCashPaise: 50000,
          ),
          onBeforeCommit: () async => throw StateError('Power loss'),
        ),
        throwsA(isA<StateError>()),
      );
      expect((await shiftRepo.getOpenShift())!.id, morning.id);
      expect(await shiftRepo.listShiftHistory(), hasLength(1));

      // Successful handover closes morning as handed_over and opens SH-1003 for Kiran.
      final res = await shiftRepo.handoverShift(
        HandoverShiftInput(
          outgoingShiftId: morning.id,
          incomingStaffId: cashier.id,
          incomingStaffName: cashier.name,
          denominations: CashDenominationCount(<int, int>{50000: 1}),
        ),
      );
      expect(res.closedShift.status, ShiftStatus.handedOver.dbValue);
      expect(res.closedShift.handoverToNameSnapshot, 'Kiran Cashier');
      expect(res.openedNextShift, isNotNull);
      expect(res.openedNextShift!.openingCashPaise, 50000);
      expect(res.openedNextShift!.staffId, cashier.id);
    });
  });

  group('ShiftHandoverScreen blind counter & variance UI', () {
    testWidgets(
      'opens float, conceals expected drawer balance in blind mode, reveals variance on close, and hands over',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final owner = await staffRepo.ensureDefaultOwnerIfEmpty(
          name: 'Ravi Owner',
          pin: '1234',
        );
        final manager = await staffRepo.upsertStaff(
          StaffUpsertInput.roleDefaults(
            name: 'Meera Manager',
            role: StaffRole.manager,
            pin: '4321',
          ),
          actingActor: StaffRepository.toActor(owner),
        );
        final rice = await productRepo.upsertProduct(
          const ProductUpsertInput(
            name: 'Rice',
            unit: ProductUnit.piece,
            pricePaise: 15000,
            stockQty: 20,
          ),
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              appClockProvider.overrideWithValue(clock),
              shiftRepositoryProvider.overrideWithValue(shiftRepo),
              staffRepositoryProvider.overrideWithValue(staffRepo),
              effectiveStaffActorProvider.overrideWithValue(
                StaffRepository.toActor(owner),
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.light,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: const ShiftHandoverScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expectMinimumTouchTargets(tester);
        expect(
          find.byKey(const ValueKey<String>('shift_no_open_card')),
          findsOneWidget,
        );

        // Open shift with 2 x ₹500 notes = ₹1,000.00 float.
        await tester.tap(find.byKey(const ValueKey<String>('shift_denom_inc_50000')));
        await tester.tap(find.byKey(const ValueKey<String>('shift_denom_inc_50000')));
        await tester.pumpAndSettle();
        expect(find.text('₹1,000.00'), findsWidgets);

        await tester.tap(find.byKey(const ValueKey<String>('shift_open_btn')));
        await tester.pumpAndSettle();

        // Simulate a ₹450 cash sale while shift is open.
        clock.current = clock.current.add(const Duration(minutes: 30));
        await billRepo.saveBill(
          CheckoutDraft(
            lines: <CartLine>[
              CartLine(
                productId: rice.id,
                nameSnapshot: rice.name,
                unit: ProductUnit.piece,
                unitPricePaise: 15000,
                qty: 3,
              ),
            ],
            discountPaise: 0,
            cashPaise: 45000,
            upiPaise: 0,
            khataPaise: 0,
            customerId: null,
          ),
        );
        clock.current = clock.current.add(const Duration(minutes: 30));
        await tester.pumpAndSettle();

        // Blind count verification: expected cash ₹1,450.00 MUST NOT appear yet!
        expect(
          find.byKey(const ValueKey<String>('shift_blind_banner')),
          findsOneWidget,
        );
        expect(find.text('₹1,450.00'), findsNothing);
        expect(find.text('Expected Drawer Cash'), findsNothing);

        // Enter physical count: 2 x ₹500 + 3 x ₹100 = ₹1,300.00, and ₹20 cash paid out.
        await tester.enterText(
          find.byKey(const ValueKey<String>('shift_cash_out_field')),
          '20',
        );
        await tester.enterText(
          find.byKey(const ValueKey<String>('shift_denom_input_50000')),
          '2',
        );
        await tester.enterText(
          find.byKey(const ValueKey<String>('shift_denom_input_10000')),
          '3',
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey<String>('shift_submit_btn')));
        await tester.pumpAndSettle();

        // Variance report now reveals Expected ₹1,430.00 vs Counted ₹1,300.00 -> -₹130.00 Short.
        expect(
          find.byKey(const ValueKey<String>('shift_variance_card')),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const ValueKey<String>('shift_variance_card')),
            matching: find.text('-₹130.00 Short'),
          ),
          findsOneWidget,
        );
        expect(find.text('₹1,430.00'), findsOneWidget);
        expect(find.text('₹1,300.00'), findsWidgets);

        // Re-open shift using "Use Last Close" float button, then hand over to Meera Manager.
        await tester.ensureVisible(
          find.byKey(const ValueKey<String>('shift_use_last_float_btn')),
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('shift_use_last_float_btn')),
        );
        await tester.pumpAndSettle();

        clock.current = clock.current.add(const Duration(minutes: 5));
        await tester.tap(find.byKey(const ValueKey<String>('shift_open_btn')));
        await tester.pumpAndSettle();

        await tester.ensureVisible(
          find.byKey(const ValueKey<String>('shift_mode_handover')),
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('shift_mode_handover')),
        );
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const ValueKey<String>('shift_handover_staff_dropdown')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Meera Manager (Manager)').last);
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const ValueKey<String>('shift_denom_input_50000')),
          '2',
        );
        await tester.enterText(
          find.byKey(const ValueKey<String>('shift_denom_input_10000')),
          '3',
        );
        await tester.pumpAndSettle();

        clock.current = clock.current.add(const Duration(minutes: 5));
        await tester.tap(find.byKey(const ValueKey<String>('shift_submit_btn')));
        await tester.pumpAndSettle();

        final activeAfterHandover = await shiftRepo.getOpenShift();
        expect(activeAfterHandover, isNotNull);
        expect(activeAfterHandover!.staffId, manager.id);
        expect(activeAfterHandover.openingCashPaise, 130000);

        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  });
}
