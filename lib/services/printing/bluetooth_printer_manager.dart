// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/services/printing/a4_label_pdf_service.dart';
import 'package:billbench/services/printing/label_printer_service.dart';
import 'package:billbench/services/printing/printer_config_store.dart';
import 'package:billbench/services/printing/thermal_printer_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Android runtime Bluetooth permission & adapter readiness state (`F6`).
enum BluetoothPermissionState {
  unknown,
  granted,
  denied,
  permanentlyDenied,
  bluetoothOff,
}

/// Discovered or bonded Bluetooth thermal printer entry.
class BluetoothPrinterDevice {
  const BluetoothPrinterDevice({
    required this.address,
    required this.name,
    this.isBonded = false,
  });

  final String address;
  final String name;
  final bool isBonded;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is BluetoothPrinterDevice &&
          other.address == address &&
          other.name == name &&
          other.isBonded == isBonded;

  @override
  int get hashCode => Object.hash(address, name, isBonded);
}

/// Hardware abstraction over Android Bluetooth runtime permissions
/// (`BLUETOOTH_SCAN`, `BLUETOOTH_CONNECT`), device discovery, and byte socket I/O.
abstract interface class BluetoothPrinterDiscoveryAdapter {
  Future<BluetoothPermissionState> checkPermissions();

  Future<BluetoothPermissionState> requestPermissions();

  Future<List<BluetoothPrinterDevice>> scanDevices();

  BluetoothThermalTransport buildTransport(PrinterConfig config);
}

/// Default method-channel-backed adapter gracefully degrading when native
/// Bluetooth printer bindings are unavailable (e.g., desktop/emulator builds).
class MethodChannelBluetoothDiscoveryAdapter
    implements BluetoothPrinterDiscoveryAdapter {
  const MethodChannelBluetoothDiscoveryAdapter([
    this._channel = const MethodChannel('billbench/bluetooth_printer'),
  ]);

  final MethodChannel _channel;

  @override
  Future<BluetoothPermissionState> checkPermissions() async {
    try {
      final raw = await _channel.invokeMethod<String>('checkPermissions');
      return _parsePermissionState(raw);
    } on MissingPluginException {
      return BluetoothPermissionState.denied;
    } on PlatformException {
      return BluetoothPermissionState.denied;
    }
  }

  @override
  Future<BluetoothPermissionState> requestPermissions() async {
    try {
      final raw = await _channel.invokeMethod<String>('requestPermissions');
      return _parsePermissionState(raw);
    } on MissingPluginException {
      return BluetoothPermissionState.denied;
    } on PlatformException {
      return BluetoothPermissionState.denied;
    }
  }

  @override
  Future<List<BluetoothPrinterDevice>> scanDevices() async {
    try {
      final rawList = await _channel.invokeListMethod<Map<Object?, Object?>>(
        'scanDevices',
      );
      if (rawList == null) return const <BluetoothPrinterDevice>[];
      return rawList
          .map(
            (Map<Object?, Object?> item) => BluetoothPrinterDevice(
              address: (item['address'] as String?) ?? '',
              name: (item['name'] as String?) ?? 'Thermal Printer',
              isBonded: (item['isBonded'] as bool?) ?? false,
            ),
          )
          .where((BluetoothPrinterDevice d) => d.address.trim().isNotEmpty)
          .toList(growable: false);
    } on MissingPluginException {
      return const <BluetoothPrinterDevice>[];
    } on PlatformException catch (error) {
      throw PeripheralFailure(
        error.message ?? 'Unable to scan Bluetooth printers.',
        cause: error,
      );
    }
  }

  @override
  BluetoothThermalTransport buildTransport(PrinterConfig config) {
    if (!config.usesThermalPrinter) {
      return const UnconfiguredBluetoothTransport();
    }
    return _MethodChannelBluetoothTransport(
      _channel,
      config.deviceAddress!,
    );
  }

  static BluetoothPermissionState _parsePermissionState(String? raw) {
    return switch (raw) {
      'granted' => BluetoothPermissionState.granted,
      'permanentlyDenied' => BluetoothPermissionState.permanentlyDenied,
      'bluetoothOff' => BluetoothPermissionState.bluetoothOff,
      'denied' => BluetoothPermissionState.denied,
      _ => BluetoothPermissionState.unknown,
    };
  }
}

