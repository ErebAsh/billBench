// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/services/hardware/ble_scale_client.dart';
import 'package:billbench/services/hardware/scale_config_store.dart';
import 'package:billbench/services/hardware/scale_manager.dart';
import 'package:billbench/services/hardware/scale_protocol.dart';
import 'package:billbench/services/hardware/usb_scale_client.dart';
import 'package:billbench/services/printing/bluetooth_printer_manager.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeBleScaleAdapter implements BleScaleAdapter {
  final StreamController<BleScalePacket> _controller =
      StreamController<BleScalePacket>.broadcast();

  BluetoothPermissionState permission = BluetoothPermissionState.granted;
  List<ScaleDeviceInfo> devicesToReturn = const <ScaleDeviceInfo>[];
  List<Uint8List> writtenCommands = <Uint8List>[];
  bool failWrite = false;
  bool disconnectedCalled = false;

  @override
  Future<BluetoothPermissionState> checkPermissions() async => permission;

  @override
  Future<BluetoothPermissionState> requestPermissions() async => permission;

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
  Future<void> disconnect() async {
    disconnectedCalled = true;
  }

  @override
  Future<void> writeCommand(Uint8List bytes) async {
    if (failWrite) {
      throw const PeripheralFailure('No writable GATT characteristic.');
    }
    writtenCommands.add(bytes);
  }

  void emitPacket(BleScalePacket packet) => _controller.add(packet);

  @override
  Stream<BleScalePacket> get packets => _controller.stream;

  Future<void> dispose() => _controller.close();
}

class _FakeUsbScaleAdapter implements UsbScaleAdapter {
  final StreamController<UsbSerialPacket> _controller =
      StreamController<UsbSerialPacket>.broadcast();

  List<ScaleDeviceInfo> devicesToReturn = const <ScaleDeviceInfo>[];
  bool granted = true;
  int? openedBaudRate;
  List<Uint8List> writtenBytes = <Uint8List>[];
  bool closed = false;

  @override
  Future<List<ScaleDeviceInfo>> listDevices() async => devicesToReturn;

  @override
  Future<bool> hasPermission(String deviceId) async => granted;

  @override
  Future<bool> requestPermission(String deviceId) async => granted;

  @override
  Future<void> open(
    String deviceId, {
    int baudRate = 9600,
    int dataBits = 8,
    int stopBits = 1,
    int parity = 0,
  }) async {
    openedBaudRate = baudRate;
  }

  @override
  Future<void> close() async {
    closed = true;
  }

  @override
  Future<void> writeBytes(Uint8List bytes) async {
    writtenBytes.add(bytes);
  }

  void emitPacket(UsbSerialPacket packet) => _controller.add(packet);

  @override
  Stream<UsbSerialPacket> get packets => _controller.stream;

  Future<void> dispose() => _controller.close();
}

