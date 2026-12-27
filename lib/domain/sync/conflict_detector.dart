// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/sync/hlc.dart';
import 'package:billbench/core/sync/uuid_v7.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/repositories/event_log_repository.dart';
import 'package:billbench/domain/sync/crdt_lww_map.dart';
import 'package:billbench/domain/sync/crdt_merge_engine.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Which side of a concurrent multi-counter conflict the shop owner picked (`Phase 105`).
enum ConflictResolutionChoice {
  keepLocal,
  acceptRemote,
  customValue,
}

/// Lifecycle status of a staged counter conflict.
enum StagedConflictStatus {
  pending,
  resolved,
}

/// Immutable side-by-side conflict candidate staging concurrent counter edits
/// (such as product prices, cost prices, active toggles, or customer credit
/// limits) for explicit owner review (`Phase 105`).
class StagedSyncConflict {
  const StagedSyncConflict({
    required this.conflictId,
    required this.entityType,
    required this.entityId,
    required this.entityLabel,
    required this.fieldName,
    required this.fieldLabel,
    required this.localValue,
    required this.localHlc,
    required this.remoteValue,
    required this.remoteHlc,
    required this.autoSelectedWinnerSide,
    required this.detectedAtMs,
    this.status = StagedConflictStatus.pending,
    this.chosenResolution,
    this.resolvedValue,
    this.resolutionHlc,
    this.resolutionEventId,
  });

  final String conflictId;
  final String entityType; // 'product' or 'customer'
  final int entityId;
  final String entityLabel;
  final String fieldName;
  final String fieldLabel;
  final Object? localValue;
  final HlcTimestamp localHlc;
  final Object? remoteValue;
  final HlcTimestamp remoteHlc;
  final ConflictResolutionChoice autoSelectedWinnerSide;
  final int detectedAtMs;
  final StagedConflictStatus status;
  final ConflictResolutionChoice? chosenResolution;
  final Object? resolvedValue;
  final HlcTimestamp? resolutionHlc;
  final String? resolutionEventId;

  bool get isPriceOrCreditConflict =>
      fieldName == ProductCatalogCrdtRecord.fieldPricePaise ||
      fieldName == ProductCatalogCrdtRecord.fieldCostPaise ||
      fieldName == CustomerMetadataCrdtRecord.fieldCreditLimitPaise;

  String get localDisplayValue => formatFieldValue(fieldName, localValue);
  String get remoteDisplayValue => formatFieldValue(fieldName, remoteValue);
  String get resolvedDisplayValue => formatFieldValue(fieldName, resolvedValue);

  StagedSyncConflict copyWith({
    StagedConflictStatus? status,
    ConflictResolutionChoice? chosenResolution,
    Object? resolvedValue,
    HlcTimestamp? resolutionHlc,
    String? resolutionEventId,
  }) {
    return StagedSyncConflict(
      conflictId: conflictId,
      entityType: entityType,
      entityId: entityId,
      entityLabel: entityLabel,
      fieldName: fieldName,
      fieldLabel: fieldLabel,
      localValue: localValue,
      localHlc: localHlc,
      remoteValue: remoteValue,
      remoteHlc: remoteHlc,
      autoSelectedWinnerSide: autoSelectedWinnerSide,
      detectedAtMs: detectedAtMs,
      status: status ?? this.status,
      chosenResolution: chosenResolution ?? this.chosenResolution,
      resolvedValue: resolvedValue ?? this.resolvedValue,
      resolutionHlc: resolutionHlc ?? this.resolutionHlc,
      resolutionEventId: resolutionEventId ?? this.resolutionEventId,
    );
  }

  static String formatFieldValue(String fieldName, Object? value) {
    if (value == null) return 'Not set';
    if (fieldName == ProductCatalogCrdtRecord.fieldPricePaise ||
        fieldName == ProductCatalogCrdtRecord.fieldCostPaise ||
        fieldName == CustomerMetadataCrdtRecord.fieldCreditLimitPaise) {
      if (value is int) {
        final rupees = value ~/ 100;
        final paise = (value % 100).abs().toString().padLeft(2, '0');
        return '₹$rupees.$paise';
      }
    }
    if (value is bool) {
      return value ? 'Enabled' : 'Disabled';
    }
    return value.toString();
  }
}

