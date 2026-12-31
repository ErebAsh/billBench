// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:math' as math;

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/data/database/tables/staff_tables.dart';
import 'package:billbench/domain/auth/rbac_policy.dart';

/// Aging bucket classification for unpaid FIFO Khata credit tranches (`Phase 166`).
enum KhataAgingBucket {
  current0to7('0–7d', 0, 7),
  overdue8to30('8–30d', 8, 30),
  overdue31to60('31–60d', 31, 60),
  overdue61Plus('61+d', 61, 1000000);

  const KhataAgingBucket(this.label, this.minDays, this.maxDays);

  final String label;
  final int minDays;
  final int maxDays;

  static KhataAgingBucket forDaysPastDue(int days) {
    if (days <= 7) return KhataAgingBucket.current0to7;
    if (days <= 30) return KhataAgingBucket.overdue8to30;
    if (days <= 60) return KhataAgingBucket.overdue31to60;
    return KhataAgingBucket.overdue61Plus;
  }
}

/// Deterministic offline customer credit risk tier (`Phase 166`).
enum KhataRiskTier {
  low('Low Risk'),
  watch('Watch'),
  high('High Risk'),
  critical('Critical');

  const KhataRiskTier(this.displayLabel);

  final String displayLabel;
}

/// Outcome level when evaluating a Khata tender against limits and risk rules (`Phase 166`).
enum KhataCreditGateLevel {
  clear,
  softWarning,
  managerPinRequired,
}

/// Configurable integer-paise & days-past-due thresholds for Khata risk gating (`Phase 166`).
class KhataRiskPolicy {
  const KhataRiskPolicy({
    this.softUtilizationBps = 8500, // 85%
    this.hardLimitMultiplierBps = 15000, // 150% of creditLimitPaise
    this.softOverdueDays = 30,
    this.hardOverdueDays = 60,
  });

  /// Utilization percentage (in bps) above which a soft warning fires (`8500` == 85%).
  final int softUtilizationBps;

  /// Hard limit multiplier above `creditLimitPaise` requiring Manager PIN even for Owners.
  final int hardLimitMultiplierBps;

  /// Overdue days threshold triggering soft/cashier override warning.
  final int softOverdueDays;

  /// Overdue days threshold triggering critical risk / mandatory Manager PIN gate.
  final int hardOverdueDays;
}

/// Pure ledger input row passed into [KhataRiskScorer.scoreCustomer].
class KhataLedgerInputEntry {
  const KhataLedgerInputEntry({
    required this.id,
    required this.amountPaise,
    required this.createdAtIso,
    this.billId,
    this.paymentId,
  });

  final int id;

  /// Signed amount (`> 0` = credit charge, `< 0` = repayment or cancellation/return credit).
  final int amountPaise;
  final String createdAtIso;
  final int? billId;
  final int? paymentId;
}

/// Customer input bundle passed into [KhataRiskScorer.scorePortfolio].
class KhataCustomerInput {
  const KhataCustomerInput({
    required this.customerId,
    required this.name,
    required this.entries,
    this.phone,
    this.creditLimitPaise,
  });

  final int customerId;
  final String name;
  final String? phone;
  final int? creditLimitPaise;
  final List<KhataLedgerInputEntry> entries;
}

/// FIFO-derived unpaid balance totals split across 4 days-past-due aging buckets.
///
/// Invariant:
/// `current0to7Paise + overdue8to30Paise + overdue31to60Paise + overdue61PlusPaise == totalDuePaise`.
class KhataAgingBuckets {
  const KhataAgingBuckets({
    required this.current0to7Paise,
    required this.overdue8to30Paise,
    required this.overdue31to60Paise,
    required this.overdue61PlusPaise,
    required this.maxDaysPastDue,
    required this.unpaidTrancheCount,
  });

