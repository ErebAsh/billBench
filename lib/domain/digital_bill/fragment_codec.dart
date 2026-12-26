// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:convert';
import 'dart:io';

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/domain/digital_bill/digital_bill_payload.dart';

/// Result returned by [FragmentCodec.encode] including safe QR density status (`B6`).
class FragmentEncodeResult {
  const FragmentEncodeResult({
    required this.payload,
    required this.fragment,
    required this.url,
    required this.itemCount,
    required this.urlLength,
    required this.requiresFileFallback,
  });

  final DigitalBillPayload payload;
  final String fragment;
  final String url;
  final int itemCount;
  final int urlLength;

  /// `true` when item count (`>= 30`) or compressed URL exceeds safe QR scan density (`B6`).
  final bool requiresFileFallback;
}

/// Compresses and decodes [DigitalBillPayload] values into URL `#` fragments using
/// browser-compatible raw RFC 1951 Deflate (`DecompressionStream('deflate-raw')`)
/// paired with unpadded URL-safe Base64 (`B1`, `B6`, `SECURITY.md §3.3`).
abstract final class FragmentCodec {
  static const String defaultBaseUrl = 'https://billbench.app/bill';

  /// Minimum line-item count triggering mandatory file-share fallback (`B6`).
  static const int maxQrItemCount = 30;

  /// Conservative character budget ensuring budget Android cameras focus cleanly.
  static const int maxQrUrlLength = 2200;

  static final ZLibCodec _rawDeflate = ZLibCodec(raw: true, level: 9);

  /// Encodes [payload] into a client-side `#`-fragment URL and evaluates `B6` QR bounds.
  static FragmentEncodeResult encode(
    DigitalBillPayload payload, {
    String baseUrl = defaultBaseUrl,
  }) {
    final cleanBase = baseUrl.trim().replaceFirst(RegExp(r'#.*$'), '');
    if (cleanBase.isEmpty) {
      throw const ValidationFailure('Digital Bill base URL cannot be empty.');
    }

    final jsonBytes = utf8.encode(jsonEncode(payload.toJson()));
    final compressed = _rawDeflate.encode(jsonBytes);
    final fragment = base64UrlEncode(compressed).replaceAll('=', '');
    final url = '$cleanBase#$fragment';
    final requiresFallback =
        payload.items.length >= maxQrItemCount || url.length > maxQrUrlLength;

    return FragmentEncodeResult(
      payload: payload,
      fragment: fragment,
      url: url,
      itemCount: payload.items.length,
      urlLength: url.length,
      requiresFileFallback: requiresFallback,
    );
  }

  /// Decodes a full URL (`https://...#<fragment>`) or bare `#<fragment>` string.
  ///
  /// Throws [ValidationFailure] if corrupted or malformed.
  static DigitalBillPayload decode(String urlOrFragment) {
    final trimmed = urlOrFragment.trim();
    if (trimmed.isEmpty) {
      throw const ValidationFailure('Digital Bill link fragment is empty.');
    }

    final hashIndex = trimmed.indexOf('#');
    final fragment =
        hashIndex == -1 ? trimmed : trimmed.substring(hashIndex + 1).trim();
    if (fragment.isEmpty) {
      throw const ValidationFailure('Missing compressed payload after #.');
    }

    try {
      final paddedLength = ((fragment.length + 3) ~/ 4) * 4;
      final padded = fragment.padRight(paddedLength, '=');
      final compressed = base64Url.decode(padded);
      final jsonBytes = _rawDeflate.decode(compressed);
      final decoded = jsonDecode(utf8.decode(jsonBytes));
      if (decoded is! Map<String, Object?>) {
        throw const ValidationFailure('Digital Bill payload must be an object.');
      }
      return DigitalBillPayload.fromJson(decoded);
    } on AppFailure {
      rethrow;
    } on Object {
      throw const ValidationFailure(
        'Could not decode Digital Bill data from QR link.',
      );
    }
  }
}
