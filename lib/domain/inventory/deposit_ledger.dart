// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/core/errors/app_failure.dart';

/// Supported returnable container presets in Indian kirana & dairy shops (`Phase 169`).
enum ContainerType {
  milkBottle('milk_bottle', 'Milk Bottle', 1000),
  crate('crate', 'Beverage / Dairy Crate', 5000),
  oilCan('oil_can', '15L Oil Can / Tin', 10000),
  waterJar('water_jar', '20L Water Jar', 15000),
  sodaCrate('soda_crate', '24-Bottle Soda Crate', 4000),
  custom('custom', 'Custom Container', 2000);

  const ContainerType(
    this.dbValue,
    this.displayLabel,
    this.defaultDepositPaise,
  );

  final String dbValue;
  final String displayLabel;
  final int defaultDepositPaise;

  static ContainerType fromDbValue(String raw) {
    final normalized = raw.trim().toLowerCase();
    for (final value in values) {
      if (value.dbValue == normalized) return value;
    }
    return ContainerType.custom;
  }
}

/// Append-only container deposit ledger event types (`Phase 169`).
enum ContainerDepositEventType {
  issue('issue', 'Issued With Deposit'),
  returnRefund('return_refund', 'Returned & Refunded'),
  exchange('exchange', '1:1 Empty Exchanged'),
  forfeit('forfeit', 'Damaged / Forfeited');

  const ContainerDepositEventType(this.dbValue, this.displayLabel);

  final String dbValue;
  final String displayLabel;

  static ContainerDepositEventType fromDbValue(String raw) {
    final normalized = raw.trim().toLowerCase();
    for (final value in values) {
      if (value.dbValue == normalized) return value;
    }
    return ContainerDepositEventType.issue;
  }
}

/// Tender / ledger mode used to collect or refund refundable container deposits.
enum DepositSettlementMethod {
  cash('cash', 'Cash'),
  upi('upi', 'UPI'),
  khata('khata', 'Khata'),
  none('none', 'No Cash / Zero Delta');

  const DepositSettlementMethod(this.dbValue, this.displayLabel);

  final String dbValue;
  final String displayLabel;

  static DepositSettlementMethod fromDbValue(String? raw) {
    if (raw == null || raw.trim().isEmpty) return DepositSettlementMethod.none;
    final normalized = raw.trim().toLowerCase();
    for (final value in values) {
      if (value.dbValue == normalized) return value;
    }
    return DepositSettlementMethod.cash;
  }
}

/// Immutable input entry consumed by [DepositLedger] reconcilers.
class ContainerDepositEntryInput {
  const ContainerDepositEntryInput({
    required this.id,
    required this.customerId,
    required this.containerType,
    required this.containerLabel,
    required this.eventType,
    required this.signedQty,
    required this.unitDepositPaise,
    required this.signedLiabilityPaise,
    required this.createdAtIso,
    this.settlementMethod = DepositSettlementMethod.cash,
    this.billId,
    this.exchangeQty = 0,
    this.note,
  });

  final int id;
  final int customerId;
  final ContainerType containerType;
  final String containerLabel;
  final ContainerDepositEventType eventType;

  /// `+qty` on issue, `-qty` on return/forfeit, `0` on 1:1 exchange.
  final int signedQty;
  final int unitDepositPaise;

  /// `+paise` on issue, `-paise` on return/forfeit, `0` on 1:1 exchange.
  final int signedLiabilityPaise;
  final String createdAtIso;
  final DepositSettlementMethod settlementMethod;
  final int? billId;

  /// Count of containers swapped in 1:1 [ContainerDepositEventType.exchange].
  final int exchangeQty;
  final String? note;

  String get normalizedLabel {
    final trimmed = containerLabel.trim();
    return trimmed.isEmpty ? containerType.displayLabel : trimmed;
  }

  String get bucketKey =>
      '${containerType.dbValue}::${normalizedLabel.toLowerCase()}';
}

/// Reconciled container holding state for one customer + container bucket.
class ContainerHoldingSummary {
  const ContainerHoldingSummary({
    required this.customerId,
    required this.containerType,
    required this.containerLabel,
    required this.issuedQty,
    required this.returnedQty,
    required this.exchangedQty,
    required this.forfeitedQty,
    required this.outstandingQty,
    required this.totalChargedPaise,
    required this.totalRefundedPaise,
    required this.totalForfeitedPaise,
    required this.outstandingLiabilityPaise,
    required this.latestUnitDepositPaise,
  });

