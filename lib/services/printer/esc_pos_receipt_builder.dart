// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:convert';
import 'dart:typed_data';

import 'package:billbench/core/money/paise_formatter.dart';
import 'package:billbench/domain/payments/upi_uri_builder.dart';

enum ReceiptPaperWidth {
  mm58(32),
  mm80(48);

  const ReceiptPaperWidth(this.columns);
  final int columns;
}

class ReceiptLine {
  const ReceiptLine({
    required this.name,
    required this.qtyLabel,
    required this.totalPaise,
  });

  final String name;
  final String qtyLabel;
  final int totalPaise;
}

class ReceiptPayload {
  const ReceiptPayload({
    required this.shopName,
    this.shopPhone,
    required this.billNo,
    required this.dateLabel,
    required this.lines,
    required this.totalPaise,
    this.cashPaise = 0,
    this.upiPaise = 0,
    this.khataPaise = 0,
    this.upiId,
    this.upiQrUri,
  });

  final String shopName;
  final String? shopPhone;
  final String billNo;
  final String dateLabel;
  final List<ReceiptLine> lines;
  final int totalPaise;
  final int cashPaise;
  final int upiPaise;
  final int khataPaise;
  final String? upiId;
  final String? upiQrUri;
}

/// Single barcode label specification for ESC/POS batch printing (`Phase 89`).
class EscPosBarcodeLabel {
  const EscPosBarcodeLabel({
    required this.code,
    required this.title,
    required this.pricePaise,
    this.qtyLabel,
    this.copies = 1,
  });

  final String code;
  final String title;
  final int pricePaise;
  final String? qtyLabel;
  final int copies;
}

/// Builds raw ESC/POS byte streams for 58 mm (32-col) and 80 mm (48-col)
/// thermal receipts (with optional `GS ( k` UPI QR) and Code 128 barcode batches (`Phase 89`).
class EscPosReceiptBuilder {
  const EscPosReceiptBuilder._();

  static const List<int> _initCmd = <int>[0x1B, 0x40];
  static const List<int> _alignCenter = <int>[0x1B, 0x61, 0x01];
  static const List<int> _alignLeft = <int>[0x1B, 0x61, 0x00];
  static const List<int> _boldOn = <int>[0x1B, 0x45, 0x01];
  static const List<int> _boldOff = <int>[0x1B, 0x45, 0x00];
  static const List<int> _cutCmd = <int>[0x1D, 0x56, 0x42, 0x00];

  /// Formats a two-column line padded with spaces to exact [width] characters (`32` or `48`).
  static String formatTwoColumn(String left, String right, int width) {
    if (right.length >= width) {
      return right.substring(0, width);
    }
    final maxLeft = (width - right.length - 1).clamp(1, width);
    final clippedLeft =
        left.length > maxLeft ? left.substring(0, maxLeft) : left;
    final spaces = (width - clippedLeft.length - right.length).clamp(1, width);
    return '$clippedLeft${' ' * spaces}$right';
  }

  /// Resolves explicit [ReceiptPayload.upiQrUri] or builds an NPCI `upi://pay`
  /// URI when [ReceiptPayload.upiId] is set and due/UPI amount is positive.
  static String? resolveUpiQrPayload(ReceiptPayload payload) {
    final explicit = payload.upiQrUri?.trim();
    if (explicit != null && explicit.isNotEmpty) {
      return explicit;
    }
    final cleanUpi = payload.upiId?.trim() ?? '';
    if (cleanUpi.isEmpty) return null;
    final amountPaise = payload.upiPaise > 0
        ? payload.upiPaise
        : (payload.totalPaise > 0 ? payload.totalPaise : 0);
    if (amountPaise <= 0) return null;
    return UpiUriBuilder.build(
      upiId: cleanUpi,
      payeeName: payload.shopName,
      amountPaise: amountPaise,
      transactionNote: 'Bill ${payload.billNo}',
    );
  }

  /// Builds native ESC/POS `GS ( k` QR Code commands (`Model 2`, ECC `M`).
  static Uint8List buildQrCommands(
    String data, {
    int moduleSize = 6,
  }) {
    final encoded = utf8.encode(data);
    final storeLen = encoded.length + 3;
    final pL = storeLen & 0xFF;
    final pH = (storeLen >> 8) & 0xFF;
    final clampedSize = moduleSize.clamp(3, 16);

    final out = BytesBuilder(copy: false)
      // Select Model 2: GS ( k pL pH 31 41 n1 n2
      ..add(const <int>[0x1D, 0x28, 0x6B, 0x04, 0x00, 0x31, 0x41, 0x32, 0x00])
      // Module size: GS ( k 03 00 31 43 n
      ..add(<int>[0x1D, 0x28, 0x6B, 0x03, 0x00, 0x31, 0x43, clampedSize])
      // Error correction level M (49): GS ( k 03 00 31 45 31
      ..add(const <int>[0x1D, 0x28, 0x6B, 0x03, 0x00, 0x31, 0x45, 0x31])
      // Store symbol data: GS ( k pL pH 31 50 30 d1..dk
      ..add(<int>[0x1D, 0x28, 0x6B, pL, pH, 0x31, 0x50, 0x30])
      ..add(encoded)
      // Print symbol: GS ( k 03 00 31 51 30
      ..add(const <int>[0x1D, 0x28, 0x6B, 0x03, 0x00, 0x31, 0x51, 0x30]);
    return out.toBytes();
  }