  static const KhataAgingBuckets zero = KhataAgingBuckets(
    current0to7Paise: 0,
    overdue8to30Paise: 0,
    overdue31to60Paise: 0,
    overdue61PlusPaise: 0,
    maxDaysPastDue: 0,
    unpaidTrancheCount: 0,
  );

  final int current0to7Paise;
  final int overdue8to30Paise;
  final int overdue31to60Paise;
  final int overdue61PlusPaise;
  final int maxDaysPastDue;
  final int unpaidTrancheCount;

  int get totalDuePaise =>
      current0to7Paise +
      overdue8to30Paise +
      overdue31to60Paise +
      overdue61PlusPaise;

  int amountFor(KhataAgingBucket bucket) => switch (bucket) {
        KhataAgingBucket.current0to7 => current0to7Paise,
        KhataAgingBucket.overdue8to30 => overdue8to30Paise,
        KhataAgingBucket.overdue31to60 => overdue31to60Paise,
        KhataAgingBucket.overdue61Plus => overdue61PlusPaise,
      };
}

/// Complete deterministic risk & aging profile for a single Khata customer.
class CustomerRiskProfile {
  const CustomerRiskProfile({
    required this.customerId,
    required this.customerName,
    required this.netBalancePaise,
    required this.buckets,
    required this.repaymentRegularityScore,
    required this.riskTier,
    required this.totalCreditBilledPaise,
    required this.totalRepaidPaise,
    required this.repaymentCount,
    this.phone,
    this.creditLimitPaise,
    this.lastRepaymentAtIso,
  });

  final int customerId;
  final String customerName;
  final String? phone;
  final int netBalancePaise;
  final int? creditLimitPaise;
  final KhataAgingBuckets buckets;

  /// Deterministic integer score (`0..100`) where `100` is highest regularity.
  final int repaymentRegularityScore;
  final KhataRiskTier riskTier;
  final int totalCreditBilledPaise;
  final int totalRepaidPaise;
  final int repaymentCount;
  final String? lastRepaymentAtIso;

  int get maxDaysPastDue => buckets.maxDaysPastDue;
  bool get hasDue => netBalancePaise > 0;
  bool get isOverLimit =>
      creditLimitPaise != null && netBalancePaise > creditLimitPaise!;
}

/// Portfolio-wide aging bucket totals and sorted customer risk profiles.
class KhataAgingPortfolio {
  const KhataAgingPortfolio({
    required this.asOfIso,
    required this.totalReceivablesPaise,
    required this.total0to7Paise,
    required this.total8to30Paise,
    required this.total31to60Paise,
    required this.total61PlusPaise,
    required this.count0to7,
    required this.count8to30,
    required this.count31to60,
    required this.count61Plus,
    required this.criticalCount,
    required this.highRiskCount,
    required this.watchCount,
    required this.lowRiskCount,
    required this.profiles,
  });

  final String asOfIso;
  final int totalReceivablesPaise;
  final int total0to7Paise;
  final int total8to30Paise;
  final int total31to60Paise;
  final int total61PlusPaise;
  final int count0to7;
  final int count8to30;
  final int count31to60;
  final int count61Plus;
  final int criticalCount;
  final int highRiskCount;
  final int watchCount;
  final int lowRiskCount;
  final List<CustomerRiskProfile> profiles;

  int get sumOfBucketsPaise =>
      total0to7Paise + total8to30Paise + total31to60Paise + total61PlusPaise;

  int totalForBucket(KhataAgingBucket bucket) => switch (bucket) {
        KhataAgingBucket.current0to7 => total0to7Paise,
        KhataAgingBucket.overdue8to30 => total8to30Paise,
        KhataAgingBucket.overdue31to60 => total31to60Paise,
        KhataAgingBucket.overdue61Plus => total61PlusPaise,
      };

  int countForBucket(KhataAgingBucket bucket) => switch (bucket) {
        KhataAgingBucket.current0to7 => count0to7,
        KhataAgingBucket.overdue8to30 => count8to30,
        KhataAgingBucket.overdue31to60 => count31to60,
        KhataAgingBucket.overdue61Plus => count61Plus,
      };
}