  final int customerId;
  final ContainerType containerType;
  final String containerLabel;
  final int issuedQty;
  final int returnedQty;
  final int exchangedQty;
  final int forfeitedQty;
  final int outstandingQty;
  final int totalChargedPaise;
  final int totalRefundedPaise;
  final int totalForfeitedPaise;
  final int outstandingLiabilityPaise;
  final int latestUnitDepositPaise;

  String get bucketKey =>
      '${containerType.dbValue}::${containerLabel.toLowerCase()}';

  int get qtyConservationVariance =>
      (issuedQty - returnedQty - forfeitedQty) - outstandingQty;

  int get liabilityConservationVariancePaise =>
      (totalChargedPaise - totalRefundedPaise - totalForfeitedPaise) -
      outstandingLiabilityPaise;

  bool get isBalanced =>
      qtyConservationVariance == 0 &&
      liabilityConservationVariancePaise == 0 &&
      outstandingQty >= 0 &&
      outstandingLiabilityPaise >= 0;
}

/// Full customer deposit reconciliation summary across all container buckets.
class CustomerDepositLedgerSummary {
  const CustomerDepositLedgerSummary({
    required this.customerId,
    required this.holdings,
    required this.entries,
    required this.totalIssuedQty,
    required this.totalReturnedQty,
    required this.totalExchangedQty,
    required this.totalForfeitedQty,
    required this.totalOutstandingQty,
    required this.totalChargedPaise,
    required this.totalRefundedPaise,
    required this.totalForfeitedPaise,
    required this.totalOutstandingLiabilityPaise,
  });

  final int customerId;
  final List<ContainerHoldingSummary> holdings;
  final List<ContainerDepositEntryInput> entries;
  final int totalIssuedQty;
  final int totalReturnedQty;
  final int totalExchangedQty;
  final int totalForfeitedQty;
  final int totalOutstandingQty;
  final int totalChargedPaise;
  final int totalRefundedPaise;
  final int totalForfeitedPaise;
  final int totalOutstandingLiabilityPaise;

  int get qtyVariance =>
      (totalIssuedQty - totalReturnedQty - totalForfeitedQty) -
      totalOutstandingQty;

  int get reconciliationVariancePaise =>
      (totalChargedPaise - totalRefundedPaise - totalForfeitedPaise) -
      totalOutstandingLiabilityPaise;

  bool get isBalanced =>
      qtyVariance == 0 &&
      reconciliationVariancePaise == 0 &&
      totalOutstandingQty >= 0 &&
      totalOutstandingLiabilityPaise >= 0 &&
      holdings.every((ContainerHoldingSummary h) => h.isBalanced);
}

/// Global shop-wide refundable deposit liability summary across all customers.
class GlobalDepositSummary {
  const GlobalDepositSummary({
    required this.customerSummaries,
    required this.totalOutstandingQty,
    required this.totalChargedPaise,
    required this.totalRefundedPaise,
    required this.totalForfeitedPaise,
    required this.totalOutstandingLiabilityPaise,
  });

  final List<CustomerDepositLedgerSummary> customerSummaries;
  final int totalOutstandingQty;
  final int totalChargedPaise;
  final int totalRefundedPaise;
  final int totalForfeitedPaise;
  final int totalOutstandingLiabilityPaise;

  int get reconciliationVariancePaise =>
      (totalChargedPaise - totalRefundedPaise - totalForfeitedPaise) -
      totalOutstandingLiabilityPaise;

  bool get isBalanced =>
      reconciliationVariancePaise == 0 &&
      customerSummaries.every((CustomerDepositLedgerSummary s) => s.isBalanced);
}

/// Quote returned by FIFO partial-return or forfeit allocation (`Phase 169`).
class DepositReturnQuote {
  const DepositReturnQuote({
    required this.returnQty,
    required this.refundPaise,
    required this.weightedUnitDepositPaise,
    required this.priorOutstandingQty,
    required this.priorLiabilityPaise,
    required this.remainingQty,
    required this.remainingLiabilityPaise,
  });

  final int returnQty;
  final int refundPaise;
  final int weightedUnitDepositPaise;
  final int priorOutstandingQty;
  final int priorLiabilityPaise;
  final int remainingQty;
  final int remainingLiabilityPaise;
}

/// Pure integer-paise container / bottle deposit & exchange calculator (`Phase 169`).
abstract final class DepositLedger {
  /// Validates positive issue [qty] and [unitDepositPaise] and returns exact
  /// refundable security deposit liability in integer paise.
  static int computeIssueAmountPaise({
    required int qty,
    required int unitDepositPaise,
  }) {
    if (qty <= 0) {
      throw const ValidationFailure('Container quantity must be greater than zero.');
    }
    if (unitDepositPaise <= 0) {
      throw const ValidationFailure(
        'Security deposit per container must be above ₹0.',
      );
    }
    return qty * unitDepositPaise;
  }

