// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/app/router.dart';
import 'package:billbench/app/theme.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/logging/app_logger.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/parked_cart_store.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/domain/labels/label_template.dart';
import 'package:billbench/features/billing/billing_screen.dart';
import 'package:billbench/features/billing/quick_items_bar.dart';
import 'package:billbench/features/billing/state/cart_notifier.dart';
import 'package:billbench/features/billing/state/cart_state.dart';
import 'package:billbench/features/bills/bill_detail_screen.dart';
import 'package:billbench/features/display/customer_mirror_screen.dart';
import 'package:billbench/features/labels/scale_label_screen.dart';
import 'package:billbench/features/settings/hardware_diagnostics_screen.dart';
import 'package:billbench/l10n/l10n.dart';
import 'package:billbench/services/display/customer_display_server.dart';
import 'package:billbench/services/hardware/ble_scale_client.dart';
import 'package:billbench/services/hardware/cash_drawer_service.dart';
import 'package:billbench/services/hardware/hardware_peripherals_config_store.dart';
import 'package:billbench/services/hardware/pole_display_service.dart';
import 'package:billbench/services/hardware/scale_config_store.dart';
import 'package:billbench/services/hardware/scale_manager.dart';
import 'package:billbench/services/hardware/scale_protocol.dart';
import 'package:billbench/services/hardware/usb_scale_client.dart';
import 'package:billbench/services/hardware/virtual_peripherals.dart';
import 'package:billbench/services/printer/label_template_renderer.dart';
import 'package:billbench/services/printer/print_queue_service.dart';
import 'package:billbench/services/printer/raw_socket_printer.dart';
import 'package:billbench/services/printing/a4_label_pdf_service.dart';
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
import 'package:pdf/widgets.dart' as pw;

class _DirectHttpOverrides extends HttpOverrides {}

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

class _SlowTimeoutThermalTransport implements BluetoothThermalTransport {
  @override
  bool get isConfigured => true;

  @override
  Future<void> sendBytes(
    Uint8List bytes, {
    Duration timeout = const Duration(seconds: 5),
  }) async {
    throw TimeoutException('Simulated thermal Bluetooth write timeout', timeout);
  }
}

class _FlakyEscPosTransport implements EscPosTransport {
  bool offline = true;
  final List<Uint8List> printed = <Uint8List>[];

  @override
  Future<void> sendBytes(Uint8List bytes) async {
    if (offline) {
      throw const PeripheralFailure('LAN 9100 printer unreachable');
    }
    printed.add(Uint8List.fromList(bytes));
  }
}