/// Evaluation result returned when extending new Khata credit at checkout.
class KhataCreditGateResult {
  const KhataCreditGateResult({
    required this.gateLevel,
    required this.projectedBalancePaise,
    required this.excessPaise,
    required this.creditLimitPaise,
    required this.riskTier,
    required this.maxDaysPastDue,
    required this.reasons,
  });

  final KhataCreditGateLevel gateLevel;
  final int projectedBalancePaise;
  final int excessPaise;
  final int? creditLimitPaise;
  final KhataRiskTier riskTier;
  final int maxDaysPastDue;
  final List<String> reasons;

  bool get isClear => gateLevel == KhataCreditGateLevel.clear;
  bool get requiresSoftConfirm => gateLevel == KhataCreditGateLevel.softWarning;
  bool get requiresManagerPin =>
      gateLevel == KhataCreditGateLevel.managerPinRequired;
}

class _OpenTranche {
  _OpenTranche({
    required this.remainingPaise,
    required this.createdDateUtc,
  });

  int remainingPaise;
  final DateTime createdDateUtc;
}

/// Pure offline integer-paise Khata aging, repayment regularity scorer, and
/// soft/hard credit limit gate evaluator (`Phase 166`).
abstract final class KhataRiskScorer {
  /// Scores a single customer's Khata ledger deterministically as of [asOf].
  static CustomerRiskProfile scoreCustomer({
    required KhataCustomerInput customer,
    required DateTime asOf,
    KhataRiskPolicy policy = const KhataRiskPolicy(),
  }) {
    if (customer.creditLimitPaise != null && customer.creditLimitPaise! < 0) {
      throw const ValidationFailure('Customer credit limit cannot be negative.');
    }

    final asOfDateUtc = _utcDate(asOf);
    final chronological = List<KhataLedgerInputEntry>.of(customer.entries)
      ..sort((KhataLedgerInputEntry a, KhataLedgerInputEntry b) {
        final tsCmp = a.createdAtIso.compareTo(b.createdAtIso);
        if (tsCmp != 0) return tsCmp;
        return a.id.compareTo(b.id);
      });

    final openTranches = <_OpenTranche>[];
    var totalCreditBilled = 0;
    var totalCreditAdjusted = 0;
    var totalRepaid = 0;
    var repaymentCount = 0;
    var recentRepaymentCount = 0;
    String? lastRepaymentIso;

    for (final entry in chronological) {
      final entryDt = DateTime.tryParse(entry.createdAtIso);
      final entryDateUtc = entryDt == null ? asOfDateUtc : _utcDate(entryDt);

      if (entry.amountPaise > 0) {
        totalCreditBilled += entry.amountPaise;
        openTranches.add(
          _OpenTranche(
            remainingPaise: entry.amountPaise,
            createdDateUtc: entryDateUtc,
          ),
        );
      } else if (entry.amountPaise < 0) {
        var settleRemaining = -entry.amountPaise;
        if (entry.paymentId != null) {
          totalRepaid += settleRemaining;
          repaymentCount += 1;
          lastRepaymentIso = entry.createdAtIso;
          if (asOfDateUtc.difference(entryDateUtc).inDays <= 30) {
            recentRepaymentCount += 1;
          }
        } else {
          totalCreditAdjusted += settleRemaining;
        }

        // Consume oldest open credit tranches first (FIFO).
        for (final tranche in openTranches) {
          if (settleRemaining <= 0) break;
          if (tranche.remainingPaise <= 0) continue;
          final take = math.min(tranche.remainingPaise, settleRemaining);
          tranche.remainingPaise -= take;
          settleRemaining -= take;
        }
      }
    }

    final netBalance = chronological.fold<int>(
      0,
      (int sum, KhataLedgerInputEntry e) => sum + e.amountPaise,
    );

    var b0to7 = 0;
    var b8to30 = 0;
    var b31to60 = 0;
    var b61Plus = 0;
    var maxDays = 0;
    var activeTranches = 0;

    if (netBalance > 0) {
      for (final tranche in openTranches) {
        if (tranche.remainingPaise <= 0) continue;
        activeTranches += 1;
        final days = math.max(
          0,
          asOfDateUtc.difference(tranche.createdDateUtc).inDays,
        );
        if (days > maxDays) maxDays = days;
        switch (KhataAgingBucket.forDaysPastDue(days)) {
          case KhataAgingBucket.current0to7:
            b0to7 += tranche.remainingPaise;
          case KhataAgingBucket.overdue8to30:
            b8to30 += tranche.remainingPaise;
          case KhataAgingBucket.overdue31to60:
            b31to60 += tranche.remainingPaise;
          case KhataAgingBucket.overdue61Plus:
            b61Plus += tranche.remainingPaise;
        }
      }
    }

    final buckets = KhataAgingBuckets(
      current0to7Paise: b0to7,
      overdue8to30Paise: b8to30,
      overdue31to60Paise: b31to60,
      overdue61PlusPaise: b61Plus,
      maxDaysPastDue: maxDays,
      unpaidTrancheCount: activeTranches,
    );

    final netBilled = math.max(0, totalCreditBilled - totalCreditAdjusted);
    final score = _computeRegularityScore(
      netBalancePaise: netBalance,
      creditLimitPaise: customer.creditLimitPaise,
      buckets: buckets,
      netBilledPaise: netBilled,
      totalRepaidPaise: totalRepaid,
      recentRepaymentCount: recentRepaymentCount,
      policy: policy,
    );

    final tier = _classifyRiskTier(
      netBalancePaise: netBalance,
      creditLimitPaise: customer.creditLimitPaise,
      buckets: buckets,
      score: score,
      policy: policy,
    );

    return CustomerRiskProfile(
      customerId: customer.customerId,
      customerName: customer.name,
      phone: customer.phone,
      netBalancePaise: netBalance,
      creditLimitPaise: customer.creditLimitPaise,
      buckets: buckets,
      repaymentRegularityScore: score,
      riskTier: tier,
      totalCreditBilledPaise: netBilled,
      totalRepaidPaise: totalRepaid,
      repaymentCount: repaymentCount,
      lastRepaymentAtIso: lastRepaymentIso,
    );
  }

