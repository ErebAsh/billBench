// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/app/theme.dart';
import 'package:billbench/app/tokens.dart';
import 'package:billbench/features/billing/widgets/scanner_viewport.dart';
import 'package:billbench/services/scanner/barcode_scanner_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../unit/barcode_scanner_service_test.dart';

void main() {
  testWidgets(
    'ScannerViewport handles WidgetsBindingObserver pause/resume, torch toggle, and unmount cleanup',
    (WidgetTester tester) async {
      final hardware = FakeScannerHardware();
      final service = BarcodeScannerService(hardware: hardware);

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(
              body: ScannerViewport(
                scannerService: service,
                previewBuilder: (_) => const SizedBox.expand(),
                onBarcodeDetected: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(hardware.startCalls, 1);
      expect(service.status, ScannerStatus.running);

      // Torch toggle button >= 48 dp.
      final torchBtn = find.byKey(const ValueKey<String>('scanner_torch_btn'));
      expect(
        tester.getSize(torchBtn).width,
        greaterThanOrEqualTo(AppTokens.minTouchTarget),
      );
      expect(
        tester.getSize(torchBtn).height,
        greaterThanOrEqualTo(AppTokens.minTouchTarget),
      );

      await tester.tap(torchBtn);
      await tester.pumpAndSettle();
      expect(hardware.torchToggleCalls, 1);
      expect(service.torchEnabled, isTrue);

      // Background lifecycle pauses camera hardware (`paused` skips frame rendering until resumed).
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      expect(hardware.pauseCalls, 1);
      expect(service.status, ScannerStatus.paused);

      // Foreground lifecycle resumes camera.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(hardware.startCalls, 2);
      expect(service.status, ScannerStatus.running);

      // Collapsing viewport (`isActive: false`) pauses camera and shows paused banner.
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(
              body: ScannerViewport(
                scannerService: service,
                isActive: false,
                previewBuilder: (_) => const SizedBox.expand(),
                onBarcodeDetected: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(hardware.pauseCalls, 2);
      expect(service.status, ScannerStatus.paused);
      expect(find.text('Scanner paused'), findsOneWidget);

      // Unmount widget cleanly without leaking observer.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await service.disposeService();
      expect(hardware.disposeCalls, 1);
    },
  );

  testWidgets(
    'ScannerViewport shows >= 48 dp permission recovery UI and recovers on retry',
    (WidgetTester tester) async {
      final hardware = FakeScannerHardware()..throwPermissionDenied = true;
      final service = BarcodeScannerService(hardware: hardware);
      addTearDown(service.disposeService);

      var manualSearchTapped = false;

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(
              body: ScannerViewport(
                scannerService: service,
                previewBuilder: (_) => const SizedBox.expand(),
                onBarcodeDetected: (_) {},
                onManualSearchFallback: () => manualSearchTapped = true,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('scanner_recovery_overlay')),
        findsOneWidget,
      );
      expect(find.text('Camera Permission Needed'), findsOneWidget);

      final retryBtn = find.byKey(const ValueKey<String>('scanner_retry_btn'));
      final manualBtn =
          find.byKey(const ValueKey<String>('scanner_manual_search_btn'));
      expect(
        tester.getSize(retryBtn).height,
        greaterThanOrEqualTo(AppTokens.minTouchTarget),
      );
      expect(
        tester.getSize(manualBtn).height,
        greaterThanOrEqualTo(AppTokens.minTouchTarget),
      );

      await tester.tap(manualBtn);
      expect(manualSearchTapped, isTrue);

      // Grant permission and retry camera.
      hardware.throwPermissionDenied = false;
      await tester.tap(retryBtn);
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('scanner_recovery_overlay')),
        findsNothing,
      );
      expect(service.status, ScannerStatus.running);
    },
  );
}
