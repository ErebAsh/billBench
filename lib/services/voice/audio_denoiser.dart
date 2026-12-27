// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:billbench/domain/voice/phonetic_matcher.dart';
import 'package:billbench/domain/voice/voice_number_lexicon.dart';

/// Tunable parameters for [AudioDenoiser] (`Phase 140`).
class AudioDenoiserConfig {
  const AudioDenoiserConfig({
    this.sampleRate = 16000,
    this.highPassCutoffHz = 95.0,
    this.highPassStages = 2,
    this.fftSize = 256,
    this.hopSize = 64,
    this.overSubtractionAlpha = 1.45,
    this.spectralFloorGain = 0.06,
    this.noiseAdaptationAlpha = 0.08,
    this.enableSpectralGate = true,
    this.peakLimiterCeiling = 0.98,
  })  : assert(sampleRate > 0),
        assert(highPassCutoffHz >= 0),
        assert(fftSize == 256),
        assert(hopSize == 64 || hopSize == 128);

  final int sampleRate;
  final double highPassCutoffHz;
  final int highPassStages;
  final int fftSize;
  final int hopSize;
  final double overSubtractionAlpha;
  final double spectralFloorGain;
  final double noiseAdaptationAlpha;
  final bool enableSpectralGate;
  final double peakLimiterCeiling;
}

/// Cascaded first-order IIR high-pass filter removing DC bias, electrical hum
/// (`50/60 Hz`), and low-frequency street/fan rumble (`< highPassCutoffHz`).
class CascadedHighPassFilter {
  CascadedHighPassFilter({
    required int sampleRate,
    required double cutoffHz,
    this.stages = 2,
  })  : _alpha = _computeAlpha(sampleRate, cutoffHz),
        _prevX = Float64List(stages),
        _prevY = Float64List(stages);

  static double _computeAlpha(int sampleRate, double cutoffHz) {
    if (cutoffHz <= 0) return 1.0;
    final rc = 1.0 / (2.0 * math.pi * cutoffHz);
    final dt = 1.0 / sampleRate;
    return rc / (rc + dt);
  }

  final double _alpha;
  final int stages;
  final Float64List _prevX;
  final Float64List _prevY;

  double processSample(double x) {
    var val = x;
    for (var s = 0; s < stages; s++) {
      final y = _alpha * (_prevY[s] + val - _prevX[s]);
      _prevX[s] = val;
      _prevY[s] = y;
      val = y;
    }
    return val;
  }

  void processInPlace(Float32List samples) {
    for (var i = 0; i < samples.length; i++) {
      samples[i] = processSample(samples[i]);
    }
  }

  void reset() {
    _prevX.fillRange(0, _prevX.length, 0.0);
    _prevY.fillRange(0, _prevY.length, 0.0);
  }
}

/// Pure-Dart iterative in-place radix-2 Cooley-Tukey FFT/IFFT (`Phase 140`).
abstract final class Radix2Fft {
  /// Computes complex FFT (`inverse == false`) or inverse FFT (`inverse == true`)
  /// in place on power-of-two arrays [real] and [imag].
  static void transform(
    Float64List real,
    Float64List imag, {
    bool inverse = false,
  }) {
    final n = real.length;
    assert(n == imag.length && (n & (n - 1)) == 0, 'Length must be power of 2.');
    if (n <= 1) return;

    // Bit-reversal permutation.
    var j = 0;
    for (var i = 0; i < n; i++) {
      if (i < j) {
        final tr = real[i];
        final ti = imag[i];
        real[i] = real[j];
        imag[i] = imag[j];
        real[j] = tr;
        imag[j] = ti;
      }
      var m = n >> 1;
      while (m >= 1 && j >= m) {
        j -= m;
        m >>= 1;
      }
      j += m;
    }

    // Danielson-Lanczos butterfly stages.
    final sign = inverse ? 1.0 : -1.0;
    for (var size = 2; size <= n; size <<= 1) {
      final half = size >> 1;
      final angleStep = sign * (2.0 * math.pi / size);
      final wStepR = math.cos(angleStep);
      final wStepI = math.sin(angleStep);

      for (var start = 0; start < n; start += size) {
        var wr = 1.0;
        var wi = 0.0;
        for (var k = 0; k < half; k++) {
          final evenIdx = start + k;
          final oddIdx = evenIdx + half;
          final tr = (wr * real[oddIdx]) - (wi * imag[oddIdx]);
          final ti = (wr * imag[oddIdx]) + (wi * real[oddIdx]);

          real[oddIdx] = real[evenIdx] - tr;
          imag[oddIdx] = imag[evenIdx] - ti;
          real[evenIdx] += tr;
          imag[evenIdx] += ti;

          final nextWr = (wr * wStepR) - (wi * wStepI);
          wi = (wr * wStepI) + (wi * wStepR);
          wr = nextWr;
        }
      }
    }

    if (inverse) {
      final invN = 1.0 / n;
      for (var i = 0; i < n; i++) {
        real[i] *= invN;
        imag[i] *= invN;
      }
    }
  }
}

