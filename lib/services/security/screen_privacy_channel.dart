// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:flutter/services.dart';

/// Abstraction over platform screen-privacy controls (e.g. Android `FLAG_SECURE`).
abstract interface class ScreenPrivacyClient {
  Future<void> setSecure(bool enabled);
}

/// Production [ScreenPrivacyClient] backed by Android `MethodChannel`.
class MethodChannelScreenPrivacyClient implements ScreenPrivacyClient {
  const MethodChannelScreenPrivacyClient({
    MethodChannel channel = const MethodChannel('billbench/screen_privacy'),
  }) : _channel = channel; // ignore: prefer_initializing_formals

  final MethodChannel _channel;

  @override
  Future<void> setSecure(bool enabled) async {
    try {
      await _channel.invokeMethod<void>('setSecure', {'enabled': enabled});
    } on MissingPluginException {
      // No-op on platforms/tests without native channel registration.
    }
  }
}
