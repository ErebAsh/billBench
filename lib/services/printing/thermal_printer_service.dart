// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/money/paise_formatter.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/services/printing/a4_label_pdf_service.dart';
import 'package:billbench/services/printing/bluetooth_printer_manager.dart';
import 'package:billbench/services/printing/label_printer_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

typedef ReceiptPdfFallbackCallback = Future<void> Function(
  ReceiptPrintPayload receipt,
);

/// Shared Bluetooth thermal transport provider driven by persisted [printerSettingsProvider].
final bluetoothThermalTransportProvider = Provider<BluetoothThermalTransport>(
  (Ref ref) {
    final config = ref.watch(
      printerSettingsProvider.select((PrinterSettingsState state) => state.config),
    );
    final adapter = ref.watch(bluetoothDiscoveryAdapterProvider);
    return adapter.buildTransport(config);
  },
);

/// Active thermal printer protocol provider driven by persisted [printerSettingsProvider].
final thermalProtocolProvider = Provider<ThermalProtocol>(
  (Ref ref) => ref.watch(
    printerSettingsProvider.select(
      (PrinterSettingsState state) => state.config.protocol,
    ),
  ),
);

/// Shared [LabelPrinterService] provider with automatic A4/PDF fallback (`F5`, `F6`).
final labelPrinterServiceProvider = Provider<LabelPrinterService>((Ref ref) {
  return ThermalPrinterService(
    transport: ref.watch(bluetoothThermalTransportProvider),
    protocol: ref.watch(thermalProtocolProvider),
    a4PdfService: ref.watch(a4LabelPdfServiceProvider),
    pdfPrintCallback: ref.watch(a4PdfPrintProvider),
  );
});

/// Hardware transport seam decoupling ESC/POS & TSPL framing from Bluetooth I/O.
abstract interface class BluetoothThermalTransport {
  bool get isConfigured;

  Future<void> sendBytes(
    Uint8List bytes, {
    Duration timeout = const Duration(seconds: 5),
  });
}

/// Default transport before a Bluetooth thermal printer is paired (`F5` fallback).
class UnconfiguredBluetoothTransport implements BluetoothThermalTransport {
  const UnconfiguredBluetoothTransport();

  @override
  bool get isConfigured => false;

  @override
  Future<void> sendBytes(
    Uint8List bytes, {
    Duration timeout = const Duration(seconds: 5),
  }) {
    return Future<void>.error(
      const PeripheralFailure('No Bluetooth thermal printer paired.'),
    );
  }
}

/// Strips control bytes (`< 0x20`, `0x7F`) and normalizes `₹` to `Rs.` so
/// arbitrary shop/item names cannot inject raw ESC/TSPL commands.
String sanitizeThermalText(String raw) {
  final buffer = StringBuffer();
  for (final rune in raw.runes) {
    if (rune == 0x20B9) {
      buffer.write('Rs.');
    } else if (rune == 0x09 || rune == 0x0A || rune == 0x0D) {
      buffer.write(' ');
    } else if (rune >= 0x20 && rune <= 0x7E) {
      buffer.writeCharCode(rune);
    }
  }
  return buffer.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
}

/// Encodes `50 × 25 mm` stickers into TSPL2 commands with Code 128 quiet zones.
abstract final class TsplLabelEncoder {
  /// Encodes [items] for a 203-dpi (`400 × 200 dot`) `50 × 25 mm` label roll.
  static Uint8List encodeBatch(List<A4LabelPdfItem> items) {
    if (items.isEmpty) {
      throw const ValidationFailure('At least one label is required to print.');
    }

    final buffer = StringBuffer();
    for (final item in items) {
      final code = sanitizeThermalText(item.code);
      if (code.isEmpty) {
        throw const ValidationFailure('Label barcode cannot be empty.');
      }

      final shop = _escapeQuoted(
        _truncate(sanitizeThermalText(item.shopName).toUpperCase(), 24),
      );
      final title = _escapeQuoted(
        _truncate(sanitizeThermalText(item.productName), 24),
      );
      final qtyText = item.qty == null
          ? 'Static Pack'
          : QuantityFormatter.format(item.qty!, item.unit);
      final priceText = sanitizeThermalText(
        PaiseFormatter.format(item.pricePaise, useGrouping: false),
      );
      final detailLine = _escapeQuoted('$qtyText  $priceText');
      final dateText = _escapeQuoted(AppDates.formatDisplayDate(item.packedAt));

      buffer
        ..write('SIZE 50 mm,25 mm\r\n')
        ..write('GAP 2 mm,0 mm\r\n')
        ..write('DIRECTION 1\r\n')
        ..write('CLS\r\n')
        ..write('TEXT 24,14,"1",0,1,1,"$shop"\r\n')
        ..write('TEXT 264,14,"1",0,1,1,"$dateText"\r\n')
        ..write('TEXT 24,38,"2",0,1,1,"$title"\r\n')
        ..write('TEXT 24,66,"2",0,1,1,"$detailLine"\r\n')
        // `x = 24` dots (~3 mm at 203 dpi) preserves blank Code 128 quiet zone.
        ..write('BARCODE 24,96,"128",64,1,0,2,4,"${_escapeQuoted(code)}"\r\n')
        ..write('PRINT 1,1\r\n');
    }

    return Uint8List.fromList(latin1.encode(buffer.toString()));
  }