/// Princen-Bradley square-root-Hann overlap-add spectral noise gate (`Phase 140`).
class SpectralNoiseGate {
  SpectralNoiseGate({
    this.fftSize = 256,
    this.hopSize = 64,
    this.overSubtractionAlpha = 1.45,
    this.spectralFloorGain = 0.06,
    this.noiseAdaptationAlpha = 0.08,
    this.sampleRate = 16000,
    this.highPassCutoffHz = 95.0,
  })  : _window = _buildSqrtHann(fftSize),
        _overlapScale = hopSize / (fftSize * 0.5),
        _inputRing = Float64List(fftSize),
        _olaAccum = Float64List(fftSize),
        _fftReal = Float64List(fftSize),
        _fftImag = Float64List(fftSize),
        _noiseProfile = Float64List((fftSize ~/ 2) + 1),
        _frameGains = Float64List((fftSize ~/ 2) + 1);

  final int fftSize;
  final int hopSize;
  final double overSubtractionAlpha;
  final double spectralFloorGain;
  final double noiseAdaptationAlpha;
  final int sampleRate;
  final double highPassCutoffHz;

  final Float64List _window;
  final double _overlapScale;
  final Float64List _inputRing;
  final Float64List _olaAccum;
  final Float64List _fftReal;
  final Float64List _fftImag;
  final Float64List _noiseProfile;
  final Float64List _frameGains;

  bool _noiseInitialized = false;
  int _ringFill = 0;
  double _rollingNoiseFrameEnergy = 0.02;

  static Float64List _buildSqrtHann(int n) {
    final w = Float64List(n);
    for (var i = 0; i < n; i++) {
      w[i] = math.sin(math.pi * (i + 0.5) / n);
    }
    return w;
  }

