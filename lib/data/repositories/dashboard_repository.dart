// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/services/backup/encrypted_backup_service.dart';
import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Reactive dashboard KPI repository provider backed by [AppDatabase].
final dashboardRepositoryProvider = Provider<DashboardRepository>((Ref ref) {
  return DashboardRepository(
    db: ref.watch(appDatabaseProvider),
    clock: ref.watch(appClockProvider),
  );
});

/// Combined reactive KPI stream for [HomeScreen].
final dashboardSummaryProvider = StreamProvider<DashboardSummary>(
  (Ref ref) => ref.watch(dashboardRepositoryProvider).watchSummary(),
);

/// Timestamp of the most recent encrypted backup (`null` if never backed up).
final lastBackupAtProvider = Provider<DateTime?>(
  (Ref ref) => ref.watch(lastBackupSessionProvider),
);

/// Today's finalized sales (`status = 'final'`) KPI snapshot.
class TodaySalesKpi {
  const TodaySalesKpi({
    this.totalPaise = 0,
    this.billCount = 0,
  });

  final int totalPaise;
  final int billCount;
}

/// Net customer khata receivables across accounts owing strictly more than `₹0`.
class NetKhataDueKpi {
  const NetKhataDueKpi({
    this.totalDuePaise = 0,
    this.customerCount = 0,
  });

  final int totalDuePaise;
  final int customerCount;
}

/// Aggregated launchpad metrics for [HomeScreen].
class DashboardSummary {
  const DashboardSummary({
    this.todaySales = const TodaySalesKpi(),
    this.netKhataDue = const NetKhataDueKpi(),
    this.lowStockCount = 0,
  });

  final TodaySalesKpi todaySales;
  final NetKhataDueKpi netKhataDue;
  final int lowStockCount;
}

/// Provides live reactive Drift streams for sales, khata dues, and low stock.
class DashboardRepository {
  DashboardRepository({
    required this.db,
    this.clock = const SystemClock(),
  });

  static const int backupOverdueDaysThreshold = 7;

  final AppDatabase db;
  final AppClock clock;

  /// Watches sum and count of today's finalized bills (`status = 'final'`).
  Stream<TodaySalesKpi> watchTodaySales() {
    final now = clock.now();
    final todayPrefix = AppDates.formatBusinessDate(now);
    final nextDayPrefix = AppDates.formatBusinessDate(
      DateTime(now.year, now.month, now.day + 1),
    );

    return db
        .customSelect(
          'SELECT COALESCE(SUM(total_paise), 0) AS total_paise, '
          'COUNT(*) AS bill_count '
          'FROM bills '
          "WHERE status = 'final' AND created_at >= ? AND created_at < ?;",
          variables: <Variable<Object>>[
            Variable.withString(todayPrefix),
            Variable.withString(nextDayPrefix),
          ],
          readsFrom: <TableInfo<Table, Object?>>{db.bills},
        )
        .watchSingle()
        .map((QueryRow row) {
      return TodaySalesKpi(
        totalPaise: row.read<int>('total_paise'),
        billCount: row.read<int>('bill_count'),
      );
    });
  }

  /// Watches total net positive khata balance across customers and debtor count.
  Stream<NetKhataDueKpi> watchNetKhataDue() {
    return db
        .customSelect(
          'SELECT COALESCE(SUM(cust_due), 0) AS total_due, '
          'COUNT(*) AS cust_count '
          'FROM ('
          '  SELECT SUM(amount_paise) AS cust_due '
          '  FROM khata_entries '
          '  GROUP BY customer_id '
          '  HAVING SUM(amount_paise) > 0'
          ');',
          readsFrom: <TableInfo<Table, Object?>>{db.khataEntries},
        )
        .watchSingle()
        .map((QueryRow row) {
      return NetKhataDueKpi(
        totalDuePaise: row.read<int>('total_due'),
        customerCount: row.read<int>('cust_count'),
      );
    });
  }

  /// Watches count of active catalog products where `stock_qty <= low_stock_qty`.
  Stream<int> watchLowStockCount() {
    return db
        .customSelect(
          'SELECT COUNT(*) AS low_count '
          'FROM products '
          'WHERE active = 1 AND stock_qty <= low_stock_qty;',
          readsFrom: <TableInfo<Table, Object?>>{db.products},
        )
        .watchSingle()
        .map((QueryRow row) => row.read<int>('low_count'));
  }

  /// Merges all three KPI streams into a live [DashboardSummary] stream.
  Stream<DashboardSummary> watchSummary() {
    late StreamController<DashboardSummary> controller;
    StreamSubscription<TodaySalesKpi>? salesSub;
    StreamSubscription<NetKhataDueKpi>? dueSub;
    StreamSubscription<int>? lowStockSub;

    TodaySalesKpi? latestSales;
    NetKhataDueKpi? latestDue;
    int? latestLowStock;

    void emitIfReady() {
      if (latestSales != null &&
          latestDue != null &&
          latestLowStock != null &&
          !controller.isClosed) {
        controller.add(
          DashboardSummary(
            todaySales: latestSales!,
            netKhataDue: latestDue!,
            lowStockCount: latestLowStock!,
          ),
        );
      }
    }

    controller = StreamController<DashboardSummary>(
      onListen: () {
        salesSub = watchTodaySales().listen(
          (TodaySalesKpi value) {
            latestSales = value;
            emitIfReady();
          },
          onError: controller.addError,
        );
        dueSub = watchNetKhataDue().listen(
          (NetKhataDueKpi value) {
            latestDue = value;
            emitIfReady();
          },
          onError: controller.addError,
        );
        lowStockSub = watchLowStockCount().listen(
          (int value) {
            latestLowStock = value;
            emitIfReady();
          },
          onError: controller.addError,
        );
      },
      onCancel: () async {
        final futures = <Future<void>>[
          if (salesSub != null) salesSub!.cancel(),
          if (dueSub != null) dueSub!.cancel(),
          if (lowStockSub != null) lowStockSub!.cancel(),
        ];
        if (futures.isNotEmpty) {
          await Future.wait<void>(futures);
        }
      },
    );

    return controller.stream;
  }
}
