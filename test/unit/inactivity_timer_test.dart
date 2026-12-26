// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/app/inactivity_timer.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

class _MutableClock implements AppClock {
  _MutableClock(this._now);
  DateTime _now;

  @override
  DateTime now() => _now;

  @override
  String nowIsoTimestamp() => _now.toIso8601String();

  @override
  String todayBusinessDate() =>
      '${_now.year.toString().padLeft(4, '0')}-'
      '${_now.month.toString().padLeft(2, '0')}-'
      '${_now.day.toString().padLeft(2, '0')}';

  void advance(Duration delta) {
    _now = _now.add(delta);
  }
}

void main() {
  group('InactivityLockController', () {
    test('locks at exact inactivity timeout and resets on activity', () {
      final clock = _MutableClock(DateTime.utc(2026, 12, 27, 10, 0));
      var lockCount = 0;
      final controller = InactivityLockController(
        clock: clock,
        timeout: AutoLockTimeout.oneMinute,
        onLock: () => lockCount++,
      );

      clock.advance(const Duration(seconds: 59));
      expect(controller.checkInactivity(), isFalse);
      expect(lockCount, 0);

      controller.recordActivity();
      clock.advance(const Duration(seconds: 59));
      expect(controller.checkInactivity(), isFalse);

      clock.advance(const Duration(seconds: 1));
      expect(controller.checkInactivity(), isTrue);
      expect(lockCount, 1);
    });

    test('locks on resume only when backgrounded longer than 30s', () {
      final clock = _MutableClock(DateTime.utc(2026, 12, 27, 10, 0));
      var lockCount = 0;
      final controller = InactivityLockController(
        clock: clock,
        onLock: () => lockCount++,
      );

      controller.handleLifecycleState(AppLifecycleState.paused);
      clock.advance(const Duration(seconds: 30));
      controller.handleLifecycleState(AppLifecycleState.resumed);
      expect(lockCount, 0);

      controller.handleLifecycleState(AppLifecycleState.paused);
      clock.advance(const Duration(seconds: 31));
      controller.handleLifecycleState(AppLifecycleState.resumed);
      expect(lockCount, 1);
    });
  });
}
