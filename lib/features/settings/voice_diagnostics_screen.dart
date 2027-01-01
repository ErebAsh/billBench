// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';
import 'dart:typed_data';

import 'package:billbench/app/router.dart';
import 'package:billbench/app/tokens.dart';
import 'package:billbench/features/settings/widgets/settings_ui.dart';
import 'package:billbench/domain/voice/noise_floor_calibrator.dart';
import 'package:billbench/services/voice/native_audio_probe.dart';
import 'package:billbench/services/voice/on_device_stt_engine.dart';
import 'package:billbench/services/voice/sherpa_model_manager.dart';
import 'package:billbench/services/voice/speech_recognizer_service.dart';
import 'package:billbench/services/voice/vad_stream_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Overridable PCM capture provider used by [VoiceDiagnosticsScreen] for live
/// 3-second noise-floor calibration (`Phase 155`).
final calibrationAudioCaptureProvider = Provider<InMemoryAudioCapture>(
  (Ref ref) => MethodChannelAudioCapture(),
);

/// Counter mic diagnostics, live waveform/SNR meter, and 3-second ambient
/// noise floor calibration screen (`Phase 155`).
class VoiceDiagnosticsScreen extends ConsumerStatefulWidget {
  const VoiceDiagnosticsScreen({
    this.audioCaptureOverride,
    this.calibrationTargetDuration = const Duration(seconds: 3),
    super.key,
  });

  final InMemoryAudioCapture? audioCaptureOverride;
  final Duration calibrationTargetDuration;

  @override
  ConsumerState<VoiceDiagnosticsScreen> createState() =>
      _VoiceDiagnosticsScreenState();
}

class _VoiceDiagnosticsScreenState
    extends ConsumerState<VoiceDiagnosticsScreen> {
  late final NoiseFloorCalibrator _calibrator;
  StreamSubscription<Float32List>? _pcmSub;
  InMemoryAudioCapture? _activeCapture;

  bool _isCalibrating = false;
  AudioCaptureTelemetry? _audioTelemetry;
  String? _statusMessage;
  bool _statusIsError = false;

  @override
  void initState() {
    super.initState();
    _calibrator = NoiseFloorCalibrator(
      targetDuration: widget.calibrationTargetDuration,
    );
    unawaited(_refreshTelemetry());
  }

  @override
  void dispose() {
    unawaited(_stopCalibration(saveIfComplete: false, notifyUi: false));
    super.dispose();
  }

  Future<void> _refreshTelemetry() async {
    final telemetry = await ref.read(nativeAudioProbeProvider).getAudioStatus();
    if (!mounted) return;
    setState(() {
      _audioTelemetry = telemetry;
    });
  }

  Future<void> _startCalibration() async {
    if (_isCalibrating) return;

    _calibrator.reset();
    final InMemoryAudioCapture capture =
        widget.audioCaptureOverride ?? ref.read(calibrationAudioCaptureProvider);
    _activeCapture = capture;

    setState(() {
      _isCalibrating = true;
      _statusMessage = null;
      _statusIsError = false;
    });

    try {
      final stream = capture.startPcmStream(sampleRate: _calibrator.sampleRate);
      _pcmSub = stream.listen(
        (Float32List chunk) {
          if (!mounted || !_isCalibrating) return;
          _calibrator.ingestPcmChunk(chunk);
          setState(() {});
          if (_calibrator.isTargetDurationReached) {
            unawaited(_stopCalibration(saveIfComplete: true));
          }
        },
        onError: (Object error) {
          if (!mounted) return;
          setState(() {
            _statusMessage =
                'Microphone stream unavailable during calibration ($error).';
            _statusIsError = true;
          });
          unawaited(_stopCalibration(saveIfComplete: false));
        },
      );
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _isCalibrating = false;
        _statusMessage = 'Could not start mic calibration: $error';
        _statusIsError = true;
      });
    }
  }

  Future<void> _stopCalibration({
    required bool saveIfComplete,
    bool notifyUi = true,
  }) async {
    final sub = _pcmSub;
    _pcmSub = null;
    await sub?.cancel();

    final capture = _activeCapture;
    _activeCapture = null;
    try {
      await capture?.stopPcmStream();
    } catch (_) {}

    if (saveIfComplete && _calibrator.frameCount > 0) {
      final calibrated = _calibrator.finalize(
        baseConfig: const VadConfig(),
      );
      await ref
          .read(calibratedVadThresholdsProvider.notifier)
          .saveCalibrated(calibrated);
      if (mounted && notifyUi) {
        setState(() {
          _isCalibrating = false;
          _statusMessage =
              'Saved ${calibrated.profile.label} baseline (threshold ${calibrated.recommendedSpeechRmsThreshold.toStringAsFixed(3)} RMS).';
          _statusIsError = false;
        });
      }
      return;
    }

    if (mounted && notifyUi) {
      setState(() {
        _isCalibrating = false;
      });
    }
  }

  Future<void> _resetDefaults() async {
    if (_isCalibrating) {
      await _stopCalibration(saveIfComplete: false);
    }
    _calibrator.reset();
    await ref.read(calibratedVadThresholdsProvider.notifier).resetToDefaults();
    if (!mounted) return;
    setState(() {
      _statusMessage = 'Restored factory default VAD speech thresholds.';
      _statusIsError = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final modelState = ref.watch(sherpaModelStateProvider);
    final speechService = ref.watch(speechRecognizerServiceProvider);
    final calibrated = ref.watch(calibratedVadThresholdsProvider);
    final effectiveVad = ref.watch(calibratedVadConfigProvider);

    return SettingsWaveScaffold(
      title: 'Mic & Noise Diagnostics',
      subtitle: 'Calibrate 3s shop noise floor & check live SNR meter.',
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          AppTokens.screenMargin,
          AppTokens.spaceXs,
          AppTokens.screenMargin,
          AppTokens.spaceXl,
        ),
        children: <Widget>[
          const SettingsHeroBanner(
            icon: Icons.graphic_eq_rounded,
            title: 'Noise Floor Calibration',
            subtitle: 'Filter fan and street noise for sharper voice billing.',
          ),
          const SizedBox(height: AppTokens.cardGap),
          _SttEngineHealthCard(
            modelState: modelState,
            speechService: speechService,
            telemetry: _audioTelemetry,
            onOpenOfflineModels: () =>
                unawaited(AppRouter.goToOfflineVoiceModels(context)),
          ),
          const SizedBox(height: AppTokens.cardGap),
          _LiveWaveformCalibrationCard(
            calibrator: _calibrator,
            isCalibrating: _isCalibrating,
            hasSavedCalibration: calibrated != null,
            onToggleCalibration: () => unawaited(
              _isCalibrating
                  ? _stopCalibration(saveIfComplete: _calibrator.frameCount > 0)
                  : _startCalibration(),
            ),
            onResetDefaults: () => unawaited(_resetDefaults()),
          ),
          if (_statusMessage != null) ...<Widget>[
            const SizedBox(height: AppTokens.spaceSm),
            _DiagnosticsStatusBanner(
              message: _statusMessage!,
              isError: _statusIsError,
            ),
          ],
          const SizedBox(height: AppTokens.cardGap),
          _EffectiveVadThresholdsCard(
            effectiveConfig: effectiveVad,
            calibrated: calibrated,
          ),
        ],
      ),
    );
  }
}

