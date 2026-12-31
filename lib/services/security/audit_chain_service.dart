// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:convert';

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/database/tables/audit_log_table.dart';
import 'package:billbench/data/database/tables/staff_tables.dart';
import 'package:billbench/domain/auth/rbac_policy.dart';
import 'package:cryptography/cryptography.dart';
import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Shared Riverpod provider for SHA-256 tamper-evident audit logging (`Phase 125`).
final auditChainServiceProvider = Provider<AuditChainService>((Ref ref) {
  return AuditChainService(
    db: ref.watch(appDatabaseProvider),
    clock: ref.watch(appClockProvider),
  );
});

/// Reactive stream of recent security audit events ordered newest-first.
final recentAuditEventsProvider = StreamProvider<List<SecurityAuditLogRow>>(
  (Ref ref) => ref.watch(auditChainServiceProvider).watchRecentEvents(),
);

/// Type of integrity tampering detected by [AuditChainService.verifyChain].
enum TamperViolationKind {
  sequenceGap,
  brokenPrevHash,
  hashMismatch,
}

/// Specific broken row or gap reported during audit chain verification.
class AuditTamperViolation {
  const AuditTamperViolation({
    required this.seqNo,
    required this.kind,
    required this.detail,
    this.rowId,
  });

  final int seqNo;
  final int? rowId;
  final TamperViolationKind kind;
  final String detail;
}

/// Full verification summary across the entire `security_audit_log` hash chain.
class AuditChainVerificationResult {
  const AuditChainVerificationResult({
    required this.isValid,
    required this.verifiedCount,
    required this.latestSeqNo,
    required this.headHash,
    this.violations = const <AuditTamperViolation>[],
  });

  final bool isValid;
  final int verifiedCount;
  final int latestSeqNo;
  final String headHash;
  final List<AuditTamperViolation> violations;
}

/// SHA-256 hash-chained tamper-evident audit log engine (`Phase 125`).
///
/// Every entry commits `(seq_no, event_type, severity, actor_*, entity_*, summary,
/// payload_json, occurred_at, prev_hash)` to a deterministic canonical JSON
/// digest (`entry_hash`), chaining row `1` to [genesisPrevHash] and linking
/// every subsequent entry `prev_hash == prior.entry_hash`.
class AuditChainService {
  AuditChainService({
    required this.db,
    this.clock = const SystemClock(),
    Sha256? sha256,
  }) : _sha256 = sha256 ?? Sha256();

  static const String genesisPrevHash =
      '0000000000000000000000000000000000000000000000000000000000000000';

  final AppDatabase db;
  final AppClock clock;
  final Sha256 _sha256;

  /// Canonical key-sorted JSON serializer ensuring stable SHA-256 preimages.
  static String canonicalJsonEncode(Map<String, Object?> payload) {
    return jsonEncode(_normalizeValue(payload));
  }

  static Object? _normalizeValue(Object? value) {
    if (value is Map) {
      final sortedKeys = value.keys.map((k) => '$k').toList()..sort();
      return <String, Object?>{
        for (final key in sortedKeys) key: _normalizeValue(value[key]),
      };
    }
    if (value is List) {
      return value.map(_normalizeValue).toList(growable: false);
    }
    return value;
  }

  /// Computes deterministic 64-hex lowercase SHA-256 entry hash over all fields.
  static Future<String> computeEntryHash({
    required int seqNo,
    required String eventType,
    required String severity,
    required int? actorStaffId,
    required String actorName,
    required String actorRole,
    required String? entityType,
    required int? entityId,
    required String summary,
    required String payloadJson,
    required String occurredAt,
    required String prevHash,
    Sha256? sha256,
  }) async {
    final frame = jsonEncode(<Object?>[
      seqNo,
      eventType,
      severity,
      actorStaffId,
      actorName,
      actorRole,
      entityType,
      entityId,
      summary,
      payloadJson,
      occurredAt,
      prevHash,
    ]);
    final algo = sha256 ?? Sha256();
    final digest = await algo.hash(utf8.encode(frame));
    return _bytesToHex(digest.bytes);
  }