void main() {
  late AppDatabase db;
  late ProductRepository productRepo;
  late ProductRow biscuit;
  late FixedClock clock;
  late VirtualPeripheralsSuite virtualSuite;
  late InMemoryHardwarePeripheralsConfigStore peripheralsStore;
  late _InMemoryScaleConfigStore scaleConfigStore;
  late InMemoryPrintQueueStore printQueueStore;
  late InMemoryLanPrinterConfigStore lanConfigStore;
  late List<Uint8List> pdfFallbackOutputs;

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
      upiId: 'sharma.kirana@upi',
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
    biscuit = await productRepo.upsertProduct(
      const ProductUpsertInput(
        name: 'Parle-G Gold',
        unit: ProductUnit.piece,
        pricePaise: 1000,
        stockQty: 30,
      ),
    );

    clock = FixedClock(DateTime.utc(2026, 12, 27, 10, 0));
    virtualSuite = VirtualPeripheralsSuite();
    peripheralsStore = InMemoryHardwarePeripheralsConfigStore();
    scaleConfigStore = _InMemoryScaleConfigStore();
    printQueueStore = InMemoryPrintQueueStore();
    lanConfigStore = InMemoryLanPrinterConfigStore();
    pdfFallbackOutputs = <Uint8List>[];
  });

  tearDown(() async {
    await virtualSuite.dispose();
    await db.close().timeout(const Duration(seconds: 2), onTimeout: () {});
  });

  List<dynamic> buildOverrides({
    LabelPrinterService? printerOverride,
    AppLogger? loggerOverride,
  }) {
    return <dynamic>[
      appDatabaseProvider.overrideWithValue(db),
      appClockProvider.overrideWithValue(clock),
      scaleClockProvider.overrideWithValue(clock),
      shopConfiguredProvider.overrideWithValue(true),
      pinVerifierProvider.overrideWithValue((String pin) async => pin == '1234'),
      scaleConfigStoreProvider.overrideWithValue(scaleConfigStore),
      hardwarePeripheralsConfigStoreProvider.overrideWithValue(peripheralsStore),
      printQueueStoreProvider.overrideWithValue(printQueueStore),
      lanPrinterConfigStoreProvider.overrideWithValue(lanConfigStore),
      parkedCartStoreProvider.overrideWithValue(_InMemoryParkedCartStore()),
      quickItemsStoreProvider.overrideWithValue(InMemoryQuickItemsStore()),
      ttsConfigStoreProvider.overrideWithValue(_InMemoryTtsConfigStore()),
      counterTtsServiceProvider.overrideWithValue(
        CounterTtsService(driver: _NoopTtsDriver(), isEnabled: () => false),
      ),
      virtualPeripheralsProvider.overrideWithValue(virtualSuite),
      bleScaleAdapterProvider.overrideWithValue(virtualSuite.bleScale),
      usbScaleAdapterProvider.overrideWithValue(virtualSuite.usbScale),
      cashDrawerTransportProvider.overrideWithValue(virtualSuite.cashDrawer),
      poleDisplayTransportProvider.overrideWithValue(virtualSuite.poleDisplay),
      a4LabelPdfServiceProvider.overrideWithValue(
        A4LabelPdfService(fontThemeLoader: () async => pw.ThemeData.base()),
      ),
      a4PdfPrintProvider.overrideWithValue(
        (Uint8List bytes, String _) async => pdfFallbackOutputs.add(bytes),
      ),
      if (loggerOverride != null)
        appLoggerProvider.overrideWithValue(loggerOverride),
      if (printerOverride != null)
        labelPrinterServiceProvider.overrideWithValue(printerOverride),
    ];
  }

  Widget buildApp({
    required Widget home,
    LabelPrinterService? printerOverride,
    AppLogger? loggerOverride,
  }) {
    return ProviderScope(
      overrides: buildOverrides(
        printerOverride: printerOverride,
        loggerOverride: loggerOverride,
      ).cast(),
      child: MaterialApp(
        theme: AppTheme.light,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        onGenerateRoute: AppRouter.onGenerateRoute,
        home: home,
      ),
    );
  }

  Future<void> pumpSimulatedWeight(
    WidgetTester tester,
    int grams, {
    bool isNet = false,
  }) async {
    final mode = isNet ? 'NT' : 'GS';
    final sign = grams < 0 ? '-' : '+';
    final abs = grams.abs();
    final kg = abs ~/ 1000;
    final rem = (abs % 1000).toString().padLeft(3, '0');
    virtualSuite.bleScale.emitAsciiFrame('US,$mode,$sign$kg.${rem}kg');
    await tester.pump();
    for (var i = 0; i < 3; i++) {
      clock.current = clock.current.add(const Duration(milliseconds: 80));
      virtualSuite.bleScale.emitAsciiFrame('ST,$mode,$sign$kg.${rem}kg');
      await tester.pump();
      await tester.pump();
    }
  }

  group('Group 1: Scale disconnect mid-weigh, noise & overload recovery', () {
    testWidgets(
      'BLE scale disconnects mid-weigh -> disables +Add -> manual billing & checkout succeed -> reconnect recovers',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          buildApp(
            home: BillingScreen(
              scannerService:
                  BarcodeScannerService(hardware: _FakeScannerHardware()),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final container = ProviderScope.containerOf(
          tester.element(find.byType(BillingScreen)),
        );
        await container
            .read(scaleManagerProvider.notifier)
            .connect(VirtualBleScaleAdapter.defaultDevice);
        await tester.pumpAndSettle();

        // Stabilize 750 g Sugar -> ₹33.00 and capture
        await pumpSimulatedWeight(tester, 750);
        await tester.pumpAndSettle();
        expect(find.text('STABLE'), findsOneWidget);
        await tester.tap(find.byKey(const Key('live_scale_add_btn')));
        await tester.pumpAndSettle();
        expect(container.read(cartProvider).totalPaise, 3300);

        // Start weighing a second item (unstable), then abruptly lose BLE link
        virtualSuite.bleScale.emitAsciiFrame('US,GS,+0.500kg');
        await tester.pump();
        virtualSuite.bleScale.simulateDisconnect();
        await tester.pumpAndSettle();

        expect(container.read(scaleManagerProvider).isConnected, isFalse);
        expect(container.read(scaleManagerProvider).capturableGrams, isNull);
        expect(find.byKey(const Key('live_scale_connect_btn')), findsOneWidget);

        // Manual item entry works uninterrupted with scale offline
        container.read(cartProvider.notifier).addManualProduct(biscuit, qty: 2);
        await tester.pumpAndSettle();
        expect(container.read(cartProvider).totalPaise, 5300);

        // Reconnect saved scale and verify live weight capture resumes cleanly
        await tester.tap(find.byKey(const Key('live_scale_connect_btn')));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pumpAndSettle();
        expect(container.read(scaleManagerProvider).isConnected, isTrue);

        await pumpSimulatedWeight(tester, 250);
        await tester.pumpAndSettle();
        expect(container.read(scaleManagerProvider).capturableGrams, 250);

        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    test('USB-OTG cable unplug mid-weigh + 500-byte serial noise flood recovers cleanly',
        () async {
      final client = UsbScaleClient(
        adapter: virtualSuite.usbScale,
        clock: clock,
        stabilizer: ScaleReadingStabilizer(
          requiredStableFrames: 2,
          jitterToleranceGrams: 2,
          debounceDuration: const Duration(milliseconds: 100),
          clock: clock,
        ),
      );
      final readings = <ScaleReading>[];
      final sub = client.readings.listen(readings.add);

      await client.connect(VirtualUsbScaleAdapter.defaultDevice);
      expect(client.currentState, ScaleConnectionState.connected);

      // Inject 500 bytes of unterminated line noise (baud mismatch / EMI burst)
      final noise = Uint8List.fromList(
        <int>[...List<int>.filled(500, 0x58), 0x0A],
      );
      virtualSuite.usbScale.emitAsciiFrame(ascii.decode(noise));
      await Future<void>.delayed(Duration.zero);

      // Abrupt OTG unplug mid-weigh
      virtualSuite.usbScale.simulateDetach();
      await Future<void>.delayed(Duration.zero);
      expect(client.currentState, ScaleConnectionState.error);

      // Re-attach cable and verify clean stabilization
      await client.connect(VirtualUsbScaleAdapter.defaultDevice);
      expect(client.currentState, ScaleConnectionState.connected);
      virtualSuite.usbScale.emitAsciiFrame('ST,GS,+1.250kg');
      await Future<void>.delayed(Duration.zero);
      clock.current = clock.current.add(const Duration(milliseconds: 120));
      virtualSuite.usbScale.emitAsciiFrame('ST,GS,+1.250kg');
      await Future<void>.delayed(Duration.zero);

      expect(readings.last.grams, 1250);
      expect(readings.last.isLockedStable, isTrue);

      await sub.cancel();
      await client.dispose();
    });

    testWidgets(
      'Scale overload (OL) during ScaleLabelScreen Auto-Print writes zero corrupt SL rows, then recovers',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final thermalPrinter = ThermalPrinterService(
          transport: virtualSuite.thermalPrinter,
          protocol: ThermalProtocol.tspl,
          a4PdfService: A4LabelPdfService(
            fontThemeLoader: () async => pw.ThemeData.base(),
          ),
          pdfPrintCallback: (Uint8List bytes, String _) async =>
              pdfFallbackOutputs.add(bytes),
        );

        await tester.pumpWidget(
          buildApp(
            home: const ScaleLabelScreen(),
            printerOverride: thermalPrinter,
          ),
        );
        await tester.pumpAndSettle();

        final container = ProviderScope.containerOf(
          tester.element(find.byType(ScaleLabelScreen)),
        );
        await container
            .read(scaleManagerProvider.notifier)
            .connect(VirtualBleScaleAdapter.defaultDevice);
        await tester.pumpAndSettle();

        // Enable Auto-Print
        await tester.tap(find.byKey(const Key('scale_label_autoprint_switch')));
        await tester.pumpAndSettle();

        // Trigger Overload -> zero labels created in Drift
        virtualSuite.bleScale.simulateOverload();
        await tester.pumpAndSettle();
        expect(await db.select(db.labels).get(), isEmpty);
        expect(virtualSuite.thermalPrinter.jobHistory, isEmpty);

        // Return to 0 g, then place 500 g -> single SL1 label created & printed
        await pumpSimulatedWeight(tester, 0);
        await tester.pumpAndSettle();
        await pumpSimulatedWeight(tester, 500);
        await tester.pumpAndSettle();

        final rows = await db.select(db.labels).get();
        expect(rows, hasLength(1));
        expect(rows.single.code, 'SL1');
        expect(rows.single.qty, 500);
        expect(rows.single.pricePaise, 2200);
        expect(virtualSuite.thermalPrinter.jobHistory, hasLength(1));

        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  });

  group('Group 2: Cash drawer solenoid jam & PIN lockout resilience', () {
    testWidgets(
      'Drawer solenoid jam during cash checkout never blocks saveBill or BillDetail navigation',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        virtualSuite.cashDrawer.simulateFault = true;

        await tester.pumpWidget(
          buildApp(home: const BillingScreen()),
        );
        await tester.pumpAndSettle();

        final container = ProviderScope.containerOf(
          tester.element(find.byType(BillingScreen)),
        );
        container.read(cartProvider.notifier).addManualProduct(biscuit, qty: 3);
        await tester.pumpAndSettle();

        // Navigate to CheckoutScreen and complete ₹30.00 cash bill while drawer jams
        await tester.tap(
          find.byKey(const ValueKey<String>('billing_checkout_btn')),
        );
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const ValueKey<String>('checkout_complete_btn')),
        );
        await tester.pumpAndSettle();

        // Navigated to BillDetailScreen without crash
        expect(find.byType(BillDetailScreen), findsOneWidget);
        expect(
          container.read(cashDrawerProvider).lastResult?.status,
          CashDrawerKickStatus.failed,
        );
        expect(virtualSuite.cashDrawer.pulseHistory, isEmpty);

        // Verify atomic SQLite bill & stock deduction
        final bills = await db.select(db.bills).get();
        expect(bills, hasLength(1));
        expect(bills.single.totalPaise, 3000);
        expect(bills.single.status, 'final');
        final updatedBiscuit = await productRepo.getById(biscuit.id);
        expect(updatedBiscuit!.stockQty, 27);

        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    test('Manual drawer kick enforces PIN lockout cooldown and recovers when jam clears',
        () async {
      virtualSuite.cashDrawer.simulateFault = true;
      final container = ProviderContainer(
        overrides: buildOverrides().cast(),
      );
      addTearDown(container.dispose);

      final notifier = container.read(cashDrawerProvider.notifier);

      // 4 wrong PINs trigger cooldown on 4th attempt
      for (var i = 0; i < 4; i++) {
        await expectLater(
          () => notifier.openManuallyWithPin('0000'),
          throwsA(isA<AuthFailure>()),
        );
      }
      // Valid PIN blocked while cooldown active
      await expectLater(
        () => notifier.openManuallyWithPin('1234'),
        throwsA(isA<AuthFailure>()),
      );

      // Advance clock past 15s cooldown -> valid PIN attempts kick (still jammed -> non-fatal failed)
      clock.current = clock.current.add(const Duration(seconds: 20));
      final jammed = await notifier.openManuallyWithPin('1234');
      expect(jammed.status, CashDrawerKickStatus.failed);

      // Clear jam -> next kick succeeds
      virtualSuite.cashDrawer.simulateFault = false;
      final recovered = await notifier.openManuallyWithPin('1234');
      expect(recovered.didKick, isTrue);
      expect(virtualSuite.cashDrawer.pulseHistory, hasLength(1));
    });
  });

  group('Group 3: Printer paper-out, timeout & offline print queue recovery', () {
    test('Thermal paper-out and write timeout transparently fall back to valid PDF bytes',
        () async {
      final a4Service = A4LabelPdfService(
        fontThemeLoader: () async => pw.ThemeData.base(),
      );
      final labelItem = A4LabelPdfItem(
        shopName: 'Sharma Kirana',
        productName: 'Sugar',
        unit: ProductUnit.kg,
        unitPricePaise: 4400,
        qty: 750,
        pricePaise: 3300,
        packedAt: clock.now(),
        code: 'SL100',
      );
      final receiptPayload = ReceiptPrintPayload(
        shopName: 'Sharma Kirana',
        billNo: 'BB-100',
        createdAt: clock.now(),
        lines: const <ReceiptPrintLine>[
          ReceiptPrintLine(
            name: 'Sugar',
            qtyLabel: '750 g',
            lineTotalPaise: 3300,
          ),
        ],
        subtotalPaise: 3300,
        discountPaise: 0,
        totalPaise: 3300,
        tenderSummary: 'Cash ₹33.00',
      );

      // 1. Paper-out offline simulation
      virtualSuite.thermalPrinter.simulateOffline = true;
      final offlineService = ThermalPrinterService(
        transport: virtualSuite.thermalPrinter,
        protocol: ThermalProtocol.tspl,
        a4PdfService: a4Service,
        pdfPrintCallback: (Uint8List bytes, String _) async =>
            pdfFallbackOutputs.add(bytes),
      );

      final labelFallback =
          await offlineService.printLabels(<A4LabelPdfItem>[labelItem]);
      expect(labelFallback.usedPdfFallback, isTrue);
      final receiptFallback =
          await offlineService.printReceipt(receiptPayload);
      expect(receiptFallback.usedPdfFallback, isTrue);
      expect(pdfFallbackOutputs, hasLength(2));
      expect(ascii.decode(pdfFallbackOutputs[0].sublist(0, 5)), '%PDF-');
      expect(ascii.decode(pdfFallbackOutputs[1].sublist(0, 5)), '%PDF-');

      // 2. Timeout simulation
      final timeoutService = ThermalPrinterService(
        transport: _SlowTimeoutThermalTransport(),
        protocol: ThermalProtocol.escPos,
        a4PdfService: a4Service,
        sendTimeout: const Duration(milliseconds: 30),
        pdfPrintCallback: (Uint8List bytes, String _) async =>
            pdfFallbackOutputs.add(bytes),
      );
      final timedOut =
          await timeoutService.printLabels(<A4LabelPdfItem>[labelItem]);
      expect(timedOut.usedPdfFallback, isTrue);
      expect(timedOut.fallbackReason, contains('timed out'));

      // 3. Paper reloaded -> thermal succeeds directly
      virtualSuite.thermalPrinter.simulateOffline = false;
      final thermalOk =
          await offlineService.printLabels(<A4LabelPdfItem>[labelItem]);
      expect(thermalOk.usedPdfFallback, isFalse);
      expect(virtualSuite.thermalPrinter.jobHistory, hasLength(1));
    });

    test('PrintQueueService queues failed custom LabelTemplateRenderer jobs & succeeds on retryAllFailed',
        () async {
      final flakyTransport = _FlakyEscPosTransport();
      final queue = PrintQueueService(
        transport: flakyTransport,
        store: printQueueStore,
      );
      final renderer = LabelTemplateRenderer(
        fontThemeLoader: () async => pw.ThemeData.base(),
      );
      final escBytes = renderer.encodeEscPos(
        template: LabelTemplate.default50x25(),
        items: <A4LabelPdfItem>[
          A4LabelPdfItem(
            shopName: 'Sharma Kirana',
            productName: 'Sugar',
            unit: ProductUnit.kg,
            unitPricePaise: 4400,
            qty: 500,
            pricePaise: 2200,
            packedAt: clock.now(),
            code: 'SL55',
          ),
        ],
      );

      final failedJob = await queue.enqueueAndTryPrint(
        PrintJob(id: 'job_1', billNo: 'SL55', escPosBytes: escBytes),
      );
      expect(failedJob.status, PrintJobStatus.failed);
      expect(queue.failedCount, 1);

      // Simulate restart reload from PrintQueueStore
      final reloadedQueue = PrintQueueService(
        transport: flakyTransport,
        store: printQueueStore,
      );
      await reloadedQueue.restoreFromDisk();
      expect(reloadedQueue.failedCount, 1);

      // Printer reconnects -> retryAllFailed delivers cleanly
      flakyTransport.offline = false;
      final recoveredCount = await reloadedQueue.retryAllFailed();
      expect(recoveredCount, 1);
      expect(reloadedQueue.failedCount, 0);
      expect(flakyTransport.printed, hasLength(1));
      expect(flakyTransport.printed.single, escBytes);
    });
  });

  group('Group 4: Pole display & LAN customer mirror fault recovery', () {
    test('Pole display serial fault during active billing degrades without throwing & recovers',
        () async {
      final container = ProviderContainer(
        overrides: buildOverrides().cast(),
      );
      addTearDown(container.dispose);

      final pole = container.read(poleDisplayProvider.notifier);
      await pole.connect('/dev/virtual/pole-0');
      expect(container.read(poleDisplayProvider).isConnected, isTrue);

      virtualSuite.poleDisplay.simulateFault = true;
      await pole.showCartLine(
        itemName: 'Sugar',
        qtyLabel: '750 g',
        lineTotalPaise: 3300,
        billTotalPaise: 3300,
      );
      // Mirror state in app stays formatted even when wire write fails
      expect(container.read(poleDisplayProvider).line1, 'Sugar 750 g Rs.33.00');
      expect(container.read(poleDisplayProvider).errorMessage, isNotNull);

      // Fault clears -> next update writes cleanly to hardware
      virtualSuite.poleDisplay.simulateFault = false;
      await pole.showCheckoutTotal(totalPaise: 3300, cashTenderedPaise: 5000);
      expect(container.read(poleDisplayProvider).errorMessage, isNull);
      expect(virtualSuite.poleDisplay.decodedLine1, 'BILL TOTAL  Rs.33.00');
      expect(virtualSuite.poleDisplay.decodedLine2, 'CASH PAID   Rs.50.00');
    });

    test('CustomerMirrorClient auto-reconnects after LAN server drop and converges on latest snapshot',
        () async {
      await HttpOverrides.runWithHttpOverrides(() async {
      final server1 = CustomerDisplayServer();
      final started = await server1.start(
        bindAddress: InternetAddress.loopbackIPv4,
        port: 0,
        tokenOverride: 'RECONN99',
        initialSnapshot: CustomerDisplaySnapshotBuilder.idle(
          sequence: 1,
          shopName: 'Sharma Kirana',
          timestamp: clock.now(),
        ),
      );

      final mirrorClient = CustomerMirrorClient(
        autoReconnect: true,
        reconnectDelay: const Duration(milliseconds: 50),
      );
      final states = <CustomerMirrorConnectionState>[];
      final stateSub = mirrorClient.states.listen(states.add);
      final received = <CustomerDisplaySnapshot>[];
      final snapSub = mirrorClient.snapshots.listen(received.add);

      await mirrorClient.connect(
        Uri.parse('http://127.0.0.1:${started.port}/?token=RECONN99'),
      );
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(mirrorClient.currentState, CustomerMirrorConnectionState.connected);

      // Drop server mid-bill, then restart on same port & token
      await server1.stop();
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(states, contains(CustomerMirrorConnectionState.reconnecting));

      final server2 = CustomerDisplayServer();
      final recovered = Completer<void>();
      final sub2 = mirrorClient.snapshots.listen((CustomerDisplaySnapshot s) {
        if (s.sequence == 2 && !recovered.isCompleted) {
          recovered.complete();
        }
      });

      final cart = CartState(
        lines: const <CartLineEntry>[
          CartLineEntry(
            lineId: 'l1',
            productId: 1,
            nameSnapshot: 'Sugar',
            unit: ProductUnit.kg,
            unitPricePaise: 4400,
            qty: 750,
          ),
        ],
      );
      await server2.start(
        bindAddress: InternetAddress.loopbackIPv4,
        port: started.port,
        tokenOverride: 'RECONN99',
        initialSnapshot: CustomerDisplaySnapshotBuilder.fromCheckout(
          sequence: 2,
          shopName: 'Sharma Kirana',
          cart: cart,
          upiDuePaise: 3300,
          upiId: 'sharma.kirana@upi',
          timestamp: clock.now(),
        ),
      );

      await recovered.future.timeout(const Duration(seconds: 2));
      expect(mirrorClient.latestSnapshot?.totalPaise, 3300);
      expect(
        mirrorClient.latestSnapshot?.upiQrUri,
        startsWith('upi://pay?pa=sharma.kirana%40upi'),
      );

      await sub2.cancel();
      await snapSub.cancel();
      await stateSub.cancel();
      await mirrorClient.dispose();
      await server2.stop();
      }, _DirectHttpOverrides());
    });
  });

  group('Group 5: Simultaneous multi-peripheral chaos E2E checkout', () {
    testWidgets(
      'Completes full mixed-cart bill cleanly under simultaneous scale disconnect, drawer jam, pole fault, and printer paper-out',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        // Inject simultaneous faults across drawer, pole display, and thermal printer
        virtualSuite.cashDrawer.simulateFault = true;
        virtualSuite.poleDisplay.simulateFault = true;
        virtualSuite.thermalPrinter.simulateOffline = true;

        await tester.pumpWidget(
          buildApp(home: const BillingScreen()),
        );
        await tester.pumpAndSettle();

        final container = ProviderScope.containerOf(
          tester.element(find.byType(BillingScreen)),
        );

        // Connect scale & pole display, weigh 750 g Sugar (₹33.00), then disconnect scale
        await container
            .read(scaleManagerProvider.notifier)
            .connect(VirtualBleScaleAdapter.defaultDevice);
        await container
            .read(poleDisplayProvider.notifier)
            .connect('SIM:POLE:001');
        await tester.pumpAndSettle();

        await pumpSimulatedWeight(tester, 750);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('live_scale_add_btn')));
        await tester.pumpAndSettle();

        virtualSuite.bleScale.simulateDisconnect();
        await tester.pumpAndSettle();

        // Add manual item (2 x Parle-G = ₹20.00 -> total ₹53.00)
        container.read(cartProvider.notifier).addManualProduct(biscuit, qty: 2);
        await tester.pumpAndSettle();

        // Proceed to CheckoutScreen and complete ₹53.00 cash bill
        await tester.tap(
          find.byKey(const ValueKey<String>('billing_checkout_btn')),
        );
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const ValueKey<String>('checkout_complete_btn')),
        );
        await tester.pumpAndSettle();

        // BillDetailScreen rendered cleanly; zero financial or stock drift
        expect(find.byType(BillDetailScreen), findsOneWidget);

        final bills = await db.select(db.bills).get();
        expect(bills, hasLength(1));
        expect(bills.single.totalPaise, 5300);

        final billItems = await db.select(db.billItems).get();
        expect(billItems, hasLength(2));

        final payments = await db.select(db.payments).get();
        expect(payments.single.amountPaise, 5300);
        expect(payments.single.method, 'cash');

        final updatedSugar = await productRepo.getById(1);
        final updatedBiscuit = await productRepo.getById(biscuit.id);
        expect(updatedSugar!.stockQty, 49250);
        expect(updatedBiscuit!.stockQty, 28);

        // Clean widget unmount before tearDown closes db
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets(
      'Scale software tare & negative pan removal block capture until positive stable weight returns',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          buildApp(
            home: BillingScreen(
              scannerService:
                  BarcodeScannerService(hardware: _FakeScannerHardware()),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final container = ProviderScope.containerOf(
          tester.element(find.byType(BillingScreen)),
        );
        await container.read(scaleManagerProvider.notifier).connect(
              const ScaleDeviceInfo(
                id: 'SIM:BLE:RO-2A9D',
                name: 'Virtual Read-Only Scale',
                transportType: ScaleTransportType.bleGatt,
                serviceUuid: BleScaleProfiles.weightScaleServiceUuid,
                frameFormat: ScaleFrameFormat.autoDetect,
              ),
            );
        await tester.pumpAndSettle();

        // Place 200 g container and software-tare it to 0 g
        await pumpSimulatedWeight(tester, 200);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('live_scale_tare_btn')));
        await tester.pumpAndSettle();
        expect(container.read(scaleManagerProvider).softwareTareGrams, 200);

        // Next 200 g reading becomes 0 g net -> not capturable
        await pumpSimulatedWeight(tester, 200);
        await tester.pumpAndSettle();
        expect(container.read(scaleManagerProvider).capturableGrams, isNull);
        expect(container.read(scaleManagerProvider).latestReading?.grams, 0);

        // Remove container -> raw drops to 0 g, net becomes -200 g -> blocked
        await pumpSimulatedWeight(tester, 0);
        await tester.pumpAndSettle();
        expect(container.read(scaleManagerProvider).capturableGrams, isNull);
        expect(
          container.read(scaleManagerProvider).latestReading?.grams,
          -200,
        );

        // Place 200 g container + 750 g Sugar -> net = 750 g -> capturable
        await pumpSimulatedWeight(tester, 950);
        await tester.pumpAndSettle();
        expect(container.read(scaleManagerProvider).capturableGrams, 750);
        await tester.tap(find.byKey(const Key('live_scale_add_btn')));
        await tester.pumpAndSettle();
        expect(container.read(cartProvider).totalPaise, 3300);

        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    test(
      'Split Cash+UPI kicks drawer once, pure UPI skips kick, and dual-pin config emits Pin 2 + Pin 5',
      () async {
        final container = ProviderContainer(
          overrides: buildOverrides().cast(),
        );
        addTearDown(container.dispose);

        final drawer = container.read(cashDrawerProvider.notifier);

        // Pure UPI checkout skips RJ11 kick
        final upiOnly = await drawer.kickOnCashCheckout(cashPaise: 0);
        expect(upiOnly.status, CashDrawerKickStatus.skippedNonCash);
        expect(virtualSuite.cashDrawer.pulseHistory, isEmpty);

        // Split checkout with cash > 0 kicks once (Pin 2)
        final splitCash = await drawer.kickOnCashCheckout(cashPaise: 1500);
        expect(splitCash.didKick, isTrue);
        expect(virtualSuite.cashDrawer.pulseHistory, hasLength(1));
        expect(
          virtualSuite.cashDrawer.pulseHistory.last,
          Uint8List.fromList(<int>[0x1B, 0x70, 0x00, 50, 100]),
        );

        // Switch to dual-pin pulse -> emits 10 bytes (Pin 2 + Pin 5)
        await drawer.updateSettings(dualPinPulse: true, pulseOnMs: 80, pulseOffMs: 160);
        final dualKick = await drawer.kickOnCashCheckout(cashPaise: 2000);
        expect(dualKick.didKick, isTrue);
        expect(
          virtualSuite.cashDrawer.pulseHistory.last,
          Uint8List.fromList(<int>[
            0x1B, 0x70, 0x00, 40, 80,
            0x1B, 0x70, 0x01, 40, 80,
          ]),
        );
      },
    );

    test(
      'LabelTemplateRenderer handles 26-item A4 PDF overflow and sanitizes TSPL/ESC-POS control-byte injection',
      () async {
        final renderer = LabelTemplateRenderer(
          fontThemeLoader: () async => pw.ThemeData.base(),
        );
        final injectedItem = A4LabelPdfItem(
          shopName: 'Malicious\x1B"Shop"\nStore',
          productName: 'Dal\x00\r\nToor',
          unit: ProductUnit.kg,
          unitPricePaise: 12000,
          qty: 500,
          pricePaise: 6000,
          packedAt: clock.now(),
          code: 'SL999',
        );

        final tsplStr = latin1.decode(
          renderer.encodeTspl(
            template: LabelTemplate.default38x25(),
            items: <A4LabelPdfItem>[injectedItem],
          ),
        );
        expect(tsplStr, isNot(contains('\x1B')));
        expect(tsplStr, contains("MALICIOUS'SHOP' STORE"));
        expect(tsplStr, contains('Dal Toor'));

        final escBytes = renderer.encodeEscPos(
          template: LabelTemplate.default50x25(),
          items: <A4LabelPdfItem>[injectedItem],
        );
        // Only the leading ESC @ (0x1B 0x40), alignment (0x1B 0x61), bold (0x1B 0x45), feed (0x1B 0x64)
        // should contain 0x1B — injected 0x1B inside shopName must be stripped.
        final escText = ascii.decode(
          escBytes.where((int b) => b >= 0x20 && b <= 0x7E).toList(),
        );
        expect(escText, contains('MALICIOUS"SHOP" STORE'));

        final batch26 = List<A4LabelPdfItem>.filled(26, injectedItem);
        final pdfBytes = await renderer.renderPdfBytes(
          template: LabelTemplate.defaultA43x8(),
          items: batch26,
        );
        expect(ascii.decode(pdfBytes.sublist(0, 5)), '%PDF-');
        expect(pdfBytes.length, greaterThan(1000));
      },
    );

    testWidgets(
      'HardwareDiagnosticsScreen recovers cleanly from fault injection to healthy operation',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          buildApp(home: const HardwareDiagnosticsScreen()),
        );
        await tester.pumpAndSettle();

        // Enable Simulator Mode + Fault Injection
        await tester.tap(find.byKey(const Key('diag_simulator_switch')));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.byKey(const Key('diag_sim_fault_switch')));
        await tester.tap(find.byKey(const Key('diag_sim_fault_switch')));
        await tester.pumpAndSettle();

        // Test Print under paper-out falls back cleanly without throwing
        await tester.ensureVisible(find.byKey(const Key('diag_test_print_btn')));
        await tester.tap(find.byKey(const Key('diag_test_print_btn')));
        await tester.pumpAndSettle();
        expect(pdfFallbackOutputs, hasLength(1));

        // Clear fault injection -> Test Print & Drawer Kick succeed
        await tester.ensureVisible(find.byKey(const Key('diag_sim_fault_switch')));
        await tester.tap(find.byKey(const Key('diag_sim_fault_switch')));
        await tester.pumpAndSettle();

        await tester.ensureVisible(find.byKey(const Key('diag_test_print_btn')));
        await tester.tap(find.byKey(const Key('diag_test_print_btn')));
        await tester.pumpAndSettle();
        expect(virtualSuite.thermalPrinter.jobHistory, hasLength(1));

        await tester.ensureVisible(find.byKey(const Key('diag_drawer_test_btn')));
        await tester.tap(find.byKey(const Key('diag_drawer_test_btn')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('diag_drawer_pin_field')),
          '1234',
        );
        await tester.tap(find.byKey(const Key('diag_drawer_pin_confirm_btn')));
        await tester.pumpAndSettle();
        expect(virtualSuite.cashDrawer.pulseHistory, hasLength(1));

        // Disable Simulator Mode cleanly
        await tester.ensureVisible(find.byKey(const Key('diag_simulator_switch')));
        await tester.tap(find.byKey(const Key('diag_simulator_switch')));
        await tester.pumpAndSettle();

        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  });
}
