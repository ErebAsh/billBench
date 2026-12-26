// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:io';

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/logging/app_logger.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/services/voice/counter_tts_service.dart';
import 'package:billbench/services/voice/tts_config_store.dart';
import 'package:flutter/services.dart' show MissingPluginException;
import 'package:flutter_test/flutter_test.dart';

class _FakeTtsDriver implements CounterTtsDriver {
  final List<String> spokenPhrases = <String>[];
  final List<String> languages = <String>[];
  final List<double> speechRates = <double>[];
  int stopCalls = 0;

  bool throwMissingPlugin = false;
  bool throwRuntimeError = false;

  @override
  Future<void> setLanguage(String localeTag) async {
    languages.add(localeTag);
  }

  @override
  Future<void> setSpeechRate(double rate) async {
    speechRates.add(rate);
  }

  @override
  Future<void> speak(String text) async {
    if (throwMissingPlugin) {
      throw MissingPluginException('flutter_tts missing');
    }
    if (throwRuntimeError) {
      throw StateError('TTS engine failure');
    }
    spokenPhrases.add(text);
  }

  @override
  Future<void> stop() async {
    stopCalls += 1;
  }
}

void main() {
  group('TtsConfigStore', () {
    test('defaults disabled and persists round-trip cleanly', () async {
      final tempDir = Directory.systemTemp.createTempSync('billbench_tts_cfg_');
      addTearDown(() {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });

      final store = TtsConfigStore(directoryProvider: () async => tempDir);
      final initial = await store.load();
      expect(initial.enabled, isFalse);
      expect(initial.speechRate, TtsConfig.defaultSpeechRate);

      final updated = initial.copyWith(enabled: true, speechRate: 0.65);
      await store.save(updated);

      final reloaded = await store.load();
      expect(reloaded.enabled, isTrue);
      expect(reloaded.speechRate, 0.65);

      await store.clear();
      expect((await store.load()).enabled, isFalse);
    });

    test('throws StorageFailure for corrupt JSON file', () async {
      final tempDir = Directory.systemTemp.createTempSync('billbench_tts_bad_');
      addTearDown(() {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });

      final file = File('${tempDir.path}/${TtsConfigStore.fileName}');
      await file.writeAsString('{corrupt-json');

      final store = TtsConfigStore(directoryProvider: () async => tempDir);
      await expectLater(store.load(), throwsA(isA<StorageFailure>()));
    });
  });

  group('CounterTtsFormatter', () {
    test('formats English amounts, quantities, batch confirmation & total', () {
      expect(CounterTtsFormatter.formatAmount(100), '1 rupee');
      expect(CounterTtsFormatter.formatAmount(2200), '22 rupees');
      expect(CounterTtsFormatter.formatAmount(2250), '22 rupees 50 paise');

      expect(CounterTtsFormatter.formatQty(1, ProductUnit.piece), '1 piece');
      expect(CounterTtsFormatter.formatQty(2, ProductUnit.piece), '2 pieces');
      expect(CounterTtsFormatter.formatQty(500, ProductUnit.kg), '500 gram');
      expect(CounterTtsFormatter.formatQty(1500, ProductUnit.kg), '1.5 kilo');
      expect(CounterTtsFormatter.formatQty(250, ProductUnit.litre), '250 ml');
      expect(
        CounterTtsFormatter.formatQty(2000, ProductUnit.litre),
        '2 litre',
      );

      final single = CounterTtsFormatter.formatConfirmedBatchSummary(
        lines: const <CounterTtsLineItem>[
          CounterTtsLineItem(
            name: 'Sugar',
            qty: 500,
            unit: ProductUnit.kg,
            totalPaise: 2200,
          ),
        ],
        cartTotalPaise: 2200,
        language: 'en',
      );
      expect(single, 'Sugar, 500 gram, 22 rupees, bill total 22 rupees');

      final batch = CounterTtsFormatter.formatConfirmedBatchSummary(
        lines: const <CounterTtsLineItem>[
          CounterTtsLineItem(
            name: 'Sugar',
            qty: 500,
            unit: ProductUnit.kg,
            totalPaise: 2200,
          ),
          CounterTtsLineItem(
            name: 'Soap',
            qty: 2,
            unit: ProductUnit.piece,
            totalPaise: 6000,
          ),
        ],
        cartTotalPaise: 8200,
        language: 'en',
      );
      expect(batch, 'Added 2 items, bill total 82 rupees');

      expect(
        CounterTtsFormatter.formatBillTotal(
          lineCount: 2,
          totalPaise: 8250,
          language: 'en',
        ),
        '2 items, total 82 rupees 50 paise',
      );
    });

    test('formats Hindi amounts, quantities, and bill total', () {
      expect(
        CounterTtsFormatter.formatAmount(4450, language: 'hi'),
        '44 रुपये 50 पैसे',
      );
      expect(
        CounterTtsFormatter.formatQty(750, ProductUnit.kg, language: 'hi'),
        '750 ग्राम',
      );
      expect(
        CounterTtsFormatter.formatQty(1500, ProductUnit.kg, language: 'hi'),
        '1.5 किलो',
      );
      expect(
        CounterTtsFormatter.formatBillTotal(
          lineCount: 0,
          totalPaise: 0,
          language: 'hi',
        ),
        'बिल खाली है',
      );
      expect(
        CounterTtsFormatter.formatBillTotal(
          lineCount: 3,
          totalPaise: 11300,
          language: 'hi',
        ),
        '3 आइटम, कुल 113 रुपये',
      );
    });
  });

  group('CounterTtsService', () {
    test('stays silent when disabled and speaks cleanly when enabled', () async {
      final driver = _FakeTtsDriver();
      var enabled = false;
      var activeLang = 'en';

      final service = CounterTtsService(
        driver: driver,
        isEnabled: () => enabled,
        resolveLanguage: () => activeLang,
      );

      final skipped = await service.speakBillTotal(
        lineCount: 1,
        totalPaise: 2200,
      );
      expect(skipped, isFalse);
      expect(driver.spokenPhrases, isEmpty);

      enabled = true;
      final spokeEn = await service.speakConfirmedLines(
        lines: const <CounterTtsLineItem>[
          CounterTtsLineItem(
            name: 'Sugar',
            qty: 500,
            unit: ProductUnit.kg,
            totalPaise: 2200,
          ),
        ],
        cartTotalPaise: 2200,
      );
      expect(spokeEn, isTrue);
      expect(driver.languages, <String>['en-IN']);
      expect(driver.speechRates, <double>[TtsConfig.defaultSpeechRate]);
      expect(driver.spokenPhrases.last, contains('bill total 22 rupees'));

      activeLang = 'hi';
      final spokeHi = await service.speakBillTotal(
        lineCount: 2,
        totalPaise: 11300,
      );
      expect(spokeHi, isTrue);
      expect(driver.languages, <String>['en-IN', 'hi-IN']);
      expect(driver.spokenPhrases.last, '2 आइटम, कुल 113 रुपये');
    });

    test('degrades non-fatally when TTS engine throws', () async {
      final tempDir = Directory.systemTemp.createTempSync('billbench_tts_log_');
      addTearDown(() {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });

      final driver = _FakeTtsDriver()..throwMissingPlugin = true;
      final logger = AppLogger(directoryProvider: () async => tempDir);
      final service = CounterTtsService(
        driver: driver,
        logger: logger,
      );

      expect(await service.speakPhrase('Total 50 rupees'), isFalse);

      driver
        ..throwMissingPlugin = false
        ..throwRuntimeError = true;
      expect(await service.speakPhrase('Total 50 rupees'), isFalse);

      await service.stop();
      await service.disposeService();
      expect(await service.speakPhrase('After dispose'), isFalse);
    });
  });
}