  /// Scores and aggregates an entire portfolio of customers deterministically.
  static KhataAgingPortfolio scorePortfolio({
    required List<KhataCustomerInput> customers,
    required DateTime asOf,
    KhataRiskPolicy policy = const KhataRiskPolicy(),
  }) {
    final profiles = customers
        .map(
          (KhataCustomerInput c) => scoreCustomer(
            customer: c,
            asOf: asOf,
            policy: policy,
          ),
        )
        .toList(growable: false);

    profiles.sort((CustomerRiskProfile a, CustomerRiskProfile b) {
      final tierCmp = b.riskTier.index.compareTo(a.riskTier.index);
      if (tierCmp != 0) return tierCmp;
      final daysCmp = b.maxDaysPastDue.compareTo(a.maxDaysPastDue);
      if (daysCmp != 0) return daysCmp;
      final balCmp = b.netBalancePaise.compareTo(a.netBalancePaise);
      if (balCmp != 0) return balCmp;
      return a.customerName.toLowerCase().compareTo(b.customerName.toLowerCase());
    });

    var totalReceivables = 0;
    var t0to7 = 0;
    var t8to30 = 0;
    var t31to60 = 0;
    var t61Plus = 0;
    var c0to7 = 0;
    var c8to30 = 0;
    var c31to60 = 0;
    var c61Plus = 0;
    var criticalCount = 0;
    var highCount = 0;
    var watchCount = 0;
    var lowCount = 0;

    for (final p in profiles) {
      if (p.netBalancePaise > 0) {
        totalReceivables += p.netBalancePaise;
        t0to7 += p.buckets.current0to7Paise;
        t8to30 += p.buckets.overdue8to30Paise;
        t31to60 += p.buckets.overdue31to60Paise;
        t61Plus += p.buckets.overdue61PlusPaise;
        if (p.buckets.current0to7Paise > 0) c0to7 += 1;
        if (p.buckets.overdue8to30Paise > 0) c8to30 += 1;
        if (p.buckets.overdue31to60Paise > 0) c31to60 += 1;
        if (p.buckets.overdue61PlusPaise > 0) c61Plus += 1;
      }
      switch (p.riskTier) {
        case KhataRiskTier.critical:
          criticalCount += 1;
        case KhataRiskTier.high:
          highCount += 1;
        case KhataRiskTier.watch:
          watchCount += 1;
        case KhataRiskTier.low:
          lowCount += 1;
      }
    }

    return KhataAgingPortfolio(
      asOfIso: asOf.toUtc().toIso8601String(),
      totalReceivablesPaise: totalReceivables,
      total0to7Paise: t0to7,
      total8to30Paise: t8to30,
      total31to60Paise: t31to60,
      total61PlusPaise: t61Plus,
      count0to7: c0to7,
      count8to30: c8to30,
      count31to60: c31to60,
      count61Plus: c61Plus,
      criticalCount: criticalCount,
      highRiskCount: highCount,
      watchCount: watchCount,
      lowRiskCount: lowCount,
      profiles: List<CustomerRiskProfile>.unmodifiable(profiles),
    );
  }

