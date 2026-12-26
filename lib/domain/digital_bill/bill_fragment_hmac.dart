// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

/// Appends and verifies a compact 64-bit (16-hex-char) truncated HMAC-SHA256
/// integrity tag on `#`-fragment Digital Bill payloads.
class BillFragmentHmac {
  const BillFragmentHmac._();

  static const int _tagHexLength = 16;

  static Future<String> _computeTagHex(String payload, Uint8List key) async {
    final hmac = Hmac.sha256();
    final mac = await hmac.calculateMac(
      utf8.encode(payload),
      secretKey: SecretKey(key),
    );
    final hex = StringBuffer();
    for (final byte in mac.bytes.take(_tagHexLength ~/ 2)) {
      hex.write(byte.toRadixString(16).padLeft(2, '0'));
    }
    return hex.toString();
  }

  /// Returns `'$payload.<16-hex-tag>'`.
  static Future<String> signPayload(String payload, Uint8List key) async {
    final tag = await _computeTagHex(payload, key);
    return '$payload.$tag';
  }

  /// Verifies a signed `'<payload>.<tag>'` string in constant time.
  static Future<bool> verifyPayload(String signed, Uint8List key) async {
    final dotIdx = signed.lastIndexOf('.');
    if (dotIdx <= 0 || dotIdx == signed.length - 1) return false;

    final payload = signed.substring(0, dotIdx);
    final tag = signed.substring(dotIdx + 1);
    if (tag.length != _tagHexLength) return false;

    final expected = await _computeTagHex(payload, key);
    var diff = 0;
    for (var i = 0; i < _tagHexLength; i++) {
      diff |= tag.codeUnitAt(i) ^ expected.codeUnitAt(i);
    }
    return diff == 0;
  }
}