class _SttEngineHealthCard extends StatelessWidget {
  const _SttEngineHealthCard({
    required this.modelState,
    required this.speechService,
    required this.telemetry,
    required this.onOpenOfflineModels,
  });

  final SherpaModelManagerState modelState;
  final SpeechRecognizerService speechService;
  final AudioCaptureTelemetry? telemetry;
  final VoidCallback onOpenOfflineModels;

  @override
  Widget build(BuildContext context) {
    final offlineReady = modelState.isUsingOfflineSherpa;
    return Card(
      key: const ValueKey<String>('voice_diag_health_card'),
      elevation: 0,
      color: offlineReady ? AppColors.primarySoft : AppColors.cream,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        side: BorderSide(
          color:
              offlineReady ? AppColors.primaryBorder : AppColors.warningBorder,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppTokens.spaceMd),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Icon(
                  offlineReady
                      ? Icons.offline_bolt_outlined
                      : Icons.settings_voice_outlined,
                  color: offlineReady ? AppColors.primary : AppColors.warning,
                ),
                const SizedBox(width: AppTokens.spaceSm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        'STT & Audio Pipeline Health',
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        modelState.statusBadgeLabel,
                        key: const ValueKey<String>('voice_diag_stt_mode'),
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              color: offlineReady
                                  ? AppColors.primary
                                  : AppColors.warning,
                              fontWeight: FontWeight.w700,
                            ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppTokens.spaceSm),
            Text(
              'Speech Service Status: ${speechService.status.name} • '
              'PCM: ${telemetry?.sampleRate ?? 16000} Hz '
              '(${telemetry?.audioSource ?? "voiceRecognition"}) • '
              'Overruns: ${telemetry?.overrunCount ?? 0}',
              key: const ValueKey<String>('voice_diag_pcm_telemetry'),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: AppColors.textSecondary,
                  ),
            ),
            const SizedBox(height: AppTokens.spaceMd),
            OutlinedButton.icon(
              key: const ValueKey<String>('voice_diag_manage_models_btn'),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(48, 48),
              ),
              onPressed: onOpenOfflineModels,
              icon: const Icon(Icons.downloading_outlined, size: 18),
              label: const Text('Offline Model Packs'),
            ),
          ],
        ),
      ),
    );
  }
}