  /// Evaluates soft vs. hard Khata credit gating for [additionalKhataPaise]
  /// requested by [actor] against [profile].
  static KhataCreditGateResult evaluateCreditGate({
    required CustomerRiskProfile profile,
    required int additionalKhataPaise,
    required StaffActor actor,
    KhataRiskPolicy policy = const KhataRiskPolicy(),
  }) {
    if (additionalKhataPaise < 0) {
      throw const ValidationFailure('Khata credit amount cannot be negative.');
    }

    final projected = profile.netBalancePaise + additionalKhataPaise;
    final limit = profile.creditLimitPaise;
    final excess = (limit != null && projected > limit) ? (projected - limit) : 0;

    if (additionalKhataPaise == 0) {
      return KhataCreditGateResult(
        gateLevel: KhataCreditGateLevel.clear,
        projectedBalancePaise: projected,
        excessPaise: 0,
        creditLimitPaise: limit,
        riskTier: profile.riskTier,
        maxDaysPastDue: profile.maxDaysPastDue,
        reasons: const <String>[],
      );
    }

    final reasons = <String>[];
    var requiresPin = false;
    var softWarn = false;

    final hardCeilingPaise = limit == null
        ? null
        : (limit * policy.hardLimitMultiplierBps) ~/ 10000;
    final softUtilPaise =
        limit == null ? null : (limit * policy.softUtilizationBps) ~/ 10000;

    if (limit != null && projected > limit) {
      reasons.add('Projected balance exceeds credit limit.');
      if (actor.role == StaffRole.cashier ||
          (hardCeilingPaise != null && projected >= hardCeilingPaise) ||
          profile.maxDaysPastDue > policy.softOverdueDays) {
        requiresPin = true;
      } else {
        softWarn = true;
      }
    } else if (softUtilPaise != null && projected > softUtilPaise) {
      reasons.add('Balance exceeds ${policy.softUtilizationBps ~/ 100}% of credit limit.');
      softWarn = true;
    }

    if (profile.maxDaysPastDue > policy.hardOverdueDays ||
        profile.riskTier == KhataRiskTier.critical) {
      reasons.add(
        'Customer has critical overdue balance (${profile.maxDaysPastDue} days past due).',
      );
      requiresPin = true;
    } else if (profile.maxDaysPastDue > policy.softOverdueDays ||
        profile.riskTier == KhataRiskTier.high) {
      reasons.add(
        'Customer has ${profile.maxDaysPastDue} days overdue balance (${profile.riskTier.displayLabel}).',
      );
      if (actor.role == StaffRole.cashier) {
        requiresPin = true;
      } else {
        softWarn = true;
      }
    }

    final level = requiresPin
        ? KhataCreditGateLevel.managerPinRequired
        : (softWarn
            ? KhataCreditGateLevel.softWarning
            : KhataCreditGateLevel.clear);

    return KhataCreditGateResult(
      gateLevel: level,
      projectedBalancePaise: projected,
      excessPaise: excess,
      creditLimitPaise: limit,
      riskTier: profile.riskTier,
      maxDaysPastDue: profile.maxDaysPastDue,
      reasons: List<String>.unmodifiable(reasons),
    );
  }

