// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:io';

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/sync/hlc.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/database/migrations.dart';
import 'package:billbench/data/database/tables/branch_tables.dart';
import 'package:billbench/domain/sync/branch_namespace.dart';
import 'package:billbench/domain/sync/crdt_counter.dart';
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

class _RawV20Database extends AppDatabase {
  _RawV20Database(super.executor);

  @override
  int get schemaVersion => 20;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (Migrator m) async {
          await customStatement('PRAGMA foreign_keys = OFF;');
          await customStatement('''
            CREATE TABLE shop (
              id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
              name TEXT NOT NULL,
              phone TEXT NULL,
              address TEXT NULL,
              upi_id TEXT NULL,
              language TEXT NOT NULL DEFAULT 'hi',
              pin_hash TEXT NULL
            );
          ''');
          await customStatement('''
            CREATE TABLE products (
              id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
              name TEXT NOT NULL,
              local_name TEXT NULL,
              unit TEXT NOT NULL,
              price_paise INTEGER NOT NULL,
              cost_paise INTEGER NULL,
              barcode TEXT NULL,
              stock_qty INTEGER NOT NULL DEFAULT 0,
              low_stock_qty INTEGER NOT NULL DEFAULT 0,
              image_path TEXT NULL,
              active INTEGER NOT NULL DEFAULT 1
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
              customer_id INTEGER NULL,
              staff_id INTEGER NULL,
              subtotal_paise INTEGER NOT NULL,
              discount_paise INTEGER NOT NULL DEFAULT 0,
              misc_charges_paise INTEGER NOT NULL DEFAULT 0,
              misc_charge_label TEXT NULL,
              round_off_paise INTEGER NOT NULL DEFAULT 0,
              total_paise INTEGER NOT NULL,
              status TEXT NOT NULL DEFAULT 'final'
            );
          ''');
          await customStatement('''
            CREATE TABLE payments (
              id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
              bill_id INTEGER NULL,
              customer_id INTEGER NULL,
              method TEXT NOT NULL,
              amount_paise INTEGER NOT NULL,
              paid_at TEXT NOT NULL
            );
          ''');
          await customStatement('''
            CREATE TABLE khata_entries (
              id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
              customer_id INTEGER NOT NULL,
              bill_id INTEGER NULL,
              payment_id INTEGER NULL,
              amount_paise INTEGER NOT NULL,
              created_at TEXT NOT NULL,
              note TEXT NULL
            );
          ''');
          await customStatement('''
            CREATE TABLE stock_movements (
              id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
              product_id INTEGER NOT NULL,
              qty_change INTEGER NOT NULL,
              reason TEXT NOT NULL,
              bill_id INTEGER NULL,
              created_at TEXT NOT NULL
            );
          ''');
          await customStatement('''
            CREATE TABLE day_closings (
              id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
              business_date TEXT NOT NULL UNIQUE,
              opening_cash_paise INTEGER NOT NULL,
              cash_out_paise INTEGER NOT NULL DEFAULT 0,
              expected_cash_paise INTEGER NOT NULL,
              counted_cash_paise INTEGER NOT NULL,
              note TEXT NULL
            );
          ''');
          await customStatement('''
            CREATE TABLE cash_shifts (
              id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
              staff_id INTEGER NOT NULL,
              opening_cash_paise INTEGER NOT NULL,
              closing_cash_paise INTEGER NULL,
              expected_cash_paise INTEGER NULL,
              variance_paise INTEGER NULL,
              status TEXT NOT NULL DEFAULT 'open',
              opened_at TEXT NOT NULL,
              closed_at TEXT NULL,
              note TEXT NULL
            );
          ''');
          await customStatement('''
            CREATE TABLE shop_expenses (
              id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
              category TEXT NOT NULL,
              amount_paise INTEGER NOT NULL,
              method TEXT NOT NULL DEFAULT 'cash',
              expense_date TEXT NOT NULL,
              note TEXT NULL,
              created_at TEXT NOT NULL
            );
          ''');
          await customStatement('''
            CREATE TABLE purchase_entries (
              id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
              supplier_id INTEGER NULL,
              product_id INTEGER NOT NULL,
              qty INTEGER NOT NULL,
              cost_paise INTEGER NOT NULL,
              expiry_date TEXT NULL,
              created_at TEXT NOT NULL
            );
          ''');
          await customStatement('''
            CREATE TABLE stock_writeoffs (
              id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
              product_id INTEGER NOT NULL,
              qty INTEGER NOT NULL,
              reason TEXT NOT NULL,
              cost_impact_paise INTEGER NOT NULL,
              staff_id INTEGER NULL,
              note TEXT NULL,
              created_at TEXT NOT NULL
            );
          ''');
          await customStatement('''
            CREATE TABLE vendor_ledger_entries (
              id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
              supplier_id INTEGER NOT NULL,
              purchase_entry_id INTEGER NULL,
              amount_paise INTEGER NOT NULL,
              payment_method TEXT NULL,
              note TEXT NULL,
              created_at TEXT NOT NULL
            );
          ''');
          await customStatement('''
            CREATE TABLE sales_returns (
              id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
              return_no TEXT NOT NULL UNIQUE,
              original_bill_id INTEGER NOT NULL,
              customer_id INTEGER NULL,
              refund_method TEXT NOT NULL,
              total_refund_paise INTEGER NOT NULL,
              note TEXT NULL,
              created_at TEXT NOT NULL
            );
          ''');
          await customStatement('''
            CREATE TABLE product_batches (
              id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
              product_id INTEGER NOT NULL,
              batch_no TEXT NOT NULL,
              expiry_date TEXT NULL,
              qty_initial INTEGER NOT NULL DEFAULT 0,
              qty_remaining INTEGER NOT NULL DEFAULT 0,
              mrp_paise INTEGER NOT NULL DEFAULT 0,
              cost_paise INTEGER NOT NULL DEFAULT 0,
              is_opening_backfill INTEGER NOT NULL DEFAULT 0,
              created_at TEXT NOT NULL
            );
          ''');
          await customStatement('''
            CREATE TABLE event_log (
              id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
              event_id TEXT NOT NULL UNIQUE,
              entity_type TEXT NOT NULL,
              entity_id INTEGER NOT NULL,
              event_type TEXT NOT NULL,
              hlc_physical_ms INTEGER NOT NULL,
              hlc_logical INTEGER NOT NULL,
              node_id TEXT NOT NULL,
              payload_json TEXT NOT NULL,
              created_at TEXT NOT NULL
            );
          ''');
          await customStatement('''
            INSERT INTO shop (id, name, phone, address, language)
            VALUES (1, 'Sharma Provision Store', '9810011223', 'Sadar Bazaar', 'hi');
          ''');
          await customStatement('''
            INSERT INTO products (id, name, unit, price_paise, cost_paise, stock_qty, low_stock_qty)
            VALUES (1, 'Toor Dal', 'kg', 16500, 14000, 42000, 5000);
          ''');
          await customStatement('''
            INSERT INTO customers (id, name)
            VALUES (1, 'Ramesh Verma');
          ''');
          await customStatement('''
            INSERT INTO bills (id, bill_no, created_at, customer_id, subtotal_paise, total_paise, status)
            VALUES (1, 'BB-1001', '2026-12-30T10:05:00Z', 1, 16500, 16500, 'final');
          ''');
          await customStatement('''
            INSERT INTO khata_entries (id, customer_id, bill_id, amount_paise, created_at, note)
            VALUES (1, 1, 1, 16500, '2026-12-30T10:05:00Z', 'Credit bill');
          ''');
          await customStatement('''
            INSERT INTO stock_movements (id, product_id, qty_change, reason, bill_id, created_at)
            VALUES (1, 1, -1000, 'sale', 1, '2026-12-30T10:05:00Z');
          ''');
          await customStatement('''
            INSERT INTO event_log (
              id, event_id, entity_type, entity_id, event_type,
              hlc_physical_ms, hlc_logical, node_id, payload_json, created_at
            ) VALUES (
              1, '01944000-0000-7000-8000-000000000001', 'bill', 1, 'bill.created',
              1798625100000, 0, 'counter-local', '{}', '2026-12-30T10:05:00Z'
            );
          ''');
        },
      );
}

