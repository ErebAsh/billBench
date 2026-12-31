// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/database/tables/audit_log_table.dart';
import 'package:billbench/data/database/tables/staff_tables.dart';
import 'package:billbench/data/repositories/batch_repository.dart';
import 'package:billbench/data/repositories/event_log_repository.dart';
import 'package:billbench/data/repositories/loyalty_repository.dart';
import 'package:billbench/data/repositories/preorder_repository.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/data/repositories/staff_repository.dart';
import 'package:billbench/data/repositories/upi_reconciliation_repository.dart';
import 'package:billbench/domain/accounting/khata_risk_scorer.dart';
import 'package:billbench/domain/auth/rbac_policy.dart';
import 'package:billbench/domain/inventory/deposit_ledger.dart';
import 'package:billbench/domain/inventory/fefo_allocator.dart';
import 'package:billbench/domain/payments/upi_utr_validator.dart';
import 'package:billbench/domain/pricing/bill_calculator.dart';
import 'package:billbench/domain/pricing/round_off_calculator.dart';
import 'package:billbench/services/security/audit_chain_service.dart';
import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Shared Riverpod provider for atomic bill saving, snapshot reads, and cancellation (`F10`, `T9`, `T10`).
final billRepositoryProvider = Provider<BillRepository>((Ref ref) {
  return BillRepository(
    db: ref.watch(appDatabaseProvider),
    clock: ref.watch(appClockProvider),
    shopRepository: ref.watch(shopRepositoryProvider),
    staffRepository: ref.watch(staffRepositoryProvider),
    eventLogRepository: ref.watch(eventLogRepositoryProvider),
  );
});

/// Reactive detail stream for a single persisted bill by ID.
final billDetailProvider =
    StreamProvider.autoDispose.family<SavedBillSummary?, int>(
  (Ref ref, int billId) =>
      ref.watch(billRepositoryProvider).watchBillDetail(billId),
);

/// Refundable returnable-container line attached to a checkout bill (`Phase 171`).
class ContainerDepositBillLine {
  const ContainerDepositBillLine({
    required this.containerType,
    this.containerLabel,
    required this.qty,
    this.unitDepositPaise,
  });

  final ContainerType containerType;
  final String? containerLabel;
  final int qty;
  final int? unitDepositPaise;

  int get resolvedUnitDepositPaise =>
      unitDepositPaise ?? containerType.defaultDepositPaise;

  String get resolvedLabel => DepositLedger.normalizeLabel(
        containerType: containerType,
        customLabel: containerLabel,
      );

  int get totalDepositPaise => DepositLedger.computeIssueAmountPaise(
        qty: qty,
        unitDepositPaise: resolvedUnitDepositPaise,
      );
}

/// Input payload passed to [BillRepository.saveBill] for atomic checkout (`F10`).
class CheckoutDraft {
  const CheckoutDraft({
    required this.lines,
    required this.discountPaise,
    required this.cashPaise,
    required this.upiPaise,
    required this.khataPaise,
    this.loyaltyPointsToRedeem = 0,
    this.storeCreditPaise = 0,
    this.customerId,
    this.staffId,
    this.preorderId,
    this.upiUtr,
    this.upiPayerApp,
    this.miscChargesPaise = 0,
    this.miscChargeLabel,
    this.roundOffPaise = 0,
    this.depositLines = const <ContainerDepositBillLine>[],
    this.overrideAuditPayload,
  });

  final List<CartLine> lines;
  final int discountPaise;
  final int cashPaise;
  final int upiPaise;
  final int khataPaise;
  final int loyaltyPointsToRedeem;
  final int storeCreditPaise;
  final int? customerId;
  final int? staffId;
  final int? preorderId;
  final String? upiUtr;
  final String? upiPayerApp;
  final int miscChargesPaise;
  final String? miscChargeLabel;
  final int roundOffPaise;
  final List<ContainerDepositBillLine> depositLines;
  final Map<String, Object?>? overrideAuditPayload;
}

/// Restored product stock entry returned after atomic bill cancellation (`T10`).
class RestoredStockItem {
  const RestoredStockItem({
    required this.productId,
    required this.name,
    required this.qty,
    required this.unit,
  });

  final int productId;
  final String name;
  final int qty;
  final ProductUnit unit;
}

/// Summary returned after PIN-gated bill cancellation (`ADD §7.2`, `T10`).
class CancellationSummary {
  const CancellationSummary({
    required this.billId,
    required this.billNo,
    required this.restoredItems,
    required this.cashRefundPaise,
    required this.upiRefundPaise,
    required this.khataReversedPaise,
    this.loyaltyClawedBackPoints = 0,
    this.loyaltyRestoredPoints = 0,
    this.storeCreditRestoredPaise = 0,
  });

  final int billId;
  final String billNo;
  final List<RestoredStockItem> restoredItems;
  final int cashRefundPaise;
  final int upiRefundPaise;
  final int khataReversedPaise;
  final int loyaltyClawedBackPoints;
  final int loyaltyRestoredPoints;
  final int storeCreditRestoredPaise;
}

