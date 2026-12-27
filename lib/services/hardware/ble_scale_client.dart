// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/services/hardware/scale_protocol.dart';
import 'package:billbench/services/hardware/virtual_peripherals.dart';
import 'package:billbench/services/printing/bluetooth_printer_manager.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Known Bluetooth Low Energy GATT service & characteristic UUIDs used by
/// digital weighing scales across Indian retail models (`Phase 108`).
abstract final class BleScaleProfiles {
  /// Bluetooth SIG Weight Scale Service (`0x181D`).
  static const String weightScaleServiceUuid =
      '0000181d-0000-1000-8000-00805f9b34fb';
  static const String weightMeasurementCharUuid =
      '00002a9d-0000-1000-8000-00805f9b34fb';

  /// Nordic UART Service (NUS) used by modern BLE RS-232 bridges.
  static const String nordicUartServiceUuid =
      '6e400001-b5a3-f393-e0a9-e50e24dcca9e';
  static const String nordicUartRxCharUuid =
      '6e400002-b5a3-f393-e0a9-e50e24dcca9e';
  static const String nordicUartTxCharUuid =
      '6e400003-b5a3-f393-e0a9-e50e24dcca9e';

  /// Transparent HM-10 / JDY-08 serial-over-BLE profile (`FFE0`/`FFE1`).
  static const String hm10ServiceUuid =
      '0000ffe0-0000-1000-8000-00805f9b34fb';
  static const String hm10CharUuid =
      '0000ffe1-0000-1000-8000-00805f9b34fb';

  static const List<String> supportedServiceUuids = <String>[
    weightScaleServiceUuid,
    nordicUartServiceUuid,
    hm10ServiceUuid,
  ];
}

/// Raw notification event emitted by [BleScaleAdapter].
class BleScalePacket {
  const BleScalePacket({
    required this.bytes,
    this.characteristicUuid,
    this.disconnected = false,
    this.errorMessage,
  });

  final Uint8List bytes;
  final String? characteristicUuid;
  final bool disconnected;
  final String? errorMessage;
}

/// Hardware abstraction over Android BLE GATT scanning, connection & notify I/O.
abstract interface class BleScaleAdapter {
  Future<BluetoothPermissionState> checkPermissions();

  Future<BluetoothPermissionState> requestPermissions();

  Future<List<ScaleDeviceInfo>> scanDevices({
    Duration timeout = const Duration(seconds: 5),
  });

  Future<void> connect(
    String deviceId, {
    String? preferredServiceUuid,
  });

  Future<void> disconnect();

  Future<void> writeCommand(Uint8List bytes);

  Stream<BleScalePacket> get packets;
}

/// Default method/event-channel BLE scale adapter degrading safely on platforms
/// without native Android BLE registration (`MissingPluginException`).
class MethodChannelBleScaleAdapter implements BleScaleAdapter {
  MethodChannelBleScaleAdapter({
    MethodChannel methodChannel = const MethodChannel('billbench/ble_scale'),
    EventChannel eventChannel =
        const EventChannel('billbench/ble_scale_stream'),
  })  : _methodChannel = methodChannel, // ignore: prefer_initializing_formals
        _eventChannel = eventChannel; // ignore: prefer_initializing_formals

  final MethodChannel _methodChannel;
  final EventChannel _eventChannel;
  Stream<BleScalePacket>? _cachedStream;

  @override
  Future<BluetoothPermissionState> checkPermissions() async {
    try {
      final raw = await _methodChannel.invokeMethod<String>('checkPermissions');
      return _parsePermission(raw);
    } on MissingPluginException {
      return BluetoothPermissionState.denied;
    } on PlatformException {
      return BluetoothPermissionState.denied;
    }
  }

  @override
  Future<BluetoothPermissionState> requestPermissions() async {
    try {
      final raw =
          await _methodChannel.invokeMethod<String>('requestPermissions');
      return _parsePermission(raw);
    } on MissingPluginException {
      return BluetoothPermissionState.denied;
    } on PlatformException {
      return BluetoothPermissionState.denied;
    }
  }

  @override
  Future<List<ScaleDeviceInfo>> scanDevices({
    Duration timeout = const Duration(seconds: 5),
  }) async {
    try {
      final rawList = await _methodChannel.invokeListMethod<Map<Object?, Object?>>(
        'scanDevices',
        <String, Object?>{'timeoutMs': timeout.inMilliseconds},
      );
      if (rawList == null) return const <ScaleDeviceInfo>[];
      return rawList
          .map((Map<Object?, Object?> item) {
            final id = (item['id'] as String?) ?? '';
            final name = (item['name'] as String?) ?? 'BLE Scale';
            final serviceUuid = item['serviceUuid'] as String?;
            return ScaleDeviceInfo(
              id: id,
              name: name,
              transportType: ScaleTransportType.bleGatt,
              serviceUuid: serviceUuid,
              frameFormat: serviceUuid?.toLowerCase() ==
                      BleScaleProfiles.weightScaleServiceUuid
                  ? ScaleFrameFormat.bleWeightGatt
                  : ScaleFrameFormat.autoDetect,
            );
          })
          .where((ScaleDeviceInfo d) => d.id.trim().isNotEmpty)
          .toList(growable: false);
    } on MissingPluginException {
      return const <ScaleDeviceInfo>[];
    } on PlatformException catch (error) {
      throw PeripheralFailure(
        error.message ?? 'BLE scale scan failed.',
        cause: error,
      );
    }
  }

