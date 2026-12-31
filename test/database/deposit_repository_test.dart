// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/customer_repository.dart';
import 'package:billbench/data/repositories/deposit_repository.dart';
import 'package:billbench/data/repositories/khata_repository.dart';
import 'package:billbench/domain/inventory/deposit_ledger.dart';
import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late FixedClock clock;
  late CustomerRepository customerRepo;
  late DepositRepository depositRepo;
  late KhataRepository khataRepo;

  setUp(() {
    db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    clock = FixedClock(DateTime.utc(2026, 12, 31, 9, 0));
    customerRepo = CustomerRepository(db: db);
    depositRepo = DepositRepository(db: db, clock: clock);
    khataRepo = KhataRepository(db: db, clock: clock);
  });

  tearDown(() async {
    await db.close();
  });

  test(
    'Phase 169 DB: issues oil cans & milk bottles, handles partial returns with Khata credit/Cash refund & 1:1 exchange, and rejects over-returns',
    () async {
      final customer = await customerRepo.createCustomer(
        name: 'Patel Dairy House',
        phone: '9876543210',
      );

      // Issue 4 Oil Cans @ ₹100 (40000 paise) on Khata + 5 Milk Bottles @ ₹10 (5000 paise) via Cash.
      await depositRepo.issueContainerDeposit(
        customerId: customer.id,
        containerType: ContainerType.oilCan,
        qty: 4,
        settlementMethod: DepositSettlementMethod.khata,
      );
      await depositRepo.issueContainerDeposit(
        customerId: customer.id,
        containerType: ContainerType.milkBottle,
        qty: 5,
        settlementMethod: DepositSettlementMethod.cash,
      );

      var khata = await khataRepo.getCustomerLedger(customer.id);
      expect(khata?.balancePaise, 40000);

      // Partial return: return 2 of 4 oil cans credited back to Khata (-₹200.00).
      final retOil = await depositRepo.returnContainersAndRefund(
        customerId: customer.id,
        containerType: ContainerType.oilCan,
        containerLabel: ContainerType.oilCan.displayLabel,
        returnQty: 2,
        refundMethod: DepositSettlementMethod.khata,
      );
      expect(retOil.quote.refundPaise, 20000);
      expect(retOil.quote.remainingQty, 2);

      khata = await khataRepo.getCustomerLedger(customer.id);
      expect(khata?.balancePaise, 20000);

      // 1:1 exchange of 3 milk bottles keeps remaining qty = 5, liability = ₹50.
      await depositRepo.recordContainerExchange(
        customerId: customer.id,
        containerType: ContainerType.milkBottle,
        containerLabel: ContainerType.milkBottle.displayLabel,
        exchangeQty: 3,
      );

      // Over-return check: returning 6 milk bottles (only 5 held) fails atomically.
      await expectLater(
        depositRepo.returnContainersAndRefund(
          customerId: customer.id,
          containerType: ContainerType.milkBottle,
          containerLabel: ContainerType.milkBottle.displayLabel,
          returnQty: 6,
          refundMethod: DepositSettlementMethod.cash,
        ),
        throwsA(isA<ValidationFailure>()),
      );

      final summary = await depositRepo.getCustomerDeposits(customer.id);
      expect(summary.isBalanced, isTrue);
      expect(summary.totalOutstandingQty, 7); // 2 oil cans + 5 milk bottles
      expect(summary.totalOutstandingLiabilityPaise, 25000);
      expect(summary.totalExchangedQty, 3);
      expect(summary.reconciliationVariancePaise, 0);
    },
  );
}
