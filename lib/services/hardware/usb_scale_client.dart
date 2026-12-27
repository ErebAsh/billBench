// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/services/hardware/scale_protocol.dart';
import 'package:billbench/services/hardware/virtual_peripherals.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// USB-to-Serial bridge chip family detected from USB VID/PID (`Phase 108`).
enum UsbSerialDriverFamily {
  cdcAcm('CDC-ACM'),
  cp210x('Silicon Labs CP210x'),
  ch340('WCH CH340/CH341'),
  ftdi('FTDI FT232'),
  pl2303('Prolific PL2303'),
  unknown('Generic USB Serial');

  const UsbSerialDriverFamily(this.label);

  final String label;

  /// Resolves common USB-to-UART vendor/product IDs used in Indian weighing scales.
  static UsbSerialDriverFamily fromVidPid(int? vendorId, int? productId) {
    return switch (vendorId) {
      0x10C4 => UsbSerialDriverFamily.cp210x,
      0x1A86 => UsbSerialDriverFamily.ch340,
      0x0403 => UsbSerialDriverFamily.ftdi,
      0x067B => UsbSerialDriverFamily.pl2303,
      _ => UsbSerialDriverFamily.cdcAcm,
    };
  }
}

/// Serial framing event emitted by [UsbScaleAdapter].
class UsbSerialPacket {
  const UsbSerialPacket({
    required this.bytes,
    this.detached = false,
    this.errorMessage,
  });

  final Uint8List bytes;
  final bool detached;
  final String? errorMessage;
}

/// Hardware abstraction over Android USB Host OTG serial ports (`Phase 108`).
abstract interface class UsbScaleAdapter {
  Future<List<ScaleDeviceInfo>> listDevices();

  Future<bool> hasPermission(String deviceId);

  Future<bool> requestPermission(String deviceId);

  Future<void> open(
    String deviceId, {
    int baudRate = 9600,
    int dataBits = 8,
    int stopBits = 1,
    int parity = 0,
  });

  Future<void> close();

  Future<void> writeBytes(Uint8List bytes);

  Stream<UsbSerialPacket> get packets;
}

/// MethodChannel + EventChannel adapter talking to `ScaleBridge.kt`.
class MethodChannelUsbScaleAdapter implements UsbScaleAdapter {
  MethodChannelUsbScaleAdapter({
    MethodChannel methodChannel = const MethodChannel('billbench/usb_scale'),
    EventChannel eventChannel =
        const EventChannel('billbench/usb_scale_stream'),
  })  : _methodChannel = methodChannel, // ignore: prefer_initializing_formals
        _eventChannel = eventChannel; // ignore: prefer_initializing_formals

  final MethodChannel _methodChannel;
  final EventChannel _eventChannel;
  Stream<UsbSerialPacket>? _cachedStream;

  @override
  Future<List<ScaleDeviceInfo>> listDevices() async {
    try {
      final rawList = await _methodChannel.invokeListMethod<Map<Object?, Object?>>(
        'listDevices',
      );
      if (rawList == null) return const <ScaleDeviceInfo>[];
      return rawList
          .map((Map<Object?, Object?> item) {
            final id = (item['deviceId'] as String?) ?? '';
            final vid = item['vendorId'] as int?;
            final pid = item['productId'] as int?;
            final family = UsbSerialDriverFamily.fromVidPid(vid, pid);
            final name = (item['productName'] as String?)?.trim();
            return ScaleDeviceInfo(
              id: id,
              name: (name != null && name.isNotEmpty)
                  ? name
                  : 'USB Scale (${family.label})',
              transportType: ScaleTransportType.usbSerial,
              vendorId: vid,
              productId: pid,
              driverFamily: family.name,
            );
          })
          .where((ScaleDeviceInfo d) => d.id.trim().isNotEmpty)
          .toList(growable: false);
    } on MissingPluginException {
      return const <ScaleDeviceInfo>[];
    } on PlatformException catch (error) {
      throw PeripheralFailure(
        error.message ?? 'Unable to enumerate USB serial scales.',
        cause: error,
      );
    }
  }