  @override
  Future<void> connect(
    String deviceId, {
    String? preferredServiceUuid,
  }) async {
    try {
      await _methodChannel.invokeMethod<void>(
        'connect',
        <String, Object?>{
          'deviceId': deviceId,
          'serviceUuid': ?preferredServiceUuid,
        },
      );
    } on MissingPluginException catch (error) {
      throw PeripheralFailure(
        'BLE scale support is unavailable on this platform.',
        cause: error,
      );
    } on PlatformException catch (error) {
      throw PeripheralFailure(
        error.message ?? 'Unable to connect to BLE scale.',
        cause: error,
      );
    }
  }

  @override
  Future<void> disconnect() async {
    try {
      await _methodChannel.invokeMethod<void>('disconnect');
    } on MissingPluginException {
      // No-op when native channel is absent.
    } on PlatformException {
      // Ignore disconnect errors on teardown.
    }
  }

  @override
  Future<void> writeCommand(Uint8List bytes) async {
    try {
      await _methodChannel.invokeMethod<void>(
        'writeCommand',
        <String, Object?>{'bytes': bytes},
      );
    } on MissingPluginException catch (error) {
      throw PeripheralFailure(
        'BLE write not available on this platform.',
        cause: error,
      );
    } on PlatformException catch (error) {
      throw PeripheralFailure(
        error.message ?? 'Unable to write command to BLE scale.',
        cause: error,
      );
    }
  }

  @override
  Stream<BleScalePacket> get packets {
    _cachedStream ??= _eventChannel.receiveBroadcastStream().map((dynamic event) {
      if (event is Map<Object?, Object?>) {
        final type = event['event'] as String?;
        if (type == 'disconnected') {
          return BleScalePacket(
            bytes: Uint8List(0),
            disconnected: true,
            errorMessage: event['error'] as String?,
          );
        }
        final rawBytes = event['bytes'];
        final bytes = rawBytes is Uint8List
            ? rawBytes
            : rawBytes is List<int>
                ? Uint8List.fromList(rawBytes)
                : Uint8List(0);
        return BleScalePacket(
          bytes: bytes,
          characteristicUuid: event['characteristicUuid'] as String?,
        );
      }
      return BleScalePacket(bytes: Uint8List(0));
    });
    return _cachedStream!;
  }

  static BluetoothPermissionState _parsePermission(String? raw) {
    return switch (raw) {
      'granted' => BluetoothPermissionState.granted,
      'permanentlyDenied' => BluetoothPermissionState.permanentlyDenied,
      'bluetoothOff' => BluetoothPermissionState.bluetoothOff,
      'denied' => BluetoothPermissionState.denied,
      _ => BluetoothPermissionState.unknown,
    };
  }
}

/// Shared Riverpod provider for the BLE scale adapter (`Phase 108`, `Phase 112`).
final bleScaleAdapterProvider = Provider<BleScaleAdapter>((Ref ref) {
  final simEnabled = ref.watch(
    simulatorModeProvider.select((SimulatorModeState s) => s.enabled),
  );
  if (simEnabled) {
    return ref.watch(virtualPeripheralsProvider).bleScale;
  }
  return MethodChannelBleScaleAdapter();
});

/// Reactive BLE digital weighing scale client handling GATT notify framing,
/// `0x2A9D` & UART ASCII parsing, stability debouncing, and tare (`Phase 108`).
class BleScaleClient {
  BleScaleClient({
    required BleScaleAdapter adapter,
    ScaleReadingStabilizer? stabilizer,
    ScaleStreamFramer? framer,
    AppClock clock = const SystemClock(),
    this.frameFormat = ScaleFrameFormat.autoDetect,
  })  : _adapter = adapter, // ignore: prefer_initializing_formals
        _clock = clock,
        _stabilizer = stabilizer ?? ScaleReadingStabilizer(clock: clock),
        _framer = framer ?? ScaleStreamFramer();

  final BleScaleAdapter _adapter;
  final ScaleReadingStabilizer _stabilizer;
  final ScaleStreamFramer _framer;
  final AppClock _clock;
  ScaleFrameFormat frameFormat;

  final StreamController<ScaleReading> _readingsController =
      StreamController<ScaleReading>.broadcast();
  final StreamController<ScaleConnectionState> _connectionController =
      StreamController<ScaleConnectionState>.broadcast();

  StreamSubscription<BleScalePacket>? _packetSub;
  ScaleConnectionState _state = ScaleConnectionState.disconnected;
  ScaleDeviceInfo? _connectedDevice;
  bool _disposed = false;

