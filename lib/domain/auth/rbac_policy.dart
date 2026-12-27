// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/data/database/tables/staff_tables.dart';

/// Sensitive retail counter and back-office operations governed by RBAC (`Phase 122`).
enum StaffAction {
  applyDiscount('Apply Bill Discount'),
  voidBill('Void / Cancel Finalized Bill'),
  viewKhata('View Customer Khata Ledger'),
  viewCost('View Purchase Cost & Margins'),
  editPrices('Edit Product Selling Prices'),
  manageStaff('Manage Staff Profiles & Roles'),
  exportReports('View Reports & Export Backups');

  const StaffAction(this.label);

  final String label;
}

/// Immutable pure-domain staff actor snapshot evaluated by [RbacPolicy].
class StaffActor {
  const StaffActor({
    required this.id,
    required this.name,
    required this.role,
    required this.maxDiscountBps,
    required this.canVoidBill,
    required this.canViewKhata,
    required this.canViewCost,
    required this.canManageStaff,
    required this.canEditPrices,
    this.active = true,
  });

  /// Constructs a role-default profile for `Owner`, `Manager`, or `Cashier`.
  factory StaffActor.roleDefaults({
    int id = 1,
    String? name,
    required StaffRole role,
    bool active = true,
  }) {
    final cleanName = (name == null || name.trim().isEmpty)
        ? role.displayLabel
        : name.trim();
    return switch (role) {
      StaffRole.owner => StaffActor(
          id: id,
          name: cleanName,
          role: StaffRole.owner,
          maxDiscountBps: StaffRole.owner.defaultMaxDiscountBps,
          canVoidBill: true,
          canViewKhata: true,
          canViewCost: true,
          canManageStaff: true,
          canEditPrices: true,
          active: active,
        ),
      StaffRole.manager => StaffActor(
          id: id,
          name: cleanName,
          role: StaffRole.manager,
          maxDiscountBps: StaffRole.manager.defaultMaxDiscountBps,
          canVoidBill: true,
          canViewKhata: true,
          canViewCost: true,
          canManageStaff: false,
          canEditPrices: true,
          active: active,
        ),
      StaffRole.cashier => StaffActor(
          id: id,
          name: cleanName,
          role: StaffRole.cashier,
          maxDiscountBps: StaffRole.cashier.defaultMaxDiscountBps,
          canVoidBill: false,
          canViewKhata: false,
          canViewCost: false,
          canManageStaff: false,
          canEditPrices: false,
          active: active,
        ),
    };
  }

  /// Compatibility Owner actor active when single-owner mode has no restricted
  /// staff profile selected.
  factory StaffActor.legacyOwner() => StaffActor.roleDefaults(
        id: 0,
        name: 'Shop Owner',
        role: StaffRole.owner,
      );

  final int id;
  final String name;
  final StaffRole role;

  /// Maximum allowed bill discount in basis points (`500` == `5.0%`).
  final int maxDiscountBps;
  final bool canVoidBill;
  final bool canViewKhata;
  final bool canViewCost;
  final bool canManageStaff;
  final bool canEditPrices;
  final bool active;

  /// Formats [maxDiscountBps] as human-readable percentage (`5%` or `12.5%`).
  String formatDiscountCapLabel() {
    final whole = maxDiscountBps ~/ 100;
    final frac = (maxDiscountBps % 100) ~/ 10;
    if (frac == 0) return '$whole%';
    return '$whole.$frac%';
  }

  StaffActor copyWith({
    int? id,
    String? name,
    StaffRole? role,
    int? maxDiscountBps,
    bool? canVoidBill,
    bool? canViewKhata,
    bool? canViewCost,
    bool? canManageStaff,
    bool? canEditPrices,
    bool? active,
  }) {
    return StaffActor(
      id: id ?? this.id,
      name: name ?? this.name,
      role: role ?? this.role,
      maxDiscountBps: maxDiscountBps ?? this.maxDiscountBps,
      canVoidBill: canVoidBill ?? this.canVoidBill,
      canViewKhata: canViewKhata ?? this.canViewKhata,
      canViewCost: canViewCost ?? this.canViewCost,
      canManageStaff: canManageStaff ?? this.canManageStaff,
      canEditPrices: canEditPrices ?? this.canEditPrices,
      active: active ?? this.active,
    );
  }
}

/// Deterministic permission decision returned by [RbacPolicy].
class RbacDecision {
  const RbacDecision._({
    required this.allowed,
    required this.requiresManagerOverride,
    this.denialReason,
  });

  const RbacDecision.allow()
      : this._(
          allowed: true,
          requiresManagerOverride: false,
          denialReason: null,
        );

  const RbacDecision.deny({
    required String reason,
    bool requiresManagerOverride = false,
  }) : this._(
          allowed: false,
          requiresManagerOverride: requiresManagerOverride,
          denialReason: reason,
        );

  final bool allowed;
  final bool requiresManagerOverride;
  final String? denialReason;
}

/// Pure domain RBAC policy evaluator enforcing role & discount boundaries (`Phase 122`).
abstract final class RbacPolicy {
  static const int maxBasisPoints = 10000;

