// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/bill_repository.dart';
import 'package:billbench/data/repositories/closing_repository.dart';
import 'package:billbench/data/repositories/customer_repository.dart';
import 'package:billbench/data/repositories/khata_repository.dart';
import 'package:billbench/data/repositories/product_repository.dart';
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
  late ClosingRepository closingRepo;

  setUp(() async {
    db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    clock = FixedClock(DateTime(2026, 12, 10, 20, 0));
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
    closingRepo = ClosingRepository(db: db, clock: clock);
  });

  tearDown(() async {
    await db.close();
  });

  test(
    'U3: computes expected cash from cash sales + cash khata repayments minus cash out, excluding cancelled/UPI, and upserts cleanly',
    () async {
      final salt = await productRepo.upsertProduct(
        const ProductUpsertInput(
          name: 'Salt',
          unit: ProductUnit.piece,
          pricePaise: 2800,
          stockQty: 500,
        ),
      );
      final customer = await customerRepo.createCustomer(name: 'Ramesh');

      // Yesterday closing -> suggested opening for today = ₹500.00 (50000 paise).
      await closingRepo.saveDailyClosing(
        businessDate: '2026-12-09',
        openingCashPaise: 30000,
        cashOutPaise: 0,
        countedCashPaise: 50000,
        note: 'Yesterday drawer count',
      );

      // Finalized bill today: ₹56.00 (₹28.00 Cash + ₹28.00 UPI)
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
          cashPaise: 2800,
          upiPaise: 2800,
          khataPaise: 0,
        ),
      );

      // Cancelled cash bill today (₹140.00) -> MUST NOT enter expected cash.
      final cancelled = await billRepo.saveBill(
        CheckoutDraft(
          lines: <CartLine>[
            CartLine(
              productId: salt.id,
              nameSnapshot: salt.name,
              unit: ProductUnit.piece,
              unitPricePaise: 2800,
              qty: 5,
            ),
          ],
          discountPaise: 0,
          cashPaise: 14000,
          upiPaise: 0,
          khataPaise: 0,
        ),
      );
      await billRepo.cancelBill(billId: cancelled.bill.id, pin: '1234');

      // Khata bill + Cash repayment ₹30.00 + UPI repayment ₹20.00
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
          cashPaise: 0,
          upiPaise: 0,
          khataPaise: 5600,
          customerId: customer.id,
        ),
      );
      await khataRepo.recordRepayment(
        customerId: customer.id,
        amountPaise: 3000,
        method: 'cash',
      );
      await khataRepo.recordRepayment(
        customerId: customer.id,
        amountPaise: 2000,
        method: 'upi',
      );

      final preview = await closingRepo.getPreview('2026-12-10');
      expect(preview.cashSalesReceivedPaise, 2800);
      expect(preview.cashKhataRepaymentsPaise, 3000);
      expect(preview.totalCashReceivedPaise, 5800);
      expect(preview.suggestedOpeningCashPaise, 50000);
      expect(
        preview.computeExpectedCashPaise(
          openingCashPaise: 50000,
          cashOutPaise: 1500,
        ),
        54300, // 500.00 + 28.00 + 30.00 - 15.00 = 543.00
      );

      final saved1 = await closingRepo.saveDailyClosing(
        businessDate: '2026-12-10',
        openingCashPaise: 50000,
        cashOutPaise: 1500,
        countedCashPaise: 54000,
        note: 'First count',
      );
      expect(saved1.expectedCashPaise, 54300);
      expect(saved1.countedCashPaise, 54000);

      // Re-saving same business_date updates cleanly (unique constraint enforced).
      final saved2 = await closingRepo.saveDailyClosing(
        businessDate: '2026-12-10',
        openingCashPaise: 50000,
        cashOutPaise: 1500,
        countedCashPaise: 54300,
        note: 'Recounted matched',
      );
      expect(saved2.id, saved1.id);
      expect(saved2.countedCashPaise, 54300);
      expect(saved2.note, 'Recounted matched');
    },
  );

  test('rejects invalid dates and negative cash inputs', () async {
    await expectLater(
      closingRepo.getPreview('2026-02-30'),
      throwsA(isA<ValidationFailure>()),
    );
    await expectLater(
      closingRepo.saveDailyClosing(
        businessDate: '2026-12-10',
        openingCashPaise: -100,
        cashOutPaise: 0,
        countedCashPaise: 0,
      ),
      throwsA(isA<ValidationFailure>()),
    );
    await expectLater(
      closingRepo.saveDailyClosing(
        businessDate: '2026-12-10',
        openingCashPaise: 0,
        cashOutPaise: -1,
        countedCashPaise: 0,
      ),
      throwsA(isA<ValidationFailure>()),
    );
  });
}
