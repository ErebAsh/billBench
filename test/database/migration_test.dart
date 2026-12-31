// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:io';

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/database/migrations.dart';
import 'package:drift/drift.dart'
    show GeneratedDatabase, MigrationStrategy, Migrator, Value, Variable;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

class _LegacyNineTableDb extends AppDatabase {
  _LegacyNineTableDb(super.executor);

  @override
  int get schemaVersion => 1;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (Migrator m) async {
          await m.createTable(shops);
          await m.createTable(products);
          await m.createTable(customers);
          await m.createTable(bills);
          await m.createTable(labels);
          await m.createTable(billItems);
          await m.createTable(payments);
          await m.createTable(khataEntries);
          await m.createTable(stockMovements);
          await m.createIndex(idxBillsDate);
          await m.createIndex(idxKhataCustomer);
        },
        beforeOpen: (_) async {
          await customStatement('PRAGMA foreign_keys = ON;');
        },
      );
}

class _PreV2V1Database extends AppDatabase {
  _PreV2V1Database(super.executor);

  @override
  int get schemaVersion => 1;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (Migrator m) async {
          await m.createTable(shops);
          await customStatement('''
            CREATE TABLE products (
              id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
              name TEXT NOT NULL,
              local_name TEXT NULL,
              unit TEXT NOT NULL DEFAULT 'pcs',
              price_paise INTEGER NOT NULL CHECK (price_paise >= 0),
              barcode TEXT NULL UNIQUE,
              stock_qty INTEGER NOT NULL DEFAULT 0 CHECK (stock_qty >= 0),
              low_stock_qty INTEGER NOT NULL DEFAULT 0 CHECK (low_stock_qty >= 0),
              image_path TEXT NULL,
              active INTEGER NOT NULL DEFAULT 1 CHECK (active IN (0, 1))
            );
          ''');
          await m.createTable(productAliases);
          await m.createTable(labels);
          await m.createTable(customers);
          await m.createTable(bills);
          await m.createTable(billItems);
          await m.createTable(payments);
          await m.createTable(khataEntries);
          await m.createTable(stockMovements);
          await m.createTable(dayClosings);
          await m.createIndex(idxProductsActiveName);
          await m.createIndex(idxBillsDate);
          await m.createIndex(idxKhataCustomer);
        },
        beforeOpen: (_) async {
          await customStatement('PRAGMA foreign_keys = ON;');
        },
      );
}

class _UpgradableTestDatabase extends AppDatabase {
  _UpgradableTestDatabase(
    super.executor, {
    required this.targetVersion,
    this.stepsOverride = const <int, MigrationStep>{},
  });

  final int targetVersion;
  final Map<int, MigrationStep> stepsOverride;

  @override
  int get schemaVersion => targetVersion;

  @override
  MigrationStrategy get migration => AppDatabaseMigrations.buildMigrationStrategy(
        this,
        stepsOverride: stepsOverride,
      );
}

Future<Set<String>> _readUserTables(GeneratedDatabase db) async {
  final rows = await db
      .customSelect(
        "SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%';",
      )
      .get();
  return rows.map((row) => row.read<String>('name')).toSet();
}

Future<Set<String>> _readUserIndexes(GeneratedDatabase db) async {
  final rows = await db
      .customSelect(
        "SELECT name FROM sqlite_master WHERE type = 'index' AND name NOT LIKE 'sqlite_%';",
      )
      .get();
  return rows.map((row) => row.read<String>('name')).toSet();
}

