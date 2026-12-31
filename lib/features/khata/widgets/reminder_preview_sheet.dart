// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/app/tokens.dart';
import 'package:billbench/app/widgets/counter_button.dart';
import 'package:billbench/domain/khata/reminder_formatter.dart';
import 'package:billbench/features/khata/customer_ledger_screen.dart';
import 'package:billbench/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

typedef ReminderIntentLauncher = Future<void> Function(
  Uri uri,
  ReminderPayload payload,
  ReminderChannel channel,
);

/// Injectable intent launcher seam for explicit WhatsApp/SMS reminder actions (`Phase 76`).
final khataReminderIntentProvider = Provider<ReminderIntentLauncher>((Ref ref) {
  return (
    Uri _,
    ReminderPayload payload,
    ReminderChannel _,
  ) async {
    await ref.read(khataSlipShareProvider)(
      payload.messageText,
      subject: 'Khata Payment Reminder',
    );
  };
});

/// Opens [ReminderPreviewSheet] allowing explicit language choice and send tap.
Future<void> showReminderPreviewSheet(
  BuildContext context, {
  required String customerName,
  required String shopName,
  required int duePaise,
  required ReminderLanguage initialLanguage,
  String? customerPhone,
  String? shopUpiId,
  int? daysPastDue,
  String? riskTierLabel,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: AppColors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(AppTokens.radiusLg),
      ),
    ),
    builder: (_) => ReminderPreviewSheet(
      customerName: customerName,
      shopName: shopName,
      duePaise: duePaise,
      initialLanguage: initialLanguage,
      customerPhone: customerPhone,
      shopUpiId: shopUpiId,
      daysPastDue: daysPastDue,
      riskTierLabel: riskTierLabel,
    ),
  );
}

/// Interactive Hindi/English Khata reminder preview modal (`Phase 76`, `Phase 166`).
class ReminderPreviewSheet extends ConsumerStatefulWidget {
  const ReminderPreviewSheet({
    required this.customerName,
    required this.shopName,
    required this.duePaise,
    required this.initialLanguage,
    this.customerPhone,
    this.shopUpiId,
    this.daysPastDue,
    this.riskTierLabel,
    super.key,
  });

  final String customerName;
  final String shopName;
  final int duePaise;
  final ReminderLanguage initialLanguage;
  final String? customerPhone;
  final String? shopUpiId;
  final int? daysPastDue;
  final String? riskTierLabel;

  @override
  ConsumerState<ReminderPreviewSheet> createState() =>
      _ReminderPreviewSheetState();
}

class _ReminderPreviewSheetState extends ConsumerState<ReminderPreviewSheet> {
  late ReminderLanguage _language = widget.initialLanguage;
  bool _sending = false;

  ReminderPayload _buildPayload() {
    return ReminderFormatter.build(
      customerName: widget.customerName,
      shopName: widget.shopName,
      duePaise: widget.duePaise,
      language: _language,
      customerPhone: widget.customerPhone,
      shopUpiId: widget.shopUpiId,
      daysPastDue: widget.daysPastDue,
    );
  }

  Future<void> _send(ReminderChannel channel) async {
    setState(() => _sending = true);
    final payload = _buildPayload();
    if (channel == ReminderChannel.shareSheet) {
      await ref.read(khataSlipShareProvider)(
        payload.messageText,
        subject: 'Payment Reminder — ${widget.shopName}',
      );
    } else {
      final targetUri = channel == ReminderChannel.whatsapp
          ? payload.whatsappUri!
          : payload.smsUri!;
      await ref.read(khataReminderIntentProvider)(targetUri, payload, channel);
    }
    if (!mounted) return;
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final payload = _buildPayload();

    return Padding(
      padding: const EdgeInsets.all(AppTokens.screenMargin),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            l10n.reminderTitle,
            style: Theme.of(context)
                .textTheme
                .titleMedium
                ?.copyWith(fontWeight: FontWeight.w700),
          ),
          if (widget.daysPastDue != null && widget.daysPastDue! > 0) ...<Widget>[
            const SizedBox(height: 4),
            Text(
              'Overdue: ${widget.daysPastDue} days'
              '${widget.riskTierLabel != null ? ' • ${widget.riskTierLabel}' : ''}',
              key: const ValueKey<String>('reminder_overdue_badge'),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: AppColors.danger,
                    fontWeight: FontWeight.w600,
                  ),
            ),
          ],
          const SizedBox(height: AppTokens.spaceSm),
          Wrap(
            spacing: AppTokens.spaceSm,
            children: <Widget>[
              ChoiceChip(
                key: const ValueKey<String>('reminder_lang_en'),
                label: Text(l10n.settingsLangEn),
                selected: _language == ReminderLanguage.english,
                onSelected: (_) =>
                    setState(() => _language = ReminderLanguage.english),
              ),
              ChoiceChip(
                key: const ValueKey<String>('reminder_lang_hi'),
                label: Text(l10n.settingsLangHi),
                selected: _language == ReminderLanguage.hindi,
                onSelected: (_) =>
                    setState(() => _language = ReminderLanguage.hindi),
              ),
            ],
          ),
          const SizedBox(height: AppTokens.spaceMd),
          Container(
            padding: const EdgeInsets.all(AppTokens.spaceMd),
            decoration: BoxDecoration(
              color: AppColors.surfaceMuted,
              borderRadius: BorderRadius.circular(AppTokens.radiusMd),
              border: Border.all(color: AppColors.border),
            ),
            child: SelectableText(
              payload.messageText,
              key: const ValueKey<String>('reminder_preview_text'),
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: AppColors.textPrimary,
                  ),
            ),
          ),
          const SizedBox(height: AppTokens.spaceMd),
          Row(
            children: <Widget>[
              Expanded(
                child: CounterButton(
                  key: const ValueKey<String>('reminder_send_whatsapp_btn'),
                  label: l10n.reminderWhatsAppBtn,
                  icon: Icons.chat_outlined,
                  isLoading: _sending,
                  onPressed: _sending
                      ? null
                      : () => unawaited(_send(ReminderChannel.whatsapp)),
                ),
              ),
              const SizedBox(width: AppTokens.spaceSm),
              Expanded(
                child: CounterButton(
                  key: const ValueKey<String>('reminder_send_sms_btn'),
                  label: l10n.reminderSmsBtn,
                  icon: Icons.sms_outlined,
                  variant: CounterButtonVariant.secondary,
                  onPressed: _sending
                      ? null
                      : () => unawaited(_send(ReminderChannel.sms)),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppTokens.spaceSm),
          Row(
            children: <Widget>[
              Expanded(
                child: CounterButton(
                  key: const ValueKey<String>('reminder_send_share_btn'),
                  label: l10n.actionShare,
                  icon: Icons.share_outlined,
                  variant: CounterButtonVariant.tonal,
                  onPressed: _sending
                      ? null
                      : () => unawaited(_send(ReminderChannel.shareSheet)),
                ),
              ),
              const SizedBox(width: AppTokens.spaceSm),
              IconButton(
                key: const ValueKey<String>('reminder_copy_btn'),
                tooltip: 'Copy',
                constraints: const BoxConstraints(
                  minWidth: AppTokens.minTouchTarget,
                  minHeight: AppTokens.minTouchTarget,
                ),
                onPressed: () {
                  unawaited(
                    Clipboard.setData(ClipboardData(text: payload.messageText)),
                  );
                },
                icon: const Icon(Icons.copy_outlined),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
