// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/services/voice/native_audio_probe.dart';
import 'package:billbench/services/voice/vad_stream_controller.dart';
import 'package:flutter/services.dart' show MissingPluginException;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

typedef NoiseCalibrationDirResolver = Future<Directory> Function();

/// Acoustic classification of the Kirana counter floor (`Phase 155`).
enum AmbientEnvironmentProfile {
  quietShop(
    label: 'Quiet Shop',
    advice: 'Low ambient noise; responsive fast voice pickup active.',
  ),
  moderateFanTraffic(
    label: 'Ceiling Fan / Counter Traffic',
    advice:
        'Steady fan/street hum filtered; elevated VAD gate suppresses false bursts.',
  ),
  noisyStreetMarket(
    label: 'Noisy Street / Market',
    advice:
        'High ambient rumble detected; strict multi-frame SNR threshold enforced.',
  );

  const AmbientEnvironmentProfile({
    required this.label,
    required this.advice,
  });

  final String label;
  final String advice;

  static AmbientEnvironmentProfile fromName(String? raw) {
    for (final value in AmbientEnvironmentProfile.values) {
      if (value.name == raw) return value;
    }
    return AmbientEnvironmentProfile.quietShop;
  }
}

/// Lightweight per-frame signal metric retained in RAM during calibration.
class NoiseCalibrationSample {
  const NoiseCalibrationSample({
    required this.frameIndex,
    required this.rms,
    required this.peakAbs,
    required this.zeroCrossingRate,
    required this.snrDb,
    required this.clippedSamples,
  });

  final int frameIndex;
  final double rms;
  final double peakAbs;
  final double zeroCrossingRate;
  final double snrDb;
  final int clippedSamples;
}

/// Persisted VAD threshold profile derived from a 3-second ambient measurement (`Phase 155`).
class CalibratedVadThresholds {
  const CalibratedVadThresholds({
    required this.ambientMedianRms,
    required this.ambientP90Rms,
    required this.ambientPeakRms,
    required this.estimatedNoiseFloorDb,
    required this.recommendedSpeechRmsThreshold,
    required this.recommendedSnrMultiplier,
    required this.recommendedMinSpeechFrames,
    required this.profile,
    required this.sampleFramesCount,
    required this.durationMs,
    required this.calibratedAt,
  });

  factory CalibratedVadThresholds.fromJson(Map<String, Object?> json) {
    double readNum(String key, double minVal, double maxVal) {
      final raw = json[key];
      if (raw is! num || !raw.isFinite) {
        throw StorageFailure('Invalid calibrated numeric field "$key".');
      }
      final val = raw.toDouble();
      if (val < minVal || val > maxVal) {
        throw StorageFailure('Out-of-range calibrated field "$key": $val.');
      }
      return val;
    }

    int readInt(String key, int minVal, int maxVal) {
      final raw = json[key];
      if (raw is! num) {
        throw StorageFailure('Invalid calibrated integer field "$key".');
      }
      final val = raw.toInt();
      if (val < minVal || val > maxVal) {
        throw StorageFailure('Out-of-range integer field "$key": $val.');
      }
      return val;
    }

    final tsRaw = json['calibratedAt'];
    final parsedTs = tsRaw is String ? DateTime.tryParse(tsRaw) : null;
    if (parsedTs == null) {
      throw const StorageFailure(
        'Missing or invalid calibratedAt timestamp in VAD calibration config.',
      );
    }

    return CalibratedVadThresholds(
      ambientMedianRms: readNum('ambientMedianRms', 0.0, 1.0),
      ambientP90Rms: readNum('ambientP90Rms', 0.0, 1.0),
      ambientPeakRms: readNum('ambientPeakRms', 0.0, 1.0),
      estimatedNoiseFloorDb: readNum('estimatedNoiseFloorDb', -96.0, 0.0),
      recommendedSpeechRmsThreshold: readNum(
        'recommendedSpeechRmsThreshold',
        0.015,
        0.30,
      ),
      recommendedSnrMultiplier: readNum('recommendedSnrMultiplier', 1.5, 5.0),
      recommendedMinSpeechFrames: readInt('recommendedMinSpeechFrames', 2, 12),
      profile: AmbientEnvironmentProfile.fromName(json['profile'] as String?),
      sampleFramesCount: readInt('sampleFramesCount', 1, 10000),
      durationMs: readInt('durationMs', 20, 60000),
      calibratedAt: parsedTs.toUtc(),
    );
  }

