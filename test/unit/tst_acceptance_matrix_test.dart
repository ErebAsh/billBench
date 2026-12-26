// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:io';

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/bill_repository.dart';
import 'package:billbench/data/repositories/customer_repository.dart';
import 'package:billbench/data/repositories/khata_repository.dart';
import 'package:billbench/data/repositories/label_repository.dart';
import 'package:billbench/data/repositories/parked_cart_store.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/domain/pricing/bill_calculator.dart';
import 'package:billbench/domain/pricing/line_calculator.dart';
import 'package:billbench/domain/voice/voice_batch_splitter.dart';
import 'package:billbench/domain/voice/voice_phrase_parser.dart';
import 'package:billbench/features/billing/state/cart_notifier.dart';
import 'package:billbench/features/billing/state/cart_state.dart';
import 'package:billbench/features/billing/state/parked_carts_notifier.dart';
import 'package:billbench/services/backup/encrypted_backup_service.dart';
import 'package:billbench/services/security/device_keystore_service.dart';
import 'package:billbench/services/security/pin_hasher.dart';
import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

class _InMemoryKeyValueStore implements SecureKeyValueStorage {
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

/// Consolidated 1-to-1 automated acceptance regression matrix mapped to
/// `docs/04_TST_Testing_Strategy.md §3` (`T1–T11`, `T13`, `T15–T18`).
///
/// Note: `T12` (airplane-mode device run) & `T14` (physical A4/thermal camera
/// scan) are verified via offline voice/PDF/barcode tests and hardware QA.
void main() {
  group('TST Acceptance Matrix: Integer Math & Bounds (T1, T2, T7, T8, T15)',
      () {
    test('T1: 750 g at ₹44/kg resolves to ₹33.00 (3300 paise)', () {
      expect(lineTotalPaise(4400, 750, ProductUnit.kg), 3300);
    });

    test('T2: 333 g at ₹60/kg rounds to nearest paisa ₹19.98 (1998 paise)', () {
      expect(lineTotalPaise(6000, 333, ProductUnit.kg), 1998);
    });

    test('T15: ₹20 sugar at ₹44/kg computes 455 g locked at ₹20.00 (2000 paise)',
        () {
      final line = computeBudgetLine(
        budgetPaise: 2000,
        pricePaise: 4400,
        unit: ProductUnit.kg,
      );
      expect(line.qty, 455);
      expect(line.lineTotalPaise, 2000);
    });

    test('T7 & T8: rejects mismatched tender split and discount > subtotal', () {
      const sampleLine = CartLine(
        productId: 1,
        nameSnapshot: 'Sugar',
        unit: ProductUnit.kg,
        unitPricePaise: 4400,
        qty: 1000,
      );

      expect(
        () => computeBillTotals(<CartLine>[sampleLine], 4500),
        throwsA(isA<ValidationFailure>()),
      );

      expect(
        () => validateSplitTender(
          totalPaise: 50000,
          cashPaise: 20000,
          upiPaise: 10000,
          khataPaise: 10000,
          customerId: 1,
        ),
        throwsA(isA<ValidationFailure>()),
      );
    });
  });

  group('TST Acceptance Matrix: Cart, Barcode Locks, Voice & Hold (T3-T5, T16, T17)',
      () {
    late Directory tempDir;
    late AppDatabase db;
    late ProductRepository productRepo;
    late LabelRepository labelRepo;
    late ParkedCartStore parkedStore;
    late ProviderContainer container;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('billbench_tst_cart_');
      db = AppDatabase(
        DatabaseConnection(
          NativeDatabase.memory(),
          closeStreamsSynchronously: true,
        ),
      );
      productRepo = ProductRepository(db: db);
      labelRepo = LabelRepository(db: db);
      parkedStore = ParkedCartStore(directoryProvider: () async => tempDir);
      container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          appClockProvider.overrideWithValue(
            FixedClock(DateTime.utc(2026, 12, 14, 12, 0)),
          ),
          parkedCartStoreProvider.overrideWithValue(parkedStore),
        ],
      );
    });

    tearDown(() async {
      container.dispose();
      await db.close();
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test(
        'T3, T4, T5 & T17: repeat packed merges, SL duplicate blocked across hold/resume, unknown barcode surfaces prompt',
        () async {
      final soap = await productRepo.upsertProduct(
        const ProductUpsertInput(
          name: 'Dettol Soap',
          unit: ProductUnit.piece,
          pricePaise: 3500,
          barcode: '8901396001001',
          stockQty: 20,
        ),
      );
      final sugar = await productRepo.upsertProduct(
        const ProductUpsertInput(
          name: 'Sugar',
          unit: ProductUnit.kg,
          pricePaise: 4400,
          stockQty: 10000,
        ),
      );
      final sl1 = (await labelRepo.createBatchLabels(
        productId: sugar.id,
        qty: 750,
        pricePaise: 3300,
        copyCount: 1,
      ))
          .single;

      final cart = container.read(cartProvider.notifier);
      final parked = container.read(parkedCartsProvider.notifier);

      // T3: packed item scanned twice increments quantity to 2.
      expect(
        await cart.handleScannedBarcode('8901396001001'),
        isA<CartScanAdded>(),
      );
      expect(
        await cart.handleScannedBarcode('8901396001001'),
        isA<CartScanAdded>(),
      );
      expect(container.read(cartProvider).lines.single.qty, 2);

      // T4: weighed SL label added once, second scan in active cart rejected.
      expect(await cart.handleScannedBarcode(sl1.code), isA<CartScanAdded>());
      final duplicateInActive = await cart.handleScannedBarcode(sl1.code);
      expect(duplicateInActive, isA<CartScanRejected>());
      expect(
        (duplicateInActive as CartScanRejected).failure,
        isA<DuplicateLabelFailure>(),
      );

      // T5: unknown barcode yields quick-add outcome without mutating cart.
      final unknown = await cart.handleScannedBarcode('8909999888777');
      expect(unknown, isA<CartScanUnknownBarcode>());
      expect(container.read(cartProvider).lines.length, 2);

      // T17: hold Cart A, serve Cart B (blocked from re-scanning SL1), resume A.
      cart.setDiscountPaise(300);
      final heldA = await parked.holdCurrentCart();
      expect(container.read(cartProvider).isEmpty, isTrue);

      final slWhileParked = await cart.handleScannedBarcode(sl1.code);
      expect(slWhileParked, isA<CartScanRejected>());
      await cart.handleScannedBarcode('8901396001001');
      expect(container.read(cartProvider).lines.single.productId, soap.id);
      cart.clearCart();

      await parked.resumeParkedCart(heldA.id);
      final resumed = container.read(cartProvider);
      expect(resumed.lines.length, 2);
      expect(resumed.discountPaise, 300);
      expect(resumed.activeLabelIds, <int>{sl1.id});
    });

    test('T16: multi-item voice utterance stages 2 draft lines and keeps cart clean until confirmed',
        () async {
      final sugar = await productRepo.upsertProduct(
        const ProductUpsertInput(
          name: 'Sugar',
          localName: 'चीनी',
          unit: ProductUnit.kg,
          pricePaise: 4400,
        ),
      );
      final soap = await productRepo.upsertProduct(
        const ProductUpsertInput(
          name: 'Dettol Soap',
          localName: 'साबुन',
          unit: ProductUnit.piece,
          pricePaise: 3500,
        ),
      );
      final drafts = VoiceBatchSplitter.split(
        'aadha kilo cheeni aur do packet soap',
        candidates: <VoiceProductCandidate>[
          VoiceProductCandidate(
            product: sugar,
            aliases: const <String>['cheeni'],
          ),
          VoiceProductCandidate(
            product: soap,
            aliases: const <String>['soap', 'sabun'],
          ),
        ],
      );

      expect(drafts.length, 2);
      expect(drafts.every((VoiceDraftItem d) => d.isResolved), isTrue);
      // Parsing voice draft alone never mutates CartNotifier (`V2`, `T16`).
      expect(container.read(cartProvider).isEmpty, isTrue);
    });
  });

  group('TST Acceptance Matrix: Transactions, Khata & Encrypted Backup (T6, T9-T11, T13, T18)',
      () {
    late Directory tempRoot;
    late File dbFile;
    late Directory backupDir;
    late FixedClock clock;
    late _InMemoryKeyValueStore kvStore;
    late AppDatabase db;
    late ShopRepository shopRepo;
    late ProductRepository productRepo;
    late LabelRepository labelRepo;
    late CustomerRepository customerRepo;
    late BillRepository billRepo;
    late KhataRepository khataRepo;

    setUp(() async {
      tempRoot = await Directory.systemTemp.createTemp('billbench_tst_db_');
      dbFile = File(p.join(tempRoot.path, 'billbench.sqlite'));
      backupDir = Directory(p.join(tempRoot.path, 'backups'));
      clock = FixedClock(DateTime(2026, 12, 14, 15, 0));
      kvStore = _InMemoryKeyValueStore();
      db = AppDatabase(NativeDatabase(dbFile));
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
      productRepo = ProductRepository(db: db, clock: clock);
      labelRepo = LabelRepository(db: db, clock: clock);
      customerRepo = CustomerRepository(db: db);
      billRepo = BillRepository(db: db, clock: clock, shopRepository: shopRepo);
      khataRepo = KhataRepository(db: db, clock: clock);
    });

    tearDown(() async {
      await db.close();
      if (await tempRoot.exists()) {
        await tempRoot.delete(recursive: true);
      }
    });

    test(
        'T6, T9, T10, T11, T13 & T18: atomic split checkout, mid-save rollback, PIN cancel, price snapshot, backup restore & itemized Khata slip',
        () async {
      final rice = await productRepo.upsertProduct(
        const ProductUpsertInput(
          name: 'Basmati Rice',
          unit: ProductUnit.kg,
          pricePaise: 10000,
          stockQty: 20000,
        ),
      );
      final slRice = (await labelRepo.createBatchLabels(
        productId: rice.id,
        qty: 5000,
        pricePaise: 50000,
        copyCount: 1,
      ))
          .single;
      final customer = await customerRepo.createCustomer(
        name: 'Mohan Lal',
        creditLimitPaise: 100000,
      );

      // T9: simulated crash before commit leaves DB 100% unchanged.
      await expectLater(
        billRepo.saveBill(
          CheckoutDraft(
            lines: <CartLine>[
              CartLine(
                productId: rice.id,
                nameSnapshot: rice.name,
                unit: ProductUnit.kg,
                unitPricePaise: rice.pricePaise,
                qty: slRice.qty,
                labelId: slRice.id,
                lockedLineTotalPaise: slRice.pricePaise,
              ),
            ],
            discountPaise: 0,
            cashPaise: 30000,
            upiPaise: 0,
            khataPaise: 20000,
            customerId: customer.id,
          ),
          onBeforeCommit: (int _) async =>
              throw StateError('Simulated crash before commit'),
        ),
        throwsA(isA<StateError>()),
      );
      expect(await db.select(db.bills).get(), isEmpty);
      expect((await productRepo.getById(rice.id))?.stockQty, 20000);
      expect((await labelRepo.getByCode(slRice.code))?.soldBillId, isNull);

      // T6: ₹500 bill with ₹300 Cash + ₹200 Khata credit.
      final bill1 = await billRepo.saveBill(
        CheckoutDraft(
          lines: <CartLine>[
            CartLine(
              productId: rice.id,
              nameSnapshot: rice.name,
              unit: ProductUnit.kg,
              unitPricePaise: rice.pricePaise,
              qty: slRice.qty,
              labelId: slRice.id,
              lockedLineTotalPaise: slRice.pricePaise,
            ),
          ],
          discountPaise: 0,
          cashPaise: 30000,
          upiPaise: 0,
          khataPaise: 20000,
          customerId: customer.id,
        ),
      );
      expect(bill1.bill.totalPaise, 50000);
      expect((await productRepo.getById(rice.id))?.stockQty, 15000);
      expect(
        (await customerRepo.listCustomersWithBalance()).single.balancePaise,
        20000,
      );

      // T18: itemized Khata slip reflects exact items summing to ₹200 due.
      final ledger = await khataRepo.getCustomerLedger(customer.id);
      expect(ledger, isNotNull);
      expect(ledger!.balancePaise, 20000);
      final slip = KhataRepository.buildItemizedSlipText(
        ledger,
        shopName: 'Gupta General Store',
        upiId: 'gupta@upi',
      );
      expect(slip, contains('Basmati Rice'));
      expect(slip, contains('Net Balance Due: ₹200.00'));

      // T11: updating master product price does not mutate saved bill or SL label snapshot.
      await productRepo.upsertProduct(
        ProductUpsertInput(
          id: rice.id,
          name: 'Basmati Super',
          unit: ProductUnit.kg,
          pricePaise: 14000,
        ),
      );
      final reloadedBill1 = await billRepo.getBillDetail(bill1.bill.id);
      expect(reloadedBill1?.items.single.nameSnapshot, 'Basmati Rice');
      expect(reloadedBill1?.items.single.lineTotalPaise, 50000);
      expect((await labelRepo.getByCode(slRice.code))?.pricePaise, 50000);

      // T13: export encrypted backup, mutate DB, wrong password fails, valid password restores exact totals.
      EncryptedBackupService makeBackupService(AppDatabase targetDb) {
        return EncryptedBackupService(
          db: targetDb,
          clock: clock,
          pbkdf2Iterations: 1000,
          metadataStore: BackupMetadataStore(storage: kvStore),
          backupDirectoryProvider: () async => backupDir,
          liveDbFileOverride: dbFile,
          onCloseLiveDatabase: targetDb.close,
        );
      }

      final backup =
          await makeBackupService(db).exportBackup(password: 'Secret#123');
      await productRepo.upsertProduct(
        const ProductUpsertInput(
          name: 'Extra Temporary Product',
          unit: ProductUnit.piece,
          pricePaise: 1000,
        ),
      );

      await expectLater(
        makeBackupService(db)
            .restoreBackup(backupFile: backup.file, password: 'Wrong'),
        throwsA(isA<ValidationFailure>()),
      );

      await makeBackupService(db)
          .restoreBackup(backupFile: backup.file, password: 'Secret#123');

      db = AppDatabase(NativeDatabase(dbFile));
      shopRepo = ShopRepository(db: db, pinHasher: PinHasher(iterations: 1000));
      productRepo = ProductRepository(db: db, clock: clock);
      labelRepo = LabelRepository(db: db, clock: clock);
      customerRepo = CustomerRepository(db: db);
      billRepo = BillRepository(db: db, clock: clock, shopRepository: shopRepo);

      final restoredProducts = await productRepo.watchAllProducts().first;
      expect(restoredProducts.length, 1);
      expect(restoredProducts.single.stockQty, 15000);
      expect(
        (await customerRepo.listCustomersWithBalance()).single.balancePaise,
        20000,
      );

      // T10: PIN-verified cancel reverses stock, khata balance & SL label lock atomically.
      await billRepo.cancelBill(billId: bill1.bill.id, pin: '1234');
      expect((await billRepo.getBillDetail(bill1.bill.id))?.isCancelled, isTrue);
      expect((await productRepo.getById(rice.id))?.stockQty, 20000);
      expect(
        (await customerRepo.listCustomersWithBalance()).single.balancePaise,
        0,
      );
      expect((await labelRepo.getByCode(slRice.code))?.soldBillId, isNull);
    });
  });
}
