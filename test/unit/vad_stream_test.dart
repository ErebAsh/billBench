// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:billbench/app/theme.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/parked_cart_store.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/features/billing/billing_screen.dart';
import 'package:billbench/features/billing/state/cart_notifier.dart';
import 'package:billbench/l10n/l10n.dart';
import 'package:billbench/services/voice/on_device_stt_engine.dart';
import 'package:billbench/services/voice/speech_recognizer_service.dart';
import 'package:billbench/services/voice/vad_stream_controller.dart';
import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import '../helpers/touch_target_checker.dart';

class _MemoryParkedStore implements ParkedCartStore {
  final List<ParkedCart> _items = <ParkedCart>[];

  @override
  AppClock get clock => const SystemClock();

  @override
  String get fileName => ParkedCartStore.defaultFileName;

  @override
  Future<void> clearParkedCarts() async => _items.clear();

  @override
  Future<ParkedCart?> getParkedCart(String id) async => null;

  @override
  Future<List<ParkedCart>> listParkedCarts() async =>
      List<ParkedCart>.unmodifiable(_items);

  @override
  Future<bool> removeParkedCart(String id) async => false;

  @override
  Future<void> saveParkedCart(ParkedCart cart) async => _items.add(cart);
}

class _FakePcmCapture implements InMemoryAudioCapture {
  StreamController<Float32List>? _controller;
  int stopCalls = 0;

  @override
  Stream<Float32List> startPcmStream({required int sampleRate}) {
    _controller?.close();
    _controller = StreamController<Float32List>();
    return _controller!.stream;
  }

  void push(Float32List chunk) {
    _controller?.add(chunk);
  }

  void pushError(Object error) {
    _controller?.addError(error);
  }

  @override
  Future<void> stopPcmStream() async {
    stopCalls += 1;
    await _controller?.close();
    _controller = null;
  }
}

class _ScriptedVadDecoder implements VadSegmentDecoder {
  _ScriptedVadDecoder(this.scriptedOutputs);

  final List<String> scriptedOutputs;
  int startCount = 0;
  int acceptSampleCount = 0;
  int finishCount = 0;
  bool disposed = false;

  @override
  Future<bool> prepare() async => true;

  @override
  void startSegment() {
    startCount += 1;
  }

  @override
  String acceptFrames(Float32List samples, {required int sampleRate}) {
    acceptSampleCount += samples.length;
    return '';
  }

  @override
  Future<String> finishSegment() async {
    final idx = finishCount;
    finishCount += 1;
    if (idx < scriptedOutputs.length) {
      return scriptedOutputs[idx];
    }
    return '';
  }

  @override
  Future<void> dispose() async {
    disposed = true;
  }
}

class _FakeSherpaBackend implements SherpaRecognizerBackend {
  int initCalls = 0;
  int beginCalls = 0;
  int finishCalls = 0;
  int disposeCalls = 0;

  @override
  Future<bool> initialize(SherpaModelPaths paths) async {
    initCalls += 1;
    return true;
  }

  @override
  void beginUtterance() => beginCalls += 1;

  @override
  String acceptAndDecode(Float32List samples, {required int sampleRate}) =>
      'aadha kilo';

  @override
  String finishUtterance() {
    finishCalls += 1;
    return 'aadha kilo cheeni';
  }

  @override
  void dispose() => disposeCalls += 1;
}

/// Generates synthetic voiced PCM waveform with fundamental + harmonic energy.
Float32List _makeSpeechChunk({
  required int durationMs,
  int sampleRate = 16000,
  double amplitude = 0.16,
  double freqHz = 220.0,
}) {
  final sampleCount = (sampleRate * durationMs) ~/ 1000;
  final out = Float32List(sampleCount);
  for (var i = 0; i < sampleCount; i++) {
    final t = i / sampleRate;
    out[i] = amplitude *
        (0.75 * math.sin(2 * math.pi * freqHz * t) +
            0.25 * math.sin(2 * math.pi * (freqHz * 2.1) * t));
  }
  return out;
}

Float32List _makeNoiseChunk({
  required int durationMs,
  int sampleRate = 16000,
  double amplitude = 0.005,
}) {
  final sampleCount = (sampleRate * durationMs) ~/ 1000;
  final out = Float32List(sampleCount);
  for (var i = 0; i < sampleCount; i++) {
    out[i] = (i.isEven ? amplitude : -amplitude) * 0.8;
  }
  return out;
}

