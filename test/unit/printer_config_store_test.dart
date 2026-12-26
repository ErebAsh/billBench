// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:io';

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/services/printing/label_printer_service.dart';
import 'package:billbench/services/printing/printer_config_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory tempDir;
  late PrinterConfigStore store;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('billbench_printer_cfg_');
    store = PrinterConfigStore(directoryProvider: () async => tempDir);
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('load defaults to A4 PDF Only when printer_config.json is absent',
      () async {
    final config = await store.load();

    expect(config.preference, PrinterOutputPreference.a4PdfOnly);
    expect(config.protocol, ThermalProtocol.tspl);
    expect(config.usesThermalPrinter, isFalse);
    expect(config.paperWidthMm, 50);
    expect(config.paperHeightMm, 25);
  });

  test('save and load persist Bluetooth thermal printer selection atomically',
      () async {
    final saved = PrinterConfig(
      preference: PrinterOutputPreference.bluetoothThermal50x25,
      protocol: ThermalProtocol.escPos,
      deviceAddress: 'AA:BB:CC:DD:EE:FF',
      deviceName: 'Kiosk RP-50',
      updatedAt: DateTime.utc(2026, 12, 9, 10, 30),
    );

    await store.save(saved);
    final loaded = await store.load();

    expect(loaded.preference, PrinterOutputPreference.bluetoothThermal50x25);
    expect(loaded.protocol, ThermalProtocol.escPos);
    expect(loaded.deviceAddress, 'AA:BB:CC:DD:EE:FF');
    expect(loaded.deviceName, 'Kiosk RP-50');
    expect(loaded.usesThermalPrinter, isTrue);

    final tmpFile = File(p.join(tempDir.path, '${PrinterConfigStore.fileName}.tmp'));
    expect(await tmpFile.exists(), isFalse);
  });

  test('save rejects thermal mode without deviceAddress and load flags corrupt JSON',
      () async {
    final invalid = PrinterConfig(
      preference: PrinterOutputPreference.bluetoothThermal50x25,
      protocol: ThermalProtocol.tspl,
      deviceAddress: '   ',
      updatedAt: DateTime.utc(2026, 12, 9),
    );

    await expectLater(store.save(invalid), throwsA(isA<ValidationFailure>()));

    final configFile = File(p.join(tempDir.path, PrinterConfigStore.fileName));
    await configFile.writeAsString('{corrupt-json', flush: true);

    await expectLater(store.load(), throwsA(isA<StorageFailure>()));

    await store.clear();
    final afterClear = await store.load();
    expect(afterClear.preference, PrinterOutputPreference.a4PdfOnly);
  });
}
