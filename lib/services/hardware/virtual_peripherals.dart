// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/services/hardware/ble_scale_client.dart';
import 'package:billbench/services/hardware/cash_drawer_service.dart';
import 'package:billbench/services/hardware/pole_display_service.dart';
import 'package:billbench/services/hardware/scale_protocol.dart';
import 'package:billbench/services/hardware/usb_scale_client.dart';
import 'package:billbench/services/printing/bluetooth_printer_manager.dart';
import 'package:billbench/services/printing/thermal_printer_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// In-memory virtual BLE scale simulating jitter, stabilization, overload,
/// hardware tare, and abrupt disconnects (`Phase 112`).
class VirtualBleScaleAdapter implements BleScaleAdapter {
  final StreamController<BleScalePacket> _packets =
      StreamController<BleScalePacket>.broadcast();

  static const ScaleDeviceInfo defaultDevice = ScaleDeviceInfo(
    id: 'SIM:BLE:001',
    name: 'Virtual BLE Scale (Demo)',
    transportType: ScaleTransportType.bleGatt,
    serviceUuid: BleScaleProfiles.nordicUartServiceUuid,
  );

  BluetoothPermissionState permissionState = BluetoothPermissionState.granted;
  bool connected = false;
  bool simulateDisconnectFault = false;
  int _grossGrams = 0;
  int _hardwareTareGrams = 0;

  int get grossGrams => _grossGrams;
  int get hardwareTareGrams => _hardwareTareGrams;
  int get netGrams => _grossGrams - _hardwareTareGrams;

  @override
  Future<BluetoothPermissionState> checkPermissions() async => permissionState;

  @override
  Future<BluetoothPermissionState> requestPermissions() async => permissionState;

  @override
  Future<List<ScaleDeviceInfo>> scanDevices({
    Duration timeout = const Duration(seconds: 5),
  }) async {
    return const <ScaleDeviceInfo>[defaultDevice];
  }

  @override
  Future<void> connect(
    String deviceId, {
    String? preferredServiceUuid,
  }) async {
    if (simulateDisconnectFault) {
      throw const PeripheralFailure('Simulated BLE connection fault.');
    }
    connected = true;
  }

  @override
  Future<void> disconnect() async {
    connected = false;
  }

  @override
  Future<void> writeCommand(Uint8List bytes) async {
    if (!connected) {
      throw const PeripheralFailure('Virtual BLE scale not connected.');
    }
    final cmd = ascii.decode(bytes, allowInvalid: true).trim().toUpperCase();
    if (cmd == 'T') {
      _hardwareTareGrams = _grossGrams;
      emitAsciiFrame('ST,NT,+0.000kg');
    } else if (cmd == 'Z') {
      _grossGrams = 0;
      _hardwareTareGrams = 0;
      emitAsciiFrame('ST,GS,+0.000kg');
    } else if (cmd == 'W') {
      emitCurrentStableFrame();
    }
  }

  void emitAsciiFrame(String frame) {
    if (_packets.isClosed) return;
    _packets.add(
      BleScalePacket(
        bytes: Uint8List.fromList(utf8.encode('$frame\r\n')),
        characteristicUuid: BleScaleProfiles.nordicUartTxCharUuid,
      ),
    );
  }

  void emitCurrentStableFrame() {
    emitAsciiFrame(_formatEssaeFrame(netGrams, stable: true, isNet: _hardwareTareGrams != 0));
  }

  /// Simulates placing [grams] on the pan with realistic initial jitter followed
  /// by stabilized frames across [stepDelay].
  Future<void> simulateWeight(
    int grams, {
    AppClock? clock,
    Duration stepDelay = const Duration(milliseconds: 80),
  }) async {
    _grossGrams = grams;
    final net = netGrams;
    final isNet = _hardwareTareGrams != 0;

    // Emit 2 unstable jitter readings first.
    emitAsciiFrame(_formatEssaeFrame(net + 3, stable: false, isNet: isNet));
    await _advance(clock, stepDelay);
    emitAsciiFrame(_formatEssaeFrame(net - 2, stable: false, isNet: isNet));
    await _advance(clock, stepDelay);

    // Emit 3 consecutive stable readings spanning >= 150 ms.
    for (var i = 0; i < 3; i++) {
      emitAsciiFrame(_formatEssaeFrame(net, stable: true, isNet: isNet));
      if (i < 2) {
        await _advance(clock, stepDelay);
      }
    }
  }

  void simulateOverload() {
    emitAsciiFrame('OL,GS,-------');
  }

  void simulateDisconnect() {
    connected = false;
    if (!_packets.isClosed) {
      _packets.add(
        BleScalePacket(
          bytes: Uint8List(0),
          disconnected: true,
          errorMessage: 'Simulated BLE link lost',
        ),
      );
    }
  }

  static Future<void> _advance(AppClock? clock, Duration stepDelay) async {
    if (clock is FixedClock) {
      await Future<void>.delayed(Duration.zero);
      clock.current = clock.current.add(stepDelay);
    } else {
      await Future<void>.delayed(stepDelay);
    }
  }