/// Summary returned after committing an owner-selected conflict resolution (`Phase 105`).
class ConflictResolutionOutcome {
  const ConflictResolutionOutcome({
    required this.resolvedConflict,
    required this.committedEvent,
    required this.updatedReplicaState,
  });

  final StagedSyncConflict resolvedConflict;
  final CrdtDomainEvent committedEvent;
  final CounterReplicaState updatedReplicaState;
}

/// Detects concurrent catalog price & customer credit-limit edits across offline
/// counters, stages side-by-side diff cards, and commits owner-selected
/// resolutions as new HLC-stamped [CrdtDomainEvent]s (`Phase 105`).
class ConflictDetector {
  ConflictDetector({
    required this.hlcClock,
    UuidV7Generator? uuidGenerator,
    this.mergeEngine = const CrdtMergeEngine(),
    this.clock = const SystemClock(),
    this.defaultConcurrencyWindowMs = 60000,
    this.sensitiveFieldsOnly = true,
  }) : uuidGenerator = uuidGenerator ??
            UuidV7Generator(
              nowMs: () => clock.now().toUtc().millisecondsSinceEpoch,
            );

  static const Set<String> defaultSensitiveFields = <String>{
    ProductCatalogCrdtRecord.fieldPricePaise,
    ProductCatalogCrdtRecord.fieldCostPaise,
    ProductCatalogCrdtRecord.fieldActive,
    ProductCatalogCrdtRecord.fieldBarcode,
    CustomerMetadataCrdtRecord.fieldCreditLimitPaise,
    CustomerMetadataCrdtRecord.fieldIsPinned,
    CustomerMetadataCrdtRecord.fieldErased,
  };

  final HybridLogicalClock hlcClock;
  final UuidV7Generator uuidGenerator;
  final CrdtMergeEngine mergeEngine;
  final AppClock clock;
  final int defaultConcurrencyWindowMs;
  final bool sensitiveFieldsOnly;

  /// Scans [local] and [remote] CRDT states for concurrent edits across distinct
  /// counter nodes and produces staged side-by-side diff candidates.
  List<StagedSyncConflict> detectConcurrentConflicts({
    required CounterReplicaState local,
    required CounterReplicaState remote,
    int? concurrencyWindowMs,
  }) {
    final windowMs = concurrencyWindowMs ?? defaultConcurrencyWindowMs;
    final report = mergeEngine.mergeWithReport(
      local,
      remote,
      concurrencyWindowMs: windowMs,
    );
    final nowMs = clock.now().toUtc().millisecondsSinceEpoch;
    final staged = <StagedSyncConflict>[];

    for (final edit in report.concurrentFieldEdits) {
      if (sensitiveFieldsOnly &&
          !defaultSensitiveFields.contains(edit.fieldName)) {
        continue;
      }

      final (localVal, localTs, remoteVal, remoteTs, autoWinnerSide) =
          _resolveLocalVsRemoteSides(
        local: local,
        remote: remote,
        edit: edit,
      );

      final entityLabel = _resolveEntityLabel(
        entityType: edit.entityType,
        entityId: edit.entityId,
        local: local,
        remote: remote,
      );

      staged.add(
        StagedSyncConflict(
          conflictId:
              '${edit.entityType}:${edit.entityId}:${edit.fieldName}:'
              '${localTs.encode()}|${remoteTs.encode()}',
          entityType: edit.entityType,
          entityId: edit.entityId,
          entityLabel: entityLabel,
          fieldName: edit.fieldName,
          fieldLabel: _friendlyFieldLabel(edit.fieldName),
          localValue: localVal,
          localHlc: localTs,
          remoteValue: remoteVal,
          remoteHlc: remoteTs,
          autoSelectedWinnerSide: autoWinnerSide,
          detectedAtMs: nowMs,
        ),
      );
    }

    return List<StagedSyncConflict>.unmodifiable(staged);
  }

