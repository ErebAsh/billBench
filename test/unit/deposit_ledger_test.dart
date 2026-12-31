// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/domain/accounting/accounting_invariant_verifier.dart';
import 'package:billbench/domain/accounting/ledger_engine.dart';
import 'package:billbench/domain/inventory/deposit_ledger.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('DepositLedger', () {
    test(
      'reconciles deposit liabilities cleanly across partial container returns and mixed deposit rates',
      () {
        // Lot 1: 3 milk bottles @ ₹10.00 (3000 paise)
        // Lot 2: 2 milk bottles @ ₹15.00 (3000 paise) -> Total 5 bottles, ₹60.00 (6000 paise)
        final entries = <ContainerDepositEntryInput>[
          ContainerDepositEntryInput(
            id: 1,
            customerId: 1,
            containerType: ContainerType.milkBottle,
            containerLabel: ContainerType.milkBottle.displayLabel,
            eventType: ContainerDepositEventType.issue,
            signedQty: 3,
            unitDepositPaise: 1000,
            signedLiabilityPaise: 3000,
            createdAtIso: '2026-12-01T08:00:00Z',
          ),
          ContainerDepositEntryInput(
            id: 2,
            customerId: 1,
            containerType: ContainerType.milkBottle,
            containerLabel: ContainerType.milkBottle.displayLabel,
            eventType: ContainerDepositEventType.issue,
            signedQty: 2,
            unitDepositPaise: 1500,
            signedLiabilityPaise: 3000,
            createdAtIso: '2026-12-05T08:00:00Z',
          ),
        ];

        // Partial return #1: return 2 bottles from Lot 1 (₹20.00 refund).
        final q1 = DepositLedger.quotePartialReturn(
          entries: entries,
          containerType: ContainerType.milkBottle,
          containerLabel: ContainerType.milkBottle.displayLabel,
          returnQty: 2,
        );
        expect(q1.refundPaise, 2000);
        expect(q1.remainingQty, 3);
        expect(q1.remainingLiabilityPaise, 4000);

        entries.add(
          ContainerDepositEntryInput(
            id: 3,
            customerId: 1,
            containerType: ContainerType.milkBottle,
            containerLabel: ContainerType.milkBottle.displayLabel,
            eventType: ContainerDepositEventType.returnRefund,
            signedQty: -q1.returnQty,
            unitDepositPaise: q1.weightedUnitDepositPaise,
            signedLiabilityPaise: -q1.refundPaise,
            createdAtIso: '2026-12-10T08:00:00Z',
          ),
        );

        var summary = DepositLedger.reconcileCustomer(
          customerId: 1,
          entries: entries,
        );
        expect(summary.isBalanced, isTrue);
        expect(summary.reconciliationVariancePaise, 0);
        expect(summary.totalOutstandingQty, 3);
        expect(summary.totalOutstandingLiabilityPaise, 4000);

        // Exchange 1:1 -> zero net liability or holding change.
        DepositLedger.validateExchange(
          entries: entries,
          containerType: ContainerType.milkBottle,
          containerLabel: ContainerType.milkBottle.displayLabel,
          exchangeQty: 2,
        );
        entries.add(
          ContainerDepositEntryInput(
            id: 4,
            customerId: 1,
            containerType: ContainerType.milkBottle,
            containerLabel: ContainerType.milkBottle.displayLabel,
            eventType: ContainerDepositEventType.exchange,
            signedQty: 0,
            exchangeQty: 2,
            unitDepositPaise: 1500,
            signedLiabilityPaise: 0,
            settlementMethod: DepositSettlementMethod.none,
            createdAtIso: '2026-12-12T08:00:00Z',
          ),
        );

        // Partial return #2: return 2 bottles (1 left @ ₹10 + 1 from Lot 2 @ ₹15 = ₹25.00).
        final q2 = DepositLedger.quotePartialReturn(
          entries: entries,
          containerType: ContainerType.milkBottle,
          containerLabel: ContainerType.milkBottle.displayLabel,
          returnQty: 2,
        );
        expect(q2.refundPaise, 2500);
        expect(q2.remainingQty, 1);
        expect(q2.remainingLiabilityPaise, 1500);

        entries.add(
          ContainerDepositEntryInput(
            id: 5,
            customerId: 1,
            containerType: ContainerType.milkBottle,
            containerLabel: ContainerType.milkBottle.displayLabel,
            eventType: ContainerDepositEventType.returnRefund,
            signedQty: -q2.returnQty,
            unitDepositPaise: 1250,
            signedLiabilityPaise: -q2.refundPaise,
            createdAtIso: '2026-12-15T08:00:00Z',
          ),
        );

        // Forfeit final 1 broken bottle (₹15.00) -> 0 held, 0 liability.
        final q3 = DepositLedger.quotePartialReturn(
          entries: entries,
          containerType: ContainerType.milkBottle,
          containerLabel: ContainerType.milkBottle.displayLabel,
          returnQty: 1,
        );
        expect(q3.refundPaise, 1500);
        expect(q3.remainingQty, 0);
        expect(q3.remainingLiabilityPaise, 0);

        entries.add(
          ContainerDepositEntryInput(
            id: 6,
            customerId: 1,
            containerType: ContainerType.milkBottle,
            containerLabel: ContainerType.milkBottle.displayLabel,
            eventType: ContainerDepositEventType.forfeit,
            signedQty: -1,
            unitDepositPaise: 1500,
            signedLiabilityPaise: -1500,
            settlementMethod: DepositSettlementMethod.none,
            createdAtIso: '2026-12-20T08:00:00Z',
          ),
        );

        summary = DepositLedger.reconcileCustomer(
          customerId: 1,
          entries: entries,
        );
        expect(summary.isBalanced, isTrue);
        expect(summary.totalIssuedQty, 5);
        expect(summary.totalReturnedQty, 4);
        expect(summary.totalExchangedQty, 2);
        expect(summary.totalForfeitedQty, 1);
        expect(summary.totalOutstandingQty, 0);
        expect(summary.totalChargedPaise, 6000);
        expect(summary.totalRefundedPaise, 4500);
        expect(summary.totalForfeitedPaise, 1500);
        expect(summary.totalOutstandingLiabilityPaise, 0);
        expect(summary.reconciliationVariancePaise, 0);
      },
    );

    test('rejects over-return and invalid quantities', () {
      final entries = <ContainerDepositEntryInput>[
        ContainerDepositEntryInput(
          id: 1,
          customerId: 1,
          containerType: ContainerType.crate,
          containerLabel: ContainerType.crate.displayLabel,
          eventType: ContainerDepositEventType.issue,
          signedQty: 2,
          unitDepositPaise: 5000,
          signedLiabilityPaise: 10000,
          createdAtIso: '2026-12-01T08:00:00Z',
        ),
      ];

      expect(
        () => DepositLedger.quotePartialReturn(
          entries: entries,
          containerType: ContainerType.crate,
          containerLabel: ContainerType.crate.displayLabel,
          returnQty: 3,
        ),
        throwsA(isA<ValidationFailure>()),
      );
      expect(
        () => DepositLedger.computeIssueAmountPaise(
          qty: 0,
          unitDepositPaise: 5000,
        ),
        throwsA(isA<ValidationFailure>()),
      );
    });

    test(
      'balances LedgerEngine & AccountingInvariantVerifier to 0 paise variance across composite sale + deposit refund + forfeit',
      () {
        final book = LedgerEngine.buildBook(
          sales: const <LedgerSaleInput>[
            LedgerSaleInput(
              billId: 1,
              billNo: 'BB-1001',
              createdAtIso: '2026-12-31T09:00:00Z',
              totalPaise: 30000, // ₹200 milk + ₹100 (2 crates deposit)
              cashPaise: 10000,
              upiPaise: 10000,
              khataPaise: 5000,
              loyaltyPaise: 5000,
              depositPaise: 10000,
              customerName: 'Sharma Ji',
            ),
          ],
          depositEvents: const <LedgerDepositEventInput>[
            LedgerDepositEventInput(
              voucherNo: 'DEP-RET-1',
              entryTimestamp: '2026-12-31T17:00:00Z',
              eventType: ContainerDepositEventType.returnRefund,
              amountPaise: 5000, // 1 crate returned for cash refund
              settlementMethod: DepositSettlementMethod.cash,
              containerLabel: 'Beverage / Dairy Crate',
              customerName: 'Sharma Ji',
            ),
            LedgerDepositEventInput(
              voucherNo: 'DEP-FOR-2',
              entryTimestamp: '2026-12-31T18:00:00Z',
              eventType: ContainerDepositEventType.forfeit,
              amountPaise: 5000, // 1 crate forfeited
              settlementMethod: DepositSettlementMethod.none,
              containerLabel: 'Beverage / Dairy Crate',
              customerName: 'Sharma Ji',
            ),
          ],
        );

        final audit = AccountingInvariantVerifier.verifyLedgerBook(book);
        expect(audit.isValid, isTrue);
        expect(audit.trialBalanceVariancePaise, 0);
        expect(audit.accountingEquationVariancePaise, 0);
        expect(book.balanceFor(LedgerAccount.containerDepositLiability), 0);
        expect(book.cashBalancePaise, 5000); // ₹100 in - ₹50 deposit refund
      },
    );
  });
}