class _LiveWaveformCalibrationCard extends StatelessWidget {
  const _LiveWaveformCalibrationCard({
    required this.calibrator,
    required this.isCalibrating,
    required this.hasSavedCalibration,
    required this.onToggleCalibration,
    required this.onResetDefaults,
  });

  final NoiseFloorCalibrator calibrator;
  final bool isCalibrating;
  final bool hasSavedCalibration;
  final VoidCallback onToggleCalibration;
  final VoidCallback onResetDefaults;

  @override
  Widget build(BuildContext context) {
    final secondsElapsed =
        (calibrator.collectedDurationMs / 1000.0).toStringAsFixed(1);
    final targetSeconds =
        (calibrator.targetDuration.inMilliseconds / 1000.0).toStringAsFixed(1);
    final snrText = '${calibrator.latestSnrDb.toStringAsFixed(1)} dB';

    return Card(
      key: const ValueKey<String>('voice_diag_calibration_card'),
      elevation: 0,
      color: AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        side: const BorderSide(color: AppColors.border),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppTokens.spaceMd),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    '3-Second Shop Floor Calibration',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppTokens.spaceSm,
                    vertical: AppTokens.spaceXs,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.primarySoft,
                    borderRadius: BorderRadius.circular(AppTokens.radiusSm),
                  ),
                  child: Text(
                    'SNR $snrText',
                    key: const ValueKey<String>('voice_diag_snr_badge'),
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: AppColors.primary,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppTokens.spaceXs),
            Text(
              'Stay silent for 3 seconds so BillBench measures steady ceiling fans or street noise without false triggers.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: AppColors.textSecondary,
                  ),
            ),
            const SizedBox(height: AppTokens.spaceMd),
            Container(
              key: const ValueKey<String>('voice_diag_waveform'),
              height: 68,
              width: double.infinity,
              padding: const EdgeInsets.symmetric(
                horizontal: AppTokens.spaceSm,
                vertical: AppTokens.spaceXs,
              ),
              decoration: BoxDecoration(
                color: AppColors.cream,
                borderRadius: BorderRadius.circular(AppTokens.radiusSm),
                border: Border.all(color: AppColors.border),
              ),
              child: CustomPaint(
                painter: _WaveformBarPainter(
                  bars: calibrator.recentWaveformBars,
                  activeColor:
                      isCalibrating ? AppColors.primary : AppColors.secondary,
                ),
              ),
            ),
            const SizedBox(height: AppTokens.spaceSm),
            LinearProgressIndicator(value: calibrator.progressFraction),
            const SizedBox(height: AppTokens.spaceXs),
            Text(
              'Sampled $secondsElapsed s / $targetSeconds s • '
              'Live RMS ${calibrator.latestRms.toStringAsFixed(3)}',
              key: const ValueKey<String>('voice_diag_rms_readout'),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: AppColors.textSecondary,
                  ),
            ),
            const SizedBox(height: AppTokens.spaceMd),
            Wrap(
              spacing: AppTokens.spaceSm,
              runSpacing: AppTokens.spaceSm,
              children: <Widget>[
                FilledButton.icon(
                  key: const ValueKey<String>('voice_diag_calibrate_btn'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(48, 48),
                  ),
                  onPressed: onToggleCalibration,
                  icon: Icon(
                    isCalibrating
                        ? Icons.stop_circle_outlined
                        : Icons.graphic_eq_outlined,
                    size: 18,
                  ),
                  label: Text(
                    isCalibrating
                        ? 'Stop Sampling'
                        : 'Calibrate 3s Noise Floor',
                  ),
                ),
                OutlinedButton.icon(
                  key: const ValueKey<String>('voice_diag_reset_btn'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(48, 48),
                  ),
                  onPressed: hasSavedCalibration || calibrator.frameCount > 0
                      ? onResetDefaults
                      : null,
                  icon: const Icon(Icons.restart_alt_outlined, size: 18),
                  label: const Text('Reset Defaults'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _EffectiveVadThresholdsCard extends StatelessWidget {
  const _EffectiveVadThresholdsCard({
    required this.effectiveConfig,
    required this.calibrated,
  });

  final VadConfig effectiveConfig;
  final CalibratedVadThresholds? calibrated;

  @override
  Widget build(BuildContext context) {
    final profileLabel =
        calibrated?.profile.label ?? 'Factory Default (Uncalibrated)';
    final advice = calibrated?.profile.advice ??
        'Using factory speech sensitivity (0.025 RMS). Run 3s calibration in noisy shops.';

    return Card(
      key: const ValueKey<String>('voice_diag_thresholds_card'),
      elevation: 0,
      color: AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        side: const BorderSide(color: AppColors.border),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppTokens.spaceMd),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              'Active VAD Sensitivity Profile',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
            ),
            const SizedBox(height: AppTokens.spaceXs),
            Text(
              profileLabel,
              key: const ValueKey<String>('voice_diag_profile_label'),
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: AppColors.primary,
                    fontWeight: FontWeight.w700,
                  ),
            ),
            const SizedBox(height: 2),
            Text(
              advice,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: AppColors.textSecondary,
                  ),
            ),
            const SizedBox(height: AppTokens.spaceMd),
            Wrap(
              spacing: AppTokens.spaceSm,
              runSpacing: AppTokens.spaceSm,
              children: <Widget>[
                _MetricPill(
                  label: 'Speech Gate',
                  value:
                      '${effectiveConfig.speechRmsThreshold.toStringAsFixed(3)} RMS',
                ),
                _MetricPill(
                  label: 'SNR Multiplier',
                  value:
                      '${effectiveConfig.snrTriggerMultiplier.toStringAsFixed(1)}x',
                ),
                _MetricPill(
                  label: 'Min Burst Frames',
                  value: '${effectiveConfig.minSpeechFrames}',
                ),
                if (calibrated != null)
                  _MetricPill(
                    label: 'Ambient Floor',
                    value:
                        '${calibrated!.estimatedNoiseFloorDb.toStringAsFixed(1)} dBFS',
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _MetricPill extends StatelessWidget {
  const _MetricPill({
    required this.label,
    required this.value,
  });

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppTokens.spaceSm,
        vertical: AppTokens.spaceXs + 2,
      ),
      decoration: BoxDecoration(
        color: AppColors.cream,
        borderRadius: BorderRadius.circular(AppTokens.radiusSm),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            label,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: AppColors.textSecondary,
                ),
          ),
          Text(
            value,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
          ),
        ],
      ),
    );
  }
}

