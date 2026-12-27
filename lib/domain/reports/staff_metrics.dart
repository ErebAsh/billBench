// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/core/money/paise_formatter.dart';
import 'package:billbench/data/database/tables/staff_tables.dart';

/// Sort order options for [StaffReportsScreen] cashier leaderboard cards (`Phase 127`).
enum StaffMetricsSortBy {
  salesDesc('Highest Sales'),
  billsPerHourDesc('Bills / Hour'),
  avgBasketDesc('Avg Basket'),
  varianceAbsDesc('Cash Variance');

  const StaffMetricsSortBy(this.label);

  final String label;
}

/// Immutable staff profile snapshot fed into [StaffMetricsCalculator].
class StaffMemberInput {
  const StaffMemberInput({
    required this.id,
    required this.name,
    required this.role,
    this.active = true,
  });

  final int id;
  final String name;
  final StaffRole role;
  final bool active;
}

/// Immutable bill observation with tender splits fed into [StaffMetricsCalculator].
class StaffBillMetricInput {
  const StaffBillMetricInput({
    required this.billId,
    required this.createdAtIso,
    required this.status,
    required this.totalPaise,
    this.staffId,
    this.discountPaise = 0,
    this.cashPaise = 0,
    this.upiPaise = 0,
    this.khataPaise = 0,
  });

  final int billId;
  final int? staffId;
  final String createdAtIso;
  final String status;
  final int totalPaise;
  final int discountPaise;
  final int cashPaise;
  final int upiPaise;
  final int khataPaise;

  bool get isFinal => status == 'final';
  bool get isCancelled => status == 'cancelled';
}

/// Immutable cash-drawer shift snapshot fed into [StaffMetricsCalculator].
class StaffShiftMetricInput {
  const StaffShiftMetricInput({
    required this.shiftId,
    required this.shiftNo,
    required this.staffNameSnapshot,
    required this.status,
    required this.openedAtIso,
    required this.openingCashPaise,
    this.staffId,
    this.closedAtIso,
    this.cashOutPaise = 0,
    this.expectedCashPaise,
    this.countedCashPaise,
    this.variancePaise,
    this.handoverToNameSnapshot,
  });

  final int shiftId;
  final String shiftNo;
  final int? staffId;
  final String staffNameSnapshot;
  final ShiftStatus status;
  final String openedAtIso;
  final String? closedAtIso;
  final int openingCashPaise;
  final int cashOutPaise;
  final int? expectedCashPaise;
  final int? countedCashPaise;
  final int? variancePaise;
  final String? handoverToNameSnapshot;

  bool get isOpen => status == ShiftStatus.open;
}

/// Pure integer-paise formatting helpers for rates & durations (`Phase 127`).
abstract final class StaffMetricsFormatters {
  /// Formats integer hundredths of bills-per-hour (`450` -> `'4.50 /hr'`).
  static String formatBillsPerHour(
    int billsPerHourX100, {
    required bool hasShiftDuration,
  }) {
    if (!hasShiftDuration) return '—';
    final whole = billsPerHourX100 ~/ 100;
    final frac = (billsPerHourX100 % 100).toString().padLeft(2, '0');
    return '$whole.$frac /hr';
  }

  /// Formats integer shift seconds concisely (`5400` -> `'1h 30m'`).
  static String formatDurationSeconds(int totalSeconds) {
    if (totalSeconds <= 0) return '0m';
    final totalMinutes = (totalSeconds + 30) ~/ 60;
    final hours = totalMinutes ~/ 60;
    final minutes = totalMinutes % 60;
    if (hours == 0) return '${minutes}m';
    if (minutes == 0) return '${hours}h';
    return '${hours}h ${minutes}m';
  }

