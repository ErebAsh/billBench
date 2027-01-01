// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/app/inactivity_timer.dart';
import 'package:billbench/app/tokens.dart';
import 'package:billbench/features/settings/widgets/settings_ui.dart';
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
    return SettingsWaveScaffold(
      title: 'Security & Auto-Lock',
      subtitle: 'Protect sensitive screens when the counter is idle.',
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          AppTokens.screenMargin,
          AppTokens.spaceXs,
          AppTokens.screenMargin,
          AppTokens.spaceXl,
        ),
        children: <Widget>[
          const SettingsHeroBanner(
            icon: Icons.lock_clock_rounded,
            title: 'Inactivity Auto-Lock',
            subtitle: 'Automatically lock PIN-protected pages after idle time.',
          ),
          const SizedBox(height: AppTokens.spaceLg),
          const SettingsSectionHeading('Lock Timeout'),
          SettingsSurfaceCard(
            child: RadioGroup<AutoLockTimeout>(
              groupValue: selectedTimeout,
              onChanged: (AutoLockTimeout? value) {
                if (value != null) onTimeoutChanged(value);
              },
              child: Column(
                children: List<Widget>.generate(
                  AutoLockTimeout.values.length,
                  (int idx) {
                    final option = AutoLockTimeout.values[idx];
                    return Column(
                      children: <Widget>[
                        RadioListTile<AutoLockTimeout>(
                          title: Text(
                            option.label,
                            style: const TextStyle(
                              fontWeight: FontWeight.w600,
                              color: AppColors.primary,
                            ),
                          ),
                          activeColor: AppColors.primary,
                          value: option,
                        ),
                        if (idx < AutoLockTimeout.values.length - 1)
                          const Divider(height: 1),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
