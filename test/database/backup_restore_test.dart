// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:convert';
import 'dart:io';

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/bill_repository.dart';
import 'package:billbench/data/repositories/customer_repository.dart';
import 'package:billbench/data/repositories/khata_repository.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/domain/pricing/bill_calculator.dart';
import 'package:billbench/services/backup/encrypted_backup_service.dart';
import 'package:billbench/services/security/device_keystore_service.dart';
import 'package:billbench/services/security/pin_hasher.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

class _MemoryKeyValueStorage implements SecureKeyValueStorage {
  final Map<String, String> _store = <String, String>{};

  @override
  Future<bool> containsKey(String key) async => _store.containsKey(key);

  @override
  Future<void> delete(String key) async => _store.remove(key);

  @override
  Future<String?> read(String key) async => _store[key];

  @override
  Future<void> write(String key, String value) async => _store[key] = value;
}

void main() {
  late Directory tempRoot;
  late File dbFile;
  late Directory backupDir;
  late FixedClock clock;
  late _MemoryKeyValueStorage kvStore;
  late BackupMetadataStore metadataStore;
  late AppDatabase db;

  setUp(() async {
    tempRoot = await Directory.systemTemp.createTemp('billbench_t13_');
    dbFile = File(p.join(tempRoot.path, 'billbench.sqlite'));
    backupDir = Directory(p.join(tempRoot.path, 'backups'));
    clock = FixedClock(DateTime(2026, 12, 12, 18, 30));
    kvStore = _MemoryKeyValueStorage();
    metadataStore = BackupMetadataStore(storage: kvStore);
    db = AppDatabase(NativeDatabase(dbFile));
  });

  tearDown(() async {
    await db.close();
    if (tempRoot.existsSync()) {
      await tempRoot.delete(recursive: true);
    }
  });

  EncryptedBackupService buildBackupService(
    AppDatabase targetDb, {
    Future<void> Function()? onReplaced,
  }) {
    return EncryptedBackupService(
      db: targetDb,
      clock: clock,
      pbkdf2Iterations: 1000,
      metadataStore: metadataStore,
      backupDirectoryProvider: () async => backupDir,
      liveDbFileOverride: dbFile,
      onCloseLiveDatabase: targetDb.close,
      onAfterDatabaseReplaced: onReplaced,
    );
  }

  test(
    'T13 & F17: exports AES-256-GCM .bbbak, rejects wrong password or tampering without mutating live DB, and restores cleanly',
    () async {
      final shopRepo = ShopRepository(
        db: db,
        pinHasher: PinHasher(iterations: 1000),
      );
      await shopRepo.saveInitialSetup(
        name: 'Sharma Kirana Store',
        language: 'en',
        pin: '1234',
        upiId: 'sharma.kirana@upi',
      );
      final productRepo = ProductRepository(db: db, clock: clock);
      final customerRepo = CustomerRepository(db: db);
      final billRepo =
          BillRepository(db: db, clock: clock, shopRepository: shopRepo);

      final sugar = await productRepo.upsertProduct(
        const ProductUpsertInput(
          name: 'Sugar',
          unit: ProductUnit.kg,
          pricePaise: 4400,
          stockQty: 50000,
        ),
      );
      final ramesh = await customerRepo.createCustomer(name: 'Ramesh Verma');

      await billRepo.saveBill(
        CheckoutDraft(
          lines: <CartLine>[
            CartLine(
              productId: sugar.id,
              nameSnapshot: sugar.name,
              unit: ProductUnit.kg,
              unitPricePaise: 4400,
              qty: 2000,
            ),
          ],
          discountPaise: 0,
          cashPaise: 3800,
          upiPaise: 0,
          khataPaise: 5000,
          customerId: ramesh.id,
        ),
      );

      final exportService = buildBackupService(db);
      final exportResult =
          await exportService.exportBackup(password: 'Kirana@2026');

      expect(exportResult.file.existsSync(), isTrue);
      final rawBytes = await exportResult.file.readAsBytes();
      expect(utf8.decode(rawBytes.sublist(0, 4)), 'BBK1');
      // Plaintext SQLite signature must never leak in encrypted backup bytes.
      expect(latin1.decode(rawBytes, allowInvalid: true), isNot(contains('SQLite format 3')));
      expect(await metadataStore.readLastBackupAt(), clock.now());

      // Mutate live DB AFTER backup: add another product + credit so we can detect restore vs no-op.
      final postMutationProduct = await productRepo.upsertProduct(
        const ProductUpsertInput(
          name: 'PostBackup Oil',
          unit: ProductUnit.litre,
          pricePaise: 15000,
          stockQty: 10000,
        ),
      );
      expect(postMutationProduct.name, 'PostBackup Oil');

      // 1. Wrong password must reject cleanly and leave live DB untouched.
      await expectLater(
        buildBackupService(db).restoreBackup(
          backupFile: exportResult.file,
          password: 'WrongPassword99',
        ),
        throwsA(isA<ValidationFailure>()),
      );
      expect(
        (await productRepo.getById(postMutationProduct.id))?.name,
        'PostBackup Oil',
      );

      // 2. Tampered ciphertext must reject cleanly (GCM tag check) and leave live DB untouched.
      final tamperedFile = File(p.join(tempRoot.path, 'tampered.bbbak'));
      final modifiedBytes = rawBytes.toList()
        ..[rawBytes.length - 1] = rawBytes.last ^ 0xff;
      await tamperedFile.writeAsBytes(modifiedBytes, flush: true);
      await expectLater(
        buildBackupService(db).restoreBackup(
          backupFile: tamperedFile,
          password: 'Kirana@2026',
        ),
        throwsA(isA<ValidationFailure>()),
      );
      expect(
        (await productRepo.getById(postMutationProduct.id))?.name,
        'PostBackup Oil',
      );

      // 3. Valid password restores pre-mutation snapshot identically.
      var replacedCallbackCount = 0;
      final restoreResult = await buildBackupService(
        db,
        onReplaced: () async => replacedCallbackCount++,
      ).restoreBackup(
        backupFile: exportResult.file,
        password: 'Kirana@2026',
      );
      expect(replacedCallbackCount, 1);
      expect(restoreResult.manifest.shopName, 'Sharma Kirana Store');

      // Re-open fresh AppDatabase on dbFile and verify restored state.
      db = AppDatabase(NativeDatabase(dbFile));
      final restoredShopRepo = ShopRepository(
        db: db,
        pinHasher: PinHasher(iterations: 1000),
      );
      final restoredShop = await restoredShopRepo.getShop();
      expect(restoredShop?.name, 'Sharma Kirana Store');

      final restoredProductRepo = ProductRepository(db: db);
      final allProducts = await restoredProductRepo.watchAllProducts().first;
      expect(allProducts.length, 1);
      expect(allProducts.first.name, 'Sugar');
      expect(allProducts.first.stockQty, 48000); // 50000 - 2000

      final restoredKhata =
          await KhataRepository(db: db, clock: clock).getCustomerLedger(ramesh.id);
      expect(restoredKhata?.balancePaise, 5000);
    },
  );
}
