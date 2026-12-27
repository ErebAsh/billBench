// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/sync/hlc.dart';
import 'package:billbench/core/sync/uuid_v7.dart';
import 'package:billbench/domain/sync/crdt_counter.dart';
import 'package:billbench/domain/sync/crdt_lww_map.dart';

/// Pure-Dart domain event projection input compatible with `EventLogRow` (`Phase 101`).
class CrdtDomainEvent {
  const CrdtDomainEvent({
    required this.eventId,
    required this.entityType,
    required this.entityId,
    required this.eventType,
    required this.hlc,
    required this.payload,
  });

  final String eventId;
  final String entityType;
  final int entityId;
  final String eventType;
  final HlcTimestamp hlc;
  final Map<String, Object?> payload;
}

/// Concurrent field edit captured when two distinct counters update the same
/// catalog or customer attribute within the concurrency window (`Phase 102`/`105`).
class CrdtConcurrentFieldEdit {
  const CrdtConcurrentFieldEdit({
    required this.entityType,
    required this.entityId,
    required this.fieldName,
    required this.winningValue,
    required this.winningHlc,
    required this.overriddenValue,
    required this.overriddenHlc,
  });

  final String entityType;
  final int entityId;
  final String fieldName;
  final Object? winningValue;
  final HlcTimestamp winningHlc;
  final Object? overriddenValue;
  final HlcTimestamp overriddenHlc;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is CrdtConcurrentFieldEdit &&
        other.entityType == entityType &&
        other.entityId == entityId &&
        other.fieldName == fieldName &&
        other.winningValue == winningValue &&
        other.winningHlc == winningHlc &&
        other.overriddenValue == overriddenValue &&
        other.overriddenHlc == overriddenHlc;
  }

  @override
  int get hashCode => Object.hash(
        entityType,
        entityId,
        fieldName,
        winningValue,
        winningHlc,
        overriddenValue,
        overriddenHlc,
      );
}

/// Immutable state-based CRDT snapshot combining inventory counters, Khata
/// paise counters, catalog metadata, customer metadata, and applied `UUIDv7`
/// event IDs (`Phase 102`).
class CounterReplicaState {
  factory CounterReplicaState({
    HlcTimestamp? highWaterHlc,
    StockCrdtLedger? stockLedger,
    KhataCrdtLedger? khataLedger,
    Map<int, ProductCatalogCrdtRecord> products =
        const <int, ProductCatalogCrdtRecord>{},
    Map<int, CustomerMetadataCrdtRecord> customers =
        const <int, CustomerMetadataCrdtRecord>{},
    Set<String> appliedEventIds = const <String>{},
  }) {
    return CounterReplicaState._(
      highWaterHlc: highWaterHlc,
      stockLedger: stockLedger ?? StockCrdtLedger(),
      khataLedger: khataLedger ?? KhataCrdtLedger(),
      products: Map<int, ProductCatalogCrdtRecord>.unmodifiable(products),
      customers: Map<int, CustomerMetadataCrdtRecord>.unmodifiable(customers),
      appliedEventIds: Set<String>.unmodifiable(
        appliedEventIds.map((String id) => id.trim().toLowerCase()),
      ),
    );
  }

  const CounterReplicaState._({
    required this.highWaterHlc,
    required this.stockLedger,
    required this.khataLedger,
    required this.products,
    required this.customers,
    required this.appliedEventIds,
  });

  factory CounterReplicaState.empty() => CounterReplicaState();

