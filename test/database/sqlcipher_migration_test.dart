// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:billbench/data/database/migration_sqlcipher.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('SqlCipherMigrationEngine', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('bb_mig_test_');
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('isPlaintextSqlite detects SQLite3 header and rejects encrypted bytes', () async {
      final plainFile = File('${tempDir.path}/plain.sqlite');
      await plainFile.writeAsBytes(utf8.encode('SQLite format 3\x00extra_bytes'));
      expect(await SqlCipherMigrationEngine.isPlaintextSqlite(plainFile), isTrue);

      final encFile = File('${tempDir.path}/enc.sqlite');
      await encFile.writeAsBytes(List<int>.generate(32, (i) => i + 10));
      expect(await SqlCipherMigrationEngine.isPlaintextSqlite(encFile), isFalse);
    });

    test('DbParitySnapshot matches identical counts and paise totals', () {
      const a = DbParitySnapshot(
        tableRowCounts: {'bills': 12, 'khata_entries': 5},
        billsTotalPaise: 125000,
        khataNetPaise: 45000,
      );
      const b = DbParitySnapshot(
        tableRowCounts: {'bills': 12, 'khata_entries': 5},
        billsTotalPaise: 125000,
        khataNetPaise: 45000,
      );
      const c = DbParitySnapshot(
        tableRowCounts: {'bills': 12, 'khata_entries': 5},
        billsTotalPaise: 125001,
        khataNetPaise: 45000,
      );

      expect(a.matches(b), isTrue);
      expect(a.matches(c), isFalse);
    });

    test('runAtomicStagingSwap rolls back cleanly on export failure', () async {
      final liveFile = File('${tempDir.path}/billbench.sqlite');
      await liveFile.writeAsBytes(utf8.encode('SQLite format 3\x00original_data'));
      final key = Uint8List.fromList(List<int>.filled(32, 7));

      await expectLater(
        () => SqlCipherMigrationEngine.runAtomicStagingSwap(
          liveDbFile: liveFile,
          keyBytes: key,
          exportAndVerify: (staged, hexKey) async {
            await staged.writeAsBytes([1, 2, 3]);
            throw StateError('Simulated export failure');
          },
        ),
        throwsStateError,
      );

      expect(await liveFile.exists(), isTrue);
      expect(
        utf8.decode(await liveFile.readAsBytes()),
        'SQLite format 3\x00original_data',
      );
      expect(
        await File('${liveFile.path}.v2.staging.sqlite').exists(),
        isFalse,
      );
    });
  });
}
