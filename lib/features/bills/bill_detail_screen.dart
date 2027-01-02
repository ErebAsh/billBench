// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/app/router.dart';
import 'package:billbench/app/tokens.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/money/paise_formatter.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/bill_repository.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/data/repositories/staff_repository.dart';
import 'package:billbench/domain/auth/rbac_policy.dart';
import 'package:billbench/domain/pricing/round_off_calculator.dart';
import 'package:billbench/features/billing/widgets/manager_override_dialog.dart';
import 'package:billbench/features/bills/widgets/scan_bill_qr_sheet.dart';
import 'package:billbench/services/printing/bill_receipt_service.dart';
import 'package:billbench/services/printing/thermal_printer_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Immutable bill snapshot view, payment breakdown, and PIN-gated cancellation
/// screen (`F10`, `T10`, `T11`, `Wireframe §10`).
class BillDetailScreen extends ConsumerWidget {
  const BillDetailScreen({
    required this.billId,
    this.onScanBillQr,
    this.onShareBill,
    this.onPrintBill,
    super.key,
  });

  final int? billId;
  final VoidCallback? onScanBillQr;
  final VoidCallback? onShareBill;
  final VoidCallback? onPrintBill;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final targetId = billId;
    if (targetId == null || targetId <= 0) {
      return const _BillScaffold(
        title: 'Bill Detail',
        body: Center(child: Text('Bill reference is missing.')),
      );
    }

    final detailAsync = ref.watch(billDetailProvider(targetId));
    final summary = detailAsync.asData?.value;
    final title =
        summary != null ? 'Bill #${summary.bill.billNo}' : 'Bill #$targetId';

    if (detailAsync.isLoading && summary == null) {
      return _BillScaffold(
        title: title,
        body: const Center(
          child: CircularProgressIndicator(color: AppColors.primary),
        ),
      );
    }

    if (summary == null) {
      return _BillScaffold(
        title: title,
        body: const Center(
          child: Text('Bill not found in local records.'),
        ),
      );
    }

    final shop = ref.watch(shopProfileProvider).asData?.value;

