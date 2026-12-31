// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Runtime Android `RECORD_AUDIO` permission states reported by `AudioPcmBridge`.
enum AudioPermissionState {
  granted('Granted'),
  denied('Denied'),
  permanentlyDenied('Permanently Denied'),
  unavailable('Unavailable');

  const AudioPermissionState(this.label);

  final String label;

  static AudioPermissionState fromRaw(String? raw) {
    return switch (raw?.trim()) {
      'granted' => AudioPermissionState.granted,
      'denied' => AudioPermissionState.denied,
      'permanentlyDenied' => AudioPermissionState.permanentlyDenied,
      _ => AudioPermissionState.unavailable,
    };
  }
}

/// Reason classification for native PCM microphone startup/stream errors (`Phase 151`).
enum SpeechCaptureFailureReason {
  permissionDenied,
  permanentlyDenied,
  audioBusy,
  hardwareUnavailable,
  unknown,
}

/// Typed exception thrown when `billbench/audio_pcm` capture fails on Android.
class SpeechCaptureException implements Exception {
  const SpeechCaptureException({
    required this.reason,
    required this.message,
    this.code = 'capture_error',
  });

  final SpeechCaptureFailureReason reason;
  final String message;
  final String code;

  @override
  String toString() => 'SpeechCaptureException($code: $message)';
}

/// Immutable telemetry snapshot from native `AudioRecord` (`Phase 151`).
class AudioCaptureTelemetry {
  const AudioCaptureTelemetry({
    required this.capturing,
    required this.sampleRate,
    required this.frameSamples,
    required this.minBufferBytes,
    required this.audioSource,
    required this.framesEmitted,
    required this.samplesEmitted,
    required this.overrunCount,
    this.lastError,
  });

  factory AudioCaptureTelemetry.fromChannelMap(Map<Object?, Object?> map) {
    return AudioCaptureTelemetry(
      capturing: (map['capturing'] as bool?) ?? false,
      sampleRate: (map['sampleRate'] as num?)?.toInt() ?? 16000,
      frameSamples: (map['frameSamples'] as num?)?.toInt() ?? 320,
      minBufferBytes: (map['minBufferBytes'] as num?)?.toInt() ?? 0,
      audioSource: (map['audioSource'] as String?) ?? 'none',
      framesEmitted: (map['framesEmitted'] as num?)?.toInt() ?? 0,
      samplesEmitted: (map['samplesEmitted'] as num?)?.toInt() ?? 0,
      overrunCount: (map['overrunCount'] as num?)?.toInt() ?? 0,
      lastError: map['lastError'] as String?,
    );
  }

  final bool capturing;
  final int sampleRate;
  final int frameSamples;
  final int minBufferBytes;
  final String audioSource;
  final int framesEmitted;
  final int samplesEmitted;
  final int overrunCount;
  final String? lastError;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AudioCaptureTelemetry &&
          capturing == other.capturing &&
          sampleRate == other.sampleRate &&
          frameSamples == other.frameSamples &&
          minBufferBytes == other.minBufferBytes &&
          audioSource == other.audioSource &&
          framesEmitted == other.framesEmitted &&
          samplesEmitted == other.samplesEmitted &&
          overrunCount == other.overrunCount &&
          lastError == other.lastError;

  @override
  int get hashCode => Object.hash(
        capturing,
        sampleRate,
        frameSamples,
        minBufferBytes,
        audioSource,
        framesEmitted,
        samplesEmitted,
        overrunCount,
        lastError,
      );
}

/// Signal diagnostics computed strictly in RAM over a sanitized PCM chunk.
class AudioFrameMetrics {
  const AudioFrameMetrics({
    required this.sampleCount,
    required this.rms,
    required this.peakAbs,
    required this.dcOffset,
    required this.clippedSamples,
    required this.nonFiniteCorrected,
  });

  final int sampleCount;
  final double rms;
  final double peakAbs;
  final double dcOffset;
  final int clippedSamples;
  final int nonFiniteCorrected;

  bool get isClipping => clippedSamples > 0 || peakAbs >= 0.99;
}

