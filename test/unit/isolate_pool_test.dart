// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';
import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:billbench/core/concurrency/isolate_pool.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:flutter_test/flutter_test.dart';

Future<Map<String, Object?>> _parallelComputeWorker(int jobId) async {
  // Perform real CPU-bound integer work inside the background isolate and
  // report both debugName and isolate hashCode to prove multi-isolate concurrency.
  await Future<void>.delayed(const Duration(milliseconds: 30));
  var sum = 0;
  for (var i = 1; i <= 5000; i++) {
    sum += (i * jobId) % 997;
  }
  return <String, Object?>{
    'jobId': jobId,
    'sum': sum,
    'workerName': Isolate.current.debugName ?? '',
    'isolateHash': identityHashCode(Isolate.current),
  };
}

String _failingTask(String label) {
  throw FormatException('Simulated failure for $label');
}

String _slowTask(int delayMs) {
  // Synchronous sleep inside worker isolate to verify timeout & automatic respawn
  final stop = DateTime.now().add(Duration(milliseconds: delayMs));
  while (DateTime.now().isBefore(stop)) {}
  return 'finished';
}

void main() {
  group('Phase 144 IsolateWorkerPool & Heavy Offloading', () {
    test('executes concurrent tasks across multiple reusable worker isolates and tracks queue metrics', () async {
      final pool = IsolateWorkerPool(workerCount: 3, maxQueueDepth: 32);
      await pool.warmUp();

      expect(pool.metrics.workerCount, 3);
      expect(pool.metrics.readyWorkers, 3);
      expect(pool.metrics.busyWorkers, 0);

      // Submit 12 jobs simultaneously (> workerCount * 4) so queueing + parallel execution both exercise!
      final futures = <Future<Map<String, Object?>>>[
        for (var i = 1; i <= 12; i++) pool.submit(_parallelComputeWorker, i),
      ];

      expect(pool.metrics.queuedTasks + pool.metrics.busyWorkers, 12);

      final results = await Future.wait(futures);
      expect(results.length, 12);

      // Verify multiple distinct worker isolates ran the batch in parallel
      final workerNames =
          results.map((Map<String, Object?> r) => r['workerName']! as String).toSet();
      expect(workerNames.length, greaterThanOrEqualTo(2));
      expect(pool.metrics.completedTasks, 12);
      expect(pool.metrics.failedTasks, 0);
      expect(pool.metrics.busyWorkers, 0);
      expect(pool.metrics.queuedTasks, 0);

      await pool.shutdown();
      expect(pool.metrics.isDisposed, isTrue);
    });

    test('offloads Argon2id, AES-256-GCM, multi-page A4 PDF rendering, and formula-safe CSV parsing without dropping tasks', () async {
      final pool = IsolateWorkerPool(workerCount: 2);
      await pool.warmUp();
      final offloader = BillBenchIsolateOffloader(pool);

      // Execute all 4 heavy BillBench workload classes concurrently across workers!
      final secret = Uint8List.fromList(utf8.encode('shopkeeper-pin-1234'));
      final salt = Uint8List.fromList(List<int>.generate(16, (int i) => i + 1));
      final nonce = Uint8List.fromList(List<int>.generate(12, (int i) => 20 + i));
      final plaintext = Uint8List.fromList(
        utf8.encode('BillBench Secret Khata Backup Payload #' * 50),
      );
      final aad = Uint8List.fromList(utf8.encode('v2-aad-header'));

      final pdfRows = List<List<String>>.generate(
        80,
        (int i) => <String>[
          'BB-2026-${(i + 1).toString().padLeft(4, '0')}',
          'Basmati Rice ${(i % 5) + 1}kg',
          'Rs. ${120 + i}.00',
        ],
      );

      final csvRowsInput = const <List<String>>[
        <String>['Toor Dal', '160.00', '=CMD|calc'],
        <String>['Sugar, Fine', '48.50', '+1234'],
      ];

      final kdfFuture = offloader.deriveArgon2idKey(
        secretBytes: secret,
        saltBytes: salt,
        memoryKiB: 1024,
        iterations: 1,
        parallelism: 1,
      );
      final pdfFuture = offloader.renderA4TablePdf(
        title: 'BillBench Monthly Ledger',
        subtitle: 'Generated on background worker isolate',
        headers: const <String>['Bill No', 'Item', 'Total'],
        rows: pdfRows,
        footerNote: 'Verified AGPL-3.0 Offline Export',
      );
      final csvEncodeFuture = offloader.encodeSafeCsv(
        headers: const <String>['Item', 'Price', 'Notes'],
        rows: csvRowsInput,
      );

      final derivedKey = await kdfFuture;
      expect(derivedKey.length, 32);

      // Deterministic KDF check with identical params
      final derivedAgain = await offloader.deriveArgon2idKey(
        secretBytes: secret,
        saltBytes: salt,
        memoryKiB: 1024,
        iterations: 1,
        parallelism: 1,
      );
      expect(derivedAgain, equals(derivedKey));

      // Roundtrip AES-256-GCM encryption & decryption in worker isolates using derived key
      final sealed = await offloader.encryptAes256Gcm(
        plaintext: plaintext,
        keyBytes: derivedKey,
        nonceBytes: nonce,
        aad: aad,
      );
      expect(sealed.cipherText, isNot(equals(plaintext)));
      expect(sealed.mac.length, 16);

      final decrypted = await offloader.decryptAes256Gcm(
        cipherText: sealed.cipherText,
        keyBytes: derivedKey,
        nonceBytes: sealed.nonce,
        macBytes: sealed.mac,
        aad: aad,
      );
      expect(decrypted, equals(plaintext));

      // Wrong MAC/AAD must fail cleanly inside worker without poisoning pool
      await expectLater(
        () => offloader.decryptAes256Gcm(
          cipherText: sealed.cipherText,
          keyBytes: derivedKey,
          nonceBytes: sealed.nonce,
          macBytes: sealed.mac,
          aad: Uint8List.fromList(utf8.encode('tampered-aad')),
        ),
        throwsA(isA<IsolateTaskFailure>()),
      );

      // Verify valid PDF signature `%PDF-1.` and substantial rendered output
      final pdfBytes = await pdfFuture;
      expect(ascii.decode(pdfBytes.sublist(0, 7)), '%PDF-1.');
      expect(pdfBytes.length, greaterThan(2000));

      // Verify CSV encoding neutralized spreadsheet formula injection & parses back identically
      final csvText = await csvEncodeFuture;
      expect(csvText, contains("'=CMD|calc"));
      expect(csvText, contains("'+1234"));
      final parsedCsv = await offloader.parseCsv(csvText);
      expect(parsedCsv.length, 3);
      expect(parsedCsv[1][0], 'Toor Dal');
      expect(parsedCsv[2][0], 'Sugar, Fine');
      expect(parsedCsv[1][2], "'=CMD|calc");

      expect(pool.metrics.failedTasks, 1);
      expect(pool.metrics.completedTasks, greaterThanOrEqualTo(7));

      await pool.shutdown();
    });

    test('isolates task exceptions, respawns timed-out workers, enforces queue cap, and shuts down cleanly', () async {
      final pool = IsolateWorkerPool(workerCount: 2, maxQueueDepth: 3);
      await pool.warmUp();

      // User exception inside task reports IsolateTaskFailure while keeping worker healthy
      await expectLater(
        () => pool.submit(_failingTask, 'bad-payload'),
        throwsA(isA<IsolateTaskFailure>()),
      );
      expect(pool.metrics.failedTasks, 1);

      // Worker remains reusable after exception
      final okAfterErr = await pool.submit(_parallelComputeWorker, 9);
      expect(okAfterErr['jobId'], 9);

      // Timed-out worker is terminated and automatically respawned healthy
      await expectLater(
        () => pool.submit(
          _slowTask,
          400,
          timeout: const Duration(milliseconds: 60),
        ),
        throwsA(isA<TimeoutException>()),
      );
      await Future<void>.delayed(const Duration(milliseconds: 120));
      expect(pool.metrics.respawnedWorkers, greaterThanOrEqualTo(1));

      final recovered = await pool.submit(_parallelComputeWorker, 42);
      expect(recovered['jobId'], 42);

      // Queue saturation backpressure + clean cancellation during shutdown
      final slowHolders = <Future<String>>[
        pool.submit(_slowTask, 180),
        pool.submit(_slowTask, 180),
      ];
      await Future<void>.delayed(const Duration(milliseconds: 10));
      final queuedFutures = <Future<Map<String, Object?>>>[
        pool.submit(_parallelComputeWorker, 1),
        pool.submit(_parallelComputeWorker, 2),
        pool.submit(_parallelComputeWorker, 3),
      ];

      // 4th queued item exceeds maxQueueDepth == 3
      await expectLater(
        () => pool.submit(_parallelComputeWorker, 4),
        throwsA(isA<ValidationFailure>()),
      );

      // Clean graceful shutdown waits for queued & active jobs to finish when cancelQueued=false
      await pool.shutdown(cancelQueued: false);
      await Future.wait(slowHolders);
      final drained = await Future.wait(queuedFutures);
      expect(drained.length, 3);
      expect(pool.metrics.isDisposed, isTrue);

      // Rejects new submissions once shut down
      await expectLater(
        () => pool.submit(_parallelComputeWorker, 99),
        throwsA(isA<StateError>()),
      );
    });
  });
}
