// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/paginated_bills_repository.dart';
import 'package:billbench/features/reports/bills_archive_screen.dart';
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _seedHundredThousandBills({
  required AppDatabase db,
  required int billCount,
  required int khataCount,
}) async {
  await db.into(db.customers).insert(
        CustomersCompanion.insert(
          id: const Value<int>(1),
          name: 'Scale Wholesale Mart',
          phone: const Value<String?>('9800000001'),
          creditLimitPaise: const Value<int?>(10000000),
          isPinned: const Value<bool>(true),
        ),
      );

  await db.transaction<void>(() async {
    const batchSize = 500;
    for (var start = 1; start <= billCount; start += batchSize) {
      final end = (start + batchSize - 1 <= billCount)
          ? start + batchSize - 1
          : billCount;
      final valuesBuf = StringBuffer();
      for (var id = start; id <= end; id++) {
        if (id > start) valuesBuf.write(',');
        final billNo = 'BB-2026-${id.toString().padLeft(6, '0')}';
        final status = (id % 25 == 0) ? 'cancelled' : 'final';
        final customerSql = (id % 3 == 0) ? '1' : 'NULL';
        final subtotal = 10000 + (id % 500) * 100;
        final total = subtotal;
        valuesBuf.write(
          "($id,'$billNo','2026-12-27T10:00:00.000Z',$customerSql,$subtotal,0,0,'',0,$total,'$status')",
        );
      }
      await db.customStatement(
        'INSERT INTO bills '
        '(id, bill_no, created_at, customer_id, subtotal_paise, discount_paise, '
        'misc_charges_paise, misc_charge_label, round_off_paise, total_paise, status) '
        'VALUES $valuesBuf;',
      );
    }

    // Seed payments on targeted windows across the 100k table to test hydration
    final paymentTargets = <int>[
      for (var id = 1; id <= 100; id++) id,
      for (var id = 49950; id <= 50020; id++) id,
      for (var id = billCount - 60; id <= billCount; id++) id,
    ];
    final payValues = StringBuffer();
    for (var i = 0; i < paymentTargets.length; i++) {
      final bid = paymentTargets[i];
      if (i > 0) payValues.write(',');
      final method = (bid % 2 == 0) ? 'upi' : 'cash';
      final amt = 10000 + (bid % 500) * 100;
      payValues.write("($bid,NULL,'$method',$amt,'2026-12-27T10:00:00.000Z')");
    }
    await db.customStatement(
      'INSERT INTO payments (bill_id, customer_id, method, amount_paise, paid_at) '
      'VALUES $payValues;',
    );

    // Seed 25,000 khata entries for customer #1
    for (var start = 1; start <= khataCount; start += batchSize) {
      final end = (start + batchSize - 1 <= khataCount)
          ? start + batchSize - 1
          : khataCount;
      final khataBuf = StringBuffer();
      for (var id = start; id <= end; id++) {
        if (id > start) khataBuf.write(',');
        final amt = (id % 5 == 0) ? -2500 : 12000;
        final billSql = (id % 5 != 0 && id <= billCount) ? '$id' : 'NULL';
        khataBuf.write(
          "($id,1,$billSql,NULL,$amt,'2026-12-27T10:00:00.000Z','Entry #$id')",
        );
      }
      await db.customStatement(
        'INSERT INTO khata_entries '
        '(id, customer_id, bill_id, payment_id, amount_paise, created_at, note) '
        'VALUES $khataBuf;',
      );
    }
  });
}

/// Wall-clock latency ceiling for pages measured while the CI database shard
/// runs other test files concurrently with `-j 4`.
const double maxPageLatencyMs = 100.0;

