// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/database/tables/audit_log_table.dart';
import 'package:billbench/data/database/tables/staff_tables.dart';
import 'package:billbench/domain/auth/rbac_policy.dart';
import 'package:billbench/services/security/audit_chain_service.dart';
import 'package:billbench/services/security/pin_hasher.dart';
import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Shared Riverpod provider for salted PBKDF2 multi-staff RBAC storage (`Phase 122`).
final staffRepositoryProvider = Provider<StaffRepository>((Ref ref) {
  return StaffRepository(
    db: ref.watch(appDatabaseProvider),
    pinHasher: ref.watch(pinHasherProvider),
    clock: ref.watch(appClockProvider),
  );
});

/// Reactive stream of all staff profiles (`active DESC`, `role`, `name ASC`).
final allStaffProvider = StreamProvider<List<StaffProfileRow>>(
  (Ref ref) => ref.watch(staffRepositoryProvider).watchAllStaff(),
);

/// Reactive stream of currently active staff profiles.
final activeStaffListProvider = StreamProvider<List<StaffProfileRow>>(
  (Ref ref) => ref.watch(staffRepositoryProvider).watchActiveStaff(),
);

/// Explicitly selected active staff session (`null` keeps legacy Owner defaults).
class ActiveStaffNotifier extends Notifier<StaffActor?> {
  @override
  StaffActor? build() => null;

  void signIn(StaffActor actor) {
    state = actor;
  }

  void clear() {
    state = null;
  }
}

final activeStaffProvider =
    NotifierProvider<ActiveStaffNotifier, StaffActor?>(
  ActiveStaffNotifier.new,
);

/// Effective [StaffActor] used by RBAC UI guards. Falls back to
/// [StaffActor.legacyOwner] unless a specific staff profile is signed in.
final effectiveStaffActorProvider = Provider<StaffActor>(
  (Ref ref) => ref.watch(activeStaffProvider) ?? StaffActor.legacyOwner(),
);

/// Validated input payload for creating or updating a [StaffProfileRow].
class StaffUpsertInput {
  const StaffUpsertInput({
    this.id,
    required this.name,
    required this.role,
    this.pin,
    this.maxDiscountBps,
    this.canVoidBill,
    this.canViewKhata,
    this.canViewCost,
    this.canManageStaff,
    this.canEditPrices,
    this.active = true,
  });

  factory StaffUpsertInput.roleDefaults({
    int? id,
    required String name,
    required StaffRole role,
    String? pin,
    bool active = true,
  }) {
    final defaults = StaffActor.roleDefaults(role: role);
    return StaffUpsertInput(
      id: id,
      name: name,
      role: role,
      pin: pin,
      maxDiscountBps: defaults.maxDiscountBps,
      canVoidBill: defaults.canVoidBill,
      canViewKhata: defaults.canViewKhata,
      canViewCost: defaults.canViewCost,
      canManageStaff: defaults.canManageStaff,
      canEditPrices: defaults.canEditPrices,
      active: active,
    );
  }

  final int? id;
  final String name;
  final StaffRole role;
  final String? pin;
  final int? maxDiscountBps;
  final bool? canVoidBill;
  final bool? canViewKhata;
  final bool? canViewCost;
  final bool? canManageStaff;
  final bool? canEditPrices;
  final bool active;

  int get resolvedMaxDiscountBps =>
      maxDiscountBps ?? StaffActor.roleDefaults(role: role).maxDiscountBps;
  bool get resolvedCanVoidBill =>
      canVoidBill ?? StaffActor.roleDefaults(role: role).canVoidBill;
  bool get resolvedCanViewKhata =>
      canViewKhata ?? StaffActor.roleDefaults(role: role).canViewKhata;
  bool get resolvedCanViewCost =>
      canViewCost ?? StaffActor.roleDefaults(role: role).canViewCost;
  bool get resolvedCanManageStaff =>
      canManageStaff ?? StaffActor.roleDefaults(role: role).canManageStaff;
  bool get resolvedCanEditPrices =>
      canEditPrices ?? StaffActor.roleDefaults(role: role).canEditPrices;
}