class _MethodChannelBluetoothTransport implements BluetoothThermalTransport {
  const _MethodChannelBluetoothTransport(
    this._channel,
    this.deviceAddress,
  );

  final MethodChannel _channel;
  final String deviceAddress;

  @override
  bool get isConfigured => deviceAddress.trim().isNotEmpty;

  @override
  Future<void> sendBytes(
    Uint8List bytes, {
    Duration timeout = const Duration(seconds: 5),
  }) async {
    try {
      await _channel
          .invokeMethod<void>(
            'sendBytes',
            <String, Object?>{
              'address': deviceAddress,
              'bytes': bytes,
            },
          )
          .timeout(timeout);
    } on TimeoutException {
      rethrow;
    } on MissingPluginException catch (error) {
      throw PeripheralFailure(
        'Bluetooth transport not available on this device.',
        cause: error,
      );
    } on PlatformException catch (error) {
      throw PeripheralFailure(
        error.message ?? 'Bluetooth write failed.',
        cause: error,
      );
    }
  }
}

/// Shared injectable Bluetooth discovery adapter provider (`F6`).
final bluetoothDiscoveryAdapterProvider =
    Provider<BluetoothPrinterDiscoveryAdapter>(
  (Ref ref) => const MethodChannelBluetoothDiscoveryAdapter(),
);

/// Shared Riverpod clock seam reused when recording printer config timestamps.
final printerClockProvider = Provider<AppClock>((Ref ref) => SystemClock());

/// Reactive state exposed by [PrinterSettingsNotifier].
class PrinterSettingsState {
  const PrinterSettingsState({
    required this.config,
    this.permissionState = BluetoothPermissionState.unknown,
    this.devices = const <BluetoothPrinterDevice>[],
    this.isLoading = false,
    this.isScanning = false,
    this.isPrintingTest = false,
    this.errorMessage,
    this.statusMessage,
    this.lastTestResult,
  });

  final PrinterConfig config;
  final BluetoothPermissionState permissionState;
  final List<BluetoothPrinterDevice> devices;
  final bool isLoading;
  final bool isScanning;
  final bool isPrintingTest;
  final String? errorMessage;
  final String? statusMessage;
  final PrintExecutionResult? lastTestResult;

  PrinterSettingsState copyWith({
    PrinterConfig? config,
    BluetoothPermissionState? permissionState,
    List<BluetoothPrinterDevice>? devices,
    bool? isLoading,
    bool? isScanning,
    bool? isPrintingTest,
    Object? errorMessage = _sentinel,
    Object? statusMessage = _sentinel,
    Object? lastTestResult = _sentinel,
  }) {
    return PrinterSettingsState(
      config: config ?? this.config,
      permissionState: permissionState ?? this.permissionState,
      devices: devices ?? this.devices,
      isLoading: isLoading ?? this.isLoading,
      isScanning: isScanning ?? this.isScanning,
      isPrintingTest: isPrintingTest ?? this.isPrintingTest,
      errorMessage: errorMessage == _sentinel
          ? this.errorMessage
          : errorMessage as String?,
      statusMessage: statusMessage == _sentinel
          ? this.statusMessage
          : statusMessage as String?,
      lastTestResult: lastTestResult == _sentinel
          ? this.lastTestResult
          : lastTestResult as PrintExecutionResult?,
    );
  }

  static const Object _sentinel = Object();
}

