// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:math' as math;

import 'package:billbench/core/errors/app_failure.dart';

/// Partial ordering relationship between two lattice CRDT states.
enum CrdtPartialOrder {
  equal,
  lessThan,
  greaterThan,
  concurrent,
}

String _validateNodeId(String nodeId) {
  final clean = nodeId.trim();
  if (clean.isEmpty || clean.contains(':')) {
    throw ValidationFailure(
      'CRDT nodeId must be non-empty and must not contain ":": "$nodeId".',
    );
  }
  return clean;
}

int _requireNonNegativeInt(int amount, String label) {
  if (amount < 0) {
    throw ValidationFailure('$label must be non-negative, got $amount.');
  }
  return amount;
}

/// Immutable state-based Grow-Only Counter (`G-Counter`) using exact `int`
/// magnitudes per counter replica (`Phase 102`).
///
/// Forms a bounded join-semilattice under point-wise `max`, guaranteeing
/// associativity, commutativity, and idempotency across any merge order.
class GCounter {
  factory GCounter([Map<String, int> counts = const <String, int>{}]) {
    if (counts.isEmpty) {
      return const GCounter._empty();
    }
    final normalized = <String, int>{};
    for (final entry in counts.entries) {
      final node = _validateNodeId(entry.key);
      final count = _requireNonNegativeInt(entry.value, 'GCounter[$node]');
      if (count > 0) {
        normalized[node] = math.max(normalized[node] ?? 0, count);
      }
    }
    return GCounter._(Map<String, int>.unmodifiable(normalized));
  }

  const GCounter._(this._counts);

  const GCounter._empty() : _counts = const <String, int>{};

  factory GCounter.fromJson(Map<String, dynamic> json) {
    final rawCounts = json['counts'];
    if (rawCounts is! Map) {
      throw const ValidationFailure('GCounter JSON must contain a counts map.');
    }
    final parsed = <String, int>{};
    for (final entry in rawCounts.entries) {
      final key = entry.key;
      final value = entry.value;
      if (key is! String || value is! int) {
        throw const ValidationFailure(
          'GCounter counts entries must map String nodeIds to integer totals.',
        );
      }
      parsed[key] = value;
    }
    return GCounter(parsed);
  }

  final Map<String, int> _counts;

  /// Unmodifiable per-node non-negative monotonic totals.
  Map<String, int> get counts => _counts;

  bool get isZero => _counts.isEmpty;

  /// Exact integer sum across all contributing counters.
  int get value {
    var total = 0;
    for (final count in _counts.values) {
      total += count;
    }
    return total;
  }

  int countForNode(String nodeId) => _counts[_validateNodeId(nodeId)] ?? 0;

  /// Returns a new [GCounter] with [amount] added to [nodeId]'s slot.
  GCounter increment(String nodeId, int amount) {
    final cleanNode = _validateNodeId(nodeId);
    _requireNonNegativeInt(amount, 'GCounter increment');
    if (amount == 0) {
      return this;
    }
    final next = Map<String, int>.from(_counts);
    next[cleanNode] = (next[cleanNode] ?? 0) + amount;
    return GCounter._(Map<String, int>.unmodifiable(next));
  }

  /// Least upper bound (`join`) taking element-wise maximum per node.
  GCounter merge(GCounter other) {
    if (other.isZero) return this;
    if (isZero) return other;
    final merged = Map<String, int>.from(_counts);
    for (final entry in other._counts.entries) {
      final current = merged[entry.key];
      if (current == null || entry.value > current) {
        merged[entry.key] = entry.value;
      }
    }
    return GCounter._(Map<String, int>.unmodifiable(merged));
  }

  /// Extracts minimal state needed for [baseline] to converge to `this ⊔ baseline`.
  GCounter deltaSince(GCounter baseline) {
    if (isZero) return const GCounter._empty();
    final delta = <String, int>{};
    for (final entry in _counts.entries) {
      final baseVal = baseline._counts[entry.key] ?? 0;
      if (entry.value > baseVal) {
        delta[entry.key] = entry.value;
      }
    }
    if (delta.isEmpty) {
      return const GCounter._empty();
    }
    return GCounter._(Map<String, int>.unmodifiable(delta));
  }

