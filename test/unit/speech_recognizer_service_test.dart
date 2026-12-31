// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show AppLifecycleState;

import 'package:billbench/services/voice/native_audio_probe.dart';
import 'package:billbench/services/voice/on_device_stt_engine.dart';
import 'package:billbench/services/voice/os_stt_fallback_engine.dart';
import 'package:billbench/services/voice/speech_recognizer_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

class _FakeAudioProbe extends NativeAudioProbe {
  _FakeAudioProbe({
    required AudioPermissionState initialState,
    this.requestedState = AudioPermissionState.granted,
  }) : _currentState = initialState;

  AudioPermissionState _currentState;
  final AudioPermissionState requestedState;
  int requestCalls = 0;
  int openSettingsCalls = 0;

  @override
  Future<AudioPermissionState> checkPermission() async => _currentState;

  @override
  Future<AudioPermissionState> requestPermission() async {
    requestCalls += 1;
    _currentState = requestedState;
    return _currentState;
  }

  @override
  Future<bool> openAppSettings() async {
    openSettingsCalls += 1;
    return true;
  }
}

class _GatedAudioProbe extends NativeAudioProbe {
  final Completer<AudioPermissionState> permissionCompleter =
      Completer<AudioPermissionState>();
  int requestCalls = 0;

  @override
  Future<AudioPermissionState> checkPermission() async =>
      AudioPermissionState.denied;

  @override
  Future<AudioPermissionState> requestPermission() {
    requestCalls += 1;
    return permissionCompleter.future;
  }
}

class _FakeAudioCapture implements InMemoryAudioCapture {
  StreamController<Float32List>? _controller;
  int stopCalls = 0;

  @override
  Stream<Float32List> startPcmStream({required int sampleRate}) {
    _controller = StreamController<Float32List>();
    return _controller!.stream;
  }

  void emitSamples(Float32List samples) {
    _controller?.add(samples);
  }

  @override
  Future<void> stopPcmStream() async {
    stopCalls += 1;
    await _controller?.close();
    _controller = null;
  }
}

class _FakeSherpaBackend implements SherpaRecognizerBackend {
  int initCalls = 0;
  int beginCalls = 0;
  int finishCalls = 0;
  int disposeCalls = 0;
  String nextPartial = 'aadha kilo';
  String nextFinal = 'aadha kilo cheeni';

  @override
  Future<bool> initialize(SherpaModelPaths paths) async {
    initCalls += 1;
    return true;
  }

  @override
  void beginUtterance() {
    beginCalls += 1;
  }

  @override
  String acceptAndDecode(Float32List samples, {required int sampleRate}) {
    return nextPartial;
  }

  @override
  String finishUtterance() {
    finishCalls += 1;
    return nextFinal;
  }

  @override
  void dispose() {
    disposeCalls += 1;
  }
}

class _FakeOsSpeechClient implements SpeechToTextClientAdapter {
  _FakeOsSpeechClient({
    this.initSuccess = true,
    this.emitPermissionError = false,
    this.initErrorCode,
    this.throwOnInit,
  });

  final bool initSuccess;
  final bool emitPermissionError;
  final String? initErrorCode;
  final Object? throwOnInit;
  void Function(String recognizedWords, bool finalResult)? _onResult;
  int stopCalls = 0;
  int cancelCalls = 0;

  @override
  Future<bool> initialize({
    required void Function(String errorMsg, bool permanent) onError,
  }) async {
    if (throwOnInit != null) {
      throw throwOnInit!;
    }
    if (emitPermissionError) {
      onError('error_permission', true);
    } else if (initErrorCode != null) {
      onError(initErrorCode!, true);
    }
    return initSuccess;
  }

  @override
  Future<void> listen({
    required String localeId,
    required void Function(String recognizedWords, bool finalResult) onResult,
  }) async {
    _onResult = onResult;
  }

  void emitWords(String words, {bool isFinal = false}) {
    _onResult?.call(words, isFinal);
  }

  @override
  Future<void> stop() async {
    stopCalls += 1;
  }