  factory CounterReplicaState.fromJson(Map<String, dynamic> json) {
    final rawHlc = json['highWaterHlc'];
    final rawProducts =
        json['products'] as Map<String, dynamic>? ?? const <String, dynamic>{};
    final rawCustomers =
        json['customers'] as Map<String, dynamic>? ?? const <String, dynamic>{};
    final rawEvents = json['appliedEventIds'] as List<dynamic>? ?? const <dynamic>[];

    final products = <int, ProductCatalogCrdtRecord>{};
    for (final entry in rawProducts.entries) {
      final id = int.tryParse(entry.key);
      if (id == null || id <= 0) {
        throw ValidationFailure('Invalid product key "${entry.key}".');
      }
      products[id] = ProductCatalogCrdtRecord.fromJson(
        entry.value as Map<String, dynamic>,
      );
    }

    final customers = <int, CustomerMetadataCrdtRecord>{};
    for (final entry in rawCustomers.entries) {
      final id = int.tryParse(entry.key);
      if (id == null || id <= 0) {
        throw ValidationFailure('Invalid customer key "${entry.key}".');
      }
      customers[id] = CustomerMetadataCrdtRecord.fromJson(
        entry.value as Map<String, dynamic>,
      );
    }

    return CounterReplicaState(
      highWaterHlc: rawHlc is Map<String, dynamic>
          ? HlcTimestamp.fromJson(rawHlc)
          : null,
      stockLedger: StockCrdtLedger.fromJson(
        json['stockLedger'] as Map<String, dynamic>? ?? const <String, dynamic>{},
      ),
      khataLedger: KhataCrdtLedger.fromJson(
        json['khataLedger'] as Map<String, dynamic>? ?? const <String, dynamic>{},
      ),
      products: products,
      customers: customers,
      appliedEventIds: rawEvents.cast<String>().toSet(),
    );
  }

  final HlcTimestamp? highWaterHlc;
  final StockCrdtLedger stockLedger;
  final KhataCrdtLedger khataLedger;
  final Map<int, ProductCatalogCrdtRecord> products;
  final Map<int, CustomerMetadataCrdtRecord> customers;
  final Set<String> appliedEventIds;

  bool hasAppliedEvent(String eventId) =>
      appliedEventIds.contains(eventId.trim().toLowerCase());

  int stockOf(int productId) => stockLedger.stockOf(productId);
  int balancePaiseOf(int customerId) => khataLedger.balancePaiseOf(customerId);

  CounterReplicaState copyWith({
    HlcTimestamp? highWaterHlc,
    StockCrdtLedger? stockLedger,
    KhataCrdtLedger? khataLedger,
    Map<int, ProductCatalogCrdtRecord>? products,
    Map<int, CustomerMetadataCrdtRecord>? customers,
    Set<String>? appliedEventIds,
  }) {
    final nextHlc = switch ((this.highWaterHlc, highWaterHlc)) {
      (null, final HlcTimestamp? right) => right,
      (final HlcTimestamp left, null) => left,
      (final HlcTimestamp left, final HlcTimestamp right) =>
        left.compareTo(right) >= 0 ? left : right,
    };
    return CounterReplicaState(
      highWaterHlc: nextHlc,
      stockLedger: stockLedger ?? this.stockLedger,
      khataLedger: khataLedger ?? this.khataLedger,
      products: products ?? this.products,
      customers: customers ?? this.customers,
      appliedEventIds: appliedEventIds ?? this.appliedEventIds,
    );
  }

  Map<String, dynamic> toJson() {
    final sortedProductIds = products.keys.toList()..sort();
    final sortedCustomerIds = customers.keys.toList()..sort();
    final sortedEventIds = appliedEventIds.toList()..sort();
    return <String, dynamic>{
      'highWaterHlc': highWaterHlc?.toJson(),
      'stockLedger': stockLedger.toJson(),
      'khataLedger': khataLedger.toJson(),
      'products': <String, dynamic>{
        for (final id in sortedProductIds)
          id.toString(): products[id]!.toJson(),
      },
      'customers': <String, dynamic>{
        for (final id in sortedCustomerIds)
          id.toString(): customers[id]!.toJson(),
      },
      'appliedEventIds': sortedEventIds,
    };
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! CounterReplicaState) return false;
    if (other.highWaterHlc != highWaterHlc ||
        other.stockLedger != stockLedger ||
        other.khataLedger != khataLedger ||
        other.products.length != products.length ||
        other.customers.length != customers.length ||
        other.appliedEventIds.length != appliedEventIds.length) {
      return false;
    }
    for (final entry in products.entries) {
      if (other.products[entry.key] != entry.value) return false;
    }
    for (final entry in customers.entries) {
      if (other.customers[entry.key] != entry.value) return false;
    }
    return appliedEventIds.containsAll(other.appliedEventIds);
  }

  @override
  int get hashCode {
    final sortedP = products.keys.toList()..sort();
    final sortedC = customers.keys.toList()..sort();
    final sortedE = appliedEventIds.toList()..sort();
    return Object.hash(
      highWaterHlc,
      stockLedger,
      khataLedger,
      Object.hashAll(sortedP.map((int id) => Object.hash(id, products[id]))),
      Object.hashAll(sortedC.map((int id) => Object.hash(id, customers[id]))),
      Object.hashAll(sortedE),
    );
  }
}

