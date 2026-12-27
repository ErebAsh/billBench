// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

/// Buffers rapid USB/Bluetooth HID keyboard-wedge barcode scans in memory
/// and aggregates SKU counts for atomic batch commits.
class HidBatchScanner {
  final StringBuffer _buffer = StringBuffer();
  final Map<String, int> _counts = {};

  Map<String, int> get counts => Map.unmodifiable(_counts);

  int get distinctBarcodes => _counts.length;

  int get totalScans => _counts.values.fold(0, (sum, c) => sum + c);

  /// Feeds a single character from a keyboard-wedge HID scanner.
  /// Returns the completed barcode when `Enter` (`\n`/`\r`) or `Tab` (`\t`) arrives.
  String? handleCharacter(String char) {
    if (char == '\n' || char == '\r' || char == '\t') {
      final code = _buffer.toString().trim();
      _buffer.clear();
      if (code.isEmpty) return null;
      _counts.update(code, (v) => v + 1, ifAbsent: () => 1);
      return code;
    }
    _buffer.write(char);
    return null;
  }

  /// Returns and clears the aggregated batch for atomic database commit.
  Map<String, int> drainBatch() {
    final snapshot = Map<String, int>.from(_counts);
    _counts.clear();
    _buffer.clear();
    return snapshot;
  }

  void clear() {
    _counts.clear();
    _buffer.clear();
  }
}