  @override
  Future<void> cancel() async {
    cancelCalls += 1;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory modelDir;

  setUp(() async {
    modelDir = await Directory.systemTemp.createTemp('billbench_stt_model_');
    for (final fileName in const <String>[
      'encoder.onnx',
      'decoder.onnx',
      'joiner.onnx',
      'tokens.txt',
    ]) {
      await File(p.join(modelDir.path, fileName)).writeAsString('stub');
    }
  });

  tearDown(() async {
    if (await modelDir.exists()) {
      await modelDir.delete(recursive: true);
    }
  });

  test(
      'T12: OnDeviceSttEngine processes push-to-talk audio strictly in RAM with 0 disk files and clears buffers on stop/pause',
      () async {
    final capture = _FakeAudioCapture();
    final backend = _FakeSherpaBackend();
    final primary = OnDeviceSttEngine(
      modelPaths: SherpaModelPaths.fromDirectory(modelDir.path),
      backend: backend,
      audioCapture: capture,
    );
    final fallback = OsSttFallbackEngine(
      client: _FakeOsSpeechClient(),
    );

    final service = SpeechRecognizerService(
      primaryEngine: primary,
      fallbackEngine: fallback,
    );
    final states = <SpeechEngineState>[];
    service.addListener(() => states.add(service.status));

    final started = await service.startListening(localeId: 'hi_IN');
    expect(started, isTrue);
    expect(service.status, SpeechEngineState.listening);
    expect(service.isOnlineFallbackActive, isFalse);
    expect(service.activePrivacyNotice, isNull);
    expect(backend.initCalls, 1);

    final chunk = Float32List.fromList(<double>[0.1, -0.2, 0.3, -0.4]);
    capture.emitSamples(chunk);
    await Future<void>.delayed(Duration.zero);

    expect(service.partialTranscript, 'aadha kilo');
    expect(primary.activeBufferedSampleCount, 4);

    final outcome = await service.stopListening();
    expect(outcome, isNotNull);
    expect(outcome!.transcript, 'aadha kilo cheeni');
    expect(outcome.usedOnlineFallback, isFalse);
    expect(outcome.privacyNotice, isNull);
    expect(outcome.engineLabel, 'Sherpa-ONNX Offline');
    expect(service.status, SpeechEngineState.idle);

    // RAM audio buffer zeroed + cleared, and zero files created in modelDir.
    expect(primary.activeBufferedSampleCount, 0);
    expect(chunk.every((double s) => s == 0.0), isTrue);
    final filesAfter = modelDir.listSync().map((e) => p.basename(e.path)).toSet();
    expect(filesAfter, <String>{
      'encoder.onnx',
      'decoder.onnx',
      'joiner.onnx',
      'tokens.txt',
    });

    // Verify transitions: initializing -> listening -> processing -> idle.
    expect(states, containsAllInOrder(<SpeechEngineState>[
      SpeechEngineState.initializing,
      SpeechEngineState.listening,
      SpeechEngineState.processing,
      SpeechEngineState.idle,
    ]));

    // Verify lifecycle backgrounding cancels active capture cleanly.
    await service.startListening();
    capture.emitSamples(Float32List.fromList(<double>[0.5, 0.5]));
    await Future<void>.delayed(Duration.zero);
    expect(primary.activeBufferedSampleCount, 2);

    await service.handleLifecycleState(AppLifecycleState.paused);
    expect(service.status, SpeechEngineState.idle);
    expect(primary.activeBufferedSampleCount, 0);

    await service.disposeService();
    expect(backend.disposeCalls, 1);
  });

  test(
      'Falls back to OsSttFallbackEngine with mandatory online disclosure and handles permission denial',
      () async {
    // Missing modelPaths makes OnDeviceSttEngine unavailable -> OS fallback kicks in.
    final unavailablePrimary = OnDeviceSttEngine(
      modelPaths: SherpaModelPaths.fromDirectory(
        p.join(modelDir.path, 'missing_subdir'),
      ),
    );
    final osClient = _FakeOsSpeechClient();
    final fallback = OsSttFallbackEngine(client: osClient);

    final service = SpeechRecognizerService(
      primaryEngine: unavailablePrimary,
      fallbackEngine: fallback,
    );

    final started = await service.startListening(localeId: 'en_IN');
    expect(started, isTrue);
    expect(service.isOnlineFallbackActive, isTrue);
    expect(
      service.activePrivacyNotice,
      SpeechRecognizerService.defaultOnlineFallbackNotice,
    );

    osClient.emitWords('20 rupaye ki cheeni', isFinal: true);
    final outcome = await service.stopListening();
    expect(outcome, isNotNull);
    expect(outcome!.usedOnlineFallback, isTrue);
    expect(
      outcome.privacyNotice,
      SpeechRecognizerService.defaultOnlineFallbackNotice,
    );
    expect(outcome.transcript, '20 rupaye ki cheeni');
    await service.disposeService();

    // Mic permission denial transitions cleanly to permissionDenied.
    final deniedClient = _FakeOsSpeechClient(
      initSuccess: false,
      emitPermissionError: true,
    );
    final deniedService = SpeechRecognizerService(
      primaryEngine: unavailablePrimary,
      fallbackEngine: OsSttFallbackEngine(client: deniedClient),
    );
    final deniedStart = await deniedService.startListening();
    expect(deniedStart, isFalse);
    expect(deniedService.status, SpeechEngineState.permissionDenied);
    await deniedService.disposeService();
  });

  test(
      'Finalizes active OS fallback session automatically on platform done or runtime error',
      () async {
    final unavailablePrimary = OnDeviceSttEngine(
      modelPaths: SherpaModelPaths.fromDirectory(
        p.join(modelDir.path, 'missing_subdir'),
      ),
    );
    final osClient = _FakeOsSpeechClient();
    final fallback = OsSttFallbackEngine(client: osClient);
    final service = SpeechRecognizerService(
      primaryEngine: unavailablePrimary,
      fallbackEngine: fallback,
    );

    // 1. OS emits partial/final words and signals session end without Stop tap.
    expect(await service.startListening(localeId: 'hi_IN'), isTrue);
    osClient.emitWords('aadha kilo cheeni', isFinal: true);
    fallback.onPlatformSessionEnded?.call(null);
    expect(service.status, SpeechEngineState.idle);
    final autoOutcome = service.takeLastCompletedOutcome();
    expect(autoOutcome, isNotNull);
    expect(autoOutcome!.transcript, 'aadha kilo cheeni');
    expect(service.takeLastCompletedOutcome(), isNull);

    // 2. OS network/timeout errors surface actionable guidance instead of hanging.
    expect(await service.startListening(localeId: 'hi_IN'), isTrue);
    fallback.onPlatformSessionEnded?.call('error_network');
    expect(service.status, SpeechEngineState.error);
    expect(service.errorMessage, contains('offline voice pack'));

    expect(await service.startListening(localeId: 'hi_IN'), isTrue);
    fallback.onPlatformSessionEnded?.call('error_no_match');
    expect(service.status, SpeechEngineState.error);
    expect(service.errorMessage, contains('Tap Speak'));

    await service.disposeService();
  });

  test(
      'NativeAudioProbe prompts/enforces permanent mic denial and preserves OS SpeechCaptureException details',
      () async {
    final unavailablePrimary = OnDeviceSttEngine(
      modelPaths: SherpaModelPaths.fromDirectory(
        p.join(modelDir.path, 'missing_subdir'),
      ),
    );

    // 1. Permanently denied mic surfaces isPermissionPermanentlyDenied + opens settings.
    final permDeniedProbe = _FakeAudioProbe(
      initialState: AudioPermissionState.permanentlyDenied,
    );
    final permService = SpeechRecognizerService(
      primaryEngine: unavailablePrimary,
      fallbackEngine: OsSttFallbackEngine(
        client: _FakeOsSpeechClient(),
        audioProbe: permDeniedProbe,
      ),
      audioProbe: permDeniedProbe,
    );
    expect(await permService.startListening(), isFalse);
    expect(permService.status, SpeechEngineState.permissionDenied);
    expect(permService.isPermissionPermanentlyDenied, isTrue);
    expect(await permService.openMicSettings(), isTrue);
    expect(permDeniedProbe.openSettingsCalls, 1);
    await permService.disposeService();

    // 2. Denied once -> requests permission and succeeds if granted on prompt.
    final promptGrantProbe = _FakeAudioProbe(
      initialState: AudioPermissionState.denied,
      requestedState: AudioPermissionState.granted,
    );
    final promptService = SpeechRecognizerService(
      primaryEngine: unavailablePrimary,
      fallbackEngine: OsSttFallbackEngine(
        client: _FakeOsSpeechClient(),
        audioProbe: promptGrantProbe,
      ),
      audioProbe: promptGrantProbe,
    );
    expect(await promptService.startListening(localeId: 'en_IN'), isTrue);
    expect(promptGrantProbe.requestCalls, 1);
    expect(promptService.status, SpeechEngineState.listening);
    await promptService.disposeService();

    // 3. OS init error code is preserved in errorMessage instead of generic fallback.
    final brokenOsService = SpeechRecognizerService(
      primaryEngine: unavailablePrimary,
      fallbackEngine: OsSttFallbackEngine(
        client: _FakeOsSpeechClient(
          initSuccess: false,
          initErrorCode: 'recognizerNotAvailable',
        ),
        audioProbe: _FakeAudioProbe(initialState: AudioPermissionState.granted),
      ),
    );
    expect(await brokenOsService.startListening(localeId: 'en_IN'), isFalse);
    expect(brokenOsService.status, SpeechEngineState.unavailable);
    expect(brokenOsService.errorMessage, contains('recognizerNotAvailable'));
    await brokenOsService.disposeService();

    // 4. Plugin initialize PlatformException is mapped to an actionable message.
    final missingRecognizerService = SpeechRecognizerService(
      primaryEngine: unavailablePrimary,
      fallbackEngine: OsSttFallbackEngine(
        client: _FakeOsSpeechClient(
          throwOnInit: PlatformException(
            code: 'recognizerNotAvailable',
            message: 'Speech recognition not available on this device',
          ),
        ),
        audioProbe: _FakeAudioProbe(initialState: AudioPermissionState.granted),
      ),
      audioProbe: _FakeAudioProbe(initialState: AudioPermissionState.granted),
    );
    expect(
      await missingRecognizerService.startListening(localeId: 'en_IN'),
      isFalse,
    );
    expect(missingRecognizerService.status, SpeechEngineState.unavailable);
    expect(
      missingRecognizerService.errorMessage,
      contains('Use Google Voice Sheet'),
    );
    await missingRecognizerService.disposeService();
  });

  test(
      'Requests RECORD_AUDIO before starting offline primary and ignores paused lifecycle during permission prompt',
      () async {
    final backend = _FakeSherpaBackend();
    final primary = OnDeviceSttEngine(
      modelPaths: SherpaModelPaths.fromDirectory(modelDir.path),
      backend: backend,
      audioCapture: _FakeAudioCapture(),
    );
    final probe = _FakeAudioProbe(
      initialState: AudioPermissionState.denied,
      requestedState: AudioPermissionState.granted,
    );
    final service = SpeechRecognizerService(
      primaryEngine: primary,
      fallbackEngine: OsSttFallbackEngine(client: _FakeOsSpeechClient()),
      audioProbe: probe,
    );
    expect(await service.startListening(localeId: 'hi_IN'), isTrue);
    expect(probe.requestCalls, 1);
    expect(backend.beginCalls, 1);
    expect(service.status, SpeechEngineState.listening);
    await service.cancelListening();
    await service.disposeService();

    // Permanently denied permission blocks engine startup before capture begins.
    final deniedBackend = _FakeSherpaBackend();
    final deniedPrimary = OnDeviceSttEngine(
      modelPaths: SherpaModelPaths.fromDirectory(modelDir.path),
      backend: deniedBackend,
      audioCapture: _FakeAudioCapture(),
    );
    final deniedProbe = _FakeAudioProbe(
      initialState: AudioPermissionState.permanentlyDenied,
    );
    final deniedService = SpeechRecognizerService(
      primaryEngine: deniedPrimary,
      fallbackEngine: OsSttFallbackEngine(client: _FakeOsSpeechClient()),
      audioProbe: deniedProbe,
    );
    expect(await deniedService.startListening(localeId: 'hi_IN'), isFalse);
    expect(deniedService.status, SpeechEngineState.permissionDenied);
    expect(deniedService.isPermissionPermanentlyDenied, isTrue);
    expect(deniedBackend.beginCalls, 0);
    await deniedService.disposeService();

    // Android pauses the activity while the runtime dialog is visible; that
    // must not cancel an in-flight initializing session.
    final gatedProbe = _GatedAudioProbe();
    final gatedService = SpeechRecognizerService(
      primaryEngine: deniedPrimary,
      fallbackEngine: OsSttFallbackEngine(client: _FakeOsSpeechClient()),
      audioProbe: gatedProbe,
    );
    final startFuture = gatedService.startListening(localeId: 'en_IN');
    await Future<void>.delayed(Duration.zero);
    expect(gatedProbe.requestCalls, 1);
    await gatedService.handleLifecycleState(AppLifecycleState.paused);
    expect(gatedService.status, SpeechEngineState.initializing);
    gatedProbe.permissionCompleter.complete(AudioPermissionState.granted);
    expect(await startFuture, isTrue);
    expect(gatedService.status, SpeechEngineState.listening);
    await gatedService.cancelListening();
    await gatedService.disposeService();
  });

  test(
      'OnDeviceSttEngine waits for native capture permission result instead of reporting listening on denial',
      () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const audioChannel = MethodChannel('billbench/audio_pcm');
    const eventChannel = MethodChannel('billbench/audio_pcm_stream');
    messenger.setMockMethodCallHandler(audioChannel, (MethodCall call) async {
      if (call.method == 'startCapture') {
        throw PlatformException(
          code: 'permanently_denied',
          message: 'Microphone permission is disabled in Android Settings.',
        );
      }
      return null;
    });
    messenger.setMockMethodCallHandler(eventChannel, (MethodCall call) async {
      return null;
    });
    addTearDown(() async {
      messenger.setMockMethodCallHandler(audioChannel, null);
      messenger.setMockMethodCallHandler(eventChannel, null);
    });

    final backend = _FakeSherpaBackend();
    final engine = OnDeviceSttEngine(
      modelPaths: SherpaModelPaths.fromDirectory(modelDir.path),
      backend: backend,
      audioCapture: MethodChannelAudioCapture(),
    );
    await expectLater(
      engine.startListening(
        localeId: 'hi_IN',
        onPartialResult: (String _) {},
      ),
      throwsA(
        isA<SpeechPermissionDeniedException>().having(
          (SpeechPermissionDeniedException e) => e.isPermanent,
          'isPermanent',
          isTrue,
        ),
      ),
    );
    expect(engine.activeBufferedSampleCount, 0);
    await engine.dispose();
  });
}
