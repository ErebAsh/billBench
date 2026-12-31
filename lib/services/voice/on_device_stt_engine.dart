// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:billbench/services/voice/audio_denoiser.dart';
import 'package:billbench/services/voice/native_audio_probe.dart';
import 'package:billbench/services/voice/speech_recognizer_service.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

/// Filesystem paths for a bundled offline Sherpa-ONNX streaming model (`T12`).
class SherpaModelPaths {
  const SherpaModelPaths({
    required this.encoderPath,
    required this.decoderPath,
    required this.joinerPath,
    required this.tokensPath,
    this.sampleRate = 16000,
    this.modelType = 'zipformer2',
  });

  factory SherpaModelPaths.fromDirectory(String directoryPath) {
    return SherpaModelPaths(
      encoderPath: p.join(directoryPath, 'encoder.onnx'),
      decoderPath: p.join(directoryPath, 'decoder.onnx'),
      joinerPath: p.join(directoryPath, 'joiner.onnx'),
      tokensPath: p.join(directoryPath, 'tokens.txt'),
    );
  }

  final String encoderPath;
  final String decoderPath;
  final String joinerPath;
  final String tokensPath;
  final int sampleRate;
  final String modelType;

  /// Verifies all required model files exist locally before invoking native FFI.
  bool get allFilesExist =>
      File(encoderPath).existsSync() &&
      File(decoderPath).existsSync() &&
      File(joinerPath).existsSync() &&
      File(tokensPath).existsSync();
}

/// In-memory microphone PCM capture stream (never writes `.wav` or `.pcm` to disk).
abstract interface class InMemoryAudioCapture {
  Stream<Float32List> startPcmStream({required int sampleRate});

  Future<void> stopPcmStream();
}

/// Optional readiness signal for captures that may wait on a runtime Android
/// `RECORD_AUDIO` permission dialog before recording starts.
abstract interface class AudioCaptureStartSignal {
  /// Completes with `null` when native capture is running, or with the mapped
  /// error object when capture could not start (e.g. permission denied).
  Future<Object?> get captureStartResult;
}

