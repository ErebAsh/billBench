// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:io';

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/database/tables/batch_tables.dart';
import 'package:billbench/data/repositories/batch_repository.dart';
import 'package:billbench/data/repositories/bill_repository.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/data/repositories/purchase_repository.dart';
import 'package:billbench/data/repositories/returns_repository.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/domain/pricing/bill_calculator.dart';
import 'package:billbench/domain/pricing/returns_calculator.dart';
import 'package:billbench/services/security/pin_hasher.dart';
import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

class _PreV19Db extends AppDatabase {
  _PreV19Db(super.executor);

  @override
  int get schemaVersion => 18;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (Migrator m) async {
          for (final table in allTables) {
            if (table.actualTableName == 'product_batches' ||
                table.actualTableName == 'batch_allocations' ||
                table.actualTableName == 'loyalty_configs' ||
                table.actualTableName == 'loyalty_entries' ||
                table.actualTableName == 'store_credit_entries' ||
                table.actualTableName == 'preorders' ||
                table.actualTableName == 'preorder_lines' ||
                table.actualTableName == 'upi_bank_settlements' ||
                table.actualTableName == 'upi_payment_references' ||
                table.actualTableName == 'container_deposit_entries' ||
                table.actualTableName == 'branches' ||
                table.actualTableName == 'branch_node_bindings' ||
                table.actualTableName == 'branch_stock_balances') {
              continue;
            }
            await m.createTable(table);
          }
        },
        beforeOpen: (_) async {
          await customStatement('PRAGMA foreign_keys = ON;');
        },
      );
}

