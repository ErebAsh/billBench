// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/services/hardware/ble_scale_client.dart';
import 'package:billbench/services/hardware/scale_config_store.dart';
import 'package:billbench/services/hardware/scale_protocol.dart';
import 'package:billbench/services/hardware/usb_scale_client.dart';
import 'package:billbench/services/printing/bluetooth_printer_manager.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Shared clock seam for weighing scale readings & config timestamps.
final scaleClockProvider = Provider<AppClock>((Ref ref) => SystemClock());

/// Unified Riverpod provider managing BLE & USB-Serial digital scale state (`Phase 108`).
final scaleManagerProvider = NotifierProvider<ScaleNotifier, ScaleState>(
  ScaleNotifier.new,
);

/// Immutable state exposed to Billing (`Phase 109`) and Diagnostics (`Phase 112`).
class ScaleState {
  const ScaleState({
    required this.config,
    this.connectionState = ScaleConnectionState.disconnected,
    this.permissionState = BluetoothPermissionState.unknown,
    this.activeDevice,
    this.latestReading,
    this.lastStableReading,
    this.discoveredDevices = const <ScaleDeviceInfo>[],
    this.isScanning = false,
    this.errorMessage,
    this.softwareTareGrams = 0,
  });

  final ScaleConfig config;
  final ScaleConnectionState connectionState;
  final BluetoothPermissionState permissionState;
  final ScaleDeviceInfo? activeDevice;
  final ScaleReading? latestReading;
  final ScaleReading? lastStableReading;
  final List<ScaleDeviceInfo> discoveredDevices;
  final bool isScanning;
  final String? errorMessage;
  final int softwareTareGrams;

  bool get isConnected => connectionState == ScaleConnectionState.connected;

  /// Positive stabilized grams ready for one-tap cart/label capture (`Phase 109`).
  int? get capturableGrams {
    final reading = latestReading;
    if (!isConnected || reading == null || !reading.isCapturable) {
      return null;
    }
    return reading.grams;
  }

  ScaleState copyWith({
    ScaleConfig? config,
    ScaleConnectionState? connectionState,
    BluetoothPermissionState? permissionState,
    Object? activeDevice = _sentinel,
    Object? latestReading = _sentinel,
    Object? lastStableReading = _sentinel,
    List<ScaleDeviceInfo>? discoveredDevices,
    bool? isScanning,
    Object? errorMessage = _sentinel,
    int? softwareTareGrams,
  }) {
    return ScaleState(
      config: config ?? this.config,
      connectionState: connectionState ?? this.connectionState,
      permissionState: permissionState ?? this.permissionState,
      activeDevice: identical(activeDevice, _sentinel)
          ? this.activeDevice
          : activeDevice as ScaleDeviceInfo?,
      latestReading: identical(latestReading, _sentinel)
          ? this.latestReading
          : latestReading as ScaleReading?,
      lastStableReading: identical(lastStableReading, _sentinel)
          ? this.lastStableReading
          : lastStableReading as ScaleReading?,
      discoveredDevices: discoveredDevices ?? this.discoveredDevices,
      isScanning: isScanning ?? this.isScanning,
      errorMessage: identical(errorMessage, _sentinel)
          ? this.errorMessage
          : errorMessage as String?,
      softwareTareGrams: softwareTareGrams ?? this.softwareTareGrams,
    );
  }
}

const Object _sentinel = Object();

/// Unified orchestrator across [BleScaleClient] and [UsbScaleClient] (`Phase 108`).
class ScaleNotifier extends Notifier<ScaleState> {
  late ScaleConfigStore _configStore;
  late AppClock _clock;
  late BleScaleClient _bleClient;
  late UsbScaleClient _usbClient;

  final StreamController<ScaleReading> _readingsController =
      StreamController<ScaleReading>.broadcast();

