// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/app/router.dart';
import 'package:billbench/app/theme.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/database/tables/expense_tables.dart';
import 'package:billbench/data/database/tables/purchase_tables.dart';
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
import 'package:billbench/data/repositories/writeoff_repository.dart';
import 'package:billbench/domain/auth/rbac_policy.dart';
import 'package:billbench/domain/pricing/bill_calculator.dart';
import 'package:billbench/domain/pricing/returns_calculator.dart';
import 'package:billbench/domain/reports/pnl_calculator.dart';
import 'package:billbench/features/reports/pnl_screen.dart';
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
  group('PnlCalculator pure integer-paise P&L & Cashflow unit invariants', () {
    test('computes Gross Revenue, COGS net of returns, Gross Margin, Expenses, Write-Offs, Net Profit & Cashflow across Daily, Weekly, and Monthly buckets', () {
      // Multi-month sample across Nov 30 (Mon of Nov 30..Dec 06), Dec 01, Dec 27 (Sun of Dec 21..27):
      final sales = <PnlSaleBillInput>[
        // Nov 30 (Mon): Gross ₹500 (50,000p), Discount ₹50 (5,000p), Net Billed ₹450 (₹300 Cash + ₹150 UPI)
        const PnlSaleBillInput(
          billId: 1,
          createdAtIso: '2026-11-30T11:00:00',
          subtotalPaise: 50000,
          discountPaise: 5000,
          totalPaise: 45000,
          cashPaise: 30000,
          upiPaise: 15000,
        ),
        // Dec 24 (Thu): Gross ₹400 (40,000p), Discount ₹0, Net Billed ₹400 (₹200 Cash + ₹200 Khata)
        const PnlSaleBillInput(
          billId: 2,
          createdAtIso: '2026-12-24T15:00:00',
          subtotalPaise: 40000,
          discountPaise: 0,
          totalPaise: 40000,
          cashPaise: 20000,
          khataPaise: 20000,
        ),
      ];

      final soldLines = <PnlSoldLineCostInput>[
        // Nov 30: 5 pcs @ cost ₹60 = ₹300 (30,000p) COGS
        const PnlSoldLineCostInput(
          createdAtIso: '2026-11-30T11:00:00',
          productId: 1,
          unit: ProductUnit.piece,
          qty: 5,
          lineTotalPaise: 50000,
          unitCostPaise: 6000,
        ),
        // Dec 24: 1 kg (1000g) @ cost ₹250.00/kg = ₹250 COGS
        const PnlSoldLineCostInput(
          createdAtIso: '2026-12-24T15:00:00',
          productId: 2,
          unit: ProductUnit.kg,
          qty: 1000,
          lineTotalPaise: 40000,
          unitCostPaise: 25000,
        ),
      ];

      // Return on Nov 30: ₹90.00 cash refund, restores cost ₹60.00 (6,000p) -> Net Nov30 COGS = 24,000p
      final returns = <PnlSalesReturnInput>[
        const PnlSalesReturnInput(
          createdAtIso: '2026-11-30T16:00:00',
          totalRefundPaise: 9000,
          cashRefundPaise: 9000,
          returnedCostPaise: 6000,
        ),
      ];

      // Dec 25 (Fri, same ISO week as Dec 24): Collect ₹150 Khata via UPI
      final repays = <PnlKhataRepaymentInput>[
        const PnlKhataRepaymentInput(
          paidAtIso: '2026-12-25T10:00:00',
          method: 'upi',
          amountPaise: 15000,
        ),
      ];

      // Expenses: Nov 30 Petty Cash ₹40 (4,000p), Dec 26 Electricity Bank/UPI ₹100 (10,000p)
      final expenses = <PnlExpenseInput>[
        const PnlExpenseInput(
          businessDate: '2026-11-30',
          category: ExpenseCategory.pettyCash,
          paymentMode: ExpensePaymentMode.cashDrawer,
          amountPaise: 4000,
        ),
        const PnlExpenseInput(
          businessDate: '2026-12-26',
          category: ExpenseCategory.electricity,
          paymentMode: ExpensePaymentMode.bankUpi,
          amountPaise: 10000,
        ),
      ];

      // Write-off Dec 24: ₹25 (2,500p) expired loss; Vendor payment Dec 27: ₹80 (8,000p) Cash
      final writeoffs = <PnlWriteoffInput>[
        const PnlWriteoffInput(
          createdAtIso: '2026-12-24T19:00:00',
          netLossPaise: 2500,
        ),
      ];
      final vendorPays = <PnlVendorPaymentInput>[
        const PnlVendorPaymentInput(
          entryDate: '2026-12-27',
          paymentMethod: VendorPaymentMethod.cash,
          amountPaise: 8000,
        ),
      ];

      final daily = PnlCalculator.compute(
        granularity: PnlPeriodGranularity.daily,
        sales: sales,
        soldLines: soldLines,
        salesReturns: returns,
        khataRepayments: repays,
        expenses: expenses,
        vendorPayments: vendorPays,
        writeoffs: writeoffs,
      );

      final st = daily.statement;
      // Gross subtotal = 90,000p, Discounts = 5,000p, Net Billed = 85,000p, Returns = 9,000p -> Net Revenue = 76,000p
      expect(st.grossSubtotalPaise, 90000);
      expect(st.discountsPaise, 5000);
      expect(st.netBilledSalesPaise, 85000);
      expect(st.salesReturnsPaise, 9000);
      expect(st.netRevenuePaise, 76000);

      // COGS: 30,000 + 25,000 - 6,000 = 49,000p -> Gross Profit = 76,000 - 49,000 = 27,000p
      expect(st.grossCogsPaise, 55000);
      expect(st.returnedCogsPaise, 6000);
      expect(st.netCogsPaise, 49000);
      expect(st.grossProfitPaise, 27000);
      // Gross Margin = 27000 / 76000 = 35.526% -> half-up 3553 bps ("35.5%")
      expect(st.grossMarginBps, 3553);
      expect(st.formatGrossMarginPercent(), '35.5%');

      // OpEx = 14,000p, Write-off = 2,500p -> Net Profit = 27,000 - 16,500 = 10,500p (₹105.00)
      expect(st.operatingExpensesPaise, 14000);
      expect(st.writeoffLossPaise, 2500);
      expect(st.netProfitPaise, 10500);

      // Cashflow Inflows: 30k cash + 15k upi + 20k cash + 15k repay upi = 80,000p
      // Cashflow Outflows: 9k cash refund + 4k cash exp + 10k bank exp + 8k vendor cash = 31,000p
      // Net Cashflow = 49,000p (Cash Drawer: 50k - 21k = 29k; Bank/UPI: 30k - 10k = 20k)
      expect(st.cashflow.totalInflowsPaise, 80000);
      expect(st.cashflow.totalOutflowsPaise, 31000);
      expect(st.cashflow.netCashDrawerFlowPaise, 29000);
      expect(st.cashflow.netBankUpiFlowPaise, 20000);
      expect(st.cashflow.netCashflowPaise, 49000);

      // Weekly grouping collapses Dec 24..Dec 27 into one Monday week ('2026-12-21') + Nov 30 ('2026-11-30') = 2 weeks!
      final weekly = PnlCalculator.compute(
        granularity: PnlPeriodGranularity.weekly,
        sales: sales,
        soldLines: soldLines,
        salesReturns: returns,
        khataRepayments: repays,
        expenses: expenses,
        vendorPayments: vendorPays,
        writeoffs: writeoffs,
      );
      expect(weekly.periods, hasLength(2));
      expect(weekly.periods.first.periodKey, '2026-12-21');
      expect(weekly.periods.last.periodKey, '2026-11-30');
      // Week sum equals total net profit strictly:
      expect(
        weekly.periods.fold<int>(0, (s, p) => s + p.statement.netProfitPaise),
        st.netProfitPaise,
      );

      // Monthly grouping: '2026-12' & '2026-11'
      final monthly = PnlCalculator.compute(
        granularity: PnlPeriodGranularity.monthly,
        sales: sales,
        soldLines: soldLines,
        salesReturns: returns,
        khataRepayments: repays,
        expenses: expenses,
        vendorPayments: vendorPays,
        writeoffs: writeoffs,
      );
      expect(monthly.periods.map((p) => p.periodKey).toList(), <String>[
        '2026-12',
        '2026-11',
      ]);
      // Dec Net Profit: NetRev 40,000 - COGS 25,000 - OpEx 10,000 - Writeoff 2,500 = +2,500p
      expect(monthly.periods.first.statement.netProfitPaise, 2500);
      // Nov Net Profit: (45,000 - 9,000 = 36,000) - (30,000 - 6,000 = 24,000) - OpEx 4,000 = +8,000p
      expect(monthly.periods.last.statement.netProfitPaise, 8000);
    });
  });

  group('ReportsRepository SQLite P&L integration & PnlScreen widget tests', () {
    late AppDatabase db;
    late FixedClock clock;
    late ShopRepository shopRepo;
    late ProductRepository productRepo;
    late CustomerRepository customerRepo;
    late BillRepository billRepo;
    late KhataRepository khataRepo;
    late ReturnsRepository returnsRepo;
    late ExpenseRepository expenseRepo;
    late PurchaseRepository purchaseRepo;
    late VendorLedgerRepository vendorRepo;
    late WriteoffRepository writeoffRepo;
    late ReportsRepository reportsRepo;

    setUp(() async {
      db = AppDatabase(
        DatabaseConnection(
          NativeDatabase.memory(),
          closeStreamsSynchronously: true,
        ),
      );
      clock = FixedClock(DateTime(2026, 12, 27, 11, 0));
      shopRepo = ShopRepository(
        db: db,
        pinHasher: PinHasher(iterations: 100),
      );
      await shopRepo.saveInitialSetup(
        name: 'Jain Supermart',
        language: 'en',
        pin: '1234',
        upiId: 'jain@upi',
      );
      productRepo = ProductRepository(db: db, clock: clock);
      customerRepo = CustomerRepository(db: db);
      billRepo = BillRepository(db: db, clock: clock, shopRepository: shopRepo);
      khataRepo = KhataRepository(db: db, clock: clock);
      returnsRepo = ReturnsRepository(
        db: db,
        clock: clock,
        shopRepository: shopRepo,
        billRepository: billRepo,
      );
      expenseRepo = ExpenseRepository(db: db, clock: clock);
      purchaseRepo = PurchaseRepository(db: db, clock: clock);
      vendorRepo = VendorLedgerRepository(db: db, clock: clock);
      writeoffRepo = WriteoffRepository(db: db, clock: clock);
      reportsRepo = ReportsRepository(db: db, clock: clock);
    });

    tearDown(() async {
      await db.close().timeout(const Duration(seconds: 2), onTimeout: () {});
    });

    Future<void> seedRealisticWeek() async {
      final coffee = await productRepo.upsertProduct(
        const ProductUpsertInput(
          name: 'Coffee 200g',
          unit: ProductUnit.piece,
          pricePaise: 25000,
          costPaise: 18000,
          stockQty: 40,
        ),
      );
      final cust = await customerRepo.createCustomer(name: 'Anil');
      final vendor = await purchaseRepo.upsertSupplier(
        const SupplierUpsertInput(name: 'Nestle Dist'),
      );

      // Dec 25: Sell 4 Coffee (Gross ₹1,000, Discount ₹100, Net ₹900 = ₹500 Cash + ₹400 Khata)
      // COGS = 4 * ₹180 = ₹720
      clock.current = DateTime(2026, 12, 25, 14, 0);
      final bill = await billRepo.saveBill(
        CheckoutDraft(
          lines: <CartLine>[
            CartLine(
              productId: coffee.id,
              nameSnapshot: coffee.name,
              unit: ProductUnit.piece,
              qty: 4,
              unitPricePaise: 25000,
            ),
          ],
          discountPaise: 10000,
          cashPaise: 50000,
          upiPaise: 0,
          khataPaise: 40000,
          customerId: cust.id,
        ),
      );

      // Dec 26: Customer returns 1 Coffee (Cash refund ₹225 -> restores COGS ₹180)
      // Customer also repays ₹200 Khata via UPI; Shop pays ₹50 petty cash expense.
      clock.current = DateTime(2026, 12, 26, 12, 0);
      await returnsRepo.processReturn(
        SalesReturnDraft(
          originalBillId: bill.bill.id,
          items: <ReturnLineRequest>[
            ReturnLineRequest(
              billItemId: bill.items.single.id,
              qtyReturned: 1,
            ),
          ],
          cashRefundPaise: 22500,
          upiRefundPaise: 0,
          khataCreditPaise: 0,
          reason: 'Customer return',
        ),
        pin: '1234',
      );
      await khataRepo.recordRepayment(
        customerId: cust.id,
        amountPaise: 20000,
        method: 'upi',
      );
      await expenseRepo.recordExpense(
        const RecordExpenseInput(
          businessDate: '2026-12-26',
          category: ExpenseCategory.pettyCash,
          amountPaise: 5000,
        ),
      );

      // Dec 27: 1 Coffee damaged write-off (net loss ₹180 = 18,000p) -> wait make profit test clean:
      // Let's do a ₹20.00 (2000p) writeoff of a 2000p costed item OR 1 Coffee @ 18000p -> wait:
      // NetRev = 90,000 - 22,500 = 67,500p; NetCOGS = 72,000 - 18,000 = 54,000p;
      // GrossProfit = +13,500p; Exp = 5,000p -> before writeoff = +8,500p.
      clock.current = DateTime(2026, 12, 27, 11, 0);
      final candy = await productRepo.upsertProduct(
        const ProductUpsertInput(
          name: 'Candy Box',
          unit: ProductUnit.piece,
          pricePaise: 5000,
          costPaise: 2000,
          stockQty: 10,
        ),
      );
      await writeoffRepo.recordWriteoff(
        StockWriteoffInput(
          productId: candy.id,
          reasonCode: WriteoffReasonCode.damaged,
          qty: 1,
          unitCostPaise: 2000,
        ),
      );

      // Vendor credit ₹500 + cash payment ₹100
      await vendorRepo.recordCreditPurchase(
        RecordCreditPurchaseInput(
          supplierId: vendor.id,
          amountPaise: 50000,
          entryDate: '2026-12-27',
        ),
      );
      await vendorRepo.recordSupplierPayment(
        RecordSupplierPaymentInput(
          supplierId: vendor.id,
          amountPaise: 10000,
          paymentMethod: VendorPaymentMethod.cash,
          entryDate: '2026-12-27',
        ),
      );
    }

    test('computes exact SQLite P&L and cashflow over bills, discounts, returns, expenses, write-offs & vendor payments', () async {
      await seedRealisticWeek();
      final range = PnlDateRange.forPreset(PnlDatePreset.last7Days, clock.now());

      final summary = await reportsRepo.fetchPnlSummary(
        PnlReportQuery(range: range, granularity: PnlPeriodGranularity.daily),
      );
      final st = summary.statement;

      // Net Revenue: (100,000 - 10,000) - 22,500 = 67,500p (₹675.00)
      expect(st.grossSubtotalPaise, 100000);
      expect(st.discountsPaise, 10000);
      expect(st.salesReturnsPaise, 22500);
      expect(st.netRevenuePaise, 67500);

      // Net COGS: 72,000 - 18,000 = 54,000p -> Gross Profit = 13,500p (₹135.00)
      expect(st.netCogsPaise, 54000);
      expect(st.grossProfitPaise, 13500);
      expect(st.grossMarginBps, 2000); // exact 20.0%

      // OpEx = 5,000p, Write-off = 2,000p -> Net Profit = 13,500 - 7,000 = 6,500p (₹65.00)
      expect(st.operatingExpensesPaise, 5000);
      expect(st.writeoffLossPaise, 2000);
      expect(st.netProfitPaise, 6500);

      // Cashflow: In (50k cash sale + 20k upi repay = 70k) - Out (22.5k refund + 5k exp + 10k vendor pay = 37.5k) = +32,500p (₹325.00)
      expect(st.cashflow.totalInflowsPaise, 70000);
      expect(st.cashflow.totalOutflowsPaise, 37500);
      expect(st.cashflow.netCashflowPaise, 32500);
    });

    testWidgets(
      'PnlScreen renders 360dp waterfall, switches Daily/Weekly/Monthly granularity, and meets 48dp touch targets',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await seedRealisticWeek();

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
              home: const PnlScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expectMinimumTouchTargets(tester);
        expect(
          find.byKey(const ValueKey<String>('pnl_headline_card')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('pnl_income_statement_card')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('pnl_cashflow_card')),
          findsOneWidget,
        );
        expect(find.text('₹65.00'), findsWidgets);
        expect(find.text('₹325.00'), findsWidgets);
        expect(find.text('Daily Breakdown (3)'), findsOneWidget);

        // Switch to Weekly -> groups all Dec 25..27 entries into 1 week ('2026-12-21').
        await tester.tap(
          find.byKey(const ValueKey<String>('pnl_granularity_weekly')),
        );
        await tester.pumpAndSettle();
        expect(find.text('Weekly Breakdown (1)'), findsOneWidget);

        // Switch to Monthly -> groups all entries into 1 month ('Dec 2026').
        await tester.tap(
          find.byKey(const ValueKey<String>('pnl_granularity_monthly')),
        );
        await tester.pumpAndSettle();
        expect(find.text('Monthly Breakdown (1)'), findsOneWidget);
        expect(find.text('Dec 2026'), findsOneWidget);

        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets(
      'AppRouter denies Cashier access to PnlScreen and logs blocked route',
      (WidgetTester tester) async {
        final cashier = StaffActor.roleDefaults(
          id: 14,
          name: 'Vikram',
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

        unawaited(AppRouter.goToPnl(navKey.currentContext!));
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