  static String _escapeQuoted(String value) => value.replaceAll('"', "'");

  static String _truncate(String value, int maxLen) =>
      value.length <= maxLen ? value : value.substring(0, maxLen);
}

/// Encodes `50 × 25 mm` labels and POS receipts into ESC/POS command frames.
abstract final class EscPosEncoder {
  static const List<int> _escInit = <int>[0x1B, 0x40];
  static const List<int> _alignLeft = <int>[0x1B, 0x61, 0x00];
  static const List<int> _alignCenter = <int>[0x1B, 0x61, 0x01];
  static const List<int> _boldOn = <int>[0x1B, 0x45, 0x01];
  static const List<int> _boldOff = <int>[0x1B, 0x45, 0x00];
  static const List<int> _hriBelow = <int>[0x1D, 0x48, 0x02];
  static const List<int> _barcodeHeight = <int>[0x1D, 0x68, 64];
  static const List<int> _barcodeWidth = <int>[0x1D, 0x77, 2];
  static const List<int> _feed3 = <int>[0x1B, 0x64, 3];
  static const List<int> _partialCut = <int>[0x1D, 0x56, 66, 0];

  /// Encodes [items] as ESC/POS sticker frames with Code 128 Code Set B (`GS k 73`).
  static Uint8List encodeLabels(List<A4LabelPdfItem> items) {
    if (items.isEmpty) {
      throw const ValidationFailure('At least one label is required to print.');
    }

    final bytes = BytesBuilder();
    for (final item in items) {
      final code = sanitizeThermalText(item.code);
      if (code.isEmpty) {
        throw const ValidationFailure('Label barcode cannot be empty.');
      }

      final shop = sanitizeThermalText(item.shopName).toUpperCase();
      final product = sanitizeThermalText(item.productName);
      final qtyText = item.qty == null
          ? 'Static Pack'
          : QuantityFormatter.format(item.qty!, item.unit);
      final priceText = sanitizeThermalText(
        PaiseFormatter.format(item.pricePaise, useGrouping: false),
      );

      bytes
        ..add(_escInit)
        ..add(_alignCenter)
        ..add(_boldOn)
        ..add(ascii.encode('$shop\n'))
        ..add(_boldOff)
        ..add(_alignLeft)
        ..add(ascii.encode('$product\n'))
        ..add(ascii.encode('$qtyText  $priceText\n'))
        ..add(_alignCenter)
        ..add(_hriBelow)
        ..add(_barcodeHeight)
        ..add(_barcodeWidth)
        ..add(_encodeCode128SetB(code))
        ..add(_feed3)
        ..add(_partialCut);
    }
    return bytes.toBytes();
  }

  /// Encodes a finalized bill receipt into ESC/POS 58 mm thermal commands.
  static Uint8List encodeReceipt(ReceiptPrintPayload receipt) {
    final bytes = BytesBuilder()
      ..add(_escInit)
      ..add(_alignCenter)
      ..add(_boldOn)
      ..add(ascii.encode('${sanitizeThermalText(receipt.shopName)}\n'))
      ..add(_boldOff)
      ..add(_alignLeft)
      ..add(
        ascii.encode(
          'Bill: ${sanitizeThermalText(receipt.billNo)}  '
          '${AppDates.formatDisplayDate(receipt.createdAt)}\n',
        ),
      )
      ..add(ascii.encode('--------------------------------\n'));

    for (final line in receipt.lines) {
      final name = sanitizeThermalText(line.name);
      final qty = sanitizeThermalText(line.qtyLabel);
      final total = sanitizeThermalText(
        PaiseFormatter.format(line.lineTotalPaise, useGrouping: false),
      );
      bytes.add(ascii.encode('$name ($qty)  $total\n'));
    }

    bytes.add(ascii.encode('--------------------------------\n'));
    final subtotal = sanitizeThermalText(
      PaiseFormatter.format(receipt.subtotalPaise, useGrouping: false),
    );
    bytes.add(ascii.encode('Subtotal: $subtotal\n'));
    if (receipt.discountPaise > 0) {
      final discount = sanitizeThermalText(
        PaiseFormatter.format(receipt.discountPaise, useGrouping: false),
      );
      bytes.add(ascii.encode('Discount: -$discount\n'));
    }
    final total = sanitizeThermalText(
      PaiseFormatter.format(receipt.totalPaise, useGrouping: false),
    );
    bytes
      ..add(_boldOn)
      ..add(ascii.encode('TOTAL: $total\n'))
      ..add(_boldOff)
      ..add(ascii.encode('${sanitizeThermalText(receipt.tenderSummary)}\n'))
      ..add(_feed3)
      ..add(_partialCut);

    return bytes.toBytes();
  }

  static List<int> _encodeCode128SetB(String code) {
    final codeBytes = ascii.encode(code);
    final payload = <int>[0x7B, 0x42, ...codeBytes]; // `{B` + Code 128 data
    return <int>[0x1D, 0x6B, 73, payload.length, ...payload];
  }
}