  /// Formats signed integer-paise cash variance (`+₹25.00 Over`, `-₹50.00 Short`).
  static String formatSignedVariance(
    int? variancePaise, {
    bool hasClosedShifts = true,
  }) {
    if (!hasClosedShifts || variancePaise == null) {
      return 'Pending Close';
    }
    if (variancePaise == 0) return 'Matched (₹0.00)';
    if (variancePaise > 0) {
      return '+${PaiseFormatter.format(variancePaise)} Over';
    }
    return '-${PaiseFormatter.format(variancePaise.abs())} Short';
  }
}

/// Aggregated integer-paise performance metrics for one cashier/staff ID (`Phase 127`).
class StaffPerformanceRow {
  const StaffPerformanceRow({
    required this.staffId,
    required this.staffName,
    required this.role,
    required this.active,
    this.isSyntheticOwner = false,
    this.finalBillCount = 0,
    this.cancelledBillCount = 0,
    this.finalSalesPaise = 0,
    this.cancelledTotalPaise = 0,
    this.discountTotalPaise = 0,
    this.cashSalesPaise = 0,
    this.upiSalesPaise = 0,
    this.khataSalesPaise = 0,
    this.avgBasketPaise = 0,
    this.shiftCount = 0,
    this.closedShiftCount = 0,
    this.openShiftCount = 0,
    this.totalShiftSeconds = 0,
    this.billsPerHourX100 = 0,
    this.netVariancePaise = 0,
    this.totalShortagePaise = 0,
    this.totalExcessPaise = 0,
    this.maxAbsVariancePaise = 0,
    this.matchedShiftCount = 0,
    this.shortShiftCount = 0,
    this.excessShiftCount = 0,
  });

  /// Persisted `staff_profiles.id`, or `0` for unassigned/legacy owner bucket.
  final int staffId;
  final String staffName;
  final StaffRole role;
  final bool active;
  final bool isSyntheticOwner;

  final int finalBillCount;
  final int cancelledBillCount;
  final int finalSalesPaise;
  final int cancelledTotalPaise;
  final int discountTotalPaise;

  final int cashSalesPaise;
  final int upiSalesPaise;
  final int khataSalesPaise;

  /// Rounded nearest integer paise: `(finalSalesPaise + finalBillCount ~/ 2) ~/ finalBillCount`.
  final int avgBasketPaise;

  final int shiftCount;
  final int closedShiftCount;
  final int openShiftCount;
  final int totalShiftSeconds;

  /// Integer hundredths of finalized bills per shift-hour (`450` == `4.50 /hr`).
  final int billsPerHourX100;

  /// Signed net drawer variance (`SUM(variancePaise)` across closed shifts).
  final int netVariancePaise;

  /// Positive magnitude of all cash shortages across closed shifts.
  final int totalShortagePaise;

  /// Positive magnitude of all cash excesses across closed shifts.
  final int totalExcessPaise;

  /// Largest single-shift absolute variance observed for this staff member.
  final int maxAbsVariancePaise;

  final int matchedShiftCount;
  final int shortShiftCount;
  final int excessShiftCount;

  bool get hasActivity =>
      finalBillCount > 0 || cancelledBillCount > 0 || shiftCount > 0;

  bool get hasVarianceAlert =>
      totalShortagePaise > 0 || totalExcessPaise > 0;

  String formatAvgBasket() => PaiseFormatter.format(avgBasketPaise);

  String formatBillsPerHour() => StaffMetricsFormatters.formatBillsPerHour(
        billsPerHourX100,
        hasShiftDuration: totalShiftSeconds > 0,
      );

  String formatDuration() =>
      StaffMetricsFormatters.formatDurationSeconds(totalShiftSeconds);

  String formatNetVariance() => StaffMetricsFormatters.formatSignedVariance(
        netVariancePaise,
        hasClosedShifts: closedShiftCount > 0,
      );
}

