// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/app/app_shell.dart';
import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/app/router.dart';
import 'package:billbench/app/tokens.dart';
import 'package:billbench/app/widgets/counter_button.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/money/paise_formatter.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/data/repositories/customer_repository.dart';
import 'package:billbench/data/repositories/khata_repository.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/domain/khata/reminder_formatter.dart';
import 'package:billbench/features/billing/widgets/upi_qr_dialog.dart';
import 'package:billbench/features/khata/widgets/customer_form_dialog.dart';
import 'package:billbench/features/khata/widgets/reminder_preview_sheet.dart';
import 'package:billbench/l10n/l10n.dart';
import 'package:billbench/services/pdf/khata_statement_pdf.dart';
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

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final targetId = customerId;
    if (targetId == null || targetId <= 0) {
      return const AppShell(
        title: 'Customer Ledger',
        body: Center(child: Text('Customer reference is missing.')),
      );
    }

    final ledgerAsync = ref.watch(customerLedgerProvider(targetId));
    final ledger = ledgerAsync.asData?.value;
    final shop = ref.watch(shopProfileProvider).asData?.value;
    final title = ledger != null ? ledger.customer.name : 'Customer #$targetId';

    if (ledgerAsync.isLoading && ledger == null) {
      return AppShell(
        title: title,
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    if (ledger == null) {
      return AppShell(
        title: title,
        body: const Center(child: Text('Customer not found.')),
      );
    }

    final textTheme = Theme.of(context).textTheme;

    return AppShell(
      title: title,
      useScreenPadding: false,
      actions: [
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
                ? Icons.push_pin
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
          child: CounterButton(
            key: const ValueKey<String>('ledger_edit_customer_btn'),
            label: 'Edit',
            variant: CounterButtonVariant.tonal,
            onPressed: () => unawaited(_editCustomer(context, ref, ledger)),
          ),
        ),
      ],
      bottomCta: CounterButton(
        key: const ValueKey<String>('ledger_erase_pii_btn'),
        label: ledger.isSettled
            ? 'Erase Customer Details'
            : 'Settle Balance to Erase Details',
        icon: Icons.delete_outline,
        variant: CounterButtonVariant.danger,
        onPressed: ledger.isSettled
            ? () => unawaited(_confirmEraseCustomer(context, ref, ledger))
            : null,
      ),
      body: ListView(
        padding: const EdgeInsets.all(AppTokens.screenMargin),
        children: [
          Container(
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
                Text(
                  'Net Balance Due',
                  style: textTheme.bodyMedium?.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  PaiseFormatter.format(ledger.balancePaise),
                  key: const ValueKey<String>('ledger_balance_text'),
                  style: textTheme.headlineMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                    color: ledger.isSettled
                        ? AppColors.primary
                        : AppColors.warning,
                  ),
                ),
                const SizedBox(height: AppTokens.spaceXs),
                Wrap(
                  spacing: AppTokens.spaceMd,
                  runSpacing: AppTokens.spaceXs,
                  children: [
                    if (ledger.customer.phone != null &&
                        ledger.customer.phone!.trim().isNotEmpty)
                      Text(
                        'Phone: ${ledger.customer.phone}',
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
                const SizedBox(height: AppTokens.spaceMd),
                Wrap(
                  spacing: AppTokens.spaceSm,
                  runSpacing: AppTokens.spaceSm,
                  children: [
                    CounterButton(
                      key: const ValueKey<String>('ledger_receive_payment_btn'),
                      label: 'Receive Payment',
                      icon: Icons.payments_outlined,
                      variant: CounterButtonVariant.primary,
                      onPressed: () =>
                          unawaited(_openRepaymentDialog(context, ref, ledger, shop)),
                    ),
                    CounterButton(
                      key: const ValueKey<String>('ledger_share_slip_btn'),
                      label: 'Share Slip / QR',
                      icon: Icons.share_outlined,
                      variant: CounterButtonVariant.secondary,
                      onPressed: () =>
                          unawaited(_openSlipDialog(context, ref, ledger, shop)),
                    ),
                    CounterButton(
                      key: const ValueKey<String>('ledger_statement_pdf_btn'),
                      label: 'Statement PDF',
                      icon: Icons.picture_as_pdf_outlined,
                      variant: CounterButtonVariant.secondary,
                      onPressed: () => unawaited(
                        _exportStatementPdf(context, ref, ledger, shop),
                      ),
                    ),
                    if (ledger.balancePaise > 0)
                      CounterButton(
                        key: const ValueKey<String>('ledger_reminder_btn'),
                        label: context.l10n.reminderSendBtn,
                        icon: Icons.notifications_active_outlined,
                        variant: CounterButtonVariant.tonal,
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
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: AppTokens.cardGap),
          Text(
            'LEDGER ENTRIES (Append-Only)',
            style: textTheme.labelLarge?.copyWith(
              fontWeight: FontWeight.w700,
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: AppTokens.spaceSm),
          if (ledger.entries.isEmpty)
            Container(
              padding: const EdgeInsets.all(AppTokens.spaceLg),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(AppTokens.radiusMd),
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
            for (var i = 0; i < ledger.entries.length; i++) ...[
              if (i > 0) const SizedBox(height: AppTokens.spaceSm),
              _LedgerEntryCard(detail: ledger.entries[i]),
            ],
        ],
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

  Future<void> _exportStatementPdf(
    BuildContext context,
    WidgetRef ref,
    CustomerLedgerSnapshot ledger,
    ShopProfile? shop,
  ) async {
    final now = ref.read(appClockProvider).now();
    final choice = await showModalBottomSheet<({DateTime? start, DateTime? end})>(
      context: context,
      useSafeArea: true,
      backgroundColor: AppColors.surface,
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
                  style: Theme.of(sheetContext)
                      .textTheme
                      .titleMedium
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: AppTokens.spaceSm),
                ListTile(
                  key: const ValueKey<String>('statement_pdf_all_btn'),
                  leading: const Icon(Icons.all_inclusive),
                  title: const Text('All Transactions'),
                  onTap: () => Navigator.of(sheetContext)
                      .pop((start: null, end: null)),
                ),
                ListTile(
                  key: const ValueKey<String>('statement_pdf_30d_btn'),
                  leading: const Icon(Icons.date_range_outlined),
                  title: const Text('Last 30 Days'),
                  onTap: () => Navigator.of(sheetContext).pop((
                    start: DateTime(now.year, now.month, now.day - 29),
                    end: now,
                  )),
                ),
                ListTile(
                  key: const ValueKey<String>('statement_pdf_custom_btn'),
                  leading: const Icon(Icons.calendar_month_outlined),
                  title: const Text('Pick Date Range'),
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
          title: const Text('Erase Customer Details?'),
          content: Text(
            'Removes personal name, phone, and credit limit for ${ledger.customer.name}. '
            'Settled accounting history stays intact.',
          ),
          actions: [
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
    final amountLabel = '$sign${PaiseFormatter.format(entry.amountPaise.abs())}';

    return Material(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(AppTokens.radiusMd),
      child: InkWell(
        key: ValueKey<String>('ledger_entry_card_${entry.id}'),
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        onTap: canOpenBill
            ? () => unawaited(
                  AppRouter.goToBillDetail(
                    context,
                    args: BillDetailArgs(billId: entry.billId!),
                  ),
                )
            : null,
        child: Container(
          padding: const EdgeInsets.all(AppTokens.spaceMd),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppTokens.radiusMd),
            border: Border.all(
              color: AppColors.borderSubtle,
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
                      title,
                      style: textTheme.bodyLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(width: AppTokens.spaceSm),
                  Text(
                    amountLabel,
                    style: textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: isPositive ? AppColors.warning : AppColors.primary,
                    ),
                  ),
                  if (canOpenBill) ...[
                    const SizedBox(width: AppTokens.spaceXs),
                    const Icon(
                      Icons.chevron_right,
                      size: 20,
                      color: AppColors.textSecondary,
                    ),
                  ],
                ],
              ),
              if (detail.billItems.isNotEmpty) ...[
                const SizedBox(height: AppTokens.spaceXs),
                for (final item in detail.billItems)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      '• ${item.nameSnapshot} (${QuantityFormatter.format(item.qty, item.unit)}) — ${PaiseFormatter.format(item.lineTotalPaise)}',
                      style: textTheme.bodySmall?.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ),
              ],
              if (showNote) ...[
                const SizedBox(height: AppTokens.spaceXs),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Padding(
                      padding: EdgeInsets.only(top: 2),
                      child: Icon(
                        Icons.sticky_note_2_outlined,
                        size: 16,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(width: AppTokens.spaceXs),
                    Expanded(
                      child: Text(
                        noteText,
                        key: ValueKey<String>('ledger_entry_note_${entry.id}'),
                        style: textTheme.bodySmall?.copyWith(
                          color: AppColors.textPrimary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: AppTokens.spaceXs),
              Wrap(
                spacing: AppTokens.spaceSm,
                runSpacing: AppTokens.spaceXs,
                children: [
                  if (canOpenBill)
                    TextButton.icon(
                      key: ValueKey<String>('ledger_view_bill_btn_${entry.id}'),
                      style: TextButton.styleFrom(
                        minimumSize: const Size(48, 48),
                      ),
                      onPressed: () => unawaited(
                        AppRouter.goToBillDetail(
                          context,
                          args: BillDetailArgs(billId: entry.billId!),
                        ),
                      ),
                      icon: const Icon(Icons.receipt_long_outlined, size: 18),
                      label: const Text('View Bill'),
                    ),
                  TextButton.icon(
                    key: ValueKey<String>('ledger_edit_note_btn_${entry.id}'),
                    style: TextButton.styleFrom(
                      minimumSize: const Size(48, 48),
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
      title: const Text('Dispute-Proof Entry Note'),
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
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        TextButton(
          key: const ValueKey<String>('entry_note_save_btn'),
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

    if (_method == 'upi') {
      final upiId = widget.shopUpiId?.trim() ?? '';
      if (upiId.isEmpty) {
        setState(() {
          _error = 'Add your shop UPI ID in Settings before taking UPI payments.';
        });
        return;
      }
      final verified = await showUpiQrDialog(
        context,
        upiId: upiId,
        shopName: widget.shopName,
        upiPaise: amountPaise,
        transactionNote: 'Khata Repayment - ${widget.customerName}',
      );
      if (!mounted || !verified) return;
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
      title: Text('Receive Payment — ${widget.customerName}'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: AppTokens.spaceSm,
              runSpacing: AppTokens.spaceSm,
              children: [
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
                    label: Text(
                      'Full Due (${PaiseFormatter.format(widget.currentDuePaise)})',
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
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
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
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        TextButton(
          key: const ValueKey<String>('repayment_confirm_btn'),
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
      title: Text('Khata Slip — $customerName'),
      content: SingleChildScrollView(
        child: SelectableText(
          slipText,
          key: const ValueKey<String>('itemized_slip_text'),
          style: Theme.of(context).textTheme.bodyMedium,
        ),
      ),
      actions: [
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
        TextButton(
          key: const ValueKey<String>('ledger_share_text_btn'),
          onPressed: () => unawaited(onShare()),
          child: const Text('Share'),
        ),
      ],
    );
  }
}
