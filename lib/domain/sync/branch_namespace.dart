// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/domain/sync/crdt_counter.dart';

/// Parsed components of a branch-scoped HLC/CRDT `node_id` (`Phase 172`).
///
/// Format: `<storeUid>/b<branchId>/<branchCode>/<rawNodeId>`
/// Deliberately omits `:` so values remain natively valid inside `HlcTimestamp`
/// and `GCounter`/`PnCounter` maps.
class NamespacedNodeId {
  const NamespacedNodeId({
    required this.storeUid,
    required this.branchId,
    required this.branchCode,
    required this.rawNodeId,
    required this.encoded,
    required this.isExplicitNamespace,
  });

  final String storeUid;
  final int branchId;
  final String branchCode;
  final String rawNodeId;
  final String encoded;
  final bool isExplicitNamespace;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is NamespacedNodeId &&
          other.storeUid == storeUid &&
          other.branchId == branchId &&
          other.branchCode == branchCode &&
          other.rawNodeId == rawNodeId &&
          other.encoded == encoded;

  @override
  int get hashCode =>
      Object.hash(storeUid, branchId, branchCode, rawNodeId, encoded);
}

/// Branch identity descriptor shared between local SQLite registry and CRDT sync.
class BranchIdentity {
  const BranchIdentity({
    required this.storeUid,
    required this.branchId,
    required this.branchCode,
    required this.name,
    this.isPrimary = false,
  });

  final String storeUid;
  final int branchId;
  final String branchCode;
  final String name;
  final bool isPrimary;
}

/// Partitioning helpers binding CRDT node identities and counters cleanly to
/// per-branch operational namespaces while sharing global catalog IDs (`Phase 172`).
abstract final class BranchNamespace {
  static const int defaultBranchId = 1;
  static const String defaultStoreUid = 'store-main';
  static const String defaultBranchCode = 'MAIN';

  static final RegExp _storeUidRegex = RegExp(r'^[a-zA-Z0-9_-]{3,40}$');
  static final RegExp _branchCodeRegex = RegExp(r'^[A-Z0-9_-]{2,16}$');
  static final RegExp _rawNodeRegex = RegExp(r'^[a-zA-Z0-9._-]{1,48}$');
  static final RegExp _branchSegmentRegex = RegExp(r'^b(\d+)$');

  /// Derives a deterministic HLC/CRDT-safe `storeUid` from a human shop name.
  static String deriveStoreUid(String shopName) {
    final cleaned = shopName
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    if (cleaned.length >= 3) {
      return cleaned.length <= 32 ? cleaned : cleaned.substring(0, 32);
    }
    return defaultStoreUid;
  }

  /// Normalizes and validates a branch short code (e.g. `MAIN`, `BR02`, `NORTH_1`).
  static String normalizeBranchCode(String raw) {
    final upper = raw.trim().toUpperCase().replaceAll(RegExp(r'\s+'), '-');
    if (!_branchCodeRegex.hasMatch(upper)) {
      throw ValidationFailure(
        'Invalid branch code "$raw": expected 2–16 chars of A-Z, 0-9, _ or -.',
      );
    }
    return upper;
  }

  /// Validates a store UID segment (must not contain `:` or `/`).
  static String validateStoreUid(String raw) {
    final clean = raw.trim();
    if (!_storeUidRegex.hasMatch(clean)) {
      throw ValidationFailure(
        'Invalid storeUid "$raw": expected 3–40 chars of A-Z, a-z, 0-9, _ or -.',
      );
    }
    return clean;
  }

  /// Encodes a canonical branch-scoped `node_id` guaranteed compatible with
  /// [HlcTimestamp] and [GCounter] (contains zero `:` characters).
  static String formatNodeId({
    required String storeUid,
    required int branchId,
    required String branchCode,
    required String rawNodeId,
  }) {
    final cleanStore = validateStoreUid(storeUid);
    if (branchId < 1) {
      throw ValidationFailure('Branch ID must be >= 1, got $branchId.');
    }
    final cleanBranch = normalizeBranchCode(branchCode);
    final cleanNode = rawNodeId.trim();
    if (!_rawNodeRegex.hasMatch(cleanNode)) {
      throw ValidationFailure(
        'Invalid rawNodeId "$rawNodeId": must match [a-zA-Z0-9._-] without ":" or "/".',
      );
    }
    return '$cleanStore/b$branchId/$cleanBranch/$cleanNode';
  }

