// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:convert';

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/money/paise_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/database/tables/staff_tables.dart';
import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Shared Riverpod provider for blind cash-drawer shift management (`Phase 123`).
final shiftRepositoryProvider = Provider<ShiftRepository>((Ref ref) {
  return ShiftRepository(
    db: ref.watch(appDatabaseProvider),
    clock: ref.watch(appClockProvider),
  );
});

/// Reactive stream of the single currently open shift, or `null`.
final openShiftProvider = StreamProvider<CashShiftRow?>(
  (Ref ref) => ref.watch(shiftRepositoryProvider).watchOpenShift(),
);

/// Reactive stream of recent shifts ordered newest-first.
final shiftHistoryProvider = StreamProvider<List<CashShiftRow>>(
  (Ref ref) => ref.watch(shiftRepositoryProvider).watchShiftHistory(),
);

/// Supported Indian cash-drawer denominations ordered largest to smallest in
/// exact whole paise (`₹500` notes down to `50p` coins).
const List<int> kDrawerDenominationPaise = <int>[
  50000, // ₹500 note
  20000, // ₹200 note
  10000, // ₹100 note
  5000, // ₹50 note
  2000, // ₹20 note
  1000, // ₹10 note/coin
  500, // ₹5 coin
  200, // ₹2 coin
  100, // ₹1 coin
  50, // 50p coin
];

/// Formats a drawer denomination value cleanly (`₹500`, `₹50`, `₹1`, `50p`).
String formatDenominationLabel(int denomPaise) {
  if (denomPaise >= 100 && denomPaise % 100 == 0) {
    return '₹${denomPaise ~/ 100}';
  }
  return '${denomPaise}p';
}

/// Strictly integer-paise denomination count map (`Phase 123`).
class CashDenominationCount {
  CashDenominationCount(Map<int, int> countsByDenomPaise)
      : countsByDenomPaise = _validateAndCopy(countsByDenomPaise);

  factory CashDenominationCount.empty() =>
      CashDenominationCount(const <int, int>{});

  factory CashDenominationCount.fromJsonString(String rawJson) {
    final decoded = jsonDecode(rawJson);
    if (decoded is! Map<Object?, Object?>) {
      throw const ValidationFailure('Invalid denomination payload format.');
    }
    final parsed = <int, int>{};
    for (final entry in decoded.entries) {
      final denom = int.tryParse('${entry.key}');
      final qty = entry.value;
      if (denom == null || qty is! int) {
        throw const ValidationFailure(
          'Denomination payload contains non-integer quantities.',
        );
      }
      parsed[denom] = qty;
    }
    return CashDenominationCount(parsed);
  }

  final Map<int, int> countsByDenomPaise;

  static Map<int, int> _validateAndCopy(Map<int, int> raw) {
    final clean = <int, int>{};
    for (final denom in kDrawerDenominationPaise) {
      final qty = raw[denom] ?? 0;
      if (qty < 0) {
        throw ValidationFailure(
          'Count for ${formatDenominationLabel(denom)} cannot be negative.',
        );
      }
      if (qty > 0) {
        clean[denom] = qty;
      }
    }
    for (final key in raw.keys) {
      if (!kDrawerDenominationPaise.contains(key)) {
        throw ValidationFailure('Unsupported denomination value: $key paise.');
      }
    }
    return Map<int, int>.unmodifiable(clean);
  }

  int countFor(int denomPaise) => countsByDenomPaise[denomPaise] ?? 0;

  int subtotalFor(int denomPaise) => countFor(denomPaise) * denomPaise;

  /// Exact integer sum `SUM(denomPaise * count)`.
  int get totalPaise {
    var sum = 0;
    for (final entry in countsByDenomPaise.entries) {
      sum += entry.key * entry.value;
    }
    return sum;
  }

  int get totalNoteAndCoinPieces {
    var sum = 0;
    for (final count in countsByDenomPaise.values) {
      sum += count;
    }
    return sum;
  }

  String toJsonString() {
    final jsonMap = <String, int>{
      for (final entry in countsByDenomPaise.entries)
        '${entry.key}': entry.value,
    };
    return jsonEncode(jsonMap);
  }
}

/// Pure integer-paise cash-drawer expected vs counted reconciliation breakdown.
class ShiftVarianceBreakdown {
  const ShiftVarianceBreakdown({
    required this.openingCashPaise,
    required this.cashSalesPaise,
    required this.cashKhataRepaymentsPaise,
    required this.cashRefundsPaise,
    required this.cashOutPaise,
    required this.expectedCashPaise,
    required this.countedCashPaise,
    required this.variancePaise,
  });

