// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/core/time/clock.dart';
import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Shared application clock provider (overridden with `FixedClock` in tests).
final appClockProvider = Provider<AppClock>((Ref ref) => const SystemClock());

/// Session-level override updated synchronously when first-run Setup completes.
class ShopConfiguredSessionNotifier extends Notifier<bool?> {
  @override
  bool? build() => null;

  void setConfigured(bool configured) {
    state = configured;
  }
}

final shopConfiguredSessionProvider =
    NotifierProvider<ShopConfiguredSessionNotifier, bool?>(
  ShopConfiguredSessionNotifier.new,
);

/// Indicates whether initial shop setup (`shop` table row) has been completed.
final shopConfiguredProvider = Provider<bool>(
  (Ref ref) => ref.watch(shopConfiguredSessionProvider) ?? false,
);

/// Async PIN verification callback overridden once `ShopRepository` / `PinHasher`
/// are wired. Defaults to rejecting all inputs until configured.
typedef PinVerifier = Future<bool> Function(String pin);

final pinVerifierProvider = Provider<PinVerifier>(
  (Ref ref) => (String _) async => false,
);

/// Result returned by [PinSessionNotifier.verifyAndUnlock].
sealed class PinAttemptResult {
  const PinAttemptResult();
}

final class PinAttemptSuccess extends PinAttemptResult {
  const PinAttemptSuccess();
}

final class PinAttemptWrongPin extends PinAttemptResult {
  const PinAttemptWrongPin({
    required this.failedAttempts,
    required this.cooldownSeconds,
  });

  final int failedAttempts;
  final int cooldownSeconds;
}

final class PinAttemptLockedOut extends PinAttemptResult {
  const PinAttemptLockedOut({required this.remainingSeconds});

  final int remainingSeconds;
}

/// Immutable state tracking PIN unlock status and wrong-attempt lockout window.
class PinSessionState {
  const PinSessionState({
    this.isUnlocked = false,
    this.failedAttempts = 0,
    this.lockedUntil,
  });

  final bool isUnlocked;
  final int failedAttempts;
  final DateTime? lockedUntil;

  /// Returns active cooldown seconds relative to [now], or `0` if unlocked/ready.
  int remainingCooldownSeconds(DateTime now) {
    final until = lockedUntil;
    if (until == null || !now.isBefore(until)) return 0;
    final diffMs = until.difference(now).inMilliseconds;
    return (diffMs + 999) ~/ 1000;
  }

  PinSessionState copyWith({
    bool? isUnlocked,
    int? failedAttempts,
    DateTime? lockedUntil,
    bool clearLockedUntil = false,
  }) {
    return PinSessionState(
      isUnlocked: isUnlocked ?? this.isUnlocked,
      failedAttempts: failedAttempts ?? this.failedAttempts,
      lockedUntil:
          clearLockedUntil ? null : (lockedUntil ?? this.lockedUntil),
    );
  }
}

/// Manages PIN unlock state, exponential wrong-PIN cooldowns (`15s..120s`),
/// and background auto-lock.
class PinSessionNotifier extends Notifier<PinSessionState> {
  static const int freeAttemptsBeforeCooldown = 3;
  static const int baseCooldownSeconds = 15;
  static const int maxCooldownSeconds = 120;

  @override
  PinSessionState build() => const PinSessionState();

  /// Attempts to unlock with [pin], enforcing exponential lockout cooldowns.
  Future<PinAttemptResult> verifyAndUnlock(String pin) async {
    final clock = ref.read(appClockProvider);
    final now = clock.now();

    final activeCooldown = state.remainingCooldownSeconds(now);
    if (activeCooldown > 0) {
      return PinAttemptLockedOut(remainingSeconds: activeCooldown);
    }

    final verifier = ref.read(pinVerifierProvider);
    final isValid = await verifier(pin);

    if (isValid) {
      state = const PinSessionState(isUnlocked: true);
      return const PinAttemptSuccess();
    }

    final nextAttempts = state.failedAttempts + 1;
    final cooldownSec = _cooldownForAttempts(nextAttempts);
    final lockedUntil =
        cooldownSec > 0 ? now.add(Duration(seconds: cooldownSec)) : null;

    state = PinSessionState(
      isUnlocked: false,
      failedAttempts: nextAttempts,
      lockedUntil: lockedUntil,
    );

    return PinAttemptWrongPin(
      failedAttempts: nextAttempts,
      cooldownSeconds: cooldownSec,
    );
  }

  /// Explicitly marks the PIN session unlocked (e.g., immediately after Setup).
  void unlock() {
    state = const PinSessionState(isUnlocked: true);
  }

  /// Locks the PIN session (called manually or when app pauses in background).
  void lock() {
    state = state.copyWith(isUnlocked: false);
  }

  int _cooldownForAttempts(int attempts) {
    if (attempts <= freeAttemptsBeforeCooldown) return 0;
    final shift = attempts - freeAttemptsBeforeCooldown - 1;
    final rawSeconds = baseCooldownSeconds * (1 << shift.clamp(0, 6));
    return rawSeconds > maxCooldownSeconds ? maxCooldownSeconds : rawSeconds;
  }
}

final pinSessionProvider =
    NotifierProvider<PinSessionNotifier, PinSessionState>(
  PinSessionNotifier.new,
);

/// Session-level locale override updated immediately on language switches.
class AppLocaleNotifier extends Notifier<Locale?> {
  @override
  Locale? build() => null;

  void setLanguageCode(String languageCode) {
    state = Locale(languageCode == 'hi' ? 'hi' : 'en');
  }
}

final appLocaleOverrideProvider = NotifierProvider<AppLocaleNotifier, Locale?>(
  AppLocaleNotifier.new,
);

/// Resolved UI [Locale] driven by `shop.language` or session switch (`F18`).
final appLocaleProvider = Provider<Locale>(
  (Ref ref) => ref.watch(appLocaleOverrideProvider) ?? const Locale('en'),
);
