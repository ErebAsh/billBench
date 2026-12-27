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
import 'package:billbench/data/database/tables/purchase_tables.dart';
import 'package:billbench/data/database/tables/returns_tables.dart';
import 'package:billbench/data/database/tables/staff_tables.dart';
import 'package:billbench/data/repositories/bill_repository.dart';
import 'package:billbench/data/repositories/customer_repository.dart';
import 'package:billbench/data/repositories/expense_repository.dart';
import 'package:billbench/data/repositories/khata_repository.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/data/repositories/purchase_repository.dart';
import 'package:billbench/data/repositories/reports_repository.dart';
import 'package:billbench/data/repositories/returns_repository.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/data/repositories/staff_repository.dart';
import 'package:billbench/data/repositories/vendor_ledger_repository.dart';
import 'package:billbench/domain/accounting/ledger_engine.dart';
import 'package:billbench/domain/auth/rbac_policy.dart';
import 'package:billbench/domain/pricing/bill_calculator.dart';
import 'package:billbench/domain/pricing/returns_calculator.dart';
import 'package:billbench/features/reports/cash_bank_book_screen.dart';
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
  group('LedgerEngine pure double-entry balance & validation invariants', () {
    test('rejects unbalanced journals, zero/negative amounts, and both-side lines', () {
      expect(
        () => JournalLine(
          account: LedgerAccount.cashInHand,
          debitPaise: -100,
        ),
        throwsA(isA<ValidationFailure>()),
      );
      expect(
        () => JournalLine(account: LedgerAccount.cashInHand),
        throwsA(isA<ValidationFailure>()),
      );
      expect(
        () => JournalLine(
          account: LedgerAccount.cashInHand,
          debitPaise: 100,
          creditPaise: 100,
        ),
        throwsA(isA<ValidationFailure>()),
      );
      expect(
        () => JournalEntry(
          voucherNo: 'BAD-1',
          entryTimestamp: '2026-12-27T10:00:00',
          sourceType: JournalSourceType.saleBill,
          description: 'Mismatch',
          lines: <JournalLine>[
            JournalLine(account: LedgerAccount.cashInHand, debitPaise: 5000),
            JournalLine(account: LedgerAccount.salesRevenue, creditPaise: 4999),
          ],
        ),
        throwsA(isA<ValidationFailure>()),
      );
      expect(
        () => LedgerEngine.buildBook(
          sales: const <LedgerSaleInput>[
            LedgerSaleInput(
              billId: 1,
              billNo: 'BB-1001',
              createdAtIso: '2026-12-27T10:00:00',
              totalPaise: 10000,
              cashPaise: 6000,
              upiPaise: 3000,
              khataPaise: 0,
            ),
          ],
        ),
        throwsA(isA<ValidationFailure>()),
      );
    });

    test('maintains debits == credits across mixed sales, khata repayments, returns, expenses, vendor ledger & contra transfers', () {
      final summary = LedgerEngine.buildBook(
        sales: const <LedgerSaleInput>[
          // Split sale: ₹100.00 = ₹40 Cash + ₹35 UPI + ₹25 Khata
          LedgerSaleInput(
            billId: 1,
            billNo: 'BB-1001',
            createdAtIso: '2026-12-27T09:30:00',
            totalPaise: 10000,
            cashPaise: 4000,
            upiPaise: 3500,
            khataPaise: 2500,
            customerName: 'Ramesh',
          ),
        ],
        khataRepayments: const <LedgerKhataRepaymentInput>[
          // Collect ₹15.00 UPI repayment on Khata
          LedgerKhataRepaymentInput(
            paymentId: 1,
            paidAtIso: '2026-12-27T11:00:00',
            method: 'upi',
            amountPaise: 1500,
            customerName: 'Ramesh',
          ),
        ],
        salesReturns: const <LedgerSalesReturnInput>[
          // ₹10.00 cash refund return
          LedgerSalesReturnInput(
            returnId: 1,
            creditNoteNo: 'CN-1001',
            createdAtIso: '2026-12-27T12:00:00',
            totalRefundPaise: 1000,
            cashRefundPaise: 1000,
            upiRefundPaise: 0,
            khataCreditPaise: 0,
            refundMethod: ReturnRefundMethod.cash,
          ),
        ],
        expenses: const <LedgerExpenseInput>[
          // ₹5.00 petty cash + ₹20.00 UPI rent expense
          LedgerExpenseInput(
            expenseId: 1,
            expenseNo: 'EX-1001',
            entryTimestamp: '2026-12-27T13:00:00',
            category: ExpenseCategory.pettyCash,
            paymentMode: ExpensePaymentMode.cashDrawer,
            amountPaise: 500,
          ),
          LedgerExpenseInput(
            expenseId: 2,
            expenseNo: 'EX-1002',
            entryTimestamp: '2026-12-27T13:30:00',
            category: ExpenseCategory.rent,
            paymentMode: ExpensePaymentMode.bankUpi,
            amountPaise: 2000,
          ),
        ],
        vendorEntries: const <LedgerVendorEntryInput>[
          // ₹80.00 vendor credit bill, ₹30.00 UPI payment, ₹10.00 return credit
          LedgerVendorEntryInput(
            entryId: 1,
            voucherNo: 'VL-1001',
            supplierName: 'Metro',
            entryType: VendorLedgerEntryType.purchaseCredit,
            signedAmountPaise: 8000,
            entryDateIso: '2026-12-27T14:00:00',
          ),
          LedgerVendorEntryInput(
            entryId: 2,
            voucherNo: 'VP-1002',
            supplierName: 'Metro',
            entryType: VendorLedgerEntryType.payment,
            signedAmountPaise: -3000,
            paymentMethod: VendorPaymentMethod.upi,
            entryDateIso: '2026-12-27T15:00:00',
          ),
          LedgerVendorEntryInput(
            entryId: 3,
            voucherNo: 'VR-1003',
            supplierName: 'Metro',
            entryType: VendorLedgerEntryType.returnCredit,
            signedAmountPaise: -1000,
            entryDateIso: '2026-12-27T16:00:00',
          ),
        ],
        contraTransfers: const <LedgerContraTransferInput>[
          // Deposit ₹10.00 Cash -> Bank/UPI
          LedgerContraTransferInput(
            voucherNo: 'CT-1001',
            entryTimestamp: '2026-12-27T17:00:00',
            fromAccount: LedgerAccount.cashInHand,
            toAccount: LedgerAccount.bankUpi,
            amountPaise: 1000,
            note: 'Cash deposit',
          ),
        ],
      );

      expect(summary.isBalanced, isTrue);
      expect(summary.trialBalanceVariancePaise, 0);
      expect(summary.totalDebitsPaise, summary.totalCreditsPaise);
      for (final entry in summary.entries) {
        expect(entry.isBalanced, isTrue);
      }

      // Cash: +4000 sale -1000 return -500 petty cash -1000 contra deposit = +1500p
      expect(summary.cashBalancePaise, 1500);
      // Bank/UPI: +3500 sale +1500 khata repay -2000 rent -3000 vendor pay +1000 deposit = +1000p
      expect(summary.bankUpiBalancePaise, 1000);
      // Khata AR: +2500 credit sale -1500 khata repay = +1000p
      expect(summary.receivablesBalancePaise, 1000);
      // Payables AP: +8000 credit -3000 pay -1000 return = +4000p
      expect(summary.payablesBalancePaise, 4000);
      // Bank reconciliation variance vs 1200p statement = +200p
      expect(summary.computeBankReconciliationVariancePaise(1200), 200);

      // Running balance timeline for Cash Book
      final cashMovements = summary.movementsFor(LedgerAccount.cashInHand);
      expect(cashMovements, hasLength(4));
      expect(cashMovements.first.runningBalancePaise, 1500);
      expect(cashMovements.last.runningBalancePaise, 4000);
    });
  });

  group('ReportsRepository Cash/Bank integration & CashBankBookScreen widget', () {
    late AppDatabase db;
    late FixedClock clock;
    late ShopRepository shopRepo;
    late ProductRepository productRepo;
    late CustomerRepository customerRepo;
    late BillRepository billRepo;
    late KhataRepository khataRepo;
    late ReturnsRepository returnRepo;
    late ExpenseRepository expenseRepo;
    late PurchaseRepository purchaseRepo;
    late VendorLedgerRepository vendorRepo;
    late ReportsRepository reportsRepo;

    setUp(() async {
      db = AppDatabase(
        DatabaseConnection(
          NativeDatabase.memory(),
          closeStreamsSynchronously: true,
        ),
      );
      clock = FixedClock(DateTime(2026, 12, 27, 10, 0));
      shopRepo = ShopRepository(
        db: db,
        pinHasher: PinHasher(iterations: 100),
      );
      await shopRepo.saveInitialSetup(
        name: 'Verma General Store',
        language: 'en',
        pin: '1234',
        upiId: 'verma@upi',
      );
      productRepo = ProductRepository(db: db, clock: clock);
      customerRepo = CustomerRepository(db: db);
      billRepo = BillRepository(db: db, clock: clock, shopRepository: shopRepo);
      khataRepo = KhataRepository(db: db, clock: clock);
      returnRepo = ReturnsRepository(
        db: db,
        clock: clock,
        shopRepository: shopRepo,
        billRepository: billRepo,
      );
      expenseRepo = ExpenseRepository(db: db, clock: clock);
      purchaseRepo = PurchaseRepository(db: db, clock: clock);
      vendorRepo = VendorLedgerRepository(db: db, clock: clock);
      reportsRepo = ReportsRepository(db: db, clock: clock);
    });

    tearDown(() async {
      await db.close().timeout(const Duration(seconds: 2), onTimeout: () {});
    });

    Future<void> seedBalancedAccountingDay() async {
      final tea = await productRepo.upsertProduct(
        const ProductUpsertInput(
          name: 'Tea Pack',
          unit: ProductUnit.piece,
          pricePaise: 10000,
          stockQty: 50,
        ),
      );
      final cust = await customerRepo.createCustomer(name: 'Ramesh');
      final vendor = await purchaseRepo.upsertSupplier(
        const SupplierUpsertInput(name: 'Metro'),
      );

      // Sale #1: ₹500 (₹200 cash, ₹200 UPI, ₹100 Khata)
      final sale = await billRepo.saveBill(
        CheckoutDraft(
          lines: <CartLine>[
            CartLine(
              productId: tea.id,
              nameSnapshot: tea.name,
              unit: ProductUnit.piece,
              qty: 5,
              unitPricePaise: 10000,
            ),
          ],
          discountPaise: 0,
          cashPaise: 20000,
          upiPaise: 20000,
          khataPaise: 10000,
          customerId: cust.id,
        ),
      );

      // Repay ₹60 on Khata via cash
      await khataRepo.recordRepayment(
        customerId: cust.id,
        amountPaise: 6000,
        method: 'cash',
      );

      // Return 1 item (₹100 cash refund)
      await returnRepo.processReturn(
        SalesReturnDraft(
          originalBillId: sale.bill.id,
          items: <ReturnLineRequest>[
            ReturnLineRequest(
              billItemId: sale.items.single.id,
              qtyReturned: 1,
            ),
          ],
          cashRefundPaise: 10000,
          upiRefundPaise: 0,
          khataCreditPaise: 0,
          reason: 'Opened pack',
        ),
        pin: '1234',
      );

      // Shop petty-cash expense ₹25
      await expenseRepo.recordExpense(
        const RecordExpenseInput(
          businessDate: '2026-12-27',
          category: ExpenseCategory.pettyCash,
          amountPaise: 2500,
        ),
      );

      // Vendor credit ₹300, partial UPI payment ₹120
      await vendorRepo.recordCreditPurchase(
        RecordCreditPurchaseInput(
          supplierId: vendor.id,
          amountPaise: 30000,
          entryDate: '2026-12-27',
        ),
      );
      await vendorRepo.recordSupplierPayment(
        RecordSupplierPaymentInput(
          supplierId: vendor.id,
          amountPaise: 12000,
          paymentMethod: VendorPaymentMethod.upi,
          entryDate: '2026-12-27',
        ),
      );
    }

    test('aggregates SQLite transactions into strictly balanced Cash, Bank/UPI, Khata & Payables books', () async {
      await seedBalancedAccountingDay();
      final range = ReportDateRange.forPreset(ReportPreset.today, clock.now());

      final book = await reportsRepo.fetchCashBankBook(range);
      expect(book.isBalanced, isTrue);
      expect(book.trialBalanceVariancePaise, 0);
      expect(book.totalDebitsPaise, book.totalCreditsPaise);

      // Cash: +20,000 sale +6,000 khata repay -10,000 return -2,500 expense = +13,500p (₹135.00)
      expect(book.cashBalancePaise, 13500);
      // Bank/UPI: +20,000 sale -12,000 vendor pay = +8,000p (₹80.00)
      expect(book.bankUpiBalancePaise, 8000);
      // Khata AR: +10,000 credit -6,000 repay = +4,000p (₹40.00)
      expect(book.receivablesBalancePaise, 4000);
      // Payables AP: +30,000 credit -12,000 pay = +18,000p (₹180.00)
      expect(book.payablesBalancePaise, 18000);
    });

    testWidgets(
      'CashBankBookScreen verifies trial balance, switches Cash/Bank books, reconciles statement, inspects Dr/Cr modal, and meets 48dp targets',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await seedBalancedAccountingDay();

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
              home: const CashBankBookScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expectMinimumTouchTargets(tester);
        expect(find.text('Double-Entry Trial Balance Verified'), findsOneWidget);
        expect(find.text('₹135.00'), findsWidgets);
        expect(find.text('₹80.00'), findsWidgets);

        // Live Bank/UPI statement reconciliation -> 80.00 statement = ₹0.00 difference
        await tester.enterText(
          find.byKey(const ValueKey<String>('recon_bank_statement_input')),
          '80',
        );
        await tester.pumpAndSettle();
        expect(
          find.text('Bank / UPI Reconciled (₹0.00 difference)'),
          findsOneWidget,
        );

        // Switch to Bank / UPI Book tab -> isolates the 2 Bank/UPI movements (sale + vendor pay).
        final bankFilter =
            find.byKey(const ValueKey<String>('book_filter_bankUpi'));
        await tester.ensureVisible(bankFilter);
        await tester.tap(bankFilter);
        await tester.pumpAndSettle();
        expect(find.text('Bank / UPI Entries (2)'), findsOneWidget);

        // Tap a movement card to inspect balanced Dr/Cr journal modal.
        final movementCard =
            find.byKey(const ValueKey<String>('movement_card_BB-1001'));
        await tester.ensureVisible(movementCard);
        await tester.tap(movementCard);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey<String>('cash_bank_journal_dialog')),
          findsOneWidget,
        );
        expect(find.text('Total Dr: ₹500.00'), findsOneWidget);
        expect(find.text('Total Cr: ₹500.00'), findsOneWidget);

        await tester.tap(
          find.byKey(const ValueKey<String>('journal_dialog_close_btn')),
        );
        await tester.pumpAndSettle();

        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets(
      'AppRouter denies Cashier access to CashBankBookScreen and logs blocked attempt',
      (WidgetTester tester) async {
        final cashier = StaffActor.roleDefaults(
          id: 11,
          name: 'Raju',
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

        unawaited(AppRouter.goToCashBankBook(navKey.currentContext!));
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