/// Manages local `staff_profiles` records with PBKDF2 PIN hashing and atomic
/// RBAC boundary checks (`Phase 122`).
class StaffRepository {
  StaffRepository({
    required this.db,
    PinHasher? pinHasher,
    this.clock = const SystemClock(),
  }) : pinHasher = pinHasher ?? PinHasher();

  final AppDatabase db;
  final PinHasher pinHasher;
  final AppClock clock;

  /// Converts a persisted [StaffProfileRow] into a domain [StaffActor].
  static StaffActor toActor(StaffProfileRow row) {
    return StaffActor(
      id: row.id,
      name: row.name,
      role: StaffRole.fromDbValue(row.role),
      maxDiscountBps: row.maxDiscountBps,
      canVoidBill: row.canVoidBill,
      canViewKhata: row.canViewKhata,
      canViewCost: row.canViewCost,
      canManageStaff: row.canManageStaff,
      canEditPrices: row.canEditPrices,
      active: row.active,
    );
  }

  /// Watches all staff profiles sorted active-first, then name.
  Stream<List<StaffProfileRow>> watchAllStaff() {
    final query = db.select(db.staffProfiles)
      ..orderBy(<OrderingTerm Function($StaffProfilesTable)>[
        ($StaffProfilesTable t) => OrderingTerm.desc(t.active),
        ($StaffProfilesTable t) => OrderingTerm(expression: t.name.lower()),
        ($StaffProfilesTable t) => OrderingTerm.asc(t.id),
      ]);
    return query.watch();
  }

  /// Watches active staff profiles sorted by name.
  Stream<List<StaffProfileRow>> watchActiveStaff() {
    final query = db.select(db.staffProfiles)
      ..where(($StaffProfilesTable t) => t.active.equals(true))
      ..orderBy(<OrderingTerm Function($StaffProfilesTable)>[
        ($StaffProfilesTable t) => OrderingTerm(expression: t.name.lower()),
        ($StaffProfilesTable t) => OrderingTerm.asc(t.id),
      ]);
    return query.watch();
  }

  /// Fetches all staff profiles once.
  Future<List<StaffProfileRow>> listAllStaff() {
    final query = db.select(db.staffProfiles)
      ..orderBy(<OrderingTerm Function($StaffProfilesTable)>[
        ($StaffProfilesTable t) => OrderingTerm.desc(t.active),
        ($StaffProfilesTable t) => OrderingTerm(expression: t.name.lower()),
        ($StaffProfilesTable t) => OrderingTerm.asc(t.id),
      ]);
    return query.get();
  }

  /// Fetches a single [StaffProfileRow] by primary key [id], or `null`.
  Future<StaffProfileRow?> getById(int id) {
    final query = db.select(db.staffProfiles)
      ..where(($StaffProfilesTable t) => t.id.equals(id));
    return query.getSingleOrNull();
  }

  /// Seeds an initial Owner profile idempotently when `staff_profiles` is empty.
  Future<StaffProfileRow> ensureDefaultOwnerIfEmpty({
    String name = 'Owner',
    required String pin,
  }) async {
    final existing = await listAllStaff();
    if (existing.isNotEmpty) {
      final owner = existing.cast<StaffProfileRow?>().firstWhere(
            (r) => r != null && StaffRole.fromDbValue(r.role) == StaffRole.owner,
            orElse: () => existing.first,
          );
      return owner!;
    }
    return upsertStaff(
      StaffUpsertInput.roleDefaults(
        name: name,
        role: StaffRole.owner,
        pin: pin,
      ),
    );
  }