  /// Resolves a [conflict] using the owner's selected choice and stamps a brand
  /// new causal [HlcTimestamp] event strictly dominating both colliding edits.
  ConflictResolutionOutcome commitResolution({
    required StagedSyncConflict conflict,
    required ConflictResolutionChoice choice,
    required CounterReplicaState currentState,
    Object? customValue,
  }) {
    if (conflict.status == StagedConflictStatus.resolved) {
      throw ValidationFailure(
        'Conflict "${conflict.conflictId}" is already resolved.',
      );
    }

    final Object? chosenValue = switch (choice) {
      ConflictResolutionChoice.keepLocal => conflict.localValue,
      ConflictResolutionChoice.acceptRemote => conflict.remoteValue,
      ConflictResolutionChoice.customValue =>
        _validateCustomValue(conflict.fieldName, customValue),
    };

    // Ensure our new resolution HLC causally dominates both conflicting HLCs.
    hlcClock.fastForwardTo(conflict.localHlc);
    hlcClock.fastForwardTo(conflict.remoteHlc);
    final stampedHlc = hlcClock.send();
    final eventId = uuidGenerator.next();

    final event = _buildResolutionEvent(
      eventId: eventId,
      conflict: conflict,
      chosenValue: chosenValue,
      resolutionHlc: stampedHlc,
      choice: choice,
    );

    final updatedState = mergeEngine.foldEvent(currentState, event);
    final resolved = conflict.copyWith(
      status: StagedConflictStatus.resolved,
      chosenResolution: choice,
      resolvedValue: chosenValue,
      resolutionHlc: stampedHlc,
      resolutionEventId: eventId,
    );

    return ConflictResolutionOutcome(
      resolvedConflict: resolved,
      committedEvent: event,
      updatedReplicaState: updatedState,
    );
  }

  CrdtDomainEvent _buildResolutionEvent({
    required String eventId,
    required StagedSyncConflict conflict,
    required Object? chosenValue,
    required HlcTimestamp resolutionHlc,
    required ConflictResolutionChoice choice,
  }) {
    if (conflict.entityType == 'product') {
      final payload = <String, Object?>{
        'productId': conflict.entityId,
        'conflictId': conflict.conflictId,
        'resolvedByChoice': choice.name,
        'resolvedField': conflict.fieldName,
      };
      switch (conflict.fieldName) {
        case ProductCatalogCrdtRecord.fieldPricePaise:
          payload['pricePaise'] = chosenValue as int;
        case ProductCatalogCrdtRecord.fieldCostPaise:
          if (chosenValue == null) {
            payload['clearCostPaise'] = true;
          } else {
            payload['costPaise'] = chosenValue as int;
          }
        case ProductCatalogCrdtRecord.fieldActive:
          payload['active'] = chosenValue as bool;
        case ProductCatalogCrdtRecord.fieldBarcode:
          if (chosenValue == null) {
            payload['clearBarcode'] = true;
          } else {
            payload['barcode'] = chosenValue as String;
          }
        case ProductCatalogCrdtRecord.fieldName:
          payload['name'] = chosenValue as String;
        case ProductCatalogCrdtRecord.fieldLocalName:
          if (chosenValue == null) {
            payload['clearLocalName'] = true;
          } else {
            payload['localName'] = chosenValue as String;
          }
        case ProductCatalogCrdtRecord.fieldLowStockQty:
          payload['lowStockQty'] = chosenValue as int;
      }
      return CrdtDomainEvent(
        eventId: eventId,
        entityType: 'product',
        entityId: conflict.entityId,
        eventType: 'product.upserted',
        hlc: resolutionHlc,
        payload: payload,
      );
    }

    if (conflict.entityType == 'customer') {
      final payload = <String, Object?>{
        'customerId': conflict.entityId,
        'conflictId': conflict.conflictId,
        'resolvedByChoice': choice.name,
        'resolvedField': conflict.fieldName,
      };
      switch (conflict.fieldName) {
        case CustomerMetadataCrdtRecord.fieldCreditLimitPaise:
          if (chosenValue == null) {
            payload['clearCreditLimit'] = true;
          } else {
            payload['creditLimitPaise'] = chosenValue as int;
          }
        case CustomerMetadataCrdtRecord.fieldIsPinned:
          payload['isPinned'] = chosenValue as bool;
        case CustomerMetadataCrdtRecord.fieldErased:
          payload['erased'] = chosenValue as bool;
        case CustomerMetadataCrdtRecord.fieldName:
          payload['name'] = chosenValue as String;
        case CustomerMetadataCrdtRecord.fieldPhone:
          if (chosenValue == null) {
            payload['clearPhone'] = true;
          } else {
            payload['phone'] = chosenValue as String;
          }
      }
      return CrdtDomainEvent(
        eventId: eventId,
        entityType: 'customer',
        entityId: conflict.entityId,
        eventType: 'customer.upserted',
        hlc: resolutionHlc,
        payload: payload,
      );
    }

    throw ValidationFailure(
      'Unsupported conflict entityType "${conflict.entityType}".',
    );
  }