/// Shift-level performance & cash reconciliation summary (`Phase 127`).
class ShiftSummaryRow {
  const ShiftSummaryRow({
    required this.shiftId,
    required this.shiftNo,
    required this.staffId,
    required this.staffName,
    required this.status,
    required this.openedAtIso,
    required this.durationSeconds,
    this.closedAtIso,
    this.billCount = 0,
    this.cancelledBillCount = 0,
    this.salesPaise = 0,
    this.avgBasketPaise = 0,
    this.billsPerHourX100 = 0,
    required this.openingCashPaise,
    this.cashOutPaise = 0,
    this.expectedCashPaise,
    this.countedCashPaise,
    this.variancePaise,
    this.handoverToName,
  });

  final int shiftId;
  final String shiftNo;
  final int? staffId;
  final String staffName;
  final ShiftStatus status;
  final String openedAtIso;
  final String? closedAtIso;
  final int durationSeconds;
  final int billCount;
  final int cancelledBillCount;
  final int salesPaise;
  final int avgBasketPaise;
  final int billsPerHourX100;
  final int openingCashPaise;
  final int cashOutPaise;
  final int? expectedCashPaise;
  final int? countedCashPaise;
  final int? variancePaise;
  final String? handoverToName;

  bool get isOpen => status == ShiftStatus.open;

  String formatDuration() =>
      StaffMetricsFormatters.formatDurationSeconds(durationSeconds);

  String formatAvgBasket() => PaiseFormatter.format(avgBasketPaise);

  String formatBillsPerHour() => StaffMetricsFormatters.formatBillsPerHour(
        billsPerHourX100,
        hasShiftDuration: durationSeconds > 0,
      );

  String formatVarianceLabel() => StaffMetricsFormatters.formatSignedVariance(
        variancePaise,
        hasClosedShifts: !isOpen && variancePaise != null,
      );
}

/// Complete store-wide & per-cashier rollup produced by [StaffMetricsCalculator].
class StaffPerformanceSummary {
  const StaffPerformanceSummary({
    this.totalSalesPaise = 0,
    this.totalFinalBills = 0,
    this.totalCancelledBills = 0,
    this.totalCancelledPaise = 0,
    this.totalDiscountsPaise = 0,
    this.storeAvgBasketPaise = 0,
    this.totalShiftSeconds = 0,
    this.storeBillsPerHourX100 = 0,
    this.totalShifts = 0,
    this.closedShifts = 0,
    this.netVariancePaise = 0,
    this.totalShortagePaise = 0,
    this.totalExcessPaise = 0,
    this.unattributedBillCount = 0,
    this.unattributedSalesPaise = 0,
    this.staffMetrics = const <StaffPerformanceRow>[],
    this.shiftSummaries = const <ShiftSummaryRow>[],
  });

  final int totalSalesPaise;
  final int totalFinalBills;
  final int totalCancelledBills;
  final int totalCancelledPaise;
  final int totalDiscountsPaise;
  final int storeAvgBasketPaise;
  final int totalShiftSeconds;
  final int storeBillsPerHourX100;
  final int totalShifts;
  final int closedShifts;
  final int netVariancePaise;
  final int totalShortagePaise;
  final int totalExcessPaise;
  final int unattributedBillCount;
  final int unattributedSalesPaise;
  final List<StaffPerformanceRow> staffMetrics;
  final List<ShiftSummaryRow> shiftSummaries;

  String formatStoreAvgBasket() => PaiseFormatter.format(storeAvgBasketPaise);

  String formatStoreBillsPerHour() =>
      StaffMetricsFormatters.formatBillsPerHour(
        storeBillsPerHourX100,
        hasShiftDuration: totalShiftSeconds > 0,
      );

  String formatNetVariance() => StaffMetricsFormatters.formatSignedVariance(
        netVariancePaise,
        hasClosedShifts: closedShifts > 0,
      );
}