void main() {
  late AppDatabase db;
  late FixedClock clock;
  late ShopRepository shopRepo;
  late ProductRepository productRepo;
  late PurchaseRepository purchaseRepo;
  late BatchRepository batchRepo;
  late BillRepository billRepo;
  late ReturnsRepository returnsRepo;

  setUp(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    clock = FixedClock(DateTime.utc(2026, 12, 20, 11, 0));
    db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    shopRepo = ShopRepository(
      db: db,
      pinHasher: PinHasher(iterations: 100),
    );
    await shopRepo.saveInitialSetup(
      name: 'Sharma Kirana',
      language: 'hi',
      pin: '1234',
    );
    productRepo = ProductRepository(db: db, clock: clock);
    purchaseRepo = PurchaseRepository(db: db, clock: clock);
    batchRepo = BatchRepository(db: db, clock: clock);
    billRepo = BillRepository(
      db: db,
      clock: clock,
      shopRepository: shopRepo,
    );
    returnsRepo = ReturnsRepository(
      db: db,
      clock: clock,
      shopRepository: shopRepo,
      billRepository: billRepo,
    );
  });

  tearDown(() async {
    await db.close();
  });

  group('Phase 159 DB: FEFO SaveBill, Override, Rollback, Cancel & Sales Return', () {
    test(
      'allocates sold qty across earliest-expiring batches in BillRepository.saveBill and restores exact batches on cancelBill',
      () async {
        final dal = await productRepo.upsertProduct(
          const ProductUpsertInput(
            name: 'Toor Dal',
            unit: ProductUnit.kg,
            pricePaise: 15000,
            costPaise: 12000,
            stockQty: 1000, // OPENING-UNBATCHED (null expiry -> last)
          ),
        );
        final supplier = await purchaseRepo.upsertSupplier(
          const SupplierUpsertInput(name: 'Agro Traders'),
        );

        await purchaseRepo.recordPurchase(
          PurchaseInput(
            productId: dal.id,
            supplierId: supplier.id,
            qty: 1000,
            costPaise: 12500,
            mrpPaise: 15000,
            batchNo: 'DAL-APR',
            expiryDate: '2027-04-01',
          ),
        );
        clock.current = clock.current.add(const Duration(minutes: 2));
        await purchaseRepo.recordPurchase(
          PurchaseInput(
            productId: dal.id,
            supplierId: supplier.id,
            qty: 500,
            costPaise: 12200,
            mrpPaise: 15000,
            batchNo: 'DAL-FEB',
            expiryDate: '2027-02-01',
          ),
        );

        // Sell 1,200g across 2 lines in the same cart (700g + 500g):
        // Expect 500g from DAL-FEB + 700g from DAL-APR, leaving OPENING-UNBATCHED untouched.
        final saved = await billRepo.saveBill(
          CheckoutDraft(
            lines: <CartLine>[
              CartLine(
                productId: dal.id,
                nameSnapshot: 'Toor Dal',
                unit: ProductUnit.kg,
                unitPricePaise: 15000,
                qty: 700,
              ),
              CartLine(
                productId: dal.id,
                nameSnapshot: 'Toor Dal',
                unit: ProductUnit.kg,
                unitPricePaise: 15000,
                qty: 500,
              ),
            ],
            discountPaise: 0,
            cashPaise: 18000,
            upiPaise: 0,
            khataPaise: 0,
          ),
        );

        final afterSale = await batchRepo.listBatchesForProduct(dal.id);
        expect(afterSale[0].batchNo, 'DAL-FEB');
        expect(afterSale[0].qtyRemaining, 0);
        expect(afterSale[1].batchNo, 'DAL-APR');
        expect(afterSale[1].qtyRemaining, 300);
        expect(afterSale[2].batchNo, ProductBatches.openingUnbatchedBatchNo);
        expect(afterSale[2].qtyRemaining, 1000);
        expect(
          (await batchRepo.verifyProductConservation(dal.id)).isConserved,
          isTrue,
        );

        // Verify batch_allocations recorded exact negative sale rows linked to billId.
        final allocs = await batchRepo.listAllocationsForProduct(dal.id);
        final saleAllocs =
            allocs.where((a) => a.allocationType == 'sale').toList();
        expect(saleAllocs, hasLength(3));
        expect(saleAllocs.every((a) => a.billId == saved.bill.id), isTrue);

        // Cancel bill with valid PIN -> exact per-batch restoration!
        clock.current = clock.current.add(const Duration(minutes: 10));
        await billRepo.cancelBill(billId: saved.bill.id, pin: '1234');

        final afterCancel = await batchRepo.listBatchesForProduct(dal.id);
        expect(afterCancel[0].batchNo, 'DAL-FEB');
        expect(afterCancel[0].qtyRemaining, 500);
        expect(afterCancel[1].batchNo, 'DAL-APR');
        expect(afterCancel[1].qtyRemaining, 1000);
        expect(afterCancel[2].batchNo, ProductBatches.openingUnbatchedBatchNo);
        expect(afterCancel[2].qtyRemaining, 1000);
        expect(
          (await batchRepo.verifyProductConservation(dal.id)).isConserved,
          isTrue,
        );
      },
    );

    test(
      'supports explicit checkout overrideBatchId, rolls back batch deductions on mid-save error, and restores exact batches across partial sales returns',
      () async {
        final oil = await productRepo.upsertProduct(
          const ProductUpsertInput(
            name: 'Mustard Oil',
            unit: ProductUnit.litre,
            pricePaise: 18000,
            costPaise: 15000,
            stockQty: 0,
          ),
        );
        await purchaseRepo.recordPurchase(
          PurchaseInput(
            productId: oil.id,
            qty: 1000,
            costPaise: 14500,
            mrpPaise: 18000,
            batchNo: 'OIL-EARLY',
            expiryDate: '2027-01-20',
          ),
        );
        await purchaseRepo.recordPurchase(
          PurchaseInput(
            productId: oil.id,
            qty: 1000,
            costPaise: 15000,
            mrpPaise: 18500,
            batchNo: 'OIL-LATE',
            expiryDate: '2027-08-20',
          ),
        );

        final lots = await batchRepo.listBatchesForProduct(oil.id);
        final lateLot = lots.singleWhere((b) => b.batchNo == 'OIL-LATE');

        // 1. Mid-save crash rolls back all batch_allocations & qty_remaining atomically.
        await expectLater(
          billRepo.saveBill(
            CheckoutDraft(
              lines: <CartLine>[
                CartLine(
                  productId: oil.id,
                  nameSnapshot: 'Mustard Oil',
                  unit: ProductUnit.litre,
                  unitPricePaise: 18000,
                  qty: 1200,
                  overrideBatchId: lateLot.id,
                ),
              ],
              discountPaise: 0,
              cashPaise: 21600,
              upiPaise: 0,
              khataPaise: 0,
            ),
            onBeforeCommit: (_) async {
              throw const StorageFailure('Simulated power loss before commit');
            },
          ),
          throwsA(isA<StorageFailure>()),
        );

        final postCrashLots = await batchRepo.listBatchesForProduct(oil.id);
        expect(postCrashLots[0].qtyRemaining, 1000);
        expect(postCrashLots[1].qtyRemaining, 1000);
        expect(
          (await batchRepo.listAllocationsForProduct(oil.id))
              .where((a) => a.allocationType == 'sale'),
          isEmpty,
        );

        // 2. Commit with explicit override on OIL-LATE for 1,200 ml -> 1,000 ml OIL-LATE + 200 ml OIL-EARLY.
        final saved = await billRepo.saveBill(
          CheckoutDraft(
            lines: <CartLine>[
              CartLine(
                productId: oil.id,
                nameSnapshot: 'Mustard Oil',
                unit: ProductUnit.litre,
                unitPricePaise: 18000,
                qty: 1200,
                overrideBatchId: lateLot.id,
              ),
            ],
            discountPaise: 0,
            cashPaise: 21600,
            upiPaise: 0,
            khataPaise: 0,
          ),
        );

        final afterOverrideSale = await batchRepo.listBatchesForProduct(oil.id);
        expect(afterOverrideSale[0].batchNo, 'OIL-EARLY');
        expect(afterOverrideSale[0].qtyRemaining, 800);
        expect(afterOverrideSale[1].batchNo, 'OIL-LATE');
        expect(afterOverrideSale[1].qtyRemaining, 0);
        expect(
          (await batchRepo.verifyProductConservation(oil.id)).isConserved,
          isTrue,
        );

        // 3. Partial sales return of 500 ml -> restores in reverse deduction order (OIL-EARLY 200ml first, then OIL-LATE 300ml).
        final billItemId = saved.items.single.id;
        await returnsRepo.processReturn(
          SalesReturnDraft(
            originalBillId: saved.bill.id,
            items: <ReturnLineRequest>[
              ReturnLineRequest(
                billItemId: billItemId,
                qtyReturned: 500,
              ),
            ],
            cashRefundPaise: 9000,
            upiRefundPaise: 0,
            khataCreditPaise: 0,
            reason: 'Customer took extra bottle by mistake',
          ),
          pin: '1234',
        );

        final afterPartialReturn = await batchRepo.listBatchesForProduct(oil.id);
        expect(afterPartialReturn[0].batchNo, 'OIL-EARLY');
        expect(afterPartialReturn[0].qtyRemaining, 1000);
        expect(afterPartialReturn[1].batchNo, 'OIL-LATE');
        expect(afterPartialReturn[1].qtyRemaining, 300);
        expect(
          (await batchRepo.verifyProductConservation(oil.id)).isConserved,
          isTrue,
        );
      },
    );

    test(
      'handles oversold checkout deficit and legacy pre-v19 bill cancellation/return with 100% batch conservation',
      () async {
        // Oversold counter sale: product has 2 pcs in stock, sells 5 pcs -> 2 from batch + 3 in OPENING-DEFICIT.
        final soap = await productRepo.upsertProduct(
          const ProductUpsertInput(
            name: 'Bath Soap',
            unit: ProductUnit.piece,
            pricePaise: 3500,
            costPaise: 2800,
            stockQty: 2,
          ),
        );
        final oversellBill = await billRepo.saveBill(
          CheckoutDraft(
            lines: <CartLine>[
              CartLine(
                productId: soap.id,
                nameSnapshot: 'Bath Soap',
                unit: ProductUnit.piece,
                unitPricePaise: 3500,
                qty: 5,
              ),
            ],
            discountPaise: 0,
            cashPaise: 17500,
            upiPaise: 0,
            khataPaise: 0,
          ),
        );
        var check = await batchRepo.verifyProductConservation(soap.id);
        expect(check.productStockQty, -3);
        expect(check.batchRemainingSum, -3);
        expect(check.isConserved, isTrue);

        // Cancel oversold bill -> restores both positive batch (2) and reverses deficit (0).
        await billRepo.cancelBill(billId: oversellBill.bill.id, pin: '1234');
        check = await batchRepo.verifyProductConservation(soap.id);
        expect(check.productStockQty, 2);
        expect(check.batchRemainingSum, 2);
        expect(check.isConserved, isTrue);

        // Legacy pre-v19 bill cancellation/return after v18 -> v19 upgrade.
        final tempDir =
            await Directory.systemTemp.createTemp('billbench_p159_legacy_');
        addTearDown(() async {
          if (tempDir.existsSync()) {
            await tempDir.delete(recursive: true);
          }
        });
        final dbFile = File(p.join(tempDir.path, 'legacy_v18_bill.sqlite'));
        final v18 = _PreV19Db(NativeDatabase(dbFile));
        try {
          final pinHash = await PinHasher(iterations: 100).hash('1234');
          await v18.customInsert(
            'INSERT INTO shop (id, name, language, pin_hash) '
            "VALUES (1, 'Legacy Store', 'en', '$pinHash');",
          );
          await v18.customInsert(
            'INSERT INTO products (id, name, unit, price_paise, cost_paise, stock_qty, active) '
            "VALUES (1, 'Sugar', 'kg', 4400, 3800, 8000, 1);",
          );
          await v18.customInsert(
            'INSERT INTO bills (id, bill_no, created_at, subtotal_paise, discount_paise, total_paise, status) '
            "VALUES (1, 'BB-1001', '2026-12-01T10:00:00Z', 8800, 0, 8800, 'final');",
          );
          await v18.customInsert(
            'INSERT INTO bill_items (id, bill_id, product_id, name_snapshot, qty, unit_price_paise, line_total_paise) '
            "VALUES (1, 1, 1, 'Sugar', 2000, 4400, 8800);",
          );
        } finally {
          await v18.close();
        }

        final upgraded = AppDatabase(NativeDatabase(dbFile));
        try {
          final uShopRepo = ShopRepository(
            db: upgraded,
            pinHasher: PinHasher(iterations: 100),
          );
          final uBillRepo = BillRepository(
            db: upgraded,
            clock: clock,
            shopRepository: uShopRepo,
          );
          final uBatchRepo = BatchRepository(db: upgraded, clock: clock);

          // Before cancel: 8,000g conserved in OPENING-UNBATCHED.
          expect(
            (await uBatchRepo.verifyProductConservation(1)).productStockQty,
            8000,
          );
          expect(
            (await uBatchRepo.verifyProductConservation(1)).isConserved,
            isTrue,
          );

          // Cancel legacy v18 bill (has zero batch_allocations sale rows) -> fallback restores 2,000g!
          await uBillRepo.cancelBill(billId: 1, pin: '1234');
          final postCancel = await uBatchRepo.verifyProductConservation(1);
          expect(postCancel.productStockQty, 10000);
          expect(postCancel.batchRemainingSum, 10000);
          expect(postCancel.isConserved, isTrue);
        } finally {
          await upgraded.close();
        }
      },
    );
  });
}
