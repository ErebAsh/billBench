// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:typed_data';

import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';

/// Weight measurement unit reported by a digital weighing scale (`Phase 108`).
enum ScaleUnit {
  gram('g'),
  kilogram('kg'),
  pound('lb'),
  ounce('oz');

  const ScaleUnit(this.symbol);

  final String symbol;

  /// Parses common serial/BLE scale unit tokens case-insensitively.
  static ScaleUnit? tryParse(String raw) {
    final normalized = raw.trim().toLowerCase();
    return switch (normalized) {
      'g' || 'gm' || 'gms' || 'gr' || 'gram' || 'grams' => ScaleUnit.gram,
      'kg' || 'kgs' || 'kilo' || 'kilogram' || 'kilograms' => ScaleUnit.kilogram,
      'lb' || 'lbs' || 'pound' || 'pounds' => ScaleUnit.pound,
      'oz' || 'ounce' || 'ounces' => ScaleUnit.ounce,
      _ => null,
    };
  }
}

/// Physical stability or fault state reported by a scale (`Phase 108`).
enum ScaleStability {
  stable,
  unstable,
  zero,
  overload,
  underload,
}

/// Supported weighing scale wire protocols across Indian tabletop hardware.
enum ScaleFrameFormat {
  autoDetect,
  genericAscii,
  essaeDs,
  toledo8217,
  casDlp,
  bleWeightGatt,
}

/// Physical link transport backing a configured weighing scale (`Phase 108`).
enum ScaleTransportType {
  none,
  bleGatt,
  usbSerial,
  virtualSimulator,
}

/// Lifecycle state of an active BLE or USB-Serial scale connection.
enum ScaleConnectionState {
  disconnected,
  scanning,
  connecting,
  connected,
  error,
}

/// Descriptor for a discovered or configured BLE/USB digital scale.
class ScaleDeviceInfo {
  const ScaleDeviceInfo({
    required this.id,
    required this.name,
    required this.transportType,
    this.vendorId,
    this.productId,
    this.serviceUuid,
    this.driverFamily,
    this.baudRate = 9600,
    this.frameFormat = ScaleFrameFormat.autoDetect,
  });

  final String id;
  final String name;
  final ScaleTransportType transportType;
  final int? vendorId;
  final int? productId;
  final String? serviceUuid;
  final String? driverFamily;
  final int baudRate;
  final ScaleFrameFormat frameFormat;

