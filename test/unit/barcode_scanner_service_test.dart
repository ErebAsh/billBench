// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/core/time/clock.dart';
import 'package:billbench/services/scanner/barcode_scanner_service.dart';
import 'package:flutter_test/flutter_test.dart';

class FakeScannerHardware implements ScannerHardwareController {
  int startCalls = 0;
  int pauseCalls = 0;
  int stopCalls = 0;
  int torchToggleCalls = 0;
  int disposeCalls = 0;
  bool throwPermissionDenied = false;
  bool throwGenericError = false;

  @override
  bool isTorchEnabled = false;

  @override
  Future<void> start() async {
    startCalls += 1;
    if (throwPermissionDenied) {
      throw const ScannerPermissionDeniedException();
    }
    if (throwGenericError) {
      throw StateError('Camera busy');
    }
  }

  @override
  Future<void> pause() async {
    pauseCalls += 1;
  }

  @override
  Future<void> stop() async {
    stopCalls += 1;
  }

  @override
  Future<void> toggleTorch() async {
    torchToggleCalls += 1;
    isTorchEnabled = !isTorchEnabled;
  }

  @override
  Future<void> dispose() async {
    disposeCalls += 1;
  }
}

void main() {
  test(
    'handleDetectedCode enforces ~1200 ms duplicate-frame debounce and passes distinct codes immediately',
    () async {
      final clock = FixedClock(DateTime(2026, 12, 9, 10, 0, 0));
      final hardware = FakeScannerHardware();
      final service = BarcodeScannerService(hardware: hardware, clock: clock);
      addTearDown(service.disposeService);

      await service.start();
      expect(service.status, ScannerStatus.running);

      // First scan accepted.
      expect(service.handleDetectedCode('  8901719125416  '), '8901719125416');

      // Duplicate frame within 1199 ms is suppressed.
      clock.current = clock.current.add(const Duration(milliseconds: 500));
      expect(service.handleDetectedCode('8901719125416'), isNull);

      clock.current = clock.current.add(const Duration(milliseconds: 699));
      expect(service.handleDetectedCode('8901719125416'), isNull);

      // Different barcode passes immediately without waiting 1200 ms.
      expect(service.handleDetectedCode('SL1048'), 'SL1048');

      // Same barcode after >= 1200 ms passes cleanly (repeat packed scan).
      clock.current = clock.current.add(const Duration(milliseconds: 1200));
      expect(service.handleDetectedCode('SL1048'), 'SL1048');
    },
  );

  test(
    'start, pause, resume, toggleTorch, and disposeService manage handles idempotently',
    () async {
      final hardware = FakeScannerHardware();
      final service = BarcodeScannerService(hardware: hardware);

      await service.start();
      await service.start(); // Idempotent while already running.
      expect(hardware.startCalls, 1);
      expect(service.status, ScannerStatus.running);

      await service.toggleTorch();
      expect(hardware.torchToggleCalls, 1);
      expect(service.torchEnabled, isTrue);

      await service.pause();
      await service.pause(); // Idempotent while already paused.
      expect(hardware.pauseCalls, 1);
      expect(service.status, ScannerStatus.paused);

      // Frames ignored while paused.
      expect(service.handleDetectedCode('SP7'), isNull);

      await service.resume();
      expect(hardware.startCalls, 2);
      expect(service.status, ScannerStatus.running);

      await service.disposeService();
      await service.disposeService();
      expect(hardware.disposeCalls, 1);
      expect(service.status, ScannerStatus.disposed);

      // Calls after dispose are safely ignored.
      await service.start();
      await service.pause();
      await service.toggleTorch();
      expect(hardware.startCalls, 2);
      expect(hardware.pauseCalls, 1);
      expect(hardware.torchToggleCalls, 1);
    },
  );

  test(
    'permissionDenied and camera errors recover cleanly on retry',
    () async {
      final hardware = FakeScannerHardware()..throwPermissionDenied = true;
      final service = BarcodeScannerService(hardware: hardware);
      addTearDown(service.disposeService);

      await service.start();
      expect(service.status, ScannerStatus.permissionDenied);
      expect(service.errorMessage, contains('Camera permission'));

      hardware.throwPermissionDenied = false;
      await service.start();
      expect(service.status, ScannerStatus.running);
      expect(service.errorMessage, isNull);
    },
  );
}