/// Complete persisted bill snapshot including items, payments, and Khata entry.
class SavedBillSummary {
  const SavedBillSummary({
    required this.bill,
    required this.items,
    required this.payments,
    this.unitByProductId = const <int, ProductUnit>{},
    this.khataEntry,
    this.customer,
    this.loyaltyRedeemedPoints = 0,
    this.loyaltyRedeemedPaise = 0,
    this.storeCreditRedeemedPaise = 0,
    this.loyaltyEarnedPoints = 0,
    this.upiUtr,
  });

  final BillRow bill;
  final List<BillItemRow> items;
  final List<PaymentRow> payments;
  final Map<int, ProductUnit> unitByProductId;
  final KhataEntryRow? khataEntry;
  final CustomerRow? customer;
  final int loyaltyRedeemedPoints;
  final int loyaltyRedeemedPaise;
  final int storeCreditRedeemedPaise;
  final int loyaltyEarnedPoints;
  final String? upiUtr;

  bool get isCancelled => bill.status == 'cancelled';

  ProductUnit unitFor(BillItemRow item) =>
      unitByProductId[item.productId] ?? ProductUnit.piece;

  int get cashPaise => payments
      .where((PaymentRow p) => p.method == 'cash')
      .fold<int>(0, (int sum, PaymentRow p) => sum + p.amountPaise);

  int get upiPaise => payments
      .where((PaymentRow p) => p.method == 'upi')
      .fold<int>(0, (int sum, PaymentRow p) => sum + p.amountPaise);

  int get khataPaise => khataEntry?.amountPaise ?? 0;
}

/// Executes atomic SQLite checkout and cancellation transactions across bills,
/// items, payments, khata ledger, stock movements, and weighed labels (`F10`, `T6–T10`, `ADD §7.1–7.2`).
class BillRepository {
  BillRepository({
    required this.db,
    this.clock = const SystemClock(),
    this.shopRepository,
    this.staffRepository,
    this.eventLogRepository,
  });

  final AppDatabase db;
  final AppClock clock;
  final ShopRepository? shopRepository;
  final StaffRepository? staffRepository;
  final EventLogRepository? eventLogRepository;

  EventLogRepository get _eventLog =>
      eventLogRepository ?? EventLogRepository(db: db, clock: clock);

  Future<void> _enforceCheckoutRbac({
    required StaffRepository activeStaffRepo,
    required CheckoutDraft draft,
    required int subtotalPaise,
    required int discountPaise,
  }) async {
    StaffActor? cashierActor;
    if (draft.staffId != null) {
      final row = await activeStaffRepo.getById(draft.staffId!);
      if (row == null || !row.active) {
        await AuditChainService(db: db, clock: clock).recordPinFailure(
          contextLabel: 'checkout.inactive_staff#${draft.staffId}',
        );
        throw const AuthFailure(
          'Active staff profile is required to finalize billing.',
        );
      }
      cashierActor = StaffRepository.toActor(row);
    }

    final overridePayload = draft.overrideAuditPayload;
    if (overridePayload != null) {
      final approverStaffId = overridePayload['approverStaffId'] as int?;
      final claimedRole = overridePayload['approverRole'] as String?;
      if (claimedRole == StaffRole.cashier.dbValue) {
        await AuditChainService(db: db, clock: clock).recordPinFailure(
          actor: cashierActor,
          contextLabel: 'checkout.forged_cashier_override',
        );
        throw const AuthFailure(
          'Cashier accounts cannot authorize supervisor overrides.',
        );
      }
      if (approverStaffId != null && approverStaffId > 0) {
        final approverRow = await activeStaffRepo.getById(approverStaffId);
        final approver = approverRow == null
            ? null
            : StaffRepository.toActor(approverRow);
        if (approver == null ||
            !approver.active ||
            approver.role == StaffRole.cashier) {
          await AuditChainService(db: db, clock: clock).recordPinFailure(
            actor: cashierActor,
            contextLabel: 'checkout.invalid_approver#$approverStaffId',
          );
          throw const AuthFailure(
            'Override approver is missing, inactive, or lacks supervisor role.',
          );
        }
        final approverDiscountDecision = RbacPolicy.evaluateDiscount(
          actor: approver,
          subtotalPaise: subtotalPaise,
          discountPaise: discountPaise,
        );
        if (!approverDiscountDecision.allowed) {
          await AuditChainService(db: db, clock: clock).recordPinFailure(
            actor: approver,
            contextLabel: 'checkout.approver_cap_exceeded#${approver.id}',
          );
          throw AuthFailure(
            approverDiscountDecision.denialReason ??
                'Override approver discount cap exceeded.',
          );
        }
      }
      return;
    }

    if (cashierActor != null && discountPaise > 0) {
      final decision = RbacPolicy.evaluateDiscount(
        actor: cashierActor,
        subtotalPaise: subtotalPaise,
        discountPaise: discountPaise,
      );
      if (!decision.allowed) {
        await AuditChainService(db: db, clock: clock).appendEvent(
          eventType: SecurityAuditEventType.discountOverride,
          severity: AuditSeverity.high,
          actor: cashierActor,
          entityType: 'checkout',
          summary:
              'Blocked unapproved discount ($discountPaise / $subtotalPaise paise) by ${cashierActor.name}.',
          payload: <String, Object?>{
            'blocked': true,
            'subtotalPaise': subtotalPaise,
            'discountPaise': discountPaise,
            'reason': decision.denialReason ?? 'Discount cap exceeded.',
          },
        );
        throw AuthFailure(
          decision.denialReason ?? 'Discount exceeds staff permission limit.',
        );
      }
    }
  }