  /// Processes one exact [hopSize]-length sample block using overlap-add OLA.
  Float32List processHop(Float32List hopInput) {
    assert(hopInput.length == hopSize);

    // Shift left by hopSize and append new samples.
    final shiftLen = fftSize - hopSize;
    for (var i = 0; i < shiftLen; i++) {
      _inputRing[i] = _inputRing[i + hopSize];
    }
    for (var i = 0; i < hopSize; i++) {
      _inputRing[shiftLen + i] = hopInput[i];
    }
    _ringFill = math.min(fftSize, _ringFill + hopSize);

    // Analysis window -> FFT.
    var frameEnergy = 0.0;
    for (var i = 0; i < fftSize; i++) {
      final s = _inputRing[i];
      frameEnergy += s * s;
      _fftReal[i] = s * _window[i];
      _fftImag[i] = 0.0;
    }
    final frameRms = math.sqrt(frameEnergy / fftSize);

    Radix2Fft.transform(_fftReal, _fftImag);

    final halfBins = fftSize ~/ 2;
    // Update noise spectrum profile during quiet or ambient-noise windows once ring is primed.
    final isAmbientFrame = _ringFill >= fftSize &&
        (!_noiseInitialized ||
            frameRms <= math.max(0.015, _rollingNoiseFrameEnergy * 1.45));

    if (!_noiseInitialized && _ringFill >= fftSize) {
      for (var k = 0; k <= halfBins; k++) {
        _noiseProfile[k] = math.sqrt(
          (_fftReal[k] * _fftReal[k]) + (_fftImag[k] * _fftImag[k]),
        );
      }
      _rollingNoiseFrameEnergy = math.max(frameRms, 0.005);
      _noiseInitialized = true;
    } else if (isAmbientFrame) {
      _rollingNoiseFrameEnergy =
          ((1.0 - noiseAdaptationAlpha) * _rollingNoiseFrameEnergy) +
              (noiseAdaptationAlpha * frameRms);
      for (var k = 0; k <= halfBins; k++) {
        final mag = math.sqrt(
          (_fftReal[k] * _fftReal[k]) + (_fftImag[k] * _fftImag[k]),
        );
        _noiseProfile[k] =
            ((1.0 - noiseAdaptationAlpha) * _noiseProfile[k]) +
                (noiseAdaptationAlpha * mag);
      }
    }

    // Compute smooth spectral attenuation gains.
    final minAttenuatedBin = ((highPassCutoffHz * fftSize) / sampleRate).floor();
    for (var k = 0; k <= halfBins; k++) {
      if (k <= minAttenuatedBin) {
        _frameGains[k] = spectralFloorGain;
        continue;
      }
      final mag = math.sqrt(
        (_fftReal[k] * _fftReal[k]) + (_fftImag[k] * _fftImag[k]),
      );
      final noiseMag = math.max(_noiseProfile[k], 1e-7);
      final snrRatio = mag / noiseMag;
      final gain = (1.0 - (overSubtractionAlpha / snrRatio))
          .clamp(spectralFloorGain, 1.0);
      _frameGains[k] = gain;
    }

    // Smooth gains across 3-bin neighborhood to prevent metallic artifacts.
    for (var k = 0; k <= halfBins; k++) {
      var smoothed = _frameGains[k];
      if (k > 0 && k < halfBins) {
        smoothed =
            (0.2 * _frameGains[k - 1]) +
            (0.6 * _frameGains[k]) +
            (0.2 * _frameGains[k + 1]);
      }
      _fftReal[k] *= smoothed;
      _fftImag[k] *= smoothed;
      if (k > 0 && k < halfBins) {
        final mirror = fftSize - k;
        _fftReal[mirror] *= smoothed;
        _fftImag[mirror] *= smoothed;
      }
    }

    // IFFT + synthesis window + overlap-add accumulation.
    Radix2Fft.transform(_fftReal, _fftImag, inverse: true);
    for (var i = 0; i < fftSize; i++) {
      _olaAccum[i] += _fftReal[i] * _window[i] * _overlapScale;
    }

    final out = Float32List(hopSize);
    for (var i = 0; i < hopSize; i++) {
      out[i] = _olaAccum[i];
    }
    // Shift accumulator left cleanly.
    for (var i = 0; i < shiftLen; i++) {
      _olaAccum[i] = _olaAccum[i + hopSize];
    }
    _olaAccum.fillRange(shiftLen, fftSize, 0.0);

    return out;
  }

  /// Exposed for unit verification that RAM buffers zero cleanly on reset.
  double get residualEnergySum {
    var sum = 0.0;
    for (final v in _inputRing) {
      sum += v.abs();
    }
    for (final v in _olaAccum) {
      sum += v.abs();
    }
    return sum;
  }

  void reset() {
    _inputRing.fillRange(0, _inputRing.length, 0.0);
    _olaAccum.fillRange(0, _olaAccum.length, 0.0);
    _fftReal.fillRange(0, _fftReal.length, 0.0);
    _fftImag.fillRange(0, _fftImag.length, 0.0);
    _noiseProfile.fillRange(0, _noiseProfile.length, 0.0);
    _frameGains.fillRange(0, _frameGains.length, 0.0);
    _noiseInitialized = false;
    _ringFill = 0;
    _rollingNoiseFrameEnergy = 0.02;
  }
}

