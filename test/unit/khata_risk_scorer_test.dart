// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/data/database/tables/staff_tables.dart';
import 'package:billbench/domain/accounting/khata_risk_scorer.dart';
import 'package:billbench/domain/auth/rbac_policy.dart';
import 'package:billbench/domain/khata/reminder_formatter.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Phase 166: KhataRiskScorer FIFO Aging & Deterministic Scoring', () {
    final asOf = DateTime.utc(2026, 12, 31, 12, 0);

    test('allocates unpaid credit FIFO across 0-7d, 8-30d, 31-60d, and 61+d buckets with exact sum conservation', () {
      final profile = KhataRiskScorer.scoreCustomer(
        customer: KhataCustomerInput(
          customerId: 1,
          name: 'Ramesh Kirana',
          creditLimitPaise: 50000,
          entries: <KhataLedgerInputEntry>[
            // 70 days old -> ₹200
            const KhataLedgerInputEntry(
              id: 1,
              amountPaise: 20000,
              createdAtIso: '2026-10-22T10:00:00Z',
              billId: 1,
            ),
            // 45 days old -> ₹150
            const KhataLedgerInputEntry(
              id: 2,
              amountPaise: 15000,
              createdAtIso: '2026-11-16T10:00:00Z',
              billId: 2,
            ),
            // 15 days old -> ₹100
            const KhataLedgerInputEntry(
              id: 3,
              amountPaise: 10000,
              createdAtIso: '2026-12-16T10:00:00Z',
              billId: 3,
            ),
            // 3 days old -> ₹80
            const KhataLedgerInputEntry(
              id: 4,
              amountPaise: 8000,
              createdAtIso: '2026-12-28T10:00:00Z',
              billId: 4,
            ),
            // Repayment of ₹250 settles all ₹200 (70d) + ₹50 of ₹150 (45d)
            const KhataLedgerInputEntry(
              id: 5,
              amountPaise: -25000,
              createdAtIso: '2026-12-29T10:00:00Z',
              paymentId: 1,
            ),
          ],
        ),
        asOf: asOf,
      );

      expect(profile.netBalancePaise, 28000);
      expect(profile.buckets.overdue61PlusPaise, 0);
      expect(profile.buckets.overdue31to60Paise, 10000); // ₹100 remaining from 45d bill
      expect(profile.buckets.overdue8to30Paise, 10000); // ₹100 from 15d bill
      expect(profile.buckets.current0to7Paise, 8000); // ₹80 from 3d bill
      expect(profile.buckets.totalDuePaise, profile.netBalancePaise);
      expect(profile.maxDaysPastDue, 45);
      expect(profile.riskTier, KhataRiskTier.high);
      expect(profile.repaymentRegularityScore, inInclusiveRange(0, 100));
    });

    test('aggregates portfolio bucket totals equal to total positive receivables and sorts critical accounts first', () {
      final portfolio = KhataRiskScorer.scorePortfolio(
        customers: <KhataCustomerInput>[
          const KhataCustomerInput(
            customerId: 1,
            name: 'Fresh Buyer',
            creditLimitPaise: 50000,
            entries: <KhataLedgerInputEntry>[
              KhataLedgerInputEntry(
                id: 1,
                amountPaise: 12000,
                createdAtIso: '2026-12-29T10:00:00Z',
                billId: 1,
              ),
            ],
          ),
          const KhataCustomerInput(
            customerId: 2,
            name: 'Overdue Buyer',
            creditLimitPaise: 30000,
            entries: <KhataLedgerInputEntry>[
              KhataLedgerInputEntry(
                id: 2,
                amountPaise: 25000,
                createdAtIso: '2026-10-01T10:00:00Z', // 91 days old
                billId: 2,
              ),
            ],
          ),
          const KhataCustomerInput(
            customerId: 3,
            name: 'Settled Buyer',
            entries: <KhataLedgerInputEntry>[
              KhataLedgerInputEntry(
                id: 3,
                amountPaise: 10000,
                createdAtIso: '2026-11-01T10:00:00Z',
                billId: 3,
              ),
              KhataLedgerInputEntry(
                id: 4,
                amountPaise: -10000,
                createdAtIso: '2026-11-10T10:00:00Z',
                paymentId: 1,
              ),
            ],
          ),
        ],
        asOf: asOf,
      );

      expect(portfolio.totalReceivablesPaise, 37000);
      expect(portfolio.sumOfBucketsPaise, portfolio.totalReceivablesPaise);
      expect(portfolio.total0to7Paise, 12000);
      expect(portfolio.total61PlusPaise, 25000);
      expect(portfolio.criticalCount, 1);
      expect(portfolio.lowRiskCount, 2);
      expect(portfolio.profiles.first.customerName, 'Overdue Buyer');
      expect(portfolio.profiles.last.netBalancePaise, 0);
    });

    test('enforces soft vs hard Manager PIN gate across Owner and Cashier roles', () {
      final cashier = StaffActor.roleDefaults(
        id: 2,
        name: 'Ravi Cashier',
        role: StaffRole.cashier,
      );
      final owner = StaffActor.legacyOwner();

      // Low-risk customer with ₹250 limit, ₹0 balance, adding ₹300 (120% < 150% hard cap)
      final softCustomer = KhataRiskScorer.scoreCustomer(
        customer: const KhataCustomerInput(
          customerId: 10,
          name: 'Rohan',
          creditLimitPaise: 25000,
          entries: <KhataLedgerInputEntry>[],
        ),
        asOf: asOf,
      );

      final ownerSoft = KhataRiskScorer.evaluateCreditGate(
        profile: softCustomer,
        additionalKhataPaise: 30000,
        actor: owner,
      );
      expect(ownerSoft.gateLevel, KhataCreditGateLevel.softWarning);

      // Cashier crossing limit requires Manager PIN
      final cashierOver = KhataRiskScorer.evaluateCreditGate(
        profile: softCustomer,
        additionalKhataPaise: 30000,
        actor: cashier,
      );
      expect(cashierOver.gateLevel, KhataCreditGateLevel.managerPinRequired);

      // Hard limit (>= 150% of ₹250 = ₹375) requires Manager PIN even for Owner
      final ownerHard = KhataRiskScorer.evaluateCreditGate(
        profile: softCustomer,
        additionalKhataPaise: 37500,
        actor: owner,
      );
      expect(ownerHard.gateLevel, KhataCreditGateLevel.managerPinRequired);

      // Critical overdue customer (> 60d) requires Manager PIN even within limit
      final overdueCustomer = KhataRiskScorer.scoreCustomer(
        customer: const KhataCustomerInput(
          customerId: 11,
          name: 'Late Buyer',
          creditLimitPaise: 100000,
          entries: <KhataLedgerInputEntry>[
            KhataLedgerInputEntry(
              id: 1,
              amountPaise: 10000,
              createdAtIso: '2026-10-15T10:00:00Z',
              billId: 1,
            ),
          ],
        ),
        asOf: asOf,
      );
      final overdueGate = KhataRiskScorer.evaluateCreditGate(
        profile: overdueCustomer,
        additionalKhataPaise: 5000,
        actor: owner,
      );
      expect(overdueGate.gateLevel, KhataCreditGateLevel.managerPinRequired);
    });

    test('formats polite English and Hindi recovery reminders including daysPastDue and UPI link', () {
      final en = ReminderFormatter.build(
        customerName: 'Ramesh',
        shopName: 'Gupta Kirana',
        duePaise: 25000,
        language: ReminderLanguage.english,
        customerPhone: '9876543210',
        shopUpiId: 'gupta@upi',
        daysPastDue: 35,
      );
      expect(en.messageText, contains('₹250.00'));
      expect(en.messageText, contains('35 days'));
      expect(en.messageText, contains('upi://pay'));

      final hi = ReminderFormatter.build(
        customerName: 'रमेश',
        shopName: 'गुप्ता किराना',
        duePaise: 25000,
        language: ReminderLanguage.hindi,
        customerPhone: '9876543210',
        shopUpiId: 'gupta@upi',
        daysPastDue: 35,
      );
      expect(hi.messageText, contains('₹250.00'));
      expect(hi.messageText, contains('35 दिनों'));
      expect(hi.messageText, contains('upi://pay'));
    });
  });
}
