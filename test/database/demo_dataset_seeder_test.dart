// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:io';
import 'dart:typed_data';

import 'package:billbench/core/demo/demo_asset_materializer.dart';
import 'package:billbench/core/demo/demo_catalog_data.dart';
import 'package:billbench/core/demo/demo_dataset_seeder.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/data/repositories/reports_repository.dart';
import 'package:billbench/data/repositories/scheme_repository.dart';
import 'package:billbench/data/repositories/shift_repository.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/services.dart' show ByteData;
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late Directory tempDir;

  setUp(() async {
    db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    tempDir = await Directory.systemTemp.createTemp('billbench_demo_seed_');
  });

  tearDown(() async {
    await db.close();
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  test(
    'DemoDatasetSeeder populates complete multi-day store idempotently with offline images',
    () async {
      final clock = FixedClock(DateTime(2026, 12, 27, 14, 0));
      final fakePng = ByteData.sublistView(
        // Minimal non-empty bytes verifying file materialization without assets.
        Uint8List.fromList(List<int>.filled(64, 0xAB)),
      );
      final materializer = DemoAssetMaterializer(
        assetLoader: (_) async => fakePng,
        directoryProvider: () async => tempDir,
      );

      final seeder = DemoDatasetSeeder(
        db: db,
        clock: clock,
        assetMaterializer: materializer,
      );

      final first = await seeder.seedIfEmpty();
      expect(first.didSeed, isTrue);
      expect(first.productCount, kDemoProducts.length);
      expect(first.imagesMaterialized, kDemoProducts.length);
      expect(first.billCount, 9);
      expect(first.customerCount, kDemoCustomers.length);

      // Re-running must be a strict no-op (never overwrites user/store data).
      final second = await seeder.seedIfEmpty();
      expect(second.didSeed, isFalse);

      // Verify Shop, Products, Images, Schemes, Closed Shift, and Multi-Day Reports.
      final shop = await ShopRepository(db: db).getShop();
      expect(shop?.name, DemoShopIdentity.shopName);

      final activeProducts = await ProductRepository(db: db).listActiveProducts();
      expect(activeProducts.length, kDemoProducts.length - 1);
      expect(
        activeProducts.every((p) => p.imagePath != null && File(p.imagePath!).existsSync()),
        isTrue,
      );

      final schemes = await SchemeRepository(db: db).watchSchemes().first;
      expect(schemes.length, 2);

      final shifts = await ShiftRepository(db: db).watchShiftHistory().first;
      expect(shifts.length, 1);

      final reportsRepo = ReportsRepository(db: db, clock: clock);
      final todayReport = await reportsRepo
          .watchSummary(ReportDateRange.forPreset(ReportPreset.today, clock.now()))
          .first;
      final yestReport = await reportsRepo
          .watchSummary(
            ReportDateRange.forPreset(ReportPreset.yesterday, clock.now()),
          )
          .first;
      final weekReport = await reportsRepo
          .watchSummary(
            ReportDateRange.forPreset(ReportPreset.last7Days, clock.now()),
          )
          .first;

      expect(todayReport.finalBillCount, 3);
      expect(todayReport.cancelledBillCount, 1);
      expect(yestReport.finalBillCount, 3);
      expect(weekReport.finalBillCount, 8);
      expect(weekReport.marginSummary.itemsWithCostCount, greaterThan(0));
    },
  );

  test(
    'DemoDatasetSeeder skips missing image assets gracefully without throwing',
    () async {
      final clock = FixedClock(DateTime(2026, 12, 27, 14, 0));
      final materializer = DemoAssetMaterializer(
        assetLoader: (_) async => throw Exception('Asset missing'),
        directoryProvider: () async => tempDir,
      );

      final summary = await DemoDatasetSeeder(
        db: db,
        clock: clock,
        assetMaterializer: materializer,
      ).seedIfEmpty();

      expect(summary.didSeed, isTrue);
      expect(summary.imagesMaterialized, 0);
      expect(summary.productCount, kDemoProducts.length);
    },
  );
}
