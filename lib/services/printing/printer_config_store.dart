// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/services/printing/label_printer_service.dart';
import 'package:flutter/services.dart' show MissingPluginException;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

typedef PrinterDirectoryProvider = Future<Directory> Function();

/// Shared Riverpod provider for persisting local thermal/PDF printer config.
final printerConfigStoreProvider = Provider<PrinterConfigStore>(
  (Ref ref) => PrinterConfigStore(),
);

/// Active output mode persisted in local printer settings (`F5`, `F6`).
enum PrinterOutputPreference {
  a4PdfOnly,
  bluetoothThermal50x25,
}

/// Immutable local printer configuration stored in `printer_config.json`.
class PrinterConfig {
  const PrinterConfig({
    required this.preference,
    required this.protocol,
    required this.updatedAt,
    this.deviceAddress,
    this.deviceName,
    this.paperWidthMm = defaultPaperWidthMm,
    this.paperHeightMm = defaultPaperHeightMm,
  });

  factory PrinterConfig.a4PdfDefault({
    ThermalProtocol protocol = ThermalProtocol.tspl,
    DateTime? updatedAt,
  }) {
    return PrinterConfig(
      preference: PrinterOutputPreference.a4PdfOnly,
      protocol: protocol,
      updatedAt: (updatedAt ?? DateTime.utc(2026, 1, 1)).toUtc(),
    );
  }

  factory PrinterConfig.fromJson(Map<String, Object?> json) {
    final prefRaw = _requireString(json, 'preference');
    final preference = PrinterOutputPreference.values.where(
      (PrinterOutputPreference value) => value.name == prefRaw,
    );
    if (preference.isEmpty) {
      throw StorageFailure('Unknown printer preference "$prefRaw".');
    }

    final protocolRaw = _requireString(json, 'protocol');
    final protocol = ThermalProtocol.values.where(
      (ThermalProtocol value) => value.name == protocolRaw,
    );
    if (protocol.isEmpty) {
      throw StorageFailure('Unknown thermal protocol "$protocolRaw".');
    }

    final updatedAtRaw = _requireString(json, 'updatedAt');
    final updatedAt = DateTime.tryParse(updatedAtRaw);
    if (updatedAt == null) {
      throw StorageFailure('Invalid updatedAt timestamp "$updatedAtRaw".');
    }

    final width = _optionalInt(json, 'paperWidthMm') ?? defaultPaperWidthMm;
    final height = _optionalInt(json, 'paperHeightMm') ?? defaultPaperHeightMm;

    final config = PrinterConfig(
      preference: preference.first,
      protocol: protocol.first,
      deviceAddress: _optionalString(json, 'deviceAddress'),
      deviceName: _optionalString(json, 'deviceName'),
      paperWidthMm: width,
      paperHeightMm: height,
      updatedAt: updatedAt.toUtc(),
    );
    config.validate();
    return config;
  }

  static const int defaultPaperWidthMm = 50;
  static const int defaultPaperHeightMm = 25;

  final PrinterOutputPreference preference;
  final ThermalProtocol protocol;
  final String? deviceAddress;
  final String? deviceName;
  final int paperWidthMm;
  final int paperHeightMm;
  final DateTime updatedAt;

  /// True when thermal mode is selected with a valid paired device address.
  bool get usesThermalPrinter =>
      preference == PrinterOutputPreference.bluetoothThermal50x25 &&
      deviceAddress != null &&
      deviceAddress!.trim().isNotEmpty;

  String get displayDeviceName {
    final trimmedName = deviceName?.trim() ?? '';
    if (trimmedName.isNotEmpty) return trimmedName;
    final trimmedAddress = deviceAddress?.trim() ?? '';
    if (trimmedAddress.isNotEmpty) return trimmedAddress;
    return 'Not paired';
  }

  PrinterConfig copyWith({
    PrinterOutputPreference? preference,
    ThermalProtocol? protocol,
    Object? deviceAddress = _sentinel,
    Object? deviceName = _sentinel,
    int? paperWidthMm,
    int? paperHeightMm,
    DateTime? updatedAt,
  }) {
    return PrinterConfig(
      preference: preference ?? this.preference,
      protocol: protocol ?? this.protocol,
      deviceAddress: deviceAddress == _sentinel
          ? this.deviceAddress
          : deviceAddress as String?,
      deviceName:
          deviceName == _sentinel ? this.deviceName : deviceName as String?,
      paperWidthMm: paperWidthMm ?? this.paperWidthMm,
      paperHeightMm: paperHeightMm ?? this.paperHeightMm,
      updatedAt: (updatedAt ?? this.updatedAt).toUtc(),
    );
  }

