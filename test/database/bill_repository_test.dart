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
import 'package:billbench/domain/pricing/bill_calculator.dart';
import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late ProductRepository productRepo;
  late LabelRepository labelRepo;
  late CustomerRepository customerRepo;
  late BillRepository billRepo;

  setUp(() {
    db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    final fixedClock = FixedClock(DateTime.utc(2026, 12, 10, 14, 30));
    productRepo = ProductRepository(db: db);
    labelRepo = LabelRepository(db: db, clock: fixedClock);
    customerRepo = CustomerRepository(db: db);
    billRepo = BillRepository(db: db, clock: fixedClock);
  });

  tearDown(() async {
    await db.close();
  });

  test(
    'F10, T6 & T11: saveBill persists immutable bill items, payments, khata credit, stock & SL label locks atomically',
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
      final sugarLabel = (await labelRepo.createBatchLabels(
        productId: sugar.id,
        qty: 750,
        pricePaise: 3300,
        copyCount: 1,
      ))
          .single;
      final customer = await customerRepo.createCustomer(
        name: 'Ramesh Verma',
        phone: '9876543210',
        creditLimitPaise: 100000,
      );

      // Subtotal: ₹33.00 (SL pack) + ₹60.00 (2x Soap) = ₹93.00; Discount ₹3.00 -> Total ₹90.00
      final saved = await billRepo.saveBill(
        CheckoutDraft(
          lines: <CartLine>[
            CartLine(
              productId: sugar.id,
              nameSnapshot: sugar.name,
              unit: ProductUnit.kg,
              unitPricePaise: sugar.pricePaise,
              qty: sugarLabel.qty,
              labelId: sugarLabel.id,
              lockedLineTotalPaise: sugarLabel.pricePaise,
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
          cashPaise: 3000,
          upiPaise: 2000,
          khataPaise: 4000,
          customerId: customer.id,
        ),
      );

      expect(saved.bill.billNo, 'BB-1001');
      expect(saved.bill.subtotalPaise, 9300);
      expect(saved.bill.discountPaise, 300);
      expect(saved.bill.totalPaise, 9000);
      expect(saved.bill.status, 'final');
      expect(saved.cashPaise, 3000);
      expect(saved.upiPaise, 2000);
      expect(saved.khataPaise, 4000);
      expect(saved.items.length, 2);

      // Verify SL label marked sold & stock decremented alongside stock_movements.
      final updatedLabel = await labelRepo.getByCode(sugarLabel.code);
      expect(updatedLabel?.soldBillId, saved.bill.id);
      expect((await productRepo.getById(sugar.id))?.stockQty, 4250);
      expect((await productRepo.getById(soap.id))?.stockQty, 8);

      final saleMovements = (await db.select(db.stockMovements).get())
          .where((StockMovementRow m) => m.reason == 'sale')
          .toList();
      expect(saleMovements.length, 2);
      expect(saleMovements.map((StockMovementRow m) => m.billId), everyElement(saved.bill.id));

      // Verify customer balance reflects Khata credit (₹40.00).
      final customers = await customerRepo.listCustomersWithBalance();
      expect(customers.single.balancePaise, 4000);

      // T11: Update master Sugar price afterwards -> historical bill snapshot untouched.
      await productRepo.upsertProduct(
        ProductUpsertInput(
          id: sugar.id,
          name: 'Sugar Refined',
          unit: ProductUnit.kg,
          pricePaise: 6000,
        ),
      );
      final reloaded = await billRepo.getBillDetail(saved.bill.id);
      expect(reloaded?.items.first.nameSnapshot, 'Sugar');
      expect(reloaded?.items.first.lineTotalPaise, 3300);
    },
  );

  test(
    'T6, T7 & T8: rejects invalid split totals, excess discount, or khata without customer',
    () async {
      final soap = await productRepo.upsertProduct(
        const ProductUpsertInput(
          name: 'Soap Lux',
          unit: ProductUnit.piece,
          pricePaise: 3000,
          stockQty: 5,
        ),
      );
      final line = CartLine(
        productId: soap.id,
        nameSnapshot: soap.name,
        unit: ProductUnit.piece,
        unitPricePaise: 3000,
        qty: 2,
      );

      // T7: Cash + UPI != Total
      await expectLater(
        billRepo.saveBill(
          CheckoutDraft(
            lines: <CartLine>[line],
            discountPaise: 0,
            cashPaise: 4000,
            upiPaise: 1000,
            khataPaise: 0,
          ),
        ),
        throwsA(isA<ValidationFailure>()),
      );

      // T8: Discount > Subtotal
      await expectLater(
        billRepo.saveBill(
          CheckoutDraft(
            lines: <CartLine>[line],
            discountPaise: 7000,
            cashPaise: 0,
            upiPaise: 0,
            khataPaise: 0,
          ),
        ),
        throwsA(isA<ValidationFailure>()),
      );

      // T6: Khata > 0 without customer
      await expectLater(
        billRepo.saveBill(
          CheckoutDraft(
            lines: <CartLine>[line],
            discountPaise: 0,
            cashPaise: 3000,
            upiPaise: 0,
            khataPaise: 3000,
          ),
        ),
        throwsA(isA<ValidationFailure>()),
      );

      expect(await db.select(db.bills).get(), isEmpty);
      expect((await productRepo.getById(soap.id))?.stockQty, 5);
    },
  );

  test(
    'T9: rolls back 100% of bills, items, payments, khata, stock & SL labels on mid-transaction failure',
    () async {
      final sugar = await productRepo.upsertProduct(
        const ProductUpsertInput(
          name: 'Sugar',
          unit: ProductUnit.kg,
          pricePaise: 4400,
          stockQty: 5000,
        ),
      );
      final label = (await labelRepo.createBatchLabels(
        productId: sugar.id,
        qty: 500,
        pricePaise: 2200,
        copyCount: 1,
      ))
          .single;
      final customer = await customerRepo.createCustomer(name: 'Sita Devi');

      await expectLater(
        billRepo.saveBill(
          CheckoutDraft(
            lines: <CartLine>[
              CartLine(
                productId: sugar.id,
                nameSnapshot: sugar.name,
                unit: ProductUnit.kg,
                unitPricePaise: sugar.pricePaise,
                qty: label.qty,
                labelId: label.id,
                lockedLineTotalPaise: label.pricePaise,
              ),
            ],
            discountPaise: 0,
            cashPaise: 1000,
            upiPaise: 200,
            khataPaise: 1000,
            customerId: customer.id,
          ),
          onBeforeCommit: (int _) async {
            throw StateError('Simulated power loss mid-save');
          },
        ),
        throwsA(isA<StateError>()),
      );

      expect(await db.select(db.bills).get(), isEmpty);
      expect(await db.select(db.billItems).get(), isEmpty);
      expect(await db.select(db.payments).get(), isEmpty);
      expect(await db.select(db.khataEntries).get(), isEmpty);
      final saleMovements = (await db.select(db.stockMovements).get())
          .where((StockMovementRow m) => m.reason != 'opening')
          .toList();
      expect(saleMovements, isEmpty);
      expect((await productRepo.getById(sugar.id))?.stockQty, 5000);
      expect((await labelRepo.getByCode(label.code))?.soldBillId, isNull);
    },
  );
}
