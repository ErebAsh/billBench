// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/services/voice/barge_in_voice_coordinator.dart';
import 'package:billbench/services/voice/counter_tts_service.dart';
import 'package:billbench/services/voice/on_device_stt_engine.dart';
import 'package:billbench/services/voice/speech_recognizer_service.dart';
import 'package:billbench/services/voice/vad_stream_controller.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _ControllableTtsDriver implements CounterTtsDriver {
  final List<String> spoken = <String>[];
  final List<String> events = <String>[];
  int stopCalls = 0;
  bool holdSpeakUntilCompleted = false;
  bool throwMissingPlugin = false;
  Completer<void>? _activeSpeakCompleter;

  bool get isPhysicallySpeaking =>
      _activeSpeakCompleter != null && !_activeSpeakCompleter!.isCompleted;

  void finishCurrentUtterance() {
    final active = _activeSpeakCompleter;
    if (active != null && !active.isCompleted) {
      active.complete();
    }
  }

  @override
  Future<void> setLanguage(String localeTag) async {}

  @override
  Future<void> setSpeechRate(double rate) async {}

  @override
  Future<void> speak(String text) async {
    if (throwMissingPlugin) {
      throw MissingPluginException('No TTS plugin');
    }
    spoken.add(text);
    events.add('speak_start:$text');
    if (holdSpeakUntilCompleted) {
      final completer = Completer<void>();
      _activeSpeakCompleter = completer;
      await completer.future;
    }
    events.add('speak_end:$text');
  }

  @override
  Future<void> stop() async {
    stopCalls += 1;
    events.add('driver_stop');
    finishCurrentUtterance();
  }
}

class _ControllablePcmCapture implements InMemoryAudioCapture {
  StreamController<Float32List>? _stream;

  void emitSamples(Float32List samples) {
    _stream?.add(samples);
  }

  @override
  Stream<Float32List> startPcmStream({required int sampleRate}) {
    _stream?.close();
    final ctrl = StreamController<Float32List>();
    _stream = ctrl;
    return ctrl.stream;
  }

  @override
  Future<void> stopPcmStream() async {
    await _stream?.close();
    _stream = null;
  }
}

class _StubVadDecoder implements VadSegmentDecoder {
  @override
  Future<bool> prepare() async => true;

  @override
  void startSegment() {}

  @override
  String acceptFrames(Float32List samples, {required int sampleRate}) => '';

  @override
  Future<String> finishSegment() async => '2 kilo cheeni';

  @override
  Future<void> dispose() async {}
}

class _FakeSttDriver implements SpeechEngineDriver {
  @override
  final String engineLabel = 'FakeOfflineStt';

  @override
  final bool isOnlineFallback = false;

  @override
  Future<bool> isAvailable() async => true;

  @override
  Future<void> startListening({
    required String localeId,
    required SpeechPartialCallback onPartialResult,
  }) async {}

  @override
  Future<String> stopListening() async => 'ek kilo chawal';

  @override
  Future<void> cancel() async {}

  @override
  Future<void> dispose() async {}
}

Float32List _voicedPcmChunk({int sampleCount = 960}) {
  // Alternating-sign voiced wave inside plausible ZCR (~0.10) & high RMS (~0.35).
  final out = Float32List(sampleCount);
  for (var i = 0; i < sampleCount; i++) {
    out[i] = 0.45 * math.sin((i / 10.0) * math.pi);
  }
  return out;
}

Float32List _silencePcmChunk({int sampleCount = 1280}) =>
    Float32List(sampleCount);

