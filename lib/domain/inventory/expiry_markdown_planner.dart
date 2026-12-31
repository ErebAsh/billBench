// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:math' as math;

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/data/repositories/batch_repository.dart';
import 'package:billbench/domain/barcodes/barcode_parser.dart';
import 'package:billbench/domain/pricing/line_calculator.dart';
import 'package:billbench/domain/pricing/margin_guard.dart';
import 'package:billbench/services/printing/a4_label_pdf_service.dart';

/// Urgency window buckets for pre-expiry clearance markdowns (`Phase 160`).
enum ExpiryClearanceBucket {
  expired('Expired'),
  within7Days('<= 7 Days'),
  within15Days('<= 15 Days'),
  within30Days('<= 30 Days');

  const ExpiryClearanceBucket(this.label);

  final String label;
}

/// Configurable 7/15/30-day markdown tiers & margin-floor rules (`Phase 160`).
class ExpiryMarkdownPolicy {
  const ExpiryMarkdownPolicy({
    this.windowDays = 30,
    this.pct7Days = 25,
    this.pct15Days = 15,
    this.pct30Days = 10,
    this.minMarginBps = 0,
    this.allowBelowCostClearance = false,
  })  : assert(windowDays >= 1 && windowDays <= 90),
        assert(pct7Days >= 0 && pct7Days <= 95),
        assert(pct15Days >= 0 && pct15Days <= 95),
        assert(pct30Days >= 0 && pct30Days <= 95),
        assert(minMarginBps >= 0 && minMarginBps < 10000);

  /// Standard configurable expiry lookahead presets (`7`, `15`, `30` days).
  static const List<int> windowPresets = <int>[7, 15, 30];

  final int windowDays;
  final int pct7Days;
  final int pct15Days;
  final int pct30Days;

  /// Minimum protected margin over batch cost in basis points (`0` = cost floor,
  /// `500` = `+5.0%` margin floor, `1000` = `+10.0%` margin floor).
  final int minMarginBps;

  /// When `true`, allows discounts below batch cost for rapid distressed clearance.
  final bool allowBelowCostClearance;

  ExpiryMarkdownPolicy copyWith({
    int? windowDays,
    int? pct7Days,
    int? pct15Days,
    int? pct30Days,
    int? minMarginBps,
    bool? allowBelowCostClearance,
  }) {
    return ExpiryMarkdownPolicy(
      windowDays: windowDays ?? this.windowDays,
      pct7Days: pct7Days ?? this.pct7Days,
      pct15Days: pct15Days ?? this.pct15Days,
      pct30Days: pct30Days ?? this.pct30Days,
      minMarginBps: minMarginBps ?? this.minMarginBps,
      allowBelowCostClearance:
          allowBelowCostClearance ?? this.allowBelowCostClearance,
    );
  }
}

/// Active batch input evaluated by [ExpiryMarkdownPlanner].
class BatchClearanceCandidate {
  const BatchClearanceCandidate({
    required this.batchId,
    required this.productId,
    required this.productName,
    required this.unit,
    required this.batchNo,
    required this.mrpPaise,
    required this.sellingPricePaise,
    required this.costPaise,
    required this.qtyRemaining,
    required this.expiryDate,
    this.localName,
    this.barcode,
  });

  factory BatchClearanceCandidate.fromExpiringDetail(ExpiringBatchDetail d) {
    final baseSelling =
        d.sellingPricePaise > 0 ? d.sellingPricePaise : d.batch.mrpPaise;
    return BatchClearanceCandidate(
      batchId: d.batch.id,
      productId: d.batch.productId,
      productName: d.productName,
      localName: d.localName,
      unit: ProductUnit.fromDbValue(d.productUnit),
      batchNo: d.batch.batchNo,
      mrpPaise: d.batch.mrpPaise,
      sellingPricePaise: baseSelling,
      costPaise: d.batch.costPaise,
      qtyRemaining: d.batch.qtyRemaining,
      expiryDate: d.batch.expiryDate ?? '',
      barcode: d.barcode,
    );
  }

  final int batchId;
  final int productId;
  final String productName;
  final String? localName;
  final ProductUnit unit;
  final String batchNo;
  final int mrpPaise;
  final int sellingPricePaise;
  final int costPaise;
  final int qtyRemaining;
  final String expiryDate;
  final String? barcode;

  /// Canonical shelf price used as markdown base (`sellingPricePaise` if positive, else `mrpPaise`).
  int get baseUnitPricePaise =>
      sellingPricePaise > 0 ? sellingPricePaise : mrpPaise;
}

