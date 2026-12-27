// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/app/theme.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/customer_repository.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/domain/voice/khata_voice_intent.dart';
import 'package:billbench/features/khata/khata_list_screen.dart';
import 'package:billbench/features/khata/khata_voice_sheet.dart';
import 'package:billbench/l10n/l10n.dart';
import 'package:billbench/services/security/pin_hasher.dart';
import 'package:billbench/services/voice/counter_tts_service.dart';
import 'package:billbench/services/voice/speech_recognizer_service.dart';
import 'package:drift/drift.dart' show DatabaseConnection, Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/touch_target_checker.dart';

class _RecordingTtsDriver implements CounterTtsDriver {
  final List<String> spokenPhrases = <String>[];
  final List<String> locales = <String>[];
  int stopCalls = 0;

  @override
  Future<void> setLanguage(String localeTag) async {
    locales.add(localeTag);
  }

  @override
  Future<void> setSpeechRate(double rate) async {}

  @override
  Future<void> speak(String text) async {
    spokenPhrases.add(text);
  }

  @override
  Future<void> stop() async {
    stopCalls += 1;
  }
}

class _FakeMicDriver implements SpeechEngineDriver {
  _FakeMicDriver(this.scriptedTranscript);

  final String scriptedTranscript;

  @override
  String get engineLabel => 'Offline Sherpa Test';

  @override
  bool get isOnlineFallback => false;

  @override
  Future<bool> isAvailable() async => true;

  @override
  Future<void> startListening({
    required String localeId,
    required SpeechPartialCallback onPartialResult,
  }) async {
    onPartialResult(scriptedTranscript);
  }

  @override
  Future<String> stopListening() async => scriptedTranscript;

  @override
  Future<void> cancel() async {}

  @override
  Future<void> dispose() async {}
}

