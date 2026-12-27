// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:billbench/core/errors/app_failure.dart';
import 'package:cryptography/cryptography.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

/// Top-level or static task handler executed inside a reusable background
/// [Isolate] (`Phase 144`). Must not capture non-sendable instances.
typedef IsolateTaskHandler<Req, Res> = FutureOr<Res> Function(Req request);

/// Operational telemetry snapshot for [IsolateWorkerPool].
class IsolatePoolMetrics {
  const IsolatePoolMetrics({
    required this.workerCount,
    required this.readyWorkers,
    required this.busyWorkers,
    required this.queuedTasks,
    required this.completedTasks,
    required this.failedTasks,
    required this.respawnedWorkers,
    required this.isShuttingDown,
    required this.isDisposed,
  });

  final int workerCount;
  final int readyWorkers;
  final int busyWorkers;
  final int queuedTasks;
  final int completedTasks;
  final int failedTasks;
  final int respawnedWorkers;
  final bool isShuttingDown;
  final bool isDisposed;
}

/// Exception raised when a background isolate task throws an unhandled error
/// or the pool rejects work during saturation / shutdown (`Phase 144`).
final class IsolateTaskFailure implements Exception {
  const IsolateTaskFailure(
    this.message, {
    this.remoteErrorType,
    this.cause,
  });

  final String message;
  final String? remoteErrorType;
  final Object? cause;

  @override
  String toString() =>
      remoteErrorType == null
          ? 'IsolateTaskFailure: $message'
          : 'IsolateTaskFailure($remoteErrorType): $message';
}

final class _WorkerBootstrap {
  const _WorkerBootstrap({
    required this.workerIndex,
    required this.controlReplyPort,
  });

  final int workerIndex;
  final SendPort controlReplyPort;
}

final class _WorkerCommand {
  const _WorkerCommand({
    required this.taskId,
    required this.kind,
    required this.payload,
    this.customHandler,
  });

  final int taskId;
  final String kind;
  final Object? payload;
  final Function? customHandler;
}

final class _WorkerReply {
  const _WorkerReply.success({
    required this.taskId,
    required this.workerName,
    required this.result,
  })  : ok = true,
        errorType = null,
        errorMessage = null;

  const _WorkerReply.failure({
    required this.taskId,
    required this.workerName,
    required this.errorType,
    required this.errorMessage,
  })  : ok = false,
        result = null;

  final int taskId;
  final String workerName;
  final bool ok;
  final Object? result;
  final String? errorType;
  final String? errorMessage;
}

final class _ShutdownSentinel {
  const _ShutdownSentinel();
}

final class _QueuedJob<Res> {
  _QueuedJob({
    required this.taskId,
    required this.kind,
    required this.payload,
    required this.completer,
    this.customHandler,
    this.timeout,
  });

  final int taskId;
  final String kind;
  final Object? payload;
  final Function? customHandler;
  final Duration? timeout;
  final Completer<Res> completer;
}

final class _WorkerSlot {
  _WorkerSlot({required this.workerIndex});

  final int workerIndex;
  Isolate? isolate;
  SendPort? commandPort;
  ReceivePort? receivePort;
  ReceivePort? exitPort;
  StreamSubscription<dynamic>? receiveSub;
  StreamSubscription<dynamic>? exitSub;
  bool ready = false;
  bool busy = false;
  int? activeTaskId;
  Completer<Object?>? activeCompleter;
  Timer? activeTimeout;
  Completer<void> readyCompleter = Completer<void>();
}

/// Top-level worker isolate loop handling built-in heavy workloads
/// (Argon2id, AES-256-GCM, A4 PDF layout, RFC 4180 CSV) as well as generic
/// top-level/static [IsolateTaskHandler] functions without respawning per task.
@pragma('vm:entry-point')
Future<void> _workerIsolateMain(_WorkerBootstrap bootstrap) async {
  final inbox = ReceivePort();
  bootstrap.controlReplyPort.send(inbox.sendPort);

  final workerLabel = 'billbench-worker-${bootstrap.workerIndex}';
  await for (final dynamic message in inbox) {
    if (message is _ShutdownSentinel) {
      inbox.close();
      break;
    }
    if (message is! _WorkerCommand) {
      continue;
    }

    try {
      final Object? result = await _executeBuiltInOrCustom(message);
      bootstrap.controlReplyPort.send(
        _WorkerReply.success(
          taskId: message.taskId,
          workerName: workerLabel,
          result: result,
        ),
      );
    } on Object catch (e) {
      bootstrap.controlReplyPort.send(
        _WorkerReply.failure(
          taskId: message.taskId,
          workerName: workerLabel,
          errorType: e.runtimeType.toString(),
          errorMessage: e.toString(),
        ),
      );
    }
  }
}

