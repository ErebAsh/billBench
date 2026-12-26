// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/services/backup/backup_restore_service.dart';
import 'package:flutter/material.dart';

/// Confirmation bottom sheet displaying verified backup metadata before restore.
class BackupRestoreSheet extends StatelessWidget {
  const BackupRestoreSheet({
    super.key,
    required this.preview,
    required this.onConfirm,
    required this.onCancel,
  });

  final BackupPreview preview;
  final VoidCallback onConfirm;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final kb = (preview.byteLength / 1024).toStringAsFixed(1);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Confirm Backup Restore',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            Text('Verified encrypted backup ($kb KB).'),
            const SizedBox(height: 8),
            const Text(
              'Restoring will replace your current shop ledger with this backup.',
            ),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: onCancel,
                  child: const Text('Cancel'),
                ),
                const SizedBox(width: 12),
                FilledButton(
                  onPressed: onConfirm,
                  child: const Text('Confirm Restore'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