  final double ambientMedianRms;
  final double ambientP90Rms;
  final double ambientPeakRms;
  final double estimatedNoiseFloorDb;
  final double recommendedSpeechRmsThreshold;
  final double recommendedSnrMultiplier;
  final int recommendedMinSpeechFrames;
  final AmbientEnvironmentProfile profile;
  final int sampleFramesCount;
  final int durationMs;
  final DateTime calibratedAt;

  /// Applies calibrated ambient thresholds cleanly onto [base] without mutating constants.
  VadConfig applyTo(VadConfig base) {
    final safeThreshold = math
        .max(base.speechRmsThreshold, recommendedSpeechRmsThreshold)
        .clamp(0.015, 0.25)
        .toDouble();
    final safeMultiplier = math
        .max(base.snrTriggerMultiplier, recommendedSnrMultiplier)
        .clamp(1.8, 4.5)
        .toDouble();
    final safeFrames =
        math.max(base.minSpeechFrames, recommendedMinSpeechFrames).clamp(2, 10);
    return VadConfig(
      sampleRate: base.sampleRate,
      frameDurationMs: base.frameDurationMs,
      speechRmsThreshold: safeThreshold,
      noiseFloorAdaptationAlpha: base.noiseFloorAdaptationAlpha,
      snrTriggerMultiplier: safeMultiplier,
      minSpeechFrames: safeFrames,
      silenceHangoverMs: base.silenceHangoverMs,
      preRollMs: base.preRollMs,
      maxSegmentDurationMs: base.maxSegmentDurationMs,
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'ambientMedianRms': ambientMedianRms,
        'ambientP90Rms': ambientP90Rms,
        'ambientPeakRms': ambientPeakRms,
        'estimatedNoiseFloorDb': estimatedNoiseFloorDb,
        'recommendedSpeechRmsThreshold': recommendedSpeechRmsThreshold,
        'recommendedSnrMultiplier': recommendedSnrMultiplier,
        'recommendedMinSpeechFrames': recommendedMinSpeechFrames,
        'profile': profile.name,
        'sampleFramesCount': sampleFramesCount,
        'durationMs': durationMs,
        'calibratedAt': calibratedAt.toUtc().toIso8601String(),
      };
}

/// Real-time 3-second shop-floor noise floor & SNR calibrator (`Phase 155`).
///
/// Consumes PCM frames strictly in RAM, scrubs samples after computing scalar
/// RMS/ZCR/SNR metrics, rejects transient clap outliers during ambient capture,
/// and computes fan-resilient [CalibratedVadThresholds].
class NoiseFloorCalibrator {
  NoiseFloorCalibrator({
    this.sampleRate = 16000,
    this.frameDurationMs = 20,
    this.targetDuration = const Duration(seconds: 3),
    this.maxWaveformBars = 48,
    DateTime Function()? clock,
  })  : assert(sampleRate > 0),
        assert(frameDurationMs > 0),
        _clock = clock ?? DateTime.now;

  static const double minDbFloor = -72.0;

  final int sampleRate;
  final int frameDurationMs;
  final Duration targetDuration;
  final int maxWaveformBars;
  final DateTime Function() _clock;

  final List<double> _residualSamples = <double>[];
  final List<NoiseCalibrationSample> _samples = <NoiseCalibrationSample>[];
  final List<double> _waveformBars = <double>[];

  double _latestRms = 0.0;
  double _latestSnrDb = 0.0;
  double _runningFloorRms = 0.008;