  /// Normalizes container display label, falling back to [containerType.displayLabel].
  static String normalizeLabel({
    required ContainerType containerType,
    String? customLabel,
  }) {
    final trimmed = customLabel?.trim() ?? '';
    return trimmed.isEmpty ? containerType.displayLabel : trimmed;
  }

  /// Quotes exact FIFO refundable security deposit (or forfeit release) when
  /// [returnQty] containers of ([containerType], [containerLabel]) are returned
  /// from [entries].
  ///
  ///FIFO lot allocation ensures partial returns across mixed historical deposit
  /// rates always exhaust `totalChargedPaise` to `0` variance on full return.
  static DepositReturnQuote quotePartialReturn({
    required List<ContainerDepositEntryInput> entries,
    required ContainerType containerType,
    required String containerLabel,
    required int returnQty,
  }) {
    if (returnQty <= 0) {
      throw const ValidationFailure(
        'Return or forfeit quantity must be greater than zero.',
      );
    }

    final normalizedLabel = normalizeLabel(
      containerType: containerType,
      customLabel: containerLabel,
    );
    final bucketKey =
        '${containerType.dbValue}::${normalizedLabel.toLowerCase()}';

    final ordered = entries
        .where((ContainerDepositEntryInput e) => e.bucketKey == bucketKey)
        .toList()
      ..sort((ContainerDepositEntryInput a, ContainerDepositEntryInput b) {
        final cmp = a.createdAtIso.compareTo(b.createdAtIso);
        return cmp != 0 ? cmp : a.id.compareTo(b.id);
      });

    final lots = <_MutableFifoLot>[];
    var totalReleasedPreviouslyQty = 0;

    for (final entry in ordered) {
      switch (entry.eventType) {
        case ContainerDepositEventType.issue:
          lots.add(
            _MutableFifoLot(
              remainingQty: entry.signedQty,
              remainingPaise: entry.signedLiabilityPaise,
            ),
          );
        case ContainerDepositEventType.returnRefund:
        case ContainerDepositEventType.forfeit:
          final releaseQty = entry.signedQty.abs();
          final releasePaise = entry.signedLiabilityPaise.abs();
          totalReleasedPreviouslyQty += releaseQty;
          _consumeFifoLots(lots, releaseQty, exactPaiseOverride: releasePaise);
        case ContainerDepositEventType.exchange:
          break;
      }
    }

    var outstandingQty = 0;
    var outstandingLiabilityPaise = 0;
    for (final lot in lots) {
      outstandingQty += lot.remainingQty;
      outstandingLiabilityPaise += lot.remainingPaise;
    }

    if (outstandingQty <= 0) {
      throw ValidationFailure(
        'No outstanding "$normalizedLabel" containers held ($totalReleasedPreviouslyQty previously returned).',
      );
    }
    if (returnQty > outstandingQty) {
      throw ValidationFailure(
        'Cannot return $returnQty "$normalizedLabel" containers; only $outstandingQty held.',
      );
    }

    // Consume FIFO on cloned remaining lots to derive exact integer-paise refund.
    final simLots = lots
        .where((_MutableFifoLot l) => l.remainingQty > 0)
        .map(
          (_MutableFifoLot l) => _MutableFifoLot(
            remainingQty: l.remainingQty,
            remainingPaise: l.remainingPaise,
          ),
        )
        .toList(growable: false);
    final refundPaise = _consumeFifoLots(simLots, returnQty);

    return DepositReturnQuote(
      returnQty: returnQty,
      refundPaise: refundPaise,
      weightedUnitDepositPaise: refundPaise ~/ returnQty,
      priorOutstandingQty: outstandingQty,
      priorLiabilityPaise: outstandingLiabilityPaise,
      remainingQty: outstandingQty - returnQty,
      remainingLiabilityPaise: outstandingLiabilityPaise - refundPaise,
    );
  }