/// Integer-paise clearance price calculation output respecting margin floor rules.
class ClearancePriceQuote {
  const ClearancePriceQuote({
    required this.originalUnitPricePaise,
    required this.clearanceUnitPricePaise,
    required this.discountPerUnitPaise,
    required this.requestedDiscountPct,
    required this.effectiveDiscountPct,
    required this.effectiveDiscountBps,
    required this.floorPricePaise,
    required this.clampedByMarginFloor,
    required this.marginEvaluation,
  }) : assert(clearanceUnitPricePaise >= 0),
       assert(discountPerUnitPaise >= 0);

  final int originalUnitPricePaise;
  final int clearanceUnitPricePaise;
  final int discountPerUnitPaise;
  final int requestedDiscountPct;
  final int effectiveDiscountPct;
  final int effectiveDiscountBps;
  final int floorPricePaise;
  final bool clampedByMarginFloor;
  final MarginEvaluation marginEvaluation;
}

/// Single actionable clearance recommendation inside the pre-expiry queue (`Phase 160`).
class ClearanceMarkdownProposal {
  const ClearanceMarkdownProposal({
    required this.candidate,
    required this.bucket,
    required this.daysRemaining,
    required this.quote,
    required this.isExpiredBlocked,
    required this.projectedRecoveryPaise,
    required this.originalStockValuePaise,
  });

  final BatchClearanceCandidate candidate;
  final ExpiryClearanceBucket bucket;
  final int daysRemaining;
  final ClearancePriceQuote quote;
  final bool isExpiredBlocked;
  final int projectedRecoveryPaise;
  final int originalStockValuePaise;

  int get totalMarkdownCostPaise =>
      math.max(0, originalStockValuePaise - projectedRecoveryPaise);
}

/// Aggregated summary over all flagged batches in the active expiry window (`Phase 160`).
class ExpiryClearanceSummary {
  const ExpiryClearanceSummary({
    required this.windowDays,
    required this.proposals,
    required this.expiredCount,
    required this.within7Count,
    required this.within15Count,
    required this.within30Count,
    required this.totalProjectedRecoveryPaise,
    required this.totalOriginalValuePaise,
    required this.floorClampedCount,
  });

  final int windowDays;
  final List<ClearanceMarkdownProposal> proposals;
  final int expiredCount;
  final int within7Count;
  final int within15Count;
  final int within30Count;
  final int totalProjectedRecoveryPaise;
  final int totalOriginalValuePaise;
  final int floorClampedCount;

  int get totalFlaggedCount => proposals.length;
  int get actionableClearanceCount => proposals.length - expiredCount;
}

/// Pure integer-paise expiry markdown & clearance shelf-label planner (`Phase 160`).
abstract final class ExpiryMarkdownPlanner {
  static final RegExp _isoPattern = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$');

  /// Computes exact integer-paise floor price preserving [minMarginBps] over [costPaise].
  ///
  /// Uses integer ceiling division so `marginBps >= minMarginBps` holds strictly
  /// without float rounding.
  static int computeMarginFloorPricePaise({
    required int originalPricePaise,
    required int? costPaise,
    required int minMarginBps,
  }) {
    if (originalPricePaise <= 0) return 0;
    if (costPaise == null || costPaise <= 0) return 0;
    if (minMarginBps < 0 || minMarginBps >= 10000) {
      throw ValidationFailure(
        'Minimum margin bps must be in 0..9999 (got $minMarginBps).',
      );
    }
    final int rawFloor;
    if (minMarginBps == 0) {
      rawFloor = costPaise;
    } else {
      final denom = 10000 - minMarginBps;
      rawFloor = (costPaise * 10000 + (denom - 1)) ~/ denom;
    }
    return rawFloor.clamp(0, originalPricePaise);
  }