/// Real-time in-RAM PCM denoiser combining cascaded high-pass filtering and
/// overlap-add spectral noise gating (`Phase 140`).
class AudioDenoiser {
  AudioDenoiser({AudioDenoiserConfig config = const AudioDenoiserConfig()})
      : _config = config,
        _highPass = CascadedHighPassFilter(
          sampleRate: config.sampleRate,
          cutoffHz: config.highPassCutoffHz,
          stages: config.highPassStages,
        ),
        _spectralGate = SpectralNoiseGate(
          fftSize: config.fftSize,
          hopSize: config.hopSize,
          overSubtractionAlpha: config.overSubtractionAlpha,
          spectralFloorGain: config.spectralFloorGain,
          noiseAdaptationAlpha: config.noiseAdaptationAlpha,
          sampleRate: config.sampleRate,
          highPassCutoffHz: config.highPassCutoffHz,
        ),
        _pendingTail = Float64List(config.hopSize);

  final AudioDenoiserConfig _config;
  final CascadedHighPassFilter _highPass;
  final SpectralNoiseGate _spectralGate;
  final Float64List _pendingTail;
  int _pendingCount = 0;

  AudioDenoiserConfig get config => _config;

  /// Exposed for unit verification that internal DSP state scrubs to zero.
  double get residualBufferMagnitude {
    var sum = _spectralGate.residualEnergySum;
    for (var i = 0; i < _pendingCount; i++) {
      sum += _pendingTail[i].abs();
    }
    return sum;
  }

  /// Processes an incoming [Float32List] chunk strictly in RAM without altering
  /// caller ownership (`input` is copied internally) and returns denoised PCM.
  Float32List processChunk(Float32List input) {
    if (input.isEmpty) return Float32List(0);

    final hp = Float32List.fromList(input);
    _highPass.processInPlace(hp);

    if (!_config.enableSpectralGate) {
      _softLimitInPlace(hp, _config.peakLimiterCeiling);
      return hp;
    }

    final hop = _config.hopSize;
    final total = _pendingCount + hp.length;
    final hopCount = total ~/ hop;
    if (hopCount == 0) {
      for (var i = 0; i < hp.length; i++) {
        _pendingTail[_pendingCount++] = hp[i];
      }
      hp.fillRange(0, hp.length, 0.0);
      return Float32List(0);
    }

    final output = Float32List(hopCount * hop);
    var inIdx = 0;
    var outIdx = 0;

    final hopBlock = Float32List(hop);
    for (var h = 0; h < hopCount; h++) {
      var fill = 0;
      if (_pendingCount > 0) {
        final take = math.min(_pendingCount, hop);
        for (var k = 0; k < take; k++) {
          hopBlock[fill++] = _pendingTail[k];
        }
        // Shift leftover pending samples if any (not possible when take <= hop, _pendingCount < hop).
        _pendingCount = 0;
      }
      while (fill < hop && inIdx < hp.length) {
        hopBlock[fill++] = hp[inIdx++];
      }
      final denoisedHop = _spectralGate.processHop(hopBlock);
      for (var k = 0; k < hop; k++) {
        output[outIdx++] = denoisedHop[k];
      }
    }

    // Store trailing `< hopSize` samples strictly in RAM for next chunk.
    while (inIdx < hp.length) {
      _pendingTail[_pendingCount++] = hp[inIdx++];
    }

    hp.fillRange(0, hp.length, 0.0);
    hopBlock.fillRange(0, hopBlock.length, 0.0);
    _softLimitInPlace(output, _config.peakLimiterCeiling);
    return output;
  }