/// Pure deterministic integer-paise staff & shift analytics engine (`Phase 127`).
abstract final class StaffMetricsCalculator {
  /// Computes per-cashier bills-per-hour, average basket size, tender totals,
  /// and cash-drawer variance rollups cleanly in integer arithmetic.
  static StaffPerformanceSummary compute({
    required List<StaffMemberInput> staff,
    required List<StaffBillMetricInput> bills,
    required List<StaffShiftMetricInput> shifts,
    DateTime? rangeStart,
    DateTime? rangeEndExclusive,
    DateTime? referenceNow,
    StaffMetricsSortBy sortBy = StaffMetricsSortBy.salesDesc,
  }) {
    final now = referenceNow ?? DateTime.now();
    final staffLookup = <int, StaffMemberInput>{
      for (final member in staff) member.id: member,
    };

    final accumulators = <int, _StaffAccumulator>{};
    for (final member in staff) {
      accumulators[member.id] = _StaffAccumulator(
        staffId: member.id,
        staffName: member.name,
        role: member.role,
        active: member.active,
        isSyntheticOwner: false,
      );
    }

    final parsedShifts = <_ParsedShift>[];
    for (final shift in shifts) {
      final openedAt = DateTime.tryParse(shift.openedAtIso);
      if (openedAt == null) continue;
      final rawClosed = shift.closedAtIso == null
          ? null
          : DateTime.tryParse(shift.closedAtIso!);
      final effectiveEnd = rawClosed ?? now;
      final clippedStart = (rangeStart != null && openedAt.isBefore(rangeStart))
          ? rangeStart
          : openedAt;
      final clippedEnd =
          (rangeEndExclusive != null && effectiveEnd.isAfter(rangeEndExclusive))
              ? rangeEndExclusive
              : effectiveEnd;

      // Filter shifts out completely if their window doesn't touch [rangeStart, rangeEndExclusive).
      if (rangeStart != null && !effectiveEnd.isAfter(rangeStart) && openedAt.isBefore(rangeStart)) {
        continue;
      }
      if (rangeEndExclusive != null && !openedAt.isBefore(rangeEndExclusive)) {
        continue;
      }

      final durationSec = clippedEnd.isAfter(clippedStart)
          ? clippedEnd.difference(clippedStart).inSeconds
          : 0;

      parsedShifts.add(
        _ParsedShift(
          input: shift,
          openedAt: openedAt,
          effectiveEnd: effectiveEnd,
          durationSeconds: durationSec,
        ),
      );
    }

    // Aggregate shifts per staff ID (fallback key = 0 if shift has null staffId).
    var totalShifts = 0;
    var closedShifts = 0;
    var storeShiftSeconds = 0;
    var storeNetVariance = 0;
    var storeShortage = 0;
    var storeExcess = 0;

    for (final s in parsedShifts) {
      totalShifts++;
      storeShiftSeconds += s.durationSeconds;

      final ownerKey = s.input.staffId ?? 0;
      final acc = accumulators.putIfAbsent(
        ownerKey,
        () => _createFallbackAccumulator(
          staffId: ownerKey,
          name: s.input.staffNameSnapshot,
          staffLookup: staffLookup,
        ),
      );

      acc.shiftCount++;
      acc.totalShiftSeconds += s.durationSeconds;
      if (s.input.isOpen) {
        acc.openShiftCount++;
      } else {
        acc.closedShiftCount++;
        closedShifts++;
        final variance = s.input.variancePaise ?? 0;
        acc.netVariancePaise += variance;
        storeNetVariance += variance;
        if (variance == 0) {
          acc.matchedShiftCount++;
        } else if (variance < 0) {
          final shortage = variance.abs();
          acc.shortShiftCount++;
          acc.totalShortagePaise += shortage;
          storeShortage += shortage;
          if (shortage > acc.maxAbsVariancePaise) {
            acc.maxAbsVariancePaise = shortage;
          }
        } else {
          acc.excessShiftCount++;
          acc.totalExcessPaise += variance;
          storeExcess += variance;
          if (variance > acc.maxAbsVariancePaise) {
            acc.maxAbsVariancePaise = variance;
          }
        }
      }
    }

    // Aggregate bills, attributing by explicit bill.staffId first, else enclosing shift.
    var totalSalesPaise = 0;
    var totalFinalBills = 0;
    var totalCancelledBills = 0;
    var totalCancelledPaise = 0;
    var totalDiscountsPaise = 0;
    var unattributedBillCount = 0;
    var unattributedSalesPaise = 0;

    for (final bill in bills) {
      final createdAt = DateTime.tryParse(bill.createdAtIso);
      if (createdAt == null) continue;
      if (rangeStart != null && createdAt.isBefore(rangeStart)) continue;
      if (rangeEndExclusive != null && !createdAt.isBefore(rangeEndExclusive)) {
        continue;
      }

      // Link bill to matching shift window for shift-level breakdown.
      final enclosingShift = _findMatchingShift(
        parsedShifts,
        billStaffId: bill.staffId,
        createdAt: createdAt,
      );
      if (enclosingShift != null) {
        if (bill.isFinal) {
          enclosingShift.billCount++;
          enclosingShift.salesPaise += bill.totalPaise;
        } else if (bill.isCancelled) {
          enclosingShift.cancelledBillCount++;
        }
      }

      final resolvedStaffId =
          bill.staffId ?? enclosingShift?.input.staffId ?? 0;
      if (resolvedStaffId == 0 && bill.isFinal) {
        unattributedBillCount++;
        unattributedSalesPaise += bill.totalPaise;
      }

      final acc = accumulators.putIfAbsent(
        resolvedStaffId,
        () => _createFallbackAccumulator(
          staffId: resolvedStaffId,
          name: enclosingShift?.input.staffNameSnapshot ?? 'Shop Owner (Unassigned)',
          staffLookup: staffLookup,
        ),
      );

      if (bill.isFinal) {
        acc.finalBillCount++;
        acc.finalSalesPaise += bill.totalPaise;
        acc.discountTotalPaise += bill.discountPaise;
        acc.cashSalesPaise += bill.cashPaise;
        acc.upiSalesPaise += bill.upiPaise;
        acc.khataSalesPaise += bill.khataPaise;

        totalFinalBills++;
        totalSalesPaise += bill.totalPaise;
        totalDiscountsPaise += bill.discountPaise;
      } else if (bill.isCancelled) {
        acc.cancelledBillCount++;
        acc.cancelledTotalPaise += bill.totalPaise;

        totalCancelledBills++;
        totalCancelledPaise += bill.totalPaise;
      }
    }

    final rows = accumulators.values
        // Keep persisted staff profiles and only keep synthetic owner if used.
        .where((_StaffAccumulator a) => !a.isSyntheticOwner || a.hasActivity)
        .map((_StaffAccumulator a) => a.toRow())
        .toList(growable: false);

    final sortedRows = sortStaffRows(rows, sortBy: sortBy);

    final shiftRows = parsedShifts.map((_ParsedShift s) {
      final avgBasket = computeAvgBasketPaise(
        totalSalesPaise: s.salesPaise,
        billCount: s.billCount,
      );
      final billsPerHr = computeBillsPerHourX100(
        billCount: s.billCount,
        activeSeconds: s.durationSeconds,
      );
      return ShiftSummaryRow(
        shiftId: s.input.shiftId,
        shiftNo: s.input.shiftNo,
        staffId: s.input.staffId,
        staffName: s.input.staffNameSnapshot,
        status: s.input.status,
        openedAtIso: s.input.openedAtIso,
        closedAtIso: s.input.closedAtIso,
        durationSeconds: s.durationSeconds,
        billCount: s.billCount,
        cancelledBillCount: s.cancelledBillCount,
        salesPaise: s.salesPaise,
        avgBasketPaise: avgBasket,
        billsPerHourX100: billsPerHr,
        openingCashPaise: s.input.openingCashPaise,
        cashOutPaise: s.input.cashOutPaise,
        expectedCashPaise: s.input.expectedCashPaise,
        countedCashPaise: s.input.countedCashPaise,
        variancePaise: s.input.variancePaise,
        handoverToName: s.input.handoverToNameSnapshot,
      );
    }).toList(growable: false)
      ..sort((ShiftSummaryRow a, ShiftSummaryRow b) {
        final cmp = b.openedAtIso.compareTo(a.openedAtIso);
        return cmp != 0 ? cmp : b.shiftId.compareTo(a.shiftId);
      });

    return StaffPerformanceSummary(
      totalSalesPaise: totalSalesPaise,
      totalFinalBills: totalFinalBills,
      totalCancelledBills: totalCancelledBills,
      totalCancelledPaise: totalCancelledPaise,
      totalDiscountsPaise: totalDiscountsPaise,
      storeAvgBasketPaise: computeAvgBasketPaise(
        totalSalesPaise: totalSalesPaise,
        billCount: totalFinalBills,
      ),
      totalShiftSeconds: storeShiftSeconds,
      storeBillsPerHourX100: computeBillsPerHourX100(
        billCount: totalFinalBills,
        activeSeconds: storeShiftSeconds,
      ),
      totalShifts: totalShifts,
      closedShifts: closedShifts,
      netVariancePaise: storeNetVariance,
      totalShortagePaise: storeShortage,
      totalExcessPaise: storeExcess,
      unattributedBillCount: unattributedBillCount,
      unattributedSalesPaise: unattributedSalesPaise,
      staffMetrics: sortedRows,
      shiftSummaries: shiftRows,
    );
  }