    return _BillScaffold(
      title: title,
      bottomBar: summary.isCancelled
          ? null
          : OutlinedButton.icon(
              key: const ValueKey<String>('bill_cancel_btn'),
              onPressed: () => unawaited(
                _promptAndCancelBill(context, ref, summary),
              ),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(double.infinity, 52),
                backgroundColor: AppColors.dangerSoft,
                foregroundColor: AppColors.danger,
                side: const BorderSide(color: AppColors.dangerBorder),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                ),
                textStyle: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 14.5,
                ),
              ),
              icon: const Icon(Icons.cancel_outlined, size: 20),
              label: const Text('Cancel Bill (PIN Required)'),
            ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          AppTokens.screenMargin,
          AppTokens.spaceSm,
          AppTokens.screenMargin,
          AppTokens.spaceXl,
        ),
        children: [
          // Authentic digital receipt card.
          _DigitalReceiptCard(summary: summary),
          const SizedBox(height: AppTokens.spaceMd + 2),
          // Ergonomic quick action strip (4-column grid when Return visible).
          Row(
            children: [
              Expanded(
                child: _ReceiptActionTile(
                  key: const ValueKey<String>('bill_scan_qr_btn'),
                  icon: Icons.qr_code_2_rounded,
                  label: 'Bill QR',
                  onTap: onScanBillQr ??
                      () => unawaited(
                            showScanBillQrSheet(
                              context,
                              summary: summary,
                              shop: shop,
                            ),
                          ),
                ),
              ),
              const SizedBox(width: AppTokens.spaceSm),
              Expanded(
                child: _ReceiptActionTile(
                  key: const ValueKey<String>('bill_share_btn'),
                  icon: Icons.share_outlined,
                  label: 'Share',
                  onTap: onShareBill ??
                      () => unawaited(
                            _openShareSheet(context, ref, summary, shop),
                          ),
                ),
              ),
              const SizedBox(width: AppTokens.spaceSm),
              Expanded(
                child: _ReceiptActionTile(
                  key: const ValueKey<String>('bill_print_btn'),
                  icon: Icons.print_outlined,
                  label: 'Print',
                  onTap: onPrintBill ??
                      () => unawaited(
                            _printBillReceipt(context, ref, summary, shop),
                          ),
                ),
              ),
              if (!summary.isCancelled) ...[
                const SizedBox(width: AppTokens.spaceSm),
                Expanded(
                  child: _ReceiptActionTile(
                    key: const ValueKey<String>('bill_return_btn'),
                    icon: Icons.assignment_return_outlined,
                    label: 'Return',
                    onTap: () => unawaited(
                      AppRouter.goToSalesReturn(
                        context,
                        args: SalesReturnArgs(billId: summary.bill.id),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _openShareSheet(
    BuildContext context,
    WidgetRef ref,
    SavedBillSummary summary,
    ShopProfile? shop,
  ) async {
    final activeShop = shop ?? await ref.read(shopRepositoryProvider).getShop();
    if (!context.mounted) return;
    final shopName = activeShop?.name ?? 'BillBench Shop';

    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppTokens.spaceXl),
        ),
      ),
      builder: (BuildContext sheetContext) {
        return SafeArea(
          key: const ValueKey<String>('bill_share_options_sheet'),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              AppTokens.screenMargin,
              AppTokens.spaceSm + 2,
              AppTokens.screenMargin,
              AppTokens.screenMargin,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 44,
                    height: 4,
                    decoration: BoxDecoration(
                      color: AppColors.border,
                      borderRadius: BorderRadius.circular(AppTokens.radiusPill),
                    ),
                  ),
                ),
                const SizedBox(height: AppTokens.spaceLg),
                Text(
                  'Share Bill #${summary.bill.billNo}',
                  style: Theme.of(sheetContext).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                        fontSize: 19,
                        color: AppColors.primary,
                      ),
                ),
                const SizedBox(height: AppTokens.spaceMd),
                ElevatedButton.icon(
                  key: const ValueKey<String>('bill_share_pdf_btn'),
                  onPressed: () => Navigator.of(sheetContext).pop('pdf'),
                  style: ElevatedButton.styleFrom(
                    minimumSize: const Size(double.infinity, 52),
                    elevation: 0,
                    backgroundColor: AppColors.primary,
                    foregroundColor: AppColors.textOnAccent,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                    ),
                    textStyle: const TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 15,
                    ),
                  ),
                  icon: const Icon(Icons.picture_as_pdf_outlined, size: 20),
                  label: const Text('Share as PDF'),
                ),
                const SizedBox(height: AppTokens.spaceSm + 2),
                OutlinedButton.icon(
                  key: const ValueKey<String>('bill_share_text_btn'),
                  onPressed: () => Navigator.of(sheetContext).pop('text'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(double.infinity, 52),
                    foregroundColor: AppColors.primary,
                    side: const BorderSide(color: AppColors.border),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                    ),
                    textStyle: const TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 15,
                    ),
                  ),
                  icon: const Icon(Icons.text_snippet_outlined, size: 20),
                  label: const Text('Share as Formatted Text'),
                ),
              ],
            ),
          ),
        );
      },
    );

    if (!context.mounted || choice == null) return;

    try {
      if (choice == 'text') {
        final formatted = BillReceiptFormatter.formatPlainText(
          summary,
          shopName: shopName,
          shopPhone: activeShop?.phone,
          shopAddress: activeShop?.address,
        );
        await ref.read(billTextShareProvider)(
          formatted,
          subject: 'Bill #${summary.bill.billNo} — $shopName',
        );
      } else {
        final pdfBytes =
            await ref.read(billReceiptPdfServiceProvider).buildReceiptPdf(
                  summary,
                  shopName: shopName,
                  shopPhone: activeShop?.phone,
                  shopAddress: activeShop?.address,
                );
        await ref.read(billPdfShareProvider)(
          pdfBytes,
          'bill_${summary.bill.billNo}.pdf',
        );
      }
    } on AppFailure catch (error) {
      if (!context.mounted) return;
      _showSnack(context, error.message);
    } on MissingPluginException {
      if (!context.mounted) return;
      _showSnack(context, 'Sharing is unavailable on this platform.');
    }
  }

  Future<void> _printBillReceipt(
    BuildContext context,
    WidgetRef ref,
    SavedBillSummary summary,
    ShopProfile? shop,
  ) async {
    final activeShop = shop ?? await ref.read(shopRepositoryProvider).getShop();
    final shopName = activeShop?.name ?? 'BillBench Shop';
    final payload = BillReceiptFormatter.toPrintPayload(
      summary,
      shopName: shopName,
    );

    try {
      final result =
          await ref.read(labelPrinterServiceProvider).printReceipt(payload);
      if (!context.mounted) return;
      _showSnack(
        context,
        result.usedPdfFallback
            ? (result.fallbackReason ??
                'Bluetooth printer unavailable; opened PDF receipt.')
            : 'Printed Bill #${summary.bill.billNo} to thermal printer.',
        key: const ValueKey<String>('bill_print_feedback_snack'),
      );
    } on AppFailure catch (error) {
      if (!context.mounted) return;
      _showSnack(context, error.message);
    } on MissingPluginException {
      if (!context.mounted) return;
      _showSnack(context, 'Printing service is unavailable on this device.');
    }
  }

  void _showSnack(BuildContext context, String message, {Key? key}) {
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(key: key, content: Text(message)));
  }

  Future<void> _promptAndCancelBill(
    BuildContext context,
    WidgetRef ref,
    SavedBillSummary summary,
  ) async {
    final repo = ref.read(billRepositoryProvider);
    final actor = ref.read(effectiveStaffActorProvider);
    final rbac = RbacPolicy.canPerform(actor, StaffAction.voidBill);
    if (!rbac.allowed) {
      if (!rbac.requiresManagerOverride) {
        await showDialog<void>(
          context: context,
          builder: (BuildContext dialogContext) {
            return AlertDialog(
              key: const ValueKey<String>('bill_void_rbac_denied_dialog'),
              backgroundColor: AppColors.surface,
              surfaceTintColor: Colors.transparent,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
              ),
              title: const Text(
                'Role Permission Required',
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  color: AppColors.primary,
                ),
              ),
              content: Text(
                rbac.denialReason ??
                    'Your current role cannot cancel finalized bills.',
              ),
              actions: <Widget>[
                TextButton(
                  style: TextButton.styleFrom(
                    minimumSize: const Size(
                      AppTokens.minTouchTarget,
                      AppTokens.minTouchTarget,
                    ),
                  ),
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  child: const Text('OK'),
                ),
              ],
            );
          },
        );
        return;
      }

      final approval = await showManagerOverrideDialog(
        context,
        request: ManagerOverrideRequest(
          action: ManagerOverrideAction.voidBill,
          requestedBy: actor,
          billNo: summary.bill.billNo,
        ),
      );
      if (!context.mounted || approval == null) return;

      try {
        final result = await repo.cancelBill(
          billId: summary.bill.id,
          pin: approval.verifiedPin,
          overrideAuditPayload: approval.toAuditPayload(),
        );
        if (!context.mounted) return;
        await showDialog<void>(
          context: context,
          builder: (BuildContext _) => _CancelBillSummaryDialog(summary: result),
        );
      } on AppFailure catch (error) {
        if (!context.mounted) return;
        _showSnack(context, error.message);
      }
      return;
    }

    final result = await showDialog<CancellationSummary>(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext _) => _CancelBillPinDialog(
        billId: summary.bill.id,
        billNo: summary.bill.billNo,
        billRepository: repo,
      ),
    );

    if (!context.mounted || result == null) return;

    await showDialog<void>(
      context: context,
      builder: (BuildContext _) => _CancelBillSummaryDialog(summary: result),
    );
  }
}

