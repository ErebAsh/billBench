// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:math';

import 'package:billbench/core/errors/app_failure.dart';

/// Immutable Hybrid Logical Clock timestamp providing total causal ordering
/// across disconnected POS counters (`Phase 101`).
class HlcTimestamp implements Comparable<HlcTimestamp> {
  HlcTimestamp({
    required this.physicalMs,
    required this.logicalCounter,
    required String nodeId,
  }) : nodeId = nodeId.trim() {
    if (physicalMs < 0) {
      throw const ValidationFailure('HLC physicalMs must be non-negative.');
    }
    if (logicalCounter < 0) {
      throw const ValidationFailure('HLC logicalCounter must be non-negative.');
    }
    if (this.nodeId.isEmpty || this.nodeId.contains(':')) {
      throw ValidationFailure(
        'HLC nodeId must be non-empty and must not contain ":": "$nodeId".',
      );
    }
  }

  factory HlcTimestamp.fromJson(Map<String, dynamic> json) {
    return HlcTimestamp(
      physicalMs: json['physicalMs'] as int,
      logicalCounter: json['logicalCounter'] as int,
      nodeId: json['nodeId'] as String,
    );
  }

  /// Parses serialized `<physicalMs>:<logicalCounter>:<nodeId>` tokens.
  factory HlcTimestamp.parse(String raw) {
    final parts = raw.trim().split(':');
    if (parts.length != 3) {
      throw ValidationFailure('Malformed HLC token: "$raw".');
    }
    final physicalMs = int.tryParse(parts[0]);
    final logicalCounter = int.tryParse(parts[1]);
    if (physicalMs == null || logicalCounter == null) {
      throw ValidationFailure('Invalid HLC integer components in "$raw".');
    }
    return HlcTimestamp(
      physicalMs: physicalMs,
      logicalCounter: logicalCounter,
      nodeId: parts[2],
    );
  }

  final int physicalMs;
  final int logicalCounter;
  final String nodeId;

  String encode() => '$physicalMs:$logicalCounter:$nodeId';

  /// Fixed-width sortable representation useful for index scans or keys.
  String toSortableString() =>
      '${physicalMs.toString().padLeft(15, '0')}:'
      '${logicalCounter.toString().padLeft(8, '0')}:$nodeId';

  Map<String, dynamic> toJson() => <String, dynamic>{
        'physicalMs': physicalMs,
        'logicalCounter': logicalCounter,
        'nodeId': nodeId,
      };

  @override
  int compareTo(HlcTimestamp other) {
    final physicalCmp = physicalMs.compareTo(other.physicalMs);
    if (physicalCmp != 0) return physicalCmp;
    final logicalCmp = logicalCounter.compareTo(other.logicalCounter);
    if (logicalCmp != 0) return logicalCmp;
    return nodeId.compareTo(other.nodeId);
  }

  @override
  bool operator ==(Object other) {
    return other is HlcTimestamp &&
        other.physicalMs == physicalMs &&
        other.logicalCounter == logicalCounter &&
        other.nodeId == nodeId;
  }

  @override
  int get hashCode => Object.hash(physicalMs, logicalCounter, nodeId);

  @override
  String toString() => encode();
}

/// Stateful Hybrid Logical Clock implementing Kulkarni et al.'s `send()` /
/// `receive()` causal rules with skew protection (`Phase 101`).
class HybridLogicalClock {
  HybridLogicalClock({
    required String nodeId,
    int Function()? wallClockMs,
    this.maxDriftMs = defaultMaxDriftMs,
    HlcTimestamp? initial,
  })  : nodeId = nodeId.trim(),
        _wallClockMs =
            wallClockMs ?? (() => DateTime.now().toUtc().millisecondsSinceEpoch) {
    if (this.nodeId.isEmpty || this.nodeId.contains(':')) {
      throw ValidationFailure(
        'HLC nodeId must be non-empty and must not contain ":": "$nodeId".',
      );
    }
    if (maxDriftMs < 0) {
      throw const ValidationFailure('HLC maxDriftMs must be non-negative.');
    }
    _current = initial ??
        HlcTimestamp(
          physicalMs: max(0, _wallClockMs()),
          logicalCounter: 0,
          nodeId: this.nodeId,
        );
  }

  /// Maximum tolerated forward skew (`60 s`) between a peer's clock and local wall time.
  static const int defaultMaxDriftMs = 60000;

  final String nodeId;
  final int Function() _wallClockMs;
  final int maxDriftMs;

  late HlcTimestamp _current;

  HlcTimestamp get current => _current;

  /// Advances the local clock for an outbound or local domain event (`send()`).
  HlcTimestamp send() {
    final now = _wallClockMs();
    if (now < 0) {
      throw const ValidationFailure('Wall clock cannot be negative.');
    }

    final previousPhysical = _current.physicalMs;
    final nextPhysical = max(previousPhysical, now);
    final nextLogical =
        nextPhysical == previousPhysical ? _current.logicalCounter + 1 : 0;

    _current = HlcTimestamp(
      physicalMs: nextPhysical,
      logicalCounter: nextLogical,
      nodeId: nodeId,
    );
    return _current;
  }

  /// Alias for [send] when stamping strictly local state-change events.
  HlcTimestamp tick() => send();

  /// Merges a peer's [remote] HLC timestamp into the local clock so the
  /// resulting timestamp strictly succeeds both local history and [remote].
  HlcTimestamp receive(HlcTimestamp remote) {
    final now = _wallClockMs();
    if (now < 0) {
      throw const ValidationFailure('Wall clock cannot be negative.');
    }
    if (remote.physicalMs - now > maxDriftMs) {
      throw ValidationFailure(
        'Remote HLC exceeds max clock drift ($maxDriftMs ms): '
        'remote=${remote.physicalMs}, local=$now.',
      );
    }

    final localPhysical = _current.physicalMs;
    final remotePhysical = remote.physicalMs;
    final nextPhysical = max(max(localPhysical, remotePhysical), now);

    final int nextLogical;
    if (nextPhysical == localPhysical && nextPhysical == remotePhysical) {
      nextLogical = max(_current.logicalCounter, remote.logicalCounter) + 1;
    } else if (nextPhysical == localPhysical) {
      nextLogical = _current.logicalCounter + 1;
    } else if (nextPhysical == remotePhysical) {
      nextLogical = remote.logicalCounter + 1;
    } else {
      nextLogical = 0;
    }

    _current = HlcTimestamp(
      physicalMs: nextPhysical,
      logicalCounter: nextLogical,
      nodeId: nodeId,
    );
    return _current;
  }

  /// Restores the clock cursor after reopening from persisted SQLite events.
  void fastForwardTo(HlcTimestamp observed) {
    if (observed.physicalMs > _current.physicalMs ||
        (observed.physicalMs == _current.physicalMs &&
            observed.logicalCounter > _current.logicalCounter)) {
      _current = HlcTimestamp(
        physicalMs: observed.physicalMs,
        logicalCounter: observed.logicalCounter,
        nodeId: nodeId,
      );
    }
  }
}