  /// Computes lattice partial ordering between `this` and [other].
  CrdtPartialOrder compareOrder(GCounter other) {
    final keys = <String>{..._counts.keys, ...other._counts.keys};
    var leq = true;
    var geq = true;
    for (final key in keys) {
      final left = _counts[key] ?? 0;
      final right = other._counts[key] ?? 0;
      if (left > right) leq = false;
      if (left < right) geq = false;
      if (!leq && !geq) return CrdtPartialOrder.concurrent;
    }
    if (leq && geq) return CrdtPartialOrder.equal;
    if (leq) return CrdtPartialOrder.lessThan;
    return CrdtPartialOrder.greaterThan;
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'counts': Map<String, int>.fromEntries(
          _counts.entries.toList()
            ..sort((MapEntry<String, int> a, MapEntry<String, int> b) =>
                a.key.compareTo(b.key)),
        ),
      };

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! GCounter) return false;
    if (_counts.length != other._counts.length) return false;
    for (final entry in _counts.entries) {
      if (other._counts[entry.key] != entry.value) return false;
    }
    return true;
  }

  @override
  int get hashCode {
    final sortedKeys = _counts.keys.toList()..sort();
    return Object.hashAll(
      sortedKeys.map((String k) => Object.hash(k, _counts[k])),
    );
  }

  @override
  String toString() => 'GCounter(value: $value, nodes: $_counts)';
}

/// Immutable state-based Positive-Negative Counter (`PN-Counter`) backed by
/// two monotonic integer [GCounter] vectors (`positive` and `negative`).
///
/// Used in BillBench multi-counter sync (`Phase 102`) for:
/// - Inventory `stock_qty` in integer base units (`piece` / `gram` / `ml`)
/// - Khata customer balances in integer `paise` (credits positive, repayments negative)
class PNCounter {
  factory PNCounter({
    GCounter? positive,
    GCounter? negative,
  }) {
    final pos = positive ?? const GCounter._empty();
    final neg = negative ?? const GCounter._empty();
    if (pos.isZero && neg.isZero) {
      return const PNCounter._empty();
    }
    return PNCounter._(positive: pos, negative: neg);
  }

  const PNCounter._({
    required this.positive,
    required this.negative,
  });

  const PNCounter._empty()
      : positive = const GCounter._empty(),
        negative = const GCounter._empty();

  factory PNCounter.fromJson(Map<String, dynamic> json) {
    final rawPos = json['positive'];
    final rawNeg = json['negative'];
    if (rawPos is! Map<String, dynamic> || rawNeg is! Map<String, dynamic>) {
      throw const ValidationFailure(
        'PNCounter JSON must contain positive and negative GCounter objects.',
      );
    }
    return PNCounter(
      positive: GCounter.fromJson(rawPos),
      negative: GCounter.fromJson(rawNeg),
    );
  }

  final GCounter positive;
  final GCounter negative;

  bool get isZeroState => positive.isZero && negative.isZero;

  /// Converged net signed integer value (`positive - negative`).
  int get value => positive.value - negative.value;

  int get totalAdded => positive.value;
  int get totalSubtracted => negative.value;

  /// Records a non-negative increment on [nodeId].
  PNCounter add(String nodeId, int amount) {
    _requireNonNegativeInt(amount, 'PNCounter add');
    if (amount == 0) return this;
    return PNCounter(
      positive: positive.increment(nodeId, amount),
      negative: negative,
    );
  }

  /// Records a non-negative deduction on [nodeId].
  PNCounter subtract(String nodeId, int amount) {
    _requireNonNegativeInt(amount, 'PNCounter subtract');
    if (amount == 0) return this;
    return PNCounter(
      positive: positive,
      negative: negative.increment(nodeId, amount),
    );
  }

  /// Applies a signed integer delta (`> 0` adds, `< 0` subtracts, `0` no-op).
  PNCounter applyDelta(String nodeId, int delta) {
    if (delta == 0) return this;
    if (delta > 0) return add(nodeId, delta);
    return subtract(nodeId, -delta);
  }

  /// Least upper bound merging both `positive` and `negative` vectors.
  PNCounter merge(PNCounter other) {
    if (other.isZeroState) return this;
    if (isZeroState) return other;
    return PNCounter(
      positive: positive.merge(other.positive),
      negative: negative.merge(other.negative),
    );
  }

  /// Minimal delta needed to bring [baseline] up to `this ⊔ baseline`.
  PNCounter deltaSince(PNCounter baseline) {
    final posDelta = positive.deltaSince(baseline.positive);
    final negDelta = negative.deltaSince(baseline.negative);
    return PNCounter(positive: posDelta, negative: negDelta);
  }

