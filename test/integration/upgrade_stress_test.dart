// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/services/backup/backup_crypto_v2.dart';
import 'package:billbench/services/security/kdf_service.dart';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Phase 95 Upgrade & Scale Stress Benchmark', () {
    test('handles 2,000 products and 10,000 bills within < 500 ms query budget',
        () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);

      await db.batch((batch) {
        batch.insertAll(
          db.products,
          List<ProductsCompanion>.generate(
            2000,
            (i) => ProductsCompanion.insert(
              name: 'Product $i',
              unit: 'piece',
              pricePaise: 1000 + (i % 500),
              barcode: Value('SP${i.toString().padLeft(6, '0')}'),
            ),
          ),
        );
        batch.insertAll(
          db.bills,
          List<BillsCompanion>.generate(
            10000,
            (i) => BillsCompanion.insert(
              billNo: 'B${i.toString().padLeft(6, '0')}',
              subtotalPaise: 5000,
              totalPaise: 5000,
              createdAt: '2026-12-27T10:00:00Z',
            ),
          ),
        );
      });

      final sw = Stopwatch()..start();
      final totalRows = await (db.select(db.bills)
            ..where((b) => b.createdAt.like('2026-12-27%'))
            ..limit(100))
          .get();
      sw.stop();
      expect(totalRows.length, 100);
      expect(sw.elapsedMilliseconds, lessThan(500));

      sw
        ..reset()
        ..start();
      final searchRows = await (db.select(db.products)
            ..where((p) => p.name.like('Product 199%'))
            ..limit(20))
          .get();
      sw.stop();
      expect(searchRows, isNotEmpty);
      expect(sw.elapsedMilliseconds, lessThan(500));
    });

    test('BackupCryptoV2 round-trips 1 MB payload cleanly', () async {
      final crypto = BackupCryptoV2(
        kdfService: KdfService(params: const Argon2idParams.test()),
      );
      final payload = Uint8List.fromList(
        List<int>.generate(1024 * 1024, (i) => i % 251),
      );

      final encrypted = await crypto.encrypt(
        plainBytes: payload,
        password: 'stress-password',
      );
      final decrypted = await crypto.decrypt(
        encryptedBytes: encrypted,
        password: 'stress-password',
      );

      expect(decrypted.length, payload.length);
      expect(decrypted, equals(payload));
    });
  });
}