  /// Parses either a canonical branch-scoped `node_id` or a legacy single-store
  /// bare `node_id` (such as `'counter-local'`, defaulting to `branchId = 1`).
  static NamespacedNodeId parseNodeId(
    String nodeId, {
    String fallbackStoreUid = defaultStoreUid,
    String fallbackBranchCode = defaultBranchCode,
  }) {
    final clean = nodeId.trim();
    if (clean.isEmpty || clean.contains(':')) {
      throw ValidationFailure(
        'CRDT nodeId must be non-empty and must not contain ":": "$nodeId".',
      );
    }

    final parts = clean.split('/');
    if (parts.length == 4) {
      final store = validateStoreUid(parts[0]);
      final branchMatch = _branchSegmentRegex.firstMatch(parts[1]);
      if (branchMatch == null) {
        throw ValidationFailure(
          'Malformed branch segment in nodeId "$nodeId".',
        );
      }
      final branchId = int.parse(branchMatch.group(1)!);
      if (branchId < 1) {
        throw ValidationFailure('Branch ID in nodeId must be >= 1: "$nodeId".');
      }
      final code = normalizeBranchCode(parts[2]);
      final raw = parts[3].trim();
      if (!_rawNodeRegex.hasMatch(raw)) {
        throw ValidationFailure('Malformed counter node segment in "$nodeId".');
      }
      return NamespacedNodeId(
        storeUid: store,
        branchId: branchId,
        branchCode: code,
        rawNodeId: raw,
        encoded: clean,
        isExplicitNamespace: true,
      );
    }

    if (parts.length == 1 && _rawNodeRegex.hasMatch(parts[0])) {
      return NamespacedNodeId(
        storeUid: fallbackStoreUid,
        branchId: defaultBranchId,
        branchCode: fallbackBranchCode,
        rawNodeId: parts[0],
        encoded: clean,
        isExplicitNamespace: false,
      );
    }

    throw ValidationFailure('Unrecognized branch nodeId format: "$nodeId".');
  }

  /// Returns `true` when [nodeId] belongs to [branchId] (and [storeUid] if explicit).
  static bool belongsToBranch(
    String nodeId, {
    required int branchId,
    String? storeUid,
  }) {
    try {
      final parsed = parseNodeId(nodeId);
      if (parsed.branchId != branchId) return false;
      if (storeUid != null &&
          parsed.isExplicitNamespace &&
          parsed.storeUid != storeUid.trim()) {
        return false;
      }
      return true;
    } on ValidationFailure {
      return false;
    }
  }

  /// Extracts integer net delta in a [PNCounter] attributable solely to [branchId].
  static int branchValueFromPnCounter(
    PNCounter counter, {
    required int branchId,
    String? storeUid,
  }) {
    var net = 0;
    for (final entry in counter.positive.counts.entries) {
      if (belongsToBranch(entry.key, branchId: branchId, storeUid: storeUid)) {
        net += entry.value;
      }
    }
    for (final entry in counter.negative.counts.entries) {
      if (belongsToBranch(entry.key, branchId: branchId, storeUid: storeUid)) {
        net -= entry.value;
      }
    }
    return net;
  }

  /// Projects a merged multi-branch [StockCrdtLedger] into isolated per-branch
  /// stock quantities (`Map<branchId, Map<productId, stockQty>>`) while keeping
  /// global catalog [productId]s unified.
  static Map<int, Map<int, int>> partitionStockByBranch(
    StockCrdtLedger ledger, {
    String? storeUid,
  }) {
    final result = <int, Map<int, int>>{};
    for (final productEntry in ledger.counters.entries) {
      final productId = productEntry.key;
      final counter = productEntry.value;
      final touchedBranches = <int>{};
      for (final node in counter.positive.counts.keys) {
        final parsed = parseNodeId(node);
        if (storeUid == null ||
            !parsed.isExplicitNamespace ||
            parsed.storeUid == storeUid) {
          touchedBranches.add(parsed.branchId);
        }
      }
      for (final node in counter.negative.counts.keys) {
        final parsed = parseNodeId(node);
        if (storeUid == null ||
            !parsed.isExplicitNamespace ||
            parsed.storeUid == storeUid) {
          touchedBranches.add(parsed.branchId);
        }
      }
      for (final branchId in touchedBranches) {
        final qty = branchValueFromPnCounter(
          counter,
          branchId: branchId,
          storeUid: storeUid,
        );
        result.putIfAbsent(branchId, () => <int, int>{})[productId] = qty;
      }
    }
    return Map<int, Map<int, int>>.unmodifiable(
      result.map(
        (int k, Map<int, int> v) =>
            MapEntry<int, Map<int, int>>(k, Map<int, int>.unmodifiable(v)),
      ),
    );
  }
}
