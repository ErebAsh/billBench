// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:convert';
import 'dart:io';

import 'package:billbench/services/voice/tts_voice_selector.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Phase 92 L10n & Offline TTS Selection', () {
    test('app_hi.arb contains every non-metadata key from app_en.arb', () async {
      final enMap = jsonDecode(
        await File('lib/l10n/app_en.arb').readAsString(),
      ) as Map<String, dynamic>;
      final hiMap = jsonDecode(
        await File('lib/l10n/app_hi.arb').readAsString(),
      ) as Map<String, dynamic>;

      final missing = <String>[];
      for (final key in enMap.keys) {
        if (key.startsWith('@')) continue;
        if (!hiMap.containsKey(key)) {
          missing.add(key);
        }
      }

      expect(missing, isEmpty, reason: 'Missing Hindi keys: $missing');
    });

    test('TtsVoiceSelector filters strictly to offline voices for locale', () {
      const voices = [
        TtsVoiceOption(
          name: 'hi-in-offline',
          locale: 'hi-IN',
          isNetworkRequired: false,
        ),
        TtsVoiceOption(
          name: 'hi-in-cloud',
          locale: 'hi-IN',
          isNetworkRequired: true,
        ),
        TtsVoiceOption(
          name: 'en-in-offline',
          locale: 'en-IN',
          isNetworkRequired: false,
        ),
      ];

      final hiOffline = TtsVoiceSelector.filterOfflineVoices(
        voices,
        languageCode: 'hi',
      );
      expect(hiOffline.map((v) => v.name), ['hi-in-offline']);
    });
  });
}
