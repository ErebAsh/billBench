// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/app/router.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/database/tables/branch_tables.dart';
import 'package:billbench/data/database/tables/staff_tables.dart';
import 'package:billbench/data/repositories/dashboard_repository.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/data/repositories/reports_repository.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/data/repositories/staff_repository.dart';
import 'package:billbench/domain/auth/rbac_policy.dart';
import 'package:billbench/features/products/low_stock_screen.dart';
import 'package:billbench/main.dart';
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
  late ShopRepository shopRepo;
  late ProductRepository productRepo;
  late ReportsRepository reportsRepo;

  setUp(() async {
    db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    clock = FixedClock(DateTime(2026, 12, 10, 16, 0));
    shopRepo = ShopRepository(
      db: db,
      pinHasher: PinHasher(iterations: 1000),
    );
    await shopRepo.saveInitialSetup(
      name: 'Sharma Kirana',
      language: 'en',
      pin: '1234',
      upiId: 'sharma@upi',
    );
    productRepo = ProductRepository(db: db);
    reportsRepo = ReportsRepository(db: db, clock: clock);
  });

  tearDown(() async {
    await db.close();
  });

  Future<void> seedMultiBranchFixture() async {
    final atta = await productRepo.upsertProduct(
      const ProductUpsertInput(
        name: 'Aashirvaad Atta 5kg',
        unit: ProductUnit.piece,
        pricePaise: 25000,
        costPaise: 20000,
        stockQty: 20,
        lowStockQty: 5,
      ),
    );
    final sugar = await productRepo.upsertProduct(
      const ProductUpsertInput(
        name: 'Sugar Loose',
        unit: ProductUnit.kg,
        pricePaise: 4400,
        costPaise: 3800,
        stockQty: 3000,
        lowStockQty: 5000,
      ),
    );

    // Seed Branch 2 (Active Outlet) & Branch 3 (Inactive Outlet)
    await db.into(db.branches).insert(
          BranchesCompanion.insert(
            id: const Value<int>(2),
            storeUid: 'sharma-kirana',
            branchCode: 'NORTH',
            name: 'North Market Outlet',
            role: Value<String>(BranchRole.outlet.dbValue),
            status: Value<String>(BranchStatus.active.dbValue),
            createdAt: '2026-12-01T08:00:00',
            updatedAt: '2026-12-10T15:30:00',
          ),
        );
    await db.into(db.branches).insert(
          BranchesCompanion.insert(
            id: const Value<int>(3),
            storeUid: 'sharma-kirana',
            branchCode: 'OLD03',
            name: 'Old Godown Counter',
            role: Value<String>(BranchRole.outlet.dbValue),
            status: Value<String>(BranchStatus.inactive.dbValue),
            createdAt: '2026-12-01T08:00:00',
            updatedAt: '2026-12-02T10:00:00',
          ),
        );

    // Branch stock balances (Branch 1: 1 low stock (sugar); Branch 2: 2 low stock)
    await db.into(db.branchStockBalances).insert(
          BranchStockBalancesCompanion.insert(
            branchId: 1,
            productId: atta.id,
            stockQty: const Value<int>(20),
            lowStockQty: const Value<int>(5),
            updatedAt: '2026-12-10T15:00:00',
          ),
        );
    await db.into(db.branchStockBalances).insert(
          BranchStockBalancesCompanion.insert(
            branchId: 1,
            productId: sugar.id,
            stockQty: const Value<int>(3000),
            lowStockQty: const Value<int>(5000),
            updatedAt: '2026-12-10T15:00:00',
          ),
        );
    await db.into(db.branchStockBalances).insert(
          BranchStockBalancesCompanion.insert(
            branchId: 2,
            productId: atta.id,
            stockQty: const Value<int>(2),
            lowStockQty: const Value<int>(5),
            updatedAt: '2026-12-10T15:00:00',
          ),
        );
    await db.into(db.branchStockBalances).insert(
          BranchStockBalancesCompanion.insert(
            branchId: 2,
            productId: sugar.id,
            stockQty: const Value<int>(0),
            lowStockQty: const Value<int>(5000),
            updatedAt: '2026-12-10T15:00:00',
          ),
        );

    // Today's bills (2026-12-10)
    // Branch 1: ₹500.00 (2 Atta -> ₹100.00 margin)
    final b1Id = await db.into(db.bills).insert(
          BillsCompanion.insert(
            billNo: 'MAIN-101',
            createdAt: '2026-12-10T10:30:00',
            branchId: const Value<int>(1),
            subtotalPaise: 50000,
            totalPaise: 50000,
          ),
        );
    await db.into(db.billItems).insert(
          BillItemsCompanion.insert(
            billId: b1Id,
            productId: atta.id,
            nameSnapshot: atta.name,
            qty: 2,
            unitPricePaise: 25000,
            lineTotalPaise: 50000,
          ),
        );
    await db.into(db.payments).insert(
          PaymentsCompanion.insert(
            branchId: const Value<int>(1),
            billId: Value<int?>(b1Id),
            method: 'cash',
            amountPaise: 30000,
            paidAt: '2026-12-10T10:30:00',
          ),
        );
    await db.into(db.payments).insert(
          PaymentsCompanion.insert(
            branchId: const Value<int>(1),
            billId: Value<int?>(b1Id),
            method: 'upi',
            amountPaise: 20000,
            paidAt: '2026-12-10T10:30:00',
          ),
        );

    // Branch 2: ₹250.00 (1 Atta -> ₹50.00 margin)
    final b2Id = await db.into(db.bills).insert(
          BillsCompanion.insert(
            billNo: 'NORTH-201',
            createdAt: '2026-12-10T12:15:00',
            branchId: const Value<int>(2),
            subtotalPaise: 25000,
            totalPaise: 25000,
          ),
        );
    await db.into(db.billItems).insert(
          BillItemsCompanion.insert(
            billId: b2Id,
            productId: atta.id,
            nameSnapshot: atta.name,
            qty: 1,
            unitPricePaise: 25000,
            lineTotalPaise: 25000,
          ),
        );
    await db.into(db.payments).insert(
          PaymentsCompanion.insert(
            branchId: const Value<int>(2),
            billId: Value<int?>(b2Id),
            method: 'cash',
            amountPaise: 25000,
            paidAt: '2026-12-10T12:15:00',
          ),
        );

    // Yesterday's bill (2026-12-09) on Branch 2: ₹88.00 (2 kg Sugar -> ₹12.00 margin)
    final bPrevId = await db.into(db.bills).insert(
          BillsCompanion.insert(
            billNo: 'NORTH-199',
            createdAt: '2026-12-09T17:00:00',
            branchId: const Value<int>(2),
            subtotalPaise: 8800,
            totalPaise: 8800,
          ),
        );
    await db.into(db.billItems).insert(
          BillItemsCompanion.insert(
            billId: bPrevId,
            productId: sugar.id,
            nameSnapshot: sugar.name,
            qty: 2000,
            unitPricePaise: 4400,
            lineTotalPaise: 8800,
          ),
        );
    await db.into(db.payments).insert(
          PaymentsCompanion.insert(
            branchId: const Value<int>(2),
            billId: Value<int?>(bPrevId),
            method: 'upi',
            amountPaise: 8800,
            paidAt: '2026-12-09T17:00:00',
          ),
        );

    // Inactive Branch 3 bill today: ₹100.00
    await db.into(db.bills).insert(
          BillsCompanion.insert(
            billNo: 'OLD03-1',
            createdAt: '2026-12-10T09:30:00',
            branchId: const Value<int>(3),
            subtotalPaise: 10000,
            totalPaise: 10000,
          ),
        );

    // Cash variance: Branch 1 closed shift (+₹20.00 over), Branch 2 day closing (-₹50.00 short)
    await db.into(db.cashShifts).insert(
          CashShiftsCompanion.insert(
            branchId: const Value<int>(1),
            shiftNo: 'SH-B1-1',
            staffNameSnapshot: 'Owner',
            status: ShiftStatus.closed.dbValue,
            openedAt: '2026-12-10T08:00:00',
            closedAt: const Value<String?>('2026-12-10T15:00:00'),
            openingCashPaise: 10000,
            expectedCashPaise: const Value<int?>(40000),
            countedCashPaise: const Value<int?>(42000),
            variancePaise: const Value<int?>(2000),
          ),
        );
    await db.into(db.dayClosings).insert(
          DayClosingsCompanion.insert(
            branchId: const Value<int>(2),
            businessDate: '2026-12-10',
            openingCashPaise: 0,
            expectedCashPaise: 25000,
            countedCashPaise: 20000,
          ),
        );

    // Active in-transit stock transfer to Branch 2 (3 units of Atta)
    final voucherId = await db.into(db.stockTransferVouchers).insert(
          StockTransferVouchersCompanion.insert(
            voucherNo: 'ST-001',
            sourceBranchId: 1,
            destBranchId: 2,
            dispatchedAt: '2026-12-10T14:00:00',
            updatedAt: '2026-12-10T14:00:00',
          ),
        );
    await db.into(db.stockTransferLines).insert(
          StockTransferLinesCompanion.insert(
            voucherId: voucherId,
            productId: atta.id,
            nameSnapshot: atta.name,
            unitSnapshot: 'piece',
            dispatchedQty: 3,
          ),
        );
  }

  test(
    'ReportsRepository.fetchConsolidatedBranchMetrics enforces cross-branch paise summation and pre-V21 safety',
    () async {
      await seedMultiBranchFixture();

      final todaySummary = await reportsRepo.fetchConsolidatedBranchMetrics(
        MultiBranchReportQuery(
          range: ReportDateRange.forPreset(ReportPreset.today, clock.now()),
        ),
      );
      expect(todaySummary.verifySummationParity(), isTrue);
      expect(todaySummary.totalFinalSalesPaise, 75000);
      expect(todaySummary.totalEstimatedGrossMarginPaise, 15000);
      expect(todaySummary.totalCashVariancePaise, -3000); // +2000 - 5000
      expect(todaySummary.totalLowStockCount, 3); // 1 + 2
      expect(todaySummary.totalInTransitIncomingQty, 3);

      // Verify pre-V21 backward-schema fallback on minimal SQLite tables.
      await db.close();
      final legacyRaw = NativeDatabase.memory();
      final legacyDb = AppDatabase(
        DatabaseConnection(legacyRaw, closeStreamsSynchronously: true),
      );
      await legacyDb.customStatement('DROP TABLE IF EXISTS stock_transfer_lines;');
      await legacyDb.customStatement('DROP TABLE IF EXISTS stock_transfer_vouchers;');
      await legacyDb.customStatement('DROP TABLE IF EXISTS branch_stock_balances;');
      await legacyDb.customStatement('DROP TABLE IF EXISTS branch_node_bindings;');
      await legacyDb.customStatement('DROP TABLE IF EXISTS branches;');
      final legacyRepo = ReportsRepository(db: legacyDb, clock: clock);
      final legacySummary = await legacyRepo.fetchConsolidatedBranchMetrics(
        MultiBranchReportQuery(
          range: ReportDateRange.forPreset(ReportPreset.today, clock.now()),
        ),
      );
      expect(legacySummary.verifySummationParity(), isTrue);
      expect(legacySummary.branches.length, 1);
      expect(legacySummary.branches.first.branchCode, 'MAIN');
      await legacyDb.close();
    },
  );

  testWidgets(
    'Phase 175: MultiBranchDashboardScreen enforces PIN/RBAC, renders side-by-side comparison, filters, and passes touch/layout audits',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await seedMultiBranchFixture();

      String? sharedText;
      final navKey = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            appClockProvider.overrideWithValue(clock),
            shopRepositoryProvider.overrideWithValue(shopRepo),
            pinVerifierProvider.overrideWithValue(
              (String pin) => shopRepo.verifyPin(pin),
            ),
            shopConfiguredProvider.overrideWithValue(true),
            shopProfileProvider.overrideWithValue(
              const AsyncData<ShopProfile?>(null),
            ),
            dashboardSummaryProvider.overrideWithValue(
              const AsyncData<DashboardSummary>(DashboardSummary()),
            ),
            lowStockShareProvider.overrideWithValue((String text) async {
              sharedText = text;
            }),
          ],
          child: BillBenchApp(navigatorKey: navKey),
        ),
      );
      await tester.pumpAndSettle();

      // Open Multi-Branch Dashboard -> PIN gate required
      unawaited(AppRouter.goToMultiBranchDashboard(navKey.currentContext!));
      await tester.pumpAndSettle();
      expect(find.text('Enter Shopkeeper PIN'), findsOneWidget);
      expect(
        find.text('Required to open: Multi-Branch Overview'),
        findsOneWidget,
      );

      for (final d in <String>['1', '2', '3', '4']) {
        await tester.tap(find.byKey(ValueKey<String>('pin_key_$d')));
      }
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey<String>('pin_unlock_btn')));
      await tester.pumpAndSettle();

      // Consolidated Hero & KPIs (Today: ₹750.00 sales, ₹150.00 margin, -₹30.00 variance, 3 low stock)
      expect(find.text('Multi-Branch Overview'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('mb_hero_total_sales')),
        findsOneWidget,
      );
      expect(find.text('₹750.00'), findsWidgets);
      expect(find.text('₹150.00'), findsWidgets);
      expect(find.text('-₹30.00'), findsWidgets);
      expect(find.text('3'), findsWidgets);
      expect(find.text('Side-by-Side Branch Comparison'), findsOneWidget);
      expect(find.text('MAIN'), findsWidgets);
      expect(find.text('NORTH'), findsWidgets);
      expect(find.text('OLD03'), findsNothing);
      expect(tester.takeException(), isNull, reason: 'No exception after initial 360x800 render');

      expectMinimumTouchTargets(tester);

      // Share summary
      await tester.tap(
        find.byKey(const ValueKey<String>('multi_branch_share_btn')),
      );
      await tester.pumpAndSettle();
      expect(sharedText, isNotNull);
      expect(sharedText, contains('Total Sales: ₹750.00'));
      expect(sharedText, contains('NORTH (North Market Outlet)'));

      // Toggle Show Inactive -> includes OLD03 (₹100.00 -> total ₹850.00)
      final inactiveBtn = find.byKey(
        const ValueKey<String>('mb_filter_inactive_btn'),
      );
      await tester.ensureVisible(inactiveBtn);
      await tester.pumpAndSettle();
      await tester.tap(inactiveBtn);
      await tester.pumpAndSettle();
      expect(find.text('₹850.00'), findsWidgets);
      expect(find.text('OLD03'), findsWidgets);

      // Toggle Alerts Only -> hides OLD03 (no variance/low-stock), keeps MAIN & NORTH
      final alertsBtn = find.byKey(
        const ValueKey<String>('mb_filter_alerts_btn'),
      );
      await tester.ensureVisible(alertsBtn);
      await tester.pumpAndSettle();
      await tester.tap(alertsBtn);
      await tester.pumpAndSettle();
      expect(find.text('OLD03'), findsNothing);
      expect(find.text('MAIN'), findsWidgets);
      expect(find.text('NORTH'), findsWidgets);

      // Turn off Alerts Only & Inactive, then switch to 7D -> ₹838.00 (includes yesterday ₹88.00)
      await tester.tap(alertsBtn);
      await tester.pumpAndSettle();
      await tester.tap(inactiveBtn);
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('mb_preset_last7Days')),
      );
      await tester.pumpAndSettle();
      expect(find.text('₹838.00'), findsWidgets);

      // Tap Branch 2 card -> opens detail sheet with in-transit & variance info
      final branch2Card = find.byKey(const ValueKey<String>('mb_branch_card_2'));
      await tester.scrollUntilVisible(
        branch2Card,
        250,
        scrollable: find
            .descendant(
              of: find.byType(ListView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pumpAndSettle();
      await tester.tap(branch2Card);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('mb_branch_detail_sheet')),
        findsOneWidget,
      );
      expect(find.text('NORTH • North Market Outlet'), findsOneWidget);

      // Dismiss sheet and verify tablet viewport (800x1280) renders cleanly
      expect(tester.takeException(), isNull);
      await tester.tap(find.byIcon(Icons.close));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      tester.view.physicalSize = const Size(800, 1280);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Phase 175: RBAC blocks Cashier from opening Multi-Branch Overview',
    (WidgetTester tester) async {
      final navKey = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            appClockProvider.overrideWithValue(clock),
            shopConfiguredProvider.overrideWithValue(true),
            shopProfileProvider.overrideWithValue(
              const AsyncData<ShopProfile?>(null),
            ),
            dashboardSummaryProvider.overrideWithValue(
              const AsyncData<DashboardSummary>(DashboardSummary()),
            ),
            effectiveStaffActorProvider.overrideWithValue(
              const StaffActor(
                id: 5,
                name: 'Raju Cashier',
                role: StaffRole.cashier,
                maxDiscountBps: 500,
                canVoidBill: false,
                canViewKhata: false,
                canViewCost: false,
                canManageStaff: false,
                canEditPrices: false,
              ),
            ),
          ],
          child: BillBenchApp(navigatorKey: navKey),
        ),
      );
      await tester.pumpAndSettle();

      unawaited(AppRouter.goToMultiBranchDashboard(navKey.currentContext!));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('rbac_route_denied_view')),
        findsOneWidget,
      );
    },
  );
}
