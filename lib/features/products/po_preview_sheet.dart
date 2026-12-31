// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/app/tokens.dart';
import 'package:billbench/app/widgets/counter_button.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/money/paise_formatter.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/services/printer/purchase_order_pdf_service.dart';
import 'package:billbench/services/printing/a4_label_pdf_service.dart';
import 'package:billbench/services/printing/thermal_printer_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Interactive bilingual Supplier Purchase Order preview sheet supporting A4 PDF,
/// 80mm thermal roll PDF, Bluetooth ESC/POS printing, and OS file sharing (`Phase 163`).
class PoPreviewSheet extends ConsumerStatefulWidget {
  const PoPreviewSheet({
    required this.draft,
    super.key,
  });

  final PurchaseOrderDraft draft;

  static Future<void> show(
    BuildContext context, {
    required PurchaseOrderDraft draft,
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
      builder: (_) => PoPreviewSheet(draft: draft),
    );
  }

  @override
  ConsumerState<PoPreviewSheet> createState() => _PoPreviewSheetState();
}

class _PoPreviewSheetState extends ConsumerState<PoPreviewSheet> {
  PurchaseOrderSheetFormat _format = PurchaseOrderSheetFormat.a4;
  late bool _bilingualHindi;
  bool _isBusy = false;
  String? _statusMessage;

  @override
  void initState() {
    super.initState();
    _bilingualHindi = widget.draft.bilingualHindi;
  }

  PurchaseOrderDraft get _activeDraft =>
      widget.draft.copyWith(bilingualHindi: _bilingualHindi);

  Future<void> _handlePrint() async {
    if (_isBusy) return;
    setState(() {
      _isBusy = true;
      _statusMessage = null;
    });
    try {
      final draft = _activeDraft;
      if (_format == PurchaseOrderSheetFormat.roll80mm) {
        final transport = ref.read(bluetoothThermalTransportProvider);
        if (transport.isConfigured) {
          try {
            final escPosBytes = PurchaseOrderPdfService.encodeThermalEscPos(
              draft,
            );
            await transport.sendBytes(escPosBytes);
            if (!mounted) return;
            setState(() {
              _statusMessage =
                  'Sent 80mm PO slip (${draft.poNumber}) to thermal printer.';
            });
            return;
          } catch (_) {
            // Fall through to 80mm roll PDF spooler if thermal send fails.
          }
        }
      }

      final pdfBytes = await ref
          .read(purchaseOrderPdfServiceProvider)
          .buildPdf(draft, format: _format);
      await ref.read(a4PdfPrintProvider)(pdfBytes, 'PO_${draft.poNumber}.pdf');
      if (!mounted) return;
      setState(() {
        _statusMessage =
            'Opened ${_format.label} print preview for ${draft.poNumber}.';
      });
    } on AppFailure catch (err) {
      if (!mounted) return;
      setState(() => _statusMessage = err.message);
    } catch (err) {
      if (!mounted) return;
      setState(() => _statusMessage = 'Could not generate PO: $err');
    } finally {
      if (mounted) {
        setState(() => _isBusy = false);
      }
    }
  }

