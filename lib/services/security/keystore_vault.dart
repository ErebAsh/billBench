// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:convert';
import 'dart:typed_data';

import 'package:billbench/services/security/kdf_service.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Minimal key-value abstraction over platform secure storage for testability.
abstract interface class SecureKeyValueStore {
  Future<String?> read({required String key});
  Future<void> write({required String key, required String value});
  Future<void> delete({required String key});
  Future<void> deleteAll();
}

/// Production [SecureKeyValueStore] backed by [FlutterSecureStorage] (Android Keystore).
class FlutterSecureKeyValueStore implements SecureKeyValueStore {
  FlutterSecureKeyValueStore({FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;

  @override
  Future<String?> read({required String key}) => _storage.read(key: key);

  @override
  Future<void> write({required String key, required String value}) =>
      _storage.write(key: key, value: value);

  @override
  Future<void> delete({required String key}) => _storage.delete(key: key);

  @override
  Future<void> deleteAll() => _storage.deleteAll();
}

/// Manages installation salts, key-version metadata, and wrapped keys in Android Keystore.
class KeystoreVault {
  KeystoreVault({
    required SecureKeyValueStore store,
    required KdfService kdfService,
  })  : _store = store, // ignore: prefer_initializing_formals
        _kdfService = kdfService; // ignore: prefer_initializing_formals

  static const String saltKey = 'bb_kdf_salt_v2';
  static const String keyVersionKey = 'bb_key_version';
  static const String wrappedMasterKey = 'bb_wrapped_master_key';

  final SecureKeyValueStore _store;
  final KdfService _kdfService;

  /// Returns the installation's 16-byte KDF salt, generating and persisting one if absent.
  Future<Uint8List> getOrCreateSalt() async {
    final existing = await _store.read(key: saltKey);
    if (existing != null && existing.isNotEmpty) {
      return Uint8List.fromList(base64Decode(existing));
    }
    final salt = _kdfService.generateSalt(length: 16);
    await _store.write(key: saltKey, value: base64Encode(salt));
    return salt;
  }

  Future<int> readKeyVersion() async {
    final raw = await _store.read(key: keyVersionKey);
    return int.tryParse(raw ?? '') ?? 1;
  }

  Future<void> writeKeyVersion(int version) =>
      _store.write(key: keyVersionKey, value: version.toString());

  /// Persists the biometric-wrapped 32-byte master key in Android Keystore.
  Future<void> saveWrappedMasterKey(Uint8List keyBytes) =>
      _store.write(key: wrappedMasterKey, value: base64Encode(keyBytes));

  /// Reads the biometric-wrapped 32-byte master key, or `null` if not enrolled.
  Future<Uint8List?> readWrappedMasterKey() async {
    final raw = await _store.read(key: wrappedMasterKey);
    if (raw == null || raw.isEmpty) return null;
    return Uint8List.fromList(base64Decode(raw));
  }

  /// Removes the biometric-wrapped master key.
  Future<void> clearWrappedMasterKey() => _store.delete(key: wrappedMasterKey);

  Future<void> clearAll() => _store.deleteAll();
}
