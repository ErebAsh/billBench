// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:convert';

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/sync/hlc.dart';
import 'package:billbench/core/sync/uuid_v7.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Local counter/node identifier stamped onto HLC event-log entries.
final nodeIdentityProvider = Provider<String>((Ref ref) => 'counter-local');

/// Shared Hybrid Logical Clock instance scoped to the active counter node.
final hlcClockProvider = Provider<HybridLogicalClock>((Ref ref) {
  final appClock = ref.watch(appClockProvider);
  return HybridLogicalClock(
    nodeId: ref.watch(nodeIdentityProvider),
    wallClockMs: () => appClock.now().toUtc().millisecondsSinceEpoch,
  );
});

/// Shared Riverpod provider for append-only HLC & UUIDv7 domain events (`Phase 101`).
final eventLogRepositoryProvider = Provider<EventLogRepository>((Ref ref) {
  return EventLogRepository(
    db: ref.watch(appDatabaseProvider),
    hlc: ref.watch(hlcClockProvider),
    clock: ref.watch(appClockProvider),
  );
});

/// Decoded read model wrapping an [EventLogRow] with parsed [HlcTimestamp] and payload.
class DomainEventRecord {
  const DomainEventRecord({
    required this.row,
    required this.hlc,
    required this.payload,
  });

  final EventLogRow row;
  final HlcTimestamp hlc;
  final Map<String, dynamic> payload;
}

/// Append-only HLC & UUIDv7 event-log repository participating in Drift transactions (`Phase 101`).
class EventLogRepository {
  EventLogRepository({
    required this.db,
    HybridLogicalClock? hlc,
    UuidV7Generator? uuidGenerator,
    this.clock = const SystemClock(),
  })  : hlc = hlc ??
            HybridLogicalClock(
              nodeId: 'counter-local',
              wallClockMs: () => clock.now().toUtc().millisecondsSinceEpoch,
            ),
        uuidGenerator = uuidGenerator ??
            UuidV7Generator(
              nowMs: () => clock.now().toUtc().millisecondsSinceEpoch,
            );

  final AppDatabase db;
  final HybridLogicalClock hlc;
  final UuidV7Generator uuidGenerator;
  final AppClock clock;

  /// Appends an immutable causal event to `event_log`.
  ///
  /// When called inside an ambient `db.transaction(...)`, this participates in the
  /// exact same SQLite transaction and rolls back cleanly if the transaction fails.
  Future<EventLogRow> appendEvent({
    required String entityType,
    required int entityId,
    required String eventType,
    required Map<String, Object?> payload,
    HlcTimestamp? remoteHlc,
  }) async {
    final cleanEntityType = entityType.trim();
    final cleanEventType = eventType.trim();
    if (cleanEntityType.isEmpty || cleanEventType.isEmpty) {
      throw const ValidationFailure(
        'EventLog entityType and eventType must not be empty.',
      );
    }

    await _syncClockWithPersistedTail();
    final stamped = remoteHlc != null ? hlc.receive(remoteHlc) : hlc.send();
    final eventId = uuidGenerator.next();
    final encodedPayload = jsonEncode(payload);
    final createdAt = clock.nowIsoTimestamp();

    final rowId = await db.into(db.eventLog).insert(
          EventLogCompanion.insert(
            eventId: eventId,
            entityType: cleanEntityType,
            entityId: entityId,
            eventType: cleanEventType,
            hlcPhysicalMs: stamped.physicalMs,
            hlcLogical: stamped.logicalCounter,
            nodeId: stamped.nodeId,
            payloadJson: encodedPayload,
            createdAt: createdAt,
          ),
        );

    return (db.select(db.eventLog)..where(($EventLogTable t) => t.id.equals(rowId)))
        .getSingle();
  }

  /// Idempotently ingests a peer event identified by [eventId], advancing the
  /// local HLC via `receive(remoteHlc)` while keeping duplicates no-op.
  Future<EventLogRow> receiveRemoteEvent({
    required String eventId,
    required String entityType,
    required int entityId,
    required String eventType,
    required Map<String, Object?> payload,
    required HlcTimestamp remoteHlc,
    required String createdAt,
  }) async {
    if (!UuidV7Generator.isValid(eventId)) {
      throw ValidationFailure('Invalid remote UUIDv7 eventId: "$eventId".');
    }
    final cleanEntityType = entityType.trim();
    final cleanEventType = eventType.trim();
    if (cleanEntityType.isEmpty || cleanEventType.isEmpty) {
      throw const ValidationFailure(
        'EventLog entityType and eventType must not be empty.',
      );
    }

    return db.transaction<EventLogRow>(() async {
      await _syncClockWithPersistedTail();
      hlc.receive(remoteHlc);

      final existing = await getByEventId(eventId);
      if (existing != null) {
        return existing;
      }

      final rowId = await db.into(db.eventLog).insert(
            EventLogCompanion.insert(
              eventId: eventId.trim().toLowerCase(),
              entityType: cleanEntityType,
              entityId: entityId,
              eventType: cleanEventType,
              hlcPhysicalMs: remoteHlc.physicalMs,
              hlcLogical: remoteHlc.logicalCounter,
              nodeId: remoteHlc.nodeId,
              payloadJson: jsonEncode(payload),
              createdAt: createdAt,
            ),
          );

      return (db.select(db.eventLog)..where(($EventLogTable t) => t.id.equals(rowId)))
          .getSingle();
    });
  }