/// Default method-channel PCM bridge gracefully unavailable when unimplemented.
class MethodChannelAudioCapture
    implements InMemoryAudioCapture, AudioCaptureStartSignal {
  MethodChannelAudioCapture([
    this._channel = const MethodChannel('billbench/audio_pcm'),
    this._eventChannel = const EventChannel('billbench/audio_pcm_stream'),
    this.frameSamples = 320,
  ]);

  final MethodChannel _channel;
  final EventChannel _eventChannel;
  final int frameSamples;
  StreamController<Float32List>? _controller;
  StreamSubscription<dynamic>? _eventSub;
  Completer<Object?>? _captureStartCompleter;
  int _sessionGeneration = 0;

  @override
  Future<Object?> get captureStartResult =>
      _captureStartCompleter?.future ?? Future<Object?>.value();

  void _completeCaptureStart(Completer<Object?> completer, Object? result) {
    if (!completer.isCompleted) {
      completer.complete(result);
    }
  }

  @override
  Stream<Float32List> startPcmStream({required int sampleRate}) {
    unawaited(_eventSub?.cancel());
    _eventSub = null;
    _controller?.close();
    final previousStart = _captureStartCompleter;
    if (previousStart != null && !previousStart.isCompleted) {
      previousStart.complete(
        const SpeechCaptureException(
          reason: SpeechCaptureFailureReason.unknown,
          message: 'Microphone capture was restarted.',
          code: 'capture_cancelled',
        ),
      );
    }
    final startCompleter = Completer<Object?>();
    _captureStartCompleter = startCompleter;
    final generation = ++_sessionGeneration;
    final controller = StreamController<Float32List>();
    _controller = controller;

    // Subscribe to the EventChannel before invoking startCapture so early
    // AudioRecord frames emitted on Android are never dropped before onListen.
    _eventSub = _eventChannel.receiveBroadcastStream().listen(
      (dynamic event) {
        if (generation != _sessionGeneration || controller.isClosed) {
          return;
        }
        Float32List? chunk;
        if (event is Float32List) {
          chunk = Float32List.fromList(event);
        } else if (event is List<double>) {
          chunk = Float32List.fromList(event);
        } else if (event is List<num>) {
          chunk = Float32List.fromList(
            event.map((num e) => e.toDouble()).toList(growable: false),
          );
        }
        if (chunk == null || chunk.isEmpty) return;
        AudioFrameValidator.sanitizeInPlace(chunk);
        controller.add(chunk);
      },
      onError: (Object err) {
        if (generation != _sessionGeneration || controller.isClosed) {
          return;
        }
        if (err is PlatformException) {
          controller.addError(_mapPlatformException(err));
        } else {
          controller.addError(err);
        }
      },
    );

    unawaited(() async {
      try {
        final granted = await _channel.invokeMethod<bool>(
          'startCapture',
          <String, Object?>{
            'sampleRate': sampleRate,
            'frameSamples': frameSamples,
          },
        );
        if (generation != _sessionGeneration || controller.isClosed) {
          if (granted == true) {
            try {
              await _channel.invokeMethod<void>('stopCapture');
            } catch (_) {}
          }
          _completeCaptureStart(
            startCompleter,
            const SpeechCaptureException(
              reason: SpeechCaptureFailureReason.unknown,
              message: 'Microphone capture was cancelled.',
              code: 'capture_cancelled',
            ),
          );
          return;
        }
        if (granted == false) {
          await _eventSub?.cancel();
          _eventSub = null;
          const permissionError = SpeechPermissionDeniedException();
          controller.addError(permissionError);
          _completeCaptureStart(startCompleter, permissionError);
        } else {
          _completeCaptureStart(startCompleter, null);
        }
      } on MissingPluginException catch (error) {
        await _eventSub?.cancel();
        _eventSub = null;
        _completeCaptureStart(startCompleter, error);
        if (generation == _sessionGeneration && !controller.isClosed) {
          controller.addError(error);
        }
      } on PlatformException catch (error) {
        await _eventSub?.cancel();
        _eventSub = null;
        final mapped = _mapPlatformException(error);
        _completeCaptureStart(startCompleter, mapped);
        if (generation == _sessionGeneration && !controller.isClosed) {
          controller.addError(mapped);
        }
      }
    }());

    return controller.stream;
  }

  Object _mapPlatformException(PlatformException error) {
    final msg = error.message ?? 'Microphone capture failed.';
    return switch (error.code) {
      'permanently_denied' => SpeechPermissionDeniedException(msg, true),
      'permission_denied' => SpeechPermissionDeniedException(msg),
      'audio_busy' => SpeechCaptureException(
          reason: SpeechCaptureFailureReason.audioBusy,
          message: msg,
          code: error.code,
        ),
      'hardware_unavailable' => SpeechCaptureException(
          reason: SpeechCaptureFailureReason.hardwareUnavailable,
          message: msg,
          code: error.code,
        ),
      _ => SpeechCaptureException(
          reason: SpeechCaptureFailureReason.unknown,
          message: msg,
          code: error.code,
        ),
    };
  }

  @override
  Future<void> stopPcmStream() async {
    _sessionGeneration += 1;
    final pendingStart = _captureStartCompleter;
    if (pendingStart != null && !pendingStart.isCompleted) {
      pendingStart.complete(
        const SpeechCaptureException(
          reason: SpeechCaptureFailureReason.unknown,
          message: 'Microphone capture was cancelled.',
          code: 'capture_cancelled',
        ),
      );
    }
    _captureStartCompleter = null;
    await _eventSub?.cancel();
    _eventSub = null;
    try {
      await _channel.invokeMethod<void>('stopCapture');
    } on MissingPluginException {
      // Safe no-op on non-Android platforms or unit tests.
    } on PlatformException {
      // Ignore cleanup errors during teardown.
    }
    await _controller?.close();
    _controller = null;
  }
}