  /// Computes an integer-paise clearance unit price for [requestedDiscountPct]
  /// (`0..95`), strictly clamped to `>= 0`, `<= originalPricePaise`, and
  /// respecting margin floor rules when [allowBelowCost] is `false`.
  static ClearancePriceQuote computeClearancePrice({
    required int originalPricePaise,
    required int? costPaise,
    required int requestedDiscountPct,
    int minMarginBps = 0,
    bool allowBelowCost = false,
  }) {
    if (originalPricePaise < 0) {
      throw const ValidationFailure('Original price cannot be negative.');
    }
    if (costPaise != null && costPaise < 0) {
      throw const ValidationFailure('Batch cost price cannot be negative.');
    }
    if (requestedDiscountPct < 0 || requestedDiscountPct > 95) {
      throw ValidationFailure(
        'Markdown percentage must be between 0% and 95% (got $requestedDiscountPct%).',
      );
    }

    if (originalPricePaise == 0) {
      return ClearancePriceQuote(
        originalUnitPricePaise: 0,
        clearanceUnitPricePaise: 0,
        discountPerUnitPaise: 0,
        requestedDiscountPct: requestedDiscountPct,
        effectiveDiscountPct: 0,
        effectiveDiscountBps: 0,
        floorPricePaise: 0,
        clampedByMarginFloor: false,
        marginEvaluation: MarginGuard.evaluate(
          sellingPaise: 0,
          costPaise: costPaise,
        ),
      );
    }

    final rawDiscountPaise =
        (originalPricePaise * requestedDiscountPct + 50) ~/ 100;
    final rawProposedPaise =
        math.max(0, originalPricePaise - rawDiscountPaise);

    final floorPrice = allowBelowCost
        ? 0
        : computeMarginFloorPricePaise(
            originalPricePaise: originalPricePaise,
            costPaise: costPaise,
            minMarginBps: minMarginBps,
          );

    var clamped = false;
    var finalPricePaise = rawProposedPaise;
    if (!allowBelowCost && finalPricePaise < floorPrice) {
      finalPricePaise = floorPrice;
      clamped = true;
    }
    finalPricePaise = finalPricePaise.clamp(0, originalPricePaise);

    final discountPerUnit = originalPricePaise - finalPricePaise;
    final effectivePct =
        (discountPerUnit * 100 + (originalPricePaise ~/ 2)) ~/
            originalPricePaise;
    final effectiveBps =
        (discountPerUnit * 10000 + (originalPricePaise ~/ 2)) ~/
            originalPricePaise;

    return ClearancePriceQuote(
      originalUnitPricePaise: originalPricePaise,
      clearanceUnitPricePaise: finalPricePaise,
      discountPerUnitPaise: discountPerUnit,
      requestedDiscountPct: requestedDiscountPct,
      effectiveDiscountPct: effectivePct,
      effectiveDiscountBps: effectiveBps,
      floorPricePaise: floorPrice,
      clampedByMarginFloor: clamped,
      marginEvaluation: MarginGuard.evaluate(
        sellingPaise: finalPricePaise,
        costPaise: costPaise,
      ),
    );
  }

  /// Evaluates a single [candidate] against [asOf] and [policy], or returns `null`
  /// if it has zero stock, invalid expiry, or lies outside `policy.windowDays`.
  static ClearanceMarkdownProposal? evaluateCandidate(
    BatchClearanceCandidate candidate, {
    required DateTime asOf,
    ExpiryMarkdownPolicy policy = const ExpiryMarkdownPolicy(),
    int? overrideDiscountPct,
  }) {
    if (candidate.qtyRemaining <= 0) return null;
    final expDate = _parseUtcDate(candidate.expiryDate);
    if (expDate == null) return null;

    final todayUtc = DateTime.utc(asOf.year, asOf.month, asOf.day);
    final daysRemaining = expDate.difference(todayUtc).inDays;
    if (daysRemaining > policy.windowDays) {
      return null;
    }

    final ExpiryClearanceBucket bucket;
    final int defaultPct;
    final bool isExpired;
    if (daysRemaining < 0) {
      bucket = ExpiryClearanceBucket.expired;
      defaultPct = 0;
      isExpired = true;
    } else if (daysRemaining <= 7) {
      bucket = ExpiryClearanceBucket.within7Days;
      defaultPct = policy.pct7Days;
      isExpired = false;
    } else if (daysRemaining <= 15) {
      bucket = ExpiryClearanceBucket.within15Days;
      defaultPct = policy.pct15Days;
      isExpired = false;
    } else {
      bucket = ExpiryClearanceBucket.within30Days;
      defaultPct = policy.pct30Days;
      isExpired = false;
    }

    final requestedPct = isExpired
        ? 0
        : (overrideDiscountPct ?? defaultPct).clamp(0, 95);

    final basePrice = math.max(0, candidate.baseUnitPricePaise);
    final quote = computeClearancePrice(
      originalPricePaise: basePrice,
      costPaise: candidate.costPaise,
      requestedDiscountPct: requestedPct,
      minMarginBps: policy.minMarginBps,
      allowBelowCost: policy.allowBelowCostClearance,
    );

    final originalValue =
        lineTotalPaise(basePrice, candidate.qtyRemaining, candidate.unit);
    final recoveryValue = isExpired
        ? 0
        : lineTotalPaise(
            quote.clearanceUnitPricePaise,
            candidate.qtyRemaining,
            candidate.unit,
          );

    return ClearanceMarkdownProposal(
      candidate: candidate,
      bucket: bucket,
      daysRemaining: daysRemaining,
      quote: quote,
      isExpiredBlocked: isExpired,
      projectedRecoveryPaise: recoveryValue,
      originalStockValuePaise: originalValue,
    );
  }