void main() {
  group('VoiceActivityDetector DSP & pause segmentation', () {
    test(
      'segments multi-utterance speech pauses cleanly with pre-roll and zero impulse false triggers',
      () {
        const config = VadConfig(
          sampleRate: 16000,
          frameDurationMs: 20,
          speechRmsThreshold: 0.025,
          minSpeechFrames: 4,
          silenceHangoverMs: 640, // 32 frames
          preRollMs: 120, // 6 frames
        );
        final vad = VoiceActivityDetector(config: config);
        final frameLen = config.samplesPerFrame; // 320

        // 1) Feed ambient noise (200ms = 10 frames) + 1 single impulsive click frame.
        final noise = _makeNoiseChunk(durationMs: 200);
        for (var i = 0; i + frameLen <= noise.length; i += frameLen) {
          final res = vad.processFrame(
            Float32List.sublistView(noise, i, i + frameLen),
          );
          expect(res.isSpeechActive, isFalse);
          expect(res.hasCompletedSegment, isFalse);
        }

        // Single 20ms click spike (below minSpeechFrames=4) must NOT trigger burst.
        final click = _makeSpeechChunk(durationMs: 20, amplitude: 0.18);
        final clickRes = vad.processFrame(click);
        expect(clickRes.isSpeechActive, isFalse);

        // Return to ambient noise -> click discarded cleanly.
        for (var k = 0; k < 5; k++) {
          vad.processFrame(_makeNoiseChunk(durationMs: 20));
        }
        expect(vad.isInSpeech, isFalse);

        // 2) Feed 2 distinct speech bursts separated by 700ms silence pauses.
        final segments = <List<Float32List>>[];
        void feedBurstWithPause(int speechMs, int pauseMs) {
          final speech = _makeSpeechChunk(durationMs: speechMs);
          for (var i = 0; i + frameLen <= speech.length; i += frameLen) {
            final res = vad.processFrame(
              Float32List.sublistView(speech, i, i + frameLen),
            );
            if (res.hasCompletedSegment) {
              segments.add(res.completedSegmentFrames!);
            }
          }
          final silence = _makeNoiseChunk(durationMs: pauseMs);
          for (var i = 0; i + frameLen <= silence.length; i += frameLen) {
            final res = vad.processFrame(
              Float32List.sublistView(silence, i, i + frameLen),
            );
            if (res.hasCompletedSegment) {
              segments.add(res.completedSegmentFrames!);
            }
          }
        }

        feedBurstWithPause(500, 700);
        feedBurstWithPause(420, 700);

        expect(segments, hasLength(2));
        // Burst 1 = 25 speech frames + 6 pre-roll frames (+1 residual before trim) > 25 frames.
        expect(segments[0].length, greaterThanOrEqualTo(25));
        expect(segments[1].length, greaterThanOrEqualTo(21));

        // Reset zeroes all remaining pre-roll/active RAM buffers.
        vad.resetBuffers();
        expect(vad.currentBufferedSamples, 0);
      },
    );

    test(
      'splits uninterrupted continuous monologue cleanly at maxSegmentDurationMs',
      () {
        const config = VadConfig(
          sampleRate: 16000,
          frameDurationMs: 20,
          maxSegmentDurationMs: 1000, // 50 frames cap
          silenceHangoverMs: 300,
        );
        final vad = VoiceActivityDetector(config: config);
        final frameLen = config.samplesPerFrame;

        final longSpeech = _makeSpeechChunk(durationMs: 2400);
        var completedCount = 0;
        for (var i = 0; i + frameLen <= longSpeech.length; i += frameLen) {
          final res = vad.processFrame(
            Float32List.sublistView(longSpeech, i, i + frameLen),
          );
          if (res.hasCompletedSegment) {
            completedCount += 1;
          }
        }

        expect(completedCount, greaterThanOrEqualTo(2));
        expect(
          vad.peakBufferedSamples,
          lessThanOrEqualTo(16000 * 1200 ~/ 1000),
        );
      },
    );
  });

  group('VadStreamController session lifecycle, decoder & zero-disk guarantees',
      () {
    test(
      'streams arbitrary PCM chunks, segments 3 utterances, scrubs RAM to 0, and creates zero files',
      () async {
        final capture = _FakePcmCapture();
        final decoder = _ScriptedVadDecoder(<String>[
          'aadha kilo cheeni',
          'do packet dettol soap',
          'ek litre mustard oil',
        ]);
        final controller = VadStreamController(
          config: const VadConfig(
            silenceHangoverMs: 400,
            preRollMs: 80,
          ),
          audioCapture: capture,
          decoder: decoder,
        );
        addTearDown(controller.disposeController);

        final snapshotBefore = Directory.systemTemp
            .listSync(recursive: false)
            .where((e) => e.path.endsWith('.wav') || e.path.endsWith('.pcm'))
            .length;

        final emitted = <VadSpeechSegment>[];
        final sub = controller.segmentStream.listen(emitted.add);
        addTearDown(sub.cancel);

        expect(await controller.startSession(), isTrue);
        expect(controller.phase, VadSessionPhase.listening);

        // Push irregular chunk sizes (500ms speech in uneven pieces + 460ms silence).
        for (var b = 0; b < 3; b++) {
          final speech = _makeSpeechChunk(durationMs: 360);
          capture.push(Float32List.sublistView(speech, 0, 1750));
          await Future<void>.delayed(Duration.zero);
          capture.push(Float32List.sublistView(speech, 1750));
          await Future<void>.delayed(Duration.zero);

          capture.push(_makeNoiseChunk(durationMs: 460));
          await Future<void>.delayed(Duration.zero);
        }

        expect(emitted, hasLength(3));
        expect(
          emitted.map((e) => e.transcript).toList(),
          equals(<String>[
            'aadha kilo cheeni',
            'do packet dettol soap',
            'ek litre mustard oil',
          ]),
        );
        expect(emitted.every((e) => e.zeroedInRam), isTrue);

        // Pause -> Resume -> Background abort must scrub volatile buffers completely.
        await controller.pauseSession();
        expect(controller.phase, VadSessionPhase.paused);
        expect(controller.currentBufferedSamples, 0);

        controller.resumeSession();
        expect(controller.phase, VadSessionPhase.listening);

        capture.push(_makeSpeechChunk(durationMs: 200));
        await Future<void>.delayed(Duration.zero);

        await controller.handleLifecycleState(AppLifecycleState.paused);
        expect(controller.phase, VadSessionPhase.idle);
        expect(controller.currentBufferedSamples, 0);
        expect(capture.stopCalls, 1);

        final snapshotAfter = Directory.systemTemp
            .listSync(recursive: false)
            .where((e) => e.path.endsWith('.wav') || e.path.endsWith('.pcm'))
            .length;
        expect(snapshotAfter, equals(snapshotBefore));
      },
    );

    test(
      'surfaces permission denied state cleanly and connects SherpaVadSegmentDecoder',
      () async {
        final capture = _FakePcmCapture();
        final controller = VadStreamController(
          audioCapture: capture,
        );
        addTearDown(controller.disposeController);

        expect(await controller.startSession(), isTrue);
        capture.pushError(const SpeechPermissionDeniedException());
        await Future<void>.delayed(Duration.zero);

        expect(controller.phase, VadSessionPhase.permissionDenied);
        expect(controller.errorMessage, contains('Microphone permission'));
        expect(controller.currentBufferedSamples, 0);

        // Verify SherpaVadSegmentDecoder forwards lifecycle calls cleanly.
        final tempDir = await Directory.systemTemp.createTemp('vad_sherpa_test');
        addTearDown(() => tempDir.delete(recursive: true));
        for (final name in <String>[
          'encoder.onnx',
          'decoder.onnx',
          'joiner.onnx',
          'tokens.txt',
        ]) {
          await File(p.join(tempDir.path, name)).writeAsString('stub');
        }

        final backend = _FakeSherpaBackend();
        final sherpaDecoder = SherpaVadSegmentDecoder(
          modelPaths: SherpaModelPaths.fromDirectory(tempDir.path),
          backend: backend,
        );
        expect(await sherpaDecoder.prepare(), isTrue);
        sherpaDecoder.startSegment();
        expect(
          sherpaDecoder.acceptFrames(_makeSpeechChunk(durationMs: 40),
              sampleRate: 16000),
          'aadha kilo',
        );
        expect(await sherpaDecoder.finishSegment(), 'aadha kilo cheeni');
        await sherpaDecoder.dispose();
        expect(backend.initCalls, 1);
        expect(backend.beginCalls, 1);
        expect(backend.finishCalls, 1);
        expect(backend.disposeCalls, 1);
      },
    );
  });

  group('ContinuousVoiceBar + BillingScreen 360x800 dp widget workflow (V2)',
      () {
    late AppDatabase db;
    late ProductRepository productRepo;

    setUp(() async {
      db = AppDatabase(
        DatabaseConnection(
          NativeDatabase.memory(),
          closeStreamsSynchronously: true,
        ),
      );
      productRepo = ProductRepository(db: db, clock: FixedClock(DateTime(2026, 12, 27)));
      await productRepo.upsertProduct(
        const ProductUpsertInput(
          name: 'Sugar',
          localName: 'cheeni',
          unit: ProductUnit.kg,
          pricePaise: 4400,
          stockQty: 50000,
        ),
      );
      await productRepo.upsertProduct(
        const ProductUpsertInput(
          name: 'Dettol Soap',
          unit: ProductUnit.piece,
          pricePaise: 3500,
          stockQty: 100,
        ),
      );
    });

    tearDown(() async {
      await db.close().timeout(const Duration(seconds: 2), onTimeout: () {});
    });

    testWidgets(
      'toggles from BillingScreen, stages 2 VAD speech bursts without auto-inserting, and adds only on Confirm All',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final capture = _FakePcmCapture();
        final decoder = _ScriptedVadDecoder(<String>[
          'aadha kilo cheeni',
          'do packet dettol soap',
        ]);
        final vadController = VadStreamController(
          config: const VadConfig(silenceHangoverMs: 360, preRollMs: 80),
          audioCapture: capture,
          decoder: decoder,
        );

        final container = ProviderContainer(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            parkedCartStoreProvider.overrideWithValue(_MemoryParkedStore()),
            vadStreamControllerProvider.overrideWithValue(vadController),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: AppTheme.light,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: const BillingScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expectMinimumTouchTargets(tester);

        // Toggle Hands-Free VAD bar on BillingScreen.
        final handsFreeBtn =
            find.byKey(const ValueKey<String>('billing_handsfree_btn'));
        expect(handsFreeBtn, findsOneWidget);
        await tester.tap(handsFreeBtn);
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey<String>('continuous_voice_bar')),
          findsOneWidget,
        );
        expectMinimumTouchTargets(tester);

        // Push-once Start.
        await tester.tap(
          find.byKey(const ValueKey<String>('continuous_voice_toggle_btn')),
        );
        await tester.pumpAndSettle();
        expect(vadController.phase, VadSessionPhase.listening);

        // Stream burst #1 ("aadha kilo cheeni") + silence pause.
        capture.push(_makeSpeechChunk(durationMs: 320));
        await tester.pump();
        capture.push(_makeNoiseChunk(durationMs: 420));
        await tester.pumpAndSettle();

        // Stream burst #2 ("do packet dettol soap") + silence pause.
        capture.push(_makeSpeechChunk(durationMs: 320));
        await tester.pump();
        capture.push(_makeNoiseChunk(durationMs: 420));
        await tester.pumpAndSettle();

        // V2 safety invariant: cart MUST STILL BE EMPTY until explicit tap!
        expect(container.read(cartProvider).isEmpty, isTrue);
        expect(find.textContaining('Sugar • 500 g'), findsOneWidget);
        expect(find.textContaining('Dettol Soap • 2 pc'), findsOneWidget);

        // Confirm All -> commits both items into CartNotifier (₹22 + ₹70 = ₹92.00).
        final confirmAll =
            find.byKey(const ValueKey<String>('vad_confirm_all_btn'));
        expect(confirmAll, findsOneWidget);
        await tester.tap(confirmAll);
        await tester.pumpAndSettle();

        final cart = container.read(cartProvider);
        expect(cart.lines, hasLength(2));
        expect(cart.totalPaise, 9200);
        expect(find.text('TOTAL ₹92.00'), findsOneWidget);

        final toggleBtn =
            find.byKey(const ValueKey<String>('continuous_voice_toggle_btn'));
        await tester.ensureVisible(toggleBtn);
        await tester.tap(toggleBtn);
        await tester.pumpAndSettle();
        expect(vadController.phase, VadSessionPhase.idle);
        expect(vadController.currentBufferedSamples, 0);

        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  });
}
