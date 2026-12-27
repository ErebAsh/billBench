// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:billbench/core/errors/app_failure.dart';
import 'package:flutter/services.dart' show MissingPluginException;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

typedef PeripheralsDirectoryProvider = Future<Directory> Function();

/// RJ11 cash-drawer kick solenoid pin assignment (`ESC p m t1 t2`) (`Phase 111`).
enum CashDrawerPin {
  pin2(0x00, 'Pin 2 (Standard)'),
  pin5(0x01, 'Pin 5 (Alt)');

  const CashDrawerPin(this.wireCode, this.label);

  final int wireCode;
  final String label;
}

/// Supported 2×20 customer pole display wire protocols (`Phase 111`).
enum PoleDisplayProtocol {
  escPosVfd('ESC/POS VFD'),
  cd5220('CD5220'),
  aedex('AEDEX');

  const PoleDisplayProtocol(this.label);

  final String label;
}

/// Immutable configuration for RJ11 cash drawer & 2×20 pole display (`Phase 111`).
class HardwarePeripheralsConfig {
  const HardwarePeripheralsConfig({
    required this.updatedAt,
    this.autoKickOnCashSale = true,
    this.drawerPin = CashDrawerPin.pin2,
    this.dualPinPulse = false,
    this.pulseOnMs = defaultPulseOnMs,
    this.pulseOffMs = defaultPulseOffMs,
    this.poleDisplayEnabled = false,
    this.poleProtocol = PoleDisplayProtocol.escPosVfd,
    this.poleDeviceId,
    this.poleDeviceName,
    this.poleBaudRate = defaultPoleBaudRate,
    this.poleBrightness = defaultPoleBrightness,
  });

  factory HardwarePeripheralsConfig.defaults({DateTime? updatedAt}) {
    return HardwarePeripheralsConfig(
      updatedAt: (updatedAt ?? DateTime.utc(2026, 1, 1)).toUtc(),
    );
  }

  factory HardwarePeripheralsConfig.fromJson(Map<String, Object?> json) {
    final pinRaw = (json['drawerPin'] as String?) ?? CashDrawerPin.pin2.name;
    final drawerPin = CashDrawerPin.values
        .where((CashDrawerPin p) => p.name == pinRaw)
        .firstOrNull;
    if (drawerPin == null) {
      throw StorageFailure('Unknown cash drawer pin "$pinRaw".');
    }

    final protoRaw =
        (json['poleProtocol'] as String?) ?? PoleDisplayProtocol.escPosVfd.name;
    final poleProtocol = PoleDisplayProtocol.values
        .where((PoleDisplayProtocol p) => p.name == protoRaw)
        .firstOrNull;
    if (poleProtocol == null) {
      throw StorageFailure('Unknown pole display protocol "$protoRaw".');
    }

    final updatedAtRaw = json['updatedAt'] as String?;
    final updatedAt =
        updatedAtRaw == null ? null : DateTime.tryParse(updatedAtRaw);
    if (updatedAt == null) {
      throw StorageFailure('Invalid peripherals updatedAt "$updatedAtRaw".');
    }

    final config = HardwarePeripheralsConfig(
      autoKickOnCashSale: (json['autoKickOnCashSale'] as bool?) ?? true,
      drawerPin: drawerPin,
      dualPinPulse: (json['dualPinPulse'] as bool?) ?? false,
      pulseOnMs: (json['pulseOnMs'] as int?) ?? defaultPulseOnMs,
      pulseOffMs: (json['pulseOffMs'] as int?) ?? defaultPulseOffMs,
      poleDisplayEnabled: (json['poleDisplayEnabled'] as bool?) ?? false,
      poleProtocol: poleProtocol,
      poleDeviceId: json['poleDeviceId'] as String?,
      poleDeviceName: json['poleDeviceName'] as String?,
      poleBaudRate: (json['poleBaudRate'] as int?) ?? defaultPoleBaudRate,
      poleBrightness:
          (json['poleBrightness'] as int?) ?? defaultPoleBrightness,
      updatedAt: updatedAt.toUtc(),
    );
    config.validate();
    return config;
  }

  static const int defaultPulseOnMs = 100;
  static const int defaultPulseOffMs = 200;
  static const int minPulseMs = 2;
  static const int maxPulseMs = 510;
  static const int defaultPoleBaudRate = 9600;
  static const int defaultPoleBrightness = 3;
  static const List<int> supportedBaudRates = <int>[
    2400,
    4800,
    9600,
    19200,
    38400,
    115200,
  ];

  final bool autoKickOnCashSale;
  final CashDrawerPin drawerPin;
  final bool dualPinPulse;
  final int pulseOnMs;
  final int pulseOffMs;
  final bool poleDisplayEnabled;
  final PoleDisplayProtocol poleProtocol;
  final String? poleDeviceId;
  final String? poleDeviceName;
  final int poleBaudRate;
  final int poleBrightness;
  final DateTime updatedAt;

  void validate() {
    if (pulseOnMs < minPulseMs || pulseOnMs > maxPulseMs) {
      throw const ValidationFailure(
        'Cash drawer ON pulse duration must be between 2 ms and 510 ms.',
      );
    }
    if (pulseOffMs < minPulseMs || pulseOffMs > maxPulseMs) {
      throw const ValidationFailure(
        'Cash drawer OFF pulse duration must be between 2 ms and 510 ms.',
      );
    }
    if (!supportedBaudRates.contains(poleBaudRate)) {
      throw ValidationFailure('Unsupported pole display baud rate: $poleBaudRate.');
    }
    if (poleBrightness < 1 || poleBrightness > 4) {
      throw const ValidationFailure(
        'Pole display brightness must be between 1 and 4.',
      );
    }
  }