void main() {
  group('ScaleConfigStore', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('bb_scale_cfg_');
    });

    tearDown(() async {
      if (tempDir.existsSync()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('persists and reloads valid scale config and handles corrupt JSON', () async {
      final store = ScaleConfigStore(directoryProvider: () async => tempDir);
      expect((await store.load()).isConfigured, isFalse);

      final config = ScaleConfig(
        transportType: ScaleTransportType.usbSerial,
        frameFormat: ScaleFrameFormat.essaeDs,
        deviceId: '/dev/bus/usb/001/002',
        deviceName: 'Essae DS-252',
        baudRate: 19200,
        stabilityFrames: 4,
        jitterToleranceGrams: 1,
        updatedAt: DateTime.utc(2026, 12, 27, 8, 30),
      );
      await store.save(config);

      final reloaded = await store.load();
      expect(reloaded.isConfigured, isTrue);
      expect(reloaded.deviceName, 'Essae DS-252');
      expect(reloaded.baudRate, 19200);
      expect(reloaded.stabilityFrames, 4);

      final file = File('${tempDir.path}${Platform.pathSeparator}${ScaleConfigStore.fileName}');
      await file.writeAsString('{broken-json');
      expect((await store.load()).isConfigured, isFalse);
    });

    test('rejects invalid baud rate or out-of-range stability thresholds', () async {
      final store = ScaleConfigStore(directoryProvider: () async => tempDir);
      final badBaud = ScaleConfig(
        transportType: ScaleTransportType.usbSerial,
        frameFormat: ScaleFrameFormat.autoDetect,
        baudRate: 1234,
        updatedAt: DateTime.utc(2026, 12, 27),
      );
      expect(() => store.save(badBaud), throwsA(isA<ValidationFailure>()));
    });
  });

  group('BleScaleClient', () {
    test('parses UART ASCII & GATT 0x2A9D streams, tare fallback, and disconnect', () async {
      final adapter = _FakeBleScaleAdapter();
      final clock = FixedClock(DateTime.utc(2026, 12, 27, 8, 30));
      final client = BleScaleClient(
        adapter: adapter,
        clock: clock,
        stabilizer: ScaleReadingStabilizer(
          requiredStableFrames: 2,
          debounceDuration: const Duration(milliseconds: 100),
          clock: clock,
        ),
      );

      final readings = <ScaleReading>[];
      final states = <ScaleConnectionState>[];
      final rSub = client.readings.listen(readings.add);
      final sSub = client.connectionStates.listen(states.add);

      const bleUartDevice = ScaleDeviceInfo(
        id: 'AA:BB:CC:DD:EE:FF',
        name: 'Essae BLE',
        transportType: ScaleTransportType.bleGatt,
        serviceUuid: BleScaleProfiles.nordicUartServiceUuid,
      );

      await client.connect(bleUartDevice);
      expect(client.currentState, ScaleConnectionState.connected);

      adapter.emitPacket(
        BleScalePacket(
          bytes: Uint8List.fromList(utf8.encode('ST,GS,+0.500kg\r\n')),
          characteristicUuid: BleScaleProfiles.nordicUartTxCharUuid,
        ),
      );
      await Future<void>.delayed(Duration.zero);
      clock.current = clock.current.add(const Duration(milliseconds: 120));
      adapter.emitPacket(
        BleScalePacket(
          bytes: Uint8List.fromList(utf8.encode('ST,GS,+0.500kg\r\n')),
          characteristicUuid: BleScaleProfiles.nordicUartTxCharUuid,
        ),
      );
      await Future<void>.delayed(Duration.zero);

      expect(readings, hasLength(2));
      expect(readings.first.isLockedStable, isFalse);
      expect(readings.last.grams, 500);
      expect(readings.last.isLockedStable, isTrue);

      // Hardware tare works on writable NUS; falls back to software tare on failure
      await client.tare();
      expect(adapter.writtenCommands, hasLength(1));
      adapter.failWrite = true;
      await client.tare();
      expect(client.softwareTareGrams, 500);

      // Abrupt GATT disconnect updates state cleanly
      adapter.emitPacket(BleScalePacket(bytes: Uint8List(0), disconnected: true));
      await Future<void>.delayed(Duration.zero);
      expect(client.currentState, ScaleConnectionState.disconnected);

      // Standard 0x2A9D packet decoding
      const gattDevice = ScaleDeviceInfo(
        id: '11:22:33:44:55:66',
        name: 'GATT Scale',
        transportType: ScaleTransportType.bleGatt,
        serviceUuid: BleScaleProfiles.weightScaleServiceUuid,
        frameFormat: ScaleFrameFormat.bleWeightGatt,
      );
      await client.connect(gattDevice);
      adapter.emitPacket(
        BleScalePacket(
          bytes: Uint8List.fromList(<int>[0x00, 0xC8, 0x00]), // 200 * 5 = 1000 g
          characteristicUuid: BleScaleProfiles.weightMeasurementCharUuid,
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(readings.last.grams, 1000);

      await rSub.cancel();
      await sSub.cancel();
      await client.dispose();
      await adapter.dispose();
    });
  });

  group('UsbScaleClient', () {
    test('rejects denied OTG permission and handles serial stream + detach', () async {
      final adapter = _FakeUsbScaleAdapter()..granted = false;
      final clock = FixedClock(DateTime.utc(2026, 12, 27, 8, 30));
      final client = UsbScaleClient(
        adapter: adapter,
        clock: clock,
        stabilizer: ScaleReadingStabilizer(
          requiredStableFrames: 1,
          debounceDuration: Duration.zero,
          clock: clock,
        ),
      );

      const usbDevice = ScaleDeviceInfo(
        id: '/dev/bus/usb/001/003',
        name: 'CH340 Scale',
        transportType: ScaleTransportType.usbSerial,
        vendorId: 0x1A86,
        productId: 0x7523,
        baudRate: 9600,
      );

      await expectLater(
        () => client.connect(usbDevice),
        throwsA(isA<PeripheralFailure>()),
      );
      expect(client.currentState, ScaleConnectionState.error);

      adapter.granted = true;
      await client.connect(usbDevice, baudRateOverride: 4800);
      expect(adapter.openedBaudRate, 4800);
      expect(client.currentState, ScaleConnectionState.connected);

      final readings = <ScaleReading>[];
      final sub = client.readings.listen(readings.add);

      // Split serial frame across two chunks
      adapter.emitPacket(
        UsbSerialPacket(bytes: Uint8List.fromList(utf8.encode('ST,GS,+01.'))),
      );
      adapter.emitPacket(
        UsbSerialPacket(bytes: Uint8List.fromList(utf8.encode('250kg\r\n'))),
      );
      await Future<void>.delayed(Duration.zero);
      expect(readings.single.grams, 1250);

      await client.pollWeight();
      await client.zero();
      expect(adapter.writtenBytes, hasLength(2));

      adapter.emitPacket(UsbSerialPacket(bytes: Uint8List(0), detached: true));
      await Future<void>.delayed(Duration.zero);
      expect(client.currentState, ScaleConnectionState.disconnected);

      await sub.cancel();
      await client.dispose();
      await adapter.dispose();
    });
  });

  group('ScaleNotifier (Riverpod)', () {
    test('discovers scales, connects, exposes capturableGrams, and persists config', () async {
      final tempDir = await Directory.systemTemp.createTemp('bb_scale_mgr_');
      final bleAdapter = _FakeBleScaleAdapter()
        ..devicesToReturn = const <ScaleDeviceInfo>[
          ScaleDeviceInfo(
            id: 'AA:11:22:33:44:55',
            name: 'BLE Tabletop',
            transportType: ScaleTransportType.bleGatt,
            serviceUuid: BleScaleProfiles.nordicUartServiceUuid,
          ),
        ];
      final usbAdapter = _FakeUsbScaleAdapter()
        ..devicesToReturn = const <ScaleDeviceInfo>[
          ScaleDeviceInfo(
            id: '/dev/bus/usb/001/009',
            name: 'USB Tabletop',
            transportType: ScaleTransportType.usbSerial,
          ),
        ];
      final clock = FixedClock(DateTime.utc(2026, 12, 27, 8, 30));

      final container = ProviderContainer(
        overrides: [
          scaleConfigStoreProvider.overrideWithValue(
            ScaleConfigStore(directoryProvider: () async => tempDir),
          ),
          scaleClockProvider.overrideWithValue(clock),
          bleScaleAdapterProvider.overrideWithValue(bleAdapter),
          usbScaleAdapterProvider.overrideWithValue(usbAdapter),
        ],
      );
      addTearDown(() async {
        container.dispose();
        await bleAdapter.dispose();
        await usbAdapter.dispose();
        if (tempDir.existsSync()) {
          await tempDir.delete(recursive: true);
        }
      });

      final notifier = container.read(scaleManagerProvider.notifier);
      final devices = await notifier.scanDevices();
      expect(devices, hasLength(2));

      await notifier.connect(devices.last);
      expect(container.read(scaleManagerProvider).isConnected, isTrue);
      expect(container.read(scaleManagerProvider).capturableGrams, isNull);

      for (var i = 0; i < 3; i++) {
        clock.current = clock.current.add(const Duration(milliseconds: 80));
        bleAdapter.emitPacket(
          BleScalePacket(
            bytes: Uint8List.fromList(utf8.encode('ST,GS,+0.750kg\r\n')),
            characteristicUuid: BleScaleProfiles.nordicUartTxCharUuid,
          ),
        );
        await Future<void>.delayed(Duration.zero);
      }

      final state = container.read(scaleManagerProvider);
      expect(state.capturableGrams, 750);
      expect(state.config.isConfigured, isTrue);
      expect(state.config.deviceId, 'AA:11:22:33:44:55');

      await notifier.disconnect();
      expect(container.read(scaleManagerProvider).isConnected, isFalse);
      expect(container.read(scaleManagerProvider).capturableGrams, isNull);
    });
  });
}