  final int openingCashPaise;
  final int cashSalesPaise;
  final int cashKhataRepaymentsPaise;
  final int cashRefundsPaise;
  final int cashOutPaise;
  final int expectedCashPaise;
  final int countedCashPaise;

  /// Signed variance: `0` matched, `> 0` excess cash, `< 0` cash shortage.
  final int variancePaise;

  bool get isBalanced => variancePaise == 0;
  bool get isShort => variancePaise < 0;
  bool get isExcess => variancePaise > 0;

  String formatVarianceLabel() {
    if (variancePaise == 0) return 'Matched (₹0.00)';
    if (variancePaise > 0) {
      return '+${PaiseFormatter.format(variancePaise)} Over';
    }
    return '-${PaiseFormatter.format(variancePaise.abs())} Short';
  }
}

/// Pure integer cash-drawer arithmetic (`Phase 123`).
abstract final class ShiftVarianceMath {
  static ShiftVarianceBreakdown compute({
    required int openingCashPaise,
    required int cashSalesPaise,
    required int cashKhataRepaymentsPaise,
    required int cashRefundsPaise,
    required int cashOutPaise,
    required int countedCashPaise,
  }) {
    if (openingCashPaise < 0 ||
        cashSalesPaise < 0 ||
        cashKhataRepaymentsPaise < 0 ||
        cashRefundsPaise < 0 ||
        cashOutPaise < 0 ||
        countedCashPaise < 0) {
      throw const ValidationFailure('Cash drawer amounts cannot be negative.');
    }
    final rawExpected = openingCashPaise +
        cashSalesPaise +
        cashKhataRepaymentsPaise -
        cashRefundsPaise -
        cashOutPaise;
    final expected = rawExpected < 0 ? 0 : rawExpected;
    final variance = countedCashPaise - expected;
    return ShiftVarianceBreakdown(
      openingCashPaise: openingCashPaise,
      cashSalesPaise: cashSalesPaise,
      cashKhataRepaymentsPaise: cashKhataRepaymentsPaise,
      cashRefundsPaise: cashRefundsPaise,
      cashOutPaise: cashOutPaise,
      expectedCashPaise: expected,
      countedCashPaise: countedCashPaise,
      variancePaise: variance,
    );
  }
}

/// Input payload for opening a cash-drawer shift (`Phase 123`).
class OpenShiftInput {
  const OpenShiftInput({
    this.staffId,
    required this.staffName,
    this.openingCashPaise,
    this.denominations,
    this.notes,
  });

  final int? staffId;
  final String staffName;
  final int? openingCashPaise;
  final CashDenominationCount? denominations;
  final String? notes;
}

/// Input payload for blind closing an open shift.
class CloseShiftInput {
  const CloseShiftInput({
    required this.shiftId,
    this.countedCashPaise,
    this.denominations,
    this.cashOutPaise = 0,
    this.notes,
  });

  final int shiftId;
  final int? countedCashPaise;
  final CashDenominationCount? denominations;
  final int cashOutPaise;
  final String? notes;
}

/// Input payload for atomic blind handover to an incoming staff member.
class HandoverShiftInput {
  const HandoverShiftInput({
    required this.outgoingShiftId,
    required this.incomingStaffName,
    this.incomingStaffId,
    this.countedCashPaise,
    this.denominations,
    this.cashOutPaise = 0,
    this.nextShiftOpeningCashPaise,
    this.notes,
  });

  final int outgoingShiftId;
  final int? incomingStaffId;
  final String incomingStaffName;
  final int? countedCashPaise;
  final CashDenominationCount? denominations;
  final int cashOutPaise;
  final int? nextShiftOpeningCashPaise;
  final String? notes;
}

/// Output returned after closing or handing over a shift, revealing the
/// expected vs counted reconciliation breakdown.
class ShiftReconciliationResult {
  const ShiftReconciliationResult({
    required this.closedShift,
    required this.breakdown,
    this.openedNextShift,
  });

  final CashShiftRow closedShift;
  final ShiftVarianceBreakdown breakdown;
  final CashShiftRow? openedNextShift;
}

/// Manages `cash_shifts` open, blind denomination close, and atomic handover
/// inside SQLite transactions (`Phase 123`).
class ShiftRepository {
  ShiftRepository({
    required this.db,
    this.clock = const SystemClock(),
  });

  final AppDatabase db;
  final AppClock clock;