Future<Object?> _executeBuiltInOrCustom(_WorkerCommand cmd) async {
  switch (cmd.kind) {
    case 'argon2id.derive':
      return _runArgon2idTask(cmd.payload! as Map<String, Object?>);
    case 'aes256gcm.encrypt':
      return _runAesEncryptTask(cmd.payload! as Map<String, Object?>);
    case 'aes256gcm.decrypt':
      return _runAesDecryptTask(cmd.payload! as Map<String, Object?>);
    case 'pdf.render_a4_table':
      return _runPdfRenderTask(cmd.payload! as Map<String, Object?>);
    case 'csv.parse':
      return _runCsvParseTask(cmd.payload! as Map<String, Object?>);
    case 'csv.encode':
      return _runCsvEncodeTask(cmd.payload! as Map<String, Object?>);
    case 'custom':
      final dynamic fn = cmd.customHandler;
      if (fn == null) {
        throw const ValidationFailure('Missing custom isolate handler.');
      }
      return await (fn(cmd.payload) as FutureOr<Object?>);
    default:
      throw ValidationFailure('Unknown isolate worker task kind "${cmd.kind}".');
  }
}

Future<TransferableTypedData> _runArgon2idTask(
  Map<String, Object?> args,
) async {
  final secretBytes =
      (args['secret']! as TransferableTypedData).materialize().asUint8List();
  final saltBytes =
      (args['salt']! as TransferableTypedData).materialize().asUint8List();
  final memoryKiB = args['memoryKiB']! as int;
  final iterations = args['iterations']! as int;
  final parallelism = args['parallelism']! as int;
  final hashLength = args['hashLength']! as int;

  final kdf = Argon2id(
    memory: memoryKiB,
    iterations: iterations,
    parallelism: parallelism,
    hashLength: hashLength,
  );
  final derived = await kdf.deriveKey(
    secretKey: SecretKey(secretBytes),
    nonce: saltBytes,
  );
  final out = Uint8List.fromList(await derived.extractBytes());
  return TransferableTypedData.fromList(<Uint8List>[out]);
}

Future<Map<String, Object?>> _runAesEncryptTask(
  Map<String, Object?> args,
) async {
  final plaintext =
      (args['plaintext']! as TransferableTypedData).materialize().asUint8List();
  final keyBytes =
      (args['key']! as TransferableTypedData).materialize().asUint8List();
  final nonceBytes =
      (args['nonce']! as TransferableTypedData).materialize().asUint8List();
  final aadTransfer = args['aad'] as TransferableTypedData?;
  final aad = aadTransfer == null
      ? const <int>[]
      : aadTransfer.materialize().asUint8List();

  final cipher = AesGcm.with256bits();
  final box = await cipher.encrypt(
    plaintext,
    secretKey: SecretKey(keyBytes),
    nonce: nonceBytes,
    aad: aad,
  );
  return <String, Object?>{
    'nonce': TransferableTypedData.fromList(
      <Uint8List>[Uint8List.fromList(box.nonce)],
    ),
    'cipherText': TransferableTypedData.fromList(
      <Uint8List>[Uint8List.fromList(box.cipherText)],
    ),
    'mac': TransferableTypedData.fromList(
      <Uint8List>[Uint8List.fromList(box.mac.bytes)],
    ),
  };
}

Future<TransferableTypedData> _runAesDecryptTask(
  Map<String, Object?> args,
) async {
  final cipherText =
      (args['cipherText']! as TransferableTypedData).materialize().asUint8List();
  final keyBytes =
      (args['key']! as TransferableTypedData).materialize().asUint8List();
  final nonce =
      (args['nonce']! as TransferableTypedData).materialize().asUint8List();
  final mac =
      (args['mac']! as TransferableTypedData).materialize().asUint8List();
  final aadTransfer = args['aad'] as TransferableTypedData?;
  final aad = aadTransfer == null
      ? const <int>[]
      : aadTransfer.materialize().asUint8List();

  final cipher = AesGcm.with256bits();
  final cleartext = await cipher.decrypt(
    SecretBox(cipherText, nonce: nonce, mac: Mac(mac)),
    secretKey: SecretKey(keyBytes),
    aad: aad,
  );
  return TransferableTypedData.fromList(
    <Uint8List>[Uint8List.fromList(cleartext)],
  );
}

