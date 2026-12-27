// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/app/theme.dart';
import 'package:billbench/features/splash/splash_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'SplashScreen renders brand identity and waits for initialization before calling onReady',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final initCompleter = Completer<void>();
      var readyCalled = false;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: SplashScreen(
            onInitialize: () => initCompleter.future,
            onReady: () => readyCalled = true,
          ),
        ),
      );

      // Advance past the full entrance & minimum display window while init is pending.
      await tester.pump(const Duration(milliseconds: 1700));

      expect(
        find.byKey(const ValueKey<String>('splash_logo_img')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('splash_wordmark_text')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('splash_tagline_text')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('splash_loading_bar')),
        findsOneWidget,
      );
      // Must NOT navigate before initialization finishes.
      expect(readyCalled, isFalse);

      // Complete background init -> transitions immediately with no extra 3s delay.
      initCompleter.complete();
      await tester.pump(const Duration(milliseconds: 50));
      expect(readyCalled, isTrue);

      // Dispose cleanly to confirm all AnimationControllers release tickers.
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