void main() {
  group('CounterTtsFormatter spoken quantity confirmation', () {
    test('formats bilingual English & Hindi quantity confirmations without floats',
        () {
      expect(
        CounterTtsFormatter.formatQuantityConfirmation(
          itemName: 'Sugar',
          qty: 1500,
          unit: ProductUnit.kg,
          lineTotalPaise: 6600,
          language: 'en',
        ),
        'Sugar, 1.5 kilo confirmed, 66 rupees',
      );

      expect(
        CounterTtsFormatter.formatQuantityConfirmation(
          itemName: 'चीनी',
          qty: 1500,
          unit: ProductUnit.kg,
          lineTotalPaise: 6650,
          language: 'hi',
        ),
        'चीनी, 1.5 किलो पक्का, 66 रुपये 50 पैसे',
      );

      expect(
        CounterTtsFormatter.formatQuantityConfirmation(
          itemName: 'Dettol Soap',
          qty: 3,
          unit: ProductUnit.piece,
          lineTotalPaise: 10500,
          language: 'en',
        ),
        'Dettol Soap, 3 pieces confirmed, 105 rupees',
      );
    });
  });

  group('BargeInVoiceCoordinator mutual exclusion & queue', () {
    test('preempts active TTS immediately on speech onset and never speaks while mic hot',
        () async {
      final driver = _ControllableTtsDriver()..holdSpeakUntilCompleted = true;
      final tts = CounterTtsService(driver: driver);
      final coordinator = BargeInVoiceCoordinator(
        ttsService: tts,
        echoTailDelay: Duration.zero,
        recordTrace: true,
      );

      // Start speaking a confirmation readout mid-stream.
      final speakFuture = coordinator.enqueueConfirmedQuantity(
        itemName: 'Sugar',
        qty: 1000,
        unit: ProductUnit.kg,
        lineTotalPaise: 4400,
      );
      await Future<void>.delayed(Duration.zero);
      expect(tts.isSpeaking, isTrue);
      expect(driver.isPhysicallySpeaking, isTrue);
      expect(coordinator.phase, VoiceChannelPhase.speakingTts);

      // Customer starts speaking (barge-in)! TTS must stop before mic proceeds.
      await coordinator.onMicCaptureStarted(speechOnset: true);
      final firstOutcome = await speakFuture;

      expect(firstOutcome, isFalse);
      expect(tts.isSpeaking, isFalse);
      expect(tts.isPausedForBargeIn, isTrue);
      expect(driver.stopCalls, greaterThanOrEqualTo(2));
      expect(coordinator.phase, VoiceChannelPhase.suppressedBySpeech);
      expect(coordinator.telemetry.bargeInPausesCount, 1);
      expect(coordinator.telemetry.maxConcurrentViolations, 0);

      // Release mic: interrupted confirmation replays once deterministically!
      driver.holdSpeakUntilCompleted = false;
      await coordinator.onMicCaptureStopped();
      await coordinator.waitForPendingFlush();

      expect(driver.spoken.length, 2);
      expect(driver.spoken.last, 'Sugar, 1 kilo confirmed, 44 rupees');
      expect(coordinator.phase, VoiceChannelPhase.idle);
      expect(coordinator.telemetry.maxConcurrentViolations, 0);
      await coordinator.disposeCoordinator();
      await tts.disposeService();
    });

    test('queues post-confirmation readouts while mic is active and flushes in order',
        () async {
      final driver = _ControllableTtsDriver();
      final tts = CounterTtsService(driver: driver);
      final coordinator = BargeInVoiceCoordinator(
        ttsService: tts,
        echoTailDelay: Duration.zero,
        recordTrace: true,
      );

      await coordinator.onMicCaptureStarted();

      // Calling CounterTtsService directly is automatically gated & queued.
      final immediateA = await tts.speakConfirmedQuantity(
        itemName: 'Sugar',
        qty: 500,
        unit: ProductUnit.kg,
        lineTotalPaise: 2200,
      );
      final immediateB = await coordinator.enqueueConfirmedLines(
        lines: const <CounterTtsLineItem>[
          CounterTtsLineItem(
            name: 'Milk',
            qty: 1000,
            unit: ProductUnit.litre,
            totalPaise: 6200,
          ),
        ],
        cartTotalPaise: 8400,
      );
      final immediateTotal = await coordinator.enqueueBillTotal(
        lineCount: 2,
        totalPaise: 8400,
      );

      expect(immediateA, isFalse);
      expect(immediateB, isFalse);
      expect(immediateTotal, isFalse);
      expect(driver.spoken, isEmpty);
      expect(coordinator.pendingQueueLength, 3);

      await coordinator.onMicCaptureStopped();
      await coordinator.waitForPendingFlush();

      // 'immediate' bill_total runs ahead of 'postConfirmation' readouts cleanly.
      expect(driver.spoken, <String>[
        '2 items, total 84 rupees',
        'Sugar, 500 gram confirmed, 22 rupees',
        'Milk, 1 litre, 62 rupees, bill total 84 rupees',
      ]);
      expect(coordinator.pendingQueueLength, 0);
      expect(coordinator.telemetry.maxConcurrentViolations, 0);
      await coordinator.disposeCoordinator();
      await tts.disposeService();
    });

    test('coalesces stale rapid confirmation totals cleanly while queued', () async {
      final driver = _ControllableTtsDriver();
      final tts = CounterTtsService(driver: driver);
      final coordinator = BargeInVoiceCoordinator(
        ttsService: tts,
        echoTailDelay: Duration.zero,
      );

      await coordinator.onMicCaptureStarted();

      await coordinator.enqueueConfirmedLines(
        lines: const <CounterTtsLineItem>[
          CounterTtsLineItem(
            name: 'Sugar',
            qty: 1000,
            unit: ProductUnit.kg,
            totalPaise: 4400,
          ),
        ],
        cartTotalPaise: 4400,
      );
      await coordinator.enqueueConfirmedLines(
        lines: const <CounterTtsLineItem>[
          CounterTtsLineItem(
            name: 'Sugar',
            qty: 2000,
            unit: ProductUnit.kg,
            totalPaise: 8800,
          ),
        ],
        cartTotalPaise: 8800,
      );
      await coordinator.enqueueConfirmedLines(
        lines: const <CounterTtsLineItem>[
          CounterTtsLineItem(
            name: 'Sugar',
            qty: 3000,
            unit: ProductUnit.kg,
            totalPaise: 13200,
          ),
        ],
        cartTotalPaise: 13200,
      );

      expect(coordinator.pendingQueueLength, 1);
      expect(coordinator.telemetry.coalescedCount, 2);

      await coordinator.onMicCaptureStopped();
      await coordinator.waitForPendingFlush();

      expect(driver.spoken, <String>[
        'Sugar, 3 kilo, 132 rupees, bill total 132 rupees',
      ]);
      await coordinator.disposeCoordinator();
      await tts.disposeService();
    });

    test('cancels echo-tail cooldown cleanly if another speech burst interrupts before flush',
        () async {
      final driver = _ControllableTtsDriver();
      final tts = CounterTtsService(driver: driver);
      final coordinator = BargeInVoiceCoordinator(
        ttsService: tts,
        echoTailDelay: const Duration(milliseconds: 60),
      );

      await coordinator.onMicCaptureStarted(speechOnset: true);
      await coordinator.enqueueConfirmedQuantity(
        itemName: 'Rice',
        qty: 1000,
        unit: ProductUnit.kg,
        lineTotalPaise: 9000,
      );
      await coordinator.onMicCaptureStopped(keepVadSessionOpen: true);

      // Cooldown timer is armed, TTS has not spoken yet.
      expect(coordinator.phase, VoiceChannelPhase.coolingDown);
      expect(driver.spoken, isEmpty);

      // Second speech burst hits 20 ms later -> cancels cooldown & keeps parked!
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await coordinator.onMicCaptureStarted(speechOnset: true);
      await Future<void>.delayed(const Duration(milliseconds: 70));

      expect(driver.spoken, isEmpty);
      expect(coordinator.pendingQueueLength, 1);

      // Now finish speech cleanly and let cooldown complete.
      await coordinator.onMicCaptureStopped();
      await Future<void>.delayed(const Duration(milliseconds: 90));
      await coordinator.waitForPendingFlush();

      expect(driver.spoken, <String>['Rice, 1 kilo confirmed, 90 rupees']);
      expect(coordinator.telemetry.maxConcurrentViolations, 0);
      await coordinator.disposeCoordinator();
      await tts.disposeService();
    });

    test('enforces strict mutual exclusion across 50+ rapid VadStreamController & PTT barge-in bursts',
        () async {
      final capture = _ControllablePcmCapture();
      final vad = VadStreamController(
        config: const VadConfig(
          frameDurationMs: 20,
          minSpeechFrames: 2,
          silenceHangoverMs: 60,
          preRollMs: 20,
        ),
        audioCapture: capture,
        decoder: _StubVadDecoder(),
      );
      final speech = SpeechRecognizerService(
        primaryEngine: _FakeSttDriver(),
        fallbackEngine: _FakeSttDriver(),
      );

      final driver = _ControllableTtsDriver();
      final tts = CounterTtsService(driver: driver);
      final coordinator = BargeInVoiceCoordinator(
        ttsService: tts,
        echoTailDelay: Duration.zero,
        recordTrace: true,
      );
      coordinator.attachVadController(vad);
      coordinator.attachSpeechService(speech);

      await vad.startSession();

      // Drive 55 rapid interleaved VAD speech bursts, silence gaps, & PTT cycles.
      for (var i = 1; i <= 55; i++) {
        // Trigger TTS readout between bursts.
        unawaited(
          coordinator.enqueueConfirmedQuantity(
            itemName: 'Item $i',
            qty: 1000,
            unit: ProductUnit.kg,
            lineTotalPaise: i * 1000,
          ),
        );

        // Rapid VAD speech onset (2 frames >= 0.35 RMS).
        capture.emitSamples(_voicedPcmChunk(sampleCount: 960));
        await Future<void>.delayed(Duration.zero);

        // Assert zero overlap invariant on every single cycle!
        expect(coordinator.isMicBlockingTts && tts.isSpeaking, isFalse);

        // Trailing silence completes burst & frees speech gate.
        capture.emitSamples(_silencePcmChunk(sampleCount: 1600));
        await Future<void>.delayed(Duration.zero);

        // Every 5th cycle, verify PTT hold & release cleanly respects exclusion.
        if (i % 5 == 0) {
          await speech.startListening();
          expect(coordinator.isMicBlockingTts, isTrue);
          await speech.stopListening();
        }
      }

      await vad.stopSession();
      await coordinator.waitForPendingFlush();

      expect(coordinator.telemetry.maxConcurrentViolations, 0);
      for (final evt in coordinator.traceEvents) {
        expect(evt.micBlocked && evt.ttsSpeaking, isFalse);
      }

      await coordinator.disposeCoordinator();
      await speech.disposeService();
      await vad.disposeController();
      await tts.disposeService();
    });

    test('degrades silently on MissingPluginException and disposes without throws',
        () async {
      final driver = _ControllableTtsDriver()..throwMissingPlugin = true;
      final tts = CounterTtsService(driver: driver);
      final coordinator = BargeInVoiceCoordinator(
        ttsService: tts,
        echoTailDelay: Duration.zero,
      );

      final res = await coordinator.enqueueConfirmedQuantity(
        itemName: 'Atta',
        qty: 5000,
        unit: ProductUnit.kg,
        lineTotalPaise: 21000,
      );
      expect(res, isFalse);
      await coordinator.disposeCoordinator();
      await tts.disposeService();
    });
  });
}
