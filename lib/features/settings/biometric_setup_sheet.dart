// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/services/security/biometric_service.dart';
import 'package:flutter/material.dart';

/// Settings bottom sheet for enabling or disabling biometric-first unlock.
class BiometricSetupSheet extends StatefulWidget {
  const BiometricSetupSheet({
    super.key,
    required this.initialEnabled,
    required this.biometricService,
    required this.onChanged,
  });

  final bool initialEnabled;
  final BiometricService biometricService;
  final ValueChanged<bool> onChanged;

  @override
  State<BiometricSetupSheet> createState() => _BiometricSetupSheetState();
}

class _BiometricSetupSheetState extends State<BiometricSetupSheet> {
  late bool _enabled;
  String? _statusMessage;

  @override
  void initState() {
    super.initState();
    _enabled = widget.initialEnabled;
  }

  Future<void> _toggle(bool nextValue) async {
    if (!nextValue) {
      setState(() {
        _enabled = false;
        _statusMessage = 'Biometric unlock disabled. PIN will be required.';
      });
      widget.onChanged(false);
      return;
    }

    final result = await widget.biometricService.unlock(
      reason: 'Confirm fingerprint or face to enable biometric unlock',
    );
    if (!mounted) return;

    if (result == BiometricResult.success) {
      setState(() {
        _enabled = true;
        _statusMessage = 'Biometric unlock enabled.';
      });
      widget.onChanged(true);
    } else {
      setState(() {
        _enabled = false;
        _statusMessage = switch (result) {
          BiometricResult.unavailable => 'Biometrics unavailable on this device.',
          BiometricResult.lockedOut => 'Biometrics locked out. Use your PIN.',
          BiometricResult.cancelled => 'Biometric check cancelled.',
          _ => 'Could not verify biometrics. Use your PIN.',
        };
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Biometric Unlock',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            SwitchListTile(
              title: const Text('Use fingerprint / face to unlock'),
              subtitle: const Text('Shopkeeper PIN remains as fallback'),
              value: _enabled,
              onChanged: _toggle,
            ),
            if (_statusMessage != null) ...[
              const SizedBox(height: 8),
              Text(
                _statusMessage!,
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