  Future<void> _handleSharePdf() async {
    if (_isBusy) return;
    setState(() {
      _isBusy = true;
      _statusMessage = null;
    });
    try {
      final draft = _activeDraft;
      final pdfBytes = await ref
          .read(purchaseOrderPdfServiceProvider)
          .buildPdf(draft, format: _format);
      await ref.read(a4PdfShareProvider)(pdfBytes, 'PO_${draft.poNumber}.pdf');
      if (!mounted) return;
      setState(() {
        _statusMessage =
            'Prepared ${_format.label} PDF for ${draft.supplierName}.';
      });
    } on AppFailure catch (err) {
      if (!mounted) return;
      setState(() => _statusMessage = err.message);
    } catch (err) {
      if (!mounted) return;
      setState(() => _statusMessage = 'Could not share PO PDF: $err');
    } finally {
      if (mounted) {
        setState(() => _isBusy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final draft = _activeDraft;
    final summary = PurchaseOrderPdfService.computeSummary(draft);

    return ConstrainedBox(
      key: const ValueKey<String>('po_preview_sheet'),
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.88,
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppTokens.screenMargin),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        _bilingualHindi
                            ? 'Purchase Order • क्रय आदेश'
                            : 'Purchase Order',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.titleMedium?.copyWith(
                          color: AppColors.textPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        '${draft.poNumber} • ${AppDates.formatDisplayDate(draft.issuedAt)}',
                        style: textTheme.bodySmall?.copyWith(
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  key: const ValueKey<String>('po_preview_close_btn'),
                  tooltip: 'Close',
                  constraints: const BoxConstraints(
                    minWidth: AppTokens.minTouchTarget,
                    minHeight: AppTokens.minTouchTarget,
                  ),
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
            const SizedBox(height: AppTokens.spaceSm),
            Container(
              padding: const EdgeInsets.all(AppTokens.spaceMd),
              decoration: BoxDecoration(
                color: AppColors.background,
                borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                border: Border.all(color: AppColors.borderSubtle),
              ),
              child: Row(
                children: <Widget>[
                  const Icon(
                    Icons.local_shipping_outlined,
                    color: AppColors.primary,
                  ),
                  const SizedBox(width: AppTokens.spaceSm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          draft.supplierName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          '${summary.totalLineCount} SKUs • Est. Total ${PaiseFormatter.format(summary.grandTotalPaise)}',
                          key: const ValueKey<String>('po_preview_total_text'),
                          style: textTheme.bodySmall?.copyWith(
                            color: AppColors.primary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppTokens.spaceSm),
            Wrap(
              spacing: AppTokens.spaceXs,
              runSpacing: AppTokens.spaceXs,
              children: <Widget>[
                ...PurchaseOrderSheetFormat.values.map(
                  (PurchaseOrderSheetFormat fmt) => ChoiceChip(
                    key: ValueKey<String>('po_format_${fmt.name}'),
                    label: Text(fmt.label),
                    selected: _format == fmt,
                    onSelected: (_) => setState(() => _format = fmt),
                  ),
                ),
                FilterChip(
                  key: const ValueKey<String>('po_bilingual_chip'),
                  label: const Text('EN + हिंदी'),
                  selected: _bilingualHindi,
                  onSelected: (bool v) => setState(() => _bilingualHindi = v),
                ),
              ],
            ),
            if (_statusMessage != null) ...<Widget>[
              const SizedBox(height: AppTokens.spaceSm),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppTokens.spaceMd,
                  vertical: AppTokens.spaceSm,
                ),
                decoration: BoxDecoration(
                  color: AppColors.infoSoft,
                  borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                  border: Border.all(color: AppColors.infoBorder),
                ),
                child: Text(
                  _statusMessage!,
                  key: const ValueKey<String>('po_preview_status_text'),
                  style: textTheme.bodySmall?.copyWith(
                    color: AppColors.info,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
            const SizedBox(height: AppTokens.spaceSm),
            Flexible(
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: summary.lines.length,
                separatorBuilder: (_, _) =>
                    const Divider(height: 1, color: AppColors.borderSubtle),
                itemBuilder: (BuildContext context, int idx) {
                  final computed = summary.lines[idx];
                  final item = computed.input;
                  final qtyStr = QuantityFormatter.format(
                    item.requestedQty,
                    item.unit,
                  );
                  final costStr =
                      '${PaiseFormatter.format(item.lastCostPaise)}${item.unit.rateSuffix}';
                  final totalStr = PaiseFormatter.format(computed.lineTotalPaise);

                  return Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: AppTokens.spaceSm,
                    ),
                    child: Row(
                      children: <Widget>[
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(
                                item.productName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: textTheme.bodyMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                              Text(
                                '${item.skuCode} • Pack: ${item.effectivePackLabel} • $costStr',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: textTheme.bodySmall?.copyWith(
                                  color: AppColors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: AppTokens.spaceSm),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: <Widget>[
                            Text(
                              qtyStr,
                              style: textTheme.labelLarge?.copyWith(
                                fontWeight: FontWeight.w700,
                                color: AppColors.textPrimary,
                              ),
                            ),
                            Text(
                              totalStr,
                              style: textTheme.bodySmall?.copyWith(
                                color: AppColors.primary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: AppTokens.spaceMd),
            Row(
              children: <Widget>[
                Expanded(
                  child: CounterButton(
                    key: const ValueKey<String>('po_share_pdf_btn'),
                    label: 'Share PDF',
                    icon: Icons.share_outlined,
                    variant: CounterButtonVariant.secondary,
                    isLoading: _isBusy,
                    onPressed: () => unawaited(_handleSharePdf()),
                  ),
                ),
                const SizedBox(width: AppTokens.spaceSm),
                Expanded(
                  child: CounterButton(
                    key: const ValueKey<String>('po_print_btn'),
                    label: _format == PurchaseOrderSheetFormat.roll80mm
                        ? 'Print 80mm'
                        : 'Print A4',
                    icon: Icons.print_outlined,
                    variant: CounterButtonVariant.primary,
                    isLoading: _isBusy,
                    onPressed: () => unawaited(_handlePrint()),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
