// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/features/home/icon_mode_tour.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('IconModeTour walks through 3 steps, speaks prompts, and completes',
      (WidgetTester tester) async {
    final spoken = <String>[];
    var completed = false;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: IconModeTour(
            onSpeak: spoken.add,
            onComplete: () => completed = true,
          ),
        ),
      ),
    );

    expect(find.text('1. Tap product pictures'), findsOneWidget);
    expect(spoken, hasLength(1));

    await tester.tap(find.text('Next'));
    await tester.pump();
    expect(find.text('2. Choose weight or ₹'), findsOneWidget);
    expect(spoken, hasLength(2));

    await tester.tap(find.text('Next'));
    await tester.pump();
    expect(find.text('3. Tap Pay to finish'), findsOneWidget);
    expect(spoken, hasLength(3));

    await tester.tap(find.text('Done'));
    expect(completed, isTrue);
  });
}