  /// Exact half-up integer paise average basket size (`0` when [billCount] <= 0).
  static int computeAvgBasketPaise({
    required int totalSalesPaise,
    required int billCount,
  }) {
    if (billCount <= 0 || totalSalesPaise <= 0) return 0;
    return (totalSalesPaise + (billCount ~/ 2)) ~/ billCount;
  }

  /// Exact half-up integer hundredths of bills per hour (`450` == `4.50 /hr`).
  static int computeBillsPerHourX100({
    required int billCount,
    required int activeSeconds,
  }) {
    if (billCount <= 0 || activeSeconds <= 0) return 0;
    return (billCount * 360000 + (activeSeconds ~/ 2)) ~/ activeSeconds;
  }

  /// Returns a sorted copy of [rows] according to [sortBy] with deterministic ties.
  static List<StaffPerformanceRow> sortStaffRows(
    List<StaffPerformanceRow> rows, {
    required StaffMetricsSortBy sortBy,
  }) {
    final copy = List<StaffPerformanceRow>.of(rows);
    copy.sort((StaffPerformanceRow a, StaffPerformanceRow b) {
      final primary = switch (sortBy) {
        StaffMetricsSortBy.salesDesc =>
          b.finalSalesPaise.compareTo(a.finalSalesPaise),
        StaffMetricsSortBy.billsPerHourDesc =>
          b.billsPerHourX100.compareTo(a.billsPerHourX100),
        StaffMetricsSortBy.avgBasketDesc =>
          b.avgBasketPaise.compareTo(a.avgBasketPaise),
        StaffMetricsSortBy.varianceAbsDesc =>
          b.maxAbsVariancePaise.compareTo(a.maxAbsVariancePaise),
      };
      if (primary != 0) return primary;
      final salesTie = b.finalSalesPaise.compareTo(a.finalSalesPaise);
      if (salesTie != 0) return salesTie;
      return a.staffName.toLowerCase().compareTo(b.staffName.toLowerCase());
    });
    return List<StaffPerformanceRow>.unmodifiable(copy);
  }