void main() {
  group('Phase 143 100,000-Bill Keyset Pagination & Virtualized Archive', () {
    late AppDatabase db;
    late PaginatedBillsRepository repo;

    setUpAll(() async {
      db = AppDatabase(NativeDatabase.memory());
      await _seedHundredThousandBills(
        db: db,
        billCount: 100000,
        khataCount: 25000,
      );
      repo = PaginatedBillsRepository(db: db);
      await repo.ensureScaleIndexes();
    });

    tearDownAll(() async {
      await db.close();
    });

    test('fetches head, middle, and deep tail pages in < 100 ms across 100,000 bills with zero gaps or duplicates', () async {
      const pageSize = 40;

      // 1. Head page (rows 100000 .. 99961)
      final headPage = await repo.fetchBillsPage(
        query: const BillArchiveQuery(pageSize: pageSize),
      );
      expect(headPage.items.length, pageSize);
      expect(headPage.hasMore, isTrue);
      expect(headPage.items.first.billId, 100000);
      expect(headPage.items.last.billId, 99961);
      expect(headPage.nextCursorId, 99961);
      expect(headPage.queryDurationMs, lessThan(maxPageLatencyMs));

      // Verify contiguous second page from keyset cursor
      final secondPage = await repo.fetchBillsPage(
        beforeId: headPage.nextCursorId,
        query: const BillArchiveQuery(pageSize: pageSize),
      );
      expect(secondPage.items.length, pageSize);
      expect(secondPage.items.first.billId, 99960);
      expect(secondPage.items.last.billId, 99921);
      expect(secondPage.queryDurationMs, lessThan(maxPageLatencyMs));

      // 2. Middle keyset seek around row 50,000
      final midPage = await repo.fetchBillsPage(
        beforeId: 50001,
        query: const BillArchiveQuery(pageSize: pageSize),
      );
      expect(midPage.items.length, pageSize);
      expect(midPage.items.first.billId, 50000);
      expect(midPage.items.last.billId, 49961);
      expect(midPage.items.first.upiPaise + midPage.items.first.cashPaise, greaterThan(0));
      expect(midPage.queryDurationMs, lessThan(maxPageLatencyMs));

      // 3. Deep tail keyset seek near row 1 (bottom of 100,000 rows!)
      final tailPage = await repo.fetchBillsPage(
        beforeId: 45,
        query: const BillArchiveQuery(pageSize: pageSize),
      );
      expect(tailPage.items.length, pageSize);
      expect(tailPage.hasMore, isTrue);
      expect(tailPage.items.first.billId, 44);
      expect(tailPage.items.last.billId, 5);
      expect(tailPage.queryDurationMs, lessThan(maxPageLatencyMs));

      // Last 4 rows have hasMore == false
      final finalPage = await repo.fetchBillsPage(
        beforeId: 5,
        query: const BillArchiveQuery(pageSize: pageSize),
      );
      expect(finalPage.items.map((BillArchiveItem e) => e.billId), equals(<int>[4, 3, 2, 1]));
      expect(finalPage.hasMore, isFalse);
      expect(finalPage.nextCursorId, isNull);
      expect(finalPage.queryDurationMs, lessThan(maxPageLatencyMs));

      // 4. Filtered keyset query (cancelled bills only at 100k scale)
      final cancelledPage = await repo.fetchBillsPage(
        query: const BillArchiveQuery(
          statusFilter: BillArchiveStatusFilter.cancelled,
          pageSize: 30,
        ),
      );
      expect(cancelledPage.items.length, 30);
      expect(
        cancelledPage.items.every((BillArchiveItem b) => b.status == 'cancelled'),
        isTrue,
      );
      expect(cancelledPage.queryDurationMs, lessThan(maxPageLatencyMs));

      // 5. Prefix bill number search at 100k scale
      final prefixPage = await repo.fetchBillsPage(
        query: const BillArchiveQuery(
          billNoPrefix: 'BB-2026-0999',
          pageSize: 50,
        ),
      );
      expect(prefixPage.items, isNotEmpty);
      expect(
        prefixPage.items.every(
          (BillArchiveItem b) => b.billNo.startsWith('BB-2026-0999'),
        ),
        isTrue,
      );
      expect(prefixPage.queryDurationMs, lessThan(maxPageLatencyMs));
    });

    test('fetches 25,000+ customer Khata ledger pages via keyset cursor in < 100 ms', () async {
      final topKhata = await repo.fetchCustomerKhataPage(
        customerId: 1,
        pageSize: 40,
      );
      expect(topKhata.items.length, 40);
      expect(topKhata.hasMore, isTrue);
      expect(topKhata.items.first.entryId, 25000);
      expect(topKhata.items.last.entryId, 24961);
      expect(topKhata.queryDurationMs, lessThan(maxPageLatencyMs));

      final deepKhata = await repo.fetchCustomerKhataPage(
        customerId: 1,
        beforeEntryId: 120,
        pageSize: 40,
      );
      expect(deepKhata.items.length, 40);
      expect(deepKhata.items.first.entryId, 119);
      expect(deepKhata.items.last.entryId, 80);
      expect(deepKhata.queryDurationMs, lessThan(maxPageLatencyMs));
    });

    testWidgets('BillsArchiveScreen virtualizes 100k archive, filters status, and keyset-prefetches on scroll', (WidgetTester tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            paginatedBillsRepositoryProvider.overrideWithValue(repo),
          ],
          child: const MaterialApp(
            home: BillsArchiveScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Virtualized fixed-extent ListView loaded first 40 items of 100,000
      final listFinder = find.byKey(const ValueKey<String>('archive_virtual_listview'));
      expect(listFinder, findsOneWidget);
      final listView = tester.widget<ListView>(listFinder);
      expect(listView.itemExtent, 92.0);
      expect(find.text('BB-2026-100000'), findsOneWidget);
      expect(find.textContaining('40 loaded'), findsOneWidget);

      // Scroll down to trigger automatic keyset lookahead prefetch -> loads page 2 (80 loaded)
      await tester.drag(listFinder, const Offset(0, -3500));
      await tester.pumpAndSettle();
      expect(find.textContaining('80 loaded'), findsOneWidget);

      // Switch filter to Cancelled -> resets cursor cleanly to cancelled bills only
      await tester.tap(find.byKey(const ValueKey<String>('archive_filter_cancelled')));
      await tester.pumpAndSettle();
      expect(find.textContaining('CANCELLED'), findsAtLeastNWidgets(1));

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });
  });
}