/// Diagnostic summary emitted alongside a converged [CounterReplicaState].
class CrdtMergeReport {
  const CrdtMergeReport({
    required this.mergedState,
    required this.mergedStockEntities,
    required this.mergedKhataEntities,
    required this.mergedProductEntities,
    required this.mergedCustomerEntities,
    required this.concurrentFieldEdits,
    required this.sharedEventOverlapCount,
  });

  final CounterReplicaState mergedState;
  final int mergedStockEntities;
  final int mergedKhataEntities;
  final int mergedProductEntities;
  final int mergedCustomerEntities;
  final List<CrdtConcurrentFieldEdit> concurrentFieldEdits;
  final int sharedEventOverlapCount;
}

/// Result of verifying replica convergence across a pool of counter states.
class CrdtConvergenceCheck {
  const CrdtConvergenceCheck({
    required this.converged,
    required this.permutationCount,
    required this.canonicalState,
  });

  final bool converged;
  final int permutationCount;
  final CounterReplicaState canonicalState;
}

/// Algebraic state-based CRDT merge engine guaranteeing **associativity**,
/// **commutativity**, and **idempotency** across BillBench multi-counter sync
/// (`Phase 102`).
class CrdtMergeEngine {
  const CrdtMergeEngine();

  /// Joins [left] and [right] into their unique least upper bound state.
  CounterReplicaState merge(
    CounterReplicaState left,
    CounterReplicaState right,
  ) {
    final nextHlc = _joinHlc(left.highWaterHlc, right.highWaterHlc);
    final nextStock = left.stockLedger.merge(right.stockLedger);
    final nextKhata = left.khataLedger.merge(right.khataLedger);
    final nextProducts = _mergeRecords<ProductCatalogCrdtRecord>(
      left.products,
      right.products,
      (ProductCatalogCrdtRecord a, ProductCatalogCrdtRecord b) => a.merge(b),
    );
    final nextCustomers = _mergeRecords<CustomerMetadataCrdtRecord>(
      left.customers,
      right.customers,
      (CustomerMetadataCrdtRecord a, CustomerMetadataCrdtRecord b) => a.merge(b),
    );
    final nextEvents = <String>{
      ...left.appliedEventIds,
      ...right.appliedEventIds,
    };

    return CounterReplicaState(
      highWaterHlc: nextHlc,
      stockLedger: nextStock,
      khataLedger: nextKhata,
      products: nextProducts,
      customers: nextCustomers,
      appliedEventIds: nextEvents,
    );
  }

  /// Joins an arbitrary collection of counter states into one converged state.
  CounterReplicaState mergeAll(Iterable<CounterReplicaState> states) {
    var acc = CounterReplicaState.empty();
    for (final state in states) {
      acc = merge(acc, state);
    }
    return acc;
  }

