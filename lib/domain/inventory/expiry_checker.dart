// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/repositories/purchase_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Shared Riverpod provider streaming FEFO alerts within the default 14-day window.
final expiryAlertsProvider = StreamProvider<ExpirySummary>((Ref ref) {
  final now = ref.watch(appClockProvider).now();
  final cutoffIso = ExpiryChecker.computeCutoffDateIso(now);
  return ref
      .watch(purchaseRepositoryProvider)
      .watchExpiringPurchases(upToDateIso: cutoffIso)
      .map(
        (List<PurchaseEntryDetail> entries) =>
            ExpiryChecker.classify(entries, asOf: now),
      );
});

/// Urgency tier for an expiring or expired purchase batch.
enum ExpiryUrgency {
  expired,
  expiresToday,
  expiringSoon,
}

/// Single FEFO batch alert enriched with calendar days remaining and urgency.
class ExpiringBatchAlert {
  const ExpiringBatchAlert({
    required this.detail,
    required this.expiryDate,
    required this.daysRemaining,
    required this.urgency,
  });

  final PurchaseEntryDetail detail;
  final DateTime expiryDate;

  /// Signed calendar days from `asOf` (`< 0` expired, `0` today, `> 0` upcoming).
  final int daysRemaining;
  final ExpiryUrgency urgency;
}

/// Aggregated FEFO expiry alert classification summary.
class ExpirySummary {
  const ExpirySummary({
    this.alerts = const <ExpiringBatchAlert>[],
    this.expiredCount = 0,
    this.expiringTodayCount = 0,
    this.expiringSoonCount = 0,
    this.totalBatchCostPaise = 0,
  });

  final List<ExpiringBatchAlert> alerts;
  final int expiredCount;
  final int expiringTodayCount;
  final int expiringSoonCount;
  final int totalBatchCostPaise;

  int get totalCount => alerts.length;
  int get nearExpiryCount => expiringTodayCount + expiringSoonCount;
}

/// Pure FEFO batch classification & 14-day window evaluator (`Phase 72`).
abstract final class ExpiryChecker {
  /// Default alert lookahead horizon in calendar days.
  static const int defaultWindowDays = 14;

  static final RegExp _isoPattern = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$');

  /// Computes inclusive `YYYY-MM-DD` cutoff date [windowDays] ahead of [asOf].
  static String computeCutoffDateIso(
    DateTime asOf, {
    int windowDays = defaultWindowDays,
  }) {
    if (windowDays < 0) {
      throw ArgumentError.value(windowDays, 'windowDays', 'Must be >= 0');
    }
    final cutoff = DateTime.utc(asOf.year, asOf.month, asOf.day + windowDays);
    return AppDates.formatBusinessDate(cutoff);
  }

  /// Filters [entries] to expired or upcoming batches within [windowDays] and
  /// returns them sorted strictly First-Expiry-First-Out (FEFO).
  static ExpirySummary classify(
    List<PurchaseEntryDetail> entries, {
    required DateTime asOf,
    int windowDays = defaultWindowDays,
  }) {
    if (windowDays < 0) {
      throw ArgumentError.value(windowDays, 'windowDays', 'Must be >= 0');
    }

    final todayUtc = DateTime.utc(asOf.year, asOf.month, asOf.day);
    final alerts = <ExpiringBatchAlert>[];
    var expiredCount = 0;
    var todayCount = 0;
    var soonCount = 0;
    var totalCostPaise = 0;

    for (final detail in entries) {
      final parsedExpiry = _parseUtcDate(detail.entry.expiryDate);
      if (parsedExpiry == null) {
        continue;
      }

      final daysRemaining = parsedExpiry.difference(todayUtc).inDays;
      if (daysRemaining > windowDays) {
        continue;
      }

      final ExpiryUrgency urgency;
      if (daysRemaining < 0) {
        urgency = ExpiryUrgency.expired;
        expiredCount++;
      } else if (daysRemaining == 0) {
        urgency = ExpiryUrgency.expiresToday;
        todayCount++;
      } else {
        urgency = ExpiryUrgency.expiringSoon;
        soonCount++;
      }

      totalCostPaise += detail.lineCostPaise;
      alerts.add(
        ExpiringBatchAlert(
          detail: detail,
          expiryDate: parsedExpiry,
          daysRemaining: daysRemaining,
          urgency: urgency,
        ),
      );
    }

    alerts.sort((ExpiringBatchAlert a, ExpiringBatchAlert b) {
      final dateCmp = a.expiryDate.compareTo(b.expiryDate);
      if (dateCmp != 0) return dateCmp;
      return a.detail.entry.id.compareTo(b.detail.entry.id);
    });

    return ExpirySummary(
      alerts: List<ExpiringBatchAlert>.unmodifiable(alerts),
      expiredCount: expiredCount,
      expiringTodayCount: todayCount,
      expiringSoonCount: soonCount,
      totalBatchCostPaise: totalCostPaise,
    );
  }

  static DateTime? _parseUtcDate(String? rawDate) {
    final trimmed = rawDate?.trim();
    if (trimmed == null || trimmed.isEmpty) {
      return null;
    }
    final match = _isoPattern.firstMatch(trimmed);
    if (match == null) {
      return null;
    }
    final year = int.parse(match.group(1)!);
    final month = int.parse(match.group(2)!);
    final day = int.parse(match.group(3)!);
    final candidate = DateTime.utc(year, month, day);
    if (candidate.year != year ||
        candidate.month != month ||
        candidate.day != day) {
      return null;
    }
    return candidate;
  }
}