  HardwarePeripheralsConfig copyWith({
    bool? autoKickOnCashSale,
    CashDrawerPin? drawerPin,
    bool? dualPinPulse,
    int? pulseOnMs,
    int? pulseOffMs,
    bool? poleDisplayEnabled,
    PoleDisplayProtocol? poleProtocol,
    Object? poleDeviceId = _sentinel,
    Object? poleDeviceName = _sentinel,
    int? poleBaudRate,
    int? poleBrightness,
    DateTime? updatedAt,
  }) {
    return HardwarePeripheralsConfig(
      autoKickOnCashSale: autoKickOnCashSale ?? this.autoKickOnCashSale,
      drawerPin: drawerPin ?? this.drawerPin,
      dualPinPulse: dualPinPulse ?? this.dualPinPulse,
      pulseOnMs: pulseOnMs ?? this.pulseOnMs,
      pulseOffMs: pulseOffMs ?? this.pulseOffMs,
      poleDisplayEnabled: poleDisplayEnabled ?? this.poleDisplayEnabled,
      poleProtocol: poleProtocol ?? this.poleProtocol,
      poleDeviceId: identical(poleDeviceId, _sentinel)
          ? this.poleDeviceId
          : poleDeviceId as String?,
      poleDeviceName: identical(poleDeviceName, _sentinel)
          ? this.poleDeviceName
          : poleDeviceName as String?,
      poleBaudRate: poleBaudRate ?? this.poleBaudRate,
      poleBrightness: poleBrightness ?? this.poleBrightness,
      updatedAt: (updatedAt ?? this.updatedAt).toUtc(),
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'autoKickOnCashSale': autoKickOnCashSale,
        'drawerPin': drawerPin.name,
        'dualPinPulse': dualPinPulse,
        'pulseOnMs': pulseOnMs,
        'pulseOffMs': pulseOffMs,
        'poleDisplayEnabled': poleDisplayEnabled,
        'poleProtocol': poleProtocol.name,
        if (poleDeviceId != null) 'poleDeviceId': poleDeviceId,
        if (poleDeviceName != null) 'poleDeviceName': poleDeviceName,
        'poleBaudRate': poleBaudRate,
        'poleBrightness': poleBrightness,
        'updatedAt': updatedAt.toUtc().toIso8601String(),
      };
}

const Object _sentinel = Object();

/// Persistence seam for cash drawer & pole display settings (`Phase 111`).
abstract interface class HardwarePeripheralsConfigStore {
  Future<HardwarePeripheralsConfig> load();
  Future<void> save(HardwarePeripheralsConfig config);
}

/// Offline JSON file-backed [HardwarePeripheralsConfigStore].
class FileHardwarePeripheralsConfigStore
    implements HardwarePeripheralsConfigStore {
  FileHardwarePeripheralsConfigStore({
    PeripheralsDirectoryProvider? directoryProvider,
  }) : _directoryProvider =
            directoryProvider ?? getApplicationDocumentsDirectory;

  static const String fileName = 'hardware_peripherals_config.json';

  final PeripheralsDirectoryProvider _directoryProvider;

  Future<File> _resolveFile() async {
    final dir = await _directoryProvider();
    if (!dir.existsSync()) {
      await dir.create(recursive: true);
    }
    return File(p.join(dir.path, fileName));
  }

  @override
  Future<HardwarePeripheralsConfig> load() async {
    try {
      final file = await _resolveFile();
      if (!file.existsSync()) {
        return HardwarePeripheralsConfig.defaults();
      }
      final raw = jsonDecode(await file.readAsString());
      if (raw is! Map<dynamic, dynamic>) {
        return HardwarePeripheralsConfig.defaults();
      }
      return HardwarePeripheralsConfig.fromJson(
        Map<String, Object?>.from(raw),
      );
    } on MissingPluginException {
      return HardwarePeripheralsConfig.defaults();
    } on Object {
      return HardwarePeripheralsConfig.defaults();
    }
  }

  @override
  Future<void> save(HardwarePeripheralsConfig config) async {
    config.validate();
    try {
      final file = await _resolveFile();
      await file.writeAsString(jsonEncode(config.toJson()), flush: true);
    } on MissingPluginException {
      // No-op in headless widget tests without path_provider.
    } on Object catch (error) {
      throw StorageFailure(
        'Unable to persist hardware peripherals configuration.',
        cause: error,
      );
    }
  }
}

/// In-memory [HardwarePeripheralsConfigStore] for deterministic unit/widget tests.
class InMemoryHardwarePeripheralsConfigStore
    implements HardwarePeripheralsConfigStore {
  InMemoryHardwarePeripheralsConfigStore([HardwarePeripheralsConfig? initial])
      : _config = initial ?? HardwarePeripheralsConfig.defaults();

  HardwarePeripheralsConfig _config;

  @override
  Future<HardwarePeripheralsConfig> load() async => _config;

  @override
  Future<void> save(HardwarePeripheralsConfig config) async {
    config.validate();
    _config = config;
  }
}

/// Shared Riverpod store provider for hardware peripherals config (`Phase 111`).
final hardwarePeripheralsConfigStoreProvider =
    Provider<HardwarePeripheralsConfigStore>(
  (Ref ref) => FileHardwarePeripheralsConfigStore(),
);