  /// Validates and creates or updates a staff profile atomically.
  ///
  /// When [actingActor] is provided, enforces [RbacPolicy.assertCanAssignRole].
  /// Always guards against invalid discount caps (`0..10000` bps) and removing
  /// or deactivating the last active `Owner`.
  Future<StaffProfileRow> upsertStaff(
    StaffUpsertInput input, {
    StaffActor? actingActor,
  }) async {
    if (actingActor != null) {
      try {
        RbacPolicy.assertCanAssignRole(
          actor: actingActor,
          targetRole: input.role,
        );
      } on AuthFailure catch (err) {
        await _logBlockedStaffMutation(
          actingActor: actingActor,
          targetStaffId: input.id,
          targetName: input.name.trim(),
          attemptedRole: input.role,
          attemptedDiscountBps: input.resolvedMaxDiscountBps,
          reason: err.message,
        );
        rethrow;
      }
    }

    final cleanName = input.name.trim();
    if (cleanName.isEmpty) {
      throw const ValidationFailure('Staff name is required.');
    }

    final capBps = input.resolvedMaxDiscountBps;
    if (capBps < 0 || capBps > RbacPolicy.maxBasisPoints) {
      throw const ValidationFailure(
        'Discount limit must be between 0% and 100%.',
      );
    }

    final cleanPin = input.pin?.trim();
    String? hashedPin;
    if (input.id == null) {
      if (cleanPin == null || cleanPin.isEmpty) {
        throw const ValidationFailure(
          '4 to 6 digit PIN is required for new staff.',
        );
      }
      hashedPin = await pinHasher.hash(cleanPin);
    } else if (cleanPin != null && cleanPin.isNotEmpty) {
      hashedPin = await pinHasher.hash(cleanPin);
    }

    final nowIso = clock.nowIsoTimestamp();

    try {
      return await db.transaction<StaffProfileRow>(() async {
      if (input.id == null) {
        final createdId = await db.into(db.staffProfiles).insert(
              StaffProfilesCompanion.insert(
                name: cleanName,
                role: input.role.dbValue,
                pinHash: hashedPin!,
                maxDiscountBps: capBps,
                canVoidBill: Value<bool>(input.resolvedCanVoidBill),
                canViewKhata: Value<bool>(input.resolvedCanViewKhata),
                canViewCost: Value<bool>(input.resolvedCanViewCost),
                canManageStaff: Value<bool>(
                  input.role == StaffRole.owner && input.resolvedCanManageStaff,
                ),
                canEditPrices: Value<bool>(input.resolvedCanEditPrices),
                active: Value<bool>(input.active),
                createdAt: nowIso,
                updatedAt: nowIso,
              ),
            );
        await AuditChainService(db: db, clock: clock)
            .recordStaffRoleChangeInTx(
          staffId: createdId,
          staffName: cleanName,
          role: input.role,
          active: input.active,
          actor: actingActor,
          isCreate: true,
        );
        return (await getById(createdId))!;
      }

      final existing = await getById(input.id!);
      if (existing == null) {
        throw StorageFailure('Staff profile #${input.id} was not found.');
      }

      final activeOwners = await (db.select(db.staffProfiles)
            ..where(
              ($StaffProfilesTable t) =>
                  t.role.equals(StaffRole.owner.dbValue) & t.active.equals(true),
            ))
          .get();

      RbacPolicy.assertCanDeactivateOrDemote(
        currentRole: StaffRole.fromDbValue(existing.role),
        currentlyActive: existing.active,
        nextRole: input.role,
        nextActive: input.active,
        activeOwnerCount: activeOwners.length,
      );

      await (db.update(db.staffProfiles)
            ..where(($StaffProfilesTable t) => t.id.equals(existing.id)))
          .write(
        StaffProfilesCompanion(
          name: Value<String>(cleanName),
          role: Value<String>(input.role.dbValue),
          pinHash: hashedPin != null
              ? Value<String>(hashedPin)
              : const Value<String>.absent(),
          maxDiscountBps: Value<int>(capBps),
          canVoidBill: Value<bool>(input.resolvedCanVoidBill),
          canViewKhata: Value<bool>(input.resolvedCanViewKhata),
          canViewCost: Value<bool>(input.resolvedCanViewCost),
          canManageStaff: Value<bool>(
            input.role == StaffRole.owner && input.resolvedCanManageStaff,
          ),
          canEditPrices: Value<bool>(input.resolvedCanEditPrices),
          active: Value<bool>(input.active),
          updatedAt: Value<String>(nowIso),
        ),
      );

      await AuditChainService(db: db, clock: clock)
          .recordStaffRoleChangeInTx(
        staffId: existing.id,
        staffName: cleanName,
        role: input.role,
        active: input.active,
        actor: actingActor,
        isCreate: false,
      );

      return (await getById(existing.id))!;
    });
    } on ValidationFailure catch (err) {
      await _logBlockedStaffMutation(
        actingActor: actingActor,
        targetStaffId: input.id,
        targetName: cleanName,
        attemptedRole: input.role,
        attemptedDiscountBps: capBps,
        reason: err.message,
      );
      rethrow;
    }
  }

