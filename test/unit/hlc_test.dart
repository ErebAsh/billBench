// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:math';

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/sync/hlc.dart';
import 'package:billbench/core/sync/uuid_v7.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Phase 101 UuidV7Generator', () {
    test('generates strictly monotonic RFC 9562 UUIDv7 IDs within same ms and on sequence overflow', () {
      var nowMs = 1798350000000;
      final generator = UuidV7Generator(
        random: Random(42),
        nowMs: () => nowMs,
      );

      final ids = <String>[];
      // Generate > 4,096 IDs inside the exact same millisecond to exercise 12-bit
      // counter increment AND overflow millisecond carry.
      for (var i = 0; i < 4200; i++) {
        ids.add(generator.next());
      }

      for (var i = 0; i < ids.length; i++) {
        expect(UuidV7Generator.isValid(ids[i]), isTrue);
        if (i > 0) {
          expect(UuidV7Generator.compare(ids[i - 1], ids[i]), lessThan(0));
          expect(ids[i - 1].compareTo(ids[i]), lessThan(0));
        }
      }

      expect(
        UuidV7Generator.extractTimestampMs(ids.last),
        greaterThanOrEqualTo(nowMs),
      );
    });

    test('stays monotonic even when OS wall clock steps backward', () {
      var nowMs = 1798350005000;
      final generator = UuidV7Generator(
        random: Random(7),
        nowMs: () => nowMs,
      );

      final first = generator.next();
      nowMs -= 2500; // Backward wall clock skew
      final second = generator.next();
      nowMs -= 1000;
      final third = generator.next();

      expect(UuidV7Generator.compare(first, second), lessThan(0));
      expect(UuidV7Generator.compare(second, third), lessThan(0));
      expect(UuidV7Generator.extractTimestampMs(third), greaterThanOrEqualTo(1798350005000));
    });
  });

  group('Phase 101 HybridLogicalClock & HlcTimestamp', () {
    test('serializes, parses, and enforces deterministic total ordering', () {
      final a = HlcTimestamp(physicalMs: 1000, logicalCounter: 0, nodeId: 'counter-1');
      final b = HlcTimestamp(physicalMs: 1000, logicalCounter: 1, nodeId: 'counter-1');
      final c = HlcTimestamp(physicalMs: 1000, logicalCounter: 1, nodeId: 'counter-2');
      final d = HlcTimestamp(physicalMs: 1001, logicalCounter: 0, nodeId: 'counter-0');

      expect(a.compareTo(b), lessThan(0));
      expect(b.compareTo(c), lessThan(0));
      expect(c.compareTo(d), lessThan(0));

      final parsed = HlcTimestamp.parse(c.encode());
      expect(parsed, equals(c));
      expect(HlcTimestamp.fromJson(c.toJson()), equals(c));

      expect(
        () => HlcTimestamp(physicalMs: -1, logicalCounter: 0, nodeId: 'c1'),
        throwsA(isA<ValidationFailure>()),
      );
      expect(
        () => HlcTimestamp(physicalMs: 10, logicalCounter: 0, nodeId: 'bad:id'),
        throwsA(isA<ValidationFailure>()),
      );
      expect(
        () => HlcTimestamp.parse('invalid-token'),
        throwsA(isA<ValidationFailure>()),
      );
    });

    test('send() maintains causal monotonicity across stationary and backward wall clocks', () {
      var wallMs = 50000;
      final clock = HybridLogicalClock(
        nodeId: 'counter-a',
        wallClockMs: () => wallMs,
      );

      final t1 = clock.send();
      final t2 = clock.send();
      expect(t1.physicalMs, 50000);
      expect(t1.logicalCounter, 1);
      expect(t2.logicalCounter, 2);
      expect(t1.compareTo(t2), lessThan(0));

      // Wall clock regresses by 10 seconds -> physicalMs holds and counter increments.
      wallMs = 40000;
      final t3 = clock.tick();
      expect(t3.physicalMs, 50000);
      expect(t3.logicalCounter, 3);
      expect(t2.compareTo(t3), lessThan(0));

      // Wall clock catches up past held timestamp -> counter resets to 0.
      wallMs = 55000;
      final t4 = clock.send();
      expect(t4.physicalMs, 55000);
      expect(t4.logicalCounter, 0);
      expect(t3.compareTo(t4), lessThan(0));
    });

    test('receive() merges remote clocks cleanly across forward skew, equal time, and lag', () {
      var wallA = 100000;
      final clockA = HybridLogicalClock(
        nodeId: 'counter-a',
        wallClockMs: () => wallA,
        maxDriftMs: 30000,
      );

      // Case 1: Remote counter-b is 15s ahead (within maxDriftMs).
      final remoteAhead = HlcTimestamp(
        physicalMs: 115000,
        logicalCounter: 4,
        nodeId: 'counter-b',
      );
      final afterReceiveAhead = clockA.receive(remoteAhead);
      expect(afterReceiveAhead.physicalMs, 115000);
      expect(afterReceiveAhead.logicalCounter, 5);
      expect(afterReceiveAhead.nodeId, 'counter-a');
      expect(afterReceiveAhead.compareTo(remoteAhead), greaterThan(0));

      // Case 2: Equal physicalMs tie picks max(local, remote) + 1.
      final remoteSameMsHigherLogical = HlcTimestamp(
        physicalMs: 115000,
        logicalCounter: 12,
        nodeId: 'counter-b',
      );
      final afterReceiveTie = clockA.receive(remoteSameMsHigherLogical);
      expect(afterReceiveTie.physicalMs, 115000);
      expect(afterReceiveTie.logicalCounter, 13);

      // Case 3: Remote clock lagging far behind -> preserves local higher HLC + 1.
      final remoteLagging = HlcTimestamp(
        physicalMs: 90000,
        logicalCounter: 99,
        nodeId: 'counter-c',
      );
      final afterReceiveLag = clockA.receive(remoteLagging);
      expect(afterReceiveLag.physicalMs, 115000);
      expect(afterReceiveLag.logicalCounter, 14);
      expect(afterReceiveLag.compareTo(remoteLagging), greaterThan(0));

      // Case 4: Malicious/broken peer skewed past maxDriftMs is rejected.
      final remoteTooFarAhead = HlcTimestamp(
        physicalMs: wallA + 30001,
        logicalCounter: 0,
        nodeId: 'counter-bad',
      );
      expect(
        () => clockA.receive(remoteTooFarAhead),
        throwsA(isA<ValidationFailure>()),
      );
    });
  });
}