  StreamSubscription<ScaleReading>? _bleReadingSub;
  StreamSubscription<ScaleConnectionState>? _bleStateSub;
  StreamSubscription<ScaleReading>? _usbReadingSub;
  StreamSubscription<ScaleConnectionState>? _usbStateSub;
  bool _userMutatedConfig = false;

  Stream<ScaleReading> get readings => _readingsController.stream;

  @override
  ScaleState build() {
    _configStore = ref.read(scaleConfigStoreProvider);
    _clock = ref.read(scaleClockProvider);
    _userMutatedConfig = false;

    final bleAdapter = ref.watch(bleScaleAdapterProvider);
    final usbAdapter = ref.watch(usbScaleAdapterProvider);

    _bleClient = BleScaleClient(adapter: bleAdapter, clock: _clock);
    _usbClient = UsbScaleClient(adapter: usbAdapter, clock: _clock);

    _attachClientStreams();

    ref.onDispose(() {
      unawaited(_disposeClients());
    });

    unawaited(Future<void>.microtask(_loadInitialConfig));
    return ScaleState(config: ScaleConfig.unconfigured(updatedAt: _clock.now()));
  }

  void _attachClientStreams() {
    _bleReadingSub = _bleClient.readings.listen(_onReading);
    _bleStateSub = _bleClient.connectionStates.listen((ScaleConnectionState s) {
      if (!ref.mounted) return;
      if (state.activeDevice?.transportType == ScaleTransportType.bleGatt ||
          s == ScaleConnectionState.scanning) {
        state = state.copyWith(
          connectionState: s,
          softwareTareGrams: _bleClient.softwareTareGrams,
        );
      }
    });

    _usbReadingSub = _usbClient.readings.listen(_onReading);
    _usbStateSub = _usbClient.connectionStates.listen((ScaleConnectionState s) {
      if (!ref.mounted) return;
      if (state.activeDevice?.transportType == ScaleTransportType.usbSerial) {
        state = state.copyWith(
          connectionState: s,
          softwareTareGrams: _usbClient.softwareTareGrams,
        );
      }
    });
  }

  Future<void> _loadInitialConfig() async {
    final loaded = await _configStore.load();
    if (!ref.mounted) return;
    final permission = await _bleClient.checkPermissions();
    if (!ref.mounted) return;
    state = state.copyWith(
      config: _userMutatedConfig ? state.config : loaded,
      permissionState: permission,
    );
  }

  void _onReading(ScaleReading reading) {
    if (!ref.mounted) return;
    if (!_readingsController.isClosed) {
      _readingsController.add(reading);
    }
    state = state.copyWith(
      latestReading: reading,
      lastStableReading: reading.isLockedStable ? reading : state.lastStableReading,
      softwareTareGrams: reading.tareGrams,
      errorMessage: null,
    );
  }

  /// Discovers available BLE and/or USB-Serial scales without raising raw platform errors.
  Future<List<ScaleDeviceInfo>> scanDevices({
    ScaleTransportType? transportFilter,
    Duration bleTimeout = const Duration(seconds: 5),
  }) async {
    if (!ref.mounted) return const <ScaleDeviceInfo>[];
    state = state.copyWith(isScanning: true, errorMessage: null);
    final results = <ScaleDeviceInfo>[];

    try {
      if (transportFilter == null ||
          transportFilter == ScaleTransportType.usbSerial) {
        results.addAll(await _usbClient.scanDevices());
        if (!ref.mounted) return results;
      }
      if (transportFilter == null ||
          transportFilter == ScaleTransportType.bleGatt) {
        final perm = await _bleClient.ensurePermissions();
        if (!ref.mounted) return results;
        state = state.copyWith(permissionState: perm);
        if (perm == BluetoothPermissionState.granted) {
          results.addAll(await _bleClient.scanDevices(timeout: bleTimeout));
          if (!ref.mounted) return results;
        }
      }
      state = state.copyWith(
        discoveredDevices: List<ScaleDeviceInfo>.unmodifiable(results),
        isScanning: false,
      );
      return results;
    } on AppFailure catch (failure) {
      if (ref.mounted) {
        state = state.copyWith(
          isScanning: false,
          errorMessage: failure.message,
        );
      }
      return results;
    }
  }

