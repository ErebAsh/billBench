// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:convert';
import 'dart:typed_data';

import 'package:billbench/core/time/clock.dart';
import 'package:billbench/services/hardware/scale_protocol.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ScaleUnit & integer decimal conversion', () {
    test('parses unit aliases case-insensitively', () {
      expect(ScaleUnit.tryParse('kg'), ScaleUnit.kilogram);
      expect(ScaleUnit.tryParse('KGS'), ScaleUnit.kilogram);
      expect(ScaleUnit.tryParse('gms'), ScaleUnit.gram);
      expect(ScaleUnit.tryParse('G'), ScaleUnit.gram);
      expect(ScaleUnit.tryParse('lbs'), ScaleUnit.pound);
      expect(ScaleUnit.tryParse('oz'), ScaleUnit.ounce);
      expect(ScaleUnit.tryParse('invalid'), isNull);
    });

    test('converts decimal strings to exact integer grams without double drift', () {
      expect(ScaleFrameParser.parseDecimalToGrams('0.750', ScaleUnit.kilogram), 750);
      expect(ScaleFrameParser.parseDecimalToGrams('+ 12.5', ScaleUnit.kilogram), 12500);
      expect(ScaleFrameParser.parseDecimalToGrams('0.3335', ScaleUnit.kilogram), 334);
      expect(ScaleFrameParser.parseDecimalToGrams('-0.125', ScaleUnit.kilogram), -125);
      expect(ScaleFrameParser.parseDecimalToGrams('455', ScaleUnit.gram), 455);
      expect(ScaleFrameParser.parseDecimalToGrams('455.6', ScaleUnit.gram), 456);
      expect(ScaleFrameParser.parseDecimalToGrams('1.0000', ScaleUnit.pound), 454);
      expect(ScaleFrameParser.parseDecimalToGrams('1.0000', ScaleUnit.ounce), 28);
    });

    test('rejects malformed or out-of-range decimal strings', () {
      expect(ScaleFrameParser.parseDecimalToGrams('', ScaleUnit.kilogram), isNull);
      expect(ScaleFrameParser.parseDecimalToGrams('1.2.3', ScaleUnit.kilogram), isNull);
      expect(ScaleFrameParser.parseDecimalToGrams('abc', ScaleUnit.gram), isNull);
      expect(
        ScaleFrameParser.parseDecimalToGrams('99999999', ScaleUnit.kilogram),
        isNull,
      );
    });
  });

  group('ScaleFrameParser ASCII protocols', () {
    final clock = FixedClock(DateTime.utc(2026, 12, 27, 8, 30));

    test('parses Essae / CAS comma-separated stable, unstable, net & overload frames', () {
      final stable = ScaleFrameParser.parseAscii('ST,GS,+  0.750kg', clock: clock);
      expect(stable, isNotNull);
      expect(stable!.grams, 750);
      expect(stable.stability, ScaleStability.stable);
      expect(stable.isNetWeight, isFalse);
      expect(stable.formattedWeight, '750 g');

      final netUnstable = ScaleFrameParser.parseAscii('US,NT,-00125.0 g', clock: clock);
      expect(netUnstable, isNotNull);
      expect(netUnstable!.grams, -125);
      expect(netUnstable.stability, ScaleStability.unstable);
      expect(netUnstable.isNetWeight, isTrue);

      final overload = ScaleFrameParser.parseAscii('OL,GS,-------', clock: clock);
      expect(overload, isNotNull);
      expect(overload!.stability, ScaleStability.overload);
      expect(overload.isError, isTrue);

      final zero = ScaleFrameParser.parseAscii('ST,GS,+0.000kg', clock: clock);
      expect(zero, isNotNull);
      expect(zero!.grams, 0);
      expect(zero.stability, ScaleStability.zero);
    });

    test('parses Toledo 8217 and SICS frames', () {
      final sicsStable = ScaleFrameParser.parseAscii(
        'S S     1.250 kg',
        format: ScaleFrameFormat.toledo8217,
        clock: clock,
      );
      expect(sicsStable, isNotNull);
      expect(sicsStable!.grams, 1250);
      expect(sicsStable.stability, ScaleStability.stable);
      expect(sicsStable.formattedWeight, '1.25 kg');

      final sicsDynamic = ScaleFrameParser.parseAscii('S D     0.455 kg', clock: clock);
      expect(sicsDynamic!.stability, ScaleStability.unstable);
      expect(sicsDynamic.grams, 455);

      final toledoContinuous = ScaleFrameParser.parseAscii('=00.750', clock: clock);
      expect(toledoContinuous!.grams, 750);
      expect(toledoContinuous.stability, ScaleStability.stable);

      final sicsOverload = ScaleFrameParser.parseAscii('S +', clock: clock);
      expect(sicsOverload!.stability, ScaleStability.overload);
    });

    test('parses generic ASCII frames and rejects noisy garbage', () {
      final generic = ScaleFrameParser.parseAscii('W:1.500kg', clock: clock);
      expect(generic!.grams, 1500);
      expect(generic.stability, ScaleStability.stable);

      expect(ScaleFrameParser.parseAscii('GARBAGE_NOISE_XYZ', clock: clock), isNull);
      expect(ScaleFrameParser.parseAscii('12.34 xyz_unit', clock: clock), isNull);
    });
  });

  group('ScaleFrameParser BLE 0x2A9D GATT packets', () {
    final clock = FixedClock(DateTime.utc(2026, 12, 27, 8, 30));

    test('decodes SI 0.005 kg resolution into exact integer grams', () {
      // flags=0x00 (SI), raw=150 (0x0096) -> 150 * 5 = 750 g
      final packet = Uint8List.fromList(<int>[0x00, 0x96, 0x00]);
      final reading = ScaleFrameParser.parseBleWeightMeasurement(packet, clock: clock);
      expect(reading, isNotNull);
      expect(reading!.grams, 750);
      expect(reading.sourceUnit, ScaleUnit.kilogram);
      expect(reading.stability, ScaleStability.stable);
    });

    test('decodes zero, overload sentinel 0xFFFF, and imperial lb packets', () {
      final zero = ScaleFrameParser.parseBleWeightMeasurement(
        Uint8List.fromList(<int>[0x00, 0x00, 0x00]),
        clock: clock,
      );
      expect(zero!.stability, ScaleStability.zero);

      final overload = ScaleFrameParser.parseBleWeightMeasurement(
        Uint8List.fromList(<int>[0x00, 0xFF, 0xFF]),
        clock: clock,
      );
      expect(overload!.stability, ScaleStability.overload);

      // flags=0x01 (Imperial), raw=100 (1.00 lb) -> 454 g
      final imperial = ScaleFrameParser.parseBleWeightMeasurement(
        Uint8List.fromList(<int>[0x01, 0x64, 0x00]),
        clock: clock,
      );
      expect(imperial!.grams, 454);
      expect(imperial.sourceUnit, ScaleUnit.pound);

      expect(
        ScaleFrameParser.parseBleWeightMeasurement(Uint8List.fromList(<int>[0x00, 0x01])),
        isNull,
      );
    });
  });

  group('ScaleStreamFramer', () {
    test('reassembles fragmented serial chunks and STX/ETX frames', () {
      final framer = ScaleStreamFramer();
      expect(framer.addBytes(Uint8List.fromList(utf8.encode('ST,GS,+0.'))), isEmpty);
      expect(framer.addBytes(Uint8List.fromList(utf8.encode('750kg\r'))), <String>[
        'ST,GS,+0.750kg',
      ]);

      final stxEtx = Uint8List.fromList(<int>[
        0x4E, 0x4F, // pre-STX noise dropped on STX
        0x02, ...utf8.encode('=01.250'), 0x03,
      ]);
      expect(framer.addBytes(stxEtx), <String>['=01.250']);
    });

    test('drops overflowing unterminated line noise safely', () {
      final framer = ScaleStreamFramer(maxBufferBytes: 32);
      final noise = Uint8List.fromList(<int>[...List<int>.filled(40, 0x41), 0x0A]);
      expect(framer.addBytes(noise), isEmpty);
      expect(framer.droppedOverflowFrames, 1);
      expect(framer.addBytes(Uint8List.fromList(utf8.encode('ST,GS,+1.000kg\n'))), <String>[
        'ST,GS,+1.000kg',
      ]);
    });
  });

  group('ScaleReadingStabilizer & tare', () {
    test('debounces jitter and locks stable only after consecutive frames & duration', () {
      final clock = FixedClock(DateTime.utc(2026, 12, 27, 8, 30, 0, 0));
      final stabilizer = ScaleReadingStabilizer(
        requiredStableFrames: 3,
        jitterToleranceGrams: 2,
        debounceDuration: const Duration(milliseconds: 150),
        clock: clock,
      );

      ScaleReading makeRaw(int grams, {ScaleStability stability = ScaleStability.stable}) {
        return ScaleReading(
          grams: grams,
          sourceUnit: ScaleUnit.kilogram,
          stability: stability,
          isNetWeight: false,
          format: ScaleFrameFormat.essaeDs,
          timestamp: clock.now(),
        );
      }

      // Unstable motion reading resets lock
      expect(stabilizer.process(makeRaw(490, stability: ScaleStability.unstable)).isLockedStable, isFalse);

      // Frame 1 at t=0ms
      expect(stabilizer.process(makeRaw(500)).isLockedStable, isFalse);

      // Frame 2 at t=80ms (still < 150ms and < 3 frames)
      clock.current = clock.current.add(const Duration(milliseconds: 80));
      expect(stabilizer.process(makeRaw(501)).isLockedStable, isFalse);

      // Frame 3 at t=140ms (3 frames, but elapsed 140ms < 150ms)
      clock.current = clock.current.add(const Duration(milliseconds: 60));
      expect(stabilizer.process(makeRaw(499)).isLockedStable, isFalse);

      // Frame 4 at t=180ms (within +-2g of anchor 500g, >= 150ms) -> locked stable!
      clock.current = clock.current.add(const Duration(milliseconds: 40));
      final locked = stabilizer.process(makeRaw(500));
      expect(locked.isLockedStable, isTrue);
      expect(locked.isCapturable, isTrue);

      // Sudden spike > tolerance resets window
      clock.current = clock.current.add(const Duration(milliseconds: 50));
      expect(stabilizer.process(makeRaw(750)).isLockedStable, isFalse);

      // Overload always clears lock immediately
      expect(
        stabilizer.process(makeRaw(0, stability: ScaleStability.overload)).isLockedStable,
        isFalse,
      );
    });

    test('applies and clears software tare offset cleanly', () {
      final clock = FixedClock(DateTime.utc(2026, 12, 27, 8, 30));
      final stabilizer = ScaleReadingStabilizer(
        requiredStableFrames: 1,
        debounceDuration: Duration.zero,
        clock: clock,
      );

      final containerReading = ScaleReading(
        grams: 120,
        sourceUnit: ScaleUnit.gram,
        stability: ScaleStability.stable,
        isNetWeight: false,
        format: ScaleFrameFormat.genericAscii,
        timestamp: clock.now(),
      );
      stabilizer.process(containerReading);
      expect(stabilizer.captureSoftwareTare(), 120);

      final filled = containerReading.copyWith(grams: 870);
      final net = stabilizer.process(filled);
      expect(net.grams, 750);
      expect(net.isNetWeight, isTrue);
      expect(net.tareGrams, 120);
      expect(net.isLockedStable, isTrue);

      stabilizer.clearSoftwareTare();
      expect(stabilizer.process(filled).grams, 870);
    });
  });

  test('ScaleCommands produce valid CRLF ASCII payloads', () {
    expect(utf8.decode(ScaleCommands.tareBytes()), 'T\r\n');
    expect(utf8.decode(ScaleCommands.zeroBytes()), 'Z\r\n');
    expect(utf8.decode(ScaleCommands.pollWeightBytes()), 'W\r\n');
    expect(utf8.decode(ScaleCommands.continuousModeBytes()), 'C\r\n');
  });
}