Future<int> _readUserVersion(GeneratedDatabase db) async {
  final row = await db.customSelect('PRAGMA user_version;').getSingle();
  return row.read<int>('user_version');
}

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('billbench_migration_');
  });

  tearDown(() async {
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  test(
    'upgrades populated 9-table SQLite file to add product_aliases, day_closings, and product index without data loss',
    () async {
      final dbFile = File('${tempDir.path}/legacy_nine_table.sqlite');
      final legacyDb = _LegacyNineTableDb(NativeDatabase(dbFile));
      late int productId;
      late int customerId;
      late int billId;

      try {
        await legacyDb.into(legacyDb.shops).insert(
              ShopsCompanion.insert(
                id: const Value<int>(1),
                name: 'Lakshmi General Store',
              ),
            );
        productId = await legacyDb.into(legacyDb.products).insert(
              ProductsCompanion.insert(
                name: 'Toor Dal',
                unit: 'kg',
                pricePaise: 14500,
                stockQty: const Value<int>(30),
              ),
            );
        customerId = await legacyDb.into(legacyDb.customers).insert(
              CustomersCompanion.insert(name: 'Ramesh Verma'),
            );
        billId = await legacyDb.into(legacyDb.bills).insert(
              BillsCompanion.insert(
                billNo: 'INV-2026-0001',
                createdAt: '2026-12-06T08:30:00Z',
                customerId: Value<int?>(customerId),
                subtotalPaise: 29000,
                totalPaise: 29000,
              ),
            );
        await legacyDb.into(legacyDb.billItems).insert(
              BillItemsCompanion.insert(
                billId: billId,
                productId: productId,
                nameSnapshot: 'Toor Dal',
                qty: 2,
                unitPricePaise: 14500,
                lineTotalPaise: 29000,
              ),
            );
        await legacyDb.into(legacyDb.khataEntries).insert(
              KhataEntriesCompanion.insert(
                customerId: customerId,
                billId: Value<int?>(billId),
                amountPaise: 29000,
                createdAt: '2026-12-06T08:30:00Z',
              ),
            );

        final legacyTables = await _readUserTables(legacyDb);
        expect(legacyTables.contains('product_aliases'), isFalse);
        expect(legacyTables.contains('day_closings'), isFalse);
      } finally {
        await legacyDb.close();
      }

      final upgradedDb = _UpgradableTestDatabase(
        NativeDatabase(dbFile),
        targetVersion: 2,
        stepsOverride: <int, MigrationStep>{
          2: (Migrator m, GeneratedDatabase db) async {
            final appDb = db as AppDatabase;
            await m.createTable(appDb.productAliases);
            await m.createTable(appDb.dayClosings);
            await m.createIndex(appDb.idxProductsActiveName);
          },
        },
      );

      try {
        expect(await _readUserVersion(upgradedDb), 2);
        final tables = await _readUserTables(upgradedDb);
        expect(
          tables,
          containsAll(<String>[
            'shop',
            'products',
            'product_aliases',
            'labels',
            'customers',
            'bills',
            'bill_items',
            'payments',
            'khata_entries',
            'stock_movements',
            'day_closings',
          ]),
        );

        final indexes = await _readUserIndexes(upgradedDb);
        expect(indexes, contains('idx_products_active_name'));

        final shopRow =
            await upgradedDb.select(upgradedDb.shops).getSingle();
        expect(shopRow.name, 'Lakshmi General Store');

        final productRow =
            await upgradedDb.select(upgradedDb.products).getSingle();
        expect(productRow.pricePaise, 14500);
        expect(productRow.stockQty, 30);

        final billRow = await upgradedDb.select(upgradedDb.bills).getSingle();
        expect(billRow.billNo, 'INV-2026-0001');
        expect(billRow.totalPaise, 29000);

        await upgradedDb.into(upgradedDb.productAliases).insert(
              ProductAliasesCompanion.insert(
                productId: productId,
                alias: 'arhar dal',
                language: 'hi',
              ),
            );
        await upgradedDb.into(upgradedDb.dayClosings).insert(
              DayClosingsCompanion.insert(
                businessDate: '2026-12-06',
                openingCashPaise: 50000,
                expectedCashPaise: 79000,
                countedCashPaise: 79000,
              ),
            );

        expect(
          await upgradedDb.customSelect('PRAGMA foreign_key_check;').get(),
          isEmpty,
        );
      } finally {
        await upgradedDb.close();
      }
    },
  );

  test(
    'runs sequential step-by-step v1 -> v2 -> v3 upgrade while preserving v1 rows and paise sums',
    () async {
      final dbFile = File('${tempDir.path}/v1_to_v3.sqlite');
      final v1Db = _UpgradableTestDatabase(
        NativeDatabase(dbFile),
        targetVersion: 1,
      );
      late int customerId;

      try {
        expect(v1Db.schemaVersion, 1);

        await v1Db.into(v1Db.shops).insert(
              ShopsCompanion.insert(
                id: const Value<int>(1),
                name: 'Sharma Kirana',
              ),
            );
        final sugarId = await v1Db.into(v1Db.products).insert(
              ProductsCompanion.insert(
                name: 'Sugar',
                unit: 'kg',
                pricePaise: 4400,
                stockQty: const Value<int>(25),
              ),
            );
        await v1Db.into(v1Db.productAliases).insert(
              ProductAliasesCompanion.insert(
                productId: sugarId,
                alias: 'chini',
                language: 'hi',
              ),
            );
        customerId = await v1Db.into(v1Db.customers).insert(
              CustomersCompanion.insert(name: 'Asha Devi'),
            );
        final billId = await v1Db.into(v1Db.bills).insert(
              BillsCompanion.insert(
                billNo: 'INV-2026-0101',
                createdAt: '2026-12-06T09:15:00Z',
                customerId: Value<int?>(customerId),
                subtotalPaise: 8800,
                totalPaise: 8800,
              ),
            );
        await v1Db.into(v1Db.khataEntries).insert(
              KhataEntriesCompanion.insert(
                customerId: customerId,
                billId: Value<int?>(billId),
                amountPaise: 8800,
                createdAt: '2026-12-06T09:15:00Z',
              ),
            );
        await v1Db.into(v1Db.khataEntries).insert(
              KhataEntriesCompanion.insert(
                customerId: customerId,
                amountPaise: -3000,
                createdAt: '2026-12-06T10:00:00Z',
              ),
            );
      } finally {
        await v1Db.close();
      }

      final executedVersions = <int>[];
      final v3Db = _UpgradableTestDatabase(
        NativeDatabase(dbFile),
        targetVersion: 3,
        stepsOverride: <int, MigrationStep>{
          2: (Migrator _, GeneratedDatabase db) async {
            executedVersions.add(2);
            await db.customStatement(
              'ALTER TABLE customers ADD COLUMN note TEXT;',
            );
          },
          3: (Migrator _, GeneratedDatabase db) async {
            executedVersions.add(3);
            await db.customStatement(
              'CREATE TABLE app_meta (key TEXT PRIMARY KEY, value TEXT NOT NULL);',
            );
          },
        },
      );

      try {
        expect(await _readUserVersion(v3Db), 3);
        expect(executedVersions, <int>[2, 3]);

        final shopRow = await v3Db.select(v3Db.shops).getSingle();
        expect(shopRow.name, 'Sharma Kirana');

        final productRow = await v3Db.select(v3Db.products).getSingle();
        expect(productRow.name, 'Sugar');
        expect(productRow.pricePaise, 4400);

        final khataSumRow = await v3Db
            .customSelect('SELECT SUM(amount_paise) AS balance FROM khata_entries;')
            .getSingle();
        expect(khataSumRow.read<int>('balance'), 5800);

        await v3Db.customStatement(
          'UPDATE customers SET note = ? WHERE id = ?;',
          <Object>['Regular morning buyer', customerId],
        );
        await v3Db.customStatement(
          'INSERT INTO app_meta (key, value) VALUES (?, ?);',
          <Object>['last_backup', '2026-12-06'],
        );

        final noteRow = await v3Db
            .customSelect(
              'SELECT note FROM customers WHERE id = ?;',
              variables: <Variable<Object>>[Variable.withInt(customerId)],
            )
            .getSingle();
        expect(noteRow.read<String?>('note'), 'Regular morning buyer');

        expect(
          await v3Db.customSelect('PRAGMA foreign_key_check;').get(),
          isEmpty,
        );
      } finally {
        await v3Db.close();
      }
    },
  );

  test(
    'rejects schema downgrades and missing migration steps with StorageFailure without wiping data',
    () async {
      final dbFile = File('${tempDir.path}/guard_checks.sqlite');
      final v2Db = _UpgradableTestDatabase(
        NativeDatabase(dbFile),
        targetVersion: 2,
        stepsOverride: <int, MigrationStep>{
          2: (Migrator _, GeneratedDatabase db) async {
            await db.customStatement(
              'CREATE TABLE app_meta (key TEXT PRIMARY KEY, value TEXT NOT NULL);',
            );
          },
        },
      );

      try {
        await v2Db.into(v2Db.shops).insert(
              ShopsCompanion.insert(
                id: const Value<int>(1),
                name: 'Guard Test Mart',
              ),
            );
      } finally {
        await v2Db.close();
      }

      // Opening a v2 file with targetVersion = 1 triggers a downgrade rejection.
      final downgradedDb = _UpgradableTestDatabase(
        NativeDatabase(dbFile),
        targetVersion: 1,
      );
      try {
        await expectLater(
          downgradedDb.select(downgradedDb.shops).get(),
          throwsA(isA<StorageFailure>()),
        );
      } finally {
        await downgradedDb.close();
      }

      // Reopening at v2 confirms original data survived intact.
      final verifiedDb = _UpgradableTestDatabase(
        NativeDatabase(dbFile),
        targetVersion: 2,
        stepsOverride: <int, MigrationStep>{
          2: (Migrator _, GeneratedDatabase _) async {},
        },
      );
      try {
        final shopRow = await verifiedDb.select(verifiedDb.shops).getSingle();
        expect(shopRow.name, 'Guard Test Mart');

        final migrator = verifiedDb.createMigrator();
        await expectLater(
          AppDatabaseMigrations.runStepByStepUpgrade(
            migrator: migrator,
            db: verifiedDb,
            from: 1,
            to: 3,
            stepsOverride: <int, MigrationStep>{
              3: (Migrator _, GeneratedDatabase _) async {},
            },
          ),
          throwsA(
            isA<StorageFailure>().having(
              (StorageFailure f) => f.message,
              'message',
              contains('version 2'),
            ),
          ),
        );
      } finally {
        await verifiedDb.close();
      }
    },
  );

  test(
    'aborts upgrade with StorageFailure if post-migration foreign_key_check finds violations',
    () async {
      final dbFile = File('${tempDir.path}/fk_check_guard.sqlite');
      final db = AppDatabase(NativeDatabase(dbFile));
      try {
        await db.into(db.shops).insert(
              ShopsCompanion.insert(
                id: const Value<int>(1),
                name: 'FK Check Shop',
              ),
            );

        // Temporarily disable FK checks to simulate a broken migration script
        // inserting an orphan row before runStepByStepUpgrade runs its audit.
        await db.customStatement('PRAGMA foreign_keys = OFF;');
        await db.customStatement(
          "INSERT INTO product_aliases (product_id, alias, language) VALUES (9999, 'orphan', 'en');",
        );
        await db.customStatement('PRAGMA foreign_keys = ON;');

        final migrator = db.createMigrator();
        await expectLater(
          AppDatabaseMigrations.runStepByStepUpgrade(
            migrator: migrator,
            db: db,
            from: 1,
            to: 2,
            stepsOverride: <int, MigrationStep>{
              2: (Migrator _, GeneratedDatabase _) async {},
            },
          ),
          throwsA(
            isA<StorageFailure>().having(
              (StorageFailure f) => f.message,
              'message',
              contains('foreign-key violation'),
            ),
          ),
        );
      } finally {
        await db.close();
      }
    },
  );

  test(
    'upgrades real pre-v2 database to v2 preserving rows and adding purchase tables and cost_paise',
    () async {
      final dbFile = File('${tempDir.path}/real_v1_to_v2.sqlite');
      final v1Db = _PreV2V1Database(NativeDatabase(dbFile));
      late int productId;
      late int customerId;

      try {
        expect(await _readUserVersion(v1Db), 1);

        final v1Columns = await v1Db
            .customSelect('PRAGMA table_info(products);')
            .get();
        expect(
          v1Columns.map((row) => row.read<String>('name')).contains('cost_paise'),
          isFalse,
        );
        final v1Tables = await _readUserTables(v1Db);
        expect(v1Tables.contains('suppliers'), isFalse);
        expect(v1Tables.contains('purchase_entries'), isFalse);

        await v1Db.into(v1Db.shops).insert(
              ShopsCompanion.insert(
                id: const Value<int>(1),
                name: 'Verma Kirana',
              ),
            );
        productId = await v1Db.into(v1Db.products).insert(
              ProductsCompanion.insert(
                name: 'Mustard Oil 1L',
                unit: 'litre',
                pricePaise: 17500,
                stockQty: const Value<int>(14),
              ),
            );
        customerId = await v1Db.into(v1Db.customers).insert(
              CustomersCompanion.insert(name: 'Ramesh Prasad'),
            );
        final billId = await v1Db.into(v1Db.bills).insert(
              BillsCompanion.insert(
                billNo: 'INV-2026-0201',
                createdAt: '2026-12-06T11:00:00Z',
                customerId: Value<int?>(customerId),
                subtotalPaise: 35000,
                totalPaise: 35000,
              ),
            );
        await v1Db.into(v1Db.khataEntries).insert(
              KhataEntriesCompanion.insert(
                customerId: customerId,
                billId: Value<int?>(billId),
                amountPaise: 35000,
                createdAt: '2026-12-06T11:00:00Z',
              ),
            );
      } finally {
        await v1Db.close();
      }

      final v2Db = AppDatabase(NativeDatabase(dbFile));
      try {
        expect(await _readUserVersion(v2Db), AppDatabaseMigrations.currentSchemaVersion);
        expect(v2Db.schemaVersion, AppDatabaseMigrations.currentSchemaVersion);
        final customerCols = await v2Db
            .customSelect('PRAGMA table_info(customers);')
            .get();
        expect(
          customerCols.map((row) => row.read<String>('name')).contains('is_pinned'),
          isTrue,
        );

        final v2Columns = await v2Db
            .customSelect('PRAGMA table_info(products);')
            .get();
        expect(
          v2Columns.map((row) => row.read<String>('name')).contains('cost_paise'),
          isTrue,
        );

        final tables = await _readUserTables(v2Db);
        expect(
          tables,
          containsAll(<String>[
            'suppliers',
            'purchase_entries',
            'event_log',
            'active_cart_header',
            'active_cart_lines',
            'parked_carts',
            'price_lists',
            'price_tier_rules',
            'customer_price_lists',
            'promo_schemes',
            'promo_scheme_components',
            'sales_returns',
            'sales_return_items',
            'stock_writeoffs',
            'price_history',
            'staff_profiles',
            'cash_shifts',
            'security_audit_log',
            'shop_expenses',
            'vendor_ledger_entries',
            'fiscal_year_closings',
            'fiscal_year_opening_balances',
            'product_batches',
            'batch_allocations',
            'loyalty_configs',
            'loyalty_entries',
            'store_credit_entries',
          ]),
        );

        final indexes = await _readUserIndexes(v2Db);
        expect(
          indexes,
          containsAll(<String>[
            'idx_purchase_entries_product',
            'idx_purchase_entries_supplier',
            'idx_purchase_entries_expiry',
            'idx_event_log_hlc',
            'idx_event_log_entity',
            'idx_active_cart_lines_order',
            'idx_parked_carts_created',
            'idx_price_lists_active',
            'idx_price_tier_rules_lookup',
            'idx_customer_price_lists_list',
            'idx_promo_schemes_active',
            'idx_promo_components_scheme',
            'idx_sales_returns_bill',
            'idx_sales_return_items_bill_item',
            'idx_stock_writeoffs_product',
            'idx_stock_writeoffs_reason',
            'idx_price_history_product_time',
            'idx_staff_profiles_role_active',
            'idx_cash_shifts_status_opened',
            'idx_cash_shifts_staff',
            'idx_audit_log_type_time',
            'idx_audit_log_actor_time',
            'idx_bills_staff_date',
            'idx_shop_expenses_date_status',
            'idx_shop_expenses_closing',
            'idx_vendor_ledger_supplier_date',
            'idx_vendor_ledger_type_date',
            'idx_fy_closings_dates',
            'idx_fy_openings_closing',
            'idx_fy_openings_date_entity',
            'idx_product_batches_fefo',
            'idx_product_batches_batch_no',
            'idx_product_batches_purchase',
            'idx_batch_allocations_batch',
            'idx_batch_allocations_bill',
            'idx_batch_allocations_product',
            'idx_loyalty_entries_customer_time',
            'idx_loyalty_entries_bill',
            'idx_loyalty_entries_expiry',
            'idx_store_credit_customer_time',
            'idx_store_credit_bill',
          ]),
        );

        // Re-running v4..v20 upgrade steps must remain safe and idempotent.
        await AppDatabaseMigrations.steps[4]!(v2Db.createMigrator(), v2Db);
        await AppDatabaseMigrations.steps[5]!(v2Db.createMigrator(), v2Db);
        await AppDatabaseMigrations.steps[6]!(v2Db.createMigrator(), v2Db);
        await AppDatabaseMigrations.steps[7]!(v2Db.createMigrator(), v2Db);
        await AppDatabaseMigrations.steps[8]!(v2Db.createMigrator(), v2Db);
        await AppDatabaseMigrations.steps[9]!(v2Db.createMigrator(), v2Db);
        await AppDatabaseMigrations.steps[10]!(v2Db.createMigrator(), v2Db);
        await AppDatabaseMigrations.steps[11]!(v2Db.createMigrator(), v2Db);
        await AppDatabaseMigrations.steps[12]!(v2Db.createMigrator(), v2Db);
        await AppDatabaseMigrations.steps[13]!(v2Db.createMigrator(), v2Db);
        await AppDatabaseMigrations.steps[14]!(v2Db.createMigrator(), v2Db);
        await AppDatabaseMigrations.steps[15]!(v2Db.createMigrator(), v2Db);
        await AppDatabaseMigrations.steps[16]!(v2Db.createMigrator(), v2Db);
        await AppDatabaseMigrations.steps[17]!(v2Db.createMigrator(), v2Db);
        await AppDatabaseMigrations.steps[18]!(v2Db.createMigrator(), v2Db);
        await AppDatabaseMigrations.steps[19]!(v2Db.createMigrator(), v2Db);
        await AppDatabaseMigrations.steps[20]!(v2Db.createMigrator(), v2Db);

        final billCols =
            await v2Db.customSelect('PRAGMA table_info(bills);').get();
        expect(
          billCols.map((row) => row.read<String>('name')),
          containsAll(<String>[
            'misc_charges_paise',
            'misc_charge_label',
            'round_off_paise',
            'staff_id',
          ]),
        );

        final product = await v2Db.select(v2Db.products).getSingle();
        expect(product.id, productId);
        expect(product.name, 'Mustard Oil 1L');
        expect(product.pricePaise, 17500);
        expect(product.costPaise, isNull);
        expect(product.stockQty, 14);

        final khataSumRow = await v2Db
            .customSelect('SELECT SUM(amount_paise) AS balance FROM khata_entries;')
            .getSingle();
        expect(khataSumRow.read<int>('balance'), 35000);

        final supplierId = await v2Db.into(v2Db.suppliers).insert(
              SuppliersCompanion.insert(
                name: 'Metro Wholesale',
                phone: const Value<String?>('9876543210'),
              ),
            );
        await v2Db.into(v2Db.purchaseEntries).insert(
              PurchaseEntriesCompanion.insert(
                supplierId: Value<int?>(supplierId),
                productId: productId,
                qty: 20,
                costPaise: 15200,
                expiryDate: const Value<String?>('2027-06-30'),
                createdAt: '2026-12-06T12:00:00Z',
              ),
            );

        final purchases = await v2Db.select(v2Db.purchaseEntries).get();
        expect(purchases, hasLength(1));
        expect(purchases.single.costPaise, 15200);
        expect(purchases.single.expiryDate, '2027-06-30');

        // Re-running v2 upgrade step must remain safe and idempotent.
        await AppDatabaseMigrations.steps[2]!(v2Db.createMigrator(), v2Db);

        expect(
          await v2Db.customSelect('PRAGMA foreign_key_check;').get(),
          isEmpty,
        );
      } finally {
        await v2Db.close();
      }
    },
  );
}
