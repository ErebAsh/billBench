// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Immutable snapshot surfaced to [BatchScanBanner] (`Phase 90`).
class HidBatchState {
  const HidBatchState({
    this.counts = const <String, int>{},
    this.lastCompletedBarcode,
  });

  final Map<String, int> counts;
  final String? lastCompletedBarcode;

  int get distinctBarcodes => counts.length;

  int get totalScans =>
      counts.values.fold<int>(0, (int sum, int count) => sum + count);

  bool get isEmpty => totalScans == 0;
}

/// Shared Riverpod state notifier tracking buffered USB/BT HID wedge scans (`Phase 90`).
final hidBatchScannerProvider =
    NotifierProvider<HidBatchNotifier, HidBatchState>(
  HidBatchNotifier.new,
);

/// Manages live HID keyboard-wedge burst accumulation without dropping rapid
/// characters (`Phase 90`).
class HidBatchNotifier extends Notifier<HidBatchState> {
  final HidBatchScanner _scanner = HidBatchScanner();

  @override
  HidBatchState build() => const HidBatchState();

  /// Processes a single character (`'\n'`, `'\r'`, `'\t'` completes a code).
  String? handleCharacter(String char) {
    final completed = _scanner.handleCharacter(char);
    if (completed != null) {
      state = HidBatchState(
        counts: _scanner.counts,
        lastCompletedBarcode: completed,
      );
    }
    return completed;
  }

  /// Processes a Flutter [KeyEvent] emitted by USB/Bluetooth HID keyboard wedges.
  String? handleKeyEvent(KeyEvent event) {
    if (event is! KeyDownEvent) return null;
    if (event.logicalKey == LogicalKeyboardKey.enter ||
        event.logicalKey == LogicalKeyboardKey.numpadEnter ||
        event.logicalKey == LogicalKeyboardKey.tab) {
      return handleCharacter('\n');
    }
    final char = event.character;
    if (char != null && char.isNotEmpty && char.codeUnitAt(0) >= 0x20) {
      return handleCharacter(char);
    }
    return null;
  }

  /// Feeds an entire burst string chunk at once and updates [state].
  List<String> feedBurst(String chunk) {
    final completed = _scanner.feedText(chunk);
    if (completed.isNotEmpty) {
      state = HidBatchState(
        counts: _scanner.counts,
        lastCompletedBarcode: completed.last,
      );
    }
    return completed;
  }

  /// Atomically drains aggregated barcode counts and clears buffered UI state.
  Map<String, int> drainBatch() {
    final batch = _scanner.drainBatch();
    state = const HidBatchState();
    return batch;
  }

  void clear() {
    _scanner.clear();
    state = const HidBatchState();
  }
}

/// Buffers rapid USB/Bluetooth HID keyboard-wedge barcode scans in memory
/// and aggregates SKU counts for atomic batch commits (`Phase 90`).
class HidBatchScanner {
  final StringBuffer _buffer = StringBuffer();
  final Map<String, int> _counts = <String, int>{};

  Map<String, int> get counts => Map<String, int>.unmodifiable(_counts);

  int get distinctBarcodes => _counts.length;

  int get totalScans => _counts.values.fold<int>(0, (sum, c) => sum + c);

  bool get hasBufferedPartial => _buffer.isNotEmpty;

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

  /// Feeds a rapid multi-character USB/BT burst string and returns all completed codes.
  List<String> feedText(String burst) {
    final completed = <String>[];
    for (var i = 0; i < burst.length; i++) {
      final code = handleCharacter(burst[i]);
      if (code != null) {
        completed.add(code);
      }
    }
    return List<String>.unmodifiable(completed);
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
