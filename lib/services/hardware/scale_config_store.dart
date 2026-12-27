// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/services/hardware/scale_protocol.dart';
import 'package:flutter/services.dart' show MissingPluginException;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

typedef ScaleDirectoryProvider = Future<Directory> Function();

/// Shared Riverpod provider for persisted weighing scale configuration (`Phase 108`).
final scaleConfigStoreProvider = Provider<ScaleConfigStore>(
  (Ref ref) => ScaleConfigStore(),
);

/// Immutable local weighing scale settings persisted in `scale_config.json`.
class ScaleConfig {
  const ScaleConfig({
    required this.transportType,
    required this.frameFormat,
    required this.updatedAt,
    this.deviceId,
    this.deviceName,
    this.serviceUuid,
    this.baudRate = defaultBaudRate,
    this.stabilityFrames = defaultStabilityFrames,
    this.jitterToleranceGrams = defaultJitterToleranceGrams,
  });

  factory ScaleConfig.unconfigured({DateTime? updatedAt}) {
    return ScaleConfig(
      transportType: ScaleTransportType.none,
      frameFormat: ScaleFrameFormat.autoDetect,
      updatedAt: (updatedAt ?? DateTime.utc(2026, 1, 1)).toUtc(),
    );
  }

  factory ScaleConfig.fromJson(Map<String, Object?> json) {
    final transportRaw = json['transportType'] as String?;
    final transportType = ScaleTransportType.values
        .where((ScaleTransportType v) => v.name == transportRaw)
        .firstOrNull;
    if (transportType == null) {
      throw StorageFailure('Unknown scale transport "$transportRaw".');
    }

    final formatRaw = json['frameFormat'] as String?;
    final frameFormat = ScaleFrameFormat.values
        .where((ScaleFrameFormat v) => v.name == formatRaw)
        .firstOrNull;
    if (frameFormat == null) {
      throw StorageFailure('Unknown scale frame format "$formatRaw".');
    }

    final updatedAtRaw = json['updatedAt'] as String?;
    final updatedAt =
        updatedAtRaw == null ? null : DateTime.tryParse(updatedAtRaw);
    if (updatedAt == null) {
      throw StorageFailure('Invalid scale updatedAt "$updatedAtRaw".');
    }

    final baudRate = (json['baudRate'] as int?) ?? defaultBaudRate;
    final stabilityFrames =
        (json['stabilityFrames'] as int?) ?? defaultStabilityFrames;
    final jitterToleranceGrams =
        (json['jitterToleranceGrams'] as int?) ?? defaultJitterToleranceGrams;

    final config = ScaleConfig(
      transportType: transportType,
      frameFormat: frameFormat,
      deviceId: json['deviceId'] as String?,
      deviceName: json['deviceName'] as String?,
      serviceUuid: json['serviceUuid'] as String?,
      baudRate: baudRate,
      stabilityFrames: stabilityFrames,
      jitterToleranceGrams: jitterToleranceGrams,
      updatedAt: updatedAt.toUtc(),
    );
    config.validate();
    return config;
  }

  static const int defaultBaudRate = 9600;
  static const int defaultStabilityFrames = 3;
  static const int defaultJitterToleranceGrams = 2;
  static const List<int> supportedBaudRates = <int>[
    2400,
    4800,
    9600,
    19200,
    38400,
    115200,
  ];

  final ScaleTransportType transportType;
  final ScaleFrameFormat frameFormat;
  final String? deviceId;
  final String? deviceName;
  final String? serviceUuid;
  final int baudRate;
  final int stabilityFrames;
  final int jitterToleranceGrams;
  final DateTime updatedAt;

  bool get isConfigured =>
      transportType != ScaleTransportType.none &&
      deviceId != null &&
      deviceId!.trim().isNotEmpty;

  ScaleDeviceInfo? toDeviceInfo() {
    if (!isConfigured) return null;
    return ScaleDeviceInfo(
      id: deviceId!,
      name: (deviceName?.trim().isNotEmpty ?? false)
          ? deviceName!.trim()
          : 'Digital Scale',
      transportType: transportType,
      serviceUuid: serviceUuid,
      baudRate: baudRate,
      frameFormat: frameFormat,
    );
  }

