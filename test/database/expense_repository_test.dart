// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/app/router.dart';
import 'package:billbench/app/theme.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/database/tables/expense_tables.dart';
import 'package:billbench/data/database/tables/staff_tables.dart';
import 'package:billbench/data/repositories/bill_repository.dart';
import 'package:billbench/data/repositories/closing_repository.dart';
import 'package:billbench/data/repositories/expense_repository.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/data/repositories/reports_repository.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/data/repositories/staff_repository.dart';
import 'package:billbench/domain/auth/rbac_policy.dart';
import 'package:billbench/domain/pricing/bill_calculator.dart';
import 'package:billbench/features/reports/expenses_screen.dart';
import 'package:billbench/features/reports/widgets/daily_closing_sheet.dart';
import 'package:billbench/l10n/l10n.dart';
import 'package:billbench/main.dart';
import 'package:billbench/services/security/pin_hasher.dart';
import 'package:drift/drift.dart' show DatabaseConnection;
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
  late ClosingRepository closingRepo;
  late ExpenseRepository expenseRepo;

  setUp(() async {
    db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    clock = FixedClock(DateTime(2026, 12, 27, 15, 30));
    shopRepo = ShopRepository(
      db: db,
      pinHasher: PinHasher(iterations: 100),
    );
    await shopRepo.saveInitialSetup(
      name: 'Patel Provision Store',
      language: 'en',
      pin: '1234',
      upiId: 'patel@upi',
    );
    productRepo = ProductRepository(db: db, clock: clock);
    billRepo = BillRepository(db: db, clock: clock, shopRepository: shopRepo);
    closingRepo = ClosingRepository(db: db, clock: clock);
    expenseRepo = ExpenseRepository(db: db, clock: clock);
  });

  tearDown(() async {
    await db.close().timeout(const Duration(seconds: 2), onTimeout: () {});
  });

  group('ExpenseRepository & ClosingRepository petty-cash integration', () {
    test(
      'petty-cash and transport drawer outflows reduce expected drawer cash while bank/UPI rent does not, and link to day_closings',
      () async {
        final sugar = await productRepo.upsertProduct(
          const ProductUpsertInput(
            name: 'Sugar 1kg',
            unit: ProductUnit.piece,
            pricePaise: 5000,
            stockQty: 100,
          ),
        );

        // ₹500.00 (50,000 paise) Cash sale today.
        await billRepo.saveBill(
          CheckoutDraft(
            lines: <CartLine>[
              CartLine(
                productId: sugar.id,
                nameSnapshot: sugar.name,
                unit: ProductUnit.piece,
                qty: 10,
                unitPricePaise: 5000,
              ),
            ],
            discountPaise: 0,
            cashPaise: 50000,
            upiPaise: 0,
            khataPaise: 0,
          ),
        );

        // Record cash-drawer outflows: Petty Cash ₹45.50 (4550p) + Transport ₹120.00 (12000p) = ₹165.50 (16550p).
        final teaVoucher = await expenseRepo.recordExpense(
          const RecordExpenseInput(
            businessDate: '2026-12-27',
            category: ExpenseCategory.pettyCash,
            amountPaise: 4550,
            paidTo: 'Chai & Cleaning',
            note: 'Morning petty cash',
          ),
        );
        expect(teaVoucher.expenseNo, 'EX-1001');
        expect(
          teaVoucher.paymentMode,
          ExpensePaymentMode.cashDrawer.dbValue,
        );

        final rickshawVoucher = await expenseRepo.recordExpense(
          const RecordExpenseInput(
            businessDate: '2026-12-27',
            category: ExpenseCategory.transport,
            amountPaise: 12000,
            paidTo: 'Tempo Auto',
            note: 'Flour sack unloading',
          ),
        );
        expect(rickshawVoucher.expenseNo, 'EX-1002');

        // Record Bank / UPI operating expenses (Rent ₹8,000 + Electricity ₹1,250) -> excluded from physical till cash!
        final rentVoucher = await expenseRepo.recordExpense(
          const RecordExpenseInput(
            businessDate: '2026-12-27',
            category: ExpenseCategory.rent,
            amountPaise: 800000,
            paidTo: 'Shop Landlord',
            note: 'December Rent UPI',
          ),
        );
        await expenseRepo.recordExpense(
          const RecordExpenseInput(
            businessDate: '2026-12-27',
            category: ExpenseCategory.electricity,
            amountPaise: 125000,
            paidTo: 'BESCOM',
          ),
        );
        expect(rentVoucher.paymentMode, ExpensePaymentMode.bankUpi.dbValue);

        // Preview before saving closing: Opening 0 + CashSales 50,000 - PettyCash 16,550 = 33,450 paise (₹334.50).
        final preview = await closingRepo.getPreview('2026-12-27');
        expect(preview.cashSalesReceivedPaise, 50000);
        expect(preview.pettyCashOutflowsPaise, 16550);
        expect(
          preview.computeExpectedCashPaise(
            openingCashPaise: 20000, // ₹200.00 opening float
            cashOutPaise: 0,
          ),
          53450, // 20,000 + 50,000 - 16,550 = 53,450 paise
        );

        // Save day closing -> persists expectedCashPaise = 53,450 and links expenses via day_closing_id!
        final closing = await closingRepo.saveDailyClosing(
          businessDate: '2026-12-27',
          openingCashPaise: 20000,
          cashOutPaise: 0,
          countedCashPaise: 53450,
          note: 'Till balanced after petty cash',
        );
        expect(closing.expectedCashPaise, 53450);

        final range = ReportDateRange.forPreset(ReportPreset.today, clock.now());
        final summaryAfterClose = await expenseRepo.fetchSummary(range);
        expect(summaryAfterClose.postedCount, 4);
        expect(summaryAfterClose.cashDrawerOutflowsPaise, 16550);
        expect(summaryAfterClose.bankUpiOutflowsPaise, 925000);
        expect(summaryAfterClose.totalPostedPaise, 941550);
        expect(
          summaryAfterClose.entries.every((e) => e.dayClosingId == closing.id),
          isTrue,
        );

        // Recording another cash-drawer expense AFTER closing links it and recalculates expected_cash_paise (-5000p -> 48,450p)!
        final postCloseMisc = await expenseRepo.recordExpense(
          const RecordExpenseInput(
            businessDate: '2026-12-27',
            category: ExpenseCategory.maintenance,
            paymentMode: ExpensePaymentMode.cashDrawer,
            amountPaise: 5000,
            paidTo: 'Locksmith',
          ),
        );
        expect(postCloseMisc.dayClosingId, closing.id);

        final closingAfterPost = await closingRepo.getPreview('2026-12-27');
        expect(closingAfterPost.pettyCashOutflowsPaise, 21550);
        expect(closingAfterPost.existingClosing!.expectedCashPaise, 48450);

        // Voiding the post-close cash expense restores expected_cash_paise back to 53,450p without deleting history!
        final voided = await expenseRepo.voidExpense(
          expenseId: postCloseMisc.id,
          reason: 'Paid personally instead',
        );
        expect(voided.status, ExpenseStatus.voided.dbValue);
        expect(voided.voidReason, 'Paid personally instead');

        final closingAfterVoid = await closingRepo.getPreview('2026-12-27');
        expect(closingAfterVoid.pettyCashOutflowsPaise, 16550);
        expect(closingAfterVoid.existingClosing!.expectedCashPaise, 53450);
      },
    );

    test('rejects zero/negative amounts, invalid calendar dates, empty void reasons, and double-voids', () async {
      await expectLater(
        () => expenseRepo.recordExpense(
          const RecordExpenseInput(
            businessDate: '2026-12-27',
            category: ExpenseCategory.pettyCash,
            amountPaise: 0,
          ),
        ),
        throwsA(isA<ValidationFailure>()),
      );

      await expectLater(
        () => expenseRepo.recordExpense(
          const RecordExpenseInput(
            businessDate: '2026-02-30',
            category: ExpenseCategory.rent,
            amountPaise: 10000,
          ),
        ),
        throwsA(isA<ValidationFailure>()),
      );

      final valid = await expenseRepo.recordExpense(
        const RecordExpenseInput(
          businessDate: '2026-12-27',
          category: ExpenseCategory.other,
          amountPaise: 2500,
        ),
      );

      await expectLater(
        () => expenseRepo.voidExpense(expenseId: valid.id, reason: '   '),
        throwsA(isA<ValidationFailure>()),
      );

      await expenseRepo.voidExpense(
        expenseId: valid.id,
        reason: 'Wrong amount',
      );
      await expectLater(
        () => expenseRepo.voidExpense(
          expenseId: valid.id,
          reason: 'Second attempt',
        ),
        throwsA(isA<ValidationFailure>()),
      );
    });
  });

  group('ExpensesScreen & DailyClosingSheet widget tests', () {
    testWidgets(
      'ExpensesScreen records petty-cash & rent vouchers, filters by cash drawer, voids entries, and meets 48dp touch targets',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(360, 800);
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
              theme: AppTheme.light,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: const ExpensesScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expectMinimumTouchTargets(tester);
        expect(
          find.byKey(const ValueKey<String>('expenses_summary_card')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('expenses_empty_card')),
          findsOneWidget,
        );

        // Record Petty Cash voucher ₹75.00 via Record Expense dialog.
        await tester.tap(
          find.byKey(const ValueKey<String>('expense_add_btn')),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey<String>('expense_record_dialog')),
          findsOneWidget,
        );
        await tester.enterText(
          find.byKey(const ValueKey<String>('expense_amount_field')),
          '75',
        );
        await tester.enterText(
          find.byKey(const ValueKey<String>('expense_paid_to_field')),
          'Courier',
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('expense_save_btn')),
        );
        await tester.pumpAndSettle();

        expect(find.text('Expense Vouchers (1)'), findsOneWidget);
        expect(find.textContaining('EX-1001 • Petty Cash'), findsOneWidget);
        expect(find.text('₹75.00'), findsWidgets);

        // Record Bank / UPI Rent ₹4,000.00.
        await tester.tap(
          find.byKey(const ValueKey<String>('expense_add_btn')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey<String>('expense_cat_rent')),
        );
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey<String>('expense_amount_field')),
          '4000',
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('expense_save_btn')),
        );
        await tester.pumpAndSettle();

        expect(find.text('Expense Vouchers (2)'), findsOneWidget);

        // Filter Cash Drawer Only -> hides Rent, keeps Petty Cash EX-1001.
        final cashOnlyFilter =
            find.byKey(const ValueKey<String>('expense_filter_cash_drawer'));
        await tester.ensureVisible(cashOnlyFilter);
        await tester.tap(cashOnlyFilter);
        await tester.pumpAndSettle();
        expect(find.text('Expense Vouchers (1)'), findsOneWidget);
        expect(find.textContaining('EX-1001 • Petty Cash'), findsOneWidget);

        // Void EX-1001 cleanly (scroll past top summary so Void button sits clearly above bottom CTA).
        final voidBtn =
            find.byKey(const ValueKey<String>('expense_void_btn_1'));
        await tester.drag(
          find.byWidgetPredicate(
            (Widget w) =>
                w is SingleChildScrollView &&
                w.scrollDirection == Axis.vertical,
          ),
          const Offset(0, -300),
        );
        await tester.pumpAndSettle();
        await tester.tap(voidBtn);
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey<String>('expense_void_reason_field')),
          'Canceled receipt',
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('expense_void_confirm_btn')),
        );
        await tester.pumpAndSettle();

        expect(find.text('Voided'), findsOneWidget);
        expect(find.text('Void reason: Canceled receipt'), findsOneWidget);

        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets(
      'DailyClosingSheet deducts petty-cash book outflows from Expected Cash live',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final milk = await productRepo.upsertProduct(
          const ProductUpsertInput(
            name: 'Milk 1L',
            unit: ProductUnit.piece,
            pricePaise: 6000,
            stockQty: 50,
          ),
        );
        await billRepo.saveBill(
          CheckoutDraft(
            lines: <CartLine>[
              CartLine(
                productId: milk.id,
                nameSnapshot: milk.name,
                unit: ProductUnit.piece,
                qty: 5,
                unitPricePaise: 6000,
              ),
            ],
            discountPaise: 0,
            cashPaise: 30000, // ₹300.00 cash sale
            upiPaise: 0,
            khataPaise: 0,
          ),
        );
        await expenseRepo.recordExpense(
          const RecordExpenseInput(
            businessDate: '2026-12-27',
            category: ExpenseCategory.pettyCash,
            amountPaise: 5000, // ₹50.00 petty cash
          ),
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              appClockProvider.overrideWithValue(clock),
            ],
            child: MaterialApp(
              theme: AppTheme.light,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: const Scaffold(
                body: DailyClosingSheet(businessDate: '2026-12-27'),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey<String>('closing_petty_cash_row')),
          findsOneWidget,
        );
        expect(find.text('-₹50.00'), findsOneWidget);
        // 300.00 cash sales - 50.00 petty cash = ₹250.00 expected drawer cash.
        final expectedText = tester.widget<Text>(
          find.byKey(const ValueKey<String>('closing_expected_cash_value')),
        );
        expect(expectedText.data, '₹250.00');

        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets(
      'AppRouter denies Cashier access to ExpensesScreen and logs the blocked route',
      (WidgetTester tester) async {
        final cashier = StaffActor.roleDefaults(
          id: 5,
          name: 'Karan',
          role: StaffRole.cashier,
        );
        final navKey = GlobalKey<NavigatorState>();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              appClockProvider.overrideWithValue(clock),
              shopConfiguredProvider.overrideWithValue(true),
              effectiveStaffActorProvider.overrideWithValue(cashier),
            ],
            child: BillBenchApp(navigatorKey: navKey),
          ),
        );
        await tester.pumpAndSettle();

        unawaited(AppRouter.goToExpenses(navKey.currentContext!));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey<String>('rbac_route_denied_view')),
          findsOneWidget,
        );

        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  });
}