/// Coordinates runtime Bluetooth permissions, printer discovery, persistence,
/// and `50 × 25 mm` test label execution (`F5`, `F6`).
class PrinterSettingsNotifier extends Notifier<PrinterSettingsState> {
  @override
  PrinterSettingsState build() {
    unawaited(Future<void>.microtask(_initialize));
    return PrinterSettingsState(
      config: PrinterConfig.a4PdfDefault(),
      isLoading: true,
    );
  }

  PrinterConfigStore get _store => ref.read(printerConfigStoreProvider);
  BluetoothPrinterDiscoveryAdapter get _adapter =>
      ref.read(bluetoothDiscoveryAdapterProvider);
  AppClock get _clock => ref.read(printerClockProvider);

  Future<void> _initialize() async {
    await refresh();
  }

  /// Loads saved printer config and refreshes Bluetooth permission status.
  Future<void> refresh() async {
    state = state.copyWith(isLoading: true, errorMessage: null);

    PrinterConfig loaded = PrinterConfig.a4PdfDefault(updatedAt: _clock.now());
    String? recoveryMessage;
    try {
      loaded = await _store.load();
    } on AppFailure catch (error) {
      recoveryMessage =
          '${error.message} Reverted to A4 PDF Only fallback mode.';
    }
    if (!ref.mounted) return;

    final permission = await _adapter.checkPermissions();
    if (!ref.mounted) return;
    state = state.copyWith(
      config: loaded,
      permissionState: permission,
      isLoading: false,
      errorMessage: recoveryMessage,
    );
  }

  /// Requests Android `BLUETOOTH_SCAN` & `BLUETOOTH_CONNECT` runtime access.
  Future<void> requestPermissions() async {
    state = state.copyWith(errorMessage: null, statusMessage: null);
    final permission = await _adapter.requestPermissions();
    if (!ref.mounted) return;
    state = state.copyWith(permissionState: permission);

    if (permission == BluetoothPermissionState.granted) {
      await scanDevices();
    } else if (permission == BluetoothPermissionState.bluetoothOff) {
      state = state.copyWith(
        errorMessage:
            'Bluetooth is turned off. Turn it on or use A4 PDF Only.',
      );
    } else {
      state = state.copyWith(
        errorMessage:
            'Bluetooth access was denied. Grant Nearby Devices permission or keep A4 PDF Only.',
      );
    }
  }

  /// Scans for nearby or paired Bluetooth thermal printers when permitted.
  Future<void> scanDevices() async {
    state = state.copyWith(
      isScanning: true,
      errorMessage: null,
      statusMessage: null,
    );

    try {
      final currentPermission = await _adapter.checkPermissions();
      if (!ref.mounted) return;
      if (currentPermission != BluetoothPermissionState.granted) {
        state = state.copyWith(
          permissionState: currentPermission,
          isScanning: false,
          errorMessage: _permissionGuidanceMessage(currentPermission),
        );
        return;
      }

      final found = await _adapter.scanDevices();
      if (!ref.mounted) return;
      state = state.copyWith(
        permissionState: currentPermission,
        devices: found,
        isScanning: false,
        statusMessage: found.isEmpty
            ? 'No Bluetooth thermal printers found nearby.'
            : 'Found ${found.length} Bluetooth printer${found.length == 1 ? '' : 's'}.',
      );
    } on AppFailure catch (error) {
      if (!ref.mounted) return;
      state = state.copyWith(
        isScanning: false,
        errorMessage: error.message,
      );
    }
  }

  /// Pairs and persists [device] as the active `50 × 25 mm` thermal printer.
  Future<void> selectPrinter(BluetoothPrinterDevice device) async {
    final updated = state.config.copyWith(
      preference: PrinterOutputPreference.bluetoothThermal50x25,
      deviceAddress: device.address.trim(),
      deviceName: device.name.trim().isEmpty ? device.address : device.name.trim(),
      updatedAt: _clock.now(),
    );
    await _persistConfig(
      updated,
      successMessage: 'Saved ${updated.displayDeviceName} for 50×25 mm labels.',
    );
  }