  static Object? _validateCustomValue(String fieldName, Object? value) {
    if (fieldName == ProductCatalogCrdtRecord.fieldPricePaise ||
        fieldName == ProductCatalogCrdtRecord.fieldLowStockQty) {
      if (value is! int || value < 0) {
        throw ValidationFailure(
          'Custom integer paise/qty for $fieldName must be >= 0.',
        );
      }
      return value;
    }
    if (fieldName == ProductCatalogCrdtRecord.fieldCostPaise ||
        fieldName == CustomerMetadataCrdtRecord.fieldCreditLimitPaise) {
      if (value != null && (value is! int || value < 0)) {
        throw ValidationFailure(
          'Custom integer paise for $fieldName must be null or >= 0.',
        );
      }
      return value;
    }
    return value;
  }

  static (Object?, HlcTimestamp, Object?, HlcTimestamp, ConflictResolutionChoice)
      _resolveLocalVsRemoteSides({
    required CounterReplicaState local,
    required CounterReplicaState remote,
    required CrdtConcurrentFieldEdit edit,
  }) {
    final LwwMapEntry<Object?>? localEntry = edit.entityType == 'product'
        ? local.products[edit.entityId]?.fields.entryFor(edit.fieldName)
        : local.customers[edit.entityId]?.fields.entryFor(edit.fieldName);
    final LwwMapEntry<Object?>? remoteEntry = edit.entityType == 'product'
        ? remote.products[edit.entityId]?.fields.entryFor(edit.fieldName)
        : remote.customers[edit.entityId]?.fields.entryFor(edit.fieldName);

    final localVal =
        localEntry == null || localEntry.deleted ? null : localEntry.value;
    final remoteVal =
        remoteEntry == null || remoteEntry.deleted ? null : remoteEntry.value;
    final localTs = localEntry?.timestamp ?? edit.winningHlc;
    final remoteTs = remoteEntry?.timestamp ?? edit.overriddenHlc;
    final autoSide = localTs == edit.winningHlc
        ? ConflictResolutionChoice.keepLocal
        : ConflictResolutionChoice.acceptRemote;

    return (localVal, localTs, remoteVal, remoteTs, autoSide);
  }

  static String _resolveEntityLabel({
    required String entityType,
    required int entityId,
    required CounterReplicaState local,
    required CounterReplicaState remote,
  }) {
    if (entityType == 'product') {
      final name = local.products[entityId]?.name ?? remote.products[entityId]?.name;
      return name == null ? 'Product #$entityId' : '$name (#$entityId)';
    }
    if (entityType == 'customer') {
      final name =
          local.customers[entityId]?.name ?? remote.customers[entityId]?.name;
      return name == null ? 'Customer #$entityId' : '$name (#$entityId)';
    }
    return '$entityType #$entityId';
  }

  static String _friendlyFieldLabel(String fieldName) {
    return switch (fieldName) {
      ProductCatalogCrdtRecord.fieldPricePaise => 'Selling Price',
      ProductCatalogCrdtRecord.fieldCostPaise => 'Purchase Cost Price',
      ProductCatalogCrdtRecord.fieldActive => 'Catalog Active Status',
      ProductCatalogCrdtRecord.fieldBarcode => 'Barcode',
      CustomerMetadataCrdtRecord.fieldCreditLimitPaise => 'Khata Credit Limit',
      CustomerMetadataCrdtRecord.fieldIsPinned => 'Pinned Customer',
      CustomerMetadataCrdtRecord.fieldErased => 'DPDP Erasure',
      _ => fieldName,
    };
  }
}

/// Mutable state container holding staged & resolved multi-counter conflicts
/// and emitting updates for [ConflictResolutionScreen] (`Phase 105`).
class ConflictResolutionStore {
  ConflictResolutionStore({
    required this.detector,
    CounterReplicaState? initialState,
    this.onResolutionCommitted,
  }) : _replicaState = initialState ?? CounterReplicaState.empty();

  final ConflictDetector detector;
  final Future<void> Function(ConflictResolutionOutcome outcome)?
      onResolutionCommitted;

