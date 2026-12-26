// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:io';

import 'package:billbench/core/logging/app_logger.dart';
import 'package:billbench/core/logging/pii_scrubber.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  group('PiiScrubber', () {
    test('redacts Indian phones, UPI VPAs, upi:// params, and secrets', () {
      const raw =
          'Checkout failed for +91 9876543210, alt 9123456789, '
          'VPA sharma.kirana@okaxis, '
          'uri upi://pay?pa=merchant@upi&pn=Sharma%20Store&tn=BB-1043, '
          'pin=1234 password: mysecret';

      final scrubbed = PiiScrubber.scrub(raw);

      expect(scrubbed, isNot(contains('9876543210')));
      expect(scrubbed, isNot(contains('9123456789')));
      expect(scrubbed, isNot(contains('sharma.kirana@okaxis')));
      expect(scrubbed, isNot(contains('merchant@upi')));
      expect(scrubbed, isNot(contains('Sharma%20Store')));
      expect(scrubbed, isNot(contains('1234')));
      expect(scrubbed, isNot(contains('mysecret')));
      expect(scrubbed, contains('[PHONE]'));
      expect(scrubbed, contains('[VPA]'));
      expect(scrubbed, contains('[REDACTED]'));
      expect(scrubbed, contains('[SECRET]'));
    });

    test('redacts supplied customer names longest-first case-insensitively', () {
      const raw = 'Khata insert failed for customer ramesh kumar (Ramesh)';
      final scrubbed = PiiScrubber.scrub(
        raw,
        knownSensitiveValues: const <String>[
          'Ramesh',
          'Ramesh Kumar',
          'ab', // < 3 chars ignored intentionally
        ],
      );

      expect(scrubbed, isNot(contains('ramesh')));
      expect(scrubbed, isNot(contains('Kumar')));
      expect(scrubbed, contains('[REDACTED]'));
    });
  });

  group('AppLogger file persistence & rotation', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('billbench_logger_test_');
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('persists scrubbed logs to disk with zero raw PII', () async {
      final logger = AppLogger(
        directoryProvider: () async => tempDir,
        clock: FixedClock(DateTime(2026, 12, 6, 10, 30)),
        sensitiveValuesProvider: () => const <String>['Sunita Devi'],
      );

      await logger.error(
        'KhataRepo',
        'Save failed for Sunita Devi phone 9988776655',
        error: Exception('Bad VPA sunita@ybl'),
      );

      final logContent = await logger.readLogs();
      expect(logContent, contains('[ERROR] [KhataRepo]'));
      expect(logContent, isNot(contains('Sunita Devi')));
      expect(logContent, isNot(contains('9988776655')));
      expect(logContent, isNot(contains('sunita@ybl')));
      expect(logContent, contains('[REDACTED]'));
      expect(logContent, contains('[PHONE]'));
      expect(logContent, contains('[VPA]'));
    });

    test('rotates active log to .1 when maxFileBytes is exceeded', () async {
      final logger = AppLogger(
        directoryProvider: () async => tempDir,
        clock: FixedClock(DateTime(2026, 12, 6, 10, 35)),
        maxFileBytes: 220,
      );

      for (var i = 0; i < 10; i++) {
        await logger.info('RotationTest', 'Entry number $i diagnostic event');
      }

      final logsDir = Directory(p.join(tempDir.path, 'logs'));
      final active = File(p.join(logsDir.path, AppLogger.activeLogFileName));
      final rotated = File(p.join(logsDir.path, AppLogger.rotatedLogFileName));

      expect(await active.exists(), isTrue);
      expect(await rotated.exists(), isTrue);
      expect(await active.length(), lessThanOrEqualTo(220));
      expect(await rotated.length(), lessThanOrEqualTo(220));
    });

    test('installGlobalErrorHandlers scrubs FlutterError and builds safe widget', () async {
      final prevFlutterError = FlutterError.onError;
      final prevPlatformError = PlatformDispatcher.instance.onError;
      final prevBuilder = ErrorWidget.builder;

      addTearDown(() {
        FlutterError.onError = prevFlutterError;
        PlatformDispatcher.instance.onError = prevPlatformError;
        ErrorWidget.builder = prevBuilder;
      });

      final logger = AppLogger(
        directoryProvider: () async => tempDir,
        sensitiveValuesProvider: () => const <String>['Mohit Kumar'],
      );
      installGlobalErrorHandlers(logger);

      FlutterError.onError!(
        FlutterErrorDetails(
          exception: Exception('Render failed for Mohit Kumar 9811223344'),
          stack: StackTrace.current,
        ),
      );

      final logs = await logger.readLogs();
      expect(logs, contains('[ERROR] [FlutterError]'));
      expect(logs, isNot(contains('Mohit Kumar')));
      expect(logs, isNot(contains('9811223344')));

      final fallback = ErrorWidget.builder(
        FlutterErrorDetails(exception: Exception('Secret 9811223344')),
      );
      expect(fallback, isA<SafeFallbackErrorCard>());
    });
  });
}