  /// Switches the thermal command language (`TSPL` or `ESC/POS`) and saves it.
  Future<void> setProtocol(ThermalProtocol protocol) async {
    if (state.config.protocol == protocol) return;
    final updated = state.config.copyWith(
      protocol: protocol,
      updatedAt: _clock.now(),
    );
    await _persistConfig(
      updated,
      successMessage:
          'Switched protocol to ${protocol == ThermalProtocol.tspl ? 'TSPL' : 'ESC/POS'}.',
    );
  }

  /// Enforces `A4 PDF Only` mode (`F5`) so no Bluetooth thermal calls occur.
  Future<void> useA4PdfOnly() async {
    final updated = state.config.copyWith(
      preference: PrinterOutputPreference.a4PdfOnly,
      updatedAt: _clock.now(),
    );
    await _persistConfig(
      updated,
      successMessage: 'Switched to A4 PDF Only mode.',
    );
  }

  /// Prints a sample `50 × 25 mm` test sticker, falling back to A4 PDF if offline.
  Future<void> printTestLabel({String shopName = 'BillBench Shop'}) async {
    state = state.copyWith(
      isPrintingTest: true,
      errorMessage: null,
      statusMessage: null,
    );

    final sample = A4LabelPdfItem(
      shopName: shopName.trim().isEmpty ? 'BillBench Shop' : shopName.trim(),
      productName: 'Sugar Test Pack',
      localName: 'चीनी',
      unit: ProductUnit.kg,
      unitPricePaise: 4400,
      qty: 455,
      pricePaise: 2000,
      packedAt: _clock.now(),
      code: 'SL0001',
    );

    try {
      final printerService = ThermalPrinterService(
        transport: _adapter.buildTransport(state.config),
        protocol: state.config.protocol,
        a4PdfService: ref.read(a4LabelPdfServiceProvider),
        pdfPrintCallback: ref.read(a4PdfPrintProvider),
      );
      final result = await printerService.printLabels(<A4LabelPdfItem>[sample]);
      if (!ref.mounted) return;
      state = state.copyWith(
        isPrintingTest: false,
        lastTestResult: result,
        statusMessage: result.usedPdfFallback
            ? (result.fallbackReason ??
                'Printer offline; sent 50×25 mm test label to A4 PDF fallback.')
            : 'Printed 50×25 mm test label on ${state.config.displayDeviceName}.',
      );
    } on AppFailure catch (error) {
      if (!ref.mounted) return;
      state = state.copyWith(
        isPrintingTest: false,
        errorMessage: error.message,
      );
    } catch (error) {
      if (!ref.mounted) return;
      state = state.copyWith(
        isPrintingTest: false,
        errorMessage: 'Unable to print test label: $error',
      );
    }
  }

  Future<void> _persistConfig(
    PrinterConfig updated, {
    required String successMessage,
  }) async {
    state = state.copyWith(errorMessage: null, statusMessage: null);
    try {
      await _store.save(updated);
      if (!ref.mounted) return;
      state = state.copyWith(
        config: updated,
        statusMessage: successMessage,
      );
    } on AppFailure catch (error) {
      if (!ref.mounted) return;
      state = state.copyWith(errorMessage: error.message);
    }
  }

  static String _permissionGuidanceMessage(BluetoothPermissionState state) {
    return switch (state) {
      BluetoothPermissionState.permanentlyDenied =>
        'Bluetooth permission is permanently denied. Enable Nearby Devices in Android App Settings or use A4 PDF Only.',
      BluetoothPermissionState.bluetoothOff =>
        'Bluetooth is off. Enable Bluetooth on this phone to scan nearby printers.',
      _ =>
        'Grant Bluetooth permission to scan and pair nearby 50×25 mm printers.',
    };
  }
}

/// Reactive provider managing printer discovery, config persistence, and test printing.
final printerSettingsProvider =
    NotifierProvider<PrinterSettingsNotifier, PrinterSettingsState>(
  PrinterSettingsNotifier.new,
);