/// Pure-Dart PCM frame sanitizer and diagnostics helper (`Phase 151`, `SECURITY.md §3.2`).
abstract final class AudioFrameValidator {
  /// Clamps samples strictly into `[-1.0, 1.0]`, zeroes any non-finite (`NaN`/`Inf`)
  /// entries in place, and returns signal quality metrics.
  static AudioFrameMetrics sanitizeInPlace(Float32List samples) {
    if (samples.isEmpty) {
      return const AudioFrameMetrics(
        sampleCount: 0,
        rms: 0.0,
        peakAbs: 0.0,
        dcOffset: 0.0,
        clippedSamples: 0,
        nonFiniteCorrected: 0,
      );
    }

    var sum = 0.0;
    var sumSq = 0.0;
    var peakAbs = 0.0;
    var clipped = 0;
    var nonFinite = 0;

    for (var i = 0; i < samples.length; i++) {
      var v = samples[i];
      if (!v.isFinite) {
        v = 0.0;
        samples[i] = 0.0;
        nonFinite += 1;
      } else if (v > 1.0) {
        v = 1.0;
        samples[i] = 1.0;
        clipped += 1;
      } else if (v < -1.0) {
        v = -1.0;
        samples[i] = -1.0;
        clipped += 1;
      } else if (v.abs() >= 0.999) {
        clipped += 1;
      }

      sum += v;
      sumSq += v * v;
      final absVal = v.abs();
      if (absVal > peakAbs) {
        peakAbs = absVal;
      }
    }

    final n = samples.length;
    return AudioFrameMetrics(
      sampleCount: n,
      rms: math.sqrt(sumSq / n),
      peakAbs: peakAbs,
      dcOffset: sum / n,
      clippedSamples: clipped,
      nonFiniteCorrected: nonFinite,
    );
  }

  /// Normalizes raw `int16` PCM values into symmetric `[-1.0, 1.0]` floats.
  static Float32List normalizeInt16(Int16List pcm16) {
    final out = Float32List(pcm16.length);
    for (var i = 0; i < pcm16.length; i++) {
      out[i] = (pcm16[i] / 32768.0).clamp(-1.0, 1.0);
    }
    return out;
  }

  /// Explicitly zeroes all transient samples in volatile RAM.
  static void scrub(Float32List samples) {
    if (samples.isEmpty) return;
    samples.fillRange(0, samples.length, 0.0);
  }
}

/// Shared Riverpod provider for native Android PCM microphone probing (`Phase 151`).
final nativeAudioProbeProvider = Provider<NativeAudioProbe>(
  (Ref ref) => NativeAudioProbe(),
);

/// Host diagnostics & permission adapter for `billbench/audio_pcm` (`Phase 151`).
class NativeAudioProbe {
  NativeAudioProbe({
    MethodChannel? channel,
  }) : _channel = channel ?? const MethodChannel('billbench/audio_pcm');

  final MethodChannel _channel;

  Future<AudioPermissionState> checkPermission() async {
    try {
      final raw = await _channel.invokeMethod<String>('checkPermission');
      return AudioPermissionState.fromRaw(raw);
    } on MissingPluginException {
      return AudioPermissionState.unavailable;
    } on PlatformException {
      return AudioPermissionState.unavailable;
    }
  }

  Future<AudioPermissionState> requestPermission() async {
    try {
      final raw = await _channel.invokeMethod<String>('requestPermission');
      return AudioPermissionState.fromRaw(raw);
    } on MissingPluginException {
      return AudioPermissionState.unavailable;
    } on PlatformException catch (err) {
      if (err.code == 'permanently_denied') {
        return AudioPermissionState.permanentlyDenied;
      }
      if (err.code == 'permission_denied') {
        return AudioPermissionState.denied;
      }
      if (err.code == 'audio_busy') {
        throw SpeechCaptureException(
          reason: SpeechCaptureFailureReason.audioBusy,
          message: err.message ?? 'Microphone permission prompt already active.',
          code: err.code,
        );
      }
      return AudioPermissionState.unavailable;
    }
  }

  Future<AudioCaptureTelemetry?> getAudioStatus() async {
    try {
      final raw = await _channel.invokeMethod<Map<Object?, Object?>>(
        'getAudioStatus',
      );
      if (raw == null) return null;
      return AudioCaptureTelemetry.fromChannelMap(raw);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  Future<bool> openAppSettings() async {
    try {
      final opened = await _channel.invokeMethod<bool>('openAppSettings');
      return opened ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }
}