Future<void> _createAuthenticV20Database(File dbFile) async {
  final legacyDb = _RawV20Database(NativeDatabase(dbFile));
  try {
    await legacyDb.customSelect('SELECT 1;').get();
  } finally {
    await legacyDb.close();
  }
}

void main() {
  group('Phase 172 Store-ID, Branch Registry & CRDT Namespace', () {
    test('upgrades authentic v20 database to v21 with default branch_id = 1 and backfilled stock', () async {
      final tempDir = await Directory.systemTemp.createTemp('billbench_v21_');
      addTearDown(() async {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });

      final dbFile = File(p.join(tempDir.path, 'legacy_v20.sqlite'));
      await _createAuthenticV20Database(dbFile);

      final db = AppDatabase(NativeDatabase(dbFile));
      addTearDown(db.close);

      expect(AppDatabaseMigrations.currentSchemaVersion, 21);

      final branches = await db.select(db.branches).get();
      expect(branches.length, 1);
      expect(branches.single.id, 1);
      expect(branches.single.branchCode, 'MAIN');
      expect(branches.single.role, BranchRole.headOffice.dbValue);
      expect(branches.single.isPrimary, isTrue);
      expect(branches.single.storeUid, 'sharma-provision-store');

      final bindings = await db.select(db.branchNodeBindings).get();
      expect(bindings.length, 1);
      expect(bindings.single.branchId, 1);
      expect(bindings.single.rawNodeId, 'counter-local');
      expect(
        bindings.single.namespacedNodeId,
        'sharma-provision-store/b1/MAIN/counter-local',
      );
      expect(bindings.single.isLocalDevice, isTrue);

      final balances = await db.select(db.branchStockBalances).get();
      expect(balances.length, 1);
      expect(balances.single.branchId, 1);
      expect(balances.single.productId, 1);
      expect(balances.single.stockQty, 42000);
      expect(balances.single.lowStockQty, 5000);

      final migratedBill = await db.select(db.bills).getSingle();
      expect(migratedBill.branchId, 1);

      final migratedKhata = await db.select(db.khataEntries).getSingle();
      expect(migratedKhata.branchId, 1);

      final migratedMovement = await db.select(db.stockMovements).getSingle();
      expect(migratedMovement.branchId, 1);

      final migratedEvent = await db.select(db.eventLog).getSingle();
      expect(migratedEvent.branchId, 1);
    });

    test('fresh v21 database seeds primary branch and isolates stock per branch for shared global product IDs', () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);

      final primaryBranches = await db.select(db.branches).get();
      expect(primaryBranches.length, 1);
      expect(primaryBranches.single.id, 1);

      final productId = await db.into(db.products).insert(
            ProductsCompanion.insert(
              name: 'Tata Salt',
              unit: ProductUnit.piece.dbValue,
              pricePaise: 2800,
              stockQty: const Value<int>(100),
            ),
          );

      final branch2Id = await db.into(db.branches).insert(
            BranchesCompanion.insert(
              storeUid: primaryBranches.single.storeUid,
              branchCode: 'BR02',
              name: 'Station Road Branch',
              role: Value<String>(BranchRole.outlet.dbValue),
              createdAt: '2026-12-31T08:05:00Z',
              updatedAt: '2026-12-31T08:05:00Z',
            ),
          );

      await db.into(db.branchStockBalances).insert(
            BranchStockBalancesCompanion.insert(
              branchId: 1,
              productId: productId,
              stockQty: const Value<int>(80),
              updatedAt: '2026-12-31T08:05:00Z',
            ),
          );
      await db.into(db.branchStockBalances).insert(
            BranchStockBalancesCompanion.insert(
              branchId: branch2Id,
              productId: productId,
              stockQty: const Value<int>(35),
              updatedAt: '2026-12-31T08:05:00Z',
            ),
          );

      final b1Stock = await (db.select(db.branchStockBalances)
            ..where(
              ($BranchStockBalancesTable t) =>
                  t.branchId.equals(1) & t.productId.equals(productId),
            ))
          .getSingle();
      final b2Stock = await (db.select(db.branchStockBalances)
            ..where(
              ($BranchStockBalancesTable t) =>
                  t.branchId.equals(branch2Id) & t.productId.equals(productId),
            ))
          .getSingle();

      expect(b1Stock.stockQty, 80);
      expect(b2Stock.stockQty, 35);
    });

    test('BranchNamespace encodes HLC-safe nodeIds and partitions StockCrdtLedger cleanly per branch', () {
      final b1Node = BranchNamespace.formatNodeId(
        storeUid: 'gupta-kirana',
        branchId: 1,
        branchCode: 'MAIN',
        rawNodeId: 'counter-1',
      );
      final b2Node = BranchNamespace.formatNodeId(
        storeUid: 'gupta-kirana',
        branchId: 2,
        branchCode: 'BR02',
        rawNodeId: 'counter-1',
      );

      expect(b1Node, 'gupta-kirana/b1/MAIN/counter-1');
      expect(b2Node, 'gupta-kirana/b2/BR02/counter-1');
      expect(b1Node.contains(':'), isFalse);

      // Verify direct HlcTimestamp compatibility
      final ts = HlcTimestamp(
        physicalMs: 1798625100000,
        logicalCounter: 2,
        nodeId: b2Node,
      );
      expect(HlcTimestamp.parse(ts.encode()), ts);

      final parsedB2 = BranchNamespace.parseNodeId(b2Node);
      expect(parsedB2.storeUid, 'gupta-kirana');
      expect(parsedB2.branchId, 2);
      expect(parsedB2.branchCode, 'BR02');
      expect(parsedB2.rawNodeId, 'counter-1');
      expect(parsedB2.isExplicitNamespace, isTrue);

      final legacy = BranchNamespace.parseNodeId('counter-local');
      expect(legacy.branchId, 1);
      expect(legacy.isExplicitNamespace, isFalse);

      expect(
        () => BranchNamespace.formatNodeId(
          storeUid: 'bad:uid',
          branchId: 1,
          branchCode: 'MAIN',
          rawNodeId: 'c1',
        ),
        throwsA(isA<ValidationFailure>()),
      );

      // Merged CRDT stock ledger across 2 branches sharing productId = 10
      var ledger = StockCrdtLedger()
          .applyOpeningStock(nodeId: b1Node, productId: 10, qty: 100)
          .applySaleDeduction(nodeId: b1Node, productId: 10, qty: 12)
          .applyOpeningStock(nodeId: b2Node, productId: 10, qty: 40)
          .applySaleDeduction(nodeId: b2Node, productId: 10, qty: 5);

      expect(ledger.stockOf(10), 123);
      final perBranch = BranchNamespace.partitionStockByBranch(
        ledger,
        storeUid: 'gupta-kirana',
      );
      expect(perBranch[1]?[10], 88);
      expect(perBranch[2]?[10], 35);
    });
  });
}
