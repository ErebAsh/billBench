// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/app/tokens.dart';
import 'package:billbench/app/widgets/counter_button.dart';
import 'package:billbench/services/scanner/barcode_scanner_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

/// Lifecycle-aware rear-camera scanner viewport with ~1200 ms debounce,
/// torch toggle, and camera permission recovery UI (`F7`).
class ScannerViewport extends ConsumerStatefulWidget {
  const ScannerViewport({
    required this.onBarcodeDetected,
    this.scannerService,
    this.previewBuilder,
    this.onManualSearchFallback,
    this.isActive = true,
    this.height = 210,
    super.key,
  });

  final ValueChanged<String> onBarcodeDetected;
  final BarcodeScannerService? scannerService;
  final WidgetBuilder? previewBuilder;
  final VoidCallback? onManualSearchFallback;
  final bool isActive;
  final double height;

  @override
  ConsumerState<ScannerViewport> createState() => _ScannerViewportState();
}

class _ScannerViewportState extends ConsumerState<ScannerViewport>
    with WidgetsBindingObserver {
  late final BarcodeScannerService _service;
  late final bool _ownsService;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    if (widget.scannerService != null) {
      _service = widget.scannerService!;
      _ownsService = false;
    } else {
      _service = BarcodeScannerService(clock: ref.read(appClockProvider));
      _ownsService = true;
    }
    _service.addListener(_onServiceChanged);

    if (widget.isActive) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.isActive) {
          unawaited(_service.start());
        }
      });
    }
  }

  @override
  void didUpdateWidget(covariant ScannerViewport oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isActive != widget.isActive) {
      if (widget.isActive) {
        unawaited(_service.resume());
      } else {
        unawaited(_service.pause());
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.paused:
      case AppLifecycleState.inactive:
      case AppLifecycleState.hidden:
      case AppLifecycleState.detached:
        unawaited(_service.pause());
      case AppLifecycleState.resumed:
        if (widget.isActive) {
          unawaited(_service.resume());
        }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _service.removeListener(_onServiceChanged);
    if (_ownsService) {
      unawaited(_service.disposeService());
    }
    super.dispose();
  }

  void _onServiceChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final status = _service.status;

    return Container(
      key: const ValueKey<String>('scanner_viewport'),
      height: widget.height,
      decoration: BoxDecoration(
        color: AppColors.textPrimary,
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        border: Border.all(
          color: AppColors.border,
          width: AppTokens.borderWidth,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: switch (status) {
        ScannerStatus.permissionDenied ||
        ScannerStatus.error =>
          _ScannerRecoveryOverlay(
            isPermissionDenied: status == ScannerStatus.permissionDenied,
            message: _service.errorMessage ??
                'Camera permission is needed to scan barcodes.',
            onRetry: () => unawaited(_service.start()),
            onManualSearch: widget.onManualSearchFallback,
          ),
        _ => Stack(
            fit: StackFit.expand,
            children: [
              _buildCameraPreview(context),
              _buildAimReticle(),
              Positioned(
                top: AppTokens.spaceSm,
                right: AppTokens.spaceSm,
                child: Material(
                  color: AppColors.surface.withValues(alpha: 0.9),
                  borderRadius: BorderRadius.circular(AppTokens.radiusSm),
                  child: IconButton(
                    key: const ValueKey<String>('scanner_torch_btn'),
                    tooltip: _service.torchEnabled ? 'Torch off' : 'Torch on',
                    constraints: const BoxConstraints(
                      minWidth: AppTokens.minTouchTarget,
                      minHeight: AppTokens.minTouchTarget,
                    ),
                    icon: Icon(
                      _service.torchEnabled
                          ? Icons.flashlight_off_outlined
                          : Icons.flashlight_on_outlined,
                      color: AppColors.textPrimary,
                    ),
                    onPressed: () => unawaited(_service.toggleTorch()),
                  ),
                ),
              ),
              Positioned(
                left: AppTokens.spaceMd,
                right: AppTokens.spaceMd,
                bottom: AppTokens.spaceSm,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppTokens.spaceSm,
                    vertical: AppTokens.spaceXs,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.textPrimary.withValues(alpha: 0.72),
                    borderRadius: BorderRadius.circular(AppTokens.radiusSm),
                  ),
                  child: Text(
                    status == ScannerStatus.paused
                        ? 'Scanner paused'
                        : 'Aim rear camera at EAN / SP / SL barcode',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: AppColors.textOnAccent,
                        ),
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
            ],
          ),
      },
    );
  }

  Widget _buildCameraPreview(BuildContext context) {
    if (widget.previewBuilder != null) {
      return widget.previewBuilder!(context);
    }

    final hardware = _service.hardware;
    if (hardware is MobileScannerHardwareAdapter) {
      return MobileScanner(
        controller: hardware.controller,
        useAppLifecycleState: false,
        errorBuilder: (BuildContext _, MobileScannerException error) {
          return _ScannerRecoveryOverlay(
            isPermissionDenied:
                error.errorCode == MobileScannerErrorCode.permissionDenied,
            message: error.errorDetails?.message ??
                'Camera unavailable. Try again or use manual search.',
            onRetry: () => unawaited(_service.start()),
            onManualSearch: widget.onManualSearchFallback,
          );
        },
        onDetect: (BarcodeCapture capture) {
          final code = _service.handleCapture(capture);
          if (code != null) {
            widget.onBarcodeDetected(code);
          }
        },
      );
    }

    return const SizedBox.expand();
  }

  Widget _buildAimReticle() {
    return IgnorePointer(
      child: Center(
        child: Container(
          width: 220,
          height: 84,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppTokens.radiusSm),
            border: Border.all(
              color: AppColors.primaryBorder,
              width: 2,
            ),
          ),
        ),
      ),
    );
  }
}

class _ScannerRecoveryOverlay extends StatelessWidget {
  const _ScannerRecoveryOverlay({
    required this.isPermissionDenied,
    required this.message,
    required this.onRetry,
    this.onManualSearch,
  });

  final bool isPermissionDenied;
  final String message;
  final VoidCallback onRetry;
  final VoidCallback? onManualSearch;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Container(
      key: const ValueKey<String>('scanner_recovery_overlay'),
      color: AppColors.surfaceMuted,
      padding: const EdgeInsets.all(AppTokens.spaceMd),
      child: Center(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                isPermissionDenied
                    ? Icons.no_photography_outlined
                    : Icons.videocam_off_outlined,
                size: 32,
                color: AppColors.warning,
              ),
              const SizedBox(height: AppTokens.spaceSm),
              Text(
                isPermissionDenied
                    ? 'Camera Permission Needed'
                    : 'Camera Unavailable',
                style: textTheme.titleMedium,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: AppTokens.spaceXs),
              Text(
                message,
                style: textTheme.bodyMedium,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: AppTokens.spaceMd),
              Wrap(
                spacing: AppTokens.spaceSm,
                runSpacing: AppTokens.spaceSm,
                alignment: WrapAlignment.center,
                children: [
                  CounterButton(
                    key: const ValueKey<String>('scanner_retry_btn'),
                    label: 'Retry Camera',
                    icon: Icons.refresh,
                    onPressed: onRetry,
                  ),
                  if (onManualSearch != null)
                    CounterButton(
                      key: const ValueKey<String>('scanner_manual_search_btn'),
                      label: 'Search Instead',
                      variant: CounterButtonVariant.secondary,
                      onPressed: onManualSearch,
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
