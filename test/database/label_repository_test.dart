// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/label_repository.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late FixedClock clock;
  late ProductRepository productRepo;
  late LabelRepository labelRepo;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    clock = FixedClock(DateTime(2026, 12, 8, 12, 0));
    productRepo = ProductRepository(db: db, clock: clock);
    labelRepo = LabelRepository(db: db, clock: clock);
  });

  tearDown(() async {
    await db.close();
  });

  test(
    'createBatchLabels persists N unique SL codes and preserves snapshot price across product edits (T11)',
    () async {
      final sugar = await productRepo.upsertProduct(
        const ProductUpsertInput(
          name: 'Sugar',
          localName: 'चीनी',
          unit: ProductUnit.kg,
          pricePaise: 4400,
        ),
      );

      final batch = await labelRepo.createBatchLabels(
        productId: sugar.id,
        qty: 750,
        pricePaise: 3300,
        copyCount: 4,
      );

      expect(batch.length, 4);
      final codes = batch.map((LabelRow l) => l.code).toSet();
      expect(codes.length, 4);
      for (final row in batch) {
        expect(row.code, 'SL${row.id}');
        expect(row.qty, 750);
        expect(row.pricePaise, 3300);
        expect(row.soldBillId, isNull);
      }

      // Edit master product name & price -> existing label snapshots must stay unchanged (`T11`).
      await productRepo.upsertProduct(
        ProductUpsertInput(
          id: sugar.id,
          name: 'Refined Sugar',
          unit: ProductUnit.kg,
          pricePaise: 5200,
        ),
      );

      final fetched = await labelRepo.getByCode(batch.first.code.toLowerCase());
      expect(fetched, isNotNull);
      expect(fetched!.pricePaise, 3300);
      expect(fetched.qty, 750);

      final detail = await labelRepo.getDetailByCode(batch.first.code);
      expect(detail, isNotNull);
      expect(detail!.isSold, isFalse);
      expect(detail.product.name, 'Refined Sugar');
      expect(detail.product.pricePaise, 5200);
    },
  );

  test('getDetailByCode reflects sold_bill_id once billed (T4)', () async {
    final dal = await productRepo.upsertProduct(
      const ProductUpsertInput(
        name: 'Toor Dal',
        unit: ProductUnit.kg,
        pricePaise: 14000,
      ),
    );

    final batch = await labelRepo.createBatchLabels(
      productId: dal.id,
      qty: 500,
      pricePaise: 7000,
      copyCount: 1,
    );
    final label = batch.single;

    final billId = await db.into(db.bills).insert(
          BillsCompanion.insert(
            billNo: 'BB-0001',
            createdAt: clock.nowIsoTimestamp(),
            subtotalPaise: 7000,
            totalPaise: 7000,
          ),
        );
    await (db.update(db.labels)..where(($LabelsTable t) => t.id.equals(label.id)))
        .write(LabelsCompanion(soldBillId: Value<int?>(billId)));

    final soldDetail = await labelRepo.getDetailByCode(label.code);
    expect(soldDetail, isNotNull);
    expect(soldDetail!.isSold, isTrue);
    expect(soldDetail.label.soldBillId, billId);
  });

  test('createBatchLabels validates inputs and rejects missing product', () async {
    final item = await productRepo.upsertProduct(
      const ProductUpsertInput(
        name: 'Atta',
        unit: ProductUnit.kg,
        pricePaise: 4000,
      ),
    );

    await expectLater(
      labelRepo.createBatchLabels(
        productId: item.id,
        qty: 0,
        pricePaise: 4000,
        copyCount: 1,
      ),
      throwsA(isA<ValidationFailure>()),
    );

    await expectLater(
      labelRepo.createBatchLabels(
        productId: item.id,
        qty: 500,
        pricePaise: -1,
        copyCount: 1,
      ),
      throwsA(isA<ValidationFailure>()),
    );

    await expectLater(
      labelRepo.createBatchLabels(
        productId: item.id,
        qty: 500,
        pricePaise: 2000,
        copyCount: 0,
      ),
      throwsA(isA<ValidationFailure>()),
    );

    await expectLater(
      labelRepo.createBatchLabels(
        productId: 99999,
        qty: 500,
        pricePaise: 2000,
        copyCount: 2,
      ),
      throwsA(isA<StorageFailure>()),
    );
  });
}