  @override
  Future<bool> hasPermission(String deviceId) async {
    try {
      return await _methodChannel.invokeMethod<bool>(
            'hasPermission',
            <String, Object?>{'deviceId': deviceId},
          ) ??
          false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  @override
  Future<bool> requestPermission(String deviceId) async {
    try {
      return await _methodChannel.invokeMethod<bool>(
            'requestPermission',
            <String, Object?>{'deviceId': deviceId},
          ) ??
          false;
    } on MissingPluginException {
      return false;
    } on PlatformException catch (error) {
      throw PeripheralFailure(
        error.message ?? 'USB OTG permission request failed.',
        cause: error,
      );
    }
  }

  @override
  Future<void> open(
    String deviceId, {
    int baudRate = 9600,
    int dataBits = 8,
    int stopBits = 1,
    int parity = 0,
  }) async {
    try {
      await _methodChannel.invokeMethod<void>(
        'open',
        <String, Object?>{
          'deviceId': deviceId,
          'baudRate': baudRate,
          'dataBits': dataBits,
          'stopBits': stopBits,
          'parity': parity,
        },
      );
    } on MissingPluginException catch (error) {
      throw PeripheralFailure(
        'USB-Serial scale support is unavailable on this platform.',
        cause: error,
      );
    } on PlatformException catch (error) {
      throw PeripheralFailure(
        error.message ?? 'Unable to open USB serial scale port.',
        cause: error,
      );
    }
  }

  @override
  Future<void> close() async {
    try {
      await _methodChannel.invokeMethod<void>('close');
    } on MissingPluginException {
      // No-op when channel is unregistered.
    } on PlatformException {
      // Ignore teardown errors.
    }
  }

  @override
  Future<void> writeBytes(Uint8List bytes) async {
    try {
      await _methodChannel.invokeMethod<void>(
        'writeBytes',
        <String, Object?>{'bytes': bytes},
      );
    } on MissingPluginException catch (error) {
      throw PeripheralFailure(
        'USB-Serial write unavailable on this platform.',
        cause: error,
      );
    } on PlatformException catch (error) {
      throw PeripheralFailure(
        error.message ?? 'Failed writing command to USB scale.',
        cause: error,
      );
    }
  }

  @override
  Stream<UsbSerialPacket> get packets {
    _cachedStream ??= _eventChannel.receiveBroadcastStream().map((dynamic event) {
      if (event is Map<Object?, Object?>) {
        final type = event['event'] as String?;
        if (type == 'detached') {
          return UsbSerialPacket(
            bytes: Uint8List(0),
            detached: true,
            errorMessage: event['error'] as String?,
          );
        }
        final rawBytes = event['bytes'];
        final bytes = rawBytes is Uint8List
            ? rawBytes
            : rawBytes is List<int>
                ? Uint8List.fromList(rawBytes)
                : Uint8List(0);
        return UsbSerialPacket(bytes: bytes);
      }
      return UsbSerialPacket(bytes: Uint8List(0));
    });
    return _cachedStream!;
  }
}

/// Shared Riverpod provider for the USB-Serial scale adapter (`Phase 108`, `Phase 112`).
final usbScaleAdapterProvider = Provider<UsbScaleAdapter>((Ref ref) {
  final simEnabled = ref.watch(
    simulatorModeProvider.select((SimulatorModeState s) => s.enabled),
  );
  if (simEnabled) {
    return ref.watch(virtualPeripheralsProvider).usbScale;
  }
  return MethodChannelUsbScaleAdapter();
});

/// Reactive USB-OTG RS-232 digital weighing scale client (`Phase 108`).
class UsbScaleClient {
  UsbScaleClient({
    required UsbScaleAdapter adapter,
    ScaleReadingStabilizer? stabilizer,
    ScaleStreamFramer? framer,
    AppClock clock = const SystemClock(),
    this.frameFormat = ScaleFrameFormat.autoDetect,
  })  : _adapter = adapter, // ignore: prefer_initializing_formals
        _clock = clock,
        _stabilizer = stabilizer ?? ScaleReadingStabilizer(clock: clock),
        _framer = framer ?? ScaleStreamFramer();

  final UsbScaleAdapter _adapter;
  final ScaleReadingStabilizer _stabilizer;
  final ScaleStreamFramer _framer;
  final AppClock _clock;
  ScaleFrameFormat frameFormat;

  final StreamController<ScaleReading> _readingsController =
      StreamController<ScaleReading>.broadcast();
  final StreamController<ScaleConnectionState> _connectionController =
      StreamController<ScaleConnectionState>.broadcast();

  StreamSubscription<UsbSerialPacket>? _packetSub;
  ScaleConnectionState _state = ScaleConnectionState.disconnected;
  ScaleDeviceInfo? _connectedDevice;
  bool _disposed = false;

  Stream<ScaleReading> get readings => _readingsController.stream;
  Stream<ScaleConnectionState> get connectionStates =>
      _connectionController.stream;
  ScaleConnectionState get currentState => _state;
  ScaleDeviceInfo? get connectedDevice => _connectedDevice;
  int get softwareTareGrams => _stabilizer.softwareTareGrams;

  Future<List<ScaleDeviceInfo>> scanDevices() => _adapter.listDevices();

  Future<void> connect(
    ScaleDeviceInfo device, {
    int? baudRateOverride,
  }) async {
    if (_disposed) {
      throw const PeripheralFailure('USB scale client has been disposed.');
    }
    await disconnect();
    frameFormat = device.frameFormat;
    _framer.reset();
    _stabilizer.resetStabilityWindow();
    _emitState(ScaleConnectionState.connecting);

    try {
      final permitted = await _adapter.hasPermission(device.id) ||
          await _adapter.requestPermission(device.id);
      if (!permitted) {
        _emitState(ScaleConnectionState.error);
        throw const PeripheralFailure(
          'USB OTG permission was denied for the weighing scale.',
        );
      }

      _packetSub = _adapter.packets.listen(
        _handlePacket,
        onError: (Object _) {
          _emitState(ScaleConnectionState.error);
        },
        onDone: () {
          if (_state == ScaleConnectionState.connected) {
            _emitState(ScaleConnectionState.disconnected);
          }
        },
      );

      final effectiveBaud = baudRateOverride ?? device.baudRate;
      await _adapter.open(device.id, baudRate: effectiveBaud);
      _connectedDevice = device.copyWith(baudRate: effectiveBaud);
      _emitState(ScaleConnectionState.connected);
    } catch (error) {
      await _packetSub?.cancel();
      _packetSub = null;
      _connectedDevice = null;
      _emitState(ScaleConnectionState.error);
      if (error is PeripheralFailure) rethrow;
      throw PeripheralFailure(
        'Failed to open USB scale ${device.name}.',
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
    await _adapter.close();
    _emitState(ScaleConnectionState.disconnected);
  }

  Future<void> pollWeight() async {
    if (_state != ScaleConnectionState.connected) {
      throw const PeripheralFailure('USB scale is not connected.');
    }
    await _adapter.writeBytes(ScaleCommands.pollWeightBytes());
  }

  Future<void> zero() async {
    if (_state != ScaleConnectionState.connected) {
      throw const PeripheralFailure('USB scale is not connected.');
    }
    await _adapter.writeBytes(ScaleCommands.zeroBytes());
  }

  Future<void> tare({bool preferHardware = true}) async {
    if (_state == ScaleConnectionState.connected && preferHardware) {
      try {
        await _adapter.writeBytes(ScaleCommands.tareBytes());
        _stabilizer.clearSoftwareTare();
        return;
      } on PeripheralFailure {
        // Fallback to software tare if serial TX is unwired (RX-only cable).
      }
    }
    _stabilizer.captureSoftwareTare();
  }

  void clearSoftwareTare() {
    _stabilizer.clearSoftwareTare();
  }

  void _handlePacket(UsbSerialPacket packet) {
    if (_disposed) return;
    if (packet.detached) {
      _connectedDevice = null;
      _emitState(
        packet.errorMessage != null
            ? ScaleConnectionState.error
            : ScaleConnectionState.disconnected,
      );
      return;
    }
    if (packet.bytes.isEmpty) return;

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
