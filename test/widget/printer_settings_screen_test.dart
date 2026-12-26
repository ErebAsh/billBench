// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/app/router.dart';
import 'package:billbench/app/tokens.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/main.dart';
import 'package:billbench/services/printing/a4_label_pdf_service.dart';
import 'package:billbench/services/printing/bluetooth_printer_manager.dart';
import 'package:billbench/services/printing/label_printer_service.dart';
import 'package:billbench/services/printing/printer_config_store.dart';
import 'package:billbench/services/printing/thermal_printer_service.dart';
import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/widgets.dart' as pw;

class _InMemoryPrinterConfigStore implements PrinterConfigStore {
  String? _encodedJson;

  @override
  Future<PrinterConfig> load() async {
    final raw = _encodedJson;
    if (raw == null) {
      return PrinterConfig.a4PdfDefault();
    }
    return PrinterConfig.fromJson(jsonDecode(raw) as Map<String, Object?>);
  }

  @override
  Future<void> save(PrinterConfig config) async {
    config.validate();
    _encodedJson = jsonEncode(config.toJson());
  }

  @override
  Future<void> clear() async {
    _encodedJson = null;
  }
}

class _FakeBluetoothDiscoveryAdapter
    implements BluetoothPrinterDiscoveryAdapter {
  _FakeBluetoothDiscoveryAdapter({
    required this.initialPermission,
    this.devicesToReturn = const <BluetoothPrinterDevice>[],
  }) : currentPermission = initialPermission;

  final BluetoothPermissionState initialPermission;
  final List<BluetoothPrinterDevice> devicesToReturn;
  final List<Uint8List> sentFrames = <Uint8List>[];

  BluetoothPermissionState currentPermission;
  bool grantOnRequest = true;

  @override
  Future<BluetoothPermissionState> checkPermissions() async =>
      currentPermission;

  @override
  Future<BluetoothPermissionState> requestPermissions() async {
    if (grantOnRequest) {
      currentPermission = BluetoothPermissionState.granted;
    }
    return currentPermission;
  }

  @override
  Future<List<BluetoothPrinterDevice>> scanDevices() async => devicesToReturn;

  @override
  BluetoothThermalTransport buildTransport(PrinterConfig config) {
    if (!config.usesThermalPrinter) {
      return const UnconfiguredBluetoothTransport();
    }
    return _FakeTransport(sentFrames);
  }
}

class _FakeTransport implements BluetoothThermalTransport {
  _FakeTransport(this.sentFrames);

  final List<Uint8List> sentFrames;

  @override
  bool get isConfigured => true;

  @override
  Future<void> sendBytes(
    Uint8List bytes, {
    Duration timeout = const Duration(seconds: 5),
  }) async {
    sentFrames.add(bytes);
  }
}