  /// Merges [local] and [remote] while flagging concurrent edits to sensitive
  /// fields (such as product price or customer credit limit) within
  /// [concurrencyWindowMs] across distinct nodes.
  CrdtMergeReport mergeWithReport(
    CounterReplicaState local,
    CounterReplicaState remote, {
    int concurrencyWindowMs = 60000,
  }) {
    if (concurrencyWindowMs < 0) {
      throw const ValidationFailure('concurrencyWindowMs must be >= 0.');
    }

    final conflicts = <CrdtConcurrentFieldEdit>[];
    for (final entry in local.products.entries) {
      final remoteRecord = remote.products[entry.key];
      if (remoteRecord == null) continue;
      _collectLwwConflicts(
        entityType: 'product',
        entityId: entry.key,
        left: entry.value.fields,
        right: remoteRecord.fields,
        concurrencyWindowMs: concurrencyWindowMs,
        out: conflicts,
      );
    }
    for (final entry in local.customers.entries) {
      final remoteRecord = remote.customers[entry.key];
      if (remoteRecord == null) continue;
      _collectLwwConflicts(
        entityType: 'customer',
        entityId: entry.key,
        left: entry.value.fields,
        right: remoteRecord.fields,
        concurrencyWindowMs: concurrencyWindowMs,
        out: conflicts,
      );
    }

    conflicts.sort((CrdtConcurrentFieldEdit a, CrdtConcurrentFieldEdit b) {
      final typeCmp = a.entityType.compareTo(b.entityType);
      if (typeCmp != 0) return typeCmp;
      final idCmp = a.entityId.compareTo(b.entityId);
      if (idCmp != 0) return idCmp;
      return a.fieldName.compareTo(b.fieldName);
    });

    final overlap = local.appliedEventIds
        .where((String id) => remote.appliedEventIds.contains(id))
        .length;

    final merged = merge(local, remote);
    return CrdtMergeReport(
      mergedState: merged,
      mergedStockEntities: merged.stockLedger.entityIds.length,
      mergedKhataEntities: merged.khataLedger.entityIds.length,
      mergedProductEntities: merged.products.length,
      mergedCustomerEntities: merged.customers.length,
      concurrentFieldEdits: List<CrdtConcurrentFieldEdit>.unmodifiable(conflicts),
      sharedEventOverlapCount: overlap,
    );
  }

  /// Extracts a compact delta-state containing only updates in [fullState] that
  /// are absent from or newer than [peerBaseline].
  CounterReplicaState extractDelta(
    CounterReplicaState fullState,
    CounterReplicaState peerBaseline,
  ) {
    final stockDelta = fullState.stockLedger.deltaSince(peerBaseline.stockLedger);
    final khataDelta = fullState.khataLedger.deltaSince(peerBaseline.khataLedger);

    final productDelta = <int, ProductCatalogCrdtRecord>{};
    for (final entry in fullState.products.entries) {
      final diff = entry.value.deltaSince(peerBaseline.products[entry.key]);
      if (diff != null) {
        productDelta[entry.key] = diff;
      }
    }

    final customerDelta = <int, CustomerMetadataCrdtRecord>{};
    for (final entry in fullState.customers.entries) {
      final diff = entry.value.deltaSince(peerBaseline.customers[entry.key]);
      if (diff != null) {
        customerDelta[entry.key] = diff;
      }
    }

    final newEvents = fullState.appliedEventIds
        .where((String id) => !peerBaseline.appliedEventIds.contains(id))
        .toSet();

    return CounterReplicaState(
      highWaterHlc: fullState.highWaterHlc,
      stockLedger: stockDelta,
      khataLedger: khataDelta,
      products: productDelta,
      customers: customerDelta,
      appliedEventIds: newEvents,
    );
  }

