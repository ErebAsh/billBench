// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/domain/hardware/scale_capture_calculator.dart';
import 'package:billbench/services/hardware/scale_config_store.dart';
import 'package:billbench/services/hardware/scale_manager.dart';
import 'package:billbench/services/hardware/scale_protocol.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final ts = DateTime.utc(2026, 12, 27, 9, 0);

  ScaleState connectedState({
    required int grams,
    ScaleStability stability = ScaleStability.stable,
    bool isLockedStable = true,
  }) {
    return ScaleState(
      config: ScaleConfig.unconfigured(updatedAt: ts),
      connectionState: ScaleConnectionState.connected,
      latestReading: ScaleReading(
        grams: grams,
        sourceUnit: ScaleUnit.kilogram,
        stability: stability,
        isNetWeight: false,
        format: ScaleFrameFormat.essaeDs,
        timestamp: ts,
        isLockedStable: isLockedStable,
      ),
    );
  }

  group('ScaleCaptureCalculator', () {
    test('computes exact integer-paise line totals for stabilized kg readings', () {
      // T1: 750 g @ ₹44.00/kg -> ₹33.00 (3300 paise)
      final res1 = ScaleCaptureCalculator.evaluate(
        unitPricePaise: 4400,
        unit: ProductUnit.kg,
        isProductActive: true,
        scaleState: connectedState(grams: 750),
      );
      expect(res1, isA<ScaleCaptureReady>());
      final p1 = (res1 as ScaleCaptureReady).preview;
      expect(p1.grams, 750);
      expect(p1.lineTotalPaise, 3300);
      expect(p1.formattedWeight, '750 g');
      expect(p1.formattedTotal, '₹33.00');

      // T2: 333 g @ ₹60.00/kg -> ₹19.98 (1998 paise)
      final res2 = ScaleCaptureCalculator.evaluate(
        unitPricePaise: 6000,
        unit: ProductUnit.kg,
        isProductActive: true,
        scaleState: connectedState(grams: 333),
      );
      expect((res2 as ScaleCaptureReady).preview.lineTotalPaise, 1998);
    });

    test('blocks ineligible products, disconnected states, instability, and errors', () {
      expect(
        ScaleCaptureCalculator.evaluate(
          unitPricePaise: 1000,
          unit: ProductUnit.piece,
          isProductActive: true,
          scaleState: connectedState(grams: 500),
        ),
        isA<ScaleCaptureBlocked>(),
      );

      expect(
        ScaleCaptureCalculator.evaluate(
          unitPricePaise: 8000,
          unit: ProductUnit.litre,
          isProductActive: true,
          scaleState: connectedState(grams: 500),
        ),
        isA<ScaleCaptureBlocked>(),
      );

      expect(
        ScaleCaptureCalculator.evaluate(
          unitPricePaise: 8000,
          unit: ProductUnit.litre,
          isProductActive: true,
          scaleState: connectedState(grams: 500),
          allowLitreDirectGramMap: true,
        ),
        isA<ScaleCaptureReady>(),
      );

      expect(
        ScaleCaptureCalculator.evaluate(
          unitPricePaise: 4400,
          unit: ProductUnit.kg,
          isProductActive: true,
          scaleState: connectedState(
            grams: 500,
            stability: ScaleStability.unstable,
            isLockedStable: false,
          ),
        ),
        isA<ScaleCaptureBlocked>(),
      );

      expect(
        ScaleCaptureCalculator.evaluate(
          unitPricePaise: 4400,
          unit: ProductUnit.kg,
          isProductActive: true,
          scaleState: connectedState(
            grams: 0,
            stability: ScaleStability.overload,
            isLockedStable: false,
          ),
        ),
        isA<ScaleCaptureBlocked>(),
      );

      expect(
        ScaleCaptureCalculator.evaluate(
          unitPricePaise: 4400,
          unit: ProductUnit.kg,
          isProductActive: true,
          scaleState: ScaleState(
            config: ScaleConfig.unconfigured(updatedAt: ts),
            connectionState: ScaleConnectionState.disconnected,
          ),
        ),
        isA<ScaleCaptureBlocked>(),
      );
    });
  });

  group('AutoLabelTriggerLatch', () {
    ScaleReading reading(
      int grams, {
      ScaleStability stability = ScaleStability.stable,
      bool isLockedStable = true,
    }) {
      return ScaleReading(
        grams: grams,
        sourceUnit: ScaleUnit.kilogram,
        stability: stability,
        isNetWeight: false,
        format: ScaleFrameFormat.essaeDs,
        timestamp: ts,
        isLockedStable: isLockedStable,
      );
    }

    test('triggers once per pack and requires zero-return to re-arm', () {
      final latch = AutoLabelTriggerLatch(
        minTriggerGrams: 10,
        resetThresholdGrams: 5,
      );

      // Below minimum threshold does not print
      expect(latch.shouldTriggerPrint(reading(8)), isFalse);
      expect(latch.isArmed, isTrue);

      // Unstable reading does not print
      expect(
        latch.shouldTriggerPrint(
          reading(750, stability: ScaleStability.unstable, isLockedStable: false),
        ),
        isFalse,
      );

      // First stabilized 750 g triggers once and disarms
      expect(latch.shouldTriggerPrint(reading(750)), isTrue);
      expect(latch.isArmed, isFalse);

      // Subsequent readings while pack remains on pan do not duplicate-print
      expect(latch.shouldTriggerPrint(reading(750)), isFalse);
      expect(latch.shouldTriggerPrint(reading(749)), isFalse);

      // Removing pack to <= 5 g re-arms latch without printing
      expect(
        latch.shouldTriggerPrint(reading(0, stability: ScaleStability.zero)),
        isFalse,
      );
      expect(latch.isArmed, isTrue);

      // Next pack prints cleanly
      expect(latch.shouldTriggerPrint(reading(500)), isTrue);
      expect(latch.isArmed, isFalse);

      latch.reset();
      expect(latch.isArmed, isTrue);
    });
  });
}
