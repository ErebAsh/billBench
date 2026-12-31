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

/// Lifecycle state of a cash-drawer shift (`Phase 123`).
enum ShiftStatus {
  open('open', 'Open'),
  closed('closed', 'Closed'),
  handedOver('handed_over', 'Handed Over');

  const ShiftStatus(this.dbValue, this.displayLabel);

  final String dbValue;
  final String displayLabel;

  static ShiftStatus fromDbValue(String raw) {
    final normalized = raw.trim().toLowerCase();
    for (final value in values) {
      if (value.dbValue == normalized) return value;
    }
    return ShiftStatus.closed;
  }
}

/// Cash-drawer shift open, blind count close, and handover records (`Phase 123`).
@DataClassName('CashShiftRow')
@TableIndex(
  name: 'idx_cash_shifts_status_opened',
  columns: {#status, #openedAt},
)
@TableIndex(
  name: 'idx_cash_shifts_staff',
  columns: {#staffId, #openedAt},
)
class CashShifts extends Table {
  @override
  String get tableName => 'cash_shifts';

  IntColumn get id => integer().autoIncrement()();
  IntColumn get branchId =>
      integer().named('branch_id').withDefault(const Constant<int>(1))();
  TextColumn get shiftNo => text().named('shift_no').unique()();
  IntColumn get staffId =>
      integer().named('staff_id').nullable().references(StaffProfiles, #id)();
  TextColumn get staffNameSnapshot => text().named('staff_name_snapshot')();
  TextColumn get status => text()();
  TextColumn get openedAt => text().named('opened_at')();
  TextColumn get closedAt => text().named('closed_at').nullable()();
  IntColumn get openingCashPaise => integer().named('opening_cash_paise')();
  TextColumn get openingDenomJson =>
      text().named('opening_denom_json').nullable()();
  IntColumn get cashOutPaise =>
      integer().named('cash_out_paise').withDefault(const Constant<int>(0))();
  IntColumn get expectedCashPaise =>
      integer().named('expected_cash_paise').nullable()();
  IntColumn get countedCashPaise =>
      integer().named('counted_cash_paise').nullable()();
  TextColumn get countedDenomJson =>
      text().named('counted_denom_json').nullable()();
  IntColumn get variancePaise => integer().named('variance_paise').nullable()();
  IntColumn get handoverToStaffId => integer()
      .named('handover_to_staff_id')
      .nullable()
      .references(StaffProfiles, #id)();
  TextColumn get handoverToNameSnapshot =>
      text().named('handover_to_name_snapshot').nullable()();
  TextColumn get notes => text().nullable()();

  @override
  List<String> get customConstraints => const <String>[
        "CHECK (status IN ('open','closed','handed_over'))",
        'CHECK (opening_cash_paise >= 0)',
        'CHECK (cash_out_paise >= 0)',
        'CHECK (expected_cash_paise IS NULL OR expected_cash_paise >= 0)',
        'CHECK (counted_cash_paise IS NULL OR counted_cash_paise >= 0)',
      ];
}