  /// Idempotently projects a Phase 101 [CrdtDomainEvent] onto [state].
  ///
  /// Repeated folding of the same `eventId` is a strict no-op, ensuring
  /// replay safety over flaky LAN sync retries.
  CounterReplicaState foldEvent(
    CounterReplicaState state,
    CrdtDomainEvent event,
  ) {
    final normalizedId = event.eventId.trim().toLowerCase();
    if (!UuidV7Generator.isValid(normalizedId)) {
      throw ValidationFailure(
        'Cannot fold event with invalid UUIDv7 eventId "${event.eventId}".',
      );
    }
    if (state.hasAppliedEvent(normalizedId)) {
      return state;
    }

    var stock = state.stockLedger;
    var khata = state.khataLedger;
    final products = Map<int, ProductCatalogCrdtRecord>.from(state.products);
    final customers =
        Map<int, CustomerMetadataCrdtRecord>.from(state.customers);
    final nodeId = event.hlc.nodeId;

    switch (event.eventType) {
      case 'stock.adjusted':
        final productId = (event.payload['productId'] as int?) ?? event.entityId;
        final qtyDelta = event.payload['qtyDelta'] as int? ?? 0;
        stock = stock.applyAdjustment(
          nodeId: nodeId,
          productId: productId,
          qtyDelta: qtyDelta,
        );
      case 'bill.finalized':
        final customerId = event.payload['customerId'] as int?;
        final khataPaise = event.payload['khataPaise'] as int? ?? 0;
        if (customerId != null && khataPaise > 0) {
          khata = khata.recordCreditPaise(
            nodeId: nodeId,
            customerId: customerId,
            amountPaise: khataPaise,
          );
        }
        final rawItems = event.payload['items'];
        if (rawItems is List) {
          for (final item in rawItems) {
            if (item is Map<String, Object?>) {
              final pid = item['productId'] as int?;
              final qty = item['qty'] as int?;
              if (pid != null && qty != null && qty > 0) {
                stock = stock.applySaleDeduction(
                  nodeId: nodeId,
                  productId: pid,
                  qty: qty,
                );
              }
            }
          }
        }
      case 'bill.cancelled':
        final customerId = event.payload['customerId'] as int?;
        final reversedPaise = event.payload['khataReversedPaise'] as int? ?? 0;
        if (customerId != null && reversedPaise > 0) {
          khata = khata.recordCreditReversalPaise(
            nodeId: nodeId,
            customerId: customerId,
            amountPaise: reversedPaise,
          );
        }
        final rawRestores = event.payload['restoredItems'];
        if (rawRestores is List) {
          for (final item in rawRestores) {
            if (item is Map<String, Object?>) {
              final pid = item['productId'] as int?;
              final qty = item['qty'] as int?;
              if (pid != null && qty != null && qty > 0) {
                stock = stock.applySaleCancellationRestore(
                  nodeId: nodeId,
                  productId: pid,
                  qty: qty,
                );
              }
            }
          }
        }
      case 'khata.repayment_recorded':
        final customerId = event.payload['customerId'] as int?;
        final amountPaise = event.payload['amountPaise'] as int? ?? 0;
        if (customerId != null && amountPaise > 0) {
          khata = khata.recordRepaymentPaise(
            nodeId: nodeId,
            customerId: customerId,
            amountPaise: amountPaise,
          );
        }
      case 'product.upserted':
        final productId = (event.payload['productId'] as int?) ?? event.entityId;
        final current =
            products[productId] ?? ProductCatalogCrdtRecord(productId: productId);
        products[productId] = current.copyWithUpdates(
          timestamp: event.hlc,
          name: event.payload['name'] as String?,
          localName: event.payload['localName'] as String?,
          clearLocalName: event.payload['clearLocalName'] as bool? ?? false,
          unit: event.payload['unit'] as String?,
          pricePaise: event.payload['pricePaise'] as int?,
          costPaise: event.payload['costPaise'] as int?,
          clearCostPaise: event.payload['clearCostPaise'] as bool? ?? false,
          barcode: event.payload['barcode'] as String?,
          clearBarcode: event.payload['clearBarcode'] as bool? ?? false,
          lowStockQty: event.payload['lowStockQty'] as int?,
          imagePath: event.payload['imagePath'] as String?,
          clearImagePath: event.payload['clearImagePath'] as bool? ?? false,
          active: event.payload['active'] as bool?,
        );
      case 'customer.upserted':
        final customerId = (event.payload['customerId'] as int?) ?? event.entityId;
        final current = customers[customerId] ??
            CustomerMetadataCrdtRecord(customerId: customerId);
        customers[customerId] = current.copyWithUpdates(
          timestamp: event.hlc,
          name: event.payload['name'] as String?,
          phone: event.payload['phone'] as String?,
          clearPhone: event.payload['clearPhone'] as bool? ?? false,
          creditLimitPaise: event.payload['creditLimitPaise'] as int?,
          clearCreditLimit:
              event.payload['clearCreditLimit'] as bool? ?? false,
          isPinned: event.payload['isPinned'] as bool?,
          erased: event.payload['erased'] as bool?,
        );
      default:
        // Unknown or audit-only event types still advance HLC & replay protection.
        break;
    }

    return state.copyWith(
      highWaterHlc: event.hlc,
      stockLedger: stock,
      khataLedger: khata,
      products: products,
      customers: customers,
      appliedEventIds: <String>{...state.appliedEventIds, normalizedId},
    );
  }

