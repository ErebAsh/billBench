// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/core/errors/app_failure.dart';

/// Sealed classification for scanned or entered barcodes (`F4`, `F7`, `T4`).
sealed class ParsedBarcode {
  const ParsedBarcode(this.code);

  final String code;
}

/// Static shop-pack label (`SP<productId>`) resolving to a product at current price.
final class ShopPackBarcode extends ParsedBarcode {
  const ShopPackBarcode({
    required this.productId,
    required String code,
  }) : super(code);

  final int productId;
}

/// Unique weighed/measured pack label (`SL<labelId>`) with snapshot price (`T4`, `T11`).
final class WeighedLabelBarcode extends ParsedBarcode {
  const WeighedLabelBarcode({
    required this.labelId,
    required String code,
  }) : super(code);

  final int labelId;
}

/// External manufacturer barcode (EAN-13, EAN-8, UPC-A, UPC-E, Code 128).
final class ManufacturerBarcode extends ParsedBarcode {
  const ManufacturerBarcode(super.code);
}

/// Pure classifier and formatter for BillBench (`SP`/`SL`) and external barcodes.
abstract final class BarcodeParser {
  static final RegExp _shopPackPattern = RegExp(r'^SP([1-9][0-9]*)$');
  static final RegExp _weighedLabelPattern = RegExp(r'^SL([1-9][0-9]*)$');

  /// Classifies [raw] into [ShopPackBarcode], [WeighedLabelBarcode], or [ManufacturerBarcode].
  static ParsedBarcode parse(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      throw const ValidationFailure('Barcode cannot be empty.');
    }

    final upper = trimmed.toUpperCase();

    final spMatch = _shopPackPattern.firstMatch(upper);
    if (spMatch != null) {
      final productId = int.tryParse(spMatch.group(1)!);
      if (productId != null && productId > 0) {
        return ShopPackBarcode(productId: productId, code: 'SP$productId');
      }
    }

    final slMatch = _weighedLabelPattern.firstMatch(upper);
    if (slMatch != null) {
      final labelId = int.tryParse(slMatch.group(1)!);
      if (labelId != null && labelId > 0) {
        return WeighedLabelBarcode(labelId: labelId, code: 'SL$labelId');
      }
    }

    return ManufacturerBarcode(trimmed);
  }

  /// Formats a static shop-pack code (`SP<productId>`).
  static String formatShopPackCode(int productId) {
    if (productId <= 0) {
      throw const ValidationFailure('Product ID must be positive for SP code.');
    }
    return 'SP$productId';
  }

  /// Formats a unique weighed-pack code (`SL<labelId>`).
  static String formatWeighedLabelCode(int labelId) {
    if (labelId <= 0) {
      throw const ValidationFailure('Label ID must be positive for SL code.');
    }
    return 'SL$labelId';
  }
}
