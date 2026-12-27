// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/app/theme.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/parked_cart_store.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/features/billing/billing_screen.dart';
import 'package:billbench/features/billing/quick_items_bar.dart';
import 'package:billbench/features/billing/state/cart_notifier.dart';
import 'package:billbench/features/labels/scale_label_screen.dart';
import 'package:billbench/l10n/l10n.dart';
import 'package:billbench/services/hardware/ble_scale_client.dart';
import 'package:billbench/services/hardware/scale_config_store.dart';
import 'package:billbench/services/hardware/scale_manager.dart';
import 'package:billbench/services/hardware/scale_protocol.dart';
import 'package:billbench/services/hardware/usb_scale_client.dart';
import 'package:billbench/services/printing/a4_label_pdf_service.dart';
import 'package:billbench/services/printing/bluetooth_printer_manager.dart';
import 'package:billbench/services/printing/label_printer_service.dart';
import 'package:billbench/services/printing/thermal_printer_service.dart';
import 'package:billbench/services/scanner/barcode_scanner_service.dart';
import 'package:billbench/services/security/pin_hasher.dart';
import 'package:billbench/services/voice/counter_tts_service.dart';
import 'package:billbench/services/voice/tts_config_store.dart';
import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/touch_target_checker.dart';

class _FakeBleScaleAdapter implements BleScaleAdapter {
  final StreamController<BleScalePacket> _controller =
      StreamController<BleScalePacket>.broadcast();

  List<ScaleDeviceInfo> devicesToReturn = const <ScaleDeviceInfo>[
    ScaleDeviceInfo(
      id: 'AA:BB:CC:11:22:33',
      name: 'Essae Counter BLE',
      transportType: ScaleTransportType.bleGatt,
      serviceUuid: BleScaleProfiles.nordicUartServiceUuid,
    ),
  ];

  bool failWrite = true; // Force software tare in widget tests for predictability

  @override
  Future<BluetoothPermissionState> checkPermissions() async =>
      BluetoothPermissionState.granted;

  @override
  Future<BluetoothPermissionState> requestPermissions() async =>
      BluetoothPermissionState.granted;

  @override
  Future<List<ScaleDeviceInfo>> scanDevices({
    Duration timeout = const Duration(seconds: 5),
  }) async =>
      devicesToReturn;

  @override
  Future<void> connect(
    String deviceId, {
    String? preferredServiceUuid,
  }) async {}

  @override
  Future<void> disconnect() async {}

  @override
  Future<void> writeCommand(Uint8List bytes) async {
    if (failWrite) {
      throw UnimplementedError('Software tare fallback path');
    }
  }

  void emitAscii(String frame) {
    _controller.add(
      BleScalePacket(
        bytes: Uint8List.fromList(utf8.encode('$frame\r\n')),
        characteristicUuid: BleScaleProfiles.nordicUartTxCharUuid,
      ),
    );
  }

  @override
  Stream<BleScalePacket> get packets => _controller.stream;

  Future<void> dispose() => _controller.close();
}

class _NoopUsbScaleAdapter implements UsbScaleAdapter {
  final StreamController<UsbSerialPacket> _controller =
      StreamController<UsbSerialPacket>.broadcast();

  @override
  Future<void> close() async {}

  @override
  Future<bool> hasPermission(String deviceId) async => false;

  @override
  Future<List<ScaleDeviceInfo>> listDevices() async => const <ScaleDeviceInfo>[];

  @override
  Future<void> open(
    String deviceId, {
    int baudRate = 9600,
    int dataBits = 8,
    int stopBits = 1,
    int parity = 0,
  }) async {}

  @override
  Stream<UsbSerialPacket> get packets => _controller.stream;

  @override
  Future<bool> requestPermission(String deviceId) async => false;

  @override
  Future<void> writeBytes(Uint8List bytes) async {}

  Future<void> dispose() => _controller.close();
}

class _RecordingLabelPrinterService implements LabelPrinterService {
  final List<List<A4LabelPdfItem>> printedBatches = <List<A4LabelPdfItem>>[];

  @override
  Future<PrintExecutionResult> printLabels(List<A4LabelPdfItem> labels) async {
    printedBatches.add(labels);
    return const PrintExecutionResult(channel: PrintOutputChannel.thermal);
  }

  @override
  Future<PrintExecutionResult> printReceipt(ReceiptPrintPayload receipt) async {
    return const PrintExecutionResult(channel: PrintOutputChannel.thermal);
  }
}

class _InMemoryParkedCartStore implements ParkedCartStore {
  @override
  AppClock get clock => const SystemClock();

