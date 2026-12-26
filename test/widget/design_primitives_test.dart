// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/app/theme.dart';
import 'package:billbench/app/tokens.dart';
import 'package:billbench/app/widgets/counter_button.dart';
import 'package:billbench/app/widgets/kpi_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('CounterButton enforces >= 48x48 dp touch target across variants', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: Column(
            children: [
              for (final variant in CounterButtonVariant.values)
                CounterButton(
                  key: ValueKey<String>('btn_${variant.name}'),
                  label: '+',
                  variant: variant,
                  onPressed: () {},
                ),
              CounterButton.primaryCta(
                key: const ValueKey<String>('btn_cta'),
                label: 'CHECKOUT',
                icon: Icons.check_circle_outline,
                onPressed: () {},
              ),
            ],
          ),
        ),
      ),
    );

    for (final variant in CounterButtonVariant.values) {
      final size = tester.getSize(
        find.byKey(ValueKey<String>('btn_${variant.name}')),
      );
      expect(size.width, greaterThanOrEqualTo(AppTokens.minTouchTarget));
      expect(size.height, greaterThanOrEqualTo(AppTokens.minTouchTarget));
    }

    final ctaSize = tester.getSize(find.byKey(const ValueKey<String>('btn_cta')));
    expect(ctaSize.height, greaterThanOrEqualTo(AppTokens.primaryCtaHeight));
  });

  testWidgets('KpiCard renders without overflow at 360x800 and meets >= 48 dp', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    var tapped = false;

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(AppTokens.screenMargin),
            child: Row(
              children: [
                Expanded(
                  child: KpiCard(
                    key: const ValueKey<String>('kpi_sales'),
                    label: 'Today Sale',
                    value: '₹4,820.00',
                    subtitle: '18 bills',
                    tone: KpiCardTone.positive,
                    onTap: () => tapped = true,
                  ),
                ),
                const SizedBox(width: AppTokens.cardGap),
                const Expanded(
                  child: KpiCard(
                    key: ValueKey<String>('kpi_due'),
                    label: 'उधार बाकी',
                    value: '₹3,150.00',
                    subtitle: '7 custs',
                    tone: KpiCardTone.warning,
                  ),
                ),
                const SizedBox(width: AppTokens.cardGap),
                const Expanded(
                  child: KpiCard(
                    key: ValueKey<String>('kpi_stock'),
                    label: 'Low Stock',
                    value: '4',
                    tone: KpiCardTone.danger,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    for (final keyId in ['kpi_sales', 'kpi_due', 'kpi_stock']) {
      final size = tester.getSize(find.byKey(ValueKey<String>(keyId)));
      expect(size.width, greaterThanOrEqualTo(AppTokens.minTouchTarget));
      expect(size.height, greaterThanOrEqualTo(AppTokens.minTouchTarget));
    }

    await tester.tap(find.byKey(const ValueKey<String>('kpi_sales')));
    expect(tapped, isTrue);
    expect(tester.takeException(), isNull);
  });

  test('AppTheme.light enforces daylight palette and >= 48 dp button themes', () {
    final theme = AppTheme.light;
    expect(theme.scaffoldBackgroundColor, equals(AppColors.background));
    expect(theme.colorScheme.brightness, equals(Brightness.light));
    expect(theme.colorScheme.primary, equals(AppColors.primary));
    expect(
      theme.filledButtonTheme.style?.minimumSize?.resolve(<WidgetState>{}),
      equals(const Size(AppTokens.minTouchTarget, AppTokens.minTouchTarget)),
    );
    expect(
      theme.outlinedButtonTheme.style?.minimumSize?.resolve(<WidgetState>{}),
      equals(const Size(AppTokens.minTouchTarget, AppTokens.minTouchTarget)),
    );
    expect(
      theme.iconButtonTheme.style?.minimumSize?.resolve(<WidgetState>{}),
      equals(const Size(AppTokens.minTouchTarget, AppTokens.minTouchTarget)),
    );
  });
}
