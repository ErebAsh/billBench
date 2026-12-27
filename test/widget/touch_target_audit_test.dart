// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/app/theme_high_contrast.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/touch_target_checker.dart';

void main() {
  testWidgets('AppHighContrastTheme enforces >= 48dp touch targets and contrast',
      (WidgetTester tester) async {
    final theme = AppHighContrastTheme.build();
    expect(theme.colorScheme.surface, Colors.white);
    expect(theme.colorScheme.onSurface, Colors.black);

    await tester.pumpWidget(
      MaterialApp(
        theme: theme,
        home: Scaffold(
          body: Column(
            children: [
              ElevatedButton(onPressed: () {}, child: const Text('Bill')),
              FilledButton(onPressed: () {}, child: const Text('Pay')),
              OutlinedButton(onPressed: () {}, child: const Text('Hold')),
              IconButton(onPressed: () {}, icon: const Icon(Icons.qr_code)),
            ],
          ),
        ),
      ),
    );

    expectMinimumTouchTargets(tester);
  });
}