  static _StaffAccumulator _createFallbackAccumulator({
    required int staffId,
    required String name,
    required Map<int, StaffMemberInput> staffLookup,
  }) {
    final known = staffLookup[staffId];
    if (known != null) {
      return _StaffAccumulator(
        staffId: known.id,
        staffName: known.name,
        role: known.role,
        active: known.active,
        isSyntheticOwner: false,
      );
    }
    return _StaffAccumulator(
      staffId: staffId,
      staffName: staffId == 0 ? 'Shop Owner (Unassigned)' : name,
      role: staffId == 0 ? StaffRole.owner : StaffRole.cashier,
      active: true,
      isSyntheticOwner: staffId == 0,
    );
  }

  static _ParsedShift? _findMatchingShift(
    List<_ParsedShift> shifts, {
    required int? billStaffId,
    required DateTime createdAt,
  }) {
    _ParsedShift? best;
    for (final shift in shifts) {
      final inWindow = !createdAt.isBefore(shift.openedAt) &&
          !createdAt.isAfter(shift.effectiveEnd);
      if (!inWindow) continue;
      if (billStaffId != null && shift.input.staffId == billStaffId) {
        return shift;
      }
      best ??= shift;
    }
    return best;
  }
}

class _ParsedShift {
  _ParsedShift({
    required this.input,
    required this.openedAt,
    required this.effectiveEnd,
    required this.durationSeconds,
  });

