// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:barcode_widget/barcode_widget.dart';
import 'package:billbench/app/tokens.dart';
import 'package:billbench/app/widgets/counter_button.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/money/paise_formatter.dart';
import 'package:billbench/domain/payments/upi_uri_builder.dart';
import 'package:billbench/domain/payments/upi_utr_validator.dart';
import 'package:flutter/material.dart';

/// Result returned when the shopkeeper confirms a UPI payment QR prompt (`Phase 168`).
class UpiQrConfirmationResult {
  const UpiQrConfirmationResult({
    required this.confirmed,
    this.utrCode,
  });

  final bool confirmed;
  final String? utrCode;
}

/// Displays an NPCI `upi://pay` payment QR dialog (`F11`, `ADR-009`) and captures
/// an optional 12-digit UTR / reference code when confirmed.
Future<UpiQrConfirmationResult?> showUpiQrCaptureDialog(
  BuildContext context, {
  required String upiId,
  required String shopName,
  required int upiPaise,
  String? transactionNote,
  String? transactionRef,
  String? initialUtr,
}) async {
  final upiUri = UpiUriBuilder.build(
    upiId: upiId,
    payeeName: shopName,
    amountPaise: upiPaise,
    transactionNote: transactionNote,
    transactionRef: transactionRef,
  );

  return showDialog<UpiQrConfirmationResult>(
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
      initialUtr: initialUtr,
    ),
  );
}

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
  final result = await showUpiQrCaptureDialog(
    context,
    upiId: upiId,
    shopName: shopName,
    upiPaise: upiPaise,
    transactionNote: transactionNote,
    transactionRef: transactionRef,
  );
  return result?.confirmed ?? false;
}

/// High-contrast modal showing exact NPCI `upi://pay` QR, optional 12-digit UTR
/// capture, and manual confirmation gate.
class UpiQrDialog extends StatefulWidget {
  const UpiQrDialog({
    required this.upiId,
    required this.shopName,
    required this.upiPaise,
    required this.upiUri,
    required this.transactionNote,
    this.initialUtr,
    super.key,
  });

  final String upiId;
  final String shopName;
  final int upiPaise;
  final String upiUri;
  final String transactionNote;
  final String? initialUtr;

  @override
  State<UpiQrDialog> createState() => _UpiQrDialogState();
}

class _UpiQrDialogState extends State<UpiQrDialog> {
  late final TextEditingController _utrController;
  String? _utrError;

  @override
  void initState() {
    super.initState();
    _utrController = TextEditingController(text: widget.initialUtr ?? '');
  }

  @override
  void dispose() {
    _utrController.dispose();
    super.dispose();
  }

  void _confirmPayment() {
    try {
      final utr = UpiUtrValidator.validateOptional(_utrController.text);
      Navigator.of(context).pop(
        UpiQrConfirmationResult(
          confirmed: true,
          utrCode: utr,
        ),
      );
    } on ValidationFailure catch (err) {
      setState(() {
        _utrError = err.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return AlertDialog(
      key: const ValueKey<String>('upi_qr_dialog'),
      backgroundColor: AppColors.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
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
              widget.shopName,
              style: textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: AppTokens.spaceXs),
            Text(
              'Amount: ${PaiseFormatter.format(widget.upiPaise)}',
              key: const ValueKey<String>('upi_qr_amount_text'),
              style: textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w800,
                color: AppColors.primary,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: AppTokens.spaceMd),
            Container(
              padding: const EdgeInsets.all(AppTokens.spaceSm),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                border: Border.all(color: AppColors.borderSubtle),
              ),
              child: BarcodeWidget(
                key: const ValueKey<String>('upi_qr_barcode'),
                barcode: Barcode.qrCode(),
                data: widget.upiUri,
                width: 156,
                height: 156,
                drawText: false,
              ),
            ),
            const SizedBox(height: AppTokens.spaceSm),
            Text(
              '${widget.transactionNote} • ${widget.upiId}',
              key: const ValueKey<String>('upi_qr_meta_text'),
              style: textTheme.bodySmall?.copyWith(
                color: AppColors.textSecondary,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: AppTokens.spaceSm),
            TextField(
              key: const ValueKey<String>('upi_qr_utr_input'),
              controller: _utrController,
              maxLength: 22,
              textCapitalization: TextCapitalization.characters,
              decoration: InputDecoration(
                labelText: '12-digit UTR / Ref No. (Optional)',
                hintText: 'e.g. 432198765432',
                errorText: _utrError,
                counterText: '',
              ),
              onChanged: (_) {
                if (_utrError != null) {
                  setState(() => _utrError = null);
                }
              },
            ),
            const SizedBox(height: AppTokens.spaceSm),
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
          ],
        ),
      ),
      actions: <Widget>[
        SizedBox(
          width: double.infinity,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              CounterButton.primaryCta(
                key: const ValueKey<String>('upi_qr_confirm_btn'),
                label: 'Payment Received',
                icon: Icons.check_circle_outline,
                onPressed: _confirmPayment,
              ),
              const SizedBox(height: AppTokens.spaceSm),
              CounterButton(
                key: const ValueKey<String>('upi_qr_cancel_btn'),
                label: 'Cancel',
                variant: CounterButtonVariant.secondary,
                onPressed: () => Navigator.of(context).pop(
                  const UpiQrConfirmationResult(confirmed: false),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