  /// Formats canonical human-readable bill number (`BB-1001`, `BB-1002`, ...).
  static String formatBillNumber(int billId) => 'BB-${1000 + billId}';

  /// Atomically validates totals & split tender and persists the finalized bill
  /// across `bills`, `bill_items`, `payments`, `khata_entries`, `stock_movements`,
  /// `products.stock_qty`, and `labels.sold_bill_id` inside one transaction (`T9`).
  Future<SavedBillSummary> saveBill(
    CheckoutDraft draft, {
    @visibleForTesting Future<void> Function(int billId)? onBeforeCommit,
  }) async {
    final depositTotalPaise = draft.depositLines.fold<int>(
      0,
      (int sum, ContainerDepositBillLine d) => sum + d.totalDepositPaise,
    );
    if (depositTotalPaise > 0 && draft.customerId == null) {
      throw const ValidationFailure(
        'Select a customer to record refundable container deposits on a bill.',
      );
    }

    final totals = computeBillTotals(
      draft.lines,
      draft.discountPaise,
      miscChargesPaise: draft.miscChargesPaise + depositTotalPaise,
      roundOffPaise: draft.roundOffPaise,
    );
    if (draft.loyaltyPointsToRedeem < 0 || draft.storeCreditPaise < 0) {
      throw const ValidationFailure(
        'Loyalty points and store credit amounts cannot be negative.',
      );
    }
    final loyaltyRepo = LoyaltyRepository(
      db: db,
      clock: clock,
      eventLogRepository: _eventLog,
    );
    final prePolicy = draft.loyaltyPointsToRedeem > 0
        ? await loyaltyRepo.getConfig()
        : null;
    final preLoyaltyPaise = prePolicy == null
        ? 0
        : draft.loyaltyPointsToRedeem * prePolicy.pointValuePaise;
    final split = validateSplitTender(
      totalPaise: totals.totalPaise,
      cashPaise: draft.cashPaise,
      upiPaise: draft.upiPaise,
      khataPaise: draft.khataPaise,
      loyaltyPaise: preLoyaltyPaise,
      storeCreditPaise: draft.storeCreditPaise,
      customerId: draft.customerId,
    );

    final validatedUtr = UpiUtrValidator.validateOptional(draft.upiUtr);
    final cleanUpiApp = draft.upiPayerApp?.trim();
    if (split.upiPaise <= 0 &&
        (validatedUtr != null ||
            (cleanUpiApp != null && cleanUpiApp.isNotEmpty))) {
      throw const ValidationFailure(
        'UPI UTR / app reference can only be recorded when UPI amount > 0.',
      );
    }

    final createdAt = clock.nowIsoTimestamp();
    final nonce = clock.now().microsecondsSinceEpoch;
    final activeStaffRepo =
        staffRepository ?? StaffRepository(db: db, clock: clock);

    await _enforceCheckoutRbac(
      activeStaffRepo: activeStaffRepo,
      draft: draft,
      subtotalPaise: totals.subtotalPaise,
      discountPaise: totals.discountPaise,
    );

    return db.transaction<SavedBillSummary>(() async {
      CustomerRow? customer;
      KhataCreditGateResult? khataGate;
      if (split.customerId != null) {
        customer = await (db.select(db.customers)
              ..where(($CustomersTable t) => t.id.equals(split.customerId!)))
            .getSingleOrNull();
        if (customer == null) {
          throw StorageFailure('Customer #${split.customerId} was not found.');
        }

        if (split.khataPaise > 0) {
          final existingKhataRows = await (db.select(db.khataEntries)
                ..where(
                  ($KhataEntriesTable t) =>
                      t.customerId.equals(split.customerId!),
                )
                ..orderBy(<OrderingTerm Function($KhataEntriesTable)>[
                  ($KhataEntriesTable t) => OrderingTerm.asc(t.createdAt),
                  ($KhataEntriesTable t) => OrderingTerm.asc(t.id),
                ]))
              .get();
          final riskProfile = KhataRiskScorer.scoreCustomer(
            customer: KhataCustomerInput(
              customerId: customer.id,
              name: customer.name,
              phone: customer.phone,
              creditLimitPaise: customer.creditLimitPaise,
              entries: <KhataLedgerInputEntry>[
                for (final e in existingKhataRows)
                  KhataLedgerInputEntry(
                    id: e.id,
                    amountPaise: e.amountPaise,
                    createdAtIso: e.createdAt,
                    billId: e.billId,
                    paymentId: e.paymentId,
                  ),
              ],
            ),
            asOf: clock.now(),
          );
          StaffActor activeActor = StaffActor.legacyOwner();
          if (draft.staffId != null) {
            final row = await activeStaffRepo.getById(draft.staffId!);
            if (row != null) {
              activeActor = StaffRepository.toActor(row);
            }
          }
          khataGate = KhataRiskScorer.evaluateCreditGate(
            profile: riskProfile,
            additionalKhataPaise: split.khataPaise,
            actor: activeActor,
          );
          if (khataGate.requiresManagerPin &&
              draft.overrideAuditPayload == null) {
            await AuditChainService(db: db, clock: clock).recordPinFailure(
              actor: activeActor,
              contextLabel: 'checkout.khata_limit#${customer.id}',
            );
            throw AuthFailure(
              khataGate.reasons.isNotEmpty
                  ? '${khataGate.reasons.first} Manager/Owner PIN override required.'
                  : 'Manager or Owner PIN override is required to extend Khata credit.',
            );
          }
        }
      }

      final stockByProduct = <int, int>{};
      final productsById = <int, ProductRow>{};
      final seenLabelIds = <int>{};

      for (final line in draft.lines) {
        if (line.qty <= 0) {
          throw const ValidationFailure(
            'Bill line quantity must be greater than zero.',
          );
        }

        if (!stockByProduct.containsKey(line.productId)) {
          final product = await (db.select(db.products)
                ..where(($ProductsTable t) => t.id.equals(line.productId)))
              .getSingleOrNull();
          if (product == null) {
            throw StorageFailure('Product #${line.productId} was not found.');
          }
          productsById[line.productId] = product;
          stockByProduct[line.productId] = product.stockQty;
        }

        final labelId = line.labelId;
        if (labelId != null) {
          if (!seenLabelIds.add(labelId)) {
            throw DuplicateLabelFailure(
              'Label #$labelId appears more than once in this bill.',
              labelCode: 'SL$labelId',
            );
          }
          final label = await (db.select(db.labels)
                ..where(($LabelsTable t) => t.id.equals(labelId)))
              .getSingleOrNull();
          if (label == null) {
            throw StorageFailure('Label #$labelId was not found.');
          }
          if (label.productId != line.productId) {
            throw ValidationFailure(
              'Label ${label.code} does not belong to ${line.nameSnapshot}.',
            );
          }
          if (label.soldBillId != null) {
            throw DuplicateLabelFailure(
              'Label ${label.code} was already sold on Bill #${label.soldBillId}.',
              labelCode: label.code,
              soldBillId: label.soldBillId,
            );
          }
        }
      }

      final cleanMiscLabel = draft.miscChargeLabel?.trim();
      final pendingBillNo = '__pending_$nonce';
      final billId = await db.into(db.bills).insert(
            BillsCompanion.insert(
              billNo: pendingBillNo,
              createdAt: createdAt,
              customerId: Value<int?>(split.customerId),
              staffId: Value<int?>(draft.staffId),
              subtotalPaise: totals.subtotalPaise,
              discountPaise: Value<int>(totals.discountPaise),
              miscChargesPaise: Value<int>(totals.miscChargesPaise),
              miscChargeLabel: Value<String?>(
                (cleanMiscLabel == null || cleanMiscLabel.isEmpty)
                    ? null
                    : cleanMiscLabel,
              ),
              roundOffPaise: Value<int>(totals.roundOffPaise),
              totalPaise: totals.totalPaise,
              status: const Value<String>('final'),
            ),
          );
      final billNo = formatBillNumber(billId);
      await (db.update(db.bills)..where(($BillsTable t) => t.id.equals(billId)))
          .write(BillsCompanion(billNo: Value<String>(billNo)));

      final batchRepo = BatchRepository(db: db, clock: clock);
      final batchTablesReady = await batchRepo.hasBatchTablesInTx();
      final fefoPoolByProduct = <int, List<FefoBatchCandidate>>{};

      for (final line in draft.lines) {
        final resolvedTotal = line.resolveLineTotalPaise();
        final billItemId = await db.into(db.billItems).insert(
              BillItemsCompanion.insert(
                billId: billId,
                productId: line.productId,
                labelId: Value<int?>(line.labelId),
                nameSnapshot: line.nameSnapshot,
                qty: line.qty,
                unitPricePaise: line.unitPricePaise,
                lineTotalPaise: resolvedTotal,
              ),
            );

        final currentStock = stockByProduct[line.productId]!;
        final nextStock = currentStock - line.qty;
        stockByProduct[line.productId] = nextStock;

        await db.into(db.stockMovements).insert(
              StockMovementsCompanion.insert(
                productId: line.productId,
                qtyChange: -line.qty,
                reason: 'sale',
                billId: Value<int?>(billId),
                createdAt: createdAt,
              ),
            );

        if (batchTablesReady) {
          final pool = fefoPoolByProduct[line.productId] ??=
              await batchRepo.loadFefoCandidatesInTx(line.productId);
          final fefoPlan = FefoAllocator.planAllocation(
            productId: line.productId,
            requestedQty: line.qty,
            candidates: pool,
            overrideBatchId: line.overrideBatchId,
          );
          final productMeta = productsById[line.productId]!;
          await batchRepo.applyFefoSalePlanInTx(
            plan: fefoPlan,
            billId: billId,
            billItemId: billItemId,
            fallbackMrpPaise: productMeta.pricePaise,
            fallbackCostPaise: productMeta.costPaise ?? 0,
            createdAt: createdAt,
          );
        }

        if (line.labelId != null) {
          await (db.update(db.labels)
                ..where(($LabelsTable t) => t.id.equals(line.labelId!)))
              .write(LabelsCompanion(soldBillId: Value<int?>(billId)));
        }
      }

      for (final entry in stockByProduct.entries) {
        await (db.update(db.products)
              ..where(($ProductsTable t) => t.id.equals(entry.key)))
            .write(ProductsCompanion(stockQty: Value<int>(entry.value)));
      }

      if (split.cashPaise > 0) {
        await db.into(db.payments).insert(
              PaymentsCompanion.insert(
                billId: Value<int?>(billId),
                customerId: Value<int?>(split.customerId),
                method: 'cash',
                amountPaise: split.cashPaise,
                paidAt: createdAt,
              ),
            );
      }

      if (split.upiPaise > 0) {
        final upiPaymentId = await db.into(db.payments).insert(
              PaymentsCompanion.insert(
                billId: Value<int?>(billId),
                customerId: Value<int?>(split.customerId),
                method: 'upi',
                amountPaise: split.upiPaise,
                paidAt: createdAt,
              ),
            );
        if (validatedUtr != null ||
            (cleanUpiApp != null && cleanUpiApp.isNotEmpty)) {
          await UpiReconciliationRepository(
            db: db,
            clock: clock,
            eventLogRepository: _eventLog,
          ).attachReferenceInTx(
            paymentId: upiPaymentId,
            createdAt: createdAt,
            utrCode: validatedUtr,
            payerApp: cleanUpiApp,
          );
        }
      }

      if (split.khataPaise > 0) {
        await db.into(db.khataEntries).insert(
              KhataEntriesCompanion.insert(
                customerId: split.customerId!,
                billId: Value<int?>(billId),
                amountPaise: split.khataPaise,
                createdAt: createdAt,
                note: Value<String?>('Credit on Bill $billNo'),
              ),
            );
      }

      if (draft.depositLines.isNotEmpty && split.customerId != null) {
        final primaryMethod = split.cashPaise > 0
            ? DepositSettlementMethod.cash
            : split.upiPaise > 0
                ? DepositSettlementMethod.upi
                : split.khataPaise > 0
                    ? DepositSettlementMethod.khata
                    : DepositSettlementMethod.none;
        for (final dep in draft.depositLines) {
          await db.into(db.containerDepositEntries).insert(
                ContainerDepositEntriesCompanion.insert(
                  customerId: split.customerId!,
                  billId: Value<int?>(billId),
                  containerType: dep.containerType.dbValue,
                  containerLabel: dep.resolvedLabel,
                  eventType: ContainerDepositEventType.issue.dbValue,
                  signedQty: dep.qty,
                  exchangeQty: const Value<int>(0),
                  unitDepositPaise: dep.resolvedUnitDepositPaise,
                  signedLiabilityPaise: dep.totalDepositPaise,
                  settlementMethod: Value<String>(primaryMethod.dbValue),
                  note: Value<String?>('Container deposit on Bill $billNo'),
                  createdAt: createdAt,
                ),
              );
        }
      }

      final loyaltyApplied = await loyaltyRepo.applyBillLoyaltyInTx(
        billId: billId,
        billNo: billNo,
        customerId: split.customerId,
        billTotalPaise: totals.totalPaise,
        cashPaise: split.cashPaise,
        upiPaise: split.upiPaise,
        khataPaise: split.khataPaise,
        pointsToRedeem: draft.loyaltyPointsToRedeem,
        storeCreditPaise: draft.storeCreditPaise,
        createdAtIso: createdAt,
      );

      await _eventLog.appendEvent(
        entityType: 'bill',
        entityId: billId,
        eventType: 'bill.finalized',
        payload: <String, Object?>{
          'billId': billId,
          'billNo': billNo,
          if (split.customerId != null) 'customerId': split.customerId,
          if (draft.staffId != null) 'staffId': draft.staffId,
          'subtotalPaise': totals.subtotalPaise,
          'discountPaise': totals.discountPaise,
          'miscChargesPaise': totals.miscChargesPaise,
          'roundOffPaise': totals.roundOffPaise,
          'totalPaise': totals.totalPaise,
          'cashPaise': split.cashPaise,
          'upiPaise': split.upiPaise,
          'khataPaise': split.khataPaise,
          if (loyaltyApplied.redeemedPoints > 0)
            'loyaltyRedeemedPoints': loyaltyApplied.redeemedPoints,
          if (loyaltyApplied.redeemedPaise > 0)
            'loyaltyRedeemedPaise': loyaltyApplied.redeemedPaise,
          if (loyaltyApplied.storeCreditRedeemedPaise > 0)
            'storeCreditRedeemedPaise':
                loyaltyApplied.storeCreditRedeemedPaise,
          if (loyaltyApplied.earnedPoints > 0)
            'loyaltyEarnedPoints': loyaltyApplied.earnedPoints,
          'itemCount': draft.lines.length,
          if (draft.overrideAuditPayload != null) ...draft.overrideAuditPayload!,
        },
      );

      if (draft.overrideAuditPayload != null) {
        final ov = draft.overrideAuditPayload!;
        final isKhataAction =
            ov['overrideAction'] == 'khataLimitOverride' ||
                (khataGate != null && khataGate.requiresManagerPin);
        if (isKhataAction && customer != null && khataGate != null) {
          await AuditChainService(db: db, clock: clock).recordKhataOverrideInTx(
            billId: billId,
            billNo: billNo,
            customerId: customer.id,
            customerName: customer.name,
            projectedBalancePaise: khataGate.projectedBalancePaise,
            creditLimitPaise: khataGate.creditLimitPaise,
            maxDaysPastDue: khataGate.maxDaysPastDue,
            riskTierLabel: khataGate.riskTier.displayLabel,
            approverStaffId: ov['approverStaffId'] as int?,
            approverName: ov['approverName'] as String?,
            approverRole: ov['approverRole'] as String?,
            reason: ov['overrideReason'] as String?,
          );
        }
        if (ov['overrideAction'] != 'khataLimitOverride') {
          await AuditChainService(db: db, clock: clock)
              .recordDiscountOverrideInTx(
            billId: billId,
            billNo: billNo,
            subtotalPaise: totals.subtotalPaise,
            discountPaise: totals.discountPaise,
            approverStaffId: ov['approverStaffId'] as int?,
            approverName: ov['approverName'] as String?,
            approverRole: ov['approverRole'] as String?,
            reason: ov['overrideReason'] as String?,
          );
        }
      }

      if (draft.preorderId != null) {
        await PreorderRepository(
          db: db,
          clock: clock,
          eventLogRepository: _eventLog,
        ).markConvertedInTx(
          preorderId: draft.preorderId!,
          billId: billId,
          billNo: billNo,
          convertedAtIso: createdAt,
        );
      }

      if (onBeforeCommit != null) {
        await onBeforeCommit(billId);
      }

      final saved = await _loadBillDetailInContext(billId);
      return saved!;
    });
  }

