// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/app/app_shell.dart';
import 'package:billbench/app/router.dart';
import 'package:billbench/app/tokens.dart';
import 'package:billbench/app/widgets/counter_button.dart';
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
      return const AppShell(
        title: 'Bill Detail',
        body: Center(child: Text('Bill reference is missing.')),
      );
    }

    final detailAsync = ref.watch(billDetailProvider(targetId));
    final summary = detailAsync.asData?.value;
    final title =
        summary != null ? 'Bill #${summary.bill.billNo}' : 'Bill #$targetId';

    if (detailAsync.isLoading && summary == null) {
      return AppShell(
        title: title,
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    if (summary == null) {
      return AppShell(
        title: title,
        body: const Center(
          child: Text('Bill not found in local records.'),
        ),
      );
    }

    final textTheme = Theme.of(context).textTheme;
    final shop = ref.watch(shopProfileProvider).asData?.value;

    return AppShell(
      title: title,
      useScreenPadding: false,
      bottomCta: summary.isCancelled
          ? null
          : CounterButton(
              key: const ValueKey<String>('bill_cancel_btn'),
              label: 'Cancel Bill (PIN Required)',
              icon: Icons.cancel_outlined,
              variant: CounterButtonVariant.danger,
              onPressed: () => unawaited(
                _promptAndCancelBill(context, ref, summary),
              ),
            ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          AppTokens.screenMargin,
          AppTokens.spaceSm,
          AppTokens.screenMargin,
          AppTokens.spaceXl,
        ),
        children: [
          _BillHeaderCard(summary: summary),
          const SizedBox(height: AppTokens.cardGap),
          Container(
            padding: const EdgeInsets.all(AppTokens.spaceLg),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(AppTokens.radiusLg),
              border: Border.all(
                color: AppColors.borderSubtle,
                width: AppTokens.borderWidth,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Items (${summary.items.length})',
                  style: textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: AppTokens.spaceSm),
                for (var i = 0; i < summary.items.length; i++) ...[
                  if (i > 0)
                    const Divider(height: AppTokens.spaceMd, color: AppColors.borderSubtle),
                  _BillItemTile(
                    item: summary.items[i],
                    unit: summary.unitFor(summary.items[i]),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: AppTokens.cardGap),
          _TotalsAndPaymentCard(summary: summary),
          const SizedBox(height: AppTokens.cardGap),
          Wrap(
            spacing: AppTokens.spaceSm,
            runSpacing: AppTokens.spaceSm,
            children: [
              CounterButton(
                key: const ValueKey<String>('bill_scan_qr_btn'),
                label: 'Scan Bill QR',
                icon: Icons.qr_code_2,
                variant: CounterButtonVariant.secondary,
                onPressed: onScanBillQr ??
                    () => unawaited(
                          showScanBillQrSheet(
                            context,
                            summary: summary,
                            shop: shop,
                          ),
                        ),
              ),
              CounterButton(
                key: const ValueKey<String>('bill_share_btn'),
                label: 'Share',
                icon: Icons.share_outlined,
                variant: CounterButtonVariant.secondary,
                onPressed: onShareBill ??
                    () => unawaited(
                          _openShareSheet(context, ref, summary, shop),
                        ),
              ),
              CounterButton(
                key: const ValueKey<String>('bill_print_btn'),
                label: 'Print',
                icon: Icons.print_outlined,
                variant: CounterButtonVariant.secondary,
                onPressed: onPrintBill ??
                    () => unawaited(
                          _printBillReceipt(context, ref, summary, shop),
                        ),
              ),
              if (!summary.isCancelled)
                CounterButton(
                  key: const ValueKey<String>('bill_return_btn'),
                  label: 'Return Items',
                  icon: Icons.assignment_return_outlined,
                  variant: CounterButtonVariant.secondary,
                  onPressed: () => unawaited(
                    AppRouter.goToSalesReturn(
                      context,
                      args: SalesReturnArgs(billId: summary.bill.id),
                    ),
                  ),
                ),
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
      builder: (BuildContext sheetContext) {
        return SafeArea(
          key: const ValueKey<String>('bill_share_options_sheet'),
          child: Padding(
            padding: const EdgeInsets.all(AppTokens.screenMargin),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Share Bill #${summary.bill.billNo}',
                  style: Theme.of(sheetContext).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                ),
                const SizedBox(height: AppTokens.spaceMd),
                CounterButton.primaryCta(
                  key: const ValueKey<String>('bill_share_pdf_btn'),
                  label: 'Share as PDF',
                  icon: Icons.picture_as_pdf_outlined,
                  onPressed: () => Navigator.of(sheetContext).pop('pdf'),
                ),
                const SizedBox(height: AppTokens.spaceSm),
                CounterButton(
                  key: const ValueKey<String>('bill_share_text_btn'),
                  label: 'Share as Formatted Text',
                  icon: Icons.text_snippet_outlined,
                  variant: CounterButtonVariant.secondary,
                  onPressed: () => Navigator.of(sheetContext).pop('text'),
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
              title: const Text('Role Permission Required'),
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

class _BillHeaderCard extends StatelessWidget {
  const _BillHeaderCard({required this.summary});

  final SavedBillSummary summary;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final cancelled = summary.isCancelled;
    final timestampLabel = _formatTimestamp(summary.bill.createdAt);

    return Container(
      padding: const EdgeInsets.all(AppTokens.spaceMd),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        border: Border.all(
          color: cancelled ? AppColors.dangerBorder : AppColors.borderSubtle,
          width: AppTokens.borderWidth,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  summary.bill.billNo,
                  key: const ValueKey<String>('bill_detail_number'),
                  style: textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w800,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
              Container(
                key: const ValueKey<String>('bill_detail_status_badge'),
                padding: const EdgeInsets.symmetric(
                  horizontal: AppTokens.spaceSm,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: cancelled ? AppColors.dangerSoft : AppColors.primarySoft,
                  borderRadius: BorderRadius.circular(AppTokens.radiusSm),
                  border: Border.all(
                    color:
                        cancelled ? AppColors.dangerBorder : AppColors.primaryBorder,
                  ),
                ),
                child: Text(
                  cancelled ? 'CANCELLED' : 'FINAL',
                  style: textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                    color: cancelled ? AppColors.danger : AppColors.primary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppTokens.spaceXs),
          Text(
            timestampLabel,
            style: textTheme.bodySmall?.copyWith(
              color: AppColors.textSecondary,
            ),
          ),
          if (summary.customer != null) ...[
            const SizedBox(height: AppTokens.spaceXs),
            Text(
              'Customer: ${summary.customer!.name}',
              key: const ValueKey<String>('bill_detail_customer_name'),
              style: textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
              ),
            ),
          ],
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
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                '${QuantityFormatter.format(item.qty, unit)} • Rate ${PaiseFormatter.format(item.unitPricePaise)}${unit.rateSuffix}',
                style: textTheme.bodySmall?.copyWith(
                  color: AppColors.textSecondary,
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
            color: AppColors.textPrimary,
          ),
        ),
      ],
    );
  }
}

class _TotalsAndPaymentCard extends StatelessWidget {
  const _TotalsAndPaymentCard({required this.summary});

  final SavedBillSummary summary;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final bill = summary.bill;

    final hasTenders = summary.cashPaise > 0 ||
        summary.upiPaise > 0 ||
        summary.khataPaise > 0 ||
        summary.loyaltyRedeemedPaise > 0 ||
        summary.storeCreditRedeemedPaise > 0;

    return Container(
      padding: const EdgeInsets.all(AppTokens.spaceMd),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        border: Border.all(
          color: AppColors.borderSubtle,
          width: AppTokens.borderWidth,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _SummaryRow(
            label: 'Subtotal',
            value: PaiseFormatter.format(bill.subtotalPaise),
          ),
          if (bill.discountPaise > 0) ...[
            const SizedBox(height: AppTokens.spaceXs),
            _SummaryRow(
              label: 'Discount',
              value: '-${PaiseFormatter.format(bill.discountPaise)}',
            ),
          ],
          if (bill.miscChargesPaise > 0) ...[
            const SizedBox(height: AppTokens.spaceXs),
            _SummaryRow(
              label: bill.miscChargeLabel ?? 'Carry Bag / Misc',
              value: PaiseFormatter.format(bill.miscChargesPaise),
            ),
          ],
          if (bill.roundOffPaise != 0) ...[
            const SizedBox(height: AppTokens.spaceXs),
            _SummaryRow(
              label: 'Round-Off',
              value: RoundOffCalculator.formatSignedPaise(bill.roundOffPaise),
            ),
          ],
          const SizedBox(height: AppTokens.spaceSm),
          const Divider(height: 1, color: AppColors.borderSubtle),
          const SizedBox(height: AppTokens.spaceSm),
          Row(
            children: [
              Expanded(
                child: Text(
                  'TOTAL',
                  style: textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Text(
                PaiseFormatter.format(bill.totalPaise),
                key: const ValueKey<String>('bill_detail_total_text'),
                style: textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w800,
                  color: summary.isCancelled
                      ? AppColors.textSecondary
                      : AppColors.primary,
                ),
              ),
            ],
          ),
          if (hasTenders) ...[
            const SizedBox(height: AppTokens.spaceSm),
            Text(
              BillReceiptFormatter.tenderSummary(summary),
              key: const ValueKey<String>('bill_detail_paid_breakdown'),
              style: textTheme.bodyMedium?.copyWith(
                color: AppColors.textSecondary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          if (summary.loyaltyEarnedPoints > 0) ...[
            const SizedBox(height: AppTokens.spaceXs),
            Text(
              'Loyalty Points Earned: +${summary.loyaltyEarnedPoints} pts',
              key: const ValueKey<String>('bill_detail_loyalty_earned_text'),
              style: textTheme.bodySmall?.copyWith(
                color: AppColors.success,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _SummaryRow extends StatelessWidget {
  const _SummaryRow({
    required this.label,
    required this.value,
  });

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: textTheme.bodyMedium?.copyWith(color: AppColors.textSecondary),
          ),
        ),
        Text(
          value,
          style: textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w600),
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
      title: Text('Cancel ${widget.billNo}?'),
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
      title: Text('Bill #${summary.billNo} cancelled.'),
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
