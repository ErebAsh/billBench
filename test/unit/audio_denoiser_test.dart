// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:billbench/services/voice/audio_denoiser.dart';
import 'package:billbench/services/voice/on_device_stt_engine.dart';
import 'package:billbench/services/voice/vad_stream_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

class _MockCapture implements InMemoryAudioCapture {
  StreamController<Float32List>? _controller;
  int stopCalls = 0;

  @override
  Stream<Float32List> startPcmStream({required int sampleRate}) {
    _controller?.close();
    _controller = StreamController<Float32List>();
    return _controller!.stream;
  }

  void push(Float32List chunk) => _controller?.add(chunk);

  @override
  Future<void> stopPcmStream() async {
    stopCalls += 1;
    await _controller?.close();
    _controller = null;
  }
}

class _CapturingSherpaBackend implements SherpaRecognizerBackend {
  final List<Float32List> receivedChunks = <Float32List>[];
  int beginCalls = 0;
  int finishCalls = 0;
  int disposeCalls = 0;

  @override
  Future<bool> initialize(SherpaModelPaths paths) async => true;

  @override
  void beginUtterance() => beginCalls += 1;

  @override
  String acceptAndDecode(Float32List samples, {required int sampleRate}) {
    receivedChunks.add(Float32List.fromList(samples));
    return 'aadha kilo';
  }

  @override
  String finishUtterance() {
    finishCalls += 1;
    return 'aadha kilo cheeni';
  }

  @override
  void dispose() => disposeCalls += 1;
}

class _FixedTextDecoder implements VadSegmentDecoder {
  _FixedTextDecoder(this.text);

  final String text;
  int totalAcceptedSamples = 0;

  @override
  Future<bool> prepare() async => true;

  @override
  void startSegment() {}

  @override
  String acceptFrames(Float32List samples, {required int sampleRate}) {
    totalAcceptedSamples += samples.length;
    return '';
  }

  @override
  Future<String> finishSegment() async => text;

  @override
  Future<void> dispose() async {}
}

Float32List _generateCleanSpeechFixture({
  required int durationMs,
  int sampleRate = 16000,
  double amplitude = 0.22,
}) {
  final count = (sampleRate * durationMs) ~/ 1000;
  final out = Float32List(count);
  for (var i = 0; i < count; i++) {
    final t = i / sampleRate;
    // Fundamental vocal formant + upper harmonics inside speech band (`340..1020 Hz`).
    out[i] = amplitude *
        (0.65 * math.sin(2 * math.pi * 340.0 * t) +
            0.25 * math.sin(2 * math.pi * 680.0 * t) +
            0.10 * math.sin(2 * math.pi * 1020.0 * t));
  }
  return out;
}

Float32List _generateStreetAndFanHumNoise({
  required int durationMs,
  int sampleRate = 16000,
  double dcBias = 0.06,
  double hum50HzAmp = 0.24,
  double engine40HzAmp = 0.18,
  double fanHissAmp = 0.05,
  int seed = 1337,
}) {
  final rng = math.Random(seed);
  final count = (sampleRate * durationMs) ~/ 1000;
  final out = Float32List(count);
  for (var i = 0; i < count; i++) {
    final t = i / sampleRate;
    final white = (rng.nextDouble() * 2.0 - 1.0) * fanHissAmp;
    out[i] = dcBias +
        hum50HzAmp * math.sin(2 * math.pi * 55.0 * t) +
        engine40HzAmp * math.sin(2 * math.pi * 38.0 * t) +
        white;
  }
  return out;
}

Float32List _addSignals(Float32List a, Float32List b) {
  final len = math.min(a.length, b.length);
  final out = Float32List(len);
  for (var i = 0; i < len; i++) {
    out[i] = a[i] + b[i];
  }
  return out;
}

