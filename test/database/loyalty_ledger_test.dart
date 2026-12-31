// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:io';

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/database/migrations.dart';
import 'package:billbench/data/repositories/bill_repository.dart';
import 'package:billbench/data/repositories/customer_repository.dart';
import 'package:billbench/data/repositories/loyalty_repository.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/data/repositories/reports_repository.dart';
import 'package:billbench/data/repositories/returns_repository.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/domain/accounting/accounting_invariant_verifier.dart';
import 'package:billbench/domain/pricing/bill_calculator.dart';
import 'package:billbench/domain/pricing/loyalty_calculator.dart';
import 'package:billbench/domain/pricing/returns_calculator.dart';
import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

/// Authentic V19 database omitting V20 loyalty/store-credit tables and `bills` columns.
class _AuthenticV19Db extends AppDatabase {
  _AuthenticV19Db(super.executor);

  @override
  int get schemaVersion => 19;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (Migrator m) async {
          await customStatement('''
            CREATE TABLE shop (
              id INTEGER NOT NULL PRIMARY KEY CHECK (id = 1),
              name TEXT NOT NULL,
              phone TEXT NULL,
              address TEXT NULL,
              upi_id TEXT NULL,
              language TEXT NOT NULL DEFAULT 'en',
              pin_hash TEXT NULL
            );
          ''');
          await customStatement('''
            CREATE TABLE customers (
              id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
              name TEXT NOT NULL,
              phone TEXT NULL,
              credit_limit_paise INTEGER NULL,
              is_pinned INTEGER NOT NULL DEFAULT 0
            );
          ''');
          await customStatement('''
            CREATE TABLE bills (
              id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
              bill_no TEXT NOT NULL UNIQUE,
              created_at TEXT NOT NULL,
              customer_id INTEGER NULL REFERENCES customers(id),
              staff_id INTEGER NULL,
              subtotal_paise INTEGER NOT NULL,
              discount_paise INTEGER NOT NULL DEFAULT 0,
              misc_charges_paise INTEGER NOT NULL DEFAULT 0,
              misc_charge_label TEXT NULL,
              round_off_paise INTEGER NOT NULL DEFAULT 0,
              total_paise INTEGER NOT NULL,
              status TEXT NOT NULL DEFAULT 'final' CHECK (status IN ('final','cancelled'))
            );
          ''');
          for (final table in allTables) {
            final name = table.actualTableName;
            if (name == 'shop' ||
                name == 'customers' ||
                name == 'bills' ||
                name == 'loyalty_configs' ||
                name == 'loyalty_entries' ||
                name == 'store_credit_entries' ||
                name == 'preorders' ||
                name == 'preorder_lines' ||
                name == 'upi_bank_settlements' ||
                name == 'upi_payment_references' ||
                name == 'container_deposit_entries' ||
                name == 'branches' ||
                name == 'branch_node_bindings' ||
                name == 'branch_stock_balances') {
              continue;
            }
            await m.createTable(table);
          }
        },
        beforeOpen: (_) async {
          await customStatement('PRAGMA foreign_keys = ON;');
        },
      );
}

