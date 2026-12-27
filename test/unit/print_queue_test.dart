// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:typed_data';

import 'package:billbench/services/printer/print_queue_service.dart';
import 'package:billbench/services/printer/raw_socket_printer.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeEscPosTransport implements EscPosTransport {
  bool shouldFail = true;
  final List<Uint8List> sent = [];

  @override
  Future<void> sendBytes(Uint8List bytes) async {
    if (shouldFail) {
      throw StateError('Bluetooth printer disconnected');
    }
    sent.add(bytes);
  }
}

void main() {
  group('PrintQueueService (Phase 88)', () {
    test('queues failed job and succeeds on retry when printer reconnects',
        () async {
      final transport = _FakeEscPosTransport();
      final queue = PrintQueueService(transport: transport);

      queue.enqueue(
        PrintJob(
          id: 'job-1',
          billNo: 'B0001',
          escPosBytes: Uint8List.fromList([0x1B, 0x40]),
        ),
      );

      final firstAttempt = await queue.processNext();
      expect(firstAttempt?.status, PrintJobStatus.failed);
      expect(firstAttempt?.attempts, 1);
      expect(firstAttempt?.lastError, contains('disconnected'));

      transport.shouldFail = false;
      final retried = await queue.retryJob('job-1');
      expect(retried.status, PrintJobStatus.printed);
      expect(retried.attempts, 2);
      expect(transport.sent, hasLength(1));

      queue.clearCompleted();
      expect(queue.jobs, isEmpty);
    });
  });
}