  static String _bytesToHex(List<int> bytes) {
    final buffer = StringBuffer();
    for (final b in bytes) {
      buffer.write(b.toRadixString(16).padLeft(2, '0'));
    }
    return buffer.toString();
  }

  /// Watches recent security audit log rows newest-first (`seq_no DESC`).
  Stream<List<SecurityAuditLogRow>> watchRecentEvents({int limit = 100}) {
    final query = db.select(db.securityAuditLog)
      ..orderBy(<OrderingTerm Function($SecurityAuditLogTable)>[
        ($SecurityAuditLogTable t) => OrderingTerm.desc(t.seqNo),
      ])
      ..limit(limit);
    return query.watch();
  }

  /// Lists security audit log rows newest-first (`seq_no DESC`).
  Future<List<SecurityAuditLogRow>> listEvents({int limit = 200}) {
    final query = db.select(db.securityAuditLog)
      ..orderBy(<OrderingTerm Function($SecurityAuditLogTable)>[
        ($SecurityAuditLogTable t) => OrderingTerm.desc(t.seqNo),
      ])
      ..limit(limit);
    return query.get();
  }

  /// Appends an immutable chained audit entry inside its own SQLite transaction.
  Future<SecurityAuditLogRow> appendEvent({
    required SecurityAuditEventType eventType,
    AuditSeverity? severity,
    StaffActor? actor,
    String? entityType,
    int? entityId,
    required String summary,
    Map<String, Object?> payload = const <String, Object?>{},
    DateTime? occurredAtOverride,
  }) {
    return db.transaction<SecurityAuditLogRow>(
      () => appendEventInTx(
        eventType: eventType,
        severity: severity,
        actor: actor,
        entityType: entityType,
        entityId: entityId,
        summary: summary,
        payload: payload,
        occurredAtOverride: occurredAtOverride,
      ),
    );
  }

  /// Appends an immutable chained audit entry participating in the caller's
  /// active `db.transaction(...)` so rollbacks leave zero phantom audit rows.
  Future<SecurityAuditLogRow> appendEventInTx({
    required SecurityAuditEventType eventType,
    AuditSeverity? severity,
    StaffActor? actor,
    String? entityType,
    int? entityId,
    required String summary,
    Map<String, Object?> payload = const <String, Object?>{},
    DateTime? occurredAtOverride,
  }) async {
    final cleanSummary = summary.trim();
    if (cleanSummary.isEmpty) {
      throw const ValidationFailure('Audit event summary cannot be empty.');
    }

    final latest = await (db.select(db.securityAuditLog)
          ..orderBy(<OrderingTerm Function($SecurityAuditLogTable)>[
            ($SecurityAuditLogTable t) => OrderingTerm.desc(t.seqNo),
          ])
          ..limit(1))
        .getSingleOrNull();

    final seqNo = (latest?.seqNo ?? 0) + 1;
    final prevHash = latest?.entryHash ?? genesisPrevHash;
    final resolvedSeverity = severity ?? eventType.defaultSeverity;
    final actorStaffId = (actor != null && actor.id > 0) ? actor.id : null;
    final actorName =
        actor == null || actor.name.trim().isEmpty ? 'System' : actor.name.trim();
    final actorRole =
        actor == null ? 'system' : actor.role.dbValue;
    final cleanEntityType = entityType?.trim();
    final resolvedEntityType =
        (cleanEntityType == null || cleanEntityType.isEmpty)
            ? null
            : cleanEntityType;
    final canonicalPayload = canonicalJsonEncode(payload);
    final occurredAt = occurredAtOverride != null
        ? occurredAtOverride.toUtc().toIso8601String()
        : clock.nowIsoTimestamp();

    final entryHash = await computeEntryHash(
      seqNo: seqNo,
      eventType: eventType.dbValue,
      severity: resolvedSeverity.dbValue,
      actorStaffId: actorStaffId,
      actorName: actorName,
      actorRole: actorRole,
      entityType: resolvedEntityType,
      entityId: entityId,
      summary: cleanSummary,
      payloadJson: canonicalPayload,
      occurredAt: occurredAt,
      prevHash: prevHash,
      sha256: _sha256,
    );

    final rowId = await db.into(db.securityAuditLog).insert(
          SecurityAuditLogCompanion.insert(
            seqNo: seqNo,
            eventType: eventType.dbValue,
            severity: resolvedSeverity.dbValue,
            actorStaffId: Value<int?>(actorStaffId),
            actorName: actorName,
            actorRole: actorRole,
            entityType: Value<String?>(resolvedEntityType),
            entityId: Value<int?>(entityId),
            summary: cleanSummary,
            payloadJson: canonicalPayload,
            occurredAt: occurredAt,
            prevHash: prevHash,
            entryHash: entryHash,
          ),
        );

    return (db.select(db.securityAuditLog)
          ..where(($SecurityAuditLogTable t) => t.id.equals(rowId)))
        .getSingle();
  }