  /// Evaluates whether [actor] may perform [action] without override.
  static RbacDecision canPerform(StaffActor actor, StaffAction action) {
    if (!actor.active) {
      return RbacDecision.deny(
        reason: 'Staff account "${actor.name}" is inactive.',
        requiresManagerOverride: false,
      );
    }

    switch (action) {
      case StaffAction.applyDiscount:
        if (actor.maxDiscountBps > 0) {
          return const RbacDecision.allow();
        }
        return RbacDecision.deny(
          reason: '${actor.role.displayLabel} role cannot apply bill discounts.',
          requiresManagerOverride: actor.role != StaffRole.owner,
        );
      case StaffAction.voidBill:
        if (actor.canVoidBill) return const RbacDecision.allow();
        return RbacDecision.deny(
          reason:
              '${actor.role.displayLabel} cannot void bills without Manager/Owner approval.',
          requiresManagerOverride: actor.role != StaffRole.owner,
        );
      case StaffAction.viewKhata:
        if (actor.canViewKhata) return const RbacDecision.allow();
        return RbacDecision.deny(
          reason: '${actor.role.displayLabel} role cannot access customer Khata.',
        );
      case StaffAction.viewCost:
        if (actor.canViewCost) return const RbacDecision.allow();
        return RbacDecision.deny(
          reason:
              '${actor.role.displayLabel} role cannot view wholesale cost or margins.',
        );
      case StaffAction.editPrices:
        if (actor.canEditPrices) return const RbacDecision.allow();
        return RbacDecision.deny(
          reason:
              '${actor.role.displayLabel} role cannot edit product catalog prices.',
        );
      case StaffAction.manageStaff:
        if (actor.role == StaffRole.owner && actor.canManageStaff) {
          return const RbacDecision.allow();
        }
        return const RbacDecision.deny(
          reason: 'Only an Owner can create, modify, or deactivate staff profiles.',
        );
      case StaffAction.exportReports:
        if (actor.role == StaffRole.owner || actor.role == StaffRole.manager) {
          return const RbacDecision.allow();
        }
        return RbacDecision.deny(
          reason:
              '${actor.role.displayLabel} role cannot access financial reports or backups.',
        );
    }
  }

  /// Evaluates bill discount [discountPaise] against [subtotalPaise] and
  /// [actor.maxDiscountBps] using exact integer cross-multiplication (zero `double`).
  static RbacDecision evaluateDiscount({
    required StaffActor actor,
    required int subtotalPaise,
    required int discountPaise,
  }) {
    if (!actor.active) {
      return RbacDecision.deny(
        reason: 'Staff account "${actor.name}" is inactive.',
      );
    }
    if (discountPaise < 0) {
      return const RbacDecision.deny(reason: 'Discount cannot be negative.');
    }
    if (discountPaise == 0) {
      return const RbacDecision.allow();
    }
    if (subtotalPaise <= 0) {
      return const RbacDecision.deny(
        reason: 'Cannot apply discount on a zero-subtotal bill.',
      );
    }
    if (discountPaise > subtotalPaise) {
      return const RbacDecision.deny(
        reason: 'Discount cannot exceed bill subtotal.',
      );
    }

    final cappedBps = actor.maxDiscountBps.clamp(0, maxBasisPoints);
    if (cappedBps >= maxBasisPoints) {
      return const RbacDecision.allow();
    }

    // Exact integer inequality: discountPaise / subtotalPaise <= cappedBps / 10000
    final withinCap = discountPaise * maxBasisPoints <= subtotalPaise * cappedBps;
    if (withinCap) {
      return const RbacDecision.allow();
    }

    final capLabel = actor.formatDiscountCapLabel();
    return RbacDecision.deny(
      reason:
          '${actor.role.displayLabel} discount cap is $capLabel — requires Manager/Owner approval.',
      requiresManagerOverride: actor.role != StaffRole.owner,
    );
  }

  /// Throws [AuthFailure] when [actor] lacks permission for [action].
  static void assertAuthorized(StaffActor actor, StaffAction action) {
    final decision = canPerform(actor, action);
    if (!decision.allowed) {
      throw AuthFailure(
        decision.denialReason ?? 'Unauthorized action: ${action.label}.',
      );
    }
  }

  /// Prevents non-Owners from escalating roles or creating Owners/Managers.
  static void assertCanAssignRole({
    required StaffActor actor,
    required StaffRole targetRole,
  }) {
    assertAuthorized(actor, StaffAction.manageStaff);
    if (actor.role != StaffRole.owner) {
      throw const AuthFailure('Only an Owner can assign staff roles.');
    }
    // Owner can assign any role (Owner, Manager, Cashier).
    if (!StaffRole.values.contains(targetRole)) {
      throw const ValidationFailure('Invalid target staff role.');
    }
  }

  /// Prevents deactivating or demoting the sole remaining active `Owner`.
  static void assertCanDeactivateOrDemote({
    required StaffRole currentRole,
    required bool currentlyActive,
    required StaffRole nextRole,
    required bool nextActive,
    required int activeOwnerCount,
  }) {
    final wasActiveOwner = currentRole == StaffRole.owner && currentlyActive;
    final staysActiveOwner = nextRole == StaffRole.owner && nextActive;
    if (wasActiveOwner && !staysActiveOwner && activeOwnerCount <= 1) {
      throw const ValidationFailure(
        'Cannot remove or deactivate the last active Owner profile.',
      );
    }
  }
}
