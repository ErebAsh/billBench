// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/services/printing/a4_label_pdf_service.dart';

/// Supported thermal command languages for `50 × 25 mm` labels & receipts (`F6`).
enum ThermalProtocol {
  tspl,
  escPos,
}

/// Output channel selected at runtime after hardware availability checks (`AG-4`).
enum PrintOutputChannel {
  thermal,
  pdfFallback,
}

/// Result returned by [LabelPrinterService] operations, surfacing whether a
/// Bluetooth disconnect/timeout triggered the automatic PDF fallback (`F5`).
class PrintExecutionResult {
  const PrintExecutionResult({
    required this.channel,
    this.fallbackReason,
  });

  final PrintOutputChannel channel;
  final String? fallbackReason;

  bool get usedPdfFallback => channel == PrintOutputChannel.pdfFallback;
}

/// Single bill line item formatted for thermal or PDF receipt printing.
class ReceiptPrintLine {
  const ReceiptPrintLine({
    required this.name,
    required this.qtyLabel,
    required this.lineTotalPaise,
  });

  final String name;
  final String qtyLabel;
  final int lineTotalPaise;
}

/// Complete finalized bill payload for thermal receipt printing.
class ReceiptPrintPayload {
  const ReceiptPrintPayload({
    required this.shopName,
    required this.billNo,
    required this.createdAt,
    required this.lines,
    required this.subtotalPaise,
    required this.discountPaise,
    required this.totalPaise,
    required this.tenderSummary,
  });

  final String shopName;
  final String billNo;
  final DateTime createdAt;
  final List<ReceiptPrintLine> lines;
  final int subtotalPaise;
  final int discountPaise;
  final int totalPaise;
  final String tenderSummary;
}

/// Abstraction over Bluetooth thermal printers with automatic PDF fallback (`F5`, `F6`).
abstract interface class LabelPrinterService {
  Future<PrintExecutionResult> printLabels(List<A4LabelPdfItem> labels);

  Future<PrintExecutionResult> printReceipt(ReceiptPrintPayload receipt);
}