  static String formatShiftNumber(int shiftId) => 'SH-${1000 + shiftId}';

  /// Watches the active open shift, or `null` if no shift is open.
  Stream<CashShiftRow?> watchOpenShift() {
    final query = db.select(db.cashShifts)
      ..where(
        ($CashShiftsTable t) => t.status.equals(ShiftStatus.open.dbValue),
      )
      ..orderBy(<OrderingTerm Function($CashShiftsTable)>[
        ($CashShiftsTable t) => OrderingTerm.desc(t.id),
      ])
      ..limit(1);
    return query.watchSingleOrNull();
  }

  /// Loads the currently open shift, or `null`.
  Future<CashShiftRow?> getOpenShift() {
    final query = db.select(db.cashShifts)
      ..where(
        ($CashShiftsTable t) => t.status.equals(ShiftStatus.open.dbValue),
      )
      ..orderBy(<OrderingTerm Function($CashShiftsTable)>[
        ($CashShiftsTable t) => OrderingTerm.desc(t.id),
      ])
      ..limit(1);
    return query.getSingleOrNull();
  }

  /// Watches closed/handed-over and open shifts ordered newest-first.
  Stream<List<CashShiftRow>> watchShiftHistory({int limit = 30}) {
    final query = db.select(db.cashShifts)
      ..orderBy(<OrderingTerm Function($CashShiftsTable)>[
        ($CashShiftsTable t) => OrderingTerm.desc(t.openedAt),
        ($CashShiftsTable t) => OrderingTerm.desc(t.id),
      ])
      ..limit(limit);
    return query.watch();
  }

  /// Lists shifts ordered newest-first.
  Future<List<CashShiftRow>> listShiftHistory({int limit = 30}) {
    final query = db.select(db.cashShifts)
      ..orderBy(<OrderingTerm Function($CashShiftsTable)>[
        ($CashShiftsTable t) => OrderingTerm.desc(t.openedAt),
        ($CashShiftsTable t) => OrderingTerm.desc(t.id),
      ])
      ..limit(limit);
    return query.get();
  }

  /// Suggests opening float from the most recently closed/handed-over shift.
  Future<int> getSuggestedOpeningFloatPaise() async {
    final latestClosed = await (db.select(db.cashShifts)
          ..where(
            ($CashShiftsTable t) =>
                t.status.equals(ShiftStatus.open.dbValue).not(),
          )
          ..orderBy(<OrderingTerm Function($CashShiftsTable)>[
            ($CashShiftsTable t) => OrderingTerm.desc(t.closedAt),
            ($CashShiftsTable t) => OrderingTerm.desc(t.id),
          ])
          ..limit(1))
        .getSingleOrNull();
    return latestClosed?.countedCashPaise ?? 0;
  }

  /// Computes exact integer drawer activity for [shift] up to [untilIso].
  Future<ShiftVarianceBreakdown> computeShiftBreakdown(
    CashShiftRow shift, {
    required int cashOutPaise,
    required int countedCashPaise,
    String? untilIso,
  }) async {
    final endIso = untilIso ?? shift.closedAt ?? clock.nowIsoTimestamp();
    final vars = <Variable<Object>>[
      Variable.withString(shift.openedAt),
      Variable.withString(endIso),
    ];

    final cashSalesRow = await db
        .customSelect(
          'SELECT COALESCE(SUM(p.amount_paise), 0) AS total_cash '
          'FROM payments p '
          'INNER JOIN bills b ON b.id = p.bill_id '
          "WHERE b.status = 'final' AND p.method = 'cash' "
          'AND b.created_at >= ? AND b.created_at <= ?;',
          variables: vars,
        )
        .getSingle();

    final cashRepayRow = await db
        .customSelect(
          'SELECT COALESCE(SUM(amount_paise), 0) AS total_repay '
          'FROM payments '
          "WHERE bill_id IS NULL AND method = 'cash' "
          'AND paid_at >= ? AND paid_at <= ?;',
          variables: vars,
        )
        .getSingle();

    final cashRefundRow = await db
        .customSelect(
          'SELECT COALESCE(SUM(cash_refund_paise), 0) AS total_refund '
          'FROM sales_returns '
          'WHERE created_at >= ? AND created_at <= ?;',
          variables: vars,
        )
        .getSingle();

    return ShiftVarianceMath.compute(
      openingCashPaise: shift.openingCashPaise,
      cashSalesPaise: cashSalesRow.read<int>('total_cash'),
      cashKhataRepaymentsPaise: cashRepayRow.read<int>('total_repay'),
      cashRefundsPaise: cashRefundRow.read<int>('total_refund'),
      cashOutPaise: cashOutPaise,
      countedCashPaise: countedCashPaise,
    );
  }

