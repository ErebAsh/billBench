// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/app/router.dart';
import 'package:billbench/app/tokens.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/money/paise_formatter.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/database/tables/loyalty_tables.dart';
import 'package:billbench/data/repositories/customer_repository.dart';
import 'package:billbench/data/repositories/deposit_repository.dart';
import 'package:billbench/data/repositories/khata_repository.dart';
import 'package:billbench/data/repositories/loyalty_repository.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/domain/khata/reminder_formatter.dart';
import 'package:billbench/features/billing/widgets/upi_qr_dialog.dart';
import 'package:billbench/features/khata/container_deposits_sheet.dart';
import 'package:billbench/features/khata/widgets/customer_form_dialog.dart';
import 'package:billbench/features/khata/widgets/reminder_preview_sheet.dart';
import 'package:billbench/l10n/l10n.dart';
import 'package:billbench/services/pdf/khata_statement_pdf.dart';
import 'package:billbench/services/printer/monthly_khata_statement_pdf.dart';
import 'package:billbench/services/printing/a4_label_pdf_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

typedef KhataSlipSharer = Future<void> Function(String text, {String? subject});

/// Injectable OS share-sheet seam for itemized Khata statements (`U4`, `U6`),
/// overridden cleanly in widget tests.
final khataSlipShareProvider = Provider<KhataSlipSharer>((Ref ref) {
  return (String text, {String? subject}) => SharePlus.instance.share(
        ShareParams(
          text: text,
          subject: subject ?? 'Khata Statement',
        ),
      );
});

/// PIN-locked customer credit ledger showing itemized charges, Cash/UPI repayments,
/// shareable itemized reminders (`U4`, `U6`, `T18`), and settled PII removal (`F12`).
class CustomerLedgerScreen extends ConsumerWidget {
  const CustomerLedgerScreen({
    required this.customerId,
    super.key,
  });

  final int? customerId;

  String _initial(String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return '?';
    return trimmed[0].toUpperCase();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final targetId = customerId;
    if (targetId == null || targetId <= 0) {
      return const Scaffold(
        backgroundColor: AppColors.background,
        body: Center(child: Text('Customer reference is missing.')),
      );
    }

    final ledgerAsync = ref.watch(customerLedgerProvider(targetId));
    final ledger = ledgerAsync.asData?.value;
    final wallet = ref.watch(customerLoyaltyWalletProvider(targetId)).asData?.value;
    final riskProfile =
        ref.watch(customerRiskProfileProvider(targetId)).asData?.value;
    final depositSummary =
        ref.watch(customerDepositLedgerProvider(targetId)).asData?.value;
    final shop = ref.watch(shopProfileProvider).asData?.value;
    final title = ledger != null ? ledger.customer.name : 'Customer #$targetId';
    final textTheme = Theme.of(context).textTheme;

    if (ledgerAsync.isLoading && ledger == null) {
      return Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(
          backgroundColor: AppColors.background,
          elevation: 0,
          shape: const Border(),
          title: Text(title),
        ),
        body: const Center(
          child: CircularProgressIndicator(color: AppColors.primary),
        ),
      );
    }