  /// Verifies EVERY entry in `security_audit_log` from `seq_no = 1..N`,
  /// detecting any single-row modification, insertion, gap, or deletion.
  Future<AuditChainVerificationResult> verifyChain() async {
    final rows = await (db.select(db.securityAuditLog)
          ..orderBy(<OrderingTerm Function($SecurityAuditLogTable)>[
            ($SecurityAuditLogTable t) => OrderingTerm.asc(t.seqNo),
            ($SecurityAuditLogTable t) => OrderingTerm.asc(t.id),
          ]))
        .get();

    if (rows.isEmpty) {
      return const AuditChainVerificationResult(
        isValid: true,
        verifiedCount: 0,
        latestSeqNo: 0,
        headHash: genesisPrevHash,
      );
    }

    final violations = <AuditTamperViolation>[];
    var expectedSeqNo = 1;
    var expectedPrevHash = genesisPrevHash;

    for (final row in rows) {
      if (row.seqNo != expectedSeqNo) {
        violations.add(
          AuditTamperViolation(
            seqNo: row.seqNo,
            rowId: row.id,
            kind: TamperViolationKind.sequenceGap,
            detail:
                'Expected sequence #$expectedSeqNo but found #${row.seqNo} (deleted or injected row).',
          ),
        );
      }

      if (row.prevHash != expectedPrevHash) {
        violations.add(
          AuditTamperViolation(
            seqNo: row.seqNo,
            rowId: row.id,
            kind: TamperViolationKind.brokenPrevHash,
            detail:
                'prev_hash mismatch at #${row.seqNo}: expected $expectedPrevHash, got ${row.prevHash}.',
          ),
        );
      }

      final recomputed = await computeEntryHash(
        seqNo: row.seqNo,
        eventType: row.eventType,
        severity: row.severity,
        actorStaffId: row.actorStaffId,
        actorName: row.actorName,
        actorRole: row.actorRole,
        entityType: row.entityType,
        entityId: row.entityId,
        summary: row.summary,
        payloadJson: row.payloadJson,
        occurredAt: row.occurredAt,
        prevHash: row.prevHash,
        sha256: _sha256,
      );

      if (recomputed != row.entryHash) {
        violations.add(
          AuditTamperViolation(
            seqNo: row.seqNo,
            rowId: row.id,
            kind: TamperViolationKind.hashMismatch,
            detail:
                'SHA-256 tamper detected at #${row.seqNo} (${row.eventType}): stored digest does not match row content.',
          ),
        );
      }

      expectedSeqNo = row.seqNo + 1;
      expectedPrevHash = row.entryHash;
    }

    return AuditChainVerificationResult(
      isValid: violations.isEmpty,
      verifiedCount: rows.length,
      latestSeqNo: rows.last.seqNo,
      headHash: rows.last.entryHash,
      violations: List<AuditTamperViolation>.unmodifiable(violations),
    );
  }

