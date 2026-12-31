// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/purchase_repository.dart';
import 'package:billbench/domain/inventory/expiry_checker.dart';
import 'package:flutter_test/flutter_test.dart';

PurchaseEntryDetail _detail({
  required int id,
  required String name,
  required int qty,
  required int costPaise,
  required String? expiryDate,
}) {
  return PurchaseEntryDetail(
    entry: PurchaseEntryRow(
      id: id,
      branchId: 1,
      supplierId: null,
      productId: id,
      qty: qty,
      costPaise: costPaise,
      expiryDate: expiryDate,
      createdAt: '2026-12-01T09:00:00Z',
    ),
    productName: name,
    productUnit: 'piece',
  );
}

void main() {
  final asOf = DateTime(2026, 12, 27, 23, 45);

  test('computeCutoffDateIso computes inclusive 14-day window across month/year boundary', () {
    expect(ExpiryChecker.computeCutoffDateIso(asOf), '2027-01-10');
    expect(
      ExpiryChecker.computeCutoffDateIso(DateTime(2026, 2, 20), windowDays: 14),
      '2026-03-06',
    );
  });

  test('classifies expired, expiresToday, and expiringSoon batches sorted FEFO within 14-day window', () {
    final entries = <PurchaseEntryDetail>[
      _detail(id: 10, name: 'Day 14 Edge', qty: 2, costPaise: 500, expiryDate: '2027-01-10'),
      _detail(id: 11, name: 'Day 15 Excluded', qty: 4, costPaise: 500, expiryDate: '2027-01-11'),
      _detail(id: 12, name: 'No Expiry Excluded', qty: 3, costPaise: 500, expiryDate: null),
      _detail(id: 13, name: 'Invalid Date Excluded', qty: 1, costPaise: 500, expiryDate: '2026-02-30'),
      _detail(id: 14, name: 'Expires Today', qty: 5, costPaise: 1200, expiryDate: '2026-12-27'),
      _detail(id: 15, name: 'Expired 3d', qty: 3, costPaise: 2000, expiryDate: '2026-12-24'),
      _detail(id: 16, name: 'Expired 5d', qty: 1, costPaise: 1500, expiryDate: '2026-12-22'),
    ];

    final summary = ExpiryChecker.classify(entries, asOf: asOf);

    expect(summary.totalCount, 4);
    expect(summary.expiredCount, 2);
    expect(summary.expiringTodayCount, 1);
    expect(summary.expiringSoonCount, 1);
    expect(summary.nearExpiryCount, 2);
    // 1*1500 + 3*2000 + 5*1200 + 2*500 = 1500 + 6000 + 6000 + 1000 = 14500
    expect(summary.totalBatchCostPaise, 14500);

    // Strict FEFO: oldest expired -> newer expired -> today -> day 14
    expect(
      summary.alerts.map((ExpiringBatchAlert a) => a.detail.productName),
      <String>['Expired 5d', 'Expired 3d', 'Expires Today', 'Day 14 Edge'],
    );
    expect(summary.alerts[0].urgency, ExpiryUrgency.expired);
    expect(summary.alerts[0].daysRemaining, -5);
    expect(summary.alerts[1].urgency, ExpiryUrgency.expired);
    expect(summary.alerts[1].daysRemaining, -3);
    expect(summary.alerts[2].urgency, ExpiryUrgency.expiresToday);
    expect(summary.alerts[2].daysRemaining, 0);
    expect(summary.alerts[3].urgency, ExpiryUrgency.expiringSoon);
    expect(summary.alerts[3].daysRemaining, 14);
  });
}
