// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late ProductRepository repository;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    repository = ProductRepository(
      db: db,
      clock: FixedClock(DateTime(2026, 12, 6, 12, 0)),
    );
  });

  tearDown(() async {
    await db.close();
  });

  test(
    'upsertProduct, stock ledger sync, watch streams, and soft-deactivation work atomically',
    () async {
      final activeEmissions = <List<ProductRow>>[];
      final allEmissions = <List<ProductRow>>[];
      final activeSub = repository.watchActiveProducts().listen(activeEmissions.add);
      final allSub = repository.watchAllProducts().listen(allEmissions.add);
      addTearDown(activeSub.cancel);
      addTearDown(allSub.cancel);

      final created = await repository.upsertProduct(
        const ProductUpsertInput(
          name: '  Toor Dal  ',
          localName: 'अरहर दाल',
          unit: ProductUnit.kg,
          pricePaise: 14500,
          barcode: '8901058001122',
          stockQty: 20000,
          lowStockQty: 5000,
        ),
      );

      expect(created.name, 'Toor Dal');
      expect(created.localName, 'अरहर दाल');
      expect(created.pricePaise, 14500);
      expect(created.stockQty, 20000);
      expect(created.active, isTrue);

      // Update product with adjusted stock -> appends delta movement cleanly.
      final updated = await repository.upsertProduct(
        ProductUpsertInput(
          id: created.id,
          name: 'Organic Toor Dal',
          localName: 'अरहर दाल',
          unit: ProductUnit.kg,
          pricePaise: 15500,
          barcode: '8901058001122',
          stockQty: 25000,
          lowStockQty: 5000,
        ),
      );
      expect(updated.name, 'Organic Toor Dal');
      expect(updated.pricePaise, 15500);
      expect(updated.stockQty, 25000);

      final movementSum = await db
          .customSelect(
            'SELECT SUM(qty_change) AS sum_qty FROM stock_movements WHERE product_id = ${created.id};',
          )
          .getSingle();
      expect(movementSum.read<int>('sum_qty'), 25000);

      await pumpEventQueue();
      expect(activeEmissions.last, hasLength(1));
      expect(allEmissions.last, hasLength(1));

      // Deactivate removes from watchActiveProducts while keeping watchAllProducts.
      await repository.deactivateProduct(created.id);
      await pumpEventQueue();
      expect(activeEmissions.last, isEmpty);
      expect(allEmissions.last, hasLength(1));
      expect(allEmissions.last.single.active, isFalse);

      // Reactivate restores to active catalog.
      await repository.reactivateProduct(created.id);
      await pumpEventQueue();
      expect(activeEmissions.last, hasLength(1));

      await expectLater(
        repository.upsertProduct(
          const ProductUpsertInput(
            name: '  ',
            unit: ProductUnit.piece,
            pricePaise: 1000,
          ),
        ),
        throwsA(isA<ValidationFailure>()),
      );
      await expectLater(
        repository.deactivateProduct(9999),
        throwsA(isA<StorageFailure>()),
      );
    },
  );

  test(
    'findByBarcode and upsertProduct enforce unique barcode collision detection',
    () async {
      final soap = await repository.upsertProduct(
        const ProductUpsertInput(
          name: 'Bath Soap',
          unit: ProductUnit.piece,
          pricePaise: 3000,
          barcode: '8901030890123',
        ),
      );

      final found = await repository.findByBarcode(' 8901030890123 ');
      expect(found?.id, soap.id);
      expect(await repository.findByBarcode('   '), isNull);

      await expectLater(
        repository.upsertProduct(
          const ProductUpsertInput(
            name: 'Duplicate Soap',
            unit: ProductUnit.piece,
            pricePaise: 3500,
            barcode: '8901030890123',
          ),
        ),
        throwsA(
          isA<DuplicateBarcodeFailure>()
              .having(
                (DuplicateBarcodeFailure f) => f.barcode,
                'barcode',
                '8901030890123',
              )
              .having(
                (DuplicateBarcodeFailure f) => f.existingProductId,
                'existingProductId',
                soap.id,
              ),
        ),
      );

      await repository.deactivateProduct(soap.id);
      expect(
        await repository.findByBarcode('8901030890123', activeOnly: true),
        isNull,
      );
      expect(
        await repository.findByBarcode('8901030890123', activeOnly: false),
        isNotNull,
      );
    },
  );

  test(
    'searchProducts queries name, local_name, barcode, aliases, and escapes wildcards',
    () async {
      final sugar = await repository.upsertProduct(
        const ProductUpsertInput(
          name: 'White Sugar 100%',
          localName: 'चीनी',
          unit: ProductUnit.kg,
          pricePaise: 4400,
          barcode: '8901234500011',
        ),
      );
      await repository.upsertProduct(
        const ProductUpsertInput(
          name: 'Sunflower Oil',
          localName: 'तेल',
          unit: ProductUnit.litre,
          pricePaise: 16500,
          barcode: '8901234599999',
        ),
      );

      final aliasRow = await repository.addAlias(
        productId: sugar.id,
        alias: 'cheeni',
        language: 'hi',
      );
      // Idempotent duplicate add returns existing alias row.
      final duplicateAdd = await repository.addAlias(
        productId: sugar.id,
        alias: 'cheeni',
        language: 'hi',
      );
      expect(duplicateAdd.id, aliasRow.id);

      // Search by English name, Hindi local_name, EAN barcode, and alias.
      expect((await repository.searchProducts('white')).single.id, sugar.id);
      expect((await repository.searchProducts('चीनी')).single.id, sugar.id);
      expect((await repository.searchProducts('500011')).single.id, sugar.id);
      expect((await repository.searchProducts('cheeni')).single.id, sugar.id);

      // Escaped '%' searches literally without matching 'Sunflower Oil'.
      final percentHits = await repository.searchProducts('100%');
      expect(percentHits, hasLength(1));
      expect(percentHits.single.id, sugar.id);

      // Deleting alias stops alias search matches.
      expect(await repository.deleteAlias(aliasRow.id), isTrue);
      expect(await repository.deleteAlias(aliasRow.id), isFalse);
      expect(await repository.searchProducts('cheeni'), isEmpty);
    },
  );

  test('executes 2,000-product catalog + alias search quickly', () async {
    await db.batch((batch) {
      batch.insertAll(
        db.products,
        List<ProductsCompanion>.generate(2000, (int index) {
          final isTarget = index == 1499;
          return ProductsCompanion.insert(
            name: isTarget ? 'Special Kesar Elaichi' : 'Catalog Item $index',
            localName:
                isTarget ? const Value<String?>('केसर इलायची') : const Value<String?>('सामान'),
            unit: 'piece',
            pricePaise: 2500 + index,
            barcode: Value<String?>('8900000${index.toString().padLeft(6, '0')}'),
          );
        }),
      );
    });

    final targetProduct = await repository.findByBarcode('8900000001499');
    expect(targetProduct, isNotNull);
    await repository.addAlias(
      productId: targetProduct!.id,
      alias: 'saffron cardamom',
      language: 'en',
    );

    final watch = Stopwatch()..start();
    final byBarcode = await repository.searchProducts('8900000001499');
    final byLocalName = await repository.searchProducts('केसर');
    final byAlias = await repository.searchProducts('saffron cardamom');
    watch.stop();

    expect(byBarcode.single.id, targetProduct.id);
    expect(byLocalName.single.id, targetProduct.id);
    expect(byAlias.single.id, targetProduct.id);
    expect(watch.elapsedMilliseconds, lessThan(250));
  });
}