  static int _computeRegularityScore({
    required int netBalancePaise,
    required int? creditLimitPaise,
    required KhataAgingBuckets buckets,
    required int netBilledPaise,
    required int totalRepaidPaise,
    required int recentRepaymentCount,
    required KhataRiskPolicy policy,
  }) {
    if (netBalancePaise <= 0 && netBilledPaise == 0) {
      return 100;
    }

    var score = 100;

    if (netBalancePaise > 0) {
      // Weighted overdue penalty strictly in integer arithmetic.
      if (buckets.overdue8to30Paise > 0) {
        score -= 10 + ((buckets.overdue8to30Paise * 10) ~/ netBalancePaise);
      }
      if (buckets.overdue31to60Paise > 0) {
        score -= 22 + ((buckets.overdue31to60Paise * 18) ~/ netBalancePaise);
      }
      if (buckets.overdue61PlusPaise > 0) {
        score -= 40 + ((buckets.overdue61PlusPaise * 25) ~/ netBalancePaise);
      }

      if (buckets.maxDaysPastDue > policy.hardOverdueDays) {
        score -= 15;
      } else if (buckets.maxDaysPastDue > policy.softOverdueDays) {
        score -= 8;
      }

      if (creditLimitPaise != null && creditLimitPaise > 0) {
        final utilBps = (netBalancePaise * 10000) ~/ creditLimitPaise;
        if (utilBps > 10000) {
          score -= 15;
        } else if (utilBps > policy.softUtilizationBps) {
          score -= 5;
        }
      }
    }

    if (netBilledPaise > 0) {
      final repaidRatioPct = (totalRepaidPaise * 100) ~/ netBilledPaise;
      if (repaidRatioPct >= 80) {
        score += 5;
      } else if (repaidRatioPct < 25 && netBalancePaise > 0) {
        score -= 8;
      }
    }

    if (recentRepaymentCount > 0) {
      score += math.min(5, recentRepaymentCount * 2);
    }

    return score.clamp(0, 100);
  }

  static KhataRiskTier _classifyRiskTier({
    required int netBalancePaise,
    required int? creditLimitPaise,
    required KhataAgingBuckets buckets,
    required int score,
    required KhataRiskPolicy policy,
  }) {
    if (netBalancePaise <= 0) return KhataRiskTier.low;
    if (buckets.maxDaysPastDue > policy.hardOverdueDays || score < 30) {
      return KhataRiskTier.critical;
    }
    if (buckets.maxDaysPastDue > policy.softOverdueDays ||
        score < 55 ||
        (creditLimitPaise != null && netBalancePaise > creditLimitPaise)) {
      return KhataRiskTier.high;
    }
    if (buckets.maxDaysPastDue > 7 || score < 80) {
      return KhataRiskTier.watch;
    }
    return KhataRiskTier.low;
  }

  static DateTime _utcDate(DateTime dt) {
    final u = dt.toUtc();
    return DateTime.utc(u.year, u.month, u.day);
  }
}