  /// Convenience logger for authenticated staff/shopkeeper unlock events.
  Future<SecurityAuditLogRow> recordLogin({
    required StaffActor actor,
    String method = 'pin',
  }) {
    return appendEvent(
      eventType: SecurityAuditEventType.staffLogin,
      actor: actor,
      entityType: 'staff',
      entityId: actor.id > 0 ? actor.id : null,
      summary: '${actor.name} (${actor.role.displayLabel}) signed in via $method.',
      payload: <String, Object?>{'method': method},
    );
  }

  /// Convenience logger for failed PIN attempts (never stores entered PIN digits).
  Future<SecurityAuditLogRow> recordPinFailure({
    StaffActor? actor,
    required String contextLabel,
    int? failedAttempts,
  }) {
    return appendEvent(
      eventType: SecurityAuditEventType.pinFailure,
      severity: (failedAttempts ?? 0) >= 3
          ? AuditSeverity.high
          : AuditSeverity.warning,
      actor: actor,
      entityType: 'auth',
      summary: 'Failed PIN attempt on $contextLabel.',
      payload: <String, Object?>{
        'context': contextLabel,
        'failedAttempts': ?failedAttempts,
      },
    );
  }

  /// Convenience logger for bill void / cancellation events (in active transaction).
  Future<SecurityAuditLogRow> recordBillVoidInTx({
    required int billId,
    required String billNo,
    StaffActor? actor,
    int? approverStaffId,
    String? approverName,
    String? approverRole,
    String? reason,
  }) {
    final cleanReason = reason?.trim();
    return appendEventInTx(
      eventType: SecurityAuditEventType.billVoid,
      severity: AuditSeverity.high,
      actor: actor,
      entityType: 'bill',
      entityId: billId,
      summary:
          'Cancelled Bill $billNo${approverName != null ? ' (approved by $approverName)' : ''}.',
      payload: <String, Object?>{
        'billNo': billNo,
        'approverStaffId': ?approverStaffId,
        'approverName': ?approverName,
        'approverRole': ?approverRole,
        if (cleanReason != null && cleanReason.isNotEmpty) 'reason': cleanReason,
      },
    );
  }

  /// Convenience logger for supervisor high-discount overrides (in active transaction).
  Future<SecurityAuditLogRow> recordDiscountOverrideInTx({
    required int billId,
    required String billNo,
    required int subtotalPaise,
    required int discountPaise,
    StaffActor? actor,
    int? approverStaffId,
    String? approverName,
    String? approverRole,
    String? reason,
  }) {
    final cleanReason = reason?.trim();
    return appendEventInTx(
      eventType: SecurityAuditEventType.discountOverride,
      severity: AuditSeverity.warning,
      actor: actor,
      entityType: 'bill',
      entityId: billId,
      summary:
          'High discount override on Bill $billNo ($discountPaise / $subtotalPaise paise).',
      payload: <String, Object?>{
        'billNo': billNo,
        'subtotalPaise': subtotalPaise,
        'discountPaise': discountPaise,
        'approverStaffId': ?approverStaffId,
        'approverName': ?approverName,
        'approverRole': ?approverRole,
        if (cleanReason != null && cleanReason.isNotEmpty) 'reason': cleanReason,
      },
    );
  }