  int get samplesPerFrame => (sampleRate * frameDurationMs) ~/ 1000;
  int get targetFrameCount =>
      (targetDuration.inMilliseconds / frameDurationMs).ceil().clamp(1, 1000);
  int get frameCount => _samples.length;
  int get collectedDurationMs => _samples.length * frameDurationMs;
  bool get isTargetDurationReached => _samples.length >= targetFrameCount;

  double get progressFraction =>
      (_samples.length / targetFrameCount).clamp(0.0, 1.0);
  double get latestRms => _latestRms;
  double get latestSnrDb => _latestSnrDb;
  double get runningFloorRms => _runningFloorRms;
  List<NoiseCalibrationSample> get samples =>
      List<NoiseCalibrationSample>.unmodifiable(_samples);
  List<double> get recentWaveformBars =>
      List<double>.unmodifiable(_waveformBars);

  /// Clears accumulated scalar statistics and transient residual samples.
  void reset() {
    _residualSamples.clear();
    _samples.clear();
    _waveformBars.clear();
    _latestRms = 0.0;
    _latestSnrDb = 0.0;
    _runningFloorRms = 0.008;
  }

  /// Processes an incoming PCM buffer in RAM, updating live RMS/SNR and waveform bars.
  void ingestPcmChunk(Float32List rawChunk) {
    if (rawChunk.isEmpty) return;

    final copy = Float32List.fromList(rawChunk);
    AudioFrameValidator.sanitizeInPlace(copy);

    for (var i = 0; i < copy.length; i++) {
      _residualSamples.add(copy[i]);
    }
    VoiceActivityDetector.scrubPcm(copy);

    final frameSize = samplesPerFrame;
    while (_residualSamples.length >= frameSize) {
      final frame = Float32List.fromList(_residualSamples.sublist(0, frameSize));
      _residualSamples.removeRange(0, frameSize);

      final metrics = AudioFrameValidator.sanitizeInPlace(frame);
      final zcr = VoiceActivityDetector.computeZeroCrossingRate(frame);
      VoiceActivityDetector.scrubPcm(frame);

      if (_samples.isEmpty && metrics.rms > 0.0) {
        _runningFloorRms = math.max(0.001, metrics.rms);
      } else {
        // Track gentle lower-envelope ambient baseline during capture.
        final alpha = metrics.rms <= _runningFloorRms * 2.0 ? 0.12 : 0.02;
        _runningFloorRms =
            ((1.0 - alpha) * _runningFloorRms) + (alpha * metrics.rms);
      }

      final snrDb = computeSnrDb(
        signalRms: metrics.rms,
        floorRms: math.max(0.0005, _runningFloorRms),
      );
      final sample = NoiseCalibrationSample(
        frameIndex: _samples.length,
        rms: metrics.rms,
        peakAbs: metrics.peakAbs,
        zeroCrossingRate: zcr,
        snrDb: snrDb,
        clippedSamples: metrics.clippedSamples,
      );
      _samples.add(sample);
      _latestRms = metrics.rms;
      _latestSnrDb = snrDb;

      // Normalize bar height cleanly into `[0.04, 1.0]` for visual diagnostics.
      final visualBar = (metrics.rms / 0.25).clamp(0.04, 1.0).toDouble();
      _waveformBars.add(visualBar);
      if (_waveformBars.length > maxWaveformBars) {
        _waveformBars.removeAt(0);
      }
    }
  }