  ScaleDeviceInfo copyWith({
    String? id,
    String? name,
    ScaleTransportType? transportType,
    int? vendorId,
    int? productId,
    String? serviceUuid,
    String? driverFamily,
    int? baudRate,
    ScaleFrameFormat? frameFormat,
  }) {
    return ScaleDeviceInfo(
      id: id ?? this.id,
      name: name ?? this.name,
      transportType: transportType ?? this.transportType,
      vendorId: vendorId ?? this.vendorId,
      productId: productId ?? this.productId,
      serviceUuid: serviceUuid ?? this.serviceUuid,
      driverFamily: driverFamily ?? this.driverFamily,
      baudRate: baudRate ?? this.baudRate,
      frameFormat: frameFormat ?? this.frameFormat,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ScaleDeviceInfo &&
          other.id == id &&
          other.name == name &&
          other.transportType == transportType &&
          other.vendorId == vendorId &&
          other.productId == productId &&
          other.serviceUuid == serviceUuid &&
          other.baudRate == baudRate &&
          other.frameFormat == frameFormat;

  @override
  int get hashCode => Object.hash(
        id,
        name,
        transportType,
        vendorId,
        productId,
        serviceUuid,
        baudRate,
        frameFormat,
      );
}

/// Immutable parsed reading emitted by [ScaleFrameParser] and
/// [ScaleReadingStabilizer], strictly using whole integer grams (`ADR-004`).
class ScaleReading {
  const ScaleReading({
    required this.grams,
    required this.sourceUnit,
    required this.stability,
    required this.isNetWeight,
    required this.format,
    required this.timestamp,
    this.tareGrams = 0,
    this.isLockedStable = false,
    this.rawSummary = '',
  });

  /// Canonical signed weight in whole grams (`g`).
  final int grams;

  /// Original unit reported by the hardware frame.
  final ScaleUnit sourceUnit;

  /// Scale motion/fault indicator.
  final ScaleStability stability;

  /// True when the scale reports net weight (tare subtracted).
  final bool isNetWeight;

  /// Software tare offset applied in grams (`0` when hardware-only or untared).
  final int tareGrams;

  /// Protocol decoder that matched this frame.
  final ScaleFrameFormat format;

  /// Timestamp supplied via [AppClock].
  final DateTime timestamp;

  /// True only after [ScaleReadingStabilizer] confirms debounce & stability.
  final bool isLockedStable;

  /// Control-char-sanitized preview of the frame for diagnostics.
  final String rawSummary;

  bool get isStable =>
      stability == ScaleStability.stable || stability == ScaleStability.zero;

  bool get isError =>
      stability == ScaleStability.overload ||
      stability == ScaleStability.underload;

  /// True when safe to capture into a BillBench cart line or `SL` label.
  bool get isCapturable => isLockedStable && !isError && grams > 0;

  /// Formats [grams] cleanly using BillBench's integer-only [QuantityFormatter].
  String get formattedWeight {
    if (grams < 0) {
      return '-${QuantityFormatter.format(grams.abs(), ProductUnit.kg)}';
    }
    return QuantityFormatter.format(grams, ProductUnit.kg);
  }

  /// Applies a software [offsetGrams] tare while preserving overload/underload.
  ScaleReading withSoftwareTare(int offsetGrams) {
    if (offsetGrams == 0 || isError) return this;
    final adjusted = grams - offsetGrams;
    final updatedStability =
        adjusted == 0 && stability == ScaleStability.stable
            ? ScaleStability.zero
            : (adjusted != 0 && stability == ScaleStability.zero
                ? ScaleStability.stable
                : stability);
    return copyWith(
      grams: adjusted,
      isNetWeight: true,
      tareGrams: offsetGrams,
      stability: updatedStability,
    );
  }

  ScaleReading copyWith({
    int? grams,
    ScaleUnit? sourceUnit,
    ScaleStability? stability,
    bool? isNetWeight,
    int? tareGrams,
    ScaleFrameFormat? format,
    DateTime? timestamp,
    bool? isLockedStable,
    String? rawSummary,
  }) {
    return ScaleReading(
      grams: grams ?? this.grams,
      sourceUnit: sourceUnit ?? this.sourceUnit,
      stability: stability ?? this.stability,
      isNetWeight: isNetWeight ?? this.isNetWeight,
      tareGrams: tareGrams ?? this.tareGrams,
      format: format ?? this.format,
      timestamp: timestamp ?? this.timestamp,
      isLockedStable: isLockedStable ?? this.isLockedStable,
      rawSummary: rawSummary ?? this.rawSummary,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ScaleReading &&
          other.grams == grams &&
          other.sourceUnit == sourceUnit &&
          other.stability == stability &&
          other.isNetWeight == isNetWeight &&
          other.tareGrams == tareGrams &&
          other.format == format &&
          other.isLockedStable == isLockedStable;

  @override
  int get hashCode => Object.hash(
        grams,
        sourceUnit,
        stability,
        isNetWeight,
        tareGrams,
        format,
        isLockedStable,
      );
}

/// Standard serial command payloads for RS-232 and UART-over-BLE scales.
abstract final class ScaleCommands {
  /// Standard ASCII Tare (`T\r\n`).
  static Uint8List tareBytes() => Uint8List.fromList(<int>[0x54, 0x0D, 0x0A]);

  /// Standard ASCII Zero (`Z\r\n`).
  static Uint8List zeroBytes() => Uint8List.fromList(<int>[0x5A, 0x0D, 0x0A]);

  /// Demand-mode weight poll (`W\r\n`).
  static Uint8List pollWeightBytes() =>
      Uint8List.fromList(<int>[0x57, 0x0D, 0x0A]);

  /// Switch scale to continuous print stream (`C\r\n`) on supported firmware.
  static Uint8List continuousModeBytes() =>
      Uint8List.fromList(<int>[0x43, 0x0D, 0x0A]);
}

/// Buffers arbitrary serial/BLE notification byte chunks into complete ASCII
/// scale frames while guarding against unbounded noise bursts (`Phase 108`).
class ScaleStreamFramer {
  ScaleStreamFramer({this.maxBufferBytes = defaultMaxBufferBytes})
      : assert(maxBufferBytes >= 32);

  static const int defaultMaxBufferBytes = 256;

  final int maxBufferBytes;
  final List<int> _buffer = <int>[];
  bool _discardingUntilDelimiter = false;
  int _droppedOverflowFrames = 0;

  int get bufferedBytes => _buffer.length;
  int get droppedOverflowFrames => _droppedOverflowFrames;

  /// Appends incoming bytes and returns every complete ASCII frame delimited
  /// by `\r`, `\n`, or `ETX (0x03)`.
  List<String> addBytes(Uint8List chunk) {
    if (chunk.isEmpty) return const <String>[];
    final frames = <String>[];

    for (final byte in chunk) {
      if (byte == 0x02) {
        // STX resets any partial garbage or overflow state before a framed message.
        _buffer.clear();
        _discardingUntilDelimiter = false;
        continue;
      }
      if (byte == 0x0A || byte == 0x0D || byte == 0x03) {
        if (_discardingUntilDelimiter) {
          _discardingUntilDelimiter = false;
          _buffer.clear();
          continue;
        }
        if (_buffer.isNotEmpty) {
          final frame = String.fromCharCodes(_buffer).trim();
          _buffer.clear();
          if (frame.isNotEmpty) {
            frames.add(frame);
          }
        }
        continue;
      }
      if (_discardingUntilDelimiter) {
        continue;
      }
      if (_buffer.length >= maxBufferBytes) {
        _buffer.clear();
        _discardingUntilDelimiter = true;
        _droppedOverflowFrames++;
        continue;
      }
      if (byte >= 0x20 && byte <= 0x7E) {
        _buffer.add(byte);
      }
    }

    return frames;
  }

  void reset() {
    _buffer.clear();
    _discardingUntilDelimiter = false;
  }
}

/// Pure integer-arithmetic decoder for RS-232 ASCII frames and BLE GATT
/// Weight Measurement (`0x2A9D`) packets (`Phase 108`).
abstract final class ScaleFrameParser {
  static const int maxSupportedGrams = 10000000; // 10,000 kg upper sanity cap

  static final RegExp _sicsPattern = RegExp(
    r'^S\s+([SDI\+\-])(?:\s+([+-]?\d+(?:\.\d+)?)\s*([a-zA-Z]+))?$',
    caseSensitive: false,
  );

  static final RegExp _numberAndUnitPattern = RegExp(
    r'([+-]?\s*\d+(?:\.\d+)?)\s*([a-zA-Z]+)?',
  );

  /// Parses one complete ASCII frame string into a [ScaleReading], or `null`
  /// when the frame is malformed or unrecognized.
  static ScaleReading? parseAscii(
    String rawFrame, {
    ScaleFrameFormat format = ScaleFrameFormat.autoDetect,
    ScaleUnit defaultUnit = ScaleUnit.kilogram,
    AppClock clock = const SystemClock(),
  }) {
    final sanitized = _sanitizeSummary(rawFrame);
    if (sanitized.isEmpty) return null;

    if (format == ScaleFrameFormat.bleWeightGatt) {
      return null;
    }

    if (format == ScaleFrameFormat.essaeDs ||
        format == ScaleFrameFormat.casDlp ||
        (format == ScaleFrameFormat.autoDetect && sanitized.contains(','))) {
      final commaParsed = _parseCommaSeparatedFrame(
        sanitized,
        preferredFormat: format == ScaleFrameFormat.autoDetect
            ? ScaleFrameFormat.essaeDs
            : format,
        defaultUnit: defaultUnit,
        clock: clock,
      );
      if (commaParsed != null) return commaParsed;
      if (format == ScaleFrameFormat.essaeDs ||
          format == ScaleFrameFormat.casDlp) {
        return null;
      }
    }

    if (format == ScaleFrameFormat.toledo8217 ||
        format == ScaleFrameFormat.autoDetect) {
      final toledoParsed = _parseToledoOrSicsFrame(
        sanitized,
        defaultUnit: defaultUnit,
        clock: clock,
      );
      if (toledoParsed != null) return toledoParsed;
      if (format == ScaleFrameFormat.toledo8217) {
        return null;
      }
    }

    return _parseGenericAsciiFrame(
      sanitized,
      defaultUnit: defaultUnit,
      clock: clock,
    );
  }

  /// Parses a Bluetooth SIG Weight Measurement (`0x2A9D`) binary GATT payload
  /// strictly via integer arithmetic (`0.005 kg` = `5 g` SI resolution).
  static ScaleReading? parseBleWeightMeasurement(
    Uint8List payload, {
    AppClock clock = const SystemClock(),
  }) {
    if (payload.length < 3) return null;
    final flags = payload[0];
    final isImperial = (flags & 0x01) != 0;
    final rawWeight = payload[1] | (payload[2] << 8);

    final summary = _formatHexSummary(payload);
    if (rawWeight == 0xFFFF) {
      return ScaleReading(
        grams: 0,
        sourceUnit: isImperial ? ScaleUnit.pound : ScaleUnit.kilogram,
        stability: ScaleStability.overload,
        isNetWeight: false,
        format: ScaleFrameFormat.bleWeightGatt,
        timestamp: clock.now(),
        rawSummary: summary,
      );
    }

    final int grams;
    final ScaleUnit unit;
    if (isImperial) {
      // Resolution is 0.01 lb = 4.5359237 g -> round half up to nearest gram.
      grams = (rawWeight * 45359237 + 5000000) ~/ 10000000;
      unit = ScaleUnit.pound;
    } else {
      // SI resolution is 0.005 kg = 5 g exact.
      grams = rawWeight * 5;
      unit = ScaleUnit.kilogram;
    }

    return ScaleReading(
      grams: grams,
      sourceUnit: unit,
      stability: grams == 0 ? ScaleStability.zero : ScaleStability.stable,
      isNetWeight: false,
      format: ScaleFrameFormat.bleWeightGatt,
      timestamp: clock.now(),
      rawSummary: summary,
    );
  }

  /// Converts a decimal weight string (e.g. `"+ 0.750"`, `"-125.0"`) in [unit]
  /// into whole integer grams without using `double`. Returns `null` if invalid.
  static int? parseDecimalToGrams(String rawNumber, ScaleUnit unit) {
    final compact = rawNumber.replaceAll(RegExp(r'\s+'), '');
    if (compact.isEmpty) return null;

    var negative = false;
    var unsigned = compact;
    if (unsigned.startsWith('-')) {
      negative = true;
      unsigned = unsigned.substring(1);
    } else if (unsigned.startsWith('+')) {
      unsigned = unsigned.substring(1);
    }

    if (unsigned.isEmpty) return null;
    final parts = unsigned.split('.');
    if (parts.length > 2) return null;

    final intPartStr = parts[0];
    final fracPartStr = parts.length == 2 ? parts[1] : '';
    if (intPartStr.isEmpty && fracPartStr.isEmpty) return null;
    if (intPartStr.isNotEmpty && !_digitsOnly.hasMatch(intPartStr)) {
      return null;
    }
    if (fracPartStr.isNotEmpty && !_digitsOnly.hasMatch(fracPartStr)) {
      return null;
    }

    final whole = intPartStr.isEmpty ? 0 : int.parse(intPartStr);
    if (whole > maxSupportedGrams) return null;

    final int absGrams;
    switch (unit) {
      case ScaleUnit.gram:
        final tenthDigit =
            fracPartStr.isEmpty ? 0 : int.parse(fracPartStr[0]);
        absGrams = whole + (tenthDigit >= 5 ? 1 : 0);
      case ScaleUnit.kilogram:
        final padded = fracPartStr.padRight(4, '0');
        final millis = int.parse(padded.substring(0, 3));
        final fourthDigit = int.parse(padded[3]);
        absGrams = whole * 1000 + millis + (fourthDigit >= 5 ? 1 : 0);
      case ScaleUnit.pound:
        final scaled1e4 = _toFixed1e4(whole, fracPartStr);
        if (scaled1e4 == null) return null;
        // 1 lb = 453.59237 g -> (scaled1e4 * 45359237 + 5e8) ~/ 1e9
        absGrams = (scaled1e4 * 45359237 + 500000000) ~/ 1000000000;
      case ScaleUnit.ounce:
        final scaled1e4 = _toFixed1e4(whole, fracPartStr);
        if (scaled1e4 == null) return null;
        // 1 oz = 28.34952 g -> (scaled1e4 * 2834952 + 5e8) ~/ 1e9
        absGrams = (scaled1e4 * 2834952 + 500000000) ~/ 1000000000;
    }

    if (absGrams > maxSupportedGrams) return null;
    return negative ? -absGrams : absGrams;
  }

  static final RegExp _digitsOnly = RegExp(r'^[0-9]+$');

  static int? _toFixed1e4(int whole, String fracPartStr) {
    if (whole > 20000) return null;
    final padded = fracPartStr.padRight(5, '0');
    final frac4 = int.parse(padded.substring(0, 4));
    final fifth = int.parse(padded[4]);
    return whole * 10000 + frac4 + (fifth >= 5 ? 1 : 0);
  }

  static ScaleReading? _parseCommaSeparatedFrame(
    String sanitized, {
    required ScaleFrameFormat preferredFormat,
    required ScaleUnit defaultUnit,
    required AppClock clock,
  }) {
    final tokens =
        sanitized.split(',').map((String s) => s.trim()).toList(growable: false);
    if (tokens.length < 2) return null;

    var stability = ScaleStability.unstable;
    var isNet = false;
    var hasStabilityToken = false;

    for (final token in tokens.sublist(0, tokens.length - 1)) {
      final upper = token.toUpperCase();
      if (upper == 'ST' || upper == 'S') {
        stability = ScaleStability.stable;
        hasStabilityToken = true;
      } else if (upper == 'US' || upper == 'U') {
        stability = ScaleStability.unstable;
        hasStabilityToken = true;
      } else if (upper == 'OL' || upper == 'OV' || upper == 'ERR') {
        stability = ScaleStability.overload;
        hasStabilityToken = true;
      } else if (upper == 'UL') {
        stability = ScaleStability.underload;
        hasStabilityToken = true;
      } else if (upper == 'NT' || upper == 'NET') {
        isNet = true;
      } else if (upper == 'GS' || upper == 'GROSS') {
        isNet = false;
      }
    }

    final payloadToken = tokens.last;
    final payloadUpper = payloadToken.toUpperCase();
    if (stability == ScaleStability.overload ||
        payloadUpper.contains('OL') ||
        payloadUpper.contains('---')) {
      return ScaleReading(
        grams: 0,
        sourceUnit: defaultUnit,
        stability: ScaleStability.overload,
        isNetWeight: isNet,
        format: preferredFormat,
        timestamp: clock.now(),
        rawSummary: sanitized,
      );
    }
    if (stability == ScaleStability.underload) {
      return ScaleReading(
        grams: 0,
        sourceUnit: defaultUnit,
        stability: ScaleStability.underload,
        isNetWeight: isNet,
        format: preferredFormat,
        timestamp: clock.now(),
        rawSummary: sanitized,
      );
    }

    if (!hasStabilityToken) {
      return null;
    }

    final parsedWeight = _extractWeight(payloadToken, defaultUnit: defaultUnit);
    if (parsedWeight == null) return null;

    final (grams, unit) = parsedWeight;
    final finalStability =
        grams == 0 && stability == ScaleStability.stable
            ? ScaleStability.zero
            : stability;

    return ScaleReading(
      grams: grams,
      sourceUnit: unit,
      stability: finalStability,
      isNetWeight: isNet,
      format: preferredFormat,
      timestamp: clock.now(),
      rawSummary: sanitized,
    );
  }

  static ScaleReading? _parseToledoOrSicsFrame(
    String sanitized, {
    required ScaleUnit defaultUnit,
    required AppClock clock,
  }) {
    final sicsMatch = _sicsPattern.firstMatch(sanitized);
    if (sicsMatch != null) {
      final code = sicsMatch.group(1)!.toUpperCase();
      if (code == '+') {
        return ScaleReading(
          grams: 0,
          sourceUnit: defaultUnit,
          stability: ScaleStability.overload,
          isNetWeight: false,
          format: ScaleFrameFormat.toledo8217,
          timestamp: clock.now(),
          rawSummary: sanitized,
        );
      }
      if (code == '-' || code == 'I') {
        return ScaleReading(
          grams: 0,
          sourceUnit: defaultUnit,
          stability: code == '-'
              ? ScaleStability.underload
              : ScaleStability.unstable,
          isNetWeight: false,
          format: ScaleFrameFormat.toledo8217,
          timestamp: clock.now(),
          rawSummary: sanitized,
        );
      }
      final numStr = sicsMatch.group(2);
      final unitStr = sicsMatch.group(3);
      if (numStr == null) return null;
      final unit =
          unitStr == null ? defaultUnit : (ScaleUnit.tryParse(unitStr) ?? defaultUnit);
      final grams = parseDecimalToGrams(numStr, unit);
      if (grams == null) return null;
      final stability = code == 'S'
          ? (grams == 0 ? ScaleStability.zero : ScaleStability.stable)
          : ScaleStability.unstable;
      return ScaleReading(
        grams: grams,
        sourceUnit: unit,
        stability: stability,
        isNetWeight: false,
        format: ScaleFrameFormat.toledo8217,
        timestamp: clock.now(),
        rawSummary: sanitized,
      );
    }

    if (sanitized.startsWith('=')) {
      final body = sanitized.substring(1).trim();
      final parsedWeight = _extractWeight(body, defaultUnit: defaultUnit);
      if (parsedWeight == null) return null;
      final (grams, unit) = parsedWeight;
      return ScaleReading(
        grams: grams,
        sourceUnit: unit,
        stability: grams == 0 ? ScaleStability.zero : ScaleStability.stable,
        isNetWeight: false,
        format: ScaleFrameFormat.toledo8217,
        timestamp: clock.now(),
        rawSummary: sanitized,
      );
    }

    return null;
  }

  static ScaleReading? _parseGenericAsciiFrame(
    String sanitized, {
    required ScaleUnit defaultUnit,
    required AppClock clock,
  }) {
    final upper = sanitized.toUpperCase();
    if (upper == 'OL' || upper == 'OVER' || upper == 'OVERLOAD') {
      return ScaleReading(
        grams: 0,
        sourceUnit: defaultUnit,
        stability: ScaleStability.overload,
        isNetWeight: false,
        format: ScaleFrameFormat.genericAscii,
        timestamp: clock.now(),
        rawSummary: sanitized,
      );
    }

    final parsedWeight = _extractWeight(sanitized, defaultUnit: defaultUnit);
    if (parsedWeight == null) return null;
    final (grams, unit) = parsedWeight;

    final isNet = upper.contains('NET') || upper.contains('NT');
    final stability = upper.contains('US') || upper.contains('UNSTABLE')
        ? ScaleStability.unstable
        : (grams == 0 ? ScaleStability.zero : ScaleStability.stable);

    return ScaleReading(
      grams: grams,
      sourceUnit: unit,
      stability: stability,
      isNetWeight: isNet,
      format: ScaleFrameFormat.genericAscii,
      timestamp: clock.now(),
      rawSummary: sanitized,
    );
  }

  static (int, ScaleUnit)? _extractWeight(
    String raw, {
    required ScaleUnit defaultUnit,
  }) {
    final matches = _numberAndUnitPattern.allMatches(raw).toList();
    if (matches.length != 1) return null;
    final match = matches.first;
    final prefix = raw.substring(0, match.start).trim().toUpperCase();
    final suffix = raw.substring(match.end).trim();
    if (suffix.isNotEmpty) return null;
    if (prefix.isNotEmpty &&
        !const <String>{'W:', 'WT:', 'WT', 'N:', 'G:'}.contains(prefix)) {
      return null;
    }

    final numToken = match.group(1)!;
    final unitToken = match.group(2);
    final ScaleUnit unit;
    if (unitToken == null) {
      unit = defaultUnit;
    } else {
      final parsed = ScaleUnit.tryParse(unitToken);
      if (parsed == null) return null;
      unit = parsed;
    }

    final grams = parseDecimalToGrams(numToken, unit);
    if (grams == null) return null;
    return (grams, unit);
  }

  static String _sanitizeSummary(String raw) {
    final buffer = StringBuffer();
    for (final rune in raw.runes) {
      if (rune >= 0x20 && rune <= 0x7E) {
        buffer.writeCharCode(rune);
      }
    }
    return buffer.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  static String _formatHexSummary(Uint8List bytes) {
    return bytes
        .take(12)
        .map((int b) => b.toRadixString(16).padLeft(2, '0').toUpperCase())
        .join(' ');
  }
}

/// Debounces jittery scale frames and gates `isLockedStable` until
/// [requiredStableFrames] consecutive frames settle within [jitterToleranceGrams]
/// over [debounceDuration] (`Phase 108`).
class ScaleReadingStabilizer {
  ScaleReadingStabilizer({
    this.requiredStableFrames = 3,
    this.jitterToleranceGrams = 2,
    this.debounceDuration = const Duration(milliseconds: 150),
    this.clock = const SystemClock(),
  })  : assert(requiredStableFrames >= 1),
        assert(jitterToleranceGrams >= 0);

  final int requiredStableFrames;
  final int jitterToleranceGrams;
  final Duration debounceDuration;
  final AppClock clock;

  int _softwareTareGrams = 0;
  int? _anchorGrams;
  int _consecutiveCount = 0;
  DateTime? _windowStart;
  ScaleReading? _lastRaw;

  int get softwareTareGrams => _softwareTareGrams;

  /// Sets software tare to the latest raw reading's grams (returns new tare).
  int captureSoftwareTare() {
    final latest = _lastRaw;
    if (latest == null || latest.isError) return _softwareTareGrams;
    _softwareTareGrams = latest.grams;
    resetStabilityWindow();
    return _softwareTareGrams;
  }

  void setSoftwareTare(int grams) {
    _softwareTareGrams = grams;
    resetStabilityWindow();
  }

  void clearSoftwareTare() {
    _softwareTareGrams = 0;
    resetStabilityWindow();
  }

  void resetStabilityWindow() {
    _anchorGrams = null;
    _consecutiveCount = 0;
    _windowStart = null;
  }

  /// Processes a parsed [rawReading] and returns the tare-adjusted reading with
  /// updated `isLockedStable` status.
  ScaleReading process(ScaleReading rawReading) {
    _lastRaw = rawReading;

    if (rawReading.isError) {
      resetStabilityWindow();
      return rawReading.copyWith(isLockedStable: false);
    }

    final adjusted = rawReading.withSoftwareTare(_softwareTareGrams);
    if (!adjusted.isStable) {
      resetStabilityWindow();
      return adjusted.copyWith(isLockedStable: false);
    }

    final now = clock.now();
    final anchor = _anchorGrams;
    if (anchor == null ||
        (adjusted.grams - anchor).abs() > jitterToleranceGrams) {
      _anchorGrams = adjusted.grams;
      _consecutiveCount = 1;
      _windowStart = now;
    } else {
      _consecutiveCount++;
    }

    final elapsed = _windowStart == null
        ? Duration.zero
        : now.difference(_windowStart!);
    final locked = _consecutiveCount >= requiredStableFrames &&
        elapsed >= debounceDuration;

    return adjusted.copyWith(isLockedStable: locked);
  }
}
