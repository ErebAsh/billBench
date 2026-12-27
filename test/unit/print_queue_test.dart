// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:io';
import 'dart:typed_data';

import 'package:billbench/app/theme.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/features/settings/printer_settings_screen.dart';
import 'package:billbench/services/printer/print_queue_service.dart';
import 'package:billbench/services/printer/raw_socket_printer.dart';
import 'package:billbench/services/printing/bluetooth_printer_manager.dart';
import 'package:billbench/services/printing/printer_config_store.dart';
import 'package:billbench/services/printing/thermal_printer_service.dart';
import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeEscPosTransport implements EscPosTransport {
  bool shouldFail = true;
  final List<Uint8List> sent = <Uint8List>[];

  @override
  Future<void> sendBytes(Uint8List bytes) async {
    if (shouldFail) {
      throw StateError('Bluetooth printer disconnected');
    }
    sent.add(bytes);
  }
}

class _NoopPrinterConfigStore implements PrinterConfigStore {
  @override
  Future<void> clear() async {}

  @override
  Future<PrinterConfig> load() async => PrinterConfig.a4PdfDefault();

  @override
  Future<void> save(PrinterConfig config) async {}
}

class _NoopBluetoothAdapter implements BluetoothPrinterDiscoveryAdapter {
  @override
  BluetoothThermalTransport buildTransport(PrinterConfig config) =>
      const UnconfiguredBluetoothTransport();

  @override
  Future<BluetoothPermissionState> checkPermissions() async =>
      BluetoothPermissionState.granted;

  @override
  Future<BluetoothPermissionState> requestPermissions() async =>
      BluetoothPermissionState.granted;

  @override
  Future<List<BluetoothPrinterDevice>> scanDevices() async =>
      const <BluetoothPrinterDevice>[];
}

void main() {
  group('PrintQueueService & RawSocketPrinter (Phase 88)', () {
    test('queues failed job, persists across reload, and succeeds on retry when printer reconnects', () async {
      final store = InMemoryPrintQueueStore();
      final transport = _FakeEscPosTransport();
      final queue1 = PrintQueueService(transport: transport, store: store);

      final failedJob = await queue1.enqueueAndTryPrint(
        PrintJob(
          id: 'job-1',
          billNo: 'B0001',
          escPosBytes: Uint8List.fromList([0x1B, 0x40]),
        ),
      );
      expect(failedJob.status, PrintJobStatus.failed);
      expect(failedJob.attempts, 1);
      expect(failedJob.lastError, contains('disconnected'));

      // Simulate restart: new PrintQueueService loads persisted failed job.
      transport.shouldFail = false;
      final queue2 = PrintQueueService(transport: transport, store: store);
      await queue2.restoreFromDisk();
      expect(queue2.failedCount, 1);

      final retriedCount = await queue2.retryAllFailed();
      expect(retriedCount, 1);
      expect(queue2.failedCount, 0);
      expect(transport.sent, hasLength(1));

      queue2.clearCompleted();
      expect(queue2.jobs, isEmpty);
    });

    test('RawSocketPrinter streams ESC/POS bytes over TCP port 9100 to local socket', () async {
      final receivedBytes = <int>[];
      final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(server.close);

      final listenSub = server.listen((Socket client) async {
        await for (final chunk in client) {
          receivedBytes.addAll(chunk);
        }
        await client.close();
      });
      addTearDown(listenSub.cancel);

      final printer = RawSocketPrinter(
        host: InternetAddress.loopbackIPv4.address,
        port: server.port,
      );
      final payload = Uint8List.fromList([0x1B, 0x40, 0x42, 0x49, 0x4C, 0x4C]);
      await printer.sendBytes(payload);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(receivedBytes, equals(payload));
    });

    testWidgets(
      'PrinterSettingsScreen configures LAN TCP 9100 printer and retries queued failed print job on tap',
      (WidgetTester tester) async {
        final db = AppDatabase(
          DatabaseConnection(
            NativeDatabase.memory(),
            closeStreamsSynchronously: true,
          ),
        );
        addTearDown(db.close);

        final transport = _FakeEscPosTransport();
        final queueStore = InMemoryPrintQueueStore();
        final queueService = PrintQueueService(
          transport: transport,
          store: queueStore,
        );
        await queueService.enqueueAndTryPrint(
          PrintJob(
            id: 'q-99',
            billNo: 'BB-1009',
            escPosBytes: Uint8List.fromList([0x1B, 0x40]),
          ),
        );
        final lanStore = InMemoryLanPrinterConfigStore();

        tester.view.physicalSize = const Size(420, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              printerConfigStoreProvider.overrideWithValue(_NoopPrinterConfigStore()),
              bluetoothDiscoveryAdapterProvider.overrideWithValue(_NoopBluetoothAdapter()),
              lanPrinterConfigStoreProvider.overrideWithValue(lanStore),
              printQueueStoreProvider.overrideWithValue(queueStore),
              printQueueServiceProvider.overrideWithValue(queueService),
            ],
            child: MaterialApp(
              theme: AppTheme.light,
              home: const PrinterSettingsScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Save LAN TCP 9100 host in PrinterSettingsScreen.
        final hostField = find.byKey(const ValueKey<String>('printer_lan_host_input'));
        await tester.ensureVisible(hostField);
        await tester.enterText(hostField, '192.168.1.200');
        await tester.tap(find.byKey(const ValueKey<String>('printer_lan_save_btn')));
        await tester.pumpAndSettle();

        final savedLan = await lanStore.load();
        expect(savedLan.host, '192.168.1.200');
        expect(savedLan.port, 9100);
        expect(savedLan.enabled, isTrue);

        // Reconnect printer and tap one-tap Retry on failed job BB-1009!
        transport.shouldFail = false;
        final retryBtn = find.byKey(const ValueKey<String>('printer_queue_retry_q-99'));
        await tester.ensureVisible(retryBtn);
        await tester.tap(retryBtn);
        await tester.pumpAndSettle();

        expect(transport.sent, hasLength(1));
        expect(queueService.failedCount, 0);
      },
    );
  });
}
