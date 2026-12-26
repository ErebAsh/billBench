// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:math';
import 'dart:typed_data';

import 'package:billbench/core/errors/app_failure.dart';

/// Monotonic RFC 9562 UUIDv7 generator and validator for offline event logs (`Phase 101`).
///
/// Layout (128 bits):
/// - Bits 0..47: unsigned 48-bit Unix epoch milliseconds (big-endian)
/// - Bits 48..51: version `0b0111` (`7`)
/// - Bits 52..63: 12-bit monotonic `rand_a` sequence per millisecond
/// - Bits 64..65: RFC 4122 variant `0b10`
/// - Bits 66..127: 62 random bits (`rand_b`)
class UuidV7Generator {
  UuidV7Generator({
    Random? random,
    int Function()? nowMs,
  })  : _random = random ?? Random.secure(),
        _nowMs = nowMs ?? (() => DateTime.now().toUtc().millisecondsSinceEpoch);

  static final RegExp _uuidV7Pattern = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-7[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
  );

  final Random _random;
  final int Function() _nowMs;

  int _lastTimestampMs = -1;
  int _sequence12Bit = 0;

  /// Generates a strictly monotonic lowercase canonical UUIDv7 string.
  String next() {
    var timestampMs = _nowMs();
    if (timestampMs < 0) {
      throw const ValidationFailure('UUIDv7 timestamp cannot be negative.');
    }

    if (timestampMs <= _lastTimestampMs) {
      // Preserve monotonicity even when called multiple times within 1 ms or
      // when the OS wall clock steps slightly backward.
      timestampMs = _lastTimestampMs;
      _sequence12Bit++;
      if (_sequence12Bit > 0x0FFF) {
        timestampMs++;
        _sequence12Bit = 0;
      }
    } else {
      _sequence12Bit = _random.nextInt(0x1000);
    }
    _lastTimestampMs = timestampMs;

    final bytes = Uint8List(16);

    // 48-bit big-endian Unix milliseconds.
    bytes[0] = (timestampMs >> 40) & 0xFF;
    bytes[1] = (timestampMs >> 32) & 0xFF;
    bytes[2] = (timestampMs >> 24) & 0xFF;
    bytes[3] = (timestampMs >> 16) & 0xFF;
    bytes[4] = (timestampMs >> 8) & 0xFF;
    bytes[5] = timestampMs & 0xFF;

    // Version 7 (0111) + high 4 bits of 12-bit sequence.
    bytes[6] = 0x70 | ((_sequence12Bit >> 8) & 0x0F);
    bytes[7] = _sequence12Bit & 0xFF;

    // Variant RFC 4122 (10xx xxxx) + 6 random bits.
    bytes[8] = 0x80 | (_random.nextInt(256) & 0x3F);
    for (var i = 9; i < 16; i++) {
      bytes[i] = _random.nextInt(256);
    }

    return _formatCanonical(bytes);
  }

  /// Returns `true` when [uuid] matches canonical lowercase RFC 9562 UUIDv7 syntax.
  static bool isValid(String uuid) => _uuidV7Pattern.hasMatch(uuid.trim());

  /// Extracts the 48-bit millisecond timestamp embedded in a valid UUIDv7 [uuid].
  static int extractTimestampMs(String uuid) {
    final normalized = uuid.trim().toLowerCase();
    if (!isValid(normalized)) {
      throw ValidationFailure('Invalid UUIDv7 string: "$uuid".');
    }
    final compact = normalized.replaceAll('-', '');
    final hex48 = compact.substring(0, 12);
    return int.parse(hex48, radix: 16);
  }

  /// Compares two valid UUIDv7 strings chronologically/lexicographically.
  static int compare(String a, String b) {
    final normA = a.trim().toLowerCase();
    final normB = b.trim().toLowerCase();
    if (!isValid(normA)) {
      throw ValidationFailure('Invalid UUIDv7 string: "$a".');
    }
    if (!isValid(normB)) {
      throw ValidationFailure('Invalid UUIDv7 string: "$b".');
    }
    return normA.compareTo(normB);
  }

  static String _formatCanonical(Uint8List bytes) {
    final buffer = StringBuffer();
    for (var i = 0; i < 16; i++) {
      if (i == 4 || i == 6 || i == 8 || i == 10) {
        buffer.write('-');
      }
      buffer.write(bytes[i].toRadixString(16).padLeft(2, '0'));
    }
    return buffer.toString();
  }
}
