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

typedef TtsDirectoryProvider = Future<Directory> Function();

/// Shared Riverpod provider for persisting local spoken counter tally settings (`U7`).
final ttsConfigStoreProvider = Provider<TtsConfigStore>(
  (Ref ref) => TtsConfigStore(),
);

/// Reactive counter-tally voice preference (`enabled` defaults `false` until toggled).
final ttsSettingsProvider = NotifierProvider<TtsSettingsNotifier, TtsConfig>(
  TtsSettingsNotifier.new,
);

/// Immutable spoken counter tally preferences persisted in `tts_config.json`.
class TtsConfig {
  const TtsConfig({
    required this.enabled,
    required this.speechRate,
    required this.updatedAt,
  });

  factory TtsConfig.defaults({DateTime? updatedAt}) {
    return TtsConfig(
      enabled: false,
      speechRate: defaultSpeechRate,
      updatedAt: (updatedAt ?? DateTime.utc(2026, 1, 1)).toUtc(),
    );
  }

  factory TtsConfig.fromJson(Map<String, Object?> json) {
    final enabledRaw = json['enabled'];
    if (enabledRaw is! bool) {
      throw const StorageFailure(
        'Missing or invalid boolean field "enabled" in TTS config.',
      );
    }

    final rateRaw = json['speechRate'];
    double rate = defaultSpeechRate;
    if (rateRaw != null) {
      if (rateRaw is! num) {
        throw const StorageFailure(
          'Invalid numeric field "speechRate" in TTS config.',
        );
      }
      rate = rateRaw.toDouble();
    }

    final updatedAtRaw = json['updatedAt'];
    if (updatedAtRaw is! String || updatedAtRaw.isEmpty) {
      throw const StorageFailure(
        'Missing or invalid string field "updatedAt" in TTS config.',
      );
    }
    final updatedAt = DateTime.tryParse(updatedAtRaw);
    if (updatedAt == null) {
      throw StorageFailure('Invalid updatedAt timestamp "$updatedAtRaw".');
    }

    final config = TtsConfig(
      enabled: enabledRaw,
      speechRate: rate,
      updatedAt: updatedAt.toUtc(),
    );
    config.validate();
    return config;
  }

  static const double defaultSpeechRate = 0.5;
  static const double minSpeechRate = 0.2;
  static const double maxSpeechRate = 1.0;

  final bool enabled;
  final double speechRate;
  final DateTime updatedAt;

  TtsConfig copyWith({
    bool? enabled,
    double? speechRate,
    DateTime? updatedAt,
  }) {
    return TtsConfig(
      enabled: enabled ?? this.enabled,
      speechRate: speechRate ?? this.speechRate,
      updatedAt: (updatedAt ?? this.updatedAt).toUtc(),
    );
  }

  void validate() {
    if (speechRate < minSpeechRate || speechRate > maxSpeechRate) {
      throw const ValidationFailure(
        'TTS speech rate must stay between 0.2 and 1.0.',
      );
    }
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'schemaVersion': 1,
        'enabled': enabled,
        'speechRate': speechRate,
        'updatedAt': updatedAt.toUtc().toIso8601String(),
      };
}

/// Manages spoken counter tally (`U7`) state and persistence.
class TtsSettingsNotifier extends Notifier<TtsConfig> {
  bool _mutatedLocally = false;

  @override
  TtsConfig build() {
    _mutatedLocally = false;
    unawaited(_restore());
    return TtsConfig.defaults();
  }

  Future<void> _restore() async {
    try {
      final loaded = await ref.read(ttsConfigStoreProvider).load();
      if (!ref.mounted || _mutatedLocally) return;
      state = loaded;
    } on Object {
      // Corrupt or unreadable TTS preferences fall back to silent default (`U7`).
    }
  }

  Future<void> toggle() => setEnabled(!state.enabled);

  Future<void> setEnabled(bool enabled) async {
    _mutatedLocally = true;
    final next = state.copyWith(
      enabled: enabled,
      updatedAt: DateTime.now().toUtc(),
    );
    state = next;
    await _persistBestEffort(next);
  }

  Future<void> setSpeechRate(double rate) async {
    _mutatedLocally = true;
    final next = state.copyWith(
      speechRate: rate.clamp(
        TtsConfig.minSpeechRate,
        TtsConfig.maxSpeechRate,
      ),
      updatedAt: DateTime.now().toUtc(),
    );
    state = next;
    await _persistBestEffort(next);
  }

  Future<void> _persistBestEffort(TtsConfig config) async {
    try {
      await ref.read(ttsConfigStoreProvider).save(config);
    } on MissingPluginException {
      // Safe no-op in headless/widget tests without path_provider plugin.
    } on UnimplementedError {
      // Safe no-op when directory channel is unavailable.
    } on StorageFailure {
      // Keep in-memory state intact even if persistence path is unavailable.
    }
  }
}

/// Atomic JSON file store for local spoken tally configuration (`tts_config.json`).
class TtsConfigStore {
  TtsConfigStore({
    TtsDirectoryProvider? directoryProvider,
  }) : _directoryProvider =
            directoryProvider ?? getApplicationDocumentsDirectory;

  static const String fileName = 'tts_config.json';

  final TtsDirectoryProvider _directoryProvider;

  /// Loads persisted TTS config, defaulting cleanly to `enabled: false`.
  Future<TtsConfig> load() async {
    final file = await _resolveConfigFile();
    if (file == null || !await file.exists()) {
      return TtsConfig.defaults();
    }

    try {
      final raw = await file.readAsString();
      if (raw.trim().isEmpty) {
        return TtsConfig.defaults();
      }
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, Object?>) {
        throw const StorageFailure('TTS config JSON must be an object.');
      }
      return TtsConfig.fromJson(decoded);
    } on AppFailure {
      rethrow;
    } on Object catch (error) {
      throw StorageFailure(
        'Failed to read saved TTS configuration.',
        cause: error,
      );
    }
  }

  /// Atomically writes [config] to `tts_config.json` via temp file + rename.
  Future<void> save(TtsConfig config) async {
    config.validate();
    final file = await _resolveConfigFile(throwOnUnsupportedPlatform: true);
    if (file == null) {
      throw const StorageFailure('TTS configuration directory unavailable.');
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
        'Failed to save TTS configuration.',
        cause: error,
      );
    }
  }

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
