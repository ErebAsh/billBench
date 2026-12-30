// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';
import 'dart:typed_data';

import 'package:billbench/app/theme.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/parked_cart_store.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/features/billing/continuous_voice_bar.dart';
import 'package:billbench/services/voice/native_audio_probe.dart';
import 'package:billbench/services/voice/on_device_stt_engine.dart';
import 'package:billbench/services/voice/speech_recognizer_service.dart';
import 'package:billbench/services/voice/vad_stream_controller.dart';
import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _InMemoryParkedStore implements ParkedCartStore {
  @override
  AppClock get clock => const SystemClock();

  @override
  String get fileName => ParkedCartStore.defaultFileName;

  @override
  Future<void> clearParkedCarts() async {}

  @override
  Future<ParkedCart?> getParkedCart(String id) async => null;

  @override
  Future<List<ParkedCart>> listParkedCarts() async => const <ParkedCart>[];

  @override
  Future<bool> removeParkedCart(String id) async => false;

  @override
  Future<void> saveParkedCart(ParkedCart cart) async {}
}

class _RejectingCapture implements InMemoryAudioCapture {
  _RejectingCapture(this.errorToEmit);

  final Object errorToEmit;

  @override
  Stream<Float32List> startPcmStream({required int sampleRate}) {
    final c = StreamController<Float32List>();
    Future<void>.microtask(() {
      if (!c.isClosed) c.addError(errorToEmit);
    });
    return c.stream;
  }

  @override
  Future<void> stopPcmStream() async {}
}

class _WorkingMockCapture implements InMemoryAudioCapture {
  StreamController<Float32List>? _controller;
  int stopCalls = 0;

  @override
  Stream<Float32List> startPcmStream({required int sampleRate}) {
    _controller?.close();
    _controller = StreamController<Float32List>();
    return _controller!.stream;
  }

  @override
  Future<void> stopPcmStream() async {
    stopCalls += 1;
    await _controller?.close();
    _controller = null;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const methodChannel = MethodChannel('billbench/audio_pcm');
  const eventChannelName = 'billbench/audio_pcm_stream';

  tearDown(() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(methodChannel, null);
    messenger.setMockMethodCallHandler(
      const MethodChannel(eventChannelName),
      null,
    );
  });

  group('Phase 151: AudioFrameValidator & volatile RAM scrubbing', () {
    test('normalizes Int16 PCM, sanitizes NaN/Inf/clipping, and scrubs zeroed buffers', () {
      final raw16 = Int16List.fromList(<int>[-32768, 0, 16384, 32767]);
      final norm = AudioFrameValidator.normalizeInt16(raw16);
      expect(norm.length, 4);
      expect(norm[0], closeTo(-1.0, 1e-5));
      expect(norm[1], 0.0);
      expect(norm[2], closeTo(0.5, 1e-4));
      expect(norm[3], closeTo(1.0, 1e-4));

      final dirty = Float32List.fromList(<double>[
        double.nan,
        double.infinity,
        1.8,
        -1.5,
        0.5,
      ]);
      final metrics = AudioFrameValidator.sanitizeInPlace(dirty);
      expect(metrics.sampleCount, 5);
      expect(metrics.nonFiniteCorrected, 2);
      expect(metrics.clippedSamples, 2);
      expect(metrics.isClipping, isTrue);
      expect(metrics.peakAbs, closeTo(1.0, 1e-6));
      expect(dirty[0], 0.0);
      expect(dirty[1], 0.0);
      expect(dirty[2], 1.0);
      expect(dirty[3], -1.0);
      expect(dirty[4], 0.5);

      AudioFrameValidator.scrub(dirty);
      expect(dirty.every((double s) => s == 0.0), isTrue);
    });
  });

