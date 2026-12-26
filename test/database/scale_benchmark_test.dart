// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:io';

import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/closing_repository.dart';
import 'package:billbench/data/repositories/dashboard_repository.dart';
import 'package:billbench/data/repositories/khata_repository.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/data/repositories/reports_repository.dart';
import 'package:drift/drift.dart' show Batch, Value;
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory tempDir;
  late AppDatabase db;
  late FixedClock clock;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('billbench_scale_');
    final dbFile = File(p.join(tempDir.path, 'scale.sqlite'));
    db = AppDatabase(NativeDatabase(dbFile));
    clock = FixedClock(DateTime(2026, 12, 14, 18, 0));
  });

  tearDown(() async {
    await db.close();
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  test(
    'Scale benchmark: queries remain responsive across 2,000 products and 10,000 bills',
    () async {
      const productCount = 2000;
      const customerCount = 50;
      const billCount = 10000;

      // Seed 2,000 products + aliases + 50 customers + 10,000 bills in batches.
      await db.transaction(() async {
        await db.batch((Batch batch) {
          batch.insertAll(
            db.products,
            List<ProductsCompanion>.generate(productCount, (int i) {
              final idNum = i + 1;
              return ProductsCompanion.insert(
                name: 'Kirana Item ${idNum.toString().padLeft(4, '0')}',
                localName: Value<String?>('सामान $idNum'),
                unit: i % 3 == 0 ? 'kg' : 'piece',
                pricePaise: 2000 + (i % 50) * 500,
                barcode: Value<String?>(
                  '8901234${idNum.toString().padLeft(6, '0')}',
                ),
                stockQty: Value<int>(i % 20 == 0 ? 2 : 50),
                lowStockQty: const Value<int>(5),
              );
            }),
          );

          batch.insertAll(
            db.productAliases,
            List<ProductAliasesCompanion>.generate(productCount, (int i) {
              final idNum = i + 1;
              return ProductAliasesCompanion.insert(
                productId: idNum,
                alias: 'alias_$idNum',
                language: 'hi',
              );
            }),
          );

          batch.insertAll(
            db.customers,
            List<CustomersCompanion>.generate(customerCount, (int i) {
              final idNum = i + 1;
              return CustomersCompanion.insert(
                name: 'Customer ${idNum.toString().padLeft(3, '0')}',
                creditLimitPaise: const Value<int>(500000),
              );
            }),
          );
        });

        // Insert 10,000 bills across 25 calendar days (400 bills on today 2026-12-14).
        await db.batch((Batch batch) {
          batch.insertAll(
            db.bills,
            List<BillsCompanion>.generate(billCount, (int i) {
              final idNum = i + 1;
              final dayOffset = i % 25;
              final day = DateTime(2026, 12, 14)
                  .subtract(Duration(days: dayOffset));
              final isoDay = AppDates.formatBusinessDate(day);
              final status = i % 25 == 24 ? 'cancelled' : 'final';
              final customerId = i % 5 == 0 ? (i % customerCount) + 1 : null;
              return BillsCompanion.insert(
                billNo: 'BB-${1000 + idNum}',
                createdAt: '${isoDay}T14:30:00',
                subtotalPaise: 10000,
                totalPaise: 10000,
                status: Value<String>(status),
                customerId: Value<int?>(customerId),
              );
            }),
          );

          batch.insertAll(
            db.billItems,
            List<BillItemsCompanion>.generate(billCount, (int i) {
              final billId = i + 1;
              final productId = (i % productCount) + 1;
              return BillItemsCompanion.insert(
                billId: billId,
                productId: productId,
                nameSnapshot: 'Kirana Item $productId',
                unitPricePaise: 5000,
                qty: 2,
                lineTotalPaise: 10000,
              );
            }),
          );

          batch.insertAll(
            db.payments,
            List<PaymentsCompanion>.generate(billCount, (int i) {
              final billId = i + 1;
              final dayOffset = i % 25;
              final day = DateTime(2026, 12, 14)
                  .subtract(Duration(days: dayOffset));
              final isoDay = AppDates.formatBusinessDate(day);
              final isKhataSplit = i % 5 == 0;
              return PaymentsCompanion.insert(
                billId: Value<int?>(billId),
                customerId:
                    Value<int?>(isKhataSplit ? (i % customerCount) + 1 : null),
                method: isKhataSplit ? 'cash' : (i % 2 == 0 ? 'cash' : 'upi'),
                amountPaise: isKhataSplit ? 5000 : 10000,
                paidAt: '${isoDay}T14:30:00',
              );
            }),
          );

          batch.insertAll(
            db.khataEntries,
            List<KhataEntriesCompanion>.generate(billCount ~/ 5, (int i) {
              final billIndex = i * 5;
              final billId = billIndex + 1;
              final dayOffset = billIndex % 25;
              final day = DateTime(2026, 12, 14)
                  .subtract(Duration(days: dayOffset));
              final isoDay = AppDates.formatBusinessDate(day);
              return KhataEntriesCompanion.insert(
                customerId: (billIndex % customerCount) + 1,
                billId: Value<int?>(billId),
                amountPaise: 5000,
                createdAt: '${isoDay}T14:30:00',
              );
            }),
          );
        });
      });

      final productRepo = ProductRepository(db: db, clock: clock);
      final reportsRepo = ReportsRepository(db: db, clock: clock);
      final closingRepo = ClosingRepository(db: db, clock: clock);
      final dashboardRepo = DashboardRepository(db: db, clock: clock);
      final khataRepo = KhataRepository(db: db, clock: clock);

      Future<T> measure<T>(
        String label,
        int maxMs,
        Future<T> Function() action,
      ) async {
        final sw = Stopwatch()..start();
        final result = await action();
        sw.stop();
        debugPrint('[ScaleBenchmark] $label: ${sw.elapsedMilliseconds} ms');
        expect(
          sw.elapsedMilliseconds,
          lessThanOrEqualTo(maxMs),
          reason: '$label exceeded ${maxMs}ms budget (${sw.elapsedMilliseconds}ms)',
        );
        return result;
      }

      // 1. Indexed barcode lookup across 2,000 products.
      final byBarcode = await measure(
        'findByBarcode (2k products)',
        500,
        () => productRepo.findByBarcode('8901234001999'),
      );
      expect(byBarcode?.id, 1999);

      // 2. Multi-field product & alias search across 2,000 products.
      final searchByAlias = await measure(
        'searchProducts alias (2k products)',
        500,
        () => productRepo.searchProducts('alias_1750'),
      );
      expect(searchByAlias.single.id, 1750);

      final searchByName = await measure(
        'searchProducts name (2k products)',
        500,
        () => productRepo.searchProducts('Kirana Item 1500'),
      );
      expect(searchByName.single.id, 1500);

      // 3. Full active catalog load across 2,000 products.
      final allActive = await measure(
        'watchActiveProducts (2k products)',
        1000,
        () => productRepo.watchActiveProducts().first,
      );
      expect(allActive.length, productCount);

      // 4. Reports summary across 10,000 bills (Today & Last 7 Days).
      final todayReport = await measure(
        'ReportsRepository.fetchSummary(today, 10k bills)',
        1000,
        () => reportsRepo.fetchSummary(reportsRepo.resolvePreset(ReportPreset.today)),
      );
      expect(todayReport.finalBillCount, 400);
      expect(todayReport.finalSalesPaise, 4000000);

      final weekReport = await measure(
        'ReportsRepository.fetchSummary(last7Days, 10k bills)',
        1000,
        () => reportsRepo.fetchSummary(
          reportsRepo.resolvePreset(ReportPreset.last7Days),
        ),
      );
      expect(weekReport.finalBillCount, 2800);

      // 5. Daily closing aggregation across 10,000 bills.
      final closingPreview = await measure(
        'ClosingRepository.getPreview (10k bills)',
        1000,
        () => closingRepo.getPreview('2026-12-14'),
      );
      expect(closingPreview.cashSalesReceivedPaise, greaterThan(0));

      // 6. Home Dashboard live KPIs across 2,000 products + 10,000 bills.
      final dashboard = await measure(
        'DashboardRepository.watchSummary (2k products, 10k bills)',
        1000,
        () => dashboardRepo.watchSummary().first,
      );
      expect(dashboard.todaySales.billCount, 400);
      expect(dashboard.lowStockCount, 100);

      // 7. Customer ledger lookup across 10,000 bills & 2,000 khata entries.
      final ledger = await measure(
        'KhataRepository.getCustomerLedger (10k bills)',
        500,
        () => khataRepo.getCustomerLedger(1),
      );
      expect(ledger, isNotNull);
      expect(ledger!.balancePaise, greaterThan(0));
    },
  );
}
