// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:billbench/core/errors/app_failure.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Platform key/value abstraction over OS secure storage (Android Keystore).
abstract interface class SecureKeyValueStorage {
  Future<String?> read(String key);

  Future<void> write(String key, String value);

  Future<void> delete(String key);

  Future<bool> containsKey(String key);
}

/// Production [SecureKeyValueStorage] backed by [FlutterSecureStorage].
///
/// Configures `resetOnError: false` on Android so transient Keystore errors
/// surface as [StorageFailure] instead of silently erasing database keys.
class FlutterSecureStorageAdapter implements SecureKeyValueStorage {
  const FlutterSecureStorageAdapter({FlutterSecureStorage? storage})
      : _storage = storage ?? defaultStorage;

  static const FlutterSecureStorage defaultStorage = FlutterSecureStorage(
    aOptions: AndroidOptions(resetOnError: false),
  );

  final FlutterSecureStorage _storage;

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);

  @override
  Future<void> delete(String key) => _storage.delete(key: key);

  @override
  Future<bool> containsKey(String key) => _storage.containsKey(key: key);
}

/// Shared Riverpod provider for hardware-backed secret key management.
final deviceKeystoreServiceProvider = Provider<DeviceKeystoreService>(
  (Ref ref) => DeviceKeystoreService(),
);

/// Hardware Keystore wrapper managing device-local encryption secrets
/// without hardcoding keys in source code (`SECURITY.md §6–7`).
class DeviceKeystoreService {
  DeviceKeystoreService({
    SecureKeyValueStorage? storage,
    Random? random,
  })  : _storage = storage ?? const FlutterSecureStorageAdapter(),
        _random = random ?? Random.secure();

  static const String defaultDatabaseKeyAlias =
      'billbench.sqlite.master_key.v1';
  static const int databaseKeyLengthBytes = 32;

  final SecureKeyValueStorage _storage;
  final Random _random;
  Future<void> _opQueue = Future<void>.value();

  /// Returns an existing 256-bit base64Url database key stored under [alias],
  /// or generates and stores a new cryptographically random key on first run.
  Future<String> getOrCreateDatabaseKey({
    String alias = defaultDatabaseKeyAlias,
  }) {
    final normalizedAlias = _validateKeyName(alias);
    return _enqueue<String>(() async {
      final existing = await _readUnsafe(normalizedAlias);
      if (existing != null) {
        _validateDatabaseKeyEncoding(existing);
        return existing;
      }
      final generated = _generateRandomKey();
      await _writeUnsafe(normalizedAlias, generated);
      return generated;
    });
  }

  /// Generates and persists a fresh 256-bit database key under [alias].
  Future<String> rotateDatabaseKey({
    String alias = defaultDatabaseKeyAlias,
  }) {
    final normalizedAlias = _validateKeyName(alias);
    return _enqueue<String>(() async {
      final rotated = _generateRandomKey();
      await _writeUnsafe(normalizedAlias, rotated);
      return rotated;
    });
  }

  /// Reads an arbitrary secret stored under [key], or returns `null`.
  Future<String?> readSecret(String key) {
    final normalizedKey = _validateKeyName(key);
    return _enqueue<String?>(() => _readUnsafe(normalizedKey));
  }

  /// Persists a non-empty secret [value] under [key].
  Future<void> writeSecret(String key, String value) {
    final normalizedKey = _validateKeyName(key);
    if (value.isEmpty) {
      throw const ValidationFailure('Secret value cannot be empty.');
    }
    return _enqueue<void>(() => _writeUnsafe(normalizedKey, value));
  }

  /// Deletes any secret stored under [key].
  Future<void> deleteSecret(String key) {
    final normalizedKey = _validateKeyName(key);
    return _enqueue<void>(() async {
      try {
        await _storage.delete(normalizedKey);
      } catch (error) {
        throw StorageFailure(
          'Failed to delete key "$normalizedKey" from secure storage.',
          cause: error,
        );
      }
    });
  }

  /// Returns `true` if secure storage contains a secret for [key].
  Future<bool> hasSecret(String key) {
    final normalizedKey = _validateKeyName(key);
    return _enqueue<bool>(() async {
      try {
        return await _storage.containsKey(normalizedKey);
      } catch (error) {
        throw StorageFailure(
          'Failed to query key "$normalizedKey" in secure storage.',
          cause: error,
        );
      }
    });
  }

  String _generateRandomKey() {
    final bytes = List<int>.generate(
      databaseKeyLengthBytes,
      (_) => _random.nextInt(256),
    );
    return base64UrlEncode(bytes);
  }

  void _validateDatabaseKeyEncoding(String encoded) {
    final List<int> bytes;
    try {
      bytes = base64Url.decode(encoded);
    } on FormatException catch (error) {
      throw StorageFailure(
        'Stored database key has invalid encoding.',
        cause: error,
      );
    }
    if (bytes.length != databaseKeyLengthBytes) {
      throw const StorageFailure(
        'Stored database key does not match expected 256-bit length.',
      );
    }
  }

  String _validateKeyName(String key) {
    final trimmed = key.trim();
    if (trimmed.isEmpty) {
      throw const ValidationFailure('Keystore key alias cannot be empty.');
    }
    return trimmed;
  }

  Future<String?> _readUnsafe(String key) async {
    try {
      return await _storage.read(key);
    } catch (error) {
      throw StorageFailure(
        'Failed to read key "$key" from secure storage.',
        cause: error,
      );
    }
  }

  Future<void> _writeUnsafe(String key, String value) async {
    try {
      await _storage.write(key, value);
    } catch (error) {
      throw StorageFailure(
        'Failed to write key "$key" to secure storage.',
        cause: error,
      );
    }
  }

  Future<T> _enqueue<T>(Future<T> Function() action) {
    final completer = Completer<T>();
    _opQueue = _opQueue.then((_) async {
      try {
        completer.complete(await action());
      } catch (error, stackTrace) {
        completer.completeError(error, stackTrace);
      }
    });
    return completer.future;
  }
}
