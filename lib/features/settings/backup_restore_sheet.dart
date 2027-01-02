// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/features/settings/widgets/settings_ui.dart';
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
    return SettingsSheetScaffold(
      icon: Icons.restore_rounded,
      title: 'Confirm Backup Restore',
      subtitle: 'Verified encrypted backup ($kb KB).',
      confirmDanger: true,
      cancelLabel: 'Cancel',
      onCancel: onCancel,
      confirmLabel: 'Confirm Restore',
      confirmIcon: Icons.restore_rounded,
      onConfirm: onConfirm,
      child: const SettingsStatusBanner(
        isWarning: true,
        message:
            'Restoring will replace your current shop ledger with this backup.',
      ),
    );
  }
}
