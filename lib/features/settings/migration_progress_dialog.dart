// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/app/tokens.dart';
import 'package:billbench/data/database/migration_sqlcipher.dart';
import 'package:billbench/features/settings/widgets/settings_ui.dart';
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
      child: Dialog(
        backgroundColor: AppColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
        ),
        child: Padding(
          padding: const EdgeInsets.all(AppTokens.spaceLg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  const SettingsIconBox(icon: Icons.enhanced_encryption_rounded),
                  const SizedBox(width: AppTokens.spaceMd),
                  Expanded(
                    child: Text(
                      'Upgrading Security',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: AppColors.primary,
                          ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppTokens.spaceLg),
              const ClipRRect(
                borderRadius: BorderRadius.all(Radius.circular(999)),
                child: LinearProgressIndicator(
                  minHeight: 8,
                  color: AppColors.primary,
                  backgroundColor: AppColors.cream,
                ),
              ),
              const SizedBox(height: AppTokens.spaceMd),
              Text(
                stage.label,
                style: const TextStyle(
                  fontWeight: FontWeight.w600,
                  color: AppColors.primary,
                ),
              ),
              const SizedBox(height: AppTokens.spaceXs),
              Text(
                'Do not close the app while your ledger is being encrypted.',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: AppColors.textSecondary,
                    ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