  /// Builds a FEFO-sorted clearance queue for all active [candidates] inside `policy.windowDays`.
  static ExpiryClearanceSummary buildQueue({
    required List<BatchClearanceCandidate> candidates,
    required DateTime asOf,
    ExpiryMarkdownPolicy policy = const ExpiryMarkdownPolicy(),
    Map<int, int> overridePctByBatchId = const <int, int>{},
  }) {
    final proposals = <ClearanceMarkdownProposal>[];
    var expiredCount = 0;
    var within7Count = 0;
    var within15Count = 0;
    var within30Count = 0;
    var totalRecovery = 0;
    var totalOriginal = 0;
    var floorClampedCount = 0;

    for (final candidate in candidates) {
      final proposal = evaluateCandidate(
        candidate,
        asOf: asOf,
        policy: policy,
        overrideDiscountPct: overridePctByBatchId[candidate.batchId],
      );
      if (proposal == null) continue;

      proposals.add(proposal);
      totalRecovery += proposal.projectedRecoveryPaise;
      totalOriginal += proposal.originalStockValuePaise;
      if (proposal.quote.clampedByMarginFloor) {
        floorClampedCount += 1;
      }
      switch (proposal.bucket) {
        case ExpiryClearanceBucket.expired:
          expiredCount += 1;
        case ExpiryClearanceBucket.within7Days:
          within7Count += 1;
        case ExpiryClearanceBucket.within15Days:
          within15Count += 1;
        case ExpiryClearanceBucket.within30Days:
          within30Count += 1;
      }
    }

    proposals.sort((ClearanceMarkdownProposal a, ClearanceMarkdownProposal b) {
      final byDays = a.daysRemaining.compareTo(b.daysRemaining);
      if (byDays != 0) return byDays;
      return a.candidate.batchId.compareTo(b.candidate.batchId);
    });

    return ExpiryClearanceSummary(
      windowDays: policy.windowDays,
      proposals: List<ClearanceMarkdownProposal>.unmodifiable(proposals),
      expiredCount: expiredCount,
      within7Count: within7Count,
      within15Count: within15Count,
      within30Count: within30Count,
      totalProjectedRecoveryPaise: totalRecovery,
      totalOriginalValuePaise: totalOriginal,
      floorClampedCount: floorClampedCount,
    );
  }

  /// Generates a printable clearance shelf label (`A4LabelPdfItem`) for [proposal].
  ///
  /// Throws [ValidationFailure] if [proposal.isExpiredBlocked] is `true`.
  static A4LabelPdfItem buildClearanceShelfLabel({
    required ClearanceMarkdownProposal proposal,
    required String shopName,
    required DateTime packedAt,
    String? explicitCode,
  }) {
    if (proposal.isExpiredBlocked) {
      throw const ValidationFailure(
        'Expired batches cannot be printed as clearance sale labels. Write off instead.',
      );
    }

    final c = proposal.candidate;
    final discountTag = proposal.quote.effectiveDiscountPct > 0
        ? ' (${proposal.quote.effectiveDiscountPct}% OFF)'
        : '';
    final cleanBarcode = c.barcode?.trim();
    final code = (explicitCode != null && explicitCode.trim().isNotEmpty)
        ? explicitCode.trim()
        : (cleanBarcode != null && cleanBarcode.isNotEmpty)
            ? cleanBarcode
            : BarcodeParser.formatShopPackCode(c.productId);

    return A4LabelPdfItem(
      shopName: shopName.trim().isEmpty ? 'BillBench' : shopName.trim(),
      productName: '${c.productName}$discountTag',
      localName: c.localName,
      unit: c.unit,
      unitPricePaise: proposal.quote.clearanceUnitPricePaise,
      pricePaise: proposal.quote.clearanceUnitPricePaise,
      packedAt: packedAt,
      code: code,
    );
  }

  static DateTime? _parseUtcDate(String rawDate) {
    final trimmed = rawDate.trim();
    final match = _isoPattern.firstMatch(trimmed);
    if (match == null) return null;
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
