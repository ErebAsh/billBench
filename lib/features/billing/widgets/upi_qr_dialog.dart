// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:barcode_widget/barcode_widget.dart';
import 'package:billbench/app/tokens.dart';
import 'package:billbench/app/widgets/counter_button.dart';
import 'package:billbench/core/money/paise_formatter.dart';
import 'package:billbench/domain/payments/upi_uri_builder.dart';
import 'package:flutter/material.dart';

/// Displays an NPCI `upi://pay` payment QR dialog (`F11`, `ADR-009`) and resolves
/// `true` only after the shopkeeper verifies receipt and taps **Payment Received**.
Future<bool> showUpiQrDialog(
  BuildContext context, {
  required String upiId,
  required String shopName,
  required int upiPaise,
  String? transactionNote,
  String? transactionRef,
}) async {
  final upiUri = UpiUriBuilder.build(
    upiId: upiId,
    payeeName: shopName,
    amountPaise: upiPaise,
    transactionNote: transactionNote,
    transactionRef: transactionRef,
  );

  final confirmed = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (BuildContext _) => UpiQrDialog(
      upiId: upiId.trim(),
      shopName: shopName.trim(),
      upiPaise: upiPaise,
      upiUri: upiUri,
      transactionNote: transactionNote?.trim().isNotEmpty == true
          ? transactionNote!.trim()
          : 'BillBench Payment',
    ),
  );
  return confirmed ?? false;
}

/// High-contrast modal showing exact NPCI `upi://pay` QR and manual confirmation gate.
class UpiQrDialog extends StatelessWidget {
  const UpiQrDialog({
    required this.upiId,
    required this.shopName,
    required this.upiPaise,
    required this.upiUri,
    required this.transactionNote,
    super.key,
  });

  final String upiId;
  final String shopName;
  final int upiPaise;
  final String upiUri;
  final String transactionNote;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return AlertDialog(
      key: const ValueKey<String>('upi_qr_dialog'),
      insetPadding: const EdgeInsets.symmetric(
        horizontal: AppTokens.screenMargin,
        vertical: AppTokens.spaceLg,
      ),
      title: const Text('Scan to Pay via UPI'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              shopName,
              style: textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: AppTokens.spaceXs),
            Text(
              'Amount: ${PaiseFormatter.format(upiPaise)}',
              key: const ValueKey<String>('upi_qr_amount_text'),
              style: textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w800,
                color: AppColors.primary,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: AppTokens.spaceMd),
            Container(
              padding: const EdgeInsets.all(AppTokens.spaceMd),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                border: Border.all(color: AppColors.borderSubtle),
              ),
              child: BarcodeWidget(
                key: const ValueKey<String>('upi_qr_barcode'),
                barcode: Barcode.qrCode(),
                data: upiUri,
                width: 184,
                height: 184,
                drawText: false,
              ),
            ),
            const SizedBox(height: AppTokens.spaceSm),
            Text(
              '$transactionNote • $upiId',
              key: const ValueKey<String>('upi_qr_meta_text'),
              style: textTheme.bodySmall?.copyWith(
                color: AppColors.textSecondary,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: AppTokens.spaceMd),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(AppTokens.spaceSm),
              decoration: BoxDecoration(
                color: AppColors.warningSoft,
                borderRadius: BorderRadius.circular(AppTokens.radiusSm),
                border: Border.all(color: AppColors.warningBorder),
              ),
              child: Text(
                'Verify credit in your UPI app before tapping Payment Received.',
                style: textTheme.bodySmall?.copyWith(
                  color: AppColors.textPrimary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(height: AppTokens.spaceMd),
            SizedBox(
              width: double.infinity,
              child: CounterButton.primaryCta(
                key: const ValueKey<String>('upi_qr_confirm_btn'),
                label: 'Payment Received',
                icon: Icons.check_circle_outline,
                onPressed: () => Navigator.of(context).pop(true),
              ),
            ),
            const SizedBox(height: AppTokens.spaceSm),
            SizedBox(
              width: double.infinity,
              child: CounterButton(
                key: const ValueKey<String>('upi_qr_cancel_btn'),
                label: 'Cancel',
                variant: CounterButtonVariant.secondary,
                onPressed: () => Navigator.of(context).pop(false),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