class _BillScaffold extends StatelessWidget {
  const _BillScaffold({
    required this.title,
    required this.body,
    this.bottomBar,
  });

  final String title;
  final Widget body;
  final Widget? bottomBar;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.background,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: IconButton(
          onPressed: () => Navigator.of(context).maybePop(),
          tooltip: 'Back',
          constraints: const BoxConstraints(
            minWidth: AppTokens.minTouchTarget,
            minHeight: AppTokens.minTouchTarget,
          ),
          icon: const Icon(Icons.arrow_back_rounded, color: AppColors.primary),
        ),
        title: Text(
          title,
          style: Theme.of(context).textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w700,
                color: AppColors.primary,
              ),
        ),
      ),
      body: body,
      bottomNavigationBar: bottomBar == null
          ? null
          : SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppTokens.screenMargin,
                  AppTokens.spaceSm,
                  AppTokens.screenMargin,
                  AppTokens.screenMargin,
                ),
                child: bottomBar,
              ),
            ),
    );
  }
}

class _DigitalReceiptCard extends StatelessWidget {
  const _DigitalReceiptCard({required this.summary});

  final SavedBillSummary summary;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final cancelled = summary.isCancelled;
    final bill = summary.bill;
    final timestampLabel = _formatTimestamp(bill.createdAt);
    final hasTenders = summary.cashPaise > 0 ||
        summary.upiPaise > 0 ||
        summary.khataPaise > 0 ||
        summary.loyaltyRedeemedPaise > 0 ||
        summary.storeCreditRedeemedPaise > 0;

    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: cancelled ? AppColors.dangerBorder : AppColors.borderSubtle,
        ),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: AppColors.primary.withValues(alpha: 0.04),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Receipt header band.
          Container(
            padding: const EdgeInsets.all(AppTokens.spaceLg),
            color: cancelled ? AppColors.dangerSoft : const Color(0xFFF3F6EE),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: cancelled
                            ? AppColors.danger.withValues(alpha: 0.12)
                            : AppColors.cream,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(
                        cancelled
                            ? Icons.cancel_outlined
                            : Icons.receipt_long_rounded,
                        color: cancelled ? AppColors.danger : AppColors.primary,
                        size: 21,
                      ),
                    ),
                    const SizedBox(width: AppTokens.spaceMd),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            bill.billNo,
                            key: const ValueKey<String>('bill_detail_number'),
                            style: textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.w800,
                              fontSize: 19,
                              color: cancelled
                                  ? AppColors.danger
                                  : AppColors.primary,
                            ),
                          ),
                          Text(
                            timestampLabel,
                            style: textTheme.bodySmall?.copyWith(
                              color: AppColors.textSecondary,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      key: const ValueKey<String>('bill_detail_status_badge'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: cancelled
                            ? AppColors.surface
                            : AppColors.primary,
                        borderRadius:
                            BorderRadius.circular(AppTokens.radiusPill),
                        border: Border.all(
                          color: cancelled
                              ? AppColors.dangerBorder
                              : AppColors.primary,
                        ),
                      ),
                      child: Text(
                        cancelled ? 'CANCELLED' : 'FINAL',
                        style: textTheme.labelSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                          color: cancelled
                              ? AppColors.danger
                              : AppColors.textOnAccent,
                          letterSpacing: 0.4,
                        ),
                      ),
                    ),
                  ],
                ),
                if (summary.customer != null) ...[
                  const SizedBox(height: AppTokens.spaceSm + 2),
                  Row(
                    children: [
                      const Icon(
                        Icons.person_outline_rounded,
                        size: 16,
                        color: AppColors.secondary,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Customer: ${summary.customer!.name}',
                          key: const ValueKey<String>(
                            'bill_detail_customer_name',
                          ),
                          style: textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                            fontSize: 13.5,
                            color: AppColors.primary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          // Itemized section.
          Padding(
            padding: const EdgeInsets.all(AppTokens.spaceLg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'ITEMS (${summary.items.length})',
                  style: textTheme.labelSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: AppColors.textSecondary,
                    letterSpacing: 0.7,
                  ),
                ),
                const SizedBox(height: AppTokens.spaceSm + 2),
                for (var i = 0; i < summary.items.length; i++) ...[
                  if (i > 0)
                    const Divider(
                      height: AppTokens.spaceMd + 4,
                      color: AppColors.borderSubtle,
                    ),
                  _BillItemTile(
                    item: summary.items[i],
                    unit: summary.unitFor(summary.items[i]),
                  ),
                ],
              ],
            ),
          ),
          // Receipt tear dashed divider.
          const _DashedReceiptDivider(),
          // Totals & payment section.
          Padding(
            padding: const EdgeInsets.all(AppTokens.spaceLg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _SummaryRow(
                  label: 'Subtotal',
                  value: PaiseFormatter.format(bill.subtotalPaise),
                ),
                if (bill.discountPaise > 0) ...[
                  const SizedBox(height: AppTokens.spaceXs + 2),
                  _SummaryRow(
                    label: 'Discount',
                    value: '-${PaiseFormatter.format(bill.discountPaise)}',
                    valueColor: AppColors.success,
                  ),
                ],
                if (bill.miscChargesPaise > 0) ...[
                  const SizedBox(height: AppTokens.spaceXs + 2),
                  _SummaryRow(
                    label: bill.miscChargeLabel ?? 'Carry Bag / Misc',
                    value: PaiseFormatter.format(bill.miscChargesPaise),
                  ),
                ],
                if (bill.roundOffPaise != 0) ...[
                  const SizedBox(height: AppTokens.spaceXs + 2),
                  _SummaryRow(
                    label: 'Round-Off',
                    value:
                        RoundOffCalculator.formatSignedPaise(bill.roundOffPaise),
                  ),
                ],
                const SizedBox(height: AppTokens.spaceMd),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppTokens.spaceMd,
                    vertical: AppTokens.spaceMd,
                  ),
                  decoration: BoxDecoration(
                    color: cancelled
                        ? AppColors.surfaceMuted
                        : const Color(0xFFEAF1DF),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: cancelled
                          ? AppColors.borderSubtle
                          : AppColors.primaryBorder,
                    ),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          'TOTAL',
                          style: textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                            color: cancelled
                                ? AppColors.textSecondary
                                : AppColors.primary,
                            letterSpacing: 0.4,
                          ),
                        ),
                      ),
                      Text(
                        PaiseFormatter.format(bill.totalPaise),
                        key: const ValueKey<String>('bill_detail_total_text'),
                        style: textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                          fontSize: 22,
                          color: cancelled
                              ? AppColors.textSecondary
                              : AppColors.primary,
                          fontFeatures: const <FontFeature>[
                            FontFeature.tabularFigures(),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                if (hasTenders) ...[
                  const SizedBox(height: AppTokens.spaceSm + 2),
                  Row(
                    children: [
                      const Icon(
                        Icons.payments_outlined,
                        size: 16,
                        color: AppColors.secondary,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          BillReceiptFormatter.tenderSummary(summary),
                          key: const ValueKey<String>(
                            'bill_detail_paid_breakdown',
                          ),
                          style: textTheme.bodyMedium?.copyWith(
                            color: AppColors.bodyText,
                            fontWeight: FontWeight.w600,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
                if (summary.loyaltyEarnedPoints > 0) ...[
                  const SizedBox(height: AppTokens.spaceSm),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.successSoft,
                      borderRadius: BorderRadius.circular(AppTokens.radiusPill),
                    ),
                    child: Text(
                      'Loyalty Points Earned: +${summary.loyaltyEarnedPoints} pts',
                      key: const ValueKey<String>(
                        'bill_detail_loyalty_earned_text',
                      ),
                      style: textTheme.bodySmall?.copyWith(
                        color: AppColors.success,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _formatTimestamp(String raw) {
    final parsed = DateTime.tryParse(raw)?.toLocal();
    if (parsed == null) return raw;
    final day = parsed.day.toString().padLeft(2, '0');
    final month = parsed.month.toString().padLeft(2, '0');
    final year = parsed.year;
    final hour = parsed.hour.toString().padLeft(2, '0');
    final min = parsed.minute.toString().padLeft(2, '0');
    return '$day-$month-$year • $hour:$min';
  }
}

class _DashedReceiptDivider extends StatelessWidget {
  const _DashedReceiptDivider();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppTokens.spaceLg),
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          final count = (constraints.maxWidth / 10).floor();
          return Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: List<Widget>.generate(
              count,
              (_) => Container(
                width: 5,
                height: 1.4,
                color: AppColors.border.withValues(alpha: 0.7),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _ReceiptActionTile extends StatelessWidget {
  const _ReceiptActionTile({
    required this.icon,
    required this.label,
    required this.onTap,
    super.key,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: AppColors.borderSubtle),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 68),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppTokens.spaceXs,
              vertical: AppTokens.spaceSm + 2,
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 22, color: AppColors.primary),
                const SizedBox(height: 5),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        fontSize: 12,
                        color: AppColors.primary,
                      ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _BillItemTile extends StatelessWidget {
  const _BillItemTile({
    required this.item,
    required this.unit,
  });

  final BillItemRow item;
  final ProductUnit unit;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                item.nameSnapshot,
                style: textTheme.bodyLarge?.copyWith(
                  fontWeight: FontWeight.w600,
                  fontSize: 14.5,
                  color: AppColors.primary,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                '${QuantityFormatter.format(item.qty, unit)} × ${PaiseFormatter.format(item.unitPricePaise)}${unit.rateSuffix}',
                style: textTheme.bodySmall?.copyWith(
                  color: AppColors.textSecondary,
                  fontSize: 12,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: AppTokens.spaceSm),
        Text(
          PaiseFormatter.format(item.lineTotalPaise),
          style: textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w700,
            fontSize: 14.5,
            color: AppColors.primary,
            fontFeatures: const <FontFeature>[
              FontFeature.tabularFigures(),
            ],
          ),
        ),
      ],
    );
  }
}

class _SummaryRow extends StatelessWidget {
  const _SummaryRow({
    required this.label,
    required this.value,
    this.valueColor,
  });

  final String label;
  final String value;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: textTheme.bodyMedium?.copyWith(
              color: AppColors.textSecondary,
              fontSize: 13.5,
            ),
          ),
        ),
        Text(
          value,
          style: textTheme.bodyLarge?.copyWith(
            fontWeight: FontWeight.w600,
            fontSize: 14,
            color: valueColor ?? AppColors.bodyText,
            fontFeatures: const <FontFeature>[
              FontFeature.tabularFigures(),
            ],
          ),
        ),
      ],
    );
  }
}

class _CancelBillPinDialog extends StatefulWidget {
  const _CancelBillPinDialog({
    required this.billId,
    required this.billNo,
    required this.billRepository,
  });

  final int billId;
  final String billNo;
  final BillRepository billRepository;

  @override
  State<_CancelBillPinDialog> createState() => _CancelBillPinDialogState();
}

class _CancelBillPinDialogState extends State<_CancelBillPinDialog> {
  final TextEditingController _pinController = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _pinController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final pin = _pinController.text.trim();
    if (pin.length < 4) {
      setState(() {
        _error = 'Enter your 4–6 digit shopkeeper PIN.';
      });
      return;
    }

    setState(() {
      _busy = true;
      _error = null;
    });

    try {
      final summary = await widget.billRepository.cancelBill(
        billId: widget.billId,
        pin: pin,
      );
      if (!mounted) return;
      Navigator.of(context).pop(summary);
    } on AppFailure catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = error.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      key: const ValueKey<String>('bill_cancel_pin_dialog'),
      backgroundColor: AppColors.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Text(
        'Cancel ${widget.billNo}?',
        style: const TextStyle(
          fontWeight: FontWeight.w800,
          color: AppColors.primary,
        ),
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Cancelling restores stock, clears SL locks, and reverses any Khata credit.',
            ),
            const SizedBox(height: AppTokens.spaceMd),
            TextField(
              key: const ValueKey<String>('bill_cancel_pin_input'),
              controller: _pinController,
              autofocus: true,
              obscureText: true,
              keyboardType: TextInputType.number,
              inputFormatters: <TextInputFormatter>[
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(6),
              ],
              decoration: InputDecoration(
                labelText: 'Shopkeeper PIN',
                errorText: _error,
              ),
              onSubmitted: (_) => unawaited(_submit()),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: const Text('Keep Bill'),
        ),
        TextButton(
          key: const ValueKey<String>('bill_cancel_confirm_btn'),
          onPressed: _busy ? null : () => unawaited(_submit()),
          child: _busy
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text(
                  'Confirm Cancel',
                  style: TextStyle(color: AppColors.danger),
                ),
        ),
      ],
    );
  }
}

