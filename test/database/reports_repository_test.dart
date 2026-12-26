// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/bill_repository.dart';
import 'package:billbench/data/repositories/customer_repository.dart';
import 'package:billbench/data/repositories/khata_repository.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/data/repositories/reports_repository.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/domain/pricing/bill_calculator.dart';
import 'package:billbench/services/security/pin_hasher.dart';
import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late FixedClock clock;
  late ShopRepository shopRepo;
  late ProductRepository productRepo;
  late CustomerRepository customerRepo;
  late BillRepository billRepo;
  late KhataRepository khataRepo;
  late ReportsRepository reportsRepo;

  setUp(() async {
    db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    clock = FixedClock(DateTime(2026, 12, 10, 14, 0));
    shopRepo = ShopRepository(
      db: db,
      pinHasher: PinHasher(iterations: 1000),
    );
    await shopRepo.saveInitialSetup(
      name: 'Sharma Kirana',
      language: 'en',
      pin: '1234',
      upiId: 'sharma.kirana@upi',
    );
    productRepo = ProductRepository(db: db);
    customerRepo = CustomerRepository(db: db);
    billRepo = BillRepository(db: db, clock: clock, shopRepository: shopRepo);
    khataRepo = KhataRepository(db: db, clock: clock);
    reportsRepo = ReportsRepository(db: db, clock: clock);
  });

  tearDown(() async {
    await db.close();
  });

  Future<ProductRow> createProduct(
    String name,
    int pricePaise, {
    ProductUnit unit = ProductUnit.piece,
  }) {
    return productRepo.upsertProduct(
      ProductUpsertInput(
        name: name,
        unit: unit,
        pricePaise: pricePaise,
        stockQty: unit == ProductUnit.piece ? 500 : 50000,
      ),
    );
  }

  test(
    'F16: excludes cancelled bills from net sales/tenders/top-items and reconciles split payments',
    () async {
      final sugar = await createProduct('Sugar', 4400, unit: ProductUnit.kg);
      final salt = await createProduct('Salt', 2800);
      final customer = await customerRepo.createCustomer(name: 'Ramesh');

      // Yesterday finalized cash bill: ₹56.00 (2 pc Salt)
      clock.current = DateTime(2026, 12, 9, 18, 0);
      await billRepo.saveBill(
        CheckoutDraft(
          lines: <CartLine>[
            CartLine(
              productId: salt.id,
              nameSnapshot: salt.name,
              unit: ProductUnit.piece,
              unitPricePaise: 2800,
              qty: 2,
            ),
          ],
          discountPaise: 0,
          cashPaise: 5600,
          upiPaise: 0,
          khataPaise: 0,
        ),
      );

      // Today finalized split bill: ₹44.00 Cash + ₹30.00 UPI + ₹26.00 Khata = ₹100.00
      clock.current = DateTime(2026, 12, 10, 11, 0);
      await billRepo.saveBill(
        CheckoutDraft(
          lines: <CartLine>[
            CartLine(
              productId: sugar.id,
              nameSnapshot: sugar.name,
              unit: ProductUnit.kg,
              unitPricePaise: 4400,
              qty: 1000,
            ),
            CartLine(
              productId: salt.id,
              nameSnapshot: salt.name,
              unit: ProductUnit.piece,
              unitPricePaise: 2800,
              qty: 2,
            ),
          ],
          discountPaise: 0,
          cashPaise: 4400,
          upiPaise: 3000,
          khataPaise: 2600,
          customerId: customer.id,
        ),
      );

      // Today bill that is cancelled (₹280.00) -> MUST NOT inflate net sales or tenders.
      clock.current = DateTime(2026, 12, 10, 12, 30);
      final voidedBill = await billRepo.saveBill(
        CheckoutDraft(
          lines: <CartLine>[
            CartLine(
              productId: salt.id,
              nameSnapshot: salt.name,
              unit: ProductUnit.piece,
              unitPricePaise: 2800,
              qty: 10,
            ),
          ],
          discountPaise: 0,
          cashPaise: 10000,
          upiPaise: 10000,
          khataPaise: 8000,
          customerId: customer.id,
        ),
      );
      await billRepo.cancelBill(billId: voidedBill.bill.id, pin: '1234');

      // Standalone Khata repayment today (₹15.00 Cash) -> tracked separately.
      await khataRepo.recordRepayment(
        customerId: customer.id,
        amountPaise: 1500,
        method: 'cash',
      );

      // Today summary
      final todaySummary = await reportsRepo.fetchSummary(
        reportsRepo.resolvePreset(ReportPreset.today),
      );
      expect(todaySummary.finalSalesPaise, 10000);
      expect(todaySummary.finalBillCount, 1);
      expect(todaySummary.cancelledBillCount, 1);
      expect(todaySummary.cancelledTotalPaise, 28000);
      expect(todaySummary.cashPaise, 4400);
      expect(todaySummary.upiPaise, 3000);
      expect(todaySummary.khataPaise, 2600);
      expect(
        todaySummary.cashPaise +
            todaySummary.upiPaise +
            todaySummary.khataPaise,
        todaySummary.finalSalesPaise,
      );
      expect(todaySummary.khataRepaymentsCashPaise, 1500);
      expect(todaySummary.khataRepaymentsUpiPaise, 0);
      expect(todaySummary.topItems.length, 2);
      expect(todaySummary.topItems.first.name, 'Salt');
      expect(todaySummary.topItems.first.totalQty, 2);
      expect(todaySummary.topItems.first.totalPaise, 5600);

      // Yesterday summary
      final yesterdaySummary = await reportsRepo.fetchSummary(
        reportsRepo.resolvePreset(ReportPreset.yesterday),
      );
      expect(yesterdaySummary.finalSalesPaise, 5600);
      expect(yesterdaySummary.finalBillCount, 1);
      expect(yesterdaySummary.cancelledBillCount, 0);
      expect(yesterdaySummary.cashPaise, 5600);

      // 7-day summary aggregates both days cleanly
      final weekSummary = await reportsRepo.fetchSummary(
        reportsRepo.resolvePreset(ReportPreset.last7Days),
      );
      expect(weekSummary.finalSalesPaise, 15600);
      expect(weekSummary.finalBillCount, 2);
      expect(weekSummary.cashPaise, 10000);
      expect(weekSummary.upiPaise, 3000);
      expect(weekSummary.khataPaise, 2600);
    },
  );

  test(
    'caps Top Items Sold at 10 sorted descending and emits reactive updates',
    () async {
      final products = <ProductRow>[];
      for (var i = 1; i <= 12; i++) {
        products.add(await createProduct('Item $i', i * 1000));
      }

      final todayRange = reportsRepo.resolvePreset(ReportPreset.today);
      final emissions = <SalesReportSummary>[];
      final sub = reportsRepo.watchSummary(todayRange).listen(emissions.add);
      addTearDown(sub.cancel);

      await pumpEventQueue();
      expect(emissions.last.finalBillCount, 0);

      await billRepo.saveBill(
        CheckoutDraft(
          lines: products
              .map(
                (ProductRow p) => CartLine(
                  productId: p.id,
                  nameSnapshot: p.name,
                  unit: ProductUnit.piece,
                  unitPricePaise: p.pricePaise,
                  qty: 1,
                ),
              )
              .toList(growable: false),
          discountPaise: 0,
          cashPaise: products.fold<int>(0, (int s, p) => s + p.pricePaise),
          upiPaise: 0,
          khataPaise: 0,
        ),
      );

      await pumpEventQueue();
      final latest = emissions.last;
      expect(latest.finalBillCount, 1);
      expect(latest.topItems.length, 10);
      expect(latest.topItems.first.name, 'Item 12');
      expect(latest.topItems.last.name, 'Item 3');
    },
  );
}