void main() {
  group('Phase 140: Radix-2 FFT & Cascaded High-Pass DSP primitives', () {
    test('Radix2Fft forward and inverse reconstructs multi-tone PCM within 1e-5 RMSE', () {
      const n = 256;
      final real = Float64List(n);
      final imag = Float64List(n);
      final original = Float64List(n);
      for (var i = 0; i < n; i++) {
        final v = 0.4 * math.sin(2 * math.pi * 7 * i / n) +
            0.25 * math.cos(2 * math.pi * 19 * i / n);
        real[i] = v;
        original[i] = v;
      }

      Radix2Fft.transform(real, imag);
      Radix2Fft.transform(real, imag, inverse: true);

      var sqErr = 0.0;
      for (var i = 0; i < n; i++) {
        final d = real[i] - original[i];
        sqErr += d * d;
        expect(imag[i].abs(), lessThan(1e-6));
      }
      final rmse = math.sqrt(sqErr / n);
      expect(rmse, lessThan(1e-5));
    });

    test('CascadedHighPassFilter attenuates DC drift and <95 Hz fan/street hum by >12 dB', () {
      const sampleRate = 16000;
      final hp = CascadedHighPassFilter(
        sampleRate: sampleRate,
        cutoffHz: 95.0,
      );
      final hum = _generateStreetAndFanHumNoise(
        durationMs: 400,
        sampleRate: sampleRate,
        fanHissAmp: 0.0,
      );
      final filtered = Float32List.fromList(hum);
      hp.processInPlace(filtered);

      final steadyIn = Float32List.sublistView(hum, 3200);
      final steadyOut = Float32List.sublistView(filtered, 3200);
      final sub95InDb = AudioDenoiser.computeBandEnergyDb(
        steadyIn,
        sampleRate: sampleRate,
        minHz: 0.0,
        maxHz: 95.0,
      );
      final sub95OutDb = AudioDenoiser.computeBandEnergyDb(
        steadyOut,
        sampleRate: sampleRate,
        minHz: 0.0,
        maxHz: 95.0,
      );

      expect(sub95OutDb, lessThan(sub95InDb - 12.0));
    });
  });

  group('Phase 140: AudioDenoiser SNR improvement on noisy PCM fixtures & RAM hygiene',
      () {
    test('improves SNR by >= 6 dB on street-rumble + fan-hum corrupted speech PCM', () {
      const sampleRate = 16000;
      final denoiser = AudioDenoiser(
        config: const AudioDenoiserConfig(sampleRate: sampleRate),
      );

      // 160ms ambient noise warmup followed by 320ms speech corrupted by street/fan noise.
      final warmupNoise = _generateStreetAndFanHumNoise(
        durationMs: 160,
        sampleRate: sampleRate,
      );
      denoiser.processChunk(warmupNoise);

      final cleanSpeech = _generateCleanSpeechFixture(
        durationMs: 320,
        sampleRate: sampleRate,
      );
      final streetNoise = _generateStreetAndFanHumNoise(
        durationMs: 320,
        sampleRate: sampleRate,
        seed: 2026,
      );
      final noisySpeech = _addSignals(cleanSpeech, streetNoise);

      final denoisedSpeech = denoiser.processChunk(noisySpeech);
      expect(denoisedSpeech.length, noisySpeech.length);

      // Evaluate steady-state middle segment to exclude initial transient edge.
      final cleanSlice = Float32List.sublistView(cleanSpeech, 640, 4480);
      final noisySlice = Float32List.sublistView(noisySpeech, 640, 4480);
      final denoisedSlice = Float32List.sublistView(denoisedSpeech, 640, 4480);

      final snrBeforeDb = AudioDenoiser.computeSnrDb(
        reference: cleanSlice,
        observed: noisySlice,
      );
      final snrAfterDb = AudioDenoiser.computeSnrDb(
        reference: cleanSlice,
        observed: denoisedSlice,
      );

      expect(snrAfterDb, greaterThan(snrBeforeDb + 6.0));
      for (final sample in denoisedSpeech) {
        expect(sample.isFinite, isTrue);
        expect(sample.abs(), lessThanOrEqualTo(0.98));
      }
    });

    test('improves SNR on broadband fan white-noise fixtures and zeroes RAM buffers on reset', () {
      const sampleRate = 16000;
      final denoiser = AudioDenoiser();

      final rng = math.Random(9001);
      Float32List whiteNoise(int ms, double amp) {
        final len = (sampleRate * ms) ~/ 1000;
        final out = Float32List(len);
        for (var i = 0; i < len; i++) {
          out[i] = (rng.nextDouble() * 2.0 - 1.0) * amp;
        }
        return out;
      }

      // Warm up spectral gate on stationary broadband noise (`0.09` amp).
      denoiser.processChunk(whiteNoise(200, 0.09));

      final clean = _generateCleanSpeechFixture(
        durationMs: 320,
        amplitude: 0.25,
      );
      final noise = whiteNoise(320, 0.14);
      final noisy = _addSignals(clean, noise);

      final denoised = denoiser.processChunk(noisy);
      final snrBefore = AudioDenoiser.computeSnrDb(
        reference: Float32List.sublistView(clean, 640, 4480),
        observed: Float32List.sublistView(noisy, 640, 4480),
      );
      final snrAfter = AudioDenoiser.computeSnrDb(
        reference: Float32List.sublistView(clean, 640, 4480),
        observed: Float32List.sublistView(denoised, 640, 4480),
      );

      expect(snrAfter, greaterThan(snrBefore + 2.0));

      // Push partial (<64 sample) chunk then reset -> internal buffers must zero cleanly.
      denoiser.processChunk(Float32List(17)..fillRange(0, 17, 0.1));
      expect(denoiser.residualBufferMagnitude, greaterThan(0.0));
      denoiser.reset();
      expect(denoiser.residualBufferMagnitude, 0.0);
    });
  });

  group('Phase 140: Custom Wake-Word detector & OnDeviceStt/VAD DSP integration',
      () {
    test('detects custom wake words (including phonetic variants) and strips wake prefix cleanly', () {
      final detector = WakeWordDetector();

      // Acoustic burst gate distinguishes steady vocal waveform from tiny single impulse.
      final vocalPcm = _generateCleanSpeechFixture(durationMs: 120, amplitude: 0.15);
      final tinyClick = Float32List(640)..[10] = 0.5;
      expect(WakeWordDetector.hasAcousticVocalActivity(vocalPcm), isTrue);
      expect(WakeWordDetector.hasAcousticVocalActivity(tinyClick), isFalse);

      // Exact & noisy wake words strip cleanly leaving retail command payload:
      final exact = detector.detectPhrase('Hey BillBench aadha kilo cheeni');
      expect(exact.detected, isTrue);
      expect(exact.matchedWakePhrase, 'hey billbench');
      expect(exact.remainderUtterance, 'aadha kilo cheeni');
      expect(exact.confidenceBps, greaterThanOrEqualTo(9000));

      final noisyWake = detector.detectPhrase('hey bilbench do packet salt');
      expect(noisyWake.detected, isTrue);
      expect(noisyWake.remainderUtterance, 'do packet salt');

      final hindiWake = detector.detectPhrase('billbench suno 2 kilo chawal');
      expect(hindiWake.detected, isTrue);
      expect(hindiWake.remainderUtterance, '2 kilo chawal');

      final nonWake = detector.detectPhrase('namaste sir aaj garmi hai');
      expect(nonWake.detected, isFalse);
      expect(nonWake.confidenceBps, 0);
    });

    test('integrates AudioDenoiser ahead of OnDeviceSttEngine & VadStreamController with 0 disk files', () async {
      final tempDir = await Directory.systemTemp.createTemp('denoiser_stt_test');
      addTearDown(() => tempDir.delete(recursive: true));
      for (final f in <String>[
        'encoder.onnx',
        'decoder.onnx',
        'joiner.onnx',
        'tokens.txt',
      ]) {
        await File(p.join(tempDir.path, f)).writeAsString('stub');
      }

      final capture = _MockCapture();
      final backend = _CapturingSherpaBackend();
      final sttDenoiser = AudioDenoiser();
      final stt = OnDeviceSttEngine(
        modelPaths: SherpaModelPaths.fromDirectory(tempDir.path),
        backend: backend,
        audioCapture: capture,
        denoiser: sttDenoiser,
      );
      addTearDown(stt.dispose);

      await stt.startListening(
        localeId: 'hi_IN',
        onPartialResult: (_) {},
      );

      final humWithSpeech = _addSignals(
        _generateCleanSpeechFixture(durationMs: 120),
        _generateStreetAndFanHumNoise(durationMs: 120),
      );
      capture.push(humWithSpeech);
      await Future<void>.delayed(Duration.zero);

      expect(backend.receivedChunks, isNotEmpty);
      expect(stt.activeBufferedSampleCount, greaterThan(0));

      final text = await stt.stopListening();
      expect(text, 'aadha kilo cheeni');
      expect(stt.activeBufferedSampleCount, 0);
      expect(sttDenoiser.residualBufferMagnitude, 0.0);

      // Verify VadStreamController also runs AudioDenoiser cleanly and scrubs RAM on stop.
      final vadCapture = _MockCapture();
      final vadDenoiser = AudioDenoiser();
      final vadDecoder = _FixedTextDecoder('ek kilo namak');
      final vad = VadStreamController(
        config: const VadConfig(silenceHangoverMs: 300, preRollMs: 60),
        audioCapture: vadCapture,
        decoder: vadDecoder,
        denoiser: vadDenoiser,
      );
      addTearDown(vad.disposeController);

      expect(await vad.startSession(), isTrue);
      // Warmup noise (should NOT false-trigger speech burst after high-pass/spectral gate!).
      vadCapture.push(_generateStreetAndFanHumNoise(durationMs: 240));
      await Future<void>.delayed(Duration.zero);
      expect(vad.segments, isEmpty);

      await vad.stopSession();
      expect(vad.currentBufferedSamples, 0);
      expect(vadDenoiser.residualBufferMagnitude, 0.0);
    });
  });
}
