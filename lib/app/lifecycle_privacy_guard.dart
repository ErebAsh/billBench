// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/services/security/screen_privacy_channel.dart';
import 'package:flutter/material.dart';

/// Wraps sensitive routes (Khata, Reports, Settings) to enable `FLAG_SECURE`
/// and render an opaque privacy shield when the app is backgrounded.
class LifecyclePrivacyGuard extends StatefulWidget {
  const LifecyclePrivacyGuard({
    super.key,
    required this.child,
    this.privacyClient = const MethodChannelScreenPrivacyClient(),
  });

  final Widget child;
  final ScreenPrivacyClient privacyClient;

  @override
  State<LifecyclePrivacyGuard> createState() => _LifecyclePrivacyGuardState();
}

class _LifecyclePrivacyGuardState extends State<LifecyclePrivacyGuard>
    with WidgetsBindingObserver {
  bool _obscured = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(widget.privacyClient.setSecure(true));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(widget.privacyClient.setSecure(false));
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final shouldObscure = state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden;
    if (shouldObscure != _obscured) {
      setState(() => _obscured = shouldObscure);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        widget.child,
        if (_obscured)
          Positioned.fill(
            child: ColoredBox(
              key: const Key('privacy_shield_overlay'),
              color: Theme.of(context).colorScheme.surface,
              child: const Center(
                child: Icon(Icons.lock_outline, size: 48),
              ),
            ),
          ),
      ],
    );
  }
}
