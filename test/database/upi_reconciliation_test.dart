// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/database/tables/upi_reconcile_tables.dart';
import 'package:billbench/data/repositories/bill_repository.dart';
import 'package:billbench/data/repositories/customer_repository.dart';
import 'package:billbench/data/repositories/khata_repository.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/data/repositories/reports_repository.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/data/repositories/upi_reconciliation_repository.dart';
import 'package:billbench/domain/pricing/bill_calculator.dart';
import 'package:billbench/services/security/pin_hasher.dart';
import 'package:drift/drift.dart' show DatabaseConnection, Variable;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late FixedClock clock;
  late ProductRepository productRepo;
  late CustomerRepository customerRepo;
  late ShopRepository shopRepo;
  late BillRepository billRepo;
  late KhataRepository khataRepo;
  late UpiReconciliationRepository reconcileRepo;

  setUp(() async {
    db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    clock = FixedClock(DateTime.utc(2026, 12, 31, 11, 0));
    shopRepo = ShopRepository(
      db: db,
      pinHasher: PinHasher(iterations: 100),
    );
    await shopRepo.saveInitialSetup(
      name: 'Gupta Kirana',
      language: 'en',
      pin: '1234',
    );
    productRepo = ProductRepository(db: db, clock: clock);
    customerRepo = CustomerRepository(db: db);
    billRepo = BillRepository(db: db, clock: clock, shopRepository: shopRepo);
    khataRepo = KhataRepository(db: db, clock: clock);
    reconcileRepo = UpiReconciliationRepository(db: db, clock: clock);
  });

  tearDown(() async {
    await db.close();
  });

  Future<int> queryActivePaymentsUpiSum(ReportDateRange range) async {
    final row = await db.customSelect(
      'SELECT COALESCE(SUM(p.amount_paise), 0) AS total_upi_paise '
      'FROM payments p '
      'LEFT JOIN bills b ON b.id = p.bill_id '
      "WHERE p.method = 'upi' "
      "AND (b.id IS NULL OR b.status = 'final') "
      'AND p.paid_at >= ? AND p.paid_at < ?;',
      variables: <Variable<Object>>[
        Variable.withString(range.startPrefix),
        Variable.withString(range.endExclusivePrefix),
      ],
    ).getSingle();
    return row.read<int>('total_upi_paise');
  }

  test(
    'Phase 168: captures optional 12-digit UTRs, enforces uniqueness, and balances matched vs unsettled paise exactly against payments across checkout, khata repayments, and cancellations',
    () async {
      final atta = await productRepo.upsertProduct(
        const ProductUpsertInput(
          name: 'Atta 5kg',
          unit: ProductUnit.piece,
          pricePaise: 25000, // ₹250.00
          stockQty: 20,
        ),
      );
      final soap = await productRepo.upsertProduct(
        const ProductUpsertInput(
          name: 'Soap',
          unit: ProductUnit.piece,
          pricePaise: 5000, // ₹50.00
          stockQty: 30,
        ),
      );
      final customer = await customerRepo.createCustomer(
        name: 'Verma Ji',
        phone: '9876501234',
        creditLimitPaise: 100000,
      );

      // Bill 1: Pure UPI ₹250.00 with 12-digit UTR captured at checkout.
      final bill1 = await billRepo.saveBill(
        CheckoutDraft(
          lines: <CartLine>[
            CartLine(
              productId: atta.id,
              nameSnapshot: atta.name,
              unit: ProductUnit.piece,
              qty: 1,
              unitPricePaise: atta.pricePaise,
            ),
          ],
          discountPaise: 0,
          cashPaise: 0,
          upiPaise: 25000,
          khataPaise: 0,
          upiUtr: '4321 9876 5432',
          upiPayerApp: 'GPay',
        ),
      );
      expect(bill1.upiUtr, '432198765432');

      // Bill 2: Split Cash ₹100 + UPI ₹150 without UTR (rapid checkout).
      final bill2 = await billRepo.saveBill(
        CheckoutDraft(
          lines: <CartLine>[
            CartLine(
              productId: atta.id,
              nameSnapshot: atta.name,
              unit: ProductUnit.piece,
              qty: 1,
              unitPricePaise: atta.pricePaise,
            ),
          ],
          discountPaise: 0,
          cashPaise: 10000,
          upiPaise: 15000,
          khataPaise: 0,
        ),
      );
      expect(bill2.upiUtr, isNull);

      // Bill 3: Khata bill ₹50, repaid via UPI with 12-digit UTR.
      await billRepo.saveBill(
        CheckoutDraft(
          lines: <CartLine>[
            CartLine(
              productId: soap.id,
              nameSnapshot: soap.name,
              unit: ProductUnit.piece,
              qty: 1,
              unitPricePaise: soap.pricePaise,
            ),
          ],
          discountPaise: 0,
          cashPaise: 0,
          upiPaise: 0,
          khataPaise: 5000,
          customerId: customer.id,
        ),
      );
      await khataRepo.recordRepayment(
        customerId: customer.id,
        amountPaise: 5000,
        method: 'upi',
        upiUtr: '998877665544',
      );

      // Bill 4: ₹50 UPI bill later cancelled -> must be excluded from active settlement book.
      final cancelledBill = await billRepo.saveBill(
        CheckoutDraft(
          lines: <CartLine>[
            CartLine(
              productId: soap.id,
              nameSnapshot: soap.name,
              unit: ProductUnit.piece,
              qty: 1,
              unitPricePaise: soap.pricePaise,
            ),
          ],
          discountPaise: 0,
          cashPaise: 0,
          upiPaise: 5000,
          khataPaise: 0,
        ),
      );
      await billRepo.cancelBill(billId: cancelledBill.bill.id, pin: '1234');

      // Duplicate UTR must be rejected cleanly.
      await expectLater(
        billRepo.saveBill(
          CheckoutDraft(
            lines: <CartLine>[
              CartLine(
                productId: soap.id,
                nameSnapshot: soap.name,
                unit: ProductUnit.piece,
                qty: 1,
                unitPricePaise: soap.pricePaise,
              ),
            ],
            discountPaise: 0,
            cashPaise: 0,
            upiPaise: 5000,
            khataPaise: 0,
            upiUtr: '432198765432',
          ),
        ),
        throwsA(isA<ValidationFailure>()),
      );

      final range = ReportDateRange(
        startDate: DateTime.utc(2026, 12, 31),
        endDateInclusive: DateTime.utc(2026, 12, 31),
      );

      // Verify initial unsettled state against raw `payments` SQL sum (₹250 + ₹150 + ₹50 = ₹450).
      final paymentsSumInitial = await queryActivePaymentsUpiSum(range);
      expect(paymentsSumInitial, 45000);

      var summary = await reconcileRepo.loadReconciliation(range);
      expect(summary.totalUpiPaymentsPaise, paymentsSumInitial);
      expect(summary.matchedPaise, 0);
      expect(summary.unsettledPaise, 45000);
      expect(summary.disputedPaise, 0);
      expect(summary.conservationVariancePaise, 0);
      expect(summary.totalCount, 3);
      expect(summary.withUtrCount, 2);
      expect(summary.missingUtrCount, 1);

      // Record Bank Entry #1 matching Bill 1 automatically via 12-digit UTR (₹250.00).
      final s1 = await reconcileRepo.recordBankSettlement(
        settlementDate: '2026-12-31',
        amountPaise: 25000,
        bankUtr: '432198765432',
        bankName: 'HDFC Bank',
      );
      expect(s1.autoMatchedCount, 1);

      summary = await reconcileRepo.loadReconciliation(range);
      expect(summary.totalUpiPaymentsPaise, await queryActivePaymentsUpiSum(range));
      expect(summary.matchedPaise, 25000);
      expect(summary.unsettledPaise, 20000);
      expect(summary.matchedPaise + summary.unsettledPaise, 45000);
      expect(summary.conservationVariancePaise, 0);

      // Assign missing UTR to Bill 2 receipt and import bulk PSP settlement (₹200.00)
      // covering Bill 2 (₹150.00) + Khata repayment (₹50.00).
      final bill2Payment = bill2.payments.singleWhere((PaymentRow p) => p.method == 'upi');
      await reconcileRepo.upsertPaymentUtr(
        paymentId: bill2Payment.id,
        utrCode: '554433221100',
        payerApp: 'PhonePe',
      );

      final s2 = await reconcileRepo.recordBankSettlement(
        settlementDate: '2026-12-31',
        amountPaise: 20000,
        bankName: 'PhonePe Business Batch',
        source: BankSettlementSource.pspBatch,
        autoMatchByUtr: false,
      );

      final remainingUnsettledIds = summary.receipts
          .where((UpiReceiptRecord r) => r.paymentId != bill1.payments.first.id)
          .map((UpiReceiptRecord r) => r.paymentId)
          .toList();
      expect(remainingUnsettledIds, hasLength(2));

      final batchMatched = await reconcileRepo.matchPaymentsToSettlement(
        settlementEntryId: s2.settlement.id,
        paymentIds: remainingUnsettledIds,
      );
      expect(batchMatched, 2);

      // Over-allocation check: allocating bill1 onto s2 (which has 0 free) must fail.
      await expectLater(
        reconcileRepo.matchPaymentsToSettlement(
          settlementEntryId: s2.settlement.id,
          paymentIds: <int>[bill1.payments.first.id],
        ),
        throwsA(isA<ValidationFailure>()),
      );

      summary = await reconcileRepo.loadReconciliation(range);
      expect(summary.totalUpiPaymentsPaise, 45000);
      expect(summary.matchedPaise, 45000);
      expect(summary.unsettledPaise, 0);
      expect(summary.disputedPaise, 0);
      expect(summary.bankStatementTotalPaise, 45000);
      expect(summary.bankAllocatedPaise, 45000);
      expect(summary.bankUnallocatedPaise, 0);
      expect(summary.conservationVariancePaise, 0);
      expect(summary.statementVariancePaise, 0);
      expect(summary.isBalanced, isTrue);

      // Mark one payment disputed & delete batch settlement #2 -> parity still holds 0 variance!
      await reconcileRepo.markDisputed(
        paymentId: bill2Payment.id,
        notes: 'Check PhonePe hold',
      );
      await reconcileRepo.deleteSettlement(s2.settlement.id);

      summary = await reconcileRepo.loadReconciliation(range);
      expect(summary.totalUpiPaymentsPaise, 45000);
      expect(summary.matchedPaise, 25000); // s1 still matched
      expect(
        summary.matchedPaise + summary.unsettledPaise + summary.disputedPaise,
        45000,
      );
      expect(summary.conservationVariancePaise, 0);
    },
  );
}
