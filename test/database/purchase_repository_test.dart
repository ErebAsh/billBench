// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/data/repositories/purchase_repository.dart';
import 'package:billbench/data/repositories/stock_repository.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late FixedClock clock;
  late ProductRepository productRepo;
  late StockRepository stockRepo;
  late PurchaseRepository purchaseRepo;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    clock = FixedClock(DateTime.utc(2026, 12, 27, 9, 30));
    productRepo = ProductRepository(db: db, clock: clock);
    stockRepo = StockRepository(db: db, clock: clock);
    purchaseRepo = PurchaseRepository(db: db, clock: clock);
  });

  tearDown(() async {
    await db.close();
  });

  test('recordPurchase atomically writes purchase_entries, increments stock_qty, updates cost_paise, and appends stock_movements', () async {
    final product = await productRepo.upsertProduct(
      const ProductUpsertInput(
        name: 'Toor Dal 1kg',
        unit: ProductUnit.kg,
        pricePaise: 15500,
        costPaise: 13000,
        stockQty: 5,
      ),
    );
    await stockRepo.adjustStock(
      productId: product.id,
      qtyDelta: 5,
      reason: StockAdjustmentReason.opening,
    );
    final updatedInitial = await (db.select(db.products)
          ..where(($ProductsTable t) => t.id.equals(product.id)))
        .getSingle();
    expect(updatedInitial.stockQty, 10);

    final supplier = await purchaseRepo.upsertSupplier(
      const SupplierUpsertInput(
        name: 'Gupta Wholesale',
        phone: '9876501234',
      ),
    );

    clock.current = DateTime.utc(2026, 12, 27, 10, 15);
    final result = await purchaseRepo.recordPurchase(
      PurchaseInput(
        productId: product.id,
        supplierId: supplier.id,
        qty: 20,
        costPaise: 13800,
        expiryDate: '2027-06-15',
      ),
    );

    expect(result.purchaseEntry.supplierId, supplier.id);
    expect(result.purchaseEntry.productId, product.id);
    expect(result.purchaseEntry.qty, 20);
    expect(result.purchaseEntry.costPaise, 13800);
    expect(result.purchaseEntry.expiryDate, '2027-06-15');
    expect(result.purchaseEntry.createdAt, '2026-12-27T10:15:00.000Z');
    expect(result.updatedProduct.stockQty, 30);
    expect(result.updatedProduct.costPaise, 13800);
    expect(result.stockMovement.reason, StockAdjustmentReason.purchase.dbValue);
    expect(result.stockMovement.qtyChange, 20);
    expect(result.supplier?.id, supplier.id);

    // Sync guarantee: products.stock_qty matches opening (5) + restock (20), and
    // updateProductCost: false preserves previous cost_paise.
    final secondResult = await purchaseRepo.recordPurchase(
      PurchaseInput(
        productId: product.id,
        qty: 4,
        costPaise: 14200,
        updateProductCost: false,
      ),
    );
    expect(secondResult.updatedProduct.stockQty, 34);
    expect(secondResult.updatedProduct.costPaise, 13800);

    final movements = await stockRepo.watchMovementsForProduct(product.id).first;
    // upsertProduct(stockQty: 5) + adjustStock(+5) + recordPurchase(+20) + recordPurchase(+4) = 4
    expect(movements, hasLength(4));
    expect(await stockRepo.getStockLedgerSum(product.id), 34);
  });

  test('recordPurchaseBatch updates repeated products accurately and rolls back atomically on error', () async {
    final milk = await productRepo.upsertProduct(
      const ProductUpsertInput(
        name: 'Toned Milk 1L',
        unit: ProductUnit.litre,
        pricePaise: 6200,
        costPaise: 5400,
        stockQty: 3,
      ),
    );
    final bread = await productRepo.upsertProduct(
      const ProductUpsertInput(
        name: 'Wheat Bread',
        unit: ProductUnit.piece,
        pricePaise: 4500,
        stockQty: 2,
      ),
    );

    final batchResults = await purchaseRepo.recordPurchaseBatch(
      <PurchaseInput>[
        PurchaseInput(
          productId: milk.id,
          qty: 6,
          costPaise: 5500,
          expiryDate: '2026-12-30',
        ),
        PurchaseInput(
          productId: milk.id,
          qty: 4,
          costPaise: 5600,
          expiryDate: '2027-01-02',
        ),
        PurchaseInput(
          productId: bread.id,
          qty: 10,
          costPaise: 3800,
          expiryDate: '2026-12-29',
        ),
      ],
    );

    expect(batchResults, hasLength(3));
    expect(batchResults[1].updatedProduct.stockQty, 13);
    expect(batchResults[1].updatedProduct.costPaise, 5600);
    expect(batchResults[2].updatedProduct.stockQty, 12);
    expect(await stockRepo.getStockLedgerSum(milk.id), 13);
    expect(await stockRepo.getStockLedgerSum(bread.id), 12);

    // Mid-batch invalid productId must roll back every write in the batch.
    await expectLater(
      purchaseRepo.recordPurchaseBatch(<PurchaseInput>[
        PurchaseInput(
          productId: bread.id,
          qty: 5,
          costPaise: 3900,
        ),
        const PurchaseInput(
          productId: 999999,
          qty: 5,
          costPaise: 1000,
        ),
      ]),
      throwsA(isA<StorageFailure>()),
    );

    final breadAfterRollback = await (db.select(db.products)
          ..where(($ProductsTable t) => t.id.equals(bread.id)))
        .getSingle();
    expect(breadAfterRollback.stockQty, 12);
    expect(breadAfterRollback.costPaise, 3800);
    expect(await db.select(db.purchaseEntries).get(), hasLength(3));
    // 2 opening movements (milk + bread) + 3 batch purchase movements = 5
    expect(await db.select(db.stockMovements).get(), hasLength(5));
  });

  test('validates inputs and expiry calendar dates strictly without mutating DB', () async {
    final sugar = await productRepo.upsertProduct(
      const ProductUpsertInput(
        name: 'Sugar 1kg',
        unit: ProductUnit.kg,
        pricePaise: 4600,
        stockQty: 8,
      ),
    );

    await expectLater(
      purchaseRepo.recordPurchase(
        PurchaseInput(productId: sugar.id, qty: 0, costPaise: 4000),
      ),
      throwsA(isA<ValidationFailure>()),
    );
    await expectLater(
      purchaseRepo.recordPurchase(
        PurchaseInput(productId: sugar.id, qty: 5, costPaise: -1),
      ),
      throwsA(isA<ValidationFailure>()),
    );
    await expectLater(
      purchaseRepo.recordPurchase(
        PurchaseInput(
          productId: sugar.id,
          qty: 5,
          costPaise: 4000,
          expiryDate: '2026-02-30',
        ),
      ),
      throwsA(isA<ValidationFailure>()),
    );
    await expectLater(
      purchaseRepo.recordPurchase(
        PurchaseInput(
          productId: sugar.id,
          supplierId: 77777,
          qty: 5,
          costPaise: 4000,
        ),
      ),
      throwsA(isA<StorageFailure>()),
    );
    await expectLater(
      purchaseRepo.recordPurchaseBatch(const <PurchaseInput>[]),
      throwsA(isA<ValidationFailure>()),
    );

    expect(await db.select(db.purchaseEntries).get(), isEmpty);
    final movementsAfterRejected = await db.select(db.stockMovements).get();
    expect(movementsAfterRejected, hasLength(1));
    expect(movementsAfterRejected.single.reason, 'opening');
  });

  test('manages suppliers CRUD, search, and integer-paise spend summaries', () async {
    final metro = await purchaseRepo.upsertSupplier(
      const SupplierUpsertInput(
        name: 'Metro Cash & Carry',
        phone: '9911002200',
        notes: 'GST registered distributor',
      ),
    );
    final updatedMetro = await purchaseRepo.upsertSupplier(
      SupplierUpsertInput(
        id: metro.id,
        name: 'Metro Wholesale Depot',
        phone: '9911002200',
        notes: 'Updated terms',
      ),
    );
    expect(updatedMetro.name, 'Metro Wholesale Depot');
    expect(updatedMetro.notes, 'Updated terms');

    final local = await purchaseRepo.upsertSupplier(
      const SupplierUpsertInput(name: 'Anand Dairy'),
    );

    final oil = await productRepo.upsertProduct(
      const ProductUpsertInput(
        name: 'Mustard Oil 1L',
        unit: ProductUnit.litre,
        pricePaise: 17500,
      ),
    );

    await purchaseRepo.recordPurchase(
      PurchaseInput(
        productId: oil.id,
        supplierId: metro.id,
        qty: 10,
        costPaise: 15000,
      ),
    );
    await purchaseRepo.recordPurchase(
      PurchaseInput(
        productId: oil.id,
        supplierId: metro.id,
        qty: 5,
        costPaise: 15200,
      ),
    );

    final allSuppliers = await purchaseRepo.listSuppliers();
    expect(allSuppliers.map((SupplierRow s) => s.name), <String>[
      'Anand Dairy',
      'Metro Wholesale Depot',
    ]);

    final filtered = await purchaseRepo.listSuppliers(searchQuery: '9911');
    expect(filtered.single.id, metro.id);

    final summaries = await purchaseRepo.listSupplierSummaries();
    expect(summaries, hasLength(2));
    expect(summaries[0].supplier.id, metro.id);
    expect(summaries[0].purchaseCount, 2);
    // 10 * 15000 + 5 * 15200 = 150000 + 76000 = 226000 paise
    expect(summaries[0].totalSpendPaise, 226000);
    expect(summaries[1].supplier.id, local.id);
    expect(summaries[1].purchaseCount, 0);
    expect(summaries[1].totalSpendPaise, 0);

    await expectLater(
      purchaseRepo.upsertSupplier(const SupplierUpsertInput(name: '   ')),
      throwsA(isA<ValidationFailure>()),
    );
    await expectLater(
      purchaseRepo.upsertSupplier(
        const SupplierUpsertInput(id: 55555, name: 'Ghost Supplier'),
      ),
      throwsA(isA<StorageFailure>()),
    );
  });

  test('queries purchase history and expiring batches in strict FEFO order', () async {
    final supplier = await purchaseRepo.upsertSupplier(
      const SupplierUpsertInput(name: 'Fresh Farms'),
    );
    final paneer = await productRepo.upsertProduct(
      const ProductUpsertInput(
        name: 'Paneer 200g',
        unit: ProductUnit.piece,
        pricePaise: 9500,
        stockQty: 1,
      ),
    );
    final rice = await productRepo.upsertProduct(
      const ProductUpsertInput(
        name: 'Basmati Rice 1kg',
        unit: ProductUnit.kg,
        pricePaise: 14000,
        stockQty: 1,
      ),
    );
    final zeroStockItem = await productRepo.upsertProduct(
      const ProductUpsertInput(
        name: 'Out of Stock Curd',
        unit: ProductUnit.piece,
        pricePaise: 3000,
        stockQty: 0,
      ),
    );

    await purchaseRepo.recordPurchase(
      PurchaseInput(
        productId: paneer.id,
        supplierId: supplier.id,
        qty: 5,
        costPaise: 7800,
        expiryDate: '2027-01-05',
      ),
    );
    await purchaseRepo.recordPurchase(
      PurchaseInput(
        productId: paneer.id,
        supplierId: supplier.id,
        qty: 3,
        costPaise: 7600,
        expiryDate: '2026-12-25',
      ),
    );
    await purchaseRepo.recordPurchase(
      PurchaseInput(
        productId: rice.id,
        qty: 10,
        costPaise: 11200,
        expiryDate: '2027-03-01',
      ),
    );
    await purchaseRepo.recordPurchase(
      PurchaseInput(
        productId: zeroStockItem.id,
        qty: 2,
        costPaise: 2400,
        expiryDate: '2026-12-26',
      ),
    );
    // Reduce zeroStockItem back to 0 so includeOutOfStock filtering is tested.
    await stockRepo.adjustStock(
      productId: zeroStockItem.id,
      qtyDelta: -2,
      reason: StockAdjustmentReason.adjustment,
    );

    final expiring = await purchaseRepo.listExpiringPurchases(
      upToDateIso: '2027-01-10',
    );
    expect(expiring, hasLength(2));
    expect(expiring[0].entry.expiryDate, '2026-12-25');
    expect(expiring[1].entry.expiryDate, '2027-01-05');
    expect(expiring[0].supplierName, 'Fresh Farms');
    expect(expiring[0].lineCostPaise, 3 * 7600);

    final withZeroStock = await purchaseRepo.listExpiringPurchases(
      upToDateIso: '2027-01-10',
      includeOutOfStock: true,
    );
    expect(
      withZeroStock.map((PurchaseEntryDetail d) => d.entry.expiryDate),
      <String?>['2026-12-25', '2026-12-26', '2027-01-05'],
    );

    final supplierEntries =
        await purchaseRepo.watchPurchasesBySupplier(supplier.id).first;
    expect(supplierEntries, hasLength(2));

    final productEntries =
        await purchaseRepo.watchPurchasesForProduct(paneer.id).first;
    expect(productEntries, hasLength(2));
  });

  test('Riverpod providers expose PurchaseRepository, suppliers, and recent purchases', () async {
    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        appClockProvider.overrideWithValue(clock),
      ],
    );
    addTearDown(container.dispose);

    final repo = container.read(purchaseRepositoryProvider);
    final supplier = await repo.upsertSupplier(
      const SupplierUpsertInput(name: 'Provider Dairy'),
    );
    final item = await productRepo.upsertProduct(
      const ProductUpsertInput(
        name: 'Butter 100g',
        unit: ProductUnit.piece,
        pricePaise: 5800,
      ),
    );
    await repo.recordPurchase(
      PurchaseInput(
        productId: item.id,
        supplierId: supplier.id,
        qty: 8,
        costPaise: 4900,
      ),
    );

    container.listen(suppliersProvider, (_, _) {});
    container.listen(recentPurchasesProvider, (_, _) {});

    final suppliers = await container.read(suppliersProvider.future);
    expect(suppliers.single.name, 'Provider Dairy');

    final recent = await container.read(recentPurchasesProvider.future);
    expect(recent.single.productName, 'Butter 100g');
    expect(recent.single.supplierName, 'Provider Dairy');
  });
}