  /// Opens a new cash-drawer shift atomically when no other shift is open.
  Future<CashShiftRow> openShift(OpenShiftInput input) async {
    final cleanName = input.staffName.trim();
    if (cleanName.isEmpty) {
      throw const ValidationFailure('Staff name is required to open a shift.');
    }

    final resolvedOpening = _resolveAmountAndDenoms(
      explicitPaise: input.openingCashPaise,
      denominations: input.denominations,
      fieldLabel: 'opening float',
    );
    final openedAt = clock.nowIsoTimestamp();

    return db.transaction<CashShiftRow>(() async {
      final existingOpen = await getOpenShift();
      if (existingOpen != null) {
        throw ValidationFailure(
          'Shift ${existingOpen.shiftNo} is already open. '
          'Close or hand over before opening another.',
        );
      }
      return _insertOpenShiftInTx(
        staffId: input.staffId,
        staffName: cleanName,
        openingCashPaise: resolvedOpening.amountPaise,
        openingDenomJson: resolvedOpening.denomJson,
        openedAt: openedAt,
        notes: input.notes,
      );
    });
  }

  /// Closes an open shift using a blind cash count and persists expected vs
  /// counted variance in exact integer paise.
  Future<ShiftReconciliationResult> closeShift(CloseShiftInput input) async {
    if (input.cashOutPaise < 0) {
      throw const ValidationFailure('Cash paid out cannot be negative.');
    }
    final resolvedCounted = _resolveAmountAndDenoms(
      explicitPaise: input.countedCashPaise,
      denominations: input.denominations,
      fieldLabel: 'counted drawer cash',
    );
    final closedAt = clock.nowIsoTimestamp();

    return db.transaction<ShiftReconciliationResult>(() async {
      return _closeShiftInTx(
        shiftId: input.shiftId,
        targetStatus: ShiftStatus.closed,
        countedCashPaise: resolvedCounted.amountPaise,
        countedDenomJson: resolvedCounted.denomJson,
        cashOutPaise: input.cashOutPaise,
        closedAt: closedAt,
        notes: input.notes,
      );
    });
  }

  /// Atomically closes [input.outgoingShiftId] as `handed_over` and opens a
  /// successor shift for [input.incomingStaffName] inside one SQLite transaction.
  Future<ShiftReconciliationResult> handoverShift(
    HandoverShiftInput input, {
    @visibleForTesting Future<void> Function()? onBeforeCommit,
  }) async {
    final cleanIncoming = input.incomingStaffName.trim();
    if (cleanIncoming.isEmpty) {
      throw const ValidationFailure(
        'Incoming cashier or manager name is required for handover.',
      );
    }
    if (input.cashOutPaise < 0) {
      throw const ValidationFailure('Cash paid out cannot be negative.');
    }
    final resolvedCounted = _resolveAmountAndDenoms(
      explicitPaise: input.countedCashPaise,
      denominations: input.denominations,
      fieldLabel: 'counted drawer cash',
    );
    final nextOpening = input.nextShiftOpeningCashPaise ?? resolvedCounted.amountPaise;
    if (nextOpening < 0) {
      throw const ValidationFailure('Next shift opening cash cannot be negative.');
    }

    final nowIso = clock.nowIsoTimestamp();

    return db.transaction<ShiftReconciliationResult>(() async {
      final closedResult = await _closeShiftInTx(
        shiftId: input.outgoingShiftId,
        targetStatus: ShiftStatus.handedOver,
        countedCashPaise: resolvedCounted.amountPaise,
        countedDenomJson: resolvedCounted.denomJson,
        cashOutPaise: input.cashOutPaise,
        closedAt: nowIso,
        handoverToStaffId: input.incomingStaffId,
        handoverToNameSnapshot: cleanIncoming,
        notes: input.notes,
      );

      final nextShift = await _insertOpenShiftInTx(
        staffId: input.incomingStaffId,
        staffName: cleanIncoming,
        openingCashPaise: nextOpening,
        openingDenomJson: input.nextShiftOpeningCashPaise == null
            ? resolvedCounted.denomJson
            : null,
        openedAt: nowIso,
        notes: 'Handover from ${closedResult.closedShift.shiftNo}',
      );

      if (onBeforeCommit != null) {
        await onBeforeCommit();
      }

      return ShiftReconciliationResult(
        closedShift: closedResult.closedShift,
        breakdown: closedResult.breakdown,
        openedNextShift: nextShift,
      );
    });
  }

