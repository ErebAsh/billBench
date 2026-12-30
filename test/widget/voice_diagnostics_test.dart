// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:billbench/app/theme.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/domain/voice/noise_floor_calibrator.dart';
import 'package:billbench/features/settings/voice_diagnostics_screen.dart';
import 'package:billbench/services/voice/on_device_stt_engine.dart';
import 'package:billbench/services/voice/sherpa_model_manager.dart';
import 'package:billbench/services/voice/vad_stream_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _SyntheticCalibrationCapture implements InMemoryAudioCapture {
  StreamController<Float32List>? _controller;

  void emitChunk(Float32List samples) {
    _controller?.add(samples);
  }

  @override
  Stream<Float32List> startPcmStream({required int sampleRate}) {
    _controller?.close();
    final ctrl = StreamController<Float32List>();
    _controller = ctrl;
    return ctrl.stream;
  }

  @override
  Future<void> stopPcmStream() async {
    await _controller?.close();
    _controller = null;
  }
}

/// Generates realistic 16 kHz ceiling-fan + counter rumble (~0.055 RMS) at ~60 Hz
/// plus mild gusts so uncalibrated 0.025 RMS VAD falsely triggers without calibration.
Float32List _generateFanNoiseFrames({
  int frameCount = 150,
  int samplesPerFrame = 320,
  int sampleRate = 16000,
  double baseAmplitude = 0.075,
}) {
  final total = frameCount * samplesPerFrame;
  final out = Float32List(total);
  for (var i = 0; i < total; i++) {
    final t = i / sampleRate;
    final bladeHum = math.sin(2.0 * math.pi * 65.0 * t);
    final harmonic = 0.35 * math.sin(2.0 * math.pi * 195.0 * t);
    out[i] = baseAmplitude * (bladeHum + harmonic);
  }
  return out;
}

/// Generates clean voiced customer utterance (~0.38 RMS) well above fan floor.
Float32List _generateVoicedSpeechBurst({
  int frameCount = 12,
  int samplesPerFrame = 320,
  int sampleRate = 16000,
}) {
  final total = frameCount * samplesPerFrame;
  final out = Float32List(total);
  for (var i = 0; i < total; i++) {
    final t = i / sampleRate;
    out[i] = 0.52 * math.sin(2.0 * math.pi * 420.0 * t);
  }
  return out;
}

int _countFalseSpeechTriggers(VadConfig config, Float32List ambientNoise) {
  final vad = VoiceActivityDetector(config: config);
  final frameSize = config.samplesPerFrame;
  var triggers = 0;
  for (var offset = 0; offset + frameSize <= ambientNoise.length; offset += frameSize) {
    final frame = Float32List.sublistView(ambientNoise, offset, offset + frameSize);
    final res = vad.processFrame(frame);
    if (res.startedBurst) {
      triggers += 1;
    }
  }
  vad.resetBuffers();
  return triggers;
}

Future<void> _pumpUntilWithRealIo(
  WidgetTester tester, {
  required bool Function() done,
}) async {
  for (var i = 0; i < 80; i++) {
    await tester.pump(const Duration(milliseconds: 16));
    if (done()) {
      await tester.pump(const Duration(milliseconds: 16));
      return;
    }
    await tester.runAsync<void>(
      () => Future<void>.delayed(const Duration(milliseconds: 15)),
    );
  }
  await tester.pump();
}