Future<TransferableTypedData> _runPdfRenderTask(
  Map<String, Object?> args,
) async {
  final title = args['title']! as String;
  final subtitle = args['subtitle'] as String? ?? '';
  final headers = (args['headers']! as List<dynamic>).cast<String>();
  final rows = (args['rows']! as List<dynamic>)
      .map((dynamic r) => (r as List<dynamic>).cast<String>())
      .toList(growable: false);
  final footerNote = args['footerNote'] as String? ?? '';

  final doc = pw.Document();
  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(24),
      build: (pw.Context context) => <pw.Widget>[
        pw.Text(
          title,
          style: pw.TextStyle(
            fontSize: 18,
            fontWeight: pw.FontWeight.bold,
          ),
        ),
        if (subtitle.isNotEmpty) ...<pw.Widget>[
          pw.SizedBox(height: 4),
          pw.Text(subtitle, style: const pw.TextStyle(fontSize: 11)),
        ],
        pw.SizedBox(height: 12),
        pw.TableHelper.fromTextArray(
          headers: headers,
          data: rows,
          headerStyle: pw.TextStyle(
            fontWeight: pw.FontWeight.bold,
            fontSize: 10,
          ),
          cellStyle: const pw.TextStyle(fontSize: 9),
          cellPadding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          headerDecoration: const pw.BoxDecoration(color: PdfColors.grey200),
          border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.5),
        ),
        if (footerNote.isNotEmpty) ...<pw.Widget>[
          pw.SizedBox(height: 12),
          pw.Text(footerNote, style: const pw.TextStyle(fontSize: 9)),
        ],
      ],
    ),
  );

  final bytes = await doc.save();
  return TransferableTypedData.fromList(<Uint8List>[bytes]);
}

List<List<String>> _runCsvParseTask(Map<String, Object?> args) {
  final raw = args['csvText']! as String;
  final trimEmptyLines = args['trimEmptyLines'] as bool? ?? true;
  if (raw.isEmpty) return const <List<String>>[];

  final rows = <List<String>>[];
  var currentRow = <String>[];
  final cell = StringBuffer();
  var inQuotes = false;

  for (var i = 0; i < raw.length; i++) {
    final ch = raw.codeUnitAt(i);
    if (inQuotes) {
      if (ch == 0x22) {
        // Check escaped double-quote ""
        if (i + 1 < raw.length && raw.codeUnitAt(i + 1) == 0x22) {
          cell.writeCharCode(0x22);
          i++;
        } else {
          inQuotes = false;
        }
      } else {
        cell.writeCharCode(ch);
      }
      continue;
    }

    if (ch == 0x22 && cell.isEmpty) {
      inQuotes = true;
    } else if (ch == 0x2c) {
      currentRow.add(cell.toString());
      cell.clear();
    } else if (ch == 0x0d || ch == 0x0a) {
      if (ch == 0x0d && i + 1 < raw.length && raw.codeUnitAt(i + 1) == 0x0a) {
        i++;
      }
      currentRow.add(cell.toString());
      cell.clear();
      final isBlankLine =
          currentRow.length == 1 && currentRow.first.trim().isEmpty;
      if (!trimEmptyLines || !isBlankLine) {
        rows.add(currentRow);
      }
      currentRow = <String>[];
    } else {
      cell.writeCharCode(ch);
    }
  }

  if (cell.isNotEmpty || currentRow.isNotEmpty) {
    currentRow.add(cell.toString());
    final isBlankLine =
        currentRow.length == 1 && currentRow.first.trim().isEmpty;
    if (!trimEmptyLines || !isBlankLine) {
      rows.add(currentRow);
    }
  }
  return rows;
}