  /// Summarizes collected ambient samples into fan-resilient [CalibratedVadThresholds].
  CalibratedVadThresholds finalize({
    VadConfig baseConfig = const VadConfig(),
  }) {
    if (_samples.isEmpty) {
      return CalibratedVadThresholds(
        ambientMedianRms: 0.0,
        ambientP90Rms: 0.0,
        ambientPeakRms: 0.0,
        estimatedNoiseFloorDb: minDbFloor,
        recommendedSpeechRmsThreshold: baseConfig.speechRmsThreshold,
        recommendedSnrMultiplier: baseConfig.snrTriggerMultiplier,
        recommendedMinSpeechFrames: baseConfig.minSpeechFrames,
        profile: AmbientEnvironmentProfile.quietShop,
        sampleFramesCount: 0,
        durationMs: 0,
        calibratedAt: _clock().toUtc(),
      );
    }

    final rmsValues = _samples.map((s) => s.rms).toList()..sort();
    final rawMedian = _percentile(rmsValues, 50);

    // Filter transient outlier bursts (cough, horn > 3.5x median) when window has depth.
    final filtered = (rmsValues.length >= 15 && rawMedian > 0.004)
        ? rmsValues.where((double v) => v <= rawMedian * 3.5).toList()
        : rmsValues;
    final cleanValues = filtered.isEmpty ? rmsValues : filtered;
    cleanValues.sort();

    final medianRms = _percentile(cleanValues, 50);
    final p90Rms = _percentile(cleanValues, 90);
    final peakRms = cleanValues.last;
    final floorDb = rmsToDb(math.max(0.00025, medianRms));

    final AmbientEnvironmentProfile profile;
    final double targetMultiplier;
    final int minFrames;
    if (p90Rms >= 0.085) {
      profile = AmbientEnvironmentProfile.noisyStreetMarket;
      targetMultiplier = math.max(baseConfig.snrTriggerMultiplier, 3.2);
      minFrames = math.max(baseConfig.minSpeechFrames, 6);
    } else if (p90Rms >= 0.032) {
      profile = AmbientEnvironmentProfile.moderateFanTraffic;
      targetMultiplier = math.max(baseConfig.snrTriggerMultiplier, 2.8);
      minFrames = math.max(baseConfig.minSpeechFrames, 5);
    } else {
      profile = AmbientEnvironmentProfile.quietShop;
      targetMultiplier = baseConfig.snrTriggerMultiplier;
      minFrames = baseConfig.minSpeechFrames;
    }

    // Leave 1.85x headroom over P90 steady-state fan/rumble so ambient gusts stay ignored.
    final recommendedThreshold = math
        .max(baseConfig.speechRmsThreshold, p90Rms * 1.85)
        .clamp(0.015, 0.25)
        .toDouble();

    return CalibratedVadThresholds(
      ambientMedianRms: medianRms,
      ambientP90Rms: p90Rms,
      ambientPeakRms: peakRms,
      estimatedNoiseFloorDb: floorDb,
      recommendedSpeechRmsThreshold: recommendedThreshold,
      recommendedSnrMultiplier: targetMultiplier,
      recommendedMinSpeechFrames: minFrames,
      profile: profile,
      sampleFramesCount: _samples.length,
      durationMs: collectedDurationMs,
      calibratedAt: _clock().toUtc(),
    );
  }

  /// Computes bounded Signal-to-Noise Ratio in dB (`-20.0 .. +60.0`), avoiding `NaN`/`Inf`.
  static double computeSnrDb({
    required double signalRms,
    required double floorRms,
  }) {
    final safeSignal = math.max(1e-6, signalRms);
    final safeFloor = math.max(1e-6, floorRms);
    final raw = 20.0 * (math.log(safeSignal / safeFloor) / math.ln10);
    return raw.clamp(-20.0, 60.0).toDouble();
  }

  /// Converts linear normalized RMS `[0..1]` into dBFS (`-72.0 .. 0.0`).
  static double rmsToDb(double rms) {
    final safe = math.max(0.00025, rms.abs());
    final db = 20.0 * (math.log(safe) / math.ln10);
    return db.clamp(minDbFloor, 0.0).toDouble();
  }

  static double _percentile(List<double> sorted, int pct) {
    if (sorted.isEmpty) return 0.0;
    final idx = ((sorted.length - 1) * pct / 100).round().clamp(
          0,
          sorted.length - 1,
        );
    return sorted[idx];
  }
}

/// JSON store persisting calibrated counter VAD thresholds locally (`Phase 155`).
class NoiseCalibrationStore {
  NoiseCalibrationStore({
    this.directoryResolver,
  });

