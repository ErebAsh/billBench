// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/data/database/app_database.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

Matcher _sqliteErrorContaining(String fragment) => isA<Exception>().having(
      (Exception e) => e.toString(),
      'message',
      contains(fragment),
    );

void main() {
  late AppDatabase db;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
  });

  tearDown(() async {
    await db.close();
  });

  test('PRAGMA foreign_keys is enabled and rejects orphan product_aliases and labels', () async {
    final pragmaRows = await db.customSelect('PRAGMA foreign_keys;').get();
    expect(pragmaRows.single.read<int>('foreign_keys'), equals(1));

    await expectLater(
      db.into(db.productAliases).insert(
            ProductAliasesCompanion.insert(
              productId: 999,
              alias: 'cheeni',
              language: 'hi',
            ),
          ),
      throwsA(_sqliteErrorContaining('FOREIGN KEY constraint failed')),
    );

    await expectLater(
      db.into(db.labels).insert(
            LabelsCompanion.insert(
              code: 'SL1',
              productId: 999,
              qty: 500,
              pricePaise: 2200,
              createdAt: '2026-12-06T11:00:00',
            ),
          ),
      throwsA(_sqliteErrorContaining('FOREIGN KEY constraint failed')),
    );
  });

  test('shop enforces singleton id = 1 CHECK constraint', () async {
    await db.into(db.shops).insert(
          ShopsCompanion.insert(
            id: const Value(1),
            name: 'Sharma Kirana Store',
            upiId: const Value('sharma.kirana@upi'),
          ),
        );

    final row = await db.select(db.shops).getSingle();
    expect(row.id, equals(1));
    expect(row.language, equals('en'));

    await expectLater(
      db.into(db.shops).insert(
            ShopsCompanion.insert(
              id: const Value(2),
              name: 'Second Shop',
            ),
          ),
      throwsA(_sqliteErrorContaining('CHECK constraint failed')),
    );
  });

  test('products enforces unit CHECK, price_paise >= 0 CHECK, and barcode UNIQUE', () async {
    final productId = await db.into(db.products).insert(
          ProductsCompanion.insert(
            name: 'Sugar',
            localName: const Value('चीनी'),
            unit: 'kg',
            pricePaise: 4400,
            barcode: const Value('8901058001122'),
          ),
        );
    expect(productId, greaterThan(0));

    // Invalid unit rejected.
    await expectLater(
      db.into(db.products).insert(
            ProductsCompanion.insert(
              name: 'Box',
              unit: 'box',
              pricePaise: 1000,
            ),
          ),
      throwsA(_sqliteErrorContaining('CHECK constraint failed')),
    );

    // Negative price rejected.
    await expectLater(
      db.into(db.products).insert(
            ProductsCompanion.insert(
              name: 'Bad Price',
              unit: 'piece',
              pricePaise: -1,
            ),
          ),
      throwsA(_sqliteErrorContaining('CHECK constraint failed')),
    );

    // Duplicate barcode rejected.
    await expectLater(
      db.into(db.products).insert(
            ProductsCompanion.insert(
              name: 'Duplicate Barcode',
              unit: 'piece',
              pricePaise: 1000,
              barcode: const Value('8901058001122'),
            ),
          ),
      throwsA(_sqliteErrorContaining('UNIQUE constraint failed')),
    );
  });

  test('product_aliases, labels, and customers enforce UNIQUE and CHECK constraints', () async {
    final productId = await db.into(db.products).insert(
          ProductsCompanion.insert(
            name: 'Sugar',
            unit: 'kg',
            pricePaise: 4400,
          ),
        );

    await db.into(db.productAliases).insert(
          ProductAliasesCompanion.insert(
            productId: productId,
            alias: 'cheeni',
            language: 'hi',
          ),
        );
    await expectLater(
      db.into(db.productAliases).insert(
            ProductAliasesCompanion.insert(
              productId: productId,
              alias: 'cheeni',
              language: 'hi',
            ),
          ),
      throwsA(_sqliteErrorContaining('UNIQUE constraint failed')),
    );

    await db.into(db.labels).insert(
          LabelsCompanion.insert(
            code: 'SL1001',
            productId: productId,
            qty: 750,
            pricePaise: 3300,
            createdAt: '2026-12-06T11:05:00',
          ),
        );
    await expectLater(
      db.into(db.labels).insert(
            LabelsCompanion.insert(
              code: 'SL1001',
              productId: productId,
              qty: 500,
              pricePaise: 2200,
              createdAt: '2026-12-06T11:06:00',
            ),
          ),
      throwsA(_sqliteErrorContaining('UNIQUE constraint failed')),
    );
    await expectLater(
      db.into(db.labels).insert(
            LabelsCompanion.insert(
              code: 'SL1002',
              productId: productId,
              qty: 0,
              pricePaise: 0,
              createdAt: '2026-12-06T11:06:00',
            ),
          ),
      throwsA(_sqliteErrorContaining('CHECK constraint failed')),
    );

    final custId = await db.into(db.customers).insert(
          CustomersCompanion.insert(
            name: 'Ramesh Verma',
            creditLimitPaise: const Value(100000),
          ),
        );
    expect(custId, greaterThan(0));
  });
}