  /// Validates a 1:1 empty-for-full container swap (`0` net liability change).
  static void validateExchange({
    required List<ContainerDepositEntryInput> entries,
    required ContainerType containerType,
    required String containerLabel,
    required int exchangeQty,
    bool requireExistingHolding = true,
  }) {
    if (exchangeQty <= 0) {
      throw const ValidationFailure('Exchange quantity must be greater than zero.');
    }
    if (!requireExistingHolding) return;

    final normalizedLabel = normalizeLabel(
      containerType: containerType,
      customLabel: containerLabel,
    );
    final summary = _summarizeBuckets(
      entries: entries,
      customerId: entries.isNotEmpty ? entries.first.customerId : 0,
    );
    final bucket = summary.holdings.where(
      (ContainerHoldingSummary h) =>
          h.bucketKey ==
          '${containerType.dbValue}::${normalizedLabel.toLowerCase()}',
    );
    final heldQty = bucket.isEmpty ? 0 : bucket.first.outstandingQty;
    if (heldQty < exchangeQty) {
      throw ValidationFailure(
        'Cannot exchange $exchangeQty "$normalizedLabel"; customer currently holds $heldQty.',
      );
    }
  }

  /// Summarizes holdings and verifies 0-paise reconciliation variance for one customer.
  static CustomerDepositLedgerSummary reconcileCustomer({
    required int customerId,
    required List<ContainerDepositEntryInput> entries,
  }) {
    final filtered = entries
        .where((ContainerDepositEntryInput e) => e.customerId == customerId)
        .toList(growable: false);
    return _summarizeBuckets(entries: filtered, customerId: customerId);
  }

  /// Summarizes global shop refundable deposit liabilities across all customers.
  static GlobalDepositSummary reconcileAll(
    List<ContainerDepositEntryInput> entries,
  ) {
    final byCustomer = <int, List<ContainerDepositEntryInput>>{};
    for (final e in entries) {
      byCustomer.putIfAbsent(e.customerId, () => <ContainerDepositEntryInput>[]).add(e);
    }

    final summaries = <CustomerDepositLedgerSummary>[];
    var totalOutstandingQty = 0;
    var totalChargedPaise = 0;
    var totalRefundedPaise = 0;
    var totalForfeitedPaise = 0;
    var totalOutstandingLiabilityPaise = 0;

    final sortedIds = byCustomer.keys.toList()..sort();
    for (final customerId in sortedIds) {
      final s = reconcileCustomer(
        customerId: customerId,
        entries: byCustomer[customerId]!,
      );
      summaries.add(s);
      totalOutstandingQty += s.totalOutstandingQty;
      totalChargedPaise += s.totalChargedPaise;
      totalRefundedPaise += s.totalRefundedPaise;
      totalForfeitedPaise += s.totalForfeitedPaise;
      totalOutstandingLiabilityPaise += s.totalOutstandingLiabilityPaise;
    }

    return GlobalDepositSummary(
      customerSummaries: List<CustomerDepositLedgerSummary>.unmodifiable(
        summaries,
      ),
      totalOutstandingQty: totalOutstandingQty,
      totalChargedPaise: totalChargedPaise,
      totalRefundedPaise: totalRefundedPaise,
      totalForfeitedPaise: totalForfeitedPaise,
      totalOutstandingLiabilityPaise: totalOutstandingLiabilityPaise,
    );
  }