  /// Flushes trailing partial `< hopSize` samples at utterance end and resets state.
  Float32List flushAndReset() {
    if (!_config.enableSpectralGate || _pendingCount == 0) {
      reset();
      return Float32List(0);
    }
    final hop = _config.hopSize;
    final hopBlock = Float32List(hop);
    for (var i = 0; i < _pendingCount; i++) {
      hopBlock[i] = _pendingTail[i];
    }
    final out = _spectralGate.processHop(hopBlock);
    final trimmed = Float32List.fromList(out.sublist(0, _pendingCount));
    _softLimitInPlace(trimmed, _config.peakLimiterCeiling);
    hopBlock.fillRange(0, hopBlock.length, 0.0);
    reset();
    return trimmed;
  }

  /// Overwrites every filter delay, FFT scratch, and overlap buffer with `0.0`.
  void reset() {
    _highPass.reset();
    _spectralGate.reset();
    _pendingTail.fillRange(0, _pendingTail.length, 0.0);
    _pendingCount = 0;
  }

  static void _softLimitInPlace(Float32List samples, double ceiling) {
    for (var i = 0; i < samples.length; i++) {
      final v = samples[i];
      if (!v.isFinite) {
        samples[i] = 0.0;
      } else if (v > ceiling) {
        samples[i] = ceiling;
      } else if (v < -ceiling) {
        samples[i] = -ceiling;
      }
    }
  }

  /// Computes Signal-to-Noise Ratio (dB) of [observed] relative to clean [reference].
  ///
  /// Uses lag compensation within `[-maxLagSamples, +maxLagSamples]` so filter
  /// phase/overlap-add delay does not distort true waveform SNR measurements.
  static double computeSnrDb({
    required Float32List reference,
    required Float32List observed,
    int maxLagSamples = 256,
  }) {
    final len = math.min(reference.length, observed.length);
    if (len == 0) return 0.0;

    var bestSnr = double.negativeInfinity;
    for (var lag = 0; lag <= math.min(maxLagSamples, len ~/ 2); lag++) {
      var refPow = 0.0;
      var errPow = 0.0;
      final usable = len - lag;
      for (var i = 0; i < usable; i++) {
        final r = reference[i];
        final o = observed[i + lag];
        final diff = o - r;
        refPow += r * r;
        errPow += diff * diff;
      }
      if (refPow <= 1e-12) continue;
      if (errPow <= 1e-12) return 99.0;
      final snr = 10.0 * (math.log(refPow / errPow) / math.ln10);
      if (snr > bestSnr) {
        bestSnr = snr;
      }
    }
    return bestSnr.isFinite ? bestSnr : 0.0;
  }

  /// Measures total spectral energy strictly inside `[minHz, maxHz]` (`dB`).
  static double computeBandEnergyDb(
    Float32List samples, {
    required int sampleRate,
    required double minHz,
    required double maxHz,
  }) {
    const n = 256;
    if (samples.length < n) return -120.0;

    final real = Float64List(n);
    final imag = Float64List(n);
    final offset = (samples.length - n) ~/ 2;
    for (var i = 0; i < n; i++) {
      real[i] = samples[offset + i] * math.sin(math.pi * (i + 0.5) / n);
    }
    Radix2Fft.transform(real, imag);

    var bandEnergy = 0.0;
    final binHz = sampleRate / n;
    for (var k = 0; k <= n ~/ 2; k++) {
      final hz = k * binHz;
      if (hz >= minHz && hz <= maxHz) {
        bandEnergy += (real[k] * real[k]) + (imag[k] * imag[k]);
      }
    }
    if (bandEnergy <= 1e-12) return -120.0;
    return 10.0 * (math.log(bandEnergy) / math.ln10);
  }
}

/// Configuration for on-device custom wake-word spotting & prefix stripping (`Phase 140`).
class CustomWakeWordConfig {
  const CustomWakeWordConfig({
    this.wakePhrases = const <String>[
      'hey billbench',
      'billbench suno',
      'hello dukaan',
      'suno bhai',
      'bill banao',
    ],
    this.minConfidenceScore = 78,
  });