void main() {
  late AppDatabase db;

  setUp(() {
    db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
  });

  tearDown(() async {
    await db.close();
  });

  Future<void> openPrinterSettings(
    WidgetTester tester, {
    required _InMemoryPrinterConfigStore store,
    required _FakeBluetoothDiscoveryAdapter adapter,
    required List<Uint8List> printedPdfs,
  }) async {
    final navKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          shopConfiguredProvider.overrideWithValue(true),
          printerConfigStoreProvider.overrideWithValue(store),
          printerClockProvider.overrideWithValue(
            FixedClock(DateTime.utc(2026, 12, 9, 12, 0)),
          ),
          bluetoothDiscoveryAdapterProvider.overrideWithValue(adapter),
          a4LabelPdfServiceProvider.overrideWithValue(
            A4LabelPdfService(
              fontThemeLoader: () async => pw.ThemeData.base(),
            ),
          ),
          a4PdfPrintProvider.overrideWithValue(
            (Uint8List bytes, String _) async => printedPdfs.add(bytes),
          ),
        ],
        child: BillBenchApp(navigatorKey: navKey),
      ),
    );
    await tester.pumpAndSettle();

    unawaited(AppRouter.goToPrinterSettings(navKey.currentContext!));
    await tester.pumpAndSettle();
  }

  Future<void> tapVisible(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  testWidgets(
    'PrinterSettingsScreen handles permission denied state, grants BT access, pairs printer, and persists config',
    (WidgetTester tester) async {
      final store = _InMemoryPrinterConfigStore();
      final adapter = _FakeBluetoothDiscoveryAdapter(
        initialPermission: BluetoothPermissionState.denied,
        devicesToReturn: const <BluetoothPrinterDevice>[
          BluetoothPrinterDevice(
            address: '00:11:22:33:44:55',
            name: 'RP-50 Thermal',
            isBonded: true,
          ),
        ],
      );
      final printedPdfs = <Uint8List>[];

      await openPrinterSettings(
        tester,
        store: store,
        adapter: adapter,
        printedPdfs: printedPdfs,
      );

      // Permission-denied guidance banner is visible in A4 PDF Only fallback mode.
      expect(
        find.byKey(const ValueKey<String>('printer_permission_banner')),
        findsOneWidget,
      );
      expect(find.text('A4 PDF Only Mode Active'), findsOneWidget);

      final testBtnFinder =
          find.byKey(const ValueKey<String>('printer_test_label_btn'));
      expect(
        tester.getSize(testBtnFinder).height,
        greaterThanOrEqualTo(AppTokens.primaryCtaHeight),
      );

      // Grant runtime Bluetooth permission and verify discovered printer appears.
      final grantBtn =
          find.byKey(const ValueKey<String>('printer_grant_permission_btn'));
      await tapVisible(tester, grantBtn);

      expect(
        find.byKey(const ValueKey<String>('printer_permission_banner')),
        findsNothing,
      );
      expect(find.text('RP-50 Thermal'), findsOneWidget);

      // Pair device and switch protocol to ESC/POS.
      final deviceTile = find.byKey(
        const ValueKey<String>('printer_device_tile_00:11:22:33:44:55'),
      );
      final useButton = find.descendant(
        of: deviceTile,
        matching: find.text('Use'),
      );
      await tapVisible(tester, useButton);

      final statusCard =
          find.byKey(const ValueKey<String>('printer_mode_status_card'));
      await tester.ensureVisible(statusCard);
      await tester.pumpAndSettle();
      expect(find.text('Thermal 50×25 mm Active'), findsOneWidget);

      final escPosBtn =
          find.byKey(const ValueKey<String>('printer_protocol_escpos_btn'));
      await tapVisible(tester, escPosBtn);

      // Verify saved configuration persists cleanly across store reload.
      final persisted = await store.load();
      expect(
        persisted.preference,
        PrinterOutputPreference.bluetoothThermal50x25,
      );
      expect(persisted.deviceAddress, '00:11:22:33:44:55');
      expect(persisted.deviceName, 'RP-50 Thermal');
      expect(persisted.protocol, ThermalProtocol.escPos);
    },
  );

  testWidgets(
    'PrinterSettingsScreen supports Print Test 50x25 mm Label and Use A4 PDF Only toggle',
    (WidgetTester tester) async {
      final store = _InMemoryPrinterConfigStore();
      await store.save(
        PrinterConfig(
          preference: PrinterOutputPreference.bluetoothThermal50x25,
          protocol: ThermalProtocol.tspl,
          deviceAddress: 'AA:BB:CC:11:22:33',
          deviceName: 'Kirana TSPL 50',
          updatedAt: DateTime.utc(2026, 12, 9),
        ),
      );

      final adapter = _FakeBluetoothDiscoveryAdapter(
        initialPermission: BluetoothPermissionState.granted,
      );
      final printedPdfs = <Uint8List>[];

      await openPrinterSettings(
        tester,
        store: store,
        adapter: adapter,
        printedPdfs: printedPdfs,
      );

      expect(find.text('Thermal 50×25 mm Active'), findsOneWidget);

      // Test print sends 50x25 mm TSPL bytes over paired Bluetooth transport.
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('printer_test_label_btn')),
      );

      final container = ProviderScope.containerOf(
        tester.element(find.byType(BillBenchApp)),
      );
      final afterFirstPrint = container.read(printerSettingsProvider);
      expect(
        afterFirstPrint.errorMessage,
        isNull,
        reason:
            'First print error=${afterFirstPrint.errorMessage}, status=${afterFirstPrint.statusMessage}, isLoading=${afterFirstPrint.isLoading}',
      );
      expect(
        afterFirstPrint.statusMessage,
        isNotNull,
        reason: 'Status null after first print; isLoading=${afterFirstPrint.isLoading}',
      );
      expect(adapter.sentFrames.length, 1);
      expect(printedPdfs, isEmpty);

      // Toggle to Use A4 PDF Only, verify persistence and PDF fallback test print.
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('printer_use_a4_pdf_btn')),
      );

      expect(find.text('A4 PDF Only Mode Active'), findsOneWidget);
      final reloaded = await store.load();
      expect(reloaded.preference, PrinterOutputPreference.a4PdfOnly);
      expect(reloaded.usesThermalPrinter, isFalse);

      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('printer_test_label_btn')),
      );

      final afterSecondPrint = container.read(printerSettingsProvider);
      expect(
        afterSecondPrint.errorMessage,
        isNull,
        reason: 'Unexpected error: ${afterSecondPrint.errorMessage}',
      );
      expect(
        afterSecondPrint.statusMessage,
        isNotNull,
      );
      expect(adapter.sentFrames.length, 1);
      expect(printedPdfs.length, 1);
    },
  );
}
