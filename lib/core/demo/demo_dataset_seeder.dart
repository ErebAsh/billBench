// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/core/demo/demo_asset_materializer.dart';
import 'package:billbench/core/demo/demo_catalog_data.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/database/tables/expense_tables.dart';
import 'package:billbench/data/database/tables/pricing_tables.dart';
import 'package:billbench/data/database/tables/staff_tables.dart';
import 'package:billbench/data/repositories/bill_repository.dart';
import 'package:billbench/data/repositories/closing_repository.dart';
import 'package:billbench/data/repositories/customer_repository.dart';
import 'package:billbench/data/repositories/expense_repository.dart';
import 'package:billbench/data/repositories/khata_repository.dart';
import 'package:billbench/data/repositories/label_repository.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/data/repositories/purchase_repository.dart';
import 'package:billbench/data/repositories/scheme_repository.dart';
import 'package:billbench/data/repositories/shift_repository.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/data/repositories/staff_repository.dart';
import 'package:billbench/domain/pricing/bill_calculator.dart';
import 'package:billbench/domain/pricing/line_calculator.dart';
import 'package:billbench/domain/pricing/scheme_engine.dart';
import 'package:billbench/services/security/pin_hasher.dart';
import 'package:flutter/foundation.dart' show debugPrint;

/// Outcome summary returned by [DemoDatasetSeeder.seedIfEmpty].
class DemoSeedSummary {
  const DemoSeedSummary({
    required this.didSeed,
    required this.productCount,
    required this.imagesMaterialized,
    required this.billCount,
    required this.customerCount,
  });

  final bool didSeed;
  final int productCount;
  final int imagesMaterialized;
  final int billCount;
  final int customerCount;

  static const DemoSeedSummary skipped = DemoSeedSummary(
    didSeed: false,
    productCount: 0,
    imagesMaterialized: 0,
    billCount: 0,
    customerCount: 0,
  );
}

/// Idempotent, multi-day Indian kirana dataset builder covering products,
/// offline product images, weighed SL labels, suppliers, expiring/expired
/// batches, promo schemes, Khata customers/repayments, bills spanning Today /
/// Yesterday / 5 days ago, expenses, a closed shift, and daily closing.
class DemoDatasetSeeder {
  const DemoDatasetSeeder({
    required this.db,
    this.clock = const SystemClock(),
    this.assetMaterializer = const DemoAssetMaterializer(),
    this.pinHasherIterations = 1000,
    this.attachImages = true,
  });

  final AppDatabase db;
  final AppClock clock;
  final DemoAssetMaterializer assetMaterializer;
  final int pinHasherIterations;
  final bool attachImages;