class _CancelBillSummaryDialog extends StatelessWidget {
  const _CancelBillSummaryDialog({required this.summary});

  final CancellationSummary summary;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final stockSummary = summary.restoredItems
        .map(
          (RestoredStockItem item) =>
              '+${QuantityFormatter.format(item.qty, item.unit)} ${item.name}',
        )
        .join(', ');
    final refundParts = <String>[
      if (summary.cashRefundPaise > 0)
        'Cash ${PaiseFormatter.format(summary.cashRefundPaise)}',
      if (summary.upiRefundPaise > 0)
        'UPI ${PaiseFormatter.format(summary.upiRefundPaise)}',
    ];

    return AlertDialog(
      key: const ValueKey<String>('bill_cancel_summary_dialog'),
      backgroundColor: AppColors.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Text(
        'Bill #${summary.billNo} cancelled.',
        style: const TextStyle(
          fontWeight: FontWeight.w800,
          color: AppColors.primary,
        ),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (stockSummary.isNotEmpty) ...[
            Text(
              '• Stock restored: $stockSummary',
              style: textTheme.bodyMedium,
            ),
            const SizedBox(height: AppTokens.spaceXs),
          ],
          if (summary.khataReversedPaise > 0) ...[
            Text(
              '• Khata reversed: -${PaiseFormatter.format(summary.khataReversedPaise)}',
              style: textTheme.bodyMedium,
            ),
            const SizedBox(height: AppTokens.spaceXs),
          ],
          Text(
            refundParts.isEmpty
                ? '• Refund to customer: ₹0.00 (no cash/UPI paid)'
                : '• Refund to customer: ${refundParts.join(' + ')}',
            style: textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
          ),
        ],
      ),
      actions: [
        TextButton(
          key: const ValueKey<String>('bill_cancel_done_btn'),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Done'),
        ),
      ],
    );
  }
}
