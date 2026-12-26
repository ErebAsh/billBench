// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/bill_repository.dart';
import 'package:billbench/data/repositories/customer_repository.dart';
import 'package:billbench/data/repositories/khata_repository.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/domain/pricing/bill_calculator.dart';
import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late ProductRepository productRepo;
  late CustomerRepository customerRepo;
  late BillRepository billRepo;
  late KhataRepository khataRepo;

  setUp(() {
    db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    final clock = FixedClock(DateTime.utc(2026, 12, 10, 12, 0));
    productRepo = ProductRepository(db: db);
    customerRepo = CustomerRepository(db: db);
    billRepo = BillRepository(db: db, clock: clock);
    khataRepo = KhataRepository(db: db, clock: clock);
  });

  tearDown(() async {
    await db.close();
  });

  test(
    'F12, T6, U4, U6 & T18: itemized ledger matches bill items, repayments reduce due, and PII erases cleanly once settled',
    () async {
      final sugar = await productRepo.upsertProduct(
        const ProductUpsertInput(
          name: 'Sugar',
          unit: ProductUnit.kg,
          pricePaise: 4400,
        ),
      );
      final soap = await productRepo.upsertProduct(
        const ProductUpsertInput(
          name: 'Soap Lux',
          unit: ProductUnit.piece,
          pricePaise: 3000,
        ),
      );
      final customer = await customerRepo.createCustomer(
        name: 'Ramesh Verma',
        phone: '9876543210',
        creditLimitPaise: 100000,
      );

      // Bill 1: ₹93.00 total -> ₹33.00 paid Cash, ₹60.00 to Khata (`T6`).
      await billRepo.saveBill(
        CheckoutDraft(
          lines: <CartLine>[
            CartLine(
              productId: sugar.id,
              nameSnapshot: sugar.name,
              unit: ProductUnit.kg,
              unitPricePaise: sugar.pricePaise,
              qty: 750,
            ),
            CartLine(
              productId: soap.id,
              nameSnapshot: soap.name,
              unit: ProductUnit.piece,
              unitPricePaise: soap.pricePaise,
              qty: 2,
            ),
          ],
          discountPaise: 0,
          cashPaise: 3300,
          upiPaise: 0,
          khataPaise: 6000,
          customerId: customer.id,
        ),
      );

      // Partial Cash repayment of ₹25.00 (`F12`).
      await khataRepo.recordRepayment(
        customerId: customer.id,
        amountPaise: 2500,
        method: 'cash',
      );

      final ledger = await khataRepo.getCustomerLedger(customer.id);
      expect(ledger, isNotNull);
      expect(ledger!.balancePaise, 3500); // ₹60.00 - ₹25.00 = ₹35.00
      expect(ledger.entries.length, 2);

      final creditEntry =
          ledger.entries.firstWhere((KhataLedgerEntryDetail e) => e.isCredit);
      expect(creditEntry.billNo, 'BB-1001');
      expect(creditEntry.billItems.length, 2);
      expect(creditEntry.billItems.first.nameSnapshot, 'Sugar');
      expect(creditEntry.billItems.last.nameSnapshot, 'Soap Lux');

      // T18 + U4: itemized slip contains bill items, repayment, net due, and NPCI UPI reminder link.
      final slip = KhataRepository.buildItemizedSlipText(
        ledger,
        shopName: 'Sharma Kirana',
        upiId: 'sharma.kirana@upi',
      );
      expect(slip, contains('Net Balance Due: ₹35.00'));
      expect(slip, contains('Bill #BB-1001'));
      expect(slip, contains('Sugar (750 g) ₹33.00'));
      expect(slip, contains('Soap Lux (2 pc) ₹60.00'));
      expect(slip, contains('Cash Repayment | -₹25.00'));
      expect(
        slip,
        contains(
          'upi://pay?pa=sharma.kirana%40upi&pn=Sharma%20Kirana&am=35.00&cu=INR',
        ),
      );

      // F12: Erasure fails while balance > 0.
      await expectLater(
        customerRepo.eraseSettledCustomerDetails(customer.id),
        throwsA(isA<ValidationFailure>()),
      );

      // Settle remaining ₹35.00 via UPI repayment -> net balance reaches ₹0.00.
      await khataRepo.recordRepayment(
        customerId: customer.id,
        amountPaise: 3500,
        method: 'upi',
      );
      expect((await khataRepo.getCustomerLedger(customer.id))!.balancePaise, 0);

      // F12: Now customer personal details erase cleanly while keeping ledger history intact.
      final erased =
          await customerRepo.eraseSettledCustomerDetails(customer.id);
      expect(erased.phone, isNull);
      expect(erased.creditLimitPaise, isNull);
      expect(erased.name, 'Settled Customer #${customer.id}');
      expect(
        (await khataRepo.getCustomerLedger(customer.id))!.entries.length,
        3,
      );
    },
  );
}
