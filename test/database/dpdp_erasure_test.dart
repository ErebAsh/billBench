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
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/domain/loyalty/loyalty_calculator.dart';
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

  setUp(() async {
    db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    clock = FixedClock(DateTime.utc(2026, 12, 12, 10, 30));
    shopRepo = ShopRepository(
      db: db,
      pinHasher: PinHasher(iterations: 1000),
    );
    await shopRepo.saveInitialSetup(
      name: 'Gupta General Store',
      language: 'en',
      pin: '1234',
      upiId: 'gupta@upi',
    );
    productRepo = ProductRepository(db: db);
    customerRepo = CustomerRepository(db: db);
    billRepo = BillRepository(db: db, clock: clock, shopRepository: shopRepo);
    khataRepo = KhataRepository(db: db, clock: clock);
  });

  tearDown(() async {
    await db.close();
  });

  group('Phase 81 LoyaltyCalculator', () {
    test('normalizes Indian mobile numbers and earns integer points', () {
      expect(LoyaltyCalculator.normalizeMobile('+91 98765-43210'), '9876543210');
      expect(LoyaltyCalculator.normalizeMobile('09876543210'), '9876543210');
      expect(LoyaltyCalculator.normalizeMobile('  '), isNull);
      expect(LoyaltyCalculator.normalizeMobile('12345'), isNull);

      expect(LoyaltyCalculator.earnPoints(finalizedBillTotalPaise: 9999), 0);
      expect(LoyaltyCalculator.earnPoints(finalizedBillTotalPaise: 25000), 2);
      expect(LoyaltyCalculator.earnPoints(finalizedBillTotalPaise: 0), 0);
    });

    test('redeems integer points without breaking tender sum invariant', () {
      final quote = LoyaltyCalculator.calculateRedemption(
        availablePoints: 15,
        requestedPoints: 10,
        billTotalBeforeRedemptionPaise: 850,
      );
      // Capped at floor(850 / 100) = 8 points -> ₹8.00 discount, ₹0.50 payable.
      expect(quote.pointsRedeemed, 8);
      expect(quote.discountPaise, 800);
      expect(quote.payableTotalPaise, 50);
      expect(quote.remainingPoints, 7);

      expect(
        () => LoyaltyCalculator.calculateRedemption(
          availablePoints: 3,
          requestedPoints: 5,
          billTotalBeforeRedemptionPaise: 1000,
        ),
        throwsA(isA<ValidationFailure>()),
      );
    });
  });

  group('Phase 81 Mobile Loyalty & DPDP Zero-Balance Erasure', () {
    test(
      'blocks PII erasure when balance_paise != 0, erases all PII at ₹0.00 while preserving financial rows and dropping phone-linked loyalty lookup',
      () async {
        final rice = await productRepo.upsertProduct(
          const ProductUpsertInput(
            name: 'Basmati Rice',
            unit: ProductUnit.kg,
            pricePaise: 10000,
          ),
        );
        final customer = await customerRepo.createCustomer(
          name: 'Suresh Kumar',
          phone: '9876543210',
          creditLimitPaise: 50000,
        );
        await customerRepo.setPinned(customer.id, isPinned: true);

        // Bill 1: Cash payment of ₹250.00 (25000 paise -> 2 loyalty points).
        await billRepo.saveBill(
          CheckoutDraft(
            lines: <CartLine>[
              CartLine(
                productId: rice.id,
                nameSnapshot: rice.name,
                unit: ProductUnit.kg,
                unitPricePaise: rice.pricePaise,
                qty: 2500,
              ),
            ],
            discountPaise: 0,
            cashPaise: 25000,
            upiPaise: 0,
            khataPaise: 0,
            customerId: customer.id,
          ),
        );

        // Bill 2: Khata credit of ₹150.00 (15000 paise -> 1 loyalty point).
        final creditBill = await billRepo.saveBill(
          CheckoutDraft(
            lines: <CartLine>[
              CartLine(
                productId: rice.id,
                nameSnapshot: rice.name,
                unit: ProductUnit.kg,
                unitPricePaise: rice.pricePaise,
                qty: 1500,
              ),
            ],
            discountPaise: 0,
            cashPaise: 0,
            upiPaise: 0,
            khataPaise: 15000,
            customerId: customer.id,
          ),
        );

        // Attach a personal note to the Khata credit entry.
        final preEraseLedger = await khataRepo.getCustomerLedger(customer.id);
        expect(preEraseLedger, isNotNull);
        expect(preEraseLedger!.balancePaise, 15000);
        await khataRepo.updateEntryNote(
          entryId: preEraseLedger.entries.single.entry.id,
          note: 'Picked up by Suresh Kumar (+91 9876543210)',
        );

        // Mobile loyalty aggregation across both finalized bills: 2 + 1 = 3 pts.
        final loyalty = await customerRepo.getLoyaltySummaryByPhone('+91 9876543210');
        expect(loyalty.finalizedBillCount, 2);
        expect(loyalty.finalizedSpendPaise, 40000);
        expect(loyalty.earnedPoints, 3);
        expect(loyalty.redeemablePaise, 300);

        // Erasure must fail while balance_paise != 0.
        await expectLater(
          () => khataRepo.eraseSettledCustomerDetails(customer.id),
          throwsA(isA<ValidationFailure>()),
        );
        final stillIntact = await customerRepo.getById(customer.id);
        expect(stillIntact!.name, 'Suresh Kumar');
        expect(stillIntact.phone, '9876543210');

        // Record full Cash repayment -> balance becomes strictly 0 paise.
        await khataRepo.recordRepayment(
          customerId: customer.id,
          amountPaise: 15000,
          method: 'cash',
          note: 'Settled by Suresh',
        );

        // Erasure succeeds now that balance_paise == 0.
        final erased = await khataRepo.eraseSettledCustomerDetails(customer.id);
        expect(erased.name, 'Settled Customer #${customer.id}');
        expect(erased.phone, isNull);
        expect(erased.creditLimitPaise, isNull);
        expect(erased.isPinned, isFalse);

        // Financial ledger & bill totals remain intact, while PII notes are scrubbed.
        final postEraseLedger = await khataRepo.getCustomerLedger(customer.id);
        expect(postEraseLedger, isNotNull);
        expect(postEraseLedger!.balancePaise, 0);
        expect(postEraseLedger.entries, hasLength(2));
        for (final detail in postEraseLedger.entries) {
          expect(detail.entry.note, isNull);
        }

        final preservedBill = await billRepo.getBillDetail(creditBill.bill.id);
        expect(preservedBill, isNotNull);
        expect(preservedBill!.bill.totalPaise, 15000);

        // Phone-based loyalty lookup no longer exposes erased customer.
        final afterErasePhoneLoyalty = await customerRepo.getLoyaltySummaryByPhone('9876543210');
        expect(afterErasePhoneLoyalty.earnedPoints, 0);
        final afterEraseCustomerLoyalty = await customerRepo.getLoyaltySummaryForCustomer(customer.id);
        expect(afterEraseCustomerLoyalty!.normalizedPhone, isNull);
        expect(afterEraseCustomerLoyalty.earnedPoints, 0);
      },
    );
  });
}
