// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:billbench/services/printer/raw_socket_printer.dart';
import 'package:flutter/services.dart' show MissingPluginException;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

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

  factory PrintJob.fromJson(Map<String, Object?> json) {
    return PrintJob(
      id: json['id'] as String,
      billNo: json['billNo'] as String,
      escPosBytes: Uint8List.fromList(
        base64Decode(json['escPosBase64'] as String),
      ),
      attempts: (json['attempts'] as int?) ?? 0,
      lastError: json['lastError'] as String?,
      status: PrintJobStatus.values.byName(
        (json['status'] as String?) ?? PrintJobStatus.queued.name,
      ),
    );
  }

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

  Map<String, Object?> toJson() => <String, Object?>{
        'id': id,
        'billNo': billNo,
        'escPosBase64': base64Encode(escPosBytes),
        'attempts': attempts,
        if (lastError != null) 'lastError': lastError,
        'status': status.name,
      };
}

/// Persistence seam allowing offline print queue jobs to survive app restarts (`Phase 88`).
abstract interface class PrintQueueStore {
  Future<List<PrintJob>> loadJobs();
  Future<void> saveJobs(List<PrintJob> jobs);
}

class FilePrintQueueStore implements PrintQueueStore {
  FilePrintQueueStore({Future<Directory> Function()? directoryProvider})
      : _directoryProvider =
            directoryProvider ?? getApplicationDocumentsDirectory;

  static const String fileName = 'billbench_print_queue.json';

  final Future<Directory> Function() _directoryProvider;

  Future<File> _resolveFile() async {
    final dir = await _directoryProvider();
    if (!dir.existsSync()) await dir.create(recursive: true);
    return File(p.join(dir.path, fileName));
  }

  @override
  Future<List<PrintJob>> loadJobs() async {
    try {
      final file = await _resolveFile();
      if (!file.existsSync()) return const <PrintJob>[];
      final raw = jsonDecode(await file.readAsString());
      if (raw is! List<dynamic>) return const <PrintJob>[];
      return raw
          .map(
            (dynamic e) => PrintJob.fromJson(
              Map<String, Object?>.from(e as Map<dynamic, dynamic>),
            ),
          )
          .toList(growable: false);
    } on MissingPluginException {
      return const <PrintJob>[];
    } on Object {
      return const <PrintJob>[];
    }
  }

  @override
  Future<void> saveJobs(List<PrintJob> jobs) async {
    try {
      final file = await _resolveFile();
      await file.writeAsString(
        jsonEncode(jobs.map((PrintJob j) => j.toJson()).toList()),
        flush: true,
      );
    } on MissingPluginException {
      // Ignore in headless tests.
    } on UnimplementedError {
      // Ignore when path_provider unavailable.
    } on FileSystemException {
      // Keep running cleanly on transient FS failure.
    }
  }
}

class InMemoryPrintQueueStore implements PrintQueueStore {
  List<PrintJob> _jobs = <PrintJob>[];

  @override
  Future<List<PrintJob>> loadJobs() async => List<PrintJob>.unmodifiable(_jobs);

  @override
  Future<void> saveJobs(List<PrintJob> jobs) async {
    _jobs = List<PrintJob>.from(jobs);
  }
}

final printQueueStoreProvider = Provider<PrintQueueStore>(
  (Ref ref) => FilePrintQueueStore(),
);

final escPosTransportProvider = Provider<EscPosTransport>((Ref ref) {
  final lan = ref.watch(lanPrinterConfigProvider);
  if (lan.enabled && lan.isValid) {
    return RawSocketPrinter(host: lan.host, port: lan.port);
  }
  return const RawSocketPrinter(host: '');
});

final printQueueServiceProvider = Provider<PrintQueueService>((Ref ref) {
  return PrintQueueService(
    transport: ref.watch(escPosTransportProvider),
    store: ref.watch(printQueueStoreProvider),
  );
});

final printQueueNotifierProvider =
    NotifierProvider<PrintQueueNotifier, List<PrintJob>>(
  PrintQueueNotifier.new,
);

/// Reactive notifier wrapping [PrintQueueService] for one-tap UI Retry (`Phase 88`).
class PrintQueueNotifier extends Notifier<List<PrintJob>> {
  bool _mutatedLocally = false;

  PrintQueueService get _service => ref.read(printQueueServiceProvider);

  @override
  List<PrintJob> build() {
    _mutatedLocally = false;
    unawaited(_restore());
    return List<PrintJob>.unmodifiable(_service.jobs);
  }

  Future<void> _restore() async {
    await _service.restoreFromDisk();
    if (!_mutatedLocally && ref.mounted) {
      state = _service.jobs;
    }
  }

  Future<PrintJob> enqueueAndTryPrint(PrintJob job) async {
    _mutatedLocally = true;
    final res = await _service.enqueueAndTryPrint(job);
    state = _service.jobs;
    return res;
  }

  Future<PrintJob> retryJob(String id) async {
    _mutatedLocally = true;
    final res = await _service.retryJob(id);
    state = _service.jobs;
    return res;
  }

  Future<int> retryAllFailed() async {
    _mutatedLocally = true;
    final count = await _service.retryAllFailed();
    state = _service.jobs;
    return count;
  }

  Future<void> clearCompleted() async {
    _mutatedLocally = true;
    _service.clearCompleted();
    await _service.persist();
    state = _service.jobs;
  }
}

/// Offline print queue that buffers failed thermal print jobs for one-tap retry (`Phase 88`).
class PrintQueueService {
  PrintQueueService({
    required EscPosTransport transport,
    PrintQueueStore? store,
  }) : this._internal(transport, store);

  PrintQueueService._internal(this._transport, this._store);

  final EscPosTransport _transport;
  final PrintQueueStore? _store;
  final List<PrintJob> _jobs = <PrintJob>[];

  List<PrintJob> get jobs => List.unmodifiable(_jobs);

  int get failedCount =>
      _jobs.where((PrintJob j) => j.status == PrintJobStatus.failed).length;

  /// Loads any persisted pending/failed jobs cleanly on startup.
  Future<void> restoreFromDisk() async {
    final store = _store;
    if (store == null) return;
    final loaded = await store.loadJobs();
    if (loaded.isEmpty && _jobs.isNotEmpty) return;
    _jobs
      ..clear()
      ..addAll(loaded);
  }

  Future<void> persist() async {
    await _store?.saveJobs(_jobs);
  }

  void enqueue(PrintJob job) {
    _jobs.add(job);
    unawaited(persist());
  }

  /// Enqueues [job] and attempts immediate delivery without blocking checkout on failure.
  Future<PrintJob> enqueueAndTryPrint(PrintJob job) async {
    _jobs.add(job);
    return _executeAt(_jobs.length - 1);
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

  /// Retries all failed jobs in queue order and returns how many succeeded.
  Future<int> retryAllFailed() async {
    var succeeded = 0;
    final failedIds = _jobs
        .where((PrintJob j) => j.status == PrintJobStatus.failed)
        .map((PrintJob j) => j.id)
        .toList(growable: false);
    for (final id in failedIds) {
      final result = await retryJob(id);
      if (result.status == PrintJobStatus.printed) {
        succeeded++;
      }
    }
    return succeeded;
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
      await persist();
      return done;
    } catch (e) {
      final failed = _jobs[idx].copyWith(
        status: PrintJobStatus.failed,
        attempts: job.attempts + 1,
        lastError: e.toString(),
      );
      _jobs[idx] = failed;
      await persist();
      return failed;
    }
  }

  void clearCompleted() {
    _jobs.removeWhere((j) => j.status == PrintJobStatus.printed);
    unawaited(persist());
  }
}
