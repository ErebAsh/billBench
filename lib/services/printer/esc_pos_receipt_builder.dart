// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:convert';
import 'dart:typed_data';

import 'package:billbench/core/money/paise_formatter.dart';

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
}

/// Builds raw ESC/POS byte streams for 58 mm (32-col) and 80 mm (48-col) thermal printers.
class EscPosReceiptBuilder {
  const EscPosReceiptBuilder._();

  static const List<int> _initCmd = [0x1B, 0x40];
  static const List<int> _alignCenter = [0x1B, 0x61, 0x01];
  static const List<int> _alignLeft = [0x1B, 0x61, 0x00];
  static const List<int> _boldOn = [0x1B, 0x45, 0x01];
  static const List<int> _boldOff = [0x1B, 0x45, 0x00];
  static const List<int> _cutCmd = [0x1D, 0x56, 0x42, 0x00];

  static String formatTwoColumn(String left, String right, int width) {
    final maxLeft = (width - right.length - 1).clamp(1, width);
    final clippedLeft =
        left.length > maxLeft ? left.substring(0, maxLeft) : left;
    final spaces = (width - clippedLeft.length - right.length).clamp(1, width);
    return '$clippedLeft${' ' * spaces}$right';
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

    out
      ..add(utf8.encode('\n\n'))
      ..add(_cutCmd);

    return out.toBytes();
  }
}
