// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:drift/drift.dart';

/// Outbound LAN multi-counter delta queue keyed by monotonic `UUIDv7`
/// idempotency keys for zero-cloud Wi-Fi sync (`Phase 87`).
@DataClassName('SyncOutboxRow')
@TableIndex(name: 'idx_sync_outbox_status', columns: {#status, #id})
@TableIndex(name: 'idx_sync_outbox_entity', columns: {#entityType, #entityId})
class SyncOutbox extends Table {
  @override
  String get tableName => 'sync_outbox';

  IntColumn get id => integer().autoIncrement()();
  TextColumn get idempotencyKey => text().named('idempotency_key').unique()();
  TextColumn get entityType => text().named('entity_type')();
  IntColumn get entityId => integer().named('entity_id')();
  TextColumn get deltaType => text().named('delta_type')();
  TextColumn get payloadJson => text().named('payload_json')();
  TextColumn get originNodeId => text().named('origin_node_id')();
  TextColumn get status =>
      text().withDefault(const Constant<String>('pending'))();
  IntColumn get retryCount =>
      integer().named('retry_count').withDefault(const Constant<int>(0))();
  TextColumn get createdAt => text().named('created_at')();
  TextColumn get syncedAt => text().named('synced_at').nullable()();

  @override
  List<String> get customConstraints => const <String>[
        "CHECK (status IN ('pending', 'acked'))",
        'CHECK (retry_count >= 0)',
      ];
}