  static CustomerDepositLedgerSummary _summarizeBuckets({
    required List<ContainerDepositEntryInput> entries,
    required int customerId,
  }) {
    final ordered = List<ContainerDepositEntryInput>.of(entries)
      ..sort((ContainerDepositEntryInput a, ContainerDepositEntryInput b) {
        final cmp = b.createdAtIso.compareTo(a.createdAtIso);
        return cmp != 0 ? cmp : b.id.compareTo(a.id);
      });

    final buckets = <String, _MutableBucket>{};
    var totalIssuedQty = 0;
    var totalReturnedQty = 0;
    var totalExchangedQty = 0;
    var totalForfeitedQty = 0;
    var totalChargedPaise = 0;
    var totalRefundedPaise = 0;
    var totalForfeitedPaise = 0;

    // Accumulate chronologically so latestUnitDepositPaise reflects most recent issue.
    for (final entry in ordered.reversed) {
      final key = entry.bucketKey;
      final bucket = buckets.putIfAbsent(
        key,
        () => _MutableBucket(
          customerId: customerId,
          containerType: entry.containerType,
          containerLabel: entry.normalizedLabel,
          latestUnitDepositPaise: entry.unitDepositPaise,
        ),
      );
      if (entry.unitDepositPaise > 0) {
        bucket.latestUnitDepositPaise = entry.unitDepositPaise;
      }

      switch (entry.eventType) {
        case ContainerDepositEventType.issue:
          final q = entry.signedQty;
          final p = entry.signedLiabilityPaise;
          bucket.issuedQty += q;
          bucket.chargedPaise += p;
          totalIssuedQty += q;
          totalChargedPaise += p;
        case ContainerDepositEventType.returnRefund:
          final q = entry.signedQty.abs();
          final p = entry.signedLiabilityPaise.abs();
          bucket.returnedQty += q;
          bucket.refundedPaise += p;
          totalReturnedQty += q;
          totalRefundedPaise += p;
        case ContainerDepositEventType.exchange:
          final q = entry.exchangeQty;
          bucket.exchangedQty += q;
          totalExchangedQty += q;
        case ContainerDepositEventType.forfeit:
          final q = entry.signedQty.abs();
          final p = entry.signedLiabilityPaise.abs();
          bucket.forfeitedQty += q;
          bucket.forfeitedPaise += p;
          totalForfeitedQty += q;
          totalForfeitedPaise += p;
      }
    }

    final holdings = buckets.values
        .map(
          (_MutableBucket b) => ContainerHoldingSummary(
            customerId: b.customerId,
            containerType: b.containerType,
            containerLabel: b.containerLabel,
            issuedQty: b.issuedQty,
            returnedQty: b.returnedQty,
            exchangedQty: b.exchangedQty,
            forfeitedQty: b.forfeitedQty,
            outstandingQty: b.issuedQty - b.returnedQty - b.forfeitedQty,
            totalChargedPaise: b.chargedPaise,
            totalRefundedPaise: b.refundedPaise,
            totalForfeitedPaise: b.forfeitedPaise,
            outstandingLiabilityPaise:
                b.chargedPaise - b.refundedPaise - b.forfeitedPaise,
            latestUnitDepositPaise: b.latestUnitDepositPaise,
          ),
        )
        .toList()
      ..sort(
        (ContainerHoldingSummary a, ContainerHoldingSummary b) =>
            b.outstandingLiabilityPaise.compareTo(a.outstandingLiabilityPaise),
      );

    return CustomerDepositLedgerSummary(
      customerId: customerId,
      holdings: List<ContainerHoldingSummary>.unmodifiable(holdings),
      entries: List<ContainerDepositEntryInput>.unmodifiable(ordered),
      totalIssuedQty: totalIssuedQty,
      totalReturnedQty: totalReturnedQty,
      totalExchangedQty: totalExchangedQty,
      totalForfeitedQty: totalForfeitedQty,
      totalOutstandingQty: totalIssuedQty - totalReturnedQty - totalForfeitedQty,
      totalChargedPaise: totalChargedPaise,
      totalRefundedPaise: totalRefundedPaise,
      totalForfeitedPaise: totalForfeitedPaise,
      totalOutstandingLiabilityPaise:
          totalChargedPaise - totalRefundedPaise - totalForfeitedPaise,
    );
  }

  static int _consumeFifoLots(
    List<_MutableFifoLot> lots,
    int qtyToConsume, {
    int? exactPaiseOverride,
  }) {
    var remainingToConsume = qtyToConsume;
    var computedPaise = 0;

    for (final lot in lots) {
      if (remainingToConsume <= 0) break;
      if (lot.remainingQty <= 0) continue;

      final take =
          remainingToConsume < lot.remainingQty ? remainingToConsume : lot.remainingQty;
      final lotPaise = take == lot.remainingQty
          ? lot.remainingPaise
          : (lot.remainingPaise * take) ~/ lot.remainingQty;

      lot.remainingQty -= take;
      lot.remainingPaise -= lotPaise;
      computedPaise += lotPaise;
      remainingToConsume -= take;
    }

    if (exactPaiseOverride != null && exactPaiseOverride != computedPaise) {
      // Adjust leftover remainder on last non-empty lot if stored explicit value differs.
      var diff = exactPaiseOverride - computedPaise;
      for (final lot in lots) {
        if (diff == 0) break;
        if (lot.remainingPaise >= diff) {
          lot.remainingPaise -= diff;
          diff = 0;
        }
      }
      return exactPaiseOverride;
    }
    return computedPaise;
  }
}

class _MutableFifoLot {
  _MutableFifoLot({
    required this.remainingQty,
    required this.remainingPaise,
  });

  int remainingQty;
  int remainingPaise;
}

class _MutableBucket {
  _MutableBucket({
    required this.customerId,
    required this.containerType,
    required this.containerLabel,
    required this.latestUnitDepositPaise,
  });

  final int customerId;
  final ContainerType containerType;
  final String containerLabel;
  int latestUnitDepositPaise;
  int issuedQty = 0;
  int returnedQty = 0;
  int exchangedQty = 0;
  int forfeitedQty = 0;
  int chargedPaise = 0;
  int refundedPaise = 0;
  int forfeitedPaise = 0;
}