  CrdtPartialOrder compareOrder(PNCounter other) {
    final posOrder = positive.compareOrder(other.positive);
    final negOrder = negative.compareOrder(other.negative);
    if (posOrder == CrdtPartialOrder.equal &&
        negOrder == CrdtPartialOrder.equal) {
      return CrdtPartialOrder.equal;
    }
    final thisLeqOther = (posOrder == CrdtPartialOrder.equal ||
            posOrder == CrdtPartialOrder.lessThan) &&
        (negOrder == CrdtPartialOrder.equal ||
            negOrder == CrdtPartialOrder.lessThan);
    if (thisLeqOther) return CrdtPartialOrder.lessThan;

    final thisGeqOther = (posOrder == CrdtPartialOrder.equal ||
            posOrder == CrdtPartialOrder.greaterThan) &&
        (negOrder == CrdtPartialOrder.equal ||
            negOrder == CrdtPartialOrder.greaterThan);
    if (thisGeqOther) return CrdtPartialOrder.greaterThan;

    return CrdtPartialOrder.concurrent;
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'positive': positive.toJson(),
        'negative': negative.toJson(),
      };

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is PNCounter &&
        other.positive == positive &&
        other.negative == negative;
  }

  @override
  int get hashCode => Object.hash(positive, negative);

  @override
  String toString() =>
      'PNCounter(value: $value, +${positive.value}/-${negative.value})';
}

/// Shared key-indexed collection of [PNCounter] instances supporting join-merge
/// and minimal delta extraction (`Phase 102`).
abstract class KeyedPNCounterMap<Self extends KeyedPNCounterMap<Self>> {
  const KeyedPNCounterMap(this.counters);

  final Map<int, PNCounter> counters;

  bool get isEmpty => counters.isEmpty;

  Iterable<int> get entityIds => counters.keys;

  int valueOf(int entityId) => counters[entityId]?.value ?? 0;

  PNCounter counterOf(int entityId) =>
      counters[entityId] ?? const PNCounter._empty();

  Map<int, PNCounter> applyCounterDelta(
    int entityId,
    String nodeId,
    int delta,
  ) {
    if (entityId <= 0) {
      throw ValidationFailure('Entity id must be positive, got $entityId.');
    }
    if (delta == 0) return counters;
    final current = counters[entityId] ?? const PNCounter._empty();
    final updated = current.applyDelta(nodeId, delta);
    final next = Map<int, PNCounter>.from(counters);
    if (updated.isZeroState) {
      next.remove(entityId);
    } else {
      next[entityId] = updated;
    }
    return Map<int, PNCounter>.unmodifiable(next);
  }

  Map<int, PNCounter> mergeCounters(Map<int, PNCounter> other) {
    if (other.isEmpty) return counters;
    if (counters.isEmpty) return other;
    final merged = Map<int, PNCounter>.from(counters);
    for (final entry in other.entries) {
      final existing = merged[entry.key];
      final combined =
          existing == null ? entry.value : existing.merge(entry.value);
      if (!combined.isZeroState) {
        merged[entry.key] = combined;
      }
    }
    return Map<int, PNCounter>.unmodifiable(merged);
  }

  Map<int, PNCounter> deltaCountersSince(Map<int, PNCounter> baseline) {
    if (counters.isEmpty) return const <int, PNCounter>{};
    final diff = <int, PNCounter>{};
    for (final entry in counters.entries) {
      final base = baseline[entry.key] ?? const PNCounter._empty();
      final delta = entry.value.deltaSince(base);
      if (!delta.isZeroState) {
        diff[entry.key] = delta;
      }
    }
    return Map<int, PNCounter>.unmodifiable(diff);
  }

  Map<String, dynamic> encodeCountersJson() {
    final sortedIds = counters.keys.toList()..sort();
    return <String, dynamic>{
      for (final id in sortedIds) id.toString(): counters[id]!.toJson(),
    };
  }

  static Map<int, PNCounter> decodeCountersJson(Map<String, dynamic> json) {
    final decoded = <int, PNCounter>{};
    for (final entry in json.entries) {
      final id = int.tryParse(entry.key);
      if (id == null || id <= 0) {
        throw ValidationFailure(
          'Invalid integer entity key "${entry.key}" in CRDT counter map.',
        );
      }
      final rawCounter = entry.value;
      if (rawCounter is! Map<String, dynamic>) {
        throw ValidationFailure(
          'Invalid counter payload for entity #$id.',
        );
      }
      final counter = PNCounter.fromJson(rawCounter);
      if (!counter.isZeroState) {
        decoded[id] = counter;
      }
    }
    return Map<int, PNCounter>.unmodifiable(decoded);
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other.runtimeType != runtimeType || other is! KeyedPNCounterMap) {
      return false;
    }
    if (counters.length != other.counters.length) return false;
    for (final entry in counters.entries) {
      if (other.counters[entry.key] != entry.value) return false;
    }
    return true;
  }

  @override
  int get hashCode {
    final sortedIds = counters.keys.toList()..sort();
    return Object.hashAll(
      <Object>[
        runtimeType,
        ...sortedIds.map((int id) => Object.hash(id, counters[id])),
      ],
    );
  }
}

/// Multi-counter CRDT stock ledger keyed by `productId` using exact integer
/// base units (`piece`, `gram`, `ml`) so concurrent sales never overwrite
/// concurrent restocks (`Phase 102`).
class StockCrdtLedger extends KeyedPNCounterMap<StockCrdtLedger> {
  factory StockCrdtLedger([Map<int, PNCounter> counters = const <int, PNCounter>{}]) {
    return StockCrdtLedger._(Map<int, PNCounter>.unmodifiable(counters));
  }