  static String _formatEssaeFrame(
    int grams, {
    required bool stable,
    required bool isNet,
  }) {
    final prefix = stable ? 'ST' : 'US';
    final mode = isNet ? 'NT' : 'GS';
    final sign = grams < 0 ? '-' : '+';
    final abs = grams.abs();
    final kg = abs ~/ 1000;
    final rem = (abs % 1000).toString().padLeft(3, '0');
    return '$prefix,$mode,$sign$kg.${rem}kg';
  }

  @override
  Stream<BleScalePacket> get packets => _packets.stream;

  Future<void> dispose() => _packets.close();
}

/// In-memory virtual USB-Serial OTG scale simulator (`Phase 112`).
class VirtualUsbScaleAdapter implements UsbScaleAdapter {
  final StreamController<UsbSerialPacket> _packets =
      StreamController<UsbSerialPacket>.broadcast();

  static const ScaleDeviceInfo defaultDevice = ScaleDeviceInfo(
    id: '/dev/virtual/usb-scale-0',
    name: 'Virtual USB Scale (CH340)',
    transportType: ScaleTransportType.usbSerial,
    vendorId: 0x1A86,
    productId: 0x7523,
  );

  bool permissionGranted = true;
  bool opened = false;
  int? openedBaudRate;
  int _grossGrams = 0;
  int _hardwareTareGrams = 0;

  @override
  Future<List<ScaleDeviceInfo>> listDevices() async =>
      const <ScaleDeviceInfo>[defaultDevice];

  @override
  Future<bool> hasPermission(String deviceId) async => permissionGranted;

  @override
  Future<bool> requestPermission(String deviceId) async => permissionGranted;

  @override
  Future<void> open(
    String deviceId, {
    int baudRate = 9600,
    int dataBits = 8,
    int stopBits = 1,
    int parity = 0,
  }) async {
    opened = true;
    openedBaudRate = baudRate;
  }

  @override
  Future<void> close() async {
    opened = false;
  }

  @override
  Future<void> writeBytes(Uint8List bytes) async {
    if (!opened) {
      throw const PeripheralFailure('Virtual USB scale port is closed.');
    }
    final cmd = ascii.decode(bytes, allowInvalid: true).trim().toUpperCase();
    if (cmd == 'T') {
      _hardwareTareGrams = _grossGrams;
      emitAsciiFrame('ST,NT,+0.000kg');
    } else if (cmd == 'Z') {
      _grossGrams = 0;
      _hardwareTareGrams = 0;
      emitAsciiFrame('ST,GS,+0.000kg');
    } else if (cmd == 'W') {
      final net = _grossGrams - _hardwareTareGrams;
      emitAsciiFrame(
        VirtualBleScaleAdapter._formatEssaeFrame(
          net,
          stable: true,
          isNet: _hardwareTareGrams != 0,
        ),
      );
    }
  }

  void emitAsciiFrame(String frame) {
    if (_packets.isClosed) return;
    _packets.add(
      UsbSerialPacket(bytes: Uint8List.fromList(utf8.encode('$frame\r\n'))),
    );
  }

  void simulateDetach() {
    opened = false;
    if (!_packets.isClosed) {
      _packets.add(
        UsbSerialPacket(
          bytes: Uint8List(0),
          detached: true,
          errorMessage: 'Simulated USB cable unplugged',
        ),
      );
    }
  }

  @override
  Stream<UsbSerialPacket> get packets => _packets.stream;

  Future<void> dispose() => _packets.close();
}

/// In-memory virtual RJ11 cash drawer pulse recorder (`Phase 112`).
class VirtualCashDrawerTransport implements CashDrawerTransport {
  bool simulateFault = false;
  final List<Uint8List> pulseHistory = <Uint8List>[];

  @override
  bool get isConfigured => true;

  @override
  Future<void> sendBytes(Uint8List bytes) async {
    if (simulateFault) {
      throw const PeripheralFailure('Simulated cash drawer solenoid jam.');
    }
    pulseHistory.add(Uint8List.fromList(bytes));
  }

  void clear() => pulseHistory.clear();
}

/// In-memory virtual 2×20 VFD pole display receiver & frame decoder (`Phase 112`).
class VirtualPoleDisplayTransport implements PoleDisplayTransport {
  bool _connected = false;
  bool simulateFault = false;
  final List<Uint8List> frameHistory = <Uint8List>[];
  String decodedLine1 = '                    ';
  String decodedLine2 = '                    ';

  @override
  bool get isConnected => _connected;

  @override
  Future<void> connect(String deviceId, {int baudRate = 9600}) async {
    if (simulateFault) {
      throw const PeripheralFailure('Simulated pole display connect error.');
    }
    _connected = true;
  }

  @override
  Future<void> disconnect() async {
    _connected = false;
  }

  @override
  Future<void> writeBytes(Uint8List bytes) async {
    if (simulateFault) {
      throw const PeripheralFailure('Simulated pole display write error.');
    }
    frameHistory.add(Uint8List.fromList(bytes));
    _decodeLatest(bytes);
  }

