// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/data/database/app_database.dart';
import 'package:drift/drift.dart' show Value, Variable;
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

  test('creates all 11 tables and 3 query indexes', () async {
    final tableRows = await db
        .customSelect(
          "SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%';",
        )
        .get();
    final tableNames = tableRows.map((row) => row.read<String>('name')).toSet();

    expect(
      tableNames,
      containsAll(<String>[
        'shop',
        'products',
        'product_aliases',
        'labels',
        'customers',
        'bills',
        'bill_items',
        'payments',
        'khata_entries',
        'stock_movements',
        'day_closings',
      ]),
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
        'idx_bills_date',
        'idx_khata_customer',
        'idx_products_active_name',
      ]),
    );
  });

  test('supports full insert and query cycle across all 11 tables', () async {
    await db.into(db.shops).insert(
          ShopsCompanion.insert(
            id: const Value(1),
            name: 'Sharma Kirana Store',
            upiId: const Value('sharma@upi'),
          ),
        );

    final productId = await db.into(db.products).insert(
          ProductsCompanion.insert(
            name: 'Sugar',
            localName: const Value('चीनी'),
            unit: 'kg',
            pricePaise: 4400,
            stockQty: const Value(10000),
          ),
        );

    await db.into(db.productAliases).insert(
          ProductAliasesCompanion.insert(
            productId: productId,
            alias: 'cheeni',
            language: 'hi',
          ),
        );

    final labelId = await db.into(db.labels).insert(
          LabelsCompanion.insert(
            code: 'SL1001',
            productId: productId,
            qty: 750,
            pricePaise: 3300,
            createdAt: '2026-12-06T11:00:00',
          ),
        );

    final customerId = await db.into(db.customers).insert(
          CustomersCompanion.insert(name: 'Ramesh Verma'),
        );

    final billId = await db.into(db.bills).insert(
          BillsCompanion.insert(
            billNo: 'BB-1001',
            createdAt: '2026-12-06T11:10:00',
            customerId: Value(customerId),
            subtotalPaise: 3300,
            totalPaise: 3300,
          ),
        );

    await db.into(db.billItems).insert(
          BillItemsCompanion.insert(
            billId: billId,
            productId: productId,
            labelId: Value(labelId),
            nameSnapshot: 'Sugar',
            qty: 750,
            unitPricePaise: 4400,
            lineTotalPaise: 3300,
          ),
        );

    await (db.update(db.labels)..where((tbl) => tbl.id.equals(labelId))).write(
      LabelsCompanion(soldBillId: Value(billId)),
    );

    final paymentId = await db.into(db.payments).insert(
          PaymentsCompanion.insert(
            billId: Value(billId),
            customerId: Value(customerId),
            method: 'cash',
            amountPaise: 2000,
            paidAt: '2026-12-06T11:10:00',
          ),
        );

    await db.into(db.khataEntries).insert(
          KhataEntriesCompanion.insert(
            customerId: customerId,
            billId: Value(billId),
            amountPaise: 1300,
            createdAt: '2026-12-06T11:10:00',
            note: const Value('Bill BB-1001 credit'),
          ),
        );

    await db.into(db.khataEntries).insert(
          KhataEntriesCompanion.insert(
            customerId: customerId,
            paymentId: Value(paymentId),
            amountPaise: -300,
            createdAt: '2026-12-06T11:15:00',
            note: const Value('Partial repayment'),
          ),
        );

    await db.into(db.stockMovements).insert(
          StockMovementsCompanion.insert(
            productId: productId,
            qtyChange: -750,
            reason: 'sale',
            billId: Value(billId),
            createdAt: '2026-12-06T11:10:00',
          ),
        );

    await db.into(db.dayClosings).insert(
          DayClosingsCompanion.insert(
            businessDate: '2026-12-06',
            openingCashPaise: 50000,
            expectedCashPaise: 52000,
            countedCashPaise: 52000,
          ),
        );

    final dueRow = await db
        .customSelect(
          'SELECT COALESCE(SUM(amount_paise), 0) AS due FROM khata_entries WHERE customer_id = ?;',
          variables: [Variable.withInt(customerId)],
        )
        .getSingle();
    expect(dueRow.read<int>('due'), equals(1000));

    final updatedLabel = await (db.select(db.labels)
          ..where((tbl) => tbl.id.equals(labelId)))
        .getSingle();
    expect(updatedLabel.soldBillId, equals(billId));
  });

  test('enforces CHECK, UNIQUE, and FK constraints on ledger tables and labels.sold_bill_id', () async {
    final productId = await db.into(db.products).insert(
          ProductsCompanion.insert(
            name: 'Sugar',
            unit: 'kg',
            pricePaise: 4400,
          ),
        );
    final customerId = await db.into(db.customers).insert(
          CustomersCompanion.insert(name: 'Sunita Devi'),
        );

    // Invalid status & duplicate bill_no on bills.
    await db.into(db.bills).insert(
          BillsCompanion.insert(
            billNo: 'BB-2001',
            createdAt: '2026-12-06T11:00:00',
            subtotalPaise: 1000,
            totalPaise: 1000,
          ),
        );
    await expectLater(
      db.into(db.bills).insert(
            BillsCompanion.insert(
              billNo: 'BB-2001',
              createdAt: '2026-12-06T11:01:00',
              subtotalPaise: 1000,
              totalPaise: 1000,
            ),
          ),
      throwsA(_sqliteErrorContaining('UNIQUE constraint failed')),
    );
    await expectLater(
      db.into(db.bills).insert(
            BillsCompanion.insert(
              billNo: 'BB-2002',
              createdAt: '2026-12-06T11:02:00',
              subtotalPaise: 1000,
              totalPaise: 1000,
              status: const Value('draft'),
            ),
          ),
      throwsA(_sqliteErrorContaining('CHECK constraint failed')),
    );

    // labels.sold_bill_id rejects unknown bill_id.
    await expectLater(
      db.into(db.labels).insert(
            LabelsCompanion.insert(
              code: 'SL999',
              productId: productId,
              qty: 500,
              pricePaise: 2200,
              createdAt: '2026-12-06T11:02:00',
              soldBillId: const Value(9999),
            ),
          ),
      throwsA(_sqliteErrorContaining('FOREIGN KEY constraint failed')),
    );

    // payments rejects invalid method & amount <= 0.
    await expectLater(
      db.into(db.payments).insert(
            PaymentsCompanion.insert(
              customerId: Value(customerId),
              method: 'card',
              amountPaise: 1000,
              paidAt: '2026-12-06T11:03:00',
            ),
          ),
      throwsA(_sqliteErrorContaining('CHECK constraint failed')),
    );
    await expectLater(
      db.into(db.payments).insert(
            PaymentsCompanion.insert(
              customerId: Value(customerId),
              method: 'upi',
              amountPaise: 0,
              paidAt: '2026-12-06T11:03:00',
            ),
          ),
      throwsA(_sqliteErrorContaining('CHECK constraint failed')),
    );

    // stock_movements rejects invalid reason.
    await expectLater(
      db.into(db.stockMovements).insert(
            StockMovementsCompanion.insert(
              productId: productId,
              qtyChange: 100,
              reason: 'theft',
              createdAt: '2026-12-06T11:04:00',
            ),
          ),
      throwsA(_sqliteErrorContaining('CHECK constraint failed')),
    );

    // khata_entries rejects unknown customer_id.
    await expectLater(
      db.into(db.khataEntries).insert(
            KhataEntriesCompanion.insert(
              customerId: 9999,
              amountPaise: 500,
              createdAt: '2026-12-06T11:05:00',
            ),
          ),
      throwsA(_sqliteErrorContaining('FOREIGN KEY constraint failed')),
    );

    // day_closings rejects duplicate business_date.
    await db.into(db.dayClosings).insert(
          DayClosingsCompanion.insert(
            businessDate: '2026-12-06',
            openingCashPaise: 1000,
            expectedCashPaise: 1000,
            countedCashPaise: 1000,
          ),
        );
    await expectLater(
      db.into(db.dayClosings).insert(
            DayClosingsCompanion.insert(
              businessDate: '2026-12-06',
              openingCashPaise: 2000,
              expectedCashPaise: 2000,
              countedCashPaise: 2000,
            ),
          ),
      throwsA(_sqliteErrorContaining('UNIQUE constraint failed')),
    );
  });
}
