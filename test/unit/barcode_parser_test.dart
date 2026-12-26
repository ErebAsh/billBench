// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/domain/barcodes/barcode_parser.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('BarcodeParser classifies SP, SL, and manufacturer codes accurately', () {
    final sp = BarcodeParser.parse('  sp42 ');
    expect(sp, isA<ShopPackBarcode>());
    expect((sp as ShopPackBarcode).productId, 42);
    expect(sp.code, 'SP42');

    final sl = BarcodeParser.parse('SL1048');
    expect(sl, isA<WeighedLabelBarcode>());
    expect((sl as WeighedLabelBarcode).labelId, 1048);
    expect(sl.code, 'SL1048');

    final ean = BarcodeParser.parse(' 8901719125416 ');
    expect(ean, isA<ManufacturerBarcode>());
    expect(ean.code, '8901719125416');

    // Alphanumeric or zero-ID codes starting with SP/SL fall back safely.
    final alphaSp = BarcodeParser.parse('SP123ABC');
    expect(alphaSp, isA<ManufacturerBarcode>());
    expect(alphaSp.code, 'SP123ABC');

    final zeroSl = BarcodeParser.parse('SL0');
    expect(zeroSl, isA<ManufacturerBarcode>());
    expect(zeroSl.code, 'SL0');

    final overflow = BarcodeParser.parse('SP99999999999999999999999');
    expect(overflow, isA<ManufacturerBarcode>());
  });

  test('BarcodeParser throws ValidationFailure on blank input and formats valid IDs', () {
    expect(
      () => BarcodeParser.parse('   '),
      throwsA(isA<ValidationFailure>()),
    );
    expect(BarcodeParser.formatShopPackCode(7), 'SP7');
    expect(BarcodeParser.formatWeighedLabelCode(1048), 'SL1048');
    expect(
      () => BarcodeParser.formatShopPackCode(0),
      throwsA(isA<ValidationFailure>()),
    );
    expect(
      () => BarcodeParser.formatWeighedLabelCode(-1),
      throwsA(isA<ValidationFailure>()),
    );
  });
}