  /// Builds native ESC/POS `GS k 73` Code 128 barcode command sequence (`Phase 89`).
  static Uint8List buildCode128Command(
    String barcodeData, {
    int heightDots = 64,
    int moduleWidth = 2,
  }) {
    final payloadBytes = utf8.encode('{B${barcodeData.trim()}');
    final clampedHeight = heightDots.clamp(24, 255);
    final clampedWidth = moduleWidth.clamp(1, 6);
    final out = BytesBuilder(copy: false)
      // HRI text below barcode: GS H 2
      ..add(const <int>[0x1D, 0x48, 0x02])
      // Height: GS h n
      ..add(<int>[0x1D, 0x68, clampedHeight])
      // Width: GS w n
      ..add(<int>[0x1D, 0x77, clampedWidth])
      // Code 128 (`73 = 0x49`): GS k 73 n d1..dn
      ..add(<int>[0x1D, 0x6B, 0x49, payloadBytes.length])
      ..add(payloadBytes);
    return out.toBytes();
  }

  static Uint8List buildBytes(
    ReceiptPayload payload, {
    ReceiptPaperWidth paperWidth = ReceiptPaperWidth.mm58,
  }) {
    final cols = paperWidth.columns;
    final hr = '-' * cols;
    final out = BytesBuilder(copy: false)
      ..add(_initCmd)
      ..add(_alignCenter)
      ..add(_boldOn)
      ..add(utf8.encode('${payload.shopName}\n'))
      ..add(_boldOff);

    if (payload.shopPhone != null && payload.shopPhone!.isNotEmpty) {
      out.add(utf8.encode('${payload.shopPhone}\n'));
    }

    out
      ..add(_alignLeft)
      ..add(utf8.encode('$hr\n'))
      ..add(utf8.encode('${formatTwoColumn(payload.billNo, payload.dateLabel, cols)}\n'))
      ..add(utf8.encode('$hr\n'));

    for (final line in payload.lines) {
      final amt = PaiseFormatter.format(line.totalPaise);
      final left = '${line.name} (${line.qtyLabel})';
      out.add(utf8.encode('${formatTwoColumn(left, amt, cols)}\n'));
    }

    out
      ..add(utf8.encode('$hr\n'))
      ..add(_boldOn)
      ..add(utf8.encode('${formatTwoColumn('TOTAL', PaiseFormatter.format(payload.totalPaise), cols)}\n'))
      ..add(_boldOff);

    if (payload.cashPaise > 0) {
      out.add(utf8.encode('${formatTwoColumn('Cash', PaiseFormatter.format(payload.cashPaise), cols)}\n'));
    }
    if (payload.upiPaise > 0) {
      out.add(utf8.encode('${formatTwoColumn('UPI', PaiseFormatter.format(payload.upiPaise), cols)}\n'));
    }
    if (payload.khataPaise > 0) {
      out.add(utf8.encode('${formatTwoColumn('Khata', PaiseFormatter.format(payload.khataPaise), cols)}\n'));
    }

    final qrData = resolveUpiQrPayload(payload);
    if (qrData != null) {
      out
        ..add(utf8.encode('$hr\n'))
        ..add(_alignCenter)
        ..add(utf8.encode('Scan & Pay via UPI\n'))
        ..add(buildQrCommands(qrData, moduleSize: cols >= 48 ? 7 : 5))
        ..add(utf8.encode('\n'));
    }

    out
      ..add(_alignLeft)
      ..add(utf8.encode('\n\n'))
      ..add(_cutCmd);

    return out.toBytes();
  }

  /// Generates a batched ESC/POS print stream containing itemized shelf/weighed
  /// Code 128 barcode labels formatted cleanly for 58 mm or 80 mm paper (`Phase 89`).
  static Uint8List buildBarcodeBatchBytes(
    List<EscPosBarcodeLabel> labels, {
    ReceiptPaperWidth paperWidth = ReceiptPaperWidth.mm58,
  }) {
    if (labels.isEmpty) {
      throw ArgumentError.value(labels, 'labels', 'Barcode batch cannot be empty.');
    }

    final cols = paperWidth.columns;
    final hr = '-' * cols;
    final out = BytesBuilder(copy: false)..add(_initCmd);

    for (final label in labels) {
      final cleanCode = label.code.trim();
      if (cleanCode.isEmpty) {
        throw ArgumentError.value(label.code, 'code', 'Barcode code is required.');
      }
      final copies = label.copies <= 0 ? 1 : label.copies;
      final priceLabel = PaiseFormatter.format(label.pricePaise);
      final leftHeader = label.qtyLabel != null && label.qtyLabel!.trim().isNotEmpty
          ? '${label.title.trim()} (${label.qtyLabel!.trim()})'
          : label.title.trim();

      for (var c = 0; c < copies; c++) {
        out
          ..add(_alignLeft)
          ..add(_boldOn)
          ..add(utf8.encode('${formatTwoColumn(leftHeader, priceLabel, cols)}\n'))
          ..add(_boldOff)
          ..add(_alignCenter)
          ..add(buildCode128Command(cleanCode))
          ..add(utf8.encode('\n$hr\n'));
      }
    }

    out
      ..add(_alignLeft)
      ..add(utf8.encode('\n'))
      ..add(_cutCmd);
    return out.toBytes();
  }
}
