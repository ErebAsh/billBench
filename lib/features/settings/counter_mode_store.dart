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

typedef CounterModeDirectoryProvider = Future<Directory> Function();

/// Shared Riverpod provider persisting picture-driven Icon Mode billing toggle (`F19`).
final iconModeConfigStoreProvider = Provider<IconModeConfigStore>(
  (Ref ref) => IconModeConfigStore(),
);

/// Reactive Icon Mode (Picture Billing) preference (`false` by default).
final iconModeEnabledProvider =
    NotifierProvider<IconModeNotifier, bool>(IconModeNotifier.new);

/// Manages persisted picture-driven Icon Mode (`F19`) toggle state.
class IconModeNotifier extends Notifier<bool> {
  bool _mutatedLocally = false;

  @override
  bool build() {
    _mutatedLocally = false;
    unawaited(_restore());
    return false;
  }

  Future<void> _restore() async {
    try {
      final enabled = await ref.read(iconModeConfigStoreProvider).load();
      if (!ref.mounted || _mutatedLocally) return;
      state = enabled;
    } on Object {
      // Fall back safely to standard counter billing mode on corrupt JSON.
    }
  }

  Future<void> setEnabled(bool enabled) async {
    _mutatedLocally = true;
    state = enabled;
    try {
      await ref.read(iconModeConfigStoreProvider).save(enabled);
    } on MissingPluginException {
      // Safe no-op in headless/widget tests without path_provider channel.
    } on UnimplementedError {
      // Safe no-op when documents directory is unavailable.
    } on StorageFailure {
      // Keep UI preference active even if disk write fails.
    }
  }
}

/// Atomic JSON store persisting `icon_mode_config.json` in app documents.
class IconModeConfigStore {
  IconModeConfigStore({
    CounterModeDirectoryProvider? directoryProvider,
  }) : _directoryProvider =
            directoryProvider ?? getApplicationDocumentsDirectory;

  static const String fileName = 'icon_mode_config.json';

  final CounterModeDirectoryProvider _directoryProvider;

  Future<bool> load() async {
    final dir = await _directoryProvider();
    final file = File(p.join(dir.path, fileName));
    if (!file.existsSync()) return false;

    final raw = await file.readAsString();
    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, Object?>) {
      throw const StorageFailure('Invalid icon mode configuration payload.');
    }
    final enabled = decoded['enabled'];
    if (enabled is! bool) {
      throw const StorageFailure('Missing boolean "enabled" in icon mode config.');
    }
    return enabled;
  }

  Future<void> save(bool enabled) async {
    try {
      final dir = await _directoryProvider();
      if (!dir.existsSync()) {
        await dir.create(recursive: true);
      }
      final target = File(p.join(dir.path, fileName));
      final temp = File('${target.path}.tmp');
      final payload = jsonEncode(<String, Object?>{
        'schemaVersion': 1,
        'enabled': enabled,
        'updatedAt': DateTime.now().toUtc().toIso8601String(),
      });
      await temp.writeAsString(payload, flush: true);
      await temp.rename(target.path);
    } on MissingPluginException {
      rethrow;
    } on UnimplementedError {
      rethrow;
    } on Object catch (err, st) {
      Error.throwWithStackTrace(
        StorageFailure('Failed to persist icon mode preference: $err'),
        st,
      );
    }
  }
}