  const StockCrdtLedger._(super.counters);

  factory StockCrdtLedger.fromJson(Map<String, dynamic> json) {
    return StockCrdtLedger._(KeyedPNCounterMap.decodeCountersJson(json));
  }

  int stockOf(int productId) => valueOf(productId);

  StockCrdtLedger applyOpeningStock({
    required String nodeId,
    required int productId,
    required int qty,
  }) {
    _requireNonNegativeInt(qty, 'Opening stock');
    return StockCrdtLedger._(applyCounterDelta(productId, nodeId, qty));
  }

  StockCrdtLedger applySaleDeduction({
    required String nodeId,
    required int productId,
    required int qty,
  }) {
    if (qty <= 0) {
      throw ValidationFailure('Sale deduction qty must be > 0, got $qty.');
    }
    return StockCrdtLedger._(applyCounterDelta(productId, nodeId, -qty));
  }

  StockCrdtLedger applySaleCancellationRestore({
    required String nodeId,
    required int productId,
    required int qty,
  }) {
    if (qty <= 0) {
      throw ValidationFailure('Cancel restore qty must be > 0, got $qty.');
    }
    return StockCrdtLedger._(applyCounterDelta(productId, nodeId, qty));
  }

  StockCrdtLedger applyRestock({
    required String nodeId,
    required int productId,
    required int qty,
  }) {
    if (qty <= 0) {
      throw ValidationFailure('Restock qty must be > 0, got $qty.');
    }
    return StockCrdtLedger._(applyCounterDelta(productId, nodeId, qty));
  }

  StockCrdtLedger applyAdjustment({
    required String nodeId,
    required int productId,
    required int qtyDelta,
  }) {
    return StockCrdtLedger._(applyCounterDelta(productId, nodeId, qtyDelta));
  }

  StockCrdtLedger merge(StockCrdtLedger other) =>
      StockCrdtLedger._(mergeCounters(other.counters));

  StockCrdtLedger deltaSince(StockCrdtLedger baseline) =>
      StockCrdtLedger._(deltaCountersSince(baseline.counters));

  Map<String, dynamic> toJson() => encodeCountersJson();
}

/// Multi-counter CRDT Khata balance ledger keyed by `customerId` in integer
/// `paise` (`> 0` customer owes shop, `< 0` shop holds customer advance) (`Phase 102`).
class KhataCrdtLedger extends KeyedPNCounterMap<KhataCrdtLedger> {
  factory KhataCrdtLedger([Map<int, PNCounter> counters = const <int, PNCounter>{}]) {
    return KhataCrdtLedger._(Map<int, PNCounter>.unmodifiable(counters));
  }

  const KhataCrdtLedger._(super.counters);

  factory KhataCrdtLedger.fromJson(Map<String, dynamic> json) {
    return KhataCrdtLedger._(KeyedPNCounterMap.decodeCountersJson(json));
  }

  int balancePaiseOf(int customerId) => valueOf(customerId);

  KhataCrdtLedger recordCreditPaise({
    required String nodeId,
    required int customerId,
    required int amountPaise,
  }) {
    if (amountPaise <= 0) {
      throw ValidationFailure(
        'Khata credit amountPaise must be > 0, got $amountPaise.',
      );
    }
    return KhataCrdtLedger._(
      applyCounterDelta(customerId, nodeId, amountPaise),
    );
  }

  KhataCrdtLedger recordRepaymentPaise({
    required String nodeId,
    required int customerId,
    required int amountPaise,
  }) {
    if (amountPaise <= 0) {
      throw ValidationFailure(
        'Khata repayment amountPaise must be > 0, got $amountPaise.',
      );
    }
    return KhataCrdtLedger._(
      applyCounterDelta(customerId, nodeId, -amountPaise),
    );
  }

  KhataCrdtLedger recordCreditReversalPaise({
    required String nodeId,
    required int customerId,
    required int amountPaise,
  }) {
    if (amountPaise <= 0) {
      throw ValidationFailure(
        'Khata reversal amountPaise must be > 0, got $amountPaise.',
      );
    }
    return KhataCrdtLedger._(
      applyCounterDelta(customerId, nodeId, -amountPaise),
    );
  }

  KhataCrdtLedger merge(KhataCrdtLedger other) =>
      KhataCrdtLedger._(mergeCounters(other.counters));

  KhataCrdtLedger deltaSince(KhataCrdtLedger baseline) =>
      KhataCrdtLedger._(deltaCountersSince(baseline.counters));

  Map<String, dynamic> toJson() => encodeCountersJson();
}