  void validate() {
    if (paperWidthMm <= 0 || paperHeightMm <= 0) {
      throw const ValidationFailure(
        'Thermal label dimensions must be positive.',
      );
    }
    if (preference == PrinterOutputPreference.bluetoothThermal50x25 &&
        (deviceAddress == null || deviceAddress!.trim().isEmpty)) {
      throw const ValidationFailure(
        'Select a Bluetooth printer before enabling thermal printing.',
      );
    }
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'schemaVersion': 1,
        'preference': preference.name,
        'protocol': protocol.name,
        'deviceAddress': deviceAddress,
        'deviceName': deviceName,
        'paperWidthMm': paperWidthMm,
        'paperHeightMm': paperHeightMm,
        'updatedAt': updatedAt.toUtc().toIso8601String(),
      };

  static const Object _sentinel = Object();

  static String _requireString(Map<String, Object?> json, String key) {
    final value = json[key];
    if (value is String && value.isNotEmpty) return value;
    throw StorageFailure('Missing or invalid string field "$key" in printer config.');
  }

  static String? _optionalString(Map<String, Object?> json, String key) {
    final value = json[key];
    if (value == null) return null;
    if (value is String) {
      final trimmed = value.trim();
      return trimmed.isEmpty ? null : trimmed;
    }
    throw StorageFailure('Invalid optional string "$key" in printer config.');
  }

  static int? _optionalInt(Map<String, Object?> json, String key) {
    final value = json[key];
    if (value == null) return null;
    if (value is int) return value;
    throw StorageFailure('Invalid integer field "$key" in printer config.');
  }
}

/// Atomic JSON file store for local printer configuration (`printer_config.json`).
class PrinterConfigStore {
  PrinterConfigStore({
    PrinterDirectoryProvider? directoryProvider,
  }) : _directoryProvider =
            directoryProvider ?? getApplicationDocumentsDirectory;

  static const String fileName = 'printer_config.json';

  final PrinterDirectoryProvider _directoryProvider;

  /// Loads persisted printer config, defaulting to `A4 PDF Only` if absent.
  ///
  /// Throws [StorageFailure] when persisted JSON is corrupt or invalid.
  Future<PrinterConfig> load() async {
    final file = await _resolveConfigFile();
    if (file == null || !await file.exists()) {
      return PrinterConfig.a4PdfDefault();
    }

    try {
      final raw = await file.readAsString();
      if (raw.trim().isEmpty) {
        return PrinterConfig.a4PdfDefault();
      }
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, Object?>) {
        throw const StorageFailure('Printer config JSON must be an object.');
      }
      return PrinterConfig.fromJson(decoded);
    } on AppFailure {
      rethrow;
    } on Object catch (error) {
      throw StorageFailure(
        'Failed to read saved printer configuration.',
        cause: error,
      );
    }
  }

  /// Atomically writes [config] to `printer_config.json` via temp file + rename.
  Future<void> save(PrinterConfig config) async {
    config.validate();
    final file = await _resolveConfigFile(throwOnUnsupportedPlatform: true);
    if (file == null) {
      throw const StorageFailure('Printer configuration directory unavailable.');
    }

    try {
      await file.parent.create(recursive: true);
      final tempFile = File('${file.path}.tmp');
      await tempFile.writeAsString(jsonEncode(config.toJson()), flush: true);
      if (await file.exists()) {
        await file.delete();
      }
      await tempFile.rename(file.path);
    } on Object catch (error) {
      if (error is AppFailure) rethrow;
      throw StorageFailure(
        'Failed to save printer configuration.',
        cause: error,
      );
    }
  }

  /// Removes any saved printer config file.
  Future<void> clear() async {
    final file = await _resolveConfigFile();
    if (file != null && await file.exists()) {
      await file.delete();
    }
  }

  Future<File?> _resolveConfigFile({
    bool throwOnUnsupportedPlatform = false,
  }) async {
    try {
      final dir = await _directoryProvider();
      return File(p.join(dir.path, fileName));
    } on MissingPluginException {
      if (throwOnUnsupportedPlatform) rethrow;
      return null;
    } on UnimplementedError {
      if (throwOnUnsupportedPlatform) rethrow;
      return null;
    }
  }
}