  /// Summarizes coin round-off variance and carry-bag / misc charges across
  /// finalized bills (`Phase 118`).
  Future<RoundOffLedgerSummary> loadRoundOffSummary() async {
    final rows = await db.select(db.bills).get();
    return RoundOffCalculator.summarizeLedger(
      <RoundOffLedgerEntry>[
        for (final row in rows)
          RoundOffLedgerEntry(
            billId: row.id,
            subtotalPaise: row.subtotalPaise,
            discountPaise: row.discountPaise,
            miscChargesPaise: row.miscChargesPaise,
            roundOffPaise: row.roundOffPaise,
            totalPaise: row.totalPaise,
            isCancelled: row.status == 'cancelled',
          ),
      ],
    );
  }

  /// PIN-gates and atomically cancels a finalized bill (`ADD §7.2`, `T10`).
  ///
  /// Verifies [pin] via [ShopRepository.verifyPin], marks `bills.status = 'cancelled'`,
  /// restores stock + inserts positive `stock_movements` (`reason: 'cancel'`), clears
  /// any weighed `SL` label `sold_bill_id` lock, and appends an offsetting negative
  /// `khata_entries` reversal if the bill carried credit.
  Future<CancellationSummary> cancelBill({
    required int billId,
    required String pin,
    Map<String, Object?>? overrideAuditPayload,
    @visibleForTesting Future<void> Function(int billId)? onBeforeCommit,
  }) async {
    final trimmedPin = pin.trim();
    if (trimmedPin.isEmpty) {
      throw const AuthFailure('Shopkeeper PIN is required to cancel a bill.');
    }

    final activeStaffRepo =
        staffRepository ?? StaffRepository(db: db, clock: clock);
    final matchedStaff = await activeStaffRepo.authenticateByPin(trimmedPin);
    Map<String, Object?>? effectiveOverrideAudit = overrideAuditPayload;

    if (matchedStaff != null) {
      final decision = RbacPolicy.canPerform(matchedStaff, StaffAction.voidBill);
      if (!decision.allowed) {
        await AuditChainService(db: db, clock: clock).recordPinFailure(
          actor: matchedStaff,
          contextLabel: 'bill.cancel#$billId',
        );
        throw AuthFailure(
          decision.denialReason ??
              'PIN belongs to ${matchedStaff.role.displayLabel}; Manager or Owner approval is required.',
        );
      }
      effectiveOverrideAudit ??= <String, Object?>{
        'approverStaffId': matchedStaff.id,
        'approverName': matchedStaff.name,
        'approverRole': matchedStaff.role.dbValue,
      };
    } else {
      final shopRepo = shopRepository ?? ShopRepository(db: db);
      final pinValid = await shopRepo.verifyPin(trimmedPin);
      if (!pinValid) {
        await AuditChainService(db: db, clock: clock).recordPinFailure(
          contextLabel: 'bill.cancel#$billId',
        );
        throw const AuthFailure('Incorrect shopkeeper PIN.');
      }
    }

    final cancelledAt = clock.nowIsoTimestamp();

    return db.transaction<CancellationSummary>(() async {
      final summary = await _loadBillDetailInContext(billId);
      if (summary == null) {
        throw StorageFailure('Bill #$billId was not found.');
      }
      if (summary.isCancelled) {
        throw ValidationFailure(
          'Bill ${summary.bill.billNo} has already been cancelled.',
        );
      }
      final existingReturns = await db
          .customSelect(
            'SELECT 1 FROM sales_returns WHERE original_bill_id = ? LIMIT 1;',
            variables: <Variable<Object>>[Variable.withInt(billId)],
          )
          .get();
      if (existingReturns.isNotEmpty) {
        throw ValidationFailure(
          'Cannot cancel ${summary.bill.billNo}: sales return credit note(s) already issued.',
        );
      }

      await (db.update(db.bills)..where(($BillsTable t) => t.id.equals(billId)))
          .write(const BillsCompanion(status: Value<String>('cancelled')));

      final restoredByProduct = <int, RestoredStockItem>{};
      final currentStockByProduct = <int, int>{};

      for (final item in summary.items) {
        if (!currentStockByProduct.containsKey(item.productId)) {
          final product = await (db.select(db.products)
                ..where(($ProductsTable t) => t.id.equals(item.productId)))
              .getSingleOrNull();
          if (product != null) {
            currentStockByProduct[item.productId] = product.stockQty;
          }
        }

        if (currentStockByProduct.containsKey(item.productId)) {
          currentStockByProduct[item.productId] =
              currentStockByProduct[item.productId]! + item.qty;
        }

        await db.into(db.stockMovements).insert(
              StockMovementsCompanion.insert(
                productId: item.productId,
                qtyChange: item.qty,
                reason: 'cancel',
                billId: Value<int?>(billId),
                createdAt: cancelledAt,
              ),
            );

        if (item.labelId != null) {
          await (db.update(db.labels)
                ..where(($LabelsTable t) => t.id.equals(item.labelId!)))
              .write(const LabelsCompanion(soldBillId: Value<int?>(null)));
        }

        final existing = restoredByProduct[item.productId];
        final unit = summary.unitFor(item);
        restoredByProduct[item.productId] = existing == null
            ? RestoredStockItem(
                productId: item.productId,
                name: item.nameSnapshot,
                qty: item.qty,
                unit: unit,
              )
            : RestoredStockItem(
                productId: item.productId,
                name: existing.name,
                qty: existing.qty + item.qty,
                unit: existing.unit,
              );
      }

      for (final entry in currentStockByProduct.entries) {
        await (db.update(db.products)
              ..where(($ProductsTable t) => t.id.equals(entry.key)))
            .write(ProductsCompanion(stockQty: Value<int>(entry.value)));
      }

      await BatchRepository(db: db, clock: clock).reverseBillAllocationsInTx(
        billId: billId,
        billItems: summary.items,
        createdAt: cancelledAt,
      );

      var khataReversedPaise = 0;
      final positiveKhata = summary.khataEntry;
      if (positiveKhata != null && positiveKhata.amountPaise > 0) {
        khataReversedPaise = positiveKhata.amountPaise;
        await db.into(db.khataEntries).insert(
              KhataEntriesCompanion.insert(
                customerId: positiveKhata.customerId,
                billId: Value<int?>(billId),
                amountPaise: -khataReversedPaise,
                createdAt: cancelledAt,
                note: Value<String?>('Reversal on cancelled ${summary.bill.billNo}'),
              ),
            );
      }

      final loyaltyReversal = await LoyaltyRepository(
        db: db,
        clock: clock,
        eventLogRepository: _eventLog,
      ).reverseBillLoyaltyInTx(
        billId: billId,
        billNo: summary.bill.billNo,
        cancelledAtIso: cancelledAt,
      );

      final depositTableExists = await db
          .customSelect(
            "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = 'container_deposit_entries';",
          )
          .get();
      if (depositTableExists.isNotEmpty) {
        final issuedDeposits = await (db.select(db.containerDepositEntries)
              ..where(
                ($ContainerDepositEntriesTable t) =>
                    t.billId.equals(billId) &
                    t.eventType.equals(ContainerDepositEventType.issue.dbValue),
              ))
            .get();
        for (final dep in issuedDeposits) {
          await db.into(db.containerDepositEntries).insert(
                ContainerDepositEntriesCompanion.insert(
                  customerId: dep.customerId,
                  billId: Value<int?>(billId),
                  containerType: dep.containerType,
                  containerLabel: dep.containerLabel,
                  eventType: ContainerDepositEventType.returnRefund.dbValue,
                  signedQty: -dep.signedQty,
                  exchangeQty: const Value<int>(0),
                  unitDepositPaise: dep.unitDepositPaise,
                  signedLiabilityPaise: -dep.signedLiabilityPaise,
                  settlementMethod: Value<String>(dep.settlementMethod),
                  note: Value<String?>('Cancelled Bill ${summary.bill.billNo}'),
                  createdAt: cancelledAt,
                ),
              );
        }
      }

      final cancelPayload = <String, Object?>{
        'billId': billId,
        'billNo': summary.bill.billNo,
        'restoredItemCount': restoredByProduct.length,
        'khataReversedPaise': khataReversedPaise,
        if (loyaltyReversal.clawedBackPoints > 0)
          'loyaltyClawedBackPoints': loyaltyReversal.clawedBackPoints,
        if (loyaltyReversal.restoredPoints > 0)
          'loyaltyRestoredPoints': loyaltyReversal.restoredPoints,
        if (loyaltyReversal.restoredStoreCreditPaise > 0)
          'storeCreditRestoredPaise':
              loyaltyReversal.restoredStoreCreditPaise,
      };
      if (effectiveOverrideAudit != null) {
        cancelPayload.addAll(effectiveOverrideAudit);
      }

      await _eventLog.appendEvent(
        entityType: 'bill',
        entityId: billId,
        eventType: 'bill.cancelled',
        payload: cancelPayload,
      );

      await AuditChainService(db: db, clock: clock).recordBillVoidInTx(
        billId: billId,
        billNo: summary.bill.billNo,
        approverStaffId: effectiveOverrideAudit?['approverStaffId'] as int?,
        approverName: effectiveOverrideAudit?['approverName'] as String?,
        approverRole: effectiveOverrideAudit?['approverRole'] as String?,
        reason: effectiveOverrideAudit?['overrideReason'] as String?,
      );

      if (onBeforeCommit != null) {
        await onBeforeCommit(billId);
      }

      return CancellationSummary(
        billId: billId,
        billNo: summary.bill.billNo,
        restoredItems: restoredByProduct.values.toList(growable: false),
        cashRefundPaise: summary.cashPaise,
        upiRefundPaise: summary.upiPaise,
        khataReversedPaise: khataReversedPaise,
        loyaltyClawedBackPoints: loyaltyReversal.clawedBackPoints,
        loyaltyRestoredPoints: loyaltyReversal.restoredPoints,
        storeCreditRestoredPaise: loyaltyReversal.restoredStoreCreditPaise,
      );
    });
  }