  /// Connects exclusively to [device] and persists it as the active scale config.
  Future<void> connect(
    ScaleDeviceInfo device, {
    bool persistConfig = true,
  }) async {
    await disconnect();
    if (!ref.mounted) return;
    state = state.copyWith(
      activeDevice: device,
      connectionState: ScaleConnectionState.connecting,
      errorMessage: null,
      latestReading: null,
      lastStableReading: null,
    );

    try {
      switch (device.transportType) {
        case ScaleTransportType.bleGatt:
          await _bleClient.connect(device);
        case ScaleTransportType.usbSerial:
          await _usbClient.connect(device);
        case ScaleTransportType.virtualSimulator:
        case ScaleTransportType.none:
          throw const ValidationFailure(
            'Unsupported direct hardware transport for physical connect.',
          );
      }
      if (!ref.mounted) return;

      final updatedConfig = state.config.copyWith(
        transportType: device.transportType,
        frameFormat: device.frameFormat,
        deviceId: device.id,
        deviceName: device.name,
        serviceUuid: device.serviceUuid,
        baudRate: device.baudRate,
        updatedAt: _clock.now(),
      );
      if (persistConfig) {
        _userMutatedConfig = true;
        await _configStore.save(updatedConfig);
        if (!ref.mounted) return;
      }
      state = state.copyWith(
        config: updatedConfig,
        activeDevice: device,
        connectionState: ScaleConnectionState.connected,
      );
    } on AppFailure catch (failure) {
      if (ref.mounted) {
        state = state.copyWith(
          connectionState: ScaleConnectionState.error,
          errorMessage: failure.message,
        );
      }
    }
  }

  /// Connects using the last saved [ScaleConfig] if configured.
  Future<void> connectSavedScale() async {
    final device = state.config.toDeviceInfo();
    if (device == null) return;
    await connect(device, persistConfig: false);
  }

  Future<void> disconnect() async {
    await _bleClient.disconnect();
    await _usbClient.disconnect();
    if (!ref.mounted) return;
    state = state.copyWith(
      connectionState: ScaleConnectionState.disconnected,
      latestReading: null,
      lastStableReading: null,
    );
  }

  Future<void> tare({bool preferHardware = true}) async {
    final active = state.activeDevice;
    if (active == null) return;
    switch (active.transportType) {
      case ScaleTransportType.bleGatt:
        await _bleClient.tare(preferHardware: preferHardware);
        if (ref.mounted) {
          state = state.copyWith(softwareTareGrams: _bleClient.softwareTareGrams);
        }
      case ScaleTransportType.usbSerial:
        await _usbClient.tare(preferHardware: preferHardware);
        if (ref.mounted) {
          state = state.copyWith(softwareTareGrams: _usbClient.softwareTareGrams);
        }
      case ScaleTransportType.virtualSimulator:
      case ScaleTransportType.none:
        break;
    }
  }

  void clearSoftwareTare() {
    _bleClient.clearSoftwareTare();
    _usbClient.clearSoftwareTare();
    if (ref.mounted) {
      state = state.copyWith(softwareTareGrams: 0);
    }
  }

  Future<void> updateBaudRate(int baudRate) async {
    _userMutatedConfig = true;
    final updated = state.config.copyWith(
      baudRate: baudRate,
      updatedAt: _clock.now(),
    );
    await _configStore.save(updated);
    if (!ref.mounted) return;
    state = state.copyWith(config: updated);
  }

  Future<void> _disposeClients() async {
    await _bleReadingSub?.cancel();
    await _bleStateSub?.cancel();
    await _usbReadingSub?.cancel();
    await _usbStateSub?.cancel();
    await _bleClient.dispose();
    await _usbClient.dispose();
    if (!_readingsController.isClosed) {
      await _readingsController.close();
    }
  }
}