/// Bluetooth thermal printer service (`50 × 25 mm` TSPL / ESC-POS) that
/// transparently falls back to PDF (`F5`) on disconnect, timeout, or unpaired state.
class ThermalPrinterService implements LabelPrinterService {
  ThermalPrinterService({
    required this.transport,
    required this.protocol,
    required this.a4PdfService,
    required this.pdfPrintCallback,
    this.receiptPdfFallback,
    this.sendTimeout = defaultSendTimeout,
  });

  static const Duration defaultSendTimeout = Duration(seconds: 5);

  final BluetoothThermalTransport transport;
  final ThermalProtocol protocol;
  final A4LabelPdfService a4PdfService;
  final A4PdfPrintCallback pdfPrintCallback;
  final ReceiptPdfFallbackCallback? receiptPdfFallback;
  final Duration sendTimeout;

  @override
  Future<PrintExecutionResult> printLabels(List<A4LabelPdfItem> labels) async {
    if (labels.isEmpty) {
      throw const ValidationFailure('At least one label is required to print.');
    }

    final frame = protocol == ThermalProtocol.tspl
        ? TsplLabelEncoder.encodeBatch(labels)
        : EscPosEncoder.encodeLabels(labels);

    if (!transport.isConfigured) {
      await _fallbackLabelsToPdf(labels);
      return const PrintExecutionResult(
        channel: PrintOutputChannel.pdfFallback,
        fallbackReason: 'Bluetooth printer not paired; opened A4 PDF instead.',
      );
    }

    try {
      await transport.sendBytes(frame, timeout: sendTimeout);
      return const PrintExecutionResult(channel: PrintOutputChannel.thermal);
    } on TimeoutException {
      await _fallbackLabelsToPdf(labels);
      return const PrintExecutionResult(
        channel: PrintOutputChannel.pdfFallback,
        fallbackReason: 'Bluetooth printer timed out; opened A4 PDF instead.',
      );
    } catch (_) {
      await _fallbackLabelsToPdf(labels);
      return const PrintExecutionResult(
        channel: PrintOutputChannel.pdfFallback,
        fallbackReason: 'Bluetooth printer disconnected; opened A4 PDF instead.',
      );
    }
  }

  @override
  Future<PrintExecutionResult> printReceipt(ReceiptPrintPayload receipt) async {
    final frame = EscPosEncoder.encodeReceipt(receipt);

    if (!transport.isConfigured) {
      await _fallbackReceiptToPdf(receipt);
      return const PrintExecutionResult(
        channel: PrintOutputChannel.pdfFallback,
        fallbackReason: 'Bluetooth printer not paired; opened PDF receipt instead.',
      );
    }

    try {
      await transport.sendBytes(frame, timeout: sendTimeout);
      return const PrintExecutionResult(channel: PrintOutputChannel.thermal);
    } on TimeoutException {
      await _fallbackReceiptToPdf(receipt);
      return const PrintExecutionResult(
        channel: PrintOutputChannel.pdfFallback,
        fallbackReason: 'Bluetooth printer timed out; opened PDF receipt instead.',
      );
    } catch (_) {
      await _fallbackReceiptToPdf(receipt);
      return const PrintExecutionResult(
        channel: PrintOutputChannel.pdfFallback,
        fallbackReason:
            'Bluetooth printer disconnected; opened PDF receipt instead.',
      );
    }
  }

  Future<void> _fallbackLabelsToPdf(List<A4LabelPdfItem> labels) async {
    final pdfBytes = await a4PdfService.buildPdf(labels);
    await pdfPrintCallback(pdfBytes, 'BillBench Labels');
  }

  Future<void> _fallbackReceiptToPdf(ReceiptPrintPayload receipt) async {
    if (receiptPdfFallback != null) {
      await receiptPdfFallback!(receipt);
      return;
    }

    final doc = pw.Document()
      ..addPage(
        pw.Page(
          pageFormat: PdfPageFormat.roll80,
          build: (pw.Context _) => pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text(
                sanitizeThermalText(receipt.shopName),
                style: pw.TextStyle(fontWeight: pw.FontWeight.bold),
              ),
              pw.Text('Bill: ${sanitizeThermalText(receipt.billNo)}'),
              pw.Divider(),
              for (final line in receipt.lines)
                pw.Text(
                  '${sanitizeThermalText(line.name)} (${sanitizeThermalText(line.qtyLabel)}) '
                  '${sanitizeThermalText(PaiseFormatter.format(line.lineTotalPaise, useGrouping: false))}',
                ),
              pw.Divider(),
              pw.Text(
                'TOTAL: ${sanitizeThermalText(PaiseFormatter.format(receipt.totalPaise, useGrouping: false))}',
              ),
              pw.Text(sanitizeThermalText(receipt.tenderSummary)),
            ],
          ),
        ),
      );
    final bytes = await doc.save();
    await pdfPrintCallback(bytes, 'BillBench Receipt ${receipt.billNo}');
  }
}