  group('Phase 151: NativeAudioProbe channel contracts', () {
    test('checkPermission, requestPermission, getAudioStatus, and openAppSettings parse all states cleanly', () async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      String nextPerm = 'denied';
      bool openSettingsResult = true;

      messenger.setMockMethodCallHandler(methodChannel, (MethodCall call) async {
        return switch (call.method) {
          'checkPermission' => nextPerm,
          'requestPermission' => 'granted',
          'getAudioStatus' => <String, Object?>{
              'capturing': true,
              'sampleRate': 16000,
              'frameSamples': 320,
              'minBufferBytes': 5120,
              'audioSource': 'voice_recognition',
              'framesEmitted': 42,
              'samplesEmitted': 13440,
              'overrunCount': 1,
              'lastError': null,
            },
          'openAppSettings' => openSettingsResult,
          _ => null,
        };
      });

      final probe = NativeAudioProbe(channel: methodChannel);
      expect(await probe.checkPermission(), AudioPermissionState.denied);
      nextPerm = 'permanentlyDenied';
      expect(
        await probe.checkPermission(),
        AudioPermissionState.permanentlyDenied,
      );
      expect(await probe.requestPermission(), AudioPermissionState.granted);

      final telemetry = await probe.getAudioStatus();
      expect(telemetry, isNotNull);
      expect(telemetry!.capturing, isTrue);
      expect(telemetry.sampleRate, 16000);
      expect(telemetry.frameSamples, 320);
      expect(telemetry.minBufferBytes, 5120);
      expect(telemetry.audioSource, 'voice_recognition');
      expect(telemetry.framesEmitted, 42);
      expect(telemetry.samplesEmitted, 13440);
      expect(telemetry.overrunCount, 1);

      expect(await probe.openAppSettings(), isTrue);

      messenger.setMockMethodCallHandler(methodChannel, null);
      expect(await probe.checkPermission(), AudioPermissionState.unavailable);
      expect(await probe.getAudioStatus(), isNull);
      expect(await probe.openAppSettings(), isFalse);
    });
  });

  group('Phase 151: MethodChannelAudioCapture & Android channel streaming', () {
    test('streams sanitized Float32List chunks, honors frameSamples, and tears down stopCapture cleanly', () async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final calls = <MethodCall>[];

      messenger.setMockMethodCallHandler(methodChannel, (MethodCall call) async {
        calls.add(call);
        if (call.method == 'startCapture') return true;
        return null;
      });
      messenger.setMockMethodCallHandler(
        const MethodChannel(eventChannelName),
        (MethodCall call) async => null,
      );

      const eventCh = EventChannel(eventChannelName);
      final configured = MethodChannelAudioCapture(methodChannel, eventCh, 320);
      final received = <Float32List>[];
      final sub = configured.startPcmStream(sampleRate: 16000).listen(received.add);

      await Future<void>.delayed(Duration.zero);
      expect(calls.single.method, 'startCapture');
      expect(calls.single.arguments, <String, Object?>{
        'sampleRate': 16000,
        'frameSamples': 320,
      });

      // Emit raw EventChannel frame (with an out-of-range value to prove sanitization).
      const codec = StandardMethodCodec();
      final payload = codec.encodeSuccessEnvelope(
        Float32List.fromList(<double>[0.25, 1.5, double.nan]),
      );
      await messenger.handlePlatformMessage(eventChannelName, payload, (_) {});
      await Future<void>.delayed(Duration.zero);

      expect(received, hasLength(1));
      expect(received.single[0], closeTo(0.25, 1e-6));
      expect(received.single[1], 1.0);
      expect(received.single[2], 0.0);

      await sub.cancel();
      await configured.stopPcmStream();
      expect(calls.last.method, 'stopCapture');
      expect(configured.frameSamples, 320);
    });

    test('maps permission_denied, permanently_denied, audio_busy, and hardware_unavailable errors', () async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

      Future<Object> captureErrorForCode(String code, String msg) async {
        messenger.setMockMethodCallHandler(methodChannel, (_) async {
          throw PlatformException(code: code, message: msg);
        });
        final capture = MethodChannelAudioCapture(
          methodChannel,
          const EventChannel(eventChannelName),
        );
        final completer = Completer<Object>();
        capture.startPcmStream(sampleRate: 16000).listen(
              (_) {},
              onError: (Object err) {
                if (!completer.isCompleted) completer.complete(err);
              },
            );
        final err = await completer.future;
        await capture.stopPcmStream();
        return err;
      }

      final permErr = await captureErrorForCode('permission_denied', 'Mic denied');
      expect(permErr, isA<SpeechPermissionDeniedException>());
      expect((permErr as SpeechPermissionDeniedException).isPermanent, isFalse);

      final permanentErr =
          await captureErrorForCode('permanently_denied', 'Open settings');
      expect(permanentErr, isA<SpeechPermissionDeniedException>());
      expect(
        (permanentErr as SpeechPermissionDeniedException).isPermanent,
        isTrue,
      );

      final busyErr = await captureErrorForCode('audio_busy', 'In another call');
      expect(busyErr, isA<SpeechCaptureException>());
      expect(
        (busyErr as SpeechCaptureException).reason,
        SpeechCaptureFailureReason.audioBusy,
      );

      final hwErr =
          await captureErrorForCode('hardware_unavailable', 'No AudioRecord');
      expect(hwErr, isA<SpeechCaptureException>());
      expect(
        (hwErr as SpeechCaptureException).reason,
        SpeechCaptureFailureReason.hardwareUnavailable,
      );
    });
  });

  group('Phase 151: VadStreamController & ContinuousVoiceBar UI integration', () {
    testWidgets(
      'surfaces Grant Mic vs Open Settings actions on permission denial and telemetry badge when capturing',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final db = AppDatabase(
          DatabaseConnection(
            NativeDatabase.memory(),
            closeStreamsSynchronously: true,
          ),
        );
        addTearDown(db.close);
        await ProductRepository(db: db).upsertProduct(
          const ProductUpsertInput(
            name: 'Sugar',
            unit: ProductUnit.kg,
            pricePaise: 4400,
          ),
        );

        final permanentDeniedController = VadStreamController(
          audioCapture: _RejectingCapture(
            const SpeechPermissionDeniedException(
              'Microphone permission disabled in Settings.',
              true,
            ),
          ),
        );
        addTearDown(permanentDeniedController.disposeController);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              parkedCartStoreProvider.overrideWithValue(_InMemoryParkedStore()),
            ],
            child: MaterialApp(
              theme: AppTheme.light,
              home: Scaffold(
                body: ContinuousVoiceBar(controller: permanentDeniedController),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const ValueKey<String>('continuous_voice_toggle_btn')),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey<String>('vad_open_settings_btn')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('vad_open_ptt_mic_btn')),
          findsOneWidget,
        );

        // Now render an active session with live telemetry and confirm 16kHz metrics appear.
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(methodChannel, (MethodCall call) async {
          if (call.method == 'getAudioStatus') {
            return <String, Object?>{
              'capturing': true,
              'sampleRate': 16000,
              'frameSamples': 320,
              'minBufferBytes': 5120,
              'audioSource': 'voice_recognition',
              'framesEmitted': 25,
              'samplesEmitted': 8000,
              'overrunCount': 0,
              'lastError': null,
            };
          }
          return null;
        });

        final activeController = VadStreamController(
          audioCapture: _WorkingMockCapture(),
          audioProbe: NativeAudioProbe(channel: methodChannel),
        );
        addTearDown(activeController.disposeController);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              parkedCartStoreProvider.overrideWithValue(_InMemoryParkedStore()),
            ],
            child: MaterialApp(
              theme: AppTheme.light,
              home: Scaffold(
                body: ContinuousVoiceBar(controller: activeController),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const ValueKey<String>('continuous_voice_toggle_btn')),
        );
        await tester.pumpAndSettle();

        expect(find.textContaining('16kHz • 25 frames'), findsOneWidget);
        expect(
          find.byKey(const ValueKey<String>('vad_decoder_missing_note')),
          findsOneWidget,
        );
      },
    );
  });
}
