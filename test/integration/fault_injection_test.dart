// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:io';
import 'dart:math';

import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/database/db_health_service.dart';
import 'package:billbench/data/database/tables/expense_tables.dart';
import 'package:billbench/data/database/tables/purchase_tables.dart';
import 'package:billbench/data/database/tables/staff_tables.dart';
import 'package:billbench/data/repositories/bill_repository.dart';
import 'package:billbench/data/repositories/customer_repository.dart';
import 'package:billbench/data/repositories/expense_repository.dart';
import 'package:billbench/data/repositories/khata_repository.dart';
import 'package:billbench/data/repositories/label_repository.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/data/repositories/purchase_repository.dart';
import 'package:billbench/data/repositories/reports_repository.dart';
import 'package:billbench/data/repositories/returns_repository.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/data/repositories/vendor_ledger_repository.dart';
import 'package:billbench/domain/accounting/accounting_invariant_verifier.dart';
import 'package:billbench/domain/accounting/fy_rollover_service.dart';
import 'package:billbench/domain/auth/rbac_policy.dart';
import 'package:billbench/domain/pricing/bill_calculator.dart';
import 'package:billbench/domain/pricing/returns_calculator.dart';
import 'package:billbench/services/backup/backup_crypto_v2.dart';
import 'package:billbench/services/backup/backup_restore_service.dart';
import 'package:billbench/services/backup/encrypted_backup_service.dart';
import 'package:billbench/services/security/audit_chain_service.dart';
import 'package:billbench/services/security/device_keystore_service.dart';
import 'package:billbench/services/security/kdf_service.dart';
import 'package:billbench/services/security/pin_hasher.dart';
import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

enum _InjectedFaultKind {
  diskFullEnospc,
  sqliteFull,
  diskIoErr,
  commitFailure,
}

class _InjectedFaultException extends IOException {
  _InjectedFaultException(this.kind, this.detail);

  final _InjectedFaultKind kind;
  final String detail;

  @override
  String toString() => 'InjectedFault(${kind.name}): $detail';
}

/// Deterministic Drift [QueryInterceptor] injecting SQLite full-disk (`ENOSPC`),
/// transient `EIO`, and fail-on-commit power drops against a real file-backed DB.
class _FaultInjectingInterceptor extends QueryInterceptor {
  _FaultInjectingInterceptor(this.dbPath);

  final String dbPath;

  int? _failOnNthWrite;
  bool _failOnNextCommit = false;
  _InjectedFaultKind _armedKind = _InjectedFaultKind.diskFullEnospc;

  int writesSinceArm = 0;
  int injectedFaultCount = 0;
  int committedTransactions = 0;
  int rolledBackTransactions = 0;

  void armWriteFault({
    required int failOnNthWrite,
    _InjectedFaultKind kind = _InjectedFaultKind.diskFullEnospc,
  }) {
    _failOnNthWrite = failOnNthWrite;
    _failOnNextCommit = false;
    _armedKind = kind;
    writesSinceArm = 0;
  }

  void armCommitFault({
    _InjectedFaultKind kind = _InjectedFaultKind.commitFailure,
  }) {
    _failOnNthWrite = null;
    _failOnNextCommit = true;
    _armedKind = kind;
    writesSinceArm = 0;
  }

  void disarm() {
    _failOnNthWrite = null;
    _failOnNextCommit = false;
  }

  Never _throwFault(String op) {
    injectedFaultCount += 1;
    final kind = _armedKind;
    disarm();
    switch (kind) {
      case _InjectedFaultKind.diskFullEnospc:
        throw FileSystemException(
          'No space left on device during $op',
          dbPath,
          const OSError('No space left on device', 28),
        );
      case _InjectedFaultKind.sqliteFull:
        throw _InjectedFaultException(
          kind,
          'SQLITE_FULL: database or disk is full (simulated during $op)',
        );
      case _InjectedFaultKind.diskIoErr:
        throw FileSystemException(
          'Input/output error during $op',
          dbPath,
          const OSError('Input/output error', 5),
        );
      case _InjectedFaultKind.commitFailure:
        throw _InjectedFaultException(
          kind,
          'Power drop / storage stall on $op',
        );
    }
  }

  void _checkWriteFault(String op) {
    final target = _failOnNthWrite;
    if (target == null) return;
    writesSinceArm += 1;
    if (writesSinceArm >= target) {
      _throwFault(op);
    }
  }

  @override
  Future<int> runInsert(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) {
    _checkWriteFault('INSERT');
    return super.runInsert(executor, statement, args);
  }

  @override
  Future<int> runUpdate(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) {
    _checkWriteFault('UPDATE');
    return super.runUpdate(executor, statement, args);
  }

  @override
  Future<int> runDelete(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) {
    _checkWriteFault('DELETE');
    return super.runDelete(executor, statement, args);
  }

  @override
  Future<void> runBatched(
    QueryExecutor executor,
    BatchedStatements statements,
  ) {
    if (statements.statements.isNotEmpty) {
      _checkWriteFault('BATCH');
    }
    return super.runBatched(executor, statements);
  }

  @override
  Future<void> commitTransaction(TransactionExecutor inner) async {
    if (_failOnNextCommit) {
      _throwFault('COMMIT');
    }
    await super.commitTransaction(inner);
    committedTransactions += 1;
  }

