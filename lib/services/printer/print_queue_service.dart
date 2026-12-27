// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:typed_data';

import 'package:billbench/services/printer/raw_socket_printer.dart';

enum PrintJobStatus { queued, printing, failed, printed }

class PrintJob {
  const PrintJob({
    required this.id,
    required this.billNo,
    required this.escPosBytes,
    this.attempts = 0,
    this.lastError,
    this.status = PrintJobStatus.queued,
  });

  final String id;
  final String billNo;
  final Uint8List escPosBytes;
  final int attempts;
  final String? lastError;
  final PrintJobStatus status;

  PrintJob copyWith({
    int? attempts,
    String? lastError,
    PrintJobStatus? status,
  }) =>
      PrintJob(
        id: id,
        billNo: billNo,
        escPosBytes: escPosBytes,
        attempts: attempts ?? this.attempts,
        lastError: lastError ?? this.lastError,
        status: status ?? this.status,
      );
}

/// Offline print queue that buffers failed thermal print jobs for one-tap retry.
class PrintQueueService {
  PrintQueueService({required EscPosTransport transport})
      : _transport = transport; // ignore: prefer_initializing_formals

  final EscPosTransport _transport;
  final List<PrintJob> _jobs = [];

  List<PrintJob> get jobs => List.unmodifiable(_jobs);

  void enqueue(PrintJob job) {
    _jobs.add(job);
  }

  Future<PrintJob?> processNext() async {
    final idx = _jobs.indexWhere((j) => j.status == PrintJobStatus.queued);
    if (idx == -1) return null;
    return _executeAt(idx);
  }

  Future<PrintJob> retryJob(String id) async {
    final idx = _jobs.indexWhere((j) => j.id == id);
    if (idx == -1) {
      throw StateError('Print job $id not found.');
    }
    return _executeAt(idx);
  }

  Future<PrintJob> _executeAt(int idx) async {
    final job = _jobs[idx];
    _jobs[idx] = job.copyWith(status: PrintJobStatus.printing);
    try {
      await _transport.sendBytes(job.escPosBytes);
      final done = _jobs[idx].copyWith(
        status: PrintJobStatus.printed,
        attempts: job.attempts + 1,
      );
      _jobs[idx] = done;
      return done;
    } catch (e) {
      final failed = _jobs[idx].copyWith(
        status: PrintJobStatus.failed,
        attempts: job.attempts + 1,
        lastError: e.toString(),
      );
      _jobs[idx] = failed;
      return failed;
    }
  }

  void clearCompleted() {
    _jobs.removeWhere((j) => j.status == PrintJobStatus.printed);
  }
}
