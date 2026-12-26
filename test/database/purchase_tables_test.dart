// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart'
    show ProductUnit;
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
void main() {
  late AppDatabase db;
  late ProductRepository productRepo;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    productRepo = ProductRepository(db: db);
  });

  tearDown(() async {
    await db.close();
  });

  test('creates suppliers and purchase_entries tables with required indexes', () async {
    final tableRows = await db
        .customSelect(
          "SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%';",
        )
        .get();
    final tableNames = tableRows.map((row) => row.read<String>('name')).toSet();
    expect(
      tableNames,
      containsAll(<String>['suppliers', 'purchase_entries']),
    );

    final indexRows = await db
        .customSelect(
          "SELECT name FROM sqlite_master WHERE type = 'index' AND name NOT LIKE 'sqlite_%';",
        )
        .get();
    final indexNames = indexRows.map((row) => row.read<String>('name')).toSet();
    expect(
      indexNames,
      containsAll(<String>[
        'idx_purchase_entries_product',
        'idx_purchase_entries_supplier',
        'idx_purchase_entries_expiry',
      ]),
    );
  });

  test('persists supplier and purchase entries with optional supplier and expiry', () async {
    final productId = await db.into(db.products).insert(
          ProductsCompanion.insert(
            name: 'Atta 5kg',
            unit: 'kg',
            pricePaise: 24500,
            costPaise: const Value<int?>(21000),
            stockQty: const Value<int>(10),
          ),
        );

    final supplierId = await db.into(db.suppliers).insert(
          SuppliersCompanion.insert(
            name: 'Kisan Traders',
            phone: const Value<String?>('9811122233'),
            notes: const Value<String?>('Weekly Tuesday delivery'),
          ),
        );

    await db.into(db.purchaseEntries).insert(
          PurchaseEntriesCompanion.insert(
            supplierId: Value<int?>(supplierId),
            productId: productId,
            qty: 12,
            costPaise: 21000,
            expiryDate: const Value<String?>('2027-04-15'),
            createdAt: '2026-12-27T09:00:00Z',
          ),
        );

    await db.into(db.purchaseEntries).insert(
          PurchaseEntriesCompanion.insert(
            supplierId: const Value<int?>.absent(),
            productId: productId,
            qty: 5,
            costPaise: 0,
            createdAt: '2026-12-27T10:00:00Z',
          ),
        );

    final supplier = await db.select(db.suppliers).getSingle();
    expect(supplier.name, 'Kisan Traders');
    expect(supplier.phone, '9811122233');
    expect(supplier.notes, 'Weekly Tuesday delivery');

    final entries = await db.select(db.purchaseEntries).get();
    expect(entries, hasLength(2));
    expect(entries[0].supplierId, supplierId);
    expect(entries[0].costPaise, 21000);
    expect(entries[0].expiryDate, '2027-04-15');
    expect(entries[1].supplierId, isNull);
    expect(entries[1].costPaise, 0);
    expect(entries[1].expiryDate, isNull);
  });

  test('enforces FK and CHECK constraints on purchase_entries and products.cost_paise', () async {
    final productId = await db.into(db.products).insert(
          ProductsCompanion.insert(
            name: 'Tea Pack',
            unit: 'piece',
            pricePaise: 12000,
          ),
        );

    await expectLater(
      db.into(db.purchaseEntries).insert(
            PurchaseEntriesCompanion.insert(
              productId: 99999,
              qty: 1,
              costPaise: 9500,
              createdAt: '2026-12-27T10:00:00Z',
            ),
          ),
      throwsA(isA<SqliteException>()),
    );

    await expectLater(
      db.into(db.purchaseEntries).insert(
            PurchaseEntriesCompanion.insert(
              supplierId: const Value<int?>(88888),
              productId: productId,
              qty: 1,
              costPaise: 9500,
              createdAt: '2026-12-27T10:00:00Z',
            ),
          ),
      throwsA(isA<SqliteException>()),
    );

    await expectLater(
      db.into(db.purchaseEntries).insert(
            PurchaseEntriesCompanion.insert(
              productId: productId,
              qty: 0,
              costPaise: 9500,
              createdAt: '2026-12-27T10:00:00Z',
            ),
          ),
      throwsA(isA<SqliteException>()),
    );

    await expectLater(
      db.into(db.purchaseEntries).insert(
            PurchaseEntriesCompanion.insert(
              productId: productId,
              qty: 2,
              costPaise: -1,
              createdAt: '2026-12-27T10:00:00Z',
            ),
          ),
      throwsA(isA<SqliteException>()),
    );

    await expectLater(
      db.into(db.products).insert(
            ProductsCompanion.insert(
              name: 'Bad Cost Product',
              unit: 'piece',
              pricePaise: 5000,
              costPaise: const Value<int?>(-10),
            ),
          ),
      throwsA(isA<SqliteException>()),
    );
  });

  test('ProductRepository supports setting, preserving, clearing, and validating costPaise', () async {
    final created = await productRepo.upsertProduct(
      const ProductUpsertInput(
        name: 'Ghee 500ml',
        unit: ProductUnit.litre,
        pricePaise: 36000,
        costPaise: 31500,
        stockQty: 8,
      ),
    );
    expect(created.costPaise, 31500);

    final updatedKeepCost = await productRepo.upsertProduct(
      ProductUpsertInput(
        id: created.id,
        name: 'Cow Ghee 500ml',
        unit: ProductUnit.litre,
        pricePaise: 37500,
      ),
    );
    expect(updatedKeepCost.costPaise, 31500);

    final clearedCost = await productRepo.upsertProduct(
      ProductUpsertInput(
        id: created.id,
        name: 'Cow Ghee 500ml',
        unit: ProductUnit.litre,
        pricePaise: 37500,
        clearCostPaise: true,
      ),
    );
    expect(clearedCost.costPaise, isNull);

    await expectLater(
      productRepo.upsertProduct(
        const ProductUpsertInput(
          name: 'Invalid Cost Item',
          unit: ProductUnit.piece,
          pricePaise: 1000,
          costPaise: -50,
        ),
      ),
      throwsA(isA<ValidationFailure>()),
    );
  });
}