  @override
  String get fileName => ParkedCartStore.defaultFileName;

  @override
  Future<void> clearParkedCarts() async {}

  @override
  Future<ParkedCart?> getParkedCart(String id) async => null;

  @override
  Future<List<ParkedCart>> listParkedCarts() async => const <ParkedCart>[];

  @override
  Future<bool> removeParkedCart(String id) async => false;

  @override
  Future<void> saveParkedCart(ParkedCart cart) async {}
}

class _NoopTtsDriver implements CounterTtsDriver {
  @override
  Future<void> setLanguage(String localeTag) async {}

  @override
  Future<void> setSpeechRate(double rate) async {}

  @override
  Future<void> speak(String text) async {}

  @override
  Future<void> stop() async {}
}

class _InMemoryScaleConfigStore extends ScaleConfigStore {
  ScaleConfig _config = ScaleConfig.unconfigured();

  @override
  Future<ScaleConfig> load() async => _config;

  @override
  Future<void> save(ScaleConfig config) async {
    config.validate();
    _config = config;
  }

  @override
  Future<void> clear() async {
    _config = ScaleConfig.unconfigured();
  }
}

class _InMemoryTtsConfigStore extends TtsConfigStore {
  TtsConfig _config = TtsConfig.defaults();

  @override
  Future<TtsConfig> load() async => _config;

  @override
  Future<void> save(TtsConfig config) async {
    config.validate();
    _config = config;
  }
}

class _FakeScannerHardware implements ScannerHardwareController {
  @override
  bool get isTorchEnabled => false;

  @override
  Future<void> dispose() async {}

  @override
  Future<void> pause() async {}

  @override
  Future<void> start() async {}

  @override
  Future<void> stop() async {}

  @override
  Future<void> toggleTorch() async {}
}