  Future<void> _logBlockedStaffMutation({
    StaffActor? actingActor,
    required int? targetStaffId,
    required String targetName,
    required StaffRole attemptedRole,
    required int attemptedDiscountBps,
    required String reason,
  }) {
    final actorLabel = actingActor == null
        ? 'Unauthenticated caller'
        : '${actingActor.name} (${actingActor.role.displayLabel})';
    return AuditChainService(db: db, clock: clock).appendEvent(
      eventType: SecurityAuditEventType.staffRoleChange,
      severity: AuditSeverity.high,
      actor: actingActor,
      entityType: 'staff',
      entityId: targetStaffId,
      summary:
          'Blocked privilege escalation by $actorLabel targeting "$targetName" (${attemptedRole.displayLabel}).',
      payload: <String, Object?>{
        'blocked': true,
        'targetName': targetName,
        'attemptedRole': attemptedRole.dbValue,
        'attemptedMaxDiscountBps': attemptedDiscountBps,
        'reason': reason,
      },
    );
  }

  /// Verifies [pin] against active profile [staffId] in constant time.
  /// Returns matching [StaffActor], or `null` if inactive/missing/wrong PIN.
  Future<StaffActor?> verifyStaffPin({
    required int staffId,
    required String pin,
  }) async {
    final row = await getById(staffId);
    if (row == null) return null;
    if (!row.active) {
      await AuditChainService(db: db, clock: clock).recordPinFailure(
        actor: toActor(row),
        contextLabel: 'staff.switch#$staffId',
      );
      return null;
    }
    final ok = await pinHasher.verify(pin.trim(), row.pinHash);
    if (!ok) {
      await AuditChainService(db: db, clock: clock).recordPinFailure(
        actor: toActor(row),
        contextLabel: 'staff.switch#$staffId',
      );
      return null;
    }
    final actor = toActor(row);
    await AuditChainService(db: db, clock: clock).recordLogin(
      actor: actor,
      method: 'staff_pin',
    );
    return actor;
  }

  /// Finds the first active staff member whose salted PIN hash matches [pin].
  Future<StaffActor?> authenticateByPin(String pin) async {
    final trimmed = pin.trim();
    if (trimmed.isEmpty) return null;
    final activeRows = await (db.select(db.staffProfiles)
          ..where(($StaffProfilesTable t) => t.active.equals(true))
          ..orderBy(<OrderingTerm Function($StaffProfilesTable)>[
            ($StaffProfilesTable t) => OrderingTerm.asc(t.id),
          ]))
        .get();

    for (final row in activeRows) {
      if (await pinHasher.verify(trimmed, row.pinHash)) {
        return toActor(row);
      }
    }
    return null;
  }
}
