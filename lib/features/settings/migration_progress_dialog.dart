// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/data/database/migration_sqlcipher.dart';
import 'package:flutter/material.dart';

/// Non-dismissible dialog shown while upgrading a V1 plaintext database to SQLCipher V2.
class MigrationProgressDialog extends StatelessWidget {
  const MigrationProgressDialog({
    super.key,
    required this.stage,
  });

  final MigrationStage stage;

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      child: AlertDialog(
        title: const Text('Upgrading Security'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const LinearProgressIndicator(),
            const SizedBox(height: 16),
            Text(stage.label),
            const SizedBox(height: 8),
            Text(
              'Do not close the app while your ledger is being encrypted.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}
