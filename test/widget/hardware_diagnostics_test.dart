// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:convert';
import 'dart:typed_data';

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/app/theme.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/features/settings/hardware_diagnostics_screen.dart';
import 'package:billbench/l10n/l10n.dart';
import 'package:billbench/services/hardware/hardware_peripherals_config_store.dart';
import 'package:billbench/services/hardware/scale_config_store.dart';
import 'package:billbench/services/hardware/scale_manager.dart';
import 'package:billbench/services/hardware/scale_protocol.dart';
import 'package:billbench/services/hardware/usb_scale_client.dart';
import 'package:billbench/services/hardware/virtual_peripherals.dart';
import 'package:billbench/services/printer/print_queue_service.dart';
import 'package:billbench/services/printer/raw_socket_printer.dart';
import 'package:billbench/services/printing/a4_label_pdf_service.dart';
import 'package:billbench/services/security/pin_hasher.dart';
import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/widgets.dart' as pw;

import '../helpers/touch_target_checker.dart';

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

void main() {
  late AppDatabase db;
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
    clock = FixedClock(DateTime(2026, 12, 27, 9, 30));
  });

  tearDown(() async {
    await db.close();
  });

  Widget buildHarness() {
    return ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        appClockProvider.overrideWithValue(clock),
        scaleClockProvider.overrideWithValue(clock),
        scaleConfigStoreProvider.overrideWithValue(_InMemoryScaleConfigStore()),
        hardwarePeripheralsConfigStoreProvider.overrideWithValue(
          InMemoryHardwarePeripheralsConfigStore(),
        ),
        printQueueStoreProvider.overrideWithValue(InMemoryPrintQueueStore()),
        lanPrinterConfigStoreProvider.overrideWithValue(
          InMemoryLanPrinterConfigStore(),
        ),
        a4LabelPdfServiceProvider.overrideWithValue(
          A4LabelPdfService(fontThemeLoader: () async => pw.ThemeData.base()),
        ),
        pinVerifierProvider.overrideWithValue((String pin) async => pin == '1234'),
      ],
      child: MaterialApp(
        theme: AppTheme.light,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const HardwareDiagnosticsScreen(),
      ),
    );
  }

  testWidgets('HardwareDiagnosticsScreen exercises all virtual peripherals & meets 48dp targets',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(buildHarness());
    await tester.pumpAndSettle();

    expectMinimumTouchTargets(tester);

    final container = ProviderScope.containerOf(
      tester.element(find.byType(HardwareDiagnosticsScreen)),
    );
    final suite = container.read(virtualPeripheralsProvider);

    // 1. Enable Simulator Mode -> virtual BLE scale & pole display connect
    await tester.tap(find.byKey(const Key('diag_simulator_switch')));
    await tester.pumpAndSettle();
    expect(container.read(simulatorModeProvider).enabled, isTrue);
    expect(container.read(scaleManagerProvider).isConnected, isTrue);
    expect(suite.poleDisplay.isConnected, isTrue);

    // 2. Push simulated 750 g weight -> stabilizes on monitor
    await tester.ensureVisible(find.byKey(const Key('diag_sim_weight_750')));
    await tester.tap(find.byKey(const Key('diag_sim_weight_750')));
    await tester.pumpAndSettle();
    expect(
      tester.widget<Text>(find.byKey(const Key('diag_scale_weight'))).data,
      '750 g',
    );
    expect(
      tester.widget<Text>(find.byKey(const Key('diag_scale_badge'))).data,
      'STABLE',
    );

    // Trigger Tare -> net reading drops to 0 g
    await tester.ensureVisible(find.byKey(const Key('diag_scale_tare_btn')));
    await tester.tap(find.byKey(const Key('diag_scale_tare_btn')));
    await tester.pumpAndSettle();
    expect(
      tester.widget<Text>(find.byKey(const Key('diag_scale_weight'))).data,
      '0 g',
    );

    // Trigger Overload -> displays OVERLOAD
    await tester.ensureVisible(find.byKey(const Key('diag_sim_overload_btn')));
    await tester.tap(find.byKey(const Key('diag_sim_overload_btn')));
    await tester.pumpAndSettle();
    expect(
      tester.widget<Text>(find.byKey(const Key('diag_scale_badge'))).data,
      'OVERLOAD',
    );

    // 3. Thermal Test Print -> VirtualThermalPrinterTransport records TSPL bytes
    await tester.ensureVisible(find.byKey(const Key('diag_test_print_btn')));
    await tester.tap(find.byKey(const Key('diag_test_print_btn')));
    await tester.pumpAndSettle();
    expect(suite.thermalPrinter.jobHistory, hasLength(1));
    expect(
      latin1.decode(suite.thermalPrinter.jobHistory.single),
      contains('SLTEST01'),
    );

    // 4. Cash Drawer Kick (PIN gated): wrong PIN blocked, valid PIN kicks
    await tester.ensureVisible(find.byKey(const Key('diag_drawer_test_btn')));
    await tester.tap(find.byKey(const Key('diag_drawer_test_btn')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('diag_drawer_pin_field')), '9999');
    await tester.tap(find.byKey(const Key('diag_drawer_pin_confirm_btn')));
    await tester.pumpAndSettle();
    expect(suite.cashDrawer.pulseHistory, isEmpty);

    await tester.ensureVisible(find.byKey(const Key('diag_drawer_test_btn')));
    await tester.tap(find.byKey(const Key('diag_drawer_test_btn')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('diag_drawer_pin_field')), '1234');
    await tester.tap(find.byKey(const Key('diag_drawer_pin_confirm_btn')));
    await tester.pumpAndSettle();
    expect(suite.cashDrawer.pulseHistory, hasLength(1));
    expect(
      suite.cashDrawer.pulseHistory.single,
      Uint8List.fromList(<int>[0x1B, 0x70, 0x00, 50, 100]),
    );

    // 5. Pole Display tests -> 2x20 preview & wire-decoded output match
    await tester.ensureVisible(find.byKey(const Key('diag_pole_sample_btn')));
    await tester.tap(find.byKey(const Key('diag_pole_sample_btn')));
    await tester.pumpAndSettle();
    expect(suite.poleDisplay.decodedLine1, 'Sugar 750 g Rs.33.00');
    expect(suite.poleDisplay.decodedLine2, 'TOTAL      Rs.113.00');

    await tester.ensureVisible(find.byKey(const Key('diag_pole_clear_btn')));
    await tester.tap(find.byKey(const Key('diag_pole_clear_btn')));
    await tester.pumpAndSettle();
    expect(suite.poleDisplay.decodedLine1.trim(), isEmpty);

    // 6. Fault injection degrades gracefully without exceptions
    await tester.ensureVisible(find.byKey(const Key('diag_sim_fault_switch')));
    await tester.tap(find.byKey(const Key('diag_sim_fault_switch')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('diag_drawer_test_btn')));
    await tester.tap(find.byKey(const Key('diag_drawer_test_btn')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('diag_drawer_pin_field')), '1234');
    await tester.tap(find.byKey(const Key('diag_drawer_pin_confirm_btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('diag_error_banner')), findsOneWidget);
  });

  test('VirtualUsbScaleAdapter simulates tare, poll, and OTG detach cleanly', () async {
    final usb = VirtualUsbScaleAdapter();
    final client = UsbScaleClient(
      adapter: usb,
      clock: clock,
      stabilizer: ScaleReadingStabilizer(
        requiredStableFrames: 1,
        debounceDuration: Duration.zero,
        clock: clock,
      ),
    );
    final readings = <ScaleReading>[];
    final sub = client.readings.listen(readings.add);

    final devices = await client.scanDevices();
    expect(devices, hasLength(1));
    await client.connect(devices.single);
    usb.emitAsciiFrame('ST,GS,+0.500kg');
    await Future<void>.delayed(Duration.zero);
    expect(readings.last.grams, 500);

    await client.tare();
    await Future<void>.delayed(Duration.zero);
    expect(readings.last.grams, 0);

    usb.simulateDetach();
    await Future<void>.delayed(Duration.zero);
    expect(client.currentState, ScaleConnectionState.error);

    await sub.cancel();
    await client.dispose();
    await usb.dispose();
  });
}