String _runCsvEncodeTask(Map<String, Object?> args) {
  final headers = (args['headers']! as List<dynamic>).cast<String>();
  final rows = (args['rows']! as List<dynamic>)
      .map((dynamic r) => (r as List<dynamic>).cast<String>())
      .toList(growable: false);
  final escapeFormulas = args['escapeFormulas'] as bool? ?? true;

  String encodeCell(String raw) {
    var value = raw;
    if (escapeFormulas && value.isNotEmpty) {
      final first = value[0];
      if (first == '=' ||
          first == '+' ||
          first == '-' ||
          first == '@' ||
          first == '\t' ||
          first == '\r') {
        value = "'$value";
      }
    }
    final needsQuote = value.contains(',') ||
        value.contains('"') ||
        value.contains('\n') ||
        value.contains('\r');
    if (!needsQuote) return value;
    return '"${value.replaceAll('"', '""')}"';
  }

  final out = StringBuffer()
    ..writeln(headers.map(encodeCell).join(','));
  for (final row in rows) {
    out.writeln(row.map(encodeCell).join(','));
  }
  return out.toString();
}

/// Reusable fixed-size pool of long-lived worker [Isolate]s preventing UI frame
/// drops during heavy crypto (Argon2id, AES-256-GCM), multi-page A4 PDF layout,
/// and bulk CSV parsing (`Phase 144`).
class IsolateWorkerPool {
  IsolateWorkerPool({
    int? workerCount,
    this.maxQueueDepth = 256,
    this.defaultTaskTimeout = const Duration(seconds: 30),
  }) : workerCount =
            workerCount ?? math.min(4, math.max(2, Platform.numberOfProcessors ~/ 2)) {
    if (this.workerCount <= 0) {
      throw ValidationFailure(
        'IsolateWorkerPool workerCount must be >= 1, got ${this.workerCount}.',
      );
    }
    if (maxQueueDepth <= 0) {
      throw ValidationFailure(
        'IsolateWorkerPool maxQueueDepth must be >= 1, got $maxQueueDepth.',
      );
    }
    _slots = List<_WorkerSlot>.generate(
      this.workerCount,
      (int idx) => _WorkerSlot(workerIndex: idx),
    );
  }

  final int workerCount;
  final int maxQueueDepth;
  final Duration defaultTaskTimeout;

  late final List<_WorkerSlot> _slots;
  final Queue<_QueuedJob<Object?>> _queue = Queue<_QueuedJob<Object?>>();

  bool _warmedUp = false;
  bool _shuttingDown = false;
  bool _disposed = false;
  int _nextTaskId = 1;
  int _completedTasks = 0;
  int _failedTasks = 0;
  int _respawnedWorkers = 0;

  IsolatePoolMetrics get metrics {
    var ready = 0;
    var busy = 0;
    for (final s in _slots) {
      if (s.ready) ready++;
      if (s.busy) busy++;
    }
    return IsolatePoolMetrics(
      workerCount: workerCount,
      readyWorkers: ready,
      busyWorkers: busy,
      queuedTasks: _queue.length,
      completedTasks: _completedTasks,
      failedTasks: _failedTasks,
      respawnedWorkers: _respawnedWorkers,
      isShuttingDown: _shuttingDown,
      isDisposed: _disposed,
    );
  }

  /// Pre-spawns all [workerCount] reusable worker isolates concurrently.
  Future<void> warmUp() async {
    if (_disposed || _shuttingDown) {
      throw StateError('IsolateWorkerPool cannot warmUp after shutdown.');
    }
    if (!_warmedUp) {
      _warmedUp = true;
      await Future.wait<void>(
        _slots.map(_spawnWorker),
      );
    }
    await Future.wait<void>(
      _slots.map((_WorkerSlot s) => s.readyCompleter.future),
    );
  }

  /// Submits a pure top-level or static [IsolateTaskHandler] onto an idle
  /// worker isolate, queueing FIFO when all workers are busy.
  Future<Res> submit<Req, Res>(
    IsolateTaskHandler<Req, Res> handler,
    Req request, {
    Duration? timeout,
  }) {
    return _enqueue<Res>(
      kind: 'custom',
      payload: request,
      customHandler: handler,
      timeout: timeout,
    );
  }

  /// Submits a built-in heavy task (`argon2id.derive`, `aes256gcm.encrypt`,
  /// `aes256gcm.decrypt`, `pdf.render_a4_table`, `csv.parse`, `csv.encode`).
  Future<Res> submitBuiltIn<Res>(
    String kind,
    Object? payload, {
    Duration? timeout,
  }) {
    return _enqueue<Res>(
      kind: kind,
      payload: payload,
      timeout: timeout,
    );
  }

