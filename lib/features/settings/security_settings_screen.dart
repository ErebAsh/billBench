// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/app/inactivity_timer.dart';
import 'package:flutter/material.dart';

/// Settings screen for configuring inactivity auto-lock and security preferences.
class SecuritySettingsScreen extends StatelessWidget {
  const SecuritySettingsScreen({
    super.key,
    required this.selectedTimeout,
    required this.onTimeoutChanged,
  });

  final AutoLockTimeout selectedTimeout;
  final ValueChanged<AutoLockTimeout> onTimeoutChanged;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Security & Auto-Lock')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            'Inactivity Auto-Lock',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          RadioGroup<AutoLockTimeout>(
            groupValue: selectedTimeout,
            onChanged: (value) {
              if (value != null) onTimeoutChanged(value);
            },
            child: Column(
              children: [
                for (final option in AutoLockTimeout.values)
                  RadioListTile<AutoLockTimeout>(
                    title: Text(option.label),
                    value: option,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