void main() {
  late Directory tempDir;
  late FixedClock clock;

  setUp(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    tempDir = await Directory.systemTemp.createTemp('billbench_p165_');
    clock = FixedClock(DateTime.utc(2026, 12, 15, 10, 0));
  });

  tearDown(() async {
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('Phase 165: Schema v20 Migration & Loyalty/Store-Credit Ledger', () {
    test('upgrades authentic v19 DB to v20 with default loyalty config and zero-padded bill columns', () async {
      final dbFile = File(p.join(tempDir.path, 'v19_to_v20.sqlite'));
      final v19 = _AuthenticV19Db(NativeDatabase(dbFile));
      try {
        await v19.customInsert(
          "INSERT INTO shop (id, name, language) VALUES (1, 'Shakti Kirana', 'en');",
        );
        await v19.customInsert(
          "INSERT INTO customers (id, name, phone) VALUES (1, 'Ramesh Verma', '9876543210');",
        );
        await v19.customInsert(
          'INSERT INTO bills (id, bill_no, created_at, customer_id, subtotal_paise, total_paise) '
          "VALUES (1, 'BB-1001', '2026-12-10T10:00:00Z', 1, 25000, 25000);",
        );
      } finally {
        await v19.close();
      }

      final v20 = AppDatabase(NativeDatabase(dbFile));
      try {
        final version =
            (await v20.customSelect('PRAGMA user_version;').getSingle())
                .read<int>('user_version');
        expect(version, 21);
        expect(AppDatabaseMigrations.currentSchemaVersion, 21);
        expect(
          await v20.customSelect('PRAGMA foreign_key_check;').get(),
          isEmpty,
        );

        final bill = await (v20.select(v20.bills)
              ..where((t) => t.id.equals(1)))
            .getSingle();
        expect(bill.totalPaise, 25000);

        final tables = await v20
            .customSelect(
              "SELECT name FROM sqlite_master WHERE type = 'table' "
              "AND name IN ('loyalty_configs', 'loyalty_entries', 'store_credit_entries');",
            )
            .get();
        expect(tables, hasLength(3));

        final loyaltyRepo = LoyaltyRepository(db: v20, clock: clock);
        final config = await loyaltyRepo.getConfig();
        expect(config.enabled, isFalse);
        expect(config.pointValuePaise, 100);
        expect(config.earnSpendStepPaise, 10000);

        // CHECK constraint rejects 0-point entries.
        await expectLater(
          v20.customInsert(
            'INSERT INTO loyalty_entries '
            '(customer_id, entry_type, signed_points, point_value_paise_snapshot, paise_equivalent, created_at) '
            "VALUES (1, 'adjust', 0, 100, 0, '2026-12-15T10:00:00Z');",
          ),
          throwsA(anything),
        );
      } finally {
        await v20.close();
      }
    });

    test(
      'enforces SUM(signed_points) and SUM(signed_paise) conservation across earn, redeem, store-credit top-up, cancel, sales return, and FIFO expiry',
      () async {
        final dbFile = File(p.join(tempDir.path, 'loyalty_lifecycle.sqlite'));
        final db = AppDatabase(NativeDatabase(dbFile));
        try {
          final shopRepo = ShopRepository(db: db);
          await shopRepo.saveInitialSetup(
            name: 'Anand Kirana',
            language: 'en',
            pin: '1234',
          );

          final customerRepo = CustomerRepository(db: db);
          final customer = await customerRepo.createCustomer(
            name: 'Suresh',
            phone: '9876543210',
          );

          final productRepo = ProductRepository(db: db);
          final rice = await productRepo.upsertProduct(
            const ProductUpsertInput(
              name: 'Basmati Rice',
              unit: ProductUnit.piece,
              pricePaise: 10000, // ₹100
              costPaise: 8000,
              stockQty: 50,
            ),
          );

          final loyaltyRepo = LoyaltyRepository(db: db, clock: clock);
          await loyaltyRepo.saveConfig(
            const LoyaltyPolicy(
              enabled: true,
              earnSpendStepPaise: 10000, // ₹100 -> 5 pts
              earnPointsPerStep: 5,
              minBillPaiseForEarn: 10000,
              pointValuePaise: 100, // 1 pt = ₹1.00
              maxRedeemBps: 5000, // max 50% of bill
              minRedeemPoints: 2,
              expiryDays: 30,
              allowEarnOnKhata: false,
            ),
          );

          final billRepo = BillRepository(db: db, clock: clock);
          final returnsRepo = ReturnsRepository(db: db, clock: clock);

          // 1. Bill 1: ₹400 Cash+UPI -> earns 20 pts (expires 2027-01-14).
          final b1 = await billRepo.saveBill(
            CheckoutDraft(
              lines: <CartLine>[
                CartLine(
                  productId: rice.id,
                  nameSnapshot: rice.name,
                  unit: ProductUnit.piece,
                  unitPricePaise: 10000,
                  qty: 4,
                ),
              ],
              discountPaise: 0,
              cashPaise: 25000,
              upiPaise: 15000,
              khataPaise: 0,
              customerId: customer.id,
            ),
          );
          expect(b1.loyaltyEarnedPoints, 20);

          var wallet = (await loyaltyRepo.getCustomerWallet(customer.id))!;
          expect(wallet.pointsBalance, 20);
          expect(wallet.redeemablePoints, 20);

          // 2. Top up ₹50 store credit via UPI + convert 5 pts -> ₹5 store credit.
          await loyaltyRepo.issueStoreCreditAdvance(
            customerId: customer.id,
            amountPaise: 5000,
            method: 'upi',
          );
          await loyaltyRepo.convertPointsToStoreCredit(
            customerId: customer.id,
            points: 5,
          );
          wallet = (await loyaltyRepo.getCustomerWallet(customer.id))!;
          expect(wallet.pointsBalance, 15);
          expect(wallet.storeCreditPaise, 5500);

          // 3. Bill 2: ₹300 total -> redeem 10 pts (₹10) + ₹50 store credit + ₹100 cash + ₹100 upi + ₹40 khata.
          // Eligible cash+upi = ₹200 -> earns 10 pts!
          clock.current = DateTime.utc(2026, 12, 20, 10, 0);
          final b2 = await billRepo.saveBill(
            CheckoutDraft(
              lines: <CartLine>[
                CartLine(
                  productId: rice.id,
                  nameSnapshot: rice.name,
                  unit: ProductUnit.piece,
                  unitPricePaise: 10000,
                  qty: 3,
                ),
              ],
              discountPaise: 0,
              cashPaise: 10000,
              upiPaise: 10000,
              khataPaise: 4000,
              loyaltyPointsToRedeem: 10,
              storeCreditPaise: 5000,
              customerId: customer.id,
            ),
          );
          expect(b2.loyaltyRedeemedPoints, 10);
          expect(b2.loyaltyRedeemedPaise, 1000);
          expect(b2.storeCreditRedeemedPaise, 5000);
          expect(b2.loyaltyEarnedPoints, 10);

          wallet = (await loyaltyRepo.getCustomerWallet(customer.id))!;
          expect(wallet.pointsBalance, 15); // 15 - 10 + 10 = 15
          expect(wallet.storeCreditPaise, 500); // 5500 - 5000 = 500

          // Accounting ledger & trial balance must have 0 variance with 5-way tender.
          final reportsRepo = ReportsRepository(db: db, clock: clock);
          final book = await reportsRepo.fetchCashBankBook(
            ReportDateRange(
              startDate: DateTime(2026, 12, 20),
              endDateInclusive: DateTime(2026, 12, 20),
            ),
          );
          final report = AccountingInvariantVerifier.verifyLedgerBook(book);
          expect(report.isValid, isTrue, reason: '${report.violations}');

          // 4. Cancel Bill 2 -> reverses +10 earned (-10), restores -10 redeemed (+10), restores ₹50 store credit (+5000).
          final cancelSummary = await billRepo.cancelBill(
            billId: b2.bill.id,
            pin: '1234',
          );
          expect(cancelSummary.loyaltyClawedBackPoints, 10);
          expect(cancelSummary.loyaltyRestoredPoints, 10);
          expect(cancelSummary.storeCreditRestoredPaise, 5000);

          wallet = (await loyaltyRepo.getCustomerWallet(customer.id))!;
          expect(wallet.pointsBalance, 15);
          expect(wallet.storeCreditPaise, 5500);

          // 5. Partial return of 1 unit (₹100 of ₹400 = 25%) on Bill 1 (earned 20 pts -> claw back 5 pts).
          await returnsRepo.processReturn(
            SalesReturnDraft(
              originalBillId: b1.bill.id,
              items: <ReturnLineRequest>[
                ReturnLineRequest(
                  billItemId: b1.items.single.id,
                  qtyReturned: 1,
                ),
              ],
              cashRefundPaise: 10000,
              upiRefundPaise: 0,
              khataCreditPaise: 0,
            ),
            pin: '1234',
          );
          wallet = (await loyaltyRepo.getCustomerWallet(customer.id))!;
          expect(wallet.pointsBalance, 10); // 15 - 5 = 10

          // 6. Advance clock past Bill 1's 30-day expiry (2027-01-15) -> FIFO sweep expires remaining 0?
          // Wait: Bill 1 earned 20 pts. 5 pts converted + 10 pts redeemed + 10 restored - 5 return clawback = 10 pts left.
          // Total debits = 5 (convert) + 10 (redeem) + 5 (return clawback) = 20; restores = 10 -> net FIFO debits = 10 -> 10 pts remain on Bill 1 lot!
          final expired = await loyaltyRepo.sweepExpiredPoints(
            customerId: customer.id,
            asOf: DateTime.utc(2027, 1, 15, 10, 0),
          );
          expect(expired, 10);
          wallet = (await loyaltyRepo.getCustomerWallet(
            customer.id,
            asOf: DateTime.utc(2027, 1, 15, 10, 0),
          ))!;
          expect(wallet.pointsBalance, 0);

          // Re-running sweep is idempotent (0 more expired).
          expect(
            await loyaltyRepo.sweepExpiredPoints(
              customerId: customer.id,
              asOf: DateTime.utc(2027, 1, 16, 10, 0),
            ),
            0,
          );

          // Conservation check across entire SQLite DB must pass with 0 mismatches.
          final conservation = await loyaltyRepo.verifyAllLoyaltyConservation();
          expect(conservation.isConserved, isTrue);
          expect(conservation.mismatches, isEmpty);
        } finally {
          await db.close();
        }
      },
    );

    test('rolls back loyalty and store credit atomically when saveBill throws before commit', () async {
      final dbFile = File(p.join(tempDir.path, 'loyalty_rollback.sqlite'));
      final db = AppDatabase(NativeDatabase(dbFile));
      try {
        await ShopRepository(db: db).saveInitialSetup(
          name: 'Gupta Mart',
          language: 'en',
          pin: '1234',
        );
        final customer = await CustomerRepository(db: db).createCustomer(
          name: 'Meena',
        );
        final product = await ProductRepository(db: db).upsertProduct(
          const ProductUpsertInput(
            name: 'Atta 5kg',
            unit: ProductUnit.piece,
            pricePaise: 25000,
            stockQty: 10,
          ),
        );
        final loyaltyRepo = LoyaltyRepository(db: db, clock: clock);
        await loyaltyRepo.saveConfig(
          LoyaltyPolicy.defaults(enabled: true),
        );
        await loyaltyRepo.adjustLoyaltyPoints(
          customerId: customer.id,
          signedPoints: 20,
        );
        await loyaltyRepo.issueStoreCreditAdvance(
          customerId: customer.id,
          amountPaise: 5000,
          method: 'cash',
        );

        final billRepo = BillRepository(db: db, clock: clock);
        await expectLater(
          billRepo.saveBill(
            CheckoutDraft(
              lines: <CartLine>[
                CartLine(
                  productId: product.id,
                  nameSnapshot: product.name,
                  unit: ProductUnit.piece,
                  unitPricePaise: 25000,
                  qty: 1,
                ),
              ],
              discountPaise: 0,
              cashPaise: 15000,
              upiPaise: 0,
              khataPaise: 0,
              loyaltyPointsToRedeem: 50,
              storeCreditPaise: 5000,
              customerId: customer.id,
            ),
            onBeforeCommit: (_) async {
              throw const StorageFailure('Simulated disk crash');
            },
          ),
          throwsA(isA<ValidationFailure>()),
        );

        // Retry with valid 10 pts + 5000 store credit + 19000 cash + simulated crash.
        await expectLater(
          billRepo.saveBill(
            CheckoutDraft(
              lines: <CartLine>[
                CartLine(
                  productId: product.id,
                  nameSnapshot: product.name,
                  unit: ProductUnit.piece,
                  unitPricePaise: 25000,
                  qty: 1,
                ),
              ],
              discountPaise: 0,
              cashPaise: 19000,
              upiPaise: 0,
              khataPaise: 0,
              loyaltyPointsToRedeem: 10,
              storeCreditPaise: 5000,
              customerId: customer.id,
            ),
            onBeforeCommit: (_) async {
              throw const StorageFailure('Simulated disk crash');
            },
          ),
          throwsA(isA<StorageFailure>()),
        );

        final wallet = (await loyaltyRepo.getCustomerWallet(customer.id))!;
        expect(wallet.pointsBalance, 20);
        expect(wallet.storeCreditPaise, 5000);
        expect((await loyaltyRepo.verifyAllLoyaltyConservation()).isConserved, isTrue);
      } finally {
        await db.close();
      }
    });
  });
}
