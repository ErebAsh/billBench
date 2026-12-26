// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/core/time/clock.dart';
import 'package:billbench/services/security/keystore_vault.dart';
import 'package:billbench/services/security/lockout_store.dart';
import 'package:flutter_test/flutter_test.dart';

class _InMemoryStore implements SecureKeyValueStore {
  final Map<String, String> _map = {};

  @override
  Future<void> delete({required String key}) async => _map.remove(key);

  @override
  Future<void> deleteAll() async => _map.clear();

  @override
  Future<String?> read({required String key}) async => _map[key];

  @override
  Future<void> write({required String key, required String value}) async {
    _map[key] = value;
  }
}

class _MutableClock implements AppClock {
  _MutableClock(this._now);
  DateTime _now;

  @override
  DateTime now() => _now;

  @override
  String nowIsoTimestamp() => _now.toIso8601String();

  @override
  String todayBusinessDate() => '2026-12-27';

  void advance(Duration d) => _now = _now.add(d);
}

void main() {
  group('LockoutStore', () {
    test('enforces progressive cooldowns (30s, 5m, 30m) and persists across restarts',
        () async {
      final store = _InMemoryStore();
      final clock = _MutableClock(DateTime.utc(2026, 12, 27, 12, 0));
      var lockout = LockoutStore(store: store, clock: clock);

      expect(await lockout.recordFailure(), Duration.zero); // 1
      expect(await lockout.recordFailure(), Duration.zero); // 2
      expect(await lockout.recordFailure(), const Duration(seconds: 30)); // 3
      expect(await lockout.isLockedOut(), isTrue);

      // Simulate app restart with a new LockoutStore instance
      lockout = LockoutStore(store: store, clock: clock);
      expect(await lockout.isLockedOut(), isTrue);
      expect(await lockout.remainingCooldown(), const Duration(seconds: 30));

      clock.advance(const Duration(seconds: 30));
      expect(await lockout.isLockedOut(), isFalse);

      expect(await lockout.recordFailure(), const Duration(seconds: 30)); // 4
      expect(await lockout.recordFailure(), const Duration(minutes: 5)); // 5
      expect(await lockout.recordFailure(), const Duration(minutes: 5)); // 6
      expect(await lockout.recordFailure(), const Duration(minutes: 5)); // 7
      expect(await lockout.recordFailure(), const Duration(minutes: 30)); // 8

      await lockout.recordSuccess();
      expect(await lockout.readFailedAttempts(), 0);
      expect(await lockout.isLockedOut(), isFalse);
    });
  });
}