  /// Watches live changes to a bill (`final` -> `cancelled`) by [billId].
  Stream<SavedBillSummary?> watchBillDetail(int billId) {
    final query = db.select(db.bills)
      ..where(($BillsTable t) => t.id.equals(billId));
    return query.watchSingleOrNull().asyncMap(
          (BillRow? row) =>
              row == null ? null : _loadBillDetailInContext(row.id),
        );
  }

  /// Loads immutable bill header, items, payments, and optional Khata/customer rows.
  Future<SavedBillSummary?> getBillDetail(int billId) =>
      _loadBillDetailInContext(billId);

  Future<SavedBillSummary?> _loadBillDetailInContext(int billId) async {
    final bill = await (db.select(db.bills)
          ..where(($BillsTable t) => t.id.equals(billId)))
        .getSingleOrNull();
    if (bill == null) return null;

    final items = await (db.select(db.billItems)
          ..where(($BillItemsTable t) => t.billId.equals(billId))
          ..orderBy(<OrderingTerm Function($BillItemsTable)>[
            ($BillItemsTable t) => OrderingTerm.asc(t.id),
          ]))
        .get();

    final productIds =
        items.map((BillItemRow i) => i.productId).toSet().toList();
    final unitByProductId = <int, ProductUnit>{};
    if (productIds.isNotEmpty) {
      final productRows = await (db.select(db.products)
            ..where(($ProductsTable t) => t.id.isIn(productIds)))
          .get();
      for (final row in productRows) {
        unitByProductId[row.id] = ProductUnit.fromDbValue(row.unit);
      }
    }

    final payments = await (db.select(db.payments)
          ..where(($PaymentsTable t) => t.billId.equals(billId))
          ..orderBy(<OrderingTerm Function($PaymentsTable)>[
            ($PaymentsTable t) => OrderingTerm.asc(t.id),
          ]))
        .get();

    final khataEntry = await (db.select(db.khataEntries)
          ..where(
            ($KhataEntriesTable t) =>
                t.billId.equals(billId) & t.amountPaise.isBiggerThanValue(0),
          ))
        .getSingleOrNull();

    CustomerRow? customer;
    if (bill.customerId != null) {
      customer = await (db.select(db.customers)
            ..where(($CustomersTable t) => t.id.equals(bill.customerId!)))
          .getSingleOrNull();
    }

    final loyaltyTotals =
        await LoyaltyRepository(db: db, clock: clock).loadBillLoyaltyTotals(billId);

    String? upiUtr;
    final upiPaymentIds = payments
        .where((PaymentRow p) => p.method == 'upi')
        .map((PaymentRow p) => p.id)
        .toList(growable: false);
    if (upiPaymentIds.isNotEmpty) {
      final hasUpiRefTable = await db
          .customSelect(
            "SELECT 1 FROM sqlite_master WHERE type = 'table' "
            "AND name = 'upi_payment_references';",
          )
          .get();
      if (hasUpiRefTable.isNotEmpty) {
        final refRow = await (db.select(db.upiPaymentReferences)
              ..where(
                ($UpiPaymentReferencesTable t) =>
                    t.paymentId.isIn(upiPaymentIds),
              )
              ..limit(1))
            .getSingleOrNull();
        upiUtr = refRow?.utrCode;
      }
    }

    return SavedBillSummary(
      bill: bill,
      items: items,
      payments: payments,
      unitByProductId: unitByProductId,
      khataEntry: khataEntry,
      customer: customer,
      loyaltyRedeemedPoints: loyaltyTotals.redeemedPoints,
      loyaltyRedeemedPaise: loyaltyTotals.redeemedPaise,
      storeCreditRedeemedPaise: loyaltyTotals.storeCreditRedeemedPaise,
      loyaltyEarnedPoints: loyaltyTotals.earnedPoints,
      upiUtr: upiUtr,
    );
  }
}
