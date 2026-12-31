// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/app/theme.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/database/tables/branch_tables.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/data/repositories/stock_transfer_repository.dart';
import 'package:billbench/domain/inventory/stock_transfer_calculator.dart';
import 'package:billbench/features/products/stock_transfer_screen.dart';
import 'package:billbench/l10n/l10n.dart';
import 'package:drift/drift.dart' show DatabaseConnection, Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/touch_target_checker.dart';

void main() {
  late AppDatabase db;
  late FixedClock clock;
  late ProductRepository productRepo;
  late StockTransferRepository transferRepo;

  setUp(() async {
    db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    clock = FixedClock(DateTime.utc(2026, 12, 31, 10, 0));
    productRepo = ProductRepository(db: db, clock: clock);
    transferRepo = StockTransferRepository(db: db, clock: clock);

    // Ensure primary branch row #1 exists and register outlet branch #2.
    await db.select(db.branches).get();
    await db.into(db.branches).insert(
          BranchesCompanion.insert(
            id: const Value<int>(2),
            storeUid: 'main-store',
            branchCode: 'BR02',
            name: 'Station Road Branch',
            role: Value<String>(BranchRole.outlet.dbValue),
            createdAt: clock.nowIsoTimestamp(),
            updatedAt: clock.nowIsoTimestamp(),
          ),
        );
  });

  tearDown(() async {
    await db.close().timeout(const Duration(seconds: 2), onTimeout: () {});
  });

  group('Phase 174 StockTransferCalculator & StockTransferRepository', () {
    test('proves source.qty + in_transit.qty + dest.qty == constant across dispatch, partial receipts, and remaining cancellation', () async {
      final rice = await productRepo.upsertProduct(
        const ProductUpsertInput(
          name: 'Basmati Rice',
          unit: ProductUnit.kg,
          pricePaise: 12000,
          costPaise: 9500,
          stockQty: 100,
        ),
      );
      // Seed Branch 2 starting stock = 25 units -> baseline total across B1+B2 = 125.
      await db.into(db.branchStockBalances).insert(
            BranchStockBalancesCompanion.insert(
              branchId: 2,
              productId: rice.id,
              stockQty: const Value<int>(25),
              updatedAt: clock.nowIsoTimestamp(),
            ),
          );
      const baselineTotal = 125;

      // 1. Dispatch 40 from Branch 1 -> Branch 2
      final dispatched = await transferRepo.dispatchTransfer(
        sourceBranchId: 1,
        destBranchId: 2,
        lines: <StockTransferLineRequest>[
          StockTransferLineRequest(productId: rice.id, qty: 40),
        ],
        note: 'Morning van replenishment',
      );
      expect(dispatched.status, StockTransferStatus.dispatched);
      expect(dispatched.totalInTransitQty, 40);

      final auditAfterDispatch = await transferRepo.auditProductConservation(
        productId: rice.id,
        sourceBranchId: 1,
        destBranchId: 2,
        expectedTotalQty: baselineTotal,
      );
      expect(auditAfterDispatch.sourceQty, 60);
      expect(auditAfterDispatch.inTransitQty, 40);
      expect(auditAfterDispatch.destQty, 25);
      expect(auditAfterDispatch.isConserved, isTrue);

      // 2. Partial receive 15 units at Branch 2
      final partial = await transferRepo.receiveTransferLines(
        voucherId: dispatched.voucher.id,
        receivedQuantitiesByProduct: <int, int>{rice.id: 15},
      );
      expect(partial.status, StockTransferStatus.partiallyReceived);
      expect(partial.totalReceivedQty, 15);
      expect(partial.totalInTransitQty, 25);

      final auditAfterPartial = await transferRepo.auditProductConservation(
        productId: rice.id,
        sourceBranchId: 1,
        destBranchId: 2,
        expectedTotalQty: baselineTotal,
      );
      expect(auditAfterPartial.sourceQty, 60);
      expect(auditAfterPartial.inTransitQty, 25);
      expect(auditAfterPartial.destQty, 40);
      expect(auditAfterPartial.isConserved, isTrue);

      // Guard: cannot receive more than remaining 25 units in transit.
      await expectLater(
        () => transferRepo.receiveTransferLines(
          voucherId: dispatched.voucher.id,
          receivedQuantitiesByProduct: <int, int>{rice.id: 26},
        ),
        throwsA(isA<ValidationFailure>()),
      );

      // 3. Cancel remaining 25 in-transit units (returned back to Branch 1)
      final cancelled = await transferRepo.cancelRemainingTransfer(
        voucherId: dispatched.voucher.id,
        reason: 'Remaining bags recalled',
      );
      expect(cancelled.status, StockTransferStatus.cancelled);
      expect(cancelled.totalReceivedQty, 15);
      expect(cancelled.totalReturnedQty, 25);
      expect(cancelled.totalInTransitQty, 0);

      final auditAfterCancel = await transferRepo.auditProductConservation(
        productId: rice.id,
        sourceBranchId: 1,
        destBranchId: 2,
        expectedTotalQty: baselineTotal,
      );
      expect(auditAfterCancel.sourceQty, 85);
      expect(auditAfterCancel.inTransitQty, 0);
      expect(auditAfterCancel.destQty, 40);
      expect(auditAfterCancel.isConserved, isTrue);

      // Guard: closed cancelled voucher cannot be received or cancelled again.
      await expectLater(
        () => transferRepo.receiveTransferLines(
          voucherId: dispatched.voucher.id,
          receivedQuantitiesByProduct: <int, int>{rice.id: 1},
        ),
        throwsA(isA<ValidationFailure>()),
      );
      await expectLater(
        () => transferRepo.cancelRemainingTransfer(
          voucherId: dispatched.voucher.id,
        ),
        throwsA(isA<ValidationFailure>()),
      );
    });

    test('supports full multi-SKU receipt and rejects same-branch or insufficient stock transfers', () async {
      final soap = await productRepo.upsertProduct(
        const ProductUpsertInput(
          name: 'Bath Soap',
          unit: ProductUnit.piece,
          pricePaise: 3500,
          stockQty: 50,
        ),
      );
      final sugar = await productRepo.upsertProduct(
        const ProductUpsertInput(
          name: 'Sugar Pack',
          unit: ProductUnit.piece,
          pricePaise: 4600,
          stockQty: 30,
        ),
      );

      await expectLater(
        () => transferRepo.dispatchTransfer(
          sourceBranchId: 1,
          destBranchId: 1,
          lines: <StockTransferLineRequest>[
            StockTransferLineRequest(productId: soap.id, qty: 5),
          ],
        ),
        throwsA(isA<ValidationFailure>()),
      );

      await expectLater(
        () => transferRepo.dispatchTransfer(
          sourceBranchId: 1,
          destBranchId: 2,
          lines: <StockTransferLineRequest>[
            StockTransferLineRequest(productId: sugar.id, qty: 35),
          ],
        ),
        throwsA(isA<ValidationFailure>()),
      );

      final voucher = await transferRepo.dispatchTransfer(
        sourceBranchId: 1,
        destBranchId: 2,
        lines: <StockTransferLineRequest>[
          StockTransferLineRequest(productId: soap.id, qty: 12),
          StockTransferLineRequest(productId: sugar.id, qty: 10),
        ],
      );

      final received = await transferRepo.receiveTransferLines(
        voucherId: voucher.voucher.id,
        receivedQuantitiesByProduct: <int, int>{
          soap.id: 12,
          sugar.id: 10,
        },
      );
      expect(received.status, StockTransferStatus.received);
      expect(received.totalInTransitQty, 0);
      expect(received.voucher.closedAt, isNotNull);

      final soapAudit = await transferRepo.auditProductConservation(
        productId: soap.id,
        sourceBranchId: 1,
        destBranchId: 2,
        expectedTotalQty: 50,
      );
      final sugarAudit = await transferRepo.auditProductConservation(
        productId: sugar.id,
        sourceBranchId: 1,
        destBranchId: 2,
        expectedTotalQty: 30,
      );
      expect(soapAudit.isConserved, isTrue);
      expect(soapAudit.destQty, 12);
      expect(sugarAudit.isConserved, isTrue);
      expect(sugarAudit.destQty, 10);
    });
  });

  group('StockTransferScreen widget flow', () {
    testWidgets('dispatches, partially receives, and cancels remaining stock via UI within 360x800 & 48dp targets', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final item = await productRepo.upsertProduct(
        const ProductUpsertInput(
          name: 'Sunflower Oil',
          unit: ProductUnit.piece,
          pricePaise: 14500,
          costPaise: 12000,
          stockQty: 20,
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            appClockProvider.overrideWithValue(clock),
            stockTransferRepositoryProvider.overrideWithValue(transferRepo),
            productRepositoryProvider.overrideWithValue(productRepo),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const StockTransferScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expectMinimumTouchTargets(tester);

      // Switch to Dispatch tab and create a 10-unit transfer.
      await tester.tap(
        find.byKey(const ValueKey<String>('stock_transfer_tab_dispatch')),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const ValueKey<String>('transfer_qty_input')),
        '10',
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('transfer_add_line_btn')),
      );
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const ValueKey<String>('transfer_dispatch_btn')),
      );
      await tester.pumpAndSettle();

      // Switch back to Vouchers tab, receive 4 units partially, then cancel remaining 6.
      await tester.tap(
        find.byKey(const ValueKey<String>('stock_transfer_tab_vouchers')),
      );
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const ValueKey<String>('receive_voucher_1_btn')),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(ValueKey<String>('receive_qty_${item.id}_input')),
        '4',
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('confirm_receive_transfer_btn')),
      );
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const ValueKey<String>('cancel_voucher_1_btn')),
      );
      await tester.pumpAndSettle();

      final finalAudit = await transferRepo.auditProductConservation(
        productId: item.id,
        sourceBranchId: 1,
        destBranchId: 2,
        expectedTotalQty: 20,
      );
      expect(finalAudit.sourceQty, 16);
      expect(finalAudit.destQty, 4);
      expect(finalAudit.inTransitQty, 0);
      expect(finalAudit.isConserved, isTrue);

      await tester.pumpWidget(const SizedBox.shrink());
    });
  });
}