Future<void> _scrollIntoFullView(
  WidgetTester tester,
  Finder target, {
  double delta = 180,
}) async {
  final listView = find.byType(ListView).first;
  for (var i = 0; i < 12; i++) {
    if (target.evaluate().isNotEmpty) {
      final center = tester.getCenter(target);
      if (center.dy >= 80 && center.dy <= 740) {
        return;
      }
      await tester.drag(
        listView,
        Offset(0, center.dy > 740 ? -delta : delta),
      );
      await tester.pump();
      continue;
    }
    await tester.drag(listView, Offset(0, -delta));
    await tester.pump();
  }
}

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('voice_diag_test_');
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      for (var i = 0; i < 5; i++) {
        try {
          await tempDir.delete(recursive: true);
          break;
        } on FileSystemException {
          await Future<void>.delayed(const Duration(milliseconds: 25));
        }
      }
    }
  });

  group('NoiseFloorCalibrator & NoiseCalibrationStore unit tests', () {
    test(
      'reduces synthetic fan-noise false triggers to zero while preserving real speech detection',
      () {
        final fanNoise = _generateFanNoiseFrames(frameCount: 150);

        const uncalibratedConfig = VadConfig();
        final uncalibratedFalseTriggers =
            _countFalseSpeechTriggers(uncalibratedConfig, fanNoise);
        expect(uncalibratedFalseTriggers, greaterThanOrEqualTo(1));

        final calibrator = NoiseFloorCalibrator(
          targetDuration: const Duration(seconds: 3),
        );
        calibrator.ingestPcmChunk(fanNoise);
        expect(calibrator.isTargetDurationReached, isTrue);
        expect(calibrator.frameCount, 150);
        expect(calibrator.recentWaveformBars.length, 48);

        final calibrated = calibrator.finalize(baseConfig: uncalibratedConfig);
        expect(
          calibrated.profile,
          AmbientEnvironmentProfile.moderateFanTraffic,
        );
        expect(
          calibrated.recommendedSpeechRmsThreshold,
          greaterThan(calibrated.ambientP90Rms * 1.5),
        );

        final calibratedConfig = calibrated.applyTo(uncalibratedConfig);
        final calibratedFalseTriggers =
            _countFalseSpeechTriggers(calibratedConfig, fanNoise);
        expect(calibratedFalseTriggers, 0);

        // Verify genuine spoken speech over the fan floor still activates VAD.
        final vad = VoiceActivityDetector(config: calibratedConfig);
        final speech = _generateVoicedSpeechBurst(frameCount: 12);
        var speechDetected = false;
        for (var offset = 0;
            offset + calibratedConfig.samplesPerFrame <= speech.length;
            offset += calibratedConfig.samplesPerFrame) {
          final res = vad.processFrame(
            Float32List.sublistView(
              speech,
              offset,
              offset + calibratedConfig.samplesPerFrame,
            ),
          );
          if (res.startedBurst || res.isSpeechActive) {
            speechDetected = true;
          }
        }
        expect(speechDetected, isTrue);
      },
    );

    test('filters transient clap outliers and computes safe SNR in dB', () {
      final calibrator = NoiseFloorCalibrator();
      final quietChunk = _generateFanNoiseFrames(
        frameCount: 148,
        baseAmplitude: 0.012,
      );
      final clapSpike = _generateVoicedSpeechBurst(frameCount: 2);

      calibrator.ingestPcmChunk(quietChunk);
      calibrator.ingestPcmChunk(clapSpike);

      final res = calibrator.finalize();
      expect(res.profile, AmbientEnvironmentProfile.quietShop);
      expect(res.ambientP90Rms, lessThan(0.025));

      final snr = NoiseFloorCalibrator.computeSnrDb(
        signalRms: 0.1,
        floorRms: 0.01,
      );
      expect(snr, closeTo(20.0, 0.2));
      expect(
        NoiseFloorCalibrator.computeSnrDb(signalRms: 0.0, floorRms: 0.0).isFinite,
        isTrue,
      );
    });

    test('persists calibrated thresholds round-trip and guards corrupt JSON',
        () async {
      final store = NoiseCalibrationStore(
        directoryResolver: () async => tempDir,
      );
      expect(await store.load(), isNull);

      final saved = CalibratedVadThresholds(
        ambientMedianRms: 0.048,
        ambientP90Rms: 0.062,
        ambientPeakRms: 0.071,
        estimatedNoiseFloorDb: -26.4,
        recommendedSpeechRmsThreshold: 0.115,
        recommendedSnrMultiplier: 2.8,
        recommendedMinSpeechFrames: 5,
        profile: AmbientEnvironmentProfile.moderateFanTraffic,
        sampleFramesCount: 150,
        durationMs: 3000,
        calibratedAt: DateTime.utc(2026, 12, 30, 10, 0),
      );

      await store.save(saved);
      final reloaded = await store.load();
      expect(reloaded, isNotNull);
      expect(reloaded!.profile, AmbientEnvironmentProfile.moderateFanTraffic);
      expect(reloaded.recommendedSpeechRmsThreshold, 0.115);
      expect(reloaded.recommendedMinSpeechFrames, 5);

      await store.clear();
      expect(await store.load(), isNull);

      final rawFile = File('${tempDir.path}/${NoiseCalibrationStore.fileName}');
      await rawFile.writeAsString('{broken-json');
      await expectLater(store.load(), throwsA(isA<StorageFailure>()));
    });
  });

  group('VoiceDiagnosticsScreen 360x800 widget tests', () {
    testWidgets(
      'displays STT health, live waveform/SNR, completes 3s fan calibration, persists profile, and resets',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final fakeCapture = _SyntheticCalibrationCapture();
        late final NoiseCalibrationStore store;
        late final SherpaModelManager modelManager;

        await tester.runAsync<void>(() async {
          store = NoiseCalibrationStore(
            directoryResolver: () async => tempDir,
          );
          modelManager = SherpaModelManager(
            rootDirectoryResolver: () async =>
                Directory('${tempDir.path}/models'),
          );
          await modelManager.initialize();
        });

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              noiseCalibrationStoreProvider.overrideWithValue(store),
              sherpaModelManagerProvider.overrideWithValue(modelManager),
            ],
            child: MaterialApp(
              theme: AppTheme.light,
              home: VoiceDiagnosticsScreen(
                audioCaptureOverride: fakeCapture,
                calibrationTargetDuration: const Duration(milliseconds: 200),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Mic & Noise Diagnostics'), findsOneWidget);
        expect(
          find.byKey(const ValueKey<String>('voice_diag_health_card')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('voice_diag_waveform')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('voice_diag_snr_badge')),
          findsOneWidget,
        );
        await _scrollIntoFullView(
          tester,
          find.text('Factory Default (Uncalibrated)'),
        );
        expect(find.text('Factory Default (Uncalibrated)'), findsOneWidget);

        final calibrateBtn =
            find.byKey(const ValueKey<String>('voice_diag_calibrate_btn'));
        await _scrollIntoFullView(tester, calibrateBtn);
        expect(tester.getSize(calibrateBtn).height, greaterThanOrEqualTo(48));

        // Start ambient calibration and stream synthetic ceiling-fan PCM frames.
        await tester.tap(calibrateBtn);
        await tester.pump();
        expect(find.text('Stop Sampling'), findsOneWidget);

        fakeCapture.emitChunk(_generateFanNoiseFrames(frameCount: 12));
        await _pumpUntilWithRealIo(
          tester,
          done: () => find
              .byKey(const ValueKey<String>('voice_diag_status_banner'))
              .evaluate()
              .isNotEmpty,
        );

        await _scrollIntoFullView(
          tester,
          find.text('Ceiling Fan / Counter Traffic'),
        );
        expect(find.text('Ceiling Fan / Counter Traffic'), findsOneWidget);

        final persisted = await tester.runAsync<CalibratedVadThresholds?>(
          () => store.load(),
        );
        expect(persisted, isNotNull);
        expect(
          persisted!.profile,
          AmbientEnvironmentProfile.moderateFanTraffic,
        );

        // Tap Reset Defaults and verify persisted threshold clears cleanly.
        final resetBtn =
            find.byKey(const ValueKey<String>('voice_diag_reset_btn'));
        await _scrollIntoFullView(tester, resetBtn);
        expect(tester.getSize(resetBtn).height, greaterThanOrEqualTo(48));
        await tester.tap(resetBtn);
        await _pumpUntilWithRealIo(
          tester,
          done: () =>
              find.text('Factory Default (Uncalibrated)').evaluate().isNotEmpty,
        );
        await _scrollIntoFullView(
          tester,
          find.text('Factory Default (Uncalibrated)'),
        );
        expect(find.text('Factory Default (Uncalibrated)'), findsOneWidget);

        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  });
}