  @override
  Future<void> rollbackTransaction(TransactionExecutor inner) async {
    await super.rollbackTransaction(inner);
    rolledBackTransactions += 1;
  }
}

class _InMemoryKv implements SecureKeyValueStorage {
  final Map<String, String> _values = <String, String>{};

  @override
  Future<bool> containsKey(String key) async => _values.containsKey(key);

  @override
  Future<void> delete(String key) async => _values.remove(key);

  @override
  Future<String?> read(String key) async => _values[key];

  @override
  Future<void> write(String key, String value) async => _values[key] = value;
}

class _PowerCutAbort implements Exception {
  const _PowerCutAbort(this.point);

  final String point;

  @override
  String toString() => 'PowerCutAbort($point)';
}

/// Captures exact integer state counts across all critical tables for pre/post comparisons.
class _LedgerSnapshot {
  const _LedgerSnapshot({
    required this.billCount,
    required this.billItemCount,
    required this.paymentCount,
    required this.khataEntryCount,
    required this.khataSumPaise,
    required this.stockMoveCount,
    required this.vendorCount,
    required this.vendorSumPaise,
    required this.expenseCount,
    required this.expenseSumPaise,
    required this.salesReturnCount,
    required this.auditLogCount,
    required this.fyClosingCount,
  });

  final int billCount;
  final int billItemCount;
  final int paymentCount;
  final int khataEntryCount;
  final int khataSumPaise;
  final int stockMoveCount;
  final int vendorCount;
  final int vendorSumPaise;
  final int expenseCount;
  final int expenseSumPaise;
  final int salesReturnCount;
  final int auditLogCount;
  final int fyClosingCount;
}

Future<_LedgerSnapshot> _captureSnapshot(AppDatabase db) async {
  Future<int> count(String table) async {
    final row =
        await db.customSelect('SELECT COUNT(*) AS c FROM $table;').getSingle();
    return row.read<int>('c');
  }

  final khataSumRow = await db
      .customSelect(
        'SELECT COALESCE(SUM(amount_paise), 0) AS s FROM khata_entries;',
      )
      .getSingle();
  final vendorSumRow = await db
      .customSelect(
        'SELECT COALESCE(SUM(signed_amount_paise), 0) AS s FROM vendor_ledger_entries;',
      )
      .getSingle();
  final expenseSumRow = await db
      .customSelect(
        "SELECT COALESCE(SUM(amount_paise), 0) AS s FROM shop_expenses WHERE status = 'posted';",
      )
      .getSingle();

  return _LedgerSnapshot(
    billCount: await count('bills'),
    billItemCount: await count('bill_items'),
    paymentCount: await count('payments'),
    khataEntryCount: await count('khata_entries'),
    khataSumPaise: khataSumRow.read<int>('s'),
    stockMoveCount: await count('stock_movements'),
    vendorCount: await count('vendor_ledger_entries'),
    vendorSumPaise: vendorSumRow.read<int>('s'),
    expenseCount: await count('shop_expenses'),
    expenseSumPaise: expenseSumRow.read<int>('s'),
    salesReturnCount: await count('sales_returns'),
    auditLogCount: await count('security_audit_log'),
    fyClosingCount: await count('fiscal_year_closings'),
  );
}

void _expectSnapshotsIdentical(_LedgerSnapshot before, _LedgerSnapshot after) {
  expect(after.billCount, before.billCount);
  expect(after.billItemCount, before.billItemCount);
  expect(after.paymentCount, before.paymentCount);
  expect(after.khataEntryCount, before.khataEntryCount);
  expect(after.khataSumPaise, before.khataSumPaise);
  expect(after.stockMoveCount, before.stockMoveCount);
  expect(after.vendorCount, before.vendorCount);
  expect(after.vendorSumPaise, before.vendorSumPaise);
  expect(after.expenseCount, before.expenseCount);
  expect(after.expenseSumPaise, before.expenseSumPaise);
  expect(after.salesReturnCount, before.salesReturnCount);
  expect(after.auditLogCount, before.auditLogCount);
  expect(after.fyClosingCount, before.fyClosingCount);
}

