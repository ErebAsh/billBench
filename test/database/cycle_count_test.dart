// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/app/router.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/database/tables/purchase_tables.dart';
import 'package:billbench/data/database/tables/stock_audit_tables.dart';
import 'package:billbench/data/repositories/bill_repository.dart';
import 'package:billbench/data/repositories/dashboard_repository.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/data/repositories/purchase_repository.dart';
import 'package:billbench/data/repositories/reports_repository.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/data/repositories/stock_audit_repository.dart';
import 'package:billbench/data/repositories/stock_repository.dart';
import 'package:billbench/data/repositories/writeoff_repository.dart';
import 'package:billbench/domain/pricing/bill_calculator.dart';
import 'package:billbench/domain/reports/pnl_calculator.dart';
import 'package:billbench/main.dart';
import 'package:billbench/services/hardware/scale_config_store.dart';
import 'package:billbench/services/hardware/scale_manager.dart';
import 'package:billbench/services/hardware/scale_protocol.dart';
import 'package:billbench/services/security/pin_hasher.dart';
import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _StubScaleNotifier extends ScaleNotifier {
  _StubScaleNotifier(this._fixedState);

  final ScaleState _fixedState;

  @override
  ScaleState build() => _fixedState;
}

void main() {
  late AppDatabase db;
  late FixedClock clock;
  late ShopRepository shopRepo;
  late ProductRepository productRepo;
  late PurchaseRepository purchaseRepo;
  late StockRepository stockRepo;
  late StockAuditRepository auditRepo;
  late WriteoffRepository writeoffRepo;
  late ReportsRepository reportsRepo;
  late BillRepository billRepo;

  Future<int> batchRemainingSum(int productId) async {
    final row = await db
        .customSelect(
          'SELECT COALESCE(SUM(qty_remaining), 0) AS qty_sum '
          'FROM product_batches WHERE product_id = ?;',
          variables: <Variable<Object>>[Variable.withInt(productId)],
        )
        .getSingle();
    return row.read<int>('qty_sum');
  }

  setUp(() async {
    db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    clock = FixedClock(DateTime(2026, 12, 28, 11, 30));
    shopRepo = ShopRepository(
      db: db,
      pinHasher: PinHasher(iterations: 1000),
    );
    await shopRepo.saveInitialSetup(
      name: 'Patel Kirana & General',
      language: 'en',
      pin: '1234',
    );
    productRepo = ProductRepository(db: db, clock: clock);
    purchaseRepo = PurchaseRepository(db: db, clock: clock);
    stockRepo = StockRepository(db: db, clock: clock);
    auditRepo = StockAuditRepository(db: db, clock: clock);
    writeoffRepo = WriteoffRepository(db: db, clock: clock);
    reportsRepo = ReportsRepository(db: db, clock: clock);
    billRepo = BillRepository(db: db, clock: clock, shopRepository: shopRepo);
  });

  tearDown(() async {
    await db.close();
  });

  group('Phase 162 CycleCount Repository & Accounting Conservation', () {
    test(
      'reconciles shrinkage & surplus atomically with balanced stock_movements, batches, and P&L loss entries',
      () async {
        // Seed Tea Pack (piece, cost ₹90.00 = 9000p, barcode '8901010101010', qty 10 via purchase).
        final tea = await productRepo.upsertProduct(
          const ProductUpsertInput(
            name: 'Assam Tea 250g',
            unit: ProductUnit.piece,
            pricePaise: 11000,
            costPaise: 9000,
            barcode: '8901010101010',
            stockQty: 0,
            lowStockQty: 3,
          ),
        );
        await purchaseRepo.recordPurchase(
          PurchaseInput(
            productId: tea.id,
            qty: 10,
            costPaise: 9000,
            batchNo: 'TEA-L1',
          ),
        );

        // Seed Toor Dal (kg, cost ₹120.00/kg = 12000p, qty 5000g via opening adjustment).
        final dal = await productRepo.upsertProduct(
          const ProductUpsertInput(
            name: 'Toor Dal Loose',
            unit: ProductUnit.kg,
            pricePaise: 14500,
            costPaise: 12000,
            stockQty: 0,
            lowStockQty: 2000,
          ),
        );
        await stockRepo.adjustStock(
          productId: dal.id,
          qtyDelta: 5000,
          reason: StockAdjustmentReason.opening,
        );

        // Create blind aisle session.
        final session = await auditRepo.createSession(
          const CreateCycleCountInput(
            scope: StockAuditScope.allActive,
            aisleLabel: 'Aisle 2 — Dry Goods',
            blindMode: true,
            createdByStaffId: 1,
            createdByName: 'Cashier',
          ),
        );
        expect(session.session.blindMode, isTrue);
        expect(session.lines, hasLength(2));

        // Barcode scan increments Tea twice -> counted = 2 (shrinkage -8 pc -> loss ₹720.00).
        await auditRepo.incrementByBarcode(
          sessionId: session.session.id,
          rawBarcode: '8901010101010',
        );
        await auditRepo.incrementByBarcode(
          sessionId: session.session.id,
          rawBarcode: 'SP${tea.id}',
        );

        // Weighing scale sets Dal physical weight to 6500g (surplus +1500g -> +₹180.00 gain).
        await auditRepo.setLineCount(
          sessionId: session.session.id,
          productId: dal.id,
          countedQty: 6500,
        );

        final preReconcile = await auditRepo.getSessionDetail(session.session.id);
        expect(preReconcile!.summary.countedLines, 2);
        expect(preReconcile.summary.shrinkageCount, 1);
        expect(preReconcile.summary.surplusCount, 1);
        expect(preReconcile.summary.totalShrinkageLossPaise, 72000);
        expect(preReconcile.summary.totalSurplusPaise, 18000);

        // Before PIN approval, product stock remains unchanged.
        expect((await productRepo.getById(tea.id))!.stockQty, 10);
        expect((await productRepo.getById(dal.id))!.stockQty, 5000);

        // Approve & post reconciliation.
        final result = await auditRepo.reconcileSession(
          sessionId: session.session.id,
          approvedByStaffId: 1,
          approvedByName: 'Owner',
        );

        expect(result.adjustedLineCount, 2);
        expect(result.writeoffCount, 1);
        expect(result.totalShrinkageLossPaise, 72000);
        expect(result.totalSurplusValuePaise, 18000);
        expect(result.netVariancePaise, -54000);
        expect(result.session.status, StockAuditStatus.reconciled.dbValue);
        expect(result.session.blindMode, isFalse);

        // Assert exact conservation: products.stock_qty == SUM(stock_movements) == SUM(product_batches.qty_remaining).
        final finalTea = (await productRepo.getById(tea.id))!;
        final finalDal = (await productRepo.getById(dal.id))!;
        expect(finalTea.stockQty, 2);
        expect(finalDal.stockQty, 6500);
        expect(await stockRepo.getStockLedgerSum(tea.id), 2);
        expect(await stockRepo.getStockLedgerSum(dal.id), 6500);
        expect(await batchRemainingSum(tea.id), 2);
        expect(await batchRemainingSum(dal.id), 6500);

        // Assert balanced shrinkage P&L entry in both WriteoffRepository & ReportsRepository P&L.
        final woSummary = await writeoffRepo.watchPnlSummary().first;
        expect(woSummary.totalCount, 1);
        expect(woSummary.totalNetLossPaise, 72000);
        expect(woSummary.netLossByReason[WriteoffReasonCode.shrinkage], 72000);

        final pnl = await reportsRepo
            .watchPnlSummary(
              PnlReportQuery(
                range: PnlDateRange(
                  startDate: DateTime(2026, 12, 28),
                  endDateInclusive: DateTime(2026, 12, 28),
                ),
              ),
            )
            .first;
        expect(pnl.statement.writeoffLossPaise, 72000);
        expect(pnl.statement.netProfitPaise, -72000);

        // Reconciling a completed audit again is blocked.
        await expectLater(
          () => auditRepo.reconcileSession(sessionId: session.session.id),
          throwsA(isA<ValidationFailure>()),
        );
      },
    );

    test(
      'adjusts relative to live stock when a sale happens during an open blind count',
      () async {
        final biscuit = await productRepo.upsertProduct(
          const ProductUpsertInput(
            name: 'Marie Gold',
            unit: ProductUnit.piece,
            pricePaise: 2500,
            costPaise: 2000,
            stockQty: 0,
            lowStockQty: 2,
          ),
        );
        await purchaseRepo.recordPurchase(
          PurchaseInput(productId: biscuit.id, qty: 12, costPaise: 2000),
        );

        final session = await auditRepo.createSession(
          const CreateCycleCountInput(scope: StockAuditScope.allActive),
        );

        // Concurrent sale removes 3 units while audit is open (live stock: 12 -> 9).
        await billRepo.saveBill(
          CheckoutDraft(
            lines: <CartLine>[
              CartLine(
                productId: biscuit.id,
                nameSnapshot: biscuit.name,
                unit: ProductUnit.piece,
                unitPricePaise: 2500,
                qty: 3,
              ),
            ],
            discountPaise: 0,
            cashPaise: 7500,
            upiPaise: 0,
            khataPaise: 0,
          ),
        );

        // Physical shelf count finds 7 remaining pieces (actual shrinkage = 7 - 9 = -2, not -5!).
        await auditRepo.setLineCount(
          sessionId: session.session.id,
          productId: biscuit.id,
          countedQty: 7,
        );

        final res = await auditRepo.reconcileSession(sessionId: session.session.id);
        expect(res.totalShrinkageLossPaise, 4000); // 2 * ₹20.00 = ₹40.00
        expect((await productRepo.getById(biscuit.id))!.stockQty, 7);
        expect(await stockRepo.getStockLedgerSum(biscuit.id), 7);
        expect(await batchRemainingSum(biscuit.id), 7);
      },
    );
  });

  group('Phase 162 CycleCountScreen UI, Blind Mode, Scale Capture & PIN Approval', () {
    testWidgets(
      'supports blind count, barcode increment, scale capture, and PIN-approved reconciliation',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final soap = await productRepo.upsertProduct(
          const ProductUpsertInput(
            name: 'Neem Soap',
            unit: ProductUnit.piece,
            pricePaise: 4000,
            costPaise: 3000,
            barcode: '8909990001112',
            stockQty: 0,
            lowStockQty: 2,
          ),
        );
        await purchaseRepo.recordPurchase(
          PurchaseInput(productId: soap.id, qty: 5, costPaise: 3000),
        );

        final sugar = await productRepo.upsertProduct(
          const ProductUpsertInput(
            name: 'White Sugar',
            unit: ProductUnit.kg,
            pricePaise: 4600,
            costPaise: 4000,
            stockQty: 0,
            lowStockQty: 1000,
          ),
        );
        await purchaseRepo.recordPurchase(
          PurchaseInput(productId: sugar.id, qty: 4000, costPaise: 4000),
        );

        final stableScaleState = ScaleState(
          config: ScaleConfig.unconfigured().copyWith(
            transportType: ScaleTransportType.virtualSimulator,
            deviceId: 'sim-1',
            deviceName: 'Test Table Scale',
          ),
          connectionState: ScaleConnectionState.connected,
          latestReading: ScaleReading(
            grams: 3500,
            sourceUnit: ScaleUnit.kilogram,
            stability: ScaleStability.stable,
            isNetWeight: true,
            format: ScaleFrameFormat.genericAscii,
            timestamp: clock.now(),
            isLockedStable: true,
          ),
        );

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
              dashboardSummaryProvider.overrideWithValue(
                const AsyncData<DashboardSummary>(DashboardSummary()),
              ),
              scaleManagerProvider.overrideWith(
                () => _StubScaleNotifier(stableScaleState),
              ),
            ],
            child: BillBenchApp(navigatorKey: navKey),
          ),
        );
        await tester.pumpAndSettle();

        unawaited(AppRouter.goToCycleCount(navKey.currentContext!));
        await tester.pumpAndSettle();

        // Start a blind cycle-count audit from empty state.
        await tester.tap(
          find.byKey(const ValueKey<String>('cycle_count_empty_start_btn')),
        );
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const ValueKey<String>('cycle_start_aisle_field')),
          'Aisle 1',
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('cycle_start_confirm_btn')),
        );
        await tester.pumpAndSettle();

        // Blind mode hides expected System qty initially.
        expect(find.text('Blind Count'), findsOneWidget);
        expect(find.textContaining('System:'), findsNothing);

        // Scan Neem Soap barcode twice -> Counted: 2 pc.
        await tester.enterText(
          find.byKey(const ValueKey<String>('cycle_count_barcode_field')),
          '8909990001112',
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('cycle_count_scan_add_btn')),
        );
        await tester.pumpAndSettle();

        expect(find.text('Counted: 1 pc'), findsOneWidget);

        // Tap White Sugar line -> capture stabilized 3.5 kg scale weight.
        await tester.tap(
          find.byKey(ValueKey<String>('cycle_count_line_${sugar.id}')),
        );
        await tester.pumpAndSettle();

        expect(find.textContaining('Stable Scale: 3.5 kg'), findsOneWidget);
        await tester.tap(
          find.byKey(const ValueKey<String>('cycle_count_capture_scale_btn')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey<String>('cycle_count_save_line_btn')),
        );
        await tester.pumpAndSettle();

        expect(find.text('Counted: 3.5 kg'), findsOneWidget);

        // Attempt reconciliation with PIN gate: reject wrong PIN first, then accept '1234'.
        await tester.tap(
          find.byKey(const ValueKey<String>('cycle_count_reconcile_btn')),
        );
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const ValueKey<String>('cycle_count_pin_input')),
          '9999',
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('cycle_count_pin_confirm_btn')),
        );
        await tester.pumpAndSettle();
        expect(find.text('Incorrect PIN.'), findsOneWidget);

        await tester.enterText(
          find.byKey(const ValueKey<String>('cycle_count_pin_input')),
          '1234',
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('cycle_count_pin_confirm_btn')),
        );
        await tester.pumpAndSettle();

        // Variances revealed & posted: Soap (-4 pc = ₹120), Sugar (-500g = ₹20) -> ₹140 total loss.
        expect(
          find.byKey(const ValueKey<String>('cycle_count_variance_totals')),
          findsOneWidget,
        );
        expect(find.textContaining('Shrinkage: ₹140.00 (2)'), findsOneWidget);
        expect((await productRepo.getById(soap.id))!.stockQty, 1);
        expect((await productRepo.getById(sugar.id))!.stockQty, 3500);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
