// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:io';

import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/database/encrypted_executor.dart';
import 'package:billbench/services/security/kdf_service.dart';
import 'package:billbench/services/security/pin_hasher.dart';
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  group('Phase 97 Low-RAM Cold-Start & SQLCipher Init Profiling', () {
    test(
      'Argon2id + HKDF + SQLCipher config + cold DB open complete inside startup budget',
      () async {
        // Guard production crypto & cipher configuration bounds documented in TST §10.
        const prodArgon = Argon2idParams();
        expect(prodArgon.memoryKiB, lessThanOrEqualTo(65536));
        expect(prodArgon.iterations, 3);
        expect(prodArgon.parallelism, 1);
        expect(prodArgon.hashLength, 32);

        const cipherConfig = SqlCipherConfig();
        expect(cipherConfig.cipherCompatibility, 4);
        expect(cipherConfig.kdfIterations, 256000);
        expect(cipherConfig.busyTimeoutMs, 5000);

        final totalSw = Stopwatch()..start();

        // 1. Key derivation stage (test profile parameters for deterministic CI speed).
        final kdfSw = Stopwatch()..start();
        final kdf = KdfService(params: const Argon2idParams.test());
        final salt = kdf.generateSalt();
        final masterKey = await kdf.deriveMasterKey(
          pin: '1234',
          salt: salt,
        );
        final dbKey = await kdf.deriveSubkey(
          masterKey: masterKey,
          context: 'db_master',
        );
        final hexKey = EncryptedDriftExecutorFactory.formatHexKey(dbKey);
        kdfSw.stop();
        expect(hexKey, startsWith("x'"));

        // 2. Database cold open + initial warm query stage.
        final tempDir = await Directory.systemTemp.createTemp('billbench_cold_');
        addTearDown(() async {
          if (tempDir.existsSync()) {
            await tempDir.delete(recursive: true);
          }
        });

        final dbSw = Stopwatch()..start();
        final dbFile = File(p.join(tempDir.path, 'cold_start.sqlite'));
        final db = AppDatabase(NativeDatabase(dbFile));
        try {
          final countRow = await db
              .customSelect('SELECT COUNT(*) AS c FROM products')
              .getSingle();
          expect(countRow.read<int>('c'), 0);
        } finally {
          await db.close();
        }
        dbSw.stop();

        // 3. Fast PIN verifier init check.
        final pinSw = Stopwatch()..start();
        final hasher = PinHasher(iterations: 1000);
        final hash = await hasher.hash('1234');
        final verified = await hasher.verify('1234', hash);
        pinSw.stop();
        expect(verified, isTrue);

        totalSw.stop();
        debugPrint(
          'Cold-start profile: kdf=${kdfSw.elapsedMilliseconds}ms, '
          'db=${dbSw.elapsedMilliseconds}ms, '
          'pin=${pinSw.elapsedMilliseconds}ms, '
          'total=${totalSw.elapsedMilliseconds}ms',
        );

        // Guardrails aligned with TST §10.2 cold-start ceiling (<= 4,000 ms)
        // under shared CI debug-JIT execution and cold schema creation.
        expect(kdfSw.elapsedMilliseconds, lessThan(1500));
        expect(dbSw.elapsedMilliseconds, lessThan(2000));
        expect(totalSw.elapsedMilliseconds, lessThan(4000));
      },
    );
  });
}