  /// Lists persisted events ordered strictly by `(hlc_physical_ms, hlc_logical, node_id)`.
  Future<List<DomainEventRecord>> listCausalEvents({
    int limit = 200,
    HlcTimestamp? afterHlc,
  }) async {
    final query = db.select(db.eventLog)
      ..orderBy(<OrderingTerm Function($EventLogTable)>[
        ($EventLogTable t) => OrderingTerm.asc(t.hlcPhysicalMs),
        ($EventLogTable t) => OrderingTerm.asc(t.hlcLogical),
        ($EventLogTable t) => OrderingTerm.asc(t.nodeId),
        ($EventLogTable t) => OrderingTerm.asc(t.id),
      ])
      ..limit(limit);

    if (afterHlc != null) {
      query.where(
        ($EventLogTable t) =>
            t.hlcPhysicalMs.isBiggerThanValue(afterHlc.physicalMs) |
            (t.hlcPhysicalMs.equals(afterHlc.physicalMs) &
                t.hlcLogical.isBiggerThanValue(afterHlc.logicalCounter)) |
            (t.hlcPhysicalMs.equals(afterHlc.physicalMs) &
                t.hlcLogical.equals(afterHlc.logicalCounter) &
                t.nodeId.isBiggerThanValue(afterHlc.nodeId)),
      );
    }

    final rows = await query.get();
    return rows.map(_decodeRow).toList();
  }

  /// Lists all HLC-ordered events recorded for a specific entity (`'bill'`, `'stock'`, `'khata'`).
  Future<List<DomainEventRecord>> listEventsForEntity({
    required String entityType,
    required int entityId,
  }) async {
    final rows = await (db.select(db.eventLog)
          ..where(
            ($EventLogTable t) =>
                t.entityType.equals(entityType.trim()) &
                t.entityId.equals(entityId),
          )
          ..orderBy(<OrderingTerm Function($EventLogTable)>[
            ($EventLogTable t) => OrderingTerm.asc(t.hlcPhysicalMs),
            ($EventLogTable t) => OrderingTerm.asc(t.hlcLogical),
            ($EventLogTable t) => OrderingTerm.asc(t.nodeId),
          ]))
        .get();
    return rows.map(_decodeRow).toList();
  }

  /// Watches recent events ordered strictly newest-first by causal HLC.
  Stream<List<DomainEventRecord>> watchRecentEvents({int limit = 100}) {
    final query = db.select(db.eventLog)
      ..orderBy(<OrderingTerm Function($EventLogTable)>[
        ($EventLogTable t) => OrderingTerm.desc(t.hlcPhysicalMs),
        ($EventLogTable t) => OrderingTerm.desc(t.hlcLogical),
        ($EventLogTable t) => OrderingTerm.desc(t.nodeId),
      ])
      ..limit(limit);
    return query.watch().map((List<EventLogRow> rows) => rows.map(_decodeRow).toList());
  }

  Future<EventLogRow?> getByEventId(String eventId) {
    return (db.select(db.eventLog)
          ..where(($EventLogTable t) => t.eventId.equals(eventId.trim().toLowerCase())))
        .getSingleOrNull();
  }

  Future<int> countEvents() async {
    final row = await db
        .customSelect(
          'SELECT COUNT(*) AS c FROM event_log;',
          readsFrom: <TableInfo<Table, Object?>>{db.eventLog},
        )
        .getSingle();
    return row.read<int>('c');
  }

  Future<void> _syncClockWithPersistedTail() async {
    final tail = await (db.select(db.eventLog)
          ..orderBy(<OrderingTerm Function($EventLogTable)>[
            ($EventLogTable t) => OrderingTerm.desc(t.hlcPhysicalMs),
            ($EventLogTable t) => OrderingTerm.desc(t.hlcLogical),
            ($EventLogTable t) => OrderingTerm.desc(t.nodeId),
          ])
          ..limit(1))
        .getSingleOrNull();

    if (tail != null) {
      hlc.fastForwardTo(
        HlcTimestamp(
          physicalMs: tail.hlcPhysicalMs,
          logicalCounter: tail.hlcLogical,
          nodeId: tail.nodeId,
        ),
      );
    }
  }

  static DomainEventRecord _decodeRow(EventLogRow row) {
    return DomainEventRecord(
      row: row,
      hlc: HlcTimestamp(
        physicalMs: row.hlcPhysicalMs,
        logicalCounter: row.hlcLogical,
        nodeId: row.nodeId,
      ),
      payload: jsonDecode(row.payloadJson) as Map<String, dynamic>,
    );
  }
}