  Stream<ScaleReading> get readings => _readingsController.stream;
  Stream<ScaleConnectionState> get connectionStates =>
      _connectionController.stream;
  ScaleConnectionState get currentState => _state;
  ScaleDeviceInfo? get connectedDevice => _connectedDevice;
  int get softwareTareGrams => _stabilizer.softwareTareGrams;

  Future<BluetoothPermissionState> checkPermissions() =>
      _adapter.checkPermissions();

  Future<BluetoothPermissionState> ensurePermissions() async {
    final current = await _adapter.checkPermissions();
    if (current == BluetoothPermissionState.granted) {
      return current;
    }
    return _adapter.requestPermissions();
  }

  Future<List<ScaleDeviceInfo>> scanDevices({
    Duration timeout = const Duration(seconds: 5),
  }) async {
    _emitState(ScaleConnectionState.scanning);
    try {
      final devices = await _adapter.scanDevices(timeout: timeout);
      if (_state == ScaleConnectionState.scanning) {
        _emitState(ScaleConnectionState.disconnected);
      }
      return devices;
    } catch (_) {
      _emitState(ScaleConnectionState.error);
      rethrow;
    }
  }

  Future<void> connect(ScaleDeviceInfo device) async {
    if (_disposed) {
      throw const PeripheralFailure('BLE scale client has been disposed.');
    }
    await disconnect();
    frameFormat = device.frameFormat;
    _framer.reset();
    _stabilizer.resetStabilityWindow();
    _emitState(ScaleConnectionState.connecting);

    try {
      _packetSub = _adapter.packets.listen(
        _handlePacket,
        onError: (Object error) {
          _emitState(ScaleConnectionState.error);
        },
        onDone: () {
          if (_state == ScaleConnectionState.connected) {
            _emitState(ScaleConnectionState.disconnected);
          }
        },
      );
      await _adapter.connect(
        device.id,
        preferredServiceUuid: device.serviceUuid,
      );
      _connectedDevice = device;
      _emitState(ScaleConnectionState.connected);
    } catch (error) {
      await _packetSub?.cancel();
      _packetSub = null;
      _connectedDevice = null;
      _emitState(ScaleConnectionState.error);
      if (error is PeripheralFailure) rethrow;
      throw PeripheralFailure(
        'Failed to connect to BLE scale ${device.name}.',
        cause: error,
      );
    }
  }

  Future<void> disconnect() async {
    await _packetSub?.cancel();
    _packetSub = null;
    _connectedDevice = null;
    _framer.reset();
    _stabilizer.clearSoftwareTare();
    await _adapter.disconnect();
    _emitState(ScaleConnectionState.disconnected);
  }

  /// Sends hardware tare (`T\r\n`) when connected to a UART BLE bridge, or
  /// applies software tare fallback for read-only `0x2A9D` scales.
  Future<void> tare({bool preferHardware = true}) async {
    if (_state != ScaleConnectionState.connected) {
      _stabilizer.captureSoftwareTare();
      return;
    }
    final isGattStandard = _connectedDevice?.serviceUuid?.toLowerCase() ==
        BleScaleProfiles.weightScaleServiceUuid;
    if (preferHardware && !isGattStandard) {
      try {
        await _adapter.writeCommand(ScaleCommands.tareBytes());
        _stabilizer.clearSoftwareTare();
        return;
      } on PeripheralFailure {
        // Fall through to software tare if write characteristic is absent.
      }
    }
    _stabilizer.captureSoftwareTare();
  }

  void clearSoftwareTare() {
    _stabilizer.clearSoftwareTare();
  }

  void _handlePacket(BleScalePacket packet) {
    if (_disposed) return;
    if (packet.disconnected) {
      _connectedDevice = null;
      _emitState(
        packet.errorMessage != null
            ? ScaleConnectionState.error
            : ScaleConnectionState.disconnected,
      );
      return;
    }
    if (packet.bytes.isEmpty) return;

    final charUuid = packet.characteristicUuid?.toLowerCase();
    if (charUuid == BleScaleProfiles.weightMeasurementCharUuid ||
        frameFormat == ScaleFrameFormat.bleWeightGatt) {
      final reading = ScaleFrameParser.parseBleWeightMeasurement(
        packet.bytes,
        clock: _clock,
      );
      if (reading != null && !_readingsController.isClosed) {
        _readingsController.add(_stabilizer.process(reading));
      }
      return;
    }

    final frames = _framer.addBytes(packet.bytes);
    for (final frame in frames) {
      final parsed = ScaleFrameParser.parseAscii(
        frame,
        format: frameFormat,
        clock: _clock,
      );
      if (parsed != null && !_readingsController.isClosed) {
        _readingsController.add(_stabilizer.process(parsed));
      }
    }
  }

  void _emitState(ScaleConnectionState next) {
    _state = next;
    if (!_connectionController.isClosed) {
      _connectionController.add(next);
    }
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await disconnect();
    await _readingsController.close();
    await _connectionController.close();
  }
}
