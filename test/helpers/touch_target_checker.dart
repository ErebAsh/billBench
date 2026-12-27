// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Asserts that every rendered primary interactive control meets the `>= 48 dp`
/// minimum touch-target requirement.
void expectMinimumTouchTargets(
  WidgetTester tester, {
  double minDp = 48.0,
}) {
  final targetTypes = <Type>[
    ElevatedButton,
    FilledButton,
    OutlinedButton,
    IconButton,
    TextButton,
    ListTile,
  ];

  for (final type in targetTypes) {
    final finder = find.byType(type);
    final count = finder.evaluate().length;
    for (var i = 0; i < count; i++) {
      final size = tester.getSize(finder.at(i));
      expect(
        size.width,
        greaterThanOrEqualTo(minDp),
        reason: '$type[$i] width ${size.width} < $minDp dp',
      );
      expect(
        size.height,
        greaterThanOrEqualTo(minDp),
        reason: '$type[$i] height ${size.height} < $minDp dp',
      );
    }
  }
}