  final List<String> wakePhrases;
  final int minConfidenceScore;
}

/// Detection outcome produced by [WakeWordDetector].
class WakeWordDetectionResult {
  const WakeWordDetectionResult({
    required this.detected,
    this.matchedWakePhrase,
    required this.remainderUtterance,
    required this.confidenceBps,
  });

  final bool detected;
  final String? matchedWakePhrase;
  final String remainderUtterance;

  /// Integer confidence in `0 .. 10000` basis points.
  final int confidenceBps;
}

/// Lightweight acoustic energy + phonetic on-device wake-word spotter (`Phase 140`).
///
/// Screens noisy microphone chunks via a multi-frame vocal burst check before
/// running wake-phrase matching (using [PhoneticMatcher] so noisy variants such as
/// `"hey bilbench"` or `"bill bench suno"` match cleanly and yield the clean
/// post-wake billing utterance).
class WakeWordDetector {
  WakeWordDetector({
    this.config = const CustomWakeWordConfig(),
  });

  final CustomWakeWordConfig config;

  /// Returns `true` when denoised [pcm] exhibits sustained vocal speech energy
  /// (`>= minSpeechRms`) rather than transient clicks or silent hum.
  static bool hasAcousticVocalActivity(
    Float32List denoisedPcm, {
    double minRms = 0.025,
    int minActiveSamples = 640, // 40ms @ 16kHz
  }) {
    if (denoisedPcm.length < minActiveSamples) return false;
    var activeCount = 0;
    var sumSq = 0.0;
    for (var i = 0; i < denoisedPcm.length; i++) {
      final s = denoisedPcm[i];
      sumSq += s * s;
      if (s.abs() >= minRms) {
        activeCount += 1;
      }
    }
    final rms = math.sqrt(sumSq / denoisedPcm.length);
    return rms >= minRms && activeCount >= (minActiveSamples ~/ 4);
  }

  /// Checks whether [transcript] starts with (or contains) a configured wake
  /// phrase and strips it cleanly to yield the actionable retail command.
  WakeWordDetectionResult detectPhrase(String transcript) {
    final normalized = VoiceNumberLexicon.normalizeText(transcript);
    if (normalized.isEmpty) {
      return const WakeWordDetectionResult(
        detected: false,
        remainderUtterance: '',
        confidenceBps: 0,
      );
    }

    final tokens =
        normalized.split(' ').where((t) => t.isNotEmpty).toList(growable: false);
    if (tokens.isEmpty) {
      return const WakeWordDetectionResult(
        detected: false,
        remainderUtterance: '',
        confidenceBps: 0,
      );
    }

    String? bestPhrase;
    var bestScore = 0;
    var bestTokenCount = 0;

    for (final wake in config.wakePhrases) {
      final wakeTokens = VoiceNumberLexicon.normalizeText(wake)
          .split(' ')
          .where((t) => t.isNotEmpty)
          .toList(growable: false);
      if (wakeTokens.isEmpty || tokens.length < wakeTokens.length) continue;

      final prefixSlice = tokens.sublist(0, wakeTokens.length).join(' ');
      final match = PhoneticMatcher.scoreTerm(
        query: prefixSlice,
        rawTerm: wake,
        minimumThreshold: config.minConfidenceScore,
      );
      if (match != null && match.score > bestScore) {
        bestScore = match.score;
        bestPhrase = wake;
        bestTokenCount = wakeTokens.length;
      }
    }

    if (bestPhrase == null) {
      return WakeWordDetectionResult(
        detected: false,
        remainderUtterance: normalized,
        confidenceBps: 0,
      );
    }

    final remainder = tokens.sublist(bestTokenCount).join(' ').trim();
    final confidenceBps = (bestScore * 100).clamp(0, 10000);
    return WakeWordDetectionResult(
      detected: true,
      matchedWakePhrase: bestPhrase,
      remainderUtterance: remainder,
      confidenceBps: confidenceBps,
    );
  }
}