  Future<CashShiftRow> _insertOpenShiftInTx({
    required int? staffId,
    required String staffName,
    required int openingCashPaise,
    required String? openingDenomJson,
    required String openedAt,
    String? notes,
  }) async {
    final tempNo = 'TMP-${clock.now().microsecondsSinceEpoch}';
    final cleanNotes = notes?.trim();
    final insertedId = await db.into(db.cashShifts).insert(
          CashShiftsCompanion.insert(
            shiftNo: tempNo,
            staffId: Value<int?>(staffId),
            staffNameSnapshot: staffName,
            status: ShiftStatus.open.dbValue,
            openedAt: openedAt,
            openingCashPaise: openingCashPaise,
            openingDenomJson: Value<String?>(openingDenomJson),
            notes: Value<String?>(
              cleanNotes == null || cleanNotes.isEmpty ? null : cleanNotes,
            ),
          ),
        );

    final finalNo = formatShiftNumber(insertedId);
    await (db.update(db.cashShifts)
          ..where(($CashShiftsTable t) => t.id.equals(insertedId)))
        .write(CashShiftsCompanion(shiftNo: Value<String>(finalNo)));

    return (db.select(db.cashShifts)
          ..where(($CashShiftsTable t) => t.id.equals(insertedId)))
        .getSingle();
  }

  Future<ShiftReconciliationResult> _closeShiftInTx({
    required int shiftId,
    required ShiftStatus targetStatus,
    required int countedCashPaise,
    required String? countedDenomJson,
    required int cashOutPaise,
    required String closedAt,
    int? handoverToStaffId,
    String? handoverToNameSnapshot,
    String? notes,
  }) async {
    final shift = await (db.select(db.cashShifts)
          ..where(($CashShiftsTable t) => t.id.equals(shiftId)))
        .getSingleOrNull();
    if (shift == null) {
      throw StorageFailure('Shift #$shiftId was not found.');
    }
    if (ShiftStatus.fromDbValue(shift.status) != ShiftStatus.open) {
      throw ValidationFailure('Shift ${shift.shiftNo} is already closed.');
    }

    final breakdown = await computeShiftBreakdown(
      shift,
      cashOutPaise: cashOutPaise,
      countedCashPaise: countedCashPaise,
      untilIso: closedAt,
    );

    final cleanNotes = notes?.trim();
    final mergedNotes = (cleanNotes == null || cleanNotes.isEmpty)
        ? shift.notes
        : cleanNotes;

    await (db.update(db.cashShifts)
          ..where(($CashShiftsTable t) => t.id.equals(shiftId)))
        .write(
      CashShiftsCompanion(
        status: Value<String>(targetStatus.dbValue),
        closedAt: Value<String?>(closedAt),
        cashOutPaise: Value<int>(cashOutPaise),
        expectedCashPaise: Value<int?>(breakdown.expectedCashPaise),
        countedCashPaise: Value<int?>(breakdown.countedCashPaise),
        countedDenomJson: Value<String?>(countedDenomJson),
        variancePaise: Value<int?>(breakdown.variancePaise),
        handoverToStaffId: Value<int?>(handoverToStaffId),
        handoverToNameSnapshot: Value<String?>(handoverToNameSnapshot),
        notes: Value<String?>(mergedNotes),
      ),
    );

    final updated = await (db.select(db.cashShifts)
          ..where(($CashShiftsTable t) => t.id.equals(shiftId)))
        .getSingle();

    return ShiftReconciliationResult(
      closedShift: updated,
      breakdown: breakdown,
    );
  }

  static ({int amountPaise, String? denomJson}) _resolveAmountAndDenoms({
    required int? explicitPaise,
    required CashDenominationCount? denominations,
    required String fieldLabel,
  }) {
    if (denominations != null) {
      final denomSum = denominations.totalPaise;
      if (explicitPaise != null && explicitPaise != denomSum) {
        throw ValidationFailure(
          'Explicit $fieldLabel ($explicitPaise paise) does not match '
          'denomination sum ($denomSum paise).',
        );
      }
      return (amountPaise: denomSum, denomJson: denominations.toJsonString());
    }
    final amount = explicitPaise ?? 0;
    if (amount < 0) {
      throw ValidationFailure('Amount for $fieldLabel cannot be negative.');
    }
    return (amountPaise: amount, denomJson: null);
  }
}
