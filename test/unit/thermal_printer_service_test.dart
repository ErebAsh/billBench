// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/services/printing/a4_label_pdf_service.dart';
import 'package:billbench/services/printing/label_printer_service.dart';
import 'package:billbench/services/printing/thermal_printer_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/widgets.dart' as pw;

class FakeBluetoothTransport implements BluetoothThermalTransport {
  FakeBluetoothTransport({
    this.isConfigured = true,
    this.throwTimeout = false,
    this.throwDisconnect = false,
  });

  @override
  bool isConfigured;
  bool throwTimeout;
  bool throwDisconnect;

  final List<Uint8List> sentFrames = <Uint8List>[];

  @override
  Future<void> sendBytes(
    Uint8List bytes, {
    Duration timeout = const Duration(seconds: 5),
  }) async {
    if (throwTimeout) {
      throw TimeoutException('Bluetooth write timed out', timeout);
    }
    if (throwDisconnect) {
      throw const PeripheralFailure('Printer disconnected');
    }
    sentFrames.add(bytes);
  }
}

A4LabelPdfItem _sampleSugarLabel() => A4LabelPdfItem(
      shopName: 'Sharma "Kirana"\nStore',
      productName: 'Sugar\x1B',
      localName: 'चीनी',
      unit: ProductUnit.kg,
      unitPricePaise: 4400,
      qty: 750,
      pricePaise: 3300,
      packedAt: DateTime(2026, 12, 9),
      code: 'SL1048',
    );

void main() {
  test(
    'TsplLabelEncoder encodes 50x25mm frames with quiet zones and sanitizes control bytes',
    () {
      final bytes = TsplLabelEncoder.encodeBatch(<A4LabelPdfItem>[
        _sampleSugarLabel(),
      ]);
      final commands = ascii.decode(bytes);

      expect(commands, contains('SIZE 50 mm,25 mm\r\n'));
      expect(commands, contains('GAP 2 mm,0 mm\r\n'));
      expect(commands, contains('BARCODE 24,96,"128",64,1,0,2,4,"SL1048"\r\n'));
      expect(commands, contains('750 g  Rs.33.00'));
      expect(commands, contains("SHARMA 'KIRANA' STORE"));
      expect(commands, contains('PRINT 1,1\r\n'));
      expect(bytes.contains(0x1B), isFalse);
    },
  );

  test(
    'EscPosEncoder encodes Code 128 Set B labels and bill receipts cleanly',
    () {
      final labelBytes = EscPosEncoder.encodeLabels(<A4LabelPdfItem>[
        _sampleSugarLabel(),
      ]);
      // Contains ESC @ init (`1B 40`), GS k 73 (`1D 6B 49`), `{B` (`7B 42`), `SL1048`, and GS V cut (`1D 56 42 00`).
      expect(labelBytes.sublist(0, 2), <int>[0x1B, 0x40]);
      final labelAscii = latin1.decode(labelBytes);
      expect(labelAscii, contains('\x1DkI\x08{BSL1048'));
      expect(labelAscii, contains('750 g  Rs.33.00'));
      expect(labelBytes.sublist(labelBytes.length - 4), <int>[0x1D, 0x56, 66, 0]);

      final receiptBytes = EscPosEncoder.encodeReceipt(
        ReceiptPrintPayload(
          shopName: 'Sharma Kirana',
          billNo: 'BB-1042',
          createdAt: DateTime(2026, 12, 9),
          lines: const <ReceiptPrintLine>[
            ReceiptPrintLine(
              name: 'Sugar',
              qtyLabel: '750 g',
              lineTotalPaise: 3300,
            ),
          ],
          subtotalPaise: 3300,
          discountPaise: 300,
          totalPaise: 3000,
          tenderSummary: 'Cash Rs.30.00',
        ),
      );
      final receiptText = latin1.decode(receiptBytes);
      expect(receiptText, contains('Bill: BB-1042'));
      expect(receiptText, contains('Sugar (750 g)  Rs.33.00'));
      expect(receiptText, contains('Discount: -Rs.3.00'));
      expect(receiptText, contains('TOTAL: Rs.30.00'));
      expect(receiptText, contains('Cash Rs.30.00'));
    },
  );

  test(
    'ThermalPrinterService prints over Bluetooth when healthy and falls back to PDF on disconnect/timeout/unpaired',
    () async {
      final pdfOutputs = <Uint8List>[];
      final a4Service = A4LabelPdfService(
        fontThemeLoader: () async => pw.ThemeData.base(),
      );

      // 1. Healthy Bluetooth transport prints directly without PDF fallback.
      final transport = FakeBluetoothTransport(isConfigured: true);
      final service = ThermalPrinterService(
        transport: transport,
        protocol: ThermalProtocol.tspl,
        a4PdfService: a4Service,
        pdfPrintCallback: (Uint8List bytes, String _) async =>
            pdfOutputs.add(bytes),
      );

      final directResult = await service.printLabels(<A4LabelPdfItem>[
        _sampleSugarLabel(),
      ]);
      expect(directResult.channel, PrintOutputChannel.thermal);
      expect(directResult.usedPdfFallback, isFalse);
      expect(transport.sentFrames.length, 1);
      expect(pdfOutputs, isEmpty);

      // 2. Timeout triggers automatic A4 PDF fallback (`F5`).
      transport.throwTimeout = true;
      final timeoutResult = await service.printLabels(<A4LabelPdfItem>[
        _sampleSugarLabel(),
      ]);
      expect(timeoutResult.channel, PrintOutputChannel.pdfFallback);
      expect(timeoutResult.usedPdfFallback, isTrue);
      expect(timeoutResult.fallbackReason, contains('timed out'));
      expect(pdfOutputs.length, 1);
      expect(ascii.decode(pdfOutputs.last.sublist(0, 5)), '%PDF-');

      // 3. Disconnect triggers receipt PDF fallback.
      transport
        ..throwTimeout = false
        ..throwDisconnect = true;
      final receiptFallback = await service.printReceipt(
        ReceiptPrintPayload(
          shopName: 'Sharma Kirana',
          billNo: 'BB-1042',
          createdAt: DateTime(2026, 12, 9),
          lines: const <ReceiptPrintLine>[
            ReceiptPrintLine(
              name: 'Sugar',
              qtyLabel: '750 g',
              lineTotalPaise: 3300,
            ),
          ],
          subtotalPaise: 3300,
          discountPaise: 0,
          totalPaise: 3300,
          tenderSummary: 'Cash Rs.33.00',
        ),
      );
      expect(receiptFallback.usedPdfFallback, isTrue);
      expect(pdfOutputs.length, 2);
      expect(ascii.decode(pdfOutputs.last.sublist(0, 5)), '%PDF-');

      // 4. Unconfigured transport immediately uses PDF fallback.
      final unconfiguredService = ThermalPrinterService(
        transport: const UnconfiguredBluetoothTransport(),
        protocol: ThermalProtocol.escPos,
        a4PdfService: a4Service,
        pdfPrintCallback: (Uint8List bytes, String _) async =>
            pdfOutputs.add(bytes),
      );
      final unpairedResult = await unconfiguredService.printLabels(<A4LabelPdfItem>[
        _sampleSugarLabel(),
      ]);
      expect(unpairedResult.usedPdfFallback, isTrue);
      expect(pdfOutputs.length, 3);
    },
  );
}