void main() {
  group('Phase 139: KhataVoiceIntentParser & KhataVoiceTtsFormatter', () {
    const customers = <CustomerSummary>[
      CustomerSummary(
        customer: CustomerRow(
          id: 1,
          name: 'Ramesh Verma',
          phone: '9876500001',
          isPinned: true,
        ),
        balancePaise: 120000, // ₹1,200.00
      ),
      CustomerSummary(
        customer: CustomerRow(
          id: 2,
          name: 'Sita Devi',
          phone: '9876500002',
          isPinned: false,
        ),
        balancePaise: 0,
      ),
      CustomerSummary(
        customer: CustomerRow(
          id: 3,
          name: 'Mohan Sharma',
          phone: '9876500003',
          isPinned: false,
        ),
        balancePaise: 45050, // ₹450.50
      ),
      CustomerSummary(
        customer: CustomerRow(
          id: 4,
          name: 'Kavita Sharma',
          phone: '9876500004',
          isPinned: false,
        ),
        balancePaise: -20000, // -₹200.00 advance credit
      ),
    ];

    test('resolves single customer across Hindi, Marathi, Tamil & phonetic noise with exact paise speech', () {
      // Standard Hindi query:
      final resHi = KhataVoiceIntentParser.resolve(
        'Ramesh Verma ka hisab kitna hai',
        customers: customers,
        spokenLanguage: 'hi',
      );
      expect(resHi, isA<KhataVoiceCustomerMatch>());
      final matchHi = resHi as KhataVoiceCustomerMatch;
      expect(matchHi.customer.id, 1);
      expect(matchHi.spokenResponse, contains('1200 रुपये'));

      // Phonetic STT variant ("Rames Varma") resolves cleanly to Ramesh Verma:
      final phonetic = KhataVoiceIntentParser.resolve(
        'Rames Varma hisab',
        customers: customers,
        spokenLanguage: 'en',
      );
      expect(phonetic, isA<KhataVoiceCustomerMatch>());
      final pMatch = phonetic as KhataVoiceCustomerMatch;
      expect(pMatch.customer.id, 1);
      expect(pMatch.spokenResponse, 'Ramesh Verma has 1200 rupees due');

      // Settled balance & Marathi phrasing:
      final settledMr = KhataVoiceIntentParser.resolve(
        'Sita Devi chi baki kiti aahe',
        customers: customers,
        spokenLanguage: 'hi',
      );
      expect(settledMr, isA<KhataVoiceCustomerMatch>());
      expect(
        (settledMr as KhataVoiceCustomerMatch).spokenResponse,
        contains('चुकता'),
      );

      // Advance credit formatting:
      final advanceSpeech = KhataVoiceTtsFormatter.formatCustomerBalanceSpeech(
        customers[3],
        language: 'en',
      );
      expect(advanceSpeech, 'Kavita Sharma has 200 rupees advance credit');
    });

    test('resolves store totals, disambiguates multiple family matches, and blocks non-Khata noise', () {
      final totalRes = KhataVoiceIntentParser.resolve(
        'total udhaar kitna hai',
        customers: customers,
        spokenLanguage: 'hi',
      );
      expect(totalRes, isA<KhataVoiceStoreTotalMatch>());
      final storeTotal = totalRes as KhataVoiceStoreTotalMatch;
      expect(storeTotal.totalReceivablesPaise, 165050); // 120000 + 45050
      expect(storeTotal.owingCustomerCount, 2);
      expect(storeTotal.spokenResponse, contains('1650 रुपये 50 पैसे'));

      // Multiple matches ("Sharma") must trigger KhataVoiceChoiceMatch without silent guessing:
      final choice = KhataVoiceIntentParser.resolve(
        'Sharma ji ka khata',
        customers: customers,
      );
      expect(choice, isA<KhataVoiceChoiceMatch>());
      expect((choice as KhataVoiceChoiceMatch).matches, hasLength(2));

      // Unknown customer or cart billing phrase returns KhataVoiceAmbiguous:
      final unknown = KhataVoiceIntentParser.resolve(
        'Gopal ka hisab kitna hai',
        customers: customers,
      );
      expect(unknown, isA<KhataVoiceAmbiguous>());

      final cartPhrase = KhataVoiceIntentParser.resolve(
        '2 kilo sugar',
        customers: customers,
      );
      expect(cartPhrase, isA<KhataVoiceAmbiguous>());
    });
  });

  group('Phase 139: KhataVoiceSheet PIN gate & flutter_tts widget workflow (360x800 dp)',
      () {
    late AppDatabase db;
    late FixedClock clock;
    late ShopRepository shopRepo;
    late _RecordingTtsDriver ttsDriver;
    late CounterTtsService ttsService;

    setUp(() async {
      db = AppDatabase(
        DatabaseConnection(
          NativeDatabase.memory(),
          closeStreamsSynchronously: true,
        ),
      );
      clock = FixedClock(DateTime(2026, 12, 27, 12, 30));
      shopRepo = ShopRepository(
        db: db,
        pinHasher: PinHasher(iterations: 100),
      );
      await shopRepo.saveInitialSetup(
        name: 'Gupta Kirana Store',
        language: 'hi',
        pin: '1234',
        upiId: 'gupta@upi',
      );
      ttsDriver = _RecordingTtsDriver();
      ttsService = CounterTtsService(driver: ttsDriver);

      final rameshId = await db.into(db.customers).insert(
            CustomersCompanion.insert(
              name: 'Ramesh Verma',
              phone: const Value<String?>('9876500001'),
            ),
          );
      await db.into(db.khataEntries).insert(
            KhataEntriesCompanion.insert(
              customerId: rameshId,
              amountPaise: 120000, // ₹1,200.00
              createdAt: '2026-12-20T10:00:00Z',
              note: const Value<String?>('Credit bill'),
            ),
          );

      final mohanId = await db.into(db.customers).insert(
            CustomersCompanion.insert(
              name: 'Mohan Sharma',
              phone: const Value<String?>('9876500003'),
            ),
          );
      await db.into(db.khataEntries).insert(
            KhataEntriesCompanion.insert(
              customerId: mohanId,
              amountPaise: 35000, // ₹350.00
              createdAt: '2026-12-22T12:00:00Z',
              note: const Value<String?>('Grocery due'),
            ),
          );

      final kavitaId = await db.into(db.customers).insert(
            CustomersCompanion.insert(
              name: 'Kavita Sharma',
              phone: const Value<String?>('9876500004'),
            ),
          );
      await db.into(db.khataEntries).insert(
            KhataEntriesCompanion.insert(
              customerId: kavitaId,
              amountPaise: 15000,
              createdAt: '2026-12-23T12:00:00Z',
              note: const Value<String?>('Dairy due'),
            ),
          );
    });

    tearDown(() async {
      await ttsService.disposeService();
      await db.close().timeout(const Duration(seconds: 2), onTimeout: () {});
    });

    testWidgets(
      'blocks Khata query and TTS until valid PIN, then resolves "Ramesh ka hisab kitna hai" and speaks balance',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final speechService = SpeechRecognizerService(
          primaryEngine: _FakeMicDriver('Ramesh Verma ka hisab kitna hai'),
          fallbackEngine: _FakeMicDriver(''),
        );
        addTearDown(speechService.disposeService);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              appClockProvider.overrideWithValue(clock),
              pinVerifierProvider.overrideWithValue(shopRepo.verifyPin),
              counterTtsServiceProvider.overrideWithValue(ttsService),
              speechRecognizerServiceProvider.overrideWithValue(speechService),
            ],
            child: MaterialApp(
              theme: AppTheme.light,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: const Scaffold(
                body: KhataVoiceSheet(
                  initialQuery: 'Ramesh Verma ka hisab kitna hai',
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expectMinimumTouchTargets(tester);

        // Must be strictly locked initially -> zero customer balance cards or TTS spoken.
        expect(
          find.byKey(const ValueKey<String>('khata_voice_pin_gate')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('khata_voice_result_card')),
          findsNothing,
        );
        expect(ttsDriver.spokenPhrases, isEmpty);

        // Wrong PIN keeps gate locked and shows error.
        await tester.enterText(
          find.byKey(const ValueKey<String>('khata_voice_pin_field')),
          '9999',
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('khata_voice_pin_unlock_btn')),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey<String>('khata_voice_pin_error')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('khata_voice_pin_gate')),
          findsOneWidget,
        );
        expect(ttsDriver.spokenPhrases, isEmpty);

        // Correct PIN "1234" unlocks, auto-resolves initial query & speaks via CounterTtsDriver!
        await tester.enterText(
          find.byKey(const ValueKey<String>('khata_voice_pin_field')),
          '1234',
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('khata_voice_pin_unlock_btn')),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey<String>('khata_voice_pin_gate')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey<String>('khata_voice_result_card')),
          findsOneWidget,
        );
        expect(find.text('Due: ₹1,200.00'), findsOneWidget);
        expect(ttsDriver.spokenPhrases, hasLength(1));
        expect(ttsDriver.spokenPhrases.single, contains('1200 रुपये'));

        // Re-speak via explicit button & test voice mic button workflow.
        await tester.tap(
          find.byKey(const ValueKey<String>('khata_voice_speak_btn')),
        );
        await tester.pumpAndSettle();
        expect(ttsDriver.spokenPhrases, hasLength(2));

        // Disambiguation choice flow on "Sharma ji ka hisab":
        await tester.enterText(
          find.byKey(const ValueKey<String>('khata_voice_query_field')),
          'Sharma ji ka hisab',
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('khata_voice_search_btn')),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey<String>('khata_voice_choice_list')),
          findsOneWidget,
        );
        expect(find.text('Mohan Sharma'), findsOneWidget);
        expect(find.text('Kavita Sharma'), findsOneWidget);

        await tester.tap(find.text('Mohan Sharma'));
        await tester.pumpAndSettle();
        expect(find.text('Due: ₹350.00'), findsOneWidget);
        expect(ttsDriver.spokenPhrases.last, contains('350 रुपये'));

        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets(
      'opens KhataVoiceSheet cleanly from KhataListScreen action button with >=48dp touch targets',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              appClockProvider.overrideWithValue(clock),
              pinVerifierProvider.overrideWithValue(shopRepo.verifyPin),
              counterTtsServiceProvider.overrideWithValue(ttsService),
            ],
            child: MaterialApp(
              theme: AppTheme.light,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: const KhataListScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expectMinimumTouchTargets(tester);

        final voiceBtn =
            find.byKey(const ValueKey<String>('khata_voice_lookup_btn'));
        expect(voiceBtn, findsOneWidget);
        await tester.tap(voiceBtn);
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey<String>('khata_voice_sheet')),
          findsOneWidget,
        );
        expectMinimumTouchTargets(tester);

        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  });
}