  Future<Res> _enqueue<Res>({
    required String kind,
    required Object? payload,
    Function? customHandler,
    Duration? timeout,
  }) {
    if (_disposed || _shuttingDown) {
      return Future<Res>.error(
        StateError('IsolateWorkerPool is shut down and no longer accepts tasks.'),
      );
    }
    if (_queue.length >= maxQueueDepth) {
      return Future<Res>.error(
        ValidationFailure(
          'IsolateWorkerPool queue saturated ($maxQueueDepth pending tasks).',
        ),
      );
    }

    final taskId = _nextTaskId++;
    final completer = Completer<Object?>();
    final job = _QueuedJob<Object?>(
      taskId: taskId,
      kind: kind,
      payload: payload,
      customHandler: customHandler,
      timeout: timeout ?? defaultTaskTimeout,
      completer: completer,
    );
    _queue.addLast(job);

    if (!_warmedUp) {
      unawaited(warmUp().catchError((Object _) {}));
    } else {
      _dispatchAvailable();
    }

    return completer.future.then<Res>((Object? val) => val as Res);
  }

  Future<void> _spawnWorker(_WorkerSlot slot) async {
    if (_disposed || _shuttingDown) return;

    final receivePort = ReceivePort();
    final exitPort = ReceivePort();
    slot.receivePort = receivePort;
    slot.exitPort = exitPort;
    slot.ready = false;
    slot.busy = false;
    if (slot.readyCompleter.isCompleted) {
      slot.readyCompleter = Completer<void>();
    }

    slot.receiveSub = receivePort.listen((dynamic message) {
      if (message is SendPort) {
        slot.commandPort = message;
        slot.ready = true;
        if (!slot.readyCompleter.isCompleted) {
          slot.readyCompleter.complete();
        }
        _dispatchAvailable();
        return;
      }

      if (message is _WorkerReply) {
        final completer = slot.activeCompleter;
        final expectedTaskId = slot.activeTaskId;
        slot.activeTimeout?.cancel();
        slot.activeTimeout = null;
        slot.activeCompleter = null;
        slot.activeTaskId = null;
        slot.busy = false;

        if (completer != null &&
            !completer.isCompleted &&
            expectedTaskId == message.taskId) {
          if (message.ok) {
            _completedTasks++;
            completer.complete(message.result);
          } else {
            _failedTasks++;
            completer.completeError(
              IsolateTaskFailure(
                message.errorMessage ?? 'Worker isolate task failed.',
                remoteErrorType: message.errorType,
              ),
            );
          }
        }
        _dispatchAvailable();
      }
    });

    slot.exitSub = exitPort.listen((dynamic _) {
      final activeCompleter = slot.activeCompleter;
      slot.activeTimeout?.cancel();
      slot.activeTimeout = null;
      slot.activeCompleter = null;
      slot.activeTaskId = null;
      slot.ready = false;
      slot.busy = false;
      if (activeCompleter != null && !activeCompleter.isCompleted) {
        _failedTasks++;
        activeCompleter.completeError(
          const IsolateTaskFailure(
            'Worker isolate exited unexpectedly while executing task.',
          ),
        );
      }
      if (!_disposed && !_shuttingDown) {
        _respawnedWorkers++;
        unawaited(_cleanupSlotPorts(slot).then((_) => _spawnWorker(slot)));
      }
    });

    slot.isolate = await Isolate.spawn<_WorkerBootstrap>(
      _workerIsolateMain,
      _WorkerBootstrap(
        workerIndex: slot.workerIndex,
        controlReplyPort: receivePort.sendPort,
      ),
      debugName: 'billbench-worker-${slot.workerIndex}',
      onExit: exitPort.sendPort,
      errorsAreFatal: false,
    );
  }