  final List<StagedSyncConflict> _conflicts = <StagedSyncConflict>[];
  final StreamController<List<StagedSyncConflict>> _controller =
      StreamController<List<StagedSyncConflict>>.broadcast();
  CounterReplicaState _replicaState;

  CounterReplicaState get replicaState => _replicaState;
  List<StagedSyncConflict> get conflicts =>
      List<StagedSyncConflict>.unmodifiable(_conflicts);

  List<StagedSyncConflict> get pendingConflicts => _conflicts
      .where((StagedSyncConflict c) => c.status == StagedConflictStatus.pending)
      .toList(growable: false);

  List<StagedSyncConflict> get resolvedConflicts => _conflicts
      .where((StagedSyncConflict c) => c.status == StagedConflictStatus.resolved)
      .toList(growable: false);

  Stream<List<StagedSyncConflict>> watchConflicts() => _controller.stream;

  void setReplicaState(CounterReplicaState state) {
    _replicaState = state;
  }

  /// Detects concurrent edits between [local] and [remote], staging any newly
  /// discovered conflicts without duplicating already-staged conflict IDs.
  List<StagedSyncConflict> stageFromSyncDiff({
    required CounterReplicaState local,
    required CounterReplicaState remote,
    int? concurrencyWindowMs,
  }) {
    final detected = detector.detectConcurrentConflicts(
      local: local,
      remote: remote,
      concurrencyWindowMs: concurrencyWindowMs,
    );
    _replicaState = detector.mergeEngine.merge(local, remote);
    final added = <StagedSyncConflict>[];
    for (final conflict in detected) {
      final exists = _conflicts.any(
        (StagedSyncConflict existing) =>
            existing.conflictId == conflict.conflictId,
      );
      if (!exists) {
        _conflicts.add(conflict);
        added.add(conflict);
      }
    }
    _emit();
    return added;
  }

  void stageConflicts(Iterable<StagedSyncConflict> items) {
    for (final item in items) {
      final exists = _conflicts.any(
        (StagedSyncConflict c) => c.conflictId == item.conflictId,
      );
      if (!exists) {
        _conflicts.add(item);
      }
    }
    _emit();
  }

  Future<ConflictResolutionOutcome> resolveConflict({
    required String conflictId,
    required ConflictResolutionChoice choice,
    Object? customValue,
  }) async {
    final idx = _conflicts.indexWhere(
      (StagedSyncConflict c) => c.conflictId == conflictId,
    );
    if (idx < 0) {
      throw ValidationFailure('Unknown staged conflict "$conflictId".');
    }
    final outcome = detector.commitResolution(
      conflict: _conflicts[idx],
      choice: choice,
      currentState: _replicaState,
      customValue: customValue,
    );
    _replicaState = outcome.updatedReplicaState;
    _conflicts[idx] = outcome.resolvedConflict;
    if (onResolutionCommitted != null) {
      await onResolutionCommitted!(outcome);
    }
    _emit();
    return outcome;
  }

  void _emit() {
    if (!_controller.isClosed) {
      _controller.add(conflicts);
    }
  }

  Future<void> dispose() async {
    if (!_controller.isClosed) {
      unawaited(_controller.close());
    }
  }
}

/// Shared Riverpod provider for [ConflictDetector] (`Phase 105`).
final conflictDetectorProvider = Provider<ConflictDetector>((Ref ref) {
  return ConflictDetector(
    hlcClock: ref.watch(hlcClockProvider),
    clock: ref.watch(appClockProvider),
  );
});

/// Reactive staged conflict store consumed by [ConflictResolutionScreen].
final conflictResolutionStoreProvider = Provider<ConflictResolutionStore>((Ref ref) {
  final store = ConflictResolutionStore(
    detector: ref.watch(conflictDetectorProvider),
  );
  ref.onDispose(() => unawaited(store.dispose()));
  return store;
});

final stagedConflictsProvider =
    StreamProvider<List<StagedSyncConflict>>((Ref ref) {
  final store = ref.watch(conflictResolutionStoreProvider);
  final out = StreamController<List<StagedSyncConflict>>();
  out.add(store.conflicts);
  final sub = store.watchConflicts().listen(
    out.add,
    onError: out.addError,
    onDone: () => unawaited(out.close()),
  );
  ref.onDispose(() {
    unawaited(sub.cancel());
    unawaited(out.close());
  });
  return out.stream;
});
