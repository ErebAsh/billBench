// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:drift/drift.dart';

/// Store staff roles with hierarchical default privilege presets (`Phase 122`).
enum StaffRole {
  owner('owner', 'Owner', 10000),
  manager('manager', 'Manager', 2500),
  cashier('cashier', 'Cashier', 500);

  const StaffRole(
    this.dbValue,
    this.displayLabel,
    this.defaultMaxDiscountBps,
  );

  final String dbValue;
  final String displayLabel;

  /// Default discount ceiling in basis points (`10000` == `100%`).
  final int defaultMaxDiscountBps;

  static StaffRole fromDbValue(String raw) {
    final normalized = raw.trim().toLowerCase();
    for (final value in values) {
      if (value.dbValue == normalized) return value;
    }
    return StaffRole.cashier;
  }
}

/// Persisted multi-cashier and supervisor profiles with salted PBKDF2 PIN
/// hashes and explicit per-action RBAC flags (`Phase 122`).
@DataClassName('StaffProfileRow')
@TableIndex(
  name: 'idx_staff_profiles_role_active',
  columns: {#active, #role},
)
class StaffProfiles extends Table {
  @override
  String get tableName => 'staff_profiles';

  IntColumn get id => integer().autoIncrement()();
  TextColumn get name => text()();
  TextColumn get role => text()();
  TextColumn get pinHash => text().named('pin_hash')();

  /// Maximum bill discount allowed without manager override (`0..10000` bps).
  IntColumn get maxDiscountBps => integer().named('max_discount_bps')();
  BoolColumn get canVoidBill => boolean()
      .named('can_void_bill')
      .withDefault(const Constant<bool>(false))();
  BoolColumn get canViewKhata => boolean()
      .named('can_view_khata')
      .withDefault(const Constant<bool>(false))();
  BoolColumn get canViewCost => boolean()
      .named('can_view_cost')
      .withDefault(const Constant<bool>(false))();
  BoolColumn get canManageStaff => boolean()
      .named('can_manage_staff')
      .withDefault(const Constant<bool>(false))();
  BoolColumn get canEditPrices => boolean()
      .named('can_edit_prices')
      .withDefault(const Constant<bool>(false))();
  BoolColumn get active =>
      boolean().withDefault(const Constant<bool>(true))();
  TextColumn get createdAt => text().named('created_at')();
  TextColumn get updatedAt => text().named('updated_at')();

  @override
  List<String> get customConstraints => const <String>[
        "CHECK (role IN ('owner','manager','cashier'))",
        'CHECK (max_discount_bps >= 0 AND max_discount_bps <= 10000)',
      ];
}