class _DiagnosticsStatusBanner extends StatelessWidget {
  const _DiagnosticsStatusBanner({
    required this.message,
    required this.isError,
  });

  final String message;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey<String>('voice_diag_status_banner'),
      padding: const EdgeInsets.all(AppTokens.spaceMd),
      decoration: BoxDecoration(
        color: isError ? AppColors.dangerSoft : AppColors.primarySoft,
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        border: Border.all(
          color: isError ? AppColors.dangerBorder : AppColors.primaryBorder,
        ),
      ),
      child: Row(
        children: <Widget>[
          Icon(
            isError ? Icons.error_outline : Icons.check_circle_outline,
            color: isError ? AppColors.danger : AppColors.primary,
          ),
          const SizedBox(width: AppTokens.spaceSm),
          Expanded(
            child: Text(
              message,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: isError ? AppColors.danger : AppColors.primary,
                    fontWeight: FontWeight.w600,
                  ),
            ),
          ),
        ],
      ),
    );
  }
}

class _WaveformBarPainter extends CustomPainter {
  _WaveformBarPainter({
    required this.bars,
    required this.activeColor,
  });

  final List<double> bars;
  final Color activeColor;

  @override
  void paint(Canvas canvas, Size size) {
    const slotCount = 48;
    final stepWidth = size.width / slotCount;
    final barWidth = (stepWidth * 0.62).clamp(2.0, 8.0);
    final midY = size.height / 2;

    final idlePaint = Paint()
      ..color = AppColors.border
      ..strokeCap = StrokeCap.round
      ..strokeWidth = barWidth;

    final activePaint = Paint()
      ..color = activeColor
      ..strokeCap = StrokeCap.round
      ..strokeWidth = barWidth;

    for (var i = 0; i < slotCount; i++) {
      final x = (i * stepWidth) + (stepWidth / 2);
      final dataIdx = i - (slotCount - bars.length);
      final level = (dataIdx >= 0 && dataIdx < bars.length) ? bars[dataIdx] : 0.0;
      final halfHeight =
          level > 0.0 ? (level * size.height * 0.45).clamp(2.0, midY) : 2.0;

      canvas.drawLine(
        Offset(x, midY - halfHeight),
        Offset(x, midY + halfHeight),
        level > 0.0 ? activePaint : idlePaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _WaveformBarPainter oldDelegate) =>
      oldDelegate.bars != bars || oldDelegate.activeColor != activeColor;
}