/// Runs comprehensive SQLite structural, stock, bill, foreign-key, audit-chain,
/// and double-entry Trial Balance verification across the entire database.
Future<void> _assertFullDatabaseIntegrity({
  required AppDatabase db,
  required ReportsRepository reportsRepo,
  required int startSugarStockGrams,
  required int startRiceStockPcs,
  required int sugarProductId,
  required int riceProductId,
}) async {
  // 1. SQLite PRAGMA integrity_check & foreign_key_check.
  final health = await DbHealthService(db).checkHealth(fullIntegrityCheck: true);
  expect(
    health.isHealthy,
    isTrue,
    reason: 'integrity_check failed: ${health.messages} (${health.errorDetail})',
  );
  expect(
    await db.customSelect('PRAGMA foreign_key_check;').get(),
    isEmpty,
  );

  // 2. Stock conservation: products.stock_qty == SUM(stock_movements.qty_change).
  for (final pair in <(int, int)>[
    (sugarProductId, startSugarStockGrams),
    (riceProductId, startRiceStockPcs),
  ]) {
    final pid = pair.$1;
    final prodRow = await (db.select(db.products)
          ..where(($ProductsTable t) => t.id.equals(pid)))
        .getSingle();
    final sumRow = await db
        .customSelect(
          'SELECT COALESCE(SUM(qty_change), 0) AS net FROM stock_movements WHERE product_id = $pid;',
        )
        .getSingle();
    expect(
      prodRow.stockQty,
      sumRow.read<int>('net'),
      reason: 'Stock mismatch for product #$pid relative to movements log',
    );
    expect(prodRow.stockQty, lessThanOrEqualTo(pair.$2));
  }

  // 3. Bill conservation: every bill equals SUM(bill_items) - discount + misc + roundOff.
  final bills = await db.select(db.bills).get();
  for (final bill in bills) {
    final itemSumRow = await db
        .customSelect(
          'SELECT COALESCE(SUM(line_total_paise), 0) AS s FROM bill_items WHERE bill_id = ${bill.id};',
        )
        .getSingle();
    expect(bill.subtotalPaise, itemSumRow.read<int>('s'));
    expect(
      bill.totalPaise,
      bill.subtotalPaise -
          bill.discountPaise +
          bill.miscChargesPaise +
          bill.roundOffPaise,
    );
  }

  // 4. Security audit log hash chain unbroken.
  final chainReport = await AuditChainService(db: db).verifyChain();
  expect(chainReport.isValid, isTrue, reason: 'Audit chain broken under chaos!');

  // 5. Full double-entry Trial Balance & subsidiary SQLite parity (0 paise variance).
  final fullRange = ReportDateRange(
    startDate: DateTime(2025, 1, 1),
    endDateInclusive: DateTime(2027, 12, 31),
  );
  final book = await reportsRepo.fetchCashBankBook(fullRange);
  final rawKhata = await db
      .customSelect(
        'SELECT COALESCE(SUM(amount_paise), 0) AS s FROM khata_entries;',
      )
      .getSingle();
  final rawVendor = await db
      .customSelect(
        'SELECT COALESCE(SUM(signed_amount_paise), 0) AS s FROM vendor_ledger_entries;',
      )
      .getSingle();
  final violations = AccountingInvariantVerifier.verifySubsidiaryParity(
    book: book,
    rawKhataSumPaise: rawKhata.read<int>('s'),
    rawVendorPayablesSumPaise: rawVendor.read<int>('s'),
  );
  expect(
    violations,
    isEmpty,
    reason: 'Post-chaos accounting violations: $violations',
  );
  expect(book.trialBalanceVariancePaise, 0);
}

