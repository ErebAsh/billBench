// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:typed_data';

import 'package:billbench/services/security/secure_bytes.dart';

/// Scoped key-lifecycle helper that guarantees [SecureBytes.dispose] runs
/// in a `finally` block even when the operation throws.
class KeyScope {
  const KeyScope._();

  static Future<T> withKey<T>({
    required Future<SecureBytes> Function() acquire,
    required Future<T> Function(Uint8List key) action,
  }) async {
    final secure = await acquire();
    try {
      return await action(secure.bytes);
    } finally {
      secure.dispose();
    }
  }

  static T withKeySync<T>({
    required SecureBytes Function() acquire,
    required T Function(Uint8List key) action,
  }) {
    final secure = acquire();
    try {
      return action(secure.bytes);
    } finally {
      secure.dispose();
    }
  }
}
