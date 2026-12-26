// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/core/time/clock.dart';
import 'package:flutter/widgets.dart';

/// Supported shopkeeper-configurable inactivity auto-lock durations.
enum AutoLockTimeout {
  oneMinute(Duration(minutes: 1), '1 minute'),
  twoMinutes(Duration(minutes: 2), '2 minutes'),
  fiveMinutes(Duration(minutes: 5), '5 minutes');

  const AutoLockTimeout(this.duration, this.label);
  final Duration duration;
  final String label;
}

/// Tracks pointer/keyboard activity and background pause duration using [AppClock]
/// to trigger PIN re-authentication on sensitive routes.
class InactivityLockController {
  InactivityLockController({
    required AppClock clock,
    required VoidCallback onLock,
    AutoLockTimeout timeout = AutoLockTimeout.twoMinutes,
    Duration backgroundGracePeriod = const Duration(seconds: 30),
  })  : _clock = clock,
        _onLock = onLock, // ignore: prefer_initializing_formals
        _timeout = timeout, // ignore: prefer_initializing_formals
        _backgroundGracePeriod = backgroundGracePeriod, // ignore: prefer_initializing_formals
        _lastActivityAt = clock.now();

  final AppClock _clock;
  final VoidCallback _onLock;
  final Duration _backgroundGracePeriod;

  AutoLockTimeout _timeout;
  DateTime _lastActivityAt;
  DateTime? _pausedAt;

  AutoLockTimeout get timeout => _timeout;

  void updateTimeout(AutoLockTimeout next) {
    _timeout = next;
  }

  /// Records user pointer or keyboard interaction, resetting the idle clock.
  void recordActivity() {
    _lastActivityAt = _clock.now();
  }

  /// Evaluates whether the idle timeout has elapsed and invokes `onLock` if so.
  bool checkInactivity() {
    final elapsed = _clock.now().difference(_lastActivityAt);
    if (elapsed >= _timeout.duration) {
      _onLock();
      return true;
    }
    return false;
  }

  /// Handles [AppLifecycleState] transitions to enforce background timeout.
  void handleLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _pausedAt ??= _clock.now();
    } else if (state == AppLifecycleState.resumed) {
      final pausedAt = _pausedAt;
      _pausedAt = null;
      if (pausedAt != null &&
          _clock.now().difference(pausedAt) > _backgroundGracePeriod) {
        _onLock();
      }
    }
  }
}
