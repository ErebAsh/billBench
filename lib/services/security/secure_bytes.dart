// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:typed_data';

/// Wraps sensitive key bytes and zeroes the underlying buffer on [dispose].
class SecureBytes {
  SecureBytes.fromList(List<int> source)
      : _bytes = Uint8List.fromList(source);

  SecureBytes.allocate(int length) : _bytes = Uint8List(length);

  final Uint8List _bytes;
  bool _disposed = false;

  bool get isDisposed => _disposed;

  int get length => _bytes.length;

  /// Returns the underlying [Uint8List] while not disposed.
  Uint8List get bytes {
    if (_disposed) {
      throw StateError('SecureBytes accessed after dispose().');
    }
    return _bytes;
  }

  /// Overwrites every byte with zero and marks this buffer disposed.
  void dispose() {
    if (_disposed) return;
    _bytes.fillRange(0, _bytes.length, 0);
    _disposed = true;
  }
}
