// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:flutter/material.dart';

/// Non-intrusive Home banner reminding the shopkeeper to export an encrypted backup.
class BackupReminderBanner extends StatelessWidget {
  const BackupReminderBanner({
    super.key,
    required this.visible,
    required this.onBackupNow,
  });

  final bool visible;
  final VoidCallback onBackupNow;

  @override
  Widget build(BuildContext context) {
    if (!visible) return const SizedBox.shrink();

    return Card(
      key: const Key('backup_reminder_banner'),
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: ListTile(
        leading: const Icon(Icons.backup_outlined),
        title: const Text('Weekly Backup Recommended'),
        subtitle: const Text('Export an encrypted backup to protect your khata.'),
        trailing: FilledButton(
          onPressed: onBackupNow,
          child: const Text('Backup Now'),
        ),
      ),
    );
  }
}
