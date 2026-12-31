// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:io';

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/database/migrations.dart';
import 'package:billbench/data/database/tables/batch_tables.dart';
import 'package:billbench/data/repositories/batch_repository.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/data/repositories/purchase_repository.dart';
import 'package:billbench/data/repositories/stock_repository.dart';
import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

/// Authentic V18 database that omits V19 tables (`product_batches`, `batch_allocations`)
/// during `onCreate`, ensuring `v18 -> v19` tests exercise genuine table creation & backfill.
class _AuthenticV18Db extends AppDatabase {
  _AuthenticV18Db(super.executor);

  @override
  int get schemaVersion => 18;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (Migrator m) async {
          for (final table in allTables) {
            if (table.actualTableName == 'product_batches' ||
                table.actualTableName == 'batch_allocations' ||
                table.actualTableName == 'loyalty_configs' ||
                table.actualTableName == 'loyalty_entries' ||
                table.actualTableName == 'store_credit_entries' ||
                table.actualTableName == 'preorders' ||
                table.actualTableName == 'preorder_lines' ||
                table.actualTableName == 'upi_bank_settlements' ||
                table.actualTableName == 'upi_payment_references' ||
                table.actualTableName == 'container_deposit_entries' ||
                table.actualTableName == 'branches' ||
                table.actualTableName == 'branch_node_bindings' ||
                table.actualTableName == 'branch_stock_balances') {
              continue;
            }
            await m.createTable(table);
          }
        },
        beforeOpen: (_) async {
          await customStatement('PRAGMA foreign_keys = ON;');
        },
      );
}

/// Test wrapper opening SQLite at an arbitrary target schema version (`<= 19`).
class _VersionedDb extends AppDatabase {
  _VersionedDb(
    super.executor, {
    required this.targetVersion,
    this.stepsOverride = AppDatabaseMigrations.steps,
  });

  final int targetVersion;
  final Map<int, MigrationStep> stepsOverride;

  @override
  int get schemaVersion => targetVersion;

  @override
  MigrationStrategy get migration => AppDatabaseMigrations.buildMigrationStrategy(
        this,
        stepsOverride: stepsOverride,
      );
}

