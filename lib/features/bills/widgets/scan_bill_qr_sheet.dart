// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:barcode_widget/barcode_widget.dart';
import 'package:billbench/app/tokens.dart';
import 'package:billbench/app/widgets/counter_button.dart';
import 'package:billbench/core/money/paise_formatter.dart';
import 'package:billbench/data/repositories/bill_repository.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/domain/digital_bill/fragment_codec.dart';
import 'package:billbench/services/printing/bill_receipt_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Opens [ScanBillQrSheet] rendering either a scannable `#`-fragment Digital Bill QR
/// (`B1`, `SECURITY.md §3.3`) or an automatic file-share fallback for 30+ items (`B6`).
Future<void> showScanBillQrSheet(
  BuildContext context, {
  required SavedBillSummary summary,
  ShopProfile? shop,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (BuildContext _) => ScanBillQrSheet(
      summary: summary,
      shop: shop,
    ),
  );
}

/// Customer Digital Bill QR / `B6` Long-Bill File Fallback modal (`Wireframe §10 8A`).
class ScanBillQrSheet extends ConsumerStatefulWidget {
  const ScanBillQrSheet({
    required this.summary,
    this.shop,
    super.key,
  });

  final SavedBillSummary summary;
  final ShopProfile? shop;

  @override
  ConsumerState<ScanBillQrSheet> createState() => _ScanBillQrSheetState();
}

class _ScanBillQrSheetState extends ConsumerState<ScanBillQrSheet> {
  bool _busy = false;
  String? _statusMessage;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final activeShop =
        widget.shop ?? ref.watch(shopProfileProvider).asData?.value;
    final shopName = activeShop?.name ?? 'BillBench Shop';

    final payload = BillReceiptFormatter.toDigitalBillPayload(
      widget.summary,
      shopName: shopName,
      shopPhone: activeShop?.phone,
      shopAddress: activeShop?.address,
      shopUpiId: activeShop?.upiId,
    );
    final encoded = FragmentCodec.encode(payload);

    return SafeArea(
      key: const ValueKey<String>('scan_bill_qr_sheet'),
      top: false,
      child: Padding(
        padding: const EdgeInsets.all(AppTokens.screenMargin),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Customer Digital Bill QR',
                      style: textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                  IconButton(
                    constraints: const BoxConstraints(
                      minWidth: AppTokens.minTouchTarget,
                      minHeight: AppTokens.minTouchTarget,
                    ),
                    icon: const Icon(Icons.close),
                    tooltip: 'Close',
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: AppTokens.spaceXs),
              Text(
                'Bill #${widget.summary.bill.billNo} • ${PaiseFormatter.format(widget.summary.bill.totalPaise)}',
                style: textTheme.bodyMedium?.copyWith(
                  color: AppColors.textSecondary,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: AppTokens.spaceMd),
              if (encoded.requiresFileFallback) ...[
                Container(
                  key: const ValueKey<String>('bill_qr_too_long_notice'),
                  padding: const EdgeInsets.all(AppTokens.spaceMd),
                  decoration: BoxDecoration(
                    color: AppColors.warningSoft,
                    borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                    border: Border.all(color: AppColors.warningBorder),
                  ),
                  child: Text(
                    'Bill too long for QR (${encoded.itemCount} items). '
                    'Share PDF or formatted text directly instead.',
                    style: textTheme.bodyMedium?.copyWith(
                      color: AppColors.textPrimary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(height: AppTokens.spaceMd),
                CounterButton.primaryCta(
                  key: const ValueKey<String>('bill_qr_fallback_pdf_btn'),
                  label: 'Share PDF',
                  icon: Icons.picture_as_pdf_outlined,
                  isLoading: _busy,
                  onPressed: _busy
                      ? null
                      : () => unawaited(_sharePdf(activeShop, shopName)),
                ),
                const SizedBox(height: AppTokens.spaceSm),
                CounterButton(
                  key: const ValueKey<String>('bill_qr_fallback_text_btn'),
                  label: 'Share Text',
                  icon: Icons.text_snippet_outlined,
                  variant: CounterButtonVariant.secondary,
                  onPressed: _busy
                      ? null
                      : () => unawaited(_shareText(activeShop, shopName)),
                ),
              ] else ...[
                Center(
                  child: Container(
                    padding: const EdgeInsets.all(AppTokens.spaceMd),
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                      border: Border.all(color: AppColors.borderSubtle),
                    ),
                    child: BarcodeWidget(
                      key: const ValueKey<String>('bill_digital_qr_barcode'),
                      barcode: Barcode.qrCode(),
                      data: encoded.url,
                      width: 204,
                      height: 204,
                      drawText: false,
                    ),
                  ),
                ),
                const SizedBox(height: AppTokens.spaceSm),
                Text(
                  'Customer scans to view itemized receipt in browser '
                  '(zero backend data & zero customer phone/Khata due in link).',
                  style: textTheme.bodySmall?.copyWith(
                    color: AppColors.textSecondary,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: AppTokens.spaceMd),
                CounterButton(
                  key: const ValueKey<String>('bill_qr_share_link_btn'),
                  label: 'Share Digital Bill Link',
                  icon: Icons.link,
                  variant: CounterButtonVariant.secondary,
                  onPressed: _busy
                      ? null
                      : () => unawaited(_shareLink(encoded.url, shopName)),
                ),
              ],
              if (_statusMessage != null) ...[
                const SizedBox(height: AppTokens.spaceSm),
                Text(
                  _statusMessage!,
                  style: textTheme.bodySmall?.copyWith(
                    color: AppColors.danger,
                  ),
                  textAlign: TextAlign.center,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _shareLink(String url, String shopName) async {
    try {
      await ref.read(billTextShareProvider)(
        url,
        subject: 'Bill #${widget.summary.bill.billNo} — $shopName',
      );
    } on MissingPluginException {
      if (!mounted) return;
      setState(() {
        _statusMessage = 'Sharing is unavailable on this platform.';
      });
    }
  }

  Future<void> _sharePdf(ShopProfile? activeShop, String shopName) async {
    setState(() {
      _busy = true;
      _statusMessage = null;
    });
    try {
      final bytes =
          await ref.read(billReceiptPdfServiceProvider).buildReceiptPdf(
                widget.summary,
                shopName: shopName,
                shopPhone: activeShop?.phone,
                shopAddress: activeShop?.address,
              );
      await ref.read(billPdfShareProvider)(
        bytes,
        'bill_${widget.summary.bill.billNo}.pdf',
      );
    } on MissingPluginException {
      if (!mounted) return;
      setState(() {
        _statusMessage = 'Sharing is unavailable on this platform.';
      });
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
        });
      }
    }
  }

  Future<void> _shareText(ShopProfile? activeShop, String shopName) async {
    try {
      final text = BillReceiptFormatter.formatPlainText(
        widget.summary,
        shopName: shopName,
        shopPhone: activeShop?.phone,
        shopAddress: activeShop?.address,
      );
      await ref.read(billTextShareProvider)(
        text,
        subject: 'Bill #${widget.summary.bill.billNo} — $shopName',
      );
    } on MissingPluginException {
      if (!mounted) return;
      setState(() {
        _statusMessage = 'Sharing is unavailable on this platform.';
      });
    }
  }
}
