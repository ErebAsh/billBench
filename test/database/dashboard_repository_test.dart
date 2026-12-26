// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/dashboard_repository.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late FixedClock clock;
  late DashboardRepository repository;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    clock = FixedClock(DateTime(2026, 12, 6, 10, 30));
    repository = DashboardRepository(db: db, clock: clock);
  });

  tearDown(() async {
    await db.close();
  });

  test(
    'watchTodaySales counts only today finalized bills and excludes cancelled or other dates',
    () async {
      final emissions = <TodaySalesKpi>[];
      final sub = repository.watchTodaySales().listen(emissions.add);
      addTearDown(sub.cancel);

      await pumpEventQueue();
      expect(emissions.last.totalPaise, 0);
      expect(emissions.last.billCount, 0);

      // Insert today finalized bill (₹245.00).
      await db.into(db.bills).insert(
            BillsCompanion.insert(
              billNo: 'BB-1001',
              createdAt: '2026-12-06T09:00:00',
              subtotalPaise: 24500,
              totalPaise: 24500,
            ),
          );
      await pumpEventQueue();
      expect(emissions.last.totalPaise, 24500);
      expect(emissions.last.billCount, 1);

      // Cancelled bill today must be excluded.
      await db.into(db.bills).insert(
            BillsCompanion.insert(
              billNo: 'BB-1002',
              createdAt: '2026-12-06T09:15:00',
              subtotalPaise: 50000,
              totalPaise: 50000,
              status: const Value<String>('cancelled'),
            ),
          );
      // Yesterday finalized bill must be excluded.
      await db.into(db.bills).insert(
            BillsCompanion.insert(
              billNo: 'BB-0999',
              createdAt: '2026-12-05T23:59:59',
              subtotalPaise: 90000,
              totalPaise: 90000,
            ),
          );
      await pumpEventQueue();
      expect(emissions.last.totalPaise, 24500);
      expect(emissions.last.billCount, 1);
    },
  );

  test(
    'watchNetKhataDue aggregates positive net balances and updates when settled',
    () async {
      final emissions = <NetKhataDueKpi>[];
      final sub = repository.watchNetKhataDue().listen(emissions.add);
      addTearDown(sub.cancel);

      final custA = await db.into(db.customers).insert(
            CustomersCompanion.insert(name: 'Ramesh'),
          );
      final custB = await db.into(db.customers).insert(
            CustomersCompanion.insert(name: 'Sita'),
          );

      await db.into(db.khataEntries).insert(
            KhataEntriesCompanion.insert(
              customerId: custA,
              amountPaise: 20000,
              createdAt: '2026-12-06T09:00:00',
            ),
          );
      await db.into(db.khataEntries).insert(
            KhataEntriesCompanion.insert(
              customerId: custB,
              amountPaise: 15000,
              createdAt: '2026-12-06T09:05:00',
            ),
          );
      await pumpEventQueue();
      expect(emissions.last.totalDuePaise, 35000);
      expect(emissions.last.customerCount, 2);

      // Customer B pays back full ₹150.00 -> excluded from debtor count.
      await db.into(db.khataEntries).insert(
            KhataEntriesCompanion.insert(
              customerId: custB,
              amountPaise: -15000,
              createdAt: '2026-12-06T09:30:00',
            ),
          );
      await pumpEventQueue();
      expect(emissions.last.totalDuePaise, 20000);
      expect(emissions.last.customerCount, 1);
    },
  );

  test(
    'watchLowStockCount & watchSummary track active products at or below lowStockQty',
    () async {
      final summaryEmissions = <DashboardSummary>[];
      final sub = repository.watchSummary().listen(summaryEmissions.add);
      addTearDown(sub.cancel);

      await pumpEventQueue();
      expect(summaryEmissions.last.lowStockCount, 0);

      // Healthy stock item (stock 10 > lowStock 5) -> not counted.
      await db.into(db.products).insert(
            ProductsCompanion.insert(
              name: 'Rice',
              unit: 'kg',
              pricePaise: 6000,
              stockQty: const Value<int>(10),
              lowStockQty: const Value<int>(5),
            ),
          );
      // Low stock active item (stock 3 <= lowStock 5) -> counted.
      final sugarId = await db.into(db.products).insert(
            ProductsCompanion.insert(
              name: 'Sugar',
              unit: 'kg',
              pricePaise: 4400,
              stockQty: const Value<int>(3),
              lowStockQty: const Value<int>(5),
            ),
          );
      // Inactive low stock item -> excluded.
      await db.into(db.products).insert(
            ProductsCompanion.insert(
              name: 'Old Dal',
              unit: 'kg',
              pricePaise: 9000,
              stockQty: const Value<int>(0),
              lowStockQty: const Value<int>(5),
              active: const Value<bool>(false),
            ),
          );

      await pumpEventQueue();
      expect(summaryEmissions.last.lowStockCount, 1);

      // Restock Sugar above threshold -> drops back to 0.
      await (db.update(db.products)
            ..where(($ProductsTable t) => t.id.equals(sugarId)))
          .write(const ProductsCompanion(stockQty: Value<int>(12)));
      await pumpEventQueue();
      expect(summaryEmissions.last.lowStockCount, 0);
    },
  );
}