    if (ledger == null) {
      return Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(
          backgroundColor: AppColors.background,
          elevation: 0,
          shape: const Border(),
          title: Text(title),
        ),
        body: const Center(child: Text('Customer not found.')),
      );
    }

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.background,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        shape: const Border(),
        titleSpacing: 0,
        title: Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w700,
            color: AppColors.primary,
            fontSize: 19,
          ),
        ),
        actions: <Widget>[
          IconButton(
            key: const ValueKey<String>('ledger_pin_toggle_btn'),
            tooltip: ledger.customer.isPinned
                ? 'Unpin from Checkout'
                : 'Pin to Checkout',
            constraints: const BoxConstraints(
              minWidth: AppTokens.minTouchTarget,
              minHeight: AppTokens.minTouchTarget,
            ),
            icon: Icon(
              ledger.customer.isPinned
                  ? Icons.push_pin_rounded
                  : Icons.push_pin_outlined,
              color: ledger.customer.isPinned
                  ? AppColors.primary
                  : AppColors.textSecondary,
            ),
            onPressed: () => unawaited(
              ref.read(customerRepositoryProvider).setPinned(
                    ledger.customer.id,
                    isPinned: !ledger.customer.isPinned,
                  ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(right: AppTokens.spaceSm),
            child: Center(
              child: Material(
                color: AppColors.surfaceMuted,
                borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                child: InkWell(
                  key: const ValueKey<String>('ledger_edit_customer_btn'),
                  borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                  onTap: () => unawaited(_editCustomer(context, ref, ledger)),
                  child: Container(
                    constraints: const BoxConstraints(
                      minHeight: 38,
                      minWidth: AppTokens.minTouchTarget,
                    ),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                      border: Border.all(color: AppColors.borderSubtle),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        const Icon(
                          Icons.edit_outlined,
                          size: 16,
                          color: AppColors.primary,
                        ),
                        const SizedBox(width: 5),
                        Text(
                          'Edit',
                          style: textTheme.labelLarge?.copyWith(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: AppColors.primary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: Container(
        decoration: const BoxDecoration(
          color: AppColors.surface,
          border: Border(
            top: BorderSide(color: AppColors.borderSubtle),
          ),
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.all(AppTokens.screenMargin),
            child: SizedBox(
              height: AppTokens.minTouchTarget + 2,
              child: FilledButton.icon(
                key: const ValueKey<String>('ledger_erase_pii_btn'),
                style: FilledButton.styleFrom(
                  backgroundColor: ledger.isSettled
                      ? AppColors.danger
                      : AppColors.surfaceMuted,
                  foregroundColor: ledger.isSettled
                      ? AppColors.textOnAccent
                      : AppColors.textSecondary,
                  disabledBackgroundColor: AppColors.surfaceMuted,
                  disabledForegroundColor: AppColors.textSecondary,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                  ),
                ),
                onPressed: ledger.isSettled
                    ? () => unawaited(
                          _confirmEraseCustomer(context, ref, ledger),
                        )
                    : null,
                icon: const Icon(Icons.delete_outline_rounded, size: 19),
                label: Text(
                  ledger.isSettled
                      ? 'Erase Customer Details'
                      : 'Settle Balance to Erase Details',
                  style: textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: ledger.isSettled
                        ? AppColors.textOnAccent
                        : AppColors.textSecondary,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            AppTokens.screenMargin,
            AppTokens.spaceSm,
            AppTokens.screenMargin,
            AppTokens.spaceXl,
          ),
          children: <Widget>[
            // Customer summary card.
            Container(
              padding: const EdgeInsets.all(AppTokens.spaceLg),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(AppTokens.radiusLg),
                border: Border.all(color: AppColors.borderSubtle),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Container(
                        width: 44,
                        height: 44,
                        alignment: Alignment.center,
                        decoration: const BoxDecoration(
                          shape: BoxShape.circle,
                          color: AppColors.cream,
                        ),
                        child: Text(
                          _initial(ledger.customer.name),
                          style: textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: AppColors.primary,
                          ),
                        ),
                      ),
                      const SizedBox(width: AppTokens.spaceMd),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              ledger.customer.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                                color: AppColors.primary,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Wrap(
                              spacing: AppTokens.spaceSm,
                              runSpacing: 2,
                              children: <Widget>[
                                if (ledger.customer.phone != null &&
                                    ledger.customer.phone!.trim().isNotEmpty)
                                  Text(
                                    ledger.customer.phone!,
                                    style: textTheme.bodySmall?.copyWith(
                                      color: AppColors.textSecondary,
                                    ),
                                  ),
                                Text(
                                  ledger.customer.creditLimitPaise == null
                                      ? 'No credit limit'
                                      : 'Limit: ${PaiseFormatter.format(ledger.customer.creditLimitPaise!)}',
                                  style: textTheme.bodySmall?.copyWith(
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppTokens.spaceMd),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppTokens.spaceMd,
                            vertical: AppTokens.spaceSm + 2,
                          ),
                          decoration: BoxDecoration(
                            color: ledger.isSettled
                                ? AppColors.successSoft
                                : AppColors.dangerSoft,
                            borderRadius:
                                BorderRadius.circular(AppTokens.radiusMd),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(
                                'Net Balance Due',
                                style: textTheme.bodySmall?.copyWith(
                                  color: AppColors.bodyText,
                                  fontWeight: FontWeight.w500,
                                  fontSize: 11.5,
                                ),
                              ),
                              const SizedBox(height: 2),
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                child: Text(
                                  PaiseFormatter.format(ledger.balancePaise),
                                  key: const ValueKey<String>(
                                    'ledger_balance_text',
                                  ),
                                  style: textTheme.headlineSmall?.copyWith(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 22,
                                    color: ledger.isSettled
                                        ? AppColors.success
                                        : AppColors.danger,
                                    fontFeatures: const <FontFeature>[
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: AppTokens.spaceSm),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 14,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.surfaceMuted,
                          borderRadius:
                              BorderRadius.circular(AppTokens.radiusMd),
                          border: Border.all(color: AppColors.borderSubtle),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            const Icon(
                              Icons.bar_chart_rounded,
                              size: 16,
                              color: AppColors.primary,
                            ),
                            const SizedBox(width: 5),
                            Text(
                              '${ledger.entries.length} Entr${ledger.entries.length == 1 ? 'y' : 'ies'}',
                              style: textTheme.bodySmall?.copyWith(
                                fontWeight: FontWeight.w600,
                                color: AppColors.primary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppTokens.spaceMd),
            // Primary & secondary actions.
            SizedBox(
              height: AppTokens.minTouchTarget + 2,
              child: FilledButton.icon(
                key: const ValueKey<String>('ledger_receive_payment_btn'),
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: AppColors.textOnAccent,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                  ),
                ),
                onPressed: () => unawaited(
                  _openRepaymentDialog(context, ref, ledger, shop),
                ),
                icon: const Icon(
                  Icons.account_balance_wallet_outlined,
                  size: 19,
                ),
                label: Text(
                  'Receive Payment',
                  style: textTheme.labelLarge?.copyWith(
                    color: AppColors.textOnAccent,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
            const SizedBox(height: AppTokens.spaceSm),
            Row(
              children: <Widget>[
                Expanded(
                  child: SizedBox(
                    height: AppTokens.minTouchTarget,
                    child: OutlinedButton.icon(
                      key: const ValueKey<String>('ledger_share_slip_btn'),
                      style: OutlinedButton.styleFrom(
                        backgroundColor: AppColors.surface,
                        foregroundColor: AppColors.primary,
                        side: const BorderSide(color: AppColors.borderSubtle),
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        shape: RoundedRectangleBorder(
                          borderRadius:
                              BorderRadius.circular(AppTokens.radiusMd),
                        ),
                      ),
                      onPressed: () => unawaited(
                        _openSlipDialog(context, ref, ledger, shop),
                      ),
                      icon: const Icon(Icons.share_outlined, size: 17),
                      label: const FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text('Share Slip / QR'),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: AppTokens.spaceSm),
                Expanded(
                  child: SizedBox(
                    height: AppTokens.minTouchTarget,
                    child: OutlinedButton.icon(
                      key: const ValueKey<String>('ledger_statement_pdf_btn'),
                      style: OutlinedButton.styleFrom(
                        backgroundColor: AppColors.surface,
                        foregroundColor: AppColors.primary,
                        side: const BorderSide(color: AppColors.borderSubtle),
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        shape: RoundedRectangleBorder(
                          borderRadius:
                              BorderRadius.circular(AppTokens.radiusMd),
                        ),
                      ),
                      onPressed: () => unawaited(
                        _exportStatementPdf(context, ref, ledger, shop),
                      ),
                      icon: const Icon(Icons.picture_as_pdf_outlined, size: 17),
                      label: const FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text('Statement PDF'),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            if (ledger.balancePaise > 0) ...<Widget>[
              const SizedBox(height: AppTokens.spaceSm),
              SizedBox(
                height: AppTokens.minTouchTarget,
                child: FilledButton.icon(
                  key: const ValueKey<String>('ledger_reminder_btn'),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.cream,
                    foregroundColor: AppColors.primary,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                      side: const BorderSide(color: AppColors.primaryBorder),
                    ),
                  ),
                  onPressed: () => unawaited(
                    showReminderPreviewSheet(
                      context,
                      customerName: ledger.customer.name,
                      shopName: shop?.name ?? 'BillBench Shop',
                      duePaise: ledger.balancePaise,
                      initialLanguage: (shop?.language == 'hi')
                          ? ReminderLanguage.hindi
                          : ReminderLanguage.english,
                      customerPhone: ledger.customer.phone,
                      shopUpiId: shop?.upiId,
                      daysPastDue: riskProfile?.maxDaysPastDue,
                      riskTierLabel: riskProfile?.riskTier.displayLabel,
                    ),
                  ),
                  icon: const Icon(
                    Icons.notifications_active_outlined,
                    size: 18,
                  ),
                  label: Text(
                    context.l10n.reminderSendBtn,
                    style: textTheme.labelLarge?.copyWith(
                      color: AppColors.primary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ],
            const SizedBox(height: AppTokens.spaceSm),
            SizedBox(
              height: AppTokens.minTouchTarget,
              child: OutlinedButton.icon(
                key: const ValueKey<String>('ledger_deposits_btn'),
                style: OutlinedButton.styleFrom(
                  backgroundColor: AppColors.surface,
                  foregroundColor: AppColors.primary,
                  side: const BorderSide(color: AppColors.borderSubtle),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                  ),
                ),
                onPressed: () => unawaited(
                  showContainerDepositsSheet(
                    context,
                    customerId: ledger.customer.id,
                    customerName: ledger.customer.name,
                  ),
                ),
                icon: const Icon(Icons.inventory_2_outlined, size: 18),
                label: Text(
                  (depositSummary != null &&
                          depositSummary.totalOutstandingQty > 0)
                      ? 'Container Deposits (${depositSummary.totalOutstandingQty} held • '
                          '${PaiseFormatter.format(depositSummary.totalOutstandingLiabilityPaise)})'
                      : 'Container & Bottle Deposits',
                  style: textTheme.labelLarge?.copyWith(
                    color: AppColors.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
            const SizedBox(height: AppTokens.spaceLg),
            Text(
              'Ledger Entries (Append-Only)',
              style: textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
                color: AppColors.primary,
                fontSize: 15,
              ),
            ),
            const SizedBox(height: AppTokens.spaceSm),
            if (ledger.entries.isEmpty)
              Container(
                padding: const EdgeInsets.all(AppTokens.spaceLg),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(AppTokens.radiusLg),
                  border: Border.all(color: AppColors.borderSubtle),
                ),
                child: Text(
                  'No credit bills or repayments yet.',
                  style: textTheme.bodyMedium?.copyWith(
                    color: AppColors.textSecondary,
                  ),
                  textAlign: TextAlign.center,
                ),
              )
            else
              for (var i = 0; i < ledger.entries.length; i++) ...<Widget>[
                if (i > 0) const SizedBox(height: AppTokens.spaceSm),
                _LedgerEntryCard(detail: ledger.entries[i]),
              ],
            if (wallet != null) ...<Widget>[
              const SizedBox(height: AppTokens.spaceLg),
              _LoyaltyWalletSummaryCard(
                wallet: wallet,
                onTopUpStoreCredit: () =>
                    unawaited(_openStoreCreditAdvanceDialog(context, ref, ledger)),
                onConvertPoints: () =>
                    unawaited(_openConvertPointsDialog(context, ref, wallet)),
                onViewHistory: () =>
                    unawaited(_openWalletHistorySheet(context, wallet)),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _editCustomer(
    BuildContext context,
    WidgetRef ref,
    CustomerLedgerSnapshot ledger,
  ) async {
    await showCustomerFormDialog(
      context,
      repository: ref.read(customerRepositoryProvider),
      existing: ledger.customer,
    );
  }

  Future<void> _openStoreCreditAdvanceDialog(
    BuildContext context,
    WidgetRef ref,
    CustomerLedgerSnapshot ledger,
  ) async {
    final amountCtrl = TextEditingController();
    final noteCtrl = TextEditingController();
    var method = 'cash';
    String? error;
    var busy = false;

    await showDialog<void>(
      context: context,
      builder: (BuildContext dialogContext) {
        return StatefulBuilder(
          builder: (BuildContext ctx, StateSetter setState) {
            return AlertDialog(
              key: const ValueKey<String>('wallet_topup_dialog'),
              title: Text('Top Up Store Credit — ${ledger.customer.name}'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    TextField(
                      key: const ValueKey<String>('wallet_topup_amount_input'),
                      controller: amountCtrl,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                        labelText: 'Advance Amount (₹) *',
                        hintText: '100.00',
                      ),
                    ),
                    const SizedBox(height: AppTokens.spaceSm),
                    SegmentedButton<String>(
                      segments: const <ButtonSegment<String>>[
                        ButtonSegment<String>(value: 'cash', label: Text('Cash')),
                        ButtonSegment<String>(value: 'upi', label: Text('UPI')),
                      ],
                      selected: <String>{method},
                      onSelectionChanged: (Set<String> s) =>
                          setState(() => method = s.first),
                    ),
                    const SizedBox(height: AppTokens.spaceSm),
                    TextField(
                      controller: noteCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Note (optional)',
                      ),
                    ),
                    if (error != null) ...<Widget>[
                      const SizedBox(height: AppTokens.spaceSm),
                      Text(
                        error!,
                        style: const TextStyle(color: AppColors.danger),
                      ),
                    ],
                  ],
                ),
              ),
              actions: <Widget>[
                TextButton(
                  onPressed: busy ? null : () => Navigator.of(ctx).pop(),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  key: const ValueKey<String>('wallet_topup_save_btn'),
                  onPressed: busy
                      ? null
                      : () async {
                          final paise = PaiseFormatter.parseInput(
                            amountCtrl.text.trim(),
                          );
                          if (paise == null || paise <= 0) {
                            setState(
                              () => error = 'Enter a positive rupee amount.',
                            );
                            return;
                          }
                          setState(() => busy = true);
                          try {
                            await ref
                                .read(loyaltyRepositoryProvider)
                                .issueStoreCreditAdvance(
                                  customerId: ledger.customer.id,
                                  amountPaise: paise,
                                  method: method,
                                  note: noteCtrl.text,
                                );
                            if (ctx.mounted) Navigator.of(ctx).pop();
                          } on AppFailure catch (err) {
                            setState(() {
                              busy = false;
                              error = err.message;
                            });
                          }
                        },
                  child: const Text('Add Credit'),
                ),
              ],
            );
          },
        );
      },
    );
    amountCtrl.dispose();
    noteCtrl.dispose();
  }

  Future<void> _openConvertPointsDialog(
    BuildContext context,
    WidgetRef ref,
    LoyaltyWalletSnapshot wallet,
  ) async {
    final ptsCtrl = TextEditingController(
      text: wallet.redeemablePoints > 0 ? '${wallet.redeemablePoints}' : '',
    );
    String? error;
    var busy = false;

    await showDialog<void>(
      context: context,
      builder: (BuildContext dialogContext) {
        return StatefulBuilder(
          builder: (BuildContext ctx, StateSetter setState) {
            return AlertDialog(
              key: const ValueKey<String>('wallet_convert_pts_dialog'),
              title: const Text('Convert Points to Store Credit'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Text(
                    'Available: ${wallet.redeemablePoints} pts '
                    '(1 pt = ${PaiseFormatter.format(wallet.policy.pointValuePaise)})',
                  ),
                  const SizedBox(height: AppTokens.spaceSm),
                  TextField(
                    key: const ValueKey<String>('wallet_convert_pts_input'),
                    controller: ptsCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Points to Convert',
                    ),
                  ),
                  if (error != null) ...<Widget>[
                    const SizedBox(height: AppTokens.spaceSm),
                    Text(
                      error!,
                      style: const TextStyle(color: AppColors.danger),
                    ),
                  ],
                ],
              ),
              actions: <Widget>[
                TextButton(
                  onPressed: busy ? null : () => Navigator.of(ctx).pop(),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  key: const ValueKey<String>('wallet_convert_pts_save_btn'),
                  onPressed: busy
                      ? null
                      : () async {
                          final pts = int.tryParse(ptsCtrl.text.trim());
                          if (pts == null || pts <= 0) {
                            setState(() => error = 'Enter valid points > 0.');
                            return;
                          }
                          setState(() => busy = true);
                          try {
                            await ref
                                .read(loyaltyRepositoryProvider)
                                .convertPointsToStoreCredit(
                                  customerId: wallet.customer.id,
                                  points: pts,
                                );
                            if (ctx.mounted) Navigator.of(ctx).pop();
                          } on AppFailure catch (err) {
                            setState(() {
                              busy = false;
                              error = err.message;
                            });
                          }
                        },
                  child: const Text('Convert'),
                ),
              ],
            );
          },
        );
      },
    );
    ptsCtrl.dispose();
  }

  Future<void> _openWalletHistorySheet(
    BuildContext context,
    LoyaltyWalletSnapshot wallet,
  ) async {
    await showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      backgroundColor: AppColors.background,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (BuildContext sheetContext) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(AppTokens.screenMargin),
            child: ListView(
              shrinkWrap: true,
              children: <Widget>[
                Text(
                  'Loyalty & Store Credit History',
                  style: Theme.of(sheetContext).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: AppColors.primary,
                      ),
                ),
                const SizedBox(height: AppTokens.spaceSm),
                if (wallet.loyaltyEntries.isEmpty &&
                    wallet.storeCreditEntries.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 16),
                    child: Text('No loyalty or store-credit movements yet.'),
                  ),
                for (final LoyaltyEntryRow entry in wallet.loyaltyEntries)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      LoyaltyEntryType.fromDbValue(entry.entryType).displayLabel,
                    ),
                    subtitle: Text(entry.note ?? entry.createdAt),
                    trailing: Text(
                      '${entry.signedPoints >= 0 ? '+' : ''}${entry.signedPoints} pts',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: entry.signedPoints >= 0
                            ? AppColors.success
                            : AppColors.danger,
                      ),
                    ),
                  ),
                for (final StoreCreditEntryRow sc in wallet.storeCreditEntries)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      StoreCreditEntryType.fromDbValue(sc.entryType)
                          .displayLabel,
                    ),
                    subtitle: Text(sc.note ?? sc.createdAt),
                    trailing: Text(
                      '${sc.signedPaise >= 0 ? '+' : '-'}${PaiseFormatter.format(sc.signedPaise.abs())}',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: sc.signedPaise >= 0
                            ? AppColors.success
                            : AppColors.danger,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _exportStatementPdf(
    BuildContext context,
    WidgetRef ref,
    CustomerLedgerSnapshot ledger,
    ShopProfile? shop,
  ) async {
    final now = ref.read(appClockProvider).now();
    final choice = await showModalBottomSheet<
        ({DateTime? start, DateTime? end, bool monthly})>(
      context: context,
      useSafeArea: true,
      backgroundColor: AppColors.background,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (BuildContext sheetContext) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(AppTokens.screenMargin),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text(
                  'Export Statement PDF',
                  style: Theme.of(sheetContext).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: AppColors.primary,
                      ),
                ),
                const SizedBox(height: AppTokens.spaceSm),
                _PdfOptionTile(
                  key: const ValueKey<String>('statement_pdf_monthly_btn'),
                  icon: Icons.menu_book_outlined,
                  title: 'Monthly Household Passbook (Current Month)',
                  onTap: () => Navigator.of(sheetContext).pop((
                    start: DateTime(now.year, now.month),
                    end: now,
                    monthly: true,
                  )),
                ),
                const SizedBox(height: AppTokens.spaceXs),
                _PdfOptionTile(
                  key: const ValueKey<String>('statement_pdf_all_btn'),
                  icon: Icons.all_inclusive,
                  title: 'All Transactions',
                  onTap: () => Navigator.of(sheetContext)
                      .pop((start: null, end: null, monthly: false)),
                ),
                const SizedBox(height: AppTokens.spaceXs),
                _PdfOptionTile(
                  key: const ValueKey<String>('statement_pdf_30d_btn'),
                  icon: Icons.date_range_outlined,
                  title: 'Last 30 Days',
                  onTap: () => Navigator.of(sheetContext).pop((
                    start: DateTime(now.year, now.month, now.day - 29),
                    end: now,
                    monthly: false,
                  )),
                ),
                const SizedBox(height: AppTokens.spaceXs),
                _PdfOptionTile(
                  key: const ValueKey<String>('statement_pdf_custom_btn'),
                  icon: Icons.calendar_month_outlined,
                  title: 'Pick Date Range',
                  onTap: () async {
                    final picked = await showDateRangePicker(
                      context: sheetContext,
                      firstDate: DateTime(now.year - 5),
                      lastDate: now,
                    );
                    if (picked != null && sheetContext.mounted) {
                      Navigator.of(sheetContext).pop((
                        start: picked.start,
                        end: picked.end,
                        monthly: false,
                      ));
                    }
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
    if (choice == null) return;

    if (choice.monthly) {
      final targetDate = choice.start ?? now;
      final depositSummary = ref
          .read(customerDepositLedgerProvider(ledger.customer.id))
          .asData
          ?.value;
      final passbook = MonthlyKhataPassbookBuilder.buildForMonth(
        ledger: ledger,
        shopName: shop?.name ?? 'BillBench Shop',
        shopPhone: shop?.phone,
        shopAddress: shop?.address,
        shopUpiId: shop?.upiId,
        year: targetDate.year,
        month: targetDate.month,
        outstandingContainerQty: depositSummary?.totalOutstandingQty ?? 0,
        outstandingContainerLiabilityPaise:
            depositSummary?.totalOutstandingLiabilityPaise ?? 0,
      );
      final bytes = await ref
          .read(monthlyKhataStatementPdfProvider)
          .buildPdf(passbook);
      final monthSlug = targetDate.month.toString().padLeft(2, '0');
      await ref.read(a4PdfShareProvider)(
        bytes,
        'monthly_khata_${ledger.customer.id}_${targetDate.year}_$monthSlug.pdf',
      );
      return;
    }

    final statement = KhataStatementFilter.build(
      ledger: ledger,
      shopName: shop?.name ?? 'BillBench Shop',
      startDate: choice.start,
      endDateInclusive: choice.end,
    );
    final bytes =
        await ref.read(khataStatementPdfServiceProvider).buildPdf(statement);
    await ref.read(a4PdfShareProvider)(
      bytes,
      'khata_statement_${ledger.customer.id}.pdf',
    );
  }

  Future<void> _openRepaymentDialog(
    BuildContext context,
    WidgetRef ref,
    CustomerLedgerSnapshot ledger,
    ShopProfile? shop,
  ) async {
    final activeShop = shop ?? await ref.read(shopRepositoryProvider).getShop();
    if (!context.mounted) return;
    await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext _) => _RepaymentDialog(
        customerId: ledger.customer.id,
        customerName: ledger.customer.name,
        currentDuePaise: ledger.balancePaise,
        shopName: activeShop?.name ?? 'BillBench Shop',
        shopUpiId: activeShop?.upiId,
        khataRepository: ref.read(khataRepositoryProvider),
      ),
    );
  }

  Future<void> _openSlipDialog(
    BuildContext context,
    WidgetRef ref,
    CustomerLedgerSnapshot ledger,
    ShopProfile? shop,
  ) async {
    final activeShop = shop ?? await ref.read(shopRepositoryProvider).getShop();
    if (!context.mounted) return;
    final shopName = activeShop?.name ?? 'BillBench Shop';
    final slipText = KhataRepository.buildItemizedSlipText(
      ledger,
      shopName: shopName,
      upiId: activeShop?.upiId,
    );

    await showDialog<void>(
      context: context,
      builder: (BuildContext _) => _ItemizedSlipDialog(
        customerName: ledger.customer.name,
        balancePaise: ledger.balancePaise,
        shopName: shopName,
        shopUpiId: activeShop?.upiId,
        slipText: slipText,
        onShare: () => ref.read(khataSlipShareProvider)(
          slipText,
          subject: 'Khata Statement — ${ledger.customer.name}',
        ),
      ),
    );
  }

  Future<void> _confirmEraseCustomer(
    BuildContext context,
    WidgetRef ref,
    CustomerLedgerSnapshot ledger,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) {
        return AlertDialog(
          key: const ValueKey<String>('erase_customer_dialog'),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          title: const Text('Erase Customer Details?'),
          content: Text(
            'Removes personal name, phone, and credit limit for ${ledger.customer.name}. '
            'Settled accounting history stays intact.',
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancel'),
            ),
            TextButton(
              key: const ValueKey<String>('erase_customer_confirm_btn'),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text(
                'Erase Details',
                style: TextStyle(color: AppColors.danger),
              ),
            ),
          ],
        );
      },
    );

    if (confirmed != true || !context.mounted) return;

    try {
      await ref
          .read(customerRepositoryProvider)
          .eraseSettledCustomerDetails(ledger.customer.id);
    } on AppFailure catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.message)),
      );
    }
  }
}

class _PdfOptionTile extends StatelessWidget {
  const _PdfOptionTile({
    required this.icon,
    required this.title,
    required this.onTap,
    super.key,
  });

  final IconData icon;
  final String title;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(AppTokens.radiusMd),
      child: ListTile(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTokens.radiusMd),
          side: const BorderSide(color: AppColors.borderSubtle),
        ),
        leading: Icon(icon, color: AppColors.primary),
        title: Text(
          title,
          style: const TextStyle(
            fontWeight: FontWeight.w600,
            color: AppColors.primary,
          ),
        ),
        trailing: const Icon(
          Icons.chevron_right_rounded,
          color: AppColors.primary,
        ),
        onTap: onTap,
      ),
    );
  }
}

class _LedgerEntryCard extends ConsumerWidget {
  const _LedgerEntryCard({required this.detail});

  final KhataLedgerEntryDetail detail;

  Future<void> _editNote(BuildContext context, WidgetRef ref) async {
    final entry = detail.entry;
    final updatedNote = await showDialog<String>(
      context: context,
      builder: (BuildContext dialogContext) {
        return _EntryNoteDialog(initialNote: entry.note ?? '');
      },
    );
    if (updatedNote == null || !context.mounted) return;

    try {
      await ref.read(khataRepositoryProvider).updateEntryNote(
            entryId: entry.id,
            note: updatedNote,
          );
    } on AppFailure catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.message)),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final textTheme = Theme.of(context).textTheme;
    final entry = detail.entry;
    final isPositive = entry.amountPaise > 0;
    final canOpenBill = entry.billId != null;
    final datePart = entry.createdAt.length >= 10
        ? entry.createdAt.substring(0, 10)
        : entry.createdAt;

    String title;
    if (detail.billNo != null) {
      title = detail.isCredit
          ? '$datePart • Bill #${detail.billNo}'
          : '$datePart • Cancelled #${detail.billNo}';
    } else if (detail.paymentMethod != null) {
      final methodLabel = detail.paymentMethod == 'upi' ? 'UPI' : 'Cash';
      title = '$datePart • $methodLabel Repayment';
    } else {
      title = '$datePart • ${entry.note ?? 'Adjustment'}';
    }

    final noteText = entry.note?.trim() ?? '';
    final defaultRepaymentNote = detail.paymentMethod == 'upi'
        ? 'UPI Repayment'
        : (detail.paymentMethod == 'cash' ? 'Cash Repayment' : '');
    final showNote = noteText.isNotEmpty &&
        (detail.billNo != null ||
            (detail.paymentMethod != null && noteText != defaultRepaymentNote));

    final sign = isPositive ? '+' : '-';
    final amountLabel =
        '$sign${PaiseFormatter.format(entry.amountPaise.abs())}';
    final accentColor = isPositive ? AppColors.secondary : AppColors.danger;

    return Material(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(AppTokens.radiusLg),
      child: InkWell(
        key: ValueKey<String>('ledger_entry_card_${entry.id}'),
        borderRadius: BorderRadius.circular(AppTokens.radiusLg),
        onTap: canOpenBill
            ? () => unawaited(
                  AppRouter.goToBillDetail(
                    context,
                    args: BillDetailArgs(billId: entry.billId!),
                  ),
                )
            : null,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(AppTokens.radiusLg),
          child: Container(
            decoration: BoxDecoration(
              border: Border(
                left: BorderSide(color: accentColor, width: 4),
                top: const BorderSide(color: AppColors.borderSubtle),
                right: const BorderSide(color: AppColors.borderSubtle),
                bottom: const BorderSide(color: AppColors.borderSubtle),
              ),
            ),
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    const Icon(
                      Icons.calendar_today_outlined,
                      size: 14,
                      color: AppColors.primary,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: AppColors.primary,
                          fontSize: 13.5,
                        ),
                      ),
                    ),
                    const SizedBox(width: AppTokens.spaceSm),
                    Text(
                      amountLabel,
                      style: textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: isPositive ? AppColors.primary : AppColors.danger,
                        fontFeatures: const <FontFeature>[
                          FontFeature.tabularFigures(),
                        ],
                      ),
                    ),
                  ],
                ),
                if (detail.billItems.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 6),
                  for (final item in detail.billItems)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        '• ${item.nameSnapshot} (${QuantityFormatter.format(item.qty, item.unit)}) — ${PaiseFormatter.format(item.lineTotalPaise)}',
                        style: textTheme.bodySmall?.copyWith(
                          color: AppColors.textSecondary,
                          fontSize: 12.5,
                        ),
                      ),
                    ),
                ],
                if (showNote) ...<Widget>[
                  const SizedBox(height: 6),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      const Padding(
                        padding: EdgeInsets.only(top: 2),
                        child: Icon(
                          Icons.sticky_note_2_outlined,
                          size: 15,
                          color: AppColors.secondary,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          noteText,
                          key: ValueKey<String>(
                            'ledger_entry_note_${entry.id}',
                          ),
                          style: textTheme.bodySmall?.copyWith(
                            color: AppColors.primary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 2),
                Wrap(
                  spacing: AppTokens.spaceSm,
                  runSpacing: AppTokens.spaceXs,
                  children: <Widget>[
                    if (canOpenBill)
                      TextButton.icon(
                        key: ValueKey<String>(
                          'ledger_view_bill_btn_${entry.id}',
                        ),
                        style: TextButton.styleFrom(
                          foregroundColor: AppColors.primary,
                          minimumSize: const Size(48, 44),
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                        ),
                        onPressed: () => unawaited(
                          AppRouter.goToBillDetail(
                            context,
                            args: BillDetailArgs(billId: entry.billId!),
                          ),
                        ),
                        icon: const Icon(Icons.receipt_long_outlined, size: 17),
                        label: const Text('View Bill'),
                      ),
                    TextButton.icon(
                      key: ValueKey<String>(
                        'ledger_edit_note_btn_${entry.id}',
                      ),
                      style: TextButton.styleFrom(
                        foregroundColor: AppColors.primary,
                        minimumSize: const Size(48, 44),
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                      ),
                      onPressed: () => unawaited(_editNote(context, ref)),
                      icon: const Icon(Icons.edit_note_outlined, size: 18),
                      label: Text(noteText.isEmpty ? 'Add Note' : 'Edit Note'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _EntryNoteDialog extends StatefulWidget {
  const _EntryNoteDialog({required this.initialNote});

  final String initialNote;

  @override
  State<_EntryNoteDialog> createState() => _EntryNoteDialogState();
}

class _EntryNoteDialogState extends State<_EntryNoteDialog> {
  late final TextEditingController _noteController = TextEditingController(
    text: widget.initialNote,
  );

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      key: const ValueKey<String>('entry_note_dialog'),
      backgroundColor: AppColors.background,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: const Text(
        'Dispute-Proof Entry Note',
        style: TextStyle(color: AppColors.primary, fontWeight: FontWeight.w700),
      ),
      content: TextField(
        key: const ValueKey<String>('entry_note_input'),
        controller: _noteController,
        autofocus: true,
        maxLength: 240,
        maxLines: 3,
        decoration: const InputDecoration(
          labelText: 'Note',
          hintText: 'e.g. Picked up by son Rajesh / Paid via GPay',
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const ValueKey<String>('entry_note_save_btn'),
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.primary,
            foregroundColor: AppColors.textOnAccent,
          ),
          onPressed: () => Navigator.of(context).pop(_noteController.text),
          child: const Text('Save Note'),
        ),
      ],
    );
  }
}

class _RepaymentDialog extends StatefulWidget {
  const _RepaymentDialog({
    required this.customerId,
    required this.customerName,
    required this.currentDuePaise,
    required this.shopName,
    required this.shopUpiId,
    required this.khataRepository,
  });

  final int customerId;
  final String customerName;
  final int currentDuePaise;
  final String shopName;
  final String? shopUpiId;
  final KhataRepository khataRepository;

  @override
  State<_RepaymentDialog> createState() => _RepaymentDialogState();
}

class _RepaymentDialogState extends State<_RepaymentDialog> {
  final TextEditingController _amountController = TextEditingController();
  final TextEditingController _noteController = TextEditingController();
  String _method = 'cash';
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _amountController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final amountPaise = PaiseFormatter.parseInput(_amountController.text);
    if (amountPaise == null || amountPaise <= 0) {
      setState(() {
        _error = 'Enter a valid repayment amount above ₹0.';
      });
      return;
    }

    String? capturedUtr;
    if (_method == 'upi') {
      final upiId = widget.shopUpiId?.trim() ?? '';
      if (upiId.isEmpty) {
        setState(() {
          _error =
              'Add your shop UPI ID in Settings before taking UPI payments.';
        });
        return;
      }
      final result = await showUpiQrCaptureDialog(
        context,
        upiId: upiId,
        shopName: widget.shopName,
        upiPaise: amountPaise,
        transactionNote: 'Khata Repayment - ${widget.customerName}',
      );
      if (!mounted || result == null || !result.confirmed) return;
      capturedUtr = result.utrCode;
    }

    setState(() {
      _busy = true;
      _error = null;
    });

    try {
      await widget.khataRepository.recordRepayment(
        customerId: widget.customerId,
        amountPaise: amountPaise,
        method: _method,
        note: _noteController.text,
        upiUtr: capturedUtr,
      );
      if (!mounted) return;
      Navigator.of(context).pop(true);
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
      key: const ValueKey<String>('repayment_dialog'),
      backgroundColor: AppColors.background,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Text(
        'Receive Payment — ${widget.customerName}',
        style: const TextStyle(
          color: AppColors.primary,
          fontWeight: FontWeight.w700,
          fontSize: 18,
        ),
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Wrap(
              spacing: AppTokens.spaceSm,
              runSpacing: AppTokens.spaceSm,
              children: <Widget>[
                ChoiceChip(
                  key: const ValueKey<String>('repayment_method_cash'),
                  label: const Text('Cash'),
                  selected: _method == 'cash',
                  onSelected: (_) => setState(() {
                    _method = 'cash';
                    _error = null;
                  }),
                ),
                ChoiceChip(
                  key: const ValueKey<String>('repayment_method_upi'),
                  label: const Text('UPI'),
                  selected: _method == 'upi',
                  onSelected: (_) => setState(() {
                    _method = 'upi';
                    _error = null;
                  }),
                ),
                if (widget.currentDuePaise > 0)
                  ActionChip(
                    key: const ValueKey<String>('repayment_full_due_btn'),
                    backgroundColor: AppColors.cream,
                    label: Text(
                      'Full Due (${PaiseFormatter.format(widget.currentDuePaise)})',
                      style: const TextStyle(
                        color: AppColors.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    onPressed: () {
                      _amountController.text =
                          PaiseFormatter.formatPlain(widget.currentDuePaise);
                      setState(() {
                        _error = null;
                      });
                    },
                  ),
              ],
            ),
            const SizedBox(height: AppTokens.spaceMd),
            TextField(
              key: const ValueKey<String>('repayment_amount_input'),
              controller: _amountController,
              autofocus: true,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: 'Amount Received (₹)',
                errorText: _error,
              ),
            ),
            const SizedBox(height: AppTokens.spaceSm),
            TextField(
              key: const ValueKey<String>('repayment_note_input'),
              controller: _noteController,
              maxLength: 240,
              decoration: const InputDecoration(
                labelText: 'Note (Optional)',
                hintText: 'e.g. Paid via son / GPay ref',
              ),
            ),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const ValueKey<String>('repayment_confirm_btn'),
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.primary,
            foregroundColor: AppColors.textOnAccent,
          ),
          onPressed: _busy ? null : () => unawaited(_submit()),
          child: const Text('Record Payment'),
        ),
      ],
    );
  }
}

class _ItemizedSlipDialog extends StatelessWidget {
  const _ItemizedSlipDialog({
    required this.customerName,
    required this.balancePaise,
    required this.shopName,
    required this.shopUpiId,
    required this.slipText,
    required this.onShare,
  });

  final String customerName;
  final int balancePaise;
  final String shopName;
  final String? shopUpiId;
  final String slipText;
  final Future<void> Function() onShare;

  @override
  Widget build(BuildContext context) {
    final canShowUpiQr =
        balancePaise > 0 && shopUpiId != null && shopUpiId!.trim().isNotEmpty;

    return AlertDialog(
      key: const ValueKey<String>('itemized_slip_dialog'),
      backgroundColor: AppColors.background,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Text(
        'Khata Slip — $customerName',
        style: const TextStyle(
          color: AppColors.primary,
          fontWeight: FontWeight.w700,
          fontSize: 18,
        ),
      ),
      content: Container(
        padding: const EdgeInsets.all(AppTokens.spaceMd),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(AppTokens.radiusMd),
          border: Border.all(color: AppColors.borderSubtle),
        ),
        child: SingleChildScrollView(
          child: SelectableText(
            slipText,
            key: const ValueKey<String>('itemized_slip_text'),
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: AppColors.bodyText,
                ),
          ),
        ),
      ),
      actions: <Widget>[
        if (canShowUpiQr)
          TextButton(
            key: const ValueKey<String>('ledger_show_reminder_qr_btn'),
            onPressed: () => unawaited(
              showUpiQrDialog(
                context,
                upiId: shopUpiId!,
                shopName: shopName,
                upiPaise: balancePaise,
                transactionNote: 'Khata Due - $customerName',
              ),
            ),
            child: const Text('Show UPI QR'),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
        FilledButton(
          key: const ValueKey<String>('ledger_share_text_btn'),
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.primary,
            foregroundColor: AppColors.textOnAccent,
          ),
          onPressed: () => unawaited(onShare()),
          child: const Text('Share'),
        ),
      ],
    );
  }
}

class _LoyaltyWalletSummaryCard extends StatelessWidget {
  const _LoyaltyWalletSummaryCard({
    required this.wallet,
    required this.onTopUpStoreCredit,
    required this.onConvertPoints,
    required this.onViewHistory,
  });

  final LoyaltyWalletSnapshot wallet;
  final VoidCallback onTopUpStoreCredit;
  final VoidCallback onConvertPoints;
  final VoidCallback onViewHistory;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Container(
      key: const ValueKey<String>('ledger_loyalty_wallet_card'),
      padding: const EdgeInsets.all(AppTokens.spaceMd),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppTokens.radiusLg),
        border: Border.all(color: AppColors.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              const Icon(
                Icons.card_giftcard_outlined,
                size: 18,
                color: AppColors.primary,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Loyalty & Store Credit Wallet',
                  style: textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: AppColors.primary,
                  ),
                ),
              ),
              TextButton(
                key: const ValueKey<String>('ledger_wallet_history_btn'),
                onPressed: onViewHistory,
                child: const Text('History'),
              ),
            ],
          ),
          const SizedBox(height: AppTokens.spaceXs),
          Row(
            children: <Widget>[
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(AppTokens.spaceSm),
                  decoration: BoxDecoration(
                    color: AppColors.primarySoft,
                    borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        'Loyalty Points',
                        style: textTheme.bodySmall?.copyWith(
                          color: AppColors.textSecondary,
                        ),
                      ),
                      Text(
                        '${wallet.pointsBalance} pts',
                        key: const ValueKey<String>('ledger_loyalty_points_text'),
                        style: textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: AppColors.primary,
                        ),
                      ),
                      Text(
                        'Worth ${PaiseFormatter.format(wallet.pointsValuePaise)}',
                        style: textTheme.bodySmall?.copyWith(
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: AppTokens.spaceSm),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(AppTokens.spaceSm),
                  decoration: BoxDecoration(
                    color: AppColors.successSoft,
                    borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        'Store Credit',
                        style: textTheme.bodySmall?.copyWith(
                          color: AppColors.textSecondary,
                        ),
                      ),
                      Text(
                        PaiseFormatter.format(wallet.storeCreditPaise),
                        key: const ValueKey<String>('ledger_store_credit_text'),
                        style: textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: AppColors.success,
                        ),
                      ),
                      Text(
                        wallet.expiringSoonPoints > 0
                            ? '${wallet.expiringSoonPoints} pts expiring soon'
                            : 'Prepaid / Return balance',
                        style: textTheme.bodySmall?.copyWith(
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppTokens.spaceSm),
          Row(
            children: <Widget>[
              Expanded(
                child: SizedBox(
                  height: AppTokens.minTouchTarget,
                  child: OutlinedButton(
                    key: const ValueKey<String>('ledger_topup_credit_btn'),
                    onPressed: onTopUpStoreCredit,
                    child: const FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text('Top Up Credit'),
                    ),
                  ),
                ),
              ),
              if (wallet.redeemablePoints > 0) ...<Widget>[
                const SizedBox(width: AppTokens.spaceSm),
                Expanded(
                  child: SizedBox(
                    height: AppTokens.minTouchTarget,
                    child: OutlinedButton(
                      key: const ValueKey<String>('ledger_convert_pts_btn'),
                      onPressed: onConvertPoints,
                      child: const FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text('Convert Pts'),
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
}
