// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/services/voice/native_audio_probe.dart';
import 'package:billbench/services/voice/speech_recognizer_service.dart';
import 'package:flutter/services.dart';
import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

/// Client adapter abstracting `speech_to_text` platform calls for deterministic tests.
abstract interface class SpeechToTextClientAdapter {
  Future<bool> initialize({
    required void Function(String errorMsg, bool permanent) onError,
  });

  Future<void> listen({
    required String localeId,
    required void Function(String recognizedWords, bool finalResult) onResult,
  });

  Future<void> stop();

  Future<void> cancel();
}

/// Production [SpeechToTextClientAdapter] powered by `speech_to_text: ^7.5.0`.
class PluginSpeechToTextAdapter implements SpeechToTextClientAdapter {
  PluginSpeechToTextAdapter({
    SpeechToText? client,
    this.onStatus,
  }) : _client = client ?? SpeechToText();

  final SpeechToText _client;
  void Function(String status)? onStatus;

  void setStatusListener(void Function(String status)? listener) {
    onStatus = listener;
  }

  @override
  Future<bool> initialize({
    required void Function(String errorMsg, bool permanent) onError,
  }) {
    return _client.initialize(
      onError: (SpeechRecognitionError error) =>
          onError(error.errorMsg, error.permanent),
      onStatus: (String status) => onStatus?.call(status),
      options: <SpeechConfigOption>[
        // Let Android bind the user's configured default RecognitionService
        // (e.g. GoogleTTSRecognitionService) instead of androidIntentLookup
        // picking com.google.android.as.AiAiSpeechRecognitionService at index 0.
        SpeechToText.androidNoBluetooth,
      ],
    );
  }

  @override
  Future<void> listen({
    required String localeId,
    required void Function(String recognizedWords, bool finalResult) onResult,
  }) {
    return _client.listen(
      onResult: (SpeechRecognitionResult result) =>
          onResult(result.recognizedWords, result.finalResult),
      listenOptions: SpeechListenOptions(
        partialResults: true,
        cancelOnError: true,
        listenMode: ListenMode.confirmation,
        pauseFor: const Duration(seconds: 3),
        listenFor: const Duration(seconds: 20),
        localeId: localeId,
      ),
    );
  }

  @override
  Future<void> stop() => _client.stop();

  @override
  Future<void> cancel() => _client.cancel();
}

/// OS `speech_to_text` fallback engine used when offline Sherpa-ONNX is unavailable.
///
/// Always reports [isOnlineFallback] = `true` so UI surfaces the mandatory
/// privacy disclosure (`SECURITY.md §3.2`).
class OsSttFallbackEngine implements SpeechEngineDriver {
  OsSttFallbackEngine({
    SpeechToTextClientAdapter? client,
    this.audioProbe,
  }) : _client = client ?? PluginSpeechToTextAdapter();

  final SpeechToTextClientAdapter _client;
  final NativeAudioProbe? audioProbe;

  /// Optional host hook invoked when Android/iOS OS recognizer auto-ends a session.
  void Function(String? errorCode)? onPlatformSessionEnded;

  bool _initialized = false;
  bool _hasPermissionError = false;
  bool _isListeningSession = false;
  String? _lastErrorCode;
  String _latestWords = '';
  Completer<String>? _finalCompleter;

  @override
  String get engineLabel => 'Android OS Speech Fallback';

  @override
  bool get isOnlineFallback => true;

  String? get lastErrorCode => _lastErrorCode;
  String get latestTranscript => _latestWords.trim();

  Future<void> _ensureMicPermissionIfProbeAvailable() async {
    final probe = audioProbe;
    if (probe == null) return;
    var perm = await probe.checkPermission();
    if (perm == AudioPermissionState.denied) {
      perm = await probe.requestPermission();
    }
    if (perm == AudioPermissionState.permanentlyDenied) {
      _initialized = false;
      throw const SpeechPermissionDeniedException(
        'Microphone permission is disabled in Android Settings. Open Settings to allow microphone access.',
        true,
      );
    }
    if (perm == AudioPermissionState.denied) {
      _initialized = false;
      throw const SpeechPermissionDeniedException();
    }
  }