void main() {
  late Directory tempDir;
  late File dbFile;
  late FixedClock clock;
  late _FaultInjectingInterceptor faultInterceptor;
  late AppDatabase db;
  late ShopRepository shopRepo;
  late ProductRepository productRepo;
  late CustomerRepository customerRepo;
  late PurchaseRepository purchaseRepo;
  late LabelRepository labelRepo;
  late BillRepository billRepo;
  late KhataRepository khataRepo;
  late ReturnsRepository returnsRepo;
  late ExpenseRepository expenseRepo;
  late VendorLedgerRepository vendorRepo;
  late ReportsRepository reportsRepo;
  late FyRolloverService fyService;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('billbench_chaos_146_');
    dbFile = File(p.join(tempDir.path, 'billbench.sqlite'));
    clock = FixedClock(DateTime(2026, 3, 15, 11, 0));
    faultInterceptor = _FaultInjectingInterceptor(dbFile.path);

    final innerExecutor = NativeDatabase(dbFile);
    db = AppDatabase(innerExecutor.interceptWith(faultInterceptor));

    shopRepo = ShopRepository(
      db: db,
      pinHasher: PinHasher(iterations: 100),
    );
    await shopRepo.saveInitialSetup(
      name: 'Chaos Proof Mart',
      language: 'en',
      pin: '1234',
      upiId: 'chaos@upi',
    );
    productRepo = ProductRepository(db: db, clock: clock);
    customerRepo = CustomerRepository(db: db);
    purchaseRepo = PurchaseRepository(db: db, clock: clock);
    labelRepo = LabelRepository(db: db, clock: clock);
    billRepo = BillRepository(db: db, clock: clock, shopRepository: shopRepo);
    khataRepo = KhataRepository(db: db, clock: clock);
    returnsRepo = ReturnsRepository(
      db: db,
      clock: clock,
      shopRepository: shopRepo,
      billRepository: billRepo,
    );
    expenseRepo = ExpenseRepository(db: db, clock: clock);
    vendorRepo = VendorLedgerRepository(db: db, clock: clock);
    reportsRepo = ReportsRepository(db: db, clock: clock);
    fyService = FyRolloverService(db: db, clock: clock);
  });

  tearDown(() async {
    faultInterceptor.disarm();
    await db.close().timeout(const Duration(seconds: 3), onTimeout: () {});
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  group(
    'Phase 146 Group 1: Mid-Transaction Disk-Full (ENOSPC / SQLITE_FULL / EIO) Fault Injection',
    () {
      test(
        'rolls back partial writes across every Nth statement on ENOSPC/SQLITE_IOERR during saveBill, cancelBill, returns & FY rollover',
        () async {
          final sugar = await productRepo.upsertProduct(
            const ProductUpsertInput(
              name: 'Loose Sugar',
              unit: ProductUnit.kg,
              pricePaise: 4400,
              costPaise: 3800,
              stockQty: 50000,
            ),
          );
          final rice = await productRepo.upsertProduct(
            const ProductUpsertInput(
              name: 'Basmati Pack',
              unit: ProductUnit.piece,
              pricePaise: 12000,
              costPaise: 9500,
              stockQty: 100,
            ),
          );
          final cust = await customerRepo.createCustomer(
            name: 'Ramesh Verma',
            phone: '9876500001',
          );
          final supp = await purchaseRepo.upsertSupplier(
            const SupplierUpsertInput(name: 'Metro Traders', phone: '9800011111'),
          );
          final staffId = await db.into(db.staffProfiles).insert(
                StaffProfilesCompanion.insert(
                  name: 'Owner',
                  role: StaffRole.owner.dbValue,
                  pinHash: 'stub',
                  maxDiscountBps: 10000,
                  createdAt: clock.nowIsoTimestamp(),
                  updatedAt: clock.nowIsoTimestamp(),
                ),
              );
          final ownerActor = StaffActor.roleDefaults(
            id: staffId,
            name: 'Owner',
            role: StaffRole.owner,
          );

          final sl1 = (await labelRepo.createBatchLabels(
            productId: sugar.id,
            qty: 500,
            pricePaise: 2200,
            copyCount: 1,
          ))
              .single;

          // Commit one baseline bill & supplier credit before chaos starts.
          final baselineBill = await billRepo.saveBill(
            CheckoutDraft(
              lines: <CartLine>[
                CartLine(
                  productId: rice.id,
                  nameSnapshot: rice.name,
                  unit: ProductUnit.piece,
                  unitPricePaise: rice.pricePaise,
                  qty: 2,
                ),
              ],
              discountPaise: 0,
              cashPaise: 14000,
              upiPaise: 0,
              khataPaise: 10000,
              customerId: cust.id,
            ),
          );
          await vendorRepo.recordCreditPurchase(
            RecordCreditPurchaseInput(
              supplierId: supp.id,
              amountPaise: 80000,
              entryDate: '2026-03-10',
              invoiceRef: 'M-1',
            ),
          );

          final baselineSnap = await _captureSnapshot(db);

          // 1) Sweep ENOSPC/SQLITE_FULL/EIO faults at steps 1..6 inside split-tender saveBill + SL label:
          for (var nth = 1; nth <= 6; nth++) {
            final kind = _InjectedFaultKind.values[nth % 3];
            faultInterceptor.armWriteFault(failOnNthWrite: nth, kind: kind);

            await expectLater(
              () => billRepo.saveBill(
                CheckoutDraft(
                  lines: <CartLine>[
                    CartLine(
                      productId: rice.id,
                      nameSnapshot: rice.name,
                      unit: ProductUnit.piece,
                      unitPricePaise: rice.pricePaise,
                      qty: 1,
                    ),
                    CartLine(
                      productId: sugar.id,
                      nameSnapshot: sugar.name,
                      unit: ProductUnit.kg,
                      unitPricePaise: sugar.pricePaise,
                      qty: sl1.qty,
                      labelId: sl1.id,
                      lockedLineTotalPaise: sl1.pricePaise,
                    ),
                  ],
                  discountPaise: 200,
                  miscChargesPaise: 500,
                  roundOffPaise: 0,
                  cashPaise: 5000,
                  upiPaise: 4500,
                  khataPaise: 5000,
                  customerId: cust.id,
                ),
              ),
              throwsA(anything),
            );

            _expectSnapshotsIdentical(baselineSnap, await _captureSnapshot(db));
            // Verify weighed label SL1 remained completely unlocked (`soldBillId == null`).
            final refreshedLabel = await (db.select(db.labels)
                  ..where(($LabelsTable t) => t.id.equals(sl1.id)))
                .getSingle();
            expect(refreshedLabel.soldBillId, isNull);
          }

          // 2) Inject Disk-Full right at COMMIT inside Khata repayment, Expense, Vendor payment,
          //    Return, Bill Cancellation, and FY Close -> every single one must roll back atomically!
          faultInterceptor.armCommitFault();
          await expectLater(
            () => khataRepo.recordRepayment(
              customerId: cust.id,
              amountPaise: 5000,
              method: 'cash',
            ),
            throwsA(isA<_InjectedFaultException>()),
          );
          _expectSnapshotsIdentical(baselineSnap, await _captureSnapshot(db));

          faultInterceptor.armCommitFault(kind: _InjectedFaultKind.sqliteFull);
          await expectLater(
            () => expenseRepo.recordExpense(
              const RecordExpenseInput(
                businessDate: '2026-03-15',
                category: ExpenseCategory.electricity,
                amountPaise: 15000,
                paidTo: 'MSEB',
              ),
            ),
            throwsA(anything),
          );
          _expectSnapshotsIdentical(baselineSnap, await _captureSnapshot(db));

          faultInterceptor.armWriteFault(
            failOnNthWrite: 2,
            kind: _InjectedFaultKind.diskIoErr,
          );
          await expectLater(
            () => vendorRepo.recordSupplierPayment(
              RecordSupplierPaymentInput(
                supplierId: supp.id,
                amountPaise: 20000,
                paymentMethod: VendorPaymentMethod.upi,
                entryDate: '2026-03-15',
              ),
            ),
            throwsA(anything),
          );
          _expectSnapshotsIdentical(baselineSnap, await _captureSnapshot(db));

          faultInterceptor.armCommitFault();
          await expectLater(
            () => returnsRepo.processReturn(
              SalesReturnDraft(
                originalBillId: baselineBill.bill.id,
                items: <ReturnLineRequest>[
                  ReturnLineRequest(
                    billItemId: baselineBill.items.first.id,
                    qtyReturned: 1,
                  ),
                ],
                cashRefundPaise: 12000,
                upiRefundPaise: 0,
                khataCreditPaise: 0,
              ),
              pin: '1234',
            ),
            throwsA(anything),
          );
          _expectSnapshotsIdentical(baselineSnap, await _captureSnapshot(db));

          faultInterceptor.armWriteFault(failOnNthWrite: 3);
          await expectLater(
            () => billRepo.cancelBill(
              billId: baselineBill.bill.id,
              pin: '1234',
            ),
            throwsA(anything),
          );
          _expectSnapshotsIdentical(baselineSnap, await _captureSnapshot(db));

          faultInterceptor.armWriteFault(failOnNthWrite: 4);
          await expectLater(
            () => fyService.closeFiscalYear(
              FiscalYearPeriod.indianFy(2025),
              actor: ownerActor,
            ),
            throwsA(anything),
          );
          _expectSnapshotsIdentical(baselineSnap, await _captureSnapshot(db));

          // 3) Now disarm fault injection (disk space recovered) and verify normal writes succeed cleanly!
          faultInterceptor.disarm();
          final recoveredBill = await billRepo.saveBill(
            CheckoutDraft(
              lines: <CartLine>[
                CartLine(
                  productId: sugar.id,
                  nameSnapshot: sugar.name,
                  unit: ProductUnit.kg,
                  unitPricePaise: sugar.pricePaise,
                  qty: sl1.qty,
                  labelId: sl1.id,
                  lockedLineTotalPaise: sl1.pricePaise,
                ),
              ],
              discountPaise: 0,
              cashPaise: sl1.pricePaise,
              upiPaise: 0,
              khataPaise: 0,
            ),
          );
          expect(recoveredBill.bill.totalPaise, sl1.pricePaise);
          expect(faultInterceptor.injectedFaultCount, greaterThanOrEqualTo(11));

          await _assertFullDatabaseIntegrity(
            db: db,
            reportsRepo: reportsRepo,
            startSugarStockGrams: 50000,
            startRiceStockPcs: 100,
            sugarProductId: sugar.id,
            riceProductId: rice.id,
          );
        },
      );
    },
  );

  group(
    'Phase 146 Group 2: Mid-Transaction Power-Cut Hooks (T9 / Cancel / Returns)',
    () {
      test(
        'aborts cleanly via onBeforeCommit hooks leaving zero partial bills, stock movements, or SL locks',
        () async {
          final sugar = await productRepo.upsertProduct(
            const ProductUpsertInput(
              name: 'Refined Sugar',
              unit: ProductUnit.kg,
              pricePaise: 4400,
              costPaise: 3800,
              stockQty: 25000,
            ),
          );
          final oil = await productRepo.upsertProduct(
            const ProductUpsertInput(
              name: 'Sunflower Oil',
              unit: ProductUnit.piece,
              pricePaise: 15500,
              costPaise: 13000,
              stockQty: 50,
            ),
          );
          final cust = await customerRepo.createCustomer(name: 'Sita Devi');

          final initialBill = await billRepo.saveBill(
            CheckoutDraft(
              lines: <CartLine>[
                CartLine(
                  productId: oil.id,
                  nameSnapshot: oil.name,
                  unit: ProductUnit.piece,
                  unitPricePaise: oil.pricePaise,
                  qty: 3,
                ),
              ],
              discountPaise: 0,
              cashPaise: 16500,
              upiPaise: 10000,
              khataPaise: 20000,
              customerId: cust.id,
            ),
          );

          final snap = await _captureSnapshot(db);

          // Power cut inside saveBill right before COMMIT.
          await expectLater(
            () => billRepo.saveBill(
              CheckoutDraft(
                lines: <CartLine>[
                  CartLine(
                    productId: sugar.id,
                    nameSnapshot: sugar.name,
                    unit: ProductUnit.kg,
                    unitPricePaise: sugar.pricePaise,
                    qty: 1000,
                  ),
                ],
                discountPaise: 0,
                cashPaise: 0,
                upiPaise: 0,
                khataPaise: 4400,
                customerId: cust.id,
              ),
              onBeforeCommit: (_) async =>
                  throw const _PowerCutAbort('saveBill'),
            ),
            throwsA(isA<_PowerCutAbort>()),
          );
          _expectSnapshotsIdentical(snap, await _captureSnapshot(db));

          // Power cut inside cancelBill right before COMMIT.
          await expectLater(
            () => billRepo.cancelBill(
              billId: initialBill.bill.id,
              pin: '1234',
              onBeforeCommit: (_) async =>
                  throw const _PowerCutAbort('cancelBill'),
            ),
            throwsA(isA<_PowerCutAbort>()),
          );
          _expectSnapshotsIdentical(snap, await _captureSnapshot(db));

          // Power cut inside processReturn right before COMMIT.
          await expectLater(
            () => returnsRepo.processReturn(
              SalesReturnDraft(
                originalBillId: initialBill.bill.id,
                items: <ReturnLineRequest>[
                  ReturnLineRequest(
                    billItemId: initialBill.items.first.id,
                    qtyReturned: 1,
                  ),
                ],
                cashRefundPaise: oil.pricePaise,
                upiRefundPaise: 0,
                khataCreditPaise: 0,
              ),
              pin: '1234',
              onBeforeCommit: (_) async =>
                  throw const _PowerCutAbort('processReturn'),
            ),
            throwsA(isA<_PowerCutAbort>()),
          );
          _expectSnapshotsIdentical(snap, await _captureSnapshot(db));

          await _assertFullDatabaseIntegrity(
            db: db,
            reportsRepo: reportsRepo,
            startSugarStockGrams: 25000,
            startRiceStockPcs: 50,
            sugarProductId: sugar.id,
            riceProductId: oil.id,
          );
        },
      );
    },
  );

  group(
    'Phase 146 Group 3: Corrupted WAL Frame Recovery & Non-Destructive Integrity Checks',
    () {
      test(
        'discards torn & checksum-corrupted WAL tail frames on reopen while preserving committed ledgers',
        () async {
          final sugar = await productRepo.upsertProduct(
            const ProductUpsertInput(
              name: 'Jaggery 1kg',
              unit: ProductUnit.piece,
              pricePaise: 6500,
              costPaise: 5200,
              stockQty: 80,
            ),
          );
          final rice = await productRepo.upsertProduct(
            const ProductUpsertInput(
              name: 'Kolam Rice',
              unit: ProductUnit.kg,
              pricePaise: 7000,
              costPaise: 5800,
              stockQty: 30000,
            ),
          );
          final cust = await customerRepo.createCustomer(name: 'Mohan Kirana');

          // Commit 5 real bills in WAL mode.
          for (var i = 0; i < 5; i++) {
            await billRepo.saveBill(
              CheckoutDraft(
                lines: <CartLine>[
                  CartLine(
                    productId: sugar.id,
                    nameSnapshot: sugar.name,
                    unit: ProductUnit.piece,
                    unitPricePaise: sugar.pricePaise,
                    qty: 2,
                  ),
                ],
                discountPaise: 0,
                cashPaise: 8000,
                upiPaise: 0,
                khataPaise: 5000,
                customerId: cust.id,
              ),
            );
          }

          // Flush WAL checkpoint so all 5 bills are safely anchored, then insert 1 more
          // committed bill into active WAL followed by torn junk bytes on disk.
          await db.customSelect('PRAGMA wal_checkpoint(TRUNCATE);').get();

          final extraBill = await billRepo.saveBill(
            CheckoutDraft(
              lines: <CartLine>[
                CartLine(
                  productId: rice.id,
                  nameSnapshot: rice.name,
                  unit: ProductUnit.kg,
                  unitPricePaise: rice.pricePaise,
                  qty: 1000,
                ),
              ],
              discountPaise: 0,
              cashPaise: 7000,
              upiPaise: 0,
              khataPaise: 0,
            ),
          );
          expect(extraBill.bill.totalPaise, 7000);

          final expectedSnapshot = await _captureSnapshot(db);
          await db.close();

          final walFile = File('${dbFile.path}-wal');
          if (walFile.existsSync()) {
            // Simulate power loss appending a partial/corrupted WAL frame with bad checksums.
            final corruptTail = <int>[
              0xDE,
              0xAD,
              0xBE,
              0xEF,
              ...List<int>.filled(1037, 0xA5),
            ];
            await walFile.writeAsBytes(corruptTail, mode: FileMode.append);
          }

          // Reopen DB: SQLite WAL checksum validation must cleanly ignore the torn tail.
          final reopened = AppDatabase(NativeDatabase(dbFile));
          addTearDown(reopened.close);

          final recoveredSnap = await _captureSnapshot(reopened);
          _expectSnapshotsIdentical(expectedSnapshot, recoveredSnap);

          await _assertFullDatabaseIntegrity(
            db: reopened,
            reportsRepo: ReportsRepository(db: reopened, clock: clock),
            startSugarStockGrams: 80,
            startRiceStockPcs: 30000,
            sugarProductId: sugar.id,
            riceProductId: rice.id,
          );

          // Corrupt actual B-tree leaf page bytes in a cloned DB copy (never append/truncate).
          final corruptedDbFile = File(p.join(tempDir.path, 'poisoned.sqlite'));
          await DbHealthService(reopened).checkpointForBackupOrShutdown();
          await dbFile.copy(corruptedDbFile.path);
          final rawBytes = await corruptedDbFile.readAsBytes();
          // Flip page 2 header + index/table B-tree cell pointers in memory and write back.
          if (rawBytes.length > 8192) {
            for (var i = 4096; i < 4608; i++) {
              rawBytes[i] = 0xFF;
            }
            for (var i = rawBytes.length - 4096; i < rawBytes.length - 3584; i++) {
              rawBytes[i] = 0xAA;
            }
            await corruptedDbFile.writeAsBytes(rawBytes, flush: true);
          }

          final poisonedDb = AppDatabase(NativeDatabase(corruptedDbFile));
          addTearDown(poisonedDb.close);
          final corruptReport =
              await DbHealthService(poisonedDb).checkHealth(fullIntegrityCheck: true);
          expect(corruptReport.status, isNot(DbHealthStatus.healthy));
        },
      );
    },
  );

  group(
    'Phase 146 Group 4: Corrupted / Failed Backup & Staged Restore Fault Injection',
    () {
      test(
        'preserves live DB atomically when backup decryption fails or staging swap crashes',
        () async {
          final item = await productRepo.upsertProduct(
            const ProductUpsertInput(
              name: 'Ghee Tin',
              unit: ProductUnit.piece,
              pricePaise: 55000,
              costPaise: 48000,
              stockQty: 20,
            ),
          );
          final cust = await customerRepo.createCustomer(name: 'Anil Sweets');
          await billRepo.saveBill(
            CheckoutDraft(
              lines: <CartLine>[
                CartLine(
                  productId: item.id,
                  nameSnapshot: item.name,
                  unit: ProductUnit.piece,
                  unitPricePaise: item.pricePaise,
                  qty: 2,
                ),
              ],
              discountPaise: 0,
              cashPaise: 50000,
              upiPaise: 0,
              khataPaise: 60000,
              customerId: cust.id,
            ),
          );

          final backupDir = Directory(p.join(tempDir.path, 'backups'));
          final kv = _InMemoryKv();
          final backupService = EncryptedBackupService(
            db: db,
            clock: clock,
            pbkdf2Iterations: 500,
            metadataStore: BackupMetadataStore(storage: kv),
            backupDirectoryProvider: () async => backupDir,
            liveDbFileOverride: dbFile,
            onCloseLiveDatabase: () async {},
          );

          final exported = await backupService.exportBackup(
            password: 'Secret#146',
          );
          expect(exported.file.existsSync(), isTrue);

          // Capture snapshot after exportBackup (which logs `data_export` in audit log)
          // so we assert the subsequent corrupted/failed restores make zero DB changes.
          final snapshotBeforeRestoreAttempts = await _captureSnapshot(db);

          // 1) Corrupt/truncate the `.bbbak` file and try restore -> live DB MUST stay intact.
          final origBytes = await exported.file.readAsBytes();
          final truncatedFile = File(p.join(tempDir.path, 'truncated.bbbak'));
          await truncatedFile.writeAsBytes(
            origBytes.sublist(0, origBytes.length ~/ 2),
          );
          await expectLater(
            () => backupService.restoreBackup(
              backupFile: truncatedFile,
              password: 'Secret#146',
            ),
            throwsA(anything),
          );
          _expectSnapshotsIdentical(
            snapshotBeforeRestoreAttempts,
            await _captureSnapshot(db),
          );

          // 2) Exercise BackupRestoreService (`BBK2`) staging cleanup when integrityCheck fails.
          final cryptoV2 = BackupCryptoV2(
            kdfService: KdfService(params: const Argon2idParams.test()),
          );
          final stagingDir = Directory(p.join(tempDir.path, 'restore_stage'));
          final restoreSvc = BackupRestoreService(
            crypto: cryptoV2,
            stagingDir: stagingDir,
          );
          final v2Payload = await cryptoV2.encrypt(
            plainBytes: await dbFile.readAsBytes(),
            password: 'Secret#146',
          );
          final v2File = File(p.join(tempDir.path, 'v2_backup.bbbak'));
          await v2File.writeAsBytes(v2Payload);

          await expectLater(
            () => restoreSvc.stageAndVerify(
              backupFile: File(p.join(tempDir.path, 'v2_corrupt.bbbak'))
                ..writeAsBytesSync(v2Payload.sublist(0, v2Payload.length ~/ 2)),
              password: 'Secret#146',
            ),
            throwsA(anything),
          );

          await expectLater(
            () => restoreSvc.stageAndVerify(
              backupFile: v2File,
              password: 'Secret#146',
              integrityCheck: (_) async => false,
            ),
            throwsA(isA<FormatException>()),
          );
          expect(
            File(p.join(stagingDir.path, 'restore_staged.sqlite')).existsSync(),
            isFalse,
          );

          // 3) Missing staged file during commitStagedRestore rolls back / leaves live DB untouched.
          final phantomPreview = BackupPreview(
            stagedFile: File(p.join(stagingDir.path, 'missing_staged.sqlite')),
            byteLength: 100,
          );
          await expectLater(
            () => restoreSvc.commitStagedRestore(
              preview: phantomPreview,
              liveDbFile: dbFile,
            ),
            throwsA(isA<StateError>()),
          );
          expect(dbFile.existsSync(), isTrue);
          _expectSnapshotsIdentical(
            snapshotBeforeRestoreAttempts,
            await _captureSnapshot(db),
          );
        },
      );
    },
  );

  group(
    'Phase 146 Group 5: 120-Operation Randomized Disk-Full & I/O Chaos Endurance Matrix',
    () {
      test(
        'survives 120 interleaved mixed POS/accounting operations with ~35% injected failures and 0-paise post-chaos trial balance',
        () async {
          final rng = Random(2026146);

          final sugar = await productRepo.upsertProduct(
            const ProductUpsertInput(
              name: 'Sugar Chaos',
              unit: ProductUnit.kg,
              pricePaise: 4400,
              costPaise: 3800,
              stockQty: 500000,
            ),
          );
          final oil = await productRepo.upsertProduct(
            const ProductUpsertInput(
              name: 'Oil Bottle Chaos',
              unit: ProductUnit.piece,
              pricePaise: 15000,
              costPaise: 12500,
              stockQty: 500,
            ),
          );
          final custA = await customerRepo.createCustomer(name: 'Ramesh Chaos');
          final custB = await customerRepo.createCustomer(name: 'Sita Chaos');
          final suppA = await purchaseRepo.upsertSupplier(
            const SupplierUpsertInput(name: 'Metro Chaos', phone: '9800099999'),
          );

          final committedBills = <SavedBillSummary>[];
          var expectedSuccesses = 0;
          var injectedFailures = 0;

          for (var step = 0; step < 120; step++) {
            clock.current = DateTime(2026, 2, 1 + (step ~/ 4), 10 + (step % 8));
            final shouldFail = (rng.nextInt(100) < 35) && step > 5;
            if (shouldFail) {
              if (rng.nextBool()) {
                faultInterceptor.armCommitFault(
                  kind: _InjectedFaultKind.values[step % 4],
                );
              } else {
                faultInterceptor.armWriteFault(
                  failOnNthWrite: 1 + rng.nextInt(3),
                  kind: _InjectedFaultKind.values[step % 3],
                );
              }
            } else {
              faultInterceptor.disarm();
            }

            final snapBefore = await _captureSnapshot(db);
            final op = step % 5;
            var didThrow = false;

            try {
              if (op == 0 || op == 1 || committedBills.isEmpty) {
                final lines = <CartLine>[
                  CartLine(
                    productId: sugar.id,
                    nameSnapshot: sugar.name,
                    unit: ProductUnit.kg,
                    unitPricePaise: sugar.pricePaise,
                    qty: 500 + (rng.nextInt(4) * 250),
                  ),
                  CartLine(
                    productId: oil.id,
                    nameSnapshot: oil.name,
                    unit: ProductUnit.piece,
                    unitPricePaise: oil.pricePaise,
                    qty: 1 + rng.nextInt(2),
                  ),
                ];
                final discount = rng.nextBool() ? 500 : 0;
                final totals = computeBillTotals(lines, discount);
                final cash = totals.totalPaise ~/ 2;
                final upi = totals.totalPaise ~/ 4;
                final khata = totals.totalPaise - cash - upi;
                final c = rng.nextBool() ? custA : custB;

                final saved = await billRepo.saveBill(
                  CheckoutDraft(
                    lines: lines,
                    discountPaise: discount,
                    cashPaise: cash,
                    upiPaise: upi,
                    khataPaise: khata,
                    customerId: c.id,
                  ),
                );
                committedBills.add(saved);
              } else if (op == 2) {
                final c = rng.nextBool() ? custA : custB;
                await khataRepo.recordRepayment(
                  customerId: c.id,
                  amountPaise: 2500 + rng.nextInt(5000),
                  method: rng.nextBool() ? 'cash' : 'upi',
                );
              } else if (op == 3) {
                await expenseRepo.recordExpense(
                  RecordExpenseInput(
                    businessDate: clock.todayBusinessDate(),
                    category: ExpenseCategory
                        .values[step % ExpenseCategory.values.length],
                    paymentMode: rng.nextBool()
                        ? ExpensePaymentMode.cashDrawer
                        : ExpensePaymentMode.bankUpi,
                    amountPaise: 1500 + rng.nextInt(10000),
                  ),
                );
              } else {
                if (step.isEven) {
                  await vendorRepo.recordCreditPurchase(
                    RecordCreditPurchaseInput(
                      supplierId: suppA.id,
                      amountPaise: 50000 + rng.nextInt(30000),
                      entryDate: clock.todayBusinessDate(),
                      invoiceRef: 'CH-$step',
                    ),
                  );
                } else {
                  await vendorRepo.recordSupplierPayment(
                    RecordSupplierPaymentInput(
                      supplierId: suppA.id,
                      amountPaise: 10000,
                      paymentMethod: rng.nextBool()
                          ? VendorPaymentMethod.cash
                          : VendorPaymentMethod.upi,
                      entryDate: clock.todayBusinessDate(),
                      allowAdvance: true,
                    ),
                  );
                }
              }
            } catch (_) {
              didThrow = true;
            }

            if (shouldFail) {
              // Note: on a single-write tx (like 1 insert if failOnNthWrite > writes),
              // if fault armed > writes in that tx, it may commit; disarm cleanly either way.
              if (didThrow) {
                injectedFailures += 1;
                _expectSnapshotsIdentical(snapBefore, await _captureSnapshot(db));
              } else {
                expectedSuccesses += 1;
              }
              faultInterceptor.disarm();
            } else {
              expect(didThrow, isFalse, reason: 'Unfaulted op #$step threw!');
              expectedSuccesses += 1;
            }
          }

          expect(injectedFailures, greaterThanOrEqualTo(25));
          expect(expectedSuccesses, greaterThanOrEqualTo(60));
          expect(committedBills.length, greaterThanOrEqualTo(20));

          await _assertFullDatabaseIntegrity(
            db: db,
            reportsRepo: reportsRepo,
            startSugarStockGrams: 500000,
            startRiceStockPcs: 500,
            sugarProductId: sugar.id,
            riceProductId: oil.id,
          );
        },
      );
    },
  );
}
