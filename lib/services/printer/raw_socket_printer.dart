// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:billbench/core/errors/app_failure.dart';
import 'package:flutter/services.dart' show MissingPluginException;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Transport abstraction for sending ESC/POS bytes to Bluetooth or LAN thermal printers.
abstract interface class EscPosTransport {
  Future<void> sendBytes(Uint8List bytes);
}

/// Offline LAN / Wi-Fi raw TCP 9100 printer endpoint settings (`Phase 88`).
class LanPrinterConfig {
  const LanPrinterConfig({
    required this.host,
    this.port = defaultPort,
    this.enabled = false,
  });

  static const int defaultPort = 9100;

  final String host;
  final int port;
  final bool enabled;

  bool get isValid =>
      host.trim().isNotEmpty && port >= 1 && port <= 65535;

  Map<String, Object?> toJson() => <String, Object?>{
        'host': host.trim(),
        'port': port,
        'enabled': enabled,
      };

  factory LanPrinterConfig.fromJson(Map<String, Object?> json) {
    return LanPrinterConfig(
      host: (json['host'] as String?)?.trim() ?? '',
      port: (json['port'] as int?) ?? defaultPort,
      enabled: (json['enabled'] as bool?) ?? false,
    );
  }
}

/// Persistence seam for LAN thermal printer configuration.
abstract interface class LanPrinterConfigStore {
  Future<LanPrinterConfig> load();
  Future<void> save(LanPrinterConfig config);
}

class FileLanPrinterConfigStore implements LanPrinterConfigStore {
  FileLanPrinterConfigStore({Future<Directory> Function()? directoryProvider})
      : _directoryProvider =
            directoryProvider ?? getApplicationDocumentsDirectory;

  static const String fileName = 'billbench_lan_printer.json';

  final Future<Directory> Function() _directoryProvider;

  Future<File> _resolveFile() async {
    final dir = await _directoryProvider();
    if (!dir.existsSync()) await dir.create(recursive: true);
    return File(p.join(dir.path, fileName));
  }

  @override
  Future<LanPrinterConfig> load() async {
    try {
      final file = await _resolveFile();
      if (!file.existsSync()) {
        return const LanPrinterConfig(host: '');
      }
      final raw = jsonDecode(await file.readAsString());
      if (raw is! Map) return const LanPrinterConfig(host: '');
      return LanPrinterConfig.fromJson(Map<String, Object?>.from(raw));
    } on MissingPluginException {
      return const LanPrinterConfig(host: '');
    } on Object {
      return const LanPrinterConfig(host: '');
    }
  }

  @override
  Future<void> save(LanPrinterConfig config) async {
    try {
      final file = await _resolveFile();
      await file.writeAsString(jsonEncode(config.toJson()), flush: true);
    } on MissingPluginException {
      // Ignore in headless tests.
    } on UnimplementedError {
      // Ignore when path_provider unavailable.
    } on FileSystemException {
      // Keep running in memory on disk failure.
    }
  }
}

class InMemoryLanPrinterConfigStore implements LanPrinterConfigStore {
  LanPrinterConfig _config = const LanPrinterConfig(host: '');

  @override
  Future<LanPrinterConfig> load() async => _config;

  @override
  Future<void> save(LanPrinterConfig config) async {
    _config = config;
  }
}

final lanPrinterConfigStoreProvider = Provider<LanPrinterConfigStore>(
  (Ref ref) => FileLanPrinterConfigStore(),
);

final lanPrinterConfigProvider =
    NotifierProvider<LanPrinterConfigNotifier, LanPrinterConfig>(
  LanPrinterConfigNotifier.new,
);

class LanPrinterConfigNotifier extends Notifier<LanPrinterConfig> {
  bool _mutatedLocally = false;

  @override
  LanPrinterConfig build() {
    _mutatedLocally = false;
    unawaited(_load());
    return const LanPrinterConfig(host: '');
  }

  Future<void> _load() async {
    final loaded = await ref.read(lanPrinterConfigStoreProvider).load();
    if (!_mutatedLocally && ref.mounted) {
      state = loaded;
    }
  }

  Future<void> saveEndpoint({
    required String host,
    required int port,
    bool enabled = true,
  }) async {
    final cleanHost = host.trim();
    if (cleanHost.isEmpty) {
      throw const ValidationFailure('Enter the LAN printer IP address.');
    }
    if (port < 1 || port > 65535) {
      throw const ValidationFailure('TCP port must be between 1 and 65535.');
    }
    _mutatedLocally = true;
    state = LanPrinterConfig(
      host: cleanHost,
      port: port,
      enabled: enabled,
    );
    await ref.read(lanPrinterConfigStoreProvider).save(state);
  }
}

/// Raw TCP socket ESC/POS transport (default port 9100) for LAN/Wi-Fi thermal printers.
class RawSocketPrinter implements EscPosTransport {
  const RawSocketPrinter({
    required this.host,
    this.port = 9100,
    this.timeout = const Duration(seconds: 3),
  });

  final String host;
  final int port;
  final Duration timeout;

  @override
  Future<void> sendBytes(Uint8List bytes) async {
    if (host.trim().isEmpty) {
      throw const PeripheralFailure('LAN printer host is not configured.');
    }
    final socket = await Socket.connect(host.trim(), port, timeout: timeout);
    try {
      socket.add(bytes);
      await socket.flush();
    } finally {
      await socket.close();
    }
  }
}