  /// Checks whether merging [orderings] (each containing a permutation of the
  /// same replica list) produces identical converged states.
  CrdtConvergenceCheck verifyConvergenceAcrossOrders(
    List<List<CounterReplicaState>> orderings,
  ) {
    if (orderings.isEmpty) {
      return CrdtConvergenceCheck(
        converged: true,
        permutationCount: 0,
        canonicalState: CounterReplicaState.empty(),
      );
    }
    final canonical = mergeAll(orderings.first);
    for (var i = 1; i < orderings.length; i++) {
      final candidate = mergeAll(orderings[i]);
      if (candidate != canonical) {
        return CrdtConvergenceCheck(
          converged: false,
          permutationCount: orderings.length,
          canonicalState: canonical,
        );
      }
    }
    return CrdtConvergenceCheck(
      converged: true,
      permutationCount: orderings.length,
      canonicalState: canonical,
    );
  }

  static HlcTimestamp? _joinHlc(HlcTimestamp? a, HlcTimestamp? b) {
    if (a == null) return b;
    if (b == null) return a;
    return a.compareTo(b) >= 0 ? a : b;
  }

  static Map<int, T> _mergeRecords<T>(
    Map<int, T> left,
    Map<int, T> right,
    T Function(T a, T b) join,
  ) {
    if (right.isEmpty) return left;
    if (left.isEmpty) return right;
    final merged = Map<int, T>.from(left);
    for (final entry in right.entries) {
      final existing = merged[entry.key];
      merged[entry.key] =
          existing == null ? entry.value : join(existing, entry.value);
    }
    return Map<int, T>.unmodifiable(merged);
  }

  static void _collectLwwConflicts({
    required String entityType,
    required int entityId,
    required LwwMap<Object?> left,
    required LwwMap<Object?> right,
    required int concurrencyWindowMs,
    required List<CrdtConcurrentFieldEdit> out,
  }) {
    for (final entry in left.entries.entries) {
      final other = right.entryFor(entry.key);
      if (other == null) continue;
      final a = entry.value;
      final b = other;
      if (a.timestamp.nodeId == b.timestamp.nodeId) continue;
      final diffMs = (a.timestamp.physicalMs - b.timestamp.physicalMs).abs();
      if (diffMs > concurrencyWindowMs) continue;
      if (a.deleted == b.deleted && a.value == b.value) continue;

      final winner = a.merge(b);
      final loser = identical(winner, a) ? b : a;
      out.add(
        CrdtConcurrentFieldEdit(
          entityType: entityType,
          entityId: entityId,
          fieldName: entry.key,
          winningValue: winner.deleted ? null : winner.value,
          winningHlc: winner.timestamp,
          overriddenValue: loser.deleted ? null : loser.value,
          overriddenHlc: loser.timestamp,
        ),
      );
    }
  }
}
