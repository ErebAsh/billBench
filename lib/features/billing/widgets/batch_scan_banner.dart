// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:flutter/material.dart';

/// Displays live aggregated HID batch scan counts with Commit / Clear actions.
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

    return Card(
      key: const Key('batch_scan_banner'),
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          children: [
            const Icon(Icons.qr_code_scanner),
            const SizedBox(width: 12),
            Expanded(
              child: Text('$totalScans scans ($distinctBarcodes items)'),
            ),
            TextButton(onPressed: onClear, child: const Text('Clear')),
            const SizedBox(width: 8),
            FilledButton(onPressed: onCommit, child: const Text('Commit')),
          ],
        ),
      ),
    );
  }
}