  void _decodeLatest(Uint8List bytes) {
    if (bytes.length == 1 && bytes.first == 0x0C) {
      decodedLine1 = '                    ';
      decodedLine2 = '                    ';
      return;
    }
    if (bytes.length >= 54 &&
        bytes[0] == 0x1B &&
        bytes[1] == 0x40 &&
        bytes[6] == 0x1F) {
      decodedLine1 = ascii.decode(bytes.sublist(10, 30), allowInvalid: true);
      decodedLine2 = ascii.decode(bytes.sublist(34, 54), allowInvalid: true);
      return;
    }
    if (bytes.length >= 47 && bytes[1] == 0x1B && bytes[2] == 0x51) {
      decodedLine1 = ascii.decode(bytes.sublist(4, 24), allowInvalid: true);
      decodedLine2 = ascii.decode(bytes.sublist(28, 48), allowInvalid: true);
      return;
    }
    final text = ascii.decode(bytes, allowInvalid: true);
    if (text.startsWith('!#1') && text.length >= 47) {
      decodedLine1 = text.substring(3, 23);
      decodedLine2 = text.substring(27, 47);
    }
  }

  void clear() {
    frameHistory.clear();
    decodedLine1 = '                    ';
    decodedLine2 = '                    ';
  }
}

/// In-memory virtual Bluetooth/LAN thermal printer receiver (`Phase 112`).
class VirtualThermalPrinterTransport implements BluetoothThermalTransport {
  bool simulateOffline = false;
  final List<Uint8List> jobHistory = <Uint8List>[];

  @override
  bool get isConfigured => true;

  @override
  Future<void> sendBytes(
    Uint8List bytes, {
    Duration timeout = const Duration(seconds: 5),
  }) async {
    if (simulateOffline) {
      throw const PeripheralFailure('Simulated thermal printer paper out.');
    }
    jobHistory.add(Uint8List.fromList(bytes));
  }

  void clear() => jobHistory.clear();
}

/// Bundle holding singleton virtual peripheral instances for the active container.
class VirtualPeripheralsSuite {
  VirtualPeripheralsSuite()
      : bleScale = VirtualBleScaleAdapter(),
        usbScale = VirtualUsbScaleAdapter(),
        cashDrawer = VirtualCashDrawerTransport(),
        poleDisplay = VirtualPoleDisplayTransport(),
        thermalPrinter = VirtualThermalPrinterTransport();

  final VirtualBleScaleAdapter bleScale;
  final VirtualUsbScaleAdapter usbScale;
  final VirtualCashDrawerTransport cashDrawer;
  final VirtualPoleDisplayTransport poleDisplay;
  final VirtualThermalPrinterTransport thermalPrinter;

  Future<void> dispose() async {
    await bleScale.dispose();
    await usbScale.dispose();
  }
}

/// Shared Riverpod container for virtual peripheral simulators (`Phase 112`).
final virtualPeripheralsProvider = Provider<VirtualPeripheralsSuite>((Ref ref) {
  final suite = VirtualPeripheralsSuite();
  ref.onDispose(() {
    unawaited(suite.dispose());
  });
  return suite;
});

/// Runtime toggle for virtual simulator mode (always resets `false` on cold start).
final simulatorModeProvider =
    NotifierProvider<SimulatorModeNotifier, SimulatorModeState>(
  SimulatorModeNotifier.new,
);

class SimulatorModeState {
  const SimulatorModeState({
    this.enabled = false,
    this.simulatedWeightGrams = 0,
    this.faultInjectionEnabled = false,
  });

  final bool enabled;
  final int simulatedWeightGrams;
  final bool faultInjectionEnabled;

  SimulatorModeState copyWith({
    bool? enabled,
    int? simulatedWeightGrams,
    bool? faultInjectionEnabled,
  }) {
    return SimulatorModeState(
      enabled: enabled ?? this.enabled,
      simulatedWeightGrams: simulatedWeightGrams ?? this.simulatedWeightGrams,
      faultInjectionEnabled:
          faultInjectionEnabled ?? this.faultInjectionEnabled,
    );
  }
}

class SimulatorModeNotifier extends Notifier<SimulatorModeState> {
  @override
  SimulatorModeState build() => const SimulatorModeState();

  VirtualPeripheralsSuite get _suite => ref.read(virtualPeripheralsProvider);

  void setEnabled(bool enabled) {
    state = state.copyWith(enabled: enabled);
  }

  Future<void> pushSimulatedWeight(int grams, {AppClock? clock}) async {
    if (!state.enabled) return;
    state = state.copyWith(simulatedWeightGrams: grams);
    await _suite.bleScale.simulateWeight(grams, clock: clock);
  }

  void pushSimulatedOverload() {
    if (!state.enabled) return;
    _suite.bleScale.simulateOverload();
  }

  void pushSimulatedDisconnect() {
    if (!state.enabled) return;
    _suite.bleScale.simulateDisconnect();
  }

  void setFaultInjection(bool enabled) {
    state = state.copyWith(faultInjectionEnabled: enabled);
    _suite.cashDrawer.simulateFault = enabled;
    _suite.poleDisplay.simulateFault = enabled;
    _suite.thermalPrinter.simulateOffline = enabled;
  }
}
