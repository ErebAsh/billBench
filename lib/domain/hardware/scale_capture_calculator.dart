// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/core/money/paise_formatter.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/domain/pricing/line_calculator.dart';
import 'package:billbench/services/hardware/scale_manager.dart';
import 'package:billbench/services/hardware/scale_protocol.dart';

/// Computed integer-paise preview ready for cart capture or `SL` label creation (`Phase 109`).
class ScaleCapturePreview {
  const ScaleCapturePreview({
    required this.grams,
    required this.unit,
    required this.lineTotalPaise,
    required this.formattedWeight,
    required this.formattedTotal,
  });

  final int grams;
  final ProductUnit unit;
  final int lineTotalPaise;
  final String formattedWeight;
  final String formattedTotal;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ScaleCapturePreview &&
          other.grams == grams &&
          other.unit == unit &&
          other.lineTotalPaise == lineTotalPaise;

  @override
  int get hashCode => Object.hash(grams, unit, lineTotalPaise);
}

/// Sealed evaluation outcome returned by [ScaleCaptureCalculator] (`Phase 109`).
sealed class ScaleCaptureEligibility {
  const ScaleCaptureEligibility();
}

final class ScaleCaptureReady extends ScaleCaptureEligibility {
  const ScaleCaptureReady(this.preview);

  final ScaleCapturePreview preview;
}

final class ScaleCaptureBlocked extends ScaleCaptureEligibility {
  const ScaleCaptureBlocked(this.reason);

  final String reason;
}

/// Pure integer-paise domain calculator bridging [ScaleState] readings with
/// weight-based products (`Phase 109`).
abstract final class ScaleCaptureCalculator {
  /// Evaluates capture eligibility for [product] against live [scaleState].
  static ScaleCaptureEligibility evaluateForProduct({
    required ProductRow? product,
    required ScaleState scaleState,
    int minCapturableGrams = 1,
    bool allowLitreDirectGramMap = false,
  }) {
    if (product == null) {
      return const ScaleCaptureBlocked('Select a weight-based (kg) product.');
    }
    return evaluate(
      unitPricePaise: product.pricePaise,
      unit: ProductUnit.fromDbValue(product.unit),
      isProductActive: product.active,
      scaleState: scaleState,
      minCapturableGrams: minCapturableGrams,
      allowLitreDirectGramMap: allowLitreDirectGramMap,
    );
  }

  /// Evaluates capture eligibility from raw product attributes and [scaleState].
  static ScaleCaptureEligibility evaluate({
    required int unitPricePaise,
    required ProductUnit unit,
    required bool isProductActive,
    required ScaleState scaleState,
    int minCapturableGrams = 1,
    bool allowLitreDirectGramMap = false,
  }) {
    if (!isProductActive) {
      return const ScaleCaptureBlocked('Selected product is inactive.');
    }
    if (unit == ProductUnit.piece) {
      return const ScaleCaptureBlocked(
        'Piece items cannot be captured by weight.',
      );
    }
    if (unit == ProductUnit.litre && !allowLitreDirectGramMap) {
      return const ScaleCaptureBlocked(
        'Litre products require explicit volume entry.',
      );
    }
    if (unitPricePaise < 0) {
      return const ScaleCaptureBlocked('Product rate cannot be negative.');
    }

    if (!scaleState.isConnected) {
      return switch (scaleState.connectionState) {
        ScaleConnectionState.connecting =>
          const ScaleCaptureBlocked('Connecting to scale...'),
        ScaleConnectionState.scanning =>
          const ScaleCaptureBlocked('Scanning for scale...'),
        ScaleConnectionState.error => ScaleCaptureBlocked(
            scaleState.errorMessage ?? 'Scale connection error.',
          ),
        ScaleConnectionState.disconnected ||
        ScaleConnectionState.connected =>
          const ScaleCaptureBlocked('Scale disconnected.'),
      };
    }

    final reading = scaleState.latestReading;
    if (reading == null) {
      return const ScaleCaptureBlocked('Waiting for scale reading...');
    }
    if (reading.stability == ScaleStability.overload) {
      return const ScaleCaptureBlocked('Scale overloaded. Remove excess weight.');
    }
    if (reading.stability == ScaleStability.underload || reading.grams < 0) {
      return const ScaleCaptureBlocked('Scale underload. Check pan or tare.');
    }
    if (!reading.isLockedStable) {
      return const ScaleCaptureBlocked('Waiting for stable weight...');
    }
    if (reading.grams < minCapturableGrams) {
      return ScaleCaptureBlocked(
        'Place at least ${QuantityFormatter.format(minCapturableGrams, ProductUnit.kg)} on scale.',
      );
    }

    final computedPaise = lineTotalPaise(unitPricePaise, reading.grams, unit);
    return ScaleCaptureReady(
      ScaleCapturePreview(
        grams: reading.grams,
        unit: unit,
        lineTotalPaise: computedPaise,
        formattedWeight: QuantityFormatter.format(reading.grams, unit),
        formattedTotal: PaiseFormatter.format(computedPaise),
      ),
    );
  }

  /// Filters active catalog products eligible for live scale capture.
  static List<ProductRow> filterWeighableProducts(
    List<ProductRow> products, {
    bool includeLitres = false,
  }) {
    return products
        .where(
          (ProductRow p) =>
              p.active &&
              (p.unit == ProductUnit.kg.dbValue ||
                  (includeLitres && p.unit == ProductUnit.litre.dbValue)),
        )
        .toList(growable: false);
  }
}

/// Zero-return hysteresis latch preventing duplicate auto-prints while a weighed
/// pack remains on the scale pan (`Phase 109`).
class AutoLabelTriggerLatch {
  AutoLabelTriggerLatch({
    this.minTriggerGrams = defaultMinTriggerGrams,
    this.resetThresholdGrams = defaultResetThresholdGrams,
  })  : assert(minTriggerGrams > 0),
        assert(resetThresholdGrams >= 0),
        assert(resetThresholdGrams < minTriggerGrams);

  static const int defaultMinTriggerGrams = 10;
  static const int defaultResetThresholdGrams = 5;

  final int minTriggerGrams;
  final int resetThresholdGrams;

  bool _armed = true;

  bool get isArmed => _armed;

  /// Returns `true` at most once per stabilized pack (`>= minTriggerGrams`),
  /// then disarms until a stable reading `<= resetThresholdGrams` is observed.
  bool shouldTriggerPrint(ScaleReading? reading) {
    if (reading == null || reading.isError) {
      return false;
    }

    if (!_armed) {
      if (reading.isStable && reading.grams <= resetThresholdGrams) {
        _armed = true;
      }
      return false;
    }

    if (reading.isLockedStable && reading.grams >= minTriggerGrams) {
      _armed = false;
      return true;
    }

    return false;
  }

  void reset() {
    _armed = true;
  }
}