  void validate() {
    if (!supportedBaudRates.contains(baudRate)) {
      throw ValidationFailure('Unsupported serial baud rate: $baudRate.');
    }
    if (stabilityFrames < 1 || stabilityFrames > 10) {
      throw ValidationFailure(
        'Stability frame threshold must be between 1 and 10.',
      );
    }
    if (jitterToleranceGrams < 0 || jitterToleranceGrams > 20) {
      throw ValidationFailure(
        'Jitter tolerance must be between 0 g and 20 g.',
      );
    }
  }

  ScaleConfig copyWith({
    ScaleTransportType? transportType,
    ScaleFrameFormat? frameFormat,
    Object? deviceId = _sentinel,
    Object? deviceName = _sentinel,
    Object? serviceUuid = _sentinel,
    int? baudRate,
    int? stabilityFrames,
    int? jitterToleranceGrams,
    DateTime? updatedAt,
  }) {
    return ScaleConfig(
      transportType: transportType ?? this.transportType,
      frameFormat: frameFormat ?? this.frameFormat,
      deviceId: identical(deviceId, _sentinel) ? this.deviceId : deviceId as String?,
      deviceName:
          identical(deviceName, _sentinel) ? this.deviceName : deviceName as String?,
      serviceUuid: identical(serviceUuid, _sentinel)
          ? this.serviceUuid
          : serviceUuid as String?,
      baudRate: baudRate ?? this.baudRate,
      stabilityFrames: stabilityFrames ?? this.stabilityFrames,
      jitterToleranceGrams: jitterToleranceGrams ?? this.jitterToleranceGrams,
      updatedAt: (updatedAt ?? this.updatedAt).toUtc(),
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'transportType': transportType.name,
        'frameFormat': frameFormat.name,
        if (deviceId != null) 'deviceId': deviceId,
        if (deviceName != null) 'deviceName': deviceName,
        if (serviceUuid != null) 'serviceUuid': serviceUuid,
        'baudRate': baudRate,
        'stabilityFrames': stabilityFrames,
        'jitterToleranceGrams': jitterToleranceGrams,
        'updatedAt': updatedAt.toUtc().toIso8601String(),
      };
}

const Object _sentinel = Object();

/// Persists weighing scale device selection & serial preferences locally.
class ScaleConfigStore {
  ScaleConfigStore({ScaleDirectoryProvider? directoryProvider})
      : _directoryProvider =
            directoryProvider ?? getApplicationDocumentsDirectory;

  static const String fileName = 'scale_config.json';

  final ScaleDirectoryProvider _directoryProvider;

  Future<File> _resolveFile() async {
    final dir = await _directoryProvider();
    if (!dir.existsSync()) {
      await dir.create(recursive: true);
    }
    return File(p.join(dir.path, fileName));
  }

  Future<ScaleConfig> load() async {
    try {
      final file = await _resolveFile();
      if (!file.existsSync()) return ScaleConfig.unconfigured();
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map<dynamic, dynamic>) {
        return ScaleConfig.unconfigured();
      }
      return ScaleConfig.fromJson(Map<String, Object?>.from(decoded));
    } on MissingPluginException {
      return ScaleConfig.unconfigured();
    } on Object {
      return ScaleConfig.unconfigured();
    }
  }

  Future<void> save(ScaleConfig config) async {
    config.validate();
    try {
      final file = await _resolveFile();
      await file.writeAsString(jsonEncode(config.toJson()), flush: true);
    } on MissingPluginException {
      // No-op in tests or environments without path_provider.
    } on Object catch (error) {
      throw StorageFailure('Unable to persist scale settings.', cause: error);
    }
  }

  Future<void> clear() async {
    try {
      final file = await _resolveFile();
      if (file.existsSync()) {
        await file.delete();
      }
    } on MissingPluginException {
      // Ignore in headless unit tests.
    }
  }
}
