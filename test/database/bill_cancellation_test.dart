// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/bill_repository.dart';
import 'package:billbench/data/repositories/customer_repository.dart';
import 'package:billbench/data/repositories/label_repository.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/domain/pricing/bill_calculator.dart';
import 'package:billbench/services/security/pin_hasher.dart';
import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late ShopRepository shopRepo;
  late ProductRepository productRepo;
  late LabelRepository labelRepo;
  late CustomerRepository customerRepo;
  late BillRepository billRepo;

  setUp(() async {
    db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    final clock = FixedClock(DateTime.utc(2026, 12, 10, 18, 0));
    shopRepo = ShopRepository(
      db: db,
      pinHasher: PinHasher(iterations: 1000),
    );
    await shopRepo.saveInitialSetup(
      name: 'Sharma Kirana',
      language: 'en',
      pin: '1234',
    );
    productRepo = ProductRepository(db: db);
    labelRepo = LabelRepository(db: db, clock: clock);
    customerRepo = CustomerRepository(db: db);
    billRepo = BillRepository(
      db: db,
      clock: clock,
      shopRepository: shopRepo,
    );
  });

  tearDown(() async {
    await db.close();
  });

  test(
    'T10: cancelBill rejects wrong PIN, reverses stock/khata/SL locks atomically on valid PIN, and blocks double-cancel',
    () async {
      final sugar = await productRepo.upsertProduct(
        const ProductUpsertInput(
          name: 'Sugar',
          unit: ProductUnit.kg,
          pricePaise: 4400,
          stockQty: 5000,
        ),
      );
      final soap = await productRepo.upsertProduct(
        const ProductUpsertInput(
          name: 'Soap Lux',
          unit: ProductUnit.piece,
          pricePaise: 3000,
          stockQty: 10,
        ),
      );
      final slPack = (await labelRepo.createBatchLabels(
        productId: sugar.id,
        qty: 750,
        pricePaise: 3300,
        copyCount: 1,
      ))
          .single;
      final customer = await customerRepo.createCustomer(name: 'Ramesh Verma');

      // Subtotal 9300, Discount 300 -> Total 9000 (Cash 2000 + UPI 4000 + Khata 3000)
      final saved = await billRepo.saveBill(
        CheckoutDraft(
          lines: <CartLine>[
            CartLine(
              productId: sugar.id,
              nameSnapshot: sugar.name,
              unit: ProductUnit.kg,
              unitPricePaise: sugar.pricePaise,
              qty: slPack.qty,
              labelId: slPack.id,
              lockedLineTotalPaise: slPack.pricePaise,
            ),
            CartLine(
              productId: soap.id,
              nameSnapshot: soap.name,
              unit: ProductUnit.piece,
              unitPricePaise: soap.pricePaise,
              qty: 2,
            ),
          ],
          discountPaise: 300,
          cashPaise: 2000,
          upiPaise: 4000,
          khataPaise: 3000,
          customerId: customer.id,
        ),
      );

      // Wrong PIN rejects cleanly without altering bill, stock, label, or Khata.
      await expectLater(
        billRepo.cancelBill(billId: saved.bill.id, pin: '9999'),
        throwsA(isA<AuthFailure>()),
      );
      expect((await billRepo.getBillDetail(saved.bill.id))?.isCancelled, isFalse);
      expect((await productRepo.getById(sugar.id))?.stockQty, 4250);
      expect(
        (await customerRepo.listCustomersWithBalance()).single.balancePaise,
        3000,
      );

      // Valid PIN cancels bill atomically (`T10`).
      final summary = await billRepo.cancelBill(
        billId: saved.bill.id,
        pin: '1234',
      );

      expect(summary.billNo, 'BB-1001');
      expect(summary.cashRefundPaise, 2000);
      expect(summary.upiRefundPaise, 4000);
      expect(summary.khataReversedPaise, 3000);
      expect(summary.restoredItems.length, 2);

      final reloaded = await billRepo.getBillDetail(saved.bill.id);
      expect(reloaded?.isCancelled, isTrue);

      // Stock & audit movements restored.
      expect((await productRepo.getById(sugar.id))?.stockQty, 5000);
      expect((await productRepo.getById(soap.id))?.stockQty, 10);
      final cancelMovements = (await db.select(db.stockMovements).get())
          .where((StockMovementRow m) => m.reason == 'cancel')
          .toList();
      expect(cancelMovements.length, 2);

      // Khata net balance reversed back to ₹0 via offsetting negative ledger entry.
      expect(
        (await customerRepo.listCustomersWithBalance()).single.balancePaise,
        0,
      );
      final ledgerRows = await db.select(db.khataEntries).get();
      expect(ledgerRows.map((KhataEntryRow r) => r.amountPaise), <int>[3000, -3000]);

      // Weighed SL label unlocked and reusable on a new bill.
      expect((await labelRepo.getByCode(slPack.code))?.soldBillId, isNull);
      final rebilled = await billRepo.saveBill(
        CheckoutDraft(
          lines: <CartLine>[
            CartLine(
              productId: sugar.id,
              nameSnapshot: sugar.name,
              unit: ProductUnit.kg,
              unitPricePaise: sugar.pricePaise,
              qty: slPack.qty,
              labelId: slPack.id,
              lockedLineTotalPaise: slPack.pricePaise,
            ),
          ],
          discountPaise: 0,
          cashPaise: 3300,
          upiPaise: 0,
          khataPaise: 0,
        ),
      );
      expect(rebilled.bill.billNo, 'BB-1002');

      // Double-cancellation is rejected cleanly.
      await expectLater(
        billRepo.cancelBill(billId: saved.bill.id, pin: '1234'),
        throwsA(isA<ValidationFailure>()),
      );
    },
  );

  test(
    'cancelBill rolls back 100% cleanly on mid-transaction failure',
    () async {
      final soap = await productRepo.upsertProduct(
        const ProductUpsertInput(
          name: 'Soap',
          unit: ProductUnit.piece,
          pricePaise: 2500,
          stockQty: 5,
        ),
      );
      final customer = await customerRepo.createCustomer(name: 'Mohan');
      final saved = await billRepo.saveBill(
        CheckoutDraft(
          lines: <CartLine>[
            CartLine(
              productId: soap.id,
              nameSnapshot: soap.name,
              unit: ProductUnit.piece,
              unitPricePaise: 2500,
              qty: 2,
            ),
          ],
          discountPaise: 0,
          cashPaise: 2000,
          upiPaise: 0,
          khataPaise: 3000,
          customerId: customer.id,
        ),
      );

      await expectLater(
        billRepo.cancelBill(
          billId: saved.bill.id,
          pin: '1234',
          onBeforeCommit: (int _) async {
            throw StateError('Simulated power failure during cancel');
          },
        ),
        throwsA(isA<StateError>()),
      );

      expect((await billRepo.getBillDetail(saved.bill.id))?.isCancelled, isFalse);
      expect((await productRepo.getById(soap.id))?.stockQty, 3);
      expect(
        (await customerRepo.listCustomersWithBalance()).single.balancePaise,
        3000,
      );
    },
  );
}