  final StaffShiftMetricInput input;
  final DateTime openedAt;
  final DateTime effectiveEnd;
  final int durationSeconds;

  int billCount = 0;
  int cancelledBillCount = 0;
  int salesPaise = 0;
}

class _StaffAccumulator {
  _StaffAccumulator({
    required this.staffId,
    required this.staffName,
    required this.role,
    required this.active,
    required this.isSyntheticOwner,
  });

  final int staffId;
  final String staffName;
  final StaffRole role;
  final bool active;
  final bool isSyntheticOwner;

  int finalBillCount = 0;
  int cancelledBillCount = 0;
  int finalSalesPaise = 0;
  int cancelledTotalPaise = 0;
  int discountTotalPaise = 0;
  int cashSalesPaise = 0;
  int upiSalesPaise = 0;
  int khataSalesPaise = 0;

  int shiftCount = 0;
  int closedShiftCount = 0;
  int openShiftCount = 0;
  int totalShiftSeconds = 0;

  int netVariancePaise = 0;
  int totalShortagePaise = 0;
  int totalExcessPaise = 0;
  int maxAbsVariancePaise = 0;
  int matchedShiftCount = 0;
  int shortShiftCount = 0;
  int excessShiftCount = 0;

  bool get hasActivity =>
      finalBillCount > 0 || cancelledBillCount > 0 || shiftCount > 0;

  StaffPerformanceRow toRow() {
    return StaffPerformanceRow(
      staffId: staffId,
      staffName: staffName,
      role: role,
      active: active,
      isSyntheticOwner: isSyntheticOwner,
      finalBillCount: finalBillCount,
      cancelledBillCount: cancelledBillCount,
      finalSalesPaise: finalSalesPaise,
      cancelledTotalPaise: cancelledTotalPaise,
      discountTotalPaise: discountTotalPaise,
      cashSalesPaise: cashSalesPaise,
      upiSalesPaise: upiSalesPaise,
      khataSalesPaise: khataSalesPaise,
      avgBasketPaise: StaffMetricsCalculator.computeAvgBasketPaise(
        totalSalesPaise: finalSalesPaise,
        billCount: finalBillCount,
      ),
      shiftCount: shiftCount,
      closedShiftCount: closedShiftCount,
      openShiftCount: openShiftCount,
      totalShiftSeconds: totalShiftSeconds,
      billsPerHourX100: StaffMetricsCalculator.computeBillsPerHourX100(
        billCount: finalBillCount,
        activeSeconds: totalShiftSeconds,
      ),
      netVariancePaise: netVariancePaise,
      totalShortagePaise: totalShortagePaise,
      totalExcessPaise: totalExcessPaise,
      maxAbsVariancePaise: maxAbsVariancePaise,
      matchedShiftCount: matchedShiftCount,
      shortShiftCount: shortShiftCount,
      excessShiftCount: excessShiftCount,
    );
  }
}
