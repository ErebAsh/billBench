// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:drift/drift.dart';

/// Append-only HLC-ordered domain event log table for multi-counter causal sync (`Phase 101`).
@DataClassName('EventLogRow')
@TableIndex(
  name: 'idx_event_log_hlc',
  columns: {#hlcPhysicalMs, #hlcLogical, #nodeId},
)
@TableIndex(
  name: 'idx_event_log_entity',
  columns: {#entityType, #entityId},
)
class EventLog extends Table {
  @override
  String get tableName => 'event_log';

  IntColumn get id => integer().autoIncrement()();
  IntColumn get branchId =>
      integer().named('branch_id').withDefault(const Constant(1))();
  TextColumn get eventId => text().named('event_id').unique()();
  TextColumn get entityType => text().named('entity_type')();
  IntColumn get entityId => integer().named('entity_id')();
  TextColumn get eventType => text().named('event_type')();
  IntColumn get hlcPhysicalMs => integer().named('hlc_physical_ms')();
  IntColumn get hlcLogical => integer().named('hlc_logical')();
  TextColumn get nodeId => text().named('node_id')();
  TextColumn get payloadJson => text().named('payload_json')();
  TextColumn get createdAt => text().named('created_at')();

  @override
  List<String> get customConstraints => const <String>[
        'CHECK (hlc_physical_ms >= 0)',
        'CHECK (hlc_logical >= 0)',
      ];
}