  void _dispatchAvailable() {
    if (_disposed) return;
    while (_queue.isNotEmpty) {
      _WorkerSlot? idleSlot;
      for (final slot in _slots) {
        if (slot.ready && !slot.busy && slot.commandPort != null) {
          idleSlot = slot;
          break;
        }
      }
      if (idleSlot == null) {
        return;
      }

      final job = _queue.removeFirst();
      final assignedSlot = idleSlot;
      assignedSlot.busy = true;
      assignedSlot.activeTaskId = job.taskId;
      assignedSlot.activeCompleter = job.completer;

      final timeoutDuration = job.timeout;
      if (timeoutDuration != null) {
        assignedSlot.activeTimeout = Timer(timeoutDuration, () {
          if (assignedSlot.activeTaskId == job.taskId &&
              !job.completer.isCompleted) {
            _failedTasks++;
            assignedSlot.activeCompleter = null;
            assignedSlot.activeTaskId = null;
            assignedSlot.busy = false;
            job.completer.completeError(
              TimeoutException(
                'Worker task #${job.taskId} timed out after $timeoutDuration.',
                timeoutDuration,
              ),
            );
            // Kill hung isolate so it doesn't keep spinning; exit listener respawns it.
            assignedSlot.isolate?.kill(priority: Isolate.immediate);
          }
        });
      }

      assignedSlot.commandPort!.send(
        _WorkerCommand(
          taskId: job.taskId,
          kind: job.kind,
          payload: job.payload,
          customHandler: job.customHandler,
        ),
      );
    }
  }

  /// Gracefully drains queued/in-flight tasks (unless [cancelQueued] is `true`),
  /// then shuts down all worker isolates and closes receive ports (`Phase 144`).
  Future<void> shutdown({
    bool cancelQueued = false,
    Duration drainTimeout = const Duration(seconds: 5),
  }) async {
    if (_disposed) return;
    _shuttingDown = true;

    if (cancelQueued) {
      while (_queue.isNotEmpty) {
        final dropped = _queue.removeFirst();
        if (!dropped.completer.isCompleted) {
          dropped.completer.completeError(
            StateError('Task cancelled during IsolateWorkerPool shutdown.'),
          );
        }
      }
    }

    final deadline = DateTime.now().add(drainTimeout);
    while ((_queue.isNotEmpty || _slots.any((_WorkerSlot s) => s.busy)) &&
        DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }

    // Fail any remaining queued or hung in-flight tasks past drainTimeout.
    while (_queue.isNotEmpty) {
      final dropped = _queue.removeFirst();
      if (!dropped.completer.isCompleted) {
        dropped.completer.completeError(
          StateError('Pool shutdown drain timeout expired.'),
        );
      }
    }

    _disposed = true;
    for (final slot in _slots) {
      slot.activeTimeout?.cancel();
      slot.activeTimeout = null;
      final active = slot.activeCompleter;
      if (active != null && !active.isCompleted) {
        active.completeError(
          StateError('Pool forcefully disposed while task in flight.'),
        );
      }
      slot.activeCompleter = null;
      slot.commandPort?.send(const _ShutdownSentinel());
      slot.isolate?.kill(priority: Isolate.immediate);
      slot.isolate = null;
      await _cleanupSlotPorts(slot);
    }
  }

  Future<void> _cleanupSlotPorts(_WorkerSlot slot) async {
    await slot.receiveSub?.cancel();
    slot.receiveSub = null;
    await slot.exitSub?.cancel();
    slot.exitSub = null;
    slot.receivePort?.close();
    slot.receivePort = null;
    slot.exitPort?.close();
    slot.exitPort = null;
    slot.commandPort = null;
  }
}

/// Typed BillBench offloader running Argon2id, AES-256-GCM, A4 PDF layout,
/// and CSV parsing/encoding on [IsolateWorkerPool] (`Phase 144`).
class BillBenchIsolateOffloader {
  const BillBenchIsolateOffloader(this.pool);

  final IsolateWorkerPool pool;

  /// Offloads Argon2id KDF without stalling the UI isolate.
  Future<Uint8List> deriveArgon2idKey({
    required Uint8List secretBytes,
    required Uint8List saltBytes,
    int memoryKiB = 65536,
    int iterations = 3,
    int parallelism = 1,
    int hashLength = 32,
  }) async {
    final transferred = await pool.submitBuiltIn<TransferableTypedData>(
      'argon2id.derive',
      <String, Object?>{
        'secret': TransferableTypedData.fromList(<Uint8List>[secretBytes]),
        'salt': TransferableTypedData.fromList(<Uint8List>[saltBytes]),
        'memoryKiB': memoryKiB,
        'iterations': iterations,
        'parallelism': parallelism,
        'hashLength': hashLength,
      },
    );
    return transferred.materialize().asUint8List();
  }