void main() {
  late Directory tempDir;
  late FixedClock clock;

  setUp(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    tempDir = await Directory.systemTemp.createTemp('billbench_p158_');
    clock = FixedClock(DateTime.utc(2026, 12, 15, 10, 0));
  });

  tearDown(() async {
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('Phase 158: Schema v19 Constraints & Forward v18 -> v19 Backfill', () {
    test(
      'creates product_batches & batch_allocations with indexes, CHECK constraints, and 100% stock conservation across purchase-backed, unbatched, zero, and negative-stock SKUs',
      () async {
        final dbFile = File(p.join(tempDir.path, 'v18_to_v19.sqlite'));

        // Seed authentic v18 database before upgrading to v19.
        final v18 = _AuthenticV18Db(NativeDatabase(dbFile));
        try {
          await v18.customInsert(
            "INSERT INTO shop (id, name, language) VALUES (1, 'Gupta Kirana', 'hi');",
          );
          await v18.customInsert(
            "INSERT INTO suppliers (id, name, phone) VALUES (1, 'Metro Traders', '9876543210');",
          );

          // Product 1: 15,000g remaining from two 10,000g purchases (5,000g sold pre-v19).
          await v18.customInsert(
            'INSERT INTO products (id, name, unit, price_paise, cost_paise, stock_qty, active) '
            "VALUES (1, 'Loose Sugar', 'kg', 4800, 4200, 15000, 1);",
          );
          await v18.customInsert(
            'INSERT INTO purchase_entries (id, supplier_id, product_id, qty, cost_paise, expiry_date, created_at) '
            "VALUES (1, 1, 1, 10000, 4000, '2027-03-01', '2026-10-01T10:00:00Z');",
          );
          await v18.customInsert(
            'INSERT INTO purchase_entries (id, supplier_id, product_id, qty, cost_paise, expiry_date, created_at) '
            "VALUES (2, 1, 1, 10000, 4200, '2027-06-01', '2026-11-15T10:00:00Z');",
          );

          // Product 2: 12,000g total -> 4,000g from purchase #3 + 8,000g unbatched opening stock.
          await v18.customInsert(
            'INSERT INTO products (id, name, unit, price_paise, cost_paise, stock_qty, active) '
            "VALUES (2, 'Toor Dal', 'kg', 14500, 12800, 12000, 1);",
          );
          await v18.customInsert(
            'INSERT INTO purchase_entries (id, supplier_id, product_id, qty, cost_paise, expiry_date, created_at) '
            "VALUES (3, 1, 2, 4000, 12500, '2027-04-15', '2026-11-20T10:00:00Z');",
          );

          // Product 3: unbatched opening stock only (no purchase entries).
          await v18.customInsert(
            'INSERT INTO products (id, name, unit, price_paise, cost_paise, stock_qty, active) '
            "VALUES (3, 'Dettol Soap', 'piece', 3800, 3100, 25, 1);",
          );

          // Product 4: zero stock -> zero batches needed.
          await v18.customInsert(
            'INSERT INTO products (id, name, unit, price_paise, cost_paise, stock_qty, active) '
            "VALUES (4, 'Empty SKU', 'piece', 2000, 1500, 0, 1);",
          );

          // Product 5: legacy oversold negative stock (-3).
          await v18.customInsert(
            'INSERT INTO products (id, name, unit, price_paise, cost_paise, stock_qty, active) '
            "VALUES (5, 'Oversold Oil', 'litre', 17500, 15000, -3, 1);",
          );
        } finally {
          await v18.close();
        }

        // Open production AppDatabase -> triggers v18 -> v19 upgrade + backfill.
        final v19 = AppDatabase(NativeDatabase(dbFile));
        try {
          final versionRow =
              await v19.customSelect('PRAGMA user_version;').getSingle();
          expect(versionRow.read<int>('user_version'), 21);
          expect(AppDatabaseMigrations.currentSchemaVersion, 21);

          final fkViolations =
              await v19.customSelect('PRAGMA foreign_key_check;').get();
          expect(fkViolations, isEmpty);

          final batchRepo = BatchRepository(db: v19, clock: clock);

          // Whole-catalog conservation invariant must pass with 0 variance.
          final conservation = await batchRepo.verifyAllInventoryConservation();
          expect(conservation.checkedProducts, 5);
          expect(conservation.isConserved, isTrue);
          expect(conservation.mismatches, isEmpty);

          // Product 1: LIFO purchase backfill -> 10,000 from PE#2, 5,000 from PE#1.
          // FEFO query returns PE#1 (2027-03-01) before PE#2 (2027-06-01).
          final p1Batches = await batchRepo.listBatchesForProduct(1);
          expect(p1Batches, hasLength(2));
          expect(p1Batches[0].batchNo, 'LOT-PE-1');
          expect(p1Batches[0].qtyInitial, 10000);
          expect(p1Batches[0].qtyRemaining, 5000);
          expect(p1Batches[0].costPaise, 4000);
          expect(p1Batches[0].mrpPaise, 4800);
          expect(p1Batches[0].expiryDate, '2027-03-01');
          expect(p1Batches[0].purchaseEntryId, 1);
          expect(p1Batches[0].isOpeningBackfill, isTrue);

          expect(p1Batches[1].batchNo, 'LOT-PE-2');
          expect(p1Batches[1].qtyInitial, 10000);
          expect(p1Batches[1].qtyRemaining, 10000);
          expect(p1Batches[1].costPaise, 4200);
          expect(p1Batches[1].expiryDate, '2027-06-01');
          expect(p1Batches[1].purchaseEntryId, 2);

          // Product 2: 4,000 from PE#3 + 8,000 OPENING-UNBATCHED (null expiry last in FEFO).
          final p2Batches = await batchRepo.listBatchesForProduct(2);
          expect(p2Batches, hasLength(2));
          expect(p2Batches[0].batchNo, 'LOT-PE-3');
          expect(p2Batches[0].qtyRemaining, 4000);
          expect(p2Batches[0].expiryDate, '2027-04-15');
          expect(p2Batches[1].batchNo, ProductBatches.openingUnbatchedBatchNo);
          expect(p2Batches[1].qtyRemaining, 8000);
          expect(p2Batches[1].expiryDate, isNull);

          // Product 3: 25 OPENING-UNBATCHED.
          final p3Batches = await batchRepo.listBatchesForProduct(3);
          expect(p3Batches, hasLength(1));
          expect(p3Batches.single.batchNo, ProductBatches.openingUnbatchedBatchNo);
          expect(p3Batches.single.qtyRemaining, 25);

          // Product 4: 0 stock -> 0 batch rows.
          final p4Batches = await batchRepo.listBatchesForProduct(4);
          expect(p4Batches, isEmpty);

          // Product 5: -3 legacy deficit -> OPENING-DEFICIT.
          final p5Batches = await batchRepo.listBatchesForProduct(5);
          expect(p5Batches, hasLength(1));
          expect(p5Batches.single.batchNo, ProductBatches.openingDeficitBatchNo);
          expect(p5Batches.single.qtyRemaining, -3);

          // Verify opening batch_allocations audit rows were recorded for every backfilled batch.
          final p1Allocs = await batchRepo.listAllocationsForProduct(1);
          expect(p1Allocs, hasLength(2));
          expect(
            p1Allocs.fold<int>(0, (int sum, BatchAllocationRow a) => sum + a.qtyDelta),
            15000,
          );

          // Re-running step 19 must be strictly idempotent (zero duplicate batches).
          await AppDatabaseMigrations.steps[19]!(v19.createMigrator(), v19);
          expect((await batchRepo.verifyAllInventoryConservation()).isConserved, isTrue);
          expect(await batchRepo.listBatchesForProduct(1), hasLength(2));
          expect(await batchRepo.listBatchesForProduct(3), hasLength(1));

          // Verify SQLite CHECK constraints reject invalid MRP, zero qty_delta, and negative normal qty.
          await expectLater(
            v19.customInsert(
              'INSERT INTO product_batches '
              '(product_id, batch_no, mrp_paise, cost_paise, qty_initial, qty_remaining, created_at) '
              "VALUES (1, 'BAD-MRP', -1, 100, 10, 10, '2026-12-15T10:00:00Z');",
            ),
            throwsA(anything),
          );
          await expectLater(
            v19.customInsert(
              'INSERT INTO product_batches '
              '(product_id, batch_no, mrp_paise, cost_paise, qty_initial, qty_remaining, created_at) '
              "VALUES (1, 'BAD-QTY', 100, 100, 10, -5, '2026-12-15T10:00:00Z');",
            ),
            throwsA(anything),
          );
          await expectLater(
            v19.customInsert(
              'INSERT INTO batch_allocations '
              '(batch_id, product_id, allocation_type, qty_delta, unit_cost_paise_snapshot, mrp_paise_snapshot, created_at) '
              "VALUES (${p1Batches.first.id}, 1, 'sale', 0, 100, 100, '2026-12-15T10:00:00Z');",
            ),
            throwsA(anything),
          );
        } finally {
          await v19.close();
        }
      },
    );

    test(
      'rolls back v18 -> v19 cleanly on mid-migration failure and succeeds on retry',
      () async {
        final dbFile = File(p.join(tempDir.path, 'v19_rollback.sqlite'));
        final v18 = _AuthenticV18Db(NativeDatabase(dbFile));
        try {
          await v18.customInsert(
            "INSERT INTO shop (id, name, language) VALUES (1, 'Crash Test Store', 'en');",
          );
          await v18.customInsert(
            'INSERT INTO products (id, name, unit, price_paise, cost_paise, stock_qty, active) '
            "VALUES (1, 'Basmati Rice', 'kg', 11000, 9200, 5000, 1);",
          );
        } finally {
          await v18.close();
        }

        final failingSteps = Map<int, MigrationStep>.of(
          AppDatabaseMigrations.steps,
        );
        failingSteps[19] = (Migrator m, GeneratedDatabase db) async {
          await AppDatabaseMigrations.steps[19]!(m, db);
          throw const StorageFailure('Simulated power loss after v19 backfill');
        };

        final failedDb = _VersionedDb(
          NativeDatabase(dbFile),
          targetVersion: 19,
          stepsOverride: failingSteps,
        );
        try {
          await expectLater(
            failedDb.select(failedDb.shops).get(),
            throwsA(isA<StorageFailure>()),
          );
        } finally {
          await failedDb.close();
        }

        // Verify schema remains at v18 with zero leftover v19 tables.
        final inspectV18 = _VersionedDb(NativeDatabase(dbFile), targetVersion: 18);
        try {
          final ver =
              await inspectV18.customSelect('PRAGMA user_version;').getSingle();
          expect(ver.read<int>('user_version'), 18);
          final tables = await inspectV18
              .customSelect(
                "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'product_batches';",
              )
              .get();
          expect(tables, isEmpty);
        } finally {
          await inspectV18.close();
        }

        // Retry with genuine production AppDatabase -> upgrades cleanly and conserves 5000g.
        final recovered = AppDatabase(NativeDatabase(dbFile));
        try {
          final batchRepo = BatchRepository(db: recovered, clock: clock);
          final report = await batchRepo.verifyAllInventoryConservation();
          expect(report.isConserved, isTrue);
          final batches = await batchRepo.listBatchesForProduct(1);
          expect(batches, hasLength(1));
          expect(batches.single.qtyRemaining, 5000);
        } finally {
          await recovered.close();
        }
      },
    );
  });

  group('Phase 158: BatchRepository, FEFO Ordering & Stock-In Lockstep', () {
    late AppDatabase db;
    late BatchRepository batchRepo;
    late ProductRepository productRepo;
    late PurchaseRepository purchaseRepo;
    late StockRepository stockRepo;

    setUp(() {
      db = AppDatabase(
        DatabaseConnection(
          NativeDatabase.memory(),
          closeStreamsSynchronously: true,
        ),
      );
      batchRepo = BatchRepository(db: db, clock: clock);
      productRepo = ProductRepository(db: db, clock: clock);
      purchaseRepo = PurchaseRepository(db: db, clock: clock);
      stockRepo = StockRepository(db: db, clock: clock);
    });

    tearDown(() async {
      await db.close();
    });

    test(
      'maintains SUM(batch.qty_remaining) == product.stock_qty across ProductRepository, PurchaseRepository, StockRepository, and BatchRepository transactions',
      () async {
        // 1. Create product with initial opening stock (2,000 g).
        final sugar = await productRepo.upsertProduct(
          const ProductUpsertInput(
            name: 'Sugar',
            unit: ProductUnit.kg,
            pricePaise: 4600,
            costPaise: 4000,
            stockQty: 2000,
          ),
        );
        expect(
          (await batchRepo.verifyProductConservation(sugar.id)).isConserved,
          isTrue,
        );

        // 2. Record two wholesale purchases with custom batch numbers, MRPs, and expiries.
        final supplier = await purchaseRepo.upsertSupplier(
          const SupplierUpsertInput(name: 'Shree Wholesale'),
        );
        await purchaseRepo.recordPurchase(
          PurchaseInput(
            productId: sugar.id,
            supplierId: supplier.id,
            qty: 5000,
            costPaise: 4100,
            mrpPaise: 5000,
            batchNo: 'SUG-APR-27',
            expiryDate: '2027-04-01',
          ),
        );
        clock.current = clock.current.add(const Duration(minutes: 5));
        await purchaseRepo.recordPurchase(
          PurchaseInput(
            productId: sugar.id,
            supplierId: supplier.id,
            qty: 3000,
            costPaise: 4200,
            mrpPaise: 5200,
            batchNo: 'SUG-JAN-27',
            expiryDate: '2027-01-05',
          ),
        );

        // Total stock = 2000 + 5000 + 3000 = 10000; FEFO order: JAN-27, APR-27, OPENING-UNBATCHED.
        final fefoLots = await batchRepo.listBatchesForProduct(sugar.id);
        expect(fefoLots.map((b) => b.batchNo).toList(), <String>[
          'SUG-JAN-27',
          'SUG-APR-27',
          ProductBatches.openingUnbatchedBatchNo,
        ]);
        expect(fefoLots[0].mrpPaise, 5200);
        expect(fefoLots[1].mrpPaise, 5000);
        expect(
          (await batchRepo.verifyProductConservation(sugar.id)).productStockQty,
          10000,
        );
        expect(
          (await batchRepo.verifyProductConservation(sugar.id)).isConserved,
          isTrue,
        );

        // 3. Expiring batches query within 30 days from 2026-12-15 catches SUG-JAN-27 (21 days).
        final expiring30 = await batchRepo.listExpiringBatches(
          asOfDate: '2026-12-15',
          withinDays: 30,
        );
        expect(expiring30, hasLength(1));
        expect(expiring30.single.batch.batchNo, 'SUG-JAN-27');
        expect(expiring30.single.daysRemaining, 21);

        // 4. Positive & negative StockRepository adjustments conserve batch sums via FEFO deduction.
        await stockRepo.adjustStock(
          productId: sugar.id,
          qtyDelta: -3500, // consumes all 3,000 of SUG-JAN-27 + 500 of SUG-APR-27
          reason: StockAdjustmentReason.adjustment,
        );

        final afterDeduct = await batchRepo.listBatchesForProduct(sugar.id);
        expect(afterDeduct[0].qtyRemaining, 0); // SUG-JAN-27 depleted
        expect(afterDeduct[1].qtyRemaining, 4500); // SUG-APR-27 partially used
        expect(afterDeduct[2].qtyRemaining, 2000); // OPENING-UNBATCHED intact

        final activeOnly = await batchRepo.listBatchesForProduct(
          sugar.id,
          onlyActive: true,
        );
        expect(activeOnly, hasLength(2));

        // 5. Direct BatchRepository allocation & createBatch keep stock_qty in lockstep.
        await batchRepo.recordBatchAllocation(
          BatchAllocationInput(
            batchId: afterDeduct[1].id,
            qtyDelta: 500,
            allocationType: BatchAllocationType.returnRestore,
            note: 'Customer pack return',
          ),
        );
        await batchRepo.createBatch(
          BatchCreateInput(
            productId: sugar.id,
            batchNo: 'SUG-DEC-26',
            mrpPaise: 4800,
            costPaise: 3900,
            qty: 1000,
            expiryDate: '2026-12-25',
            allocationType: BatchAllocationType.opening,
          ),
        );

        final finalCheck = await batchRepo.verifyProductConservation(sugar.id);
        expect(finalCheck.productStockQty, 8000);
        expect(finalCheck.batchRemainingSum, 8000);
        expect(finalCheck.isConserved, isTrue);

        // 6. Deficit adjustment recovery: pushing stock negative and then restocking conserves 100%.
        final soap = await productRepo.upsertProduct(
          const ProductUpsertInput(
            name: 'Soap',
            unit: ProductUnit.piece,
            pricePaise: 3500,
            costPaise: 2800,
            stockQty: 2,
          ),
        );
        await stockRepo.adjustStock(
          productId: soap.id,
          qtyDelta: -5,
          reason: StockAdjustmentReason.adjustment,
        );
        var soapCheck = await batchRepo.verifyProductConservation(soap.id);
        expect(soapCheck.productStockQty, -3);
        expect(soapCheck.isConserved, isTrue);

        await stockRepo.adjustStock(
          productId: soap.id,
          qtyDelta: 10,
          reason: StockAdjustmentReason.purchase,
        );
        soapCheck = await batchRepo.verifyProductConservation(soap.id);
        expect(soapCheck.productStockQty, 7);
        expect(soapCheck.batchRemainingSum, 7);
        expect(soapCheck.isConserved, isTrue);

        expect(
          (await batchRepo.verifyAllInventoryConservation()).isConserved,
          isTrue,
        );
      },
    );

    test(
      'rejects invalid batch inputs and over-deductions without partial writes',
      () async {
        final dal = await productRepo.upsertProduct(
          const ProductUpsertInput(
            name: 'Moong Dal',
            unit: ProductUnit.kg,
            pricePaise: 13000,
            costPaise: 11000,
            stockQty: 1000,
          ),
        );
        final lot = (await batchRepo.listBatchesForProduct(dal.id)).single;

        await expectLater(
          batchRepo.createBatch(
            BatchCreateInput(
              productId: dal.id,
              batchNo: '   ',
              mrpPaise: 13000,
              costPaise: 11000,
              qty: 500,
            ),
          ),
          throwsA(isA<ValidationFailure>()),
        );
        await expectLater(
          batchRepo.createBatch(
            BatchCreateInput(
              productId: dal.id,
              batchNo: 'LOT-NEG',
              mrpPaise: -10,
              costPaise: 11000,
              qty: 500,
            ),
          ),
          throwsA(isA<ValidationFailure>()),
        );
        await expectLater(
          batchRepo.recordBatchAllocation(
            BatchAllocationInput(
              batchId: lot.id,
              qtyDelta: -1500,
              allocationType: BatchAllocationType.sale,
            ),
          ),
          throwsA(isA<ValidationFailure>()),
        );

        final postCheck = await batchRepo.verifyProductConservation(dal.id);
        expect(postCheck.productStockQty, 1000);
        expect(postCheck.batchRemainingSum, 1000);
        expect(postCheck.isConserved, isTrue);
      },
    );
  });
}