  /// Convenience logger for supervisor Khata credit-limit / overdue overrides (`Phase 166`).
  Future<SecurityAuditLogRow> recordKhataOverrideInTx({
    required int billId,
    required String billNo,
    required int customerId,
    required String customerName,
    required int projectedBalancePaise,
    int? creditLimitPaise,
    int? maxDaysPastDue,
    String? riskTierLabel,
    StaffActor? actor,
    int? approverStaffId,
    String? approverName,
    String? approverRole,
    String? reason,
  }) {
    final cleanReason = reason?.trim();
    return appendEventInTx(
      eventType: SecurityAuditEventType.discountOverride,
      severity: AuditSeverity.high,
      actor: actor,
      entityType: 'khata',
      entityId: customerId,
      summary:
          'Khata credit override on Bill $billNo for $customerName '
          '(projected $projectedBalancePaise paise'
          '${approverName != null ? ', approved by $approverName' : ''}).',
      payload: <String, Object?>{
        'overrideKind': 'khata_limit_override',
        'billId': billId,
        'billNo': billNo,
        'customerId': customerId,
        'customerName': customerName,
        'projectedBalancePaise': projectedBalancePaise,
        'creditLimitPaise': ?creditLimitPaise,
        'maxDaysPastDue': ?maxDaysPastDue,
        'riskTier': ?riskTierLabel,
        'approverStaffId': ?approverStaffId,
        'approverName': ?approverName,
        'approverRole': ?approverRole,
        if (cleanReason != null && cleanReason.isNotEmpty) 'reason': cleanReason,
      },
    );
  }

  /// Convenience logger for catalog price/cost mutations (in active transaction).
  Future<SecurityAuditLogRow> recordPriceEditInTx({
    required int productId,
    required String productName,
    required int? oldPricePaise,
    required int newPricePaise,
    required int? oldCostPaise,
    required int? newCostPaise,
    StaffActor? actor,
    String? source,
    String? reason,
  }) {
    final belowCost = newCostPaise != null && newPricePaise < newCostPaise;
    final cleanReason = reason?.trim();
    return appendEventInTx(
      eventType: SecurityAuditEventType.priceEdit,
      severity: belowCost ? AuditSeverity.high : AuditSeverity.warning,
      actor: actor,
      entityType: 'product',
      entityId: productId,
      summary:
          'Price edited for $productName ($oldPricePaise -> $newPricePaise paise).',
      payload: <String, Object?>{
        'productName': productName,
        'oldPricePaise': oldPricePaise,
        'newPricePaise': newPricePaise,
        'oldCostPaise': oldCostPaise,
        'newCostPaise': newCostPaise,
        'source': ?source,
        if (cleanReason != null && cleanReason.isNotEmpty) 'reason': cleanReason,
      },
    );
  }

  /// Convenience logger for CSV, GSTR, or encrypted backup exports.
  Future<SecurityAuditLogRow> recordDataExport({
    required String exportKind,
    StaffActor? actor,
    Map<String, Object?> details = const <String, Object?>{},
  }) {
    return appendEvent(
      eventType: SecurityAuditEventType.dataExport,
      severity: AuditSeverity.high,
      actor: actor,
      entityType: 'export',
      summary: 'Exported $exportKind.',
      payload: <String, Object?>{
        'exportKind': exportKind,
        ...details,
      },
    );
  }

  /// Convenience logger for staff creation, role change, or deactivation (in tx).
  Future<SecurityAuditLogRow> recordStaffRoleChangeInTx({
    required int staffId,
    required String staffName,
    required StaffRole role,
    required bool active,
    StaffActor? actor,
    required bool isCreate,
  }) {
    return appendEventInTx(
      eventType: SecurityAuditEventType.staffRoleChange,
      severity: AuditSeverity.high,
      actor: actor,
      entityType: 'staff',
      entityId: staffId,
      summary: isCreate
          ? 'Created ${role.displayLabel} profile "$staffName".'
          : 'Updated "$staffName" (${role.displayLabel}, active: $active).',
      payload: <String, Object?>{
        'staffName': staffName,
        'role': role.dbValue,
        'active': active,
        'isCreate': isCreate,
      },
    );
  }
}
