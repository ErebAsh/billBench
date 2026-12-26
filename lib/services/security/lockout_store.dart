// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/core/time/clock.dart';
import 'package:billbench/services/security/keystore_vault.dart';

/// Persists failed PIN attempts and progressive cooldowns in [SecureKeyValueStore]
/// so lockout state survives app restarts.
class LockoutStore {
  const LockoutStore({
    required SecureKeyValueStore store,
    required AppClock clock,
  })  : _store = store, // ignore: prefer_initializing_formals
        _clock = clock; // ignore: prefer_initializing_formals

  static const String _attemptsKey = 'bb_pin_failed_attempts';
  static const String _lockedUntilKey = 'bb_pin_locked_until_ms';

  final SecureKeyValueStore _store;
  final AppClock _clock;

  static Duration cooldownForAttempts(int attempts) {
    if (attempts >= 8) return const Duration(minutes: 30);
    if (attempts >= 5) return const Duration(minutes: 5);
    if (attempts >= 3) return const Duration(seconds: 30);
    return Duration.zero;
  }

  Future<int> readFailedAttempts() async {
    final raw = await _store.read(key: _attemptsKey);
    return int.tryParse(raw ?? '') ?? 0;
  }

  /// Records a failed PIN attempt and persists any triggered progressive cooldown.
  Future<Duration> recordFailure() async {
    final nextAttempts = (await readFailedAttempts()) + 1;
    await _store.write(key: _attemptsKey, value: nextAttempts.toString());

    final cooldown = cooldownForAttempts(nextAttempts);
    if (cooldown > Duration.zero) {
      final untilMs =
          _clock.now().add(cooldown).millisecondsSinceEpoch.toString();
      await _store.write(key: _lockedUntilKey, value: untilMs);
    }
    return cooldown;
  }

  /// Resets failed attempts and clears any active lockout on successful PIN entry.
  Future<void> recordSuccess() async {
    await _store.delete(key: _attemptsKey);
    await _store.delete(key: _lockedUntilKey);
  }

  Future<Duration> remainingCooldown() async {
    final raw = await _store.read(key: _lockedUntilKey);
    final untilMs = int.tryParse(raw ?? '');
    if (untilMs == null) return Duration.zero;

    final nowMs = _clock.now().millisecondsSinceEpoch;
    final diffMs = untilMs - nowMs;
    if (diffMs <= 0) return Duration.zero;
    return Duration(milliseconds: diffMs);
  }

  Future<bool> isLockedOut() async =>
      (await remainingCooldown()) > Duration.zero;
}