  /// Offloads AES-256-GCM authenticated encryption across worker isolates.
  Future<({Uint8List nonce, Uint8List cipherText, Uint8List mac})>
      encryptAes256Gcm({
    required Uint8List plaintext,
    required Uint8List keyBytes,
    required Uint8List nonceBytes,
    Uint8List? aad,
  }) async {
    final raw = await pool.submitBuiltIn<Map<String, Object?>>(
      'aes256gcm.encrypt',
      <String, Object?>{
        'plaintext': TransferableTypedData.fromList(<Uint8List>[plaintext]),
        'key': TransferableTypedData.fromList(<Uint8List>[keyBytes]),
        'nonce': TransferableTypedData.fromList(<Uint8List>[nonceBytes]),
        if (aad != null) 'aad': TransferableTypedData.fromList(<Uint8List>[aad]),
      },
    );
    return (
      nonce: (raw['nonce']! as TransferableTypedData).materialize().asUint8List(),
      cipherText: (raw['cipherText']! as TransferableTypedData)
          .materialize()
          .asUint8List(),
      mac: (raw['mac']! as TransferableTypedData).materialize().asUint8List(),
    );
  }

  /// Offloads AES-256-GCM decryption & tag verification across worker isolates.
  Future<Uint8List> decryptAes256Gcm({
    required Uint8List cipherText,
    required Uint8List keyBytes,
    required Uint8List nonceBytes,
    required Uint8List macBytes,
    Uint8List? aad,
  }) async {
    final raw = await pool.submitBuiltIn<TransferableTypedData>(
      'aes256gcm.decrypt',
      <String, Object?>{
        'cipherText': TransferableTypedData.fromList(<Uint8List>[cipherText]),
        'key': TransferableTypedData.fromList(<Uint8List>[keyBytes]),
        'nonce': TransferableTypedData.fromList(<Uint8List>[nonceBytes]),
        'mac': TransferableTypedData.fromList(<Uint8List>[macBytes]),
        if (aad != null) 'aad': TransferableTypedData.fromList(<Uint8List>[aad]),
      },
    );
    return raw.materialize().asUint8List();
  }

  /// Offloads multi-page A4 table PDF generation into a worker isolate.
  Future<Uint8List> renderA4TablePdf({
    required String title,
    required List<String> headers,
    required List<List<String>> rows,
    String subtitle = '',
    String footerNote = '',
  }) async {
    final transferred = await pool.submitBuiltIn<TransferableTypedData>(
      'pdf.render_a4_table',
      <String, Object?>{
        'title': title,
        'subtitle': subtitle,
        'headers': headers,
        'rows': rows,
        'footerNote': footerNote,
      },
    );
    return transferred.materialize().asUint8List();
  }

  /// Offloads RFC 4180 CSV parsing to a worker isolate.
  Future<List<List<String>>> parseCsv(
    String csvText, {
    bool trimEmptyLines = true,
  }) async {
    final raw = await pool.submitBuiltIn<List<dynamic>>(
      'csv.parse',
      <String, Object?>{
        'csvText': csvText,
        'trimEmptyLines': trimEmptyLines,
      },
    );
    return raw
        .map((dynamic r) => (r as List<dynamic>).cast<String>())
        .toList(growable: false);
  }

  /// Offloads formula-safe CSV serialization to a worker isolate.
  Future<String> encodeSafeCsv({
    required List<String> headers,
    required List<List<String>> rows,
    bool escapeFormulas = true,
  }) {
    return pool.submitBuiltIn<String>(
      'csv.encode',
      <String, Object?>{
        'headers': headers,
        'rows': rows,
        'escapeFormulas': escapeFormulas,
      },
    );
  }

  /// Helper decoding UTF-8 bytes safely inside background tasks.
  static String decodeUtf8Bytes(Uint8List bytes) => utf8.decode(bytes);
}

/// Global reusable background worker pool provider (`Phase 144`).
final isolateWorkerPoolProvider = Provider<IsolateWorkerPool>((Ref ref) {
  final pool = IsolateWorkerPool();
  ref.onDispose(() => unawaited(pool.shutdown(cancelQueued: true)));
  return pool;
});

/// Typed offloader for heavy Argon2id, AES-256-GCM, PDF, and CSV work.
final billBenchOffloaderProvider =
    Provider<BillBenchIsolateOffloader>((Ref ref) {
  return BillBenchIsolateOffloader(ref.watch(isolateWorkerPoolProvider));
});