  Future<DemoSeedSummary> seedIfEmpty() async {
    final fastHasher = PinHasher(iterations: pinHasherIterations);
    final shopRepo = ShopRepository(db: db, pinHasher: fastHasher);
    final productRepo = ProductRepository(db: db, clock: clock);

    final isConfigured = await shopRepo.isConfigured();
    final existingProducts = await productRepo.listActiveProducts();
    if (isConfigured && existingProducts.isNotEmpty) {
      debugPrint(
        '[demo-seed] Store already configured (${existingProducts.length} products); skipping.',
      );
      return DemoSeedSummary.skipped;
    }

    final now = clock.now();
    final today = DateTime(now.year, now.month, now.day);
    final yesterday = DateTime(today.year, today.month, today.day - 1);
    final fiveDaysAgo = DateTime(today.year, today.month, today.day - 5);

    final todayClock = FixedClock(DateTime(today.year, today.month, today.day, 11, 30));
    final yesterdayClock =
        FixedClock(DateTime(yesterday.year, yesterday.month, yesterday.day, 18, 15));
    final fiveDaysAgoClock =
        FixedClock(DateTime(fiveDaysAgo.year, fiveDaysAgo.month, fiveDaysAgo.day, 16, 40));

    // 1. Shop profile
    if (!isConfigured) {
      await shopRepo.saveInitialSetup(
        name: DemoShopIdentity.shopName,
        phone: DemoShopIdentity.phone,
        address: DemoShopIdentity.address,
        upiId: DemoShopIdentity.upiId,
        language: 'en',
        pin: DemoShopIdentity.ownerPin,
      );
    }

    // 2. Staff roles (Owner, Manager, Cashier)
    final staffRepo = StaffRepository(
      db: db,
      clock: yesterdayClock,
      pinHasher: fastHasher,
    );
    final existingStaff = await staffRepo.listAllStaff();
    final StaffProfileRow owner;
    final StaffProfileRow manager;
    final StaffProfileRow cashier;
    if (existingStaff.isEmpty) {
      owner = await staffRepo.upsertStaff(
        StaffUpsertInput.roleDefaults(
          name: 'Rajesh Sharma',
          role: StaffRole.owner,
          pin: DemoShopIdentity.ownerPin,
        ),
      );
      manager = await staffRepo.upsertStaff(
        StaffUpsertInput.roleDefaults(
          name: 'Ravi Verma',
          role: StaffRole.manager,
          pin: DemoShopIdentity.managerPin,
        ),
      );
      cashier = await staffRepo.upsertStaff(
        StaffUpsertInput.roleDefaults(
          name: 'Amit Yadav',
          role: StaffRole.cashier,
          pin: DemoShopIdentity.cashierPin,
        ),
      );
    } else {
      owner = existingStaff.firstWhere(
        (StaffProfileRow s) => s.role == StaffRole.owner.dbValue,
        orElse: () => existingStaff.first,
      );
      manager = existingStaff.firstWhere(
        (StaffProfileRow s) => s.role == StaffRole.manager.dbValue,
        orElse: () => owner,
      );
      cashier = existingStaff.firstWhere(
        (StaffProfileRow s) => s.role == StaffRole.cashier.dbValue,
        orElse: () => existingStaff.last,
      );
    }

    // 3. Products + materialized offline images + Hindi/Hinglish aliases
    final productsByKey = <String, ProductRow>{};
    var imagesMaterialized = 0;
    for (final seed in kDemoProducts) {
      final imagePath = attachImages
          ? await assetMaterializer.materialize(
              assetPath: seed.assetPath,
              fileName: seed.assetFileName,
            )
          : null;
      if (imagePath != null) {
        imagesMaterialized += 1;
      }

      final row = await productRepo.upsertProduct(
        ProductUpsertInput(
          name: seed.name,
          localName: seed.localName,
          unit: seed.unit,
          pricePaise: seed.pricePaise,
          costPaise: seed.costPaise,
          barcode: seed.barcode,
          stockQty: seed.stockQty,
          lowStockQty: seed.lowStockQty,
          imagePath: imagePath,
        ),
      );
      if (!seed.active) {
        await productRepo.setProductActive(row.id, active: false);
      }
      for (final alias in seed.aliases) {
        await productRepo.addAlias(
          productId: row.id,
          alias: alias,
          language: 'hi',
        );
      }
      productsByKey[seed.key] = row;
    }

    // 4. Weighed SL labels (ready to scan on Billing)
    final labelRepo = LabelRepository(db: db, clock: todayClock);
    final sugar = productsByKey['sugar']!;
    final toorDal = productsByKey['toor_dal']!;
    await labelRepo.createBatchLabels(
      productId: sugar.id,
      qty: 500,
      pricePaise: lineTotalPaise(sugar.pricePaise, 500, ProductUnit.kg),
      copyCount: 2,
    );
    await labelRepo.createBatchLabels(
      productId: toorDal.id,
      qty: 1000,
      pricePaise: toorDal.pricePaise,
      copyCount: 2,
    );

    // 5. Suppliers & purchase batches (expiring soon, expired, and fresh)
    final purchaseRepo = PurchaseRepository(db: db, clock: yesterdayClock);
    final suppliersByKey = <String, SupplierRow>{};
    for (final s in kDemoSuppliers) {
      suppliersByKey[s.key] = await purchaseRepo.upsertSupplier(
        SupplierUpsertInput(
          name: s.name,
          phone: s.phone,
          notes: s.notes,
        ),
      );
    }
    await purchaseRepo.recordPurchase(
      PurchaseInput(
        supplierId: suppliersByKey['grain_hub']!.id,
        productId: productsByKey['atta']!.id,
        qty: 20000,
        costPaise: 3700,
        expiryDate:
            AppDates.formatBusinessDate(today.add(const Duration(days: 90))),
      ),
    );
    await purchaseRepo.recordPurchase(
      PurchaseInput(
        supplierId: suppliersByKey['fresh_dairy']!.id,
        productId: productsByKey['milk']!.id,
        qty: 5000,
        costPaise: 5100,
        expiryDate:
            AppDates.formatBusinessDate(today.add(const Duration(days: 5))),
      ),
    );
    await purchaseRepo.recordPurchase(
      PurchaseInput(
        supplierId: suppliersByKey['home_essentials']!.id,
        productId: productsByKey['biscuits']!.id,
        qty: 10,
        costPaise: 800,
        expiryDate:
            AppDates.formatBusinessDate(today.subtract(const Duration(days: 2))),
      ),
    );
    await purchaseRepo.recordPurchase(
      PurchaseInput(
        supplierId: suppliersByKey['fresh_dairy']!.id,
        productId: productsByKey['ghee']!.id,
        qty: 6,
        costPaise: 29800,
        expiryDate:
            AppDates.formatBusinessDate(today.add(const Duration(days: 180))),
      ),
    );

    // 6. Active promotional schemes (Combo & Festival %)
    final schemeRepo = SchemeRepository(db: db, clock: todayClock);
    await schemeRepo.saveScheme(
      PromoSchemeUpsertInput(
        code: 'CHAI-COMBO',
        name: 'Chai & Biscuits Combo',
        schemeType: PromoSchemeType.combo,
        bundlePricePaise: 14000,
        priority: 10,
        components: <PromoComponentRule>[
          PromoComponentRule(
            productId: productsByKey['tea']!.id,
            role: PromoComponentRole.comboItem,
            requiredQty: 1,
          ),
          PromoComponentRule(
            productId: productsByKey['biscuits']!.id,
            role: PromoComponentRole.comboItem,
            requiredQty: 2,
          ),
        ],
      ),
    );
    await schemeRepo.saveScheme(
      PromoSchemeUpsertInput(
        code: 'FEST-5',
        name: 'Basket ₹500+ (5% Off)',
        schemeType: PromoSchemeType.festivalPercent,
        discountBps: 500,
        minBillPaise: 50000,
        priority: 5,
      ),
    );

    // 7. Khata customers (2 pinned for Checkout quick chips)
    final customerRepo = CustomerRepository(db: db);
    final customersByKey = <String, CustomerRow>{};
    for (final c in kDemoCustomers) {
      final row = await customerRepo.createCustomer(
        name: c.name,
        phone: c.phone,
        creditLimitPaise: c.creditLimitPaise,
      );
      if (c.isPinned) {
        await customerRepo.setPinned(row.id, isPinned: true);
      }
      customersByKey[c.key] = row;
    }

    CartLine line(String key, int qty) {
      final p = productsByKey[key]!;
      return CartLine(
        productId: p.id,
        nameSnapshot: p.name,
        unit: ProductUnit.fromDbValue(p.unit),
        unitPricePaise: p.pricePaise,
        qty: qty,
      );
    }

    BillRepository billsAt(AppClock targetClock) => BillRepository(
          db: db,
          clock: targetClock,
          shopRepository: shopRepo,
          staffRepository: staffRepo,
        );

    var billCount = 0;

    // 8A. 5 days ago (gives rich 7D P&L, reports & trend charts)
    final billRepo5d = billsAt(fiveDaysAgoClock);
    final b5d1 = <CartLine>[line('ghee', 1), line('atta', 5000)];
    await billRepo5d.saveBill(
      CheckoutDraft(
        lines: b5d1,
        discountPaise: 0,
        cashPaise: 0,
        upiPaise: computeBillTotals(b5d1, 0).totalPaise,
        khataPaise: 0,
        staffId: owner.id,
      ),
    );
    billCount += 1;

    final b5d2 = <CartLine>[line('detergent', 1), line('salt', 2), line('turmeric', 1)];
    await billRepo5d.saveBill(
      CheckoutDraft(
        lines: b5d2,
        discountPaise: 0,
        cashPaise: computeBillTotals(b5d2, 0).totalPaise,
        upiPaise: 0,
        khataPaise: 0,
        staffId: cashier.id,
      ),
    );
    billCount += 1;

    // 8B. Yesterday (fills Yesterday preset + closed shift + daily closing)
    final shiftRepoYest = ShiftRepository(db: db, clock: yesterdayClock);
    final yestShift = await shiftRepoYest.openShift(
      OpenShiftInput(
        staffId: manager.id,
        staffName: manager.name,
        openingCashPaise: 50000,
        notes: 'Morning counter float',
      ),
    );

    final billRepoYest = billsAt(yesterdayClock);
    final by1 = <CartLine>[line('kolam', 5000), line('mustard_oil', 1000)];
    final by1Total = computeBillTotals(by1, 1000).totalPaise;
    await billRepoYest.saveBill(
      CheckoutDraft(
        lines: by1,
        discountPaise: 1000,
        cashPaise: by1Total,
        upiPaise: 0,
        khataPaise: 0,
        staffId: manager.id,
      ),
    );
    billCount += 1;

    final by2 = <CartLine>[line('tea', 2), line('biscuits', 4), line('sugar', 1000)];
    final by2Total = computeBillTotals(by2, 0).totalPaise;
    await billRepoYest.saveBill(
      CheckoutDraft(
        lines: by2,
        discountPaise: 0,
        cashPaise: 0,
        upiPaise: by2Total,
        khataPaise: 0,
        staffId: cashier.id,
      ),
    );
    billCount += 1;

    final by3 = <CartLine>[line('basmati', 2000), line('toor_dal', 1000)];
    final by3Total = computeBillTotals(by3, 0).totalPaise;
    await billRepoYest.saveBill(
      CheckoutDraft(
        lines: by3,
        discountPaise: 0,
        cashPaise: 10000,
        upiPaise: 0,
        khataPaise: by3Total - 10000,
        customerId: customersByKey['ramesh']!.id,
        staffId: manager.id,
      ),
    );
    billCount += 1;

    // Close yesterday's shift cleanly (cash sales + 10000 partial - 0 out)
    await shiftRepoYest.closeShift(
      CloseShiftInput(
        shiftId: yestShift.id,
        countedCashPaise: 50000 + by1Total + 10000,
        notes: 'Matched drawer at close',
      ),
    );

    await ClosingRepository(db: db, clock: yesterdayClock).saveDailyClosing(
      businessDate: AppDates.formatBusinessDate(yesterday),
      openingCashPaise: 50000,
      cashOutPaise: 0,
      countedCashPaise: 50000 + by1Total + 10000,
      note: 'All tenders tallied',
    );

    // 8C. Today (fills Home KPIs, Reports Today preset, hero chart & Top Items)
    final billRepoToday = billsAt(todayClock);
    final bt1 = <CartLine>[line('sugar', 2000), line('salt', 1), line('milk', 2000)];
    await billRepoToday.saveBill(
      CheckoutDraft(
        lines: bt1,
        discountPaise: 0,
        cashPaise: computeBillTotals(bt1, 0).totalPaise,
        upiPaise: 0,
        khataPaise: 0,
        staffId: cashier.id,
      ),
    );
    billCount += 1;

    final bt2 = <CartLine>[line('mustard_oil', 1000), line('turmeric', 1), line('tea', 1)];
    final bt2Total = computeBillTotals(bt2, 500).totalPaise;
    await billRepoToday.saveBill(
      CheckoutDraft(
        lines: bt2,
        discountPaise: 500,
        cashPaise: 0,
        upiPaise: bt2Total,
        khataPaise: 0,
        staffId: owner.id,
      ),
    );
    billCount += 1;

    final bt3 = <CartLine>[line('kolam', 5000), line('atta', 5000), line('soap', 2)];
    final bt3Total = computeBillTotals(bt3, 0).totalPaise;
    await billRepoToday.saveBill(
      CheckoutDraft(
        lines: bt3,
        discountPaise: 0,
        cashPaise: 15000,
        upiPaise: 10000,
        khataPaise: bt3Total - 25000,
        customerId: customersByKey['sunita']!.id,
        staffId: owner.id,
      ),
    );
    billCount += 1;

    final bt4 = <CartLine>[line('noodles', 6), line('biscuits', 3)];
    final bt4Total = computeBillTotals(bt4, 0).totalPaise;
    final cancelledBill = await billRepoToday.saveBill(
      CheckoutDraft(
        lines: bt4,
        discountPaise: 0,
        cashPaise: 0,
        upiPaise: 0,
        khataPaise: bt4Total,
        customerId: customersByKey['mohan']!.id,
        staffId: cashier.id,
      ),
    );
    await billRepoToday.cancelBill(
      billId: cancelledBill.bill.id,
      pin: DemoShopIdentity.ownerPin,
    );
    billCount += 1;

    // 9. Khata repayments (Cash + UPI) with dispute-proof notes
    final khataRepoToday = KhataRepository(db: db, clock: todayClock);
    await khataRepoToday.recordRepayment(
      customerId: customersByKey['sunita']!.id,
      amountPaise: 15000,
      method: 'cash',
      note: 'Partial cash repayment at counter',
    );
    await khataRepoToday.recordRepayment(
      customerId: customersByKey['ramesh']!.id,
      amountPaise: 12000,
      method: 'upi',
      note: 'Paid via UPI ref #DEMO42',
    );

    // 10. Shop expenses across business dates
    final expenseRepoToday = ExpenseRepository(db: db, clock: todayClock);
    final todayDate = AppDates.formatBusinessDate(today);
    final yestDate = AppDates.formatBusinessDate(yesterday);
    await expenseRepoToday.recordExpense(
      RecordExpenseInput(
        businessDate: todayDate,
        category: ExpenseCategory.pettyCash,
        amountPaise: 12000,
        paidTo: 'Tea & cleaning supplies',
        note: 'Morning counter tea',
        staffId: owner.id,
        staffNameSnapshot: owner.name,
      ),
    );
    await expenseRepoToday.recordExpense(
      RecordExpenseInput(
        businessDate: todayDate,
        category: ExpenseCategory.electricity,
        amountPaise: 85000,
        paidTo: 'State Power Board',
        note: 'Monthly shop meter bill',
        staffId: owner.id,
        staffNameSnapshot: owner.name,
      ),
    );
    await expenseRepoToday.recordExpense(
      RecordExpenseInput(
        businessDate: yestDate,
        category: ExpenseCategory.transport,
        amountPaise: 18000,
        paidTo: 'Auto cargo delivery',
        note: 'Atta sack transport',
        staffId: manager.id,
        staffNameSnapshot: manager.name,
      ),
    );

    debugPrint(
      '[demo-seed] Seeded ${productsByKey.length} products '
      '($imagesMaterialized images), $billCount bills, '
      '${customersByKey.length} customers (Owner PIN: ${DemoShopIdentity.ownerPin}).',
    );

    return DemoSeedSummary(
      didSeed: true,
      productCount: productsByKey.length,
      imagesMaterialized: imagesMaterialized,
      billCount: billCount,
      customerCount: customersByKey.length,
    );
  }
}