  @override
  Future<bool> isAvailable() async {
    await _ensureMicPermissionIfProbeAvailable();
    if (_initialized) return true;
    _hasPermissionError = false;
    _lastErrorCode = null;
    if (_client is PluginSpeechToTextAdapter) {
      _client.setStatusListener((String status) {
        if (!_isListeningSession) return;
        if (status == SpeechToText.doneStatus || status == 'doneNoResult') {
          _isListeningSession = false;
          final completer = _finalCompleter;
          if (completer != null && !completer.isCompleted) {
            completer.complete(_latestWords);
          }
          onPlatformSessionEnded?.call(null);
        }
      });
    }
    final bool ready;
    try {
      ready = await _client.initialize(
        onError: (String errorMsg, bool _) {
          _lastErrorCode = errorMsg;
          if (errorMsg == 'error_permission') {
            _hasPermissionError = true;
            _initialized = false;
          }
          if (_finalCompleter != null && !_finalCompleter!.isCompleted) {
            _finalCompleter!.complete(_latestWords);
          }
          if (_isListeningSession) {
            _isListeningSession = false;
            onPlatformSessionEnded?.call(errorMsg);
          }
        },
      );
    } on MissingPluginException {
      _initialized = false;
      _lastErrorCode = 'missing_plugin';
      throw const SpeechCaptureException(
        reason: SpeechCaptureFailureReason.hardwareUnavailable,
        message:
            'Android speech service is not available in this build. Tap Use Google Voice Sheet or import an offline voice pack.',
        code: 'missing_plugin',
      );
    } on PlatformException catch (error) {
      _initialized = false;
      _lastErrorCode = error.code.isEmpty ? 'init_failed' : error.code;
      final isRecognizerMissing = _lastErrorCode == 'recognizerNotAvailable';
      throw SpeechCaptureException(
        reason: SpeechCaptureFailureReason.hardwareUnavailable,
        message: isRecognizerMissing
            ? 'No Android speech recognition service is enabled on this device. Tap Use Google Voice Sheet or enable Google Speech Services.'
            : 'Android speech service failed to initialize (${error.message ?? _lastErrorCode}). Tap Speak to retry or use the Google Voice Sheet.',
        code: _lastErrorCode!,
      );
    }
    if (!ready) {
      _initialized = false;
      if (_hasPermissionError) {
        throw const SpeechPermissionDeniedException();
      }
      // The plugin can return false without emitting an error when the
      // microphone permission was denied while it was initializing. Re-check
      // the runtime grant so we surface permission recovery instead of a
      // misleading "voice recognition unavailable" message.
      final probe = audioProbe;
      if (probe != null) {
        final permission = await probe.checkPermission();
        if (permission == AudioPermissionState.permanentlyDenied) {
          throw const SpeechPermissionDeniedException(
            'Microphone permission is disabled in Android Settings. Open Settings to allow microphone access.',
            true,
          );
        }
        if (permission == AudioPermissionState.denied) {
          throw const SpeechPermissionDeniedException();
        }
      }
      if (_lastErrorCode != null && _lastErrorCode!.isNotEmpty) {
        throw SpeechCaptureException(
          reason: SpeechCaptureFailureReason.hardwareUnavailable,
          message:
              'Android speech service failed to initialize (${_lastErrorCode!}). Check Google Speech Services or mic access.',
          code: _lastErrorCode!,
        );
      }
      return false;
    }
    _initialized = true;
    return true;
  }

  @override
  Future<void> startListening({
    required String localeId,
    required SpeechPartialCallback onPartialResult,
  }) async {
    if (!await isAvailable()) {
      throw const SpeechPermissionDeniedException(
        'Microphone or speech service is unavailable on this phone.',
      );
    }

    _lastErrorCode = null;
    _latestWords = '';
    _finalCompleter = Completer<String>();
    _isListeningSession = true;

    try {
      await _client.listen(
        localeId: localeId,
        onResult: (String words, bool finalResult) {
          _latestWords = words;
          onPartialResult(words);
          if (finalResult &&
              _finalCompleter != null &&
              !_finalCompleter!.isCompleted) {
            _finalCompleter!.complete(words);
          }
        },
      );
    } catch (_) {
      _isListeningSession = false;
      rethrow;
    }
  }

  @override
  Future<String> stopListening() async {
    _isListeningSession = false;
    await _client.stop();
    final completer = _finalCompleter;
    if (completer != null && !completer.isCompleted) {
      await Future.any<void>(<Future<void>>[
        completer.future.then((_) {}),
        Future<void>.delayed(const Duration(milliseconds: 250)),
      ]);
      if (!completer.isCompleted) {
        completer.complete(_latestWords);
      }
    }
    final transcript = (_finalCompleter != null && _finalCompleter!.isCompleted)
        ? await _finalCompleter!.future
        : _latestWords;
    _latestWords = '';
    return transcript.trim();
  }

  @override
  Future<void> cancel() async {
    _isListeningSession = false;
    await _client.cancel();
    if (_finalCompleter != null && !_finalCompleter!.isCompleted) {
      _finalCompleter!.complete('');
    }
    _latestWords = '';
  }

  @override
  Future<void> dispose() async {
    await cancel();
    _initialized = false;
  }
}
