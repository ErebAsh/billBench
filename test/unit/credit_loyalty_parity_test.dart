// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/database/tables/returns_tables.dart';
import 'package:billbench/data/repositories/bill_repository.dart';
import 'package:billbench/data/repositories/customer_repository.dart';
import 'package:billbench/data/repositories/deposit_repository.dart';
import 'package:billbench/data/repositories/khata_repository.dart';
import 'package:billbench/data/repositories/loyalty_repository.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/data/repositories/reports_repository.dart';
import 'package:billbench/data/repositories/returns_repository.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/domain/accounting/accounting_invariant_verifier.dart';
import 'package:billbench/domain/accounting/ledger_engine.dart';
import 'package:billbench/domain/inventory/deposit_ledger.dart';
import 'package:billbench/domain/pricing/bill_calculator.dart';
import 'package:billbench/domain/pricing/loyalty_calculator.dart';
import 'package:billbench/domain/pricing/returns_calculator.dart';
import 'package:billbench/services/printer/monthly_khata_statement_pdf.dart';
import 'package:billbench/services/security/pin_hasher.dart';
import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Phase 171: Customer Credit, Loyalty & Deposit Accounting Parity', () {
    test(
      'verifies joint Cash + UPI + Khata + Loyalty + StoreCredit + Deposit composite matrices balance 0 paise variance in AccountingInvariantVerifier',
      () {
        final compositeBills = <({
          int id,
          int cash,
          int upi,
          int khata,
          int loyalty,
          int storeCredit,
          int deposit,
        })>[
          // 1. 6-way composite bill: Cash ₹150 + UPI ₹200 + Khata ₹150 + Loyalty ₹50 + StoreCredit ₹100 + Crate Deposit ₹100 = ₹650 total
          (id: 1, cash: 15000, upi: 20000, khata: 15000, loyalty: 5000, storeCredit: 10000, deposit: 10000),
          // 2. Deposit-heavy bill: Cash ₹50 + UPI ₹80 + Khata ₹70 + Deposit ₹150 (Water Jar) = ₹200 total
          (id: 2, cash: 5000, upi: 8000, khata: 7000, loyalty: 0, storeCredit: 0, deposit: 15000),
          // 3. Loyalty + Khata + Bottle Deposit: Khata ₹120 + Loyalty ₹40 + Deposit ₹20 = ₹160 total
          (id: 3, cash: 0, upi: 0, khata: 12000, loyalty: 4000, storeCredit: 0, deposit: 2000),
          // 4. Store Credit + UPI + Oil Can Deposit: StoreCredit ₹90 + UPI ₹110 + Deposit ₹100 = ₹200 total
          (id: 4, cash: 0, upi: 11000, khata: 0, loyalty: 0, storeCredit: 9000, deposit: 10000),
          // 5. Pure Khata + Crate Deposit: Khata ₹300 + Deposit ₹50 = ₹300 total
          (id: 5, cash: 0, upi: 0, khata: 30000, loyalty: 0, storeCredit: 0, deposit: 5000),
        ];

        final sales = <LedgerSaleInput>[
          for (final b in compositeBills)
            LedgerSaleInput(
              billId: b.id,
              billNo: 'BB-${1000 + b.id}',
              createdAtIso: '2026-12-31T0${b.id}:30:00Z',
              totalPaise: b.cash + b.upi + b.khata + b.loyalty + b.storeCredit,
              cashPaise: b.cash,
              upiPaise: b.upi,
              khataPaise: b.khata,
              loyaltyPaise: b.loyalty,
              storeCreditPaise: b.storeCredit,
              depositPaise: b.deposit,
              customerName: 'Verma Household',
            ),
        ];

        final book = LedgerEngine.buildBook(
          sales: sales,
          storeCreditAdvances: const <LedgerStoreCreditAdvanceInput>[
            LedgerStoreCreditAdvanceInput(
              paymentId: 501,
              paidAtIso: '2026-12-31T08:00:00Z',
              method: 'upi',
              amountPaise: 30000,
              customerName: 'Verma Household',
            ),
          ],
          khataRepayments: const <LedgerKhataRepaymentInput>[
            LedgerKhataRepaymentInput(
              paymentId: 601,
              paidAtIso: '2026-12-31T14:00:00Z',
              method: 'cash',
              amountPaise: 20000,
              customerName: 'Verma Household',
            ),
            LedgerKhataRepaymentInput(
              paymentId: 602,
              paidAtIso: '2026-12-31T15:00:00Z',
              method: 'upi',
              amountPaise: 15000,
              customerName: 'Verma Household',
            ),
          ],
          depositEvents: const <LedgerDepositEventInput>[
            // Return 1 crate via Cash (₹50)
            LedgerDepositEventInput(
              voucherNo: 'DEP-RET-1',
              entryTimestamp: '2026-12-31T16:00:00Z',
              eventType: ContainerDepositEventType.returnRefund,
              amountPaise: 5000,
              settlementMethod: DepositSettlementMethod.cash,
              containerLabel: 'Crate',
              customerName: 'Verma Household',
            ),
            // Return 1 oil can credited directly to Khata (₹100)
            LedgerDepositEventInput(
              voucherNo: 'DEP-RET-2',
              entryTimestamp: '2026-12-31T17:00:00Z',
              eventType: ContainerDepositEventType.returnRefund,
              amountPaise: 10000,
              settlementMethod: DepositSettlementMethod.khata,
              containerLabel: 'Oil Can',
              customerName: 'Verma Household',
            ),
            // Forfeit 2 bottles (₹20) -> moved from deposit liability to revenue
            LedgerDepositEventInput(
              voucherNo: 'DEP-FOR-3',
              entryTimestamp: '2026-12-31T18:00:00Z',
              eventType: ContainerDepositEventType.forfeit,
              amountPaise: 2000,
              settlementMethod: DepositSettlementMethod.none,
              containerLabel: 'Milk Bottle',
              customerName: 'Verma Household',
            ),
          ],
          salesReturns: const <LedgerSalesReturnInput>[
            LedgerSalesReturnInput(
              returnId: 1,
              creditNoteNo: 'CN-1001',
              createdAtIso: '2026-12-31T19:00:00Z',
              totalRefundPaise: 9000,
              cashRefundPaise: 4000,
              upiRefundPaise: 0,
              khataCreditPaise: 5000,
              refundMethod: ReturnRefundMethod.split,
            ),
          ],
        );

        final report = AccountingInvariantVerifier.verifyLedgerBook(book);
        expect(report.isValid, isTrue, reason: report.violations.join('\n'));
        expect(report.trialBalanceVariancePaise, 0);
        expect(report.accountingEquationVariancePaise, 0);

        // Cash: 15000 + 5000 + 20000 (repay) - 5000 (deposit refund) - 4000 (return) = 31000
        expect(book.cashBalancePaise, 31000);
        // Bank/UPI: 20000 + 8000 + 11000 + 30000 (SC adv) + 15000 (repay) = 84000
        expect(book.bankUpiBalancePaise, 84000);
        // Khata AR: 15000 + 7000 + 12000 + 30000 - 20000 - 15000 - 10000 (dep) - 5000 (ret) = 14000
        expect(book.receivablesBalancePaise, 14000);
        // Container Deposit Liability: (10000+15000+2000+10000+5000=42000) - 5000 - 10000 - 2000 = 25000
        expect(book.balanceFor(LedgerAccount.containerDepositLiability), 25000);

        // Verify subsidiary check passes cleanly with matching raw balances!
        final subsidiaryViolations =
            AccountingInvariantVerifier.verifySubsidiaryParity(
          book: book,
          rawKhataSumPaise: 14000,
          rawVendorPayablesSumPaise: 0,
          rawContainerDepositLiabilitySumPaise: 25000,
        );
        expect(subsidiaryViolations, isEmpty);
      },
    );

    test(
      'verifies live SQLite composite Cash + UPI + Khata + Loyalty + StoreCredit + Deposit bills, partial returns & cancellation balance at 0 paise variance across ReportsRepository and AccountingInvariantVerifier',
      () async {
        final db = AppDatabase(
          DatabaseConnection(
            NativeDatabase.memory(),
            closeStreamsSynchronously: true,
          ),
        );
        addTearDown(db.close);
        final clock = FixedClock(DateTime.utc(2026, 12, 31, 10, 0));

        final shopRepo = ShopRepository(
          db: db,
          pinHasher: PinHasher(iterations: 100),
        );
        await shopRepo.saveInitialSetup(
          name: 'Parity Supermart',
          language: 'en',
          pin: '1234',
          upiId: 'parity@upi',
        );

        final productRepo = ProductRepository(db: db, clock: clock);
        final sugar = await productRepo.upsertProduct(
          const ProductUpsertInput(
            name: 'Sugar',
            unit: ProductUnit.kg,
            pricePaise: 5000, // ₹50/kg
            stockQty: 50000,
          ),
        );
        final oil = await productRepo.upsertProduct(
          const ProductUpsertInput(
            name: 'Mustard Oil',
            unit: ProductUnit.litre,
            pricePaise: 15000, // ₹150/L
            stockQty: 30000,
          ),
        );

        final customer = await CustomerRepository(db: db).createCustomer(
          name: 'Composite Family',
          phone: '9876543210',
          creditLimitPaise: 500000,
        );

        final loyaltyRepo = LoyaltyRepository(db: db, clock: clock);
        await loyaltyRepo.saveConfig(
          const LoyaltyPolicy(
            enabled: true,
            earnSpendStepPaise: 10000, // ₹100 -> 5 pts
            earnPointsPerStep: 5,
            minBillPaiseForEarn: 10000,
            pointValuePaise: 100, // ₹1 / point
            maxRedeemBps: 5000,
            minRedeemPoints: 1,
            allowEarnOnKhata: true,
          ),
        );

        // Step A: Store credit advance top-up ₹200.00 via UPI (with UTR).
        await loyaltyRepo.issueStoreCreditAdvance(
          customerId: customer.id,
          amountPaise: 20000,
          method: 'upi',
          upiUtr: '112233445566',
        );

        final billRepo = BillRepository(
          db: db,
          clock: clock,
          shopRepository: shopRepo,
        );

        // Step B: Bill #1: Merchandise ₹600 + 2 Crates Deposit ₹100 = ₹700.00 total.
        // Paid: Cash ₹200 + UPI ₹200 (UTR) + Khata ₹300. Earns loyalty points!
        final bill1 = await billRepo.saveBill(
          CheckoutDraft(
            lines: <CartLine>[
              CartLine(
                productId: sugar.id,
                nameSnapshot: sugar.name,
                unit: ProductUnit.kg,
                qty: 6000, // 6kg * ₹50 = ₹300
                unitPricePaise: 5000,
              ),
              CartLine(
                productId: oil.id,
                nameSnapshot: oil.name,
                unit: ProductUnit.litre,
                qty: 2000, // 2L * ₹150 = ₹300
                unitPricePaise: 15000,
              ),
            ],
            discountPaise: 0,
            cashPaise: 20000,
            upiPaise: 20000,
            khataPaise: 30000,
            customerId: customer.id,
            upiUtr: '432198765432',
            depositLines: const <ContainerDepositBillLine>[
              ContainerDepositBillLine(
                containerType: ContainerType.crate,
                qty: 2, // 2 * ₹50 = ₹100
              ),
            ],
          ),
        );
        expect(bill1.loyaltyEarnedPoints, greaterThanOrEqualTo(30));

        // Step C: Standalone deposit issue (4 milk bottles @ ₹10 = ₹40 via Cash)
        // + 1:1 exchange (2 milk bottles).
        final depositRepo = DepositRepository(db: db, clock: clock);
        await depositRepo.issueContainerDeposit(
          customerId: customer.id,
          containerType: ContainerType.milkBottle,
          qty: 4,
          settlementMethod: DepositSettlementMethod.cash,
        );
        await depositRepo.recordContainerExchange(
          customerId: customer.id,
          containerType: ContainerType.milkBottle,
          containerLabel: ContainerType.milkBottle.displayLabel,
          exchangeQty: 2,
        );

        // Step D: Joint Cash + UPI + Khata + Loyalty + Store Credit + Container Deposit Bill #2!
        // Merch: ₹500 (10kg Sugar) + 1 Oil Can Deposit (₹100) = ₹600.00 total.
        // Tender: Cash ₹100 + UPI ₹100 + Khata ₹200 + Loyalty 20 pts (₹20) + StoreCredit ₹180 = ₹600.00.
        final bill2 = await billRepo.saveBill(
          CheckoutDraft(
            lines: <CartLine>[
              CartLine(
                productId: sugar.id,
                nameSnapshot: sugar.name,
                unit: ProductUnit.kg,
                qty: 10000,
                unitPricePaise: 5000,
              ),
            ],
            discountPaise: 0,
            cashPaise: 10000,
            upiPaise: 10000,
            khataPaise: 20000,
            loyaltyPointsToRedeem: 20,
            storeCreditPaise: 18000,
            customerId: customer.id,
            upiUtr: '778899001122',
            depositLines: const <ContainerDepositBillLine>[
              ContainerDepositBillLine(
                containerType: ContainerType.oilCan,
                qty: 1, // ₹100
              ),
            ],
          ),
        );
        expect(bill2.loyaltyRedeemedPaise, 2000);
        expect(bill2.storeCreditRedeemedPaise, 18000);

        // Step E: Bill #3 with Khata + Water Jar deposit (₹150), later cancelled cleanly.
        final bill3 = await billRepo.saveBill(
          CheckoutDraft(
            lines: <CartLine>[
              CartLine(
                productId: oil.id,
                nameSnapshot: oil.name,
                unit: ProductUnit.litre,
                qty: 1000,
                unitPricePaise: 15000,
              ),
            ],
            discountPaise: 0,
            cashPaise: 5000,
            upiPaise: 0,
            khataPaise: 25000,
            customerId: customer.id,
            depositLines: const <ContainerDepositBillLine>[
              ContainerDepositBillLine(
                containerType: ContainerType.waterJar,
                qty: 1,
              ),
            ],
          ),
        );
        await billRepo.cancelBill(billId: bill3.bill.id, pin: '1234');

        // Step F: Partial container returns (1 Crate Cash ₹50 + 2 Milk Bottles Khata ₹20),
        // Khata UPI repayment ₹120, and Sales Return credit to Khata (1L Mustard Oil ₹150).
        await depositRepo.returnContainersAndRefund(
          customerId: customer.id,
          containerType: ContainerType.crate,
          containerLabel: ContainerType.crate.displayLabel,
          returnQty: 1,
          refundMethod: DepositSettlementMethod.cash,
        );
        await depositRepo.returnContainersAndRefund(
          customerId: customer.id,
          containerType: ContainerType.milkBottle,
          containerLabel: ContainerType.milkBottle.displayLabel,
          returnQty: 2,
          refundMethod: DepositSettlementMethod.khata,
        );

        final khataRepo = KhataRepository(db: db, clock: clock);
        await khataRepo.recordRepayment(
          customerId: customer.id,
          amountPaise: 12000,
          method: 'upi',
          upiUtr: '665544332211',
        );

        final returnsRepo = ReturnsRepository(
          db: db,
          clock: clock,
          shopRepository: shopRepo,
        );
        final oilBill1Item = bill1.items.firstWhere(
          (BillItemRow i) => i.productId == oil.id,
        );
        await returnsRepo.processReturn(
          SalesReturnDraft(
            originalBillId: bill1.bill.id,
            items: <ReturnLineRequest>[
              ReturnLineRequest(
                billItemId: oilBill1Item.id,
                qtyReturned: 1000,
              ),
            ],
            cashRefundPaise: 0,
            upiRefundPaise: 0,
            khataCreditPaise: 15000,
          ),
          pin: '1234',
        );

        // Step G: Verify complete SQLite -> LedgerEngine -> AccountingInvariantVerifier parity!
        final reportsRepo = ReportsRepository(db: db, clock: clock);
        final range = ReportDateRange(
          startDate: DateTime.utc(2026, 12, 31),
          endDateInclusive: DateTime.utc(2026, 12, 31),
        );
        final book = await reportsRepo.fetchCashBankBook(range);

        final rawKhata = await db
            .customSelect('SELECT COALESCE(SUM(amount_paise), 0) AS s FROM khata_entries;')
            .getSingle();
        final rawVendor = await db
            .customSelect(
              'SELECT COALESCE(SUM(signed_amount_paise), 0) AS s FROM vendor_ledger_entries;',
            )
            .getSingle();
        final rawDeposits = await db
            .customSelect(
              'SELECT COALESCE(SUM(signed_liability_paise), 0) AS s FROM container_deposit_entries;',
            )
            .getSingle();

        final violations = AccountingInvariantVerifier.verifySubsidiaryParity(
          book: book,
          rawKhataSumPaise: rawKhata.read<int>('s'),
          rawVendorPayablesSumPaise: rawVendor.read<int>('s'),
          rawContainerDepositLiabilitySumPaise: rawDeposits.read<int>('s'),
        );
        expect(violations, isEmpty, reason: violations.join('\n'));
        expect(book.isBalanced, isTrue);
        expect(book.trialBalanceVariancePaise, 0);

        // Also check loyalty conservation, deposit reconciliation, and monthly passbook parity!
        final loyaltyReport = await loyaltyRepo.verifyAllLoyaltyConservation();
        expect(loyaltyReport.isConserved, isTrue);

        final depSummary = await depositRepo.getCustomerDeposits(customer.id);
        expect(depSummary.isBalanced, isTrue);
        expect(depSummary.totalOutstandingQty, 4); // 1 crate + 2 milk bottles + 1 oil can
        expect(depSummary.totalOutstandingLiabilityPaise, 17000); // 5000 + 2000 + 10000

        final khataSnapshot = await khataRepo.getCustomerLedger(customer.id);
        expect(khataSnapshot, isNotNull);
        final passbook = MonthlyKhataPassbookBuilder.buildForMonth(
          ledger: khataSnapshot!,
          shopName: 'Parity Supermart',
          year: 2026,
          month: 12,
        );
        expect(passbook.isBalanced, isTrue);
        expect(passbook.closingBalancePaise, khataSnapshot.balancePaise);
      },
    );
  });
}