/// FFI backend seam wrapping `sherpa_onnx` [OnlineRecognizer] & [OnlineStream].
abstract interface class SherpaRecognizerBackend {
  Future<bool> initialize(SherpaModelPaths paths);

  void beginUtterance();

  String acceptAndDecode(Float32List samples, {required int sampleRate});

  String finishUtterance();

  void dispose();
}

/// Production [SherpaRecognizerBackend] powered by `sherpa_onnx: ^2.0.3`.
class NativeSherpaRecognizerBackend implements SherpaRecognizerBackend {
  sherpa.OnlineRecognizer? _recognizer;
  sherpa.OnlineStream? _stream;
  bool _bindingsReady = false;

  @override
  Future<bool> initialize(SherpaModelPaths paths) async {
    if (!paths.allFilesExist) return false;
    try {
      if (!_bindingsReady) {
        await sherpa.initBindingsAsync();
        _bindingsReady = true;
      }
      final modelConfig = sherpa.OnlineModelConfig(
        transducer: sherpa.OnlineTransducerModelConfig(
          encoder: paths.encoderPath,
          decoder: paths.decoderPath,
          joiner: paths.joinerPath,
        ),
        tokens: paths.tokensPath,
        modelType: paths.modelType,
        numThreads: 2,
      );
      _recognizer = sherpa.OnlineRecognizer(
        sherpa.OnlineRecognizerConfig(model: modelConfig),
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  @override
  void beginUtterance() {
    _stream?.free();
    _stream = _recognizer?.createStream();
  }

  @override
  String acceptAndDecode(Float32List samples, {required int sampleRate}) {
    final recognizer = _recognizer;
    final stream = _stream;
    if (recognizer == null || stream == null) return '';

    stream.acceptWaveform(samples: samples, sampleRate: sampleRate);
    while (recognizer.isReady(stream)) {
      recognizer.decode(stream);
    }
    return recognizer.getResult(stream).text.trim();
  }

  @override
  String finishUtterance() {
    final recognizer = _recognizer;
    final stream = _stream;
    if (recognizer == null || stream == null) return '';

    stream.inputFinished();
    while (recognizer.isReady(stream)) {
      recognizer.decode(stream);
    }
    final text = recognizer.getResult(stream).text.trim();
    stream.free();
    _stream = null;
    return text;
  }

  @override
  void dispose() {
    _stream?.free();
    _stream = null;
    _recognizer?.free();
    _recognizer = null;
  }
}

/// Offline-first Sherpa-ONNX STT driver (`T12`, `ADR-008`, `SECURITY.md §3.2`).
///
/// Buffers PCM audio chunks strictly in volatile RAM during active push-to-talk
/// and zeroes/discards all chunks immediately on stop, cancel, or dispose.
class OnDeviceSttEngine implements SpeechEngineDriver {
  OnDeviceSttEngine({
    this.modelPaths,
    SherpaRecognizerBackend? backend,
    InMemoryAudioCapture? audioCapture,
    this.denoiser,
  })  : _backend = backend ?? NativeSherpaRecognizerBackend(),
        _audioCapture = audioCapture ?? MethodChannelAudioCapture();

  final SherpaModelPaths? modelPaths;
  final SherpaRecognizerBackend _backend;
  final InMemoryAudioCapture _audioCapture;
  final AudioDenoiser? denoiser;

  final List<Float32List> _inMemoryChunks = <Float32List>[];
  StreamSubscription<Float32List>? _pcmSubscription;
  bool _initialized = false;
  String _latestTranscript = '';

  @override
  String get engineLabel => 'Sherpa-ONNX Offline';

  @override
  bool get isOnlineFallback => false;

  /// Exposed for unit verification that transient audio buffers are cleared in RAM.
  int get activeBufferedSampleCount {
    var count = 0;
    for (final chunk in _inMemoryChunks) {
      count += chunk.length;
    }
    return count;
  }

  @override
  Future<bool> isAvailable() async {
    final paths = modelPaths;
    if (paths == null || !paths.allFilesExist) {
      return false;
    }
    if (_initialized) return true;
    _initialized = await _backend.initialize(paths);
    return _initialized;
  }

  @override
  Future<void> startListening({
    required String localeId,
    required SpeechPartialCallback onPartialResult,
  }) async {
    if (!await isAvailable()) {
      throw StateError('On-device Sherpa-ONNX model is unavailable.');
    }

    _clearRamAudioBuffers();
    _latestTranscript = '';
    _backend.beginUtterance();

    final sampleRate = modelPaths?.sampleRate ?? 16000;
    final completer = Completer<void>();
    // Consume late stream errors once startup has resolved so they never leak
    // as unhandled async errors while the session is being torn down.
    unawaited(completer.future.then<void>((_) {}, onError: (Object _) {}));

    _pcmSubscription = _audioCapture
        .startPcmStream(sampleRate: sampleRate)
        .listen(
      (Float32List samples) {
        final processed = denoiser != null
            ? denoiser!.processChunk(samples)
            : samples;
        if (processed.isEmpty) {
          if (!completer.isCompleted) {
            completer.complete();
          }
          return;
        }
        // Keep bounded copy strictly in volatile RAM while listening.
        _inMemoryChunks.add(processed);
        final decoded = _backend.acceptAndDecode(
          processed,
          sampleRate: sampleRate,
        );
        if (decoded.isNotEmpty) {
          _latestTranscript = decoded;
          onPartialResult(decoded);
        }
        if (!completer.isCompleted) {
          completer.complete();
        }
      },
      onError: (Object error) {
        if (!completer.isCompleted) {
          completer.completeError(error);
        }
      },
    );

    try {
      final capture = _audioCapture;
      if (capture is AudioCaptureStartSignal) {
        // Wait for native capture/permission resolution before reporting
        // `listening`, so denial surfaces as permissionDenied instead of
        // leaving the mic silently stuck or falsely active.
        final startError =
            await (capture as AudioCaptureStartSignal).captureStartResult;
        if (startError != null) {
          throw startError;
        }
      } else {
        // Lightweight capture fakes in unit tests have no separate readiness
        // signal; let the first synchronous tick settle.
        await Future.any<void>(<Future<void>>[
          completer.future,
          Future<void>.delayed(const Duration(milliseconds: 20)),
        ]);
      }
    } catch (_) {
      await _pcmSubscription?.cancel();
      _pcmSubscription = null;
      await _audioCapture.stopPcmStream();
      _backend.finishUtterance();
      _latestTranscript = '';
      _clearRamAudioBuffers();
      rethrow;
    }
  }

  @override
  Future<String> stopListening() async {
    await _pcmSubscription?.cancel();
    _pcmSubscription = null;
    await _audioCapture.stopPcmStream();

    final finalText = _backend.finishUtterance();
    final resolved =
        finalText.isNotEmpty ? finalText : _latestTranscript.trim();

    _latestTranscript = '';
    _clearRamAudioBuffers();
    return resolved;
  }

  @override
  Future<void> cancel() async {
    await _pcmSubscription?.cancel();
    _pcmSubscription = null;
    await _audioCapture.stopPcmStream();
    _backend.finishUtterance();
    _latestTranscript = '';
    _clearRamAudioBuffers();
  }

  @override
  Future<void> dispose() async {
    await cancel();
    _backend.dispose();
    _initialized = false;
  }

  void _clearRamAudioBuffers() {
    for (final chunk in _inMemoryChunks) {
      chunk.fillRange(0, chunk.length, 0);
    }
    _inMemoryChunks.clear();
    denoiser?.reset();
  }
}