void main() {
  late AppDatabase db;
  late ProductRepository productRepo;
  late _FakeBleScaleAdapter bleAdapter;
  late _NoopUsbScaleAdapter usbAdapter;
  late FixedClock clock;

  setUp(() async {
    db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    await ShopRepository(
      db: db,
      pinHasher: PinHasher(iterations: 1000),
    ).saveInitialSetup(
      name: 'Sharma Kirana Store',
      language: 'en',
      pin: '1234',
    );
    productRepo = ProductRepository(db: db);
    await productRepo.upsertProduct(
      const ProductUpsertInput(
        name: 'Sugar',
        localName: 'चीनी',
        unit: ProductUnit.kg,
        pricePaise: 4400,
        stockQty: 50000,
      ),
    );
    await productRepo.upsertProduct(
      const ProductUpsertInput(
        name: 'Toor Dal',
        unit: ProductUnit.kg,
        pricePaise: 12000,
        stockQty: 20000,
      ),
    );

    bleAdapter = _FakeBleScaleAdapter();
    usbAdapter = _NoopUsbScaleAdapter();
    clock = FixedClock(DateTime(2026, 12, 27, 9, 0));
  });

  tearDown(() async {
    await bleAdapter.dispose();
    await usbAdapter.dispose();
    await db.close();
  });

  Future<void> emitStabilizedWeight(
    WidgetTester tester,
    String frame,
  ) async {
    for (var i = 0; i < 3; i++) {
      clock.current = clock.current.add(const Duration(milliseconds: 80));
      bleAdapter.emitAscii(frame);
      await tester.pump();
      await tester.pump();
    }
  }

  Widget buildHarness({
    required Widget child,
    required ScaleConfigStore configStore,
    LabelPrinterService? printerService,
  }) {
    return ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        appClockProvider.overrideWithValue(clock),
        scaleClockProvider.overrideWithValue(clock),
        scaleConfigStoreProvider.overrideWithValue(configStore),
        bleScaleAdapterProvider.overrideWithValue(bleAdapter),
        usbScaleAdapterProvider.overrideWithValue(usbAdapter),
        parkedCartStoreProvider.overrideWithValue(_InMemoryParkedCartStore()),
        quickItemsStoreProvider.overrideWithValue(InMemoryQuickItemsStore()),
        ttsConfigStoreProvider.overrideWithValue(_InMemoryTtsConfigStore()),
        counterTtsServiceProvider.overrideWithValue(
          CounterTtsService(driver: _NoopTtsDriver(), isEnabled: () => false),
        ),
        if (printerService != null)
          labelPrinterServiceProvider.overrideWithValue(printerService),
      ],
      child: MaterialApp(
        theme: AppTheme.light,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: child,
      ),
    );
  }

  testWidgets('LiveScaleBar captures stabilized weight into CartNotifier & meets 48dp targets',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final configStore = _InMemoryScaleConfigStore();

    // 1. Unconfigured scale collapses cleanly in BillingScreen
    await tester.pumpWidget(
      buildHarness(
        configStore: configStore,
        child: BillingScreen(
          scannerService: BarcodeScannerService(hardware: _FakeScannerHardware()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('live_scale_bar')), findsNothing);

    // 2. Connect BLE scale -> LiveScaleBar becomes visible
    final element = tester.element(find.byType(BillingScreen));
    final container = ProviderScope.containerOf(element);
    await container.read(scaleManagerProvider.notifier).connect(
          bleAdapter.devicesToReturn.single,
        );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('live_scale_bar')), findsOneWidget);
    expectMinimumTouchTargets(tester);

    // Unstable frame keeps + Add disabled
    bleAdapter.emitAscii('US,GS,+0.750kg');
    await tester.pump();
    await tester.pump();
    expect(find.text('SETTLING'), findsOneWidget);
    await tester.tap(find.byKey(const Key('live_scale_add_btn')));
    await tester.pump();
    expect(container.read(cartProvider).lines, isEmpty);

    // Stabilized 750 g enables + Add and displays ₹33.00 preview
    await emitStabilizedWeight(tester, 'ST,GS,+0.750kg');
    expect(find.text('STABLE'), findsOneWidget);
    expect(find.text('Sugar • ₹33.00'), findsOneWidget);

    await tester.tap(find.byKey(const Key('live_scale_add_btn')));
    await tester.pumpAndSettle();

    final cart = container.read(cartProvider);
    expect(cart.lines, hasLength(1));
    expect(cart.lines.single.nameSnapshot, 'Sugar');
    expect(cart.lines.single.qty, 750);
    expect(cart.totalPaise, 3300);
  });

  testWidgets('ScaleLabelScreen prints SL label from live scale & auto-print respects zero-return',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final configStore = _InMemoryScaleConfigStore();
    final fakePrinter = _RecordingLabelPrinterService();

    await tester.pumpWidget(
      buildHarness(
        configStore: configStore,
        printerService: fakePrinter,
        child: const ScaleLabelScreen(),
      ),
    );
    await tester.pumpAndSettle();

    final container = ProviderScope.containerOf(
      tester.element(find.byType(ScaleLabelScreen)),
    );
    await container.read(scaleManagerProvider.notifier).connect(
          bleAdapter.devicesToReturn.single,
        );
    await tester.pumpAndSettle();

    // Stabilize 750 g Sugar -> ₹33.00
    await emitStabilizedWeight(tester, 'ST,GS,+0.750kg');
    expect(find.text('750 g'), findsWidgets);
    expect(find.text('₹33.00'), findsWidgets);

    // Manual Print SL Label persists SL1 in Drift & calls LabelPrinterService
    await tester.tap(find.byKey(const Key('scale_label_print_btn')));
    await tester.pumpAndSettle();

    expect(fakePrinter.printedBatches, hasLength(1));
    expect(fakePrinter.printedBatches.single.single.code, 'SL1');
    expect(fakePrinter.printedBatches.single.single.qty, 750);
    expect(fakePrinter.printedBatches.single.single.pricePaise, 3300);

    final rows = await db.select(db.labels).get();
    expect(rows, hasLength(1));
    expect(rows.single.code, 'SL1');

    // Enable Auto-Print on Stabilize: remove weight to 0 g, then place 500 g pack
    await tester.tap(find.byKey(const Key('scale_label_autoprint_switch')));
    await tester.pumpAndSettle();

    // 0 g (armed=true -> does not print)
    await emitStabilizedWeight(tester, 'ST,GS,+0.000kg');
    await tester.pumpAndSettle();
    expect(fakePrinter.printedBatches, hasLength(1));

    // Place 500 g pack -> auto-prints SL2 once
    await emitStabilizedWeight(tester, 'ST,GS,+0.500kg');
    await tester.pumpAndSettle();
    expect(fakePrinter.printedBatches, hasLength(2));
    expect(fakePrinter.printedBatches.last.single.code, 'SL2');
    expect(fakePrinter.printedBatches.last.single.pricePaise, 2200);

    // Repeated 500 g ticks must NOT duplicate print before returning to 0 g
    await emitStabilizedWeight(tester, 'ST,GS,+0.500kg');
    await tester.pumpAndSettle();
    expect(fakePrinter.printedBatches, hasLength(2));
  });
}
