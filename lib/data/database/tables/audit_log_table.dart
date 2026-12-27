// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/data/database/tables/staff_tables.dart';
import 'package:drift/drift.dart';

/// Security classification of a recorded audit event (`Phase 125`, `Phase 126`).
enum AuditSeverity {
  info('info', 'Info'),
  warning('warning', 'Warning'),
  high('high', 'High Risk');

  const AuditSeverity(this.dbValue, this.displayLabel);

  final String dbValue;
  final String displayLabel;

  static AuditSeverity fromDbValue(String raw) {
    final normalized = raw.trim().toLowerCase();
    for (final value in values) {
      if (value.dbValue == normalized) return value;
    }
    return AuditSeverity.info;
  }
}

/// Canonical security event categories stored in `security_audit_log` (`Phase 125`).
enum SecurityAuditEventType {
  staffLogin('staff_login', 'Staff Login', AuditSeverity.info),
  pinFailure('pin_failure', 'PIN Failure', AuditSeverity.warning),
  billVoid('bill_void', 'Bill Void', AuditSeverity.high),
  discountOverride(
    'discount_override',
    'Discount Override',
    AuditSeverity.warning,
  ),
  priceEdit('price_edit', 'Price / Cost Edit', AuditSeverity.warning),
  dataExport('data_export', 'Data Export', AuditSeverity.high),
  staffRoleChange(
    'staff_role_change',
    'Staff / Role Edit',
    AuditSeverity.high,
  ),
  shiftHandover('shift_handover', 'Shift Handover', AuditSeverity.info);

  const SecurityAuditEventType(
    this.dbValue,
    this.displayLabel,
    this.defaultSeverity,
  );

  final String dbValue;
  final String displayLabel;
  final AuditSeverity defaultSeverity;

  static SecurityAuditEventType fromDbValue(String raw) {
    final normalized = raw.trim().toLowerCase();
    for (final value in values) {
      if (value.dbValue == normalized) return value;
    }
    return SecurityAuditEventType.staffLogin;
  }
}

/// Append-only SHA-256 hash-chained tamper-evident security audit log (`Phase 125`).
@DataClassName('SecurityAuditLogRow')
@TableIndex(
  name: 'idx_audit_log_type_time',
  columns: {#eventType, #occurredAt},
)
@TableIndex(
  name: 'idx_audit_log_actor_time',
  columns: {#actorStaffId, #occurredAt},
)
class SecurityAuditLog extends Table {
  @override
  String get tableName => 'security_audit_log';

  IntColumn get id => integer().autoIncrement()();

  /// Strict gap-free monotonic chain sequence starting at `1`.
  IntColumn get seqNo => integer().named('seq_no').unique()();
  TextColumn get eventType => text().named('event_type')();
  TextColumn get severity => text()();
  IntColumn get actorStaffId => integer()
      .named('actor_staff_id')
      .nullable()
      .references(StaffProfiles, #id)();
  TextColumn get actorName => text().named('actor_name')();
  TextColumn get actorRole => text().named('actor_role')();
  TextColumn get entityType => text().named('entity_type').nullable()();
  IntColumn get entityId => integer().named('entity_id').nullable()();
  TextColumn get summary => text()();
  TextColumn get payloadJson => text().named('payload_json')();
  TextColumn get occurredAt => text().named('occurred_at')();
  TextColumn get prevHash => text().named('prev_hash')();
  TextColumn get entryHash => text().named('entry_hash').unique()();

  @override
  List<String> get customConstraints => const <String>[
        'CHECK (seq_no >= 1)',
        "CHECK (severity IN ('info','warning','high'))",
        "CHECK (event_type IN ('staff_login','pin_failure','bill_void','discount_override','price_edit','data_export','staff_role_change','shift_handover'))",
        'CHECK (LENGTH(prev_hash) = 64)',
        'CHECK (LENGTH(entry_hash) = 64)',
      ];
}