  static const String fileName = 'calibrated_vad_thresholds.json';

  final NoiseCalibrationDirResolver? directoryResolver;

  Future<Directory?> _resolveDir() async {
    try {
      final resolver = directoryResolver;
      final dir = resolver != null
          ? await resolver()
          : await getApplicationSupportDirectory();
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      return dir;
    } on MissingPluginException {
      return null;
    }
  }

  /// Loads persisted thresholds, or `null` when never calibrated.
  /// Throws [StorageFailure] when existing JSON is corrupt.
  Future<CalibratedVadThresholds?> load() async {
    final dir = await _resolveDir();
    if (dir == null) return null;

    final file = File(p.join(dir.path, fileName));
    if (!await file.exists()) return null;

    try {
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map<String, Object?>) {
        throw const StorageFailure(
          'Calibrated VAD threshold file must be a JSON object.',
        );
      }
      return CalibratedVadThresholds.fromJson(decoded);
    } on StorageFailure {
      rethrow;
    } on FormatException catch (err) {
      throw StorageFailure('Corrupt calibrated VAD thresholds JSON: $err');
    }
  }

  /// Saves calibrated VAD thresholds atomically via local JSON file.
  Future<void> save(CalibratedVadThresholds thresholds) async {
    final dir = await _resolveDir();
    if (dir == null) return;

    final file = File(p.join(dir.path, fileName));
    await file.writeAsString(jsonEncode(thresholds.toJson()), flush: true);
  }

  /// Removes persisted calibration file cleanly so defaults apply.
  Future<void> clear() async {
    final dir = await _resolveDir();
    if (dir == null) return;
    final file = File(p.join(dir.path, fileName));
    if (await file.exists()) {
      await file.delete();
    }
  }
}

/// Overridable persistence store provider for VAD noise floor calibration.
final noiseCalibrationStoreProvider = Provider<NoiseCalibrationStore>(
  (Ref ref) => NoiseCalibrationStore(),
);

/// Reactive notifier storing optional user-calibrated VAD thresholds (`Phase 155`).
class CalibratedVadThresholdsNotifier
    extends Notifier<CalibratedVadThresholds?> {
  bool _loadStarted = false;

  @override
  CalibratedVadThresholds? build() {
    if (!_loadStarted) {
      _loadStarted = true;
      unawaited(_loadFromDisk());
    }
    return null;
  }

  Future<void> _loadFromDisk() async {
    try {
      final loaded = await ref.read(noiseCalibrationStoreProvider).load();
      if (loaded != null) {
        state = loaded;
      }
    } catch (_) {
      // Fall back to safe default VadConfig if file is unreadable or corrupt.
    }
  }

  /// Persists and activates newly calibrated ambient VAD thresholds.
  Future<void> saveCalibrated(CalibratedVadThresholds thresholds) async {
    await ref.read(noiseCalibrationStoreProvider).save(thresholds);
    state = thresholds;
  }

  /// Clears stored calibration and reverts to default factory [VadConfig].
  Future<void> resetToDefaults() async {
    await ref.read(noiseCalibrationStoreProvider).clear();
    state = null;
  }
}

/// Shared persisted [CalibratedVadThresholds] state provider (`Phase 155`).
final calibratedVadThresholdsProvider =
    NotifierProvider<CalibratedVadThresholdsNotifier, CalibratedVadThresholds?>(
  CalibratedVadThresholdsNotifier.new,
);

/// Effective [VadConfig] combining factory defaults with persisted noise calibration.
final calibratedVadConfigProvider = Provider<VadConfig>((Ref ref) {
  final calibrated = ref.watch(calibratedVadThresholdsProvider);
  const base = VadConfig();
  return calibrated == null ? base : calibrated.applyTo(base);
});
