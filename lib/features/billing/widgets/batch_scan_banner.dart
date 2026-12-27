// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/app/tokens.dart';
import 'package:billbench/app/widgets/counter_button.dart';
import 'package:flutter/material.dart';

/// Displays live aggregated HID batch scan counts with >= 48 dp Commit / Clear actions (`Phase 90`).
class BatchScanBanner extends StatelessWidget {
  const BatchScanBanner({
    super.key,
    required this.totalScans,
    required this.distinctBarcodes,
    required this.onCommit,
    required this.onClear,
  });

  final int totalScans;
  final int distinctBarcodes;
  final VoidCallback onCommit;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    if (totalScans <= 0) return const SizedBox.shrink();

    final textTheme = Theme.of(context).textTheme;
    return Container(
      key: const Key('batch_scan_banner'),
      margin: const EdgeInsets.symmetric(
        horizontal: AppTokens.screenMargin,
        vertical: AppTokens.spaceXs,
      ),
      padding: const EdgeInsets.symmetric(
        horizontal: AppTokens.spaceMd,
        vertical: AppTokens.spaceSm,
      ),
      decoration: BoxDecoration(
        color: AppColors.primarySoft,
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        border: Border.all(
          color: AppColors.primaryBorder,
          width: AppTokens.borderWidth,
        ),
      ),
      child: Row(
        children: [
          const Icon(Icons.qr_code_scanner, color: AppColors.primary),
          const SizedBox(width: AppTokens.spaceSm),
          Expanded(
            child: Text(
              '$totalScans scans ($distinctBarcodes items)',
              style: textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
            ),
          ),
          TextButton(
            key: const ValueKey<String>('batch_scan_clear_btn'),
            style: TextButton.styleFrom(
              minimumSize: const Size(
                AppTokens.minTouchTarget,
                AppTokens.minTouchTarget,
              ),
            ),
            onPressed: onClear,
            child: const Text('Clear'),
          ),
          const SizedBox(width: AppTokens.spaceXs),
          CounterButton(
            key: const ValueKey<String>('batch_scan_commit_btn'),
            label: 'Commit',
            variant: CounterButtonVariant.primary,
            onPressed: onCommit,
          ),
        ],
      ),
    );
  }
}
