// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

/// Outcome of a biometric authentication attempt.
enum BiometricResult {
  success,
  cancelled,
  unavailable,
  lockedOut,
  error,
}

/// Abstraction over platform biometric authentication (e.g. `local_auth`) for testability.
abstract interface class BiometricAuthClient {
  Future<bool> isSupported();
  Future<BiometricResult> authenticate({required String reason});
}

/// Coordinates biometric-first unlock with graceful fallback to shopkeeper PIN.
class BiometricService {
  const BiometricService({required BiometricAuthClient client})
      : _client = client; // ignore: prefer_initializing_formals

  final BiometricAuthClient _client;

  Future<bool> isBiometricAvailable() => _client.isSupported();

  Future<BiometricResult> unlock({
    String reason = 'Unlock BillBench sensitive ledger & reports',
  }) async {
    final supported = await _client.isSupported();
    if (!supported) {
      return BiometricResult.unavailable;
    }
    try {
      return await _client.authenticate(reason: reason);
    } catch (_) {
      return BiometricResult.error;
    }
  }
}
